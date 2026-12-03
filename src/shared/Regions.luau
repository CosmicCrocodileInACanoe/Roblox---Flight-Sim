--!strict
-- World regions: separate landmasses across the sea from the home coast, each themed on
-- a different kind of place around the world (Gulf desert, alpine valley, coral island,
-- Asian-style mega-city hub, Arctic fjord). Every region has its own airport, its own
-- town or city and its own terrain style, sky tint and vegetation. They share one world,
-- so you can pick any of them in the menu or fly between them.
--
-- Pure data plus small helpers (no Roblox APIs). WorldGen turns these specs into terrain
-- heights; TerrainBuilder, RegionScenery and the client's sky tint read the theme.
-- All positions in studs (x east, z south). Each region's `rect` is drawn with the fine
-- terrain grid (CELL = 1500), so its edges are multiples of 1500; a region inside the
-- home map's land bounds also lines up with the coarse grid (multiples of 3000 from the
-- bounds' corner) so the two meshes meet without cracks.

local Regions = {}

export type Blob = {
	x: number, z: number,
	ra: number, rc: number, -- ellipse radii along / across `heading`
	heading: number,
	peak: number?, -- optional hill / volcano raised over this lobe (studs)
}

export type Region = {
	id: string,
	name: string,
	short: string, -- menu tag, e.g. "Desert"
	blurb: string,
	theme: string, -- "temperate" | "desert" | "alpine" | "tropical" | "metro" | "arctic"
	rect: { minX: number, maxX: number, minZ: number, maxZ: number }?,
	land: { Blob }?,
	base: number?, -- inland ground level before relief (studs)
	relief: number?, -- hill amplitude (studs)
	mountains: number?, -- ridge amplitude (studs)
	seed: number?,
	valley: { airport: string, inner: number, outer: number, floor: number? }?,
	airports: { string },
	sky: { color: { number }, decay: { number }, tint: { number } },
}

