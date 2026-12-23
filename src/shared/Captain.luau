--!strict
-- The captain: flies a whole flight while you ride along as a passenger. Take-off, climb,
-- the way to the destination over the hills, and the landing (which Autopilot's autoland
-- flies). It carries on whatever breaks, as a real crew would: with one engine out it
-- keeps going, and with all of them out it glides, to the runway if that is in reach.
-- Pure and deterministic (no Roblox), like Autopilot; the client and the tests share it.
--
-- World frame, `st`, `env` and `model` are the same as in Autopilot (metres, m/s).
--
-- Phases:
--   wait     parked, brakes on (passengers still boarding: `hold`)
--   roll     take-off run, from a runway or the water
--   climb    straight ahead until well clear of the ground
--   enroute  to the start of the final approach, clear of the hills
--   join     over the start of the final approach: circle down if too high, turn in
--   land     autoland
--   glide    no engines left: down the best way it can
--   stop     on the ground: brake to a stop
--   arrived  parked
--   (helicopters: wait, lift, fly, land, arrived)

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end

local Units = req("Units")
local Autopilot = req("Autopilot")

local Captain = {}

local clamp, abs, rad = math.clamp, math.abs, math.rad
local KT = Units.KTS_PER_MPS

Captain.P = {
	marginM = 280, -- height kept above the ground ahead
	heliMarginM = 170,
	lookAheadM = 14000,
	climbGradient = 0.045, -- how steeply it plans to climb over hills ahead
	descentGradient = 0.055, -- about 3.2 degrees
	turnAltM = 180, -- straight ahead after take-off up to this height
	maxKt = 290,
	minRunM = 900, -- room it wants ahead of it to take off (at least)
	deadS = 3, -- this long without any engine and it is a glider
}

export type Options = {
	strips: { any }, -- the runway ends of the destination (see Autopilot: metres)
	terrain: (number, number) -> number, -- ground or sea height (metres) at x, z (metres)
	destName: string,
	start: string, -- "ground" | "water" | "air"
	x: number, z: number, heading: number, -- where it stands and points now
	hold: boolean?, -- wait for passengers
	trim: number?,
}

