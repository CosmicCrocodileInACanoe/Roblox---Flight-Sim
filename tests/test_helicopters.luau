--!nonstrict
-- Helicopters (cfg.helicopter, built by HeliKit): every one sits level on its skids or
-- wheels, lifts straight off, hovers with the throttle's middle holding the height,
-- turns on the spot, flies forward to its cruise speed by tilting, turns at speed
-- without losing height, stops and lands straight down without damage. Plus the
-- helicopter emergencies: an autorotation with every engine out, one engine of two
-- out, a lost tail rotor and a torn-off main rotor, and the autoland.
local Sim = require("./SimHarness")
local U = require("../src/shared/Units")
local Assist = require("../src/shared/Assist")
local Autopilot = require("../src/shared/Autopilot")
local FM = require("../src/shared/FlightModel")
local Engine = require("../src/shared/Engine")
local Damage = require("../src/shared/Damage")
local Registry = require("../src/shared/AircraftRegistry")

local function onPad(cfg, mode)
	local s = Sim.new(cfg, { enginesRunning = true })
	s:settleOnGround()
	local a = Assist.new(mode or "easy")
	local raw = FM.newControls()
	raw.nozzle, raw.throttle = 1, 0
	return s, a, raw
end

local function run(s, a, raw, seconds, each)
	for _ = 1, math.floor(60 * seconds) do
		s:prepareEnv()
		Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
		s:frame()
		if each then
			each()
		end
	end
end

local function height(s, cfg)
	return s.py - Sim.restHeight(cfg)
end

-- Up to about 30 m and settled in the hover.
local function liftOff(cfg, mode)
	local s, a, raw = onPad(cfg, mode)
	raw.throttle = 0.9
	local t = 0
	while height(s, cfg) < 28 and t < 40 do
		run(s, a, raw, 0.1)
		t += 0.1
	end
	raw.throttle = 0.5
	run(s, a, raw, 10)
	return s, a, raw, t
end

-- Flying forward at full forward stick, height held.
local function atSpeed(cfg)
	local s, a, raw = liftOff(cfg)
	raw.pitch = -1
	run(s, a, raw, 50)
	return s, a, raw
end

local function hdiff(a, b)
	return (b - a + 540) % 360 - 180
end

local function undamaged(T, s, label)
	for cname, c in s.model.damage.components do
		T.check(c.state == "normal", label .. ": " .. cname .. " " .. c.state)
	end
end

