--!strict
-- Sunglider: original, unbranded solar-powered prototype: a huge, thin, straight wing
-- (wider than a jumbo jet's) covered in dark solar cells, four small electric motors with
-- propellers in pods under the wing, a tiny one-seat gondola and a tail on a long boom.
-- Weighs about as much as a car. It flies slower than a bicycle on a downhill, climbs
-- gently and needs a very soft hand: gusts throw it around.
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

-- electric motors: instant start, and the "fuel" is a battery the sun keeps topped up
local function engine(name: string, x: number): any
	return {
		name = name, component = name,
		pos = { x, -0.7, -1.4 }, axis = { 0, 0, -1 },
		maxThrust = 2900, idleN1 = 20, spoolUpTau = 0.5, spoolDownTau = 0.5,
		startTime = 1, reverseFraction = 0, lapseSpeed = 120,
		fuelFlowIdle = 0, fuelFlowMax = 0.0005,
	}
end

local config = {
	id = "sunglider",
	displayName = "Sunglider",
	class = "Solar-powered prototype",
	description = "A giant solar-powered wing with four little electric propellers. Very slow and very gentle, and it never runs out of fuel.",
	unlocked = true,
	seats = 1,
	difficulty = 2,
	minRunwayM = 400,
		soundProfile = "prop",
	assist = { easyBankDeg = 30, easyPitchUpDeg = 10, easyPitchDownDeg = -10, easyPitchRateDeg = 5 },

	mass = 3500,
	inertia = { roll = 8.0e4, pitch = 2.5e4, yaw = 1.2e5 },
	fuel = { capacity = 100, initial = 100 },

	speeds = {
		rotate = 33, v2 = 38, approach = 44, vref = 40, cruise = 62, vmo = 120,
		flapLimits = { 999, 60 }, gearLimit = 120,
	},

	aero = {
		wingSpan = 72.0,
		wingArea = 220,
		meanChord = 3.1,
		panels = Kit.panels(
			{ area = 220, x = 9.0, y = 0.0, z = 0.1, dihedralDeg = 3, aspect = 23, oswald = 0.9, clAlpha = 5.4, cl0 = 0.25, incidenceDeg = 1.0, stallDeg = 14, cd0 = 0.008, chord = 3.1 },
			{ area = 16, pos = { 0, 0.4, 11.0 }, clAlpha = 3.8, incidenceDeg = -2.0, chord = 1.6 },
			{ area = 8, pos = { 0, 1.6, 10.6 }, aspect = 1.5, clAlpha = 2.6, chord = 2.0 }
		),
		bodyDrag = { x = 12, y = 30, z = 0.5 },
		bodyDragPos = { 0, 0, -0.4 },
		gearDragArea = 0.1,
		extraDamping = { roll = 0, pitch = 300, yaw = 14000 },
		elevator = { maxDeflection = rad(25), clPerRad = 2.4 },
		aileron = { maxDeflection = rad(20), clPerRad = 1.2 },
		rudder = { maxDeflection = rad(28), clPerRad = 1.5 },
		trim = { maxDeflection = rad(12) },
		flaps = {
			labels = { "UP", "LAND" },
			deflectionDeg = { 0, 10 },
			dCl = { 0, 0.2 },
			dCd = { 0, 0.02 },
			dStallDeg = { 0, -1 },
			dCm = { 0, -0.02 },
			travelTime = 2.0,
		},
		speedbrake = { dCl = -0.2, dCd = 0.03 },
		groundEffect = true,
	},

	engines = {
		engine("LeftOuterEngine", -17.0),
		engine("LeftInnerEngine", -7.5),
		engine("RightInnerEngine", 7.5),
		engine("RightOuterEngine", 17.0),
	},

	gear = {
		retractTime = 3,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -1.0, -2.4 }, { nose = true, strut = 0.9, wheel = 0.25, travel = 0.2, steerDeg = 35, leg = 0.08 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -7.5, -1.1, 0.5 }, { strut = 0.75, wheel = 0.3, travel = 0.22, leg = 0.09 }),
			Kit.gear("RightMainGear", "RightMainGear", { 7.5, -1.1, 0.5 }, { strut = 0.75, wheel = 0.3, travel = 0.22, leg = 0.09 }),
		},
		friction = { rolling = 0.02, brake = 0.5, lateral = 0.8 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 8, 32, { 0, -0.2, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 150, 5, 20, { 0, -0.3, -2.0 }),
		AftFuselage = Kit.comp("Fuselage", 60, 4, 16, { 0, 0.2, 6.0 }),
		LeftWing = Kit.comp("Fuselage", 700, 4, 14, { -14.0, 0.0, 0.2 }),
		RightWing = Kit.comp("Fuselage", 700, 4, 14, { 14.0, 0.0, 0.2 }),
		LeftOuterEngine = Kit.comp("LeftWing", 120, 4, 14, { -17.0, -0.7, -0.8 }),
		LeftInnerEngine = Kit.comp("LeftWing", 120, 4, 14, { -7.5, -0.7, -0.8 }),
		RightInnerEngine = Kit.comp("RightWing", 120, 4, 14, { 7.5, -0.7, -0.8 }),
		RightOuterEngine = Kit.comp("RightWing", 120, 4, 14, { 17.0, -0.7, -0.8 }),
		VerticalStab = Kit.comp("AftFuselage", 25, 4, 14, { 0, 1.6, 10.6 }),
		HorizontalStab = Kit.comp("AftFuselage", 30, 4, 14, { 0, 0.4, 11.0 }),
		NoseGear = Kit.comp("ForwardFuselage", 15, 5, 15, { 0, -1.7, -2.4 }, { gear = true }),
		LeftMainGear = Kit.comp("LeftWing", 20, 5, 15, { -7.5, -1.7, 0.5 }, { gear = true }),
		RightMainGear = Kit.comp("RightWing", 20, 5, 15, { 7.5, -1.7, 0.5 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 3.0, sinkFail = 4.5, sinkDetach = 6.0, sideSpeedFail = 6 },
	gLimit = 2.5,

	hullPoints = {
		{ 0, -0.9, -2.4, "ForwardFuselage" }, { 0, -0.9, 0, "Fuselage" }, { 0, -0.2, 6.0, "AftFuselage" },
		{ 0, 0.0, 11.5, "AftFuselage" },
		{ -35.5, 0.6, 0.6, "LeftWing" }, { 35.5, 0.6, 0.6, "RightWing" },
		{ -17.0, -1.1, -0.8, "LeftOuterEngine" }, { -7.5, -1.1, -0.8, "LeftInnerEngine" },
		{ 7.5, -1.1, -0.8, "RightInnerEngine" }, { 17.0, -1.1, -0.8, "RightOuterEngine" },
	},

	cameras = {
		cockpit = { 0, 0.15, -2.2 },
		chaseDistance = 70,
		chaseHeight = 14,
	},

	geometry = {
		fuselage = {
			radius = 0.62, deck = 0.3,
			noseZ = -3.6, cabinStartZ = -3.0, forwardSplitZ = -0.8, aftSplitZ = 1.8,
			cabinEndZ = 0.8, tailEndZ = 12.2, tailUpsweep = 0.4, noseDrop = 0.1, tailTipFraction = 0.25,
			windowRows = {}, doors = {}, apu = false, bellyFairing = false,
			windscreen = { yLow = 0.1, yHigh = 0.55, panes = { 2, 34, 64 } },
			cabin = {
				sideWindows = { { -2.6, -1.6, 0.0, 0.45 } },
			},
		},
		wing = {
			mount = "high",
			rootLE = { 0.5, 0.0, -1.5 }, rootChord = 3.6, tipChord = 2.6, span = 35.5,
			sweepDeg = 0, dihedralDeg = 3, rootThickness = 0.42, tipThickness = 0.2,
			aileronStart = 0.6, flapEnd = 0.35, controlChord = 0.2, spoilers = false,
			wingletHeight = 0,
		},
		engine = { kind = "turboprop", length = 2.0, radius = 0.26, propRadius = 1.6, blades = 2 },
		hstab = {
			rootLE = { 0.2, 0.4, 10.2 }, rootChord = 1.8, tipChord = 1.4, span = 4.6,
			sweepDeg = 0, dihedralDeg = 0, thickness = 0.12, controlChord = 0.35,
		},
		vstab = {
			rootLE = { 0, 0.4, 9.4 }, rootChord = 2.4, tipChord = 1.4, height = 2.6,
			sweepDeg = 20, thickness = 0.14, controlChord = 0.4,
		},
		cockpit = { style = "cabin", halfWidth = 0.5, seats = 1, panel = "gauges", screens = 6, panelDistance = 0.8 },
		seat = { 0, -0.6, -2.05 },
		livery = {
			body = { 250, 250, 250 },
			belly = { 250, 250, 250 },
			stripe = { 240, 160, 20 },
			accent = { 240, 160, 20 },
			tail = { 250, 250, 250 },
			hstab = { 40, 50, 80 },
			wing = { 30, 40, 70 },
			engine = { 250, 250, 250 },
			code = "SUN-1",
		},
	},
}

return config
