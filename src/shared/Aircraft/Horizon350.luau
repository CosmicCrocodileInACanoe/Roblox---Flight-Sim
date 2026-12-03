--!strict
-- Horizon 350: original, unbranded long-haul wide-body twinjet. Two of the largest
-- turbofans in the game under a long, slender wing, six-wheel main bogies and a single
-- deck with twin aisles. Sits between the Meridian 200 and the four-engine jumbos: heavy
-- and stable, but only two engines, so an engine failure needs a firm boot of rudder.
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
		pos = { x, -2.9, -6.2 }, axis = { 0, 0, -1 },
		maxThrust = 335000, idleN1 = 21, spoolUpTau = 2.9, spoolDownTau = 1.9,
		startTime = 14, reverseFraction = 0.4,
		fuelFlowIdle = 0.3, fuelFlowMax = 2.9,
	}
end

local config = {
	id = "horizon350",
	displayName = "Horizon 350",
	class = "Wide-body twinjet",
	description = "Long-haul wide-body with two giant engines and six-wheel bogies. Heavy and steady; lose an engine and you'll need plenty of rudder.",
	unlocked = true,
	seats = 350,
	difficulty = 3,
	minRunwayM = 2400,
	soundProfile = "heavy",

	mass = 210000, -- kg, a light game weight including initial fuel
	inertia = { roll = 1.9e7, pitch = 4.6e7, yaw = 6.3e7 },
	fuel = { capacity = 140000, initial = 35000 },

	speeds = {
		rotate = 150, v2 = 160, approach = 148, vref = 142, cruise = 290, vmo = 350,
		flapLimits = { 999, 250, 230, 200, 180 }, gearLimit = 270,
	},

	aero = {
		wingSpan = 64.8,
		wingArea = 430,
		meanChord = 7.0,
		panels = Kit.panels(
			{ area = 430, x = 14.6, y = -0.6, z = 0.8, dihedralDeg = 6, aspect = 9.8, oswald = 0.82, clAlpha = 5.1, cl0 = 0.23, incidenceDeg = 2.0, stallDeg = 14, stallWidthDeg = 4, cd0 = 0.008, cm0 = -0.05, chord = 7.0 },
			{ area = 110, pos = { 0, 1.4, 29.0 }, aspect = 4.0, clAlpha = 4.0, incidenceDeg = -3.0, chord = 5.6, downwash = 0.6 },
			{ area = 62, pos = { 0, 7.5, 27.0 }, aspect = 1.6, clAlpha = 2.8, chord = 7.5 }
		),
		bodyDrag = { x = 210, y = 195, z = 3.0 },
		bodyDragPos = { 0, 0, -2.0 },
		gearDragArea = 10,
		extraDamping = { roll = 5000, pitch = 25000, yaw = 32000 },
		elevator = { maxDeflection = rad(25), clPerRad = 1.7 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.33 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.4 },
		trim = { maxDeflection = rad(13) },
		flaps = {
			labels = { "UP", "5", "15", "20", "30" },
			deflectionDeg = { 0, 5, 15, 20, 30 },
			dCl = { 0, 0.30, 0.55, 0.82, 1.05 },
			dCd = { 0, 0.004, 0.012, 0.026, 0.048 },
			dStallDeg = { 0, 0.5, 0.5, 0, -0.5 },
			dCm = { 0, -0.02, -0.035, -0.05, -0.07 },
			travelTime = 3.2,
		},
		speedbrake = { dCl = -0.30, dCd = 0.035 },
		groundEffect = true,
	},

	engines = {
		engine("LeftEngine", -9.8),
		engine("RightEngine", 9.8),
	},

	gear = {
		retractTime = 9,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -2.4, -26.5 }, { nose = true, strut = 2.6, wheel = 0.58, travel = 0.45, damping = 0.65, steerDeg = 65, wheels = 2, wheelSpacing = 0.8, staticCompression = 0.33 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -5.6, -2.4, 2.2 }, { strut = 2.85, wheel = 0.62, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.2, rows = 3, rowSpacing = 1.45, retractAxis = "z", retractDeg = 88, staticCompression = 0.36 }),
			Kit.gear("RightMainGear", "RightMainGear", { 5.6, -2.4, 2.2 }, { strut = 2.85, wheel = 0.62, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.2, rows = 3, rowSpacing = 1.45, retractAxis = "z", retractDeg = -88, staticCompression = 0.36 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 9, 36, { 0, -2.5, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 20000, 8, 30, { 0, -1.5, -20 }),
		AftFuselage = Kit.comp("Fuselage", 16000, 7, 28, { 0, -1.0, 21 }),
		LeftWing = Kit.comp("Fuselage", 18000, 6, 22, { -16, -0.6, 3 }),
		RightWing = Kit.comp("Fuselage", 18000, 6, 22, { 16, -0.6, 3 }),
		LeftEngine = Kit.comp("LeftWing", 7500, 4, 16, { -9.8, -2.9, -6.2 }),
		RightEngine = Kit.comp("RightWing", 7500, 4, 16, { 9.8, -2.9, -6.2 }),
		HorizontalStab = Kit.comp("AftFuselage", 3000, 5, 18, { 0, 1.4, 29 }),
		VerticalStab = Kit.comp("AftFuselage", 2600, 5, 18, { 0, 7.5, 27 }),
		NoseGear = Kit.comp("ForwardFuselage", 1300, 6, 18, { 0, -5.0, -26.5 }, { gear = true }),
		LeftMainGear = Kit.comp("LeftWing", 4200, 6, 20, { -5.6, -5.0, 2.2 }, { gear = true }),
		RightMainGear = Kit.comp("RightWing", 4200, 6, 20, { 5.6, -5.0, 2.2 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 3.3, sinkFail = 4.8, sinkDetach = 6.5, sideSpeedFail = 9 },
	gLimit = 3.0,

	hullPoints = {
		{ 0, -3.1, -30, "ForwardFuselage" }, { 0, -3.1, -16, "ForwardFuselage" }, { 0, -3.1, 0, "Fuselage" },
		{ 0, -3.1, 13, "AftFuselage" }, { 0, -1.3, 28, "AftFuselage" },
		{ -32.0, 1.3, 15, "LeftWing" }, { 32.0, 1.3, 15, "RightWing" },
		{ -9.8, -4.65, -6.2, "LeftEngine" }, { 9.8, -4.65, -6.2, "RightEngine" },
	},

	cameras = {
		cockpit = { -0.6, 0.95, -29.4 },
		chaseDistance = 110,
		chaseHeight = 22,
	},

	geometry = {
		fuselage = {
			radius = 3.1,
			noseZ = -33.0, cabinStartZ = -27.0, forwardSplitZ = -11.0, aftSplitZ = 11.0,
			cabinEndZ = 16.0, tailEndZ = 32.0, tailUpsweep = 2.3, noseDrop = 0.6,
			windowRows = { 0.9 }, windowPitch = 0.55,
			doors = { -25.0, -12.0, 4.0, 14.5 },
			windscreen = { at = 0.55 },
		},
		wing = {
			rootLE = { 3.0, -1.8, -9.0 }, rootChord = 13.0, tipChord = 3.2, span = 29.4,
			sweepDeg = 31.6, dihedralDeg = 6, rootThickness = 1.5, tipThickness = 0.35,
			aileronStart = 0.72, flapEnd = 0.6, controlChord = 0.22,
			-- long raked tips instead of winglets
			wingletHeight = 0,
		},
		engine = { length = 7.4, radius = 1.75, kind = "turbofan", fanBlades = 22 },
		hstab = {
			rootLE = { 1.5, 1.3, 25.0 }, rootChord = 8.0, tipChord = 2.8, span = 9.0,
			sweepDeg = 35, dihedralDeg = 7, thickness = 0.55, controlChord = 0.3,
		},
		vstab = {
			rootLE = { 0, 3.0, 21.0 }, rootChord = 11.0, tipChord = 3.6, height = 9.2,
			sweepDeg = 42, thickness = 0.6, controlChord = 0.3,
		},
		seat = { -0.6, 0.2, -29.2 },
		livery = {
			body = { 246, 247, 249 },
			belly = { 60, 70, 90 },
			stripe = { 0, 120, 130 },
			accent = { 255, 120, 70 },
			tail = { 0, 110, 120 },
			wing = { 204, 208, 214 },
			engine = { 236, 238, 242 },
			airline = "HORIZON",
		},
	},
}

return config
