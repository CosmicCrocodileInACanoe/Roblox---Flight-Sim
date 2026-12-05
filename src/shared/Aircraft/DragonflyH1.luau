--!strict
-- Dragonfly H1: original, unbranded two-seat training helicopter. A glass bubble
-- cabin, a thin tail boom, a two-blade rotor and skids: the smallest, lightest and
-- gentlest helicopter in the fleet, the one to learn hovering on.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "dragonflyh1",
	displayName = "Dragonfly H1",
	class = "Training helicopter",
	description = "A little two-seat bubble helicopter: the easiest one to learn on. Throttle above the middle to lift off, the middle holds the height, the stick tilts it to fly.",
	seats = 2,
	difficulty = 1,
	mass = 720,
	fuel = { capacity = 110, initial = 80 },
	engines = 1,
	thrustRatio = 1.45,
	startTime = 6,
	cruiseKt = 95,
	vmoKt = 115,
	maxTiltDeg = 20,
	maxBankDeg = 30,
	hoverClimb = 5,

	rotor = { radius = 3.85, blades = 2, hub = { 0, 1.75, 0 }, chord = 0.2 },
	tailRotor = { radius = 0.55, blades = 2, pos = { -0.2, 0.62, 5.75 } },

	body = {
		radius = 0.72, halfWidth = 0.66,
		noseZ = -2.0, cabinStartZ = -0.8, forwardSplitZ = -0.5, aftSplitZ = 0.3,
		cabinEndZ = 0.6, tailEndZ = 1.9, tailUpsweep = 0.3, noseDrop = 0.1, tailTipFraction = 0.25,
		windowRows = {}, doors = {}, windscreen = false, apu = false, bellyFairing = false, stripe = false,
		-- the bubble: one big glass dome over the front of the cabin
		canopy = { z0 = -2.05, z1 = 0.05, y = 0.02, halfWidth = 0.7, height = 0.82, frames = { -0.55 }, frameColor = { 40, 40, 44 }, transparency = 0.45, pilots = { { 0.28, 0.3, -0.95 } } },
	},
	boom = { z0 = 1.5, z1 = 5.95, r0 = 0.17, r1 = 0.09, y0 = 0.28, y1 = 0.45 },
	hstab = {
		rootLE = { 0.08, 0.42, 4.75 }, rootChord = 0.42, tipChord = 0.32, span = 0.7,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.05, controlChord = 0.15,
	},
	vstab = {
		rootLE = { 0, 0.42, 5.35 }, rootChord = 0.75, tipChord = 0.4, height = 0.85,
		sweepDeg = 35, thickness = 0.06, controlChord = 0.12,
	},
	gear = { kind = "skids", x = 0.85, y = -1.25, zf = -0.8, za = 0.75, z0 = -1.45, z1 = 1.35, crossY = -0.5 },
	cowl = { z0 = -0.15, z1 = 1.2, y = 0.62, halfWidth = 0.32, height = 0.32 },

	cockpit = { style = "canopy", panel = "gauges", screens = 4, halfWidth = 0.6, panelDistance = 0.65 },
	seat = { 0.28, -0.2, -0.85 },
	cameras = { cockpit = { 0.28, 0.3, -0.95 }, chaseDistance = 13, chaseHeight = 3.5 },
	livery = {
		body = { 214, 40, 40 },
		belly = { 240, 240, 240 },
		stripe = { 250, 250, 250 },
		accent = { 250, 250, 250 },
		tail = { 214, 40, 40 },
		hstab = { 214, 40, 40 },
		wing = { 214, 40, 40 },
		wingStripe = { 250, 250, 250 },
		engine = { 120, 124, 130 },
		code = "DF-H1",
	},
})
