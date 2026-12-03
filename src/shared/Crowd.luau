--!strict
-- People on foot (pure; studs). Pedestrians walk the sidewalks of every city and town,
-- travellers walk the landside plaza in front of each terminal, and ground crew in
-- hi-vis walk the apron edge by the gates.
--
-- Each place gets a walk graph (sidewalk corners and the crossings between them). A
-- Manager keeps a small, fixed budget of walkers on the graphs near the camera only:
-- walkers that fall behind the camera are moved to a free spot near it, and nobody is
-- out at all when the camera is high above the ground. The client draws the walkers
-- (CrowdController); this module decides where they are, so it runs in the offline tests.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local WorldGen = req("WorldGen")
local Airports = req("Airports")
local Units = req("Units")

local SPM = Units.STUDS_PER_METER

local Crowd = {}

-- Must match CityBuilder's street grid.
Crowd.BLOCK = 300
Crowd.STREET = 56
Crowd.PITCH = Crowd.BLOCK + Crowd.STREET
-- Sidewalk ring around each block, from the block centre. Buildings reach at most 130
-- studs out and park trees 131, so 142 keeps everyone clear of both.
Crowd.RING = 142

Crowd.MAX_WALKERS = 70 -- budget across the whole map (each walker is 6 or 7 parts)
Crowd.SPAWN_RADIUS = 700 -- walkers are placed on graph nodes this close to the camera
Crowd.DESPAWN_RADIUS = 1000 -- and moved once they are farther than this
Crowd.MAX_HEIGHT = 900 -- camera height above the place's ground past which nobody is out
Crowd.WALK_SPEED = 1.35 * SPM -- studs/s
Crowd.RUN_SPEED = 4.2 * SPM
Crowd.STRIDE = 2.4 -- studs per half step (drives the leg swing)

export type Node = { x: number, y: number, z: number, block: number }
export type Graph = {
	nodes: { Node },
	adj: { { number } },
	role: string, -- "pedestrian" | "traveler" | "crew"
	density: number, -- walkers per nearby node
}
export type Zone = { id: string, kind: string, x: number, z: number, y: number, reach: number, graphs: { Graph } }

local function addEdge(g: any, a: number, b: number)
	table.insert(g.adj[a], b)
	table.insert(g.adj[b], a)
end

-- City / town sidewalks: four corner nodes per block, linked round each block and across
-- the street to the facing corner of the next block (a crosswalk).
function Crowd.cityGraph(c: any): Graph
	local pitch, s = Crowd.PITCH, Crowd.RING
	local n = math.ceil(c.radius / pitch)
	local y = c.base + 1.6 -- top of the block plots
	local g: any = { nodes = {}, adj = {}, role = "pedestrian", density = if c.style == "town" then 0.35 else 0.5 }
	local index: { [string]: number } = {}
	local blockId = 0
	local function exists(i: number, j: number): boolean
		local bx, bz = c.x + i * pitch, c.z + j * pitch
		return math.sqrt((bx - c.x) ^ 2 + (bz - c.z) ^ 2) <= c.radius
	end
	local corners = { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } }
	for i = -n, n do
		for j = -n, n do
			if exists(i, j) then
				blockId += 1
				local ids = {}
				for k, o in corners do
					table.insert(g.nodes, { x = c.x + i * pitch + o[1] * s, y = y, z = c.z + j * pitch + o[2] * s, block = blockId })
					table.insert(g.adj, {})
					ids[k] = #g.nodes
					index[`{i},{j},{o[1]},{o[2]}`] = #g.nodes
				end
				for k = 1, 4 do
					addEdge(g, ids[k], ids[k % 4 + 1])
				end
			end
		end
	end
	-- crosswalks: east and south neighbours (each pair once)
	for i = -n, n do
		for j = -n, n do
			for _, sz in { -1, 1 } do
				local a = index[`{i},{j},1,{sz}`]
				local b = index[`{i + 1},{j},-1,{sz}`]
				if a and b then
					addEdge(g, a, b)
				end
			end
			for _, sx in { -1, 1 } do
				local a = index[`{i},{j},{sx},1`]
				local b = index[`{i},{j + 1},{sx},-1`]
				if a and b then
					addEdge(g, a, b)
				end
			end
		end
	end
	return g
