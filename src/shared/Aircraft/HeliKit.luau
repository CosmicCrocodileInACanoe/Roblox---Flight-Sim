--!strict
-- Builds a helicopter's whole config from a short spec, so each helicopter file is
-- mostly its shape and paint. Not an aircraft itself (the registry lists aircraft by name).
--
-- How a helicopter flies here (FlightModel + Assist):
--   * the main rotor is a "vectored engine" whose thrust always points along body up
--     (cfg.vtol with the nozzle locked straight down, cfg.helicopter set)
--   * the throttle is the collective: in every mode except Simulation its middle holds
--     the height, above climbs, below comes down
--   * the stick tilts the whole helicopter (the cyclic), and the tilted rotor pulls it
--     along: push forward to speed up, pull back to slow down and stop
--   * Q/E is the tail rotor: turns on the spot in the hover; at speed it banks and turns
--   * the cyclic and tail rotor are the reaction controls (cfg.vtol.rcs), and work
--     whenever the rotor is turning
--   * engine out: the rotor windmills (autorotation) and it comes down at a few m/s
--
-- Body axes as everywhere: x = right, y = up, z = toward the tail, origin at the CoM.

local function req(name: string): any
	if script then
		return (require :: any)((script :: any).Parent[name])
	end
	return (require :: any)("./" .. name)
end
local Kit = req("Kit")
local rad = math.rad

local HeliKit = {}

local G = 9.80665

