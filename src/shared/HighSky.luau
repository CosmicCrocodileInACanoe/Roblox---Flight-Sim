--!strict
-- The sky gets darker as you climb: pale blue at the airport, deep blue at airliner
-- cruise, and nearly black with stars at the edge of space (about 65,000 ft).
-- Pure maths only (no Roblox calls), so it is tested offline. SpaceDome (client) draws
-- the dark dome and stars; WorldFx and RegionSky use the same darkness to thin the haze
-- and cool the air colour.

local HighSky = {}

-- Altitude band (metres above sea level). Below START the sky is untouched; at FULL it
-- is as dark as it gets.
HighSky.START_M = 2500 -- about 8,000 ft
HighSky.FULL_M = 20000 -- about 65,600 ft

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end
HighSky.smooth = smooth

-- 0 on the ground, 1 at the edge of space. About 0.1 at 20,000 ft and about 0.5 at
-- 36,000 ft (airliner cruise), so the change is easy to see on a normal flight.
function HighSky.darkness(altitudeM: number): number
	return smooth((altitudeM - HighSky.START_M) / (HighSky.FULL_M - HighSky.START_M))
end

-- How much of daytime sky there is to darken: 1 with the sun up, 0 at night (the night
-- sky is already dark and has its own stars). sunY is the sun direction's Y component.
function HighSky.dayness(sunY: number): number
	return smooth((sunY + 0.05) / 0.2)
end

-- Atmosphere: thin air means less haze and a clearer view. Returns density and haze.
function HighSky.atmosphere(density: number, haze: number, f: number): (number, number)
	local d = density * (1 - 0.85 * f)
	local h = haze * (1 - f)
	return d, h
end

-- Air colour (RGB 0-255 table) pulled toward a deep high-altitude blue.
HighSky.HIGH_COLOR = { 70, 96, 150 }
HighSky.HIGH_DECAY = { 24, 34, 70 }
function HighSky.mix(a: { number }, b: { number }, t: number): { number }
	t = math.clamp(t, 0, 1)
	return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

-- Dome --------------------------------------------------------------------------------
-- A dome of flat, self-lit panels around the camera, above the horizon. Each panel's
-- opacity depends on the darkness, its height in the sky (a lighter blue band stays at
-- the horizon, like photos from high altitude) and how close it is to the sun (so the
-- sun still shows, with a glow around it).

HighSky.DOME_RADIUS = 3000 -- studs (840 m)
HighSky.HORIZON_DEG = 2 -- dome starts this far above the horizontal
HighSky.BAND_DEG = 6
HighSky.TOP_DEG = 80 -- a single cap panel covers the rest
HighSky.SEGMENTS = 24 -- panels around the lowest band

export type Cell = {
	elev: number, -- degrees above horizontal (centre of the panel)
	az: number, -- degrees
	width: number, -- studs
	height: number, -- studs
	cap: boolean,
}

-- The panel layout (unit-independent maths in degrees, sizes in studs).
function HighSky.cells(): { Cell }
	local R = HighSky.DOME_RADIUS
	local out: { Cell } = {}
	local lo = HighSky.HORIZON_DEG
	local band = 0
	while lo < HighSky.TOP_DEG do
		local hi = math.min(lo + HighSky.BAND_DEG, HighSky.TOP_DEG)
		local mid = (lo + hi) / 2
		local n = math.max(4, math.ceil(HighSky.SEGMENTS * math.cos(math.rad(mid))))
		-- Panels are tangent at their centre, so size them for the widest (lowest) edge
		-- plus a little overlap so there are no gaps.
		local width = 2 * R * math.cos(math.rad(lo)) * math.sin(math.pi / n) * 1.12
		local height = 2 * R * math.sin(math.rad(hi - lo) / 2) * 1.15
		-- stagger alternate bands so the seams do not line up
		local shift = if band % 2 == 0 then 0 else 0.5
		for i = 0, n - 1 do
			table.insert(out, { elev = mid, az = (i + shift) * 360 / n, width = width, height = height, cap = false })
		end
		band += 1
		lo = hi
	end
	local capHalf = R * math.tan(math.rad(90 - HighSky.TOP_DEG)) * 1.1
	table.insert(out, { elev = 90, az = 0, width = capHalf * 2, height = capHalf * 2, cap = true })
	return out
end

-- Unit direction (x, y, z) of a sky position. Azimuth 0 is -Z (Roblox "forward").
function HighSky.direction(elevDeg: number, azDeg: number): (number, number, number)
	local e, a = math.rad(elevDeg), math.rad(azDeg)
	return math.cos(e) * math.sin(a), math.sin(e), -math.cos(e) * math.cos(a)
end

-- Opacity (0 clear .. 1 solid) of a panel at elevDeg, sunAngleDeg away from the sun.
function HighSky.panelAlpha(f: number, day: number, elevDeg: number, sunAngleDeg: number): number
	if f <= 0 or day <= 0 then
		return 0
	end
	-- lighter near the horizon, darkest overhead
	local height = 0.35 + 0.65 * smooth((elevDeg - HighSky.HORIZON_DEG) / 35)
	-- clear around the sun so it still shows, fading into a glow
	local sun = smooth((sunAngleDeg - 6) / 24)
	return math.clamp(f * day * height * sun * 0.97, 0, 0.97)
end

-- Panel colour: deep blue low down, almost black overhead (RGB 0-255).
function HighSky.panelColor(elevDeg: number): { number }
	return HighSky.mix({ 22, 40, 92 }, { 2, 3, 12 }, smooth((elevDeg - HighSky.HORIZON_DEG) / 40))
end

-- Stars appear only when the sky is properly dark (above about 50,000 ft).
function HighSky.starAlpha(f: number, day: number): number
	return smooth((f - 0.6) / 0.3) * day
end

-- A fixed, deterministic star field: n unit directions above 6 degrees elevation, with
-- a brightness 0.4..1 for each.
function HighSky.stars(n: number): { { number } }
	local out = {}
	local seed = 12345
	local function rnd(): number
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed / 2147483648
	end
	while #out < n do
		local y = rnd()
		local a = rnd() * math.pi * 2
		local r = math.sqrt(1 - y * y)
		if y > math.sin(math.rad(6)) then
			table.insert(out, { r * math.sin(a), y, -r * math.cos(a), 0.4 + 0.6 * rnd() })
		end
	end
	return out
end

return HighSky