function Captain.new(cfg: any, o: Options): any
	local self: any = {
		cfg = cfg, phase = if o.start == "air" then "enroute" else "wait",
		strips = o.strips, terrain = o.terrain, destName = o.destName,
		line = { x = o.x, z = o.z, heading = o.heading }, -- the take-off line
		water = o.start == "water", hold = o.hold == true,
		strip = nil, ap = nil,
		trim = o.trim or 0.15, thr = 0.6, bias = 2, appPitch = 2, -- (Autopilot's inner loops)
		t = 0, phaseT = 0, deadT = 0, restartT = 0, stillT = 0,
		floor = -math.huge, floorT = 0,
		message = "", done = false,
	}
	if cfg.helicopter then
		if self.phase == "enroute" then
			self.phase = "fly"
		end
		self.heli = {
			assist = { mode = "easy", autoTrim = 0, groundSpoilersArmed = false, bankHold = 0, rollSettling = false },
			raw = { pitch = 0, roll = 0, yaw = 0, throttle = 0, flaps = 1, gearDown = true, brake = 0, parkingBrake = false, speedbrake = 0, reverse = false, trim = 0, waterDrop = false, nozzle = 1 },
		}
	end
	return self
end

-- Already on a final approach to the destination (an approach start, or handing over late):
-- just land.
local function joinFinal(self: any, st: any)
	for _, s in self.strips do
		local before, cross = Autopilot.stripCoords(s, st.x, st.z)
		local h = st.y - s.surfaceY
		if before > 2500 and before < 13000 and abs(cross) < before * 0.06 and abs(Autopilot.wrap180(st.heading - s.heading)) < 20
			and h < before * 0.075 and h > before * 0.03 and Captain.approachClearance(s, self.terrain) > 40 then
			local a = Autopilot.newLand(self.cfg, s, self.trim)
			a.phase = "final"
			a.thr, a.bias, a.appPitch = self.thr, self.bias, self.appPitch
			a.floor, a.captain = -math.huge, true
			self.ap, self.strip = a, s
			self.phase, self.phaseT = "land", 0
			return
		end
	end
end

-- Is an aircraft standing here lined up to take off? strips: every runway end (metres).
-- Returns that runway end, or nil.
function Captain.linedUp(strips: { any }, x: number, z: number, heading: number, minRunwayM: number?): any?
	for _, s in strips do
		local before, cross = Autopilot.stripCoords(s, x, z)
		local along = -before
		if abs(cross) < 30 and abs(Autopilot.wrap180(heading - s.heading)) < 12 and along > -120 then
			local need = math.max(Captain.P.minRunM, (minRunwayM or 0) * 0.8)
			if s.lengthM - along >= need then
				return s
			end
		end
	end
	return nil
end

-- The lowest a final approach to this runway end gets to the ground on the way in (m),
-- beyond the last 2 km (where it is meant to be low).
function Captain.approachClearance(strip: any, terrain: (number, number) -> number): number
	local ux, uz = Units.xzFromHeading(strip.heading)
	local best = math.huge
	for d = 2000, Autopilot.GATE_M, 500 do
		for _, side in { -300, 0, 300 } do
			local x = strip.x - ux * d - uz * side
			local z = strip.z - uz * d + ux * side
			best = math.min(best, strip.surfaceY + d * math.tan(Autopilot.GLIDE) - terrain(x, z))
		end
	end
	return best
end

-- Where to join the final approach: which runway end, how far out, and which way to
-- circle there while coming down. The circle touches the centreline at the join point, so
-- leaving it there is already lined up. Prefers low ground under the circle (a canyon or a
-- mountain airport has only one good side) and then the shortest way.
local function pickJoin(self: any, st: any)
	local sp = self.cfg.speeds
	local v = math.min(math.max(sp.vref + 45, sp.v2 + 20), sp.cruise * 0.92) * 1.08 / KT
	local R = math.max(700, v * v / (9.81 * math.tan(rad(25))) * 1.3)
	local best, bestScore = nil, math.huge
	for _, s in self.strips do
		local ux, uz = Units.xzFromHeading(s.heading)
		local blocked = math.max(0, 40 - Captain.approachClearance(s, self.terrain))
		for _, d in { 9000, 12000, 7500, 6000 } do
			local gx, gz = s.x - ux * d, s.z - uz * d
			local glide = s.surfaceY + d * math.tan(Autopilot.GLIDE)
			for _, dir in { 1, -1 } do
				local cx, cz = gx - uz * dir * R, gz + ux * dir * R
				local ground = -math.huge
				for k = 0, 23 do
					local bx, bz = Units.xzFromHeading(k * 15)
					ground = math.max(ground, self.terrain(cx + bx * R, cz + bz * R), self.terrain(cx + bx * R * 0.6, cz + bz * R * 0.6))
				end
				local alt = math.max(glide, ground + Captain.P.marginM * 0.6)
				local way = math.sqrt((cx - st.x) ^ 2 + (cz - st.z) ^ 2)
				local score = way + (alt - glide) * 60 + blocked * 200 + abs(d - 9000) * 0.5
				if score < bestScore then
					bestScore = score
					best = { strip = s, d = d, x = gx, z = gz, cx = cx, cz = cz, R = R, dir = dir, alt = alt }
				end
			end
		end
	end
	self.join = best
	self.strip = best.strip
end

-- Lowest height that will clear the ground along these headings, allowing for climbing on
-- the way (`gradient`). Looked up twice a second.
local function updateFloor(self: any, st: any, headings: { number }, reach: number, margin: number, gradient: number, dt: number)
	self.floorT -= dt
	if self.floorT > 0 then
		return
	end
	self.floorT = 0.5
	local floor = -math.huge
	for _, h in headings do
		local ux, uz = Units.xzFromHeading(h)
		local d = 0
		while d <= reach do
			local g = self.terrain(st.x + ux * d, st.z + uz * d)
			floor = math.max(floor, g + margin - math.max(0, d - 1000) * gradient)
			d += 350
		end
	end
	self.floor = floor
end

local function trackOf(st: any): number
	if st.vx * st.vx + st.vz * st.vz > 25 then
		return Units.headingFromXZ(st.vx, st.vz)
	end
	return st.heading
end

-- (the way it is going, the way it wants to go, and in between)
local function fan(st: any, bearing: number): { number }
	local track = trackOf(st)
	return { track, bearing, track + Autopilot.wrap180(bearing - track) / 2 }
end

local function setPhase(self: any, phase: string)
	self.phase = phase
	self.phaseT = 0
end

-- What the captain says over the speakers when a new part of the flight starts.
function Captain.announcement(self: any): string?
	local p = self.phase
	if p == "roll" or p == "lift" then
		return `Captain: "Cabin crew, seats for take-off. Next stop, {self.destName}."`
	elseif p == "enroute" and not self.saidCruise then
		self.saidCruise = true
		return `Captain: "We're on our way to {self.destName}. Sit back and enjoy the view."`
	elseif p == "join" or p == "land" and self.heli then
		return `Captain: "We're coming in to land at {self.destName}. Seat belts on, please."`
	elseif p == "glide" then
		return `Captain: "We've lost the engines. Seat belts tight: I'm gliding her down."`
	elseif p == "stop" then
		return `Captain: "We're down! Is everybody all right?"`
	elseif p == "arrived" and self.landed then
		return `Captain: "Welcome to {self.destName}. Thank you for flying with us!"`
	end
	return nil
end

-- Fix all, or anything else that put the aircraft somewhere new: carry on from here.
function Captain.resume(self: any, airborne: boolean, linedUp: any?)
	self.deadT, self.stillT = 0, 0
	self.ap = nil
	self.done, self.landed = false, false
	if airborne then
		setPhase(self, if self.heli then "fly" else "enroute")
	elseif self.heli then
		setPhase(self, "wait")
	elseif linedUp then
		self.line = { x = linedUp.x, z = linedUp.z, heading = linedUp.heading }
		self.water = false
		setPhase(self, "wait")
	else
		setPhase(self, "arrived")
		self.message = "parked"
	end
end

local function enginesDead(self: any, model: any, dt: number): boolean
	local alive = false
	local canStart = false
	for _, e in model.engines do
		if e.running and not e.failed then
			alive = true
		elseif not e.failed then
			canStart = true
		end
	end
	if alive then
		self.deadT = 0
		return false
	end
	self.deadT += dt
	self.restartT -= dt
	if canStart and self.restartT <= 0 then
		self.restartT = 12
		model:startEngines()
	end
	return self.deadT > Captain.P.deadS
end

-- Braking to a stop, straight ahead.
local function stopStep(self: any, ctl: any, st: any, env: any, gs: number, dt: number)
	ctl.throttle, ctl.brake, ctl.speedbrake = 0, 1, 1
	ctl.reverse = gs > 30
	ctl.roll, ctl.trim = 0, 0
	ctl.pitch = clamp(-0.1 - env.wx, -1, 0.2)
	ctl.yaw = clamp(-Autopilot.wrap180(st.heading - self.line.heading) * 0.2, -1, 1)
	self.message = "braking"
	self.stillT = if gs < 1 then self.stillT + dt else 0
	if self.stillT > 0.5 then
		setPhase(self, "arrived")
		self.message = "stopped"
	end
end

local function heliStep(self: any, ctl: any, st: any, env: any, model: any, dt: number)
	local Assist = req("Assist")
	local raw = self.heli.raw
	local r = model.result
	local gs = math.sqrt(st.vx * st.vx + st.vz * st.vz)
	raw.pitch, raw.roll, raw.yaw = 0, 0, 0
	-- the landing spot: on the runway, a little way in from the threshold
	local s = self.strips[1]
	local ux, uz = Units.xzFromHeading(s.heading)
	local tx, tz = s.x + ux * 300, s.z + uz * 300
	local dist = math.sqrt((tx - st.x) ^ 2 + (tz - st.z) ^ 2)
	local bearing = Autopilot.bearingTo(st.x, st.z, tx, tz)
	if self.phase == "wait" then
		raw.throttle = 0
		self.message = "ready to go"
		if self.hold then
			self.message = "boarding"
		elseif not enginesDead(self, model, dt) and self.phaseT > 2 then
			setPhase(self, "lift")
		end
	elseif self.phase == "lift" then
		raw.throttle = 0.85
		self.message = "lifting off"
		if (env.agl or 0) > 25 then
			setPhase(self, "fly")
		end
	elseif self.phase == "fly" then
		updateFloor(self, st, fan(st, bearing), math.min(dist, 5000), Captain.P.heliMarginM * clamp((dist - 300) / 2500, 0, 1), 0.06, dt)
		local err = Autopilot.wrap180(bearing - st.heading)
		local vT = math.min((self.cfg.speeds.cruise or 100) * 0.95 / KT, 1.4 * math.sqrt(math.max(0, dist - 4)))
		if abs(err) > 60 then
			vT = math.min(vT, 12) -- turn round first
		end
		if self.floor - st.y > 40 then
			vT = math.min(vT, math.max(8, 38 - (self.floor - st.y) * 0.15)) -- up before on
		end
		raw.pitch = clamp((gs - vT) * 0.08, -0.9, 0.6)
		if gs > 18 then
			raw.roll = clamp(err * 0.03, -0.8, 0.8)
		else
			raw.yaw = clamp(err * 0.04, -1, 1)
		end
		local target = math.max(self.floor, s.surfaceY + clamp(dist * 0.12, 25, 260))
		raw.throttle = 0.5 + clamp((target - st.y) * 0.012, -0.5, 0.45)
		self.message = string.format("%s in %.1f km", self.destName, dist / 1000)
		local dead = enginesDead(self, model, dt)
		if dead then
			raw.throttle, raw.roll = 0.1, 0
			raw.pitch = clamp((gs - 18) * 0.03, -0.3, 0.5)
			self.message = "engine out, coming down"
		elseif dist < 14 and gs < 4 then
			self.ap = Autopilot.newHeliLand(self.cfg)
			setPhase(self, "land")
		end
		if r.onGround and self.phaseT > 3 then
			setPhase(self, "arrived")
			self.message = "down"
		end
	elseif self.phase == "land" then
		Autopilot.step(self.ap, ctl, st, env, model, dt)
		self.message = self.ap.message
		if self.ap.done then
			setPhase(self, "arrived")
			self.message = "landed"
			self.landed = true
		end
		return
	end
	if self.phase == "arrived" then
		raw.throttle = 0
		self.done = true
	end
	Assist.apply(self.heli.assist, raw, ctl, env, model, dt)
	ctl.gearDown = (env.agl or 0) < 120 or self.phase ~= "fly"
	ctl.parkingBrake = self.phase == "wait" or self.phase == "arrived"
end

-- One frame. Writes `ctl` (a FlightModel controls table) in place.
function Captain.step(self: any, ctl: any, st: any, env: any, model: any, dt: number)
	self.t += dt
	self.phaseT += dt
	if self.heli then
		heliStep(self, ctl, st, env, model, dt)
		return
	end
	local cfg = self.cfg
	local P = Captain.P
	local sp = cfg.speeds
	local r = model.result
	local kts = r.ias * KT
	local gs = math.sqrt(st.vx * st.vx + st.vz * st.vz)
	local nFlaps = #cfg.aero.flaps.labels
	local surface = r.onGround or r.onFloats
	ctl.brake, ctl.speedbrake, ctl.reverse, ctl.parkingBrake, ctl.waterDrop = 0, 0, false, false, false
	ctl.nozzle = 0
	local dead = enginesDead(self, model, dt)

	if self.phase == "wait" then
		ctl.throttle, ctl.brake, ctl.parkingBrake = 0, 1, not self.water
		ctl.pitch, ctl.roll, ctl.yaw, ctl.trim = 0, 0, 0, self.trim
		ctl.gearDown = not self.water
		ctl.flaps = math.min(3, nFlaps)
		self.message = if self.hold then "boarding" else "ready to go"
		if not self.hold and not dead and self.phaseT > 3 and model:enginesRunning() then
			setPhase(self, "roll")
		end
		return
	end

	if self.phase == "roll" then
		-- the same take-off a pilot flies: full power, on the centreline, ease the nose up
		self.message = "taking off"
		ctl.throttle = 1
		self.thr = 1
		ctl.gearDown = not self.water
		ctl.flaps = math.min(3, nFlaps)
		local _, cross = Autopilot.stripCoords(self.line, st.x, st.z)
		local hdgErr = Autopilot.wrap180(st.heading - self.line.heading)
		if surface then
			Autopilot.lateral(self, ctl, env, st, self.line.heading, 0)
			ctl.yaw = clamp(-hdgErr * 0.12 - cross * 0.02, -1, 1)
		else
			Autopilot.lateral(self, ctl, env, st, self.line.heading, 8)
		end
		if kts < sp.rotate and not self.water then
			ctl.pitch, ctl.trim = 0, self.trim
		else
			local pitchT = if kts > sp.rotate + 3 then 8 elseif surface then 3 else 6
			Autopilot.pitchFor(self, ctl, env, pitchT, dt)
			self.bias = pitchT
		end
		if surface and dead and kts > 5 then
			setPhase(self, "stop") -- lost the engines on the run: stop
		elseif not surface and (env.agl or 0) > 15 then
			setPhase(self, "climb")
		end
		return
	end

	if self.phase == "stop" then
		stopStep(self, ctl, st, env, gs, dt)
		return
	elseif self.phase == "arrived" then
		ctl.throttle, ctl.brake, ctl.parkingBrake = 0, 1, true
		ctl.pitch, ctl.roll, ctl.yaw, ctl.trim = 0, 0, 0, 0
		self.done = true
		return
	end

	-- Anywhere in the air. (Autoland has its own touchdown and roll-out.)
	local landing = self.phase == "land" and self.ap ~= nil
	local ap = self.ap
	local committed = landing and (ap.phase == "flare" or ap.phase == "rollout" or ap.phase == "stopped")
	if dead and not committed and self.phase ~= "glide" then
		setPhase(self, "glide")
		self.round, self.glideP = false, nil
		if not self.join then
			pickJoin(self, st)
		end
		landing = false
	elseif self.phase == "glide" and not dead then
		setPhase(self, "enroute") -- they started again
		self.ap = nil
	end
	if surface and not landing and self.phaseT > 1 then
		self.line = { x = st.x, z = st.z, heading = st.heading }
		setPhase(self, "stop") -- down, somewhere
		return
	end

	if self.phase == "climb" then
		self.message = "climbing out"
		ctl.gearDown = false
		ctl.flaps = Autopilot.flapsFor(cfg, kts, if kts > sp.v2 + 25 then 1 else math.min(3, nFlaps))
		Autopilot.lateral(self, ctl, env, st, self.line.heading, 10)
		local vsMax = math.max(3, gs * 0.1)
		Autopilot.verticalSpeed(self, ctl, env, st, clamp((kts - sp.v2) * 0.4 + 2, 0.5, vsMax), dt)
		Autopilot.smoothSpeed(self, ctl, kts, sp.v2 + 45, dt)
		ctl.throttle = math.max(ctl.throttle, if kts < sp.v2 + 40 then 1 else 0.6)
		if (env.agl or 0) > P.turnAltM then
			setPhase(self, "enroute")
		end
		return
	end

	if self.phase == "enroute" and self.phaseT < 0.5 and not self.join then
		joinFinal(self, st)
		ap = self.ap
	end
	if self.phase == "enroute" then
		if not self.join then
			pickJoin(self, st)
		end
		local s = self.strip
		local j = self.join
		local dGate = math.sqrt((j.cx - st.x) ^ 2 + (j.cz - st.z) ^ 2) - j.R
		local bearing = Autopilot.bearingTo(st.x, st.z, j.cx, j.cz)
		updateFloor(self, st, fan(st, bearing), math.min(P.lookAheadM, dGate + 1500), P.marginM, P.climbGradient, dt)
		local gateAlt = j.alt
		if not self.cruiseAlt then
			self.cruiseAlt = math.max(gateAlt + 150, math.min(gateAlt + dGate * 0.03, 2300))
		end
		local target = math.max(self.floor, math.min(self.cruiseAlt, gateAlt + math.max(0, dGate - 4500) * P.descentGradient))
		-- too steep a hill to climb straight over: circle up in the clear first
		local short = self.floor - st.y
		local circling = short > 260
		local up, down = math.max(4, gs * 0.09), math.max(5, gs * 0.085)
		-- never pull the speed away for height
		local spare = kts - math.max(sp.v2 + 8, sp.vref)
		local vsT = math.min(clamp((target - st.y) * 0.07, -down, up), spare * 0.35 + 1)
		if circling then
			Autopilot.lateral(self, ctl, env, st, (st.heading + 60) % 360, 25)
		else
			Autopilot.lateral(self, ctl, env, st, bearing, 25)
		end
		Autopilot.verticalSpeed(self, ctl, env, st, vsT, dt)
		local want = math.min(sp.cruise * 0.92, sp.vmo - 30, P.maxKt)
		if dGate < 9000 then
			want = math.min(want, math.max(sp.vref + 65, sp.cruise * 0.6))
		end
		if short > 0 then
			want = math.min(want, sp.v2 + 60) -- climb first
		end
		Autopilot.smoothSpeed(self, ctl, kts, want, dt)
		if target - st.y > 40 and kts < want + 10 then
			ctl.throttle = math.max(ctl.throttle, 0.92)
		end
		ctl.gearDown = false
		ctl.flaps = Autopilot.flapsFor(cfg, kts, if kts > sp.v2 + 25 then 1 else 2)
		if kts > want + 25 and vsT < 0 then
			ctl.speedbrake = 1
		end
		self.message = if circling then "climbing over the hills" else string.format("%s in %.0f km", self.destName, math.max(1, math.sqrt((s.x - st.x) ^ 2 + (s.z - st.z) ^ 2) / 1000))
		if dGate < math.max(1200, gs * 12) then
			setPhase(self, "join")
		end
		return
	end

	if self.phase == "join" then
		-- Over the start of the final approach. Round and down until low enough, then turn
		-- in toward the runway.
		local s = self.strip
		local j = self.join
		local before, cross = Autopilot.stripCoords(s, st.x, st.z)
		local err = Autopilot.wrap180(s.heading - trackOf(st))
		local fromC = Autopilot.bearingTo(j.cx, j.cz, st.x, st.z)
		local off = math.sqrt((j.cx - st.x) ^ 2 + (j.cz - st.z) ^ 2) / j.R - 1
		local low = st.y < j.alt + 90 or self.phaseT > 420
		if low and abs(err) < 40 and abs(before - j.d) < math.max(1500, gs * 18) and abs(cross) < 900 then
			local a = Autopilot.newLand(cfg, s, self.trim)
			a.phase = "final"
			a.thr, a.bias, a.appPitch = self.thr, self.bias, self.appPitch
			a.floor, a.captain = -math.huge, true
			self.ap = a
			setPhase(self, "land")
		end
		-- round the circle: along it, leaning in or out to stay on it
		Autopilot.lateral(self, ctl, env, st, (fromC + j.dir * (90 + clamp(off * 90, -50, 70))) % 360, 27)
		Autopilot.verticalSpeed(self, ctl, env, st, math.min(clamp((j.alt - st.y) * 0.07, -math.max(5, gs * 0.075), 5), (kts - sp.vref) * 0.35), dt)
		local want = math.min(math.max(sp.vref + 45, sp.v2 + 20), sp.cruise * 0.92)
		Autopilot.smoothSpeed(self, ctl, kts, want, dt)
		ctl.gearDown = false
		ctl.flaps = Autopilot.flapsFor(cfg, kts, math.min(2, nFlaps))
		if kts > want + 20 then
			ctl.speedbrake = 1
		end
		self.message = `lining up for {self.destName}`
		return
	end

	if self.phase == "land" then
		local s = self.strip
		if ap.phase == "intercept" then
			-- after a go-around: back round to the start of the approach
			self.ap, self.join = nil, nil
			setPhase(self, "enroute")
			return
		elseif ap.phase == "goaround" then
			updateFloor(self, st, { trackOf(st) }, 8000, P.marginM * 0.6, P.climbGradient, dt)
			ap.climbTo = math.max(ap.climbTo, self.floor)
		elseif ap.phase == "final" then
			local before = Autopilot.stripCoords(s, st.x, st.z)
			updateFloor(self, st, { Autopilot.bearingTo(st.x, st.z, s.x, s.z) }, clamp(before - 2500, 0, 4000), 45, 0.03, dt)
			ap.floor = if before > 3000 then self.floor else nil
		end
		Autopilot.step(ap, ctl, st, env, model, dt)
		self.trim, self.thr, self.bias, self.appPitch = ap.trim, ap.thr, ap.bias, ap.appPitch
		self.message = if ap.phase == "final" then "on final approach" elseif ap.phase == "goaround" then "going around" elseif ap.phase == "flare" then "touching down" elseif ap.phase == "rollout" then "braking" else ap.message
		if ap.done then
			setPhase(self, "arrived")
			self.message = "landed"
			self.landed = true
		end
		return
	end

	-- glide: the nose holds the speed, everything else gets it to the best place in reach
	local s = self.strip
	local before, cross = Autopilot.stripCoords(s, st.x, st.z)
	local agl = env.agl or 0
	local vg = sp.vref + 30 -- (some speed in hand for the flare)
	local dist = math.sqrt((s.x - st.x) ^ 2 + (s.z - st.z) ^ 2)
	local reach = (st.y - s.surfaceY) * 9
	ctl.throttle = 0
	self.thr = 0.3
	if dist < reach and before > 0 then
		local lined = abs(cross) < before * 0.8
		local trackT = if lined then s.heading - clamp(math.deg(math.atan2(cross, math.max(before * 0.35, 500))), -50, 50) else Autopilot.bearingTo(st.x, st.z, s.x, s.z)
		Autopilot.lateral(self, ctl, env, st, trackT, if agl < 60 then 6 else 25)
		self.message = "engines out, gliding to the runway"
		ctl.speedbrake = if lined and reach > dist * 2.2 then 1 else 0
	else
		Autopilot.lateral(self, ctl, env, st, st.heading, 10)
		self.message = "engines out, looking for a place to put it down"
	end
	local overWater = self.terrain(st.x, st.z) <= 0.5
	ctl.gearDown = agl < 220 and not overWater
	ctl.flaps = Autopilot.flapsFor(cfg, kts, math.min(2, nFlaps)) -- (more would only drag it down)
	-- the faster it is coming down, the higher the round-out starts
	if self.round or agl < math.max(12, (-st.vy - 0.6) / 0.16) and agl < 110 then
		if not self.round then
			self.round = true
			self.bias = self.appPitch
		end
		self.message = "brace"
		local err = -(0.6 + agl * 0.16) - st.vy
		self.bias = clamp(self.bias + err * 0.5 * dt, -10, 12)
		Autopilot.pitchFor(self, ctl, env, clamp(self.bias + err * 1.1, -10, 12), dt)
	else
		self.glideP = clamp((self.glideP or 0) + (kts - vg) * 0.06 * dt, -12, 6)
		self.appPitch = clamp(self.glideP + (kts - vg) * 0.25, -14, 9)
		Autopilot.pitchFor(self, ctl, env, self.appPitch, dt)
	end
end

return Captain
