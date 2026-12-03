--!nonstrict
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Assist = require("../../src/shared/Assist")
local FM = require("../../src/shared/FlightModel")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local cruise = cfg.speeds.cruise * U.MPS_PER_KT
local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = 1500, speed = cruise })
local a = Assist.new("assisted")
a.autoTrim = 0.1
local raw = FM.newControls()
raw.throttle, raw.gearDown, raw.flaps = 0.55, false, 1
s.ctl.gearDown = false
for i = 1, 60 * 180 do
	s:prepareEnv()
	Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
	s:frame()
	if i % 300 == 0 then
		local p, b = s:attitude()
		print(string.format("t %4.0f y %6.0f vy %6.2f kt %4.0f p %5.1f b %5.1f trim %.2f mach %.2f", i / 60, s.py, s.vy, s.model.result.ias * U.KTS_PER_MPS, p, b, s.ctl.trim, s.model.result.mach))
	end
end
