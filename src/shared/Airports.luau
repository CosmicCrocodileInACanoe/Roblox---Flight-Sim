--!strict
-- Airport database and pure layout geometry (studs, world space; y up, compass
-- heading 0 = north = -Z, 90 = east = +X). The world builder, spawn system, mission
-- tracker and HUD all derive positions from these same functions, so a runway, its
-- gates and its approach path can never disagree.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Units = req("Units")

local SPM = Units.STUDS_PER_METER

local Airports = {}

-- Airport definitions. Lengths in metres, positions in studs.
-- `side` is which side of the runway (relative to `heading`) the terminal is on:
-- +1 = right of the heading direction, -1 = left.
Airports.list = {
	HBR = {
		id = "HBR",
		name = "Harbor City International",
		city = "Harbor City",
		elevation = 12, -- studs above sea level (top of pavement)
		runway = { center = { -44000, 2500 }, heading = 90, lengthM = 3000, widthM = 45, idents = { "09", "27" } },
		side = -1,
		gates = 6,
		gateSpacingM = 95,
		order = 1,
	},
	RDV = {
		id = "RDV",
		name = "Ridgeview Regional",
		city = "Ridgeview",
		elevation = 640,
		runway = { center = { 44000, -1500 }, heading = 80, lengthM = 2600, widthM = 45, idents = { "08", "26" } },
		side = 1,
		gates = 5,
		gateSpacingM = 95,
		order = 2,
	},
	-- World regions (see Regions.luau): each is its own landmass across the sea.
	SUN = {
		id = "SUN",
		name = "Sunreach International",
		city = "Sunreach",
		region = "desert",
		elevation = 44,
		-- a long, wide runway: room for the heaviest jets
		runway = { center = { 153000, -5500 }, heading = 165, lengthM = 4000, widthM = 60, idents = { "17", "35" } },
		side = 1,
		gates = 7,
		gateSpacingM = 95,
		order = 3,
	},
	ALP = {
		id = "ALP",
		name = "Edelweiss Valley",
		city = "Edelweiss",
		region = "alpine",
		elevation = 2000, -- about 560 m up, in a valley between snowy peaks
		runway = { center = { 15000, -126000 }, heading = 75, lengthM = 2800, widthM = 45, idents = { "08", "26" } },
		side = 1,
		gates = 4,
		gateSpacingM = 95,
		order = 4,
	},
	CAY = {
		id = "CAY",
		name = "Coral Cay International",
		city = "Coral Cay",
		region = "tropical",
		elevation = 12,
		runway = { center = { -87500, 43500 }, heading = 120, lengthM = 2700, widthM = 45, idents = { "12", "30" } },
		side = 1,
		gates = 4,
		gateSpacingM = 95,
		order = 5,
	},
	LUM = {
		id = "LUM",
		name = "Lumina Bay International",
		city = "Lumina Bay",
		region = "metro",
		elevation = 12, -- on reclaimed land in the bay
		runway = { center = { 41000, 92500 }, heading = 70, lengthM = 3800, widthM = 60, idents = { "07", "25" } },
		side = -1,
		gates = 7,
		gateSpacingM = 95,
		order = 6,
	},
	FRS = {
		id = "FRS",
		name = "Frostholm Fjord",
		city = "Frostholm",
		region = "arctic",
		elevation = 40,
		runway = { center = { -90000, -126500 }, heading = 10, lengthM = 2600, widthM = 45, idents = { "01", "19" } },
		side = 1,
		gates = 3,
		gateSpacingM = 95,
		order = 7,
	},
	-- The outer ring of world regions (15 more, see Regions.luau).
	CYN = {
		id = "CYN",
		name = "Redstone Canyon Mesa",
		city = "Redstone",
		region = "canyon",
		elevation = 700, -- on the plateau top, canyons all round
		runway = { center = { 110000, -125000 }, heading = 20, lengthM = 2800, widthM = 45, idents = { "02", "20" } },
		side = 1,
		gates = 4,
		gateSpacingM = 95,
		order = 8,
	},
	PMR = {
		id = "PMR",
		name = "Port Meridian International",
		city = "Port Meridian",
		region = "port",
		elevation = 12, -- reclaimed land in the bay
		runway = { center = { 123000, 111000 }, heading = 45, lengthM = 3800, widthM = 60, idents = { "05", "23" } },
		side = -1,
		gates = 7,
		gateSpacingM = 95,
		order = 9,
	},
	CLR = {
		id = "CLR",
		name = "Calarocca",
		city = "Calarocca",
		region = "mediterranean",
		elevation = 14, -- short runway beside the Rock
		runway = { center = { -56000, 110000 }, heading = 90, lengthM = 2500, widthM = 45, idents = { "09", "27" } },
		side = -1,
		gates = 3,
		gateSpacingM = 95,
		order = 10,
	},
	EMR = {
		id = "EMR",
		name = "Emerald Isles",
		city = "Kilbrook",
		region = "emerald",
		elevation = 120,
		runway = { center = { -184000, 2000 }, heading = 140, lengthM = 2600, widthM = 45, idents = { "14", "32" } },
		side = 1,
		gates = 4,
		gateSpacingM = 95,
		order = 11,
	},
	AZA = {
		id = "AZA",
		name = "Azure Atoll",
		city = "Azure Cay",
		region = "atoll",
		elevation = 8, -- sea at both ends
		runway = { center = { -169500, 90000 }, heading = 0, lengthM = 2500, widthM = 45, idents = { "36", "18" } },
		side = 1,
		gates = 3,
		gateSpacingM = 95,
		order = 12,
	},
	LWL = {
		id = "LWL",
		name = "Loonwater Lakes",
		city = "Loonwater",
		region = "taiga",
		elevation = 100,
		runway = { center = { -193000, -88000 }, heading = 110, lengthM = 2500, widthM = 45, idents = { "11", "29" } },
		side = 1,
		gates = 3,
		gateSpacingM = 95,
		order = 13,
	},
	PLR = {
		id = "PLR",
		name = "Polaris Ice Station",
		city = "Polaris Station",
		region = "polar",
		elevation = 400, -- a groomed ice runway, about 110 m up on the ice cap
		runway = { center = { -60000, -222000 }, heading = 60, lengthM = 3000, widthM = 60, idents = { "06", "24" } },
		side = 1,
		gates = 3,
		gateSpacingM = 95,
		order = 14,
	},
	SMT = {
		id = "SMT",
		name = "Summit Shelf",
		city = "Summit",
		region = "summit",
		elevation = 3300, -- about 920 m up, walled in by peaks
		runway = { center = { 40500, -210000 }, heading = 160, lengthM = 2500, widthM = 45, idents = { "16", "34" } },
		side = 1,
		gates = 2,
		gateSpacingM = 95,
		order = 15,
	},
	JDK = {
		id = "JDK",
		name = "Jadepeak Karst",
		city = "Jadepeak",
		region = "karst",
		elevation = 40,
		runway = { center = { 148000, -208000 }, heading = 30, lengthM = 3000, widthM = 45, idents = { "03", "21" } },
		side = 1,
		gates = 4,
		gateSpacingM = 95,
		order = 16,
	},
	WPN = {
		id = "WPN",
		name = "Whitepan Salt Flats",
		city = "Whitepan",
		region = "saltflat",
		elevation = 1100, -- the longest runway in the world, about 310 m up on the salt
		runway = { center = { 225000, -75000 }, heading = 350, lengthM = 4500, widthM = 60, idents = { "35", "17" } },
		side = 1,
		gates = 4,
		gateSpacingM = 95,
		order = 17,
	},
	KLR = {
		id = "KLR",
		name = "Kalara International",
		city = "Kalara",
		region = "savanna",
		elevation = 180,
		runway = { center = { 219000, 47000 }, heading = 120, lengthM = 3200, widthM = 45, idents = { "12", "30" } },
		side = 1,
		gates = 5,
		gateSpacingM = 95,
		order = 18,
	},
	RHT = {
		id = "RHT",
		name = "Redheart Outback",
		city = "Redheart",
		region = "outback",
		elevation = 120,
		runway = { center = { 202000, 168000 }, heading = 150, lengthM = 2800, widthM = 45, idents = { "15", "33" } },
		side = 1,
		gates = 3,
		gateSpacingM = 95,
		order = 19,
	},
	VDL = {
		id = "VDL",
		name = "Verdant Delta",
		city = "Verdant",
		region = "jungle",
		elevation = 15,
		runway = { center = { 36000, 210000 }, heading = 70, lengthM = 2500, widthM = 45, idents = { "07", "25" } },
		side = 1,
		gates = 3,
		gateSpacingM = 95,
		order = 20,
	},
	EMB = {
		id = "EMB",
		name = "Emberfell",
		city = "Emberfell",
		region = "volcanic",
		elevation = 80,
		runway = { center = { -133000, 193000 }, heading = 100, lengthM = 2600, widthM = 45, idents = { "10", "28" } },
		side = -1,
		gates = 4,
		gateSpacingM = 95,
		order = 21,
	},
	GLD = {
		id = "GLD",
		name = "Goldfield Plains",
		city = "Goldfield",
		region = "prairie",
		elevation = 260,
		runway = { center = { -160000, -200000 }, heading = 0, lengthM = 3000, widthM = 45, idents = { "36", "18" } },
		side = 1,
		gates = 4,
		gateSpacingM = 95,
		order = 22,
	},
}

