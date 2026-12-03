--!nonstrict
-- Dev helper: run the suites listed in tests/generated/only_suites.luau (see suites.sh).
local T, passed, failed = {}, 0, 0
function T.test(name, fn)
	local ok, err = pcall(fn)
	if ok then passed += 1 else failed += 1; print("  FAIL " .. name .. "\n       " .. tostring(err)) end
end
function T.check(c, m) if not c then error(m or "check failed", 2) end end
function T.near(a, b, tol, m) if math.abs(a - b) > tol then error(string.format("%s: expected %.4f ~= %.4f (tol %.4f)", m or "near", a, b, tol), 2) end end
function T.between(x, lo, hi, m) if not (x >= lo and x <= hi) then error(string.format("%s: %.4f not in [%.4f, %.4f]", m or "between", x, lo, hi), 2) end end
for _, s in require("../generated/only_suites") do
	print("== " .. s.name)
	s.run(T)
end
print(string.format("%d passed, %d failed", passed, failed))
