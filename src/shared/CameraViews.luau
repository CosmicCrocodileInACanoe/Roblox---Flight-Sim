--!strict
-- The flight camera's views (pure: no Roblox APIs, so tests/test_cameras.luau can check
-- them offline). C cycles through them in this order:
--   chase    behind the aircraft, following its heading with a little lag
--   cockpit  the pilot's seat
--   cabin    a passenger's window seat (light aircraft: the seat next to the pilot)
--   wing     out of a left cabin window, looking along the wing to its tip
--   tail     on top of the fin, looking forward along the roof
--   belly    under the fuselage, looking down and ahead at the ground going by
--   tower    the nearest airport's tower (or a spotter ahead of you away from airports)
--   free     orbit anywhere round the aircraft (even underneath) with the right mouse;
--            it doesn't turn with the aircraft, and the mouse wheel goes much further out
-- wing, tail and belly are bolted to the airframe: they move and bank with it.
--
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), metres, CoM origin.

local CameraViews = {}

CameraViews.MODES = { "chase", "cockpit", "cabin", "wing", "tail", "belly", "tower", "free" }
CameraViews.LABELS = {
	chase = "Chase",
	cockpit = "Cockpit",
	cabin = "Passenger seat",
	wing = "Wing view",
	tail = "Tail camera",
	belly = "Belly camera",
	tower = "Tower",
	free = "Free camera (right mouse to orbit, wheel to zoom)",
}
-- Views fixed to the airframe (CameraViews.mount gives where).
CameraViews.MOUNTED = { wing = true, tail = true, belly = true }
CameraViews.FOV = { chase = 70, cockpit = 75, cabin = 75, wing = 68, tail = 70, belly = 80, free = 70 }
-- Mouse-wheel zoom range (multiples of the chase distance).
CameraViews.ZOOM = { min = 0.35, max = 4, freeMax = 14 }

export type Extents = {
	minX: number, maxX: number, minY: number, maxY: number, minZ: number, maxZ: number,
	bellyY: number?, -- lowest point of the fuselage (not the gear), if known
}
export type Mount = { pos: { number }, look: { number } }

function CameraViews.next(mode: string): string
	local idx = table.find(CameraViews.MODES, mode) or 0
	return CameraViews.MODES[idx % #CameraViews.MODES + 1]
end

function CameraViews.label(mode: string): string
	return CameraViews.LABELS[mode] or mode
end

local function fuselage(cfg: any): any
	return cfg and cfg.geometry and cfg.geometry.fuselage
end

local function halfWidth(cfg: any, ext: Extents?): number
	local g = fuselage(cfg)
	if g then
		return g.halfWidth or g.radius or 1
	end
	if ext then
		return math.clamp(math.min(-ext.minX, ext.maxX) * 0.15, 0.4, 3)
	end
	return 1
end

local function radius(cfg: any): number
	local g = fuselage(cfg)
	return if g then (g.radius or g.halfWidth or 1) else 1
end

-- Rough extents from the config alone (the game measures the real model instead).
function CameraViews.extentsFromConfig(cfg: any): Extents
	local g = fuselage(cfg)
	local half = (cfg.aero and cfg.aero.wingSpan or 10) / 2
	local R = radius(cfg)
	local noseZ = if g and g.noseZ then g.noseZ else -8
	local tailZ = if g and g.tailEndZ then g.tailEndZ else 8
	local top = R
	local vs = cfg.geometry and cfg.geometry.vstab
	if vs and vs.rootLE then
		top = math.max(top, vs.rootLE[2] + (vs.height or 1))
	end
	return { minX = -half, maxX = half, minY = -R - (if g and g.deck then g.deck / 2 else 0), maxY = top, minZ = noseZ, maxZ = tailZ }
end

local function tan(deg: number?): number
	return math.tan(math.rad(deg or 0))
end

-- Where the wing, tail and belly cameras sit (body metres) and the point each looks at.
function CameraViews.mount(cfg: any, mode: string, ext: Extents?): Mount
	local e = ext or CameraViews.extentsFromConfig(cfg)
	local geo = cfg.geometry or {}
	local g = geo.fuselage
	local hw = halfWidth(cfg, e)
	local R = radius(cfg)
	local length = math.max(e.maxZ - e.minZ, 2)
	-- a twin-fuselage aircraft: the wing camera looks out of the left hull, the tail and
	-- belly cameras sit on the crew hull (not in the gap between the hulls)
	local twin = g and g.twin
	local leftX = if twin then -twin.spacing / 2 else 0
	local crewX = if twin then (twin.crewSide or 1) * twin.spacing / 2 else 0
	if mode == "wing" then
		local w = geo.wing
		if w and w.rootLE and w.rootChord then
			local rootY = w.rootLE[2]
			local span = w.span or (-e.minX - (w.rootLE[1] or 0))
			local tipX = -((w.rootLE[1] or 0) + span)
			local tipY = rootY + span * tan(w.dihedralDeg)
			local tipZ = w.rootLE[3] + span * tan(w.sweepDeg) + (w.tipChord or w.rootChord) * 0.5
			-- a window just behind the wing root, a little above the wing
			local above = if w.mount == "high" then -R * 0.35 else math.max(0.5, R * 0.45)
			local pos = { leftX - (hw + 0.35), rootY + above, w.rootLE[3] + w.rootChord + math.max(0.6, R * 0.4) }
			return { pos = pos, look = { tipX * 0.8, (tipY + rootY) / 2, (tipZ + w.rootLE[3]) / 2 } }
		end
		-- no wing (a helicopter): out of the left side of the cabin, looking back along it
		return { pos = { -(hw + 0.5), R * 0.3, e.minZ * 0.3 }, look = { -(hw + 2), 0, e.maxZ } }
	elseif mode == "tail" then
		local vs = geo.vstab
		local noseZ = if g and g.noseZ then g.noseZ else e.minZ
		if vs and vs.rootLE and vs.height then
			local top = vs.rootLE[2] + vs.height
			local z = vs.rootLE[3] + vs.height * tan(vs.sweepDeg) + (vs.tipChord or vs.rootChord or 1) * 0.5
			return { pos = { crewX, top + math.max(0.8, R * 0.35), z }, look = { crewX, R * 0.2, noseZ } }
		end
		return { pos = { 0, e.maxY + 0.8, e.maxZ - length * 0.1 }, look = { 0, 0, e.minZ } }
	elseif mode == "belly" then
		local bottom = e.bellyY or (if g then -(R + (g.deck or 0) / 2) else e.minY * 0.6)
		local z = if g and g.noseZ then g.noseZ * 0.35 else e.minZ * 0.3
		return { pos = { crewX, bottom - 0.35, z }, look = { crewX, bottom - 4, z - 3 } }
	end
	error("not a mounted view: " .. mode)
end

-- Default pitch of the mouse-look for a view (radians; mounted views look where their
-- mount points, so they start at 0).
function CameraViews.defaultPitch(mode: string): number
	if mode == "cockpit" then
		return math.rad(-4)
	elseif CameraViews.MOUNTED[mode] then
		return 0
	end
	return math.rad(-8)
end

function CameraViews.maxZoom(mode: string): number
	return if mode == "free" then CameraViews.ZOOM.freeMax else CameraViews.ZOOM.max
end

return CameraViews
