--!strict
-- Redline: original, unbranded unlimited-class air racer, the fastest propeller plane in
-- the game: a huge radial-style piston engine with a big four-blade propeller, short
-- clipped wings, a tiny bubble canopy far back, a small fin and retractable gear. Very
-- fast and twitchy; keep it straight on the takeoff roll and land it with power.
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

local config = {
	id = "redline",
	displayName = "Redline",
	class = "Unlimited air racer",
	description = "The fastest propeller plane in the game: a racing engine with stubby wings that reaches about 450 kt. Fast, loud and twitchy.",
	unlocked = true,
	seats = 1,
	difficulty = 3,
	minRunwayM = 1000,
	handling = "light",
	soundProfile = "prop",
	assist = { easyBankDeg = 60, easyPitchUpDeg = 25, easyPitchDownDeg = -20, easyPitchRateDeg = 12 },

	mass = 3800,
	inertia = { roll = 3500, pitch = 9000, yaw = 11000 },
	fuel = { capacity = 500, initial = 350 },

	speeds = {
		rotate = 100, v2 = 112, approach = 118, vref = 110, cruise = 300, vmo = 480,
		flapLimits = { 999, 180, 150 }, gearLimit = 180,
	},

	aero = {
		wingSpan = 8.6,
		wingArea = 17,
		meanChord = 2.0,
		panels = Kit.panels(
			{ area = 17, x = 2.1, y = -0.4, z = 0.1, dihedralDeg = 5, aspect = 4.4, clAlpha = 4.6, cl0 = 0.12, incidenceDeg = 1.0, stallDeg = 16, cd0 = 0.009, cm0 = 0, chord = 2.0 },
			{ area = 3.8, pos = { 0, 0.2, 5.4 }, clAlpha = 3.6, incidenceDeg = -1.0, chord = 1.0 },
			{ area = 2.4, pos = { 0, 1.0, 5.2 }, aspect = 1.4, clAlpha = 2.6, chord = 1.3 }
		),
		bodyDrag = { x = 7, y = 9, z = 0.16 },
		bodyDragPos = { 0, 0, -0.3 },
		gearDragArea = 0.25,
		extraDamping = { roll = 3, pitch = 5, yaw = 6 },
		elevator = { maxDeflection = rad(28), clPerRad = 2.4 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.25 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.6 },
		trim = { maxDeflection = rad(10) },
		flaps = {
			labels = { "UP", "TAKEOFF", "LAND" },
			deflectionDeg = { 0, 15, 40 },
			dCl = { 0, 0.3, 0.6 },
			dCd = { 0, 0.012, 0.04 },
			dStallDeg = { 0, -1, -1.5 },
			dCm = { 0, -0.01, -0.02 },
			travelTime = 1.5,
		},
		speedbrake = { dCl = 0, dCd = 0.02 },
		groundEffect = true,
	},

	engines = {
		{
			name = "Engine", component = "Engine",
			pos = { 0, 0.0, -3.7 }, axis = { 0, 0, -1 },
			maxThrust = 25500, idleN1 = 25, spoolUpTau = 0.7, spoolDownTau = 0.5,
			startTime = 4, reverseFraction = 0, lapseSpeed = 420,
			fuelFlowIdle = 0.01, fuelFlowMax = 0.12,
		},
	},

	gear = {
		retractTime = 3,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -0.7, -2.4 }, { nose = true, strut = 0.75, wheel = 0.22, travel = 0.26, steerDeg = 30, leg = 0.07 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -1.5, -0.6, 0.45 }, { strut = 0.75, wheel = 0.3, travel = 0.2, leg = 0.09 }),
			Kit.gear("RightMainGear", "RightMainGear", { 1.5, -0.6, 0.45 }, { strut = 0.75, wheel = 0.3, travel = 0.2, leg = 0.09 }),
		},
		friction = { rolling = 0.025, brake = 0.5, lateral = 0.8 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 8, 32, { 0, -0.3, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 300, 7, 27, { 0, -0.2, -1.8 }),
		AftFuselage = Kit.comp("Fuselage", 200, 6, 25, { 0, -0.1, 3.6 }),
		LeftWing = Kit.comp("Fuselage", 260, 6, 21, { -2.4, -0.4, 0.3 }),
		RightWing = Kit.comp("Fuselage", 260, 6, 21, { 2.4, -0.4, 0.3 }),
		Engine = Kit.comp("ForwardFuselage", 1100, 5, 18, { 0, 0, -2.8 }),
		VerticalStab = Kit.comp("AftFuselage", 25, 5, 17, { 0, 1.0, 5.2 }),
		HorizontalStab = Kit.comp("AftFuselage", 30, 5, 17, { 0, 0.2, 5.4 }),
		NoseGear = Kit.comp("ForwardFuselage", 25, 6, 17, { 0, -1.3, -2.4 }, { gear = true }),
		LeftMainGear = Kit.comp("LeftWing", 40, 6, 19, { -1.5, -1.3, 0.45 }, { gear = true }),
		RightMainGear = Kit.comp("RightWing", 40, 6, 19, { 1.5, -1.3, 0.45 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 3.3, sinkFail = 4.8, sinkDetach = 6.5, sideSpeedFail = 7 },
	gLimit = 7,

	hullPoints = {
		{ 0, -0.65, -2.0, "ForwardFuselage" }, { 0, -0.65, 0, "Fuselage" }, { 0, -0.45, 3.4, "AftFuselage" },
		{ 0, -0.1, 6.0, "AftFuselage" },
		{ -4.3, -0.1, 0.5, "LeftWing" }, { 4.3, -0.1, 0.5, "RightWing" },
		{ 0, -0.5, -3.3, "Engine" },
	},

	cameras = {
		cockpit = { 0, 0.66, 1.4 },
		chaseDistance = 15,
		chaseHeight = 3,
	},

	geometry = {
		fuselage = {
			radius = 0.66, halfWidth = 0.6,
			noseZ = -3.6, cabinStartZ = -1.0, forwardSplitZ = -0.4, aftSplitZ = 2.2,
			cabinEndZ = 2.6, tailEndZ = 6.2, tailUpsweep = 0.3, noseDrop = 0.0, tailTipFraction = 0.25,
			windowRows = {}, doors = {}, windscreen = false, apu = false, bellyFairing = false,
			canopy = { z0 = 0.6, z1 = 2.3, y = 0.5, halfWidth = 0.36, height = 0.38, frames = { 0.05 }, frameColor = { 20, 20, 24 } },
		},
		wing = {
			mount = "low",
			rootLE = { 0.6, -0.4, -0.8 }, rootChord = 2.5, tipChord = 1.3, span = 3.7,
			sweepDeg = 5, dihedralDeg = 5, rootThickness = 0.26, tipThickness = 0.12,
			aileronStart = 0.55, flapEnd = 0.5, controlChord = 0.24, spoilers = false,
			wingletHeight = 0,
		},
		engine = { kind = "piston", spinnerRadius = 0.32, spinnerLength = 0.6, propRadius = 1.6, blades = 4, spinnerColor = { 250, 250, 250 }, exhaustZ = 1.4, bladeChord = 0.22 },
		hstab = {
			rootLE = { 0.2, 0.2, 4.9 }, rootChord = 1.3, tipChord = 0.8, span = 1.8,
			sweepDeg = 8, dihedralDeg = 0, thickness = 0.1, controlChord = 0.42,
		},
		vstab = {
			rootLE = { 0, 0.5, 4.4 }, rootChord = 1.7, tipChord = 0.8, height = 1.3,
			sweepDeg = 30, thickness = 0.12, controlChord = 0.42,
		},
		cockpit = { style = "canopy", panel = "gauges", screens = 6, halfWidth = 0.36, panelDistance = 0.7 },
		seat = { 0, -0.09, 1.5 },
		livery = {
			body = { 40, 40, 44 },
			belly = { 40, 40, 44 },
			stripe = { 230, 30, 30 },
			accent = { 230, 30, 30 },
			tail = { 230, 30, 30 },
			hstab = { 40, 40, 44 },
			wing = { 40, 40, 44 },
			wingStripe = { 230, 30, 30 },
			engine = { 230, 30, 30 },
			code = "RACE 7",
		},
	},
}

return config
