--!nonstrict
local Crash = require("../src/shared/Crash")
local Mock = require("./RobloxMock")
local Damage = require("../src/shared/Damage")
local FlightModel = require("../src/shared/FlightModel")
local cfg = require("../src/shared/Aircraft/Meridian200")
local fleet = {
	require("../src/shared/Aircraft/Kestrel72"),
	cfg,
	require("../src/shared/Aircraft/Atlas400"),
	require("../src/shared/Aircraft/Celestia800"),
}

-- A made-up four-engine aircraft with no geometry block and its own names, to prove
-- new models plug in without code changes.
local function jumboCfg()
	return {
		id = "testjumbo",
		components = {
			Fuselage = { mass = 0, impactThreshold = 10, impactDestroy = 40, detachable = false, ref = { 0, 0, 0 } },
			LeftWing = { parent = "Fuselage", mass = 20000, impactThreshold = 7, impactDestroy = 26, detachable = true, ref = { -14, -1, 2 },
				crash = { sections = { { id = "Tip", normal = { -1, 0, 0 }, offset = 22, lost = 0.3 } } } },
			RightWing = { parent = "Fuselage", mass = 20000, impactThreshold = 7, impactDestroy = 26, detachable = true, ref = { 14, -1, 2 } },
			LeftInnerEngine = { parent = "LeftWing", mass = 4000, impactThreshold = 4, impactDestroy = 16, detachable = true, ref = { -10, -3, -2 } },
			LeftOuterEngine = { parent = "LeftWing", mass = 4000, impactThreshold = 4, impactDestroy = 16, detachable = true, ref = { -18, -2.5, 1 },
				crash = { maxDent = 0.9, sections = false } },
			UpperDeck = { parent = "Fuselage", mass = 8000, impactThreshold = 8, impactDestroy = 32, detachable = true, ref = { 0, 3, -20 } },
		},
	}
end

local function partsAlong(n, axis, from, to)
	local out = {}
	for i = 1, n do
		local t = from + (to - from) * (i - 1) / (n - 1)
		local pos = { 0, 0, 0 }
		pos[axis] = t
		table.insert(out, { id = i, pos = pos, dent = 0 })
	end
	return out
end

