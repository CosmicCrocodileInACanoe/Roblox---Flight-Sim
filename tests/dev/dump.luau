local Mock = require("../RobloxMock")
local Enum = Mock.Enum
local Registry = require("../../src/shared/AircraftRegistry")
local src = require("../generated/AircraftBuilder_src")
local B = Mock.loadModule(src, "AircraftBuilder", "../../src/shared/", function(p) return require(p) end)
local Airlines = require("../../src/shared/Airlines")
local okAir, airline = pcall(require, "../generated/preview_airline")
local okOnly, only = pcall(require, "../generated/only_preview")
for _, id in (if okOnly then only else Registry.order) do
	local m = B.build(Airlines.apply(Registry.get(id), okAir and airline or nil), Mock.CFrame.new(0, 0, 0))
	-- windows (gui frames) and lettering, for the renderer
	for _, d in m:GetDescendants() do
		if d.ClassName == "SurfaceGui" and d.Parent then
			local p = d.Parent
			local c, s = p.CFrame, p.Size
			local right = d.Face.Name == "Right"
			local sgn = if right then 1 else -1
			local function line(shape, name, u, v, w, h, col)
				-- u, v: centre in the gui (0..1 from its top left); the gui's x runs toward
				-- -Z on the right face and +Z on the left face
				local q = c.p + c.r * (sgn * (s.X / 2 + 0.02)) + c.u * ((0.5 - v) * s.Y) + c.b * (sgn * (0.5 - u) * s.Z)
				print(string.format("%s %s %s %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.3f %.3f %.3f", id, shape, name,
					q.X, q.Y, q.Z, c.r.X * sgn, c.r.Y * sgn, c.r.Z * sgn, c.u.X, c.u.Y, c.u.Z, c.b.X * sgn, c.b.Y * sgn, c.b.Z * sgn, 0.02, h * s.Y, w * s.Z, col.R, col.G, col.B))
			end
			for _, f in d:GetChildren() do
				if f.ClassName == "Frame" and f.BackgroundTransparency ~= 1 and f.Position and f.Size then
					line("block", "Win", f.Position.X.Scale, f.Position.Y.Scale, f.Size.X.Scale, f.Size.Y.Scale, f.BackgroundColor3)
				elseif f.ClassName == "TextLabel" and f.Text and #f.Text > 0 then
					line("text:" .. f.Text:gsub(" ", "_"), "Text", 0.5, 0.5, 1, 1, f.TextColor3)
				end
			end
		end
	end
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") and (d.Transparency or 0) < 1 then
			local c, s = d.CFrame, d.Size
			local mesh = d:FindFirstChildOfClass("SpecialMesh")
			local shape = if mesh and tostring(mesh.MeshType.Name or mesh.MeshType):find("Cylinder") then "ecyl" elseif mesh then "ellipsoid" elseif d.ClassName == "WedgePart" then "wedge" else (d.Shape and d.Shape.Name or "block")
			local col = d.Color or { R = 0.5, G = 0.5, B = 0.5 }
			print(string.format("%s %s %s %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.4f %.3f %.3f %.3f", id, shape, d.Name,
				c.p.X, c.p.Y, c.p.Z, c.r.X, c.r.Y, c.r.Z, c.u.X, c.u.Y, c.u.Z, c.b.X, c.b.Y, c.b.Z, s.X, s.Y, s.Z, col.R, col.G, col.B))
		end
	end
end
