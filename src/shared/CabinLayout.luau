--!strict
-- Where a passenger sits, and what they see around them. Pure (no Roblox APIs), so
-- tests/test_cabin.luau can check every aircraft offline.
--
-- Aircraft with a passenger cabin (window rows in their config) get a window seat on the
-- left, just behind the wing, inside an interior of simple blocks: floor, ceiling, walls
-- with real window openings, overhead bins, rows of seats and a few other passengers. The
-- aircraft itself stays as it is; client/CabinInterior shows the blocks on your screen
-- only, while you look out of that seat.
-- Light aircraft and helicopters have no separate cabin: you get the seat next to the
-- pilot, and single-seaters the pilot's own view.
--
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), metres, CoM origin.

local CabinLayout = {}

export type Box = {
	kind: string, -- "floor" | "wall" | "seat" | "person" ...
	pos: { number },
	size: { number },
	color: { number },
	ball: boolean?,
	glow: boolean?, -- lit (ceiling lights, signs)
	tilt: number?, -- leaning back (degrees)
}
export type Seat = {
	kind: string, -- "cabin" | "seat"
	eye: { number },
	yaw: number, -- where you look at first (degrees, + = left)
	pitch: number,
	centerX: number, -- middle of the hull you sit in
	halfWidth: number, -- of that hull
}

local ROW_PITCH = 0.82
local ROWS_AHEAD, ROWS_BEHIND = 9, 2
local WIN_W, WIN_H = 0.4, 0.5
local SEAT_W, AISLE = 0.47, 0.5
local WALL_T = 0.06

local WALL = { 226, 228, 230 }
local PANEL = { 206, 210, 214 }
local FLOOR = { 70, 76, 90 }
local BIN = { 238, 239, 240 }
local BIN_LINE = { 176, 182, 190 }
local LIGHT = { 255, 246, 226 }
local SKINS = { { 236, 196, 160 }, { 198, 142, 102 }, { 141, 94, 62 }, { 92, 62, 44 } }
local HAIR = { { 46, 32, 24 }, { 24, 22, 22 }, { 122, 84, 48 }, { 176, 146, 92 }, { 130, 130, 134 } }
local TOPS = { { 178, 70, 62 }, { 66, 104, 160 }, { 74, 130, 92 }, { 214, 178, 84 }, { 120, 90, 150 }, { 210, 210, 206 }, { 60, 64, 72 } }

local function fuselage(cfg: any): any
	return cfg and cfg.geometry and cfg.geometry.fuselage
end

-- Does it have a passenger cabin with windows?
function CabinLayout.hasCabin(cfg: any): boolean
	local g = fuselage(cfg)
	if not g or g.canopy or g.cabin then
		return false
	end
	local rows = g.windowRows
	return rows == nil or #rows > 0
end

-- The cross-section of the cabin at window height: floor, ceiling and wall positions.
local function section(cfg: any)
	local g = fuselage(cfg)
	local R = g.radius
	local y = if g.windowRows then g.windowRows[1] else 0.55
	local deck = g.deck or 0
	-- (the main deck of a double-decker is its lower barrel, as in AircraftBuilder)
	local cy = if deck > 0 then -deck / 2 else 0
	local windowY = cy + y
	local wall = math.sqrt(R * R - y * y) * math.min(1, (g.halfWidth or R) / R) - 0.1
	local floor = math.max(windowY - 1.0, cy - R * 0.72)
	local ceiling = math.min(floor + 2.25, cy + R * 0.9 + (if deck > 0 then deck / 2 else 0))
	local centerX = if g.twin then -g.twin.spacing / 2 else 0
	return { wall = wall, floor = floor, ceiling = ceiling, windowY = windowY, centerX = centerX }
end

-- Where the passenger sits and first looks.
function CabinLayout.seat(cfg: any): Seat
	local g = fuselage(cfg)
	if not CabinLayout.hasCabin(cfg) then
		local e = cfg.cameras.cockpit
		-- side by side: the other front seat; one behind the other or single: the same view
		return { kind = "seat", eye = { if e[1] == 0 then 0 else -e[1], e[2], e[3] }, yaw = 0, pitch = -4, centerX = 0, halfWidth = if g then g.halfWidth or g.radius else 1 }
	end
	local s = section(cfg)
	local w = cfg.geometry.wing
	local z0, z1 = g.cabinStartZ + 2, g.cabinEndZ - 1.6
	-- behind the wing, so it is in view without hiding the ground
	local z = if w and w.rootLE then w.rootLE[3] + w.rootChord + 1.4 else (z0 + z1) / 2
	if g.twin then
		z += 5.2 -- (the wing runs right through this hull: sit clear of it)
	end
	z = math.clamp(z, math.min(z0, z1), math.max(z0, z1))
	return {
		kind = "cabin", eye = { s.centerX - s.wall + 0.36, s.windowY + 0.06, z },
		yaw = 70, pitch = -7, centerX = s.centerX, halfWidth = g.halfWidth or g.radius,
	}