Airports.order = {
	"HBR", "RDV", "SUN", "ALP", "CAY", "LUM", "FRS",
	"CYN", "PMR", "CLR", "EMR", "AZA", "LWL", "PLR", "SMT", "JDK", "WPN", "KLR", "RHT", "VDL", "EMB", "GLD",
}

-- Routes available for Airline mode. The home pair, plus a network linking the world
-- regions: long hauls from Harbor City and hops between neighbouring regions.
local ROUTE_PAIRS = {
	{ "HBR", "RDV" },
	{ "HBR", "SUN" },
	{ "HBR", "CAY" },
	{ "HBR", "LUM" },
	{ "RDV", "ALP" },
	{ "RDV", "SUN" },
	{ "ALP", "FRS" },
	{ "CAY", "LUM" },
	{ "SUN", "LUM" },
	{ "FRS", "HBR" },
	-- the outer ring: each new region links to its nearest neighbours
	{ "SUN", "WPN" },
	{ "SUN", "KLR" },
	{ "KLR", "WPN" },
	{ "KLR", "RHT" },
	{ "LUM", "PMR" },
	{ "PMR", "RHT" },
	{ "LUM", "VDL" },
	{ "HBR", "CLR" },
	{ "CLR", "VDL" },
	{ "CLR", "EMB" },
	{ "CAY", "AZA" },
	{ "AZA", "EMB" },
	{ "HBR", "EMR" },
	{ "EMR", "AZA" },
	{ "EMR", "LWL" },
	{ "FRS", "LWL" },
	{ "LWL", "GLD" },
	{ "FRS", "PLR" },
	{ "PLR", "GLD" },
	{ "ALP", "SMT" },
	{ "SMT", "PLR" },
	{ "RDV", "CYN" },
	{ "ALP", "CYN" },
	{ "CYN", "JDK" },
	{ "SMT", "JDK" },
	{ "SUN", "CYN" },
}
Airports.routes = {}
for _, p in ROUTE_PAIRS do
	table.insert(Airports.routes, { from = p[1], to = p[2] })
	table.insert(Airports.routes, { from = p[2], to = p[1] })
