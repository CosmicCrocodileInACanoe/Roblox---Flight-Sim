--!strict
-- Wasp H2: original, unbranded five-seat light utility helicopter. One turbine,
-- a three-blade rotor, a rounded glass nose and skids: the everyday workhorse for
-- sightseeing, crop spotting and short hops between towns.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "wasph2",
	displayName = "Wasp H2",
	class = "Light utility helicopter",
	description = "A five-seat single-turbine helicopter: easy to fly, quick and handy. Throttle above the middle to lift off, the middle holds the height.",
	seats = 5,
	difficulty = 1,
	mass = 1450,
	fuel = { capacity = 330, initial = 230 },
	engines = 1,
	thrustRatio = 1.5,
	cruiseKt = 115,
	vmoKt = 135,
	maxTiltDeg = 21,

	rotor = { radius = 5.3, blades = 3, hub = { 0, 2.0, 0 }, chord = 0.3 },
	tailRotor = { radius = 0.8, blades = 2, pos = { -0.26, 0.98, 8.0 } },

	body = {
		radius = 0.88, halfWidth = 0.8,
		noseZ = -2.75, cabinStartZ = -1.35, forwardSplitZ = -1.0, aftSplitZ = 0.7,
		cabinEndZ = 1.1, tailEndZ = 2.7, tailUpsweep = 0.35, noseDrop = 0.25, tailTipFraction = 0.3,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false, stripe = false,
		windscreen = { yLow = -0.1, yHigh = 0.72, panes = { 2, 30, 58, 82 } },
		cabin = { sideWindows = { { -0.95, 0.05, -0.05, 0.6 }, { 0.15, 0.95, -0.05, 0.55 } } },
	},
	boom = { z0 = 2.1, z1 = 8.25, r0 = 0.24, r1 = 0.12, y0 = 0.32, y1 = 0.62 },
	hstab = {
		rootLE = { 0.12, 0.55, 6.6 }, rootChord = 0.55, tipChord = 0.42, span = 1.0,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.06, controlChord = 0.15,
	},
	vstab = {
		rootLE = { 0, 0.6, 7.45 }, rootChord = 1.0, tipChord = 0.5, height = 1.15,
		sweepDeg = 38, thickness = 0.07, controlChord = 0.12,
	},
	gear = { kind = "skids", x = 1.0, y = -1.5, zf = -1.0, za = 0.9, z0 = -1.95, z1 = 1.65, crossY = -0.6 },
	cowl = { z0 = -0.45, z1 = 1.7, y = 0.8, halfWidth = 0.45, height = 0.4 },

	cockpit = { style = "cabin", halfWidth = 0.7, seats = 2, panel = "gauges", screens = 6, panelDistance = 0.8 },
	seat = { 0.38, -0.45, -1.15 },
	cameras = { cockpit = { 0.38, 0.32, -1.3 }, chaseDistance = 16, chaseHeight = 4 },
	livery = {
		body = { 250, 196, 30 },
		belly = { 40, 40, 44 },
		stripe = { 40, 40, 44 },
		accent = { 40, 40, 44 },
		tail = { 250, 196, 30 },
		hstab = { 250, 196, 30 },
		wing = { 250, 196, 30 },
		wingStripe = { 40, 40, 44 },
		engine = { 110, 114, 120 },
		code = "WS-H2",
	},
})
