--!nonstrict
-- World regions (Regions.luau): separate themed landmasses, each with its own airport,
-- town and terrain, laid out so they never clash with the home coast or each other.
local Regions = require("../src/shared/Regions")
local Airports = require("../src/shared/Airports")
local WorldGen = require("../src/shared/WorldGen")
local MapMath = require("../src/shared/MapMath")
local Selection = require("../src/shared/Selection")
local Units = require("../src/shared/Units")
local RegionStream = require("../src/shared/RegionStream")
local Crowd = require("../src/shared/Crowd")

local function overlaps(a, b)
	return a.minX < b.maxX and b.minX < a.maxX and a.minZ < b.maxZ and b.minZ < a.maxZ
end

local function inside(r, x, z)
	return x >= r.minX and x <= r.maxX and z >= r.minZ and z <= r.maxZ
end

return { name = "World regions", run = function(T)
	T.test("twenty themed world regions besides the home coast", function()
		local themes = {}
		for _, r in Regions.list do
			themes[r.theme] = true
			T.check(#r.airports >= 1, r.id .. " has an airport")
			T.check(r.name ~= "" and r.blurb ~= "", r.id .. " has a name and description")
		end
		for _, t in { "temperate", "desert", "alpine", "tropical", "metro", "arctic", "canyon", "mediterranean", "taiga", "karst", "saltflat", "savanna", "outback", "jungle", "volcanic", "prairie" } do
			T.check(themes[t], "missing theme " .. t)
		end
		local n = 0
		for _, r in Regions.list do
			if r.rect then
				n += 1
			end
		end
		T.check(n == 20, "20 regions away from home, got " .. n)
	end)

	T.test("every airport belongs to exactly one region, and region airports sit inside it", function()
		local seen = {}
		for _, r in Regions.list do
			for _, id in r.airports do
				T.check(Airports.list[id] ~= nil, id .. " is a real airport")
				T.check(not seen[id], id .. " listed twice")
				seen[id] = true
				if r.rect then
					T.check(Airports.list[id].region == r.id, id .. " region field")
					local l = Airports.layout(id)
					for _, e in l.ends do
						T.check(inside(r.rect, e.thx, e.thz), id .. " runway end outside its region")
					end
				end
			end
		end
		for _, id in Airports.order do
			T.check(seen[id], id .. " is in no region")
		end
	end)

	T.test("region rectangles never overlap each other or the home core", function()
		local rects = {}
		for _, r in Regions.list do
			if r.rect then
				table.insert(rects, r)
				T.check(not overlaps(r.rect, WorldGen.INNER), r.id .. " overlaps the home core")
				for _, v in { r.rect.minX, r.rect.maxX, r.rect.minZ, r.rect.maxZ } do
					T.check(v % WorldGen.CELL == 0, r.id .. " edge is not on the fine grid")
				end
			end
		end
		for i = 1, #rects do
			for j = i + 1, #rects do
				T.check(not overlaps(rects[i].rect, rects[j].rect), rects[i].id .. " overlaps " .. rects[j].id)
			end
		end
	end)

	T.test("a region inside the home map lines up with the coarse grid; others stay off it", function()
		local b, cell = WorldGen.BOUNDS, WorldGen.COARSE
		for _, r in Regions.list do
			local rr = r.rect
			if rr and overlaps(rr, b) then
				T.check(rr.minX >= b.minX and rr.maxX <= b.maxX and rr.minZ >= b.minZ and rr.maxZ <= b.maxZ, r.id .. " straddles the map edge")
				for _, v in { rr.minX - b.minX, rr.maxX - b.minX, rr.minZ - b.minZ, rr.maxZ - b.minZ } do
					T.check(v % cell == 0, r.id .. " is not on the coarse grid")
				end
			end
		end
	end)

	T.test("each region's land fades into open sea before its rectangle ends", function()
		for _, r in Regions.list do
			local rr = r.rect
			if rr then
				for t = 0, 1, 0.02 do
					local x = rr.minX + (rr.maxX - rr.minX) * t
					local z = rr.minZ + (rr.maxZ - rr.minZ) * t
					for _, p in { { x, rr.minZ }, { x, rr.maxZ }, { rr.minX, z }, { rr.maxX, z } } do
						T.check(WorldGen.meshHeight(p[1], p[2]) < -5, string.format("%s: land at its edge (%d, %d)", r.id, p[1], p[2]))
					end
				end
			end
		end
	end)

	T.test("no cracks where the island region meets the home map's coarse ring", function()
		for _, r in Regions.list do
			local rr = r.rect
			if rr and overlaps(rr, WorldGen.BOUNDS) then
				local worst, e = 0, 0.001
				for x = rr.minX, rr.maxX, 97 do
					worst = math.max(worst, math.abs(WorldGen.meshHeight(x, rr.minZ + e) - WorldGen.meshHeight(x, rr.minZ - e)))
					worst = math.max(worst, math.abs(WorldGen.meshHeight(x, rr.maxZ - e) - WorldGen.meshHeight(x, rr.maxZ + e)))
				end
				for z = rr.minZ, rr.maxZ, 97 do
					worst = math.max(worst, math.abs(WorldGen.meshHeight(rr.minX + e, z) - WorldGen.meshHeight(rr.minX - e, z)))
					worst = math.max(worst, math.abs(WorldGen.meshHeight(rr.maxX - e, z) - WorldGen.meshHeight(rr.maxX + e, z)))
				end
				T.check(worst < 0.1, r.id .. " seam step " .. worst)
			end
		end
	end)

	T.test("every region has real land: a town on it, and mountains where the theme says so", function()
		for _, r in Regions.list do
			if r.rect then
				local town = nil
				for _, c in WorldGen.cities do
					if c.region == r.id then
						town = c
						T.check(inside(r.rect, c.x, c.z), c.id .. " outside its region")
						-- the town must stay out of the runway's approach corridor
						local l = Airports.layout(r.airports[1])
						local _, cross = Airports.toRunway(l, c.x, c.z)
						T.check(math.abs(cross) > c.radius + 600, c.id .. " sits under the approach path")
					end
				end
				T.check(town ~= nil, r.id .. " has no town")
				local peak, landCells = -math.huge, 0
				for x = r.rect.minX, r.rect.maxX, 750 do
					for z = r.rect.minZ, r.rect.maxZ, 750 do
						local h = WorldGen.meshHeight(x, z)
						peak = math.max(peak, h)
						if h > 0 then
							landCells += 1
						end
					end
				end
				local areaKm2 = landCells * (750 * Units.METERS_PER_STUD / 1000) ^ 2
				T.check(areaKm2 > (r.minLandKm2 or 25), string.format("%s: only %.0f km2 of land", r.id, areaKm2))
				if r.theme == "alpine" then
					T.check(peak > 4000, "the Alps need snowy peaks, top " .. peak)
				elseif r.theme == "arctic" then
					T.check(peak > 1200, "the fjord needs mountains, top " .. peak)
				end
			end
		end
	end)

	T.test("the alpine valley and the arctic fjord keep the runway's sides open", function()
		for _, id in { "ALP", "FRS" } do
			local l = Airports.layout(id)
			-- 1.5 km either side of the centreline, along the runway: no wall yet
			for a = -1, 1, 0.1 do
				for _, c in { -1, 1 } do
					local x, z = Airports.fromRunway(l, a * l.halfLen, c * 1500 * Units.STUDS_PER_METER * 0.5)
					T.check(WorldGen.meshHeight(x, z) <= l.y, id .. " valley wall too close to the runway")
				end
			end
		end
	end)

	T.test("the arctic fjord is open water past the ends of the runway", function()
		local l = Airports.layout("FRS")
		local water = 0
		for _, e in l.ends do
			for dM = 4000, 5500, 500 do
				local d = dM * Units.STUDS_PER_METER
				if WorldGen.meshHeight(e.thx - e.dx * d, e.thz - e.dz * d) < WorldGen.SEA_LEVEL - 5 then
					water += 1
				end
			end
		end
		T.check(water >= 6, "fjord water samples " .. water)
	end)

	T.test("regions are far enough apart to be separate places, and close enough to fly to", function()
		for _, a in Airports.order do
			for _, b in Airports.order do
				if a < b then
					local la, lb = Airports.layout(a), Airports.layout(b)
					local km = math.sqrt((la.cx - lb.cx) ^ 2 + (la.cz - lb.cz) ^ 2) * Units.METERS_PER_STUD / 1000
					T.check(km > 15, string.format("%s-%s only %.0f km apart", a, b, km))
				end
			end
		end
	end)

	T.test("every region stays in the same float precision band as the first five", function()
		-- Roblox positions are float32. Below 2^18 = 262,144 studs on an axis the step is
		-- 1/64 stud (under 5 mm), the same as at Sunreach's far edge, so the outer ring
		-- of regions jitters no more than the first five did.
		local LIMIT = 258000
		for _, r in Regions.list do
			local rr = r.rect
			if rr then
				for _, v in { rr.minX, rr.maxX, rr.minZ, rr.maxZ } do
					T.check(math.abs(v) <= LIMIT, r.id .. " reaches past the precision band")
				end
			end
		end
	end)

	T.test("every region airport is on the route network, both ways", function()
		for _, id in Airports.order do
			local out, back = 0, 0
			for _, r in Airports.routes do
				if r.from == id then
					out += 1
					local found = false
					for _, q in Airports.routes do
						if q.from == r.to and q.to == id then
							found = true
						end
					end
					T.check(found, `{id} -> {r.to} has no return route`)
				end
				if r.to == id then
					back += 1
				end
			end
			T.check(out >= 1 and back >= 1, id .. " is not connected")
		end
		-- Harbor City's first route is still the original home pair
		T.check(Selection.routesFrom("HBR")[1].to == "RDV")
	end)

	T.test("the desert runway takes every jet; the big jets get gates at the big hubs", function()
		T.check(Airports.list.SUN.runway.lengthM >= 4000, "Sunreach is the long runway")
		for _, id in { "SUN", "LUM" } do
			T.check(Airports.list[id].runway.widthM >= 60, id .. " is a wide-body hub")
		end
	end)

	T.test("regions are built on demand, well before you can reach their land", function()
		-- at Harbor City only the nearby Coral Islands are wanted, not all twenty
		local hbr = Airports.layout("HBR")
		local near = RegionStream.toBuild(hbr.cx, hbr.cz)
		T.check(#near <= 2, "HBR wants " .. #near .. " regions")
		for _, r in Regions.list do
			if r.rect then
				-- standing at its own airport always asks for it
				local l = Airports.layout(r.airports[1])
				T.check(table.find(RegionStream.toBuild(l.cx, l.cz), r.id) ~= nil, r.id .. " not built at its own airport")
				-- its land starts at least 21 km after the build starts (it fades out inside
				-- the rectangle, which is where the build radius is measured from)
				local closest = math.huge
				for x = r.rect.minX, r.rect.maxX, 750 do
					for z = r.rect.minZ, r.rect.maxZ, 750 do
						if WorldGen.meshHeight(x, z) > 0 then
							closest = math.min(closest, Regions.insideDistance(r.rect, x, z))
						end
					end
				end
				local warnKm = (RegionStream.BUILD_RADIUS + closest) * Units.METERS_PER_STUD / 1000
				T.check(warnKm >= 21, string.format("%s: only %.1f km warning", r.id, warnKm))
			end
		end
		T.check(RegionStream.rectDistance({ minX = 0, maxX = 10, minZ = 0, maxZ = 10 }, 5, 5) == 0)
		T.near(RegionStream.rectDistance({ minX = 0, maxX = 10, minZ = 0, maxZ = 10 }, 13, 14), 5, 1e-9)
	end)

	T.test("people only appear in a region once the server has built it", function()
		local l = Airports.layout("PMR")
		local x, z = Airports.fromRunway(l, 0, l.side * 460 * Units.STUDS_PER_METER)
		local attrs = {}
		local function get(name)
			return attrs[name]
		end
		local function ready(zone)
			return RegionStream.builtAt(zone.x, zone.z, get)
		end
		T.check(not RegionStream.builtAt(x, z, get), "not built yet")
		T.check(RegionStream.builtAt(0, 0, get), "the home coast is always built")
		local m = Crowd.newManager()
		for _ = 1, 10 do
			Crowd.update(m, 0.5, x, l.y + 20, z, nil, true, ready)
		end
		T.check(#m.walkers == 0, "nobody before the build")
		attrs[RegionStream.attribute("port")] = "built"
		for _ = 1, 10 do
			Crowd.update(m, 0.5, x, l.y + 20, z, nil, true, ready)
		end
		T.check(#m.walkers > 0, "people once it is built")
	end)

	T.test("themes and sky tints", function()
		T.check(Regions.themeAt(0, 0) == "temperate")
		local sun = Airports.layout("SUN")
		T.check(Regions.themeAt(sun.cx, sun.cz) == "desert")
		T.check(WorldGen.themeAt(sun.cx, sun.cz) == "desert")
		-- the sky eases in from the region's edge
		local r, w = Regions.skyAt(sun.cx, sun.cz)
		T.check(r.id == "desert" and w == 1, "full desert sky over the airport")
		local d = Regions.byId.desert.rect
		local _, wEdge = Regions.skyAt(d.minX + 100, (d.minZ + d.maxZ) / 2)
		T.check(wEdge < 0.05, "barely tinted at the edge")
		local home, wHome = Regions.skyAt(0, 0)
		T.check(home.id == "home" and wHome == 1)
		-- the map draws desert sand and arctic snow where the home palette would be green
		local dr, dg, db = MapMath.themeHeightColor(100, "desert")
		local hr, hg = MapMath.themeHeightColor(100, nil)
		T.check(dr > dg and dg > db and hg > hr, "desert is sandy, home is green")
		local ar, ag, ab = MapMath.themeHeightColor(100, "arctic")
		T.check(ar > 200 and ag > 200 and ab > 200, "arctic is snowy")
		local lr, lg, lb = MapMath.themeHeightColor(-10, "tropical")
		T.check(lg > 180 and lb > 180 and lr < 120, "tropical shallows are turquoise")
	end)
end }
