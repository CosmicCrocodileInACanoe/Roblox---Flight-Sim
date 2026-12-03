--!nonstrict
-- Failures and weather hazards from the HUD's Events button.
local Hazards = require("../src/shared/Hazards")
local Damage = require("../src/shared/Damage")
local FlightModel = require("../src/shared/FlightModel")
local Registry = require("../src/shared/AircraftRegistry")
local Sim = require("./SimHarness")
local U = require("../src/shared/Units")

local function rngFrom(seed)
	local s = seed
	return function()
		s = (s * 1103515245 + 12345) % 2147483648
		return s / 2147483648
	end
end

local function fresh(cfg)
	return FlightModel.new(cfg, { enginesRunning = true, breakApart = true })
end

local function allIds()
	local ids = {}
	for _, f in Hazards.FAILURES do
		table.insert(ids, f.id)
	end
	for _, w in Hazards.WEATHER do
		if w.id == "lightning" or w.id == "birds" then
			table.insert(ids, w.id)
		end
	end
	return ids
end

return { name = "Failures and hazards", run = function(T)
	local meridian = Registry.get("meridian200")

	T.test("every failure and strike applies to every aircraft without errors", function()
		for id, cfg in Registry.types do
			for _, hid in allIds() do
				local fm = fresh(cfg)
				local plan, why = Hazards.plan(hid, fm, rngFrom(7))
				if hid == "reverser" and plan == nil then
					-- only aircraft without reversers may skip it
					local any = false
					for _, ec in cfg.engines do
						if (ec.reverseFraction or 0) > 0 then
							any = true
						end
					end
					T.check(not any, `{id} reverser: {why}`)
					continue
				end
				T.check(plan ~= nil, `{id} {hid}: {why}`)
				T.check(type(plan.message) == "string" and #plan.message > 0, `{id} {hid}: message`)
				Hazards.apply(fm, plan)
			end
		end
	end)

	T.test("engine fire: the engine stops, burns and its pod is failed (smoke)", function()
		local fm = fresh(meridian)
		local plan = Hazards.plan("engineFire", fm, rngFrom(3))
		Hazards.apply(fm, plan)
		local failed = 0
		for i, e in fm.engines do
			if e.failed then
				failed += 1
				T.check(e.fire, "on fire")
				T.check(Damage.state(fm.damage, meridian.engines[i].component) == "failed", "pod failed")
			end
		end
		T.check(failed == 1, "exactly one engine")
	end)

	T.test("engine falls off: the component detaches and the server is told", function()
		local fm = fresh(meridian)
		Hazards.apply(fm, Hazards.plan("engineSeparation", fm, rngFrom(5)))
		local gone = 0
		for _, ec in meridian.engines do
			if Damage.state(fm.damage, ec.component) == "detached" then
				gone += 1
			end
		end
		T.check(gone == 1, "one engine detached")
		local sawDetach = false
		for _, ev in Damage.drainEvents(fm.damage) do
			if ev.state == "detached" then
				sawDetach = true
			end
		end
		T.check(sawDetach, "detach event queued for ReportDamage")
		T.check(fm:currentMass() < meridian.mass, "lighter without it")
	end)

	T.test("engine falls off even with break-apart off", function()
		local fm = FlightModel.new(meridian, { enginesRunning = true, breakApart = false })
		T.check(Damage.forceDetach(fm.damage, "LeftEngine"), "detached")
		T.check(Damage.state(fm.damage, "LeftEngine") == "detached")
		T.check(not Damage.forceDetach(fm.damage, "Fuselage"), "centre fuselage cannot come off")
	end)

	T.test("wing snaps: a break point section is lost and a section event is queued", function()
		local fm = fresh(meridian)
		Hazards.apply(fm, Hazards.plan("wingTip", fm, rngFrom(11)))
		local lost = fm.damage.components.LeftWing.lostFraction + fm.damage.components.RightWing.lostFraction
		T.check(lost > 0.2, "a big piece of wing gone")
		local section = false
		for _, ev in Damage.drainEvents(fm.damage) do
			if ev.state == "section" then
				section = true
			end
		end
		T.check(section, "section event for ReportSection")
	end)

	T.test("repeating a failure runs out gracefully", function()
		local fm = fresh(meridian)
		local rng = rngFrom(13)
		local applied = 0
		for _ = 1, 10 do
			local plan = Hazards.plan("engineSeparation", fm, rng)
			if plan then
				Hazards.apply(fm, plan)
				applied += 1
			end
		end
		T.check(applied == #meridian.engines, "one per engine")
		local plan, why = Hazards.plan("engineSeparation", fm, rng)
		T.check(plan == nil and type(why) == "string", "then a reason, not an error")
		for _ = 1, 5 do
			local p = Hazards.plan("controlJam", fm, rng)
			if p then
				Hazards.apply(fm, p)
			end
		end
		T.check(fm.failures.aileronJam ~= nil and fm.failures.elevatorJam ~= nil and fm.failures.rudderJam ~= nil, "all three jam")
		T.check(Hazards.plan("controlJam", fm, rng) == nil)
	end)

	T.test("random failure always finds something on a fresh aircraft", function()
		for seed = 1, 20 do
			local fm = fresh(meridian)
			local plan = Hazards.randomFailure(fm, rngFrom(seed))
			T.check(plan ~= nil, "seed " .. seed)
		end
	end)

	T.test("lightning flameout can be relit", function()
		local fm = fresh(meridian)
		local flamed = false
		for seed = 1, 20 do
			fm = fresh(meridian)
			local plan = Hazards.plan("lightning", fm, rngFrom(seed))
			for _, a in plan.actions do
				if a.op == "engineFlameout" then
					flamed = true
				end
			end
			if flamed then
				Hazards.apply(fm, plan)
				break
			end
		end
		T.check(flamed, "some strikes flame out an engine")
		T.check(not fm:enginesRunning() or fm.engines[1].running ~= fm.engines[2].running, "one engine out")
		fm:startEngines()
		local starting = false
		for _, e in fm.engines do
			starting = starting or e.starting or e.running
		end
		T.check(starting, "relight works")
	end)

	T.test("tornado wind: calm at the axis edge, peaks at the core, swirls counter-clockwise", function()
		local rc = Hazards.TORNADO.coreRadiusM
		local x1, _, z1 = Hazards.tornadoWind(rc, 100, 0)
		local x2, _, z2 = Hazards.tornadoWind(rc * 3, 100, 0)
		local x3, y3, z3 = Hazards.tornadoWind(rc * Hazards.TORNADO.influenceRadii + 1, 100, 0)
		local s1 = math.sqrt(x1 * x1 + z1 * z1)
		local s2 = math.sqrt(x2 * x2 + z2 * z2)
		T.check(s1 > 50, "strong at the core")
		T.check(s2 < s1 and s2 > 5, "weaker further out")
		T.check(x3 == 0 and y3 == 0 and z3 == 0, "nothing outside the influence radius")
		-- east of the axis (+x), counter-clockwise from above blows toward -z (north)
		T.check(z1 < 0, "counter-clockwise")
		T.check(x1 < 0, "inflow toward the axis")
		local _, up = Hazards.tornadoWind(5, 100, 0)
		T.check(up > 20, "updraft in the core")
		local _, upHigh = Hazards.tornadoWind(5, Hazards.TORNADO.topM * 1.4, 0)
		T.check(upHigh == 0, "nothing above the cloud base")
	end)

	T.test("strong wind ramps in and out, with a downburst halfway", function()
		local W = Hazards.WIND
		local x0 = Hazards.strongWind(0, 1, 0, 50, 0, 0, 0)
		local xm, ym = Hazards.strongWind(W.durationS / 2, 1, 0, 50, 0, 0, 0)
		local xe = Hazards.strongWind(W.durationS, 1, 0, 50, 0, 0, 0)
		T.check(x0 == 0 and xe == 0, "zero at the ends")
		T.near(xm, 50 * 0.514444, 0.5, "full speed in the middle")
		T.check(ym < -8, "sinking air in the downburst")
	end)

	T.test("tornado debris only hits inside the debris cloud", function()
		T.check(Hazards.tornadoHitRate(0) > 2)
		T.check(Hazards.tornadoHitRate(Hazards.TORNADO.coreRadiusM * 2) == 0)
	end)

	T.test("cruise with a snapped wing rolls toward the damaged side", function()
		local cfg = meridian
		local s = Sim.new(cfg, { y = 1500, speed = 140, gearDown = false, enginesRunning = true })
		s.ctl.throttle = 0.6
		s.ctl.gearDown = false
		for _ = 1, 60 do
			s:frame()
		end
		local plan = { id = "test", message = "", actions = { { op = "section", component = "LeftWing", section = "Outer", lost = 0.5, amount = 0.25 } } }
		Hazards.apply(s.model, plan)
		for _ = 1, 120 do
			s:frame()
		end
		local _, bank = s:attitude()
		T.check(s:isFinite(), "finite")
		T.check(bank < -5, string.format("rolls left (bank %.1f)", bank))
	end)

	T.test("flying through a tornado's core gets thrown about but stays finite", function()
		local cfg = meridian
		local s = Sim.new(cfg, { x = -600, y = 300, speed = 110, headingDeg = 90, gearDown = false, enginesRunning = true })
		s.ctl.throttle = 0.6
		s.ctl.gearDown = false
		local maxWind, maxVs = 0, 0
		for _ = 1, 60 * 12 do
			local wx, wy, wz = Hazards.tornadoWind(s.px, s.py, s.pz)
			s.wind = { x = wx, y = wy, z = wz }
			maxWind = math.max(maxWind, math.sqrt(wx * wx + wz * wz))
			maxVs = math.max(maxVs, math.abs(s.vy))
			s:frame()
		end
		T.check(s:isFinite(), "finite")
		T.check(maxWind > 40, "passed near the core")
		T.check(maxVs * U.FPM_PER_MPS > 1000, "big vertical speed swings")
	end)
	-- Systems failures --------------------------------------------------------------
	local function cruise(cfg, y)
		local s = Sim.new(cfg, { y = y or 1500, speed = 140, gearDown = false, enginesRunning = true })
		s.ctl.throttle = 0.6
		s.ctl.gearDown = false
		for _ = 1, 30 do
			s:frame()
		end
		return s
	end
	local function run(s, seconds)
		for _ = 1, math.floor(seconds * 60) do
			s:frame()
		end
	end
	local function applyId(fm, id, seed)
		local plan, why = Hazards.plan(id, fm, rngFrom(seed or 1))
		assert(plan, why)
		Hazards.apply(fm, plan)
		return plan
	end

	T.test("systems failures are quiet (no bang) and break no parts", function()
		for _, id in { "throttleStuck", "trimRunaway", "spoilers", "flapSplit", "icing", "pitot", "depressurise", "autopilot", "brakes", "steering", "engineSurge", "reverser", "allEngines" } do
			local fm = fresh(meridian)
			local plan = applyId(fm, id)
			T.check(plan.quiet == true, `{id} quiet`)
			T.check(#Damage.drainEvents(fm.damage) == 0, `{id} no damage events`)
		end
		local fm = fresh(meridian)
		T.check(not applyId(fm, "engineFire").quiet, "an engine fire is not quiet")
	end)

	T.test("systems failures can't be applied twice and Fix all clears them", function()
		local fm = fresh(meridian)
		for _, id in { "throttleStuck", "trimRunaway", "spoilers", "flapSplit", "icing", "pitot", "depressurise", "autopilot", "brakes", "steering", "engineSurge", "reverser" } do
			applyId(fm, id)
			local again, why = Hazards.plan(id, fm, rngFrom(2))
			T.check(again == nil and type(why) == "string", `{id} twice`)
		end
		T.check(#Hazards.failureLines(fm.failures) >= 12, "HUD lists them")
		fm:repairAll()
		T.check(next(fm.failures) == nil, "cleared")
		T.check(#Hazards.failureLines(fm.failures) == 0, "HUD list empty")
	end)

	T.test("all engines out: every engine stops and can be relit", function()
		local cfg = Registry.get("atlas400") or meridian
		local fm = fresh(cfg)
		applyId(fm, "allEngines")
		T.check(not fm:enginesRunning(), "all stopped")
		fm:startEngines()
		local starting = 0
		for _, e in fm.engines do
			if e.starting then
				starting += 1
			end
		end
		T.check(starting == #cfg.engines, "every engine relights")
	end)

	T.test("throttle stuck: thrust ignores the lever", function()
		local s = cruise(meridian)
		run(s, 20)
		applyId(s.model, "throttleStuck")
		local before = s.model.engines[1].n1
		s.ctl.throttle = 0
		run(s, 10)
		T.check(math.abs(s.model.engines[1].n1 - before) < 2, string.format("N1 held (%.1f -> %.1f)", before, s.model.engines[1].n1))
	end)

	T.test("trim runaway: the trim runs to full and pitches the aircraft", function()
		local s = cruise(meridian)
		local plan = { id = "t", message = "", actions = { { op = "failure", kind = "trimRunawayDown" } } }
		Hazards.apply(s.model, plan)
		local p0 = s:attitude()
		run(s, 15)
		T.check(s.model.result.trim <= -0.99, string.format("trim at full nose-down (%.2f)", s.model.result.trim))
		local p1 = s:attitude()
		T.check(s:isFinite(), "finite")
		T.check(p1 < p0 - 5, string.format("nose drops (%.1f -> %.1f)", p0, p1))
	end)

	T.test("spoilers: deploy without being asked and add drag", function()
		local s = cruise(meridian)
		local d0 = s.model.result.drag
		applyId(s.model, "spoilers")
		run(s, 2)
		T.check(s.model.speedbrakePos > 0.99, "fully out")
		T.check(s.model.result.drag > d0 * 1.2, string.format("more drag (%.0f -> %.0f)", d0, s.model.result.drag))
	end)

	T.test("split flaps: extending the flaps rolls toward the jammed side", function()
		local s = cruise(meridian)
		Hazards.apply(s.model, { id = "t", message = "", actions = { { op = "failure", kind = "flapSplitLeft" } } })
		s.ctl.flaps = 3
		run(s, 6)
		local _, bank = s:attitude()
		T.check(s:isFinite(), "finite")
		T.check(bank < -5, string.format("rolls left: the right wing gains lift (bank %.1f)", bank))
	end)

	T.test("icing: less lift and an earlier stall", function()
		local a = cruise(meridian)
		local b = cruise(meridian)
		applyId(b.model, "icing")
		a:frame()
		b:frame()
		T.check(b.model.result.stallAlpha < a.model.result.stallAlpha - math.rad(4), "stall angle lower")
		T.check(b.model.result.lift < a.model.result.lift * 0.97, "less lift")
		T.check(b.model.result.drag > a.model.result.drag, "more drag")
	end)

	T.test("blocked pitot: climbing reads high, descending reads low", function()
		local st = {}
		local v = 120
		T.check(math.abs(FlightModel.blockedPitotIas(st, v, 1000) - v) < 0.01, "frozen at first")
		T.check(FlightModel.blockedPitotIas(st, v, 1600) > v + 20, "climb reads high")
		T.check(FlightModel.blockedPitotIas(st, v, 600) < v - 20, "descent reads low")
		T.check(FlightModel.blockedPitotIas(st, v, -2000) == 0, "never negative")
		local s = cruise(meridian)
		applyId(s.model, "pitot")
		applyId(s.model, "spoilers")
		s.ctl.throttle = 0
		run(s, 20)
		local r = s.model.result
		T.check(math.abs(r.iasIndicated - r.ias) > 5, string.format("reading no longer follows the real speed (%.1f vs %.1f)", r.iasIndicated, r.ias))
	end)

	T.test("cabin pressure: hypoxia above 10,000 ft, recovery below", function()
		local s = cruise(meridian, 3800)
		applyId(s.model, "depressurise")
		run(s, 2)
		T.check(s.model.result.cabinWarning, "cabin warning up high")
		T.check(s.model.result.hypoxia == 0, "not straight away")
		run(s, 70)
		T.check(s.model.result.hypoxia > 0.3, string.format("hypoxic after a while (%.2f)", s.model.result.hypoxia))
		local low = cruise(meridian, 1500)
		applyId(low.model, "depressurise")
		run(low, 90)
		T.check(low.model.result.hypoxia == 0 and not low.model.result.cabinWarning, "fine below 10,000 ft")
	end)

	T.test("brake failure: the brakes and parking brake do nothing", function()
		local function roll(fail)
			local s = Sim.new(meridian, { speed = 30, enginesRunning = true })
			s:settleOnGround()
			if fail then
				applyId(s.model, "brakes")
			end
			s.ctl.throttle = 0
			s.ctl.brake = 1
			s.ctl.parkingBrake = true
			run(s, 4)
			return s:groundSpeed()
		end
		local ok, failed = roll(false), roll(true)
		T.check(failed > ok + 10, string.format("rolls on (%.1f vs %.1f m/s)", failed, ok))
	end)

	T.test("steering failure: the nose wheel no longer turns", function()
		local function turn(fail)
			local s = Sim.new(meridian, { speed = 8, enginesRunning = true })
			s:settleOnGround()
			if fail then
				applyId(s.model, "steering")
			end
			s.ctl.throttle = 0.2
			s.ctl.yaw = 1
			run(s, 4)
			return math.abs(s.wy)
		end
		T.check(turn(true) < turn(false) * 0.5, "turns much less")
	end)

	T.test("reverser in flight: yaws toward the open side and slows down", function()
		local s = cruise(meridian)
		Hazards.apply(s.model, { id = "t", message = "", actions = { { op = "failure", kind = "reverserDeploy", index = 1 } } })
		s.ctl.throttle = 0.8
		run(s, 5)
		local r = s.model.result
		T.check(s.model.engines[1].reverser > 0.99, "deployed in the air")
		T.check(s:isFinite(), "finite")
		T.check(r.thrust < 0.5 * s.model.engines[2].n1 * 1e9, "finite thrust")
		T.check(math.abs(r.beta) > math.rad(1) or math.abs(s.wy) > 0.02, "yaws")
	end)

	T.test("compressor stall: thrust surges, throttling back clears it", function()
		local s = cruise(meridian)
		s.ctl.throttle = 0.9
		run(s, 5)
		Hazards.apply(s.model, { id = "t", message = "", actions = { { op = "failure", kind = "engineSurge", index = 1 } } })
		local lo, hi = math.huge, 0
		for _ = 1, 300 do
			s:frame()
			lo = math.min(lo, s.model.result.thrust)
			hi = math.max(hi, s.model.result.thrust)
		end
		T.check(s.model.result.surging or s.model.failures.engineSurge, "surging")
		T.check(hi > lo * 1.2, string.format("thrust swings (%.0f..%.0f)", lo, hi))
		s.ctl.throttle = 0.3
		run(s, 4)
		T.check(s.model.failures.engineSurge == nil, "cleared after 3 s throttled back")
	end)

	T.test("random failure can pick the new systems failures too", function()
		local seen = {}
		for seed = 1, 200 do
			local fm = fresh(meridian)
			local plan = Hazards.randomFailure(fm, rngFrom(seed))
			seen[plan.id] = true
		end
		local n = 0
		for _ in seen do
			n += 1
		end
		T.check(n >= 15, `variety ({n} kinds)`)
	end)
end }
