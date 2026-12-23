--!strict
-- Crash physics: the engine-independent half of the "soft-body feel" system.
--
-- Roblox has no soft bodies, so crashes are faked with three tricks that stack:
--   1. Crumpling: parts near the contact point are pushed inward along the impact
--      direction and twisted a little, scaled by impact energy (dents that accumulate).
--   2. Break points: components can lose a *section* (outer wing, a stabiliser tip, the
--      top of the fin) before the whole component lets go. Planes in body space decide
--      which parts belong to the torn-off section, so any builder's parts work.
--   3. Secondary breakup: torn-off debris keeps its momentum and splits again when it
--      hits something hard enough, down to a per-piece integrity budget.
--
-- Everything is data-driven. Each component gets a profile from its *kind*
-- (wing/engine/fuselage/tail/gear, inferred from its name like Damage.wearKind), merged
-- with an optional `crash = { ... }` table on the component config. New aircraft plug in
-- with no code changes: name components LeftWing/RightWing/HorizontalStab/VerticalStab,
-- give `geometry.wing/hstab/vstab` like Meridian 200, or list `crash.sections` by hand.
--
-- Body axes and SI units as everywhere else (x right, y up, z aft, metres).

local Crash = {}

export type Vec = { number } -- { x, y, z }

export type Section = {
	id: string,
	normal: Vec, -- unit vector in body axes pointing *into* the section
	offset: number, -- the plane: dot(p, normal) = offset
	lost: number, -- fraction of the component's lift/mass lost with the section (0..1)
	within: string?, -- id of a bigger section this one lies inside (a wingtip inside the outer wing)
}

export type Profile = {
	kind: string,
	dentThreshold: number, -- local dv (m/s) where dents start
	dentScale: number, -- m/s for the dent to reach ~63% of maxDent
	maxDent: number, -- metres, deepest single dent
	maxTotalDent: number, -- metres, cap on accumulated dent per part
	dentRadius: number, -- metres, falloff radius around the contact point
	maxTwistDeg: number, -- crumple twist at the contact point
	maxParts: number, -- parts moved per dent (performance cap)
	sectionBreakDv: number, -- local dv (m/s) that tears off a section
	secondaryBreakDv: number, -- dv (m/s) at which a debris piece splits again
	integrity: number, -- how many more times a debris piece may split
	shards: number, -- client shard count at a hard hit (scaled by energy)
	sparkScale: number,
	holeDv: number, -- local dv (m/s) where a hit punches a hole in the skin
	maxHoleRadius: number, -- metres, biggest single hole
	maxHoles: number, -- holes per component (performance cap)
	maxChunks: number, -- pieces this component shatters into in a fast crash
	sections: { Section },
}

local DEFAULTS: { [string]: any } = {
	wing = {
		dentThreshold = 5, dentScale = 12, maxDent = 0.8, maxTotalDent = 1.6, dentRadius = 4.5,
		maxTwistDeg = 10, maxParts = 8, sectionBreakDv = 13, secondaryBreakDv = 11, integrity = 2,
		shards = 8, sparkScale = 1.0, holeDv = 9, maxHoleRadius = 0.9, maxHoles = 6, maxChunks = 14,
	},
	engine = {
		dentThreshold = 3, dentScale = 10, maxDent = 0.6, maxTotalDent = 1.1, dentRadius = 2.2,
		maxTwistDeg = 14, maxParts = 6, sectionBreakDv = math.huge, secondaryBreakDv = 9, integrity = 1,
		shards = 6, sparkScale = 1.4, holeDv = 8, maxHoleRadius = 0.6, maxHoles = 3, maxChunks = 6,
	},
	fuselage = {
		dentThreshold = 6, dentScale = 14, maxDent = 1.2, maxTotalDent = 2.2, dentRadius = 5,
		maxTwistDeg = 6, maxParts = 10, sectionBreakDv = 24, secondaryBreakDv = 13, integrity = 3,
		shards = 10, sparkScale = 1.2, holeDv = 10, maxHoleRadius = 1.2, maxHoles = 8, maxChunks = 14,
	},
	tail = {
		dentThreshold = 4, dentScale = 10, maxDent = 0.5, maxTotalDent = 1.0, dentRadius = 2.5,
		maxTwistDeg = 12, maxParts = 6, sectionBreakDv = 10, secondaryBreakDv = 9, integrity = 1,
		shards = 5, sparkScale = 0.8, holeDv = 8, maxHoleRadius = 0.6, maxHoles = 4, maxChunks = 7,
	},
	gear = {
		dentThreshold = 4, dentScale = 8, maxDent = 0.45, maxTotalDent = 0.8, dentRadius = 1.6,
		maxTwistDeg = 18, maxParts = 4, sectionBreakDv = math.huge, secondaryBreakDv = 8, integrity = 1,
		shards = 4, sparkScale = 1.5, holeDv = math.huge, maxHoleRadius = 0, maxHoles = 0, maxChunks = 3,
	},
}
Crash.DEFAULTS = DEFAULTS

