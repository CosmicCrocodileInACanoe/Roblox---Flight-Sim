--!strict
-- Weather presets for the menu, plus the two changing modes:
--   Random    a surprise weather that changes to another random one every few minutes
--   Rotating  steps through every weather in order, one every few minutes
-- Changes blend smoothly over BLEND_S seconds so the wind, fog and rain never jump.
--
-- Pure and deterministic given an rng and the elapsed time, so the offline tests run
-- exactly what the game runs. The client's WeatherController draws the rain, snow, hail
-- and dust, sets the fog and sky through WorldFx, and fires the weather's own events
-- (lightning strikes, hail hits, wing icing, sand in the engines) through
-- HazardController.

local Weather = {}

export type Rng = () -> number -- uniform [0, 1)

-- precip: intensity 0..1 per kind ("rain", "snow", "hail", "dust", "ash").
-- Per-minute event rates while airborne and below the cloud tops:
--   lightningPerMin  a strike near the aircraft (about a quarter actually hit it)
--   hailPerMin       a hailstone dent on a random part
--   icingPerMin      wing ice builds (the Wing icing failure)
--   dustPerMin       sand in an engine (it loses power)
-- dim: 0..1 darkens the sky; tint: colour grade {r, g, b}.
export type State = {
	id: string,
	label: string,
	windKts: number,
	windFrom: number,
	gustKts: number,
	turbulence: number,
	fog: number,
	clouds: number?,
	precip: { [string]: number }?,
	lightningPerMin: number?,
	hailPerMin: number?,
	icingPerMin: number?,
	dustPerMin: number?,
	dim: number?,
	tint: { number }?,
	hint: string?,
}

Weather.PRECIP_KINDS = { "rain", "snow", "hail", "dust", "ash" }

-- The first five keep their old ids and numbers, so saved menu choices still mean the same.
Weather.PRESETS = {
	{ id = "calm", label = "Calm", windKts = 0, windFrom = 270, gustKts = 0, turbulence = 0, fog = 0, hint = "No wind, clear skies" },
	{ id = "breeze", label = "Light breeze", windKts = 6, windFrom = 250, gustKts = 2, turbulence = 0.15, fog = 0, hint = "A gentle westerly" },
	{ id = "crosswind", label = "Crosswind 15 kt", windKts = 15, windFrom = 0, gustKts = 4, turbulence = 0.3, fog = 0, hint = "A steady wind from the north" },
	{ id = "gusty", label = "Gusty 20G30", windKts = 20, windFrom = 300, gustKts = 10, turbulence = 0.6, fog = 0.1, hint = "20 kt gusting 30" },
	{
		id = "storm", label = "Storm", windKts = 28, windFrom = 200, gustKts = 14, turbulence = 1.0, fog = 0.45,
		precip = { rain = 0.7 }, dim = 0.35, lightningPerMin = 0.4, hint = "Strong wind, rain and the odd lightning strike",
	},
	{
		id = "overcast", label = "Overcast", windKts = 8, windFrom = 230, gustKts = 3, turbulence = 0.2, fog = 0.15,
		clouds = 0.95, dim = 0.2, hint = "Grey, low cloud everywhere",
	},
	{
		id = "lightRain", label = "Light rain", windKts = 8, windFrom = 220, gustKts = 3, turbulence = 0.2, fog = 0.15,
		clouds = 0.85, precip = { rain = 0.35 }, dim = 0.2, hint = "Drizzle and grey skies",
	},
	{
		id = "heavyRain", label = "Heavy rain", windKts = 14, windFrom = 210, gustKts = 6, turbulence = 0.45, fog = 0.35,
		clouds = 1, precip = { rain = 1 }, dim = 0.35, hint = "A downpour: poor visibility, wet runways",
	},
	{
		id = "thunderstorm", label = "Thunderstorm", windKts = 24, windFrom = 240, gustKts = 16, turbulence = 1.1, fog = 0.4,
		clouds = 1, precip = { rain = 1 }, dim = 0.5, lightningPerMin = 1.5,
		hint = "Heavy rain, violent gusts and frequent lightning",
	},
	{
		id = "fog", label = "Thick fog", windKts = 2, windFrom = 180, gustKts = 0, turbulence = 0, fog = 1,
		clouds = 0.9, dim = 0.15, tint = { 228, 232, 238 }, hint = "You can hardly see the runway. Trust the PAPI lights",
	},
	{
		id = "snow", label = "Snow", windKts = 8, windFrom = 20, gustKts = 4, turbulence = 0.25, fog = 0.3,
		clouds = 0.95, precip = { snow = 0.6 }, dim = 0.15, tint = { 230, 238, 255 }, icingPerMin = 0.15,
		hint = "Steady snowfall and the odd bit of wing ice",
	},
	{
		id = "blizzard", label = "Blizzard", windKts = 32, windFrom = 340, gustKts = 12, turbulence = 0.8, fog = 0.8,
		clouds = 1, precip = { snow = 1 }, dim = 0.3, tint = { 225, 235, 255 }, icingPerMin = 0.6,
		hint = "Driving snow, near-zero visibility and wing icing",
	},
	{
		id = "hail", label = "Hailstorm", windKts = 18, windFrom = 260, gustKts = 10, turbulence = 0.8, fog = 0.35,
		clouds = 1, precip = { hail = 1, rain = 0.4 }, dim = 0.4, hailPerMin = 8,
		hint = "Hailstones rattle off the aircraft and dent it",
	},
	{
		id = "freezingRain", label = "Freezing rain", windKts = 10, windFrom = 30, gustKts = 4, turbulence = 0.3, fog = 0.3,
		clouds = 1, precip = { rain = 0.6 }, dim = 0.25, tint = { 228, 236, 250 }, icingPerMin = 1.2,
		hint = "Rain that freezes on the wings. Expect icing",
	},
	{
		id = "sandstorm", label = "Sandstorm", windKts = 30, windFrom = 90, gustKts = 12, turbulence = 0.6, fog = 0.9,
		clouds = 0.6, precip = { dust = 1 }, dim = 0.2, tint = { 255, 214, 160 }, dustPerMin = 0.5,
		hint = "Blowing sand: brown-out visibility and sand in the engines",
	},
	{
		id = "hurricane", label = "Hurricane", windKts = 60, windFrom = 120, gustKts = 25, turbulence = 1.4, fog = 0.55,
		clouds = 1, precip = { rain = 1 }, dim = 0.55, lightningPerMin = 0.6,
		hint = "60 kt winds gusting 85, sheets of rain. Only for the brave",
	},
} :: { State }

