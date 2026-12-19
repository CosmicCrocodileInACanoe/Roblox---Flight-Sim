--!strict
-- FlightModel: the complete aircraft force/moment model, independent of Roblox.
--
-- Inputs (per frame, all body axes, SI):
--   env.vax,vay,vaz   velocity of the CoM through the AIR (ground velocity minus wind)
--   env.vgx,vgy,vgz   velocity of the CoM relative to the GROUND
--   env.wx,wy,wz      angular velocity (rad/s)
--   env.ux,uy,uz      world "up" expressed in body axes (for buoyancy and attitude)
--   env.altitude      metres above sea level; env.agl metres of CoM above ground
--   env.gearHits[i]   { hit, dist, nx, ny, nz } from a ray cast down each strut
--   env.hullDepth[i]  metres each hull point is below the water surface (<= 0: dry)
-- Output: model.result.fx..fz (N) and mx..mz (N m) about the CoM, in body axes,
-- excluding gravity (the physics engine applies gravity itself).

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end

local Units = req("Units")
local Aero = req("Aero")
local Engine = req("Engine")
local Gear = req("Gear")
local Damage = req("Damage")
local Crash = req("Crash")

local FlightModel = {}
FlightModel.__index = FlightModel

local sqrt, abs, clamp = math.sqrt, math.abs, math.clamp

local function isFinite(x: number): boolean
	return x == x and x ~= math.huge and x ~= -math.huge
end

