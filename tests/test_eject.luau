--!nonstrict
-- Ejecting and jumping out (/): which way out, where the pilot appears, the parachute's
-- fall and steering, and the empty aircraft flying on and crashing (through the same
-- FlightModel and Assist the game runs).
local Sim = require("./SimHarness")
local U = require("../src/shared/Units")
local Assist = require("../src/shared/Assist")
local FM = require("../src/shared/FlightModel")
local Registry = require("../src/shared/AircraftRegistry")
local Eject = require("../src/shared/Eject")

-- Fly `cfg` for 5 s at `alt` (cruise, or a gentle forward hover for a helicopter), then
-- leave it pilotless. Returns the time it hit the ground (nil: still flying after
-- `limit` s) and the largest height change in the first `Eject.P.holdPathS` s.
local function abandon(cfg, alt, limit)
	local heli = cfg.helicopter ~= nil
	local spd = if heli then 30 else cfg.speeds.cruise * U.MPS_PER_KT * 0.9
	local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = alt, speed = spd, nozzle = if heli then 1 else 0 })
	s.ctl.gearDown = false
	local a = Assist.new("easy")
	a.autoTrim = 0.1
	local raw = FM.newControls()
	raw.throttle, raw.gearDown, raw.flaps = if heli then 0.5 else 0.55, false, 1
	raw.nozzle = if heli then 1 else 0
	for _ = 1, 300 do
		s:prepareEnv()
		Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
		s:frame()
	end
	local y0, thr0 = s.py, raw.throttle
	local t, dev = 0, 0
	while t < limit do
		local c = Eject.pilotless(t, thr0, false)
		raw.pitch, raw.roll, raw.yaw, raw.throttle = c.pitch, c.roll, c.yaw, c.throttle
		if not c.hold and a.mode ~= "simulation" then
			a.mode = "simulation"
			raw.trim = a.autoTrim
		end
		s:prepareEnv()
		Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
		s:frame()
		t += 1 / 60
		assert(s:isFinite(), "the simulation blew up")
		if t < Eject.P.holdPathS then
			dev = math.max(dev, math.abs(s.py - y0))
		end
		if s.py <= s.groundY + s.hullFloor + 0.5 or s.model.damage.destroyed then
			return t, dev
		end
	end
	return nil, dev
end

