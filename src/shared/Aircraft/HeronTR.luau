--!strict
-- Heron TR: original, unbranded tiltrotor (VTOL). Two huge three-blade rotors on
-- nacelles at the wingtips swing from pointing up (it takes off, hovers and lands like a
-- helicopter) to pointing forward (it flies like a fast turboprop). A cross-shaft joins
-- the rotors, so one engine can turn both. Boxy body with sponsons, high straight wing,
-- twin fins on the ends of the tailplane (cfg.vtol).
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

-- thrust acts level with the CoM fore and aft, a little above it (the nacelles
-- themselves sit on the wingtips: geometry.engine.pivotY)
local function engine(name: string, x: number): any
	return {
		name = name, component = name,
		pos = { x, 0.5, 0 }, axis = { 0, 0, -1 }, vectored = true,
		maxThrust = 125000, idleN1 = 30, spoolUpTau = 0.6, spoolDownTau = 0.6,
		startTime = 10, reverseFraction = 0, lapseSpeed = 170,
		fuelFlowIdle = 0.08, fuelFlowMax = 0.5,
	}
end

local config = {
	id = "herontr",
	displayName = "Heron TR",
	class = "Tiltrotor (VTOL)",
	description = "Half helicopter, half plane. Press 4 to tilt the rotors up and hover, 5 to tilt them forward and fly. In the hover the throttle's middle holds your height.",
	unlocked = true,
	seats = 24,
	difficulty = 3,
	minRunwayM = 900,
	soundProfile = "prop",
	assist = { easyRollLead = 2.2 },

	mass = 20000,
	inertia = { roll = 480000, pitch = 230000, yaw = 560000 },
	fuel = { capacity = 6000, initial = 3500 },

	vtol = {
		maxDeg = 90, travelTime = 6, hoverClimb = 5, hoverPitchDeg = 0, crossShaft = true,
		rcs = { pitch = 240000, roll = 420000, yaw = 320000 },
		rcsDamp = { pitch = 340000, roll = 520000, yaw = 640000 },
	},

	speeds = {
		rotate = 115, v2 = 125, approach = 126, vref = 118, cruise = 230, vmo = 290,
		flapLimits = { 999, 200, 160 }, gearLimit = 200,
	},

	aero = {
		-- (the width with the rotors turning; the wing itself is 14 m)
		wingSpan = 23.0,
		-- a big lifting area for its size, so it also flies (and lands) like a plane
		wingArea = 66,
		meanChord = 2.5,
		panels = Kit.panels(
			{ area = 66, x = 3.6, y = 1.4, z = 0.25, dihedralDeg = 2, aspect = 5.0, oswald = 0.8, clAlpha = 4.6, cl0 = 0.28, incidenceDeg = 2.0, stallDeg = 15, stallWidthDeg = 4, cd0 = 0.012, cm0 = -0.04, chord = 2.5 },
			{ area = 13, pos = { 0, 0.9, 8.6 }, aspect = 4.0, clAlpha = 3.8, incidenceDeg = -2.0, chord = 1.7, downwash = 0.7 },
			{ area = 10, pos = { 0, 2.7, 8.8 }, aspect = 1.6, clAlpha = 2.8, chord = 2.0 }
		),
		bodyDrag = { x = 40, y = 45, z = 2.6 },
		bodyDragPos = { 0, 0, -0.5 },
		gearDragArea = 1.2,
		extraDamping = { roll = 300, pitch = 800, yaw = 900 },
		elevator = { maxDeflection = rad(25), clPerRad = 2.6 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.25 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.4 },
		trim = { maxDeflection = rad(13) },
		flaps = {
			labels = { "UP", "HALF", "FULL" },
			deflectionDeg = { 0, 20, 40 },
			dCl = { 0, 0.35, 0.7 },
			dCd = { 0, 0.015, 0.045 },
			dStallDeg = { 0, -1, -2 },
			dCm = { 0, -0.02, -0.04 },
			travelTime = 3.0,
		},
		speedbrake = { dCl = -0.15, dCd = 0.03 },
		groundEffect = true,
	},

	engines = {
		engine("LeftEngine", -7.0),
		engine("RightEngine", 7.0),
	},

	gear = {
		retractTime = 5,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -1.0, -6.4 }, { nose = true, strut = 0.95, wheel = 0.33, travel = 0.3, steerDeg = 60, wheels = 2, wheelSpacing = 0.4 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -1.9, -1.0, 0.9 }, { strut = 0.9, wheel = 0.42, travel = 0.32, wheels = 2, wheelSpacing = 0.5 }),
			Kit.gear("RightMainGear", "RightMainGear", { 1.9, -1.0, 0.9 }, { strut = 0.9, wheel = 0.42, travel = 0.32, wheels = 2, wheelSpacing = 0.5 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 8, 32, { 0, -0.6, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 1800, 7, 27, { 0, -0.5, -6.5 }),
		AftFuselage = Kit.comp("Fuselage", 1400, 6, 25, { 0, -0.2, 6.5 }),
		LeftWing = Kit.comp("Fuselage", 1300, 6, 21, { -3.6, 1.4, 0.4 }),
		RightWing = Kit.comp("Fuselage", 1300, 6, 21, { 3.6, 1.4, 0.4 }),
		LeftEngine = Kit.comp("LeftWing", 1500, 4, 15, { -7.0, 1.6, 0 }),
		RightEngine = Kit.comp("RightWing", 1500, 4, 15, { 7.0, 1.6, 0 }),
		VerticalStab = Kit.comp("HorizontalStab", 200, 5, 17, { 0, 2.4, 8.8 }),
		HorizontalStab = Kit.comp("AftFuselage", 300, 5, 17, { 0, 0.9, 8.6 }),
		NoseGear = Kit.comp("ForwardFuselage", 150, 6, 17, { 0, -1.9, -6.4 }, { gear = true }),
		LeftMainGear = Kit.comp("Fuselage", 350, 6, 19, { -1.9, -1.9, 0.9 }, { gear = true }),
		RightMainGear = Kit.comp("Fuselage", 350, 6, 19, { 1.9, -1.9, 0.9 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 4.0, sinkFail = 5.5, sinkDetach = 7, sideSpeedFail = 8 },
	gLimit = 3.5,

	hullPoints = {
		{ 0, -1.3, -7.5, "ForwardFuselage" }, { 0, -1.35, -3, "ForwardFuselage" }, { 0, -1.35, 1, "Fuselage" },
		{ 0, -1.25, 5, "AftFuselage" }, { 0, -0.2, 9.5, "AftFuselage" },
		{ -7.0, 0.9, 0, "LeftEngine" }, { 7.0, 0.9, 0, "RightEngine" },
	},

	cameras = {
		cockpit = { -0.42, 0.6, -7.6 },
		chaseDistance = 40,
		chaseHeight = 9,
	},

	geometry = {
		fuselage = {
			radius = 1.3, halfWidth = 1.25,
			noseZ = -9.6, cabinStartZ = -7.9, forwardSplitZ = -3.6, aftSplitZ = 3.8,
			cabinEndZ = 5.4, tailEndZ = 10.0, tailUpsweep = 0.9, noseDrop = 0.35,
			windowRows = { 0.25 }, windowPitch = 1.1, windowStartZ = -4.5, windowEndZ = 3.5,
			doors = { -6.6 },
			sponsons = { x = 1.45, y = -0.75, z0 = -1.0, z1 = 3.2, r = 0.6 },
			windscreen = { yLow = 0.2, yHigh = 0.75, panes = { 2, 24, 44 } },
			pitot = 0.8,
		},
		wing = {
			mount = "high",
			rootLE = { 1.1, 1.4, -0.9 }, rootChord = 2.6, tipChord = 2.4, span = 5.6,
			sweepDeg = -4, dihedralDeg = 2, rootThickness = 0.5, tipThickness = 0.4,
			aileronStart = 0.55, flapEnd = 0.5, controlChord = 0.28, spoilers = false,
			wingletHeight = 0,
		},
		engine = { kind = "tiltrotor", pivotY = 1.6, length = 4.4, radius = 0.62, propRadius = 5.5, blades = 3, bladeChord = 0.62, spinnerColor = { 70, 74, 80 } },
		hstab = {
			rootLE = { 0.3, 0.9, 7.9 }, rootChord = 1.9, tipChord = 1.6, span = 2.6,
			sweepDeg = 6, dihedralDeg = 0, thickness = 0.2, controlChord = 0.35,
		},
		vstab = {
			rootLE = { 0, 0.9, 7.9 }, rootChord = 2.2, tipChord = 1.5, height = 3.6,
			sweepDeg = 18, thickness = 0.2, controlChord = 0.32, count = 2, spacing = 5.8, cantDeg = 0,
		},
		seat = { -0.42, -0.2, -7.4 },
		livery = {
			body = { 120, 126, 112 },
			belly = { 92, 98, 88 },
			stripe = { 40, 44, 40 },
			accent = { 250, 200, 40 },
			tail = { 120, 126, 112 },
			wing = { 120, 126, 112 },
			engine = { 110, 116, 104 },
			code = "HT-22",
		},
	},
}

return config