end

export type Layout = {
	id: string,
	cx: number, cz: number, y: number,
	ax: number, az: number, -- unit along runway heading
	rx: number, rz: number, -- unit to the right of the heading
	side: number,
	halfLen: number, halfWidth: number, -- studs
	lengthM: number,
	taxiOffset: number, -- studs (signed, toward terminal)
	apronNear: number, apronFar: number, apronHalfLen: number,
	terminalNear: number, terminalFar: number, terminalHalfLen: number,
	connectors: { number }, -- along-positions (studs) of runway-apron connectors
	gates: { { id: string, x: number, z: number, heading: number, along: number } },
	ends: { { ident: string, heading: number, thx: number, thz: number, dx: number, dz: number } },
}

local cache: { [string]: Layout } = {}

function Airports.layout(id: string): Layout
	local c = cache[id]
	if c then
		return c
	end
	local ap = Airports.list[id]
	assert(ap, "unknown airport " .. tostring(id))
	local rw = ap.runway
	local ax, az = Units.xzFromHeading(rw.heading)
	local rx, rz = Units.xzFromHeading(rw.heading + 90)
	local halfLen = rw.lengthM * 0.5 * SPM
	local side = ap.side
	local l: any = {
		id = id,
		cx = rw.center[1], cz = rw.center[2], y = ap.elevation,
		ax = ax, az = az, rx = rx, rz = rz, side = side,
		halfLen = halfLen, halfWidth = rw.widthM * 0.5 * SPM, lengthM = rw.lengthM,
		taxiOffset = side * 180 * SPM,
		apronNear = side * 225 * SPM, apronFar = side * 420 * SPM, apronHalfLen = 380 * SPM,
		terminalNear = side * 430 * SPM, terminalFar = side * 480 * SPM, terminalHalfLen = 320 * SPM,
		connectors = { -halfLen + 60 * SPM, -halfLen * 0.35, 0, halfLen * 0.35, halfLen - 60 * SPM },
		gates = {},
		ends = {},
	}
	-- Gates sit on the apron, noses pointing toward the taxiway (ready to taxi out).
	local n = ap.gates
	local spacing = ap.gateSpacingM * SPM
	local gateLateral = side * 340 * SPM
	local faceX, faceZ = -side * rx, -side * rz
	local gateHeading = Units.headingFromXZ(faceX, faceZ)
	for i = 1, n do
		local along = (i - (n + 1) / 2) * spacing
		table.insert(l.gates, {
			id = `{id}-G{i}`,
			x = l.cx + ax * along + rx * gateLateral,
			z = l.cz + az * along + rz * gateLateral,
			heading = gateHeading,
			along = along,
		})
	end
	-- Runway ends: landing threshold and landing direction for each ident.
	for k, ident in rw.idents do
		local heading = if k == 1 then rw.heading else (rw.heading + 180) % 360
		local dx, dz = Units.xzFromHeading(heading)
		table.insert(l.ends, {
			ident = ident,
			heading = heading,
			thx = l.cx - dx * halfLen,
			thz = l.cz - dz * halfLen,
			dx = dx,
			dz = dz,
		})
	end
	cache[id] = l
	return l
