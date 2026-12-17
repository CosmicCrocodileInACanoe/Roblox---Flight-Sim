-- Dev helper: dump the hangar's starting designs (with a little paint) for render.py.
-- sh: luau tests/dev/dump_hangar.luau > parts.txt && python3 tests/dev/render.py parts.txt OUT
local Mock = require("../RobloxMock")
local Hangar = require("../../src/shared/Hangar")
local src = require("../generated/AircraftBuilder_src")
local B = Mock.loadModule(src, "AircraftBuilder", "../../src/shared/", function(p) return require(p) end)
for i, pr in Hangar.PRESETS do
	local d = Hangar.autoBalance(pr.design)
	local cfg = Hangar.toConfig(d, "preview")
	local m = B.build(cfg, Mock.CFrame.new(0, 0, 0))
	local tag = string.format("%d_%s", i, pr.label:gsub("%s", "_"):lower())
	for _, p in m:GetDescendants() do
		if p:IsA("BasePart") and (p.Transparency or 0) < 1 then
			local c, s = p.CFrame, p.Size
			local mesh = p:FindFirstChildOfClass("SpecialMesh")
			local shape = if mesh and tostring(mesh.MeshType.Name or mesh.MeshType):find("Cylinder") then "ecyl" elseif mesh then "ellipsoid" elseif p.ClassName == "WedgePart" then "wedge" else (p.Shape and p.Shape.Name or "block")
			local col = p.Color or { R = 0.5, G = 0.5, B = 0.5 }
			print(string.format("%s %s %s %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.3f %.3f %.3f", tag, shape, p.Name,
				c.p.X, c.p.Y, c.p.Z, c.r.X, c.r.Y, c.r.Z, c.u.X, c.u.Y, c.u.Z, c.b.X, c.b.Y, c.b.Z, s.X, s.Y, s.Z, col.R, col.G, col.B))
		end
	end
end
