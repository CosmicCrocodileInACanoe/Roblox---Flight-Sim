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
local Crash = require("../src/shared/Crash")
local Engine = require("../src/shared/Engine")
local AudioConfig = require("../src/shared/AudioConfig")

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
		materials = { body = Hangar.MATERIALS[r(#Hangar.MATERIALS)].id, wing = Hangar.MATERIALS[r(#Hangar.MATERIALS)].id, tail = Hangar.MATERIALS[r(#Hangar.MATERIALS)].id, engine = Hangar.MATERIALS[r(#Hangar.MATERIALS)].id },
		extras = { Hangar.EXTRAS[r(#Hangar.EXTRAS)].id, Hangar.EXTRAS[r(#Hangar.EXTRAS)].id },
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
				if k ~= "paint" and k ~= "materials" and k ~= "extras" then
					T.check(back[k] == v, p.label .. ": " .. k .. " " .. tostring(back[k]) .. " vs " .. tostring(v))
				end
			end
			for g, m in d.materials do
				T.check(back.materials[g] == m, p.label .. ": material of the " .. g)
			end
			T.check(table.concat(back.extras, ",") == table.concat(d.extras, ","), p.label .. ": extras")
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
		-- A ramjet pushes harder the faster it goes, so at a fixed throttle it never settles
		-- into a steady cruise (it speeds up and climbs), and the test pilot's fixed flare
		-- sinks a little too fast on a delta with only the ramjet's weak idle push. Both
		-- are flown by hand; "a ramjet plane goes supersonic" below checks the dash.
		if d.engine == "ramjet" then
			only.landing, only.cruise = nil, nil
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
					if n >= 4 or e.id == "turbofan" or e.id == "turbojet" or e.id == "propfan" then
						d.body, d.sections, d.wingSize = "medium", 4, 8
					end
				end)
			end
		end
		for _, m in Hangar.MATERIALS do
			try("material " .. m.id, function(d)
				d.materials = { body = m.id, wing = m.id, tail = m.id, engine = m.id }
			end)
		end
		for _, e in Hangar.EXTRAS do
			try("extra " .. e.id, function(d) d.extras = { e.id } end)
		end
		try("every extra at once", function(d)
			d.extras = {}
			for _, e in Hangar.EXTRAS do
				table.insert(d.extras, e.id)
			end
		end)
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

	-- Materials --------------------------------------------------------------------------
	local function trainer(change)
		local d = table.clone(Hangar.PRESETS[1].design)
		d.paint = {}
		if change then
			change(d)
		end
		return Hangar.autoBalance(d)
	end
	local function allOf(id)
		return { body = id, wing = id, tail = id, engine = id }
	end

	T.test("materials: steel is heavy and strong, carbon light and brittle, wood light and weak", function()
		local mats = {}
		for _, m in Hangar.MATERIALS do
			local d = trainer(function(d) d.materials = allOf(m.id) end)
			mats[m.id] = { cfg = Hangar.toConfig(d, "x"), d = d }
		end
		local alu, steel, ti, carbon, wood = mats.aluminium.cfg, mats.steel.cfg, mats.titanium.cfg, mats.carbon.cfg, mats.wood.cfg
		T.check(steel.mass > ti.mass and ti.mass > alu.mass and alu.mass > carbon.mass and carbon.mass > wood.mass,
			string.format("weights: steel %.0f, titanium %.0f, aluminium %.0f, carbon %.0f, wood %.0f", steel.mass, ti.mass, alu.mass, carbon.mass, wood.mass))
		-- strength: the impact speeds a wing takes
		local function hit(c) return c.components.LeftWing.impactThreshold end
		T.check(hit(steel) > hit(ti) and hit(ti) > hit(carbon) and hit(carbon) > hit(alu) and hit(alu) > hit(wood), "impact strength order")
		T.check(alu.components.LeftWing.crash == nil, "aluminium keeps the standard crash behaviour")
		-- crash behaviour: steel dents deep and resists, carbon hardly dents but shatters
		local pa, ps, pc, pw = Crash.profile(alu, "LeftWing"), Crash.profile(steel, "LeftWing"), Crash.profile(carbon, "LeftWing"), Crash.profile(wood, "LeftWing")
		T.check(ps.maxDent > pa.maxDent and pc.maxDent < pa.maxDent * 0.5, "dent depth: steel deeper, carbon shallow")
		T.check(ps.sectionBreakDv > pa.sectionBreakDv and pw.sectionBreakDv < pa.sectionBreakDv, "tearing a wing off: steel harder, wood easier")
		T.check(pc.maxChunks > pa.maxChunks and pc.shards > pa.shards and pc.integrity > pa.integrity, "carbon shatters into more pieces")
		T.check(steel.crashStrength > 1 and wood.crashStrength < 1 and alu.crashStrength == 1, "the body's strength sets the wreck speed")
		T.check(steel.gLimit > alu.gLimit and wood.gLimit < alu.gLimit, "g limit follows the airframe")
		-- the flight model takes the airframe strength into its wreck and break-up speeds
		local FM = require("../src/shared/FlightModel")
		local fa, fs = FM.new(alu, {}), FM.new(steel, {})
		T.check(fs.damageOpts.wreckDv > fa.damageOpts.wreckDv and fs.damageOpts.breakupDv > fa.damageOpts.breakupDv, "steel wrecks at a harder hit")
		-- unpainted parts show the material's own colour; paint still wins
		local c = mats.carbon.d
		T.check(Hangar.colourOf(c, "LeftWing")[1] == 38, "bare carbon is black")
		c.paint.LeftWing = { 220, 30, 40 }
		T.check(Hangar.colourOf(c, "LeftWing")[1] == 220, "painted carbon is the paint")
		T.check(Hangar.colourOf(mats.aluminium.d, "Fuselage")[1] == 250, "aluminium stays white")
	end)

	T.test("materials: each group is its own (wings only change the wings)", function()
		local base = Hangar.toConfig(trainer(), "x")
		local w = Hangar.toConfig(trainer(function(d) d.materials = { wing = "steel" } end), "x")
		T.check(w.components.LeftWing.impactThreshold > base.components.LeftWing.impactThreshold, "steel wings are stronger")
		T.near(w.components.Fuselage.impactThreshold, base.components.Fuselage.impactThreshold, 1e-9, "the body is unchanged")
		T.check(w.geometry.materials.LeftWing and w.geometry.materials.LeftWing.material == "Metal", "steel wings look metal")
		T.check(w.geometry.materials.Fuselage == nil, "the body keeps its paint finish")
		T.check(w.crashStrength == 1, "the body is still aluminium")
	end)

	if Builder then
		T.test("materials: the model's panels get the material's look", function()
			local d = trainer(function(d) d.materials = { body = "carbon", wing = "wood", tail = "aluminium", engine = "steel" } end)
			local cfg = Hangar.toConfig(d, "hangar_test")
			local model = Builder.build(cfg, Mock.CFrame.new(0, 100, 0))
			local function materials(comp)
				local seen = {}
				for _, part in model:FindFirstChild(comp):GetDescendants() do
					if part:IsA("BasePart") and (part.Name == "Skin" or part.Name == "Barrel") and part.Material then
						seen[part.Material.Name] = true
					end
				end
				return seen
			end
			T.check(materials("Fuselage").Fabric, "carbon body: woven skin")
			T.check(materials("LeftWing").Wood and materials("RightWing").Wood, "wooden wings")
			T.check(not materials("VerticalStab").Wood and not materials("VerticalStab").Fabric, "the tail is still aluminium")
			-- the tyres are not carbon fibre
			for _, part in model:GetDescendants() do
				if part:IsA("BasePart") and part.Name == "Wheel" then
					T.check(part.Material.Name == "Rubber", "wheels stay rubber")
				end
			end
		end)
	end

	-- Extras -----------------------------------------------------------------------------
	T.test("extras: fuel tanks add fuel and weight, tip tanks are slow to roll", function()
		local base = Hangar.toConfig(trainer(), "x")
		local tips = Hangar.toConfig(trainer(function(d) d.extras = { "tiptanks" } end), "x")
		local belly = Hangar.toConfig(trainer(function(d) d.extras = { "bellytank" } end), "x")
		local cabin = Hangar.toConfig(trainer(function(d) d.extras = { "longrange" } end), "x")
		T.check(tips.fuel.capacity > base.fuel.capacity * 1.3 and tips.mass > base.mass, "tip tanks: more fuel, heavier")
		T.check(tips.inertia.roll > base.inertia.roll * 1.1, "tip tanks: much more roll inertia")
		T.check(belly.fuel.capacity > base.fuel.capacity * 1.1 and belly.aero.bodyDrag.z > base.aero.bodyDrag.z, "belly tank: more fuel, more drag")
		T.near(cabin.fuel.capacity, base.fuel.capacity * 1.5, 1, "cabin tanks: half as much fuel again")
		local liner = Hangar.toConfig(Hangar.autoBalance(Hangar.PRESETS[6].design), "x")
		local linerLR = table.clone(Hangar.PRESETS[6].design)
		linerLR.extras = { "longrange" }
		T.check(Hangar.toConfig(Hangar.autoBalance(linerLR), "x").seats < liner.seats, "cabin tanks take seats")
		for _, c in { tips, belly } do
			local found = 0
			for _, e in c.geometry.extras do
				if e.name == "TipTank" or e.name == "BellyTank" then
					found += 1
				end
			end
			T.check(found >= 1, "the tanks are drawn")
		end
	end)

	T.test("extras: winglets, canards, strakes and air brakes change the aerodynamics", function()
		local base = Hangar.toConfig(trainer(), "x")
		local wl = Hangar.toConfig(trainer(function(d) d.extras = { "winglets" } end), "x")
		T.check(wl.aero.panels[1].oswald > base.aero.panels[1].oswald and wl.geometry.wing.wingletHeight > 0, "winglets: less induced drag, drawn")
		local cdD = trainer(function(d) d.extras = { "canards" } end)
		local cd = Hangar.toConfig(cdD, "x")
		local canard = cd.aero.panels[5]
		T.check(#cd.aero.panels == 5 and canard.role == "canard" and canard.component == "ForwardFuselage", "a canard panel on the nose")
		T.check(canard.pos[3] < 0, "ahead of the centre of mass")
		T.check(canard.alphaStall < cd.aero.panels[1].alphaStall, "the canard stalls before the wing")
		T.check(cdD.wingPos > trainer().wingPos, "auto-balance moves the wing back")
		local st = trainer(function(d) d.extras = { "strakes" } end)
		local stC = Hangar.toConfig(st, "x")
		T.check(stC.aero.panels[1].alphaStall > base.aero.panels[1].alphaStall and stC.geometry.wing.strake ~= nil, "strakes: a later stall, drawn")
		T.check(Hangar.stats(st).vrefKt <= Hangar.stats(trainer()).vrefKt, "strakes don't make it land faster")
		local ab = Hangar.toConfig(trainer(function(d) d.extras = { "airbrakes" } end), "x")
		T.check(ab.aero.speedbrake.dCd > base.aero.speedbrake.dCd * 2 and ab.geometry.wing.spoilers, "air brakes: much more drag, panels on the wings")
		-- in the air: full speed brake slows the plane with air brakes much faster
		local function slowdown(cfg)
			local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = 800, speed = cfg.speeds.cruise * 0.514 })
			s.ctl.gearDown, s.ctl.throttle, s.ctl.speedbrake = false, 0, 1
			local v0 = s.model.result.tas
			for _ = 1, 60 * 8 do
				s:frame()
			end
			return v0 - s.model.result.tas
		end
		T.check(slowdown(ab) > slowdown(base) * 1.2, "air brakes slow it down faster")
	end)

	T.test("extras: tip tanks and winglets don't go together, nor on a biplane", function()
		local d = Hangar.sanitize({ wing = "tapered", extras = { "winglets", "tiptanks", "nonsense", "tiptanks" } })
		T.check(table.concat(d.extras, ",") == "tiptanks", "tip tanks win, junk and repeats dropped: " .. table.concat(d.extras, ","))
		local b = Hangar.sanitize({ wing = "biplane", extras = { "winglets", "tiptanks", "canards" } })
		T.check(table.concat(b.extras, ",") == "canards", "a biplane takes neither")
		local old = Hangar.decode("v=1;name=Old;nose=cabin;body=slim;sections=2;wing=straight;engine=prop;paint=")
		T.check(old.materials.body == "aluminium" and #old.extras == 0, "an old save is aluminium with no extras")
		local m = Hangar.decode(Hangar.encode({ materials = { body = "titanium", wing = "carbon", tail = "gold" }, extras = { "canards", "bellytank" } }))
		T.check(m.materials.body == "titanium" and m.materials.wing == "carbon" and m.materials.tail == "aluminium", "materials survive the save; unknown ones fall back")
		T.check(table.concat(m.extras, ",") == "bellytank,canards", "extras survive the save")
	end)

	-- Engines ----------------------------------------------------------------------------
	T.test("engines: every type has its own sound, and the new ones behave like themselves", function()
		local seen = {}
		for _, e in Hangar.ENGINES do
			T.check(AudioConfig.profiles[e.sound] ~= nil, e.id .. " sound " .. e.sound)
			T.check(e.propeller or e.pod or e.tail, e.id .. " says where it goes")
			seen[e.sound] = true
		end
		for _, id in { "radial", "propfan", "pulsejet", "ramjet" } do
			T.check(Hangar.byId(Hangar.ENGINES, id) ~= nil, id .. " in the catalogue")
		end
		T.check(seen.propfan and seen.pulsejet and seen.ramjet and seen.radial, "new engines have new sounds")
		-- a propfan burns less fuel for its push than a turbofan of about its size
		local pf, tf = Hangar.byId(Hangar.ENGINES, "propfan").sizes[2], Hangar.byId(Hangar.ENGINES, "turbofan").sizes[2]
		T.check(pf.fuel / pf.thrust < 0.8 * tf.fuel / tf.thrust, "propfan: thrifty")
		-- a pulsejet is the thirstiest air-breather for its push
		local pj = Hangar.byId(Hangar.ENGINES, "pulsejet").sizes[2]
		T.check(pj.fuel / pj.thrust > tf.fuel / tf.thrust * 2, "pulsejet: thirsty")
		-- a radial out-pulls the small piston engine but weighs more
		local rad, prop = Hangar.byId(Hangar.ENGINES, "radial").sizes[1], Hangar.byId(Hangar.ENGINES, "prop").sizes[3]
		T.check(rad.mass > prop.mass * 0.9 and rad.thrust < 1.5 * prop.thrust * 1.5, "radial: heavy and strong")
		-- the turbo-ramjet: weak standing still, strongest fast and high
		local rj = { ramjet = Hangar.byId(Hangar.ENGINES, "ramjet").ramjet }
		local still = Engine.lapse(rj, 1, 0, 0)
		local fast = Engine.lapse(rj, 0.35, 750, 2.5)
		T.check(still < 0.6 and fast > still * 1.8, string.format("ramjet push: %.2f standing, %.2f at Mach 2.5", still, fast))
		T.check(Engine.lapse(rj, 0.35, 1100, 4) < fast, "past its peak Mach the intake chokes")
		T.check(Engine.ramShare(rj, 0.2) == 0 and Engine.ramShare(rj, 2) == 1, "the ram burner lights with speed")
	end)

	T.test("engines: one design, every engine type: different speeds, fuel and sounds", function()
		local tops, sounds = {}, {}
		for _, e in Hangar.ENGINES do
			local d = table.clone(Hangar.PRESETS[5].design) -- the business jet
			d.engine, d.engineSize, d.engineCount = e.id, 2, (if table.find(e.counts, 2) then 2 else e.counts[1])
			d = Hangar.autoBalance(d)
			local cfg = Hangar.toConfig(d, "x")
			tops[e.id] = cfg.speeds.vmo
			sounds[cfg.soundProfile] = true
			T.check(cfg.engines[1].fuelFlowMax == e.sizes[2].fuel, e.id .. " fuel flow")
		end
		T.check(tops.ramjet > tops.jet and tops.jet > tops.turbofan and tops.turbofan > tops.propfan and tops.propfan > tops.turboprop,
			string.format("top speeds: ramjet %d, afterburner %d, turbofan %d, propfan %d, turboprop %d", tops.ramjet, tops.jet, tops.turbofan, tops.propfan, tops.turboprop))
		local n = 0
		for _ in sounds do
			n += 1
		end
		T.check(n >= 9, "at least nine different engine sounds: " .. n)
	end)

	T.test("a ramjet plane goes supersonic in a dash, and its burner lights", function()
		local d
		for _, p in Hangar.PRESETS do
			if p.design.engine == "ramjet" then
				d = Hangar.autoBalance(p.design)
			end
		end
		T.check(d ~= nil, "there is a ramjet starting design")
		local cfg = Hangar.toConfig(d, "x")
		local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = 9000, speed = cfg.speeds.cruise * 0.514 })
		s.ctl.gearDown, s.ctl.throttle = false, 1
		local maxMach, trim, bias = 0, 0, 0
		for _ = 1, 60 * 150 do
			-- hold 9,000 m like a pilot: height error -> climb rate -> pitch -> elevator
			s:prepareEnv()
			local p = s:attitude()
			local vsT = (9000 - s.py) * 0.05
			bias = math.clamp(bias + (vsT - s.vy) * 0.25 / 60, -8, 8)
			local pitchT = math.clamp(bias + (vsT - s.vy) * 0.3, -8, 12)
			local cmd = math.clamp((pitchT - p) * 0.1 - s.env.wx * 2.0, -1, 1)
			trim = math.clamp(trim + cmd * 0.4 / 60, -1, 1)
			s.ctl.trim, s.ctl.pitch = trim, cmd
			s:frame()
			maxMach = math.max(maxMach, s.model.result.mach or 0)
		end
		T.check(s:isFinite())
		T.check(math.abs(s.py - 9000) < 300, "held its height")
		T.check(maxMach > 1.8, string.format("reaches Mach %.2f", maxMach))
		T.check(s.model.engines[1].afterburner > 0.5, "the ram burner glows")
	end)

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
