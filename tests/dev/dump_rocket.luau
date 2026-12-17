-- Dev helper: dump the ready-made rockets through the Roblox mock for tests/dev/render.py.
-- First embed the builder: sh tests/run.sh (or see tests/dev/preview.sh for the pattern).
local Mock = require("../RobloxMock")
local Rocket = require("../../src/shared/Rocket")
local src = require("../generated/RocketBuilder_src")
local B = Mock.loadModule(src, "RocketBuilder", "../../src/shared/", function(p) return require(p) end)
for _, pr in Rocket.PRESETS do
	local m = B.build(Rocket.fromPreset(pr.id), Mock.CFrame.new(0, 0, 0))
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and (d.Transparency or 0) < 1 then
			local c, s = d.CFrame, d.Size
			local mesh = d:FindFirstChildOfClass("SpecialMesh")
			local shape = if mesh then "ellipsoid" elseif d.ClassName == "WedgePart" then "wedge" else (d.Shape and d.Shape.Name or "block")
			local col = d.Color or { R = 0.5, G = 0.5, B = 0.5 }
			print(string.format("%s %s %s %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.3f %.3f %.3f", pr.id, shape, d.Name,
				c.p.X, c.p.Y, c.p.Z, c.r.X, c.r.Y, c.r.Z, c.u.X, c.u.Y, c.u.Z, c.b.X, c.b.Y, c.b.Z, s.X, s.Y, s.Z, col.R, col.G, col.B))
		end
	end
end