-- spec fields (metres, kg, knots):
--   id, displayName, class, description, seats, difficulty
--   mass (empty + crew), fuel = { capacity, initial }, engines = 1 | 2, thrustRatio
--   rotor = { radius, blades, hub = { x, y, z }, chord, coaxial = bool,
--             tandem = { { y, z }, { y, z } } (two rotors fore and aft, no tail rotor) }
--   tailRotor = { radius, blades, pos = { x, y, z } } or false (coaxial / tandem)
--   cruiseKt, vmoKt (top speed in level flight, about), maxTiltDeg, maxBankDeg
--   body = geometry.fuselage (the cabin pod), boom = { z0, z1, r0, r1, y0, y1 }
--   hstab, vstab = geometry.hstab / vstab (on the boom)
--   gear = { kind = "skids", x, y (skid bottom), zf, za, z0, z1 }
--        | { kind = "wheels", nose = { x, y, z } | tail = { x, y, z }, main = { x, y, z }, wheel }
--   cowl = { z0, z1, y, halfWidth, height }, stubWings = { y, z, span, chord, pylons }
--   cockpit, seat, cameras = { cockpit, chaseDistance, chaseHeight }, livery
--   handling ("light" default), hoverClimb (m/s), extra = { ... } copied in last
function HeliKit.make(spec: any): any
	local m = spec.mass
	local fuel = spec.fuel
	local gross = m + fuel.initial
	local R = spec.rotor.radius
	local body = spec.body
	local boom = spec.boom
	local length = boom.z1 - body.noseZ
	local width = (body.halfWidth or body.radius) * 2
	local height = body.radius * 2

	-- inertia from the body's size (and the rotor, which is heavy and wide)
	local pitchI = m * (length * length / 16 + 0.6)
	local yawI = m * (length * length / 17 + width * width / 12) + m * 0.04 * R * R
	local rollI = m * (height * height + width * width) / 10 + m * 0.04 * R * R

	-- top speed: the rotor tilted maxTilt pulls m g tan(tilt) forward against the body drag
	local tilt = rad(spec.maxTiltDeg or 22)
	local vmax = (spec.vmoKt or 150) * 0.514444
	local dragZ = gross * G * math.tan(tilt) / (0.5 * 1.225 * vmax * vmax)
	local maxThrust = gross * G * (spec.thrustRatio or 1.5)

	local engines = {}
	local nEng = spec.engines or 1
	local engComps = if nEng == 1 then { "Engine" } else { "LeftEngine", "RightEngine" }
	for i, comp in engComps do
		local x = if nEng == 1 then 0 else (if i == 1 then -0.05 else 0.05)
		table.insert(engines, {
			name = if nEng == 1 then "Engine" else ("Engine " .. i), component = comp,
			-- through the CoM, so tilting doesn't pitch it; the rotor pushes along body up
			pos = { x, 0, 0 }, axis = { 0, 0, -1 }, vectored = true,
			maxThrust = maxThrust / nEng, idleN1 = 58, spoolUpTau = 0.35, spoolDownTau = 0.45,
			startTime = spec.startTime or 8, reverseFraction = 0, lapseSpeed = 1e6,
			fuelFlowIdle = gross * 0.000006 / nEng, fuelFlowMax = gross * 0.00003 / nEng,
		})
	end

	-- damage components: cabin pod, nose, tail boom, engines, rotors, tail surfaces, gear
	local hub = spec.rotor.hub
	local tr = spec.tailRotor
	local comps: { [string]: any } = {
		Fuselage = Kit.comp(nil, 0, 8, 30, { 0, 0, 0 }),
		ForwardFuselage = Kit.comp("Fuselage", m * 0.08, 7, 26, { 0, 0, (body.noseZ + body.forwardSplitZ) / 2 }),
		AftFuselage = Kit.comp("Fuselage", m * 0.07, 6, 22, { 0, boom.y0, (boom.z0 + boom.z1) / 2 }),
		MainRotor = Kit.comp("Fuselage", m * 0.06, 6, 18, { hub[1], hub[2], hub[3] }),
		HorizontalStab = Kit.comp("AftFuselage", m * 0.005, 6, 18, spec.hstab.rootLE),
		VerticalStab = Kit.comp("AftFuselage", m * 0.01, 6, 18, { 0, spec.vstab.rootLE[2] + spec.vstab.height / 2, spec.vstab.rootLE[3] + spec.vstab.rootChord / 2 }),
	}
	if spec.rotor.tandem then
		local t2 = spec.rotor.tandem[2]
		comps.RearRotor = Kit.comp("AftFuselage", m * 0.05, 6, 18, { 0, t2[1], t2[2] })
	end
	if tr then
		comps.TailRotor = Kit.comp("AftFuselage", m * 0.01, 5, 16, tr.pos)
	end
	local cowl = spec.cowl
	for _, comp in engComps do
		local cx = if comp == "LeftEngine" then -0.35 elseif comp == "RightEngine" then 0.35 else 0
		comps[comp] = Kit.comp("Fuselage", m * 0.08 / nEng, 7, 24, { cx, cowl.y, (cowl.z0 + cowl.z1) / 2 })
	end

	-- gear
	local g = spec.gear
	local units = {}
	local friction
	if g.kind == "skids" then
		-- four contacts on two skid tubes; skids slide, they don't roll
		local strut, wheel = 0.32, 0.08
		local yA = g.y + strut + wheel
		for _, side in { { "Left", -1 }, { "Right", 1 } } do
			local comp = side[1] .. "SkidGear" -- ("Gear" in the name: damage treats it as landing gear)
			comps[comp] = Kit.comp("Fuselage", m * 0.015, 6, 20, { side[2] * g.x, g.y, (g.zf + g.za) / 2 }, { gear = true })
			for _, z in { { "Fwd", g.zf }, { "Aft", g.za } } do
				local u = Kit.gear(side[1] .. "Skid" .. z[1], comp, { side[2] * g.x, yA, z[2] }, { strut = strut, wheel = wheel, travel = 0.12, leg = 0.08, door = false, light = false })
				u.skid = true
				u.brakes = true
				table.insert(units, u)
			end
		end
		friction = { rolling = 0.3, brake = 0.25, lateral = 0.7 }
	else
		local wr = g.wheel or 0.3
		local strut = g.strut or 0.7
		if g.nose then
			comps.NoseGear = Kit.comp("ForwardFuselage", m * 0.01, 6, 18, { g.nose[1], g.nose[2] - strut / 2, g.nose[3] }, { gear = true })
			table.insert(units, Kit.gear("NoseGear", "NoseGear", g.nose, { nose = true, strut = strut, wheel = wr * 0.85, travel = 0.2, steerDeg = 60, door = false, wheels = 2, wheelSpacing = wr * 1.1 }))
		end
		if g.tail then
			comps.TailGear = Kit.comp("AftFuselage", m * 0.005, 6, 18, { g.tail[1], g.tail[2] - strut / 2, g.tail[3] }, { gear = true })
			table.insert(units, Kit.gear("TailGear", "TailGear", g.tail, { nose = true, strut = strut, wheel = wr * 0.7, travel = 0.2, steerDeg = 60, door = false, light = false }))
		end
		for _, side in { { "Left", -1 }, { "Right", 1 } } do
			local comp = side[1] .. "MainGear"
			local pos = { side[2] * g.main[1], g.main[2], g.main[3] }
			comps[comp] = Kit.comp("Fuselage", m * 0.015, 6, 20, { pos[1], pos[2] - strut / 2, pos[3] }, { gear = true })
			-- (g.mainBrace = { x, y }: a strut from the body side out to a wide-set leg)
			local brace = if g.mainBrace then { side[2] * g.mainBrace[1], g.mainBrace[2], pos[3] } else nil
			table.insert(units, Kit.gear(comp, comp, pos, { strut = strut, wheel = wr, travel = 0.25, door = false, wheels = g.mainWheels or 1, wheelSpacing = wr * 1.1, brace = brace }))
		end
		friction = { rolling = 0.03, brake = 0.6, lateral = 0.8 }
	end

	-- hull contact points: the belly, the nose, the boom end, and the rotor tips (a tip
	-- that hits the ground or a building wrecks the rotor)
	local hull = {
		{ 0, -body.radius, body.noseZ * 0.6, "ForwardFuselage" }, { 0, -body.radius, 0, "Fuselage" },
		{ 0, boom.y1 - boom.r1, boom.z1, "AftFuselage" },
		{ 0, -body.radius * 0.3, body.noseZ, "ForwardFuselage" },
	}
	local rotorHubs = { { hub, "MainRotor" } }
	if spec.rotor.tandem then
		local t1, t2 = spec.rotor.tandem[1], spec.rotor.tandem[2]
		rotorHubs = { { { 0, t1[1], t1[2] }, "MainRotor" }, { { 0, t2[1], t2[2] }, "RearRotor" } }
	end
	for _, rh in rotorHubs do
		local h = rh[1]
		for _, d in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
			table.insert(hull, { h[1] + d[1] * R * 0.97, h[2], h[3] + d[2] * R * 0.97, rh[2] })
		end
	end
	if tr then
		table.insert(hull, { tr.pos[1], tr.pos[2] - tr.radius, tr.pos[3], "TailRotor" })
	end

	local hs, vs = spec.hstab, spec.vstab
	local hsArea = hs.span * 2 * (hs.rootChord + hs.tipChord) / 2
	local vsArea = vs.height * (vs.rootChord + vs.tipChord) / 2
	local cruise = spec.cruiseKt or 120

	local cfg: any = {
		id = spec.id,
		displayName = spec.displayName,
		class = spec.class,
		description = spec.description,
		unlocked = true,
		seats = spec.seats,
		difficulty = spec.difficulty or 2,
		minRunwayM = 0,
		handling = spec.handling or "light",
		soundProfile = "helicopter",
		helicopter = {
			rotorRadius = R,
			blades = spec.rotor.blades,
			rotorComponent = "MainRotor",
			tailRotorComponent = if tr then "TailRotor" else "MainRotor",
			coaxial = spec.rotor.coaxial == true,
			tandem = spec.rotor.tandem ~= nil,
			maxTiltDeg = spec.maxTiltDeg or 22,
			maxBankDeg = spec.maxBankDeg or 30,
			rotorSpinUp = 5,
			-- (sized so that every helicopter comes down at about 10 m/s in a straight-down
			-- autorotation, less with some forward speed)
			autorotationCd = 2 * gross * G / (1.225 * math.pi * R * R * 100),
			boomEndZ = boom.z1,
		},
		assist = { easyBankDeg = spec.maxBankDeg or 30, easyPitchUpDeg = 15, easyPitchDownDeg = -(spec.maxTiltDeg or 22), easyPitchRateDeg = 10, easyRollLead = 0.5 },

		mass = m,
		inertia = { roll = rollI, pitch = pitchI, yaw = yawI },
		fuel = fuel,

		vtol = {
			maxDeg = 90, travelTime = 1, hoverClimb = spec.hoverClimb or 6, hoverPitchDeg = spec.hoverPitchDeg or 0,
			rcs = { pitch = pitchI * 3.5, roll = rollI * 3.2, yaw = yawI * 1.8 },
			rcsDamp = { pitch = pitchI * 3.5, roll = rollI * 3.4, yaw = yawI * 2.8 },
		},

		speeds = {
			rotate = 0, v2 = 30, approach = 40, vref = 40, cruise = cruise, vmo = spec.vmoKt or 150,
			flapLimits = { 999 }, gearLimit = 999,
		},

		aero = {
			wingSpan = R * 2,
			wingArea = 1,
			meanChord = 1,
			panels = Kit.heliPanels(
				{ area = hsArea, pos = { 0, hs.rootLE[2], hs.rootLE[3] + hs.rootChord * 0.4 }, aspect = 3.5, clAlpha = 2.5, incidenceDeg = 0, chord = hs.rootChord, downwash = 0.35 },
				-- (the tailplane sits in the rotor's downwash: it steadies, it doesn't fight the cyclic)
				{ area = vsArea, pos = { 0, vs.rootLE[2] + vs.height * 0.45, vs.rootLE[3] + vs.rootChord * 0.5 }, aspect = 1.5, clAlpha = 2.6, chord = vs.rootChord }
			),
			-- (the rotor wash hides the body from straight-up air, so the up/down drag is small)
			bodyDrag = { x = length * height * 0.5, y = length * width * 0.3, z = dragZ },
			bodyDragPos = { 0, 0, 0 },
			gearDragArea = 0,
			extraDamping = { roll = 0.5, pitch = 1, yaw = 1 },
			elevator = { maxDeflection = rad(15), clPerRad = 1.2 },
			aileron = { maxDeflection = rad(10), clPerRad = 0.2 },
			rudder = { maxDeflection = rad(20), clPerRad = 1.0 },
			trim = { maxDeflection = rad(5) },
			flaps = {
				labels = { "UP" },
				deflectionDeg = { 0 }, dCl = { 0 }, dCd = { 0 }, dStallDeg = { 0 }, dCm = { 0 },
				travelTime = 1,
			},
			speedbrake = { dCl = 0, dCd = 0 },
			groundEffect = true,
		},

		engines = engines,

		gear = {
			fixed = true,
			retractTime = 1,
			units = units,
			friction = friction,
		},

		components = comps,
		gearLimits = { sinkDegrade = 3.5, sinkFail = 5.0, sinkDetach = 6.5, sideSpeedFail = 6 },
		gLimit = 3.5,
		hullPoints = hull,

		cameras = spec.cameras,

		geometry = {
			fuselage = body,
			hstab = hs,
			vstab = vs,
			engine = { kind = "turboshaft" },
			heli = {
				rotor = spec.rotor,
				tailRotor = tr,
				boom = boom,
				cowl = cowl,
				skids = if g.kind == "skids" then g else nil,
				stubWings = spec.stubWings,
				nEngines = nEng,
				extras = spec.extras,
			},
			cockpit = spec.cockpit,
			seat = spec.seat,
			livery = spec.livery,
		},
	}
	for k, v in spec.extra or {} do
		cfg[k] = v
	end
	return cfg
end

return HeliKit
