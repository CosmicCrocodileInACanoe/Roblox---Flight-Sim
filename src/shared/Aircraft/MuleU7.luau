--!strict
-- Mule U7: original, unbranded twin-engine utility helicopter. A big square cabin
-- for twelve, wide sliding doors, a cargo hook underneath, tough skids and a
-- four-blade rotor: it carries people and loads into places no plane can land.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "muleu7",
	displayName = "Mule U7",
	class = "Utility helicopter",
	description = "A tough twin-engine utility helicopter for twelve, with a cargo hook. Heavier and slower to respond, but strong and steady.",
	seats = 12,
	difficulty = 2,
	mass = 5000,
	fuel = { capacity = 1100, initial = 800 },
	engines = 2,
	thrustRatio = 1.45,
	cruiseKt = 125,
	vmoKt = 145,
	maxTiltDeg = 20,

	rotor = { radius = 7.4, blades = 4, hub = { 0, 2.55, -0.2 }, chord = 0.48 },
	tailRotor = { radius = 1.35, blades = 2, pos = { -0.4, 1.7, 11.4 } },

	body = {
		radius = 1.2, halfWidth = 1.2, deck = 0.3,
		noseZ = -4.3, cabinStartZ = -2.6, forwardSplitZ = -2.0, aftSplitZ = 1.6,
		cabinEndZ = 2.6, tailEndZ = 4.4, tailUpsweep = 0.55, noseDrop = 0.45, tailTipFraction = 0.33,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false, stripe = false,
		windscreen = { yLow = 0.0, yHigh = 1.0, panes = { 2, 26, 52, 76 } },
		cabin = { sideWindows = { { -1.7, -0.5, 0.15, 0.85 }, { 0.0, 1.0, 0.2, 0.8 }, { 1.4, 2.2, 0.2, 0.8 } } },
	},
	boom = { z0 = 3.8, z1 = 11.6, r0 = 0.45, r1 = 0.2, y0 = 0.55, y1 = 1.05 },
	hstab = {
		rootLE = { 0.2, 0.9, 9.7 }, rootChord = 0.8, tipChord = 0.6, span = 1.7,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.08, controlChord = 0.2,
	},
	vstab = {
		rootLE = { 0, 1.0, 10.5 }, rootChord = 1.5, tipChord = 0.7, height = 1.8,
		sweepDeg = 40, thickness = 0.1, controlChord = 0.15,
	},
	gear = { kind = "skids", x = 1.35, y = -2.05, zf = -1.6, za = 1.3, z0 = -2.9, z1 = 2.5, crossX = 1.25, crossY = -1.1 },
	cowl = { z0 = -1.0, z1 = 2.5, y = 1.2, halfWidth = 0.75, height = 0.5 },
	extras = { hook = { 0, -1.55, 0.2 }, wireCutters = true },

	cockpit = { style = "cabin", halfWidth = 0.95, seats = 2, panel = "gauges", screens = 8, panelDistance = 0.9 },
	seat = { 0.5, -0.45, -2.45 },
	cameras = { cockpit = { 0.5, 0.45, -2.6 }, chaseDistance = 22, chaseHeight = 5 },
	livery = {
		body = { 196, 178, 132 },
		belly = { 90, 86, 72 },
		stripe = { 90, 86, 72 },
		accent = { 250, 250, 250 },
		tail = { 196, 178, 132 },
		hstab = { 196, 178, 132 },
		wing = { 196, 178, 132 },
		wingStripe = { 90, 86, 72 },
		engine = { 110, 114, 120 },
		code = "MU-07",
	},
})