end

-- World (x, z) -> runway coordinates (along, cross) in studs.
function Airports.toRunway(l: Layout, x: number, z: number): (number, number)
	local px, pz = x - l.cx, z - l.cz
	return px * l.ax + pz * l.az, px * l.rx + pz * l.rz
end

function Airports.fromRunway(l: Layout, along: number, cross: number): (number, number)
	return l.cx + l.ax * along + l.rx * cross, l.cz + l.az * along + l.rz * cross
end

function Airports.isOnRunway(l: Layout, x: number, z: number, marginStuds: number?): boolean
	local along, cross = Airports.toRunway(l, x, z)
	local m = marginStuds or 0
	return math.abs(along) <= l.halfLen + m and math.abs(cross) <= l.halfWidth + m
end

-- Which runway end a landing aircraft with this heading is using, and how far past
-- its threshold (metres) the point (x, z) is, plus the centreline offset (metres).
function Airports.landingInfo(l: Layout, x: number, z: number, headingDeg: number)
	local best, bestDiff = l.ends[1], math.huge
	for _, e in l.ends do
		local diff = math.abs(((headingDeg - e.heading + 540) % 360) - 180)
		if diff < bestDiff then
			best, bestDiff = e, diff
		end
	end
	local px, pz = x - best.thx, z - best.thz
	local along = (px * best.dx + pz * best.dz) / SPM
	local _, cross = Airports.toRunway(l, x, z)
	return {
		ident = best.ident,
		distanceFromThresholdM = along,
		centerlineOffsetM = math.abs(cross) / SPM,
		headingError = bestDiff,
	}
end

function Airports.isInsideAirport(l: Layout, x: number, z: number): boolean
	local along, cross = Airports.toRunway(l, x, z)
	local side = l.side
	local lateral = cross * side
	return math.abs(along) <= l.halfLen + 400 and lateral >= -(l.halfWidth + 400) and lateral <= math.abs(l.terminalFar) + 400
end

function Airports.nearestGate(l: Layout, x: number, z: number)
	local best, bestD = nil, math.huge
	for _, g in l.gates do
		local d = math.sqrt((g.x - x) ^ 2 + (g.z - z) ^ 2)
		if d < bestD then
			best, bestD = g, d
		end
	end
	return best, bestD
end

-- Nearest airport to a world point, with distance (studs).
function Airports.nearest(x: number, z: number): (string, number)
	local bestId, bestD = "HBR", math.huge
	for id in Airports.list do
		local l = Airports.layout(id)
		local d = math.sqrt((l.cx - x) ^ 2 + (l.cz - z) ^ 2)
		if d < bestD then
			bestId, bestD = id, d
		end
	end
	return bestId, bestD
