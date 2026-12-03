--!nonstrict
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local s = Sim.new(cfg, { enginesRunning = true, flaps = 3 })
s:settleOnGround()
s.ctl.flaps = 3
for _ = 1, 120 do s:frame() end
s.ctl.throttle = 1
for i = 1, 60 * 60 do
	local r = s.model.result
	local p, b, h = s:attitude()
	local kts = r.ias * U.KTS_PER_MPS
	if kts > cfg.speeds.rotate then
		s.ctl.pitch = math.clamp((9 - p) * 0.15 - s.env.wx * 1.5, -1, 1)
	end
	s:frame()
	if i % 60 == 0 then
		print(string.format("t %2d kt %4.0f p %5.1f ctl %.2f alpha %.1f lift %7.0f thrust %7.0f wog %d y %.1f", i/60, kts, p, s.ctl.pitch, math.deg(r.alpha), r.lift, r.thrust, r.wheelsOnGround, s.py))
	end
	if s.py > 30 then break end
end