end

-- How the seats of one row stand across the cabin: their x offsets from the middle.
function CabinLayout.abreast(wall: number): { number }
	local usable = wall * 2 - 0.12
	local aisles = if usable > 9 * SEAT_W + 2 * AISLE - 0.6 then 2 else 1
	local n = math.clamp(math.floor((usable - aisles * AISLE) / SEAT_W), 2, 10)
	local groups: { number }
	if aisles == 1 then
		groups = { math.ceil(n / 2), math.floor(n / 2) }
	else
		local side = if n >= 9 then 3 else 2
		groups = { side, n - side * 2, side }
	end
	local out = {}
	-- the outer groups stand against the walls, a middle one in the middle
	for gi, count in groups do
		local start = if gi == 1 then -wall + 0.08 elseif gi == #groups then wall - 0.08 - count * SEAT_W else -count * SEAT_W / 2
		for i = 1, count do
			table.insert(out, start + (i - 0.5) * SEAT_W)
		end
	end
	return out
end

-- The same pattern of people every time (no randomness: 0..1 from the seat's place).
local function pick(row: number, col: number, salt: number): number
	local v = math.sin(row * 12.9898 + col * 78.233 + salt * 37.719) * 43758.5453
	return v - math.floor(v)
end

-- Every block of the interior around the seat (empty for aircraft without a cabin).
-- accent: the airline's colour (0-255), on the seats and the bulkhead stripe.
function CabinLayout.interior(cfg: any, accent: { number }?): { Box }
	local out: { Box } = {}
	if not CabinLayout.hasCabin(cfg) then
		return out
	end
	local g = fuselage(cfg)
	local s = section(cfg)
	local eye = CabinLayout.seat(cfg).eye
	local cx, wall, floor, ceiling = s.centerX, s.wall, s.floor, s.ceiling
	local col = accent or { 44, 78, 138 }
	local seatColor = { col[1] * 0.55 + 28, col[2] * 0.55 + 30, col[3] * 0.55 + 36 }
	local function box(kind: string, x: number, y: number, z: number, sx: number, sy: number, sz: number, color: { number }): Box
		local b: Box = { kind = kind, pos = { cx + x, y, z }, size = { sx, sy, sz }, color = color }
		table.insert(out, b)
		return b
	end
	-- the rows it shows, kept inside the real cabin
	local minZ, maxZ = g.cabinStartZ + 0.4, g.cabinEndZ - 0.2
	if g.twin then
		minZ = math.max(minZ, cfg.geometry.wing.rootLE[3] + cfg.geometry.wing.rootChord + 3.4)
	end
	local ahead = math.clamp(math.floor((eye[3] - minZ - 0.9) / ROW_PITCH), 0, ROWS_AHEAD)
	local behind = math.clamp(math.floor((maxZ - eye[3] - 0.6) / ROW_PITCH), 0, ROWS_BEHIND)
	local z0 = eye[3] - ahead * ROW_PITCH - 0.95
	local z1 = eye[3] + behind * ROW_PITCH + 0.65
	local len, midZ = z1 - z0, (z0 + z1) / 2
	local height = ceiling - floor

	box("floor", 0, floor - 0.04, midZ, wall * 2 + 0.2, 0.08, len, FLOOR)
	box("ceiling", 0, ceiling + 0.04, midZ, wall * 2 + 0.2, 0.08, len, WALL)
	local light = box("light", 0, ceiling - 0.012, midZ, math.min(0.5, wall * 0.4), 0.025, len, LIGHT)
	light.glow = true
	for _, side in { -1, 1 } do
		local x = side * (wall + WALL_T / 2)
		local bottom, top = s.windowY - WIN_H / 2, s.windowY + WIN_H / 2
		box("wall", x, (floor + bottom) / 2, midZ, WALL_T, bottom - floor, len, PANEL)
		box("wall", x, (top + ceiling) / 2, midZ, WALL_T, ceiling - top, len, WALL)
		-- between the windows: one opening beside every row
		local edge = z0
		for r = -ahead, behind do
			local w0 = eye[3] - 0.24 + r * ROW_PITCH - WIN_W / 2
			if w0 - edge > 0.01 then
				box("wall", x, s.windowY, (edge + w0) / 2, WALL_T, WIN_H, w0 - edge, WALL)
			end
			-- a sill, and a blind pulled part of the way down here and there
			box("sill", x - side * 0.035, bottom - 0.012, w0 + WIN_W / 2, 0.05, 0.024, WIN_W + 0.05, BIN_LINE)
			if r ~= 0 and pick(r, side, 4) < 0.3 then
				local down = WIN_H * (0.3 + 0.5 * pick(r, side, 5))
				box("blind", x, top - down / 2, w0 + WIN_W / 2, WALL_T * 0.4, down, WIN_W, PANEL)
			end
			edge = w0 + WIN_W
		end
		if z1 - edge > 0.01 then
			box("wall", x, s.windowY, (edge + z1) / 2, WALL_T, WIN_H, z1 - edge, WALL)
		end
		-- overhead bins, where there is headroom for them
		if height > 1.75 and wall > 1 then
			local bw = math.min(0.55, wall * 0.36)
			local by = ceiling - 0.17
			box("bin", side * (wall - bw / 2), by, midZ, bw, 0.32, len, BIN)
			box("binline", side * (wall - bw - 0.006), by - 0.05, midZ, 0.014, 0.02, len, BIN_LINE)
		end
	end
	-- bulkheads: the front one with the airline's colour, and the one behind you
	box("bulkhead", 0, (floor + ceiling) / 2, z0 - 0.03, wall * 2 + 0.2, height, 0.06, PANEL)
	box("stripe", 0, floor + height * 0.62, z0 + 0.008, wall * 2, height * 0.09, 0.016, col)
	box("bulkhead", 0, (floor + ceiling) / 2, z1 + 0.03, wall * 2 + 0.2, height, 0.06, PANEL)
	if height > 1.75 then
		local sign = box("sign", 0, ceiling - 0.16, z0 + 0.03, 0.36, 0.1, 0.04, { 90, 220, 120 })
		sign.glow = true
	end

	-- Seats and the people in them. Your own seat stays empty: you are in it.
	local sit = math.clamp((eye[2] - floor) * 0.42, 0.24, 0.44)
	local backH = math.max(0.4, (eye[2] - floor) - sit + 0.04)
	local seats = CabinLayout.abreast(wall)
	local mine, bestD = 1, math.huge
	for i, x in seats do
		local d = math.abs(cx + x - eye[1])
		if d < bestD then
			mine, bestD = i, d
		end
	end
	for r = -ahead, behind do
		local z = eye[3] + r * ROW_PITCH
		for i, x in seats do
			box("seat", x, floor + sit - 0.06, z - 0.02, SEAT_W - 0.05, 0.13, 0.46, seatColor)
			local back = box("seat", x, floor + sit + backH / 2, z + 0.25, SEAT_W - 0.05, backH, 0.1, seatColor)
			back.tilt = 7
			local cover = box("cover", x, floor + sit + backH - 0.06, z + 0.262, SEAT_W - 0.14, 0.14, 0.104, { 226, 228, 230 })
			cover.tilt = 7
			if r == -1 or r == -2 then
				-- the back of the seats in front of you: a folded tray table and a pocket
				local tray = box("tray", x, floor + sit + backH * 0.5, z + 0.312, SEAT_W - 0.13, backH * 0.3, 0.03, { 190, 194, 200 })
				local pocket = box("pocket", x, floor + sit + backH * 0.16, z + 0.33, SEAT_W - 0.13, backH * 0.24, 0.03, { seatColor[1] * 0.7, seatColor[2] * 0.7, seatColor[3] * 0.7 })
				tray.tilt, pocket.tilt = 7, 7
			end
			local you = r == 0 and i == mine
			if not you and pick(r, i, 1) < 0.55 and not (r == 0 and math.abs(i - mine) == 1) then
				local head = floor + sit + backH * 0.93
				local skin = SKINS[1 + math.floor(pick(r, i, 2) * #SKINS)]
				box("person", x, floor + sit + backH * 0.36, z + 0.08, 0.36, backH * 0.68, 0.2, TOPS[1 + math.floor(pick(r, i, 3) * #TOPS)])
				local face = box("person", x, head, z + 0.07, 0.21, 0.21, 0.21, skin)
				face.ball = true
				local hair = box("person", x, head + 0.035, z + 0.095, 0.225, 0.225, 0.225, HAIR[1 + math.floor(pick(r, i, 6) * #HAIR)])
				hair.ball = true
			end
		end
	end
	return out
end

return CabinLayout
