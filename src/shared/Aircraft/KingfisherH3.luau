--!strict
-- Kingfisher H3: original, unbranded twin-engine light helicopter with a sleek
-- glass nose, a four-blade rotor and skids. Police and TV-news crews fly it: there is a
-- searchlight under the nose.
-- Body axes: x = right, y = up, z = toward the tail (nose -z), origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local HeliKit = req("HeliKit")

return HeliKit.make({
	id = "kingfisherh3",
	displayName = "Kingfisher H3",
	class = "Twin-engine light helicopter",
	description = "A sleek twin-engine helicopter with a searchlight under the nose. If one engine stops, the other keeps it flying.",
	seats = 6,
	difficulty = 2,
	mass = 2700,
	fuel = { capacity = 560, initial = 400 },
	engines = 2,
	thrustRatio = 1.5,
	cruiseKt = 135,
	vmoKt = 150,
	maxTiltDeg = 22,

	rotor = { radius = 5.5, blades = 4, hub = { 0, 2.05, 0 }, chord = 0.32 },
	tailRotor = { radius = 0.9, blades = 4, pos = { -0.3, 1.2, 8.75 } },

	body = {
		radius = 0.95, halfWidth = 0.88,
		noseZ = -3.4, cabinStartZ = -1.8, forwardSplitZ = -1.4, aftSplitZ = 0.9,
		cabinEndZ = 1.5, tailEndZ = 3.1, tailUpsweep = 0.4, noseDrop = 0.35, tailTipFraction = 0.32,
		windowRows = {}, doors = {}, apu = false, bellyFairing = false, stripe = false,
		windscreen = { yLow = -0.15, yHigh = 0.78, panes = { 2, 28, 56, 80 } },
		cabin = { sideWindows = { { -1.3, -0.1, -0.05, 0.62 }, { 0.0, 1.2, -0.05, 0.58 } } },
	},
	boom = { z0 = 2.7, z1 = 8.95, r0 = 0.32, r1 = 0.15, y0 = 0.4, y1 = 0.78 },
	hstab = {
		rootLE = { 0.15, 0.68, 7.2 }, rootChord = 0.6, tipChord = 0.45, span = 1.2,
		sweepDeg = 0, dihedralDeg = 0, thickness = 0.07, controlChord = 0.15,
		-- (end plates are the fin's job here)
	},
	vstab = {
		rootLE = { 0, 0.78, 8.1 }, rootChord = 1.1, tipChord = 0.55, height = 1.35,
		sweepDeg = 40, thickness = 0.08, controlChord = 0.12,
	},
	gear = { kind = "skids", x = 1.05, y = -1.6, zf = -1.2, za = 1.0, z0 = -2.2, z1 = 1.9, crossY = -0.65 },
	cowl = { z0 = -0.6, z1 = 2.0, y = 0.88, halfWidth = 0.55, height = 0.42 },
	extras = { searchlight = { 0.45, -1.05, -2.3 } },

	cockpit = { style = "cabin", halfWidth = 0.75, seats = 2, panel = "screens", screens = 4, panelDistance = 0.85 },
	seat = { 0.4, -0.5, -1.6 },
	cameras = { cockpit = { 0.4, 0.3, -1.75 }, chaseDistance = 17, chaseHeight = 4 },
	livery = {
		body = { 26, 44, 92 },
		belly = { 235, 235, 240 },
		stripe = { 235, 235, 240 },
		accent = { 240, 200, 40 },
		tail = { 26, 44, 92 },
		hstab = { 26, 44, 92 },
		wing = { 26, 44, 92 },
		wingStripe = { 235, 235, 240 },
		engine = { 110, 114, 120 },
		code = "KF-H3",
	},
})
