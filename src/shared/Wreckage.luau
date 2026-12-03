--!strict
-- Wreckage: what a big airframe part turns into when a crash tears it apart.
--
-- The flying aircraft is built from fairly large primitives (wing panels a few metres
-- across, fuselage rings, smooth ellipsoid noses), which is what keeps it cheap to fly.
-- Torn off as they are they look like blocks. Real airframes are thin skins riveted onto
-- ribs, spars, frames and stringers, so when one breaks you see torn sheet metal with the
-- structure poking out. This module works out that structure for one part at the moment
-- it breaks, so the extra parts only exist in wreckage:
--
--   slab     (wing/tail panels: a wedge or a flat block)
--            irregular triangular skin shards (top and bottom skins on a thick panel),
--            with a couple of ribs and a length of spar between them.
--   shell    (fuselage rings and elliptical barrels, noses, pods: cylinders and
--            ellipsoids) curved skin plates with ragged ends, a broken frame ring,
--            stringers sticking out past the skin, and a floor beam in a wide body.
--
-- Every piece is slightly bent and twisted, some skin shards are "loose" (they fly off
-- on their own), and a few are missing altogether. Pure maths, no Roblox: input is the
-- part's shape and Size (studs, in the part's own frame); output is a list of blocks and
-- wedges in that same frame, as position + right/up/back axes, ready for
-- CFrame.fromMatrix. Deterministic for a given seed.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local TriMath = req("TriMath")

local Wreckage = {}

-- A small vector type with the operators TriMath needs, so this runs outside Roblox.
local Vec = {}
Vec.__index = function(v: any, k: string): any
	if k == "Magnitude" then
		return math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
	elseif k == "Unit" then
		local m = math.sqrt(v.X * v.X + v.Y * v.Y + v.Z * v.Z)
		if m < 1e-12 then
			return Vec.new(0, 0, 0)
		end
		return Vec.new(v.X / m, v.Y / m, v.Z / m)
	end
	return rawget(Vec, k)
end
function Vec.new(x: number, y: number, z: number): any
	return setmetatable({ X = x, Y = y, Z = z }, Vec :: any)
end
Vec.__add = function(a: any, b: any): any
	return Vec.new(a.X + b.X, a.Y + b.Y, a.Z + b.Z)
end
Vec.__sub = function(a: any, b: any): any
	return Vec.new(a.X - b.X, a.Y - b.Y, a.Z - b.Z)
end
Vec.__unm = function(a: any): any
	return Vec.new(-a.X, -a.Y, -a.Z)
end
Vec.__mul = function(a: any, b: any): any
	if type(a) == "number" then
		return Vec.new(b.X * a, b.Y * a, b.Z * a)
	end
	return Vec.new(a.X * b, a.Y * b, a.Z * b)
end
function Vec.Dot(a: any, b: any): number
	return a.X * b.X + a.Y * b.Y + a.Z * b.Z
end
function Vec.Cross(a: any, b: any): any
	return Vec.new(a.Y * b.Z - a.Z * b.Y, a.Z * b.X - a.X * b.Z, a.X * b.Y - a.Y * b.X)
end
Wreckage.Vec = Vec

export type Piece = {
	shape: string, -- "block" | "wedge"
	size: any, -- Vec, studs (X along right, Y along up, Z along back)
	pos: any, -- Vec, centre in the part's frame
	right: any,
	up: any,
	back: any,
	role: string, -- "skin" | "rib" | "spar" | "frame" | "stringer" | "beam"
	solid: boolean, -- collides (skins); structure inside is visual only
	loose: boolean, -- flies off on its own instead of staying with its chunk
}

export type Desc = {
	shape: string, -- "wedge" | "block" | "cylinder" | "ellipsoid"
	size: any, -- { X, Y, Z } studs; a cylinder runs along X
}

export type Opts = {
	seed: number?,
	studsPerMeter: number?, -- default 1/0.28
	maxPieces: number?, -- hard cap on pieces returned
	looseChance: number?, -- fraction of skin pieces that fly off alone
	missingChance: number?, -- fraction of skin pieces that are simply gone
	bendDeg: number?, -- biggest bend/twist of a piece
}

Wreckage.DEFAULTS = {
	maxPieces = 36,
	looseChance = 0.18,
	missingChance = 0.1,
	bendDeg = 14,
	minSizeM = 1.4, -- parts smaller than this (largest side) stay as they are
	slabRatio = 0.34, -- thinnest side under this x the middle side: a slab
	thickSlabM = 0.16, -- a slab at least this thick is a box: two skins and ribs
}

