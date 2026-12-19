--!nonstrict
-- Dev helper: trace the fleet test's water take-off for one aircraft (id in tests/generated/only.luau)
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Registry = require("../../src/shared/AircraftRegistry")
local cfg = Registry.get(require("../generated/only")[1])
local floatY = math.huge
for _, hp in cfg.hullPoints do
	if hp[5] == "float" then floatY = math.min(floatY, hp[2]) end
end
local s = Sim.new(cfg, { enginesRunning = true, flaps = 3, gearDown = false, y = -floatY + 0.05, water = true })
s.ctl.gearDown = false
s.ctl.flaps = 3
for _ = 1, 60 * 8 do s:frame() end
local p0 = s:attitude()
print(string.format("afloat pitch %.2f vy %.3f floats %s wet %s py %.2f", p0, s.vy, tostring(s.model.result.onFloats), tostring(s.model.result.inWater), s.py))
local z0 = s.pz
s.ctl.throttle = 1
for i = 1, 60 * 90 do
	s:prepareEnv()
	local p, b = s:attitude()
	local kts = s.model.result.ias * U.KTS_PER_MPS
	local target = if kts > cfg.speeds.rotate then 8 else 3
	s.ctl.pitch = math.clamp((target - p) * 0.12 - s.env.wx * 1.5, -1, 1)
	s.ctl.roll = math.clamp(-b * 0.05, -1, 1)
	s:frame()
	if i % 120 == 0 then
		print(string.format("t=%.0f dist=%.0f py=%.2f vy=%.2f kt=%.0f p=%.1f floats=%s wet=%s", s.time, math.abs(s.pz - z0), s.py, s.vy, kts, p, tostring(s.model.result.onFloats), tostring(s.model.result.inWater)))
	end
	if not s.model.result.onFloats and s.py > -floatY + 3 then print("LIFT at", math.abs(s.pz - z0)); break end
end
