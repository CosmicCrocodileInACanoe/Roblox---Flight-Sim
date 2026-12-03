--!nonstrict
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Assist = require("../../src/shared/Assist")
local FM = require("../../src/shared/FlightModel")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local alt = tonumber((...)) or 11000
local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = alt, speed = cfg.speeds.cruise * U.MPS_PER_KT / math.sqrt(U.densityRatio(alt)) })
local a = Assist.new("assisted")
a.autoTrim = 0.1
local raw = FM.newControls()
raw.throttle, raw.gearDown, raw.flaps = 1, false, 1
for i = 1, 60 * 240 do
	s:prepareEnv()
	local p = s:attitude()
	local tgt = math.clamp((alt - s.py) * 0.02 - s.vy * 0.3, -5, 12)
	raw.pitch = math.clamp((tgt - p) * 0.15, -1, 1)
	Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
	s:frame()
	if i % 300 == 0 or (i > 300 and i < 560 and i % 10 == 0) then
		local p2, b = s:attitude()
		print(string.format("t %4.0f y %6.0f vy %6.1f mach %.2f p %5.1f b %6.1f alpha %.1f stall %s q %.0f wx %.2f pitch %.2f trim %.2f", i/60, s.py, s.vy, s.model.result.mach, p2, b, math.deg(s.model.result.wingAlpha or 0), tostring(s.model.result.stall), s.model.result.q or 0, s.env.wx, s.ctl.pitch, s.ctl.trim))
	end
end
