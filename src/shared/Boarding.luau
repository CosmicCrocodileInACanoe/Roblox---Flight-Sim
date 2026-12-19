--!strict
-- Passengers boarding before departure (pure: no Roblox APIs, so tests/test_boarding.luau
-- can check it offline; client/BoardingController draws it).
--
-- Every flight that starts on the ground at an airport (a gate or the runway) begins
-- with the passengers getting on, live, while you sit in the cockpit: an apron bus pulls
-- up off the left side, the front left door is open with airstairs against it, and the
-- passengers walk across, climb the stairs and go in. Light aircraft have no stairs:
-- people just walk up and climb in. It takes about half a minute; start taxiing any time
-- and the doors close on whoever is still outside.
--
-- Distances are metres, measured from the door: `out` is straight out from the side of
-- the fuselage at the door, `up` above the ground under the door, `side` along the
-- fuselage (positive toward the tail).

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Rescue = req("Rescue")

local Boarding = {}

Boarding.P = {
	maxPeople = 24, -- people drawn at most (each stands for a share of the passengers)
	totalS = 18, -- the last person leaves the bus about this long after the first
	minEveryS = 0.7,
	maxEveryS = 2.2,
	walkMps = 1.5,
	climbMps = 0.55, -- up the stairs (vertical)
	busOutM = 24, -- the bus parks this far out from the door
	stairsSlope = 1.5, -- metres of stairs run per metre of height
	minStairsM = 0.45, -- a sill lower than this needs no stairs (a light aircraft)
	insideM = 0.8, -- walk this far through the door, then they're aboard
	queueSpreadM = 0.5, -- people walk in a loose line, not exactly on top of each other
	moveCutM = 1.5, -- the aircraft moving this far ends boarding (doors close)
	moveSpeedMps = 0.8, -- ...and only while it is really rolling, not settling or rocking
	settleS = 2.5, -- after the aircraft is released, it settles on its gear for this long
}

-- Who boards: everyone but the pilot, already in the cockpit. A single-seater has nobody.
function Boarding.passengers(cfg: any): number
	if not cfg or (cfg.seats ~= nil and cfg.seats <= 1) then
		return 0
	end
	return math.max(0, Rescue.passengers(cfg) - 1)
end

-- Does this flight start with boarding?
function Boarding.applies(cfg: any, spawnKind: string?, mode: string?): boolean
	if spawnKind ~= "gate" and spawnKind ~= "runway" then
		return false -- in the air, on approach or on the water: they're already aboard
	end
	if mode == "stunts" then
		return false -- racers start at once
	end
	return Boarding.passengers(cfg) > 0
end

-- The people drawn, each with how many passengers they stand for.
function Boarding.people(passengers: number): { number }
	local n = math.clamp(passengers, 0, Boarding.P.maxPeople)
	local out = {}
	local left = passengers
	for i = 1, n do
		local share = math.ceil(left / (n - i + 1))
		out[i] = share
		left -= share
	end
	return out
end

-- Seconds between people setting off.
function Boarding.every(n: number): number
	local P = Boarding.P
	if n <= 1 then
		return P.minEveryS
	end
	return math.clamp(P.totalS / (n - 1), P.minEveryS, P.maxEveryS)
end

-- Length of the stairs' run along the ground for a sill `h` metres up (0: no stairs).
function Boarding.stairsRun(h: number): number
	if h < Boarding.P.minStairsM then
		return 0
	end
	return h * Boarding.P.stairsSlope
end

export type Place = { out: number, up: number, side: number, state: string, facing: number }

-- Where person `i` (1-based) is `e` seconds after they set off, for a sill `h` m up.
-- state: "walk" (across the apron) | "climb" (up the stairs or in) | "inside" (aboard).
-- facing: +1 walking toward the aircraft (all of them do).
function Boarding.at(e: number, h: number, i: number): Place
	local P = Boarding.P
	local run = Boarding.stairsRun(h)
	local foot = run + 0.6 -- where the stairs start
	-- a loose line: each person a little to one side
	local side = (((i * 7) % 5) - 2) * P.queueSpreadM * 0.5
	local walkLen = math.max(0, P.busOutM - foot)
	local tWalk = walkLen / P.walkMps
	if e < tWalk then
		local f = e / math.max(tWalk, 1e-6)
		-- drift into single file as they reach the stairs
		return { out = P.busOutM - walkLen * f, up = 0, side = side * (1 - f), state = "walk", facing = 1 }
	end
	local climbLen = math.max(h, 0)
	local tClimb = if climbLen > 0 then climbLen / P.climbMps else 0.6
	if e < tWalk + tClimb then
		local f = (e - tWalk) / tClimb
		return { out = foot - (foot - 0.6) * f, up = climbLen * f, side = 0, state = "climb", facing = 1 }
	end
	local tIn = (0.6 + P.insideM) / P.walkMps
	if e < tWalk + tClimb + tIn then
		local f = (e - tWalk - tClimb) / tIn
		return { out = 0.6 - (0.6 + P.insideM) * f, up = climbLen, side = 0, state = "climb", facing = 1 }
	end
	return { out = -P.insideM, up = climbLen, side = 0, state = "inside", facing = 1 }
end

-- How long one person takes from the bus to their seat.
function Boarding.tripS(h: number): number
	local P = Boarding.P
	local run = Boarding.stairsRun(h)
	local walkLen = math.max(0, P.busOutM - (run + 0.6))
	local climb = if h > 0 then h / P.climbMps else 0.6
	return walkLen / P.walkMps + climb + (0.6 + P.insideM) / P.walkMps
end

-- How long boarding takes in all for `passengers` and a sill `h` m up.
function Boarding.duration(passengers: number, h: number): number
	local n = #Boarding.people(passengers)
	if n == 0 then
		return 0
	end
	return (n - 1) * Boarding.every(n) + Boarding.tripS(h)
end

-- Has the aircraft moved off, so the doors close? `sinceReleaseS`: seconds since the
-- aircraft was let go to its physics (nil while it is still held). `distM`: how far it
-- has gone from where it came to rest. `speedMps`: its ground speed now.
-- A new aircraft drops onto its gear and can jolt (after a restart the pilot arrives
-- with the old flight's momentum), so nothing in the first moments counts.
-- `braked`: the parking brake is on. Boarding sets it, so an aircraft that starts with
-- its engines running (a runway start) can't creep away at idle and shut the doors
-- before anyone is on: only the pilot letting the brake off and rolling ends it.
function Boarding.movedOff(sinceReleaseS: number?, distM: number, speedMps: number, braked: boolean?): boolean
	local P = Boarding.P
	if braked or sinceReleaseS == nil or sinceReleaseS < P.settleS then
		return false
	end
	return distM > P.moveCutM and speedMps > P.moveSpeedMps
end

function Boarding.startMessage(passengers: number): string
	return string.format("Boarding: %d %s getting on. Watch from the wing or chase camera (C). Parking brake is on: release it (P) and taxi when you're ready.",
		passengers, if passengers == 1 then "passenger is" else "passengers are")
end

function Boarding.doneMessage(aboard: number, total: number): string
	if aboard >= total then
		return string.format("Boarding complete: all %d on board. Doors closed, ready to go!", total)
	end
	return string.format("Doors closed early: %d of %d passengers made it on board.", aboard, total)
end

return Boarding
