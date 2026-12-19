--!nonstrict
local AudioConfig = require("../src/shared/AudioConfig")
local AudioMix = require("../src/shared/AudioMix")

local mix = AudioConfig.mix
local jet = AudioMix.profileFor(AudioConfig, "meridian200", nil)

local function snap(o)
	local s = {
		n1 = 0, anyStarting = false, reverser = 0, throttle = 0, ias = 0, gs = 0, onGround = true,
		gearExt = 1, flapPos = 1, speedbrake = 0, stallWarning = false, raFt = 0, vsFpm = 0,
		crashed = false, touchdownCount = 0, touchdownVsFpm = 0, impactCount = 0, impactDv = 0,
		detachedCount = 0, time = 0,
	}
	for k, v in o or {} do
		s[k] = v
	end
	return s
end

local function slots(events)
	local set = {}
	for _, e in events do
		set[e.slot] = e.gain
	end
	return set
end

return { name = "Audio", run = function(T)
	T.test("every sound slot has a valid shape", function()
		for slot, sc in AudioConfig.sounds do
			T.check(type(sc.id) == "string" or type(sc.id) == "number" or type(sc.id) == "table", slot .. " id type")
			if type(sc.id) == "table" then
				T.check(#AudioMix.assetUrls(sc.id) == #sc.id, slot .. ": every candidate id is valid")
			end
			T.check(type(sc.volume) == "number" and sc.volume >= 0, slot .. " volume")
			T.check(sc.group == "exterior" or sc.group == "cockpit", slot .. " group")
			if sc.looped then
				T.check(type(sc.pitchMin) == "number" and type(sc.pitchMax) == "number", slot .. " pitch range")
			end
		end
		for name, p in AudioConfig.profiles do
			for _, slot in AudioMix.engineSlots(p) do
				T.check(AudioConfig.sounds[slot] and AudioConfig.sounds[slot].looped, name .. " profile slot exists: " .. slot)
			end
		end
	end)
	T.test("asset ids: empty and junk are rejected, numbers are accepted", function()
		T.check(AudioMix.assetUrl("") == nil, "empty")
		T.check(AudioMix.assetUrl("   ") == nil, "blank")
		T.check(AudioMix.assetUrl("abc") == nil, "junk")
		T.check(AudioMix.assetUrl(0) == nil, "zero")
		T.check(AudioMix.assetUrl(nil) == nil, "nil")
		T.check(AudioMix.assetUrl("123") == "rbxassetid://123", "digits")
		T.check(AudioMix.assetUrl(" 123 ") == "rbxassetid://123", "padded")
		T.check(AudioMix.assetUrl(123) == "rbxassetid://123", "number")
		T.check(AudioMix.assetUrl("rbxassetid://456") == "rbxassetid://456", "full url")
		T.check(AudioMix.assetUrl("rbxasset://sounds/electronicpingshort.wav") ~= nil, "built-in sound")
		local list = AudioMix.assetUrls({ "1", "", "junk", 2, "1" })
		T.check(#list == 2 and list[1] == "rbxassetid://1" and list[2] == "rbxassetid://2", "candidate list")
		T.check(#AudioMix.assetUrls("") == 0, "empty list")
	end)
	T.test("engine sounds: every plane has its own type and pitch", function()
		T.check(jet.whine == "jetWhine", "airliner")
		T.check(AudioMix.profileFor(AudioConfig, "kestrel72", nil).whine == "propDrone", "Kestrel 72 is a turboprop")
		T.check(AudioMix.profileFor(AudioConfig, "unknown", nil).whine == "jetWhine", "default")
		T.check(AudioMix.profileFor(AudioConfig, "unknown", { soundProfile = "prop" }).name == "turboprop", "old config names still work")
		local Registry = require("../src/shared/AircraftRegistry")
		local seen = {}
		for id in Registry.types do
			local name = AudioConfig.aircraftProfile[id]
			T.check(name ~= nil and AudioConfig.profiles[name] ~= nil, id .. " has an engine sound type")
			local p = AudioMix.profileFor(AudioConfig, id, nil)
			local key = p.name .. string.format("@%.3f", p.pitch)
			T.check(seen[key] == nil, id .. " sounds the same as " .. tostring(seen[key]))
			seen[key] = id
		end
		T.check(AudioConfig.aircraftProfile.arrowstar == "supersonic", "Concorde-style")
		T.check(AudioConfig.aircraftProfile.sprite == "stunt" and AudioConfig.aircraftProfile.bumble == "radial", "stunt and vintage")
	end)
	T.test("afterburner roar only when the afterburners are lit; per-plane pitch", function()
		local ss = AudioMix.profileFor(AudioConfig, "arrowstar", nil)
		local off = AudioMix.loops(snap({ n1 = 100 }), nil, 0.1, ss, mix)
		local on = AudioMix.loops(snap({ n1 = 100, afterburner = 1 }), nil, 0.1, ss, mix)
		T.check(off.afterburner.level == 0 and on.afterburner.level == 1, "afterburner")
		T.check(on.jetRoar.level > 0.8, "turbojet roar")
		local heavy = AudioMix.loops(snap({ n1 = 60 }), nil, 0.1, AudioMix.profileFor(AudioConfig, "atlas400", nil), mix)
		local biz = AudioMix.loops(snap({ n1 = 60 }), nil, 0.1, AudioMix.profileFor(AudioConfig, "silverline8", nil), mix)
		T.check(heavy.jetWhine.pitchMul < 1 and biz.jetWhine.pitchMul > 1, "jumbo deeper, bizjet higher")
		local crashed = AudioMix.loops(snap({ n1 = 100, afterburner = 1, crashed = true }), nil, 0.1, ss, mix)
		T.check(crashed.afterburner.level == 0 and crashed.jetRoar.level == 0, "silent after a crash")
	end)
	T.test("engine whine rises in pitch and level with N1; silent when off", function()
		local off = AudioMix.loops(snap({ n1 = 0 }), nil, 0.1, jet, mix)
		local idle = AudioMix.loops(snap({ n1 = 22 }), nil, 0.1, jet, mix)
		local full = AudioMix.loops(snap({ n1 = 100 }), nil, 0.1, jet, mix)
		T.near(off.jetWhine.level, 0, 1e-6, "off")
		T.check(idle.jetWhine.level > 0.2, "idle audible")
		T.check(full.jetWhine.level > idle.jetWhine.level, "louder at full")
		T.check(full.jetWhine.effect > idle.jetWhine.effect, "higher pitch at full")
		T.check(full.jetRumble.level > 3 * idle.jetRumble.level, "rumble follows thrust")
	end)
	T.test("wind grows with airspeed, runway roll only on the ground", function()
		local slow = AudioMix.loops(snap({ ias = 60, onGround = false }), nil, 0.1, jet, mix)
		local fast = AudioMix.loops(snap({ ias = 250, onGround = false }), nil, 0.1, jet, mix)
		T.check(fast.wind.level > 4 * slow.wind.level, "wind")
		T.near(fast.runwayRoll.level, 0, 1e-6, "no roll in the air")
		local roll = AudioMix.loops(snap({ gs = 120, onGround = true }), nil, 0.1, jet, mix)
		T.check(roll.runwayRoll.level > 0.5, "roll on runway")
	end)
	T.test("gear and flap motors run only while moving", function()
		local a = snap({ gearExt = 0.5, flapPos = 2 })
		local moving = AudioMix.loops(snap({ gearExt = 0.52, flapPos = 2.02 }), a, 0.1, jet, mix)
		local still = AudioMix.loops(a, a, 0.1, jet, mix)
		T.check(moving.gearMotor.level == 1 and moving.flapMotor.level == 1, "moving")
		T.check(still.gearMotor.level == 0 and still.flapMotor.level == 0, "still")
	end)
	T.test("warnings: stick shaker in the air, gear horn low with gear up", function()
		local stall = AudioMix.loops(snap({ onGround = false, stallWarning = true, raFt = 3000 }), nil, 0.1, jet, mix)
		T.check(stall.stickShaker.level == 1, "stall")
		local gnd = AudioMix.loops(snap({ onGround = true, stallWarning = true, stall = true }), nil, 0.1, jet, mix)
		T.check(gnd.stickShaker.level == 0 and gnd.stallWarning.level == 0, "no stall warning on the ground")
		local gearUp = AudioMix.loops(snap({ onGround = false, gearExt = 0, raFt = 600, throttle = 0.1 }), nil, 0.1, jet, mix)
		T.check(gearUp.gearWarning.level == 1, "gear horn")
		local gearDown = AudioMix.loops(snap({ onGround = false, gearExt = 1, raFt = 600, throttle = 0.1 }), nil, 0.1, jet, mix)
		T.check(gearDown.gearWarning.level == 0, "gear down: quiet")
		local climbing = AudioMix.loops(snap({ onGround = false, gearExt = 0, raFt = 600, throttle = 0.9 }), nil, 0.1, jet, mix)
		T.check(climbing.gearWarning.level == 0, "climb power: quiet")
	end)
	T.test("touchdown: thump scales with sink rate, squeal needs speed", function()
		local prev = snap({ onGround = false })
		local soft = slots(AudioMix.events(snap({ touchdownCount = 1, touchdownVsFpm = -100, gs = 135 }), prev, mix, {}))
		local hard = slots(AudioMix.events(snap({ touchdownCount = 1, touchdownVsFpm = -900, gs = 135 }), prev, mix, {}))
		T.check(soft.touchdown and hard.touchdown and hard.touchdown > soft.touchdown, "thump")
		T.check(soft.tyreSqueal ~= nil, "squeal at speed")
		local taxi = slots(AudioMix.events(snap({ touchdownCount = 1, gs = 10 }), prev, mix, {}))
		T.check(taxi.tyreSqueal == nil, "no squeal when slow")
	end)
	T.test("impacts, part loss and crash produce one-shots with a cooldown", function()
		local memo = {}
		local prev = snap({ time = 1 })
		local light = slots(AudioMix.events(snap({ impactCount = 1, impactDv = 7, time = 1 }), prev, mix, memo))
		T.check(light.impactLight ~= nil, "light")
		local again = slots(AudioMix.events(snap({ impactCount = 2, impactDv = 30, time = 1.1 }), snap({ impactCount = 1, time = 1 }), mix, memo))
		T.check(again.impactHeavy == nil, "cooldown")
		local heavy = slots(AudioMix.events(snap({ impactCount = 3, impactDv = 30, time = 2 }), snap({ impactCount = 2, time = 1.9 }), mix, memo))
		T.check(heavy.impactHeavy ~= nil, "heavy")
		local crash = slots(AudioMix.events(snap({ crashed = true, detachedCount = 3 }), snap(), mix, {}))
		T.check(crash.crash ~= nil, "crash")
		local loops = AudioMix.loops(snap({ crashed = true, n1 = 90, ias = 200 }), nil, 0.1, jet, mix)
		T.check(loops.jetWhine.level == 0 and loops.wind.level == 0, "loops silent after crash")
	end)
	T.test("engine start and gear lock one-shots", function()
		local ev = slots(AudioMix.events(snap({ anyStarting = true }), snap(), mix, {}))
		T.check(ev.engineStart ~= nil, "start")
		local up = slots(AudioMix.events(snap({ gearExt = 0 }), snap({ gearExt = 0.05 }), mix, {}))
		T.check(up.gearLock ~= nil, "locked up")
		local none = slots(AudioMix.events(snap(), nil, mix, {}))
		T.check(next(none) == nil, "no events on the first frame")
	end)
	T.test("stall: stick shaker when about to stall (like a real airliner), + cricket + voice when stalled", function()
		local near = AudioMix.loops(snap({ onGround = false, raFt = 3000, stallWarning = true }), nil, 0.1, jet, mix)
		T.check(near.stickShaker.level == 1 and near.stallWarning.level == 0, "about to stall: shaker only")
		local stalled = AudioMix.loops(snap({ onGround = false, raFt = 3000, stallWarning = true, stall = true }), nil, 0.1, jet, mix)
		T.check(stalled.stallWarning.level == 1 and stalled.stickShaker.level == 1, "stalled")
		T.check(AudioMix.gpws(snap({ onGround = false, raFt = 3000, stall = true }), mix) == "calloutStall", "stall callout")
		T.check(AudioMix.gpws(snap({ onGround = false, raFt = 3000, stallWarning = true }), mix) == nil, "no voice before the stall")
	end)
	T.test("GPWS: quiet in normal flight, on the ground and on a normal approach", function()
		T.check(AudioMix.gpws(snap({ onGround = false, raFt = 8000, vsFpm = 0, gearExt = 0 }), mix) == nil, "cruise")
		T.check(AudioMix.gpws(snap({ onGround = true, raFt = 0, vsFpm = -3000 }), mix) == nil, "ground")
		-- 3 degree approach, gear down, landing flaps, runway straight ahead in 15 s
		local approach = snap({ onGround = false, raFt = 400, vsFpm = -750, gearExt = 1, flapPos = 5, terrainAheadSec = 15 })
		T.check(AudioMix.gpws(approach, mix) == nil, "approach")
		T.check(AudioMix.gpws(snap({ onGround = false, raFt = 30, vsFpm = -600, gearExt = 0, terrainAheadSec = 1 }), mix) == nil, "below the minimum height")
	end)
	T.test("GPWS: terrain ahead, pull up, sink rate and too low gear", function()
		local base = { onGround = false, gearExt = 0, flapPos = 1, throttle = 0.8 }
		local function g(o)
			local t = table.clone(base)
			for k, v in o do
				t[k] = v
			end
			return AudioMix.gpws(snap(t), mix)
		end
		T.check(g({ raFt = 1500, vsFpm = 0, terrainAheadSec = 20 }) == "calloutTerrain", "terrain ahead")
		T.check(g({ raFt = 1500, vsFpm = 0, terrainAheadSec = 8 }) == "calloutPullUp", "pull up ahead")
		T.check(g({ raFt = 2000, vsFpm = -2400, gearExt = 1 }) == "calloutSinkRate", "sink rate")
		T.check(g({ raFt = 1000, vsFpm = -6000, gearExt = 1 }) == "calloutPullUp", "pull up, diving")
		T.check(g({ raFt = 400, vsFpm = -500 }) == "calloutTooLowGear", "too low gear")
		T.check(g({ raFt = 400, vsFpm = -500, gearExt = 1 }) == nil, "gear down")
	end)
	T.test("callouts repeat at their interval and switch when the danger changes", function()
		local memo = {}
		local sounds = AudioConfig.sounds
		local function at(time, o)
			local t = { onGround = false, gearExt = 0, raFt = 1500, vsFpm = 0, time = time }
			for k, v in o do
				t[k] = v
			end
			return slots(AudioMix.events(snap(t), snap({ time = time - 0.1, onGround = false, gearExt = 0 }), mix, memo, sounds))
		end
		T.check(at(10, { terrainAheadSec = 20 }).calloutTerrain ~= nil, "first")
		T.check(at(10.5, { terrainAheadSec = 18 }).calloutTerrain == nil, "not yet")
		T.check(at(10 + sounds.calloutTerrain.repeatEvery, { terrainAheadSec = 15 }).calloutTerrain ~= nil, "repeat")
		T.check(at(13.6, { terrainAheadSec = 6 }).calloutPullUp ~= nil, "switches to pull up")
		T.check(next(at(20, {})) == nil, "clear: silent")
	end)
	T.test("every callout slot has text for text-to-speech", function()
		for slot, sc in AudioConfig.sounds do
			if string.sub(slot, 1, 7) == "callout" then
				T.check(type(sc.text) == "string" and #sc.text > 0, slot)
				T.check(sc.looped == false and sc.group == "cockpit", slot .. " shape")
			end
		end
	end)
	T.test("takeoff callouts: eighty knots, then rotate", function()
		local function ev(prevIas, ias)
			return slots(AudioMix.events(
				snap({ onGround = true, throttle = 0.9, ias = ias, rotateKts = 140 }),
				snap({ onGround = true, throttle = 0.9, ias = prevIas, rotateKts = 140 }), mix, {}, AudioConfig.sounds))
		end
		T.check(ev(79, 81).calloutEightyKnots ~= nil, "eighty")
		T.check(ev(139, 141).calloutRotate ~= nil, "rotate")
		T.check(next(ev(100, 102)) == nil, "nothing in between")
		local landing = slots(AudioMix.events(snap({ onGround = true, throttle = 0, ias = 79 }), snap({ onGround = true, throttle = 0, ias = 81 }), mix, {}))
		T.check(landing.calloutEightyKnots == nil, "not when slowing after landing")
	end)
	T.test("altitude callouts on approach, lowest height crossed only", function()
		local function ev(prevRa, ra, gear)
			return slots(AudioMix.events(
				snap({ onGround = false, raFt = ra, vsFpm = -700, gearExt = gear or 1, flapPos = 5 }),
				snap({ onGround = false, raFt = prevRa, vsFpm = -700, gearExt = gear or 1, flapPos = 5 }), mix, {}, AudioConfig.sounds))
		end
		T.check(ev(1010, 990).calloutAlt1000 ~= nil, "1000")
		T.check(ev(52, 38).calloutAlt40 ~= nil and ev(52, 38).calloutAlt50 == nil, "lowest only")
		T.check(next(ev(800, 780)) == nil, "between callouts")
		for _, h in mix.altitudeCallouts do
			T.check(AudioConfig.sounds[if h == mix.minimumsFt then "calloutMinimums" else "calloutAlt" .. h] ~= nil, "slot for " .. h)
		end
	end)
	T.test("cabin chime through 10,000 ft", function()
		local up = slots(AudioMix.events(snap({ onGround = false, raFt = 9000, altFt = 10010 }), snap({ onGround = false, raFt = 9000, altFt = 9990 }), mix, {}))
		local down = slots(AudioMix.events(snap({ onGround = false, raFt = 9000, altFt = 9990 }), snap({ onGround = false, raFt = 9000, altFt = 10010 }), mix, {}))
		T.check(up.cabinChime and down.cabinChime, "both ways")
	end)
	T.test("ATC chatter: frequent but not constant, two-voice exchanges", function()
		T.check(AudioMix.atcDelay(0, mix) == 5 and AudioMix.atcDelay(1, mix) == 35, "random 5 to 35 s between exchanges")
		T.check(mix.atcMaxSeconds <= 15, "length cap")
		T.check(#AudioConfig.atcControllerVoices > 0 and #AudioConfig.atcPilotVoices > 1, "voice lists")
		for _, v in AudioConfig.atcControllerVoices do
			T.check(table.find(AudioConfig.atcPilotVoices, v) == nil, "controllers and pilots use different voices: " .. v)
		end
		local pilotFirst, atcFirst = 0, 0
		for _ = 1, 300 do
			local ex = AudioMix.atcExchange(math.random)
			T.check(#ex.lines == 2, "call and reply")
			T.check(ex.lines[1].who ~= ex.lines[2].who, "two different speakers")
			if ex.lines[1].who == "pilot" then
				pilotFirst += 1
			else
				atcFirst += 1
			end
			for _, line in ex.lines do
				local words = 0
				for _ in string.gmatch(line.text, "%S+") do
					words += 1
				end
				T.check(words >= 3 and words <= 20 and #line.text <= 300, "line length: " .. line.text)
			end
		end
		T.check(pilotFirst > atcFirst and atcFirst > 20, "other pilots call ATC more often than not")
		local v1 = AudioMix.voiceFor("Skyline four two", AudioConfig.atcPilotVoices)
		local v2 = AudioMix.voiceFor("Skyline four two", AudioConfig.atcPilotVoices)
		T.check(v1 == v2, "same callsign keeps its voice")
	end)
	T.test("real alarms: fire bell, overspeed clacker, master warning and caution", function()
		local air = { onGround = false, raFt = 5000 }
		local function sn(o)
			local t = table.clone(air)
			for k, v in o do
				t[k] = v
			end
			return snap(t)
		end
		local l = AudioMix.loops(sn({ fire = true, overspeed = true }), nil, 0.1, jet, mix)
		T.check(l.fireBell.level == 1 and l.overspeedClacker.level == 1, "bell and clacker")
		local quiet = AudioMix.loops(sn({}), nil, 0.1, jet, mix)
		T.check(quiet.fireBell.level == 0 and quiet.overspeedClacker.level == 0, "quiet")
		local warn = slots(AudioMix.events(sn({ warnCount = 1, cautionCount = 1 }), sn({ warnCount = 0 }), mix, {}))
		T.check(warn.masterCaution == nil, "a new warning doesn't also chime the caution")
		local caution = slots(AudioMix.events(sn({ cautionCount = 2 }), sn({ cautionCount = 1 }), mix, {}))
		T.check(caution.masterCaution ~= nil, "master caution")
		local same = slots(AudioMix.events(sn({ cautionCount = 2 }), sn({ cautionCount = 2 }), mix, {}))
		T.check(same.masterCaution == nil, "only when something new goes wrong")
		T.check(AudioMix.gpws(sn({ bank = 50 }), mix) == "calloutBankAngle", "bank angle")
		T.check(AudioMix.gpws(sn({ bank = 20 }), mix) == nil, "normal turn")
	end)
	T.test("windshear: a decreasing-performance shear below 1,500 ft, siren then voice, top priority", function()
		local function sn(o)
			local t = { onGround = false, raFt = 800, vsFpm = -700, gearExt = 1, flapPos = 5 }
			for k, v in o do
				t[k] = v
			end
			return snap(t)
		end
		-- a microburst core: 16 m/s downdraft at 70 m/s
		local f = AudioMix.shearFactor(0, 0, 0.1, -16, 70)
		T.check(f > mix.windshearF, "a microburst downdraft is a shear")
		T.check(AudioMix.shearFactor(-10, -6, 1, 0, 70) > 0.3, "headwind dying fast")
		T.check(AudioMix.shearFactor(0, 0, 0.1, 2, 70) < 0, "an updraft helps")
		T.check(AudioMix.shearFactor(0, 0, 0.1, -16, 5) == 0, "no airspeed, no shear")
		-- smoothing: one sharp gust doesn't warn, a sustained shear does
		local s = 0
		s = AudioMix.smoothShear(s, 0.5, 1 / 60, mix.windshearSmoothS)
		T.check(s < mix.windshearF, "one gust")
		for _ = 1, 180 do
			s = AudioMix.smoothShear(s, 0.25, 1 / 60, mix.windshearSmoothS)
		end
		T.check(s > mix.windshearF, "sustained")
		T.check(AudioMix.gpws(sn({ shearF = 0.2 }), mix) == "calloutWindshear", "windshear")
		T.check(AudioMix.gpws(sn({ shearF = 0.2, vsFpm = -6000, gearExt = 0, flapPos = 1 }), mix) == "calloutWindshear", "above pull up")
		T.check(AudioMix.gpws(sn({ shearF = 0.2, raFt = 3000 }), mix) == nil, "only low down")
		T.check(AudioMix.gpws(sn({ shearF = 0.05 }), mix) == nil, "light shear")
		local w = AudioConfig.sounds.calloutWindshear
		T.check(w.prefix == "windshearSiren" and AudioConfig.sounds.windshearSiren ~= nil, "siren first")
		T.check(string.find(w.text, "Windshear. Windshear. Windshear.") ~= nil, "three times")
	end)
	T.test("caution terrain and overspeed callouts", function()
		local function g(o)
			local t = { onGround = false, raFt = 2000, vsFpm = 0, gearExt = 0, flapPos = 1 }
			for k, v in o do
				t[k] = v
			end
			return AudioMix.gpws(snap(t), mix)
		end
		T.check(g({ terrainAheadSec = 35 }) == "calloutCautionTerrain", "caution terrain")
		T.check(g({ terrainAheadSec = 20 }) == "calloutTerrain", "then terrain")
		T.check(g({ terrainAheadSec = 35, gearExt = 1, flapPos = 5 }) == nil, "not on a normal approach")
		T.check(g({ overspeed = true }) == "calloutOverspeed", "overspeed")
		T.check(g({ overspeed = true, terrainAheadSec = 8 }) == "calloutPullUp", "pull up first")
	end)
	T.test("pull up: whoop siren sound, then a spoken pull up", function()
		local p = AudioConfig.sounds.calloutPullUp
		T.check(#AudioMix.assetUrls(p.id) == 0 and AudioConfig.gpwsVoice.voiceId == "3", "spoken in the American male voice of a real GPWS")
		T.check(p.prefix == "gpwsWhoop", "whoop whoop first")
		T.check(p.repeatEvery <= 2.2, "repeats with no pause, like the real one")
		T.check(AudioConfig.gpwsVoice.speaker == true, "through the cockpit speaker")
		T.check(not string.find(p.text, "!"), "flat, like the real GPWS")
		T.check(not string.find(string.lower(p.text), "whoop"), "the whoop is a sound, not words")
		T.check(AudioConfig.sounds.gpwsWhoop and AudioConfig.sounds.gpwsWhoop.maxSeconds, "whoop siren slot")
	end)
	T.test("master warning keeps sounding until silenced, and again for a new failure", function()
		local memo = {}
		local function sn(o)
			local t = { onGround = false, raFt = 5000 }
			for k, v in o do
				t[k] = v
			end
			return snap(t)
		end
		local a = AudioMix.alerts(sn({ warnCount = 0 }), memo)
		T.check(not a.warning and not a.fireBell, "quiet")
		a = AudioMix.alerts(sn({ warnCount = 1 }), memo)
		T.check(a.warning and a.newWarning, "part fails: master warning starts")
		a = AudioMix.alerts(sn({ warnCount = 1 }), memo)
		T.check(a.warning and not a.newWarning, "still sounding a second later")
		local s1 = sn({ warnCount = 1, masterWarningOn = a.warning })
		T.check(AudioMix.loops(s1, nil, 0.1, jet, mix).masterWarning.level == 1, "the chime loop plays")
		T.check(AudioMix.silence(sn({ warnCount = 1 }), memo), "silenced")
		a = AudioMix.alerts(sn({ warnCount = 1 }), memo)
		T.check(not a.warning, "stays quiet for the same failure")
		a = AudioMix.alerts(sn({ warnCount = 2 }), memo)
		T.check(a.warning and a.newWarning, "a second failure warns again")
		AudioMix.silence(sn({ warnCount = 2 }), memo)
		AudioMix.alerts(sn({ warnCount = 0 }), memo) -- fix all
		a = AudioMix.alerts(sn({ warnCount = 1 }), memo)
		T.check(a.warning, "after a repair, the next failure warns")
		T.check(not AudioMix.alerts(sn({ warnCount = 3, crashed = true }), {}).warning, "silent once crashed")
	end)
	T.test("fire bell rings until silenced; a new fire rings again", function()
		local memo = {}
		local function sn(o)
			local t = { onGround = false, raFt = 5000 }
			for k, v in o do
				t[k] = v
			end
			return snap(t)
		end
		local a = AudioMix.alerts(sn({ fire = true }), memo)
		T.check(a.fireBell and not a.warning, "fire: bell, no chime on top")
		T.check(AudioMix.loops(sn({ fire = true, fireBellOn = false }), nil, 0.1, jet, mix).fireBell.level == 0, "loops obey the silenced bell")
		AudioMix.silence(sn({ fire = true }), memo)
		T.check(not AudioMix.alerts(sn({ fire = true }), memo).fireBell, "silenced while the same fire burns")
		AudioMix.alerts(sn({ fire = false }), memo)
		T.check(AudioMix.alerts(sn({ fire = true }), memo).fireBell, "a new fire rings again")
	end)
	T.test("autopilot disconnect wail when autoland lets go", function()
		local air = { onGround = false, raFt = 3000 }
		local function sn(o)
			local t = table.clone(air)
			for k, v in o do
				t[k] = v
			end
			return snap(t)
		end
		T.check(slots(AudioMix.events(sn({ autopilot = false }), sn({ autopilot = true }), mix, {})).autopilotDisconnect ~= nil, "wail")
		T.check(slots(AudioMix.events(sn({ autopilot = true }), sn({ autopilot = false }), mix, {})).autopilotDisconnect == nil, "not on engage")
		T.check(AudioConfig.sounds.autopilotDisconnect ~= nil, "slot exists")
	end)
	T.test("GPWS: too low terrain, too low flaps and don't sink", function()
		local function g(o, memo)
			local t = { onGround = false, gearExt = 0, flapPos = 1, vsFpm = -500 }
			for k, v in o do
				t[k] = v
			end
			return AudioMix.gpws(snap(t), mix, memo)
		end
		T.check(g({ raFt = 400, ias = 250 }) == "calloutTooLowTerrain", "fast and low, gear up")
		T.check(g({ raFt = 400, ias = 150 }) == "calloutTooLowGear", "slow and low, gear up")
		T.check(g({ raFt = 200, gearExt = 1, flapPos = 1, ias = 160 }) == "calloutTooLowFlaps", "gear down, flaps up")
		T.check(g({ raFt = 200, gearExt = 1, flapPos = 3, ias = 140 }) == nil, "normal landing")
		T.check(g({ raFt = 400, gearExt = 1, vsFpm = -400 }, { climbOut = true }) == "calloutDontSink", "sinking after takeoff")
		T.check(g({ raFt = 400, gearExt = 1, vsFpm = 1500 }, { climbOut = true }) == nil, "climbing out")
		-- climb-out starts at lift-off and ends above dontSinkUntilFt
		local memo = {}
		AudioMix.events(snap({ onGround = false, raFt = 10, throttle = 1, time = 1 }), snap({ onGround = true, throttle = 1 }), mix, memo)
		T.check(memo.climbOut == true, "lift-off starts climb-out")
		AudioMix.events(snap({ onGround = false, raFt = 1600, throttle = 1, time = 2 }), snap({ onGround = false, raFt = 1400, throttle = 1 }), mix, memo)
		T.check(memo.climbOut == false, "ends above the height")
	end)
	T.test("radio altitude callouts: twenty five hundred and minimums", function()
		local function ev(a, b, o)
			local t = { onGround = false, gearExt = 1, flapPos = 3, vsFpm = -700, raFt = b, time = 5 }
			for k, v in o or {} do
				t[k] = v
			end
			local p = table.clone(t)
			p.raFt = a
			return slots(AudioMix.events(snap(t), snap(p), mix, {}))
		end
		T.check(ev(2510, 2490, { gearExt = 0 }).calloutAlt2500 ~= nil, "2500 with flaps out, gear still up")
		T.check(ev(205, 195).calloutMinimums ~= nil, "minimums at decision height")
		T.check(next(ev(2510, 2490, { gearExt = 0, flapPos = 1 })) == nil, "clean aircraft: no callouts")
	end)
	T.test("uploaded alarm table names real slots and files", function()
		for slot, up in AudioConfig.uploadedAlarms do
			T.check(AudioConfig.sounds[slot] ~= nil, "slot " .. slot)
			T.check(type(up.file) == "string" and string.match(up.file, "%.ogg$") ~= nil, slot .. " file")
		end
	end)
	T.test("pitch mapping stays within the slot's range", function()
		local sc = AudioConfig.sounds.jetWhine
		T.near(AudioMix.pitch(sc, 0), sc.pitchMin, 1e-9, "min")
		T.near(AudioMix.pitch(sc, 1), sc.pitchMax, 1e-9, "max")
		T.near(AudioMix.pitch(sc, 5), sc.pitchMax, 1e-9, "clamped")
	end)
end }
