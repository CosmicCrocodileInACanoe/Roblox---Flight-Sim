--!nonstrict
-- Wreckage: big parts tear into skin shards, ribs, spars, frames and stringers.
local Wreckage = require("../src/shared/Wreckage")
local Mock = require("./RobloxMock")
local Crash = require("../src/shared/Crash")
local cfg = require("../src/shared/Aircraft/Meridian200")
local V = Wreckage.Vec
local SPM = 1 / 0.28

local SHAPES = {
	{ name = "thick wing panel (wedge)", d = { shape = "wedge", size = V.new(1.6, 10, 12) } },
	{ name = "thin control surface (wedge)", d = { shape = "wedge", size = V.new(0.3, 6, 9) } },
	{ name = "flat sheet (block)", d = { shape = "block", size = V.new(0.25, 8, 11) } },
	{ name = "fuselage ring (cylinder)", d = { shape = "cylinder", size = V.new(11.4, 14, 14) } },
	{ name = "nose (ellipsoid)", d = { shape = "ellipsoid", size = V.new(13, 12, 30) } },
	{ name = "box section (block)", d = { shape = "block", size = V.new(5, 6, 8) } },
}

local function roles(list)
	local out = {}
	for _, p in list do
		out[p.role] = (out[p.role] or 0) + 1
	end
	return out
end

