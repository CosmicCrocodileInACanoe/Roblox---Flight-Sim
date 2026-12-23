--!strict
-- Deterministic world height field and land-use rules (pure; studs).
-- Used by the server world builder and by tests that check, for example, that every
-- runway sits on flat ground above the sea.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Airports = req("Airports")
local Regions = req("Regions")

local WorldGen = {}

WorldGen.SEED = 1337
-- The whole land area (about 73 x 47 km). Past it the ocean carries on to the horizon.
WorldGen.BOUNDS = { minX = -130500, maxX = 130500, minZ = -99000, maxZ = 69000 }
-- The original core around both airports keeps the fine grid; the ring outside it uses
-- cells twice the size. Both grids line up on the core's edge.
WorldGen.INNER = { minX = -64500, maxX = 64500, minZ = -33000, maxZ = 33000 }
WorldGen.CELL = 1500 -- fine terrain grid spacing (studs)
WorldGen.COARSE = 3000 -- outer ring grid spacing (studs); must be 2 x CELL
WorldGen.SEA_LEVEL = 0
WorldGen.OPEN_SEA_DEPTH = -200 -- reported by meshHeight past the land bounds

-- Visibility: thin enough to see mountains and city skylines 20+ km away.
WorldGen.atmosphere = { density = 0.1, offset = 0.25, haze = 0.8, glare = 0.2 }

