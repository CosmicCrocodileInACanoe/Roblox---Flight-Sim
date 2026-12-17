-- Dev helper: dump the launch site with a rocket on the pad for tests/dev/render.py.
-- Embed tests/generated/LaunchSiteBuilder_src.luau first, like tests/run.sh does for the builders.
local Mock = require("../RobloxMock")
local Rocket = require("../../src/shared/Rocket")
local rsrc = require("../generated/RocketBuilder_src")
local ssrc = require("../generated/LaunchSiteBuilder_src")
local function rq(p) return require(p) end
local B = Mock.loadModule(rsrc, "RocketBuilder", "../../src/shared/", rq)
local S = Mock.loadModule(ssrc, "LaunchSiteBuilder", "../../src/shared/", rq)
local site = Rocket.SITE
local root = Mock.Instance.new("Folder")
local f = S.build(root)
local m = B.build(Rocket.fromPreset("heavy"), Mock.CFrame.new(site.x, site.padTop + 0.6, site.z))
local function dump(container)
	for _, d in container:GetDescendants() do
		if d:IsA("BasePart") and (d.Transparency or 0) < 1 then
			local c, s = d.CFrame, d.Size
			local mesh = d:FindFirstChildOfClass("SpecialMesh")
			local shape = if mesh then "ellipsoid" elseif d.ClassName == "WedgePart" then "wedge" else (d.Shape and d.Shape.Name or "block")
			local col = d.Color or { R = 0.5, G = 0.5, B = 0.5 }
			print(string.format("site %s %s %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.3f %.3f %.3f", shape, d.Name,
				c.p.X - site.x, c.p.Y, c.p.Z - site.z, c.r.X, c.r.Y, c.r.Z, c.u.X, c.u.Y, c.u.Z, c.b.X, c.b.Y, c.b.Z, s.X, s.Y, s.Z, col.R, col.G, col.B))
		end
	end
end
dump(f); dump(m)
