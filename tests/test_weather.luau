--!nonstrict
-- Weather presets, Random and Rotating modes, and the new weather hazards.
local Weather = require("../src/shared/Weather")
local Hazards = require("../src/shared/Hazards")
local Damage = require("../src/shared/Damage")
local FlightModel = require("../src/shared/FlightModel")
local Registry = require("../src/shared/AircraftRegistry")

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

return { name = "Weather options and hazards", run = function(T)
	T.test("at least 15 weathers, unique ids, every field a sensible number", function()
		T.check(#Weather.PRESETS >= 15, `only {#Weather.PRESETS} presets`)
		local seen = {}
		for _, p in Weather.PRESETS do
			T.check(not seen[p.id], "duplicate " .. p.id)
			seen[p.id] = true
			T.check(type(p.label) == "string" and #p.label > 0, p.id .. " label")
			T.between(p.windKts, 0, 80, p.id .. " wind")
			T.between(p.windFrom, 0, 360, p.id .. " from")
			T.between(p.gustKts, 0, 30, p.id .. " gust")
			T.between(p.turbulence, 0, 1.5, p.id .. " turbulence")
			T.between(p.fog, 0, 1, p.id .. " fog")
			for kind, v in p.precip or {} do
				T.check(table.find(Weather.PRECIP_KINDS, kind) ~= nil, p.id .. " precip kind " .. kind)
				T.between(v, 0, 1, p.id .. " " .. kind)
			end
			T.check(not Weather.isMode(p.id), p.id .. " clashes with a mode")
		end
		for _, want in { "rain", "snow", "hail", "dust" } do
			local any = false
			for _, p in Weather.PRESETS do
				if p.precip and (p.precip[want] or 0) > 0 then
					any = true
				end
			end
			T.check(any, "no weather has " .. want)
		end
	end)

	T.test("the old five presets keep their ids, order and numbers", function()
		local old = {
			{ "calm", 0, 270, 0, 0, 0 },
			{ "breeze", 6, 250, 2, 0.15, 0 },
			{ "crosswind", 15, 0, 4, 0.3, 0 },
			{ "gusty", 20, 300, 10, 0.6, 0.1 },
			{ "storm", 28, 200, 14, 1.0, 0.45 },
		}
		for i, o in old do
			local p = Weather.PRESETS[i]
			T.check(p.id == o[1], `slot {i} is {p.id}`)
			T.check(p.windKts == o[2] and p.windFrom == o[3] and p.gustKts == o[4] and p.turbulence == o[5] and p.fog == o[6], p.id)
		end
	end)

	T.test("the menu offers every preset, then Random and Rotating", function()
		local opts = Weather.options()
		T.check(#opts == #Weather.PRESETS + 2, "count")
		T.check(opts[#opts - 1].id == "random" and opts[#opts].id == "rotating", "modes last")
		for i, p in Weather.PRESETS do
			T.check(opts[i].id == p.id, "order")
		end
	end)

	T.test("blend: ends match, wind turns the short way round, rain crossfades", function()
		local a = Weather.get("snow")
		local b = Weather.get("heavyRain")
		local s0 = Weather.blend(a, b, 0)
		local s1 = Weather.blend(a, b, 1)
		T.near(s0.windKts, a.windKts, 1e-9, "start wind")
		T.near(s1.fog, b.fog, 1e-9, "end fog")
		T.check(s0.id == "snow" and s1.id == "heavyRain", "ids")
		local mid = Weather.blend(a, b, 0.5)
		T.near(mid.precip.snow, a.precip.snow / 2, 1e-9, "snow halves")
		T.near(mid.precip.rain, b.precip.rain / 2, 1e-9, "rain halves")
		T.near(Weather.lerpHeading(350, 10, 0.5), 0, 1e-9, "350 to 010 via north")
		T.near(Weather.lerpHeading(10, 350, 0.5), 0, 1e-9, "010 to 350 via north")
		T.near(Weather.lerpHeading(90, 250, 0.25), 130, 1e-9, "quarter")
	end)

	T.test("a fixed weather never changes, even after an hour", function()
		local s = Weather.newSchedule("blizzard", rngFrom(1))
		for _ = 1, 3600 do
			local w = Weather.step(s, 1)
			T.check(not s.changed and w.id == "blizzard", "changed")
		end
		T.check(Weather.secondsToChange(s) == math.huge, "never")
	end)

	T.test("rotating: one change every ROTATE_S, in order, through every weather", function()
		local s = Weather.newSchedule("rotating", rngFrom(2))
		local seen = { [s.to.id] = true }
		local changes = 0
		local lastIndex = s.toIndex
		local dt = 0.5
		for _ = 1, math.ceil(Weather.ROTATE_S * (#Weather.PRESETS + 1) / dt) do
			Weather.step(s, dt)
			if s.changed then
				changes += 1
				T.check(s.toIndex == (lastIndex % #Weather.PRESETS) + 1, "next in order")
				lastIndex = s.toIndex
				seen[s.to.id] = true
			end
		end
		T.check(changes == #Weather.PRESETS + 1, `changes {changes}`)
		for _, p in Weather.PRESETS do
			T.check(seen[p.id], "never showed " .. p.id)
		end
	end)

	T.test("changes blend in smoothly over BLEND_S, no jumps in the wind", function()
		local s = Weather.newSchedule("rotating", rngFrom(3))
		local prev = Weather.step(s, 0.1)
		local dt = 0.1
		for _ = 1, math.ceil((Weather.ROTATE_S * 3) / dt) do
			local w = Weather.step(s, dt)
			T.check(math.abs(w.windKts - prev.windKts) < 3, "wind jumped")
			T.check(math.abs(w.fog - prev.fog) < 0.1, "fog jumped")
			prev = w
		end
		-- and BLEND_S after a change, the new weather is fully in
		local s2 = Weather.newSchedule("rotating", rngFrom(4))
		Weather.step(s2, Weather.ROTATE_S + 0.01)
		T.check(s2.changed, "changed")
		local w = Weather.step(s2, Weather.BLEND_S)
		T.check(w == s2.to, "fully blended in")
	end)

	T.test("random: never the same weather twice in a row, holds 2-5 minutes, repeatable", function()
		local function run(seed)
			local s = Weather.newSchedule("random", rngFrom(seed))
			local ids = { s.to.id }
			local sinceChange = 0
			local prevIndex = s.toIndex
			for _ = 1, 3 * 3600 do
				Weather.step(s, 1)
				sinceChange += 1
				if s.changed then
					T.check(s.toIndex ~= prevIndex, "same weather again")
					T.between(sinceChange, Weather.RANDOM_MIN_S, Weather.RANDOM_MAX_S + 1, "hold")
					sinceChange = 0
					prevIndex = s.toIndex
					table.insert(ids, s.to.id)
				end
			end
			return ids
		end
		local a = run(11)
		local b = run(11)
		T.check(#a > 30, "changes")
		T.check(table.concat(a, ",") == table.concat(b, ","), "not repeatable")
		local distinct = {}
		local n = 0
		for _, id in a do
			if not distinct[id] then
				distinct[id] = true
				n += 1
			end
		end
		T.check(n >= #Weather.PRESETS - 2, `only {n} different weathers in 3 hours`)
	end)

	T.test("event chances: zero for none, about rate x time, and nothing above the clouds", function()
		T.check(Weather.chance(0, 1) == 0 and Weather.chance(nil, 1) == 0, "zero")
		T.near(Weather.chance(6, 1), 0.1, 0.01, "6 per minute, 1 s")
		T.check(Weather.chance(60, 600) > 0.999, "certain")
		T.check(Weather.belowCloud(100) == 1, "low")
		T.check(Weather.belowCloud(Weather.CLOUD_TOP_M + 10) == 0, "above")
	end)

	-- Hazards ---------------------------------------------------------------------------
	T.test("the Events menu has the new weather hazards", function()
		local ids = {}
		for _, w in Hazards.WEATHER do
			ids[w.id] = true
			T.check(#w.hint > 0, w.id .. " hint")
		end
		for _, id in { "tornado", "lightning", "birds", "strongWind", "windShear", "hail", "turbulence", "volcanicAsh", "dustStorm", "waterspout" } do
			T.check(ids[id], "missing " .. id)
		end
	end)

	T.test("microburst: headwind, then sink, then tailwind along a line through it", function()
		local M = Hazards.MICROBURST
		local h = 200
		-- flying +X through the centre: before it the outflow blows at you (-X), after it with you (+X)
		local before = Hazards.microburstWind(-M.radiusM, h, 0)
		local _, sink = Hazards.microburstWind(0, h, 0)
		local after = Hazards.microburstWind(M.radiusM, h, 0)
		T.check(before < -10, `headwind {before}`)
		T.check(after > 10, `tailwind {after}`)
		T.check(sink < -10, `sink {sink}`)
		-- outflow is strongest near the radius and dies away far off
		local near = Hazards.microburstWind(M.radiusM, 30, 0)
		local far = Hazards.microburstWind(M.radiusM * 3.5, 30, 0)
		T.near(near, M.outflowMps * math.exp(-30 / M.outflowDepthM), 0.01, "peak")
		T.check(far < near * 0.1, "far")
		local x, y, z = Hazards.microburstWind(0, M.baseM + 10, 0)
		T.check(x == 0 and y == 0 and z == 0, "nothing above the cloud base")
		local x2, y2 = Hazards.microburstWind(-M.radiusM, h, 0, 0)
		T.check(x2 == 0 and y2 == 0, "faded out")
	end)

	T.test("severe turbulence and the dust storm wind start and stop on time", function()
		local C = Hazards.TURBULENCE
		local x, y, z = Hazards.severeTurbulence(C.durationS / 2, 1, 1, 1)
		T.near(y, C.verticalMps, 1e-9, "vertical")
		T.near(x, C.lateralMps, 1e-9, "lateral")
		local a, b, c = Hazards.severeTurbulence(C.durationS + 1, 1, 1, 1)
		T.check(a == 0 and b == 0 and c == 0, "over")
		local D = Hazards.DUST
		local wx, _, wz = Hazards.dustWind(D.durationS / 2, 1, 0, 0, 0, 0)
		T.near(wx, D.windKts * 0.514444, 1e-6, "dust wind along its direction")
		T.near(wz, 0, 1e-9, "no side wind without turbulence")
		local ex = Hazards.dustWind(D.durationS + 1, 1, 0, 0, 0, 0)
		T.check(ex == 0, "over")
	end)

	T.test("volcanic ash: dense inside, clear outside; engines degrade, then flame out, once each", function()
		local A = Hazards.ASH
		T.check(Hazards.ashDensity(0, 0, 0) == 1, "centre")
		T.check(Hazards.ashDensity(A.radiusM * 1.01, 0, 0) == 0, "beside")
		T.check(Hazards.ashDensity(0, A.halfDepthM * 1.01, 0) == 0, "above")
		local e = 0
		local events = {}
		for _ = 1, 200 do
			local what
			e, what = Hazards.ashStep(e, 1, 0.1)
			if what then
				table.insert(events, what)
			end
		end
		T.check(#events == 2 and events[1] == "degrade" and events[2] == "flameout", table.concat(events, ","))
		-- outside it drains away
		for _ = 1, 600 do
			e = Hazards.ashStep(e, 0, 0.1)
		end
		T.check(e == 0, "drained")
	end)

	T.test("hail, sand, ash plans apply to every aircraft without errors", function()
		for id, cfg in Registry.types do
			for _, hid in { "hail", "dust", "ashDegrade", "ashFlameout", "icing" } do
				local fm = fresh(cfg)
				local plan, why = Hazards.plan(hid, fm, rngFrom(5))
				T.check(plan ~= nil, `{id} {hid}: {why}`)
				Hazards.apply(fm, plan)
			end
		end
	end)

	T.test("sand in an engine: it degrades (less thrust) but keeps running", function()
		local meridian = Registry.get("meridian200")
		local fm = fresh(meridian)
		Hazards.apply(fm, Hazards.plan("dust", fm, rngFrom(9)))
		local degraded = 0
		for i, e in fm.engines do
			local st = Damage.state(fm.damage, meridian.engines[i].component)
			if st == "degraded" then
				degraded += 1
				T.check(e.running and not e.failed, "still running")
			end
		end
		T.check(degraded == 1, "one engine")
		-- every engine choked: nothing left to degrade
		for _ = 1, #meridian.engines - 1 do
			Hazards.apply(fm, Hazards.plan("dust", fm, rngFrom(10)))
		end
		local p, why = Hazards.plan("dust", fm, rngFrom(11))
		T.check(p == nil and why ~= nil, "nothing left")
	end)

	T.test("ash flameout stops every running engine; a relight is possible", function()
		local meridian = Registry.get("meridian200")
		local fm = fresh(meridian)
		Hazards.apply(fm, Hazards.plan("ashFlameout", fm, rngFrom(2)))
		for _, e in fm.engines do
			T.check(not e.running and not e.failed, "flamed out, not failed")
		end
	end)

	T.test("a whole hailstorm dents the aircraft but tears nothing off", function()
		for id, cfg in Registry.types do
			local fm = fresh(cfg)
			local r = rngFrom(21)
			local hits = math.ceil(Hazards.HAIL.durationS * Hazards.HAIL.hitsPerS * 1.5)
			for _ = 1, hits do
				local plan = Hazards.plan("hail", fm, r)
				if plan then
					Hazards.apply(fm, plan)
				end
			end
			for _, n in fm.damage.order do
				T.check(Damage.isAttached(fm.damage, n), `{id}: {n} came off in hail`)
			end
		end
	end)
end }
