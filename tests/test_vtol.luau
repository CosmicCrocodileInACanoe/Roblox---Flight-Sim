--!nonstrict
-- VTOL: the jump jet and the tiltrotor take off straight up, hover steadily with the
-- throttle's middle holding the height, turn on the spot, fly away by swinging the
-- nozzles (or rotors) forward, and land straight down without damage.
local Sim = require("./SimHarness")
local U = require("../src/shared/Units")
local Assist = require("../src/shared/Assist")
local FM = require("../src/shared/FlightModel")
local Registry = require("../src/shared/AircraftRegistry")

local function vtolIds()
	local ids = {}
	for _, id in Registry.order do
		if Registry.get(id).vtol and not Registry.get(id).helicopter then
			table.insert(ids, id)
		end
	end
	return ids
end

-- Parked on the ground with the nozzles down and the engines running.
local function onPad(cfg, mode)
	local s = Sim.new(cfg, { enginesRunning = true, flaps = 2, nozzle = 1 })
	s:settleOnGround()
	local a = Assist.new(mode or "easy")
	local raw = FM.newControls()
	raw.flaps, raw.gearDown, raw.nozzle, raw.throttle = 2, true, 1, 0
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
	raw.throttle = 0.85
	local t = 0
	while height(s, cfg) < 28 and t < 40 do
		run(s, a, raw, 0.1)
		t += 0.1
	end
	raw.throttle = 0.5
	run(s, a, raw, 12)
	return s, a, raw, t
end

return { name = "VTOL", run = function(T)
	T.test("there are VTOL aircraft in the menu", function()
		T.check(#vtolIds() >= 2, "a jump jet and a tiltrotor")
	end)

	for _, id in vtolIds() do
		local cfg = Registry.get(id)
		local name = cfg.displayName

		T.test(name .. ": takes off straight up and hovers with the throttle in the middle", function()
			local s, a, raw, t = liftOff(cfg, "easy")
			T.check(t < 25, string.format("took %.1f s to climb to 28 m", t))
			local h0 = height(s, cfg)
			local x0, z0 = s.px, s.pz
			local maxVs, maxTilt = 0, 0
			run(s, a, raw, 20, function()
				maxVs = math.max(maxVs, math.abs(s.vy))
				local p, b = s:attitude()
				maxTilt = math.max(maxTilt, math.abs(b), math.abs(p - (cfg.vtol.hoverPitchDeg or 0)))
			end)
			T.check(maxVs < 1.0, string.format("vertical speed wandered to %.2f m/s", maxVs))
			T.check(math.abs(height(s, cfg) - h0) < 3, string.format("height drifted %.1f m", height(s, cfg) - h0))
			T.check(maxTilt < 5, string.format("tilted %.1f deg", maxTilt))
			local drift = math.sqrt((s.px - x0) ^ 2 + (s.pz - z0) ^ 2)
			T.check(drift < 25, string.format("drifted %.0f m sideways", drift))
			T.check(not s.model.result.stallWarning, "no stall warning in the hover")
			T.check(s:isFinite())
		end)

		T.test(name .. ": climbs above the middle and comes down below it", function()
			local s, a, raw = liftOff(cfg, "easy")
			raw.throttle = 1
			run(s, a, raw, 4)
			T.check(s.vy > 3, string.format("climbing at %.1f m/s", s.vy))
			raw.throttle = 0
			run(s, a, raw, 6)
			T.check(s.vy < -2, string.format("coming down at %.1f m/s", s.vy))
		end)

		T.test(name .. ": Q turns it on the spot in the hover", function()
			local s, a, raw = liftOff(cfg, "easy")
			local _, _, h0 = s:attitude()
			raw.yaw = -1
			run(s, a, raw, 4)
			raw.yaw = 0
			run(s, a, raw, 3)
			local _, _, h1 = s:attitude()
			local turned = (h1 - h0 + 540) % 360 - 180
			T.check(turned < -30, string.format("turned %.0f deg", turned))
			T.check(math.abs(s.env.wy) < math.rad(2), "stopped turning")
		end)

		T.test(name .. ": stick forward creeps forward, released it stops tilting", function()
			local s, a, raw = liftOff(cfg, "easy")
			local z0 = s.pz
			raw.pitch = -1
			run(s, a, raw, 8)
			raw.pitch = 0
			T.check(z0 - s.pz > 10, string.format("moved %.0f m forward", z0 - s.pz))
			run(s, a, raw, 10)
			local p = s:attitude()
			T.check(math.abs(p - (cfg.vtol.hoverPitchDeg or 0)) < 4, string.format("still tilted %.1f deg", p))
			T.check(s:groundSpeed() < 1.5, string.format("still moving at %.1f m/s", s:groundSpeed()))
		end)

		T.test(name .. ": swinging the thrust forward flies it away, then it flies like a plane", function()
			local s, a, raw = liftOff(cfg, "easy")
			-- one notch at a time, as a pilot would: 60 deg, then 30, then forward
			raw.throttle = 1
			local minH = 1e9
			for _, n in { 2 / 3, 1 / 3 } do
				raw.nozzle = n
				run(s, a, raw, 10, function()
					minH = math.min(minH, height(s, cfg))
				end)
			end
			raw.nozzle = 0
			raw.gearDown = false
			raw.flaps = 1
			run(s, a, raw, 30, function()
				minH = math.min(minH, height(s, cfg))
			end)
			local kt = s.model.result.ias * U.KTS_PER_MPS
			T.check(minH > 8, string.format("sank to %.0f m on the way", minH))
			T.check(kt > cfg.speeds.vref, string.format("only %.0f kt after the transition", kt))
			T.check(s.model.nozzle < 0.01, "nozzles back")
			T.check(not Assist.hovering(s.model), "out of the hover")
			T.check(s:isFinite())
		end)

		T.test(name .. ": lands straight down gently, nothing damaged", function()
			local s, a, raw = liftOff(cfg, "easy")
			raw.throttle = 0.1
			local td
			run(s, a, raw, 40, function()
				if not td and s.model.result.wheelsOnGround > 0 then
					td = s.vy * U.FPM_PER_MPS
				end
			end)
			T.check(td ~= nil, "never touched down")
			T.check(td > -400, string.format("touched down at %.0f fpm", td))
			T.check(s.model.result.onGround, "on the ground")
			for cname, c in s.model.damage.components do
				T.check(c.state == "normal", cname .. " " .. c.state)
			end
			T.check(s:groundSpeed() < 3, "sitting still " .. s:groundSpeed())
		end)

		T.test(name .. ": Simulation mode can hover too (the puffer jets damp it)", function()
			local s, a, raw = onPad(cfg, "simulation")
			raw.throttle = Assist.hoverThrottle(s.model) + 0.08
			run(s, a, raw, 8)
			T.check(height(s, cfg) > 3, "left the ground")
			local _, b = s:attitude()
			T.check(math.abs(b) < 10, "still upright")
		end)
	end
end }
