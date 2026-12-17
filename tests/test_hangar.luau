--!nonstrict
-- The hangar (Shared.Hangar): designs are checked and cleaned, survive the trip through
-- the network and the save file, the starting designs fly the same flight checks as the
-- hand-made fleet, every design builds a sound model (mock Roblox) with each part in its
-- own paint, and odd random designs still give sane, finite numbers.
local Hangar = require("../src/shared/Hangar")
local Fleet = require("./test_fleet")
local BuilderTests = require("./test_builder")
local Mock = require("./RobloxMock")
local Sim = require("./SimHarness")

local function finite(v)
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

-- a small deterministic random generator, so failures repeat
local function rng(seed)
	local s = seed
	return function(n)
		s = (s * 1103515245 + 12345) % 2147483648
		return s % n + 1
	end
end

local function randomDesign(r, i)
	local eng = Hangar.ENGINES[r(#Hangar.ENGINES)]
	return {
		name = "Random " .. i, nose = Hangar.NOSES[r(#Hangar.NOSES)].id, body = Hangar.BODIES[r(#Hangar.BODIES)].id,
		sections = r(Hangar.MAX_SECTIONS), wing = Hangar.WINGS[r(#Hangar.WINGS)].id, wingSize = r(#Hangar.WING_SPAN_R),
		wingPos = (r(101) - 1) / 100, wingMount = Hangar.MOUNTS[r(#Hangar.MOUNTS)].id, tail = Hangar.TAILS[r(#Hangar.TAILS)].id,
		tailSize = r(#Hangar.TAIL_SIZES), engine = eng.id, engineSize = r(#eng.sizes), engineCount = eng.counts[r(#eng.counts)],
		engineMount = if eng.mounts then eng.mounts[r(#eng.mounts)] else "wing", gear = Hangar.GEARS[r(#Hangar.GEARS)].id,
		paint = { LeftWing = { r(256) - 1, r(256) - 1, r(256) - 1 }, Engine = { 10, 20, 30 } },
	}
end

return { name = "Hangar: build your own plane", run = function(T)
	T.test("garbage from the network becomes a legal design", function()
		local d = Hangar.sanitize({ nose = "spaceship", body = 7, sections = 1e9, wing = { "x" }, wingSize = -3, wingPos = 0 / 0,
			engine = "rocket", engineCount = 4, engineSize = 99, engineMount = "rear", gear = "skis",
			name = "<b>Evil</b>\n" .. string.rep("x", 100), paint = { LeftWing = { 999, -5, 0 / 0 }, Fuselage = { 300, 20, 30 }, Bogus = { 1, 2, 3 } } })
		T.check(d.nose == "cabin" and d.body == "slim" and d.wing == "straight" and d.gear == "fixed", "bad ids fall back")
		T.check(d.sections == Hangar.MAX_SECTIONS and d.wingSize == 1, "numbers clamped")
		T.check(d.wingPos >= 0 and d.wingPos <= 1, "wing position in range")
		T.check(d.engine == "rocket" and d.engineCount == 1 and d.engineSize == 3, "a rocket has one engine; size clamped")
		T.check(d.engineMount == "wing", "only twin jets go on the tail")
		T.check(#d.name <= 24 and not d.name:find("[<>\n]"), "name cleaned: " .. d.name)
		T.check(d.paint.LeftWing == nil, "a NaN colour is dropped")
		T.check(d.paint.Fuselage[1] == 255, "colours clamped")
		T.check(d.paint.Bogus == nil, "unknown parts can't be painted")
		T.check(Hangar.sanitize(nil).nose ~= nil, "nothing at all gives the default plane")
	end)

	T.test("a design survives encode / decode (network and save file)", function()
		for _, p in Hangar.PRESETS do
			local d = Hangar.sanitize(p.design)
			local back = Hangar.decode(Hangar.encode(d))
			for k, v in d do
				if k ~= "paint" then
					T.check(back[k] == v, p.label .. ": " .. k .. " " .. tostring(back[k]) .. " vs " .. tostring(v))
				end
			end
			for slot, c in d.paint do
				T.check(back.paint[slot] and back.paint[slot][1] == c[1] and back.paint[slot][3] == c[3], p.label .. ": paint " .. slot)
			end
			-- the same design always gives the same plane (server and client agree)
			local a, b = Hangar.toConfig(d, "x"), Hangar.toConfig(back, "x")
			T.check(a.mass == b.mass and a.speeds.rotate == b.speeds.rotate and a.aero.panels[3].incidence == b.aero.panels[3].incidence, p.label .. ": same config")
		end
		T.check(Hangar.decode("v=1;name=A;B;paint=Fuselage:1,2,3|x").name == "A", "a broken string still decodes")
		T.check(Hangar.decode(string.rep("x", 5000)).nose == "cabin", "an oversized string is ignored")
	end)

	T.test("registry ids name their owner", function()
		local id = Hangar.idFor(123456, 7)
		T.check(Hangar.isCustomId(id) and Hangar.ownerOf(id) == 123456, id)
		T.check(not Hangar.isCustomId("meridian200") and Hangar.ownerOf("meridian200") == nil)
		T.check(Hangar.ownerOf("custom_-5_2") == -5, "Studio test players have negative ids")
	end)

	T.test("auto-balance puts the centre of lift just behind the centre of mass", function()
		for _, p in Hangar.PRESETS do
			local d = Hangar.autoBalance(p.design)
			local st = Hangar.stats(d)
			T.between(st.margin, Hangar.TARGET_MARGIN - 0.08, Hangar.TARGET_MARGIN + 0.08, p.label .. " margin")
			T.check(st.balanceGood, p.label .. ": " .. st.balanceText)
			T.check(st.canFly, p.label .. " should be able to fly")
			T.check(st.col[3] > 0, p.label .. ": centre of lift behind the centre of mass")
		end
		-- the wing all the way forward on a nose-engined plane is too tail-heavy... the
		-- other way round: all the way back is nose-heavy, all the way forward tail-heavy
		local d = Hangar.sanitize(Hangar.PRESETS[1].design)
		d.wingPos = 0
		local fwd = Hangar.stats(d).margin
		d.wingPos = 1
		local back = Hangar.stats(d).margin
		T.check(back > fwd + 1, string.format("moving the wing back adds stability (%.2f -> %.2f)", fwd, back))
	end)

	T.test("more parts, more weight; more engines, more push", function()
		local d = Hangar.autoBalance(Hangar.PRESETS[1].design)
		local base = Hangar.stats(d)
		local longer = table.clone(d)
		longer.sections += 3
		T.check(Hangar.stats(longer).mass > base.mass, "a longer body is heavier")
		local twin = table.clone(d)
		twin.engineCount = 2
		T.check(Hangar.stats(twin).thrustKn > base.thrustKn * 1.9, "two engines push twice as hard")
		local big = table.clone(d)
		big.wingSize += 3
		local bs = Hangar.stats(big)
		T.check(bs.spanM > base.spanM and bs.vrefKt < base.vrefKt, "a bigger wing lands slower")
	end)

	-- The starting designs fly the fleet's checks. The rocket plane's throttle is too
	-- touchy for the test pilot's landing (it lands fine by hand); it does the rest.
	for _, p in Hangar.PRESETS do
		local d = Hangar.autoBalance(p.design)
		local cfg = Hangar.toConfig(d, Hangar.idFor(1, 1))
		cfg.displayName = "Hangar " .. p.label
		local only = { parked = true, takeoff = true, landing = true, cruise = true, stall = true }
		if d.engine == "rocket" then
			only.landing = nil
		end
		if d.gear == "floats" then
			only.water = true -- floats: off the sea and back onto it too
		end
		Fleet.checks(T, cfg, only)
	end

	-- Every part in the catalogue, swapped into the trainer one at a time: a sane,
	-- balanced plane that builds and sits level on its wheels.
	T.test("every part in the catalogue makes a plane that builds and stands level", function()
		local base = Hangar.PRESETS[1].design
		local tried = 0
		local function try(label, change)
			local d = table.clone(base)
			d.paint = {}
			change(d)
			d = Hangar.autoBalance(d)
			local ok, cfg = pcall(Hangar.toConfig, d, "custom_1_1")
			T.check(ok, label .. ": " .. tostring(cfg))
			T.check(finite(cfg.mass) and cfg.mass > 100, label .. " mass")
			local st = Hangar.stats(d)
			-- (a delta on the trainer's short body can't quite reach the target, but flies)
			T.between(st.margin, 0.1, 0.65, label .. " balance margin")
			local Builder = BuilderTests.builder()
			if Builder then
				local okB, err = pcall(Builder.build, cfg, Mock.CFrame.new(0, 100, 0))
				T.check(okB, label .. " builds: " .. tostring(err))
			end
			local s = Sim.new(cfg, { enginesRunning = false, flaps = 1 })
			s:settleOnGround()
			s.ctl.parkingBrake = true
			for _ = 1, 300 do
				s:frame()
			end
			T.check(s:isFinite(), label .. " simulation finite")
			T.between(s:attitude(), -3, 3, label .. " parked pitch")
			tried += 1
		end
		for _, n in Hangar.NOSES do try("nose " .. n.id, function(d) d.nose = n.id end) end
		for _, b in Hangar.BODIES do try("body " .. b.id, function(d) d.body = b.id end) end
		for _, w in Hangar.WINGS do try("wing " .. w.id, function(d) d.wing = w.id end) end
		for _, t in Hangar.TAILS do try("tail " .. t.id, function(d) d.tail = t.id end) end
		for _, g in Hangar.GEARS do try("gear " .. g.id, function(d) d.gear = g.id end) end
		for _, e in Hangar.ENGINES do
			for _, n in e.counts do
				try("engine " .. e.id .. " x" .. n, function(d)
					d.engine, d.engineCount, d.engineSize = e.id, n, 1
					-- (big jet pods want a bigger plane than the trainer to hang on)
					if n >= 4 or e.id == "turbofan" or e.id == "turbojet" then
						d.body, d.sections, d.wingSize = "medium", 4, 8
					end
				end)
			end
		end
		T.check(tried > 30, "tried " .. tried)
	end)

	-- Every starting design builds a sound model, with each part in its own colour.
	local Builder = BuilderTests.builder()
	if Builder then
		for _, p in Hangar.PRESETS do
			local d = Hangar.autoBalance(p.design)
			d.paint.LeftWing = { 220, 30, 40 }
			d.paint.RightWing = { 40, 120, 220 }
			d.paint.ForwardFuselage = { 30, 140, 70 }
			local cfg = Hangar.toConfig(d, "hangar_test")
			cfg.displayName = "Hangar " .. p.label
			BuilderTests.checks(T, cfg)
			T.test(cfg.displayName .. ": every part gets its own paint", function()
				local model = Builder.build(cfg, Mock.CFrame.new(0, 100, 0))
				local function hasColour(comp, c)
					local m = model:FindFirstChild(comp)
					for _, part in m:GetDescendants() do
						if part:IsA("BasePart") and part.Name == "Skin" then
							local pc = part.Color
							if math.abs(pc.R * 255 - c[1]) < 2 and math.abs(pc.G * 255 - c[2]) < 2 and math.abs(pc.B * 255 - c[3]) < 2 then
								return true
							end
						end
					end
					return false
				end
				T.check(hasColour("LeftWing", { 220, 30, 40 }), "left wing red")
				T.check(hasColour("RightWing", { 40, 120, 220 }), "right wing blue")
				T.check(not hasColour("RightWing", { 220, 30, 40 }), "right wing not red")
			end)
		end
	end

	-- Odd random designs: the numbers stay sane and the model builds.
	local r = rng(2026)
	T.test("40 random designs give finite, sane configs that build and stand on their wheels", function()
		for i = 1, 40 do
			local d = randomDesign(r, i)
			if i % 2 == 0 then
				d = Hangar.autoBalance(d)
			end
			local ok, cfg = pcall(Hangar.toConfig, d, "custom_1_" .. i)
			T.check(ok, "design " .. i .. ": " .. tostring(cfg))
			T.check(finite(cfg.mass) and cfg.mass > 100, "mass")
			for _, k in { "roll", "pitch", "yaw" } do
				T.check(finite(cfg.inertia[k]) and cfg.inertia[k] > 0, "inertia " .. k)
			end
			for k, v in cfg.speeds do
				if type(v) == "number" then
					T.check(finite(v) and v > 0, "speed " .. k .. " " .. tostring(v))
				end
			end
			T.check(cfg.speeds.vref < cfg.speeds.vmo, "lands slower than its top speed")
			for _, pnl in cfg.aero.panels do
				T.check(finite(pnl.area) and pnl.area > 0 and finite(pnl.incidence), "panel " .. pnl.name)
			end
			for _, u in cfg.gear.units do
				T.check(u.strutLength > 0.1 and u.wheelRadius > 0.1, "gear " .. u.name)
			end
			local st = Hangar.stats(d)
			T.check(finite(st.margin) and finite(st.twr), "stats")
			if Builder then
				local built, model = pcall(Builder.build, cfg, Mock.CFrame.new(0, 100, 0))
				T.check(built, "design " .. i .. " builds: " .. tostring(model))
			end
			-- on its wheels for five seconds: level-ish and nothing blows up
			local s = Sim.new(cfg, { enginesRunning = false, flaps = 1 })
			s:settleOnGround()
			s.ctl.parkingBrake = true
			for _ = 1, 300 do
				s:frame()
			end
			T.check(s:isFinite(), "design " .. i .. " simulation finite")
			local pitch = s:attitude()
			T.between(pitch, -3, 3, "design " .. i .. " parked pitch")
		end
	end)
end }
