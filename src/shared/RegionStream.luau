--!strict
-- Which world regions a server should have built (pure). The server builds a region when
-- a player comes within BUILD_RADIUS of its rectangle (RegionService); clients read the
-- "Region_<id>" attribute it sets to know whether a region's town is there yet.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Regions = req("Regions")
local Units = req("Units")

local RegionStream = {}

-- 21 km: about 30 s of warning at Mach 2, and further than the haze lets you see low
-- land. Each region's land already fades into the sea a few km inside its rectangle.
RegionStream.BUILD_RADIUS = 21000 * Units.STUDS_PER_METER

function RegionStream.attribute(id: string): string
	return "Region_" .. id
end

-- Distance (studs) from (x, z) to a rectangle (0 inside it).
function RegionStream.rectDistance(rect: any, x: number, z: number): number
	local dx = math.max(rect.minX - x, 0, x - rect.maxX)
	local dz = math.max(rect.minZ - z, 0, z - rect.maxZ)
	return math.sqrt(dx * dx + dz * dz)
end

-- Ids of the regions close enough to (x, z) that they should be built now.
function RegionStream.toBuild(x: number, z: number, radius: number?): { string }
	local out = {}
	local r = radius or RegionStream.BUILD_RADIUS
	for _, reg in Regions.list do
		if reg.rect and RegionStream.rectDistance(reg.rect, x, z) < r then
			table.insert(out, reg.id)
		end
	end
	return out
end

-- Is the region at (x, z) built (home and open sea always are)? `get` reads an attribute.
function RegionStream.builtAt(x: number, z: number, get: (string) -> any): boolean
	local reg = Regions.at(x, z)
	if not reg then
		return true
	end
	return get(RegionStream.attribute(reg.id)) == "built"
end

return RegionStream
