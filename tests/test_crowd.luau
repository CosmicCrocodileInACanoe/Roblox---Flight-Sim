--!nonstrict
-- People on foot: walk graphs for every city and airport, and the walker budget.
local Crowd = require("../src/shared/Crowd")
local WorldGen = require("../src/shared/WorldGen")
local Airports = require("../src/shared/Airports")
local Units = require("../src/shared/Units")

local SPM = Units.STUDS_PER_METER

local function connected(g): boolean
	if #g.nodes == 0 then
		return false
	end
	local seen, stack, count = { [1] = true }, { 1 }, 1
	while #stack > 0 do
		local a = table.remove(stack)
		for _, b in g.adj[a] do
			if not seen[b] then
				seen[b] = true
				count += 1
				table.insert(stack, b)
			end
		end
	end
	return count == #g.nodes
end

return { name = "Crowd (NPCs on foot)", run = function(T)
	T.test("every city and town has a connected sidewalk graph", function()
		for _, c in WorldGen.cities do
			local g = Crowd.cityGraph(c)
			T.check(#g.nodes >= 40, c.id .. " has " .. #g.nodes .. " nodes")
			T.check(connected(g), c.id .. " graph is split")
		end
	end)
	T.test("sidewalk nodes and edges stay clear of every building and park tree", function()
		for _, c in WorldGen.cities do
			local g = Crowd.cityGraph(c)
			for a, n in g.nodes do
				-- offset from the nearest block centre
				local ox = (n.x - c.x) - math.round((n.x - c.x) / Crowd.PITCH) * Crowd.PITCH
				local oz = (n.z - c.z) - math.round((n.z - c.z) / Crowd.PITCH) * Crowd.PITCH
				T.check(math.max(math.abs(ox), math.abs(oz)) >= 135, c.id .. " node inside a block")
				T.near(n.y, c.base + 1.6, 1e-6)
				for _, b in g.adj[a] do
					local m = g.nodes[b]
					-- edges run along a block side or straight across a street
					T.check(math.abs(m.x - n.x) < 1e-6 or math.abs(m.z - n.z) < 1e-6, "diagonal edge")
					local mx, mz = (n.x + m.x) / 2 - c.x, (n.z + m.z) / 2 - c.z
					local px = mx - math.round(mx / Crowd.PITCH) * Crowd.PITCH
					local pz = mz - math.round(mz / Crowd.PITCH) * Crowd.PITCH
					T.check(math.max(math.abs(px), math.abs(pz)) >= 135, c.id .. " edge cuts through a block")
				end
			end
		end
	end)
	T.test("airport walkers stay off the runway, taxiway and gate stands", function()
		for _, id in Airports.order do
			local l = Airports.layout(id)
			local gs = Crowd.airportGraphs(id)
			T.check(#gs == 2)
			for _, g in gs do
				T.check(connected(g), id .. " " .. g.role)
				for _, n in g.nodes do
					local along, cross = Airports.toRunway(l, n.x, n.z)
					local lat = cross * l.side / SPM
					T.check(lat > 400, id .. " node too close to the stands: " .. lat)
					T.check(math.abs(along) <= l.terminalHalfLen, id .. " node past the terminal ends")
					if g.role == "traveler" then
						T.check(lat > 480 and lat < 540, id .. " traveler node not on the landside plaza")
					else
						T.check(lat < 418, id .. " crew node inside the terminal")
					end
				end
			end
		end
	end)
	T.test("nobody is out when the camera is high or far from any town", function()
		local m = Crowd.newManager()
		local c = WorldGen.cities[1]
		for _ = 1, 20 do
			Crowd.update(m, 0.5, c.x, c.base + 3000, c.z)
		end
		T.check(#m.walkers == 0, "walkers under a high camera")
		for _ = 1, 20 do
			Crowd.update(m, 0.5, 0, 500, -60000)
		end
		T.check(#m.walkers == 0, "walkers out in the hills")
	end)
	T.test("walkers fill in near a low camera, within budget, and leave when it does", function()
		local m = Crowd.newManager()
		local c = WorldGen.cities[1]
		local camX, camY, camZ = c.x + 200, c.base + 60, c.z + 150
		for _ = 1, 40 do
			Crowd.update(m, 0.5, camX, camY, camZ)
		end
		T.check(#m.walkers >= 20, "only " .. #m.walkers .. " walkers downtown")
		T.check(#m.walkers <= Crowd.MAX_WALKERS)
		for _, w in m.walkers do
			T.check((w.x - camX) ^ 2 + (w.z - camZ) ^ 2 < Crowd.DESPAWN_RADIUS ^ 2)
		end
		Crowd.update(m, 0.1, camX + 20000, camY, camZ)
		T.check(#m.walkers == 0, "walkers stayed behind")
	end)
	T.test("terminal plaza and apron get people too", function()
		for _, id in Airports.order do
			local l = Airports.layout(id)
			local x, z = Airports.fromRunway(l, 0, l.side * 500 * SPM)
			local m = Crowd.newManager()
			for _ = 1, 30 do
				Crowd.update(m, 0.5, x, l.y + 20, z)
			end
			local roles = {}
			for _, w in m.walkers do
				roles[w.graph.role] = true
			end
			T.check(roles.traveler and roles.crew, id .. " missing travellers or crew")
		end
	end)
	T.test("walkers move at walking pace along their graph", function()
		local c = WorldGen.cities[2]
		local g = Crowd.cityGraph(c)
		local w = Crowd.newWalker(g, 1, 99)
		w.wait = 0
		local total = 0
		for _ = 1, 600 do
			local x0, z0 = w.x, w.z
			Crowd.step(w, 1 / 30)
			total += math.sqrt((w.x - x0) ^ 2 + (w.z - z0) ^ 2)
			T.check(w.x == w.x and w.z == w.z, "NaN")
		end
		-- 20 s at 1.1-1.6 m/s, minus any stops
		local m = total / SPM
		T.between(m, 8, 33, "metres walked")
	end)
	T.test("people run away from an aircraft coming at them", function()
		local c = WorldGen.cities[1]
		local g = Crowd.cityGraph(c)
		local moved = 0
		for seed = 1, 20 do
			local w = Crowd.newWalker(g, 1 + seed * 13 % #g.nodes, seed)
			local danger = { x = w.x + 40, z = w.z + 30, r = 300 }
			local d0 = math.sqrt((w.x - danger.x) ^ 2 + (w.z - danger.z) ^ 2)
			for _ = 1, 60 do
				Crowd.step(w, 1 / 30, { danger })
			end
			T.check(w.running, "not running")
			local d1 = math.sqrt((w.x - danger.x) ^ 2 + (w.z - danger.z) ^ 2)
			if d1 > d0 then
				moved += 1
			end
		end
		T.check(moved >= 19, "only " .. moved .. " of 20 got farther away")
	end)
	T.test("a jet passing high overhead does not scare anyone", function()
		local c = WorldGen.cities[1]
		local g = Crowd.cityGraph(c)
		local w = Crowd.newWalker(g, 5, 3)
		for _ = 1, 30 do
			Crowd.step(w, 1 / 30, { { x = w.x, y = w.y + 600, z = w.z, r = 400 } })
		end
		T.check(not w.running and w.fleeing == 0)
	end)
	T.test("towns stay empty until the server has built them", function()
		local c = WorldGen.cities[1]
		local m = Crowd.newManager()
		for _ = 1, 10 do
			Crowd.update(m, 0.5, c.x, c.base + 50, c.z, nil, false)
		end
		T.check(#m.walkers == 0)
	end)
end }
