--!strict
-- Ejecting and jumping out (pure: no Roblox APIs, so tests/test_eject.luau can check it
-- offline). Press / in any aircraft:
--   seat  aircraft with a bubble canopy (fighters, jets, racers, prototypes): the canopy
--         blows off and the seat fires the pilot up and clear.
--   door  everything else (airliners, light aircraft, helicopters): the pilot jumps out
--         of the front left door and falls clear. Skydive passengers leave the same way.
-- The parachute opens only when the jumper presses / or Space: nothing opens it for
-- them. Hit the ground in free fall (or too fast under a half-open canopy) and it's
-- fatal (Eject.landing).
-- On the ground (slow and low) there is no parachute: the pilot just steps out.
--
-- The empty aircraft keeps going on its own (Eject.pilotless): for a few seconds it
-- holds the path it was on, then the throttle comes back, a wing slowly drops and it
-- winds down into a spiral dive until it hits the ground, like a real abandoned
-- aircraft. The parachute model (Eject.accel) is a quadratic drag that sets the fall
-- speed: about 55 m/s in free fall, about 5.5 m/s under the canopy, which can be
-- steered at a walking-to-jogging glide speed.
--
-- Body axes as everywhere: x = right wing, y = up, z = toward the tail (nose -z),
-- metres, origin at the centre of mass.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Units = req("Units")
local Rescue = req("Rescue")

local Eject = {}

Eject.SEAT = "seat"
Eject.DOOR = "door"

Eject.P = {
	freefallTerminalMps = 55, -- a person falling flat, before the canopy opens
	canopyTerminalMps = 5.5, -- sink rate under the open canopy
	canopyHorizontalMps = 12, -- horizontal "terminal" under canopy: the throw from the aircraft bleeds off fast
	glideMps = 7, -- steering: how fast the canopy moves over the ground toward the stick
	steerRate = 0.9, -- 1/s: how quickly the glide follows the stick
	maxDecelG = 4, -- opening shock limit (people, not crash test dummies)
	warnAglM = 900, -- the altimeter turns amber: time to open
	pullAglM = 350, -- ... and red: open NOW (a full canopy needs about 100 m to slow you)
	safeLandingMps = 8, -- landing slower than this (down): fine
	fatalLandingMps = 16, -- faster than this: you don't walk away
	minFreefallS = { seat = 1.0, door = 1.5 }, -- clear of the aircraft before the canopy opens
	deployS = 1.6, -- s for the canopy to fill
	seatKickMps = 22, -- the seat rocket's push, straight up out of the cockpit
	doorPushMps = 3.5, -- jumping out sideways
	groundAglM = 6, -- below this height ...
	groundSpeedMps = 20, -- ... and slower than this: step out onto the ground
	holdPathS = 3, -- the empty aircraft flies on as it was for this long
	throttleCutS = 4, -- then the throttle comes back to idle over this long
	spiralRoll = 0.14, -- aileron left in: the wing drops and it spirals in
	spiralRollMax = 0.4, -- ... more and more (a glider would otherwise circle down for ages)
	spiralPitch = -0.05,
	spiralPitchMax = -0.2,
	spiralRampS = 3,
	spiralGrowS = 25, -- s from the first roll to the most
}

local function canopyGeo(cfg: any): any
	local g = cfg and cfg.geometry and cfg.geometry.fuselage
	return g and g.canopy
end

-- Which way the pilot leaves this aircraft.
function Eject.kind(cfg: any): string
	if cfg and not cfg.helicopter and canopyGeo(cfg) then
		return Eject.SEAT
	end
	return Eject.DOOR
end

-- CoM height above the ground when resting on the main gear (metres), so the height
-- above the ground can be measured from the wheels.
function Eject.restHeight(cfg: any): number
	local units = cfg and cfg.gear and cfg.gear.units
	if not units or #units == 0 then
		return 1
	end
	local u = units[2] or units[1]
	for _, g in units do
		if g.brakes then
			u = g
			break
		end
	end
	return -(u.pos[2] - u.strutLength - u.wheelRadius) - (u.staticCompression or 0) * (u.travel or 0)
