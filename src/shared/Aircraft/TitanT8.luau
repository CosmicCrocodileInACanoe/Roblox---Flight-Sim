--!strict
-- Titan T8: original, unbranded heavy-lift crane helicopter. A slim spine with the
-- cockpit hanging off the front, tall wide-set wheels so loads fit underneath, a
-- big cargo hook and a huge seven-blade rotor. The biggest single-rotor helicopter here.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "titant8",
	displayName = "Titan T8",
	class = "Heavy-lift crane helicopter",
	description = "A giant crane helicopter with a seven-blade rotor and a cargo hook. Slow and heavy to turn, but nothing lifts more.",
	seats = 3,
	difficulty = 3,
	mass = 17000,
	fuel = { capacity = 3600, initial = 2400 },
	engines = 2,
	thrustRatio = 1.4,
	cruiseKt = 115,
	vmoKt = 135,
	maxTiltDeg = 18,
	maxBankDeg = 25,
	hoverClimb = 5,

	rotor = { radius = 11.0, blades = 7, hub = { 0, 3.4, 0 }, chord = 0.75 },
	tailRotor = { radius = 2.3, blades = 4, pos = { -0.6, 2.6, 16.6 } },

	body = {
		radius = 1.35, halfWidth = 1.05,
		noseZ = -7.2, cabinStartZ = -5.6, forwardSplitZ = -4.4, aftSplitZ = 1.5,
		cabinEndZ = 3.5, tailEndZ = 5.6, tailUpsweep = 0.55, noseDrop = 0.6, tailTipFraction = 0.42,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false, stripe = false,
		windscreen = { yLow = -0.25, yHigh = 0.95, panes = { 2, 26, 52, 78 } },
		cabin = { sideWindows = { { -5.1, -4.6, -0.75, -0.15 } } },
	},
	boom = { z0 = 4.6, z1 = 17.0, r0 = 0.7, r1 = 0.35, y0 = 0.7, y1 = 1.6 },
	hstab = {
		rootLE = { 0.35, 1.4, 14.6 }, rootChord = 1.2, tipChord = 0.9, span = 2.4,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.12, controlChord = 0.3,
	},
	vstab = {
		rootLE = { 0, 1.6, 15.4 }, rootChord = 2.4, tipChord = 1.2, height = 2.9,
		sweepDeg = 40, thickness = 0.16, controlChord = 0.2,
	},
	gear = { kind = "wheels", nose = { 0, -0.48, -5.4 }, main = { 2.6, -0.4, 1.6 }, strut = 1.6, wheel = 0.55, mainWheels = 2, mainBrace = { 0.85, -0.7 } },
	cowl = { z0 = -2.6, z1 = 3.2, y = 1.45, halfWidth = 0.95, height = 0.7 },
	extras = { hook = { 0, -1.9, 0.0 } },

	cockpit = { style = "cabin", halfWidth = 0.9, seats = 2, panel = "gauges", screens = 8, panelDistance = 0.9 },
	seat = { 0.48, -0.55, -5.0 },
	cameras = { cockpit = { 0.48, 0.35, -5.2 }, chaseDistance = 34, chaseHeight = 8 },
	livery = {
		body = { 150, 154, 160 },
		belly = { 240, 140, 30 },
		stripe = { 240, 140, 30 },
		accent = { 240, 140, 30 },
		tail = { 150, 154, 160 },
		hstab = { 150, 154, 160 },
		wing = { 150, 154, 160 },
		wingStripe = { 240, 140, 30 },
		engine = { 110, 114, 120 },
		code = "TT-08",
	},
})