-- Deterministic random numbers (Park-Miller), so tests and replays agree.
local function rng(seed: number): (number?, number?) -> number
	local x = math.floor(math.abs(seed) * 7919 + 17) % 2147483646 + 1
	return function(a: number?, b: number?): number
		x = (x * 16807) % 2147483647
		local u = x / 2147483647
		return (a or 0) + ((b or 1) - (a or 0)) * u
	end
end

-- Rotate v about the unit axis k by angle a (Rodrigues).
local function rotate(v: any, k: any, a: number): any
	local c, s = math.cos(a), math.sin(a)
	return v * c + k:Cross(v) * s + k * (k:Dot(v) * (1 - c))
end

local function randomUnit(r: (number?, number?) -> number): any
	local v = Vec.new(r(-1, 1), r(-1, 1), r(-1, 1))
	if v.Magnitude < 1e-3 then
		return Vec.new(0, 1, 0)
	end
	return v.Unit
end

-- Bend a piece about a random axis through its centre and nudge it along `push`.
local function bend(p: Piece, r: (number?, number?) -> number, maxDeg: number, push: any?, pushAmt: number?)
	local k = randomUnit(r)
	local a = math.rad(r(-maxDeg, maxDeg))
	p.right = rotate(p.right, k, a).Unit
	p.up = rotate(p.up, k, a).Unit
	p.back = p.right:Cross(p.up).Unit
	p.up = p.back:Cross(p.right).Unit
	if push and pushAmt then
		p.pos = p.pos + push * pushAmt
	end
end

local function block(pos: any, right: any, up: any, size: any, role: string, solid: boolean): Piece
	local rt = right.Unit
	local bk = rt:Cross(up).Unit
	local u = bk:Cross(rt).Unit
	return { shape = "block", size = size, pos = pos, right = rt, up = u, back = bk, role = role, solid = solid, loose = false }
end

-- A triangle of sheet (thickness t) as up to two wedges.
local function triangle(out: { Piece }, a: any, b: any, c: any, t: number, role: string, solid: boolean): { Piece }
	local made = {}
	local sol = TriMath.solve(a, b, c)
	if not sol then
		return made
	end
	for _, w in sol do
		if w.height > 0.05 and w.length > 0.05 then
			local p: Piece = {
				shape = "wedge", size = Vec.new(t, w.height, w.length), pos = w.pos,
				right = w.right, up = w.up, back = w.back, role = role, solid = solid, loose = false,
			}
			table.insert(made, p)
			table.insert(out, p)
		end
	end
	return made
end

-- Split triangle abc into irregular shards around a jittered inner point: 3 for a small
-- triangle, 6 (through jittered edge points) for a big one.
local function shardTriangles(a: any, b: any, c: any, cell: number, r: (number?, number?) -> number): { { any } }
	local area = (b - a):Cross(c - a).Magnitude / 2
	local wa, wb = r(0.2, 0.5), r(0.2, 0.5)
	local wc = 1 - wa - wb
	local P = a * wa + b * wb + c * wc
	if area < cell * cell * 0.9 then
		return { { a, b, P }, { b, c, P }, { c, a, P } }
	end
	local function edgePt(x: any, y: any): any
		local t = r(0.35, 0.65)
		return x + (y - x) * t
	end
	local ab, bc, ca = edgePt(a, b), edgePt(b, c), edgePt(c, a)
	return {
		{ a, ab, P }, { ab, b, P }, { b, bc, P }, { bc, c, P }, { c, ca, P }, { ca, a, P },
	}
end

-- Where the line through `o` along `d` crosses the polygon (convex, in a plane): the
-- parameter range [t0, t1], or nil.
local function clipLine(poly: { any }, o: any, d: any, nrm: any): (number?, number?)
	local t0, t1 = -math.huge, math.huge
	local n = #poly
	-- winding: inward normals of each edge in the plane
	local centroid = Vec.new(0, 0, 0)
	for _, v in poly do
		centroid = centroid + v
	end
	centroid = centroid * (1 / n)
	for i = 1, n do
		local a, b = poly[i], poly[i % n + 1]
		local edge = b - a
		local inward = nrm:Cross(edge)
		if inward:Dot(centroid - a) < 0 then
			inward = -inward
		end
		local denom = inward:Dot(d)
		local num = inward:Dot(o - a)
		if math.abs(denom) < 1e-9 then
			if num < 0 then
				return nil, nil
			end
		else
			local t = -num / denom
			if denom > 0 then
				t0 = math.max(t0, t)
			else
				t1 = math.min(t1, t)
			end
		end
	end
	if t1 - t0 < 1e-3 then
		return nil, nil
	end
	return t0, t1
