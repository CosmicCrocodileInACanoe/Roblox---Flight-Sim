--!strict
-- Zenith 990: original, unbranded giant long-haul twinjet. The biggest twin in the game:
-- a 73 m fuselage, a 72 m wing whose tips fold up on the ground (drawn as a hinge line
-- and a raked tip), and the two largest turbofans anywhere, each as wide as a
-- narrow-body's fuselage. Heavy, steady and slow to change its mind; lose an engine and
-- it needs a big boot of rudder.
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

local ENGINE_X, ENGINE_Y, ENGINE_Z = 10.8, -3.3, -7.0

local function engine(name: string, x: number): any
	return {
		name = name, component = name,
		pos = { x, ENGINE_Y, ENGINE_Z }, axis = { 0, 0, -1 },
		maxThrust = 420000, idleN1 = 21, spoolUpTau = 3.1, spoolDownTau = 2.0,
		startTime = 15, reverseFraction = 0.4,
		fuelFlowIdle = 0.34, fuelFlowMax = 3.3,
	}
end

local config = {
	id = "zenith990",
	displayName = "Zenith 990",
	class = "Giant long-haul twinjet",
	description = "The biggest twinjet: two enormous engines, a 72 m wing with folding tips and twelve-wheel main gear. Heavy and steady; an engine failure needs lots of rudder.",
	unlocked = true,
	seats = 420,
	difficulty = 3,
	minRunwayM = 2500,
	soundProfile = "heavy",

	mass = 260000, -- kg, a light game weight including initial fuel
	inertia = { roll = 2.9e7, pitch = 7.2e7, yaw = 9.8e7 },
	fuel = { capacity = 175000, initial = 42000 },

	speeds = {
		rotate = 152, v2 = 162, approach = 150, vref = 144, cruise = 295, vmo = 350,
		flapLimits = { 999, 250, 230, 200, 180 }, gearLimit = 270,
	},

	aero = {
		wingSpan = 71.8,
		wingArea = 517,
		meanChord = 7.5,
		panels = Kit.panels(
			{ area = 517, x = 16.2, y = -0.7, z = 0.9, dihedralDeg = 6, aspect = 10.0, oswald = 0.83, clAlpha = 5.1, cl0 = 0.23, incidenceDeg = 2.0, stallDeg = 14, stallWidthDeg = 4, cd0 = 0.008, cm0 = -0.05, chord = 7.5 },
			{ area = 132, pos = { 0, 1.5, 32.4 }, aspect = 4.0, clAlpha = 4.0, incidenceDeg = -3.0, chord = 6.1, downwash = 0.6 },
			{ area = 74, pos = { 0, 8.3, 30.2 }, aspect = 1.6, clAlpha = 2.8, chord = 8.2 }
		),
		bodyDrag = { x = 250, y = 230, z = 3.5 },
		bodyDragPos = { 0, 0, -2.2 },
		gearDragArea = 12,
		extraDamping = { roll = 6500, pitch = 32000, yaw = 41000 },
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
			travelTime = 3.4,
		},
		speedbrake = { dCl = -0.30, dCd = 0.035 },
		groundEffect = true,
	},

	engines = {
		engine("LeftEngine", -ENGINE_X),
		engine("RightEngine", ENGINE_X),
	},

	gear = {
		retractTime = 9.5,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -2.5, -29.6 }, { nose = true, strut = 2.75, wheel = 0.6, travel = 0.45, damping = 0.65, steerDeg = 65, wheels = 2, wheelSpacing = 0.85, staticCompression = 0.33 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -6.0, -2.5, 2.4 }, { strut = 3.0, wheel = 0.66, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.25, rows = 3, rowSpacing = 1.5, retractAxis = "z", retractDeg = 88, staticCompression = 0.36 }),
			Kit.gear("RightMainGear", "RightMainGear", { 6.0, -2.5, 2.4 }, { strut = 3.0, wheel = 0.66, travel = 0.55, damping = 0.65, wheels = 2, wheelSpacing = 1.25, rows = 3, rowSpacing = 1.5, retractAxis = "z", retractDeg = -88, staticCompression = 0.36 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 9, 36, { 0, -2.6, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 25000, 8, 30, { 0, -1.6, -22 }),
		AftFuselage = Kit.comp("Fuselage", 20000, 7, 28, { 0, -1.0, 24 }),
		LeftWing = Kit.comp("Fuselage", 23000, 6, 22, { -18, -0.7, 3 }),
		RightWing = Kit.comp("Fuselage", 23000, 6, 22, { 18, -0.7, 3 }),
		LeftEngine = Kit.comp("LeftWing", 9500, 4, 16, { -ENGINE_X, ENGINE_Y, ENGINE_Z }),
		RightEngine = Kit.comp("RightWing", 9500, 4, 16, { ENGINE_X, ENGINE_Y, ENGINE_Z }),
		HorizontalStab = Kit.comp("AftFuselage", 3600, 5, 18, { 0, 1.5, 32.4 }),
		VerticalStab = Kit.comp("AftFuselage", 3100, 5, 18, { 0, 8.3, 30.2 }),
		NoseGear = Kit.comp("ForwardFuselage", 1500, 6, 18, { 0, -5.2, -29.6 }, { gear = true }),
		LeftMainGear = Kit.comp("LeftWing", 5200, 6, 20, { -6.0, -5.3, 2.4 }, { gear = true }),
		RightMainGear = Kit.comp("RightWing", 5200, 6, 20, { 6.0, -5.3, 2.4 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 3.3, sinkFail = 4.8, sinkDetach = 6.5, sideSpeedFail = 9 },
	gLimit = 3.0,

	hullPoints = {
		{ 0, -3.2, -34, "ForwardFuselage" }, { 0, -3.2, -18, "ForwardFuselage" }, { 0, -3.2, 0, "Fuselage" },
		{ 0, -3.2, 14, "AftFuselage" }, { 0, -1.3, 31, "AftFuselage" },
		{ -35.5, 1.6, 17, "LeftWing" }, { 35.5, 1.6, 17, "RightWing" },
		{ -ENGINE_X, ENGINE_Y - 1.95, ENGINE_Z, "LeftEngine" }, { ENGINE_X, ENGINE_Y - 1.95, ENGINE_Z, "RightEngine" },
	},

	cameras = {
		cockpit = { -0.6, 1.0, -33.0 },
		chaseDistance = 120,
		chaseHeight = 24,
	},

	geometry = {
		fuselage = {
			radius = 3.2,
			noseZ = -37.0, cabinStartZ = -30.5, forwardSplitZ = -12.5, aftSplitZ = 12.5,
			cabinEndZ = 18.0, tailEndZ = 36.0, tailUpsweep = 2.4, noseDrop = 0.65,
			windowRows = { 0.9 }, windowPitch = 0.55, windowHeight = 0.7,
			doors = { -28.5, -14.0, 1.0, 12.0, 16.5 },
			windscreen = { at = 0.55 },
		},
		wing = {
			rootLE = { 3.1, -1.9, -10.0 }, rootChord = 14.0, tipChord = 3.0, span = 32.8,
			sweepDeg = 31, dihedralDeg = 6, rootThickness = 1.6, tipThickness = 0.35,
			aileronStart = 0.72, flapEnd = 0.6, controlChord = 0.22,
			-- folding tips: no winglet, a hinge line at 93% span
			wingletHeight = 0, foldAt = 0.92,
		},
		engine = { length = 8.0, radius = 1.95, kind = "turbofan", fanBlades = 16 },
		hstab = {
			rootLE = { 1.6, 1.4, 28.0 }, rootChord = 8.6, tipChord = 3.0, span = 9.8,
			sweepDeg = 35, dihedralDeg = 7, thickness = 0.58, controlChord = 0.3,
		},
		vstab = {
			rootLE = { 0, 3.1, 23.6 }, rootChord = 12.0, tipChord = 3.8, height = 10.0,
			sweepDeg = 42, thickness = 0.62, controlChord = 0.3,
		},
		seat = { -0.6, 0.25, -32.8 },
		livery = {
			body = { 247, 247, 250 },
			belly = { 150, 156, 168 },
			stripe = { 196, 150, 60 },
			accent = { 230, 190, 90 },
			tail = { 44, 30, 88 },
			wing = { 204, 208, 214 },
			engine = { 236, 238, 242 },
			airline = "ZENITH",
		},
	},
}

return config
