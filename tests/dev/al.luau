--!nonstrict
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local AP = require("../../src/shared/Autopilot")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local RUNWAY = { id = "TEST 36", x = 0, z = 0, heading = 0, surfaceY = 0, lengthM = 2600 }
local spd = math.min(cfg.speeds.cruise, 250) * 0.8 * U.MPS_PER_KT
local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, x = 2000, y = 700, z = 14000, headingDeg = 320, speed = spd })
s.ctl.gearDown = false
local ap = AP.newLand(cfg, RUNWAY, 0.2)
for i = 1, 60 * 900 do
	s:prepareEnv()
	local _, _, hdg = s:attitude()
	AP.step(ap, s.ctl, { x = s.px, y = s.py, z = s.pz, vx = s.vx, vy = s.vy, vz = s.vz, heading = hdg }, s.env, s.model, 1 / 60)
	s:frame()
	if i % 600 == 0 or (i > 60*140 and i < 60*156 and i % 20 == 0) then
		print(string.format("t %4.0f %s x %6.0f y %5.0f z %6.0f kt %4.0f gs %.1f thr %.2f fuel %.0f n1 %.0f thrust %.0f vy %.1f p %.1f b %.1f", i / 60, ap.phase, s.px, s.py, s.pz, s.model.result.ias * U.KTS_PER_MPS, s:groundSpeed(), s.ctl.throttle, s.model.fuel, s.model.engines[1].n1, s.model.engines[1].thrust, s.vy, (s:attitude()), select(2, s:attitude())))
	end
	if ap.done then print("done", i / 60) break end
	if i == 60 * 160 then for n, c in s.model.damage.components do if c.state ~= "normal" then print(n, c.state) end end; local p, b = s:attitude(); print("pitch", p, "bank", b); for _, g in s.model.gears do print(g.cfg.name, g.onGround, g.compression) end end
end
