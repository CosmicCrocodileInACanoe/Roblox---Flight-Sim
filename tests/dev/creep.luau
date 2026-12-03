--!nonstrict
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local s = Sim.new(cfg, { enginesRunning = true, y = Sim.restHeight(cfg) })
s:settleOnGround()
s.ctl.throttle, s.ctl.brake, s.ctl.parkingBrake = 0, 0, false
for i = 1, 60 * 60 do
	s:prepareEnv()
	s:frame()
	if i % 600 == 0 then
		local t = 0
		for _, e in s.model.engines do t += e.thrust end
		local L = {} for _, g in s.model.gears do table.insert(L, string.format("%s %.0f %s", g.cfg.name, g.load or -1, tostring(g.onGround))) end print(i/60, s:groundSpeed() * U.KTS_PER_MPS, "thrust", t, table.concat(L, " "), "vz", s.vz, "vx", s.vx)
	end
end