Weather.MODES = {
	{ id = "random", label = "Random (changes)", hint = "A surprise weather that changes every few minutes" },
	{ id = "rotating", label = "Rotating (cycles)", hint = "Cycles through every weather in order, one every 3 minutes" },
}

Weather.ROTATE_S = 180 -- each weather lasts this long in Rotating mode
Weather.RANDOM_MIN_S = 120 -- Random mode holds a weather this long at least...
Weather.RANDOM_MAX_S = 300 -- ...and at most
Weather.BLEND_S = 30 -- a change takes this long to blend in
Weather.CLOUD_TOP_M = 3000 -- no rain, snow or weather events above the cloud tops

-- Everything the menu cycles through: the presets, then Random and Rotating.
function Weather.options(): { { id: string, label: string, hint: string? } }
	local out = {}
	for _, p in Weather.PRESETS do
		table.insert(out, { id = p.id, label = p.label, hint = p.hint })
	end
	for _, m in Weather.MODES do
		table.insert(out, { id = m.id, label = m.label, hint = m.hint })
	end
	return out
end

function Weather.isMode(id: string): boolean
	return id == "random" or id == "rotating"
end

function Weather.get(id: string): State?
	for _, p in Weather.PRESETS do
		if p.id == id then
			return p
		end
	end
	return nil
end

function Weather.indexOf(id: string): number?
	for i, p in Weather.PRESETS do
		if p.id == id then
			return i
		end
	end
	return nil
end

local function lerp(a: number, b: number, k: number): number
	return a + (b - a) * k
end

-- Shortest way round the compass from a to b, k of the way.
function Weather.lerpHeading(a: number, b: number, k: number): number
	local d = ((b - a + 540) % 360) - 180
	return (a + d * k) % 360
end

local function smooth(k: number): number
	k = math.clamp(k, 0, 1)
	return k * k * (3 - 2 * k)
end

-- A weather k of the way from a to b (k = 0 is a, 1 is b). Rain, snow and the event
-- rates fade one out while the other fades in.
function Weather.blend(a: State, b: State, k: number): State
	k = math.clamp(k, 0, 1)
	local precip = {}
	local ap = a.precip or {}
	local bp = b.precip or {}
	for _, kind in Weather.PRECIP_KINDS do
		local v = lerp(ap[kind] or 0, bp[kind] or 0, k)
		if v > 1e-4 then
			precip[kind] = v
		end
	end
	local at = a.tint or { 255, 255, 255 }
	local bt = b.tint or { 255, 255, 255 }
	return {
		id = if k < 0.5 then a.id else b.id,
		label = if k < 0.5 then a.label else b.label,
		windKts = lerp(a.windKts, b.windKts, k),
		windFrom = Weather.lerpHeading(a.windFrom, b.windFrom, k),
		gustKts = lerp(a.gustKts, b.gustKts, k),
		turbulence = lerp(a.turbulence, b.turbulence, k),
		fog = lerp(a.fog, b.fog, k),
		clouds = lerp(Weather.cloudCover(a), Weather.cloudCover(b), k),
		precip = precip,
		lightningPerMin = lerp(a.lightningPerMin or 0, b.lightningPerMin or 0, k),
		hailPerMin = lerp(a.hailPerMin or 0, b.hailPerMin or 0, k),
		icingPerMin = lerp(a.icingPerMin or 0, b.icingPerMin or 0, k),
		dustPerMin = lerp(a.dustPerMin or 0, b.dustPerMin or 0, k),
		dim = lerp(a.dim or 0, b.dim or 0, k),
		tint = { lerp(at[1], bt[1], k), lerp(at[2], bt[2], k), lerp(at[3], bt[3], k) },
	}
