--!nonstrict
-- Rockets: the parts catalogue, design checks, staging, the flight physics round the
-- small planet, the autopilot (to orbit and back home), where the game draws the rocket,
-- and the rocket model builder against the Roblox mock.
local Rocket = require("../src/shared/Rocket")
local Pilot = require("../src/shared/RocketPilot")
local U = require("../src/shared/Units")
local Mock = require("./RobloxMock")

local SPM = U.STUDS_PER_METER
local PAD = (Rocket.SITE.padTop + 0.6) * U.METERS_PER_STUD
local SEA = { ground = 0, water = true }

local function finite(x)
	return x == x and x ~= math.huge and x ~= -math.huge
end

-- Fly a design with the autopilot to orbit. Returns the state, the pilot and the time.
local function flyToOrbit(design, maxT)
	local s = Rocket.newState(design, PAD)
	local p = Pilot.new("orbit")
	local t, dt = 0, 1 / 30
	while t < (maxT or 1500) and not p.done and not s.crashed do
		local input, st = Pilot.update(p, s, dt)
		if st then
			Rocket.stage(s)
		end
		Rocket.advance(s, input, dt, 1, SEA)
		t += dt
	end
	return s, p, t
end

local function comeHome(s)
	local p = Pilot.new("home")
	local t, dt = 0, 1 / 30
	local events = {}
	while t < 6000 and not s.landed and not s.crashed do
		local input, st = Pilot.update(p, s, dt)
		if st then
			Rocket.stage(s)
		end
		local w = math.min(10, Rocket.maxWarp(s))
		for _, e in Rocket.advance(s, input, dt, w, SEA) do
			table.insert(events, e)
		end
		t += dt * w
	end
	return p, events
end

local hasSrc, src = pcall(require, "./generated/RocketBuilder_src")
local builderOk, Builder
if hasSrc then
	builderOk, Builder = pcall(Mock.loadModule, src, "RocketBuilder", "../src/shared/", function(path)
		return require(path)
	end)
else
	builderOk, Builder = false, "run tests/run.sh (it embeds the builder source first)"
end

