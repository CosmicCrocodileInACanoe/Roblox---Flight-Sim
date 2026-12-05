--!strict
-- Lifeline M4: original, unbranded twin-engine air ambulance. A roomy cabin with
-- big sliding doors, a rescue hoist over the right door, float bags on the skids for
-- water landings, and a four-blade rotor.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "lifelinem4",
	displayName = "Lifeline M4",
	class = "Air ambulance helicopter",
	description = "A twin-engine air ambulance with a rescue hoist and float bags on its skids. Steady and forgiving, built to land anywhere.",
	seats = 8,
	difficulty = 2,
	mass = 3300,
	fuel = { capacity = 700, initial = 500 },
	engines = 2,
	thrustRatio = 1.5,
	cruiseKt = 130,
	vmoKt = 148,
	maxTiltDeg = 21,

	rotor = { radius = 5.9, blades = 4, hub = { 0, 2.2, -0.1 }, chord = 0.34 },
	tailRotor = { radius = 1.0, blades = 4, pos = { -0.32, 1.3, 9.3 } },

	body = {
		radius = 1.05, halfWidth = 0.98,
		noseZ = -3.6, cabinStartZ = -2.0, forwardSplitZ = -1.5, aftSplitZ = 1.2,
		cabinEndZ = 2.0, tailEndZ = 3.5, tailUpsweep = 0.45, noseDrop = 0.4, tailTipFraction = 0.32,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false, stripe = false,
		windscreen = { yLow = -0.2, yHigh = 0.8, panes = { 2, 28, 56, 80 } },
		cabin = { sideWindows = { { -1.35, -0.25, 0.0, 0.66 }, { 0.05, 1.05, 0.05, 0.6 }, { 1.3, 1.8, 0.1, 0.55 } } },
	},
	boom = { z0 = 3.1, z1 = 9.5, r0 = 0.36, r1 = 0.17, y0 = 0.45, y1 = 0.85 },
	hstab = {
		rootLE = { 0.17, 0.72, 7.7 }, rootChord = 0.65, tipChord = 0.5, span = 1.3,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.07, controlChord = 0.15,
	},
	vstab = {
		rootLE = { 0, 0.85, 8.6 }, rootChord = 1.2, tipChord = 0.6, height = 1.45,
		sweepDeg = 40, thickness = 0.08, controlChord = 0.12,
	},
	gear = { kind = "skids", x = 1.15, y = -1.75, zf = -1.3, za = 1.1, z0 = -2.4, z1 = 2.1, crossY = -0.75 },
	cowl = { z0 = -0.7, z1 = 2.2, y = 0.98, halfWidth = 0.6, height = 0.45 },
	extras = { hoist = { 1.45, 1.05, 0.2 }, floats = true, searchlight = { -0.45, -1.15, -2.4 } },

	cockpit = { style = "cabin", halfWidth = 0.8, seats = 2, panel = "screens", screens = 4, panelDistance = 0.85 },
	seat = { 0.42, -0.55, -1.8 },
	cameras = { cockpit = { 0.42, 0.3, -1.95 }, chaseDistance = 18, chaseHeight = 4.5 },
	livery = {
		body = { 245, 245, 248 },
		belly = { 220, 30, 40 },
		stripe = { 220, 30, 40 },
		accent = { 250, 200, 30 },
		tail = { 245, 245, 248 },
		hstab = { 245, 245, 248 },
		wing = { 245, 245, 248 },
		wingStripe = { 220, 30, 40 },
		engine = { 110, 114, 120 },
		code = "LM-04",
	},
})
