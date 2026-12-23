--!nonstrict
-- Test runner for the pure (engine-independent) modules. Run from the repo root:
--   luau tests/run.luau
-- These tests do NOT start Roblox. They cover the aerodynamic model, engines, gear,
-- damage, grading, missions, airport geometry, world generation, and a 6-DOF offline
-- simulation of complete flights using the exact FlightModel the game runs.

local T = {}
local passed, failed = 0, 0
local failures = {}

function T.test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
		print("  ok   " .. name)
	else
		failed += 1
		table.insert(failures, name .. ": " .. tostring(err))
		print("  FAIL " .. name .. "\n       " .. tostring(err))
	end
end

function T.check(cond: any, msg: string?)
	if not cond then
		error(msg or "check failed", 2)
	end
end

function T.near(a: number, b: number, tol: number, msg: string?)
	if math.abs(a - b) > tol then
		error(string.format("%s: expected %.4f ~= %.4f (tol %.4f)", msg or "near", a, b, tol), 2)
	end
end

function T.between(x: number, lo: number, hi: number, msg: string?)
	if not (x >= lo and x <= hi) then
		error(string.format("%s: %.4f not in [%.4f, %.4f]", msg or "between", x, lo, hi), 2)
	end
end

local suites = {
	require("./test_aero"),
	require("./test_systems"),
	require("./test_damage"),
	require("./test_crash"),
	require("./test_wreckage"),
	require("./test_evacuation"),
	require("./test_eject"),
	require("./test_skydive"),
	require("./test_boarding"),
	require("./test_cameras"),
	require("./test_softbody"),
	require("./test_world"),
	require("./test_regions"),
	require("./test_flight"),
	require("./test_fleet"),
	require("./test_easy"),
	require("./test_throttle"),
	require("./test_handling"),
	require("./test_vtol"),
	require("./test_helicopters"),
	require("./test_speed"),
	require("./test_controls"),
	require("./test_geometry"),
	require("./test_builder"),
	require("./test_minimap"),
	require("./test_selection"),
	require("./test_detail"),
	require("./test_audio"),
	require("./test_stunts"),
	require("./test_firefighting"),
	require("./test_autopilot"),
	require("./test_captain"),
	require("./test_captain_fleet"),
	require("./test_cabin"),
	require("./test_rescue"),
	require("./test_responders"),
	require("./test_hazards"),
	require("./test_weather"),
	require("./test_crowd"),
	require("./test_highsky"),
	require("./test_hangar"),
	require("./test_rocket"),
}

for _, suite in suites do
	print("\n== " .. suite.name)
	suite.run(T)
end

print(string.format("\n%d passed, %d failed", passed, failed))
if failed > 0 then
	for _, f in failures do
		print(" - " .. f)
	end
	error("tests failed")
end
