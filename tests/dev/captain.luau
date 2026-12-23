--!nonstrict
-- Dev helper: passenger flights. tests/generated/only_captain.luau returns { {id, from, to, spawn?}, ... }
local CS = require("../CaptainSim")
local Registry = require("../../src/shared/AircraftRegistry")
for _, j in require("../generated/captain_jobs") do
	local cfg = Registry.get(j[1])
	local opts = { from = j[2], to = j[3], spawn = j[4], seconds = 2400 }
	if j.trace then
		opts.onFrame = function(s, c, t)
			if math.floor(t * 60) % (60 * (j.every or 10)) == 0 then
				local p, b = s:attitude()
				local bf, cr = 0, 0
				if c.strip then
					bf, cr = require("../../src/shared/Autopilot").stripCoords(c.strip, s.px, s.pz)
				end
				print(string.format("%4.0f %-8s %-10s y %5.0f gnd %5.0f floor %5.0f kt %4.0f p %.1f b %.0f thr %.2f vy %.1f d %.1f before %.0f cross %.0f %s", t, c.phase, c.ap and c.ap.phase or "", s.py, s.groundY, c.floor, s.model.result.ias * 1.944, p, b, s.ctl.throttle, s.vy, math.sqrt((s.px - c.strips[1].x) ^ 2 + (s.pz - c.strips[1].z) ^ 2) / 1000, bf, cr, c.message))
			end
		end
	end
	local t0 = os.clock()
	local ok, out = pcall(CS.fly, cfg, opts)
	if not ok then
		print("ERR", j[1], j[2], j[3], out)
	else
		local p = CS.problem(cfg, opts, out)
		print(string.format("%s %-14s %s-%s %4.0f s  clear %4.0f  bank %2.0f  td %s fpm  cpu %.1f  %s", if p then "BAD" else "ok ", j[1], j[2], j[3], out.time, out.minClear, out.maxBank, tostring(out.touchdown and math.floor(out.touchdown)), os.clock() - t0, p or ""))
	end
end