-- Same name rules as Damage.wearKind, duplicated so this module has no requires.
function Crash.kind(name: string): string
	-- Gear first: "LeftWingGear" is landing gear, not a wing.
	if string.find(name, "Gear") then
		return "gear"
	elseif string.find(name, "Engine") or string.find(name, "Prop") then
		return "engine"
	elseif string.find(name, "Wing") then
		return "wing"
	elseif string.find(name, "Stab") or string.find(name, "Fin") or string.find(name, "Tail") then
		return "tail"
	end
	return "fuselage"
end

local function sideOf(name: string, compCfg: any): number
	if string.find(name, "Left") then
		return -1
	elseif string.find(name, "Right") then
		return 1
	end
	local ref = compCfg and compCfg.ref
	if ref and ref[1] ~= 0 then
		return if ref[1] < 0 then -1 else 1
	end
	return 0
end

-- Break planes derived from the parametric geometry (if the aircraft has it).
local WING_BREAK_AT = 0.55 -- fraction of semispan
local WING_TIP_AT = 0.82 -- the wingtip (winglet, outer aileron) can go on its own first
local STAB_BREAK_AT = 0.5
local FIN_BREAK_AT = 0.55
local NOSE_LOST = 0.08 -- radome / nose cone
local TAILCONE_LOST = 0.12
local CHILD_CLEARANCE = 2.5 -- metres a break plane keeps clear of a child component

function Crash.deriveSections(cfg: any, name: string): { Section }
	local geo = cfg.geometry
	local kind = Crash.kind(name)
	local compCfg = cfg.components and cfg.components[name]
	local out: { Section } = {}
	if not geo then
		return out
	end
	if kind == "wing" and geo.wing then
		local s = sideOf(name, compCfg)
		if s ~= 0 then
			local w = geo.wing
			table.insert(out, {
				id = "Outer", normal = { s, 0, 0 },
				offset = w.rootLE[1] + w.span * WING_BREAK_AT, lost = 1 - WING_BREAK_AT * 0.85,
				-- may slide outboard past an outer engine, up to here (the wing end)
				maxOffset = w.rootLE[1] + w.span * 0.85, endOffset = w.rootLE[1] + w.span,
			})
			-- (listed second: the outer wing stays the first break point everywhere)
			table.insert(out, {
				id = "Tip", normal = { s, 0, 0 }, within = "Outer",
				offset = w.rootLE[1] + w.span * WING_TIP_AT, lost = (1 - WING_TIP_AT) * 0.85,
				maxOffset = w.rootLE[1] + w.span * 0.93, endOffset = w.rootLE[1] + w.span,
			})
		end
	elseif kind == "fuselage" and name == "ForwardFuselage" and geo.fuselage and geo.fuselage.noseZ then
		-- The nose cone (radome) ahead of the cockpit. Never the cockpit itself: the plane
		-- stays a metre ahead of the pilot's eye, and short noses get no break point.
		local f = geo.fuselage
		local eye = cfg.cameras and cfg.cameras.cockpit
		local cut = f.noseZ + (f.cabinStartZ - f.noseZ) * 0.45
		if eye then
			cut = math.min(cut, eye[3] - 1.0)
		end
		if cut > f.noseZ + 0.6 then
			table.insert(out, { id = "Nose", normal = { 0, 0, -1 }, offset = -cut, lost = NOSE_LOST })
		end
	elseif kind == "fuselage" and name == "AftFuselage" and geo.fuselage and geo.fuselage.tailEndZ and not geo.heli then
		-- The tail cone behind the tail surfaces (APU, tail light).
		local f = geo.fuselage
		local cut = f.tailEndZ - (f.tailEndZ - f.cabinEndZ) * 0.3
		if geo.vstab then
			cut = math.max(cut, geo.vstab.rootLE[3] + geo.vstab.rootChord * 0.9)
		end
		if geo.hstab then
			cut = math.max(cut, geo.hstab.rootLE[3] + geo.hstab.rootChord * 0.9)
		end
		if cut < f.tailEndZ - 0.8 then
			table.insert(out, { id = "TailCone", normal = { 0, 0, 1 }, offset = cut, lost = TAILCONE_LOST })
		end
	elseif kind == "tail" and (string.find(name, "Horizontal") or string.find(name, "HStab")) and geo.hstab then
		local h = geo.hstab
		local at = h.rootLE[1] + h.span * STAB_BREAK_AT
		table.insert(out, { id = "LeftTip", normal = { -1, 0, 0 }, offset = at, lost = 0.25 })
		table.insert(out, { id = "RightTip", normal = { 1, 0, 0 }, offset = at, lost = 0.25 })
	elseif kind == "tail" and (string.find(name, "Vertical") or string.find(name, "Fin")) and geo.vstab then
		local v = geo.vstab
		table.insert(out, { id = "Top", normal = { 0, 1, 0 }, offset = v.rootLE[2] + v.height * FIN_BREAK_AT, lost = 0.4 })
	end
	return out
