--!strict
-- Leviathan 8: original, unbranded eight-engine giant flying boat (amphibian). A huge
-- boat hull with a planing step, a 97 m high wing carrying eight turboprops well clear
-- of the spray, wingtip floats, and wheels that fold into the hull so it can use runways
-- too. The widest wing in the game after the Twinspan; slow, gentle and enormous.
-- Body axes: x = right wing, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

local ENGINE_Y, ENGINE_Z = 7.0, -8.6
-- engine stations, innermost first
local STATIONS = { 9.0, 16.8, 24.6, 32.4 }

local function engine(name: string, x: number): any
	return {
		name = name, component = name,
		pos = { x, ENGINE_Y, ENGINE_Z }, axis = { 0, 0, -1 },
		maxThrust = 78000, idleN1 = 25, spoolUpTau = 1.6, spoolDownTau = 1.1,
		startTime = 9, reverseFraction = 0.35, lapseSpeed = 270,
		fuelFlowIdle = 0.06, fuelFlowMax = 0.5,
	}
end

local KEEL = -6.4 -- hull bottom (metres below the CoM)

local engines = {}
local engineComps = {}
for side, sx in { Left = -1, Right = 1 } do
	for i, x in STATIONS do
		local name = `{side}Engine{i}`
		table.insert(engines, engine(name, sx * x))
		engineComps[name] = Kit.comp(`{side}Wing`, 3000, 5, 17, { sx * x, ENGINE_Y, ENGINE_Z })
	end
end
-- (outermost first on the left, so engine 1 is the left outer one, like the jumbos)
table.sort(engines, function(a: any, b: any): boolean
	return a.pos[1] < b.pos[1]
end)

local components: { [string]: any } = {
	Fuselage = Kit.comp(nil, 0, 9, 34, { 0, -3.0, 0 }),
	ForwardFuselage = Kit.comp("Fuselage", 17000, 8, 29, { 0, -2.6, -21 }),
	AftFuselage = Kit.comp("Fuselage", 13000, 7, 26, { 0, -1.0, 21 }),
	LeftWing = Kit.comp("Fuselage", 17000, 6, 22, { -23, 7.0, -0.7 }),
	RightWing = Kit.comp("Fuselage", 17000, 6, 22, { 23, 7.0, -0.7 }),
	LeftFloat = Kit.comp("LeftWing", 1000, 7, 24, { -40.3, -0.8, -0.3 }),
	RightFloat = Kit.comp("RightWing", 1000, 7, 24, { 40.3, -0.8, -0.3 }),
	VerticalStab = Kit.comp("AftFuselage", 3300, 5, 17, { 0, 11.2, 29.7 }),
	HorizontalStab = Kit.comp("VerticalStab", 3000, 5, 17, { 0, 14.5, 31.0 }),
	NoseGear = Kit.comp("ForwardFuselage", 1700, 6, 17, { 0, -8.0, -21.0 }, { gear = true }),
	LeftMainGear = Kit.comp("Fuselage", 4200, 6, 19, { -5.8, -8.0, 2.3 }, { gear = true }),
	RightMainGear = Kit.comp("Fuselage", 4200, 6, 19, { 5.8, -8.0, 2.3 }, { gear = true }),
}
for name, c in engineComps do
	components[name] = c
end

local hullPoints = {
	-- the planing hull: keel ahead of the step, the afterbody behind it, the chines and the bow
	{ 0, KEEL, -13.2, "ForwardFuselage", "float" }, { 0, KEEL, -3.3, "Fuselage", "float" },
	{ 0, KEEL + 0.15, 6.3, "Fuselage", "float" }, { 0, KEEL + 0.7, 13.9, "AftFuselage", "float" },
	{ -3.3, KEEL + 1.0, -7.9, "ForwardFuselage", "float" }, { 3.3, KEEL + 1.0, -7.9, "ForwardFuselage", "float" },
	{ -3.3, KEEL + 1.0, 6.6, "Fuselage", "float" }, { 3.3, KEEL + 1.0, 6.6, "Fuselage", "float" },
	{ 0, KEEL + 2.0, -22.4, "ForwardFuselage", "float" },
	-- wingtip floats: dry when level, they catch the wing in a bank on the water
	{ -40.3, -2.0, -0.3, "LeftFloat", "float" }, { 40.3, -2.0, -0.3, "RightFloat", "float" },
	-- the rear hull, wings and engines (a ditching if these get wet)
	{ 0, -3.1, 23.8, "AftFuselage" }, { 0, -0.7, 34.3, "AftFuselage" },
	{ -47.0, 7.6, 0.7, "LeftWing" }, { 47.0, 7.6, 0.7, "RightWing" },
}
for _, e in engines do
	table.insert(hullPoints, { e.pos[1], ENGINE_Y - 1.2, ENGINE_Z, e.component })