-- Cities (studs). Radius is the downtown radius; suburbs extend ~2x.
WorldGen.cities = {
	{ id = "harbor", name = "Harbor City", x = -40500, z = -6500, radius = 3600, maxHeight = 1050, base = 8, style = "metro" },
	{ id = "ridgeview", name = "Ridgeview", x = 47000, z = 8500, radius = 2400, maxHeight = 360, base = 640, style = "town" },
	-- Towns in the outer ring, so there is something to fly to past the two airports.
	-- `flat` widens the levelled area so the coarse grid's bigger cells come out flat.
	{ id = "pinecrest", name = "Pinecrest", x = -14000, z = -42000, flat = 6500, radius = 1500, maxHeight = 180, base = 150, style = "town" },
	{ id = "lakeview", name = "Lakeview", x = 80000, z = 36000, flat = 6500, radius = 1700, maxHeight = 240, base = 720, style = "town" },
	{ id = "westhaven", name = "Westhaven", x = -96000, z = -16000, flat = 6500, radius = 1500, maxHeight = 160, base = 120, style = "town" },
	-- More places to fly over and land near. Ashford is a mid-size city on the southern
	-- plateau (taller than a town, no spire); the rest are towns spread over the farmland
	-- north of Harbor City and across the plateau. All are clear of the approach paths.
	{ id = "ashford", name = "Ashford", x = 20000, z = 38000, flat = 7000, radius = 2600, maxHeight = 620, base = 656, style = "city" },
	{ id = "fairfield", name = "Fairfield", x = -28000, z = -26000, radius = 1500, maxHeight = 200, base = 174, style = "town" },
	{ id = "riverton", name = "Riverton", x = -5000, z = -22000, radius = 1500, maxHeight = 220, base = 217, style = "town" },
	{ id = "millbrook", name = "Millbrook", x = -62000, z = -30000, flat = 6500, radius = 1400, maxHeight = 170, base = 174, style = "town" },
	{ id = "oakdale", name = "Oakdale", x = 14000, z = 22000, radius = 1600, maxHeight = 260, base = 677, style = "town" },
	{ id = "sunvale", name = "Sunvale", x = 34000, z = 47000, flat = 6500, radius = 1400, maxHeight = 180, base = 731, style = "town" },
	{ id = "stonebridge", name = "Stonebridge", x = 72000, z = 12000, flat = 6500, radius = 1500, maxHeight = 200, base = 758, style = "town" },
	{ id = "cedarfalls", name = "Cedar Falls", x = 58000, z = 53000, flat = 6500, radius = 1400, maxHeight = 170, base = 695, style = "town" },
	-- World regions (Regions.luau): one city or town per landmass.
	{ id = "sunreach", name = "Sunreach", x = 162500, z = -1000, flat = 4400, radius = 3000, maxHeight = 1750, base = 40, style = "metro", region = "desert" },
	{ id = "edelweiss", name = "Edelweiss", x = 11000, z = -129500, flat = 2600, radius = 1100, maxHeight = 110, base = 1996, style = "town", region = "alpine" },
	{ id = "coralcay", name = "Coral Cay", x = -77000, z = 36500, flat = 2600, radius = 1200, maxHeight = 140, base = 8, style = "town", region = "tropical" },
	{ id = "luminabay", name = "Lumina Bay", x = 50500, z = 103500, flat = 4200, radius = 3800, maxHeight = 2000, base = 8, style = "metro", region = "metro" },
	{ id = "frostholm", name = "Frostholm", x = -94100, z = -130800, flat = 2200, radius = 1000, maxHeight = 80, base = 36, style = "town", region = "arctic" },
	-- The outer ring of regions.
	{ id = "redstone", name = "Redstone", x = 104400, z = -127100, flat = 2400, radius = 1000, maxHeight = 120, base = 696, style = "town", region = "canyon" },
	{ id = "portmeridian", name = "Port Meridian", x = 128000, z = 116000, flat = 4000, radius = 3000, maxHeight = 1600, base = 8, style = "metro", region = "port" },
	{ id = "calarocca", name = "Calarocca", x = -62000, z = 116500, flat = 3000, radius = 1100, maxHeight = 120, base = 10, style = "town", region = "mediterranean" },
	{ id = "kilbrook", name = "Kilbrook", x = -179800, z = -1500, flat = 2400, radius = 1000, maxHeight = 110, base = 116, style = "town", region = "emerald" },
	{ id = "azurecay", name = "Azure Cay", x = -176000, z = 102500, flat = 2400, radius = 800, maxHeight = 60, base = 6, style = "town", region = "atoll" },
	{ id = "loonwater", name = "Loonwater", x = -191300, z = -92700, flat = 3000, radius = 900, maxHeight = 80, base = 96, style = "town", region = "taiga" },
	{ id = "polaris", name = "Polaris Station", x = -62250, z = -225900, flat = 2200, radius = 800, maxHeight = 40, base = 396, style = "town", region = "polar" },
	{ id = "summit", name = "Summit", x = 43000, z = -210900, flat = 2200, radius = 800, maxHeight = 60, base = 3296, style = "town", region = "summit" },
	{ id = "jadepeak", name = "Jadepeak", x = 143200, z = -210750, flat = 2600, radius = 1100, maxHeight = 260, base = 36, style = "town", region = "karst" },
	{ id = "whitepan", name = "Whitepan", x = 219100, z = -76000, flat = 2200, radius = 800, maxHeight = 60, base = 1096, style = "town", region = "saltflat" },
	{ id = "kalara", name = "Kalara", x = 222000, z = 41800, flat = 2600, radius = 1100, maxHeight = 220, base = 176, style = "town", region = "savanna" },
	{ id = "redheart", name = "Redheart", x = 206800, z = 165250, flat = 2000, radius = 800, maxHeight = 70, base = 116, style = "town", region = "outback" },
	{ id = "verdant", name = "Verdant", x = 34100, z = 204800, flat = 2800, radius = 900, maxHeight = 90, base = 11, style = "town", region = "jungle" },
	{ id = "emberfell", name = "Emberfell", x = -133950, z = 198400, flat = 2400, radius = 1000, maxHeight = 110, base = 76, style = "town", region = "volcanic" },
	{ id = "goldfield", name = "Goldfield", x = -165000, z = -200000, flat = 2400, radius = 1000, maxHeight = 120, base = 256, style = "town", region = "prairie" },
}

-- Value noise -----------------------------------------------------------------
local function hash(ix: number, iz: number, seed: number): number
	-- 2D lattice hash -> [0, 1). Classic sine hash; good enough for terrain.
	local v = math.sin(ix * 127.1 + iz * 311.7 + seed * 74.7) * 43758.5453
	return v - math.floor(v)
end

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

function WorldGen.valueNoise(x: number, z: number, seed: number): number
	local ix, iz = math.floor(x), math.floor(z)
	local fx, fz = smooth(x - ix), smooth(z - iz)
	local a = hash(ix, iz, seed)
	local b = hash(ix + 1, iz, seed)
	local c = hash(ix, iz + 1, seed)
	local d = hash(ix + 1, iz + 1, seed)
	local ab = a + (b - a) * fx
	local cd = c + (d - c) * fx
	return (ab + (cd - ab) * fz) * 2 - 1 -- [-1, 1]
