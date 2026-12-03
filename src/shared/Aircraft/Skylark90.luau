--!strict
-- Skylark 90: original, unbranded regional twinjet (about 90-100 seats). A smaller,
-- lighter cousin of the Meridian 200: two under-wing turbofans, a low swept wing with
-- winglets and a conventional tail. Quick and light on the controls; the easiest jet
-- airliner to fly between the two cities.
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
		pos = { x, -1.93, -2.5 }, axis = { 0, 0, -1 },
		maxThrust = 72000, idleN1 = 22, spoolUpTau = 1.9, spoolDownTau = 1.2,
		startTime = 10, reverseFraction = 0.4,
		fuelFlowIdle = 0.08, fuelFlowMax = 0.7,
	}
end

local config = {
	id = "skylark90",
	displayName = "Skylark 90",
	class = "Regional twinjet",
	description = "Small regional jet airliner. Light, quick and forgiving: the easiest jet airliner in the fleet.",
	unlocked = true,
	seats = 96,
	difficulty = 2,
	minRunwayM = 1600,
	soundProfile = "turbofan",

	mass = 38000, -- kg, including initial fuel
	inertia = { roll = 7.0e5, pitch = 1.7e6, yaw = 2.3e6 },
	fuel = { capacity = 13000, initial = 4500 },

	speeds = {
		rotate = 130, v2 = 140, approach = 132, vref = 126, cruise = 240, vmo = 320,
		flapLimits = { 999, 230, 215, 195, 165 }, gearLimit = 250,
	},

	aero = {
		wingSpan = 28.7,
		wingArea = 88,
		meanChord = 3.5,
		panels = Kit.panels(
			{ area = 88, x = 6.4, y = -0.76, z = 0.46, dihedralDeg = 5, aspect = 9.4, oswald = 0.8, clAlpha = 5.15, cl0 = 0.25, incidenceDeg = 2.0, stallDeg = 14.5, stallWidthDeg = 4, cd0 = 0.0085, cm0 = -0.05, chord = 3.5 },
			{ area = 22, pos = { 0, 0.76, 13.95 }, aspect = 5.0, clAlpha = 4.49, incidenceDeg = -3.0, chord = 2.1, downwash = 0.6 },
			{ area = 15.2, pos = { 0, 4.0, 13.4 }, aspect = 1.9, clAlpha = 3.0, chord = 3.36 }
		),
		bodyDrag = { x = 57, y = 53, z = 0.96 },
		bodyDragPos = { 0, 0, -0.85 },
		gearDragArea = 2.4,
		extraDamping = { roll = 200, pitch = 900, yaw = 1100 },
		elevator = { maxDeflection = rad(25), clPerRad = 1.7 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.33 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.4 },
		trim = { maxDeflection = rad(13) },
		flaps = {
			labels = { "UP", "1", "2", "3", "FULL" },
			deflectionDeg = { 0, 7, 10, 20, 37 },
			dCl = { 0, 0.22, 0.40, 0.58, 0.75 },
			dCd = { 0, 0.004, 0.012, 0.025, 0.045 },
			dStallDeg = { 0, 0.5, 0.5, 0, 0 },
			dCm = { 0, -0.02, -0.035, -0.05, -0.07 },
			travelTime = 2.3,
		},
		speedbrake = { dCl = -0.30, dCd = 0.035 },
		groundEffect = true,
	},

	engines = {
		engine("LeftEngine", -4.83),
		engine("RightEngine", 4.83),
	},

	gear = {
		retractTime = 6,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -1.18, -10.5 }, { nose = true, strut = 1.72, wheel = 0.46, travel = 0.4, damping = 0.65, steerDeg = 65, wheels = 2, wheelSpacing = 0.46, staticCompression = 0.33 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -3.19, -1.34, 0.76 }, { strut = 1.6, wheel = 0.5, travel = 0.42, damping = 0.65, wheels = 2, wheelSpacing = 0.76, retractAxis = "z", retractDeg = 88, staticCompression = 0.36 }),
			Kit.gear("RightMainGear", "RightMainGear", { 3.19, -1.34, 0.76 }, { strut = 1.6, wheel = 0.5, travel = 0.42, damping = 0.65, wheels = 2, wheelSpacing = 0.76, retractAxis = "z", retractDeg = -88, staticCompression = 0.36 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 9, 36, { 0, -1.26, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 3800, 8, 30, { 0, -1.0, -10 }),
		AftFuselage = Kit.comp("Fuselage", 3100, 7, 28, { 0, -0.5, 11 }),
		LeftWing = Kit.comp("Fuselage", 2800, 6, 22, { -8.4, -0.5, 1.7 }),
		RightWing = Kit.comp("Fuselage", 2800, 6, 22, { 8.4, -0.5, 1.7 }),
		LeftEngine = Kit.comp("LeftWing", 1500, 4, 16, { -4.83, -1.93, -2.5 }),
		RightEngine = Kit.comp("RightWing", 1500, 4, 16, { 4.83, -1.93, -2.5 }),
		HorizontalStab = Kit.comp("AftFuselage", 450, 5, 18, { 0, 0.76, 13.95 }),
		VerticalStab = Kit.comp("AftFuselage", 380, 5, 18, { 0, 4.0, 13.4 }),
		NoseGear = Kit.comp("ForwardFuselage", 280, 6, 18, { 0, -2.9, -10.5 }, { gear = true }),
		LeftMainGear = Kit.comp("LeftWing", 880, 6, 20, { -3.19, -3.2, 0.76 }, { gear = true }),
		RightMainGear = Kit.comp("RightWing", 880, 6, 20, { 3.19, -3.2, 0.76 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 3.3, sinkFail = 4.8, sinkDetach = 6.5, sideSpeedFail = 9 },
	gLimit = 3.8,

	hullPoints = {
		{ 0, -1.6, -13.4, "ForwardFuselage" }, { 0, -1.6, -6.7, "ForwardFuselage" }, { 0, -1.6, 0, "Fuselage" },
		{ 0, -1.6, 6.7, "AftFuselage" }, { 0, -0.84, 14.3, "AftFuselage" },
		{ -13.9, 0.34, 5.9, "LeftWing" }, { 13.9, 0.34, 5.9, "RightWing" },
		{ -4.83, -2.77, -2.5, "LeftEngine" }, { 4.83, -2.77, -2.5, "RightEngine" },
	},

	cameras = {
		cockpit = { -0.46, 0.71, -12.85 },
		chaseDistance = 52,
		chaseHeight = 10,
	},

	geometry = {
		fuselage = {
			radius = 1.66,
			noseZ = -14.8, cabinStartZ = -11.25, forwardSplitZ = -5.0, aftSplitZ = 6.3,
			cabinEndZ = 7.56, tailEndZ = 17.0, tailUpsweep = 1.13,
			doors = { -10.2, 6.6 },
		},
		wing = {
			rootLE = { 1.6, -0.88, -3.02 }, rootChord = 5.2, tipChord = 1.35, span = 12.75,
			sweepDeg = 25, dihedralDeg = 5, rootThickness = 0.63, tipThickness = 0.18,
			segments = 4, aileronStart = 0.68, flapEnd = 0.6, controlChord = 0.26,
			wingletHeight = 1.6,
		},
		engine = { length = 3.6, radius = 0.85, kind = "turbofan" },
		hstab = {
			rootLE = { 0.76, 0.76, 12.1 }, rootChord = 3.0, tipChord = 1.1, span = 5.0,
			sweepDeg = 32, dihedralDeg = 6, thickness = 0.3, controlChord = 0.32,
		},
		vstab = {
			rootLE = { 0, 1.6, 10.6 }, rootChord = 4.9, tipChord = 1.7, height = 5.4,
			sweepDeg = 38, thickness = 0.34, controlChord = 0.32,
		},
		seat = { -0.46, -0.13, -12.6 },
		livery = {
			body = { 248, 248, 250 },
			belly = { 210, 214, 220 },
			stripe = { 120, 60, 170 },
			accent = { 90, 200, 120 },
			tail = { 120, 60, 170 },
			wing = { 205, 208, 214 },
			engine = { 232, 233, 237 },
			airline = "SKYLARK",
		},
	},
}

return config
