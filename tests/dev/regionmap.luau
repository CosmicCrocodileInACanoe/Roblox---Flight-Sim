--!nonstrict
-- Dev helper: dump each world region's mesh heights (200 x 200) for tests/dev/regionmap.py.
local WorldGen = require("../../src/shared/WorldGen")
local Regions = require("../../src/shared/Regions")
local Airports = require("../../src/shared/Airports")
for _, r in Regions.list do
	if r.rect then
		local b = r.rect
		local N = 200
		print("REGION", r.id, b.minX, b.maxX, b.minZ, b.maxZ, N)
		for j = 0, N - 1 do
			local row = table.create(N)
			for i = 0, N - 1 do
				local x = b.minX + (i + 0.5) / N * (b.maxX - b.minX)
				local z = b.minZ + (j + 0.5) / N * (b.maxZ - b.minZ)
				row[i + 1] = string.format("%.0f", WorldGen.meshHeight(x, z))
			end
			print(table.concat(row, " "))
		end
		for _, a in r.airports do
			local l = Airports.layout(a)
			for _, e in l.ends do print("RWY", e.thx, e.thz) end
			print("TERM", Airports.fromRunway(l, 0, (l.terminalNear + l.terminalFar) / 2))
		end
		for _, c in WorldGen.cities do
			if c.region == r.id then print("CITY", c.x, c.z, c.radius, c.flat or 0) end
		end
	end
end