end

-- Airport: a grid of walkways on the landside plaza between the terminal and the car
-- park (travellers), and a lane along the apron edge in front of the terminal (crew).
function Crowd.airportGraphs(id: string): { Graph }
	local l = Airports.layout(id)
	local function grid(lanesM: { number }, stepAlong: number, halfAlong: number, y: number, role: string, density: number): Graph
		local g: any = { nodes = {}, adj = {}, role = role, density = density }
		local cols = math.floor(halfAlong * 2 / stepAlong)
		local idx = {}
		for ci = 0, cols do
			local along = -halfAlong + ci * (halfAlong * 2 / cols)
			idx[ci] = {}
			for li, latM in lanesM do
				local x, z = Airports.fromRunway(l, along, l.side * latM * SPM)
				table.insert(g.nodes, { x = x, y = y, z = z, block = 0 })
				table.insert(g.adj, {})
				idx[ci][li] = #g.nodes
				if li > 1 then
					addEdge(g, idx[ci][li - 1], #g.nodes)
				end
				if ci > 0 then
					addEdge(g, idx[ci - 1][li], #g.nodes)
				end
			end
		end
		return g
	end
	local half = l.terminalHalfLen
	-- Landside: the terminal's landside wall is at 480 m and the spawn pad at 540 m.
	local landside = grid({ 484, 492, 503, 516 }, 32 * SPM, half - 10 * SPM, l.y - 0.3, "traveler", 0.9)
	-- Airside: between the jet-bridge stubs (to 418 m) and the parked aircraft (tails
	-- reach ~380 m). One lane, so the crew walk the apron edge rather than the stands.
	local airside = grid({ 405, 410 }, 24 * SPM, half - 20 * SPM, l.y, "crew", 0.5)
	return { landside, airside }
end

local zonesCache: { Zone }? = nil
function Crowd.zones(): { Zone }
	if zonesCache then
		return zonesCache
	end
	local zs: { Zone } = {}
	for _, c in WorldGen.cities do
		table.insert(zs, { id = c.id, kind = "city", x = c.x, z = c.z, y = c.base, reach = c.radius + Crowd.PITCH, graphs = { Crowd.cityGraph(c) } })
	end
	for _, id in Airports.order do
		local l = Airports.layout(id)
		local x, z = Airports.fromRunway(l, 0, l.side * 460 * SPM)
		table.insert(zs, { id = id, kind = "airport", x = x, z = z, y = l.y, reach = l.terminalHalfLen + 200, graphs = Crowd.airportGraphs(id) })
	end
	zonesCache = zs
	return zs
end

-- Walkers ------------------------------------------------------------------------------
export type Walker = {
	graph: Graph,
	from: number,
	to: number,
	t: number, -- 0..1 along the edge
	len: number,
	speed: number, -- this walker's normal pace
	wait: number, -- seconds left standing still
	fleeing: number, -- seconds left running away
	phase: number, -- stride phase (radians)
	seed: number,
	look: number, -- picks clothes and props; stable while the walker exists
	-- output, refreshed by step
	x: number, y: number, z: number, yaw: number, moving: boolean, running: boolean,
}

local function rng(w: Walker): number
	-- small LCG; good enough for picking turns
	w.seed = (w.seed * 1103515245 + 12345) % 2147483648
	return w.seed / 2147483648
end

local function edgeLen(g: Graph, a: number, b: number): number
	local na, nb = g.nodes[a], g.nodes[b]
	return math.max(0.01, math.sqrt((nb.x - na.x) ^ 2 + (nb.z - na.z) ^ 2))
end

function Crowd.place(w: Walker)
	local g = w.graph
	local a, b = g.nodes[w.from], g.nodes[w.to]
	local t = w.t
	local y = a.y + (b.y - a.y) * t
	if a.block ~= b.block then
		-- step down off the kerb onto the street and back up (plots sit 1 stud above it)
		y -= math.clamp(math.min(t, 1 - t) * 12, 0, 1)
	end
	w.x = a.x + (b.x - a.x) * t
	w.z = a.z + (b.z - a.z) * t
	w.y = y
	-- yaw: Roblox heading of the walking direction (look vector = (-sin yaw, 0, -cos yaw))
	w.yaw = math.atan2(-(b.x - a.x), -(b.z - a.z))
end

function Crowd.newWalker(g: Graph, node: number, seed: number): Walker
	local w: any = {
		graph = g, from = node, to = node, t = 0, len = 1, wait = 0, fleeing = 0, phase = 0,
		seed = math.floor(seed) % 2147483647 + 1, x = 0, y = 0, z = 0, yaw = 0, moving = false, running = false,
	}
	w.look = rng(w)
	w.speed = Crowd.WALK_SPEED * (0.8 + 0.4 * rng(w))
	local nb = g.adj[node]
	w.to = if #nb > 0 then nb[1 + math.floor(rng(w) * #nb)] else node
	w.len = edgeLen(g, w.from, w.to)
	w.t = rng(w)
	if rng(w) < 0.25 then
		w.wait = rng(w) * 4
	end
	Crowd.place(w)
	return w
end

-- A moving aircraft (or anything else people should get away from). `y` is optional:
-- with it, people far below (a jet passing overhead) carry on walking.
export type Danger = { x: number, y: number?, z: number, r: number }

local function nearestDanger(w: Walker, dangers: { Danger }?): Danger?
	if not dangers then
		return nil
	end
	local best, bestD = nil, math.huge
	for _, d in dangers do
		local dd = math.sqrt((w.x - d.x) ^ 2 + (w.z - d.z) ^ 2)
		local above = if d.y then d.y - w.y else 0
		if dd < d.r and dd < bestD and above < 150 then
			best, bestD = d, dd
		end
	end
	return best
end

-- Pick the next node after arriving at w.to.
local function chooseNext(w: Walker, danger: Danger?)
	local g = w.graph
	local at = w.to
	local nb = g.adj[at]
	local nextNode = w.from
	if #nb > 0 then
		if danger then
			local best = -math.huge
			for _, k in nb do
				local n = g.nodes[k]
				local d = (n.x - danger.x) ^ 2 + (n.z - danger.z) ^ 2
				if d > best then
					best, nextNode = d, k
				end
			end
		else
			-- mostly keep going; only turn back at a dead end
			local options = {}
			for _, k in nb do
				if k ~= w.from or #nb == 1 then
					table.insert(options, k)
				end
			end
			nextNode = options[1 + math.floor(rng(w) * #options)]
		end
	end
	w.from, w.to, w.t = at, nextNode, 0
	w.len = edgeLen(g, w.from, w.to)
	if not danger and rng(w) < 0.12 then
		w.wait = 1 + rng(w) * 5 -- stop to look at a phone, wait for a lift...
	end
end

function Crowd.step(w: Walker, dt: number, dangers: { Danger }?)
	local danger = nearestDanger(w, dangers)
	if danger then
		if w.fleeing <= 0 then
			-- turn round if walking on would take them toward the danger
			local g = w.graph
			local a, b = g.nodes[w.from], g.nodes[w.to]
			if (b.x - a.x) * (danger.x - w.x) + (b.z - a.z) * (danger.z - w.z) > 0 then
				w.from, w.to, w.t = w.to, w.from, 1 - w.t
			end
		end
		w.fleeing = 3
		w.wait = 0
	end
	if w.wait > 0 then
		w.wait -= dt
		w.moving, w.running = false, false
		w.phase = 0
		Crowd.place(w)
		return
	end
	local running = w.fleeing > 0
	w.fleeing = math.max(0, w.fleeing - dt)
	local speed = if running then Crowd.RUN_SPEED else w.speed
	local dist = speed * dt
	w.phase = (w.phase + dist / Crowd.STRIDE * math.pi) % (math.pi * 2)
	local guard = 0
	while dist > 0 and guard < 8 do
		guard += 1
		local left = (1 - w.t) * w.len
		if dist < left then
			w.t += dist / w.len
			dist = 0
		else
			dist -= left
			chooseNext(w, danger)
			if w.wait > 0 then
				break
			end
		end
	end
	w.moving, w.running = true, running
	Crowd.place(w)
end

-- Manager --------------------------------------------------------------------------------
-- Keeps up to MAX_WALKERS near the camera. `update` returns the live walkers; the
-- same Walker table stays alive while it is shown, so the client can keep a rig per walker.
export type Manager = { walkers: { Walker }, serial: number, scanTimer: number }

function Crowd.newManager(): Manager
	return { walkers = {}, serial = 0, scanTimer = 0 }
end

-- Graph nodes within SPAWN_RADIUS of (x, z), skipping places the camera is high above.
-- citiesReady = false leaves the towns empty (the server builds them after the airports).
-- zoneReady(zone), when given, can hold back a zone whose buildings are not there yet (a
-- world region the server has not built).
function Crowd.nearbyNodes(camX: number, camY: number, camZ: number, citiesReady: boolean?, zoneReady: ((any) -> boolean)?): { { graph: Graph, node: number } }
	local out = {}
	local r = Crowd.SPAWN_RADIUS
	for _, zone in Crowd.zones() do
		local dz = math.sqrt((camX - zone.x) ^ 2 + (camZ - zone.z) ^ 2)
		if dz < zone.reach + r and camY - zone.y < Crowd.MAX_HEIGHT and (citiesReady ~= false or zone.kind ~= "city") and (zoneReady == nil or zoneReady(zone)) then
			for _, g in zone.graphs do
				for k, n in g.nodes do
					if (n.x - camX) ^ 2 + (n.z - camZ) ^ 2 < r * r then
						table.insert(out, { graph = g, node = k })
					end
				end
			end
		end
	end
	return out
end

local function hasNearby(w: Walker, camX: number, camY: number, camZ: number): boolean
	return (w.x - camX) ^ 2 + (w.z - camZ) ^ 2 < Crowd.DESPAWN_RADIUS ^ 2 and camY - w.y < Crowd.MAX_HEIGHT
end

function Crowd.update(m: Manager, dt: number, camX: number, camY: number, camZ: number, dangers: { Danger }?, citiesReady: boolean?, zoneReady: ((any) -> boolean)?): { Walker }
	-- drop walkers that are far behind
	for k = #m.walkers, 1, -1 do
		if not hasNearby(m.walkers[k], camX, camY, camZ) then
			table.remove(m.walkers, k)
		end
	end
	-- top up a few times a second
	m.scanTimer -= dt
	if m.scanTimer <= 0 then
		m.scanTimer = 0.5
		local nodes = Crowd.nearbyNodes(camX, camY, camZ, citiesReady, zoneReady)
		if #nodes > 0 then
			local want = 0
			local perGraph: { [Graph]: number } = {}
			for _, e in nodes do
				perGraph[e.graph] = (perGraph[e.graph] or 0) + 1
			end
			for g, count in perGraph do
				want += count * g.density
			end
			want = math.min(Crowd.MAX_WALKERS, math.floor(want + 0.5))
			local add = math.min(want - #m.walkers, 6) -- a few per scan, so nothing hitches
			for _ = 1, add do
				m.serial += 1
				-- spread picks over the list with a hash, so they do not bunch up
				local pick = nodes[1 + (m.serial * 7919 + math.floor(camX) + math.floor(camZ)) % #nodes]
				table.insert(m.walkers, Crowd.newWalker(pick.graph, pick.node, m.serial * 48271 + pick.node))
			end
		end
	end
	for _, w in m.walkers do
		Crowd.step(w, dt, dangers)
	end
	return m.walkers
end

return Crowd
