--!strict
-- Twinspan 6: original, unbranded twin-fuselage six-engine giant. Two long fuselages,
-- 28 m apart, joined by one straight 117 m wing: the widest wingspan in the game, built
-- to carry huge loads slung between the hulls. The crew sit in the right-hand hull; the
-- left one is empty. Each hull has its own tail, nose gear and main gear. Too wide for
-- the gates: it starts on a runway. Slow, very stable and enormous.
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM
-- (halfway between the hulls).

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

local HULL_X = 14.0 -- each fuselage's centreline, metres either side of the CoM
local R = 3.0 -- fuselage radius

-- Wing reference (also used to hang the engines): one straight wing through both hulls.
local ROOT_X, ROOT_Y, ROOT_Z, SWEEP, DIH = 0.5, 1.2, -6.0, 8, 1
local SPAN, ROOT_T, TIP_T = 58.0, 1.8, 0.5
local function wingY(x: number): number
	return ROOT_Y + (x - ROOT_X) * math.tan(rad(DIH))
end
local function wingLE(x: number): number
	return ROOT_Z + (x - ROOT_X) * math.tan(rad(SWEEP))
end
local function wingT(x: number): number
	return ROOT_T - (ROOT_T - TIP_T) * (x - ROOT_X) / SPAN
end

local ENGINE_R = 1.3
local function engine(name: string, x: number): any
	local ax = math.abs(x)
	return {
		name = name, component = name,
		pos = { x, wingY(ax) - wingT(ax) / 2 - 0.35 - ENGINE_R, wingLE(ax) - 2.5 }, axis = { 0, 0, -1 },
		maxThrust = 225000, idleN1 = 22, spoolUpTau = 3.2, spoolDownTau = 2.1,
		startTime = 16, reverseFraction = 0.35,
		fuelFlowIdle = 0.3, fuelFlowMax = 2.6,
	}
end

-- two between the hulls, two either side outboard
local ENGINES = {
	engine("LeftOuterEngine", -30.0),
	engine("LeftMidEngine", -22.0),
	engine("LeftInnerEngine", -6.0),
	engine("RightInnerEngine", 6.0),
	engine("RightMidEngine", 22.0),
	engine("RightOuterEngine", 30.0),
}

local function engineComp(e: any): any
	return Kit.comp(if e.pos[1] < 0 then "LeftWing" else "RightWing", 5000, 4, 16, e.pos)
end

local NOSE_Z, MAIN_Z = -27.0, 2.6

local function hullPointsFor(x: number): { any }
	return {
		{ x, -R, -32, "ForwardFuselage" }, { x, -R, -16, "ForwardFuselage" }, { x, -R, 0, "Fuselage" },
		{ x, -R, 12, "AftFuselage" }, { x, -0.6, 31, "AftFuselage" },
	}
end

local hullPoints = {
	{ -58.5, 2.2, 2.0, "LeftWing" }, { 58.5, 2.2, 2.0, "RightWing" },
}
for _, x in { -HULL_X, HULL_X } do
	for _, hp in hullPointsFor(x) do
		table.insert(hullPoints, hp)
	end
end
for _, e in ENGINES do
	table.insert(hullPoints, { e.pos[1], e.pos[2] - ENGINE_R, e.pos[3], e.component })
end