end

local config = {
	id = "leviathan8",
	displayName = "Leviathan 8",
	class = "Eight-engine giant flying boat (amphibian)",
	description = "A giant flying boat with eight turboprops and a 97 m wing. Takes off from the sea or a runway; slow, gentle and enormous.",
	unlocked = true,
	seats = 700,
	difficulty = 3,
	minRunwayM = 1800,
	soundProfile = "prop",
	assist = { easyBankDeg = 35, easyRollLead = 0.8 },

	mass = 152000, -- kg, including the initial fuel
	inertia = { roll = 2.0e7, pitch = 4.5e7, yaw = 7.5e7 },
	fuel = { capacity = 60000, initial = 22000 },

	speeds = {
		rotate = 76, v2 = 84, approach = 88, vref = 82, cruise = 185, vmo = 215,
		flapLimits = { 999, 160, 140, 125 }, gearLimit = 150,
	},

	aero = {
		wingSpan = 96.6,
		wingArea = 1040,
		meanChord = 11.0,
		panels = Kit.panels(
			{ area = 1040, x = 22.0, y = 7.0, z = -0.5, dihedralDeg = 1, aspect = 9.0, oswald = 0.8, clAlpha = 5.2, cl0 = 0.32, incidenceDeg = 2.0, stallDeg = 15, cd0 = 0.012, cm0 = -0.05, chord = 11.0 },
			{ area = 261, pos = { 0, 14.5, 31.0 }, aspect = 4.2, clAlpha = 4.0, incidenceDeg = -2.5, chord = 7.9, downwash = 0.72 },
			{ area = 185, pos = { 0, 11.2, 29.7 }, aspect = 1.5, clAlpha = 2.8, chord = 10.6 }
		),
		bodyDrag = { x = 480, y = 470, z = 19 },
		bodyDragPos = { 0, -1.3, -2.0 },
		gearDragArea = 12,
		extraDamping = { roll = 8000, pitch = 60000, yaw = 80000 },
		elevator = { maxDeflection = rad(25), clPerRad = 1.8 },
		aileron = { maxDeflection = rad(20), clPerRad = 0.6 },
		rudder = { maxDeflection = rad(30), clPerRad = 1.4 },
		trim = { maxDeflection = rad(13) },
		flaps = {
			labels = { "UP", "10", "15", "25" },
			deflectionDeg = { 0, 10, 15, 25 },
			dCl = { 0, 0.25, 0.45, 0.7 },
			dCd = { 0, 0.012, 0.03, 0.07 },
			dStallDeg = { 0, -1, -1.5, -2.5 },
			dCm = { 0, -0.02, -0.035, -0.055 },
			travelTime = 3.5,
		},
		speedbrake = { dCl = -0.1, dCd = 0.025 },
		groundEffect = true,
	},

	engines = engines,

	-- The hull rides on the water (FlightModel: hull points tagged "float").
	water = { restDepth = 0.9, keelDrag = 0.32, sideDrag = 3.0, heaveDamping = 2.5, humpSpeed = 18, safeSink = 2.8, linearDamping = 6 },

	gear = {
		retractTime = 9,
		units = {
			Kit.gear("NoseGear", "NoseGear", { 0, -4.8, -21.0 }, { nose = true, strut = 3.0, wheel = 0.85, travel = 0.5, steerDeg = 55, wheels = 2, wheelSpacing = 1.0, damping = 0.65 }),
			Kit.gear("LeftMainGear", "LeftMainGear", { -5.8, -4.5, 2.3 }, { strut = 3.3, wheel = 1.0, travel = 0.6, wheels = 2, wheelSpacing = 1.2, rows = 2, rowSpacing = 2.2, retractAxis = "z", retractDeg = 80, damping = 0.65 }),
			Kit.gear("RightMainGear", "RightMainGear", { 5.8, -4.5, 2.3 }, { strut = 3.3, wheel = 1.0, travel = 0.6, wheels = 2, wheelSpacing = 1.2, rows = 2, rowSpacing = 2.2, retractAxis = "z", retractDeg = -80, damping = 0.65 }),
		},
		friction = { rolling = 0.02, brake = 0.55, lateral = 0.75 },
	},

	components = components,
	gearLimits = { sinkDegrade = 3.4, sinkFail = 4.9, sinkDetach = 6.6, sideSpeedFail = 7 },
	gLimit = 3.0,

	hullPoints = hullPoints,

	cameras = {
		cockpit = { -0.9, 3.4, -22.6 },
		chaseDistance = 140,
		chaseHeight = 30,
	},

	geometry = {
		fuselage = {
			radius = 4.3, deck = 2.1,
			noseZ = -31.0, cabinStartZ = -21.8, forwardSplitZ = -15.5, aftSplitZ = 11.9,
			cabinEndZ = 16.5, tailEndZ = 36.3, tailUpsweep = 6.3, noseDrop = 1.0, tailTipFraction = 0.2,
			windowRows = { 1.6 }, windowPitch = 1.1, windowWidth = 0.45, windowHeight = 0.55,
			windowStartZ = -18.0, windowEndZ = 14.0,
			doors = { -17.0, 12.5 }, apu = false, bellyFairing = false, stripe = false,
			windscreen = { yLow = 2.9, yHigh = 4.2 },
			pitot = 0.4,
			boatHull = { bowZ = -28.4, stepZ = 7.3, keelY = KEEL, chineY = KEEL + 2.5, chineX = 3.3, tailZ = 22.4 },
		},
		wing = {
			mount = "high",
			rootLE = { 4.3, 6.6, -6.3 }, rootChord = 13.5, tipChord = 7.5, span = 44.0,
			sweepDeg = 0, dihedralDeg = 1, rootThickness = 1.8, tipThickness = 1.0,
			aileronStart = 0.7, flapEnd = 0.58, controlChord = 0.28, spoilers = false,
			wingletHeight = 0,
		},
		engine = { length = 6.5, radius = 1.0, kind = "turboprop", propRadius = 2.9, blades = 4 },
		hstab = {
			rootLE = { 0.7, 14.5, 27.7 }, rootChord = 8.6, tipChord = 5.6, span = 15.0,
			sweepDeg = 8, dihedralDeg = 0, thickness = 0.8, controlChord = 0.34,
		},
		vstab = {
			rootLE = { 0, 4.6, 20.5 }, rootChord = 14.5, tipChord = 7.9, height = 13.9,
			sweepDeg = 24, thickness = 1.1, controlChord = 0.32,
		},
		floats = {
			x = 40.3, y = -0.8, z0 = -5.3, z1 = 5.0, halfWidth = 1.0, halfHeight = 1.1,
			struts = { { z = -1.3, x = 40.3, y = 7.2 }, { z = 2.0, x = 40.3, y = 7.2 } }, strutDiameter = 0.45,
			brace = false, waterRudder = false, step = false,
		},
		seat = { -0.9, 2.3, -22.4 },
		livery = {
			body = { 236, 232, 220 },
			belly = { 40, 54, 78 },
			stripe = { 40, 54, 78 },
			accent = { 214, 160, 60 },
			tail = { 40, 54, 78 },
			wing = { 236, 232, 220 },
			engine = { 236, 232, 220 },
			hstab = { 236, 232, 220 },
			airline = "OCEANIC",
		},
	},
}

return config
