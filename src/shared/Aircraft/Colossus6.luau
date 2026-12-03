--!strict
-- Colossus 6: original, unbranded six-engine heavy-lift freighter, modelled on the size of
-- the biggest cargo aircraft ever flown (an 87 m wing and an 84 m body). High wing with a
-- slight droop, six turbofans on pylons, a long straight tailplane with a fin on each tip,
-- an upswept tail and fourteen pairs of main wheels in fairings along the belly. The
-- largest and heaviest aircraft in the game; slow to respond, very stable, needs the long
-- runway.
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

-- Wing reference (also used to hang the engines): high-mounted, -3 deg anhedral.
local ROOT_X, ROOT_Y, ROOT_Z, SWEEP = 3.2, 3.0, -9.4, 30
local function wingY(x: number): number
	return ROOT_Y - (x - ROOT_X) * math.tan(rad(3))
end
local function wingLE(x: number): number
	return ROOT_Z + (x - ROOT_X) * math.tan(rad(SWEEP))
end

local ENGINE_R = 1.25
local function engine(name: string, x: number): any
	local ax = math.abs(x)
	local th = 2.0 - (2.0 - 0.45) * (ax - ROOT_X) / 40.5
	return {
		name = name, component = name,
		pos = { x, wingY(ax) - th / 2 - 0.35 - ENGINE_R, wingLE(ax) - 2.5 }, axis = { 0, 0, -1 },
		maxThrust = 232000, idleN1 = 22, spoolUpTau = 3.2, spoolDownTau = 2.1,
		startTime = 16, reverseFraction = 0.35,
		fuelFlowIdle = 0.3, fuelFlowMax = 2.6,
	}
end

local ENGINES = {
	engine("LeftOuterEngine", -24.5),
	engine("LeftMidEngine", -17.5),
	engine("LeftInnerEngine", -10.5),
	engine("RightInnerEngine", 10.5),
	engine("RightMidEngine", 17.5),
	engine("RightOuterEngine", 24.5),
}

local function engineComp(e: any): any
	return Kit.comp(if e.pos[1] < 0 then "LeftWing" else "RightWing", 5200, 4, 16, e.pos)
end

local GEAR_Y, STRUT, WHEEL = -2.8, 1.7, 0.65

