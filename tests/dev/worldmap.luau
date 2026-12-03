local WorldGen = require("../../src/shared/WorldGen")
local MapMath = require("../../src/shared/MapMath")
local Regions = require("../../src/shared/Regions")
local Airports = require("../../src/shared/Airports")
local N, L = 520, 262000
for j = 0, N - 1 do
	local row = table.create(N)
	for i = 0, N - 1 do
		local x = -L + (i + 0.5) / N * 2 * L
		local z = -L + (j + 0.5) / N * 2 * L
		local h = WorldGen.meshHeight(x, z)
		local e = 2 * L / N
		local hx = WorldGen.meshHeight(x + e, z) - h
		local hz = WorldGen.meshHeight(x, z + e) - h
		local r, g, b = MapMath.terrainColor(h, hx / e, hz / e, 0, WorldGen.themeAt(x, z))
		row[i + 1] = string.format("%d,%d,%d", r, g, b)
	end
	print(table.concat(row, " "))
end
for _, r in Regions.list do
	local a = Airports.layout(r.airports[1])
	print("LABEL", a.cx, a.cz, r.name, r.airports[1])
end