-- Interpolate a per-notch table at a continuous flap position (1-based).
local function notchLerp(t: { number }, pos: number): number
	local i = math.floor(pos)
	if i < 1 then
		return t[1]
	elseif i >= #t then
		return t[#t]
	end
	local f = pos - i
	return t[i] + (t[i + 1] - t[i]) * f
end
FlightModel.notchLerp = notchLerp

export type Controls = {
	pitch: number, -- -1..1, +1 nose up
	roll: number, -- -1..1, +1 roll right
	yaw: number, -- -1..1, +1 nose right
	throttle: number, -- 0..1
	flaps: number, -- notch index 1..N
	gearDown: boolean,
	brake: number, -- 0..1
	parkingBrake: boolean,
	speedbrake: number, -- 0..1
	reverse: boolean,
	trim: number, -- -1..1
	waterDrop: boolean, -- water bomber: tank doors open
	authority: number?, -- Free assist mode: multiplies elevator and aileron travel (default 1)
	nozzle: number?, -- VTOL (cfg.vtol): nozzle / rotor angle wanted, 0 = forward flight .. 1 = straight down
}

function FlightModel.newControls(): Controls
	return {
		pitch = 0, roll = 0, yaw = 0, throttle = 0, flaps = 1, gearDown = true,
		brake = 0, parkingBrake = false, speedbrake = 0, reverse = false, trim = 0,
		waterDrop = false, nozzle = 0,
	}
end

function FlightModel.newEnv(cfg: any): any
	local hits = {}
	for i = 1, #cfg.gear.units do
		hits[i] = { hit = false, dist = 0, nx = 0, ny = 1, nz = 0 }
	end
	local depths = {}
	for i = 1, #cfg.hullPoints do
		depths[i] = -1
	end
	return {
		vax = 0, vay = 0, vaz = 0,
		vgx = 0, vgy = 0, vgz = 0,
		wx = 0, wy = 0, wz = 0,
		ux = 0, uy = 1, uz = 0,
		altitude = 0, agl = 1000,
		gearHits = hits,
		hullDepth = depths,
	}
end

-- opts: { enginesRunning, gearDown, flaps, fuel }
function FlightModel.new(cfg: any, opts: any?)
	local o = opts or {}
	local self = setmetatable({}, FlightModel) :: any
	self.cfg = cfg
	self.fuel = o.fuel or cfg.fuel.initial
	-- water bomber tank (cfg.waterTank), kg on board
	self.water = if cfg.waterTank then math.clamp(o.water or 0, 0, cfg.waterTank.capacity) else 0
	self.engines = {}
	self.thrusts = {} -- N per engine this step (after any cross-shaft sharing)
	for i, e in cfg.engines do
		self.engines[i] = Engine.new(e, o.enginesRunning == true)
		self.thrusts[i] = 0
	end
	self.gears = Gear.derive(cfg.gear.units, cfg.mass, Units.G)
	local gearDown = if o.gearDown == nil then true else o.gearDown
	self.gearExtension = if gearDown then 1 else 0
	self.gearCommand = gearDown
	self.flapPos = o.flaps or 1
	self.speedbrakePos = 0
	-- VTOL: where the thrust points, 0 = straight back (forward flight) .. 1 = straight down
	self.nozzle = if cfg.vtol then clamp(o.nozzle or 0, 0, 1) else 0
	-- Helicopter (cfg.helicopter): the main rotor always pushes along body up (the
	-- thrust is "nozzled down" for good), and self.rotor is its speed, 0 (stopped) .. 1
	-- (flight rpm). It spins up with the engines and windmills in an autorotation.
	if cfg.helicopter then
		self.nozzle = 1
	end
	self.rotor = if cfg.helicopter and o.enginesRunning == true then 1 else 0
	self.elevator = 0
	self.aileron = 0
	self.rudder = 0
	-- toughness > 1 (easy mode) raises the landing gear's limits fully, but crash limits
	-- only a little (Crash.crashToughness); Crash.STRENGTH scales every airframe down.
	local tough = o.toughness or 1
	local crashTough = Crash.crashToughness(tough)
	local strength = Crash.STRENGTH
	local comps = {}
	for name, c in cfg.components do
		local copy = table.clone(c)
		copy.impactThreshold = c.impactThreshold * crashTough * strength.threshold
		copy.impactDestroy = c.impactDestroy * (1 + (crashTough - 1) * 0.6) * strength.destroy
		comps[name] = copy
	end
	self.landingLimits = {}
	for name, c in cfg.components do
		self.landingLimits[name] = {
			impactThreshold = c.impactThreshold * tough,
			impactDestroy = c.impactDestroy * (1 + (tough - 1) * 0.6),
		}
	end
	self.gearLimits, self.gLimit = cfg.gearLimits, cfg.gLimit
	if tough ~= 1 then
		local gl = cfg.gearLimits
		self.gearLimits = {
			sinkDegrade = gl.sinkDegrade * tough, sinkFail = gl.sinkFail * tough,
			sinkDetach = gl.sinkDetach * tough, sideSpeedFail = gl.sideSpeedFail * tough,
		}
		self.gLimit = cfg.gLimit * (1 + (tough - 1) * 0.5)
	end
	self.damageComps = comps
	-- (cfg.crashStrength: what the airframe is built from, hangar materials; 1 = aluminium)
	local built = math.clamp(cfg.crashStrength or 1, 0.3, 3)
	self.damageOpts = { breakApart = o.breakApart == true, wreckDv = strength.wreckDv * crashTough * built, breakupDv = strength.breakupDv * crashTough * built }
	self.damage = Damage.new(comps, self.damageOpts)
	self.failures = {} :: { [string]: any }
	self.mass = cfg.mass
	self.airborneTime = 0
	self.groundTime = 0
	self.touchdownCount = 0
	self.lastTouchdown = nil :: any
	self.wasInWater = {}
	for i = 1, #cfg.hullPoints do
		self.wasInWater[i] = false
	end
	self.panelResults = {}
	for i = 1, #cfg.aero.panels do
		self.panelResults[i] = Aero.newPanelResult()
	end
	self.result = {
		fx = 0, fy = 0, fz = 0, mx = 0, my = 0, mz = 0,
		alpha = 0, beta = 0, tas = 0, ias = 0, rho = 1.225,
		lift = 0, drag = 0, thrust = 0, gLoad = 1,
		stall = false, stallWarning = false, wheelsOnGround = 0, onGround = false,
		inWater = false, fault = false, waterImpact = 0,
		water = 0, scooping = false, dropping = false, dropRate = 0, refilling = false,
	}
	return self
end

-- Mark a failure. kind: "engine1", "engine2", "elevatorJam", "aileronJam", "rudderJam",
-- "gearStuck", "flapsJam", "fuelLeak", "leftWingDamage", plus the systems failures from
-- the Events menu: "throttleStuck", "trimRunawayUp" / "trimRunawayDown",
-- "speedbrakeStuck", "flapSplitLeft" / "flapSplitRight", "icing", "pitot",
-- "autopilotFail", "depressurised", "brakeFail", "steeringFail",
-- "reverserDeploy" (value = engine index) and "engineSurge" (value = engine index).
-- Turning off "trimRunawayUp/Down" or "flapSplitLeft/Right" clears "trimRunaway" / "flapSplit".
function FlightModel:setFailure(kind: string, on: boolean, value: number?)
	local f = self.failures
	if not on then
		if kind == "trimRunawayUp" or kind == "trimRunawayDown" then
			f.trimRunaway = nil
		elseif kind == "flapSplitLeft" or kind == "flapSplitRight" then
			f.flapSplit = nil
		end
		f[kind] = nil
		return
	end
	if kind == "throttleStuck" then
		f.throttleStuck = value or self.lastThrottle or 0.7
		return
	elseif kind == "trimRunawayUp" or kind == "trimRunawayDown" then
		-- runs toward full nose-up (+) or nose-down (-) trim
		f.trimRunaway = { dir = if kind == "trimRunawayUp" then 1 else -1, offset = 0 }
		return
	elseif kind == "flapSplitLeft" or kind == "flapSplitRight" then
		-- the flaps on one wing stop where they are; the other side still follows the lever
		f.flapSplit = { side = if kind == "flapSplitLeft" then -1 else 1, pos = self.flapPos }
		return
	elseif kind == "pitot" then
		f.pitot = {} -- the frozen reading is captured on the next step
		return
	elseif kind == "depressurised" then
		f.depressurised = { t = 0 }
		return
	elseif kind == "reverserDeploy" then
		f.reverserDeploy = value or 1
		return
	elseif kind == "engineSurge" then
		f.engineSurge = { index = value or 1, t = 0, calm = 0 }
		return
	end
	if kind == "engine1" or kind == "engine2" then
		-- engine1 = the left-most engine, engine2 = the right-most (works for 2 or 4 engines)
		local best, bestX = nil, nil
		for i, ec in self.cfg.engines do
			local x = ec.pos[1]
			if bestX == nil or (kind == "engine1" and x < bestX) or (kind == "engine2" and x > bestX) then
				best, bestX = i, x
			end
		end
		if best and self.engines[best] then
			Engine.fail(self.engines[best], false)
		end
	elseif kind == "elevatorJam" then
		f.elevatorJam = self.elevator
		return
	elseif kind == "aileronJam" then
		f.aileronJam = self.aileron
		return
	elseif kind == "rudderJam" then
		f.rudderJam = self.rudder
		return
	elseif kind == "leftWingDamage" then
		Damage.hurt(self.damage, "LeftWing", 0.45, false)
	end
	f[kind] = true
end

FlightModel.CABIN_LIMIT_M = 3048 -- 10,000 ft
FlightModel.HYPOXIA_ONSET_S = 40 -- time above the limit before inputs start to fade
FlightModel.TRIM_RUNAWAY_RATE = 0.08 -- trim units per second
FlightModel.SURGE_RECOVER_S = 3
FlightModel.ICING = { dCl = 0.12, stallDeg = 5, dCd = 0.025 }

-- Pitot tube blocked (drain hole too), static port open: the trapped total pressure
-- stays put, so the airspeed reading no longer follows the real speed. Climbing makes
-- it read high (it acts like an altimeter), descending makes it read low.
-- `state` is the failure table; the first call freezes the reading. m/s in and out.
function FlightModel.blockedPitotIas(state: any, ias: number, altitude: number): number
	local function staticPressure(h: number): number
		return 101325 * math.max(0.01, 1 - 2.25577e-5 * h) ^ 5.25588
	end
	if state.total == nil then
		state.total = staticPressure(altitude) + 0.5 * 1.225 * ias * ias
	end
	local q = state.total - staticPressure(altitude)
	return if q > 0 then math.sqrt(2 * q / 1.225) else 0
end

-- Fix all: every component back to full health and attached, every failure cleared.
-- Engines that failed (fire, flame-out, torn off) run again at idle; an engine the pilot
-- shut down stays off. Fuel, water, gear and flaps positions are kept.
function FlightModel:repairAll()
	self.damage = Damage.new(self.damageComps, self.damageOpts)
	self.failures = {}
	for _, e in self.engines do
		if e.failed then
			e.failed = false
			e.fire = false
			e.starting = false
			e.running = true
			e.n1 = math.max(e.n1, e.cfg.idleN1)
		end
		e.fire = false
	end
end

function FlightModel:startEngines()
	for i, e in self.engines do
		if Damage.isAttached(self.damage, self.cfg.engines[i].component) and not e.failed then
			Engine.start(e)
		end
	end
end

function FlightModel:stopEngines()
	for _, e in self.engines do
		Engine.stop(e)
	end
end

function FlightModel:enginesRunning(): boolean
	for _, e in self.engines do
		if e.running then
			return true
		end
	end
	return false
end

function FlightModel:currentMass(): number
	local cfg = self.cfg
	local m = cfg.mass - (cfg.fuel.initial - self.fuel) + (self.water or 0)
	for name, c in self.damage.components do
		if c.state == "detached" then
			m -= c.cfg.mass
		else
			m -= (c.cfg.mass or 0) * (c.lostFraction or 0)
		end
	end
	return math.max(m, cfg.mass * 0.3)
end

-- Advance systems and compute forces. Returns self.result.
function FlightModel:step(env: any, ctl: Controls, dt: number)
	local cfg = self.cfg
	local aero = cfg.aero
	local dmg = self.damage
	local r = self.result
	local fails = self.failures

	if dt <= 0 or dt ~= dt then
		dt = 1 / 60
	end
	dt = math.min(dt, 0.1)

	local altitude = env.altitude
	local rho = Units.airDensity(altitude)
	local sigmaRho = rho / 1.225
	local vax, vay, vaz = env.vax, env.vay, env.vaz
	local wx, wy, wz = env.wx, env.wy, env.wz
	local tas = sqrt(vax * vax + vay * vay + vaz * vaz)
	local ias = tas * sqrt(sigmaRho)
	r.rho, r.tas, r.ias = rho, tas, ias
	r.alpha = math.atan2(-vay, math.max(-vaz, 0.1))
	r.beta = if tas > 1 then math.asin(clamp(vax / tas, -1, 1)) else 0
	r.iasIndicated = ias
	local pitot = fails.pitot
	if type(pitot) == "table" then
		r.iasIndicated = FlightModel.blockedPitotIas(pitot, ias, altitude)
	end

	local anyGround = false
	for _, g in self.gears do
		if g.onGround then
			anyGround = true
			break
		end
	end

	-- Systems ---------------------------------------------------------------
	-- Flaps
	local flapLabels = aero.flaps.labels
	local flapCmd = clamp(ctl.flaps, 1, #flapLabels)
	if not fails.flapsJam then
		local rate = dt / aero.flaps.travelTime
		self.flapPos += clamp(flapCmd - self.flapPos, -rate, rate)
	end
	-- Gear (weight-on-wheels interlock prevents retraction on the ground)
	local gearCmd = ctl.gearDown
	if anyGround or cfg.gear.fixed then
		-- weight on wheels, or fixed (non-retracting) gear
		gearCmd = true
	end
	self.gearCommand = gearCmd
	if not fails.gearStuck then
		local rate = dt / cfg.gear.retractTime
		self.gearExtension = clamp(self.gearExtension + (if gearCmd then rate else -rate), 0, 1)
	end
	-- Speedbrake
	local sbCmd = if fails.speedbrakeStuck then 1 else ctl.speedbrake
	self.speedbrakePos += clamp(sbCmd - self.speedbrakePos, -dt, dt)
	-- VTOL nozzles (or tilting rotors) swing over cfg.vtol.travelTime from end to end
	local vt = cfg.vtol
	if cfg.helicopter then
		self.nozzle = 1
	elseif vt then
		local rate = dt / (vt.travelTime or 3)
		self.nozzle += clamp(clamp(ctl.nozzle or 0, 0, 1) - self.nozzle, -rate, rate)
	end
	r.nozzle = self.nozzle
	-- Control surfaces (rate limited; jammed surfaces stay put)
	local surfRate = math.rad(70) * dt * math.max(1, ctl.authority or 1)
	local authority = clamp(ctl.authority or 1, 0.5, 2.5)
	local elevTarget = clamp(ctl.pitch, -1, 1) * aero.elevator.maxDeflection * authority
	local ailTarget = clamp(ctl.roll, -1, 1) * aero.aileron.maxDeflection * authority
	local rudTarget = clamp(ctl.yaw, -1, 1) * aero.rudder.maxDeflection
	-- Cabin pressure lost: above 10,000 ft the pilot slowly gets hypoxic and their
	-- inputs fade. Below it they recover (twice as fast as it came on).
	r.hypoxia, r.cabinWarning = 0, false
	local dp = fails.depressurised
	if type(dp) == "table" then
		local high = env.altitude > FlightModel.CABIN_LIMIT_M
		dp.t = if high then dp.t + dt else math.max(0, dp.t - 2 * dt)
		local hyp = clamp((dp.t - FlightModel.HYPOXIA_ONSET_S) / 40, 0, 0.7)
		r.hypoxia, r.cabinWarning = hyp, high
		elevTarget *= 1 - hyp
		ailTarget *= 1 - hyp
		rudTarget *= 1 - hyp
	end
	if fails.elevatorJam then
		elevTarget = fails.elevatorJam
	end
	if fails.aileronJam then
		ailTarget = fails.aileronJam
	end
	if fails.rudderJam then
		rudTarget = fails.rudderJam
	end
	self.elevator += clamp(elevTarget - self.elevator, -surfRate, surfRate)
	self.aileron += clamp(ailTarget - self.aileron, -surfRate, surfRate)
	self.rudder += clamp(rudTarget - self.rudder, -surfRate, surfRate)
	-- Trim runaway: the stabiliser trim motor runs toward full deflection (~12 s)
	local trim = clamp(ctl.trim, -1, 1)
	local tr = fails.trimRunaway
	if type(tr) == "table" then
		tr.offset = clamp(tr.offset + tr.dir * FlightModel.TRIM_RUNAWAY_RATE * dt, -2, 2)
		trim = clamp(trim + tr.offset, -1, 1)
	end
	r.trim = trim
	local elevTotal = self.elevator + trim * aero.trim.maxDeflection

	-- Accumulators
	local fx, fy, fz, mx, my, mz = 0, 0, 0, 0, 0, 0

	-- Engines ---------------------------------------------------------------
	local totalThrust, fuelFlow = 0, 0
	-- afterburners light for the take-off run and with the gear up, never on an approach
	local reheatAllowed = anyGround or not ctl.gearDown
	local hasFuel = self.fuel > 0
	self.lastThrottle = ctl.throttle
	local throttle = if type(fails.throttleStuck) == "number" then fails.throttleStuck else ctl.throttle
	local surge = fails.engineSurge
	r.surging = false
	local thrusts = self.thrusts
	for i, e in self.engines do
		local ecfg = cfg.engines[i]
		local compState = Damage.state(dmg, ecfg.component)
		if (compState == "failed" or compState == "detached") and not e.failed then
			Engine.fail(e, compState == "failed")
		end
		local thrust = 0
		if compState ~= "detached" then
			-- an uncommanded reverser deployment opens in the air too
			local unlocked = fails.reverserDeploy == i
			local revCmd = ctl.reverse or unlocked
			local revAllowed = anyGround or unlocked
			thrust = Engine.update(e, throttle, revCmd, revAllowed, sigmaRho, tas, hasFuel, dt, reheatAllowed, tas / Units.speedOfSound(altitude))
			if compState == "degraded" then
				thrust *= 0.7
			end
			-- Compressor stall: thrust surges and sags while the throttle is up. Holding
			-- it below 40% for 3 s lets the engine recover.
			if type(surge) == "table" and surge.index == i and e.running then
				surge.t += dt
				if throttle < 0.4 then
					surge.calm += dt
				else
					surge.calm = 0
				end
				if surge.calm >= FlightModel.SURGE_RECOVER_S then
					fails.engineSurge = nil
				else
					local ph = surge.t
					thrust *= 0.3 + 0.7 * (0.5 + 0.5 * math.sin(ph * 9.1)) * (0.5 + 0.5 * math.cos(ph * 1.7))
					r.surging = true
				end
			end
		end
		fuelFlow += e.fuelFlow
		totalThrust += thrust
		thrusts[i] = thrust
	end
	-- A tiltrotor's two rotors are joined by a cross-shaft: if one engine stops, the
	-- other drives both rotors at half power each, so the aircraft doesn't roll over.
	if vt and vt.crossShaft then
		local sum, n = 0, 0
		for i, ecfg in cfg.engines do
			if ecfg.vectored and Damage.isAttached(dmg, ecfg.component) then
				sum += thrusts[i]
				n += 1
			end
		end
		for i, ecfg in cfg.engines do
			if ecfg.vectored and Damage.isAttached(dmg, ecfg.component) then
				thrusts[i] = sum / n
			end
		end
	end
	local heli = cfg.helicopter
	r.rotorRpm, r.autorotating, r.tailRotorLost = 0, false, false
	if heli then
		FlightModel.helicopterRotor(self, thrusts, env, tas, rho, dt)
	end
	for i, ecfg in cfg.engines do
		local thrust = thrusts[i]
		local ax, ay, az = ecfg.axis[1], ecfg.axis[2], ecfg.axis[3]
		if vt and ecfg.vectored then
			-- swing the thrust line down about the body x axis (back -> down)
			local th = self.nozzle * math.rad(vt.maxDeg or 90)
			local c, sn = math.cos(th), math.sin(th)
			ay, az = ay * c - az * sn, ay * sn + az * c
		end
		local tx, ty, tz = ax * thrust, ay * thrust, az * thrust
		local px, py, pz = ecfg.pos[1], ecfg.pos[2], ecfg.pos[3]
		fx += tx
		fy += ty
		fz += tz
		mx += py * tz - pz * ty
		my += pz * tx - px * tz
		mz += px * ty - py * tx
	end
	if fails.fuelLeak then
		fuelFlow += 12
	end
	self.fuel = math.max(0, self.fuel - fuelFlow * dt)
	r.thrust = totalThrust

	-- VTOL reaction controls: with the thrust pointed down there is no airflow over the
	-- tail, so small jets at the nose, tail and wingtips (bleed air from the engine, or
	-- the rotors tilting and changing pitch) turn the aircraft, and damp its rotation.
	-- They fade in with the nozzles and need the engine running.
	r.hoverControl = 0
	if vt then
		local power = 0
		for i, e in self.engines do
			if e.running and cfg.engines[i].vectored then
				power = math.max(power, e.n1 / 100)
			end
		end
		local k = power * clamp(self.nozzle * 2, 0, 1)
		-- a helicopter's cyclic and tail rotor work as long as the rotor turns, whatever
		-- the collective (throttle) is doing
		if heli then
			k = self.rotor
		end
		r.hoverControl = k
		if k > 0 then
			local rc, rd = vt.rcs, vt.rcsDamp
			mx += k * (rc.pitch * clamp(ctl.pitch, -1, 1) - rd.pitch * wx)
			mz += k * (-rc.roll * clamp(ctl.roll, -1, 1) - rd.roll * wz)
			if r.tailRotorLost then
				-- no tail rotor: nothing holds the heading against the main rotor's
				-- torque, so the body spins (faster the harder the rotor works); the fin
				-- still helps a little at speed
				local work = clamp(totalThrust / math.max(1, cfg.mass * Units.G), 0, 1.5)
				my += k * (rc.yaw * 0.7 * work - rd.yaw * 0.25 * wy)
			else
				my += k * (-rc.yaw * clamp(ctl.yaw, -1, 1) - rd.yaw * wy)
			end
		end
	end

	-- Aerodynamic panels ------------------------------------------------------
	local inducedFactor, liftBonus = 1, 1
	if aero.groundEffect then
		inducedFactor, liftBonus = Aero.groundEffect(env.agl, aero.wingSpan)
	end
	local flapCl = notchLerp(aero.flaps.dCl, self.flapPos)
	local flapCd = notchLerp(aero.flaps.dCd, self.flapPos)
	local flapStall = math.rad(notchLerp(aero.flaps.dStallDeg, self.flapPos))
	local flapCm = notchLerp(aero.flaps.dCm, self.flapPos)
	local sb = self.speedbrakePos
	local split = fails.flapSplit
	local splitCl, splitCd, splitStall, splitCm = 0, 0, 0, 0
	if type(split) == "table" then
		splitCl = notchLerp(aero.flaps.dCl, split.pos)
		splitCd = notchLerp(aero.flaps.dCd, split.pos)
		splitStall = math.rad(notchLerp(aero.flaps.dStallDeg, split.pos))
		splitCm = notchLerp(aero.flaps.dCm, split.pos)
	end
	local iced = fails.icing == true
	local totalLift, totalDrag = 0, 0
	local maxSigma, wingAlphaMax, stallAlpha = 0, -math.huge, 0
	for i, p in aero.panels do
		local pr = self.panelResults[i]
		local eff = Damage.effectiveness(dmg, p.component)
		if eff <= 0 then
			pr.fx, pr.fy, pr.fz, pr.mx, pr.lift, pr.drag, pr.alpha, pr.sigma = 0, 0, 0, 0, 0, 0, 0, 0
			continue
		end
		local rx, ry, rz = p.pos[1], p.pos[2], p.pos[3]
		-- local air velocity = v_air + omega x r
		local lvx = vax + (wy * rz - wz * ry)
		local lvy = vay + (wz * rx - wx * rz)
		local lvz = vaz + (wx * ry - wy * rx)
		local cl0Add, stallAdd, dCl, dCd, dCm, ind, scale = 0, 0, 0, 0, 0, 1, eff
		if p.role == "wing" then
			local fCl, fStall, fCd, fCm = flapCl, flapStall, flapCd, flapCm
			if type(split) == "table" and p.side == split.side then
				fCl, fStall, fCd, fCm = splitCl, splitStall, splitCd, splitCm
			end
			cl0Add = fCl + sb * aero.speedbrake.dCl
			stallAdd = fStall
			dCd = fCd + sb * aero.speedbrake.dCd
			dCm = fCm
			if iced then
				-- rough ice on the leading edge: less lift, more drag, stalls sooner
				local ice = FlightModel.ICING
				cl0Add -= ice.dCl
				stallAdd -= math.rad(ice.stallDeg)
				dCd += ice.dCd
			end
			-- side -1 = left wing. Roll right (+aileron) raises left-wing lift.
			dCl = -p.side * self.aileron * aero.aileron.clPerRad
			ind = inducedFactor
			scale = eff * liftBonus
		elseif p.role == "hstab" then
			dCl = -elevTotal * aero.elevator.clPerRad
			if iced then
				dCd = FlightModel.ICING.dCd * 0.5
				scale = eff * 0.85
			end
		elseif p.role == "vstab" then
			dCl = -self.rudder * aero.rudder.clPerRad
		elseif p.role == "canard" then
			-- an all-moving canard (hangar add-on) ahead of the centre of mass: nose-up
			-- elevator lifts it, the opposite way to the tailplane
			dCl = elevTotal * aero.elevator.clPerRad * 0.5
		end
		Aero.panel(p, lvx, lvy, lvz, rho, cl0Add, stallAdd, dCl, dCd, dCm, scale, ind, pr)
		-- Damaged panels also produce extra drag.
		local extraDrag = 0
		if eff < 1 then
			extraDrag = pr.q * p.area * 0.04 * (1 - eff)
			local v = sqrt(lvx * lvx + lvy * lvy + lvz * lvz)
			if v > 0.1 then
				pr.fx -= extraDrag * lvx / v
				pr.fy -= extraDrag * lvy / v
				pr.fz -= extraDrag * lvz / v
			end
		end
		fx += pr.fx
		fy += pr.fy
		fz += pr.fz
		mx += ry * pr.fz - rz * pr.fy + pr.mx
		my += rz * pr.fx - rx * pr.fz
		mz += rx * pr.fy - ry * pr.fx
		totalLift += pr.lift
		totalDrag += pr.drag + extraDrag
		if p.role == "wing" then
			if pr.sigma > maxSigma then
				maxSigma = pr.sigma
			end
			if pr.alpha > wingAlphaMax then
				wingAlphaMax = pr.alpha
				stallAlpha = p.alphaStall + stallAdd
			end
		end
	end

	-- Fuselage / gear / damage drag ---------------------------------------------
	local bd = aero.bodyDrag
	local dfx = Aero.bodyDrag(vax, rho, bd.x)
	local dfy = Aero.bodyDrag(vay, rho, bd.y)
	local dfz = Aero.bodyDrag(vaz, rho, bd.z)
	if tas > 0.1 and self.gearExtension > 0 then
		local gq = 0.5 * rho * tas * aero.gearDragArea * self.gearExtension
		dfx -= gq * vax
		dfy -= gq * vay
		dfz -= gq * vaz
	end
	local bpx, bpy, bpz = aero.bodyDragPos[1], aero.bodyDragPos[2], aero.bodyDragPos[3]
	fx += dfx
	fy += dfy
	fz += dfz
	mx += bpy * dfz - bpz * dfy
	my += bpz * dfx - bpx * dfz
	mz += bpx * dfy - bpy * dfx
	totalDrag += sqrt(dfx * dfx + dfy * dfy + dfz * dfz)

	-- Compressibility (wave) drag: past the critical Mach number drag climbs steeply up
	-- to the sound barrier, then eases off a little once supersonic. Only aircraft built
	-- for it (a low aero.waveDrag.peak) get through; everything else hits a wall.
	local mach = tas / Units.speedOfSound(altitude)
	r.mach = mach
	local wd = aero.waveDrag
	local mcrit = (wd and wd.mcrit) or 0.8
	if mach > mcrit and tas > 0.1 then
		local peak = (wd and wd.peak) or 0.06
		local cdw
		if mach < 1.05 then
			local t = (mach - mcrit) / (1.05 - mcrit)
			cdw = peak * t * t
		else
			cdw = peak * math.max(0.55, 1.05 / mach)
		end
		local dq = 0.5 * rho * tas * aero.wingArea * cdw
		local wfx, wfy, wfz = -dq * vax, -dq * vay, -dq * vaz
		fx += wfx
		fy += wfy
		fz += wfz
		totalDrag += dq * tas
	end

	-- Small extra aerodynamic rotational damping
	local ed = aero.extraDamping
	local dampScale = rho * tas
	mx -= ed.pitch * dampScale * wx
	my -= ed.yaw * dampScale * wy
	mz -= ed.roll * dampScale * wz

	-- Landing gear -------------------------------------------------------------
	local friction = cfg.gear.friction
	local gs = sqrt(env.vgx * env.vgx + env.vgz * env.vgz)
	local wheelsOnGround = 0
	local brake = if ctl.parkingBrake then 1 else clamp(ctl.brake, 0, 1)
	if fails.brakeFail then
		brake = 0
	end
	local gearActive = self.gearExtension > 0.98
	local touchdownNow = false
	for i, g in self.gears do
		local u = g.cfg
		local st = Damage.state(dmg, u.component)
		local active = gearActive and st ~= "detached" and st ~= "failed"
		local stiff = if st == "degraded" then 0.8 else 1
		local brakeScale = if st == "degraded" then 0.5 else 1
		local hit = env.gearHits[i]
		local px, py, pz = u.pos[1], u.pos[2], u.pos[3]
		local pvx = env.vgx + (wy * pz - wz * py)
		local pvy = env.vgy + (wz * px - wx * pz)
		local pvz = env.vgz + (wx * py - wy * px)
		local steer = 0
		if u.steerMaxDeg > 0 and not fails.steeringFail then
			local t = clamp(gs / 35, 0, 1)
			steer = clamp(ctl.yaw, -1, 1) * math.rad(u.steerMaxDeg + (u.steerHighSpeedDeg - u.steerMaxDeg) * t)
		end
		Gear.step(g, active, hit.hit, hit.dist, hit.nx, hit.ny, hit.nz, pvx, pvy, pvz, steer, if u.brakes then brake else 0, friction, stiff, brakeScale, dt)
		if g.onGround then
			wheelsOnGround += 1
			fx += g.fx
			fy += g.fy
			fz += g.fz
			mx += g.cpy * g.fz - g.cpz * g.fy
			my += g.cpz * g.fx - g.cpx * g.fz
			mz += g.cpx * g.fy - g.cpy * g.fx
			if not g.wasOnGround then
				local outcome = Damage.applyGearTouchdown(dmg, u.component, g.touchdownSink, g.touchdownSide, self.gearLimits)
				if self.airborneTime > 1.0 then
					touchdownNow = true
				end
				if outcome then
					r.lastGearOutcome = outcome
				end
			elseif g.bottomed and g.compressionRate > 1.5 then
				-- a bottomed strut is part of the landing: judged by the landing limits
				-- (full assist toughness), not the harsher crash ones
				local lc = self.landingLimits[u.component]
				if lc then
					Damage.hurt(dmg, u.component, Damage.impactAmount(lc, g.compressionRate * 3))
				end
			end
		end
	end
	r.wheelsOnGround = wheelsOnGround
	r.onGround = wheelsOnGround > 0

	if touchdownNow then
		local sink, side = 0, 0
		for _, g in self.gears do
			if g.onGround then
				sink = math.max(sink, g.touchdownSink)
				side = math.max(side, g.touchdownSide)
			end
		end
		self.touchdownCount += 1
		self.lastTouchdown = { sink = sink, side = side, airborneTime = self.airborneTime, index = self.touchdownCount }
	end
	if wheelsOnGround > 0 then
		self.groundTime += dt
		self.airborneTime = 0
	else
		self.airborneTime += dt
		self.groundTime = 0
	end

	-- Water (ditching, or floats on a seaplane) ----------------------------------------
	-- Hull points marked "float" (5th field) are planing float bottoms: strong buoyancy,
	-- little drag along the keel (less as the floats rise onto the step), firm sideways
	-- grip, and only a hard vertical arrival hurts. Any other point in the water is a
	-- ditching.
	local inWater, onFloats = false, false
	local hull = cfg.hullPoints
	local mass = self:currentMass()
	local buoyPerMetre = mass * Units.G / (#hull * 1.3)
	local wf = cfg.water
	local nFloat = 0
	for _, hp in hull do
		if hp[5] == "float" then
			nFloat += 1
		end
	end
	local floatBuoy = if nFloat > 0 then mass * Units.G / (nFloat * ((wf and wf.restDepth) or 0.35)) else 0
	r.waterImpact = 0
	for i, hp in hull do
		local depth = env.hullDepth[i]
		local px, py, pz = hp[1], hp[2], hp[3]
		local isFloat = hp[5] == "float"
		if depth and depth > 0 and isFloat then
			onFloats = true
			local pvx = env.vgx + (wy * pz - wz * py)
			local pvy = env.vgy + (wz * px - wx * pz)
			local pvz = env.vgz + (wx * py - wy * px)
			local d = math.min(depth, 1.5)
			-- planing lift: moving floats ride higher than floating ones
			local hump = (wf and wf.humpSpeed) or 9
			local b = floatBuoy * d * (1 + 0.8 * math.min(1, (abs(env.vgz) / hump) ^ 2))
			local bx, by, bz = env.ux * b, env.uy * b, env.uz * b
			local keel = (wf and wf.keelDrag) or 0.03
			local side = (wf and wf.sideDrag) or 1.2
			local heave = (wf and wf.heaveDamping) or 0.8
			local speed = sqrt(pvx * pvx + pvy * pvy + pvz * pvz)
			-- planing: past the hump speed the floats ride on the step and drag falls away
			local plane = 1 / (1 + (abs(pvz) / hump) ^ 2)
			local q = 0.5 * 1000 * speed * math.min(d, 1)
			bx -= q * side * pvx
			by -= q * heave * pvy
			bz -= q * keel * (0.15 + plane) * pvz
			-- heavy hulls also need damping that does not vanish at low speed, or they bob
			-- for ever (water.linearDamping: 1/s, shared over the float points)
			if wf and wf.linearDamping then
				by -= wf.linearDamping * mass / nFloat * pvy
			end
			fx += bx
			fy += by
			fz += bz
			mx += py * bz - pz * by
			my += pz * bx - px * bz
			mz += px * by - py * bx
			if not self.wasInWater[i] then
				local vDown = -(pvx * env.ux + pvy * env.uy + pvz * env.uz)
				local severity = math.max(0, vDown - ((wf and wf.safeSink) or 2.5)) * 1.6
				r.waterImpact = math.max(r.waterImpact, math.max(0, vDown) * 0.6)
				if hp[4] and severity > 0 then
					Damage.applyImpact(dmg, hp[4], severity)
				end
			end
			self.wasInWater[i] = true
		elseif depth and depth > 0 then
			inWater = true
			local pvx = env.vgx + (wy * pz - wz * py)
			local pvy = env.vgy + (wz * px - wx * pz)
			local pvz = env.vgz + (wx * py - wy * px)
			local d = math.min(depth, 2.5)
			local b = buoyPerMetre * d
			local bx, by, bz = env.ux * b, env.uy * b, env.uz * b
			local speed = sqrt(pvx * pvx + pvy * pvy + pvz * pvz)
			local dragK = 0.5 * 1000 * speed * 0.9 * math.min(d, 1)
			bx -= dragK * pvx
			by -= dragK * pvy
			bz -= dragK * pvz
			fx += bx
			fy += by
			fz += bz
			mx += py * bz - pz * by
			my += pz * bx - px * bz
			mz += px * by - py * bx
			if not self.wasInWater[i] then
				-- Water entry: vertical component hurts most.
				local vDown = -(pvx * env.ux + pvy * env.uy + pvz * env.uz)
				local hv = sqrt(math.max(0, speed * speed - vDown * vDown))
				local severity = math.max(0, vDown) * 1.6 + hv * 0.18
				r.waterImpact = math.max(r.waterImpact, severity)
				if hp[4] then
					Damage.applyImpact(dmg, hp[4], severity)
				end
			end
			if hp[4] and string.find(hp[4], "Engine") then
				for ei, ecfg in cfg.engines do
					if ecfg.component == hp[4] and self.engines[ei].running then
						Engine.fail(self.engines[ei], false)
					end
				end
			end
			self.wasInWater[i] = true
		else
			self.wasInWater[i] = false
		end
	end
	r.inWater = inWater
	r.onFloats = onFloats

	-- Water bomber tank (cfg.waterTank) -------------------------------------------------
	-- Scooping: skimming the sea on the hull above scoopMinKt fills the tank through two
	-- probes behind the step. Picking the water up costs its momentum, which shows up as
	-- drag (mdot * v), so a scoop run needs power. Parked on the ground (env.refillAllowed,
	-- at an airport) a hose refills it. Holding ctl.waterDrop with the tank doors open
	-- dumps the load at dropRate.
	local tank = cfg.waterTank
	r.scooping, r.dropping, r.dropRate, r.refilling = false, false, 0, false
	if tank then
		local water = self.water
		local fwd = -env.vgz -- m/s along the nose
		local kt = fwd * Units.KTS_PER_MPS
		local hullOk = Damage.isAttached(dmg, tank.component or "Fuselage")
		if onFloats and not inWater and hullOk and kt >= tank.scoopMinKt and water < tank.capacity and not ctl.waterDrop then
			local add = math.min(tank.scoopRate * dt, tank.capacity - water)
			water += add
			r.scooping = true
			local mdot = add / dt
			fz += mdot * fwd -- body +z is aft: drag
		elseif r.onGround and gs < 1.5 and env.refillAllowed == true and water < tank.capacity then
			water = math.min(tank.capacity, water + (tank.refillRate or 500) * dt)
			r.refilling = true
		end
		if ctl.waterDrop and water > 0 and not r.onGround and not onFloats then
			local out = math.min(tank.dropRate * dt, water)
			water -= out
			r.dropping = true
			r.dropRate = out / dt
		end
		self.water = water
	end
	r.water = self.water

	-- Load factor along body up (aero + thrust + gear, i.e. what the airframe feels)
	local gLoad = fy / (mass * Units.G)
	r.gLoad = gLoad
	if not r.onGround then
		Damage.applyOverG(dmg, abs(gLoad), self.gLimit, dt)
	end

	r.lift, r.drag = totalLift, totalDrag
	r.stall = maxSigma > 0.25
	r.stallWarning = (not r.onGround) and wingAlphaMax > stallAlpha - math.rad(2.5)
	-- hovering on its jets (slow, nozzles down) a VTOL's wing isn't holding it up, so a
	-- "stall" means nothing: no warning
	if vt and self.nozzle > 0.3 and tas < 45 then
		r.stall, r.stallWarning = false, false
	end
	-- a helicopter's "wing" is its rotor: it never stalls like a plane
	if cfg.helicopter then
		r.stall, r.stallWarning = false, false
	end
	r.wingAlpha = if wingAlphaMax == -math.huge then 0 else wingAlphaMax
	r.stallAlpha = stallAlpha
	r.fuelFlow = fuelFlow

	-- Numerical safety -------------------------------------------------------------
	if isFinite(fx) and isFinite(fy) and isFinite(fz) and isFinite(mx) and isFinite(my) and isFinite(mz) then
		-- Clamp to physically justified limits: 40 g linear, generous angular.
		local maxF = mass * Units.G * 40
		local fm = sqrt(fx * fx + fy * fy + fz * fz)
		if fm > maxF then
			local s = maxF / fm
			fx, fy, fz = fx * s, fy * s, fz * s
		end
		local maxM = mass * Units.G * 40 * 30
		local mm = sqrt(mx * mx + my * my + mz * mz)
		if mm > maxM then
			local s = maxM / mm
			mx, my, mz = mx * s, my * s, mz * s
		end
		r.fx, r.fy, r.fz, r.mx, r.my, r.mz = fx, fy, fz, mx, my, mz
		r.fault = false
	else
		r.fx, r.fy, r.fz, r.mx, r.my, r.mz = 0, 0, 0, 0, 0, 0
		r.fault = true
	end
	return r
end

-- Helicopter rotor, once per step (cfg.helicopter). Turns the engines' output into
-- main-rotor lift, in place in `thrusts`:
--   * rotor speed: spins up with a running engine (about rotorSpinUp s), runs down
--     when every engine stops, and windmills back up in a descent (autorotation)
--   * twin engines share one gearbox: with one stopped the other gives emergency power
--   * translational lift: a little more lift once moving faster than ~15 kt
--   * autorotation: with no power, air coming up through the spinning rotor holds
--     it up like a parachute, so it comes down at a survivable rate, not a fall
--   * a torn-off main rotor gives no lift at all; a lost tail rotor (torn off, or the
--     "tailRotor" failure) leaves the body spinning (see the reaction controls)
function FlightModel.helicopterRotor(self: any, thrusts: { number }, env: any, tas: number, rho: number, dt: number)
	local cfg, r, dmg = self.cfg, self.result, self.damage
	local hc = cfg.helicopter
	local anyRunning, running, n = false, 0, 0
	for i, e in self.engines do
		n += 1
		if e.running then
			anyRunning = true
			running += 1
		end
	end
	local rotorOn = Damage.isAttached(dmg, hc.rotorComponent or "MainRotor")
	if hc.tandem and not Damage.isAttached(dmg, "RearRotor") then
		rotorOn = false
	end
	-- descent rate through the rotor (along body up), m/s, positive coming down
	local vUp = env.vgx * (env.ux or 0) + env.vgy * (env.uy or 1) + env.vgz * (env.uz or 0)
	local sink = math.max(0, -vUp)
	local target = 0
	if not rotorOn then
		target = 0
	elseif anyRunning then
		target = 1
	elseif not r.onGround then
		target = clamp(sink / 6, 0, 0.95)
	end
	local tau = if target > self.rotor then (hc.rotorSpinUp or 4) else (if anyRunning then 2 else 7)
	if not rotorOn then
		self.rotor = 0
	else
		self.rotor += (target - self.rotor) * clamp(dt / tau, 0, 1)
	end
	r.rotorRpm = self.rotor * 100
	-- one engine of two out: the other runs at its emergency rating
	local oei = if n > 1 and running > 0 and running < n then (hc.oeiBoost or 1.5) else 1
	-- translational lift: up to +10% between about 15 and 40 kt
	local etl = 1 + 0.1 * clamp((tas - 8) / 12, 0, 1)
	for i, ecfg in cfg.engines do
		if ecfg.vectored then
			thrusts[i] = if rotorOn then thrusts[i] * oei * etl * clamp(self.rotor / 0.6, 0, 1) else 0
		end
	end
	-- autorotation: no power, the windmilling rotor brakes the descent
	if rotorOn and not anyRunning and not r.onGround and self.rotor > 0.05 then
		local disc = math.pi * hc.rotorRadius * hc.rotorRadius
		local lift = 0.5 * rho * sink * sink * disc * (hc.autorotationCd or 1.6) * self.rotor
		-- and a little forward glide makes it better (the rotor flies like a wing)
		lift *= 1 + 0.6 * clamp(tas / 30, 0, 1)
		lift = math.min(lift, cfg.mass * Units.G * 1.3)
		-- the flare: pulling the collective up (throttle above the middle) trades the
		-- spinning rotor's energy for a big push, enough to cushion the touchdown, but
		-- the rotor slows down quickly while it does
		local pull = clamp((self.lastThrottle or 0) * 2 - 1, 0, 1)
		if pull > 0 then
			lift += cfg.mass * Units.G * 2.0 * pull * clamp((self.rotor - 0.25) / 0.35, 0, 1)
			self.rotor = math.max(0, self.rotor - dt * 0.2 * pull)
		end
		thrusts[1] = (thrusts[1] or 0) + lift
		r.autorotating = true
	end
	r.tailRotorLost = self.failures.tailRotor == true or not Damage.isAttached(dmg, hc.tailRotorComponent or "TailRotor")
end

return FlightModel
