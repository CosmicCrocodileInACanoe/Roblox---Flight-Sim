--!nonstrict
local Sim = require("../SimHarness")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local s = Sim.new(cfg, { enginesRunning = true, flaps = 2, nozzle = 1 })
s:settleOnGround()
s.ctl.nozzle = 1
s.ctl.throttle = 0.7
for i = 1, 60 * 6 do
	s:prepareEnv()
	s:frame()
	if i % 30 == 0 then
		local r = s.model.result
		print(string.format("t %.1f nozzle %.2f fx %7.0f fy %7.0f fz %7.0f thrust %7.0f vz %.2f gnd %s", i/60, s.model.nozzle, r.fx, r.fy, r.fz, r.thrust, s.vz, tostring(r.onGround)))
	end
end