end

local function normalized(v: Vec): Vec
	local m = math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
	if m < 1e-9 then
		return { 0, 0, 0 }
	end
	return { v[1] / m, v[2] / m, v[3] / m }
end

-- How strong airframes are in a crash, for every aircraft. The aircraft files give each
-- component the impact speeds (m/s of local velocity change) where it starts to get hurt
-- and where one hit destroys it; these scale them down so crashes break planes the way
-- they should.
Crash.STRENGTH = {
	threshold = 0.85, -- x impactThreshold: bumps below this still do nothing
	destroy = 0.6, -- x impactDestroy: parts break much sooner
	sectionBreak = 0.8, -- x the speed that tears off an outer wing, stabiliser tip or fin top
	assistWeight = 0.35, -- share of an assist mode's extra toughness kept in crashes
	wreckDv = 40, -- m/s: one hit this hard anywhere wrecks the whole airframe
	fireDv = 15, -- m/s: a hit this hard that breaks a part sets it on fire
	hardCrashDv = 28, -- m/s: a wreck this hard explodes (and digs a crater); softer ones burn
	-- Slow vs fast crashes. Below breakupDv a wing, tailplane or fuselage section whose
	-- health runs out stays on, dented, holed and bent (engines and gear can still shear
	-- off, as their mounts are built to). At or above it, parts tear off. A part that
	-- comes off at shatterDv or more breaks into many small pieces instead of one.
	breakupDv = 22,
	shatterDv = 34,
}

-- Easy and Free modes (Assist.toughness > 1) forgive hard landings fully, but only a
-- little of that applies to crashes: a real crash still breaks the plane.
function Crash.crashToughness(toughness: number?): number
	return 1 + math.max(0, (toughness or 1) - 1) * Crash.STRENGTH.assistWeight
end

-- What a component is built from (hangar materials) scales its profile. In `crash`:
--   toughness (x1 = aluminium): harder hits before it dents, holes or tears
--   softness (x1): how deep it dents
--   brittleness (0 metal .. 1 composite or wood): shallower dents, but it cracks into
--   more, smaller pieces, which split again more easily
local MATERIAL_KEYS = { toughness = true, softness = true, brittleness = true }

