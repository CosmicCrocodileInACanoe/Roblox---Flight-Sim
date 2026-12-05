--!strict
-- Whirlwind X10: original, unbranded high-speed compound helicopter. Two rotors
-- stacked on one mast, turning opposite ways (so no tail rotor), a sleek streamlined
-- body and a ducted pusher propeller in the tail: the fastest helicopter here.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "whirlwindx10",
	displayName = "Whirlwind X10",
	class = "High-speed compound helicopter",
	description = "The fastest helicopter: two stacked rotors turning opposite ways and a pusher propeller in the tail. Push the stick forward and hold on.",
	seats = 6,
	difficulty = 3,
	mass = 4300,
	fuel = { capacity = 900, initial = 650 },
	engines = 2,
	thrustRatio = 1.6,
	cruiseKt = 200,
	vmoKt = 230,
	maxTiltDeg = 30,
	maxBankDeg = 45,
	hoverClimb = 7,

	rotor = { radius = 5.3, blades = 4, hub = { 0, 2.55, -0.2 }, chord = 0.36, coaxial = true, coaxialGap = 0.75 },
	tailRotor = false,

	body = {
		radius = 1.0, halfWidth = 0.9,
		noseZ = -4.4, cabinStartZ = -2.4, forwardSplitZ = -1.8, aftSplitZ = 1.2,
		cabinEndZ = 1.8, tailEndZ = 4.2, tailUpsweep = 0.4, noseDrop = 0.3, tailTipFraction = 0.36,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false, stripe = false,
		noseColor = { 30, 30, 34 },
		windscreen = { yLow = 0.05, yHigh = 0.82, panes = { 2, 30, 58, 80 } },
		cabin = { sideWindows = { { -1.4, -0.3, 0.05, 0.6 }, { -0.1, 0.9, 0.05, 0.55 } } },
	},
	boom = { z0 = 3.4, z1 = 8.0, r0 = 0.42, r1 = 0.3, y0 = 0.4, y1 = 0.55, stripe = false },
	hstab = {
		rootLE = { 0.25, 0.55, 6.6 }, rootChord = 0.9, tipChord = 0.6, span = 1.6,
		sweepDeg = 20, dihedralDeg = 8, thickness = 0.08, controlChord = 0.3,
	},
	vstab = {
		rootLE = { 0, 0.75, 6.4 }, rootChord = 1.2, tipChord = 0.6, height = 1.3,
		sweepDeg = 45, thickness = 0.08, controlChord = 0.25,
	},
	gear = { kind = "wheels", nose = { 0, -0.9, -3.0 }, main = { 1.1, -0.85, 0.9 }, strut = 0.55, wheel = 0.3, mainBrace = { 0.75, -0.7 } },
	cowl = { z0 = -0.9, z1 = 2.6, y = 1.0, halfWidth = 0.6, height = 0.48 },
	extras = { pusher = { z = 8.15, y = 0.55, radius = 0.95, blades = 6 } },

	cockpit = { style = "cabin", halfWidth = 0.8, seats = 2, panel = "screens", screens = 4, panelDistance = 0.85 },
	seat = { 0.42, -0.45, -2.2 },
	cameras = { cockpit = { 0.42, 0.4, -2.35 }, chaseDistance = 18, chaseHeight = 4.5 },
	livery = {
		body = { 235, 236, 240 },
		belly = { 40, 44, 52 },
		stripe = { 200, 30, 40 },
		accent = { 200, 30, 40 },
		tail = { 235, 236, 240 },
		hstab = { 235, 236, 240 },
		wing = { 235, 236, 240 },
		wingStripe = { 200, 30, 40 },
		engine = { 110, 114, 120 },
		blades = { 30, 32, 36 },
		bladeTips = { 200, 30, 40 },
		code = "WX-10",
	},
})
