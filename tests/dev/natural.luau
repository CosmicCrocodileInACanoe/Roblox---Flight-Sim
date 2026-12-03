-- Dev helper: natural terrain height around each airport and region town (before the
-- flattening), to pick field and town elevations that sit naturally in the land.
local Airports = require("../../src/shared/Airports")
local WorldGen = require("../../src/shared/WorldGen")
local function ring(x, z, r0, r1)
	local lo, hi, sum, n = math.huge, -math.huge, 0, 0
	for k = 0, 35 do
		for r = r0, r1, (r1 - r0) / 3 do
			local a = k / 36 * math.pi * 2
			local h = WorldGen.naturalHeight(x + math.cos(a) * r, z + math.sin(a) * r)
			lo, hi, sum, n = math.min(lo, h), math.max(hi, h), sum + h, n + 1
		end
	end
	return lo, sum / n, hi
end
for _, id in Airports.order do
	local l = Airports.layout(id)
	local lo, avg, hi = ring(l.cx, l.cz, 2000, 7000)
	print(string.format("%-4s elev %5d   around min %6.0f avg %6.0f max %6.0f", id, l.y, lo, avg, hi))
end
for _, c in WorldGen.cities do
	if c.region then
		local lo, avg, hi = ring(c.x, c.z, 0, (c.flat or 0) + c.radius)
		print(string.format("%-13s base %5d   around min %6.0f avg %6.0f max %6.0f", c.id, c.base, lo, avg, hi))
	end
end
