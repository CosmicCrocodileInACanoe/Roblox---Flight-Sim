--!strict
-- Packhorse C9: original, unbranded tandem-rotor transport helicopter. Two big
-- three-blade rotors, one at each end of a long box fuselage, turning opposite ways so
-- it needs no tail rotor; the rear rotor sits up on a tall pylon. Carries 30.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "packhorsec9",
	displayName = "Packhorse C9",
	class = "Tandem-rotor transport",
	description = "A long twin-rotor transport for 30, with a rotor at each end and no tail rotor. Heavy and stately; turns on the spot by tilting its rotors opposite ways.",
	seats = 30,
	difficulty = 3,
	mass = 13500,
	fuel = { capacity = 3800, initial = 2600 },
	engines = 2,
	thrustRatio = 1.45,
	cruiseKt = 135,
	vmoKt = 155,
	maxTiltDeg = 18,
	maxBankDeg = 25,
	hoverClimb = 5,

	rotor = { radius = 9.0, blades = 3, hub = { 0, 3.1, -6.6 }, chord = 0.8, tandem = { { 3.1, -6.6 }, { 4.1, 6.9 } } },
	tailRotor = false,

	body = {
		radius = 1.45, halfWidth = 1.45, deck = 0.7,
		noseZ = -9.0, cabinStartZ = -7.3, forwardSplitZ = -4.5, aftSplitZ = 3.5,
		cabinEndZ = 6.5, tailEndZ = 8.6, tailUpsweep = 0.9, noseDrop = 0.6, tailTipFraction = 0.55,
		windowRows = { 0.25 }, doors = { -5.6 }, windowPitch = 1.2, windowStartZ = -5.0, windowEndZ = 5.2,
		apu = false, bellyFairing = false, stripe = true,
		windscreen = { yLow = 0.1, yHigh = 1.1, panes = { 2, 26, 52, 76 } },
	},
	boom = { z0 = 5.0, z1 = 8.8, r0 = 0.95, r1 = 0.8, y0 = 1.5, y1 = 2.9, widthScale = 1.0, stripe = false },
	hstab = {
		rootLE = { 0.6, 2.3, 7.4 }, rootChord = 0.6, tipChord = 0.5, span = 0.3,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.1, controlChord = 0.15,
	},
	vstab = {
		rootLE = { 0, 2.2, 6.2 }, rootChord = 3.0, tipChord = 2.2, height = 1.6,
		sweepDeg = 15, thickness = 0.5, controlChord = 0.05,
	},
	gear = { kind = "wheels", nose = { 0, -1.37, -5.6 }, main = { 1.55, -1.3, 4.0 }, strut = 0.6, wheel = 0.45, mainWheels = 2 },
	cowl = { z0 = 3.6, z1 = 7.4, y = 2.15, halfWidth = 1.05, height = 0.6 },
	extras = { pylon = { y = 2.0, z = -6.6, halfWidth = 0.75, height = 0.65, length = 1.7 }, hook = { 0, -2.25, 0 } },

	cockpit = { style = "cabin", halfWidth = 1.1, seats = 2, panel = "gauges", screens = 8, panelDistance = 0.95 },
	seat = { 0.6, -0.1, -7.0 },
	cameras = { cockpit = { 0.6, 0.75, -7.2 }, chaseDistance = 34, chaseHeight = 8 },
	livery = {
		body = { 98, 108, 92 },
		belly = { 70, 76, 66 },
		stripe = { 40, 44, 40 },
		accent = { 230, 230, 230 },
		tail = { 98, 108, 92 },
		hstab = { 98, 108, 92 },
		wing = { 98, 108, 92 },
		wingStripe = { 40, 44, 40 },
		engine = { 110, 114, 120 },
		code = "PH-C9",
	},
})
