--!nonstrict
local Sim = require("../SimHarness")
local Assist = require("../../src/shared/Assist")
local FM = require("../../src/shared/FlightModel")
local Engine = require("../../src/shared/Engine")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local s = Sim.new(cfg, { enginesRunning = true, y = 400, speed = 0 })
local a = Assist.new("easy")
local raw = FM.newControls()
raw.throttle, raw.nozzle = 0.5, 1
for i = 1, 60 * 90 do
	local t = i / 60
	if i == 60 * 5 then for _, e in s.model.engines do Engine.fail(e, false) end end
	if only[2] and t > 10 then raw.pitch = -0.6 end
	s:prepareEnv()
	Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
	s:frame()
	if i % 120 == 0 then
		local p, b, h = s:attitude()
		print(string.format("t %4.0f y %6.1f vy %6.2f p %5.1f rpm %3.0f gs %5.1f thr %.2f gnd %s", t, s.py, s.vy, p, s.model.result.rotorRpm, s:groundSpeed(), s.ctl.throttle, tostring(s.model.result.onGround)))
	end
end
for n, c in s.model.damage.components do if c.state ~= "normal" then print("DAMAGE", n, c.state) end end