end

-- Cloud cover 0..1 (the old presets derive it from fog and turbulence, as before).
function Weather.cloudCover(w: State): number
	if w.clouds then
		return w.clouds
	end
	return math.clamp(0.5 + w.fog * 0.9 + w.turbulence * 0.15, 0, 1)
end

-- How much of the rain/snow and the weather events reach this altitude (metres).
function Weather.belowCloud(altM: number): number
	return math.clamp((Weather.CLOUD_TOP_M - altM) / 600, 0, 1)
end

-- Chance that an event with this per-minute rate happens in dt seconds.
function Weather.chance(perMin: number?, dt: number): number
	local r = perMin or 0
	if r <= 0 or dt <= 0 then
		return 0
	end
	return 1 - math.exp(-r * dt / 60)
end

-- Scheduler -------------------------------------------------------------------------------
-- Weather.newSchedule(optionId, rng) -> schedule; Weather.step(schedule, dt) -> State.
-- A fixed preset never changes. "rotating" starts on the first weather that isn't Calm
-- after `startId` (or Calm) and moves on every ROTATE_S; "random" picks any weather
-- other than the current one every RANDOM_MIN_S..RANDOM_MAX_S.

export type Schedule = {
	mode: string, -- "fixed" | "random" | "rotating"
	rng: Rng,
	from: State, -- blending away from this one
	to: State, -- toward this one
	toIndex: number,
	blendT: number, -- seconds into the current blend
	holdLeft: number, -- seconds until the next change starts
	changed: boolean, -- set by step when a new weather starts blending in
}

local function holdFor(s: Schedule): number
	if s.mode == "rotating" then
		return Weather.ROTATE_S
	end
	return lerp(Weather.RANDOM_MIN_S, Weather.RANDOM_MAX_S, s.rng())
end

-- A random preset index other than `except`.
function Weather.randomIndex(rng: Rng, except: number?): number
	local n = #Weather.PRESETS
	if n <= 1 then
		return 1
	end
	if except then
		local i = math.clamp(math.floor(rng() * (n - 1)) + 1, 1, n - 1)
		return if i >= except then i + 1 else i
	end
	return math.clamp(math.floor(rng() * n) + 1, 1, n)
end

function Weather.newSchedule(optionId: string, rng: Rng, startIndex: number?): Schedule
	local mode = if Weather.isMode(optionId) then optionId else "fixed"
	local idx
	if mode == "fixed" then
		idx = Weather.indexOf(optionId) or 1
	elseif mode == "rotating" then
		idx = startIndex or 2 -- start on something more interesting than Calm
	else
		idx = Weather.randomIndex(rng, nil)
	end
	local p = Weather.PRESETS[idx]
	local s: Schedule = {
		mode = mode,
		rng = rng,
		from = p,
		to = p,
		toIndex = idx,
		blendT = Weather.BLEND_S, -- start fully in
		holdLeft = 0,
		changed = false,
	}
	s.holdLeft = if mode == "fixed" then math.huge else holdFor(s)
	return s
end

function Weather.current(s: Schedule): State
	if s.blendT >= Weather.BLEND_S then
		return s.to
	end
	return Weather.blend(s.from, s.to, smooth(s.blendT / Weather.BLEND_S))
end

-- Advance the schedule. Returns the weather now. s.changed is true on the step a new
-- weather starts to blend in (for a "the weather is changing" message).
function Weather.step(s: Schedule, dt: number): State
	s.changed = false
	if s.blendT < Weather.BLEND_S then
		s.blendT = math.min(Weather.BLEND_S, s.blendT + dt)
	end
	if s.mode ~= "fixed" then
		s.holdLeft -= dt
		if s.holdLeft <= 0 then
			local nextIndex
			if s.mode == "rotating" then
				nextIndex = (s.toIndex % #Weather.PRESETS) + 1
			else
				nextIndex = Weather.randomIndex(s.rng, s.toIndex)
			end
			s.from = Weather.current(s)
			s.to = Weather.PRESETS[nextIndex]
			s.toIndex = nextIndex
			s.blendT = 0
			s.holdLeft = holdFor(s)
			s.changed = true
		end
	end
	return Weather.current(s)
end

-- Seconds until the next change starts (math.huge for a fixed weather).
function Weather.secondsToChange(s: Schedule): number
	return math.max(0, s.holdLeft)
end

return Weather