Regions.list = {
	{
		id = "home", name = "Harbor Coast", short = "Home coast",
		blurb = "Green farmland, forests and mountains between Harbor City and Ridgeview.",
		theme = "temperate",
		airports = { "HBR", "RDV" },
		sky = { color = { 199, 214, 230 }, decay = { 106, 120, 140 }, tint = { 255, 251, 244 } },
	},
	{
		-- Gulf desert hub: golden dunes, red sandstone mesas and a long, wide runway built
		-- for the biggest jets, next to a coastal skyline of supertall towers.
		id = "desert", name = "Sunreach Gulf", short = "Desert",
		blurb = "Gulf desert: dunes, sandstone mesas and a 4 km runway beside a city of supertall towers.",
		theme = "desert",
		rect = { minX = 136500, maxX = 175500, minZ = -27000, maxZ = 15000 },
		land = {
			{ x = 154500, z = -6000, ra = 17500, rc = 14500, heading = 0 },
		},
		base = 40, relief = 150, mountains = 560, seed = 211,
		airports = { "SUN" },
		sky = { color = { 232, 214, 186 }, decay = { 150, 120, 92 }, tint = { 255, 244, 226 } },
	},
	{
		-- Alpine valley: a high field in a narrow valley walled by snowy peaks; the valley
		-- opens to the sea at both ends, so approaches come up the valley floor.
		id = "alpine", name = "Edelweiss Alps", short = "Mountains",
		blurb = "High mountain valley: snowy peaks on both sides and a twisting approach up the valley.",
		theme = "alpine",
		rect = { minX = -3000, maxX = 33000, minZ = -144000, maxZ = -108000 },
		land = {
			{ x = 15000, z = -126000, ra = 15000, rc = 14000, heading = 75 },
		},
		base = 1996, relief = 220, mountains = 5600, seed = 307,
		valley = { airport = "ALP", inner = 3600, outer = 10000, floor = 1985 },
		airports = { "ALP" },
		sky = { color = { 205, 222, 242 }, decay = { 92, 112, 150 }, tint = { 248, 252, 255 } },
	},
	{
		-- Tropical island: a coral island with white beaches, turquoise lagoons, palms and
		-- an old volcano, with the runway running along the island's length.
		id = "tropical", name = "Coral Islands", short = "Tropical island",
		blurb = "Tropical island: white beaches, turquoise lagoons, palm trees and an old volcano.",
		theme = "tropical",
		rect = { minX = -106500, maxX = -67500, minZ = 27000, maxZ = 60000 },
		land = {
			{ x = -86000, z = 43000, ra = 14500, rc = 8800, heading = 120 },
			{ x = -91500, z = 51500, ra = 6000, rc = 5000, heading = 30, peak = 1150 }, -- volcano lobe
			{ x = -78000, z = 37500, ra = 5000, rc = 3800, heading = 120 }, -- resort point
		},
		base = 10, relief = 40, mountains = 0, seed = 401,
		airports = { "CAY" },
		sky = { color = { 196, 224, 242 }, decay = { 90, 130, 160 }, tint = { 250, 255, 252 } },
	},
	{
		-- Mega-city hub: an airport on reclaimed land in a bay, next to a huge, dense
		-- skyline with green hills behind it.
		id = "metro", name = "Lumina Bay", short = "Mega-city hub",
		blurb = "Mega-city hub: an airport on reclaimed land beside a huge, dense skyline and green hills.",
		theme = "metro",
		rect = { minX = 24000, maxX = 66000, minZ = 78000, maxZ = 120000 },
		land = {
			{ x = 45000, z = 97000, ra = 16500, rc = 12500, heading = 70 },
			{ x = 50000, z = 109000, ra = 12000, rc = 5500, heading = 80, peak = 1500 }, -- hills behind the city
		},
		base = 12, relief = 120, mountains = 1500, seed = 503,
		airports = { "LUM" },
		sky = { color = { 208, 208, 204 }, decay = { 124, 120, 116 }, tint = { 255, 250, 242 } },
	},
	{
		-- Arctic fjord: snowfields, dark rock and glaciers either side of a long fjord,
		-- with a small harbour town and a runway on the fjord's flat floor.
		id = "arctic", name = "Frostholm Fjords", short = "Arctic",
		blurb = "Arctic fjord: snowfields, glaciers and dark rock around a runway on the fjord floor.",
		theme = "arctic",
		rect = { minX = -108000, maxX = -72000, minZ = -151500, maxZ = -102000 },
		land = {
			{ x = -90000, z = -126500, ra = 19500, rc = 13500, heading = 10 },
		},
		base = 120, relief = 140, mountains = 2600, seed = 601,
		valley = { airport = "FRS", inner = 3600, outer = 9000, floor = -70 }, -- a sea fjord
		airports = { "FRS" },
		sky = { color = { 214, 228, 244 }, decay = { 110, 130, 160 }, tint = { 240, 246, 255 } },
	},
} :: { Region }

Regions.byId = {} :: { [string]: Region }
Regions.byAirport = {} :: { [string]: Region }
for _, r in Regions.list do
	Regions.byId[r.id] = r
	for _, a in r.airports do
		Regions.byAirport[a] = r
	end
end

local function inRect(r: any, x: number, z: number): boolean
	return x >= r.minX and x <= r.maxX and z >= r.minZ and z <= r.maxZ
end

-- The region whose rectangle holds (x, z), or nil on the home coast / open sea.
function Regions.at(x: number, z: number): Region?
	for _, r in Regions.list do
		if r.rect and inRect(r.rect, x, z) then
			return r
		end
	end
	return nil
end

-- Theme name at (x, z): the region's theme, else "temperate".
function Regions.themeAt(x: number, z: number): string
	local r = Regions.at(x, z)
	return if r then r.theme else "temperate"
end

-- Distance (studs) from (x, z) inside a rectangle to its nearest edge (negative outside).
function Regions.insideDistance(rect: any, x: number, z: number): number
	return math.min(x - rect.minX, rect.maxX - x, z - rect.minZ, rect.maxZ - z)
end

-- How strongly each region's sky applies at (x, z): fades in over `fade` studs from the
-- edge of the rectangle. Returns the region (or nil = home) and a 0..1 weight.
function Regions.skyAt(x: number, z: number, fade: number?): (Region, number)
	local f = fade or 9000
	for _, r in Regions.list do
		if r.rect then
			local d = Regions.insideDistance(r.rect, x, z)
			if d > 0 then
				return r, math.clamp(d / f, 0, 1)
			end
		end
	end
	return Regions.list[1], 1
end

-- Short tag for an airport ("Desert", "Mountains", ...).
function Regions.tagFor(airportId: string): string
	local r = Regions.byAirport[airportId]
	return if r then r.short else ""
end

return Regions
