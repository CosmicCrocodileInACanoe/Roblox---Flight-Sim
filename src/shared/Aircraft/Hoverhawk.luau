--!strict
-- Hoverhawk V1: original, unbranded single-seat jump jet (VTOL). One big turbofan in the
-- middle of the body blows through four swivelling nozzles, two each side: pointed back
-- it flies like any jet; swung down it hovers, takes off and lands straight up and down.
-- Small puffer jets in the nose, tail and wingtips steer it in the hover (cfg.vtol).
-- Shoulder wing with a little droop, bicycle gear (nose and main legs on the centreline)
-- with outrigger wheels near the wingtips.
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
	id = "hoverhawk",
	displayName = "Hoverhawk V1",
	class = "VTOL jump jet",
	description = "Takes off and lands straight up and down. Press 4 to swing the nozzles down and hover, 5 to swing them back and fly. In the hover the throttle's middle holds your height.",
	unlocked = true,
	seats = 1,
	difficulty = 3,
	minRunwayM = 900,
	handling = "fighter",
	soundProfile = "jet",
	assist = { easyBankDeg = 60, easyPitchUpDeg = 30, easyPitchDownDeg = -20, easyPitchRateDeg = 12, easyRollLead = 0.5, aerobatic = true },

	mass = 7500,
	inertia = { roll = 15000, pitch = 60000, yaw = 70000 },
	fuel = { capacity = 3400, initial = 2200 },

	-- Vectored thrust: nozzles swing 90 deg in 2.5 s; puffer jets give pitch, roll and
	-- yaw in the hover (N m at full stick) and damp the rotation (N m per rad/s).
	vtol = {
		maxDeg = 90, travelTime = 2.5, hoverClimb = 5, hoverPitchDeg = 0,
		rcs = { pitch = 70000, roll = 30000, yaw = 35000 },
		rcsDamp = { pitch = 90000, roll = 32000, yaw = 70000 },
	},

	speeds = {
		rotate = 128, v2 = 140, approach = 140, vref = 130, cruise = 250, vmo = 560,
		flapLimits = { 999, 250, 200 }, gearLimit = 250,
	},

	aero = {
		wingSpan = 9.3,
		wingArea = 27,
		meanChord = 2.6,
		panels = Kit.panels(
			{ area = 27, x = 2.2, y = 0.55, z = 0.3, dihedralDeg = -1, aspect = 3.9, oswald = 0.75, clAlpha = 3.9, cl0 = 0.15, incidenceDeg = 2.0, stallDeg = 20, stallWidthDeg = 6, cd0 = 0.02, cm0 = 0, chord = 2.6 },
			{ area = 5.5, pos = { 0, 0.3, 5.6 }, aspect = 3.0, clAlpha = 3.4, incidenceDeg = -1.0, chord = 1.2, downwash = 0.65 },
			{ area = 4.0, pos = { 0, 1.6, 4.9 }, aspect = 1.4, clAlpha = 2.6, chord = 1.6 }
		),
		bodyDrag = { x = 14, y = 22, z = 2.4 },
		bodyDragPos = { 0, 0, -0.5 },
		gearDragArea = 0.5,
		extraDamping = { roll = 1, pitch = 4, yaw = 4 },
		elevator = { maxDeflection = rad(25), clPerRad = 2.2 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.5 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.3 },
		trim = { maxDeflection = rad(10) },
		flaps = {
			labels = { "UP", "HALF", "FULL" },
			deflectionDeg = { 0, 15, 30 },
			dCl = { 0, 0.2, 0.4 },
			dCd = { 0, 0.012, 0.035 },
			dStallDeg = { 0, -1, -2 },
			dCm = { 0, -0.01, -0.02 },
			travelTime = 2.0,
		},
		speedbrake = { dCl = 0, dCd = 0.06 },
		groundEffect = true,
	},

	engines = {
		{
			name = "Engine", component = "Engine",
			-- thrust acts through the CoM, so swinging the nozzles doesn't pitch the jet
			pos = { 0, -0.2, 0 }, axis = { 0, 0, -1 }, vectored = true,
			maxThrust = 96000, idleN1 = 26, spoolUpTau = 0.6, spoolDownTau = 0.6,
			startTime = 6, reverseFraction = 0,
			fuelFlowIdle = 0.1, fuelFlowMax = 1.6,
		},
	},

	gear = {
		retractTime = 3,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -0.75, -2.9 }, { nose = true, strut = 0.95, wheel = 0.3, travel = 0.25, steerDeg = 45, leg = 0.12 }),
			Kit.gear("MainGear", "MainGear", { 0, -0.75, 1.3 }, { strut = 0.95, wheel = 0.36, travel = 0.25, leg = 0.14, wheels = 2, wheelSpacing = 0.42 }),
			Kit.gear("LeftOutrigger", "LeftOutrigger", { -3.4, 0.05, 1.3 }, { strut = 1.75, wheel = 0.22, travel = 0.25, leg = 0.08 }),
			Kit.gear("RightOutrigger", "RightOutrigger", { 3.4, 0.05, 1.3 }, { strut = 1.75, wheel = 0.22, travel = 0.25, leg = 0.08 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = {
		Fuselage = Kit.comp(nil, 0, 9, 34, { 0, -0.1, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", 600, 8, 28, { 0, -0.1, -4.2 }),
		AftFuselage = Kit.comp("Fuselage", 500, 7, 26, { 0, 0, 4.2 }),
		LeftWing = Kit.comp("Fuselage", 420, 7, 24, { -2.4, 0.55, 0.6 }),
		RightWing = Kit.comp("Fuselage", 420, 7, 24, { 2.4, 0.55, 0.6 }),
		Engine = Kit.comp("Fuselage", 1600, 7, 24, { 0, -0.2, 0.2 }),
		VerticalStab = Kit.comp("AftFuselage", 80, 6, 20, { 0, 1.6, 4.9 }),
		HorizontalStab = Kit.comp("AftFuselage", 100, 6, 20, { 0, 0.3, 5.6 }),
		NoseGear = Kit.comp("ForwardFuselage", 60, 6, 17, { 0, -1.3, -2.9 }, { gear = true }),
		MainGear = Kit.comp("Fuselage", 150, 6, 19, { 0, -1.3, 1.3 }, { gear = true }),
		LeftOutrigger = Kit.comp("LeftWing", 40, 6, 17, { -3.4, -0.8, 1.3 }, { gear = true }),
		RightOutrigger = Kit.comp("RightWing", 40, 6, 17, { 3.4, -0.8, 1.3 }, { gear = true }),
	},
	gearLimits = { sinkDegrade = 4.0, sinkFail = 5.6, sinkDetach = 7.2, sideSpeedFail = 7 },
	gLimit = 8,

	hullPoints = {
		{ 0, -0.85, -4.6, "ForwardFuselage" }, { 0, -0.95, 0, "Fuselage" }, { 0, -0.6, 3.8, "AftFuselage" },
		{ 0, -0.3, 6.6, "AftFuselage" },
		{ -4.5, 0.1, 2.2, "LeftWing" }, { 4.5, 0.1, 2.2, "RightWing" },
		{ 0, -0.55, -6.8, "ForwardFuselage" },
	},

	cameras = {
		cockpit = { 0, 0.95, -3.6 },
		chaseDistance = 18,
		chaseHeight = 4,
	},

	geometry = {
		fuselage = {
			radius = 0.8, halfWidth = 0.9,
			noseZ = -7.0, cabinStartZ = -4.9, forwardSplitZ = -2.4, aftSplitZ = 2.6,
			cabinEndZ = 3.2, tailEndZ = 7.0, tailUpsweep = 0.15, noseDrop = 0.2, tailTipFraction = 0.5,
			windowRows = {}, doors = {}, windscreen = false, apu = false, bellyFairing = false, stripe = false,
			noseColor = { 60, 66, 60 }, pitot = 0.8,
			canopy = { z0 = -4.7, z1 = -2.2, y = 0.66, halfWidth = 0.46, height = 0.6, frames = { 0.25 }, frameColor = { 40, 44, 40 }, pilots = { { 0, 0.95, -3.6 } } },
			-- big round side intakes either side of the cockpit
			intakes = { { x = 0.95, y = 0.05, z0 = -2.6, z1 = 0.4, w = 0.7, h = 1.0 } },
			spine = { z0 = -2.2, z1 = 4.8, y = 0.62, halfWidth = 0.42, height = 0.3 },
		},
		wing = {
			mount = "high",
			rootLE = { 0.6, 0.7, -1.3 }, rootChord = 3.7, tipChord = 1.2, span = 4.05,
			sweepDeg = 34, dihedralDeg = -6, rootThickness = 0.22, tipThickness = 0.08,
			aileronStart = 0.55, flapEnd = 0.5, controlChord = 0.24, spoilers = false,
			wingletHeight = 0,
		},
		engine = { kind = "jet", nozzleRadius = 0.3 },
		-- the four swivelling nozzles (body metres): front pair and rear pair
		vtolNozzles = {
			{ x = 0.98, y = -0.3, z = -0.8, r = 0.3, length = 0.75 },
			{ x = 0.95, y = -0.35, z = 1.0, r = 0.27, length = 0.7 },
		},
		hstab = {
			rootLE = { 0.25, 0.3, 4.9 }, rootChord = 1.7, tipChord = 0.6, span = 2.0,
			sweepDeg = 40, dihedralDeg = -10, thickness = 0.1, controlChord = 0.4,
		},
		vstab = {
			rootLE = { 0, 0.6, 3.9 }, rootChord = 2.2, tipChord = 0.9, height = 1.9,
			sweepDeg = 45, thickness = 0.12, controlChord = 0.3,
		},
		cockpit = { style = "canopy", panel = "screens", screens = 2, halfWidth = 0.45, panelDistance = 0.75, hud = true },
		seat = { 0, 0.2, -3.45 },
		livery = {
			body = { 92, 110, 84 },
			belly = { 168, 176, 170 },
			stripe = { 250, 250, 250 },
			accent = { 230, 60, 40 },
			tail = { 92, 110, 84 },
			hstab = { 92, 110, 84 },
			wing = { 92, 110, 84 },
			wingStripe = { 230, 60, 40 },
			engine = { 60, 64, 70 },
			code = "HV-01",
		},
	},
}

return config