return { name = "Helicopters", run = function(T)
	T.test("ten helicopters in the menu, each one its own type", function()
		T.check(#Registry.helicopters == 10, "helicopters: " .. #Registry.helicopters)
		local seen = {}
		for _, id in Registry.helicopters do
			local cfg = Registry.get(id)
			T.check(table.find(Registry.order, id) ~= nil, id .. " in the menu order")
			T.check(cfg.helicopter and cfg.vtol and cfg.geometry.heli, id .. " is built as a helicopter")
			T.check(not seen[cfg.displayName], "two called " .. cfg.displayName)
			seen[cfg.displayName] = true
		end
		T.check(#Registry.planes + #Registry.helicopters == #Registry.order, "planes + helicopters = the menu")
	end)

	for _, id in Registry.helicopters do
		local cfg = Registry.get(id)
		local name = cfg.displayName

		T.test(name .. ": parked, settles level on its " .. (if cfg.geometry.heli.skids then "skids" else "wheels"), function()
			local s, a, raw = onPad(cfg)
			run(s, a, raw, 10)
			local p, b = s:attitude()
			T.check(s:isFinite())
			T.check(s:groundSpeed() < 0.1, "creep " .. s:groundSpeed())
			T.between(p, -1.5, 1.5, "pitch on the ground")
			T.between(b, -1, 1, "bank on the ground")
			for _, g in s.model.gears do
				T.check(g.onGround and g.compression < g.cfg.travel, g.cfg.name .. " on the ground, within travel")
			end
		end)

		T.test(name .. ": lifts straight off and hovers with the throttle in the middle", function()
			local s, a, raw, t = liftOff(cfg)
			T.check(t < 20, string.format("took %.1f s to climb to 28 m", t))
			local h0, x0, z0 = height(s, cfg), s.px, s.pz
			local maxVs, maxTilt = 0, 0
			run(s, a, raw, 20, function()
				maxVs = math.max(maxVs, math.abs(s.vy))
				local p, b = s:attitude()
				maxTilt = math.max(maxTilt, math.abs(b), math.abs(p))
			end)
			T.check(maxVs < 1.0, string.format("vertical speed wandered to %.2f m/s", maxVs))
			T.check(math.abs(height(s, cfg) - h0) < 2, string.format("height drifted %.1f m", height(s, cfg) - h0))
			T.check(maxTilt < 3, string.format("tilted %.1f deg", maxTilt))
			T.check(math.sqrt((s.px - x0) ^ 2 + (s.pz - z0) ^ 2) < 5, "drifted off the spot")
			T.check(not s.model.result.stallWarning, "no stall warning")
			T.check(s.model.result.rotorRpm > 99, "rotor at flight speed")
		end)

		T.test(name .. ": climbs above the middle and comes down below it", function()
			local s, a, raw = liftOff(cfg)
			raw.throttle = 1
			run(s, a, raw, 4)
			T.check(s.vy > 3.5, string.format("climbing at %.1f m/s", s.vy))
			raw.throttle = 0
			run(s, a, raw, 5)
			T.check(s.vy < -2.5, string.format("coming down at %.1f m/s", s.vy))
		end)

		T.test(name .. ": Q turns it on the spot and it stops when released", function()
			local s, a, raw = liftOff(cfg)
			local _, _, h0 = s:attitude()
			local x0, z0 = s.px, s.pz
			raw.yaw = -1
			run(s, a, raw, 4)
			raw.yaw = 0
			run(s, a, raw, 3)
			local _, _, h1 = s:attitude()
			T.check(hdiff(h0, h1) < -60, string.format("turned %.0f deg", hdiff(h0, h1)))
			T.check(math.abs(s.env.wy) < math.rad(2), "stopped turning")
			T.check(math.sqrt((s.px - x0) ^ 2 + (s.pz - z0) ^ 2) < 5, "turned on the spot")
		end)

		T.test(name .. ": stick forward tilts it and flies it up to its cruise speed, holding the height", function()
			local s, a, raw = liftOff(cfg)
			local h0 = height(s, cfg)
			local minH, maxH, maxP = 1e9, -1e9, 0
			raw.pitch = -1
			run(s, a, raw, 50, function()
				minH, maxH = math.min(minH, height(s, cfg)), math.max(maxH, height(s, cfg))
				maxP = math.min(maxP, (s:attitude()))
			end)
			local kt = s.model.result.ias * U.KTS_PER_MPS
			T.check(kt > cfg.speeds.cruise * 0.92, string.format("only %.0f kt (cruise %d)", kt, cfg.speeds.cruise))
			T.check(kt < cfg.speeds.vmo * 1.1, string.format("%.0f kt is well past its top speed %d", kt, cfg.speeds.vmo))
			T.check(maxP > -(cfg.helicopter.maxTiltDeg + 3), string.format("nose down %.0f deg", maxP))
			T.check(h0 - minH < 6 and maxH - h0 < 6, string.format("height %.0f .. %.0f m from %.0f", minH, maxH, h0))
		end)

		T.test(name .. ": at speed, a bank turns it like a plane without losing height", function()
			local s, a, raw = atSpeed(cfg)
			local _, _, h0 = s:attitude()
			local y0 = height(s, cfg)
			local minH = 1e9
			raw.roll = 1
			run(s, a, raw, 12, function()
				minH = math.min(minH, height(s, cfg))
			end)
			raw.roll = 0
			run(s, a, raw, 6)
			local _, b, h1 = s:attitude()
			T.check(hdiff(h0, h1) > 30, string.format("turned only %.0f deg", hdiff(h0, h1)))
			T.check(y0 - minH < 10, string.format("lost %.0f m in the turn", y0 - minH))
			T.check(math.abs(b) < 4, string.format("still banked %.0f deg", b))
		end)

		T.test(name .. ": released and pulled back from speed, it slows down and stops", function()
			local s, a, raw = atSpeed(cfg)
			local y0 = height(s, cfg)
			local maxH = -1e9
			raw.pitch = 0.7
			run(s, a, raw, 12, function()
				maxH = math.max(maxH, height(s, cfg))
			end)
			raw.pitch = 0
			run(s, a, raw, 36, function()
				maxH = math.max(maxH, height(s, cfg))
			end)
			T.check(s:groundSpeed() < 1.5, string.format("still moving at %.1f m/s", s:groundSpeed()))
			T.check(maxH - y0 < 25, string.format("ballooned %.0f m in the stop", maxH - y0))
			local p = s:attitude()
			T.check(math.abs(p) < 3, string.format("still tilted %.1f deg", p))
		end)

		T.test(name .. ": comes straight down below the middle and lands gently", function()
			local s, a, raw = liftOff(cfg)
			raw.throttle = 0.1
			local td
			for _ = 1, 60 * 60 do
				local vy = s.vy
				run(s, a, raw, 1 / 60)
				if not td and s.model.result.onGround then
					td = vy
				end
			end
			T.check(td ~= nil, "never touched down")
			T.check(td > -2.2, string.format("touched down at %.1f m/s", td or 0))
			T.check(s:groundSpeed() < 0.5, "stopped")
			undamaged(T, s, name)
		end)

		T.test(name .. ": every engine out: it autorotates down at a few m/s and flares to land", function()
			local s = Sim.new(cfg, { enginesRunning = true, y = 300, speed = 0 })
			local a = Assist.new("easy")
			local raw = FM.newControls()
			raw.nozzle, raw.throttle = 1, 0.5
			run(s, a, raw, 3)
			for _, e in s.model.engines do
				Engine.fail(e, false)
			end
			local maxSink, td, minRpm = 0, nil, 100
			for _ = 1, 60 * 90 do
				local vy = s.vy
				run(s, a, raw, 1 / 60)
				if not s.model.result.onGround and s.py > 40 then
					maxSink = math.max(maxSink, -s.vy)
					minRpm = math.min(minRpm, s.model.result.rotorRpm)
				end
				if not td and s.model.result.onGround then
					td = vy
				end
			end
			T.check(maxSink < 12, string.format("came down at %.1f m/s", maxSink))
			T.check(minRpm > 70, string.format("rotor slowed to %.0f%%", minRpm))
			T.check(td ~= nil and td > -3.5, string.format("touched down at %.1f m/s", td or -99))
			T.check(s.model.damage.components.Fuselage.state == "normal", "cabin intact")
		end)

		if #cfg.engines == 2 then
			T.test(name .. ": one engine out, the other keeps it hovering", function()
				local s, a, raw = liftOff(cfg)
				Engine.fail(s.model.engines[1], false)
				local h0 = height(s, cfg)
				run(s, a, raw, 15)
				T.check(h0 - height(s, cfg) < 5, string.format("sank %.1f m", h0 - height(s, cfg)))
				T.check(not s.model.result.autorotating, "still powered")
			end)
		end

		T.test(name .. ": tail rotor lost: it spins, and keeps spinning", function()
			local s, a, raw = liftOff(cfg)
			s.model:setFailure("tailRotor", true)
			local _, _, h0 = s:attitude()
			local turned, last = 0, h0
			run(s, a, raw, 6, function()
				local _, _, h = s:attitude()
				turned += math.abs(hdiff(last, h))
				last = h
			end)
			T.check(s.model.result.tailRotorLost, "reported")
			T.check(turned > 90, string.format("only turned %.0f deg", turned))
			T.check(s:isFinite())
		end)

		T.test(name .. ": main rotor torn off: no lift at all", function()
			local s, a, raw = liftOff(cfg)
			Damage.forceDetach(s.model.damage, "MainRotor")
			run(s, a, raw, 2)
			T.check(s.vy < -8, string.format("only falling at %.1f m/s", s.vy))
			T.check(s.model.result.rotorRpm == 0, "rotor gone")
		end)

		T.test(name .. ": autoland stops it and puts it down where it is, no runway needed", function()
			local s, a, raw = atSpeed(cfg)
			local ap = Autopilot.newHeliLand(cfg)
			local td
			for _ = 1, 60 * 150 do
				local vy = s.vy
				s:prepareEnv()
				local st = { x = s.px, y = s.py, z = s.pz, vx = s.vx, vy = s.vy, vz = s.vz, heading = 0 }
				Autopilot.step(ap, s.ctl, st, s.env, s.model, 1 / 60)
				s:frame()
				if not td and s.model.result.onGround then
					td = vy
				end
				if ap.done then
					break
				end
			end
			T.check(ap.done, "didn't finish: " .. ap.message)
			T.check(td ~= nil and td > -2.2, string.format("touched down at %.1f m/s", td or -99))
			T.check(s.ctl.parkingBrake, "parking brake set")
			undamaged(T, s, name)
		end)

		T.test(name .. ": simulation mode leaves the collective to the pilot", function()
			local s, a, raw = onPad(cfg, "simulation")
			raw.throttle = 0.42
			s:prepareEnv()
			Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
			T.near(s.ctl.throttle, 0.42, 1e-9, "throttle passes straight through")
		end)
	end
end }
