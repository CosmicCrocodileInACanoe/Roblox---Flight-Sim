--!strict
-- Builds a rocket model from a design: the parts stacked bottom to top, side boosters and
-- fins around the part they hang on, and markers (Attachments on the root) where RocketFx
-- draws engine flames ("Nozzle") and the parachute canopy ("Chute"). Used by the server
-- (the real rocket) and by the workshop preview.
--
-- Layout: the model's PrimaryPart "Root" is a small invisible part at the centre of the
-- rocket's base; +Y of the root is the rocket's nose direction. Every visible part is
-- welded to the root and carries attributes:
--   PartIndex (position in the design), Section (stage, 1 = top), and for side boosters
--   BoosterOf (the index of the booster pair). Markers carry the same attributes.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rocket = require(Shared.Rocket)
local Units = require(Shared.Units)

local RocketBuilder = {}

local SPM = Units.STUDS_PER_METER

local DARK = Color3.fromRGB(46, 48, 54)
local METAL = Color3.fromRGB(120, 124, 132)
local GLASS = Color3.fromRGB(20, 30, 46)

local function colorOf(design: any, i: number): Color3
	local c = Rocket.COLORS[design.colors[i] or 1] or Rocket.COLORS[1]
	return Color3.fromRGB(c.rgb[1], c.rgb[2], c.rgb[3])
end

type Ctx = { model: Model, root: BasePart, at: CFrame, count: number, weld: boolean }

local function tag(p: Instance, i: number, section: number, booster: number?)
	p:SetAttribute("PartIndex", i)
	p:SetAttribute("Section", section)
	if booster then
		p:SetAttribute("BoosterOf", booster)
	end
end

local function finish(ctx: Ctx, p: BasePart, parent: Instance?)
	p.Anchored = false
	p.CanCollide = false
	p.CanTouch = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent or ctx.model
	if ctx.weld then
		local w = Instance.new("WeldConstraint")
		w.Part0 = ctx.root
		w.Part1 = p
		w.Parent = p
	end
	ctx.count += 1
end