end

function WorldGen.fbm(x: number, z: number, octaves: number, seed: number): number
	local sum, amp, freq, norm = 0, 1, 1, 0
	for i = 1, octaves do
		sum += WorldGen.valueNoise(x * freq, z * freq, seed + i * 31) * amp
		norm += amp
		amp *= 0.5
		freq *= 2.03
	end
	return sum / norm
end

local function smoothstep(e0: number, e1: number, x: number): number
	local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
	return t * t * (3 - 2 * t)
end

-- Coastline: sea is south of this z (larger z) in the western half of the map.
function WorldGen.coastZ(x: number): number
	return 6800 + 1600 * math.sin(x / 7800) + math.max(0, x + 16000) * 1.25
end

-- Flatten masks for airports and cities: returns (weight 0..1, targetHeight).
local function flattenMask(x: number, z: number): (number, number)
	local bestW, bestH = 0, 0
	for _, id in Airports.order do
		local l = Airports.layout(id)
		if math.abs(x - l.cx) > 40000 or math.abs(z - l.cz) > 40000 then
			continue
		end
		local along, cross = Airports.toRunway(l, x, z)
		local lat = cross * l.side
		-- airport rectangle: runway length + margins, from far side of runway to past the terminal
		local da = math.max(0, math.abs(along) - (l.halfLen + 3200))
		local dlo = math.max(0, -(l.halfWidth + 3000) - lat)
		local dhi = math.max(0, lat - (math.abs(l.terminalFar) + 3000))
		local dist = math.sqrt(da * da + (dlo + dhi) ^ 2)
		local w = 1 - smoothstep(0, 3500, dist)
		if w > bestW then
			bestW, bestH = w, l.y - 4 -- just under the airport ground slab
		end
	end
	for _, c in WorldGen.cities do
		if math.abs(x - c.x) > 25000 or math.abs(z - c.z) > 25000 then
			continue
		end
		local d = math.sqrt((x - c.x) ^ 2 + (z - c.z) ^ 2)
		local flat = c.flat or c.radius * 1.6
		local w = 1 - smoothstep(flat, flat + c.radius, d)
		if w > bestW then
			bestW, bestH = w, c.base
		end
	end
	return bestW, bestH
end
WorldGen.flattenMask = flattenMask

-- Distance (studs) from (x, z) to the nearest edge of the land bounds; negative outside.
function WorldGen.edgeDistance(x: number, z: number): number
	local b = WorldGen.BOUNDS
	return math.min(x - b.minX, b.maxX - x, z - b.minZ, b.maxZ - z)
end

-- Natural terrain height of the home coast before flattening.
local function homeHeight(x: number, z: number): number
	local s = WorldGen.SEED
	-- Gentle plateau rising from the coast toward Ridgeview.
	local plateau = smoothstep(-22000, 26000, x) * 600
	-- Rolling hills
	local hills = WorldGen.fbm(x / 9000, z / 9000, 4, s) * 260 + 120
	-- Mountains: the range north-east of Ridgeview, a tall northern range, eastern
	-- highlands and western fells. They give big silhouettes on the horizon.
	local ridge = 1 - math.abs(WorldGen.fbm(x / 7000, z / 7000, 4, s + 99))
	local northEast = smoothstep(-6000, -16000, z) * smoothstep(8000, 30000, x) * (1 - smoothstep(-40000, -52000, z))
	local north = smoothstep(-48000, -62000, z)
	local east = smoothstep(94000, 108000, x)
	local west = smoothstep(-100000, -112000, x) * (1 - smoothstep(4000, 12000, z))
	local mountains = math.clamp(northEast, 0, 1) * (ridge * ridge * 3800 + 400)
		+ math.clamp(north + east + west, 0, 1) * (ridge * ridge * 3400 + 450)
	local h = plateau + hills + mountains
	-- Coast: blend down below sea level south of the coastline.
	local coast = WorldGen.coastZ(x)
	local seaBlend = smoothstep(coast - 900, coast + 700, z)
	h = h * (1 - seaBlend) + (-60 - (z - coast) * 0.02) * seaBlend
	-- Map edge: the land runs down into the sea on every side, with a wobbly shoreline,
	-- so the world ends at a coast instead of a cliff into nothing.
	local edge = WorldGen.edgeDistance(x, z) + WorldGen.fbm(x / 11000, z / 11000, 3, s + 7) * 4500
	local edgeBlend = smoothstep(15000, 4000, edge)
	h = h * (1 - edgeBlend) - 180 * edgeBlend
	return h