local config = {
	id = "colossus6",
	displayName = "Colossus 6",
	class = "Six-engine heavy-lift freighter",
	description = "The biggest aircraft in the game, sized like the largest cargo planes ever built: six engines, an 87 m wing and 28 main wheels. Slow, steady and enormous.",
	unlocked = true,
	seats = 6,
	difficulty = 4,
	minRunwayM = 2500,
	soundProfile = "heavy",
	assist = { easyBankDeg = 35, easyRollLead = 2.4 },

	mass = 420000, -- kg, a light game weight including initial fuel
	inertia = { roll = 7.0e7, pitch = 1.05e8, yaw = 1.8e8 },
	fuel = { capacity = 300000, initial = 70000 },

	speeds = {
		rotate = 148, v2 = 158, approach = 145, vref = 140, cruise = 280, vmo = 330,
		flapLimits = { 999, 255, 215, 190, 175 }, gearLimit = 240,
	},

	aero = {
		wingSpan = 87.4,
		wingArea = 905,
		meanChord = 10.6,
		panels = Kit.panels(
			{ area = 905, x = 19.0, y = 2.2, z = 1.4, dihedralDeg = -3, aspect = 8.6, oswald = 0.82, clAlpha = 5.0, cl0 = 0.26, incidenceDeg = 2.0, stallDeg = 14, stallWidthDeg = 4, cd0 = 0.0085, cm0 = -0.05, chord = 10.6 },
			{ area = 250, pos = { 0, 4.0, 36.0 }, aspect = 4.6, clAlpha = 4.1, incidenceDeg = -3.0, chord = 7.0, downwash = 0.6 },
			{ area = 150, pos = { 0, 8.5, 39.0 }, aspect = 1.6, clAlpha = 2.9, chord = 5.6 }
		),
		bodyDrag = { x = 360, y = 320, z = 6.0 },
		bodyDragPos = { 0, 0, -2.0 },
		gearDragArea = 20,
		extraDamping = { roll = 14000, pitch = 60000, yaw = 72000 },
		elevator = { maxDeflection = rad(25), clPerRad = 1.7 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.30 },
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
			Kit.gear("NoseGear", "NoseGear", { 0, GEAR_Y, -35.0 }, { nose = true, strut = STRUT, wheel = 0.6, travel = 0.45, damping = 0.65, steerDeg = 65, wheels = 2, wheelSpacing = 0.9, rows = 2, rowSpacing = 1.4 }),
			Kit.gear("LeftFwdGear", "LeftFwdGear", { -3.1, GEAR_Y, 1.8 }, { strut = STRUT, wheel = WHEEL, travel = 0.5, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 3, rowSpacing = 1.4, retractDeg = -90 }),
			Kit.gear("RightFwdGear", "RightFwdGear", { 3.1, GEAR_Y, 1.8 }, { strut = STRUT, wheel = WHEEL, travel = 0.5, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 3, rowSpacing = 1.4, retractDeg = -90 }),
			Kit.gear("LeftAftGear", "LeftAftGear", { -3.1, GEAR_Y, 6.4 }, { strut = STRUT, wheel = WHEEL, travel = 0.5, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 4, rowSpacing = 1.4, retractDeg = -90 }),
			Kit.gear("RightAftGear", "RightAftGear", { 3.1, GEAR_Y, 6.4 }, { strut = STRUT, wheel = WHEEL, travel = 0.5, damping = 0.65, wheels = 2, wheelSpacing = 1.1, rows = 4, rowSpacing = 1.4, retractDeg = -90 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 9, 36, { 0, -2.5, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 40000, 8, 30, { 0, -1.5, -26 }),
		AftFuselage = Kit.comp("Fuselage", 30000, 7, 28, { 0, -0.5, 26 }),
		LeftWing = Kit.comp("Fuselage", 36000, 6, 22, { -22, 2.2, 3 }),
		RightWing = Kit.comp("Fuselage", 36000, 6, 22, { 22, 2.2, 3 }),
		LeftOuterEngine = engineComp(ENGINES[1]),
		LeftMidEngine = engineComp(ENGINES[2]),
		LeftInnerEngine = engineComp(ENGINES[3]),
		RightInnerEngine = engineComp(ENGINES[4]),
		RightMidEngine = engineComp(ENGINES[5]),
		RightOuterEngine = engineComp(ENGINES[6]),
		HorizontalStab = Kit.comp("AftFuselage", 5500, 5, 18, { 0, 4.0, 36 }),
		VerticalStab = Kit.comp("HorizontalStab", 4500, 5, 18, { 0, 8.5, 39 }),
		NoseGear = Kit.comp("ForwardFuselage", 2200, 6, 18, { 0, -4.6, -35 }, { gear = true }),
		LeftFwdGear = Kit.comp("Fuselage", 4500, 6, 20, { -3.1, -4.6, 1.8 }, { gear = true }),
		RightFwdGear = Kit.comp("Fuselage", 4500, 6, 20, { 3.1, -4.6, 1.8 }, { gear = true }),
		LeftAftGear = Kit.comp("Fuselage", 5500, 6, 20, { -3.1, -4.6, 6.4 }, { gear = true }),
		RightAftGear = Kit.comp("Fuselage", 5500, 6, 20, { 3.1, -4.6, 6.4 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 3.3, sinkFail = 4.8, sinkDetach = 6.5, sideSpeedFail = 9 },
	gLimit = 2.8,

	hullPoints = {
		{ 0, -3.4, -40, "ForwardFuselage" }, { 0, -3.4, -20, "ForwardFuselage" }, { 0, -3.4, 0, "Fuselage" },
		{ 0, -3.2, 14, "AftFuselage" }, { 0, 0.6, 38, "AftFuselage" },
		{ -43.5, 0.9, 21, "LeftWing" }, { 43.5, 0.9, 21, "RightWing" },
		{ ENGINES[1].pos[1], ENGINES[1].pos[2] - ENGINE_R, ENGINES[1].pos[3], "LeftOuterEngine" },
		{ ENGINES[2].pos[1], ENGINES[2].pos[2] - ENGINE_R, ENGINES[2].pos[3], "LeftMidEngine" },
		{ ENGINES[3].pos[1], ENGINES[3].pos[2] - ENGINE_R, ENGINES[3].pos[3], "LeftInnerEngine" },
		{ ENGINES[4].pos[1], ENGINES[4].pos[2] - ENGINE_R, ENGINES[4].pos[3], "RightInnerEngine" },
		{ ENGINES[5].pos[1], ENGINES[5].pos[2] - ENGINE_R, ENGINES[5].pos[3], "RightMidEngine" },
		{ ENGINES[6].pos[1], ENGINES[6].pos[2] - ENGINE_R, ENGINES[6].pos[3], "RightOuterEngine" },
		{ -16.0, 9.0, 39.0, "VerticalStab" }, { 16.0, 9.0, 39.0, "VerticalStab" },
	},

	cameras = {
		cockpit = { -0.7, 1.3, -39.0 },
		chaseDistance = 150,
		chaseHeight = 30,
	},

	geometry = {
		fuselage = {
			radius = 3.4,
			noseZ = -44.0, cabinStartZ = -37.0, forwardSplitZ = -14.0, aftSplitZ = 14.0,
			cabinEndZ = 18.0, tailEndZ = 40.0, tailUpsweep = 3.6, noseDrop = 0.8, tailTipFraction = 0.22,
			-- a freighter: a short row of crew-rest windows behind the flight deck only
			windowRows = { 0.9 }, windowPitch = 0.8, windowStartZ = -35.0, windowEndZ = -30.0,
			doors = { -34.5, 12.5 }, apu = true,
			windscreen = { yLow = 0.55, yHigh = 1.4 },
			sponsons = { x = 3.2, y = -2.5, z0 = -0.8, z1 = 9.4, r = 1.35 },
			bellyFairing = false,
		},
		wing = {
			mount = "high",
			rootLE = { ROOT_X, ROOT_Y, ROOT_Z }, rootChord = 15.0, tipChord = 4.0, span = 40.5,
			sweepDeg = SWEEP, dihedralDeg = -3, rootThickness = 2.0, tipThickness = 0.45,
			aileronStart = 0.72, flapEnd = 0.6, controlChord = 0.24,
			wingletHeight = 0,
		},
		engine = { length = 6.2, radius = ENGINE_R, kind = "turbofan", fanBlades = 12, ringSegments = 10 },
		-- a straight, wide tailplane with an end-plate fin on each tip
		hstab = {
			rootLE = { 0.6, 3.9, 32.5 }, rootChord = 8.5, tipChord = 5.2, span = 15.9,
			sweepDeg = 14, dihedralDeg = 0, thickness = 0.7, controlChord = 0.3,
		},
		vstab = {
			rootLE = { 0, 4.0, 36.0 }, rootChord = 7.2, tipChord = 4.2, height = 9.0,
			sweepDeg = 30, thickness = 0.6, controlChord = 0.3,
			count = 2, spacing = 32.6,
		},
		seat = { -0.7, 0.5, -38.7 },
		livery = {
			body = { 236, 238, 240 },
			belly = { 200, 204, 210 },
			stripe = { 30, 70, 150 },
			accent = { 250, 190, 40 },
			tail = { 30, 70, 150 },
			wing = { 214, 218, 224 },
			engine = { 220, 224, 230 },
			code = "CL-006",
		},
	},
}

return config
