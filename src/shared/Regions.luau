--!strict
-- World regions: separate landmasses across the sea from the home coast, each themed on
-- a different kind of place around the world (Gulf desert, alpine valley, coral island,
-- Asian-style mega-city hub, Arctic fjord, and an outer ring of 15 more: canyon, port city,
-- Mediterranean, green isles, atoll, lakes, ice cap, high mountains, karst, salt flats,
-- savanna, outback, rainforest, volcano and prairie). Every region has its own airport, its own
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
	crater: boolean?, -- the peak has a crater in its top (a volcano)
	dome: boolean?, -- the peak is a steep-sided, round-topped monolith instead of a cone
}

export type Region = {
	id: string,
	name: string,
	short: string, -- menu tag, e.g. "Desert"
	blurb: string,
	-- "temperate" | "desert" | "alpine" | "tropical" | "metro" | "arctic" | "canyon" |
	-- "mediterranean" | "taiga" | "karst" | "saltflat" | "savanna" | "outback" | "jungle" |
	-- "volcanic" | "prairie"
	theme: string,
	rect: { minX: number, maxX: number, minZ: number, maxZ: number }?,
	land: { Blob }?,
	base: number?, -- inland ground level before relief (studs)
	relief: number?, -- hill amplitude (studs)
	mountains: number?, -- ridge amplitude (studs)
	seed: number?,
	valley: { airport: string, inner: number, outer: number, floor: number? }?,
	lagoon: { x: number, z: number, r: number, depth: number }?, -- shallow water inside an atoll
	cliffs: boolean?, -- steep sea cliffs instead of beaches
	rivers: boolean?, -- winding river channels cut to sea level
	icecap: boolean?, -- flat ice with only the highest ridges poking through as peaks
	minLandKm2: number?, -- for small island groups (tests expect 25 km2 otherwise)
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
	-- 15 more regions (one more ring out). Every rectangle stays within 258,000 studs of
	-- the origin on both axes, the same float32 precision band (1/64 stud) as Sunreach's far
	-- edge, so nothing here jitters more than the existing regions do.
	{
		-- Red rock plateau cut by deep canyons, with buttes standing above it; the field
		-- sits on the plateau top.
		id = "canyon", name = "Redstone Canyon", short = "Canyon",
		blurb = "Red rock plateau: deep canyons and tall buttes around a runway on the mesa top.",
		theme = "canyon",
		rect = { minX = 87000, maxX = 136500, minZ = -151500, maxZ = -102000 },
		land = {
			{ x = 112000, z = -127000, ra = 20500, rc = 19000, heading = 20 },
		},
		base = 700, relief = 60, mountains = 700, seed = 701, cliffs = true,
		airports = { "CYN" },
		sky = { color = { 236, 206, 176 }, decay = { 160, 112, 86 }, tint = { 255, 240, 224 } },
	},
	{
		-- A second big hub: a port city on a peninsula, runway on reclaimed land in the bay.
		id = "port", name = "Port Meridian", short = "Port city",
		blurb = "Busy port city: a long hub runway on reclaimed land, docks and towers along the bay.",
		theme = "metro",
		rect = { minX = 106500, maxX = 145500, minZ = 93000, maxZ = 132000 },
		land = {
			{ x = 128000, z = 114000, ra = 14500, rc = 9500, heading = 45 },
			{ x = 136500, z = 121500, ra = 6500, rc = 4200, heading = 45, peak = 1100 }, -- hills behind the city
		},
		base = 12, relief = 90, mountains = 900, seed = 801,
		airports = { "PMR" },
		sky = { color = { 214, 210, 200 }, decay = { 128, 118, 108 }, tint = { 255, 248, 236 } },
	},
	{
		-- Mediterranean coast: dry olive hills, a white town and a great limestone rock
		-- right beside a short runway.
		id = "mediterranean", name = "Calarocca", short = "Mediterranean",
		blurb = "Sunny Mediterranean coast: olive hills, a white town and a huge rock beside a short runway.",
		theme = "mediterranean",
		rect = { minX = -73500, maxX = -34500, minZ = 94500, maxZ = 130500 },
		land = {
			{ x = -54000, z = 112500, ra = 15000, rc = 10500, heading = 80 },
			{ x = -52000, z = 117500, ra = 3200, rc = 2200, heading = 90, peak = 1300 }, -- the Rock
		},
		base = 20, relief = 220, mountains = 300, seed = 901,
		airports = { "CLR" },
		sky = { color = { 206, 222, 240 }, decay = { 110, 132, 168 }, tint = { 255, 250, 238 } },
	},
	{
		-- Green islands with sea cliffs, stone walls and patchwork fields.
		id = "emerald", name = "Emerald Isles", short = "Green isles",
		blurb = "Green islands: patchwork fields, sea cliffs and soft rain-washed hills.",
		theme = "temperate",
		rect = { minX = -205500, maxX = -166500, minZ = -19500, maxZ = 19500 },
		land = {
			{ x = -186000, z = 0, ra = 15500, rc = 11500, heading = 140 },
			{ x = -176500, z = -11000, ra = 4500, rc = 3000, heading = 30 },
		},
		base = 40, relief = 140, mountains = 350, seed = 1001, cliffs = true,
		airports = { "EMR" },
		sky = { color = { 196, 206, 214 }, decay = { 100, 110, 120 }, tint = { 246, 250, 252 } },
	},
	{
		-- A ring of tiny coral islets around a shallow turquoise lagoon; the runway takes up
		-- almost all of the biggest islet.
		id = "atoll", name = "Azure Atoll", short = "Atoll",
		blurb = "Coral atoll: a ring of tiny islands around a turquoise lagoon, and a runway with sea at both ends.",
		theme = "tropical",
		rect = { minX = -198000, maxX = -162000, minZ = 72000, maxZ = 108000 },
		land = {
			{ x = -169000, z = 90000, ra = 8500, rc = 3200, heading = 0 }, -- airport islet
			{ x = -179500, z = 78000, ra = 5500, rc = 2900, heading = 80 },
			{ x = -191000, z = 87000, ra = 5500, rc = 3000, heading = 15 },
			{ x = -186500, z = 100000, ra = 5000, rc = 2900, heading = 135 },
			{ x = -175000, z = 103000, ra = 3500, rc = 2600, heading = 100 },
		},
		lagoon = { x = -180000, z = 90500, r = 10500, depth = -30 },
		minLandKm2 = 10, -- an atoll is mostly water
		base = 6, relief = 14, mountains = 0, seed = 1101,
		airports = { "AZA" },
		sky = { color = { 192, 226, 246 }, decay = { 84, 136, 170 }, tint = { 248, 255, 255 } },
	},
	{
		-- Boreal forest dotted with lakes, a float-plane kind of place with a gravel-town field.
		id = "taiga", name = "Loonwater Lakes", short = "Lakes and forest",
		blurb = "Northern lake country: dark pine forest and hundreds of lakes around a bush-town airfield.",
		theme = "taiga",
		rect = { minX = -214500, maxX = -175500, minZ = -109500, maxZ = -70500 },
		land = {
			{ x = -195000, z = -90000, ra = 16000, rc = 15000, heading = 20 },
		},
		base = 50, relief = 60, mountains = 150, seed = 1201,
		airports = { "LWL" },
		sky = { color = { 200, 214, 226 }, decay = { 100, 116, 136 }, tint = { 246, 250, 255 } },
	},
	{
		-- A polar research station on a high ice cap, with black rock peaks poking through.
		id = "polar", name = "Polaris Ice Station", short = "Ice cap",
		blurb = "Polar ice cap: a research station and a long ice runway, rock peaks poking through the ice.",
		theme = "arctic",
		rect = { minX = -79500, maxX = -40500, minZ = -241500, maxZ = -202500 },
		land = {
			{ x = -60000, z = -222000, ra = 16500, rc = 15000, heading = 60 },
		},
		base = 400, relief = 50, mountains = 1700, seed = 1301, icecap = true,
		airports = { "PLR" },
		sky = { color = { 222, 234, 248 }, decay = { 120, 140, 170 }, tint = { 238, 246, 255 } },
	},
	{
		-- A high Himalayan-style shelf: a short runway far up a valley among giant peaks.
		id = "summit", name = "Summit Shelf", short = "High mountains",
		blurb = "Roof of the world: a runway on a high valley shelf about 920 m up, walled in by giant snowy peaks.",
		theme = "alpine",
		rect = { minX = 21000, maxX = 60000, minZ = -229500, maxZ = -190500 },
		land = {
			{ x = 40500, z = -210000, ra = 16500, rc = 15000, heading = 160 },
		},
		base = 3200, relief = 220, mountains = 6400, seed = 1401,
		valley = { airport = "SMT", inner = 3200, outer = 9000, floor = 3290 },
		airports = { "SMT" },
		sky = { color = { 196, 216, 244 }, decay = { 80, 104, 150 }, tint = { 246, 250, 255 } },
	},
	{
		-- Green karst towers rising straight out of flat river plains and rice paddies.
		id = "karst", name = "Jadepeak Karst", short = "Karst peaks",
		blurb = "Karst country: steep green limestone towers rising out of flat paddies and a river town.",
		theme = "karst",
		rect = { minX = 130500, maxX = 169500, minZ = -229500, maxZ = -190500 },
		land = {
			{ x = 150000, z = -210000, ra = 16500, rc = 15000, heading = 30 },
		},
		base = 20, relief = 24, mountains = 1100, seed = 1501,
		airports = { "JDK" },
		sky = { color = { 206, 220, 214 }, decay = { 110, 128, 120 }, tint = { 250, 255, 248 } },
	},
	{
		-- A dead-flat white salt pan high up, ringed by bare mountains: a speed-record place
		-- with the longest runway in the world.
		id = "saltflat", name = "Whitepan Salt Flats", short = "Salt flats",
		blurb = "High salt flats: a blinding white plain ringed by bare mountains, and a 4.5 km record runway.",
		theme = "saltflat",
		rect = { minX = 204000, maxX = 246000, minZ = -96000, maxZ = -54000 },
		land = {
			{ x = 225000, z = -75000, ra = 18000, rc = 16500, heading = 350 },
		},
		base = 1100, relief = 6, mountains = 2600, seed = 1601,
		airports = { "WPN" },
		sky = { color = { 214, 230, 252 }, decay = { 100, 130, 180 }, tint = { 252, 252, 255 } },
	},
	{
		-- Golden grassland with acacia trees and granite kopjes, and a lone snow-capped
		-- volcano on the horizon.
		id = "savanna", name = "Kalara Savanna", short = "Savanna",
		blurb = "African-style savanna: golden grass, acacia trees, granite outcrops and a snow-capped giant.",
		theme = "savanna",
		rect = { minX = 202500, maxX = 241500, minZ = 25500, maxZ = 64500 },
		land = {
			{ x = 222000, z = 45000, ra = 17000, rc = 15500, heading = 120 },
			{ x = 232000, z = 33500, ra = 5000, rc = 4500, heading = 0, peak = 4200 }, -- the lone mountain
		},
		base = 180, relief = 60, mountains = 220, seed = 1701,
		airports = { "KLR" },
		sky = { color = { 232, 218, 188 }, decay = { 150, 124, 92 }, tint = { 255, 246, 228 } },
	},
	{
		-- Red desert plains and spinifex, with one huge sandstone monolith.
		id = "outback", name = "Redheart Outback", short = "Outback",
		blurb = "Red outback: flat red earth, spinifex and one giant sandstone monolith near the strip.",
		theme = "outback",
		rect = { minX = 186000, maxX = 225000, minZ = 145500, maxZ = 184500 },
		land = {
			{ x = 205500, z = 165000, ra = 17000, rc = 15500, heading = 150 },
			{ x = 212000, z = 156000, ra = 6400, rc = 3400, heading = 100, peak = 1250, dome = true }, -- the monolith
		},
		base = 120, relief = 36, mountains = 0, seed = 1801,
		airports = { "RHT" },
		sky = { color = { 236, 212, 184 }, decay = { 168, 110, 80 }, tint = { 255, 240, 222 } },
	},
	{
		-- Steamy rainforest hills down to a muddy river delta.
		id = "jungle", name = "Verdant Delta", short = "Rainforest",
		blurb = "Rainforest delta: dense jungle hills, muddy river mouths and a strip cut out of the trees.",
		theme = "jungle",
		rect = { minX = 25500, maxX = 64500, minZ = 186000, maxZ = 225000 },
		land = {
			{ x = 45000, z = 205500, ra = 16500, rc = 14500, heading = 70 },
		},
		rivers = true,
		base = 15, relief = 140, mountains = 700, seed = 1901,
		airports = { "VDL" },
		sky = { color = { 204, 218, 206 }, decay = { 96, 118, 104 }, tint = { 248, 255, 246 } },
	},
	{
		-- Black volcanic island: lava fields, green moss and a smoking volcano with a crater.
		id = "volcanic", name = "Emberfell Isle", short = "Volcanic",
		blurb = "Volcanic island: black lava fields, green moss and a smoking volcano above the runway.",
		theme = "volcanic",
		rect = { minX = -150000, maxX = -111000, minZ = 171000, maxZ = 210000 },
		land = {
			{ x = -130500, z = 190500, ra = 16000, rc = 13000, heading = 100 },
			{ x = -124000, z = 181000, ra = 6500, rc = 6000, heading = 0, peak = 3200, crater = true }, -- the volcano
		},
		base = 30, relief = 160, mountains = 300, seed = 2001,
		airports = { "EMB" },
		sky = { color = { 198, 204, 212 }, decay = { 110, 106, 108 }, tint = { 248, 248, 250 } },
	},
	{
		-- Endless golden wheat and grain silos, straight roads and big skies.
		id = "prairie", name = "Goldfield Plains", short = "Prairie",
		blurb = "Big-sky prairie: endless golden wheat fields, grain silos and straight roads to the horizon.",
		theme = "prairie",
		rect = { minX = -180000, maxX = -141000, minZ = -220500, maxZ = -181500 },
		land = {
			{ x = -160500, z = -201000, ra = 17000, rc = 16000, heading = 0 },
		},
		base = 260, relief = 40, mountains = 0, seed = 2101,
		airports = { "GLD" },
		sky = { color = { 204, 220, 242 }, decay = { 108, 126, 156 }, tint = { 255, 252, 240 } },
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
