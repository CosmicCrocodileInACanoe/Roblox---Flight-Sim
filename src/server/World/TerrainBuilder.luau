--!strict
-- Low-poly terrain mesh, seabed and sea surface built from the shared height field.
-- Using anchored parts (instead of voxel Terrain) keeps memory predictable over a
-- 73 x 47 km area and gives the stylised faceted look. The 36 x 18 km core around the
-- airports uses the fine grid; the outer ring uses cells twice the size. The sea is a
-- handful of mesh-scaled tiles that run on past the land to the horizon.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorldGen = require(Shared.WorldGen)
local Regions = require(Shared.Regions)
local Geometry = require(script.Parent.Geometry)

local TerrainBuilder = {}

local THICKNESS = 30

-- Natural, slightly muted palette (real ground is far less saturated than "game green").
-- Every triangle also gets a small deterministic shade/hue jitter (see `jitter`), so
-- large areas read as mottled fields and hillsides instead of flat-coloured facets.
local GRASS = {
	Color3.fromRGB(98, 128, 64), -- meadow
	Color3.fromRGB(110, 136, 68),
	Color3.fromRGB(88, 118, 58),
	Color3.fromRGB(122, 132, 72), -- olive pasture
	Color3.fromRGB(104, 124, 62),
}
local FIELDS = {
	Color3.fromRGB(162, 150, 96), -- ripe crop / hay
	Color3.fromRGB(138, 132, 82), -- stubble
	Color3.fromRGB(116, 98, 72), -- ploughed soil
}
local FOREST = { Color3.fromRGB(58, 84, 46), Color3.fromRGB(50, 76, 44), Color3.fromRGB(66, 90, 50) }
local SCRUB = Color3.fromRGB(112, 110, 78) -- dry scrub between the tree line and rock
local ROCK = Color3.fromRGB(116, 110, 102)
local ROCK_DARK = Color3.fromRGB(92, 88, 82)
local SNOW = Color3.fromRGB(236, 240, 246)
local SAND = Color3.fromRGB(206, 190, 148)
local WET_SAND = Color3.fromRGB(164, 150, 118)
local SEABED = Color3.fromRGB(78, 98, 100)

