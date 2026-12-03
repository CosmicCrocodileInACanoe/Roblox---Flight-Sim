--!strict
-- Vegetation and landmarks for the world regions (Regions.luau): palm trees and a
-- lighthouse on the Coral Islands, pines in the Alps, date palms and scrub in the desert,
-- broadleaf trees on Lumina Bay's hills, and icebergs drifting in the Arctic fjord; in the
-- outer ring acacias, olives and cypresses, taiga pines, jungle giants, prairie windbreaks
-- and grain silos, and a steaming lava crater on Emberfell.
-- Trees are up-close detail filed into the same DetailTiles the cities use; landmarks
-- (lighthouse, icebergs) stay in Workspace so they read from the air.
-- Everything is seeded, so every server builds the same scenery.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local WorldGen = require(Shared.WorldGen)
local Regions = require(Shared.Regions)
local Geometry = require(script.Parent.Geometry)
local CityBuilder = require(script.Parent.CityBuilder)

local RegionScenery = {}

local MAX_TREES = 700 -- per region
local SPACING = 900

local function slopeAt(x: number, z: number): number
	local d = 120
	local gx = (WorldGen.meshHeight(x + d, z) - WorldGen.meshHeight(x - d, z)) / (2 * d)
	local gz = (WorldGen.meshHeight(x, z + d) - WorldGen.meshHeight(x, z - d)) / (2 * d)
	return math.sqrt(gx * gx + gz * gz)
end

local function nearCity(x: number, z: number, factor: number): boolean
	for _, c in WorldGen.cities do
		if (x - c.x) ^ 2 + (z - c.z) ^ 2 < (c.radius * factor) ^ 2 then
			return true
		end
	end
	return false
end

-- Tree shapes ----------------------------------------------------------------------------

local function palm(x: number, y: number, z: number, s: number, parent: Instance): number
	local lean = (WorldGen.rand(x, z, 71) - 0.5) * 0.5
	local h = 34 * s
	local top = Vector3.new(x + lean * h * 0.5, y + h, z)
	Geometry.segment(Vector3.new(x, y, z), top, 2.2 * s, 2.2 * s, {
		Name = "PalmTrunk", Color = Color3.fromRGB(122, 98, 72), Material = Enum.Material.Wood,
	}, parent)
	local fronds = 6
	for k = 1, fronds do
		local a = (k / fronds) * math.pi * 2 + WorldGen.rand(x, z, 72)
		local cf = CFrame.new(top) * CFrame.Angles(0, a, 0) * CFrame.Angles(math.rad(-22), 0, 0) * CFrame.new(0, 0, -8 * s)
		Geometry.part({
			Name = "Frond", Size = Vector3.new(4.5 * s, 0.6, 17 * s), CFrame = cf,
			Color = Color3.fromRGB(60 + math.floor(30 * WorldGen.rand(x, z, 73 + k)), 128, 52),
			Material = Enum.Material.Grass, CanCollide = false, CastShadow = true, Parent = parent,
		})
	end
	return fronds + 1
end