end

-- Glide path: altitude (studs, world Y) of a 3-degree path to the threshold of `endIndex`
-- at distance `distM` metres before the threshold (aiming 300 m past it).
function Airports.glidePathY(l: Layout, distBeforeThresholdM: number, angleDeg: number?): number
	local a = math.rad(angleDeg or 3)
	return l.y + (distBeforeThresholdM + 300) * math.tan(a) * SPM
end

export type SpawnPoint = {
	id: string,
	label: string,
	airport: string,
	kind: string, -- "gate" | "runway" | "approach" | "air"
	x: number, y: number, z: number,
	heading: number,
	speed: number, -- m/s
	enginesRunning: boolean,
	gearDown: boolean,
	flaps: number,
	throttle: number,
	pitchDeg: number,
}

-- All spawn points for an airport. Ground spawns give the CoM position at ground level;
-- the spawner adds the gear height.
function Airports.spawnPoints(id: string): { SpawnPoint }
	local l = Airports.layout(id)
	local ap = Airports.list[id]
	local out = {}
	-- Runways first: every "Start at" list defaults to a runway.
	for _, e in l.ends do
		local start = 90 * SPM -- metres past the threshold
		table.insert(out, {
			id = `{id}-rwy{e.ident}`, label = `{ap.name}: Runway {e.ident}`, airport = id, kind = "runway",
			x = e.thx + e.dx * start, y = l.y, z = e.thz + e.dz * start, heading = e.heading, speed = 0,
			enginesRunning = true, gearDown = true, flaps = 3, throttle = 0, pitchDeg = 0,
		})
	end
	for i, g in l.gates do
		table.insert(out, {
			id = `{id}-gate{i}`, label = `{ap.name}: Gate {i}`, airport = id, kind = "gate",
			x = g.x, y = l.y, z = g.z, heading = g.heading, speed = 0,
			enginesRunning = false, gearDown = true, flaps = 1, throttle = 0, pitchDeg = 0,
		})
	end
	for _, e in l.ends do
		local distM = 7500
		local d = distM * SPM
		table.insert(out, {
			id = `{id}-final{e.ident}`, label = `{ap.name}: 4 nm final, runway {e.ident}`, airport = id, kind = "approach",
			x = e.thx - e.dx * d, y = Airports.glidePathY(l, distM), z = e.thz - e.dz * d,
			heading = e.heading, speed = 145 * Units.MPS_PER_KT,
			enginesRunning = true, gearDown = true, flaps = 4, throttle = 0.45, pitchDeg = 2,
		})
	end
	return out
end

function Airports.findSpawn(spawnId: string): SpawnPoint?
	for id in Airports.list do
		for _, s in Airports.spawnPoints(id) do
			if s.id == spawnId then
				return s
			end
		end
	end
	return nil
end

-- Extra sandbox spawns not tied to a runway.
function Airports.sandboxSpawns(): { SpawnPoint }
	local l = Airports.layout("HBR")
	return {
		{
			id = "air-cruise", label = "In flight: cruise between the cities", airport = "HBR", kind = "air",
			x = l.cx + 12000, y = 2200 * SPM, z = l.cz - 2000, heading = 85, speed = 125,
			enginesRunning = true, gearDown = false, flaps = 1, throttle = 0.55, pitchDeg = 1,
		},
		{
			id = "air-crashtest", label = "Crash test: low pass over Harbor City", airport = "HBR", kind = "air",
			x = l.cx - 6000, y = 300 * SPM, z = l.cz - 9000, heading = 90, speed = 110,
			enginesRunning = true, gearDown = false, flaps = 1, throttle = 0.5, pitchDeg = 0,
		},
	}
end

function Airports.allSpawns(): { SpawnPoint }
	local out = {}
	for _, id in Airports.order do
		for _, s in Airports.spawnPoints(id) do
			table.insert(out, s)
		end
	end
	for _, s in Airports.sandboxSpawns() do
		table.insert(out, s)
	end
	return out
end

function Airports.getSpawn(spawnId: string): SpawnPoint?
	for _, s in Airports.allSpawns() do
		if s.id == spawnId then
			return s
		end
	end
	return nil
end

return Airports
