--!nonstrict
-- Dev helper: lift off, hover, fly forward, turn, stop and land a helicopter, printing
-- the state. Usage: write tests/generated/only.luau = { "id", "mode" } then luau this.
local Sim = require("../SimHarness")
local Assist = require("../../src/shared/Assist")
local FM = require("../../src/shared/FlightModel")
local Registry = require("../../src/shared/AircraftRegistry")
local only = require("../generated/only")
local cfg = Registry.get(only[1])
local s = Sim.new(cfg, { enginesRunning = true })
s:settleOnGround()
local a = Assist.new(only[2] or "easy")
local raw = FM.newControls()
raw.throttle, raw.nozzle = 0, 1
local rest = Sim.restHeight(cfg)
local script = {
	{ 2, function() raw.throttle = 0.9 end },
	{ 10, function() raw.throttle = 0.5 end },
	{ 25, function() raw.pitch = -1 end },
	{ 70, function() raw.roll = 1 end },
	{ 85, function() raw.roll = 0 end },
	{ 100, function() raw.pitch = 0.6 end },
	{ 115, function() raw.pitch = 0 end },
	{ 140, function() raw.throttle = 0.1 end },
}
local si = 1
for i = 1, 60 * 175 do
	local t = i / 60
	while script[si] and t >= script[si][1] do
		script[si][2]()
		si += 1
	end
	s:prepareEnv()
	Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
	s:frame()
	if i % 60 == 0 then
		local p, b, h = s:attitude()
		print(string.format("t %5.0f h %6.1f vy %5.2f p %5.1f b %5.1f hdg %5.1f thr %.2f n1 %4.0f gs %5.1f kt %5.0f gnd %s rpm %.0f", t, s.py - rest, s.vy, p, b, h, s.ctl.throttle, s.model.engines[1].n1, s:groundSpeed(), s.model.result.ias * 1.9438, tostring(s.model.result.onGround), s.model.result.rotorRpm or 0))
	end
end
for n, c in s.model.damage.components do
	if c.state ~= "normal" then print("DAMAGE", n, c.state) end
end
