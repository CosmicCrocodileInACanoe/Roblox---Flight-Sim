--!nonstrict
-- Top speeds of the fast aircraft: each record-breaker reaches its advertised speed at full
-- power, stays controllable doing it low down, and never trips the server's speed check.
local Sim = require("./SimHarness")
local U = require("../src/shared/Units")
local Assist = require("../src/shared/Assist")
local FM = require("../src/shared/FlightModel")
local Registry = require("../src/shared/AircraftRegistry")
local GameConfig = require("../src/shared/GameConfig")

-- Full power, holding height with gentle stick.
local function fullPower(cfg, alt, seconds)
	local s = Sim.new(cfg, { enginesRunning = true, flaps = 1, gearDown = false, y = alt, speed = cfg.speeds.cruise * U.MPS_PER_KT / math.sqrt(U.densityRatio(alt)) })
	local a = Assist.new("assisted")
	a.autoTrim = 0.1
	local raw = FM.newControls()
	raw.throttle, raw.gearDown, raw.flaps = 1, false, 1
	local minY, maxY = alt, alt
	for _ = 1, 60 * seconds do
		s:prepareEnv()
		local p = s:attitude()
		local tgt = math.clamp((alt - s.py) * 0.02 - s.vy * 0.3, -5, 12)
		raw.pitch = math.clamp((tgt - p) * 0.15, -1, 1)
		Assist.apply(a, raw, s.ctl, s.env, s.model, 1 / 60)
		s:frame()
		if s.time > 20 then
			minY, maxY = math.min(minY, s.py), math.max(maxY, s.py)
		end
	end
	return s, minY, maxY
end

-- id, { Mach range at 11 km }, highest Mach allowed at 300 m (it must not go
-- dangerously fast down low, where the air is thick)
local FAST = {
	{ "starlancef4", { 2.0, 2.5 }, 1.3 },
	{ "gyrfalconf2", { 2.3, 2.8 }, 1.3 },
	{ "stormcresti25", { 2.6, 3.1 }, 1.3 },
	{ "wraiths5", { 1.8, 2.3 }, 1.3 },
	{ "nightstreakr3", { 3.1, 3.6 }, 1.3 },
	{ "whitecrestxb", { 3.0, 3.5 }, 1.3 },
	{ "cometxr", { 3.0, 3.6 }, 1.6 },
	{ "crosswindx9", { 1.5, 1.9 }, 1.3 },
	{ "hushdartx", { 1.4, 1.7 }, 1.3 },
	{ "sonicjet55", { 1.6, 2.0 }, 1.3 },
}

return { name = "Top speeds", run = function(T)
	for _, row in FAST do
		local id, range, lowMax = row[1], row[2], row[3]
		local cfg = Registry.get(id)
		T.test(`{cfg.displayName}: reaches Mach {range[1]} to {range[2]} high up, within the server limit`, function()
			local s, minY, maxY = fullPower(cfg, 11000, 240)
			local mach = s.model.result.mach
			T.check(s:isFinite())
			T.between(mach, range[1], range[2], "Mach at 11 km")
			T.check(maxY - minY < 600, string.format("height wandered %.0f m", maxY - minY))
			-- the server resets anything faster than its limit; leave room for a tailwind
			local v = math.sqrt(s.vx * s.vx + s.vy * s.vy + s.vz * s.vz)
			T.check(v + 31 < GameConfig.limits.maxSpeed * 0.9, string.format("%.0f m/s vs the server limit %.0f", v, GameConfig.limits.maxSpeed))
		end)
		T.test(`{cfg.displayName}: flat out near the ground stays steady below Mach {lowMax}`, function()
			local s, minY, maxY = fullPower(cfg, 300, 180)
			T.check(s:isFinite())
			T.check(s.model.result.mach < lowMax, string.format("Mach %.2f at 300 m", s.model.result.mach))
			T.check(minY > 150 and maxY - minY < 300, string.format("height %.0f..%.0f m", minY, maxY))
			for cname, c in s.model.damage.components do
				T.check(c.state == "normal", cname .. " " .. c.state)
			end
		end)
	end

	T.test("Comet XR: the rocket pushes the same at any height and burns fuel fast", function()
		local cfg = Registry.get("cometxr")
		local s = fullPower(cfg, 11000, 60)
		local e = s.model.engines[1]
		T.check(e.thrust > cfg.engines[1].maxThrust * 0.95, string.format("thrust %.0f N high up", e.thrust))
		T.check(e.afterburner > 0.9, "flame lit at full power")
		local used = cfg.fuel.initial - s.model.fuel
		T.check(used > 400, string.format("burned %.0f kg in a minute", used))
	end)

	T.test("Redline: the fastest propeller plane, about 450 kt", function()
		local cfg = Registry.get("redline")
		local s = fullPower(cfg, 300, 180)
		local kt = s.model.result.ias * U.KTS_PER_MPS
		T.between(kt, 420, 480, "kt at 300 m")
		for _, id in Registry.order do
			local other = Registry.get(id)
			local prop = other.geometry.engine.kind == "piston" or other.geometry.engine.kind == "turboprop" or other.geometry.engine.kind == "tiltrotor"
			if prop and id ~= "redline" then
				T.check(other.speeds.vmo < cfg.speeds.vmo, id .. " is not faster")
			end
		end
	end)

	T.test("Sunglider: slow, gentle and never runs dry", function()
		local cfg = Registry.get("sunglider")
		local s = fullPower(cfg, 1000, 120)
		local kt = s.model.result.ias * U.KTS_PER_MPS
		T.between(kt, 60, 120, "top speed kt")
		T.check(kt < cfg.speeds.vmo, "stays under its speed limit")
		T.check(cfg.fuel.initial - s.model.fuel < 1, "barely touches its battery")
		T.check(cfg.aero.wingSpan > 70, "wider than a jumbo")
	end)
end }