end
WorldGen.homeHeight = homeHeight

-- World regions -----------------------------------------------------------------------
-- Each region is a landmass made of a few ellipses ("blobs"). `d` is the normalised
-- distance to the nearest blob (1 = its shoreline, wobbled by noise). The land rises from
-- the sea floor over the coast, then the theme adds its relief: dunes and mesas in the
-- desert, ridged peaks in the Alps and the Arctic, low hills and a volcano on the island.

local function blobDistance(b: any, x: number, z: number): number
	local r = math.rad(b.heading)
	local ax, az = math.sin(r), -math.cos(r)
	local px, pz = x - b.x, z - b.z
	local a = (px * ax + pz * az) / b.ra
	local c = (px * -az + pz * ax) / b.rc
	return math.sqrt(a * a + c * c)
end

local SEA_FLOOR = -120

function WorldGen.regionHeight(reg: any, x: number, z: number): number
	local s = reg.seed or 0
	local d, peak = math.huge, 0
	for _, b in reg.land do
		local bd = blobDistance(b, x, z)
		d = math.min(d, bd)
		if b.peak then
			local p
			if b.dome then
				-- a monolith: sheer sides and a rounded top
				p = b.peak * smoothstep(1.0, 0.72, bd) * (1 - 0.18 * bd * bd)
			else
				-- a cone with a soft top, rougher on its flanks
				local t = smoothstep(1.0, 0.08, bd)
				p = b.peak * t ^ 1.5 * (0.8 + 0.2 * WorldGen.fbm(x / 1800, z / 1800, 2, s + 9))
				if b.crater then
					-- a bowl sunk into the summit
					p -= b.peak * 0.22 * smoothstep(0.2, 0.05, bd)
				end
			end
			peak = math.max(peak, p)
		end
	end
	d += WorldGen.fbm(x / 6500, z / 6500, 3, s) * 0.12
	-- 0 at sea .. 1 just inland of the beach (a sea cliff rises over a much shorter run)
	local coast = if reg.cliffs then smoothstep(1.0, 0.96, d) else smoothstep(1.0, 0.86, d)
	local inland = smoothstep(0.92, 0.35, d) -- 0 on the coast .. 1 in the interior
	local relief = reg.relief or 0
	local mountains = reg.mountains or 0
	local theme = reg.theme
	local land = 4 + (reg.base or 0) * inland
	if theme == "desert" then
		-- long ridged dunes, cross-cut by a second, smaller set
		local warp = WorldGen.fbm(x / 9000, z / 9000, 2, s + 3) * 1.4
		local dune = 1 - math.abs(WorldGen.fbm(x / 3800 + warp, z / 9000, 3, s + 5))
		local small = 1 - math.abs(WorldGen.fbm(x / 1600, z / 2600, 2, s + 6))
		land += (dune * dune * relief + small * relief * 0.18) * inland
		-- sandstone mesas: flat-topped plateaus with steep sides
		local m = WorldGen.fbm(x / 7000, z / 7000, 3, s + 7)
		land += smoothstep(0.1, 0.18, m) * mountains * inland * (0.85 + 0.15 * WorldGen.fbm(x / 900, z / 900, 2, s + 8))
	elseif theme == "alpine" or theme == "arctic" then
		local ridge = 1 - math.abs(WorldGen.fbm(x / 5200, z / 5200, 4, s + 11))
		local high = smoothstep(0.98, 0.5, d)
		if reg.icecap then
			-- an ice cap: flat ice, with only the highest ridges poking through
			local n = WorldGen.fbm(x / 4500, z / 4500, 3, s + 17)
			land += smoothstep(0.3, 0.46, n) * (0.7 + 0.3 * ridge) * mountains * high
		else
			land += (ridge * ridge * 0.85 + 0.15) * mountains * high
		end
		land += WorldGen.fbm(x / 2500, z / 2500, 3, s + 12) * relief * inland
	elseif theme == "canyon" then
		-- a high plateau ending in cliffs at the sea, with buttes standing on it and cut by
		-- branching canyons
		local top = smoothstep(0.96, 0.8, d)
		land = 4 + (reg.base or 0) * top
		local m = WorldGen.fbm(x / 6000, z / 6000, 3, s + 7)
		land += smoothstep(0.16, 0.24, m) * mountains * top
		land += WorldGen.fbm(x / 2500, z / 2500, 2, s + 12) * relief * top
		local warp = WorldGen.fbm(x / 9000, z / 9000, 2, s + 3) * 1.2
		local c = math.abs(WorldGen.fbm(x / 5500 + warp, z / 5500, 3, s + 5))
		local cut = smoothstep(0.17, 0.06, c) * smoothstep(0.98, 0.8, d)
		land = land + (40 - land) * cut
	elseif theme == "saltflat" then
		-- a dead-flat pan high up, ringed by bare mountains with a rough coast below them
		local pan = smoothstep(0.95, 0.7, d)
		land = 4 + (reg.base or 0) * pan + WorldGen.fbm(x / 900, z / 900, 2, s + 4) * relief * pan
		local ridge = 1 - math.abs(WorldGen.fbm(x / 4200, z / 4200, 4, s + 11))
		local rim = smoothstep(0.55, 0.75, d) * smoothstep(1.0, 0.85, d)
		land += (ridge * ridge * 0.8 + 0.2) * mountains * rim
	elseif theme == "karst" then
		-- flat paddies with steep limestone towers standing on them
		land += WorldGen.fbm(x / 3000, z / 3000, 2, s + 13) * relief * inland
		local t = WorldGen.fbm(x / 2600, z / 2600, 3, s + 7)
		local tower = smoothstep(0.26, 0.38, t) * (0.6 + 0.4 * WorldGen.fbm(x / 1100, z / 1100, 2, s + 8) + 0.4)
		land += tower * mountains * smoothstep(0.95, 0.6, d)
	elseif theme == "savanna" or theme == "outback" or theme == "prairie" then
		-- wide, gently rolling plains; granite kopjes dot the savanna
		land += (WorldGen.fbm(x / 5000, z / 5000, 3, s + 13) * 0.5 + 0.5) * relief * inland
		if mountains > 0 then
			local k = WorldGen.fbm(x / 1700, z / 1700, 2, s + 7)
			land += smoothstep(0.32, 0.45, k) * mountains * inland
		end
	elseif theme == "taiga" or theme == "jungle" or theme == "temperate" or theme == "volcanic" or theme == "mediterranean" then
		-- rolling hills, with ridges in the interior
		land += (WorldGen.fbm(x / 3000, z / 3000, 3, s + 13) * 0.5 + 0.5) * relief * inland
		local ridge = 1 - math.abs(WorldGen.fbm(x / 5200, z / 5200, 4, s + 11))
		land += ridge * ridge * mountains * smoothstep(0.9, 0.3, d)
		if theme == "taiga" then
			-- lakes: hollows in the forest that sink below the water line
			local lake = smoothstep(0.1, 0.2, WorldGen.fbm(x / 2600, z / 2600, 2, s + 31))
			land = land + (-30 - land) * lake * smoothstep(0.95, 0.75, d)
		end
	else
		-- island and bay: low rolling hills
		land += (WorldGen.fbm(x / 3000, z / 3000, 3, s + 13) * 0.5 + 0.5) * relief * inland
	end
	if reg.rivers then
		-- winding river channels down to the sea, wider toward their mouths
		local warp = WorldGen.fbm(x / 8000, z / 8000, 2, s + 41) * 1.5
		local r = math.abs(WorldGen.fbm(x / 9000 + warp, z / 9000, 2, s + 43))
		local cut = smoothstep(0.08 + 0.05 * (1 - inland), 0.03, r) * smoothstep(1.0, 0.8, d)
		land = land + (-20 - land) * cut
	end
	land += peak
	-- Valley (Alps) or fjord (Arctic) along the runway: the relief eases off toward the
	-- runway's axis, down to a valley floor (or the sea, for a fjord).
	local v = reg.valley
	if v then
		local l = Airports.layout(v.airport)
		local _, cross = Airports.toRunway(l, x, z)
		-- the wobble only ever widens the floor, so the field always sits on it
		local wobble = math.abs(WorldGen.fbm(x / 4000, z / 4000, 2, s + 21)) * v.inner * 0.6
		local vm = smoothstep(v.inner, v.outer, math.abs(cross) - wobble)
		local floor = if v.floor then v.floor else land
		land = floor + (land - floor) * vm
	end
	local h = SEA_FLOOR + (land - SEA_FLOOR) * coast
	local lg = reg.lagoon
	if lg then
		-- an atoll's lagoon is shallow, not open ocean
		local ld = math.sqrt((x - lg.x) ^ 2 + (z - lg.z) ^ 2)
		h = math.max(h, lg.depth + (SEA_FLOOR - lg.depth) * smoothstep(lg.r * 0.8, lg.r * 1.25, ld))
	end
	-- Nothing reaches the edge of the region's rectangle: it fades into the open sea.
	local edge = Regions.insideDistance(reg.rect, x, z)
	return h * smoothstep(0, 3000, edge) + SEA_FLOOR * (1 - smoothstep(0, 3000, edge))
