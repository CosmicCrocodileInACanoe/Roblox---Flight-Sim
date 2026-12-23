--!strict
-- Flight assistance layer. Sits between the pilot's raw inputs and the FlightModel.
-- It only ever moves the same control surfaces a pilot could; it never adds forces,
-- so the aircraft remains fully physical in both modes.
--
-- Assisted: auto-trim (pitch attitude hold when the stick is neutral),
--   coordinated turns (auto-rudder), bank-angle protection, soft stall protection,
--   gentle wing levelling near wings-level, automatic ground spoilers.
-- Easy (default, aimed at younger pilots): everything Assisted does, plus wings that
--   level themselves, a 45 deg bank limit, pitch limits, a speed floor that adds power
--   when the aircraft gets slow, overspeed protection and a gentle flare helper near
--   the runway. Still only moves the pilot's own controls (surfaces and throttle).
-- Free: relaxed handling for pilots who want to bank and turn without fighting the
--   aircraft. The stick asks for a roll rate and a pitch rate (with extra control
--   authority), and the aircraft holds whatever bank and pitch you leave it in. There
--   are no bank or pitch limits for any type: roll right round, fly inverted, loop. Turns are
--   coordinated and the nose is held up in the turn. Stall protection stays on.
--   Flaps, gear, throttle, brakes and the other systems work exactly as in the other
--   modes; there is no speed floor or overspeed governor.
-- Simulation: inputs pass straight through; trim is manual.
--
-- In every mode except Simulation, Q/E (rudder) ask for a steady yaw in that direction
-- with a yaw damper, and the nose eases back onto the flight path when released.

local Assist = {}

local clamp, rad, abs = math.clamp, math.rad, math.abs

export type AssistState = {
	mode: string, -- "easy" | "free" | "assisted" | "simulation"
	autoTrim: number,
	groundSpoilersArmed: boolean,
	bankHold: number, -- bank (rad) to hold while the roll stick is released
	rollSettling: boolean, -- roll stick just released, still waiting for the roll to stop
	prevBank: number?,
	hoverThrottle: number?, -- VTOL hover hold: slow thrust trim on top of the sums
	heliPitchI: number?, -- helicopter attitude hold: slow integrals of the pitch / bank error
	heliRollI: number?,
}

function Assist.new(mode: string?): AssistState
	return { mode = mode or "easy", autoTrim = 0, groundSpoilersArmed = true, bankHold = 0, rollSettling = false }
end

Assist.MODES = { "easy", "free", "assisted", "simulation" }
Assist.LABELS = {
	easy = "Easy (self-levelling, stall and speed protection)",
	free = "Free (no bank or pitch limits, holds attitude)",
	assisted = "Assisted (auto-trim, protections)",
	simulation = "Simulation (direct, manual trim)",
}

-- How much harder the airframe is to break in each mode (multiplies the damage limits).
function Assist.toughness(mode: string?): number
	return if mode == "easy" then 1.6 elseif mode == "free" then 1.3 else 1
end