return { name = "Eject and parachute", run = function(T)
	T.test("fighters and jets with a bubble canopy eject on a seat; airliners, light aircraft and helicopters jump out a door", function()
		T.check(Eject.kind(Registry.get("starlancef4")) == "seat")
		T.check(Eject.kind(Registry.get("gyrfalconf2")) == "seat")
		T.check(Eject.kind(Registry.get("meridian200")) == "door")
		T.check(Eject.kind(Registry.get("celestia800")) == "door")
		T.check(Eject.kind(Registry.get("wren172")) == "door")
		for _, id in Registry.helicopters do
			T.check(Eject.kind(Registry.get(id)) == "door", id .. " is a helicopter: out of the door")
		end
	end)

	for _, id in Registry.order do
		local cfg = Registry.get(id)
		T.test(cfg.displayName .. ": the pilot appears outside the aircraft and is pushed clear", function()
			local kind = Eject.kind(cfg)
			local pos, kick = Eject.exitPoint(cfg, kind, false)
			local g = cfg.geometry and cfg.geometry.fuselage
			local hw = (g and (g.halfWidth or g.radius)) or 1
			for _, v in pos do
				T.check(v == v and math.abs(v) < 200, "finite")
			end
			if kind == "seat" then
				local c = g.canopy
				T.check(pos[2] > c.y + c.height, string.format("above the canopy: %.2f vs %.2f", pos[2], c.y + c.height))
				T.check(kick[2] >= 15, "the seat fires up")
			else
				T.check(pos[1] < -hw - 0.5, string.format("outside the left side: x %.2f, half width %.2f", pos[1], hw))
				T.check(kick[1] < 0, "pushed out to the left")
			end
			local gp, gk = Eject.exitPoint(cfg, kind, true)
			T.check(gp[1] < -hw - 0.5 and gk[1] == 0 and gk[2] == 0 and gk[3] == 0, "on the ground: beside it, no push")
			T.check(Eject.restHeight(cfg) > 0, "rest height")
		end)
	end

	T.test("on the ground (low and slow) you step out; in the air you need the parachute", function()
		T.check(Eject.onGround(1, 0))
		T.check(Eject.onGround(3, 15))
		T.check(not Eject.onGround(3, 40), "rolling fast on the runway: parachute")
		T.check(not Eject.onGround(50, 5), "hovering 50 m up: parachute")
	end)

	T.test("the parachute opens only when the jumper asks, once clear of the aircraft: never by itself", function()
		T.check(not Eject.shouldOpen("seat", 0.5, true), "too soon")
		T.check(Eject.shouldOpen("seat", 1.1, true), "asked, clear of the aircraft: open")
		T.check(not Eject.shouldOpen("door", 1.1, true), "a jumper falls a little longer than a seat")
		T.check(Eject.shouldOpen("door", 1.6, true))
		for _, t in { 2, 10, 60, 600 } do
			T.check(not Eject.shouldOpen("door", t, false), "not asked: stays packed")
			T.check(not Eject.shouldOpen("seat", t, false), "not asked: stays packed (seat)")
		end
	end)

	T.test("the altimeter warns lower down, and landing too fast (or in free fall) is fatal", function()
		T.check(Eject.altitudeWarning(3000) == "ok")
		T.check(Eject.altitudeWarning(800) == "warn")
		T.check(Eject.altitudeWarning(200) == "pull")
		T.check(Eject.landing(Eject.P.canopyTerminalMps, 1) == "safe", "under a full canopy")
		T.check(Eject.landing(10, 1) == "hard", "a bump")
		T.check(Eject.landing(Eject.P.freefallTerminalMps, 0) == "fatal", "free fall into the ground")
		T.check(Eject.landing(30, 0.6) == "fatal", "opened far too late")
		T.check(Eject.landing(3, 0) == "hard", "stepping off something low without opening")
		T.check(Eject.message("door", false):find("won't open by itself") ~= nil)
	end)

	T.test("the parachute fills over a moment", function()
		T.check(Eject.openFraction(nil) == 0 and Eject.openFraction(0) == 0)
		T.check(Eject.openFraction(Eject.P.deployS) == 1 and Eject.openFraction(Eject.P.deployS / 2) > 0.3)
	end)

	-- point-mass fall with the game's gravity (applied by the engine) plus Eject.accel
	local function fall(vx, vy, vz, openAt, seconds, mx, mz)
		local t, maxA = 0, 0
		local dt = 1 / 60
		while t < seconds do
			local open = Eject.openFraction(if t >= openAt then t - openAt else nil)
			local ax, ay, az = Eject.accel(vx, vy, vz, open, mx or 0, mz or 0)
			maxA = math.max(maxA, math.sqrt(ax * ax + ay * ay + az * az))
			vx += ax * dt
			vy += (ay - U.G) * dt
			vz += az * dt
			t += dt
		end
		return vx, vy, vz, maxA
	end

	T.test("free fall settles near 55 m/s; under the canopy about 5.5 m/s down", function()
		local _, vy = fall(0, 0, 0, math.huge, 40)
		T.near(-vy, Eject.P.freefallTerminalMps, 2, "free fall")
		local _, vy2 = fall(0, -50, 0, 0, 30)
		T.near(-vy2, Eject.P.canopyTerminalMps, 0.3, "canopy")
	end)

	T.test("out of a jet at 250 m/s: the throw bleeds off and the opening shock stays under 4 g", function()
		local vx, vy, vz, maxA = fall(250, 0, 0, 2, 40)
		T.check(maxA <= Eject.P.maxDecelG * U.G + 1e-6, string.format("peak %.1f m/s^2", maxA))
		T.check(math.abs(vx) < 1 and math.abs(vz) < 1, string.format("drifting to a stop: %.1f", vx))
		T.near(-vy, Eject.P.canopyTerminalMps, 0.5, "then sinking under the canopy")
	end)

	T.test("W A S D steers the canopy at the glide speed", function()
		local vx, _, vz = fall(0, -6, 0, 0, 20, 0, -1)
		T.near(vz, -Eject.P.glideMps, 1.5, "gliding north")
		T.check(math.abs(vx) < 0.1)
	end)

	T.test("the empty aircraft: on the ground it brakes, in the air it holds course, then throttles back and spirals", function()
		local g = Eject.pilotless(10, 0.8, true)
		T.check(g.throttle == 0 and g.brake == 1)
		local a = Eject.pilotless(1, 0.8, false)
		T.check(a.hold and a.throttle == 0.8 and a.pitch == 0 and a.roll == 0, "holding the path")
		local b = Eject.pilotless(Eject.P.holdPathS + Eject.P.throttleCutS + 1, 0.8, false)
		T.check(not b.hold and b.throttle == 0 and b.roll < 0 and b.pitch < 0, "hands off, wing down")
		local c = Eject.pilotless(200, 0.8, false)
		T.near(c.roll, -Eject.P.spiralRollMax, 1e-9)
	end)

	-- every aircraft, abandoned at 1,500 m, comes down within two and a half minutes; a
	-- few big and small ones from 9,000 m within four
	for _, id in Registry.order do
		local cfg = Registry.get(id)
		T.test(cfg.displayName .. ": left empty at 1,500 m it flies on, then crashes", function()
			local hit, dev = abandon(cfg, 1500, 150)
			T.check(hit ~= nil, "still flying after 150 s")
			T.check(hit > Eject.P.holdPathS, "not straight away")
			T.check(dev < 30, string.format("kept its path for the first seconds (%.1f m)", dev))
		end)
	end
	for _, id in { "celestia800", "meridian200", "sunglider", "starlancef4", "titant8" } do
		local cfg = Registry.get(id)
		T.test(cfg.displayName .. ": left empty at 9,000 m it comes down within 4 minutes", function()
			local hit = abandon(cfg, 9000, 240)
			T.check(hit ~= nil, "still flying after 240 s")
		end)
	end
end }