return { name = "Wreckage", run = function(T)
	T.test("every shape breaks into sane pieces inside its own outline", function()
		for _, s in SHAPES do
			local list = Wreckage.fracture(s.d, { seed = 11 })
			T.check(#list >= 6 and #list <= Wreckage.DEFAULTS.maxPieces, s.name .. ": count " .. #list)
			local sz = s.d.size
			local reach = math.sqrt(sz.X * sz.X + sz.Y * sz.Y + sz.Z * sz.Z) / 2 * 1.25 + 1
			local anchored = false
			for _, p in list do
				T.check(p.shape == "block" or p.shape == "wedge", "shape")
				T.check(p.size.X > 0 and p.size.Y > 0 and p.size.Z > 0, s.name .. ": positive size")
				T.check(p.pos.X == p.pos.X and p.pos.Magnitude <= reach, s.name .. ": inside, " .. p.pos.Magnitude)
				-- axes orthonormal and right-handed (CFrame.fromMatrix needs that)
				T.near(p.right.Magnitude, 1, 1e-6, "unit right")
				T.near(p.up.Magnitude, 1, 1e-6, "unit up")
				T.near(p.right:Dot(p.up), 0, 1e-6, "right _|_ up")
				T.near(p.right:Cross(p.up):Dot(p.back), 1, 1e-6, s.name .. ": right-handed")
				-- no piece is as big as the part it came from
				T.check(math.max(p.size.X, p.size.Y, p.size.Z) <= math.max(sz.X, sz.Y, sz.Z) * 1.2, s.name .. ": smaller")
				if p.solid and not p.loose then
					anchored = true
				end
			end
			T.check(anchored, s.name .. ": something stays to land on")
		end
	end)

	T.test("a wing panel shows torn skins with ribs and a spar; a thin sheet is just shards", function()
		local thick = roles(Wreckage.fracture(SHAPES[1].d, { seed = 3, maxPieces = 60 }))
		T.check((thick.skin or 0) >= 12 and thick.rib == 2 and thick.spar == 1, "wing box")
		local thin = roles(Wreckage.fracture(SHAPES[3].d, { seed = 3 }))
		T.check((thin.skin or 0) >= 8 and thin.rib == nil and thin.spar == nil, "sheet")
	end)

	T.test("a body ring shows curved plates, a broken frame, stringers and a floor beam", function()
		local r = roles(Wreckage.fracture(SHAPES[4].d, { seed = 5 }))
		T.check((r.skin or 0) >= 8 and (r.frame or 0) >= 2 and (r.stringer or 0) >= 2 and r.beam == 1, "ring")
		-- a narrow pod has no floor
		local pod = roles(Wreckage.fracture({ shape = "cylinder", size = V.new(10, 5, 5) }, { seed = 5 }))
		T.check(pod.beam == nil and (pod.skin or 0) >= 4, "pod")
	end)

	T.test("ring plates sit on the skin, facing out", function()
		local sz = SHAPES[4].d.size
		for _, p in Wreckage.fracture(SHAPES[4].d, { seed = 9, bendDeg = 0 }) do
			if p.role == "skin" then
				local radial = math.sqrt(p.pos.Y * p.pos.Y + p.pos.Z * p.pos.Z)
				T.between(radial, sz.Y / 2 - 2, sz.Y / 2 + 0.3, "on the skin (pushed in a little)")
				local outward = V.new(0, p.pos.Y, p.pos.Z).Unit
				T.check(p.up:Dot(outward) > 0.9, "faces out")
			end
		end
	end)

	T.test("thin sheet shards cover most of the sheet, with some missing", function()
		local sz = SHAPES[3].d.size
		local area = 0
		for _, p in Wreckage.fracture(SHAPES[3].d, { seed = 2, bendDeg = 0, missingChance = 0, maxPieces = 200 }) do
			area += p.size.Y * p.size.Z / 2
		end
		T.between(area / (sz.Y * sz.Z), 0.7, 0.98, "covered")
		local gappy = 0
		for _, p in Wreckage.fracture(SHAPES[3].d, { seed = 2, bendDeg = 0, missingChance = 0.5, maxPieces = 200 }) do
			gappy += p.size.Y * p.size.Z / 2
		end
		T.check(gappy < area, "missing pieces leave gaps")
	end)

	T.test("deterministic by seed, different seeds tear differently, caps hold", function()
		local a = Wreckage.fracture(SHAPES[5].d, { seed = 42 })
		local b = Wreckage.fracture(SHAPES[5].d, { seed = 42 })
		local c = Wreckage.fracture(SHAPES[5].d, { seed = 43 })
		T.check(#a == #b, "same count")
		for i = 1, #a do
			T.check((a[i].pos - b[i].pos).Magnitude < 1e-9, "same pieces")
		end
		local differs = #a ~= #c or (a[1].pos - c[1].pos).Magnitude > 1e-6
		T.check(differs, "another seed, another tear")
		for _, s in SHAPES do
			local few = Wreckage.fracture(s.d, { seed = 1, maxPieces = 8 })
			T.check(#few <= 8, "cap " .. #few)
		end
		-- the structure survives a tight cap
		T.check(roles(Wreckage.fracture(SHAPES[1].d, { seed = 1, maxPieces = 9 })).rib ~= nil, "ribs kept under a cap")
	end)

	T.test("small parts are left alone", function()
		T.check(not Wreckage.worthIt(V.new(2, 3, 4), SPM), "small")
		T.check(Wreckage.worthIt(V.new(1, 1, 6), SPM), "long enough")
	end)

	T.test("torn edges, fire handover and the budget on a real built aircraft (mock Roblox)", function()
		local hasB, bsrc = pcall(require, "./generated/AircraftBuilder_src")
		local hasC, csrc = pcall(require, "./generated/CrashService_src")
		T.check(hasB and hasC, "run tests/run.sh")
		local req = function(path)
			return require(path)
		end
		local Builder = Mock.loadModule(bsrc, "AircraftBuilder", "../src/shared/", req)
		local CS = Mock.loadModule(csrc, "CrashService", "../src/shared/", req)
		local folder = Mock.Instance.new("Folder")
		CS._setHooksForTest({ remotes = Mock.Instance.new("Folder"), debrisFolder = folder, registerDebris = function() end })
		CS._resetWreckBudgetForTest()
		local owner = { UserId = 9 }
		local model = Builder.build(cfg, Mock.CFrame.new(0, 100, 0))
		model.PrimaryPart.AssemblyLinearVelocity = Mock.Vector3.new(0, 0, -150)
		model.PrimaryPart.AssemblyAngularVelocity = Mock.Vector3.zero
		-- the outer wing tears off: both sides of the tear turn ragged
		local profile = Crash.profiles(cfg).LeftWing
		local okB, debris = pcall(CS.breakSection, owner, model, cfg, "LeftWing", profile.sections[1])
		T.check(okB and debris, tostring(debris))
		local function wreckIn(inst)
			local n = 0
			for _, d in inst:GetDescendants() do
				if d:IsA("BasePart") and d:GetAttribute("Wreck") then
					n += 1
					local held = false
					for _, j in d:GetJoints() do
						held = true
					end
					T.check(held, "wreck piece is welded on")
				end
			end
			return n
		end
		T.check(wreckIn(debris) >= 8, "ragged edge on the torn-off piece")
		T.check(wreckIn(model.LeftWing) >= 8, "ragged edge on the wing left behind")
		for _, d in model.LeftWing:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("Wreck") then
				T.check(d.Massless, "the flying aircraft gains no mass")
			end
		end
		-- a fire on a wrecked part moves to its biggest piece
		local part = Mock.Instance.new("Part")
		part.Size = Mock.Vector3.new(1.5, 12, 12)
		part.CanCollide = true
		part.Color = Mock.Color3.fromRGB(230, 230, 235)
		part.Parent = folder
		local fire = Mock.Instance.new("Fire")
		fire.Parent = part
		local stay, loose = CS.wreckPart(part, 4, 20)
		T.check(stay and #stay > 0 and loose, "wrecked")
		T.check(part.Parent == nil and fire.Parent ~= nil and fire.Parent ~= part and fire.Parent:GetAttribute("Wreck") == "skin", "fire moved")
		-- the game-wide budget: once it's spent, parts stay whole
		local spent = 0
		for _ = 1, 200 do
			local p = Mock.Instance.new("Part")
			p.Size = Mock.Vector3.new(1.5, 12, 12)
			p.Color = Mock.Color3.fromRGB(230, 230, 235)
			p.Parent = folder
			local _, _, done = CS.wreckMany({ p }, 28, 1)
			spent += done
		end
		local cap = require("../src/shared/GameConfig").crash.wreck
		T.check(spent >= 2 and spent * cap.minPiecesPerPart <= cap.burst + 50, "budget caps wreckage: " .. spent)
	end)
end }