local function pine(x: number, y: number, z: number, s: number, parent: Instance): number
	Geometry.part({
		Name = "Trunk", Shape = Enum.PartType.Cylinder, Size = Vector3.new(10 * s, 2.4 * s, 2.4 * s),
		CFrame = CFrame.new(x, y + 5 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(84, 62, 46), Material = Enum.Material.Wood, Parent = parent,
	})
	local green = Color3.fromRGB(34 + math.floor(14 * WorldGen.rand(x, z, 81)), 62 + math.floor(16 * WorldGen.rand(x, z, 82)), 40)
	for k = 0, 2 do
		local w = (20 - k * 6) * s
		local hh = 11 * s
		Geometry.part({
			Name = "Needles", Size = Vector3.new(w, hh, w),
			CFrame = CFrame.new(x, y + (8 + k * 8) * s + hh / 2, z) * CFrame.Angles(0, math.rad(45 * k + 20), 0),
			Color = green, Material = Enum.Material.Grass, Parent = parent,
		})
	end
	return 4
end

local function broadleaf(x: number, y: number, z: number, s: number, parent: Instance): number
	local trunkH = 14 * s
	Geometry.part({
		Name = "Trunk", Shape = Enum.PartType.Cylinder, Size = Vector3.new(trunkH, 2.6 * s, 2.6 * s),
		CFrame = CFrame.new(x, y + trunkH / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(88, 66, 48), Material = Enum.Material.Wood, Parent = parent,
	})
	Geometry.part({
		Name = "Canopy", Shape = Enum.PartType.Ball, Size = Vector3.one * (24 * s),
		CFrame = CFrame.new(x, y + trunkH + 8 * s, z),
		Color = Color3.fromRGB(44 + math.floor(20 * WorldGen.rand(x, z, 91)), 92 + math.floor(18 * WorldGen.rand(x, z, 92)), 46),
		Material = Enum.Material.Grass, Parent = parent,
	})
	return 2
end

local function scrub(x: number, y: number, z: number, s: number, parent: Instance): number
	Geometry.part({
		Name = "Scrub", Shape = Enum.PartType.Ball, Size = Vector3.new(14, 7, 14) * s,
		CFrame = CFrame.new(x, y + 2 * s, z),
		Color = Color3.fromRGB(112, 108, 70), Material = Enum.Material.Grass, CanCollide = false, Parent = parent,
	})
	return 1
end

-- Flat-topped acacia: a thin trunk and a wide, flat canopy.
local function acacia(x: number, y: number, z: number, s: number, parent: Instance): number
	local trunkH = 15 * s
	Geometry.part({
		Name = "Trunk", Shape = Enum.PartType.Cylinder, Size = Vector3.new(trunkH, 1.8 * s, 1.8 * s),
		CFrame = CFrame.new(x, y + trunkH / 2, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(92, 72, 52), Material = Enum.Material.Wood, Parent = parent,
	})
	Geometry.part({
		Name = "Canopy", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4 * s, 30 * s, 30 * s),
		CFrame = CFrame.new(x, y + trunkH + 1.5 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(96 + math.floor(20 * WorldGen.rand(x, z, 93)), 112, 52),
		Material = Enum.Material.Grass, Parent = parent,
	})
	return 2
end

-- Tall, narrow Mediterranean cypress.
local function cypress(x: number, y: number, z: number, s: number, parent: Instance): number
	Geometry.part({
		Name = "Cypress", Shape = Enum.PartType.Ball, Size = Vector3.new(7, 30, 7) * s,
		CFrame = CFrame.new(x, y + 14 * s, z),
		Color = Color3.fromRGB(38, 64, 40), Material = Enum.Material.Grass, Parent = parent,
	})
	return 1
end

-- Low, silvery olive tree.
local function olive(x: number, y: number, z: number, s: number, parent: Instance): number
	Geometry.part({
		Name = "Trunk", Shape = Enum.PartType.Cylinder, Size = Vector3.new(6 * s, 2 * s, 2 * s),
		CFrame = CFrame.new(x, y + 3 * s, z) * CFrame.Angles(0, 0, math.rad(90)),
		Color = Color3.fromRGB(96, 84, 70), Material = Enum.Material.Wood, Parent = parent,
	})
	Geometry.part({
		Name = "Canopy", Shape = Enum.PartType.Ball, Size = Vector3.new(16, 10, 16) * s,
		CFrame = CFrame.new(x, y + 9 * s, z),
		Color = Color3.fromRGB(122, 136, 100), Material = Enum.Material.Grass, Parent = parent,
	})
	return 2
end

-- Rainforest giant: a tall trunk and a broad dark crown (a bigger broadleaf).
local function emergent(x: number, y: number, z: number, s: number, parent: Instance): number
	return broadleaf(x, y, z, s * 1.6, parent)
end

-- Which tree (if any) grows here for this theme. Returns the builder or nil.
local function treeFor(theme: string, h: number, slope: number, x: number, z: number): any
	if theme == "tropical" then
		if h > 6 and h < 420 and slope < 0.35 then
			return palm
		end
	elseif theme == "alpine" then
		if h > 2010 and h < 3300 and slope < 0.7 then
			return pine
		end
	elseif theme == "metro" then
		if h > 30 and h < 900 and slope < 0.6 then
			return broadleaf
		end
	elseif theme == "desert" then
		if h > 8 and h < 200 and slope < 0.15 then
			-- date palms close to the city and the coast, dry scrub elsewhere
			if nearCity(x, z, 3.2) or h < 30 then
				return palm
			end
			return if WorldGen.rand(x, z, 95) > 0.55 then scrub else nil
		end
	elseif theme == "temperate" then
		if h > 10 and h < 700 and slope < 0.4 and WorldGen.rand(x, z, 96) > 0.5 then
			return broadleaf
		end
	elseif theme == "canyon" then
		if h > 6 and h < 160 and slope < 0.3 then
			return broadleaf -- cottonwoods along the canyon floor
		elseif h >= 160 and slope < 0.25 then
			return if WorldGen.rand(x, z, 95) > 0.5 then scrub else nil -- juniper on the mesa
		end
	elseif theme == "mediterranean" then
		if h > 8 and h < 800 and slope < 0.45 then
			return if WorldGen.rand(x, z, 97) > 0.7 then cypress else olive
		end
	elseif theme == "taiga" then
		if h > 4 and slope < 0.55 then
			return pine
		end
	elseif theme == "karst" then
		if h > 120 and slope < 0.9 then
			return broadleaf -- trees cling to the towers; the paddies stay open
		end
	elseif theme == "savanna" then
		if h > 8 and h < 700 and slope < 0.3 then
			return if WorldGen.rand(x, z, 98) > 0.25 then acacia else scrub
		end
	elseif theme == "outback" then
		if h > 8 and h < 200 and slope < 0.2 then
			return if WorldGen.rand(x, z, 99) > 0.8 then broadleaf else scrub
		end
	elseif theme == "jungle" then
		if h > 6 and slope < 0.75 then
			return if WorldGen.rand(x, z, 94) > 0.6 then emergent elseif h < 60 then palm else broadleaf
		end
	elseif theme == "prairie" then
		-- windbreak rows along the field edges, nothing in the wheat itself
		if (math.abs(x % 1500) < 260 or math.abs(z % 1500) < 260) and WorldGen.rand(x, z, 90) > 0.4 then
			return broadleaf
		end
	end
	return nil
end

local function buildTrees(r: any): number
	local b = r.rect
	local count, trees = 0, 0
	local x = b.minX + SPACING / 2
	while x < b.maxX and trees < MAX_TREES do
		local z = b.minZ + SPACING / 2
		while z < b.maxZ and trees < MAX_TREES do
			-- clumps follow a noise mask so the cover is patchy, as in real woods
			local cover = WorldGen.fbm(x / 4000, z / 4000, 2, (r.seed or 0) + 77)
			if cover > -0.05 then
				for t = 1, 2 do
					local tx = x + (WorldGen.rand(x, z, 40 + t) - 0.5) * SPACING
					local tz = z + (WorldGen.rand(x, z, 50 + t) - 0.5) * SPACING
					if CityBuilder.inAirport(tx, tz, 0) or nearCity(tx, tz, 1.4) then
						continue
					end
					local h = WorldGen.meshHeight(tx, tz)
					local fn = treeFor(r.theme, h, slopeAt(tx, tz), tx, tz)
					if fn then
						local s = 0.8 + WorldGen.rand(tx, tz, 60) * 0.7
						count += fn(tx, h - 0.5, tz, s, CityBuilder.tileAt(tx, tz, h))
						trees += 1
					end
				end
			end
			z += SPACING
		end
		x += SPACING
		task.wait()
	end
	return count
end

-- Landmarks ------------------------------------------------------------------------------

-- Red-and-white lighthouse on the Coral Islands' resort point.
local function lighthouse(x: number, z: number, parent: Instance): number
	local y = WorldGen.meshHeight(x, z)
	local n = 0
	for k = 0, 5 do
		Geometry.part({
			Name = "Lighthouse", Shape = Enum.PartType.Cylinder, Size = Vector3.new(14, 22 - k * 1.2, 22 - k * 1.2),
			CFrame = CFrame.new(x, y + 7 + k * 14, z) * CFrame.Angles(0, 0, math.rad(90)),
			Color = if k % 2 == 0 then Color3.fromRGB(236, 236, 232) else Color3.fromRGB(196, 40, 36),
			Material = Enum.Material.Concrete, Parent = parent,
		})
		n += 1
	end
	Geometry.part({
		Name = "Lamp", Shape = Enum.PartType.Ball, Size = Vector3.one * 12,
		CFrame = CFrame.new(x, y + 92, z), Color = Color3.fromRGB(255, 236, 170), Material = Enum.Material.Neon, Parent = parent,
	})
	return n + 1
end

-- Icebergs in the open water of the Arctic fjord and around the coast.
local function icebergs(r: any, parent: Instance): number
	local b = r.rect
	local n, tries = 0, 0
	while n < 14 and tries < 400 do
		tries += 1
		local x = b.minX + 3000 + WorldGen.rand(tries, 7, 611) * (b.maxX - b.minX - 6000)
		local z = b.minZ + 3000 + WorldGen.rand(tries, 9, 613) * (b.maxZ - b.minZ - 6000)
		if WorldGen.meshHeight(x, z) < -40 and not CityBuilder.inAirport(x, z, 400) then
			local s = 0.6 + WorldGen.rand(x, z, 615) * 1.2
			local rot = CFrame.Angles(0, WorldGen.rand(x, z, 617) * math.pi * 2, 0)
			Geometry.part({
				Name = "Iceberg", Size = Vector3.new(160, 46, 110) * s,
				CFrame = CFrame.new(x, 12 * s, z) * rot,
				Color = Color3.fromRGB(226, 238, 248), Material = Enum.Material.Glacier, Parent = parent,
			})
			Geometry.part({
				Name = "Iceberg", Size = Vector3.new(80, 40, 70) * s,
				CFrame = CFrame.new(x, 40 * s, z) * rot * CFrame.new(20 * s, 0, -8 * s) * CFrame.Angles(0, 0.5, 0.15),
				Color = Color3.fromRGB(210, 230, 246), Material = Enum.Material.Glacier, Parent = parent,
			})
			n += 1
		end
	end
	return n * 2
end

-- Glowing lava in the volcano's crater and a plume of steam above it.
local function volcanoPlume(r: any, parent: Instance): number
	local n = 0
	for _, b in r.land do
		if b.crater then
			local y = WorldGen.meshHeight(b.x, b.z)
			Geometry.part({
				Name = "Lava", Shape = Enum.PartType.Cylinder, Size = Vector3.new(6, 700, 700),
				CFrame = CFrame.new(b.x, y + 2, b.z) * CFrame.Angles(0, 0, math.rad(90)),
				Color = Color3.fromRGB(255, 110, 30), Material = Enum.Material.Neon,
				CanCollide = false, CastShadow = false, Parent = parent,
			})
			n += 1
			for k = 1, 6 do
				-- billows that grow and drift downwind as they rise
				local s = 420 + k * 220
				Geometry.part({
					Name = "Steam", Shape = Enum.PartType.Ball, Size = Vector3.new(s, s * 0.6, s * 0.9),
					CFrame = CFrame.new(b.x + k * k * 45, y + 200 + k * 330, b.z - k * 60),
					Color = Color3.fromRGB(226, 224, 222), Material = Enum.Material.SmoothPlastic,
					Transparency = 0.35 + k * 0.08, CanCollide = false, CanQuery = false, CanTouch = false,
					CastShadow = false, Parent = parent,
				})
				n += 1
			end
		end
	end
	return n
end

-- A row of grain silos beside the prairie town.
local function silos(r: any, parent: Instance): number
	local n = 0
	for _, c in WorldGen.cities do
		if c.region == r.id then
			local x0, z0 = c.x + c.radius * 1.5, c.z + c.radius * 0.4
			local y = WorldGen.meshHeight(x0, z0)
			for k = 0, 4 do
				local x = x0 + k * 34
				Geometry.part({
					Name = "Silo", Shape = Enum.PartType.Cylinder, Size = Vector3.new(110, 30, 30),
					CFrame = CFrame.new(x, y + 55, z0) * CFrame.Angles(0, 0, math.rad(90)),
					Color = Color3.fromRGB(200, 204, 206), Material = Enum.Material.DiamondPlate, Parent = parent,
				})
				Geometry.part({
					Name = "SiloCap", Shape = Enum.PartType.Ball, Size = Vector3.one * 30,
					CFrame = CFrame.new(x, y + 110, z0),
					Color = Color3.fromRGB(184, 188, 190), Material = Enum.Material.Metal, Parent = parent,
				})
				n += 2
			end
			Geometry.part({
				Name = "Elevator", Size = Vector3.new(40, 170, 40),
				CFrame = CFrame.new(x0 - 50, y + 85, z0),
				Color = Color3.fromRGB(176, 60, 46), Material = Enum.Material.Concrete, Parent = parent,
			})
			n += 1
		end
	end
	return n
end

-- One region's trees and landmarks. Returns the number of parts built.
function RegionScenery.buildRegion(r: any, parent: Instance): number
	local model = Instance.new("Model")
	model.Name = "Region_" .. r.id
	model.Parent = parent
	local total = buildTrees(r)
	if r.theme == "tropical" then
		-- on the tip of the resort point (stepping inland until it is on dry ground)
		local land = (r.land :: any)[3] or (r.land :: any)[1]
		local ax, az = math.sin(math.rad(land.heading)), -math.cos(math.rad(land.heading))
		local t = 0.85
		while t > 0 and WorldGen.meshHeight(land.x + ax * land.ra * t, land.z + az * land.ra * t) < 4 do
			t -= 0.05
		end
		total += lighthouse(land.x + ax * land.ra * t, land.z + az * land.ra * t, model)
	elseif r.theme == "arctic" then
		total += icebergs(r, model)
	elseif r.theme == "volcanic" then
		total += volcanoPlume(r, model)
	elseif r.theme == "prairie" then
		total += silos(r, model)
	end
	return total
end

-- Every region's trees and landmarks (the dev world build). Returns the part count.
function RegionScenery.build(parent: Instance): number
	local folder = Instance.new("Folder")
	folder.Name = "Regions"
	folder.Parent = parent
	local total = 0
	for _, r in Regions.list do
		if r.rect then
			total += RegionScenery.buildRegion(r, folder)
		end
	end
	return total
end

return RegionScenery
