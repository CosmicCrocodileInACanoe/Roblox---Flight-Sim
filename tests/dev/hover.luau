--!nonstrict
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Assist = require("../../src/shared/Assist")
local FM = require("../../src/shared/FlightModel")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local s = Sim.new(cfg, { enginesRunning = true, flaps = 2, nozzle = 1 })
s:settleOnGround()
local a = Assist.new(only[2] or "easy")
local raw = FM.newControls()
raw.flaps, raw.gearDown, raw.nozzle, raw.throttle = 2, true, 1, 0.85
local rest = Sim.restHeight(cfg)
for i = 1, 60 * 60 do
	local t = i / 60
	if t > 10 then raw.throttle = 0.5 end
	if t > 30 then raw.throttle = 0.0 end
	s:prepareEnv()
	Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
	s:frame()
	if i % 30 == 0 then
		local p, b, h = s:attitude()
		print(string.format("t %5.1f h %6.1f vy %5.2f p %5.1f b %5.1f hdg %5.1f thr %.2f n1 %4.0f vx %5.1f vz %5.1f agl %.1f gnd %s", t, s.py - rest, s.vy, p, b, h, s.ctl.throttle, s.model.engines[1].n1, s.vx, s.vz, s.env.agl, tostring(s.model.result.onGround)))
	end
end