-- World region palettes (see Regions.luau).
local DUNES = { Color3.fromRGB(222, 184, 126), Color3.fromRGB(212, 172, 112), Color3.fromRGB(230, 196, 140) }
local DESERT_FLAT = Color3.fromRGB(198, 168, 120) -- gravel plain between the dunes
local SANDSTONE = Color3.fromRGB(176, 104, 64)
local SANDSTONE_DARK = Color3.fromRGB(146, 84, 54)
local ALP_MEADOW = { Color3.fromRGB(96, 138, 62), Color3.fromRGB(108, 146, 66), Color3.fromRGB(88, 128, 58) }
local CONIFER = { Color3.fromRGB(38, 64, 40), Color3.fromRGB(44, 70, 44), Color3.fromRGB(34, 58, 38) }
local GLACIER_BLUE = Color3.fromRGB(206, 224, 240)
local CORAL_SAND = Color3.fromRGB(240, 230, 204)
local JUNGLE = { Color3.fromRGB(54, 118, 52), Color3.fromRGB(64, 132, 56), Color3.fromRGB(46, 104, 48) }
local LAVA_ROCK = Color3.fromRGB(78, 72, 70)
local SUBTROPIC = { Color3.fromRGB(66, 108, 56), Color3.fromRGB(74, 116, 60), Color3.fromRGB(58, 98, 52) }
local TUNDRA = Color3.fromRGB(128, 126, 100)
local ARCTIC_ROCK = Color3.fromRGB(64, 66, 72)
local SNOWFIELD = Color3.fromRGB(240, 244, 250)
-- The outer ring of regions.
local CANYON_TOP = { Color3.fromRGB(190, 112, 70), Color3.fromRGB(176, 100, 62), Color3.fromRGB(198, 124, 78) }
local CANYON_WALL = { Color3.fromRGB(166, 76, 46), Color3.fromRGB(150, 66, 40), Color3.fromRGB(184, 92, 56), Color3.fromRGB(206, 146, 96) }
local CANYON_FLOOR = Color3.fromRGB(120, 112, 70) -- cottonwoods and scrub along the river
local OLIVE_HILL = { Color3.fromRGB(122, 124, 72), Color3.fromRGB(134, 128, 80), Color3.fromRGB(110, 116, 66) }
local DRY_GRASS = Color3.fromRGB(176, 158, 104)
local LIMESTONE = Color3.fromRGB(206, 200, 184)
local TAIGA = { Color3.fromRGB(40, 66, 46), Color3.fromRGB(34, 58, 42), Color3.fromRGB(48, 74, 50) }
local BOG = Color3.fromRGB(110, 112, 74)
local PADDY = { Color3.fromRGB(120, 162, 76), Color3.fromRGB(104, 150, 70), Color3.fromRGB(138, 170, 84) }
local KARST_GREEN = { Color3.fromRGB(56, 104, 56), Color3.fromRGB(48, 94, 52) }
local KARST_ROCK = Color3.fromRGB(168, 166, 152)
local SALT = Color3.fromRGB(244, 244, 238)
local SALT_CRUST = Color3.fromRGB(226, 224, 214)
local BARE_MOUNTAIN = { Color3.fromRGB(150, 120, 100), Color3.fromRGB(124, 104, 92), Color3.fromRGB(170, 140, 112) }
local SAVANNA = { Color3.fromRGB(196, 170, 98), Color3.fromRGB(184, 158, 88), Color3.fromRGB(170, 152, 86) }
local GRANITE = Color3.fromRGB(150, 140, 128)
local RED_EARTH = { Color3.fromRGB(184, 88, 46), Color3.fromRGB(196, 100, 54), Color3.fromRGB(170, 80, 44) }
local SPINIFEX = Color3.fromRGB(170, 150, 88)
local MONOLITH = Color3.fromRGB(176, 78, 42)
local MUD = Color3.fromRGB(122, 102, 72)
local RAINFOREST = { Color3.fromRGB(34, 92, 40), Color3.fromRGB(42, 104, 44), Color3.fromRGB(30, 84, 38) }
local BLACK_SAND = Color3.fromRGB(52, 50, 50)
local LAVA_FIELD = { Color3.fromRGB(62, 60, 60), Color3.fromRGB(74, 70, 68), Color3.fromRGB(54, 52, 54) }
local MOSS = { Color3.fromRGB(102, 128, 70), Color3.fromRGB(116, 138, 76) }
local ASH = Color3.fromRGB(92, 86, 84)
local WHEAT = { Color3.fromRGB(214, 182, 104), Color3.fromRGB(200, 168, 92), Color3.fromRGB(176, 164, 96), Color3.fromRGB(132, 142, 76) }

-- Deterministic +-amount brightness wobble with a touch of warm/cool shift.
local function jitter(c: Color3, x: number, z: number, amount: number): Color3
	local k = (WorldGen.rand(x, z, 41) - 0.5) * 2 * amount
	local warm = (WorldGen.rand(x, z, 43) - 0.5) * amount * 0.5
	return Color3.new(
		math.clamp(c.R * (1 + k + warm), 0, 1),
		math.clamp(c.G * (1 + k), 0, 1),
		math.clamp(c.B * (1 + k - warm), 0, 1)
	)
end