-- A vertical cylinder: diameter d, height h (studs), centred at local (x, y, z).
local function cyl(ctx: Ctx, d: number, h: number, x: number, y: number, z: number, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Cylinder
	p.Size = Vector3.new(math.max(h, 0.05), math.max(d, 0.05), math.max(d, 0.05))
	p.CFrame = ctx.at * CFrame.new(x, y, z) * CFrame.Angles(0, 0, math.pi / 2)
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	finish(ctx, p)
	return p
end

local function block(ctx: Ctx, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = ctx.at * cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	finish(ctx, p)
	return p
end

local function ball(ctx: Ctx, d: number, x: number, y: number, z: number, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.new(d, d, d)
	p.CFrame = ctx.at * CFrame.new(x, y, z)
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	finish(ctx, p)
	return p
end

-- A cone made of stacked cylinders, from diameter d0 at y0 to d1 at y0 + h.
local function cone(ctx: Ctx, d0: number, d1: number, h: number, x: number, y0: number, z: number, color: Color3, steps: number, list: { BasePart })
	for k = 0, steps - 1 do
		local t = (k + 0.5) / steps
		local d = d0 + (d1 - d0) * t
		local p = cyl(ctx, d, h / steps + 0.02, x, y0 + h * (k + 0.5) / steps, z, color)
		table.insert(list, p)
	end
end

-- An engine bell under (x, yTop, z): a mount, a widening nozzle, and a flame.
local function bell(ctx: Ctx, d: number, h: number, x: number, yTop: number, z: number, list: { BasePart }, flames: { Instance })
	table.insert(list, cyl(ctx, d * 0.7, h * 0.3, x, yTop - h * 0.15, z, METAL, Enum.Material.Metal))
	cone(ctx, d * 0.95, d * 0.45, h * 0.7, x, yTop - h, z, DARK, 3, list) -- wide at the bottom
	-- the flame itself is drawn on each client by RocketFx, from this marker on the root
	local nozzle = Instance.new("Attachment")
	nozzle.Name = "Nozzle"
	nozzle.CFrame = CFrame.new(x, yTop - h, z)
	nozzle:SetAttribute("FlameSize", d)
	nozzle.Parent = ctx.root
	table.insert(flames, nozzle :: any)
end

-- Builds the model at `at` (the base centre; +Y up the rocket). Returns the model, its
-- height in studs, and the number of parts. weld = false skips welds (static previews).
function RocketBuilder.build(design: any, at: CFrame, weld: boolean?): (Model, number, number)
	local model = Instance.new("Model")
	model.Name = "Rocket"
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(1, 1, 1)
	root.Transparency = 1
	root.CanCollide = false
	root.CanTouch = false
	root.CanQuery = false
	root.Anchored = false
	root.CFrame = at
	root.Parent = model
	model.PrimaryPart = root
	local ctx: Ctx = { model = model, root = root, at = at, count = 1, weld = weld ~= false }

	local section, host = Rocket.layout(design)
	local parts = design.parts
	-- bottom of each stack part (studs above the base)
	local bottoms, heights = {}, {}
	local y = 0
	for i = #parts, 1, -1 do
		local p = Rocket.byId[parts[i]]
		bottoms[i] = y
		heights[i] = p.height * SPM
		y += p.height * SPM
	end
	local total = y

	local seatAt: Vector3? = nil
	for i, id in parts do
		local p = Rocket.byId[id]
		local list: { BasePart } = {}
		local flames: { Instance } = {}
		local col = colorOf(design, i)
		local d = Rocket.DIAMETERS[p.size] * SPM
		local y0 = bottoms[i]
		local h = heights[i]
		if p.command then
			if id == "probe" then
				table.insert(list, cyl(ctx, d, h * 0.8, 0, y0 + h * 0.4, 0, col))
				table.insert(list, cyl(ctx, d * 0.5, h * 0.2, 0, y0 + h * 0.9, 0, METAL, Enum.Material.Metal))
				table.insert(list, block(ctx, Vector3.new(0.25, d * 0.9, 0.25), CFrame.new(d * 0.2, y0 + h + d * 0.4, 0), METAL, Enum.Material.Metal))
				table.insert(list, block(ctx, Vector3.new(d * 0.9, 0.12, d * 0.25), CFrame.new(0, y0 + h * 0.5, d * 0.5), GLASS, Enum.Material.Glass))
			else
				-- a cone-shaped capsule with a heat shield underneath and windows
				table.insert(list, cyl(ctx, d * 1.02, h * 0.08, 0, y0 + h * 0.04, 0, Color3.fromRGB(70, 52, 40)))
				cone(ctx, d, d * 0.45, h * 0.82, 0, y0 + h * 0.08, 0, col, 5, list)
				table.insert(list, cyl(ctx, d * 0.36, h * 0.1, 0, y0 + h * 0.95, 0, METAL, Enum.Material.Metal))
				for k = -1, 1, 2 do
					local wcf = CFrame.new(0, y0 + h * 0.45, 0) * CFrame.Angles(0, k * 0.5, 0) * CFrame.new(0, 0, -d * 0.36) * CFrame.Angles(-0.42, 0, 0)
					table.insert(list, block(ctx, Vector3.new(d * 0.16, d * 0.13, 0.15), wcf, GLASS, Enum.Material.Glass))
				end
			end
			seatAt = Vector3.new(0, y0 + h * 0.3, 0)
		elseif p.chute > 0 then
			table.insert(list, cyl(ctx, d * 0.5, h * 0.7, 0, y0 + h * 0.35, 0, col))
			table.insert(list, ball(ctx, d * 0.5, 0, y0 + h * 0.7, 0, col))
			-- the canopy is drawn by RocketFx when the chute opens, from this marker
			local mark = Instance.new("Attachment")
			mark.Name = "Chute"
			mark.CFrame = CFrame.new(0, y0 + h, 0)
			mark:SetAttribute("Width", (if p.size == "L" then 18 else 10) * SPM)
			mark:SetAttribute("Color", if p.size == "L" then "orange" else "white")
			mark.Parent = ctx.root
			tag(mark, i, section[i])
		elseif p.nose then
			cone(ctx, d, d * 0.12, h, 0, y0, 0, col, 6, list)
		elseif p.decoupler then
			table.insert(list, cyl(ctx, d * 1.04, h, 0, y0 + h / 2, 0, col))
			table.insert(list, cyl(ctx, d * 1.06, h * 0.25, 0, y0 + h / 2, 0, Color3.fromRGB(240, 200, 40)))
		elseif p.adapter then
			-- a cone-shaped tank: narrow on top (to fit the part above), wide at the bottom
			local dTop = Rocket.DIAMETERS.S * SPM
			cone(ctx, d, dTop, h, 0, y0, 0, col, 5, list)
			table.insert(list, cyl(ctx, d * 1.02, math.min(0.6, h * 0.1), 0, y0 + 0.3, 0, METAL, Enum.Material.Metal))
		elseif p.category == "tank" then
			table.insert(list, cyl(ctx, d, h, 0, y0 + h / 2, 0, col))
			table.insert(list, cyl(ctx, d * 1.02, math.min(0.6, h * 0.1), 0, y0 + 0.3, 0, METAL, Enum.Material.Metal))
			table.insert(list, cyl(ctx, d * 1.02, math.min(0.6, h * 0.1), 0, y0 + h - 0.3, 0, METAL, Enum.Material.Metal))
		elseif p.category == "engine" and p.spike then
			-- an aerospike: the housing, then a spike tapering down where the bell would be
			table.insert(list, cyl(ctx, d, h * 0.35, 0, y0 + h * 0.825, 0, col))
			table.insert(list, cyl(ctx, d * 0.9, h * 0.08, 0, y0 + h * 0.61, 0, DARK, Enum.Material.Metal))
			cone(ctx, d * 0.12, d * 0.7, h * 0.57, 0, y0, 0, METAL, 4, list) -- (wide at the top, pointing down)
			local nozzle = Instance.new("Attachment")
			nozzle.Name = "Nozzle"
			nozzle.CFrame = CFrame.new(0, y0, 0)
			nozzle:SetAttribute("FlameSize", d * 0.8)
			nozzle.Parent = ctx.root
			table.insert(flames, nozzle :: any)
		elseif p.category == "engine" then
			-- a short housing on top, the bell below it (sticks out under the stack)
			table.insert(list, cyl(ctx, d, h * 0.35, 0, y0 + h * 0.825, 0, col))
			bell(ctx, d * 0.85, h * 0.65, 0, y0 + h * 0.65, 0, list, flames)
		elseif p.solid and not p.attach then
			table.insert(list, cyl(ctx, d, h * 0.92, 0, y0 + h * 0.54, 0, col))
			table.insert(list, cyl(ctx, d * 1.02, 0.5, 0, y0 + h * 0.3, 0, Color3.fromRGB(200, 40, 40)))
			bell(ctx, d * 0.8, h * 0.08, 0, y0 + h * 0.08, 0, list, flames)
		elseif p.attach and host[i] then
			local hi = host[i] :: number
			local hp = Rocket.byId[parts[hi]]
			local hd = Rocket.DIAMETERS[hp.size] * SPM
			local hy0 = bottoms[hi]
			local hh = heights[hi]
			if p.fins then
				local fs = p.finScale
				local finH = math.max(math.min(hh * 0.8, 3.2 * SPM * fs), 1.5 * SPM)
				local finW = 1.1 * SPM * fs
				for k = 0, 3 do
					local a = k * math.pi / 2 + math.pi / 4
					-- a wedge: tall edge against the rocket, sloping out toward the bottom
					-- (a wedge's full-height back face is +Z: here it faces the rocket's axis)
					local cf = CFrame.new(0, hy0 + finH / 2, 0) * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -(hd / 2 + finW / 2))
					local w = Instance.new("WedgePart")
					w.Size = Vector3.new(0.3, finH, finW)
					w.CFrame = ctx.at * cf
					w.Color = col
					w.Material = Enum.Material.SmoothPlastic
					finish(ctx, w)
					table.insert(list, w)
				end
			elseif p.solid then
				-- boosters spaced evenly around the host (a pair: one each side), their
				-- bottoms level with the host's bottom
				local bd = 1.25 * SPM
				local bh = 6 * SPM
				local n = math.max(1, p.boosterCount)
				local r = hd / 2 + bd / 2 + 0.1
				for k = 0, n - 1 do
					local a = math.pi + 2 * math.pi * k / n -- (a pair: -x then +x)
					local bx, bz = math.cos(a) * r, -math.sin(a) * r
					local blist: { BasePart } = {}
					table.insert(blist, cyl(ctx, bd, bh * 0.8, bx, hy0 + bh * 0.48, bz, col))
					cone(ctx, bd, bd * 0.15, bh * 0.15, bx, hy0 + bh * 0.88, bz, col, 4, blist)
					table.insert(blist, block(ctx, Vector3.new(r * 0.9, 0.8, 0.8), CFrame.new(bx / 2, hy0 + bh * 0.7, bz / 2) * CFrame.Angles(0, a, 0), METAL, Enum.Material.Metal))
					bell(ctx, bd * 0.8, bh * 0.1, bx, hy0 + bh * 0.08, bz, blist, flames)
					for _, bp in blist do
						tag(bp, i, section[i], i)
					end
				end
			end
		end
		for _, part in list do
			tag(part, i, section[i])
		end
		for _, f in flames do
			tag(f, i, section[i], if p.attach then i else nil)
		end
	end

	-- materials: each part's painted panels in its material's look (steel shines,
	-- carbon fibre is woven); metal fittings, glass and bells stay as they are
	for _, part in model:GetDescendants() do
		local i = part:GetAttribute("PartIndex")
		if part:IsA("BasePart") and type(i) == "number" then
			local mat = Rocket.materialOf(design, i)
			if mat.id ~= "aluminium" then
				local c, pc = colorOf(design, i), part.Color
				if math.abs(c.R - pc.R) < 0.004 and math.abs(c.G - pc.G) < 0.004 and math.abs(c.B - pc.B) < 0.004 then
					local ok, m = pcall(function()
						return (Enum.Material :: any)[mat.look.material]
					end)
					if ok and m then
						part.Material = m
						part.Reflectance = mat.look.reflectance
					end
				end
			end
		end
	end

	-- the seat for the pilot, inside the command part (the character is hidden in flight)
	local seat = Instance.new("Seat")
	seat.Name = "PilotSeat"
	seat.Size = Vector3.new(2, 0.4, 2)
	seat.Transparency = 1
	local sp = seatAt or Vector3.new(0, total * 0.8, 0)
	seat.CFrame = ctx.at * CFrame.new(sp)
	finish(ctx, seat)
	seat.CanCollide = false
	seat.Massless = false
	root.Massless = false

	model:SetAttribute("Height", total)
	return model, total, ctx.count
end

return RocketBuilder