end

-- Low and slow: step out instead of using the parachute.
function Eject.onGround(aglM: number, speedMps: number): boolean
	return aglM < Eject.P.groundAglM and speedMps < Eject.P.groundSpeedMps
end

type Exit = { z: number, side: number, y: number, x: number } -- (as Rescue.exits)

-- The door the pilot jumps from: the front door on the left side (Rescue.exits).
function Eject.door(cfg: any): Exit
	local best: Exit? = nil
	for _, e in Rescue.exits(cfg) do
		if e.side < 0 and (best == nil or e.z < (best :: Exit).z) then
			best = e
		end
	end
	return best or { z = 0, side = -1, y = 0, x = 1.5 }
end

local function pilotSeat(cfg: any): { number }
	local c = canopyGeo(cfg)
	if c and c.pilots and c.pilots[1] then
		return c.pilots[1]
	end
	local cam = cfg and cfg.cameras and cfg.cameras.cockpit
	if cam then
		return cam
	end
	return { 0, 1, -3 }
end

-- Where the pilot appears (body metres, the centre of the character) and the push they
-- get on top of the aircraft's own velocity (body m/s).
--   seat: just above the canopy, fired straight up (body up, so a pilot ejecting
--         upside down goes down: that is how real seats work too)
--   door: outside the front left door, pushed away from the fuselage
--   ground (onGround): beside the door or cockpit, standing on the ground (the caller
--         puts it at ground height), no push
function Eject.exitPoint(cfg: any, kind: string, onGround: boolean?): ({ number }, { number })
	local P = Eject.P
	if kind == Eject.SEAT and not onGround then
		local s = pilotSeat(cfg)
		local c = canopyGeo(cfg)
		local top = (if c then (c.y or 0.5) + (c.height or 0.5) else s[2] + 0.6)
		return { s[1], math.max(top, s[2]) + 1.4, s[3] }, { 0, P.seatKickMps, 0 }
	end
	local x, y, z
	if kind == Eject.SEAT then
		-- climbing down from a cockpit on the ground: next to it, on the left
		local s = pilotSeat(cfg)
		local g = cfg and cfg.geometry and cfg.geometry.fuselage
		x, y, z = -((g and (g.halfWidth or g.radius)) or 1) - 1.6, s[2], s[3]
	else
		local d = Eject.door(cfg)
		x, y, z = -(d.x + (if onGround then 1.8 else 1.4)), d.y + 0.9, d.z
	end
	if onGround then
		return { x, y, z }, { 0, 0, 0 }
	end
	return { x, y, z }, { -P.doorPushMps, -1, 0 }
end

-- Should the canopy open now? `t` s since leaving the aircraft, `wantOpen` the jumper
-- pressed / or Space. Only the jumper opens it: there is no automatic opener, however
-- low they are. (A press straight after leaving waits until they are clear.)
function Eject.shouldOpen(kind: string, t: number, wantOpen: boolean): boolean
	local minT = Eject.P.minFreefallS[kind] or Eject.P.minFreefallS.door
	return wantOpen and t >= minT
end

-- The altimeter's colour in free fall: "ok" high up, "warn" time to open, "pull" open
-- now or it's too late.
function Eject.altitudeWarning(aglM: number): string
	if aglM < Eject.P.pullAglM then
		return "pull"
	elseif aglM < Eject.P.warnAglM then
		return "warn"
	end
	return "ok"
end

