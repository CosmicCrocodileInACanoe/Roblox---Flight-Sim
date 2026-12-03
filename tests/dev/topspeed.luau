--!nonstrict
-- Dev helper: top speed at full power at a few heights. Usage: luau tests/dev/topspeed.luau  (ids in tests/generated/only.luau)
local Sim = require("../SimHarness")
local U = require("../../src/shared/Units")
local Assist = require("../../src/shared/Assist")
local FM = require("../../src/shared/FlightModel")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local function fullPower(cfg, alt, seconds)
	local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = alt, speed = cfg.speeds.cruise * U.MPS_PER_KT / math.sqrt(U.densityRatio(alt)) })
	local a = Assist.new("assisted")
	a.autoTrim = 0.1
	local raw = FM.newControls()
	raw.throttle, raw.gearDown, raw.flaps = 1, false, 1
	for _ = 1, 60 * seconds do
		s:prepareEnv()
		local p = s:attitude()
		local tgt = math.clamp((alt - s.py) * 0.02 - s.vy * 0.3, -5, 12)
		raw.pitch = math.clamp((tgt - p) * 0.15, -1, 1)
		Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
		s:frame()
	end
	return s
end
for _, id in only do
	local cfg = Registry.get(id)
	for _, alt in { 300, 6000, 11000 } do
		local s = fullPower(cfg, alt, 240)
		local r = s.model.result
		print(string.format("%-14s alt %5d  Mach %.2f  TAS %4.0f kt  IAS %4.0f kt  fuel %5.0f  y %.0f", id, alt, r.mach, r.tas * U.KTS_PER_MPS, r.ias * U.KTS_PER_MPS, s.model.fuel, s.py))
	end
end
