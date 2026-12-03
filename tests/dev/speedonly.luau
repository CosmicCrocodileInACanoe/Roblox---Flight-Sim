--!nonstrict
local T = {}
local p, f = 0, 0
function T.test(n, fn) local ok, e = pcall(fn) if ok then p += 1 else f += 1 print("FAIL " .. n .. " " .. tostring(e)) end end
function T.check(c, m) if not c then error(m or "check failed", 2) end end
function T.between(x, lo, hi, m) if not (x >= lo and x <= hi) then error(string.format("%s: %.4f not in [%.4f, %.4f]", m or "between", x, lo, hi), 2) end end
require("../test_speed").run(T)
print(p, "passed", f, "failed")