local function pick(list: { Color3 }, x: number, z: number, salt: number): Color3
	local idx = 1 + math.floor(WorldGen.rand(x, z, salt) * #list)
	return list[math.clamp(idx, 1, #list)]
end

local function pickColor(h: number, slope: number, x: number, z: number): (Color3, Enum.Material)
	if h < 6 then
		if h < -8 then
			return SEABED, Enum.Material.Sand
		end
		-- the strip just above the waterline is darker, damp sand
		return jitter(if h < 2 then WET_SAND else SAND, x, z, 0.05), Enum.Material.Sand
	end
	if h > 3000 + WorldGen.rand(x / 900, z / 900, 7) * 500 then
		return jitter(SNOW, x, z, 0.02), if slope > 0.6 then Enum.Material.Glacier else Enum.Material.Snow
	end
	if slope > 0.55 or h > 2300 then
		local rock = ROCK:Lerp(ROCK_DARK, WorldGen.rand(x, z, 3))
		-- the steepest faces are bare cliff; gentler high ground is broken slate
		return jitter(rock, x, z, 0.06), if slope > 0.7 then Enum.Material.Rock else Enum.Material.Slate
	end
	if h > 1700 and slope > 0.3 then
		return jitter(SCRUB, x, z, 0.07), Enum.Material.Ground
	end
	local n = WorldGen.fbm(x / 5000, z / 5000, 2, 77)
	if n > 0.25 then
		return jitter(pick(FOREST, x, z, 45), x, z, 0.08), Enum.Material.Grass
	end
	-- farmland: patches of crop, stubble and bare soil in the lowlands
	if h < 900 and slope < 0.12 and WorldGen.rand(x / 1200, z / 1200, 13) > 0.72 then
		return jitter(pick(FIELDS, x / 1200, z / 1200, 17), x, z, 0.05), Enum.Material.Ground
	end
	return jitter(pick(GRASS, x / 1500, z / 1500, 11), x, z, 0.07), Enum.Material.Grass
end

-- Colour and material for a world region's theme (falls back to the home palette).
local function pickThemed(theme: string, h: number, slope: number, x: number, z: number): (Color3, Enum.Material)
	if theme == "temperate" then
		return pickColor(h, slope, x, z)
	end
	if h < -8 then
		return SEABED, Enum.Material.Sand
	end
	if theme == "desert" then
		if h < 6 then
			return jitter(if h < 2 then WET_SAND else SAND, x, z, 0.04), Enum.Material.Sand
		end
		if slope > 0.35 or h > 260 then
			local c = SANDSTONE:Lerp(SANDSTONE_DARK, WorldGen.rand(x, z, 3))
			return jitter(c, x, z, 0.05), if slope > 0.6 then Enum.Material.Sandstone else Enum.Material.Rock
		end
		if slope < 0.04 and WorldGen.fbm(x / 6000, z / 6000, 2, 19) > 0.3 then
			return jitter(DESERT_FLAT, x, z, 0.05), Enum.Material.Ground
		end
		return jitter(pick(DUNES, x / 1100, z / 1100, 11), x, z, 0.05), Enum.Material.Sand
	elseif theme == "alpine" then
		if h < 6 then
			return jitter(WET_SAND, x, z, 0.05), Enum.Material.Pebble
		end
		if h > 3700 + WorldGen.rand(x / 900, z / 900, 7) * 500 then
			return jitter(if slope > 0.6 then GLACIER_BLUE else SNOW, x, z, 0.02), if slope > 0.6 then Enum.Material.Glacier else Enum.Material.Snow
		end
		if slope > 0.45 or h > 3100 then
			local rock = ROCK:Lerp(ROCK_DARK, WorldGen.rand(x, z, 3))
			return jitter(rock, x, z, 0.06), if slope > 0.7 then Enum.Material.Rock else Enum.Material.Slate
		end
		if h > 2150 then
			return jitter(pick(CONIFER, x / 900, z / 900, 45), x, z, 0.07), Enum.Material.Grass
		end
		return jitter(pick(ALP_MEADOW, x / 1200, z / 1200, 11), x, z, 0.06), Enum.Material.Grass
	elseif theme == "tropical" then
		if h < 9 then
			return jitter(CORAL_SAND, x, z, 0.03), Enum.Material.Sand
		end
		if h > 500 and slope > 0.25 then
			return jitter(LAVA_ROCK, x, z, 0.08), Enum.Material.Basalt
		end
		return jitter(pick(JUNGLE, x / 900, z / 900, 45), x, z, 0.08), Enum.Material.Grass
	elseif theme == "metro" then
		if h < 6 then
			return jitter(SAND, x, z, 0.05), Enum.Material.Sand
		end
		if slope > 0.6 then
			return jitter(ROCK, x, z, 0.06), Enum.Material.Rock
		end
		return jitter(pick(SUBTROPIC, x / 1000, z / 1000, 45), x, z, 0.07), Enum.Material.Grass
	elseif theme == "arctic" then
		if h < 5 then
			return jitter(ARCTIC_ROCK, x, z, 0.06), Enum.Material.Pebble
		end
		if slope > 0.55 then
			return jitter(ARCTIC_ROCK, x, z, 0.08), Enum.Material.Rock
		end
		if h < 70 and slope < 0.15 and WorldGen.fbm(x / 5000, z / 5000, 2, 23) > 0.15 then
			return jitter(TUNDRA, x, z, 0.06), Enum.Material.Ground
		end
		if slope > 0.35 then
			return jitter(GLACIER_BLUE, x, z, 0.03), Enum.Material.Glacier
		end
		return jitter(SNOWFIELD, x, z, 0.02), Enum.Material.Snow
	elseif theme == "canyon" then
		if h < 6 then
			return jitter(WET_SAND, x, z, 0.05), Enum.Material.Sand
		end
		if slope > 0.4 then
			-- banded canyon walls and butte sides
			local band = 1 + math.floor((h / 90) % #CANYON_WALL)
			return jitter(CANYON_WALL[band], x, z, 0.04), if slope > 0.7 then Enum.Material.Sandstone else Enum.Material.Rock
		end
		if h < 160 then
			return jitter(CANYON_FLOOR, x, z, 0.06), Enum.Material.Ground
		end
		return jitter(pick(CANYON_TOP, x / 1200, z / 1200, 11), x, z, 0.05), Enum.Material.Sandstone
	elseif theme == "mediterranean" then
		if h < 6 then
			return jitter(SAND, x, z, 0.04), Enum.Material.Sand
		end
		if slope > 0.5 or h > 900 then
			return jitter(LIMESTONE, x, z, 0.04), Enum.Material.Limestone
		end
		if WorldGen.fbm(x / 3000, z / 3000, 2, 29) > 0.2 then
			return jitter(DRY_GRASS, x, z, 0.06), Enum.Material.Ground
		end
		return jitter(pick(OLIVE_HILL, x / 900, z / 900, 45), x, z, 0.06), Enum.Material.Grass
	elseif theme == "taiga" then
		if h < 6 then
			return jitter(WET_SAND, x, z, 0.05), Enum.Material.Pebble
		end
		if slope > 0.5 then
			return jitter(ROCK, x, z, 0.06), Enum.Material.Rock
		end
		if h < 30 and slope < 0.1 then
			return jitter(BOG, x, z, 0.06), Enum.Material.Mud
		end
		return jitter(pick(TAIGA, x / 800, z / 800, 45), x, z, 0.07), Enum.Material.Grass
	elseif theme == "karst" then
		if h < 6 then
			return jitter(MUD, x, z, 0.05), Enum.Material.Mud
		end
		if slope > 0.9 then
			return jitter(KARST_ROCK, x, z, 0.06), Enum.Material.Limestone
		end
		if slope > 0.25 or h > 200 then
			return jitter(pick(KARST_GREEN, x / 700, z / 700, 45), x, z, 0.07), Enum.Material.Grass
		end
		-- flat valley floor: a patchwork of paddies
		return jitter(pick(PADDY, x / 1500, z / 1500, 17), x, z, 0.05), Enum.Material.Grass
	elseif theme == "saltflat" then
		if h < 6 then
			return jitter(WET_SAND, x, z, 0.05), Enum.Material.Pebble
		end
		if slope < 0.03 and h > 900 then
			return jitter(if WorldGen.rand(x / 1500, z / 1500, 13) > 0.5 then SALT else SALT_CRUST, x, z, 0.01), Enum.Material.Salt
		end
		if h > 3200 then
			return jitter(SNOW, x, z, 0.02), Enum.Material.Snow
		end
		return jitter(pick(BARE_MOUNTAIN, x / 900, z / 900, 45), x, z, 0.06), if slope > 0.6 then Enum.Material.Rock else Enum.Material.Ground
	elseif theme == "savanna" then
		if h < 6 then
			return jitter(SAND, x, z, 0.05), Enum.Material.Sand
		end
		if h > 2700 + WorldGen.rand(x / 900, z / 900, 7) * 300 then
			return jitter(SNOW, x, z, 0.02), Enum.Material.Snow
		end
		if h > 1400 then
			return jitter(ROCK:Lerp(ROCK_DARK, WorldGen.rand(x, z, 3)), x, z, 0.06), Enum.Material.Basalt
		end
		if h > 700 then
			return jitter(pick(CONIFER, x / 900, z / 900, 45):Lerp(SUBTROPIC[1], 0.5), x, z, 0.06), Enum.Material.Grass -- montane forest
		end
		if slope > 0.35 then
			return jitter(GRANITE, x, z, 0.06), Enum.Material.Granite
		end
		return jitter(pick(SAVANNA, x / 1300, z / 1300, 11), x, z, 0.06), Enum.Material.Grass
	elseif theme == "outback" then
		if h < 6 then
			return jitter(SAND, x, z, 0.05), Enum.Material.Sand
		end
		if slope > 0.45 or h > 260 then
			return jitter(MONOLITH, x, z, 0.04), Enum.Material.Sandstone
		end
		if WorldGen.fbm(x / 2500, z / 2500, 2, 31) > 0.15 then
			return jitter(SPINIFEX, x, z, 0.06), Enum.Material.Grass
		end
		return jitter(pick(RED_EARTH, x / 1100, z / 1100, 11), x, z, 0.05), Enum.Material.Ground
	elseif theme == "jungle" then
		if h < 6 then
			return jitter(MUD, x, z, 0.05), Enum.Material.Mud
		end
		if slope > 0.75 then
			return jitter(ROCK_DARK, x, z, 0.06), Enum.Material.Rock
		end
		return jitter(pick(RAINFOREST, x / 700, z / 700, 45), x, z, 0.08), Enum.Material.Grass
	elseif theme == "volcanic" then
		if h < 6 then
			return jitter(BLACK_SAND, x, z, 0.04), Enum.Material.Sand
		end
		if h > 1800 or slope > 0.5 then
			return jitter(if h > 2300 then ASH else LAVA_ROCK, x, z, 0.06), Enum.Material.Basalt
		end
		if WorldGen.fbm(x / 3500, z / 3500, 2, 33) > 0.05 then
			return jitter(pick(LAVA_FIELD, x / 900, z / 900, 45), x, z, 0.05), Enum.Material.Basalt
		end
		return jitter(pick(MOSS, x / 1000, z / 1000, 11), x, z, 0.06), Enum.Material.Grass
	elseif theme == "prairie" then
		if h < 6 then
			return jitter(SAND, x, z, 0.05), Enum.Material.Sand
		end
		-- square fields of wheat, stubble and the odd green pasture
		return jitter(pick(WHEAT, x / 1500, z / 1500, 17), x, z, 0.03), Enum.Material.Grass
	end
	return pickColor(h, slope, x, z)
end

local function terrainProps(color: Color3, mat: Enum.Material, shadow: boolean?): { [string]: any }
	return { Name = "Tri", Color = color, Material = mat, CastShadow = shadow ~= false }
end

-- Skip land below this: the opaque sea surface hides it.
local HIDDEN_BELOW = -6

-- Shallow water: a turquoise sheet just above the sea surface over the island's reef
-- and beaches (non-colliding; water contact comes from WorldGen.meshHeight).
local SHALLOWS = Color3.fromRGB(64, 186, 196)
local function shallows(cx: number, cz: number, cell: number, deep: boolean, folder: Instance)
	Geometry.part({
		Name = "Shallows",
		Size = Vector3.new(cell + 0.05, 0.2, cell + 0.05),
		CFrame = CFrame.new(cx, WorldGen.SEA_LEVEL + 0.15, cz),
		Color = if deep then Color3.fromRGB(44, 140, 170) else SHALLOWS,
		Material = Enum.Material.SmoothPlastic,
		Reflectance = 0.25,
		Transparency = 0.1,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Parent = folder,
	})
end

-- One fine grid: the home core (INNER) or a world region's rectangle.
local function buildFineGrid(folder: Instance, b: any, g: any, nx: number, nz: number, theme: string?): number
	local cell = WorldGen.CELL
	local count = 0
	local lagoons = theme == "tropical"
	for i = 0, nx - 1 do
		for j = 0, nz - 1 do
			local x0, z0 = b.minX + i * cell, b.minZ + j * cell
			local h00, h10, h01, h11 = g[i][j], g[i + 1][j], g[i][j + 1], g[i + 1][j + 1]
			local hmax = math.max(h00, h10, h01, h11)
			local hmin = math.min(h00, h10, h01, h11)
			local cx, cz = x0 + cell / 2, z0 + cell / 2
			local th = theme or "temperate"
			if lagoons and hmax > -75 and hmin < 1 then
				shallows(cx, cz, cell, hmax < -40, folder)
				count += 1
			end
			if hmax < HIDDEN_BELOW then
				-- Under water: an invisible floor so a ditched aircraft still finds the bottom.
				Geometry.part({
					Name = "Seabed",
					Size = Vector3.new(cell + 0.05, 20, cell + 0.05),
					CFrame = CFrame.new(cx, math.min(hmax, -60) - 10, cz),
					Transparency = 1,
					CastShadow = false,
					Parent = folder,
				})
				count += 1
			elseif hmax - hmin < 0.01 then
				local color, mat = pickThemed(th, h00, 0, cx, cz)
				Geometry.part({
					Name = "Flat",
					Size = Vector3.new(cell + 0.05, THICKNESS, cell + 0.05),
					CFrame = CFrame.new(cx, h00 - THICKNESS / 2, cz),
					Color = color,
					Material = mat,
					Parent = folder,
				})
				count += 1
			else
				local p00 = Vector3.new(x0, h00, z0)
				local p10 = Vector3.new(x0 + cell, h10, z0)
				local p01 = Vector3.new(x0, h01, z0 + cell)
				local p11 = Vector3.new(x0 + cell, h11, z0 + cell)
				-- Two triangles split along 00-11 (matches WorldGen.meshHeight).
				local tris = { { p00, p10, p11 }, { p00, p11, p01 } }
				for _, t in tris do
					local n = (t[2] - t[1]):Cross(t[3] - t[1]).Unit
					local slope = 1 - math.abs(n.Y)
					local avgH = (t[1].Y + t[2].Y + t[3].Y) / 3
					local color, mat = pickThemed(th, avgH, slope, cx + i, cz + j)
					count += Geometry.triangle(t[1], t[2], t[3], THICKNESS, terrainProps(color, mat), folder)
				end
			end
			if count % 400 < 4 then
				task.wait()
			end
		end
	end
	return count
end

local function buildFine(folder: Instance): number
	local g, nx, nz = WorldGen.grid()
	return buildFineGrid(folder, WorldGen.INNER, g, nx, nz, nil)
end

-- One world region's landmass (fine grid, themed palette), in its own folder under
-- the terrain so the server can build each region when someone first heads there.
function TerrainBuilder.buildRegion(parent: Instance, r: any): number
	local terrain = parent:FindFirstChild("Terrain") or Instance.new("Folder")
	terrain.Name = "Terrain"
	terrain.Parent = parent
	local folder = Instance.new("Folder")
	folder.Name = "Region_" .. r.id
	folder.Parent = terrain
	local g, nx, nz = WorldGen.regionGrid(r)
	return buildFineGrid(folder, r.rect, g, nx, nz, r.theme)
end

-- Every world region's landmass (the dev world build; the game builds them on demand).
local function buildRegions(parent: Instance): number
	local count = 0
	for _, r in Regions.list do
		if r.rect then
			count += TerrainBuilder.buildRegion(parent, r)
		end
	end
	return count
end
TerrainBuilder.buildRegions = buildRegions

local function buildCoarse(folder: Instance): number
	local b, cell = WorldGen.BOUNDS, WorldGen.COARSE
	local cg = WorldGen.coarseGrid()
	local g, c = cg.g, cg.c
	local count = 0
	for i = 0, cg.nx - 1 do
		for j = 0, cg.nz - 1 do
			if WorldGen.coarseCellIsInner(i, j) then
				continue
			end
			local x0, z0 = b.minX + i * cell, b.minZ + j * cell
			local h00, h10, h01, h11, hc = g[i][j], g[i + 1][j], g[i][j + 1], g[i + 1][j + 1], c[i][j]
			if math.max(h00, h10, h01, h11, hc) < HIDDEN_BELOW then
				continue -- open water: the sea surface covers it
			end
			local p00 = Vector3.new(x0, h00, z0)
			local p10 = Vector3.new(x0 + cell, h10, z0)
			local p01 = Vector3.new(x0, h01, z0 + cell)
			local p11 = Vector3.new(x0 + cell, h11, z0 + cell)
			local pc = Vector3.new(x0 + cell / 2, hc, z0 + cell / 2)
			-- Four triangles fanned from the centre (matches WorldGen.meshHeight).
			local tris = { { p00, p10, pc }, { p10, p11, pc }, { p11, p01, pc }, { p01, p00, pc } }
			for k, t in tris do
				local avgH = (t[1].Y + t[2].Y + t[3].Y) / 3
				if math.max(t[1].Y, t[2].Y, t[3].Y) < HIDDEN_BELOW then
					continue
				end
				local n = (t[2] - t[1]):Cross(t[3] - t[1]).Unit
				local slope = 1 - math.abs(n.Y)
				local color, mat = pickColor(avgH, slope, pc.X + i * 4 + k, pc.Z + j)
				-- Outer ring: no shadows, which saves render time on far-away hills.
				count += Geometry.triangle(t[1], t[2], t[3], THICKNESS, terrainProps(color, mat, false), folder)
			end
			if count % 400 < 8 then
				task.wait()
			end
		end
	end
	return count
end

-- Sea surface: 2048-stud parts whose block meshes are scaled up, laid as a grid so the
-- ocean reaches the horizon in every direction for a few dozen parts. Non-colliding;
-- water contact comes from WorldGen.meshHeight in the flight model.
local SEA_TILE = 2048
local SEA_SCALE = 40 -- each tile shows as about 82 x 82 km
local SEA_TILES = 9 -- 9 x 9 tiles: about 735 km across, well past the outer ring of regions
local function buildSea(folder: Instance): number
	local span = SEA_TILE * SEA_SCALE
	local count = 0
	for i = 0, SEA_TILES - 1 do
		for j = 0, SEA_TILES - 1 do
			local cx = (i - (SEA_TILES - 1) / 2) * span
			local cz = (j - (SEA_TILES - 1) / 2) * span
			local p = Geometry.decal({
				Name = "Water",
				Size = Vector3.new(SEA_TILE, 1, SEA_TILE),
				CFrame = CFrame.new(cx, WorldGen.SEA_LEVEL - 0.5, cz),
				-- deep, slightly green-blue sea that mirrors the sky like real open water
				Color = Color3.fromRGB(30, 78, 108),
				Material = Enum.Material.SmoothPlastic,
				Reflectance = 0.32,
				Parent = folder,
			})
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Brick
			mesh.Scale = Vector3.new(SEA_SCALE, 1, SEA_SCALE)
			mesh.Parent = p
			count += 1
		end
	end
	return count
end

-- Two stages so players can fly sooner: the detailed land around the airports and
-- cities first, then the far ring and the open sea (built while people already fly).
-- World regions come later still, each one when a player first heads its way.
function TerrainBuilder.buildNear(parent: Instance): number
	local folder = parent:FindFirstChild("Terrain") or Instance.new("Folder")
	folder.Name = "Terrain"
	folder.Parent = parent
	return buildFine(folder)
end

function TerrainBuilder.buildFar(parent: Instance): number
	local folder = parent:FindFirstChild("Terrain") or Instance.new("Folder")
	folder.Name = "Terrain"
	folder.Parent = parent
	-- (world regions are built on demand by RegionService)
	local count = buildCoarse(folder)
	local sea = Instance.new("Folder")
	sea.Name = "Sea"
	sea.Parent = parent
	count += buildSea(sea)
	return count
end

-- The whole world at once, regions included (dev tools and tests).
function TerrainBuilder.build(parent: Instance): number
	return TerrainBuilder.buildNear(parent) + TerrainBuilder.buildFar(parent) + buildRegions(parent)
end

return TerrainBuilder