end

-- Natural terrain height before flattening: the home coast, or a region's land where
-- one lies (whichever is higher, so a region inside the home map blends into its sea).
function WorldGen.naturalHeight(x: number, z: number): number
	local h = homeHeight(x, z)
	local reg = Regions.at(x, z)
	if reg then
		h = math.max(h, WorldGen.regionHeight(reg, x, z))
	end
	return h
end

-- Approach corridors: beyond each runway end the terrain is held under a 2.5% surface
-- (rising from the field elevation) so a 3 degree final keeps real obstacle clearance.
local APPROACH_SLOPE = 0.025
local function approachCap(x: number, z: number, h: number): number
	local here = Regions.at(x, z)
	for _, id in Airports.order do
		local l = Airports.layout(id)
		-- a region's valley cut stays on its own land (and the home coast's stays home)
		if Regions.byAirport[id] ~= nil and Regions.byAirport[id].rect ~= nil and Regions.byAirport[id] ~= here then
			continue
		end
		if math.abs(x - l.cx) > 52000 or math.abs(z - l.cz) > 52000 then
			continue
		end
		local along, cross = Airports.toRunway(l, x, z)
		local beyond = math.abs(along) - l.halfLen
		if beyond > 0 and beyond < 40000 then
			local halfW = l.halfWidth + 900 + beyond * 0.15
			local lw = 1 - smoothstep(halfW, halfW + 1500, math.abs(cross))
			if lw > 0 then
				local cap = l.y - 4 + beyond * APPROACH_SLOPE
				if h > cap then
					h = h + (cap - h) * lw
				end
			end
		end
	end
	return h
