--!strict
-- Sonicjet 55: original, unbranded supersonic business-jet prototype: a slim needle body
-- with a row of small windows for a dozen passengers, a thin delta wing with elevons,
-- two afterburning turbofans on short pylons at the back of the fuselage and one tall fin.
-- Cruises at about Mach 1.6 high up; lands nose-high and fast like its big airliner cousin.
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

local function engine(name: string, x: number): any
	return {
		name = name, component = name,
		pos = { x, 0.1, 9.6 }, axis = { 0, 0, -1 },
		maxThrust = 64000, idleN1 = 22, spoolUpTau = 1.8, spoolDownTau = 1.2,
		startTime = 10, reverseFraction = 0.3, lapseSpeed = 900,
		-- supersonic intakes: thrust grows with speed; full throttle lights the afterburners
		ramGain = 2.0, ramDensitySpan = 0.55, ramPeakMach = 1.8, afterburner = { above = 0.95, thrustMul = 1.3, fuelMul = 3 },
		fuelFlowIdle = 0.08, fuelFlowMax = 1.3,
	}
end

local config = {
	id = "sonicjet55",
	displayName = "Sonicjet 55",
	class = "Supersonic business jet prototype",
	description = "A twelve-seat supersonic business jet prototype. Cruises at about Mach 1.6 high up; full throttle lights the afterburners.",
	unlocked = true,
	seats = 12,
	difficulty = 3,
	minRunwayM = 2000,
	soundProfile = "jet",
	assist = { easyBankDeg = 45, easyRollLead = 1.0 },

	mass = 25000,
	inertia = { roll = 4e5, pitch = 1.3e6, yaw = 1.4e6 },
	fuel = { capacity = 12000, initial = 7000 },

	speeds = {
		rotate = 160, v2 = 180, approach = 160, vref = 150, cruise = 340, vmo = 1000,
		flapLimits = { 999, 230 }, gearLimit = 270,
	},

	aero = {
		wingSpan = 14.6,
		wingArea = 125,
		meanChord = 9,
		panels = Kit.panels(
			{ area = 125, x = 2.6, y = -0.4, z = 0.8, dihedralDeg = 3, aspect = 1.9, oswald = 0.75, clAlpha = 4.2, cl0 = 0.2, incidenceDeg = 2.0, stallDeg = 17, stallWidthDeg = 6, cd0 = 0.006, cm0 = 0, chord = 9 },
			{ area = 16, pos = { 0, -0.4, 7.8 }, aspect = 3, clAlpha = 3.0, incidenceDeg = -1.5, chord = 1.5, downwash = 0.6 },
			{ area = 16, pos = { 0, 2.6, 10.6 }, aspect = 1.3, clAlpha = 2.6, chord = 3.8 }
		),
		bodyDrag = { x = 45, y = 58, z = 0.5 },
		bodyDragPos = { 0, 0, -2.0 },
		gearDragArea = 1.2,
		extraDamping = { roll = 5000, pitch = 12000, yaw = 4000 },
		elevator = { maxDeflection = rad(25), clPerRad = 3.6 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.2 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.4 },
		trim = { maxDeflection = rad(13) },
		flaps = {
			-- a delta has no real flaps: "LAND" droops the inboard elevons a little
			labels = { "UP", "LAND" },
			deflectionDeg = { 0, 8 },
			dCl = { 0, 0.16 },
			dCd = { 0, 0.012 },
			dStallDeg = { 0, 0 },
			dCm = { 0, 0 },
			travelTime = 3.0,
		},
		speedbrake = { dCl = -0.1, dCd = 0.03 },
		groundEffect = true,
		-- a thin, sharp delta built for Mach 2: little drag rise through the sound barrier
		waveDrag = { mcrit = 0.95, peak = 0.012 },
	},

	engines = {
		engine("LeftEngine", -1.95),
		engine("RightEngine", 1.95),
	},

	gear = {
		retractTime = 6,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -0.9, -10.0 }, { nose = true, strut = 1.5, wheel = 0.32, travel = 0.36, damping = 0.9, steerDeg = 60, wheels = 2, wheelSpacing = 0.4 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -2.2, -0.8, 1.5 }, { strut = 1.5, wheel = 0.42, travel = 0.34, wheels = 2, wheelSpacing = 0.4 }),
			Kit.gear("RightMainGear", "RightMainGear", { 2.2, -0.8, 1.5 }, { strut = 1.5, wheel = 0.42, travel = 0.34, wheels = 2, wheelSpacing = 0.4 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 8, 32, { 0, -1.0, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 2400, 7, 27, { 0, -0.5, -9.5 }),
		AftFuselage = Kit.comp("Fuselage", 1800, 6, 25, { 0, -0.2, 8.5 }),
		LeftWing = Kit.comp("Fuselage", 2200, 6, 21, { -3.1, -0.4, 1.8 }),
		RightWing = Kit.comp("Fuselage", 2200, 6, 21, { 3.1, -0.4, 1.8 }),
		LeftEngine = Kit.comp("AftFuselage", 1600, 4, 15, { -1.95, 0.1, 8.0 }),
		RightEngine = Kit.comp("AftFuselage", 1600, 4, 15, { 1.95, 0.1, 8.0 }),
		VerticalStab = Kit.comp("AftFuselage", 300, 5, 17, { 0, 2.6, 10.6 }),
		HorizontalStab = Kit.comp("Fuselage", 200, 5, 17, { 0, -0.4, 7.8 }),
		NoseGear = Kit.comp("ForwardFuselage", 120, 6, 17, { 0, -2.2, -10.0 }, { gear = true }),
		LeftMainGear = Kit.comp("LeftWing", 400, 6, 19, { -2.2, -2.2, 1.5 }, { gear = true }),
		RightMainGear = Kit.comp("RightWing", 400, 6, 19, { 2.2, -2.2, 1.5 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 4.2, sinkFail = 5.6, sinkDetach = 7.2, sideSpeedFail = 8 },
	gLimit = 3.5,

	hullPoints = {
		{ 0, -1.0, -15, "ForwardFuselage" }, { 0, -1.0, -7, "ForwardFuselage" }, { 0, -1.0, 0, "Fuselage" },
		{ 0, -0.8, 6, "AftFuselage" }, { 0, -0.2, 13, "AftFuselage" },
		{ -7.2, -0.4, 5.0, "LeftWing" }, { 7.2, -0.4, 5.0, "RightWing" },
		{ -1.95, -0.45, 9.6, "LeftEngine" }, { 1.95, -0.45, 9.6, "RightEngine" },
	},

	cameras = {
		cockpit = { -0.35, 0.35, -13.6 },
		chaseDistance = 45,
		chaseHeight = 9,
	},

	geometry = {
		fuselage = {
			radius = 1.0,
			noseZ = -18.0, cabinStartZ = -13.4, forwardSplitZ = -5.0, aftSplitZ = 5.0,
			cabinEndZ = 7.5, tailEndZ = 14.0, tailUpsweep = 0.6, noseDrop = 0.0, tailTipFraction = 0.2,
			windowRows = { 0.25 }, windowPitch = 0.9, windowWidth = 0.2, windowHeight = 0.3,
			windowStartZ = -10.5, windowEndZ = 3.5, doors = { -12.0 }, apu = false, bellyFairing = false,
			windscreen = { yLow = 0.3, yHigh = 0.85, panes = { 2, 24, 44 } },
			pitot = 0.5,
		},
		wing = {
			mount = "low",
			rootLE = { 0.9, -0.4, -7.5 }, rootChord = 13.2, tipChord = 1.2, span = 6.4,
			sweepDeg = 60, dihedralDeg = 0, rootThickness = 0.42, tipThickness = 0.1,
			aileronStart = 0.8, flapEnd = 0.25, controlChord = 0.1, spoilers = false,
			wingletHeight = 0,
		},
		engine = { length = 4.2, radius = 0.5, mount = "fuselage", fanBlades = 14 },
		-- the "tailplane" is the inboard elevons along the wing's trailing edge
		hstab = {
			rootLE = { 0.95, -0.4, 5.4 }, rootChord = 1.3, tipChord = 1.1, span = 4.2,
			sweepDeg = 2.2, dihedralDeg = 0, thickness = 0.14, controlChord = 0.75,
		},
		vstab = {
			rootLE = { 0, 0.8, 7.0 }, rootChord = 6.0, tipChord = 1.6, height = 4.0,
			sweepDeg = 55, thickness = 0.26, controlChord = 0.3,
		},
		seat = { -0.35, -0.45, -13.4 },
		livery = {
			body = { 248, 248, 250 },
			belly = { 60, 64, 72 },
			stripe = { 230, 130, 20 },
			accent = { 230, 130, 20 },
			tail = { 60, 64, 72 },
			wing = { 238, 240, 244 },
			engine = { 60, 64, 72 },
			code = "SJ-55",
		},
	},
}

return config