local config = {
	id = "twinspan6",
	displayName = "Twinspan 6",
	class = "Twin-fuselage six-engine giant",
	description = "Two fuselages joined by a 117 m wing, the widest in the game, with six engines. Too wide for the gates, so it starts on a runway. Slow, very stable and enormous.",
	unlocked = true,
	seats = 6,
	difficulty = 4,
	minRunwayM = 2500,
	soundProfile = "heavy",
	assist = { easyBankDeg = 30, easyRollLead = 2.4 },

	mass = 400000, -- kg, a light game weight including initial fuel
	inertia = { roll = 7.5e7, pitch = 9.5e7, yaw = 1.6e8 },
	fuel = { capacity = 280000, initial = 65000 },

	speeds = {
		rotate = 140, v2 = 150, approach = 142, vref = 136, cruise = 260, vmo = 320,
		flapLimits = { 999, 250, 210, 185, 170 }, gearLimit = 230,
	},

	aero = {
		wingSpan = 117.0,
		wingArea = 1057,
		meanChord = 9.4,
		panels = Kit.panels(
			{ area = 1057, x = 26.0, y = 1.6, z = 0.4, dihedralDeg = DIH, aspect = 12.9, oswald = 0.84, clAlpha = 5.4, cl0 = 0.26, incidenceDeg = 2.0, stallDeg = 14, stallWidthDeg = 4, cd0 = 0.0085, cm0 = -0.05, chord = 9.4 },
			{ area = 220, pos = { 0, 2.0, 31.0 }, aspect = 4.5, clAlpha = 4.1, incidenceDeg = -3.0, chord = 7.0, downwash = 0.6 },
			{ area = 118, pos = { 0, 7.5, 29.0 }, aspect = 1.6, clAlpha = 2.9, chord = 6.2 }
		),
		bodyDrag = { x = 500, y = 450, z = 8.0 },
		bodyDragPos = { 0, 0, -2.0 },
		gearDragArea = 22,
		extraDamping = { roll = 10000, pitch = 60000, yaw = 80000 },
		elevator = { maxDeflection = rad(25), clPerRad = 1.7 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.45 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.4 },
		trim = { maxDeflection = rad(13) },
		flaps = {
			labels = { "UP", "1", "2", "3", "FULL" },
			deflectionDeg = { 0, 8, 17, 26, 35 },
			dCl = { 0, 0.30, 0.55, 0.82, 1.05 },
			dCd = { 0, 0.004, 0.012, 0.026, 0.046 },
			dStallDeg = { 0, 0.5, 0.5, 0, 0 },
			dCm = { 0, -0.02, -0.035, -0.05, -0.07 },
			travelTime = 4.0,
		},
		speedbrake = { dCl = -0.30, dCd = 0.035 },
		groundEffect = true,
	},

	engines = ENGINES,

	gear = {
		retractTime = 12,
		units = {
			Kit.gear("LeftNoseGear", "LeftNoseGear", { -HULL_X, -2.0, NOSE_Z }, { nose = true, strut = 2.5, wheel = 0.62, travel = 0.45, damping = 0.65, steerDeg = 60, wheels = 2, wheelSpacing = 0.9 }),
			Kit.gear("RightNoseGear", "RightNoseGear", { HULL_X, -2.0, NOSE_Z }, { nose = true, strut = 2.5, wheel = 0.62, travel = 0.45, damping = 0.65, steerDeg = 60, wheels = 2, wheelSpacing = 0.9 }),
			Kit.gear("LeftWingGear", "LeftWingGear", { -HULL_X - 2.2, -2.2, MAIN_Z }, { strut = 2.3, wheel = 0.68, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 2, rowSpacing = 1.5, retractAxis = "z", retractDeg = 88 }),
			Kit.gear("LeftBodyGear", "LeftBodyGear", { -HULL_X + 2.2, -2.2, MAIN_Z }, { strut = 2.3, wheel = 0.68, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 2, rowSpacing = 1.5, retractAxis = "z", retractDeg = -88 }),
			Kit.gear("RightBodyGear", "RightBodyGear", { HULL_X - 2.2, -2.2, MAIN_Z }, { strut = 2.3, wheel = 0.68, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 2, rowSpacing = 1.5, retractAxis = "z", retractDeg = 88 }),
			Kit.gear("RightWingGear", "RightWingGear", { HULL_X + 2.2, -2.2, MAIN_Z }, { strut = 2.3, wheel = 0.68, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 2, rowSpacing = 1.5, retractAxis = "z", retractDeg = -88 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 9, 36, { 0, 0, 0 }),
		-- both hulls' noses and tails (one component each, so they break the same way as
		-- a single fuselage's)
		ForwardFuselage = Kit.comp("Fuselage", 36000, 8, 30, { 0, -1.0, -22 }),
		AftFuselage = Kit.comp("Fuselage", 28000, 7, 28, { 0, -0.5, 22 }),
		LeftWing = Kit.comp("Fuselage", 36000, 6, 22, { -30, 1.6, 2 }),
		RightWing = Kit.comp("Fuselage", 36000, 6, 22, { 30, 1.6, 2 }),
		LeftOuterEngine = engineComp(ENGINES[1]),
		LeftMidEngine = engineComp(ENGINES[2]),
		LeftInnerEngine = engineComp(ENGINES[3]),
		RightInnerEngine = engineComp(ENGINES[4]),
		RightMidEngine = engineComp(ENGINES[5]),
		RightOuterEngine = engineComp(ENGINES[6]),
		HorizontalStab = Kit.comp("AftFuselage", 5000, 5, 18, { 0, 2.0, 31 }),
		VerticalStab = Kit.comp("AftFuselage", 4200, 5, 18, { 0, 7.5, 29 }),
		LeftNoseGear = Kit.comp("ForwardFuselage", 1600, 6, 18, { -HULL_X, -4.5, NOSE_Z }, { gear = true }),
		RightNoseGear = Kit.comp("ForwardFuselage", 1600, 6, 18, { HULL_X, -4.5, NOSE_Z }, { gear = true }),
		LeftWingGear = Kit.comp("Fuselage", 4200, 6, 20, { -HULL_X - 2.2, -4.5, MAIN_Z }, { gear = true }),
		LeftBodyGear = Kit.comp("Fuselage", 4200, 6, 20, { -HULL_X + 2.2, -4.5, MAIN_Z }, { gear = true }),
		RightBodyGear = Kit.comp("Fuselage", 4200, 6, 20, { HULL_X - 2.2, -4.5, MAIN_Z }, { gear = true }),
		RightWingGear = Kit.comp("Fuselage", 4200, 6, 20, { HULL_X + 2.2, -4.5, MAIN_Z }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 3.3, sinkFail = 4.8, sinkDetach = 6.5, sideSpeedFail = 9 },
	gLimit = 2.8,

	hullPoints = hullPoints,

	cameras = {
		cockpit = { HULL_X - 0.6, 0.95, -32.0 },
		chaseDistance = 170,
		chaseHeight = 34,
	},

	geometry = {
		fuselage = {
			radius = R,
			noseZ = -36.0, cabinStartZ = -30.0, forwardSplitZ = -12.0, aftSplitZ = 12.0,
			cabinEndZ = 16.0, tailEndZ = 34.0, tailUpsweep = 2.6, noseDrop = 0.6,
			windowRows = { 0.9 }, windowPitch = 0.8, windowStartZ = -28.5, windowEndZ = -24.0,
			doors = { -27.0, 13.5 },
			windscreen = { at = 0.55 },
			bellyFairing = false,
			-- the second hull: 28 m apart, the crew in the right one
			twin = { spacing = HULL_X * 2, crewSide = 1 },
		},
		wing = {
			mount = "mid",
			rootLE = { ROOT_X, ROOT_Y, ROOT_Z }, rootChord = 13.0, tipChord = 5.0, span = SPAN,
			sweepDeg = SWEEP, dihedralDeg = DIH, rootThickness = ROOT_T, tipThickness = TIP_T,
			aileronStart = 0.74, flapEnd = 0.62, controlChord = 0.24,
			wingletHeight = 0,
		},
		engine = { length = 6.4, radius = ENGINE_R, kind = "turbofan", fanBlades = 12, ringSegments = 10 },
		-- each hull's own tailplane and fin
		hstab = {
			rootLE = { 0.6, 1.9, 27.0 }, rootChord = 8.0, tipChord = 3.2, span = 9.0,
			sweepDeg = 28, dihedralDeg = 4, thickness = 0.6, controlChord = 0.3,
		},
		vstab = {
			rootLE = { 0, 2.8, 23.5 }, rootChord = 9.0, tipChord = 3.5, height = 9.5,
			sweepDeg = 38, thickness = 0.6, controlChord = 0.3,
		},
		seat = { HULL_X - 0.6, 0.2, -31.8 },
		livery = {
			body = { 244, 245, 248 },
			belly = { 180, 186, 196 },
			stripe = { 200, 40, 50 },
			accent = { 200, 40, 50 },
			tail = { 28, 34, 46 },
			wing = { 210, 214, 220 },
			engine = { 226, 230, 236 },
			code = "TS-006",
		},
	},
}

return config