end

function WorldGen.height(x: number, z: number): number
	local h = WorldGen.naturalHeight(x, z)
	local w, target = flattenMask(x, z)
	if w > 0.85 then
		h = target
	elseif w > 0 then
		h = h + (target - h) * w
	end
	return approachCap(x, z, h)
end

function WorldGen.isSea(x: number, z: number): boolean
	return WorldGen.height(x, z) < WorldGen.SEA_LEVEL
end

-- Grid vertex heights (cached) used by both the mesh builder and meshHeight().
-- Fine grid: CELL spacing over INNER. Vertices on INNER's edge with an odd index are
-- set to the average of their neighbours so they lie on the coarse cells' edges, which
-- keeps the seam between the two grids free of cracks.
local function buildGridFor(b: any)
	local cell = WorldGen.CELL
	local g = {}
	local nx = math.ceil((b.maxX - b.minX) / cell)
	local nz = math.ceil((b.maxZ - b.minZ) / cell)
	for i = 0, nx do
		local col = {}
		for j = 0, nz do
			col[j] = WorldGen.height(b.minX + i * cell, b.minZ + j * cell)
		end
		g[i] = col
	end
	for i = 1, nx - 1, 2 do
		for _, j in { 0, nz } do
			g[i][j] = (g[i - 1][j] + g[i + 1][j]) / 2
		end
	end
	for j = 1, nz - 1, 2 do
		for _, i in { 0, nx } do
			g[i][j] = (g[i][j - 1] + g[i][j + 1]) / 2
		end
	end
	return g, nx, nz
