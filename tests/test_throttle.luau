--!nonstrict
-- Throttle honesty: at 0% the aircraft must not drive itself forward. Covers ground idle
-- (no creep with the brakes off) and Easy mode's speed floor (only near the stall when the
-- pilot has pulled the power, and never lighting an afterburner).
local Sim = require("./SimHarness")
local U = require("../src/shared/Units")
local Assist = require("../src/shared/Assist")
local FM = require("../src/shared/FlightModel")
local Engine = require("../src/shared/Engine")
local Registry = require("../src/shared/AircraftRegistry")

return { name = "Throttle at idle", run = function(T)
	for _, id in Registry.order do
		local cfg = Registry.get(id)
		-- Airliners stay put; light, powerful jets may drift to a slow walk (a real jet
		-- trainer taxis at idle too), but nothing builds up speed.
		local limit = if cfg.mass > 40000 then 3 else 10
		T.test(cfg.displayName .. ": 0% throttle on the runway, brakes off, barely creeps", function()
			local s = Sim.new(cfg, { enginesRunning = true, y = Sim.restHeight(cfg) })
			s:settleOnGround()
			s.ctl.throttle, s.ctl.brake, s.ctl.parkingBrake = 0, 0, false
			for _ = 1, 60 * 60 do
				s:prepareEnv()
				s:frame()
			end
			local kt = s:groundSpeed() * U.KTS_PER_MPS
			T.check(kt < limit, string.format("rolling at %.1f kt after a minute at idle", kt))
		end)
	end

	T.test("ground idle sits below flight idle, and only with the lever right back", function()
		local ecfg = Registry.get("arrowstar").engines[1]
		local e = Engine.new(ecfg, true)
		for _ = 1, 600 do
			Engine.update(e, 0, false, true, 1, 0, true, 1 / 60)
		end
		T.near(e.n1, ecfg.idleN1 * Engine.GROUND_IDLE, 0.5, "ground idle N1")
		for _ = 1, 60 * 30 do
			Engine.update(e, 0, false, false, 1, 100, true, 1 / 60)
		end
		T.near(e.n1, ecfg.idleN1, 0.5, "flight idle N1 in the air")
	end)

	T.test("Arrowstar, Easy mode: throttle at 0% really slows it down", function()
		local cfg = Registry.get("arrowstar")
		local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = 1500, speed = 250 * U.MPS_PER_KT })
		s.ctl.gearDown = false
		local a = Assist.new("easy")
		local raw = FM.newControls()
		raw.throttle, raw.gearDown, raw.flaps = 0, false, 1
		local maxCtl = 0
		for i = 1, 60 * 40 do
			s:prepareEnv()
			Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
			s:frame()
			local kt = s.model.result.ias * U.KTS_PER_MPS
			if i > 30 and kt > cfg.speeds.vref then
				maxCtl = math.max(maxCtl, s.ctl.throttle)
			end
		end
		T.check(maxCtl == 0, string.format("assist added %.0f%% power above Vref", maxCtl * 100))
		T.check(s.model.result.ias * U.KTS_PER_MPS < 200, "slowed down")
	end)

	T.test("Easy mode's speed floor never lights the afterburners", function()
		local cfg = Registry.get("arrowstar")
		local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = 1500, speed = 150 * U.MPS_PER_KT })
		s.ctl.gearDown = false
		local a = Assist.new("easy")
		local raw = FM.newControls()
		raw.throttle, raw.gearDown, raw.flaps, raw.pitch = 0.3, false, 1, 1
		local ab = 0
		for _ = 1, 60 * 20 do
			s:prepareEnv()
			Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
			s:frame()
			for _, e in s.model.engines do
				ab = math.max(ab, e.afterburner)
			end
		end
		T.check(ab == 0, "afterburner lit by the speed floor")
	end)
end }