function Assist.nextMode(mode: string): string
	for i, m in Assist.MODES do
		if m == mode then
			return Assist.MODES[i % #Assist.MODES + 1]
		end
	end
	return Assist.MODES[1]
end

function Assist.prevMode(mode: string): string
	for i, m in Assist.MODES do
		if m == mode then
			return Assist.MODES[(i - 2) % #Assist.MODES + 1]
		end
	end
	return Assist.MODES[1]
end

-- Easy-mode envelope for an aircraft. Agile types (aerobatic, fighters) carry a wider
-- one in `cfg.assist`; everything else keeps the gentle airliner limits. `aerobatic`
-- also lifts the bank limit in Assisted mode so loops and rolls are possible there.
function Assist.limits(cfg: any?): any
	local a = (cfg and cfg.assist) or {}
	return {
		bank = rad(a.easyBankDeg or 45),
		pitchUp = rad(a.easyPitchUpDeg or 20),
		pitchDown = rad(a.easyPitchDownDeg or -14),
		pitchRate = rad(a.easyPitchRateDeg or 7),
		aerobatic = a.aerobatic == true,
		-- seconds of roll rate to look ahead when easing into the bank limit (slow-rolling
		-- heavy aircraft need more so they stop at the limit instead of sailing past it)
		rollLead = a.easyRollLead or 0.3,
		-- Q/E: yaw rate asked for at full pedal, and the yaw damper gain (rudder per rad/s)
		yawRate = rad(a.yawRateDeg or 5),
		yawDamp = a.yawDamp or 6,
		maxBeta = rad(a.maxBetaDeg or 5),
		-- Free mode: roll and pitch rates at full stick, attitude limits, and how much
		-- extra elevator and aileron authority the mode lends the pilot
		-- (no attitude limits by default: every type can roll, fly inverted and loop)
		freeRollRate = rad(a.freeRollRateDeg or (if a.aerobatic then 180 else 120)),
		freePitchRate = rad(a.freePitchRateDeg or (if a.aerobatic then 25 else 15)),
		freeBank = if a.freeBankDeg then rad(a.freeBankDeg) else math.huge,
		freePitchUp = if a.freePitchUpDeg then rad(a.freePitchUpDeg) else math.huge,
		freePitchDown = if a.freePitchDownDeg then rad(a.freePitchDownDeg) else -math.huge,
		freeAuthority = a.freeAuthority or 1.6,
	}
end

-- Attitude from world-up expressed in body axes.
function Assist.attitude(ux: number, uy: number, uz: number): (number, number)
	local pitch = math.asin(clamp(-uz, -1, 1))
	local bank = math.atan2(-ux, uy)
	return pitch, bank
end

-- VTOL hover help (cfg.vtol, every mode except Simulation). With the nozzles down and
-- the aircraft slow, the wing does nothing, so:
--   * the throttle sets the climb or descent: the middle holds the height, above it
--     climbs, below it comes down (gently near the ground)
--   * the stick tilts the aircraft a little to creep forward, back or sideways, and it
--     levels itself when released
--   * Q/E turn it on the spot
Assist.HOVER_MAX_KT = 70
Assist.HOVER_DEADBAND = 0.06

function Assist.hovering(model: any): boolean
	local vt = model.cfg.vtol
	return vt ~= nil and model.nozzle > 0.4 and (model.result.ias or 0) * 1.943844 < Assist.HOVER_MAX_KT
end

-- Thrust (as a fraction of full) -> the throttle that gives it (Engine.thrustFraction
-- turned around: idle gives 6%, then it grows as lever^1.6).
local function throttleFor(frac: number): number
	return clamp(math.max(0, (frac - 0.06) / 0.94) ^ (1 / 1.6), 0, 1)
end

-- Upward push (N) the vectored engines give at full throttle, at this nozzle angle and
-- attitude (world up in body axes ux, uy, uz).
local function hoverLift(model: any, ux: number, uy: number, uz: number): number
	local cfg = model.cfg
	local maxT = 0
	for _, e in cfg.engines do
		if e.vectored then
			maxT += e.maxThrust
		end
	end
	local th = model.nozzle * rad(cfg.vtol.maxDeg or 90)
	local up = math.sin(th) * uy - math.cos(th) * uz
	local sigma = (model.result.rho or 1.225) / 1.225
	return maxT * math.max(0.15, up) * sigma ^ 0.75
end

-- Throttle that just holds the aircraft up, level, with the thrust where it is now.
function Assist.hoverThrottle(model: any): number
	return throttleFor(model:currentMass() * 9.80665 / hoverLift(model, 0, 1, 0))
end

function Assist.hover(st: AssistState, raw: any, out: any, env: any, model: any, dt: number, pitch: number, bank: number): any
	local vt = model.cfg.vtol
	local airborne = not model.result.onGround
	-- Ground velocity in the aircraft's own level frame: forward and to the right (m/s).
	-- (body axes: vgx right, vgz aft; level them with the attitude)
	local fwd = -env.vgz * math.cos(pitch) - env.vgy * math.sin(pitch)
	local right = env.vgx * math.cos(bank) + env.vgy * math.sin(bank)
	-- The stick asks for a gentle speed over the ground (up to 8 m/s forward or back,
	-- 6 m/s sideways); released, it holds the spot. The aircraft tilts to get there.
	-- With the thrust only partly down (a transition) it just holds the attitude, so the
	-- forward push can build speed.
	local hold = clamp((model.nozzle - 0.8) / 0.2, 0, 1)
	local fwdT, rightT = -raw.pitch * 8, raw.roll * 6
	local tiltMax = rad(12)
	local pitchT = rad(vt.hoverPitchDeg or 0) - clamp((fwdT - fwd * hold) * rad(2.5), -tiltMax, tiltMax)
	local bankT = clamp((rightT - right * hold) * rad(2.5), -tiltMax, tiltMax)
	if airborne then
		out.pitch = clamp((pitchT - pitch) * 3.0 - env.wx * 2.0, -1, 1)
		out.roll = clamp((bankT - bank) * 3.0 + env.wz * 2.0, -1, 1)
		-- Q/E: turn on the spot at up to 25 deg/s
		local yawRate = -env.wy
		out.yaw = clamp((raw.yaw * rad(25) - yawRate) * 3.0, -1, 1)
	end
	-- Throttle: climb / hold / descend. The lever's middle (with a little dead band)
	-- holds the height; the ends climb or come down at up to vtol.hoverClimb m/s.
	local lever = raw.throttle - 0.5
	local db = Assist.HOVER_DEADBAND
	local climb = vt.hoverClimb or 5
	local vsT = 0
	if lever > db then
		vsT = (lever - db) / (0.5 - db) * climb
	elseif lever < -db then
		vsT = (lever + db) / (0.5 - db) * climb
	end
	-- come down more gently the nearer the ground (about 1 m/s at the touchdown)
	vsT = math.max(vsT, -math.max(0.9, env.agl * 0.25))
	local vs = env.vgx * env.ux + env.vgy * env.uy + env.vgz * env.uz
	if not airborne and vsT <= 0 then
		-- sitting on the ground with the lever at or below the middle: idle
		st.hoverThrottle = 0
		out.throttle = math.min(raw.throttle, 0.05)
		return out
	end
	-- Ask for the push that gives the wanted vertical acceleration (plus a slow trim for
	-- what the sum misses: drag, ground effect, the wing starting to lift).
	-- (it only learns while the climb rate is nearly right, so a big change in the
	-- lever doesn't wind it up)
	local err = vsT - vs
	local trim = clamp((st.hoverThrottle or 0) + (if math.abs(err) < 1 then err * 0.05 * dt else 0), -0.12, 0.12)
	st.hoverThrottle = trim
	-- The engine takes a moment to spool, so overdrive the lever while the thrust it
	-- makes is still short of (or past) what's needed.
	local aT = clamp((vsT - vs) * 0.7, -2.5, 3)
	local lift = hoverLift(model, env.ux, env.uy, env.uz)
	local need = model:currentMass() * (9.80665 + aT) / lift
	local have = 0
	for i, e in model.engines do
		if model.cfg.engines[i].vectored then
			have += math.max(0, e.thrust)
		end
	end
	local th = model.nozzle * rad(vt.maxDeg or 90)
	have *= math.max(0.15, math.sin(th) * env.uy - math.cos(th) * env.uz) / lift
	out.throttle = throttleFor(need + trim + (need - have) * 0.8)
	return out
end

-- Helicopter help (cfg.helicopter, every mode except Simulation), at any speed:
--   * the throttle is the collective, as in the VTOL hover: the middle holds the
--     height, above climbs, below comes down (gently near the ground)
--   * the stick tilts the helicopter (up to helicopter.maxTiltDeg nose down / bank
--     maxBankDeg); the tilted rotor pulls it that way. Released, it levels itself, and
--     when slow it holds the spot against any drift
--   * Q/E turns on the spot; at speed a bank turns it like a plane (the tail follows)
function Assist.heli(st: AssistState, raw: any, out: any, env: any, model: any, dt: number, pitch: number, bank: number): any
	local hc = model.cfg.helicopter
	local vt = model.cfg.vtol
	local r = model.result
	local airborne = not r.onGround
	local fwd = -env.vgz * math.cos(pitch) - env.vgy * math.sin(pitch)
	local right = env.vgx * math.cos(bank) + env.vgy * math.sin(bank)
	local gs = math.sqrt(fwd * fwd + right * right)
	local tiltMax, bankMax = rad(hc.maxTiltDeg or 22), rad(hc.maxBankDeg or 30)
	local hoverPitch = rad(vt.hoverPitchDeg or 0)
	-- stick: attitude. Forward stick (raw.pitch < 0) noses down up to tiltMax; back
	-- stick noses up less (a flare to slow down).
	-- (gentler when fast, so a hard pull doesn't balloon it hundreds of feet up)
	local gsFlare = math.sqrt(env.vgx * env.vgx + env.vgz * env.vgz)
	local pitchCmd = if raw.pitch < 0 then raw.pitch * tiltMax else raw.pitch * tiltMax * 0.7 * math.min(1, 40 / math.max(gsFlare, 1))
	local bankCmd = raw.roll * bankMax
	-- slow with the stick released on an axis: lean against the drift to hold the spot
	local slow = clamp((45 - gs) / 20, 0, 1)
	local holdP = slow * (1 - clamp(abs(raw.pitch) * 5, 0, 1))
	local holdR = slow * (1 - clamp(abs(raw.roll) * 5, 0, 1))
	local lean = rad(15)
	local pitchT = hoverPitch + pitchCmd + clamp(fwd * holdP * rad(3), -lean, lean)
	local bankT = bankCmd - clamp(right * holdR * rad(3), -lean, lean)
	-- keep some lift in hand: tilted and banked together the rotor must push harder to
	-- hold the height, so a steep bank eases the nose-down tilt (it slows in the turn)
	local maxT = 0
	for _, e in model.cfg.engines do
		maxT += if e.vectored then e.maxThrust else 0
	end
	local avail = maxT / (model:currentMass() * 9.80665) * 0.75
	local minCos = 1 / math.max(avail, 1.05)
	local bankLim = math.acos(clamp(minCos / 0.97, 0, 1))
	bankT = clamp(bankT, -bankLim, bankLim)
	if pitchT < 0 then
		local pitchLim = math.acos(clamp(minCos / math.cos(bankT), 0, 1))
		pitchT = math.max(pitchT, -pitchLim)
	end
	if airborne then
		-- (a slow integral takes out the nose-up push of the tail at speed)
		-- (the error it adds up is capped, so a big change of attitude doesn't wind it up
		-- and it unwinds steadily when the stick moves the other way)
		local ep, eb = pitchT - pitch, bankT - bank
		st.heliPitchI = clamp((st.heliPitchI or 0) + clamp(ep, -rad(3), rad(3)) * dt, -0.4, 0.4)
		st.heliRollI = clamp((st.heliRollI or 0) + clamp(eb, -rad(3), rad(3)) * dt, -0.25, 0.25)
		out.pitch = clamp((pitchT - pitch) * 3.0 + st.heliPitchI * 1.5 - env.wx * 2.0, -1, 1)
		out.roll = clamp((bankT - bank) * 3.0 + st.heliRollI * 1.5 + env.wz * 1.6, -1, 1)
		-- yaw: Q/E sets a turn rate (40 deg/s in the hover, less at speed); at speed
		-- the bank adds a coordinated turn
		local tas = math.max(r.tas or 0, 1)
		local coord = clamp((tas - 12) / 10, 0, 1)
		local turn = coord * 9.80665 * math.tan(clamp(bank, -1.2, 1.2)) / tas
		local yawT = raw.yaw * rad(40 - 25 * coord) + turn
		out.yaw = clamp((yawT - (-env.wy)) * 3.0, -1, 1)
	else
		-- on the ground the stick and pedals do nothing much (skids on the ground)
		-- (but the cyclic keeps it level if it slides along: no tipping onto the nose)
		st.heliPitchI, st.heliRollI = 0, 0
		out.pitch = clamp((0 - pitch) * 2.0 - env.wx * 1.2, -1, 1)
		out.roll = clamp((0 - bank) * 2.0 + env.wz * 1.2, -1, 1)
		out.yaw = raw.yaw * 0.4
	end
	-- collective: climb / hold / descend, exactly as the VTOL hover
	local lever = raw.throttle - 0.5
	local db = Assist.HOVER_DEADBAND
	local climb = vt.hoverClimb or 6
	local vsT = 0
	if lever > db then
		vsT = (lever - db) / (0.5 - db) * climb
	elseif lever < -db then
		vsT = (lever + db) / (0.5 - db) * climb * 1.2
	end
	vsT = math.max(vsT, -math.max(0.8, env.agl * 0.25))
	local vs = env.vgx * env.ux + env.vgy * env.uy + env.vgz * env.uz
	if not airborne and vsT <= 0 then
		st.hoverThrottle = 0
		out.throttle = math.min(raw.throttle, 0.05)
		-- wheels: hold the brakes while it sits there
		out.brake = math.max(raw.brake or 0, 1)
		return out
	end
	if r.autorotating then
		-- engine out: collective down so the rotor keeps its speed, then pull it all
		-- the way up just above the ground (the flare) to cushion the touchdown
		local sink = math.max(0, -vs)
		st.hoverThrottle = 0
		local throttle = 0
		local h = env.agl - 1
		if h < 2 + sink * 1.6 then
			-- slow to about 1.5 m/s by the ground: the flare gives up to 2 g extra
			local a = (sink * sink - 2.25) / (2 * math.max(h, 0.4))
			throttle = 0.5 + 0.5 * clamp(a / (2 * 9.80665) + 0.15, 0, 1)
			-- and level the helicopter for the touchdown, whatever the stick says
			if airborne then
				out.pitch = clamp((rad(4) - pitch) * 3.0 - env.wx * 1.6, -1, 1)
				out.roll = clamp(-bank * 3.0 + env.wz * 1.6, -1, 1)
			end
		end
		out.throttle = throttle
		return out
	end
	local err = vsT - vs
	local trim = clamp((st.hoverThrottle or 0) + (if abs(err) < 2 then err * 0.2 * dt else 0), if gs < 8 then -0.55 else -0.25, 0.25)
	st.hoverThrottle = trim
	local aT = clamp(err * 0.8, -3, 3)
	local lift = hoverLift(model, env.ux, env.uy, env.uz)
	local need = model:currentMass() * (9.80665 + aT) / lift
	local have = 0
	for i, e in model.engines do
		if model.cfg.engines[i].vectored then
			have += math.max(0, e.thrust)
		end
	end
	have *= math.max(0.15, env.uy) / lift
	out.throttle = throttleFor(need + trim + (need - have) * 0.6)
	return out
end

-- raw: pilot controls (FlightModel.Controls shape). out: controls table written in place.
function Assist.apply(st: AssistState, raw: any, out: any, env: any, model: any, dt: number)
	-- copy everything through first
	out.pitch, out.roll, out.yaw = raw.pitch, raw.roll, raw.yaw
	out.throttle, out.flaps, out.gearDown = raw.throttle, raw.flaps, raw.gearDown
	out.brake, out.parkingBrake, out.speedbrake = raw.brake, raw.parkingBrake, raw.speedbrake
	out.reverse = raw.reverse
	out.trim = raw.trim
	out.waterDrop = raw.waterDrop == true
	out.authority = 1
	out.nozzle = raw.nozzle or 0

	if st.mode == "simulation" then
		st.autoTrim = raw.trim
		return out
	end

	local easy = st.mode == "easy"
	local free = st.mode == "free"
	local lim = Assist.limits(model.cfg)
	local r = model.result
	local airborne = not r.onGround and env.agl > 3
	local pitch, bank = Assist.attitude(env.ux, env.uy, env.uz)
	local tas = math.max(r.tas, 1)

	if model.cfg.helicopter then
		return Assist.heli(st, raw, out, env, model, dt, pitch, bank)
	end
	if Assist.hovering(model) then
		return Assist.hover(st, raw, out, env, model, dt, pitch, bank)
	end
	st.hoverThrottle = nil

	-- Auto-trim: with the stick neutral, null the pitch rate that is not explained by a
	-- coordinated turn. Trim moves slowly; a proportional term damps immediately.
	local cosB = math.cos(bank)
	local turnPitchRate = if abs(cosB) > 0.2 then (9.81 / tas) * math.sin(bank) * math.tan(bank) else 0
	if airborne and easy then
		-- Easy: the stick asks for a pitch rate (about 7 deg/s at full deflection) inside
		-- a +20 / -14 deg attitude envelope; released, it steers back to level flight
		-- (or a gentle landing glide with the gear and flaps down).
		local qd = raw.pitch * (if raw.pitch > 0 then lim.pitchRate else lim.pitchRate * 6 / 7)
		if abs(raw.pitch) < 0.05 then
			local vs = env.vgx * env.ux + env.vgy * env.uy + env.vgz * env.uz
			-- level flight, or a gentle glide when set up to land (gear down, flaps 3+)
			-- (types with fewer flap settings count their last setting as landing flaps)
			local landing = raw.gearDown and raw.flaps >= math.min(3, #model.cfg.aero.flaps.labels)
			local target = if not landing then 0 elseif env.agl < 8 then -1.0 else -3.0
			qd = clamp((target - vs) * 0.006 - (if landing then 0 else (pitch - rad(2)) * 0.05), rad(-2.5), rad(2.5))
		end
		qd = math.min(qd, (lim.pitchUp - pitch) * 0.6)
		qd = math.max(qd, (lim.pitchDown - pitch) * 0.6)
		local err = env.wx - turnPitchRate - qd
		st.autoTrim = clamp(st.autoTrim - clamp(err * 2.5, -0.35, 0.35) * dt, -1, 1)
		out.pitch = clamp(raw.pitch * 0.3 - err * 3.0, -1, 1)
	elseif airborne and free then
		-- Free: the stick asks for a pitch rate; released, the attitude is held (the
		-- turn's own pitch rate is fed in so the nose stays up in a bank).
		out.authority = lim.freeAuthority
		local qd = raw.pitch * lim.freePitchRate
		if lim.freePitchUp < math.huge then
			qd = math.min(qd, (lim.freePitchUp - pitch) * 0.8)
			qd = math.max(qd, (lim.freePitchDown - pitch) * 0.8)
		end
		-- in steep banks only pull for up to a 60 deg turn (about 2 g); past that the nose
		-- is allowed to drop instead of pulling the wing into a stall
		-- (upside down or near vertical there is no turn to feed in: just hold the attitude)
		local cb = math.min(abs(bank), rad(60))
		local freeTurnRate = if cosB > 0.05 and abs(pitch) < rad(70) then (9.81 / tas) * math.sin(cb) * math.tan(cb) else 0
		local err = env.wx - freeTurnRate - qd
		st.autoTrim = clamp(st.autoTrim - clamp(err * 2.5, -0.35, 0.35) * dt, -1, 1)
		out.pitch = clamp(raw.pitch * 0.3 - err * 3.0, -1, 1)
	elseif airborne and abs(raw.pitch) < 0.05 then
		local err = env.wx - turnPitchRate
		st.autoTrim = clamp(st.autoTrim - clamp(err * 2.5, -0.35, 0.35) * dt, -1, 1)
		out.pitch = clamp(out.pitch - err * 1.8, -1, 1)
	elseif not airborne then
		-- Relax toward a neutral take-off trim on the ground.
		st.autoTrim += clamp(0.15 - st.autoTrim, -0.2 * dt, 0.2 * dt)
	end
	out.trim = clamp(st.autoTrim + raw.trim, -1, 1)

	if airborne then
		-- Rudder: Q/E ask for a steady yaw rate in that direction instead of a raw
		-- deflection, and a yaw damper keeps the nose from swinging back and forth.
		-- The auto-coordination (rudder against sideslip) fades out while the pilot is
		-- on the pedals so it no longer cancels them, and fades back in on release so
		-- the nose eases back onto the flight path without overshooting.
		local pedal = raw.yaw
		local turnYawRate = (9.81 / tas) * math.sin(bank) -- body yaw rate of a coordinated turn
		local yawRate = -env.wy - turnYawRate -- nose-right positive, beyond the turn
		local rCmd = pedal * lim.yawRate
		local coord = r.beta * 4.0 * (1 - abs(pedal))
		-- cap the sideslip a held pedal can build (big sideslip rolls the aircraft over)
		local over = abs(r.beta) - lim.maxBeta
		if over > 0 then
			coord += math.sign(r.beta) * over * 12
		end
		out.yaw = clamp(pedal * 0.35 + (rCmd - yawRate) * lim.yawDamp + coord, -1, 1)

		-- Bank. While the roll stick is held, remember the bank it leaves; released, hold it
		-- (plus a little bank into a Q/E yaw, which goes away again when the pedal is let go).
		-- Assisted: spring back to 33 deg when released, level near wings-level, stop at 60.
		-- Easy: level the wings whenever the stick is released, and stop at 45 deg.
		-- Free: the stick asks for a roll rate and the bank is held where it is left.
		local absBank = abs(bank)
		local bankLimit = if easy then lim.bank elseif free then lim.freeBank elseif lim.aerobatic then math.huge else rad(60)
		local pedalBank = pedal * rad(10)
		local rollFree = abs(raw.roll) < 0.05
		-- bank rate from the attitude itself (the body roll rate mixes in the turn in steep banks)
		local dBank = bank - (st.prevBank or bank)
		if dBank > math.pi then
			dBank -= 2 * math.pi
		elseif dBank < -math.pi then
			dBank += 2 * math.pi
		end
		local bankRate = if dt > 0 then dBank / dt else 0
		st.prevBank = bank
		if not rollFree then
			st.bankHold = bank
			st.rollSettling = true
		elseif st.rollSettling then
			-- just released: let the roll stop first, then hold the bank where it stopped
			st.bankHold = bank
			if abs(bankRate) < rad(2) then
				st.rollSettling = false
			end
		end
		if rollFree then
			if easy then
				out.roll = clamp((pedalBank - bank) * 1.7 + env.wz * 1.0, -0.65, 0.65)
			elseif free then
				local hold = if abs(st.bankHold) < rad(4) and not st.rollSettling then 0 else st.bankHold
				hold = clamp(hold, -bankLimit, bankLimit)
				if abs(pitch) > rad(70) then
					-- going straight up or down (a loop): bank means little here, so just stop
					-- any roll and pick the bank up again on the way out
					st.bankHold = bank
					out.roll = clamp(-bankRate * 1.5, -0.8, 0.8)
				else
					local e = (hold + pedalBank - bank + math.pi) % (2 * math.pi) - math.pi -- short way round
					out.roll = clamp(e * 2.0 - bankRate * 1.5, -0.8, 0.8)
				end
			elseif lim.aerobatic then
				-- aerobatic types hold whatever attitude the pilot leaves them in
				out.roll = if abs(pedal) > 0.05 then clamp((st.bankHold + pedalBank - bank) * 1.5 + env.wz * 0.8, -0.5, 0.5) else 0
			elseif absBank > rad(33) then
				out.roll = clamp(-math.sign(bank) * (absBank - rad(33)) * 2.5, -0.6, 0.6)
			elseif abs(st.bankHold) < rad(8) then
				out.roll = clamp((pedalBank - bank) * 1.2 + env.wz * 0.8, -0.5, 0.5)
			else
				-- hold the bank the pilot left, so Q/E do not roll the aircraft away
				out.roll = clamp((st.bankHold + pedalBank - bank) * 1.2 + env.wz * 0.8, -0.5, 0.5)
			end
		elseif free then
			local pCmd = raw.roll * lim.freeRollRate -- bank rate, right positive (= -wz)
			out.roll = clamp(raw.roll * 0.5 + (pCmd - bankRate) * 1.5, -1, 1)
		end
		if not rollFree and absBank > bankLimit - math.max(rad(5), abs(env.wz) * lim.rollLead) and math.sign(out.roll) == math.sign(bank) then
			-- fade the input out over the last few degrees (more for fast-rolling aircraft),
			-- then push back past the limit
			local fade = math.max(rad(5), abs(env.wz) * lim.rollLead)
			local over = (absBank - bankLimit) / fade
			out.roll = if over > 0 then -math.sign(bank) * clamp(over, 0, 0.5) else out.roll * clamp(-over, 0, 1)
			out.roll = clamp(out.roll + env.wz * 0.5, -1, 1)
		end

		if easy then
			-- Flare helper: near the ground with the gear down, soften a steep descent.
			local vs = env.vgx * env.ux + env.vgy * env.uy + env.vgz * env.uz
			if raw.gearDown and env.agl < 25 then
				local target = if env.agl < 8 then -1.2 else -3.0
				if vs < target then
					out.pitch = math.max(out.pitch, clamp((target - vs) * 0.25, 0, 0.6))
				end
			end
			-- Speed floor and overspeed protection, through the throttle.
			local sp = model.cfg.speeds
			local kt = (r.ias or tas) * 1.943844
			local floor = if raw.flaps >= math.min(3, #model.cfg.aero.flaps.labels) then sp.vref * 1.02 else sp.vref * 1.25
			-- Throttle pulled right back: the pilot wants to slow down, so the floor only
			-- steps in just above the stall instead of quietly holding cruise power.
			if raw.throttle < 0.05 then
				floor = math.min(floor, sp.vref * 0.95)
			end
			if env.agl > 12 and kt < floor then
				-- never so much that an afterburner lights (Arrowstar): that is the pilot's call
				local ab = model.cfg.engines[1] and model.cfg.engines[1].afterburner
				local cap = if ab then ab.above - 0.01 else 1
				out.throttle = math.max(out.throttle, clamp((floor - kt) / 12, 0, cap))
			end
			if kt > sp.vmo * 0.96 then
				out.throttle = math.min(out.throttle, clamp(1 - (kt - sp.vmo * 0.96) / 10, 0, 1))
			end
		end

		-- Soft stall protection: progressively limit nose-up input near the stall angle.
		local margin = (r.stallAlpha or rad(14)) - (r.wingAlpha or 0)
		local zone = if easy then rad(5) else rad(3)
		if margin < zone then
			local limit = clamp(margin / zone, -1, 1)
			if out.pitch > limit then
				out.pitch = limit
			end
			if margin < 0 then
				out.pitch = math.min(out.pitch, -0.4)
			end
		end
	end

	-- Ground spoilers: deploy automatically on the ground with thrust at idle above 40 kt.
	if r.onGround and raw.throttle < 0.05 and r.tas > 20 and st.groundSpoilersArmed then
		out.speedbrake = 1
	end
	return out
end

return Assist
