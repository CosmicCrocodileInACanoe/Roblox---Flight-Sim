--!strict
-- Skydive planes (pure: no Roblox APIs, so tests/test_skydive.luau can fly them offline).
-- A bot pilot flies each one round the same circuit, over and over:
--   board    parked near the start of the runway with the door open, waiting for jumpers
--   take-off roll, then a climb round a big racetrack pattern above the airport
--   jump run level at the jump height straight down the runway line: green light
--   descent  round the pattern again, down to a straight-in final and a landing
--   taxi     turn round, back down the runway to the start, turn round, board again
-- Passengers choose when to jump (/ or J) and when to open their parachute (Eject).
--
-- Positions are in the runway frame, metres: `a` along the runway (its heading is +a,
-- 0 at the runway's middle), `c` across it (+ to the right of the heading), `h` height
-- above the runway. `yaw` is radians from the runway heading, turning right positive.

local Skydive = {}

Skydive.P = {
	aircraftId = "kestrel72", -- a high-wing turboprop: a classic jump-plane shape
	seats = 10, -- jumpers in the cabin
	boardS = 30, -- s parked with the door open
	accel = 2.2, -- m/s^2 speeding up (take-off roll, in the air)
	decel = 2.6, -- m/s^2 slowing down (landing roll, in the air)
	liftoffMps = 52,
	climbMps = 70,
	climbRateMps = 22, -- a quick climb (real jump planes take a quarter of an hour)
	jumpAltM = 3000, -- about 10,000 ft above the airport
	jumpRunMps = 50, -- slow for the jump run
	descentMps = 80, -- jump planes come down fast
	approachMps = 58,
	finalGradient = 0.055, -- about 3 degrees
	finalM = 3000,
	legM = 5500, -- the pattern's straight legs
	radiusM = 900, -- its turns (about 25 degrees of bank at climb speed)
	legBeforeM = 2500, -- the runway-line leg starts this far before the take-off point
	startFromEndM = 100, -- the take-off point: this far in from the runway's start
	touchdownM = 300, -- touchdown this far past the take-off point
	smoothM = 400, -- height changes are rounded off over this distance
	greenFromM = 400, -- the green light: this far into the jump run ...
	greenToM = 300, -- ... until this far before its end
	minJumpAglM = 150, -- below this in the air it's too low to jump out
	taxiMps = 12,
	turnS = 8, -- s for a 180 degree turn on the runway
	G = 9.80665,
}

export type State = {
	phase: string, -- "board" | "fly" | "turn1" | "taxi" | "turn2"
	t: number, -- s in this phase
	s: number, -- m along the flight path since the take-off roll began ("fly")
	v: number, -- m/s along the path
	aStop: number, -- where the landing roll stopped (along, m)
	cycles: number,
}

export type Plan = {
	a0: number, -- take-off point (along, m)
	aB: number, -- the runway-line leg's start (along, m)
	dir: number, -- +1 the pattern turns right, -1 left
	lap: number, -- m round the pattern
	u0: number, -- the take-off point's distance into a lap
	sLift: number,
	sTop: number, -- reaches the jump height
	sJ: number, -- jump run starts
	sJE: number, -- jump run ends
	sT: number, -- touchdown
	knots: { { number } }, -- { s, h } for the height profile
}

-- The circuit for a runway `lengthM` long, turning away from the terminal (`side`: the
-- terminal's side of the runway, +1 right of its heading, as Airports).
function Skydive.plan(lengthM: number, side: number?): Plan
	local P = Skydive.P
	local a0 = -lengthM / 2 + P.startFromEndM
	local R, S = P.radiusM, P.legM
	local lap = 2 * S + 2 * math.pi * R
	local u0 = P.legBeforeM
	local sLift = P.liftoffMps * P.liftoffMps / (2 * P.accel)
	local gamma = P.climbRateMps / P.climbMps
	local sTop = sLift + P.jumpAltM / gamma
	-- the jump run: the first pass down the runway line after reaching the height
	local k = math.ceil((sTop + 600 + u0) / lap)
	local sJ = k * lap - u0
	local sJE = sJ + S
	-- touchdown on the next pass down the runway line
	local sT = sJ + lap + u0 + P.touchdownM
	local hFinal = P.finalGradient * P.finalM
	local knots = {
		{ 0, 0 },
		{ sLift, 0 },
		{ sTop, P.jumpAltM },
		{ sJE, P.jumpAltM },
		{ sT - P.finalM, hFinal },
		{ sT, 0 },
	}
	return {
		a0 = a0,
		aB = a0 - u0,
		dir = -(if side == nil or side == 0 then 1 else math.sign(side)),
		lap = lap,
		u0 = u0,
		sLift = sLift,
		sTop = sTop,
		sJ = sJ,
		sJE = sJE,
		sT = sT,
		knots = knots,
	}
end

local function rawHeight(plan: Plan, s: number): number
	local k = plan.knots
	if s <= k[1][1] then
		return k[1][2]
	end
	for i = 2, #k do
		if s <= k[i][1] then
			local s0, h0, s1, h1 = k[i - 1][1], k[i - 1][2], k[i][1], k[i][2]
			return h0 + (h1 - h0) * (s - s0) / math.max(s1 - s0, 1e-6)
		end
	end
	return k[#k][2]
end

-- Height above the runway at `s`: the profile with its corners rounded off (a moving
-- average that shrinks to nothing at lift-off and touchdown, so the wheels leave and
-- meet the runway exactly there).
function Skydive.height(plan: Plan, s: number): number
	if s <= plan.sLift or s >= plan.sT then
		return 0
	end
	local w = math.min(Skydive.P.smoothM, 2 * (s - plan.sLift), 2 * (plan.sT - s))
	if w < 1 then
		return rawHeight(plan, s)
	end
	local n = 8
	local sum = 0
	for i = 0, n do
		sum += rawHeight(plan, s - w / 2 + w * i / n)
	end
	return sum / (n + 1)
end

-- Where the pattern is `u` m into a lap: (along, across, yaw, curvature 1/m).
function Skydive.lapPoint(plan: Plan, u: number): (number, number, number, number)
	local R, S, d = Skydive.P.radiusM, Skydive.P.legM, plan.dir
	u = u % plan.lap
	local aB = plan.aB
	if u < S then
		return aB + u, 0, 0, 0
	end
	u -= S
	if u < math.pi * R then
		local th = u / R
		return aB + S + R * math.sin(th), d * R * (1 - math.cos(th)), d * th, d / R
	end
	u -= math.pi * R
	if u < S then
		return aB + S - u, 2 * d * R, d * math.pi, 0
	end
	u -= S
	local th = u / R
	return aB - R * math.sin(th), d * R * (1 + math.cos(th)), d * (math.pi + th), d / R
end

-- How far into a turn's bank (0 wings level .. 1 full bank), rolling in and out
-- smoothly either side of where each turn starts and ends.
local function bankFactor(plan: Plan, u: number): number
	local R, S, L = Skydive.P.radiusM, Skydive.P.legM, plan.lap
	local W = 150
	u = u % L
	local best = 0
	for _, t0 in { S, 2 * S + math.pi * R } do
		local t1 = t0 + math.pi * R
		for _, shift in { -L, 0, L } do
			local x = u + shift
			local a = math.clamp((x - t0 + W) / (2 * W), 0, 1)
			local b = math.clamp((t1 - x + W) / (2 * W), 0, 1)
			local f = math.min(a * a * (3 - 2 * a), b * b * (3 - 2 * b))
			best = math.max(best, f)
		end
	end
	return best
end

-- The speed the bot pilot wants at `s`.
function Skydive.targetSpeed(plan: Plan, s: number): number
	local P = Skydive.P
	if s >= plan.sT then
		return 0
	elseif s >= plan.sT - P.finalM - 1000 then
		return P.approachMps
	elseif s >= plan.sJE then
		return P.descentMps
	elseif s >= plan.sJ - 1500 then
		return P.jumpRunMps
	end
	return P.climbMps
end

function Skydive.new(): State
	return { phase = "board", t = 0, s = 0, v = 0, aStop = 0, cycles = 0 }
end

-- One step of `dt` s.
function Skydive.step(st: State, plan: Plan, dt: number)
	local P = Skydive.P
	st.t += dt
	if st.phase == "board" then
		if st.t >= P.boardS then
			st.phase, st.t, st.s, st.v = "fly", 0, 0, 0
		end
	elseif st.phase == "fly" then
		local vt = Skydive.targetSpeed(plan, st.s)
		if st.v < vt then
			st.v = math.min(vt, st.v + P.accel * dt)
		else
			st.v = math.max(vt, st.v - P.decel * dt)
		end
		st.s += st.v * dt
		if st.s > plan.sT and st.v <= 0.05 then
			local a = Skydive.lapPoint(plan, plan.u0 + st.s)
			st.phase, st.t, st.v, st.aStop = "turn1", 0, 0, a
		end
	elseif st.phase == "turn1" then
		if st.t >= P.turnS then
			st.phase, st.t = "taxi", 0
		end
	elseif st.phase == "taxi" then
		if st.aStop - P.taxiMps * st.t <= plan.a0 then
			st.phase, st.t = "turn2", 0
		end
	elseif st.phase == "turn2" then
		if st.t >= P.turnS then
			st.phase, st.t = "board", 0
			st.cycles += 1
		end
	end
end

export type Pose = {
	a: number, c: number, h: number, -- m (runway frame)
	yaw: number, pitch: number, bank: number, -- radians (bank + = right wing down)
	speed: number, -- m/s along the path
	climb: number, -- m/s up
	airborne: boolean,
}

function Skydive.pose(st: State, plan: Plan): Pose
	local P = Skydive.P
	if st.phase == "fly" then
		local u = plan.u0 + st.s
		local a, c, yaw, kappa = Skydive.lapPoint(plan, u)
		local h = Skydive.height(plan, st.s)
		local ds = 20
		local slope = (Skydive.height(plan, st.s + ds) - Skydive.height(plan, st.s - ds)) / (2 * ds)
		local v = st.v
		local bank = 0
		if kappa ~= 0 or bankFactor(plan, u) > 0 then
			local full = math.atan(v * v / (P.G * P.radiusM)) * plan.dir
			bank = full * bankFactor(plan, u)
		end
		return {
			a = a, c = c, h = h, yaw = yaw, pitch = math.atan(slope), bank = bank,
			speed = v, climb = slope * v, airborne = h > 0.05,
		}
	end
	local a, yaw = plan.a0, 0
	if st.phase == "turn1" then
		a = st.aStop
		local f = math.clamp(st.t / P.turnS, 0, 1)
		yaw = plan.dir * math.pi * f * f * (3 - 2 * f)
	elseif st.phase == "taxi" then
		a = math.max(plan.a0, st.aStop - P.taxiMps * st.t)
		yaw = plan.dir * math.pi
	elseif st.phase == "turn2" then
		local f = math.clamp(st.t / P.turnS, 0, 1)
		yaw = plan.dir * math.pi * (1 + f * f * (3 - 2 * f))
	end
	local speed = if st.phase == "taxi" then P.taxiMps else 0
	return { a = a, c = 0, h = 0, yaw = yaw, pitch = 0, bank = 0, speed = speed, climb = 0, airborne = false }
end

-- What the passengers are told, and the jump light by the door ("red" | "green").
function Skydive.status(st: State, plan: Plan): (string, string)
	local P = Skydive.P
	if st.phase == "board" then
		return string.format("Boarding: take-off in %d s", math.max(0, math.ceil(P.boardS - st.t))), "red"
	elseif st.phase ~= "fly" then
		return "Taxiing back to pick up more jumpers", "red"
	end
	local s = st.s
	if s < plan.sLift then
		return "Taking off!", "red"
	elseif s < plan.sTop then
		return "Climbing to the jump height", "red"
	elseif s < plan.sJ then
		return "Lining up for the jump run", "red"
	elseif s < plan.sJE then
		local green = s >= plan.sJ + P.greenFromM and s <= plan.sJE - P.greenToM
		if green then
			return "GREEN LIGHT: jump now!", "green"
		end
		return if s < plan.sJ + P.greenFromM then "Jump run: get ready..." else "Jump run ending", "red"
	elseif s < plan.sT then
		return "Descending to land", "red"
	end
	return "Landing", "red"
end

-- Can a passenger leave now? "jump" (in the air, high enough), "step" (stopped on the
-- ground: climb out), "low" (in the air but too low), "moving" (rolling on the ground).
function Skydive.canLeave(st: State, plan: Plan): string
	local pose = Skydive.pose(st, plan)
	if pose.airborne then
		return if pose.h >= Skydive.P.minJumpAglM then "jump" else "low"
	end
	return if pose.speed < 3 then "step" else "moving"
end

-- How far a plane is toward its next green light (bigger: sooner), for picking the
-- plane a new jumper rides in. Past the jump run it's the next lap: least of all.
function Skydive.progress(st: State, plan: Plan): number
	if st.phase == "board" then
		return st.t
	elseif st.phase == "fly" then
		if st.s < plan.sJE - Skydive.P.greenToM - 800 then
			return Skydive.P.boardS + st.s
		end
		return -2
	end
	return -1
end

-- Passenger seats in the cabin (body metres: x right, y up, z toward the tail), two
-- rows facing forward behind the front door, as many as fit, up to `n`.
function Skydive.seats(cfg: any, n: number): { { number } }
	local g = cfg and cfg.geometry and cfg.geometry.fuselage
	local out = {}
	if not g then
		return out
	end
	local R = g.radius or 1.4
	local floorY = -(g.deck or 0) / 2 - R * 0.3
	local doors = g.doors or { g.cabinStartZ + 1.2 }
	local z = math.max(doors[1] + 1.6, g.cabinStartZ + 1.5)
	local zEnd = g.cabinEndZ - 1.0
	local x = math.min(0.55, R * 0.45)
	while #out < n and z <= zEnd do
		for _, sx in { -1, 1 } do
			if #out < n then
				table.insert(out, { sx * x, floorY + 0.15, z })
			end
		end
		z += 1.0
	end
	return out
end

-- Rough seconds for one whole circuit (for spacing two planes on one runway).
function Skydive.cycleSeconds(plan: Plan): number
	local st = Skydive.new()
	local t = 0
	local dt = 0.25
	repeat
		Skydive.step(st, plan, dt)
		t += dt
	until st.cycles >= 1 or t > 7200
	return t
end

return Skydive