return { name = "Crash physics (dents, break points, breakup)", run = function(T)
	T.test("every Meridian component gets a profile of the right kind", function()
		local P = Crash.profiles(cfg)
		for name in cfg.components do
			T.check(P[name] ~= nil, name)
		end
		T.check(P.LeftWing.kind == "wing" and P.RightEngine.kind == "engine")
		T.check(P.VerticalStab.kind == "tail" and P.NoseGear.kind == "gear")
		T.check(P.ForwardFuselage.kind == "fuselage")
		T.check(Crash.profiles(cfg) == P, "cached per config")
	end)

	T.test("break points come from the geometry: outer wings, stab tips, fin top", function()
		local P = Crash.profiles(cfg)
		local lw, rw = P.LeftWing.sections[1], P.RightWing.sections[1]
		T.check(lw and lw.id == "Outer" and lw.normal[1] == -1, "left outer wing points left")
		T.check(rw and rw.normal[1] == 1, "right outer wing points right")
		local w = cfg.geometry.wing
		T.between(lw.offset, w.rootLE[1] + 0.3 * w.span, w.rootLE[1] + 0.8 * w.span, "break plane mid-span")
		T.check(#P.HorizontalStab.sections == 2, "two stab tips")
		T.check(#P.VerticalStab.sections == 1 and P.VerticalStab.sections[1].normal[2] == 1, "fin top")
		T.check(#P.LeftEngine.sections == 0 and #P.Fuselage.sections == 0, "engines and fuselage don't half-break")
	end)

	T.test("a new aircraft plugs in by data: names, overrides, hand-placed break points", function()
		local j = jumboCfg()
		local P = Crash.profiles(j)
		T.check(P.LeftInnerEngine.kind == "engine" and P.LeftOuterEngine.kind == "engine")
		T.check(P.UpperDeck.kind == "fuselage")
		T.check(P.LeftOuterEngine.maxDent == 0.9, "override wins")
		T.check(P.LeftOuterEngine.dentRadius == Crash.DEFAULTS.engine.dentRadius, "rest from defaults")
		T.check(#P.LeftOuterEngine.sections == 0)
		T.check(P.LeftWing.sections[1].id == "Tip", "hand-placed section")
		T.check(#P.RightWing.sections == 0, "no geometry, no derived sections")
		-- and the damage model still works with it
		local d = Damage.new(j.components)
		T.check(Damage.breakSection(d, "LeftWing", "Tip", 0.3))
		T.near(Damage.effectiveness(d, "LeftWing"), 0.7, 1e-6, "30% of the lift gone")
	end)

	T.test("dent depth: zero below threshold, grows with impact, saturates", function()
		local p = Crash.profiles(cfg).ForwardFuselage
		T.check(Crash.dentDepth(p, p.dentThreshold - 1) == 0)
		local prev = 0
		for _, dv in { 8, 12, 20, 35, 60, 120 } do
			local dep = Crash.dentDepth(p, dv)
			T.check(dep >= prev, "monotonic")
			T.check(dep <= p.maxDent, "capped")
			prev = dep
		end
		T.check(prev > p.maxDent * 0.95, "big hits approach the max")
		T.check(Crash.dentDepth(p, 0 / 0) == 0, "NaN safe")
	end)

	T.test("crumple: nearest parts move most, along the impact, nothing outside the radius", function()
		local p = Crash.profiles(cfg).ForwardFuselage
		local parts = partsAlong(12, 3, -16, 6) -- along the fuselage
		local depth = Crash.dentDepth(p, 30)
		local res = Crash.crumple(p, parts, { 0, 0, -16 }, { 0, 0, 1 }, depth, 7)
		T.check(#res > 0 and #res <= p.maxParts)
		T.check(res[1].id == 1, "contact part first")
		for i = 2, #res do
			T.check(res[i].offset[3] <= res[i - 1].offset[3] + 1e-9, "falloff")
		end
		for _, r in res do
			T.check(math.abs(r.offset[1]) < 1e-9 and r.offset[3] > 0, "pushed aft, not sideways")
			local part = parts[r.id]
			T.check(math.abs(part.pos[3] + 16) < p.dentRadius, "inside radius")
		end
		T.near(res[1].offset[3], depth, 1e-6, "full depth at contact")
	end)

	T.test("crumple: repeated hits stop at the accumulated dent cap; deterministic by seed", function()
		local p = Crash.profiles(cfg).LeftEngine
		local parts = { { id = 1, pos = { 0, 0, 0 }, dent = p.maxTotalDent - 0.05 } }
		local res = Crash.crumple(p, parts, { 0, 0, 0 }, { 1, 0, 0 }, p.maxDent, 3)
		T.near(res[1].offset[1], 0.05, 1e-6, "only the remaining headroom")
		parts[1].dent = p.maxTotalDent
		T.check(#Crash.crumple(p, parts, { 0, 0, 0 }, { 1, 0, 0 }, p.maxDent, 3) == 0, "fully crumpled")
		local a = Crash.crumple(p, { { id = 1, pos = { 0, 0, 0 } } }, { 0, 0, 0 }, { 0, 1, 0 }, 0.3, 42)
		local b = Crash.crumple(p, { { id = 1, pos = { 0, 0, 0 } } }, { 0, 0, 0 }, { 0, 1, 0 }, 0.3, 42)
		T.check(a[1].twist[1] == b[1].twist[1] and a[1].twist[3] == b[1].twist[3])
		T.check(math.abs(a[1].twist[2]) <= math.rad(p.maxTwistDeg) + 1e-9)
	end)

	T.test("crumple with no direction pushes toward the centre of mass", function()
		local p = Crash.profiles(cfg).RightWing
		local res = Crash.crumple(p, { { id = 1, pos = { 10, 0, 0 } } }, { 10, 0, 0 }, { 0, 0, 0 }, 0.4, 1)
		T.check(res[1].offset[1] < 0)
	end)

	T.test("wing tip strike tears off the outer wing; inboard or soft hits don't", function()
		local p = Crash.profiles(cfg).LeftWing
		local tip = { -15, 0, 8 }
		local root = { -3, -1, 0 }
		T.check(Crash.sectionToBreak(p, tip, p.sectionBreakDv + 1) ~= nil, "hard tip hit")
		T.check(Crash.sectionToBreak(p, tip, p.sectionBreakDv - 2) == nil, "soft tip hit")
		T.check(Crash.sectionToBreak(p, root, 40) == nil, "root hit tears nothing off")
		T.check(Crash.sectionToBreak(p, tip, 40, { Outer = true }) == nil, "only once")
		T.check(Crash.sectionToBreak(p, nil, 40) == nil, "no point, no tear")
		T.check(p.sectionBreakDv < cfg.components.LeftWing.impactDestroy, "tears before the whole wing goes")
	end)

	T.test("losing the outer wing: wing stays on, lift and mass drop, event emitted", function()
		local d = Damage.new(cfg.components)
		local sec = Crash.profiles(cfg).LeftWing.sections[1]
		T.check(Damage.breakSection(d, "LeftWing", sec.id, sec.lost))
		T.check(Damage.isAttached(d, "LeftWing"))
		T.check(Damage.effectiveness(d, "LeftWing") < 0.7, "much less lift")
		T.check(Damage.effectiveness(d, "RightWing") == 1)
		T.check(not Damage.breakSection(d, "LeftWing", sec.id, sec.lost), "can't lose it twice")
		local sawSection = false
		for _, ev in Damage.drainEvents(d) do
			if ev.state == "section" and ev.section == "Outer" then
				sawSection = true
			end
		end
		T.check(sawSection)
		T.check(Damage.sectionMassLost(d, "LeftWing") > 0)
		local fm = FlightModel.new(cfg)
		local m0 = fm:currentMass()
		Damage.breakSection(fm.damage, "LeftWing", sec.id, sec.lost)
		T.check(fm:currentMass() < m0, "lighter")
	end)

	T.test("break plane splits real wing geometry into two non-empty halves", function()
		local w = cfg.geometry.wing
		local parts = {}
		for k = 1, w.segments do
			local s = w.span * (k - 0.5) / w.segments
			table.insert(parts, { id = k, pos = { -(w.rootLE[1] + s), w.rootLE[2], w.rootLE[3] + s * 0.5 } })
		end
		local inside, rest = Crash.partition(Crash.profiles(cfg).LeftWing.sections[1], parts)
		T.check(#inside >= 1 and #rest >= 1)
		for _, id in inside do
			T.check(parts[id].pos[1] < -(w.rootLE[1] + w.span * 0.5), "outboard only")
		end
	end)

	T.test("debris splits across its longest axis at the median", function()
		local parts = partsAlong(6, 1, 0, 10)
		local n, off = Crash.splitPlane(parts)
		T.check(n[1] == 1 and n[2] == 0)
		local a, b = Crash.partition({ id = "x", normal = n, offset = off, lost = 0 }, parts)
		T.check(#a == 3 and #b == 3)
		T.check(Crash.splitPlane({ { id = 1, pos = { 0, 0, 0 } } }) == nil, "one part can't split")
		T.check(Crash.splitPlane({ { id = 1, pos = { 1, 1, 1 } }, { id = 2, pos = { 1, 1, 1 } } }) == nil, "coincident parts")
	end)

	T.test("secondary breakup spends integrity and needs a hard hit", function()
		local p = Crash.profiles(cfg).RightWing
		local piece = { integrity = 2, parts = 10 }
		T.check(not Crash.secondaryBreak(p, piece, p.secondaryBreakDv - 1))
		T.check(Crash.secondaryBreak(p, piece, p.secondaryBreakDv + 1))
		T.check(Crash.secondaryBreak(p, piece, 50))
		T.check(not Crash.secondaryBreak(p, piece, 50), "out of integrity")
		T.check(not Crash.secondaryBreak(p, { integrity = 5, parts = 1 }, 50), "single part")
		T.check(not Crash.secondaryBreak(p, { integrity = 5, parts = 4 }, 0 / 0), "NaN")
	end)

	T.test("torn pieces keep the parent's momentum (v + w x r) plus a push", function()
		local v = Crash.inheritVelocity({ 50, 0, 0 }, { 0, 1, 0 }, { 0, 0, 10 }, { 0, 1, 0 }, 2)
		-- w x r = (0,1,0) x (0,0,10) = (10, 0, 0)
		T.near(v[1], 60, 1e-9)
		T.near(v[2], 2, 1e-9)
		T.near(v[3], 0, 1e-9)
		local still = Crash.inheritVelocity({ 1, 2, 3 }, { 0, 0, 0 }, { 5, 5, 5 }, { 0, 0, 0 }, 9)
		T.check(still[1] == 1 and still[2] == 2 and still[3] == 3, "zero push direction is safe")
	end)

	T.test("shards scale with the hit and stay within the profile cap", function()
		local p = Crash.profiles(cfg).Fuselage
		T.check(Crash.shardCount(p, p.dentThreshold) == 0)
		local prev = 0
		for _, dv in { 12, 20, 30, 60, 200 } do
			local n = Crash.shardCount(p, dv)
			T.check(n >= prev and n <= p.shards)
			prev = n
		end
		T.check(prev == p.shards)
	end)

	T.test("end to end: tip strike leaves a lopsided aircraft, a big hit still detaches", function()
		local d = Damage.new(cfg.components)
		local p = Crash.profiles(cfg).RightWing
		local dv = 16
		Damage.applyImpact(d, "RightWing", dv)
		local sec = Crash.sectionToBreak(p, { 15, 0, 8 }, dv, d.components.RightWing.sectionsLost)
		T.check(sec ~= nil)
		Damage.breakSection(d, "RightWing", sec.id, sec.lost)
		T.check(Damage.isAttached(d, "RightWing"), "still on")
		T.check(Damage.effectiveness(d, "RightWing") < Damage.effectiveness(d, "LeftWing") * 0.7, "lopsided lift")
		Damage.applyImpact(d, "RightWing", 30)
		T.check(Damage.isCollapsed(d, "RightWing"), "big hit crushes the rest, still on by default")
		T.check(Damage.effectiveness(d, "RightWing") < 0.1)
		local d2 = Damage.new(cfg.components, { breakApart = true })
		Damage.applyImpact(d2, "RightWing", 30)
		T.check(Damage.state(d2, "RightWing") == "detached", "break-apart on: big hit takes it")
		T.check(Damage.effectiveness(d2, "RightWing") == 0)
	end)
	T.test("slow crashes dent and hole; fast ones tear wings, tails and body sections off", function()
		local opts = { breakApart = true, breakupDv = Crash.STRENGTH.breakupDv }
		local d = Damage.new(cfg.components, opts)
		for _ = 1, 6 do
			Damage.applyImpact(d, "RightWing", 18) -- slow, but enough to wreck it
		end
		T.check(Damage.isAttached(d, "RightWing"), "a slow crash leaves the wing on")
		T.check(Damage.isCollapsed(d, "RightWing"), "crushed and collapsed in place")
		Damage.applyImpact(d, "RightWing", 30)
		T.check(Damage.state(d, "RightWing") == "detached", "a fast hit then tears it off")
		-- engines still shear off their pylons in a slow crash, as real ones are built to
		local d2 = Damage.new(cfg.components, opts)
		Damage.applyImpact(d2, "LeftEngine", 18)
		T.check(Damage.state(d2, "LeftEngine") == "detached", "engine shears off")
		T.check(Damage.isAttached(d2, "LeftWing"), "wing stays")
		-- scraping along the ground wears parts down but never tears them off
		local d3 = Damage.new(cfg.components, opts)
		for _ = 1, 4000 do
			Damage.applyScrape(d3, "LeftWing", 60, 0.1)
		end
		T.check(Damage.isAttached(d3, "LeftWing"), "scraped wing stays on")
		-- a slow wreck stays in one piece; a fast one breaks the airframe up
		local d4 = Damage.new(cfg.components, opts)
		Damage.applyImpact(d4, "Fuselage", 21)
		Damage.applyImpact(d4, "Fuselage", 21)
		Damage.applyImpact(d4, "Fuselage", 21)
		T.check(d4.destroyed and Damage.isAttached(d4, "LeftWing") and Damage.isAttached(d4, "AftFuselage"), "slow wreck stays together")
		local d5 = Damage.new(cfg.components, opts)
		Damage.applyImpact(d5, "Fuselage", 45)
		T.check(d5.destroyed and not Damage.isAttached(d5, "LeftWing") and not Damage.isAttached(d5, "AftFuselage"), "fast wreck breaks up")
		-- the game passes the rule through FlightModel
		local fm = FlightModel.new(cfg, { breakApart = true })
		T.check(fm.damage.breakupDv == Crash.STRENGTH.breakupDv, "FlightModel sets breakupDv")
		T.check(Crash.STRENGTH.shatterDv > Crash.STRENGTH.breakupDv, "shatter only above breakup")
	end)

	T.test("holes: none for soft hits, bigger for harder ones, capped; gear never holes", function()
		local p = Crash.profiles(cfg).LeftWing
		T.check(Crash.holeRadius(p, p.holeDv - 0.5) == 0, "below holeDv")
		local a, b, c = Crash.holeRadius(p, p.holeDv), Crash.holeRadius(p, 20), Crash.holeRadius(p, 200)
		T.check(a >= 0.2 and a < b and b < c, string.format("%.2f %.2f %.2f", a, b, c))
		T.check(c <= p.maxHoleRadius + 1e-9, "capped")
		T.check(Crash.holeRadius(Crash.profiles(cfg).NoseGear, 100) == 0, "gear")
		local easy = Crash.profiles(cfg, 1.5).LeftWing
		T.check(Crash.holeRadius(easy, p.holeDv + 1) == 0, "easy mode needs harder hits")
	end)

	T.test("holes knock out only small loose panels near the hit, nearest first", function()
		local parts = {
			{ id = "near", pos = { 0, 0, 0.2 }, size = 0.8 },
			{ id = "mid", pos = { 0.5, 0, 0 }, size = 0.8 },
			{ id = "far", pos = { 4, 0, 0 }, size = 0.8 },
			{ id = "huge", pos = { 0, 0, 0 }, size = 12 },
			{ id = "hinged", pos = { 0, 0, 0.1 }, size = 0.5, loose = false },
		}
		local out = Crash.punchPanels(parts, { 0, 0, 0 }, 0.8, 5)
		T.check(#out == 2 and out[1] == "near" and out[2] == "mid", table.concat(out, ","))
		T.check(#Crash.punchPanels(parts, { 0, 0, 0 }, 0.8, 1) == 1, "limited")
		T.check(#Crash.punchPanels(parts, { 0, 0, 0 }, 0, 5) == 0, "no hole, nothing out")
		local petals = Crash.holePetals(0.8, 42)
		T.check(#petals >= 5 and #petals <= 10, "petals " .. #petals)
		local again = Crash.holePetals(0.8, 42)
		T.check(again[3].angle == petals[3].angle and again[3].bend == petals[3].bend, "same hole on every client")
	end)

	T.test("shatter: harder crashes make smaller chunks; capped; ghosts join solid chunks", function()
		T.check(not Crash.shouldShatter(Crash.STRENGTH.shatterDv - 1) and Crash.shouldShatter(Crash.STRENGTH.shatterDv), "threshold")
		T.check(Crash.chunkSize(Crash.STRENGTH.shatterDv) > Crash.chunkSize(Crash.STRENGTH.shatterDv * 2), "harder: smaller")
		local parts = {}
		for i = 1, 60 do
			table.insert(parts, { id = i, pos = { i * 0.5, 0, (i % 3) * 0.7 }, solid = i % 4 ~= 0 })
		end
		local g = Crash.shatterGroups(parts, 3, 8)
		T.check(#g >= 4 and #g <= 8, "chunks " .. #g)
		local seen, n = {}, 0
		for _, ids in g do
			for _, id in ids do
				T.check(not seen[id], "each part once")
				seen[id] = true
				n += 1
			end
		end
		T.check(n == 60, "every part in a chunk")
		local smaller = Crash.shatterGroups(parts, 1.5, 40)
		T.check(#smaller > #g, "smaller chunk size, more chunks")
		local capped = Crash.shatterGroups(parts, 0.3, 5)
		T.check(#capped <= 5, "capped " .. #capped)
		local ghosts = Crash.shatterGroups({ { id = 1, pos = { 0, 0, 0 }, solid = false }, { id = 2, pos = { 9, 0, 0 }, solid = false } }, 1, 5)
		T.check(#ghosts == 1, "nothing solid: stays one piece")
	end)

	T.test("built planes come in small panels: wings in strips, bodies in rings", function()
		local hasB, bsrc = pcall(require, "./generated/AircraftBuilder_src")
		T.check(hasB, "run tests/run.sh")
		local Builder = Mock.loadModule(bsrc, "AircraftBuilder", "../src/shared/", function(path)
			return require(path)
		end)
		for _, ac in fleet do
			local model = Builder.build(ac, Mock.CFrame.new(0, 100, 0))
			local wing = model:FindFirstChild("LeftWing")
			local skins, biggest = 0, 0
			for _, d in wing:GetDescendants() do
				if d:IsA("BasePart") and d.Name == "Skin" then
					skins += 1
					biggest = math.max(biggest, d.Size.Y / 4, d.Size.Z / 4) -- studs to metres (4)
				end
			end
			T.check(skins >= 16, ac.id .. " wing panels " .. skins)
			local rings = 0
			for _, d in model:FindFirstChild("Fuselage"):GetDescendants() do
				if d.Name == "Barrel" then
					rings += 1
				end
			end
			T.check(rings >= 2, ac.id .. " fuselage rings " .. rings)
		end
	end)

	T.test("holes and shattering on a real built aircraft (mock Roblox)", function()
		local hasB, bsrc = pcall(require, "./generated/AircraftBuilder_src")
		local hasC, csrc = pcall(require, "./generated/CrashService_src")
		T.check(hasB and hasC, "run tests/run.sh")
		local req = function(path)
			return require(path)
		end
		local Builder = Mock.loadModule(bsrc, "AircraftBuilder", "../src/shared/", req)
		local CS = Mock.loadModule(csrc, "CrashService", "../src/shared/", req)
		local folder = Mock.Instance.new("Folder")
		local registered = 0
		CS._setHooksForTest({
			remotes = Mock.Instance.new("Folder"), debrisFolder = folder,
			registerDebris = function()
				registered += 1
			end,
		})
		local owner = { UserId = 7 }
		local model = Builder.build(cfg, Mock.CFrame.new(0, 100, 0))
		model.PrimaryPart.AssemblyLinearVelocity = Mock.Vector3.new(0, 0, -200)
		model.PrimaryPart.AssemblyAngularVelocity = Mock.Vector3.zero
		local function count(inst)
			local n = 0
			for _, d in inst:GetDescendants() do
				if d:IsA("BasePart") then
					n += 1
				end
			end
			return n
		end
		local wing = model:FindFirstChild("LeftWing")
		local before = count(wing)
		-- a 20 m/s hit on the top of the outer wing, pushed downwards
		local ok, made = pcall(CS.punch, owner, model, cfg, "LeftWing", Mock.Vector3.new(-12, 0, 4), Mock.Vector3.new(0, -1, 0), 20)
		T.check(ok, tostring(made))
		T.check(made and made >= 1, "hole made")
		T.check(model:GetAttribute("Holes_LeftWing") == 1, "counted")
		local holeParts, petals = 0, 0
		for _, d in wing:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("CrashHole") then
				holeParts += 1
				T.check(not d.CanCollide and not d.CanQuery and d.Massless, "hole is visual only")
				if d.Name == "HolePetal" then
					petals += 1
				end
			end
		end
		T.check(holeParts >= 7 and petals >= 5, "hole, scorch and petals: " .. holeParts)
		local frag = folder:FindFirstChild("Fragments_7")
		local knocked = if frag then #frag:GetChildren() else 0
		T.check(knocked >= 1 and count(wing) == before + holeParts - knocked, "panels knocked out: " .. knocked)
		-- soft hits leave no hole; the cap stops endless holes
		T.check(CS.punch(owner, model, cfg, "LeftWing", Mock.Vector3.new(-8, 0, 4), Mock.Vector3.new(0, -1, 0), 5) == 0, "soft")
		for _ = 1, 20 do
			CS.punch(owner, model, cfg, "LeftWing", Mock.Vector3.new(-8, 0, 4), Mock.Vector3.new(0, -1, 0), 25)
		end
		T.check(model:GetAttribute("Holes_LeftWing") == Crash.profiles(cfg).LeftWing.maxHoles, "capped")

		-- a fast crash shatters a torn-off wing into chunks, every part kept
		local right = model:FindFirstChild("RightWing")
		local debris = Mock.Instance.new("Model")
		right.Parent = debris
		debris.PrimaryPart = right.PrimaryPart
		debris.Parent = folder
		local total = count(debris)
		local okS, n = pcall(CS.shatter, owner, debris, Crash.profiles(cfg).RightWing, 50)
		T.check(okS, tostring(n))
		T.check(n and n >= 4 and n <= Crash.profiles(cfg).RightWing.maxChunks, "chunks " .. tostring(n))
		local after = count(debris)
		local roles, wedges = {}, 0
		local function inspect(c)
			for _, d in c:GetDescendants() do
				if d:IsA("BasePart") then
					local role = d:GetAttribute("Wreck")
					if role then
						roles[role] = (roles[role] or 0) + 1
					end
					if d.ClassName == "WedgePart" and role then
						wedges += 1
					end
					-- every piece is held to its chunk (no unwelded parts left behind)
					if d ~= c.PrimaryPart then
						local held = false
						for _, j in d:GetJoints() do
							if j.Part0 == c.PrimaryPart or j.Part1 == c.PrimaryPart then
								held = true
							end
						end
						T.check(held, "welded to its chunk: " .. d.Name)
					end
				end
			end
		end
		inspect(debris)
		for _, c in folder:GetChildren() do
			if c ~= debris and string.find(c.Name, "_%d+$") and c.PrimaryPart then
				after += count(c)
				T.check(not c.PrimaryPart.Massless, "each chunk has mass")
				inspect(c)
			end
		end
		-- big panels tore into skin shards with ribs and a spar showing
		T.check(after > total, string.format("more, smaller parts than the %d it had (%d)", total, after))
		T.check((roles.skin or 0) >= 20 and (roles.rib or 0) >= 2 and (roles.spar or 0) >= 1, string.format("skin %s, ribs %s, spar %s", tostring(roles.skin), tostring(roles.rib), tostring(roles.spar)))
		T.check(wedges >= 10, "torn shards are triangles, not blocks: " .. wedges)
		-- the cockpit never shatters (the pilot rides it)
		local nose = Mock.Instance.new("Model")
		local seat = Mock.Instance.new("Seat")
		seat.Name = "PilotSeat"
		seat.Parent = nose
		nose.PrimaryPart = seat
		T.check(CS.shatter(owner, nose, Crash.profiles(cfg).ForwardFuselage, 60) == 1, "cockpit stays whole")
	end)

	T.test("whole fleet: every component profiled, gear is gear, wings tear outboard", function()
		for _, ac in fleet do
			local P = Crash.profiles(ac)
			for name in ac.components do
				local p = P[name]
				T.check(p ~= nil, ac.id .. "." .. name)
				if string.find(name, "Gear") then
					T.check(p.kind == "gear" and #p.sections == 0, ac.id .. "." .. name .. " is gear")
				end
				if string.find(name, "Engine") then
					T.check(p.kind == "engine", ac.id .. "." .. name)
				end
				if p.kind == "gear" or p.kind == "wing" or p.kind == "engine" then
					T.check(Damage.wearKind(name) == p.kind, ac.id .. "." .. name .. " wear kind agrees")
				end
			end
			for _, wname in { "LeftWing", "RightWing" } do
				local sec = P[wname].sections[1]
				T.check(sec and sec.id == "Outer", ac.id .. " " .. wname .. " has a break point")
				-- the plane never cuts through an engine or gear hanging off this wing
				for _, other in ac.components do
					if other.parent == wname then
						T.check(not Crash.inSection(sec, other.ref), ac.id .. " " .. wname .. " plane clears children")
					end
				end
				local d = Damage.new(ac.components)
				T.check(Damage.breakSection(d, wname, sec.id, sec.lost))
				T.check(Damage.isAttached(d, wname) and Damage.effectiveness(d, wname) < 0.75, ac.id .. " lift drops")
			end
		end
	end)

	T.test("wing tip inside the outer wing: small tear takes the tip, big tear the whole outer wing", function()
		local p = Crash.profiles(cfg).LeftWing
		local outer, tip
		for _, s in p.sections do
			if s.id == "Outer" then
				outer = s
			elseif s.id == "Tip" then
				tip = s
			end
		end
		T.check(outer and tip and tip.within == "Outer", "tip nests in the outer wing")
		T.check(p.sections[1].id == "Outer", "outer wing stays the first break point")
		T.check(tip.lost < outer.lost, "the tip is the smaller piece")
		local semispan = cfg.geometry.wing.rootLE[1] + cfg.geometry.wing.span
		local atTip = { -semispan * 0.97, 0, 8 }
		local midOuter = { -(outer.offset + tip.offset) / 2, 0, 6 }
		T.check(Crash.inSection(tip, atTip) and Crash.inSection(outer, atTip), "the tip point is in both")
		T.check(not Crash.inSection(tip, midOuter), "mid outer wing is not the tip")
		local s1 = Crash.sectionToBreak(p, atTip, p.sectionBreakDv + 0.5)
		T.check(s1 and s1.id == "Tip", "an ordinary tear at the tip takes the tip")
		local s2 = Crash.sectionToBreak(p, atTip, p.sectionBreakDv * 1.5)
		T.check(s2 and s2.id == "Outer", "a much harder hit takes the whole outer wing")
		local s3 = Crash.sectionToBreak(p, midOuter, p.sectionBreakDv + 0.5)
		T.check(s3 and s3.id == "Outer", "inboard of the tip it's the outer wing")
		T.check(Crash.sectionToBreak(p, atTip, 40, { Outer = true }) == nil, "nothing left once the outer wing is gone")
		local s4 = Crash.sectionToBreak(p, atTip, p.sectionBreakDv + 0.5, { Tip = true })
		T.check(s4 and s4.id == "Outer", "after the tip, the rest of the outer wing can still go")

		-- losses add up to the outer wing's, whichever order they go in
		local a = Damage.new(cfg.components)
		T.check(Damage.breakSection(a, "LeftWing", "Tip", tip.lost))
		T.check(Damage.breakSection(a, "LeftWing", "Outer", outer.lost))
		local b = Damage.new(cfg.components)
		T.check(Damage.breakSection(b, "LeftWing", "Outer", outer.lost))
		T.check(not Damage.breakSection(b, "LeftWing", "Tip", tip.lost), "the tip went with the outer wing")
		T.near(a.components.LeftWing.lostFraction, outer.lost, 1e-9, "tip then outer: no double count")
		T.near(b.components.LeftWing.lostFraction, outer.lost, 1e-9, "outer alone")
	end)

	T.test("nose cone and tail cone break points stay clear of the cockpit and the tail", function()
		local all = {
			cfg, fleet[3], fleet[4],
			require("../src/shared/Aircraft/Zenith990"),
			require("../src/shared/Aircraft/Leviathan8"),
			require("../src/shared/Aircraft/Twinspan6"),
		}
		for _, ac in all do
			local P = Crash.profiles(ac)
			local f = ac.geometry.fuselage
			for _, name in { "ForwardFuselage", "AftFuselage" } do
				local p = P[name]
				if p then
					T.check(p.kind == "fuselage", ac.id .. "." .. name)
					for _, sec in p.sections do
						T.check(sec.id == "Nose" or sec.id == "TailCone", ac.id .. " " .. sec.id)
						T.check(sec.lost > 0 and sec.lost < 0.2, ac.id .. " " .. sec.id .. " is a small piece")
						if sec.id == "Nose" then
							T.check(not Crash.inSection(sec, ac.cameras.cockpit), ac.id .. " nose break misses the pilot")
							T.check(Crash.inSection(sec, { 0, 0, f.noseZ + 0.2 }), ac.id .. " nose tip is in it")
						else
							T.check(Crash.inSection(sec, { 0, 0, f.tailEndZ - 0.2 }), ac.id .. " tail end is in it")
							for _, sname in { "vstab", "hstab" } do
								local st = ac.geometry[sname]
								if st then
									T.check(not Crash.inSection(sec, { 0, 0, st.rootLE[3] + st.rootChord * 0.5 }), ac.id .. " misses the " .. sname)
								end
							end
						end
						for cname, c in ac.components do
							if c.parent == name then
								T.check(not Crash.inSection(sec, c.ref), ac.id .. " " .. sec.id .. " clears " .. cname)
							end
						end
					end
				end
			end
		end
	end)

	T.test("T-tail: the fin can't lose its top when the tailplane sits on it", function()
		local k = fleet[1]
		T.check(k.components.HorizontalStab.parent == "VerticalStab", "Kestrel is a T-tail")
		T.check(#Crash.profiles(k).VerticalStab.sections == 0)
		T.check(#Crash.profiles(cfg).VerticalStab.sections == 1, "low tail keeps its fin break point")
	end)

	T.test("easy mode toughness: harder hits needed to dent, tear and split", function()
		local base = Crash.profiles(cfg).LeftWing
		local easy = Crash.profiles(cfg, 1.6).LeftWing
		T.check(easy ~= base and Crash.profiles(cfg, 1.6) == Crash.profiles(cfg, 1.6), "cached per toughness")
		T.near(easy.dentThreshold, base.dentThreshold * 1.6, 1e-9)
		T.check(easy.sectionBreakDv > base.sectionBreakDv and easy.secondaryBreakDv > base.secondaryBreakDv)
		local tip = { -15, 0, 8 }
		local dv = base.sectionBreakDv + 2
		T.check(Crash.sectionToBreak(base, tip, dv) ~= nil and Crash.sectionToBreak(easy, tip, dv) == nil)
	end)
	T.test("craters: none for gentle wrecks, bigger for heavier and faster crashes, capped", function()
		T.check(Crash.craterSize(20000, 5) == nil, "slow: no crater")
		T.check(Crash.craterSize(20000, 0 / 0) == nil, "NaN safe")
		local small = Crash.craterSize(2000, 40)
		local mid = Crash.craterSize(20000, 40)
		local fast = Crash.craterSize(20000, 80)
		local jumbo, rim = Crash.craterSize(300000, 80)
		T.check(small < mid and mid < fast and fast < jumbo, "scales with energy")
		T.between(mid, 4, 14, "small airliner crater radius (m)")
		T.check(jumbo <= 30 and rim > 0 and rim < jumbo, "capped, rim lower than radius")
	end)
	T.test("Fix all: every component back to 100%, failures gone, failed engines relit", function()
		local fm = FlightModel.new(cfg, { enginesRunning = true, toughness = 1.5, breakApart = true })
		Damage.hurt(fm.damage, "LeftWing", 5, true)
		Damage.hurt(fm.damage, "RightEngine", 5, true)
		fm:setFailure("engine1", true)
		fm:setFailure("fuelLeak", true)
		fm:setFailure("elevatorJam", true)
		T.check(not Damage.isAttached(fm.damage, "LeftWing"), "wing torn off before the fix")
		local limitBefore = fm.damage.components.LeftWing.cfg.impactThreshold
		fm.engines[2].failed = true
		fm:repairAll()
		for name, c in fm.damage.components do
			T.check(c.health == 1 and c.state == "normal", name .. " good as new")
		end
		T.check(not fm.damage.destroyed and #Damage.drainEvents(fm.damage) == 0, "no stale damage events")
		T.check(next(fm.failures) == nil, "failures cleared")
		T.check(fm.damage.components.LeftWing.cfg.impactThreshold == limitBefore, "easy-mode toughness kept")
		T.check(fm.damage.breakApart == true, "break-apart setting kept")
		T.check(fm.engines[1].running and fm.engines[2].running and not fm.engines[1].failed, "failed engines run again")
		local parked = FlightModel.new(cfg, { enginesRunning = true })
		parked:stopEngines()
		parked:repairAll()
		T.check(not parked.engines[1].running, "engines the pilot shut down stay off")
		T.check(fm:currentMass() > cfg.mass * 0.9, "torn-off mass is back")
	end)

	T.test("Fix all: late damage reports about the replaced parts are dropped", function()
		T.check(Crash.justRepaired(100, 100.2), "just after")
		T.check(not Crash.justRepaired(100, 100 + Crash.REPAIR_GRACE + 0.01), "later reports count again")
		T.check(not Crash.justRepaired(nil, 5) and not Crash.justRepaired("x", 5), "never repaired")
		T.check(not Crash.justRepaired(100, 99), "clock before the repair")
	end)

	T.test("crash strength: lower break limits, easy mode only a little tougher in crashes", function()
		local sim = FlightModel.new(cfg, { toughness = 1 })
		local easy = FlightModel.new(cfg, { toughness = 1.6 })
		local raw = cfg.components.LeftWing
		local w = sim.damage.components.LeftWing.cfg
		T.check(w.impactDestroy < raw.impactDestroy * 0.7, "a wing breaks well below its file value")
		T.check(w.impactThreshold < raw.impactThreshold and w.impactThreshold > raw.impactThreshold * 0.7, "small bumps still do nothing")
		local we = easy.damage.components.LeftWing.cfg
		T.check(we.impactDestroy > w.impactDestroy and we.impactDestroy < raw.impactDestroy, "easy is tougher, but not much")
		T.check(easy.gearLimits.sinkFail > sim.gearLimits.sinkFail, "easy landings keep their full help")
		T.check(Crash.crashToughness(1) == 1 and Crash.crashToughness(1.6) < 1.3, "crash toughness")
		T.check(Crash.profiles(cfg).LeftWing.sectionBreakDv < 13, "outer wings tear off sooner")
	end)

	T.test("a hit as hard as wreckDv wrecks the airframe; a firm one doesn't", function()
		local fm = FlightModel.new(cfg, { toughness = 1, breakApart = true })
		Damage.applyImpact(fm.damage, "LeftMainGear", 12)
		T.check(not fm.damage.destroyed, "a 12 m/s gear hit is not a wreck")
		Damage.applyImpact(fm.damage, "ForwardFuselage", Crash.STRENGTH.wreckDv + 1)
		T.check(fm.damage.destroyed, "a nose-in at wreck speed destroys the plane")
		T.check(Damage.state(fm.damage, "LeftWing") == "detached", "and breaks it apart")
		T.check(fm.damage.hardestDv > Crash.STRENGTH.wreckDv, "hardest hit recorded")
		local easy = FlightModel.new(cfg, { toughness = 1.6, breakApart = true })
		Damage.applyImpact(easy.damage, "ForwardFuselage", Crash.STRENGTH.wreckDv * 1.3)
		T.check(easy.damage.destroyed, "easy mode: a very hard hit still wrecks it")
		T.check(Crash.STRENGTH.fireDv < Crash.STRENGTH.hardCrashDv and Crash.STRENGTH.hardCrashDv < Crash.STRENGTH.wreckDv, "fire, then explosion, then wreck")
	end)

	T.test("crash fire (mock Roblox): once per part, capped per aircraft", function()
		local hasB, bsrc = pcall(require, "./generated/AircraftBuilder_src")
		local hasC, csrc = pcall(require, "./generated/CrashService_src")
		T.check(hasB and hasC, "run tests/run.sh")
		local req = function(path)
			return require(path)
		end
		local okB, Builder = pcall(Mock.loadModule, bsrc, "AircraftBuilder", "../src/shared/", req)
		local okC, CS = pcall(Mock.loadModule, csrc, "CrashService", "../src/shared/", req)
		T.check(okB and okC, tostring(Builder) .. " " .. tostring(CS))
		local model = Builder.build(cfg, Mock.CFrame.new(0, 100, 0))
		T.check(CS.ignite(model, "LeftWing"), "wing catches fire")
		T.check(not CS.ignite(model, "LeftWing"), "only once")
		local fires = 0
		for _, d in model:GetDescendants() do
			if d.ClassName == "Fire" then
				fires += 1
				T.check(d.Parent and d.Parent:IsA("BasePart") and d.Parent.Name ~= "Root", "on a visible part")
			end
		end
		T.check(fires == 1, "one fire: " .. fires)
		local n = 1
		for name in cfg.components do
			if CS.ignite(model, name) then
				n += 1
			end
		end
		T.check(n <= 6, "capped per aircraft: " .. n)
		T.check(CS.burns("LeftEngine") and CS.burns("RightWing") and CS.burns("Fuselage"), "fuel and body parts burn")
		T.check(not CS.burns("NoseGear") and not CS.burns("VerticalStab"), "gear and tail don't")
	end)

	T.test("crater model builds (mock Roblox): pit, rim and clods, all visual-only", function()
		local hasSrc, src = pcall(require, "./generated/CraterService_src")
		T.check(hasSrc, "run tests/run.sh")
		local ok, Craters = pcall(Mock.loadModule, src, "CraterService", "../src/shared/", function(path)
			return require(path)
		end)
		T.check(ok, tostring(Craters))
		local radius, rim = Crash.craterSize(20000, 50)
		local built, m = pcall(Craters.build, Mock.Vector3.new(0, 10, 0), Mock.Vector3.new(0, 1, 0), radius, rim, 7)
		T.check(built, tostring(m))
		local parts = 0
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") then
				parts += 1
				T.check(d.Anchored and not d.CanCollide and not d.CanQuery and not d.CanTouch, d.Name .. " is visual only")
			end
		end
		T.check(parts >= 20 and parts <= 50, "a few dozen parts, not hundreds: " .. parts)
	end)

	T.test("debris grinds to a stop on the ground and stays near the crash", function()
		local D = Crash.DEBRIS
		T.check(Crash.scrapeSpeed(0, 0.1) == 0 and Crash.scrapeSpeed(10, 0) == 10, "no speed, no time: unchanged")
		T.check(Crash.scrapeSpeed(60, 0.1) < 60 - 9.8 * D.scrapeMu * 0.1, "faster pieces dig in harder")
		-- a chunk thrown along the ground at 80 m/s from the crash site
		local x, vx, vz = 0, 80, 0
		local dt = 0.1
		local t = 0
		while (vx * vx + vz * vz) > 0.01 and t < 30 do
			local s = math.sqrt(vx * vx + vz * vz)
			local k = Crash.scrapeSpeed(s, dt) / s
			vx, vz = vx * k, vz * k
			vx, vz = Crash.holdNearSite(x, 0, vx, vz, dt)
			x += vx * dt
			t += dt
		end
		T.check(x <= D.maxSpread + 5, "stays within the debris field: " .. x)
		T.check(t < 6, "stops within a few seconds: " .. t)
		-- the hold only ever brakes the outward part of the motion
		local ivx, ivz = Crash.holdNearSite(10, 0, 30, 5, 0.1)
		T.check(ivx == 30 and ivz == 5, "inside the field nothing changes")
		local ox, oz = Crash.holdNearSite(D.maxSpread + 1, 0, 30, 5, 0.1)
		T.near(ox, 0, 1e-9, "no further out past the edge")
		T.near(oz, 5, 1e-9, "sideways sliding kept")
		local bx, bz = Crash.holdNearSite(D.maxSpread + 1, 0, -20, 0, 0.1)
		T.check(bx == -20 and bz == 0, "coming back in is fine")
		local mx = Crash.holdNearSite((D.softSpread + D.maxSpread) / 2, 0, 30, 0, 0.1)
		T.check(mx > 0 and mx < 30, "braked harder towards the edge: " .. mx)
		-- spinning dies out on the ground, slowly in the air
		T.check(Crash.spinFactor(true, 1) < 0.1 and Crash.spinFactor(false, 1) > 0.7, "tumbling")
	end)

	T.test("air drag: light skin panels flutter down, heavy chunks fly on", function()
		local sheet = Crash.tumbleArea(1.5, 1.0, 0.03)
		T.near(sheet, 0.75, 1e-9, "half the biggest face")
		local panel = Crash.dragSpeed(60, 25, sheet, 1)
		local engine = Crash.dragSpeed(60, 3000, Crash.tumbleArea(3, 2, 2), 1)
		T.check(panel < 30, "a 25 kg panel loses half its speed in a second: " .. panel)
		T.check(engine > 55, "an engine barely notices: " .. engine)
		T.check(Crash.dragSpeed(0, 25, sheet, 1) == 0 and Crash.dragSpeed(10, 0, sheet, 1) == 10, "bad input is harmless")
	end)

	T.test("loose debris settles on the server (mock Roblox)", function()
		local hasC, csrc = pcall(require, "./generated/CrashService_src")
		T.check(hasC, "run tests/run.sh")
		local CS = Mock.loadModule(csrc, "CrashService", "../src/shared/", function(path)
			return require(path)
		end)
		local folder = Mock.Instance.new("Folder")
		local groundY = 0
		CS._setHooksForTest({
			remotes = Mock.Instance.new("Folder"), debrisFolder = folder,
			registerDebris = function() end,
			groundBelow = function(pos, reach)
				if pos.Y - reach <= groundY then
					return Mock.Vector3.new(pos.X, groundY, pos.Z)
				end
				return nil
			end,
		})
		local S = 1 / 0.28
		local part = Mock.Instance.new("Part")
		part.Size = Mock.Vector3.new(6, 2, 4)
		part.CFrame = Mock.CFrame.new(0, 1, 0)
		part.Parent = folder
		part.AssemblyLinearVelocity = Mock.Vector3.new(70 * S, 0, 0)
		part.AssemblyAngularVelocity = Mock.Vector3.new(0, 0, 8)
		CS.makeGritty(part)
		T.check(part.CustomPhysicalProperties ~= nil, "grips the ground")
		CS.settle(part, part, nil)
		T.check(CS.siteOf(part) ~= nil, "came off on the ground: the crash site is here")
		local x = 0
		for _ = 1, 80 do
			CS._settleStepForTest(0.1)
			local v = part.AssemblyLinearVelocity
			x += v.X * 0.1
			part.CFrame = Mock.CFrame.new(x, 1, 0)
		end
		local v = part.AssemblyLinearVelocity
		T.check(v.Magnitude < 0.01 and part.AssemblyAngularVelocity.Magnitude < 0.01, "came to rest")
		T.check(x * 0.28 <= Crash.DEBRIS.maxSpread + 5, "near the crash: " .. x * 0.28 .. " m")
		-- a part lost high in the air has no site until it lands
		local high = Mock.Instance.new("Part")
		high.CFrame = Mock.CFrame.new(0, 2000, 0)
		high.Parent = folder
		CS.settle(high, high, nil)
		T.check(CS.siteOf(high) == nil, "no site in the air")
	end)
end }