end

-- Slab: a flat panel (polygon `poly` on the mid-plane, normal `nrm`, thickness `T`).
local function slab(poly: { any }, nrm: any, T: number, spm: number, o: any, r: (number?, number?) -> number): { Piece }
	local out: { Piece } = {}
	local thick = T >= Wreckage.DEFAULTS.thickSlabM * spm
	local skinT = if thick then math.clamp(T * 0.14, 0.05 * spm, 0.1 * spm) else T
	local cell = 1.3 * spm
	-- triangulate the outline (a fan; the outlines are triangles and quads)
	local tris = {}
	for i = 2, #poly - 1 do
		table.insert(tris, { poly[1], poly[i], poly[i + 1] })
	end
	local layers = if thick then { 1, -1 } else { 0 }
	for _, side in layers do
		local off = nrm * (side * (T / 2 - skinT / 2))
		for _, tri in tris do
			for _, s in shardTriangles(tri[1], tri[2], tri[3], cell, r) do
				if r() < o.missingChance * (if side < 0 then 0.5 else 1) then
					continue
				end
				-- shrink a little toward its own centre: torn shards don't tile perfectly
				local c = (s[1] + s[2] + s[3]) * (1 / 3)
				local k = r(0.86, 0.97)
				local a, b, cc = c + (s[1] - c) * k + off, c + (s[2] - c) * k + off, c + (s[3] - c) * k + off
				local made = triangle(out, a, b, cc, skinT, "skin", true)
				local loose = r() < o.looseChance
				local axis = randomUnit(r)
				local ang = math.rad(r(-o.bendDeg, o.bendDeg))
				local push = r(-0.25, 0.25) * spm * 0.5
				for _, p in made do
					-- the two wedges of a shard bend together about the shard's centre
					local rel = p.pos - (c + off)
					p.pos = (c + off) + rotate(rel, axis, ang) + nrm * push
					p.right = rotate(p.right, axis, ang).Unit
					p.up = rotate(p.up, axis, ang).Unit
					p.back = rotate(p.back, axis, ang).Unit
					p.loose = loose
				end
			end
		end
	end
	if thick then
		-- span direction: along the longest edge; ribs run across it, the spar along it
		local best, d = -1, Vec.new(1, 0, 0)
		for i = 1, #poly do
			local e = poly[i % #poly + 1] - poly[i]
			if e.Magnitude > best then
				best, d = e.Magnitude, e.Unit
			end
		end
		local across = nrm:Cross(d).Unit
		-- extent along d
		local lo, hi = math.huge, -math.huge
		local base = poly[1]
		for _, v in poly do
			local s = (v - base):Dot(d)
			lo, hi = math.min(lo, s), math.max(hi, s)
		end
		local ribT = 0.05 * spm
		local webH = T - 2 * skinT
		for _, f in { r(0.2, 0.4), r(0.6, 0.8) } do
			local o0 = base + d * (lo + (hi - lo) * f)
			local t0, t1 = clipLine(poly, o0, across, nrm)
			if t0 and t1 and webH > 0.05 then
				local len = (t1 - t0) * r(0.75, 0.95)
				local mid = o0 + across * ((t0 + t1) / 2 + r(-0.05, 0.05) * (t1 - t0))
				local p = block(mid, across, nrm, Vec.new(len, webH, ribT), "rib", false)
				bend(p, r, o.bendDeg * 0.6)
				table.insert(out, p)
			end
		end
		-- a spar a third of the way across
		local alo, ahi = math.huge, -math.huge
		for _, v in poly do
			local s = (v - base):Dot(across)
			alo, ahi = math.min(alo, s), math.max(ahi, s)
		end
		local s0 = base + across * (alo + (ahi - alo) * r(0.25, 0.4))
		local t0, t1 = clipLine(poly, s0, d, nrm)
		if t0 and t1 and webH > 0.05 then
			-- a torn spar: shorter than the panel, broken off at one end
			local len = (t1 - t0) * r(0.6, 1.05)
			local mid = s0 + d * ((t0 + t1) / 2 + r(-0.1, 0.1) * (t1 - t0))
			local p = block(mid, d, nrm, Vec.new(len, webH * 0.95, 0.08 * spm), "spar", false)
			bend(p, r, o.bendDeg * 0.4)
			table.insert(out, p)
		end
	end
	return out
end

-- Shell: a body of revolution along local `ax` (unit), half length `A`, cross-section
-- semi-axes (rb along `bx`, rc along `cx`), radius factor prof(t) for t in [-1, 1].
local function shell(ax: any, bx: any, cx: any, A: number, rb: number, rc: number, prof: (number) -> number, tMax: number, bands: number, spm: number, o: any, r: (number?, number?) -> number): { Piece }
	local out: { Piece } = {}
	local skinT = math.clamp(math.min(rb, rc) * 0.07, 0.05 * spm, 0.1 * spm)
	local perim = math.pi * (rb + rc)
	local n = math.clamp(math.floor(perim / (1.4 * spm) + 0.5), 6, 12)
	local function surf(t: number, th: number, inset: number): any
		local f = prof(t)
		local b, c = math.max(0.01, rb * f - inset), math.max(0.01, rc * f - inset)
		return ax * (A * t) + bx * (b * math.cos(th)) + cx * (c * math.sin(th))
	end
	local phase = r(0, 2 * math.pi / n)
	for bi = 1, bands do
		local ta = -tMax + 2 * tMax * (bi - 1) / bands
		local tb = -tMax + 2 * tMax * bi / bands
		for i = 1, n do
			if r() < o.missingChance then
				continue
			end
			local th0 = phase + (i - 1) * 2 * math.pi / n
			local th1 = phase + i * 2 * math.pi / n
			-- ragged ends: each plate is torn short at one end or the other
			local t0 = ta + (tb - ta) * (if r() < 0.5 then r(0, 0.3) else 0)
			local t1 = tb - (tb - ta) * (if r() < 0.5 then r(0, 0.3) else 0)
			local thm = (th0 + th1) / 2
			local inset = skinT / 2
			local front, rear = surf(t0, thm, inset), surf(t1, thm, inset)
			local lft, rgt = surf((t0 + t1) / 2, th0, inset), surf((t0 + t1) / 2, th1, inset)
			local along = rear - front
			local tang = rgt - lft
			local len = along.Magnitude * 1.02
			local w = tang.Magnitude * 1.04
			if len < 0.1 or w < 0.1 then
				continue
			end
			local centre = (front + rear + lft + rgt) * 0.25
			local outward = along:Cross(tang).Unit
			-- (along x tang) can point in or out depending on the axes' handedness
			local radial = centre - ax * centre:Dot(ax)
			if outward:Dot(radial) < 0 then
				outward = -outward
			end
			local p = block(centre, along, outward, Vec.new(len, skinT, w), "skin", true)
			bend(p, r, o.bendDeg, outward, r(-0.3, 0.15) * spm)
			p.loose = r() < o.looseChance
			table.insert(out, p)
		end
	end
	-- a frame ring at a random station, broken: about two segments in three survive
	local tf = r(-0.35, 0.35) * tMax
	local depth = math.clamp(math.min(rb, rc) * 0.08, 0.06 * spm, 0.14 * spm)
	for i = 1, n do
		if r() < 0.35 then
			continue
		end
		local th0 = phase + (i - 1) * 2 * math.pi / n
		local th1 = phase + i * 2 * math.pi / n
		local a, b = surf(tf, th0, skinT + depth / 2), surf(tf, th1, skinT + depth / 2)
		local tang = b - a
		local mid = (a + b) * 0.5
		local radial = mid - ax * mid:Dot(ax)
		if radial.Magnitude < 1e-3 then
			continue
		end
		local p = block(mid, tang, radial.Unit, Vec.new(tang.Magnitude * 0.98, depth, 0.05 * spm), "frame", false)
		bend(p, r, o.bendDeg * 0.5)
		table.insert(out, p)
	end
	-- stringers run along the body and stick out past the torn skin
	for _ = 1, math.clamp(math.floor(n / 3), 2, 4) do
		local th = r(0, 2 * math.pi)
		local ta, tb = -tMax * r(0.7, 1.1), tMax * r(0.7, 1.1)
		local a, b = surf(math.clamp(ta, -1, 1), th, skinT + 0.04 * spm), surf(math.clamp(tb, -1, 1), th, skinT + 0.04 * spm)
		local along = b - a
		if along.Magnitude < 0.2 then
			continue
		end
		local mid = (a + b) * 0.5
		local radial = mid - ax * mid:Dot(ax)
		local up = if radial.Magnitude > 1e-3 then radial.Unit else bx
		local p = block(mid, along, up, Vec.new(along.Magnitude * r(1.0, 1.15), 0.07 * spm, 0.07 * spm), "stringer", false)
		bend(p, r, o.bendDeg * 0.7)
		table.insert(out, p)
	end
	-- a wide body has a floor: one cross beam, cracked
	if math.min(rb, rc) > 1.0 * spm then
		local f = prof(tf)
		local y = -0.32
		local half = rc * f * math.sqrt(1 - y * y) * 0.95
		local mid = ax * (A * tf * 0.5) + bx * (rb * f * y)
		local p = block(mid, cx, bx, Vec.new(2 * half * r(0.6, 0.95), 0.12 * spm, 0.1 * spm), "beam", false)
		bend(p, r, o.bendDeg * 0.5)
		table.insert(out, p)
	end
	return out
end

-- Should this part be broken up at all? (Size in studs.)
function Wreckage.worthIt(size: any, studsPerMeter: number?): boolean
	local spm = studsPerMeter or 1 / 0.28
	return math.max(size.X, size.Y, size.Z) >= Wreckage.DEFAULTS.minSizeM * spm
end

local AXES = { Vec.new(1, 0, 0), Vec.new(0, 1, 0), Vec.new(0, 0, 1) }

-- The pieces a part of this shape and size breaks into (see the header).
function Wreckage.fracture(desc: Desc, opts: Opts?): { Piece }
	local o: any = {}
	for k, v in Wreckage.DEFAULTS do
		o[k] = v
	end
	for k, v in (opts or {}) :: any do
		o[k] = v
	end
	local spm = o.studsPerMeter or 1 / 0.28
	local r = rng(o.seed or 1)
	local sz = desc.size
	local X, Y, Z = sz.X, sz.Y, sz.Z
	local out: { Piece }
	if desc.shape == "wedge" then
		-- WedgePart: the slope runs from the top back edge to the bottom front edge
		local a = Vec.new(0, -Y / 2, -Z / 2)
		local b = Vec.new(0, -Y / 2, Z / 2)
		local c = Vec.new(0, Y / 2, Z / 2)
		out = slab({ a, b, c }, AXES[1], X, spm, o, r)
	elseif desc.shape == "cylinder" then
		out = shell(AXES[1], AXES[2], AXES[3], X / 2, Y / 2, Z / 2, function(_t: number): number
			return 1
		end, 1, if X > 2.4 * spm then 2 else 1, spm, o, r)
	elseif desc.shape == "ellipsoid" then
		-- long axis first
		local dims = { X, Y, Z }
		local li = 1
		for i = 2, 3 do
			if dims[i] > dims[li] then
				li = i
			end
		end
		local bi, ci = li % 3 + 1, (li + 1) % 3 + 1
		out = shell(AXES[li], AXES[bi], AXES[ci], dims[li] / 2, dims[bi] / 2, dims[ci] / 2, function(t: number): number
			return math.sqrt(math.max(0.02, 1 - t * t))
		end, 0.9, 3, spm, o, r)
	else -- block
		local dims = { X, Y, Z }
		local order = { 1, 2, 3 }
		table.sort(order, function(i: number, j: number): boolean
			return dims[i] < dims[j]
		end)
		local ti, mi = order[1], order[2]
		if dims[ti] < dims[mi] * o.slabRatio then
			local nrm = AXES[ti]
			local e1, e2 = AXES[order[2]], AXES[order[3]]
			local h1, h2 = dims[order[2]] / 2, dims[order[3]] / 2
			local poly = { e1 * -h1 + e2 * -h2, e1 * h1 + e2 * -h2, e1 * h1 + e2 * h2, e1 * -h1 + e2 * h2 }
			out = slab(poly, nrm, dims[ti], spm, o, r)
		else
			-- a chunky block (a box section): a shell around its longest axis
			local li = order[3]
			local bi, ci = li % 3 + 1, (li + 1) % 3 + 1
			out = shell(AXES[li], AXES[bi], AXES[ci], dims[li] / 2, dims[bi] / 2 * 1.12, dims[ci] / 2 * 1.12, function(_t: number): number
				return 1
			end, 1, if dims[li] > 2.4 * spm then 2 else 1, spm, o, r)
		end
	end
	-- cap the total: the structure (a handful of ribs, frames and stringers) always shows,
	-- then as many skin pieces as fit, outer skin first
	if #out > o.maxPieces then
		local skins, rest = {}, {}
		for _, p in out do
			table.insert(if p.role == "skin" then skins else rest, p)
		end
		out = {}
		for _, p in rest do
			if #out < math.max(3, math.floor(o.maxPieces / 3)) then
				table.insert(out, p)
			end
		end
		for _, p in skins do
			if #out < o.maxPieces then
				table.insert(out, p)
			end
		end
	end
	-- keep at least one solid piece in place, so the chunk has something to land on
	local anchored = false
	for _, p in out do
		if p.solid and not p.loose then
			anchored = true
			break
		end
	end
	if not anchored then
		for _, p in out do
			if p.solid then
				p.loose = false
				break
			end
		end
	end
	return out
end

return Wreckage
