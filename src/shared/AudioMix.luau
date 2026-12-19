--!strict
-- Pure audio mixing: turns a snapshot of the aircraft's state into loop levels and
-- one-shot events. No Roblox instances here, so the offline tests can run it.
--
-- A snapshot (built by the client's SoundController from the flight model) has:
--   n1 (average engine N1, percent), anyStarting, reverser (0..1), throttle (0..1),
--   ias, gs (knots), onGround, gearExt (0..1), flapPos (notch, 1 = up), speedbrake (0..1),
--   stallWarning, raFt, vsFpm, crashed, touchdownCount, touchdownVsFpm,
--   impactCount, impactDv (m/s), detachedCount, time (s),
--   stall (wing actually stalled), terrainAheadSec (seconds until the flight path meets
--   the ground, math.huge when clear), altFt, rotateKts, bank (degrees),
--   fire, overspeed, warnCount and cautionCount (master warning / caution items),
--   autopilot (autoland or auto refill engaged), and optionally masterWarningOn and
--   fireBellOn (set from AudioMix.alerts, which knows what the pilot has silenced)
--
-- loops() returns, per looping slot, { level = 0..1, effect = 0..1 }: level scales the
-- slot's volume and effect picks the pitch between pitchMin and pitchMax.
-- events() returns a list of { slot = name, gain = 0..1 } one-shots to play this frame.

local AudioMix = {}

local function clamp01(x: number): number
	return math.clamp(x, 0, 1)
end

-- "1234", 1234 or "rbxassetid://1234" -> "rbxassetid://1234"; anything else -> nil.
function AudioMix.assetUrl(id: any): string?
	if type(id) == "number" then
		if id > 0 and id == math.floor(id) then
			return "rbxassetid://" .. string.format("%d", id)
		end
		return nil
	end
	if type(id) ~= "string" then
		return nil
	end
	local s = string.gsub(id, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	if string.match(s, "^rbxasset://sounds/[%w%s_%-%.]+$") then
		return s -- a sound that ships with the Roblox client
	end
	local digits = string.match(s, "^rbxassetid://(%d+)$") or string.match(s, "^(%d+)$")
	if digits and tonumber(digits) and (tonumber(digits) :: number) > 0 then
		return "rbxassetid://" .. digits
	end
	return nil
end

-- A slot's id can be one ID or a list of candidates (first one that loads wins).
function AudioMix.assetUrls(id: any): { string }
	local out = {}
	if type(id) == "table" then
		for _, v in id do
			local u = AudioMix.assetUrl(v)
			if u and not table.find(out, u) then
				table.insert(out, u)
			end
		end
	else
		local u = AudioMix.assetUrl(id)
		if u then
			table.insert(out, u)
		end
	end
	return out
end

function AudioMix.profileFor(audioCfg: any, aircraftId: string?, aircraftCfg: any?): any
	local name = (aircraftId and audioCfg.aircraftProfile[aircraftId]) or (aircraftCfg and aircraftCfg.soundProfile)
	name = (audioCfg.profileAliases and audioCfg.profileAliases[name]) or name
	local base = audioCfg.profiles[name] or audioCfg.profiles[audioCfg.defaultProfile]
	local out = table.clone(base)
	out.name = if audioCfg.profiles[name] then name else audioCfg.defaultProfile
	out.pitch = (base.pitch or 1) * ((aircraftId and audioCfg.aircraftPitch and audioCfg.aircraftPitch[aircraftId]) or 1)
	return out
end

-- Every looping slot an engine profile can drive.
function AudioMix.engineSlots(profile: any): { string }
	local slots = { profile.whine, profile.rumble }
	for _, l in profile.extra or {} do
		table.insert(slots, l.slot)
	end
	return slots
end

function AudioMix.loops(snap: any, prev: any?, dt: number, profile: any, mix: any): { [string]: { level: number, effect: number } }
	local out: { [string]: { level: number, effect: number, pitchMul: number? } } = {}
	local function set(slot: string, level: number, effect: number, pitchMul: number?)
		out[slot] = { level = clamp01(level), effect = clamp01(effect), pitchMul = pitchMul }
	end
	-- Silence every loop once the aircraft is destroyed; one-shots carry the crash.
	if snap.crashed then
		for _, slot in AudioMix.engineSlots(profile) do
			set(slot, 0, 0)
		end
		for _, slot in { "wind", "runwayRoll", "gearMotor", "flapMotor", "stallWarning", "stickShaker", "gearWarning", "cockpitAmbience", "fireBell", "overspeedClacker", "masterWarning" } do
			set(slot, 0, 0)
		end
		return out
	end

	-- Engines: the whine follows N1 (pitch and level), the rumble follows thrust, so the
	-- engines are quiet at idle and loud at full power.
	local n = clamp01(snap.n1 / 100)
	local fadeIn = clamp01(n / 0.15) -- spooling up from zero fades in
	local pm = profile.pitch or 1
	local whine = fadeIn * (0.15 + 0.85 * n ^ 1.3)
	set(profile.whine, whine * (profile.whineGain or 1), n, pm)
	local thrust = clamp01((n - 0.2) / 0.8)
	local rumble = 0.1 * clamp01(n / 0.2) + 0.9 * thrust ^ 1.5 + 0.4 * snap.reverser * fadeIn
	set(profile.rumble, rumble * (profile.rumbleGain or 1), thrust, pm)
	for _, l in profile.extra or {} do
		local level, effect = whine, n
		if l.follow == "thrust" then
			level, effect = rumble, thrust
		elseif l.follow == "afterburner" then
			level, effect = clamp01(snap.afterburner or 0), clamp01(snap.afterburner or 0)
		end
		set(l.slot, level * (l.gain or 1), effect, pm)
	end

	-- Wind grows with the square of airspeed; gear and speedbrake add buffet.
	local s = math.max(0, snap.ias) / mix.windFullKts
	local buffet = 1 + 0.3 * snap.gearExt + 0.3 * snap.speedbrake
	set("wind", math.min(1.2, s) ^ 2 * buffet, s)

	-- Runway roll while the wheels are on the ground.
	local g = if snap.onGround then clamp01(snap.gs / mix.rollFullKts) else 0
	set("runwayRoll", if snap.onGround and snap.gs > 2 then 0.2 + 0.8 * g else 0, g)

	-- Gear and flap motors run while their positions are moving.
	local gearMoving = prev ~= nil and dt > 0 and math.abs(snap.gearExt - prev.gearExt) / dt > 1e-3
	local flapMoving = prev ~= nil and dt > 0 and math.abs(snap.flapPos - prev.flapPos) / dt > 1e-3
	set("gearMotor", if gearMoving then 1 else 0, 0.5)
	set("flapMotor", if flapMoving then 1 else 0, 0.5)

	-- Warnings. Like a real airliner: the stick shaker IS the stall warning (it starts a
	-- few degrees before the stall), and the stall "cricket" joins it once the wing stalls.
	local airborne = not snap.onGround
	set("stickShaker", if airborne and (snap.stallWarning or snap.stall) then 1 else 0, 0.5)
	set("stallWarning", if airborne and snap.stall then 1 else 0, 0.5)
	local lowAndSlow = airborne
		and snap.raFt < mix.gearWarningFt
		and snap.gearExt < 0.99
		and (snap.throttle < mix.gearWarningThrottle or snap.flapPos >= mix.gearWarningFlap - 0.05)
	set("gearWarning", if lowAndSlow then 1 else 0, 0.5)
	set("cockpitAmbience", 1, 0.5)
	local bell = if snap.fireBellOn ~= nil then snap.fireBellOn else snap.fire
	set("fireBell", if bell then 1 else 0, 0.5)
	set("overspeedClacker", if snap.overspeed then 1 else 0, 0.5)
	set("masterWarning", if snap.masterWarningOn then 1 else 0, 0.5)
	return out
end

-- Master warning and fire bell: like the real flashing MASTER WARNING light, each keeps
-- sounding until the pilot silences it (AudioMix.silence), and starts again only when
-- something new goes wrong. `memo` keeps what was silenced; pass the same table each frame.
-- Returns { warning = bool, fireBell = bool, newWarning = bool (just started) }.
function AudioMix.alerts(snap: any, memo: any): { warning: boolean, fireBell: boolean, newWarning: boolean }
	local count = snap.warnCount or 0
	memo.warnAck = memo.warnAck or 0
	if count < memo.warnAck then
		memo.warnAck = count -- something was repaired: a fresh failure warns again
	end
	if not snap.fire then
		memo.fireAck = false
	end
	local live = not snap.crashed
	local warning = live and count > memo.warnAck
	local bell = live and snap.fire == true and not memo.fireAck
	local newWarning = (warning and not memo.warnWasOn) or (bell and not memo.bellWasOn)
	memo.warnWasOn, memo.bellWasOn = warning, bell
	return { warning = warning, fireBell = bell, newWarning = newWarning }
end

-- The pilot pushes the flashing light: silence the master warning and the fire bell.
-- (The stick shaker, overspeed clacker, gear horn and GPWS can't be silenced, as in a
-- real cockpit: fix the problem instead.) Returns true if anything was sounding.
function AudioMix.silence(snap: any, memo: any): boolean
	local was = memo.warnWasOn or memo.bellWasOn
	memo.warnAck = math.max(memo.warnAck or 0, snap.warnCount or 0)
	memo.fireAck = snap.fire == true
	memo.warnWasOn, memo.bellWasOn = false, false
	return was == true
end

-- Wind shear "F-factor", as a real reactive windshear computer works it out: how fast
-- the wind is robbing the aircraft of energy. F = (rate of tailwind increase) / g -
-- (vertical wind) / airspeed. Positive is a performance-decreasing shear (a growing
-- tailwind or a downdraft); a real system warns at about 0.1 to 0.15.
-- `tailNow` / `tailPrev`: tailwind along the flight path (m/s) now and `dt` s ago;
-- `upMps`: vertical wind (up positive); `airspeedMps`: true airspeed.
function AudioMix.shearFactor(tailPrev: number, tailNow: number, dt: number, upMps: number, airspeedMps: number): number
	if dt <= 0 or airspeedMps < 20 then
		return 0
	end
	return (tailNow - tailPrev) / dt / 9.81 - upMps / airspeedMps
end

-- Smooth the raw F-factor (a real system filters over a few seconds so a single gust
-- doesn't warn). `tau`: seconds.
function AudioMix.smoothShear(prev: number, raw: number, dt: number, tau: number): number
	local k = 1 - math.exp(-dt / math.max(tau, 1e-3))
	return prev + (raw - prev) * k
end

-- Ground proximity warning: the most urgent callout for this moment, or nil.
-- Order of priority: windshear, pull up, terrain, stall, sink rate, don't sink, too low
-- terrain, too low gear, too low flaps, caution terrain, bank angle, overspeed.
-- `memo` (optional, from AudioMix.events) knows whether we're still climbing out after
-- takeoff, which "don't sink" needs.
function AudioMix.gpws(snap: any, mix: any, memo: any?): string?
	if snap.crashed or snap.onGround then
		return nil
	end
	local ra = snap.raFt
	local sink = math.max(0, -snap.vsFpm)
	local landingConfig = snap.gearExt >= 0.99 and snap.flapPos >= mix.gearWarningFlap - 0.05
	local ahead = snap.terrainAheadSec or math.huge
	local inBand = ra >= mix.gpwsMinFt
	-- Time until the ground below at the current sink rate.
	local belowSec = if sink > 1 then ra / sink * 60 else math.huge
	local limit = mix.sinkRateBaseFpm + mix.sinkRatePerFt * ra
	local excessiveSink = inBand and ra <= mix.gpwsMaxFt and sink > limit
	-- A normal approach in landing configuration flies at the runway on purpose, so the
	-- look-ahead check only counts when the aircraft is not set up to land.
	local aheadCounts = inBand and not landingConfig

	-- Reactive windshear: top priority, below 1,500 ft, as on a real airliner.
	if (snap.shearF or 0) > (mix.windshearF or math.huge) and ra < (mix.windshearBelowFt or 1500) and ra >= 10 then
		return "calloutWindshear"
	end
	if (excessiveSink and (sink > limit * mix.pullUpSinkFactor or belowSec < mix.pullUpBelowSec))
		or (aheadCounts and ahead < mix.pullUpAheadSec)
	then
		return "calloutPullUp"
	end
	if aheadCounts and ahead < mix.terrainAheadSec then
		return "calloutTerrain"
	end
	if snap.stall then
		return "calloutStall"
	end
	if excessiveSink then
		return "calloutSinkRate"
	end
	-- Losing height while climbing out after takeoff.
	if memo and memo.climbOut and inBand and snap.vsFpm < -(mix.dontSinkFpm or 200) then
		return "calloutDontSink"
	end
	if inBand and ra < mix.tooLowGearFt and snap.gearExt < 0.99 and snap.vsFpm < 0 and not (memo and memo.climbOut) then
		-- Fast and low with the gear up is "too low, terrain"; slow is "too low, gear".
		if (snap.ias or 0) > (mix.tooLowTerrainKts or math.huge) then
			return "calloutTooLowTerrain"
		end
		return "calloutTooLowGear"
	end
	-- Gear down for landing but the flaps still fully up.
	if inBand and ra < (mix.tooLowFlapsFt or 0) and snap.gearExt >= 0.99 and snap.flapPos <= 1.05 and snap.vsFpm < 0
		and not (memo and memo.climbOut)
	then
		return "calloutTooLowFlaps"
	end
	-- The early terrain alert (amber): ground ahead, but not yet a "terrain" warning.
	if aheadCounts and ahead < (mix.cautionTerrainSec or 0) then
		return "calloutCautionTerrain"
	end
	if ra >= 30 and math.abs(snap.bank or 0) > mix.bankAngleDeg then
		return "calloutBankAngle"
	end
	if snap.overspeed then
		return "calloutOverspeed"
	end
	return nil
end

-- `memo` keeps cooldowns between frames; pass the same table every call.
-- `sounds` (AudioConfig.sounds) supplies each callout's repeatEvery; optional.
function AudioMix.events(snap: any, prev: any?, mix: any, memo: any, sounds: any?): { { slot: string, gain: number } }
	local out = {}
	if not prev then
		return out
	end
	local function play(slot: string, gain: number)
		table.insert(out, { slot = slot, gain = clamp01(gain) })
	end

	if snap.anyStarting and not prev.anyStarting then
		play("engineStart", 1)
	end

	-- Gear locks when it reaches fully up or fully down.
	if (snap.gearExt >= 1 and prev.gearExt < 1) or (snap.gearExt <= 0 and prev.gearExt > 0) then
		play("gearLock", 1)
	end

	if snap.touchdownCount > prev.touchdownCount then
		local sink = math.max(0, -snap.touchdownVsFpm)
		play("touchdown", 0.3 + 0.7 * clamp01(sink / mix.firmLandingFpm))
		if snap.gs >= mix.squealMinKts then
			play("tyreSqueal", 0.5 + 0.5 * clamp01(snap.gs / 160))
		end
	end

	local lastImpact = memo.lastImpactTime or -math.huge
	if snap.impactCount > prev.impactCount and snap.time - lastImpact >= mix.impactCooldown then
		local dv = snap.impactDv
		if dv >= mix.impactHeavyDv then
			memo.lastImpactTime = snap.time
			play("impactHeavy", 0.6 + 0.4 * clamp01((dv - mix.impactHeavyDv) / mix.impactHeavyDv))
		elseif dv >= mix.impactLightDv then
			memo.lastImpactTime = snap.time
			play("impactLight", 0.4 + 0.6 * clamp01((dv - mix.impactLightDv) / (mix.impactHeavyDv - mix.impactLightDv)))
		end
	end

	if snap.detachedCount > prev.detachedCount and not snap.crashed then
		play("impactHeavy", 1)
	end

	-- The autopilot disconnect wail when autoland / auto refill lets go.
	if prev.autopilot and not snap.autopilot and not snap.crashed then
		play("autopilotDisconnect", 1)
	end

	-- Climb-out after takeoff (for "don't sink"): from lift-off until the first climb past
	-- dontSinkUntilFt, or until the gear and flaps come down for a landing.
	if prev.onGround and not snap.onGround and snap.throttle >= mix.takeoffMinThrottle then
		memo.climbOut = true
	elseif snap.onGround or snap.raFt > (mix.dontSinkUntilFt or 1500) then
		memo.climbOut = false
	end
	if snap.crashed and not prev.crashed then
		play("crash", 1)
	end

	-- Master caution: a single chime when something new goes wrong. (The master warning
	-- is a loop that runs until silenced; see AudioMix.alerts.) A new warning item already
	-- sounds the warning, so it doesn't chime as well.
	if not snap.crashed then
		if (snap.cautionCount or 0) > (prev.cautionCount or 0) and (snap.warnCount or 0) <= (prev.warnCount or 0) then
			play("masterCaution", 1)
		end
	end

	-- Voice callouts repeat while their condition lasts; a change of callout plays at once.
	local callout = AudioMix.gpws(snap, mix, memo)
	if callout then
		local every = (sounds and sounds[callout] and sounds[callout].repeatEvery) or 2.5
		local since = snap.time - (memo.lastCalloutTime or -math.huge)
		-- A new callout waits at least 1 s so flickering conditions don't stutter.
		if (callout ~= memo.lastCallout and since >= 1) or since >= every then
			memo.lastCallout = callout
			memo.lastCalloutTime = snap.time
			play(callout, 1)
		end
	else
		memo.lastCallout = nil
	end

	-- Normal callouts give way to a warning this frame.
	if not callout then
		local airborne = not snap.onGround
		-- Takeoff roll
		if snap.onGround and prev.onGround and snap.throttle >= mix.takeoffMinThrottle then
			if prev.ias < 80 and snap.ias >= 80 then
				play("calloutEightyKnots", 1)
			elseif snap.rotateKts and prev.ias < snap.rotateKts and snap.ias >= snap.rotateKts then
				play("calloutRotate", 1)
			end
		end
		-- Radio altitude on approach (descending with the gear or flaps out): the lowest
		-- height crossed this frame. The decision height is called "minimums".
		local approach = snap.gearExt >= 0.99 or snap.flapPos > 1.05
		if airborne and approach and snap.vsFpm < 0 then
			local crossed = nil
			for _, h in mix.altitudeCallouts do
				if prev.raFt > h and snap.raFt <= h then
					crossed = h
				end
			end
			if crossed then
				play(if crossed == mix.minimumsFt then "calloutMinimums" else "calloutAlt" .. tostring(crossed), 1)
			end
		end
	end

	-- Cabin chime through 10,000 ft either way.
	if snap.altFt and prev.altFt and not snap.onGround then
		local c = mix.chimeAltFt
		if (prev.altFt < c and snap.altFt >= c) or (prev.altFt > c and snap.altFt <= c) then
			play("cabinChime", 1)
		end
	end
	return out
end

-- Background ATC ----------------------------------------------------------------------
-- Seconds of quiet after one exchange before the next (rand01: a 0..1 random number).
function AudioMix.atcDelay(rand01: number, mix: any): number
	return mix.atcMinGap + (mix.atcMaxGap - mix.atcMinGap) * clamp01(rand01)
end

local AIRLINES = { "Skyline", "Coastal", "Northwind", "Bluejay", "Summit", "Harbor", "Redtail", "Polar", "Meadow", "Falcon" }
local NUMBERS = { "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine" }
local FACILITIES = { "Approach", "Center", "Tower", "Departure" }

-- A short made-up exchange between a controller and another aircraft. Returns
-- { callsign, lines = { { who = "atc" | "pilot", text } x2 } }, well under 15 s of
-- speech. Some calls start with the pilot, some with the controller.
-- randInt(a, b) returns a whole number in a..b.
function AudioMix.atcExchange(randInt: (number, number) -> number): any
	local function digits(n: number): string
		local out = {}
		for i = 1, n do
			out[i] = NUMBERS[randInt(if i == 1 then 2 else 1, 10)]
		end
		return table.concat(out, " ")
	end
	local cs = AIRLINES[randInt(1, #AIRLINES)] .. " " .. digits(randInt(2, 3))
	if randInt(1, 4) == 1 then
		cs ..= " heavy"
	end
	local fac = FACILITIES[randInt(1, #FACILITIES)]
	local fl = NUMBERS[randInt(2, 4)] .. " " .. NUMBERS[randInt(1, 10)] .. " zero"
	local hdg = NUMBERS[randInt(1, 4)] .. " " .. NUMBERS[randInt(1, 10)] .. " zero"
	local alt = NUMBERS[randInt(4, 9)]
	local freq = "one two " .. NUMBERS[randInt(1, 10)] .. " point " .. NUMBERS[randInt(1, 10)]
	local rwy = NUMBERS[randInt(1, 4)] .. " " .. NUMBERS[randInt(1, 10)]
	local A, P = "atc", "pilot"
	local templates = {
		{ { A, cs .. ", climb and maintain flight level " .. fl .. "." }, { P, "Up to flight level " .. fl .. ", " .. cs .. "." } },
		{ { A, cs .. ", turn left heading " .. hdg .. "." }, { P, "Left heading " .. hdg .. ", " .. cs .. "." } },
		{ { A, cs .. ", turn right heading " .. hdg .. ", vectors for the approach." }, { P, "Right " .. hdg .. ", " .. cs .. "." } },
		{ { A, cs .. ", descend and maintain " .. alt .. " thousand." }, { P, "Down to " .. alt .. " thousand, " .. cs .. "." } },
		{ { A, cs .. ", contact " .. fac .. " " .. freq .. ". Good day." }, { P, freq .. ", " .. cs .. ", good day." } },
		{ { A, cs .. ", traffic two o'clock, five miles, opposite direction." }, { P, "Looking for the traffic, " .. cs .. "." } },
		{ { A, cs .. ", runway " .. rwy .. ", cleared to land, wind calm." }, { P, "Cleared to land " .. rwy .. ", " .. cs .. "." } },
		{ { A, cs .. ", reduce speed to two one zero knots." }, { P, "Two one zero knots, " .. cs .. "." } },
		{ { P, fac .. ", " .. cs .. ", with you at flight level " .. fl .. "." }, { A, cs .. ", " .. fac .. ", roger." } },
		{ { P, fac .. ", " .. cs .. ", request higher." }, { A, cs .. ", climb and maintain flight level " .. fl .. "." } },
		{ { P, "Tower, " .. cs .. ", holding short runway " .. rwy .. ", ready." }, { A, cs .. ", runway " .. rwy .. ", cleared for takeoff." } },
		{ { P, fac .. ", " .. cs .. ", request direct to the field." }, { A, cs .. ", proceed direct, descend at your discretion." } },
		{ { P, fac .. ", " .. cs .. ", we're getting some light chop up here." }, { A, cs .. ", roger, smoother rides reported lower." } },
		{ { P, fac .. ", " .. cs .. ", passing " .. alt .. " thousand for flight level " .. fl .. "." }, { A, cs .. ", " .. fac .. ", radar contact." } },
		{ { P, "Tower, " .. cs .. ", ten miles out, inbound for landing." }, { A, cs .. ", Tower, continue, number two following traffic." } },
		{ { P, fac .. ", " .. cs .. ", request descent." }, { A, cs .. ", descend and maintain " .. alt .. " thousand." } },
		{ { P, fac .. ", " .. cs .. ", request heading " .. hdg .. " for weather." }, { A, cs .. ", heading " .. hdg .. " approved, advise when clear." } },
		{ { P, "Ground, " .. cs .. ", at the gate, ready to taxi." }, { A, cs .. ", Ground, taxi to runway " .. rwy .. " via alpha." } },
		{ { P, fac .. ", " .. cs .. ", we have the traffic in sight." }, { A, cs .. ", thanks, maintain visual separation." } },
		{ { P, "Tower, " .. cs .. ", going around." }, { A, cs .. ", roger, fly runway heading, climb to three thousand." } },
		{ { P, fac .. ", " .. cs .. ", say again the frequency?" }, { A, cs .. ", contact Center " .. freq .. "." } },
		{ { P, fac .. ", " .. cs .. ", any reports of ice up here?" }, { A, cs .. ", negative, no reports." } },
	}
	local t = templates[randInt(1, #templates)]
	return {
		callsign = cs,
		lines = { { who = t[1][1], text = t[1][2] }, { who = t[2][1], text = t[2][2] } },
	}
end

-- Stable pick for a callsign, so the same flight keeps the same voice.
function AudioMix.voiceFor(name: string, choices: { string }): (string, number)
	local h = 0
	for i = 1, #name do
		h = (h * 31 + string.byte(name, i)) % 1000003
	end
	return choices[(h % #choices) + 1], (h % 7) / 6 -- voice, 0..1 for pitch
end

-- Pitch for a looping slot from its 0..1 effect.
function AudioMix.pitch(slotCfg: any, effect: number): number
	local lo = slotCfg.pitchMin or 1
	local hi = slotCfg.pitchMax or lo
	return lo + (hi - lo) * clamp01(effect)
end

return AudioMix