-- Profile for one component. `cfg.components[name].crash` overrides any field;
-- `crash.sections = false` disables break points, a list replaces the derived ones.
function Crash.profile(cfg: any, name: string, toughness: number?): Profile
	local compCfg = cfg.components and cfg.components[name] or {}
	local kind = Crash.kind(name)
	local base = DEFAULTS[kind]
	local over = compCfg.crash or {}
	local p: any = { kind = kind }
	for k, v in base do
		p[k] = v
	end
	for k, v in over do
		if k ~= "sections" and not MATERIAL_KEYS[k] then
			p[k] = v
		end
	end
	local tq = if type(over.toughness) == "number" then math.clamp(over.toughness, 0.2, 5) else 1
	local soft = if type(over.softness) == "number" then math.clamp(over.softness, 0.1, 3) else 1
	local brittle = if type(over.brittleness) == "number" then math.clamp(over.brittleness, 0, 1) else 0
	if tq ~= 1 or soft ~= 1 or brittle ~= 0 then
		p.dentThreshold *= tq
		p.sectionBreakDv *= tq
		p.secondaryBreakDv *= tq * (1 - 0.3 * brittle)
		p.holeDv *= tq
		p.maxDent *= soft
		p.maxTotalDent *= soft
		p.maxChunks = math.floor(p.maxChunks * (1 + brittle) + 0.5)
		p.shards = math.floor(p.shards * (1 + brittle) + 0.5)
		p.integrity += math.floor(brittle * 2 + 0.5)
	end
	if over.sections == false then
		p.sections = {}
	elseif type(over.sections) == "table" then
		p.sections = {}
		for _, s in over.sections do
			table.insert(p.sections, {
				id = s.id, normal = normalized(s.normal), offset = s.offset, lost = s.lost or 0.3, within = s.within,
			})
		end
	else
		-- Derived planes must not cut through a child component (a T-tail's stabiliser
		-- sits on top of the fin, so the fin can't lose its top on its own).
		p.sections = {}
		-- Wing planes slide outboard past an outer engine if there's room for a tip.
		for _, sec in Crash.deriveSections(cfg, name) do
			local s2: any = sec
			local furthest = -math.huge
			for _, other in cfg.components or {} do
				if other.parent == name and other.ref and Crash.inSection(sec, other.ref) then
					local n = sec.normal
					furthest = math.max(furthest, other.ref[1] * n[1] + other.ref[2] * n[2] + other.ref[3] * n[3])
				end
			end
			if furthest > -math.huge then
				local moved = furthest + CHILD_CLEARANCE
				if s2.maxOffset and moved <= s2.maxOffset then
					local span = s2.endOffset - sec.offset
					sec.lost *= (s2.endOffset - moved) / span
					sec.offset = moved
				else
					continue
				end
			end
			table.insert(p.sections, { id = sec.id, normal = sec.normal, offset = sec.offset, lost = sec.lost, within = sec.within })
		end
		-- A nested section whose container was dropped (a child in the way) stands alone.
		local ids: { [string]: boolean } = {}
		for _, sec in p.sections do
			ids[sec.id] = true
		end
		for _, sec in p.sections do
			if sec.within and not ids[sec.within] then
				sec.within = nil
			end
		end
	end
	-- Tear-offs come sooner (Crash.STRENGTH), unless the aircraft file sets its own.
	if over.sectionBreakDv == nil then
		p.sectionBreakDv *= Crash.STRENGTH.sectionBreak
	end
	-- Easy mode (toughness > 1) makes dents and tears need harder hits.
	local tough = toughness or 1
	if tough ~= 1 then
		p.dentThreshold *= tough
		p.sectionBreakDv *= tough
		p.secondaryBreakDv *= tough
		p.holeDv *= tough
	end
	return p :: Profile
end

-- Profiles for every component, cached per config table.
-- `toughness` is FlightModel's easy-mode multiplier (Assist.toughness); default 1.
local cache: { [any]: { [number]: { [string]: Profile } } } = setmetatable({}, { __mode = "k" }) :: any
function Crash.profiles(cfg: any, toughness: number?): { [string]: Profile }
	local tough = toughness or 1
	local byTough = cache[cfg]
	if not byTough then
		byTough = {}
		cache[cfg] = byTough
	end
	local c = byTough[tough]
	if c then
		return c
	end
	c = {}
	for name in cfg.components do
		c[name] = Crash.profile(cfg, name, tough)
	end
	byTough[tough] = c
	return c
end

function Crash.findSection(profile: Profile, id: string): Section?
	for _, s in profile.sections do
		if s.id == id then
			return s
		end
	end
	return nil
end

-- Kinetic energy (J) of a mass with velocity change dv. Used to scale effects.
function Crash.impactEnergy(massKg: number, dv: number): number
	return 0.5 * massKg * dv * dv
end

-- Depth of a single dent (m). Zero below the threshold, saturating at maxDent.
function Crash.dentDepth(profile: Profile, dv: number): number
	if dv ~= dv or dv <= profile.dentThreshold then
		return 0
	end
	return profile.maxDent * (1 - math.exp(-(dv - profile.dentThreshold) / profile.dentScale))
end

-- Deterministic small pseudo-random number in [-1, 1] from an integer seed.
local function hash(seed: number): number
	local x = math.floor(seed) % 2147483647
	x = (x * 16807) % 2147483647
	x = (x * 16807) % 2147483647
	return (x / 2147483647) * 2 - 1
end
Crash.hash = hash

export type CrumplePart = { id: any, pos: Vec, dent: number? }
export type CrumpleResult = { id: any, offset: Vec, twist: Vec, weight: number }

-- Which parts move and by how much for one dent.
--   parts:  { id, pos (body m), dent = accumulated dent so far }
--   point:  contact point (body m)
--   dir:    impact direction (body), the way the structure gets pushed
--   depth:  Crash.dentDepth(...)
-- Returns up to profile.maxParts results, nearest first. Offsets are in body metres and
-- never push a part past profile.maxTotalDent of accumulated dent.
function Crash.crumple(profile: Profile, parts: { CrumplePart }, point: Vec, dir: Vec, depth: number, seed: number?): { CrumpleResult }
	local out: { CrumpleResult } = {}
	if depth <= 0 then
		return out
	end
	local n = normalized(dir)
	if n[1] == 0 and n[2] == 0 and n[3] == 0 then
		-- No direction: push toward the centre of mass.
		n = normalized({ -point[1], -point[2], -point[3] })
	end
	local r = profile.dentRadius
	local cand: { { p: CrumplePart, d: number } } = {}
	for _, p in parts do
		local dx, dy, dz = p.pos[1] - point[1], p.pos[2] - point[2], p.pos[3] - point[3]
		local d = math.sqrt(dx * dx + dy * dy + dz * dz)
		if d < r then
			table.insert(cand, { p = p, d = d })
		end
	end
	table.sort(cand, function(a: { p: CrumplePart, d: number }, b: { p: CrumplePart, d: number }): boolean
		return a.d < b.d
	end)
	local s0 = seed or 1
	local maxTwist = math.rad(profile.maxTwistDeg)
	for i = 1, math.min(#cand, profile.maxParts) do
		local c = cand[i]
		local q = c.d / r
		local w = (1 - q * q) ^ 2 -- smooth falloff, 1 at the contact, 0 at the radius
		local already = c.p.dent or 0
		local amount = math.min(depth * w, math.max(0, profile.maxTotalDent - already))
		if amount <= 1e-4 then
			continue
		end
		local k = amount / math.max(depth, 1e-6) -- 0..1, how hard this part got hit
		local tw = maxTwist * k
		table.insert(out, {
			id = c.p.id,
			offset = { n[1] * amount, n[2] * amount, n[3] * amount },
			twist = { hash(s0 * 3 + i) * tw, hash(s0 * 5 + i * 7) * tw, hash(s0 * 11 + i * 13) * tw },
			weight = w,
		})
	end
	return out
end

-- True if body-space point `p` lies inside a section (beyond its plane, with margin).
function Crash.inSection(section: Section, p: Vec, margin: number?): boolean
	local n = section.normal
	return p[1] * n[1] + p[2] * n[2] + p[3] * n[3] > section.offset - (margin or 0)
end

-- Split part positions by a section plane. Returns (inside ids, remaining ids).
function Crash.partition(section: Section, parts: { CrumplePart }): ({ any }, { any })
	local inside, rest = {}, {}
	for _, p in parts do
		if Crash.inSection(section, p.pos) then
			table.insert(inside, p.id)
		else
			table.insert(rest, p.id)
		end
	end
	return inside, rest
end

-- Section (if any) that an impact at `point` with local dv should tear off.
-- `broken` is a set of section ids already gone.
-- When sections nest (a wingtip inside the outer wing), an ordinary tear takes the
-- smallest one the point is in, and a much harder hit (BIG_TEAR x the tear speed) the
-- biggest. A section inside one that's already gone can't go again.
local BIG_TEAR = 1.4
function Crash.sectionToBreak(profile: Profile, point: Vec?, dv: number, broken: { [string]: boolean }?): Section?
	if not point or dv ~= dv or dv < profile.sectionBreakDv then
		return nil
	end
	local big = dv >= profile.sectionBreakDv * BIG_TEAR
	local best: Section? = nil
	for _, s in profile.sections do
		if broken and (broken[s.id] or (s.within and broken[s.within])) then
			continue
		end
		if Crash.inSection(s, point, 0.5) then
			if not best or (if big then s.lost > best.lost else s.lost < best.lost) then
				best = s
			end
		end
	end
	return best
end

-- Plane for splitting a loose debris piece in two: across its longest extent, at the
-- median so both halves get parts. Positions are in any common frame (the server uses
-- the piece's own frame). Returns (normal, offset) or nil if it can't be split.
function Crash.splitPlane(parts: { CrumplePart }): (Vec?, number?)
	if #parts < 2 then
		return nil, nil
	end
	local lo = { math.huge, math.huge, math.huge }
	local hi = { -math.huge, -math.huge, -math.huge }
	for _, p in parts do
		for a = 1, 3 do
			lo[a] = math.min(lo[a], p.pos[a])
			hi[a] = math.max(hi[a], p.pos[a])
		end
	end
	local axis, best = 1, -1
	for a = 1, 3 do
		if hi[a] - lo[a] > best then
			axis, best = a, hi[a] - lo[a]
		end
	end
	if best < 1e-3 then
		return nil, nil
	end
	local vals = {}
	for _, p in parts do
		table.insert(vals, p.pos[axis])
	end
	table.sort(vals)
	local m = #vals // 2
	local offset = (vals[m] + vals[m + 1]) / 2
	if vals[m] == vals[m + 1] then
		offset = (lo[axis] + hi[axis]) / 2
	end
	local n = { 0, 0, 0 }
	n[axis] = 1
	return n, offset
end

-- Debris breakup bookkeeping. Returns true if the piece should split now, and spends
-- one unit of integrity. Pieces with fewer than two parts never split.
export type PieceState = { integrity: number, parts: number }
function Crash.secondaryBreak(profile: Profile, piece: PieceState, dv: number): boolean
	if dv ~= dv or piece.integrity <= 0 or piece.parts < 2 then
		return false
	end
	if dv < profile.secondaryBreakDv then
		return false
	end
	piece.integrity -= 1
	return true
end

-- Velocity a newly separated piece should keep (m/s, any consistent units): the
-- parent's velocity at that point (v + w x r) plus a small push away from the break.
function Crash.inheritVelocity(v: Vec, w: Vec, r: Vec, away: Vec, push: number): Vec
	local cx = w[2] * r[3] - w[3] * r[2]
	local cy = w[3] * r[1] - w[1] * r[3]
	local cz = w[1] * r[2] - w[2] * r[1]
	local a = normalized(away)
	return { v[1] + cx + a[1] * push, v[2] + cy + a[2] * push, v[3] + cz + a[3] * push }
end

-- Fix all swaps every part of the aircraft for a new one. Damage reports already on
-- their way about the old parts are dropped for this long (seconds) afterwards.
Crash.REPAIR_GRACE = 0.75
function Crash.justRepaired(repairedAt: any, now: number): boolean
	return type(repairedAt) == "number" and now - repairedAt >= 0 and now - repairedAt < Crash.REPAIR_GRACE
end

-- Crater for a destroyed aircraft hitting the ground at `dv` (m/s): radius and rim
-- height in metres, scaled by the cube root of the impact energy so a small plane
-- leaves a small crater and a jumbo a big one. Returns nil for gentle wrecks.
function Crash.craterSize(massKg: number, dv: number, minDv: number?): (number?, number?)
	if dv ~= dv or massKg ~= massKg or dv < (minDv or 10) or massKg <= 0 then
		return nil, nil
	end
	local e = Crash.impactEnergy(massKg, dv)
	local radius = math.clamp(2.5 + e ^ (1 / 3) * 0.025, 3, 30)
	return radius, radius * 0.18
end

-- Holes ----------------------------------------------------------------------------------
-- Radius (m) of the hole a hit punches through the skin: none below holeDv, growing with
-- the hit and saturating at maxHoleRadius. Small holes are at least 0.2 m across.
function Crash.holeRadius(profile: Profile, dv: number): number
	if dv ~= dv or dv < profile.holeDv or profile.maxHoleRadius <= 0 then
		return 0
	end
	local r = profile.maxHoleRadius * (1 - math.exp(-(dv - profile.holeDv + 3) / 14))
	return math.clamp(r, 0.2, profile.maxHoleRadius)
end

export type PanelPart = { id: any, pos: Vec, size: number, loose: boolean? }

-- Skin panels a hole knocks clean out (they fly off as fragments and leave a real gap):
-- small loose panels (welded only to the component root) whose centre lies within the
-- hole, nearest first. Panels much bigger than the hole stay on: the hole patch shows
-- the damage on them instead. `size` is the panel's largest dimension (m).
function Crash.punchPanels(parts: { PanelPart }, point: Vec, radius: number, maxN: number): { any }
	local out = {}
	if radius <= 0 or maxN <= 0 then
		return out
	end
	local cand: { { id: any, d: number } } = {}
	for _, p in parts do
		if p.loose == false or p.size > radius * 3 + 1.2 then
			continue
		end
		local dx, dy, dz = p.pos[1] - point[1], p.pos[2] - point[2], p.pos[3] - point[3]
		local d = math.sqrt(dx * dx + dy * dy + dz * dz)
		if d <= radius + p.size * 0.25 then
			table.insert(cand, { id = p.id, d = d })
		end
	end
	table.sort(cand, function(a: { id: any, d: number }, b: { id: any, d: number }): boolean
		return a.d < b.d
	end)
	for i = 1, math.min(#cand, maxN) do
		table.insert(out, cand[i].id)
	end
	return out
end

-- Torn metal petals around a hole: how many, and how far each bends inward (radians).
-- Deterministic by seed so every client sees the same hole.
function Crash.holePetals(radius: number, seed: number): { { angle: number, length: number, bend: number } }
	local n = math.clamp(math.floor(5 + radius * 4), 5, 10)
	local out = {}
	for i = 1, n do
		local jitter = hash(seed * 7 + i * 3) * 0.35
		table.insert(out, {
			angle = (i - 1 + 0.5 + jitter) / n * math.pi * 2,
			length = radius * (0.45 + 0.25 * (hash(seed * 13 + i * 5) + 1) / 2),
			bend = math.rad(35 + 30 * (hash(seed * 17 + i * 11) + 1) / 2),
		})
	end
	return out
end

-- Shattering -----------------------------------------------------------------------------
-- A fast crash breaks a torn-off part into small chunks. Chunk size (m) shrinks as the
-- hit gets harder: about 4 m at shatterDv, 2 m at twice that.
function Crash.chunkSize(dv: number): number
	local s = Crash.STRENGTH.shatterDv
	if dv ~= dv then
		return 4
	end
	local t = math.clamp((dv - s) / s, 0, 1)
	return 4 - 2 * t
end

function Crash.shouldShatter(dv: number?): boolean
	return type(dv) == "number" and dv == dv and dv >= Crash.STRENGTH.shatterDv
end

export type ChunkPart = { id: any, pos: Vec, solid: boolean }

-- Group parts into chunks of roughly `size` metres (a grid over their positions), at most
-- `maxChunks` of them (the grid grows until they fit). A chunk with no solid (collidable)
-- part joins the nearest solid chunk, so nothing ghosts through the ground. Returns a
-- list of id lists, biggest first; one list means it can't be broken up further.
function Crash.shatterGroups(parts: { ChunkPart }, size: number, maxChunks: number): { { any } }
	if #parts == 0 then
		return {}
	end
	local cell = math.max(size, 0.25)
	local groups: { { ids: { any }, solid: boolean, c: Vec, n: number } } = {}
	for _ = 1, 12 do
		local byKey: { [string]: any } = {}
		groups = {}
		for _, p in parts do
			local key = `{math.floor(p.pos[1] / cell)},{math.floor(p.pos[2] / cell)},{math.floor(p.pos[3] / cell)}`
			local g = byKey[key]
			if not g then
				g = { ids = {}, solid = false, c = { 0, 0, 0 }, n = 0 }
				byKey[key] = g
				table.insert(groups, g)
			end
			table.insert(g.ids, p.id)
			g.solid = g.solid or p.solid
			g.c[1] += p.pos[1]
			g.c[2] += p.pos[2]
			g.c[3] += p.pos[3]
			g.n += 1
		end
		local solidCount = 0
		for _, g in groups do
			if g.solid then
				solidCount += 1
			end
		end
		if solidCount <= math.max(1, maxChunks) then
			break
		end
		cell *= 1.4
	end
	for _, g in groups do
		g.c = { g.c[1] / g.n, g.c[2] / g.n, g.c[3] / g.n }
	end
	local solid, ghost = {}, {}
	for _, g in groups do
		table.insert(if g.solid then solid else ghost, g)
	end
	if #solid == 0 then
		local all = {}
		for _, p in parts do
			table.insert(all, p.id)
		end
		return { all }
	end
	for _, g in ghost do
		local best, bestD = solid[1], math.huge
		for _, s in solid do
			local dx, dy, dz = g.c[1] - s.c[1], g.c[2] - s.c[2], g.c[3] - s.c[3]
			local d = dx * dx + dy * dy + dz * dz
			if d < bestD then
				best, bestD = s, d
			end
		end
		for _, id in g.ids do
			table.insert(best.ids, id)
		end
	end
	table.sort(solid, function(a: any, b: any): boolean
		return #a.ids > #b.ids
	end)
	local out = {}
	for _, s in solid do
		table.insert(out, s.ids)
	end
	return out
end

-- Shards to spawn on the client for a hit (kept small; Effects also caps the total).
function Crash.shardCount(profile: Profile, dv: number): number
	if dv <= profile.dentThreshold * 1.5 then
		return 0
	end
	return math.clamp(math.floor(profile.shards * (dv - profile.dentThreshold * 1.5) / 20 + 0.5), 0, profile.shards)
end

-- Debris on the ground --------------------------------------------------------------------
-- Roblox's engine has no air drag and treats wreckage like plastic on ice: torn-off parts
-- skate and bounce hundreds of metres. Real wreckage grinds into the ground, digs in
-- harder the faster it goes, stops tumbling within a second or two, and light skin
-- panels flutter down instead of flying like bullets. These helpers give the server
-- (debris) and the client (the pilot's own wreck) that behaviour. SI units.
Crash.DEBRIS = {
	friction = 0.8, -- Roblox friction of debris parts (metal digging into soil, not ice)
	elasticity = 0.05, -- and they barely bounce
	scrapeMu = 0.35, -- g of extra braking on top of that friction (gouging, ploughing soil)
	ploughSpeed = 15, -- m/s: each this much speed adds another g (fast pieces dig in)
	groundSpin = 3.0, -- 1/s: tumbling and rolling die out this fast on the ground
	airSpin = 0.25, -- 1/s: and slowly in the air
	dragCoeff = 1.1, -- tumbling plates and chunks
	softSpread = 25, -- m from where a piece came off (or first landed) before it is held back
	maxSpread = 50, -- m: past this a piece can't slide or bounce any further away
	nearGround = 40, -- m: a piece that comes off lower than this belongs to a crash site
	restSpeed = 0.5, -- m/s: slower than this on the ground (and barely turning) it stops dead
	restSpin = 0.6, -- rad/s
}

-- Speed (m/s) a piece sliding on the ground has after `dt` seconds of grinding.
function Crash.scrapeSpeed(speed: number, dt: number): number
	local D = Crash.DEBRIS
	if speed ~= speed or speed <= 0 or dt <= 0 then
		return math.max(0, if speed == speed then speed else 0)
	end
	local decel = 9.80665 * (D.scrapeMu + speed / D.ploughSpeed)
	return math.max(0, speed - decel * dt)
end

-- Speed (m/s) after `dt` seconds of air drag on a piece of `massKg` showing `areaM2`.
-- Exact for quadratic drag: v' = v / (1 + k v dt).
function Crash.dragSpeed(speed: number, massKg: number, areaM2: number, dt: number, rho: number?): number
	if speed ~= speed or speed <= 0 or massKg ~= massKg or massKg <= 0 or areaM2 <= 0 or dt <= 0 then
		return math.max(0, if speed == speed then speed else 0)
	end
	local k = 0.5 * (rho or 1.225) * Crash.DEBRIS.dragCoeff * areaM2 / massKg
	return speed / (1 + k * speed * dt)
end

-- Factor for angular velocity after `dt`: tumbling dies out fast on the ground.
function Crash.spinFactor(grounded: boolean, dt: number): number
	local D = Crash.DEBRIS
	return math.exp(-(if grounded then D.groundSpin else D.airSpin) * math.max(0, dt))
end

-- Hold a piece near its crash site. `dx, dz` is its horizontal offset (m) from the site,
-- `vx, vz` its horizontal velocity. Inside softSpread nothing changes; beyond it the
-- part of the velocity carrying it further away is braked harder and harder, and at
-- maxSpread it is gone, so the piece can still slide sideways or back, never away.
-- Never moves the piece, only its velocity. Returns the new (vx, vz).
function Crash.holdNearSite(dx: number, dz: number, vx: number, vz: number, dt: number): (number, number)
	local D = Crash.DEBRIS
	local d = math.sqrt(dx * dx + dz * dz)
	if d ~= d or d <= D.softSpread or d < 1e-6 then
		return vx, vz
	end
	local ux, uz = dx / d, dz / d
	local out = vx * ux + vz * uz
	if out <= 0 then
		return vx, vz
	end
	local t = math.clamp((d - D.softSpread) / (D.maxSpread - D.softSpread), 0, 1)
	local keep = if t >= 1 then 0 else math.exp(-dt * 10 * t / (1 - t))
	local cut = out * (1 - keep)
	return vx - ux * cut, vz - uz * cut
end

-- Average area (m^2) a tumbling box of this size shows the airflow: half its biggest face.
function Crash.tumbleArea(x: number, y: number, z: number): number
	local a, b, c = math.abs(x), math.abs(y), math.abs(z)
	local big = math.max(a, b, c)
	local small = math.min(a, b, c)
	local mid = a + b + c - big - small
	return 0.5 * big * mid
end

return Crash
