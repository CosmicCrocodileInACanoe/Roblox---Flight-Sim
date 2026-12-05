--!strict
-- Tidewatch S5: original, unbranded twin-engine search and rescue helicopter. Bright
-- orange so it is easy to spot over the sea, a rescue hoist over the door, a
-- searchlight, wheels instead of skids, and a big four-blade rotor.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "tidewatchs5",
	displayName = "Tidewatch S5",
	class = "Search and rescue helicopter",
	description = "A big orange sea-rescue helicopter with a hoist, a searchlight and wheels. Powerful and steady, with lots of fuel for long searches.",
	seats = 16,
	difficulty = 2,
	mass = 8200,
	fuel = { capacity = 2200, initial = 1500 },
	engines = 2,
	thrustRatio = 1.45,
	cruiseKt = 140,
	vmoKt = 155,
	maxTiltDeg = 20,

	rotor = { radius = 8.4, blades = 4, hub = { 0, 2.9, -0.3 }, chord = 0.55 },
	tailRotor = { radius = 1.6, blades = 4, pos = { -0.5, 2.1, 13.1 } },

	body = {
		radius = 1.35, halfWidth = 1.25, deck = 0.3,
		noseZ = -5.4, cabinStartZ = -3.5, forwardSplitZ = -2.9, aftSplitZ = 2.0,
		cabinEndZ = 3.0, tailEndZ = 5.0, tailUpsweep = 0.6, noseDrop = 0.5, tailTipFraction = 0.35,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false, stripe = false,
		windscreen = { yLow = 0.05, yHigh = 1.05, panes = { 2, 26, 52, 76 } },
		cabin = { sideWindows = { { -2.5, -1.4, 0.2, 0.9 }, { -0.6, 0.6, 0.25, 0.85 }, { 1.2, 2.4, 0.25, 0.85 } } },
	},
	boom = { z0 = 4.3, z1 = 13.4, r0 = 0.55, r1 = 0.26, y0 = 0.65, y1 = 1.3 },
	hstab = {
		rootLE = { 0.25, 1.15, 11.4 }, rootChord = 0.95, tipChord = 0.7, span = 2.0,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.1, controlChord = 0.25,
	},
	vstab = {
		rootLE = { 0, 1.3, 12.2 }, rootChord = 1.8, tipChord = 0.9, height = 2.2,
		sweepDeg = 40, thickness = 0.12, controlChord = 0.18,
	},
	gear = { kind = "wheels", nose = { 0, -1.05, -3.9 }, main = { 1.45, -1.0, 1.2 }, strut = 0.7, wheel = 0.38, mainBrace = { 1.05, -0.95 } },
	cowl = { z0 = -1.4, z1 = 2.8, y = 1.4, halfWidth = 0.85, height = 0.55 },
	extras = { hoist = { 1.75, 1.25, -1.6 }, searchlight = { -0.5, -1.45, -3.6 } },

	cockpit = { style = "cabin", halfWidth = 1.0, seats = 2, panel = "screens", screens = 5, panelDistance = 0.95 },
	seat = { 0.55, -0.4, -3.3 },
	cameras = { cockpit = { 0.55, 0.5, -3.45 }, chaseDistance = 25, chaseHeight = 6 },
	livery = {
		body = { 250, 110, 20 },
		belly = { 245, 245, 245 },
		stripe = { 245, 245, 245 },
		accent = { 30, 30, 34 },
		tail = { 250, 110, 20 },
		hstab = { 250, 110, 20 },
		wing = { 250, 110, 20 },
		wingStripe = { 245, 245, 245 },
		engine = { 110, 114, 120 },
		code = "TW-S5",
	},
})
