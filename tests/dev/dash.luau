--!nonstrict
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Assist = require("../../src/shared/Assist")
local FM = require("../../src/shared/FlightModel")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local alt = tonumber(only[2]) or 300
local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = alt, speed = cfg.speeds.cruise * U.MPS_PER_KT / math.sqrt(U.densityRatio(alt)) })
local a = Assist.new(only[3] or "assisted")
a.autoTrim = 0.1
local raw = FM.newControls()
raw.throttle, raw.gearDown, raw.flaps = 1, false, 1
s.ctl.gearDown = false
for i = 1, 60 * 240 do
	s:prepareEnv()
	local p = s:attitude()
	local tgt = math.clamp((alt - s.py) * 0.02 - s.vy * 0.3, -5, 12)
	raw.pitch = math.clamp((tgt - p) * 0.15, -1, 1)
	Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
	s:frame()
	if i % 300 == 0 then
		local p2, b = s:attitude()
		print(string.format("t %3d y %6.0f vy %6.1f mach %.2f p %5.1f b %5.1f ctlp %.2f trim %.2f alpha %.1f g %.1f", i / 60, s.py, s.vy, s.model.result.mach, p2, b, s.ctl.pitch, s.ctl.trim, math.deg(s.model.result.alpha), s.model.result.gLoad or 0))
	end
	if s.py < 5 then print("CRASH", i/60) break end
end