return { name = "Rockets: workshop, staging, spaceflight", run = function(T)
	-- Catalogue and designs ---------------------------------------------------------
	T.test("every part has a unique id, a category, a size and sane numbers", function()
		local cats = {}
		for _, c in Rocket.CATEGORIES do
			cats[c.id] = true
		end
		local seen = {}
		for _, p in Rocket.PARTS do
			T.check(not seen[p.id], "duplicate " .. p.id)
			seen[p.id] = true
			T.check(cats[p.category], p.id .. " category")
			T.check(Rocket.DIAMETERS[p.size], p.id .. " size")
			T.check(p.dry > 0, p.id .. " has mass")
			T.check(p.attach == (p.height == 0), p.id .. ": only attached parts have no stack height")
			if p.thrust > 0 then
				T.check(p.ispVac > 0 and p.ispSL > 0 and p.ispSL <= p.ispVac, p.id .. " isp")
			end
			T.check(#p.desc > 10, p.id .. " has a description")
		end
	end)
	T.test("every ready-made rocket is valid and can reach space", function()
		for _, pr in Rocket.PRESETS do
			local d = Rocket.fromPreset(pr.id)
			local info = Rocket.analyze(d)
			T.check(info.ok, pr.id .. ": " .. table.concat(info.problems, "; "))
			T.check(info.canSpace, pr.id .. " can reach space")
			T.check(info.launchTwr > 1.3, pr.id .. " lifts off briskly")
		end
	end)
	T.test("sanitize accepts good designs and rejects bad input", function()
		T.check(Rocket.sanitize(nil) == nil)
		T.check(Rocket.sanitize({ parts = "pod" }) == nil)
		T.check(Rocket.sanitize({ parts = {} }) == nil)
		T.check(Rocket.sanitize({ parts = { "pod", "warp_drive" } }) == nil, "unknown part")
		T.check(Rocket.sanitize({ parts = { "pod", 5 } }) == nil, "not a string")
		local d = Rocket.sanitize({ parts = { "pod", "tank_s", "eng_s" }, colors = { 4, 0 / 0, 99 }, name = string.rep("x", 100) })
		T.check(d and #d.parts == 3)
		T.check(d.colors[1] == 4 and d.colors[2] >= 1 and d.colors[3] <= #Rocket.COLORS, "bad colours replaced")
		T.check(#d.name <= 24, "name trimmed")
		local long = {}
		for i = 1, 100 do
			long[i] = "tank_s_short"
		end
		T.check(#Rocket.sanitize({ parts = long }).parts == Rocket.MAX_PARTS, "trimmed to the part limit")
	end)
	T.test("analyze catches rockets that can't fly", function()
		local function problems(parts)
			return Rocket.analyze({ parts = parts, colors = {} }).problems
		end
		T.check(#problems({ "tank_s", "eng_s" }) > 0, "no command part")
		T.check(#problems({ "pod", "tank_s" }) > 0, "no engine")
		T.check(#problems({ "pod", "probe", "tank_s", "eng_s" }) > 0, "two command parts")
		T.check(#problems({ "pod", "tank_l_xl", "tank_l_xl", "eng_tiny" }) > 0, "too heavy")
		T.check(#problems({ "pod", "tank_s", "eng_s", "dec_s" }) > 0, "decoupler at the bottom")
		T.check(#problems({ "tank_s", "eng_vac", "dec_s", "pod", "tank_s", "eng_s" }) > 0, "command part in a lower stage")
		T.check(#problems({ "fins", "pod", "tank_s", "eng_s" }) > 0, "fins with nothing above")
		T.check(#problems({ "pod", "tank_s", "eng_s" }) == 0, "a simple rocket is fine")
		local w = Rocket.analyze({ parts = { "pod", "tank_s", "eng_s" }, colors = {} }).warnings
		T.check(#w > 0, "warns about the missing parachute")
	end)
	T.test("stages: bottom first, delta-v adds up, TWR at launch", function()
		local info = Rocket.analyze(Rocket.fromPreset("orbiter"))
		T.check(info.sections == 3, "three sections (capsule, upper, lower)")
		T.check(info.stages[1].section == 3 and info.stages[1].twr > 1.5, "first stage lifts off")
		T.check(info.stages[2].dv > 1500, "upper stage has real push")
		local sum = 0
		for _, st in info.stages do
			sum += st.dv
		end
		T.near(sum, info.totalDv, 1, "total")
		T.check(info.canOrbit, "can reach orbit")
		T.check(not Rocket.analyze(Rocket.fromPreset("hopper")).canOrbit, "the hopper can't")
	end)

	-- Staging and physics ------------------------------------------------------------
	T.test("sits on the pad until lit; lifts off when thrust beats weight", function()
		local s = Rocket.newState(Rocket.fromPreset("hopper"), PAD)
		Rocket.advance(s, { throttle = 1 }, 1, 1, SEA)
		T.check(s.landed and Rocket.altitude(s) < PAD + 0.01, "stays put unlit")
		local ev = Rocket.stage(s)
		T.check(ev[1].kind == "ignite")
		local all = Rocket.advance(s, { throttle = 1 }, 0.5, 1, SEA)
		T.check(not s.landed and all[1] and all[1].kind == "liftoff", "liftoff")
		Rocket.advance(s, { throttle = 1 }, 3, 1, SEA)
		T.check(Rocket.altitude(s) > PAD + 30, "climbing")
	end)
	T.test("throttle at zero: lit but stays on the pad", function()
		local s = Rocket.newState(Rocket.fromPreset("hopper"), PAD)
		Rocket.stage(s)
		Rocket.advance(s, { throttle = 0 }, 2, 1, SEA)
		T.check(s.landed)
	end)
	T.test("staging drops the lowest section, then arms the parachute", function()
		local s = Rocket.newState(Rocket.fromPreset("orbiter"), PAD)
		T.check(Rocket.stage(s)[1].kind == "ignite")
		local ev = Rocket.stage(s)
		T.check(ev[1].kind == "drop" and ev[1].section == 3 and s.bottom == 2)
		local m2 = Rocket.mass(s)
		T.check(m2 < 6000, "the big first stage is gone: " .. m2)
		Rocket.stage(s)
		T.check(s.bottom == 1)
		T.check(Rocket.stage(s)[1].kind == "chute_armed" and s.chute == "armed")
		T.check(Rocket.stage(s)[1].kind == "nothing")
	end)
	T.test("side boosters burn out and drop by themselves", function()
		local s = Rocket.newState(Rocket.fromPreset("heavy"), PAD)
		local m0 = Rocket.mass(s)
		Rocket.stage(s)
		local dropped = false
		for _ = 1, 200 * 30 do
			for _, e in Rocket.step(s, { throttle = 1, hold = "up" }, 1 / 30, SEA) do
				if e.kind == "boosters" then
					dropped = true
				end
			end
			if dropped then
				break
			end
		end
		T.check(dropped, "boosters dropped")
		T.check(Rocket.mass(s) < m0 - 20000, "lighter by the boosters and fuel")
	end)
	T.test("a circular orbit stays circular, also at 50x time warp", function()
		local s = Rocket.newState(Rocket.fromPreset("orbiter"), PAD)
		local r = Rocket.PLANET_RADIUS + 60000
		s.x, s.y, s.landed, s.launched = 0, r, false, true
		s.vx, s.vy = math.sqrt(Rocket.MU / r), 0
		local o = Rocket.orbit(s)
		T.near(o.apo, 60000, 5, "apo")
		T.near(o.peri, 60000, 5, "peri")
		T.check(Rocket.canWarp(s) and Rocket.maxWarp(s) == 50, "warp allowed when coasting in space")
		local t = 0
		while t < o.period do
			Rocket.advance(s, { throttle = 0 }, 1 / 30, 50, SEA)
			t += 50 / 30
		end
		local o2 = Rocket.orbit(s)
		T.near(o2.peri, 60000, 600, "peri after a full orbit")
		T.near(o2.apo, 60000, 600, "apo after a full orbit")
		T.near(Rocket.altitude(s), 60000, 600, "height")
	end)
	T.test("no time warp while burning, in the air, or on the ground", function()
		local s = Rocket.newState(Rocket.fromPreset("orbiter"), PAD)
		T.check(Rocket.maxWarp(s) == 1, "on the pad")
		Rocket.stage(s)
		Rocket.advance(s, { throttle = 1 }, 2, 1, SEA)
		T.check(Rocket.maxWarp(s) == 1, "burning")
	end)
	T.test("falling with no parachute crashes; the parachute lands softly", function()
		local function drop(chute)
			local parts = if chute then { "chute_s", "pod", "tank_s_short", "eng_tiny" } else { "pod", "tank_s_short", "eng_tiny" }
			local s = Rocket.newState({ parts = parts, colors = {} }, 0)
			s.y = Rocket.PLANET_RADIUS + 8000
			s.landed, s.launched = false, true
			s.angle = math.pi -- falling base first
			if chute then
				Rocket.armChute(s)
			end
			local last
			for _ = 1, 30 * 2000 do
				for _, e in Rocket.step(s, { throttle = 0 }, 1 / 30, SEA) do
					if e.kind == "crash" or e.kind == "landed" then
						last = e
					end
				end
				if last then
					break
				end
			end
			return last
		end
		local a = drop(false)
		T.check(a and a.kind == "crash", "no chute: crash")
		local b = drop(true)
		T.check(b and b.kind == "landed" and b.speed < Rocket.WATER_CRASH_SPEED, "chute: lands at " .. tostring(b and b.speed))
	end)
	-- a short hop: burn, cut the engine, float down under a parachute big enough for a
	-- rocket that still has most of its fuel
	local function hopAndLand(env)
		local s = Rocket.newState({ parts = { "chute_l", "pod", "tank_s", "eng_s", "fins" }, colors = {} }, PAD)
		Rocket.stage(s)
		Rocket.advance(s, { throttle = 1 }, 3, 1, env)
		Rocket.armChute(s)
		local kinds = {}
		for _ = 1, 30 * 600 do
			for _, e in Rocket.step(s, { throttle = 0 }, 1 / 30, env) do
				kinds[e.kind] = e
			end
			if s.landed or s.crashed then
				break
			end
		end
		return s, kinds
	end
	for _, env in { { ground = PAD, water = false }, SEA } do
		local where = if env.water then "sea" else "ground"
		T.test("after a soft touchdown (" .. where .. ") the rocket takes off again with fuel left", function()
			local s, kinds = hopAndLand(env)
			T.check(s.landed and not s.crashed, "landed softly")
			T.check(kinds.chute_open ~= nil and kinds.landed ~= nil, "parachute opened, touchdown reported")
			T.check(s.chute == "stowed", "the parachute is packed again: " .. s.chute)
			local left = Rocket.stageFuel(s)
			T.check(left > 0, "fuel left: " .. left)
			local all = Rocket.advance(s, { throttle = 0 }, 1, 1, env)
			T.check(s.landed and #all == 0, "stays down with the throttle closed")
			all = Rocket.advance(s, { throttle = 1 }, 0.5, 1, env)
			local took = false
			for _, e in all do
				T.check(e.kind ~= "liftoff" and e.kind ~= "crash", "no " .. e.kind)
				took = took or e.kind == "takeoff"
			end
			T.check(took and not s.landed, "takeoff")
			local h0 = Rocket.altitude(s)
			Rocket.advance(s, { throttle = 1 }, 2, 1, env)
			T.check(Rocket.altitude(s) > h0 + 10, "climbing again")
			T.check(Rocket.armChute(s)[1].kind == "chute_armed", "the parachute can be armed for the next landing")
		end)
	end
	T.test("after a touchdown with the tanks empty the rocket stays down", function()
		local s = hopAndLand({ ground = PAD, water = false })
		T.check(s.landed and not s.crashed, "landed softly")
		for i in s.fuel do
			s.fuel[i] = 0
		end
		Rocket.advance(s, { throttle = 1 }, 3, 1, { ground = PAD, water = false })
		T.check(s.landed, "can't lift off with no fuel")
	end)
	T.test("air drag: a coasting rocket slows faster low down than high up", function()
		local function decel(h)
			local s = Rocket.newState(Rocket.fromPreset("hopper"), 0)
			s.y = Rocket.PLANET_RADIUS + h
			s.landed, s.launched = false, true
			s.vy = 600
			Rocket.step(s, { throttle = 0 }, 0.05, SEA)
			return s.lastDrag
		end
		T.check(decel(1000) > decel(15000) * 5, "thick air drags more")
		T.check(decel(Rocket.ATMO_TOP + 1000) == 0, "no air in space")
	end)
	T.test("engines lose push in thick air (vacuum engine most)", function()
		local d = { parts = { "probe", "tank_s", "eng_vac" }, colors = {} }
		local s = Rocket.newState(d, 0)
		Rocket.stage(s)
		Rocket.step(s, { throttle = 1 }, 0.01, SEA)
		local low = s.lastThrust
		s.y = Rocket.PLANET_RADIUS + 50000
		s.landed = false
		Rocket.step(s, { throttle = 1 }, 0.01, SEA)
		T.check(low < s.lastThrust * 0.5, "vacuum engine is weak at sea level")
	end)

	-- Autopilot ------------------------------------------------------------------------
	for _, id in { "orbiter", "heavy", "probe" } do
		T.test(id .. ": the autopilot flies it to a stable orbit", function()
			local s, p, t = flyToOrbit(Rocket.fromPreset(id))
			T.check(not s.crashed, "no crash")
			T.check(s.reachedSpace and s.reachedOrbit, string.format("orbit (phase %s, %s, t %.0f)", p.phase, tostring(p.message), t))
			local o = Rocket.orbit(s)
			T.check(o.peri > Rocket.ATMO_TOP, "periapsis above the air: " .. o.peri)
		end)
	end
	T.test("hopper: the autopilot gets it to space (but not orbit)", function()
		local s = flyToOrbit(Rocket.fromPreset("hopper"))
		T.check(s.reachedSpace and not s.reachedOrbit)
	end)
	for _, id in { "orbiter", "heavy" } do
		T.test(id .. ": comes home from orbit and lands under the parachute", function()
			local s = flyToOrbit(Rocket.fromPreset(id))
			T.check(s.reachedOrbit, "got to orbit first")
			local p, events = comeHome(s)
			local opened = false
			for _, e in events do
				if e.kind == "chute_open" then
					opened = true
				end
			end
			T.check(opened, "parachute opened")
			T.check(s.landed and not s.crashed, "landed safely (" .. tostring(p.phase) .. ")")
			T.check(s.bottom == 1, "only the capsule comes back")
		end)
	end
	T.test("hopper: falls back from space and lands under the parachute", function()
		local s = flyToOrbit(Rocket.fromPreset("hopper"))
		comeHome(s)
		T.check(s.landed and not s.crashed)
	end)
	T.test("a player can fly the hopper to space by hand", function()
		-- full throttle, lean 20 degrees downrange after 5 s, then hold forward
		local s = Rocket.newState(Rocket.fromPreset("hopper"), PAD)
		Rocket.stage(s)
		local t = 0
		while t < 200 and not s.crashed and not s.reachedSpace do
			local input = { throttle = 1 }
			if t > 5 and t < 7 then
				input.turn = 0.2
			elseif t >= 7 then
				input.hold = "prograde"
			end
			Rocket.advance(s, input, 1 / 30, 1, SEA)
			t += 1 / 30
		end
		T.check(s.reachedSpace, "reached space; top " .. s.maxAlt)
	end)
	T.test("a tall rocket with fins stays pointed through the thick air", function()
		local s = Rocket.newState(Rocket.fromPreset("orbiter"), PAD)
		Rocket.stage(s)
		local worst = 0
		for _ = 1, 30 * 40 do
			Rocket.advance(s, { throttle = 1 }, 1 / 30, 1, SEA)
			local pro = Rocket.progradeAngle(s)
			if pro and Rocket.altitude(s) > 500 then
				worst = math.max(worst, math.abs(Rocket.wrapPi(s.angle - pro)))
			end
		end
		T.check(worst < math.rad(5), "angle of attack stayed small: " .. math.deg(worst))
	end)

	-- Where the game draws it ----------------------------------------------------------
	T.test("placement: the map low down, the planet view up high, with a gap to stop flicker", function()
		local s = Rocket.newState(Rocket.fromPreset("hopper"), PAD)
		T.check(Rocket.placement(s).view == "world")
		s.y = Rocket.PLANET_RADIUS + Rocket.WORLD_TOP + 200
		T.check(Rocket.placement(s).view == "world", "inside the gap: no switch")
		s.y = Rocket.PLANET_RADIUS + Rocket.WORLD_TOP + 800
		local p = Rocket.placement(s)
		T.check(p.view == "space" and p.changed, "switched to space")
		s.y = Rocket.PLANET_RADIUS + Rocket.WORLD_TOP - 200
		T.check(Rocket.placement(s).view == "space", "gap on the way down too")
		s.y = Rocket.PLANET_RADIUS + Rocket.WORLD_TOP - 800
		T.check(Rocket.placement(s).view == "world")
	end)
	T.test("placement: coming down far away puts the rocket a few km short of the island", function()
		local s = Rocket.newState(Rocket.fromPreset("hopper"), PAD)
		s.view = "space"
		local R = Rocket.PLANET_RADIUS
		local phi = 2.0 -- a third of the way round the planet
		local r = R + 11000
		s.x, s.y = r * math.sin(phi), r * math.cos(phi)
		-- moving downrange (east) at 300 m/s
		s.vx, s.vy = 300 * math.cos(phi), -300 * math.sin(phi)
		local p = Rocket.placement(s)
		T.check(p.view == "world")
		T.near(p.down, -8000, 1, "8 km short, moving toward the island")
		T.near(p.h, 11000, 1, "height kept")
	end)
	T.test("placement: tilt is the lean from local up", function()
		local s = Rocket.newState(Rocket.fromPreset("hopper"), PAD)
		T.near(Rocket.placement(s).tilt, 0, 1e-9)
		s.angle = math.rad(30)
		T.near(Rocket.placement(s).tilt, math.rad(30), 1e-9)
	end)
	T.test("orbit numbers: escape is reported, and the path ends at the ground", function()
		local s = Rocket.newState(Rocket.fromPreset("hopper"), PAD)
		s.landed = false
		s.vy = 5000
		T.check(Rocket.orbit(s).apo == math.huge, "escape")
		s.vy = 500
		local pts = Rocket.path(s, 64)
		local last = pts[#pts]
		T.check(math.sqrt(last[1] ^ 2 + last[2] ^ 2) <= Rocket.PLANET_RADIUS + 50, "path stops at the ground")
	end)

	-- Robustness -------------------------------------------------------------------------
	T.test("40 random designs: analyze and 60 s of flight stay finite", function()
		local ids = {}
		for _, p in Rocket.PARTS do
			table.insert(ids, p.id)
		end
		local seed = 12345
		local function rnd(n)
			seed = (seed * 1103515245 + 12345) % 2147483648
			return seed % n + 1
		end
		for _ = 1, 40 do
			local parts = { "pod" }
			for _ = 1, rnd(10) do
				table.insert(parts, ids[rnd(#ids)])
			end
			local d = Rocket.sanitize({ parts = parts })
			T.check(d ~= nil)
			local info = Rocket.analyze(d)
			T.check(finite(info.totalDv) and finite(info.mass))
			local s = Rocket.newState(d, PAD)
			local turn = 0
			for i = 1, 60 * 10 do
				if i % 100 == 0 then
					Rocket.stage(s)
					turn = (rnd(3) - 2)
				end
				Rocket.advance(s, { throttle = 1, turn = turn }, 0.1, 1, SEA)
			end
			T.check(finite(s.x) and finite(s.y) and finite(s.vx) and finite(s.angle), "finite state")
		end
	end)

	-- Builder ------------------------------------------------------------------------------
	T.test("the rocket builder loads", function()
		T.check(builderOk, tostring(Builder))
	end)
	if not builderOk then
		return
	end
	for _, pr in Rocket.PRESETS do
		T.test(pr.name .. ": builds a welded model with flames and a seat", function()
			local d = Rocket.fromPreset(pr.id)
			local model, height, count = Builder.build(d, Mock.CFrame.new(0, 100, 0), true)
			T.check(model.PrimaryPart and model.PrimaryPart.Name == "Root")
			T.near(height, Rocket.analyze(d).height * SPM, 0.01, "stack height")
			T.check(count < 400, "part budget: " .. count)
			local nozzles, engines, chutes, welds, seat = 0, 0, 0, 0, false
			for _, id in d.parts do
				local p = Rocket.byId[id]
				if p.thrust > 0 then
					engines += if p.attach then 2 else 1
				end
			end
			for _, a in model.PrimaryPart:GetChildren() do
				if a.ClassName == "Attachment" and a.Name == "Nozzle" then
					nozzles += 1
					T.check(a:GetAttribute("PartIndex") and a:GetAttribute("Section"), "nozzle tagged")
				elseif a.ClassName == "Attachment" and a.Name == "Chute" then
					chutes += 1
				end
			end
			T.check(nozzles == engines, string.format("one flame per engine (%d, %d)", nozzles, engines))
			for _, dsc in model:GetDescendants() do
				if dsc:IsA("BasePart") and dsc ~= model.PrimaryPart then
					local s = dsc.Size
					T.check(s.X > 0 and s.Y > 0 and s.Z > 0 and s.X <= 2048 and s.Y <= 2048 and s.Z <= 2048, "part size")
					if dsc.Name == "PilotSeat" then
						seat = true
					else
						T.check(dsc:GetAttribute("PartIndex") ~= nil and dsc:GetAttribute("Section") ~= nil, "part tagged")
					end
					T.check(dsc.CanCollide == false, "rocket parts don't collide")
				elseif dsc.ClassName == "WeldConstraint" then
					welds += 1
				end
			end
			T.check(seat, "pilot seat")
			T.check(welds == count - 1, "every part welded to the root")
			local hasChute = false
			for _, id in d.parts do
				if Rocket.byId[id].chute > 0 then
					hasChute = true
				end
			end
			T.check((chutes > 0) == hasChute, "a canopy marker where there's a parachute")
		end)
	end
	T.test("preview builds have no welds", function()
		local model = Builder.build(Rocket.fromPreset("orbiter"), Mock.CFrame.new(), false)
		for _, dsc in model:GetDescendants() do
			T.check(dsc.ClassName ~= "WeldConstraint")
		end
	end)
end }
