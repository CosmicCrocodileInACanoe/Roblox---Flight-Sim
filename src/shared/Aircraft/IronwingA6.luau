--!strict
-- Ironwing A6: original, unbranded two-seat scout helicopter. A narrow body with
-- the pilots sitting one behind the other under a stepped canopy, short stub wings
-- carrying fuel and searchlight pods (no weapons), a four-blade rotor and fixed wheels.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "ironwinga6",
	displayName = "Ironwing A6",
	class = "Scout helicopter",
	description = "A narrow, fast two-seat scout helicopter with stub wings for fuel and searchlight pods. Agile: it banks hard and tilts further than the others.",
	seats = 2,
	difficulty = 3,
	mass = 5600,
	fuel = { capacity = 1100, initial = 800 },
	engines = 2,
	thrustRatio = 1.6,
	cruiseKt = 145,
	vmoKt = 165,
	maxTiltDeg = 26,
	maxBankDeg = 45,
	hoverClimb = 7,

	rotor = { radius = 7.2, blades = 4, hub = { 0, 2.35, 0 }, chord = 0.5 },
	tailRotor = { radius = 1.4, blades = 4, pos = { 0.45, 1.85, 10.9 } },

	body = {
		radius = 1.0, halfWidth = 0.62,
		noseZ = -5.6, cabinStartZ = -4.3, forwardSplitZ = -1.4, aftSplitZ = 1.6,
		cabinEndZ = 2.3, tailEndZ = 4.0, tailUpsweep = 0.3, noseDrop = 0.15, tailTipFraction = 0.4,
		windowRows = {}, doors = {}, windscreen = false, apu = false, bellyFairing = false, stripe = false,
		noseColor = { 40, 44, 40 },
		canopy = { z0 = -4.6, z1 = -0.9, y = 0.6, halfWidth = 0.58, height = 0.72, frames = { -3.5, -2.6, -1.7 }, frameColor = { 40, 44, 40 }, transparency = 0.4, pilots = { { 0, 0.7, -3.9 }, { 0, 1.0, -2.1 } } },
	},
	boom = { z0 = 3.4, z1 = 11.2, r0 = 0.48, r1 = 0.22, y0 = 0.45, y1 = 0.95, widthScale = 0.85 },
	hstab = {
		rootLE = { 0.2, 0.85, 9.6 }, rootChord = 0.8, tipChord = 0.6, span = 1.5,
		sweepDeg = 5, dihedralDeg = 0, thickness = 0.08, controlChord = 0.2,
	},
	vstab = {
		rootLE = { 0, 0.95, 10.3 }, rootChord = 1.5, tipChord = 0.75, height = 1.9,
		sweepDeg = 42, thickness = 0.1, controlChord = 0.15,
	},
	gear = { kind = "wheels", nose = { 0, -0.6, -4.1 }, main = { 1.25, -0.55, 0.9 }, strut = 0.85, wheel = 0.32, mainBrace = { 0.5, -0.45 } },
	cowl = { z0 = -0.9, z1 = 2.4, y = 0.95, halfWidth = 0.62, height = 0.5 },
	stubWings = { y = 0.05, z = 0.3, span = 1.6, chord = 0.9, pylons = 2 },
	extras = { wireCutters = true },

	cockpit = { style = "canopy", panel = "screens", screens = 2, halfWidth = 0.5, panelDistance = 0.7, hud = true },
	seat = { 0, 0.1, -3.85 },
	cameras = { cockpit = { 0, 0.7, -3.95 }, chaseDistance = 20, chaseHeight = 5 },
	livery = {
		body = { 72, 86, 70 },
		belly = { 120, 128, 118 },
		stripe = { 40, 44, 40 },
		accent = { 200, 170, 60 },
		tail = { 72, 86, 70 },
		hstab = { 72, 86, 70 },
		wing = { 72, 86, 70 },
		wingStripe = { 40, 44, 40 },
		engine = { 110, 114, 120 },
		bladeTips = { 230, 230, 230 },
		code = "IW-A6",
	},
})