end

local grid: { [number]: { [number]: number } }? = nil
function WorldGen.grid()
	local b, cell = WorldGen.INNER, WorldGen.CELL
	local nx = math.ceil((b.maxX - b.minX) / cell)
	local nz = math.ceil((b.maxZ - b.minZ) / cell)
	if not grid then
		grid = buildGridFor(b)
	end
	return grid :: any, nx, nz
end

-- Fine grid over a world region's rectangle (same CELL and triangulation as INNER).
local regionGrids: { [string]: any } = {}
function WorldGen.regionGrid(reg: any)
	local rg = regionGrids[reg.id]
	if not rg then
		local g, nx, nz = buildGridFor(reg.rect)
		rg = { g = g, nx = nx, nz = nz }
		regionGrids[reg.id] = rg
	end
	return rg.g, rg.nx, rg.nz
end

-- Regions drawn with their own fine grid (all of them; listed for the builders).
function WorldGen.fineRects(): { any }
	local out = { { id = "inner", rect = WorldGen.INNER } }
	for _, r in Regions.list do
		if r.rect then
			table.insert(out, { id = r.id, rect = r.rect, region = r })
		end
	end
	return out
end

-- Coarse grid over BOUNDS: corner heights g[i][j] and cell-centre heights c[i][j].
-- Each coarse cell is drawn as four triangles fanned from its centre, which keeps every
-- wedge part under Roblox's 2048-stud size limit. Cells inside INNER are not drawn.
local coarse: any = nil
local function buildCoarse()
	local b, cell = WorldGen.BOUNDS, WorldGen.COARSE
	local nx = math.ceil((b.maxX - b.minX) / cell)
	local nz = math.ceil((b.maxZ - b.minZ) / cell)
	local fine, fnx, fnz = WorldGen.grid()
	local inner, fcell = WorldGen.INNER, WorldGen.CELL
	local g, c = {}, {}
	for i = 0, nx do
		local col, cen = {}, {}
		for j = 0, nz do
			local x, z = b.minX + i * cell, b.minZ + j * cell
			-- Share the exact fine-grid height on the INNER edge.
			local fi, fj = (x - inner.minX) / fcell, (z - inner.minZ) / fcell
			if fi >= 0 and fi <= fnx and fj >= 0 and fj <= fnz and fi % 1 == 0 and fj % 1 == 0 then
				col[j] = fine[fi][fj]
			else
				col[j] = WorldGen.height(x, z)
			end
			if i < nx and j < nz then
				cen[j] = WorldGen.height(x + cell / 2, z + cell / 2)
			end
		end
		g[i], c[i] = col, cen
	end
	coarse = { g = g, c = c, nx = nx, nz = nz }
	return coarse
end

function WorldGen.coarseGrid(): any
	return coarse or buildCoarse()
end

-- True when the coarse cell (i, j) lies inside INNER (drawn by the fine grid instead).
function WorldGen.coarseCellIsInner(i: number, j: number): boolean
	local b, inner, cell = WorldGen.BOUNDS, WorldGen.INNER, WorldGen.COARSE
	local x0, z0 = b.minX + i * cell, b.minZ + j * cell
	if x0 >= inner.minX and x0 + cell <= inner.maxX and z0 >= inner.minZ and z0 + cell <= inner.maxZ then
		return true
	end
	-- a world region inside the home map draws its own fine grid
	for _, r in Regions.list do
		local rr = r.rect
		if rr and x0 >= rr.minX and x0 + cell <= rr.maxX and z0 >= rr.minZ and z0 + cell <= rr.maxZ then
			return true
		end
	end
	return false
end

local function inRect(r: any, x: number, z: number): boolean
	return x >= r.minX and x <= r.maxX and z >= r.minZ and z <= r.maxZ
end