-- Touching down at `sinkMps` (downward speed, m/s) with the canopy `open` (0..1):
-- "safe", "hard" (a bump, you're fine) or "fatal" (free fall into the ground or the sea).
function Eject.landing(sinkMps: number, open: number): string
	local P = Eject.P
	if open < 0.5 or sinkMps >= P.fatalLandingMps then
		return if sinkMps < P.safeLandingMps then "hard" else "fatal"
	end
	return if sinkMps < P.safeLandingMps then "safe" else "hard"
end

-- How full the canopy is, 0 (packed) .. 1 (open), `since` s after it started to open.
function Eject.openFraction(since: number?): number
	if since == nil or since <= 0 then
		return 0
	end
	local f = math.clamp(since / Eject.P.deployS, 0, 1)
	return f * f * (3 - 2 * f)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Acceleration (m/s^2, world axes, y up; gravity NOT included: the engine adds it) on a
-- falling pilot moving at (vx, vy, vz) m/s with the canopy `open` (0..1) and the steering
-- stick (mx, mz) (a unit or zero horizontal direction).
function Eject.accel(vx: number, vy: number, vz: number, open: number, mx: number, mz: number): (number, number, number)
	local P = Eject.P
	local G = Units.G
	open = math.clamp(open, 0, 1)
	local ffInv = 1 / (P.freefallTerminalMps * P.freefallTerminalMps)
	local vInv = lerp(ffInv, 1 / (P.canopyTerminalMps * P.canopyTerminalMps), open)
	local hInv = lerp(ffInv, 1 / (P.canopyHorizontalMps * P.canopyHorizontalMps), open)
	-- quadratic drag, vertical and horizontal separately (a canopy sinks slowly but
	-- still glides)
	local ay = -G * vy * math.abs(vy) * vInv
	-- horizontally the canopy flies at the glide speed toward the stick (and drifts to a
	-- stop when it's let go): the drag works on the difference from that
	local tx, tz = mx * P.glideMps * open, mz * P.glideMps * open
	local rx, rz = vx - tx, vz - tz
	local rs = math.sqrt(rx * rx + rz * rz)
	local k = P.steerRate * open
	local ax = -G * rx * rs * hInv - rx * k
	local az = -G * rz * rs * hInv - rz * k
	local mag = math.sqrt(ax * ax + ay * ay + az * az)
	local cap = P.maxDecelG * G
	if mag > cap then
		local s = cap / mag
		ax, ay, az = ax * s, ay * s, az * s
	end
	return ax, ay, az
end

-- The empty aircraft's controls, `t` s after the pilot left. `throttle0` is where the
-- throttle was. On the ground it just stops (throttle idle, brakes on). In the air the
-- assist keeps it on its path for holdPathS (`hold` = true: keep the pilot's assist mode,
-- stick centred), then the controls pass straight through (`hold` = false, Simulation
-- mode with the trim where it was): the throttle closes, a wing drops and it winds
-- down into a spiral dive.
export type Pilotless = { pitch: number, roll: number, yaw: number, throttle: number, brake: number, hold: boolean }
function Eject.pilotless(t: number, throttle0: number, onGround: boolean): Pilotless
	local P = Eject.P
	if onGround then
		return { pitch = 0, roll = 0, yaw = 0, throttle = 0, brake = 1, hold = true }
	end
	if t < P.holdPathS then
		return { pitch = 0, roll = 0, yaw = 0, throttle = throttle0, brake = 0, hold = true }
	end
	local s = t - P.holdPathS
	local thr = throttle0 * math.clamp(1 - s / P.throttleCutS, 0, 1)
	local ramp = math.clamp(s / P.spiralRampS, 0, 1)
	local grow = math.clamp(s / P.spiralGrowS, 0, 1)
	local roll = (P.spiralRoll + (P.spiralRollMax - P.spiralRoll) * grow) * ramp
	local pitch = (P.spiralPitch + (P.spiralPitchMax - P.spiralPitch) * grow) * ramp
	return { pitch = pitch, roll = -roll, yaw = 0, throttle = thr, brake = 0, hold = false }
end

-- One-line messages.
function Eject.message(kind: string, onGround: boolean): string
	if onGround then
		return "You climbed out. Walk around, press M for the menu or R to fly again."
	elseif kind == Eject.SEAT then
		return "EJECT! The canopy is off and the seat fired. Press / or Space to open your parachute: it won't open by itself!"
	end
	return "You jumped! Press / or Space to open your parachute: it won't open by itself! Then steer with W A S D."
end

return Eject