-- Height of the triangulated mesh at (x, z), matching what the builder generates.
-- Fine cells (i, j) are split along the diagonal from (i, j) to (i+1, j+1); coarse cells
-- are fanned from their centre. Past the land bounds this is open sea.
local function fineHeight(b: any, g: any, nx: number, nz: number, x: number, z: number): number
	local cell = WorldGen.CELL
	local fx = (x - b.minX) / cell
	local fz = (z - b.minZ) / cell
	local i = math.clamp(math.floor(fx), 0, nx - 1)
	local j = math.clamp(math.floor(fz), 0, nz - 1)
	local u, v = fx - i, fz - j
	local h00, h10, h01, h11 = g[i][j], g[i + 1][j], g[i][j + 1], g[i + 1][j + 1]
	if u >= v then
		return h00 + (h10 - h00) * u + (h11 - h10) * v
	end
	return h00 + (h11 - h01) * u + (h01 - h00) * v
end

function WorldGen.meshHeight(x: number, z: number): number
	local reg = Regions.at(x, z)
	if reg then
		local g, nx, nz = WorldGen.regionGrid(reg)
		return fineHeight(reg.rect, g, nx, nz, x, z)
	end
	if inRect(WorldGen.INNER, x, z) then
		local b, cell = WorldGen.INNER, WorldGen.CELL
		local g, nx, nz = WorldGen.grid()
		local fx = (x - b.minX) / cell
		local fz = (z - b.minZ) / cell
		local i = math.clamp(math.floor(fx), 0, nx - 1)
		local j = math.clamp(math.floor(fz), 0, nz - 1)
		local u, v = fx - i, fz - j
		local h00, h10, h01, h11 = g[i][j], g[i + 1][j], g[i][j + 1], g[i + 1][j + 1]
		if u >= v then
			-- triangle (00, 10, 11)
			return h00 + (h10 - h00) * u + (h11 - h10) * v
		else
			-- triangle (00, 11, 01)
			return h00 + (h11 - h01) * u + (h01 - h00) * v
		end
	end
	if not inRect(WorldGen.BOUNDS, x, z) then
		return WorldGen.OPEN_SEA_DEPTH
	end
	local b, cell = WorldGen.BOUNDS, WorldGen.COARSE
	local cg = WorldGen.coarseGrid()
	local fx = (x - b.minX) / cell
	local fz = (z - b.minZ) / cell
	local i = math.clamp(math.floor(fx), 0, cg.nx - 1)
	local j = math.clamp(math.floor(fz), 0, cg.nz - 1)
	local u, v = fx - i, fz - j
	local g = cg.g
	local hc = cg.c[i][j]
	-- Pick the fan triangle (centre plus one cell edge) and interpolate barycentrically.
	local du, dv = u - 0.5, v - 0.5
	local ax, az, ah, bx, bz, bh
	if math.abs(du) >= math.abs(dv) then
		local ii = if du >= 0 then 1 else 0
		ax, az, ah = ii, 0, g[i + ii][j]
		bx, bz, bh = ii, 1, g[i + ii][j + 1]
	else
		local jj = if dv >= 0 then 1 else 0
		ax, az, ah = 0, jj, g[i][j + jj]
		bx, bz, bh = 1, jj, g[i + 1][j + jj]
	end
	-- Solve p = c + s (a - c) + t (b - c) with c = (0.5, 0.5).
	local e1x, e1z = ax - 0.5, az - 0.5
	local e2x, e2z = bx - 0.5, bz - 0.5
	local det = e1x * e2z - e2x * e1z
	local s = (du * e2z - e2x * dv) / det
	local t = (e1x * dv - du * e1z) / det
	return hc + s * (ah - hc) + t * (bh - hc)
end

-- Terrain theme at a point: the world region's, or "temperate" on the home coast.
function WorldGen.themeAt(x: number, z: number): string
	return Regions.themeAt(x, z)
end

-- Deterministic pseudo-random in [0,1) for placement decisions.
function WorldGen.rand(a: number, b: number, salt: number): number
	return hash(math.floor(a), math.floor(b), WorldGen.SEED + salt)
end

-- Height (studs) of the highest thing to fly into here: the ground or the sea, with the
-- tallest building a city may have added over the city. For planning flights.
function WorldGen.obstacleHeight(x: number, z: number): number
	local h = math.max(WorldGen.meshHeight(x, z), WorldGen.SEA_LEVEL)
	for _, c in WorldGen.cities do
		local dx, dz = x - c.x, z - c.z
		local r = c.radius * 1.15
		if dx * dx + dz * dz < r * r then
			h = math.max(h, c.base + c.maxHeight)
		end
	end
	return h
end

return WorldGen
