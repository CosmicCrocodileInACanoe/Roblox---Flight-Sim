--!nonstrict
-- Sky darkening with altitude (HighSky.luau): the curve, the dome layout and opacity,
-- the thinning haze and the star field.
local HighSky = require("../src/shared/HighSky")
local Units = require("../src/shared/Units")

local function ft(x)
	return x / Units.FT_PER_M
end

return { name = "High-altitude sky", run = function(T)
	T.test("sky is untouched near the ground and darkest at the edge of space", function()
		T.check(HighSky.darkness(0) == 0, "sea level")
		T.check(HighSky.darkness(ft(5000)) == 0, "5,000 ft")
		T.near(HighSky.darkness(ft(70000)), 1, 1e-9, "70,000 ft")
		T.near(HighSky.darkness(ft(200000)), 1, 1e-9, "very high")
	end)

	T.test("darkening is visible at normal cruise and only grows with height", function()
		T.between(HighSky.darkness(ft(20000)), 0.05, 0.2, "20,000 ft")
		T.between(HighSky.darkness(ft(36000)), 0.4, 0.6, "36,000 ft cruise")
		T.between(HighSky.darkness(ft(50000)), 0.75, 0.95, "50,000 ft")
		local last = -1
		for a = 0, 25000, 100 do
			local d = HighSky.darkness(a)
			T.check(d >= last, "monotonic at " .. a)
			last = d
		end
	end)

	T.test("thin air clears the haze but keeps some density", function()
		local d0, h0 = HighSky.atmosphere(0.1, 0.8, 0)
		T.near(d0, 0.1, 1e-9)
		T.near(h0, 0.8, 1e-9)
		local d1, h1 = HighSky.atmosphere(0.1, 0.8, 1)
		T.between(d1, 0.005, 0.03, "density up high")
		T.near(h1, 0, 1e-9, "no haze up high")
	end)

	T.test("no dome at night or on the ground", function()
		T.check(HighSky.panelAlpha(0, 1, 60, 90) == 0, "ground")
		T.check(HighSky.panelAlpha(1, 0, 60, 90) == 0, "night")
		T.check(HighSky.dayness(-0.3) == 0, "sun well below horizon")
		T.near(HighSky.dayness(0.5), 1, 1e-9, "sun up")
		T.check(HighSky.starAlpha(1, 0) == 0, "own stars hidden at night")
	end)

	T.test("dome is darker overhead than at the horizon, and clear around the sun", function()
		local low = HighSky.panelAlpha(1, 1, 5, 90)
		local top = HighSky.panelAlpha(1, 1, 85, 90)
		T.check(top > low, "overhead darker")
		T.between(top, 0.9, 0.97, "nearly black overhead")
		T.between(low, 0.3, 0.5, "light band at the horizon")
		T.check(HighSky.panelAlpha(1, 1, 60, 3) == 0, "sun shows through")
		T.check(HighSky.panelAlpha(1, 1, 60, 20) < top, "glow near the sun")
		local c1, c2 = HighSky.panelColor(5), HighSky.panelColor(85)
		T.check(c2[3] < c1[3], "colour goes from blue to black")
	end)

	T.test("stars only come out when the sky is properly dark", function()
		T.check(HighSky.starAlpha(HighSky.darkness(ft(36000)), 1) == 0, "none at cruise")
		T.near(HighSky.starAlpha(HighSky.darkness(ft(70000)), 1), 1, 1e-9, "full at 70,000 ft")
		local s = HighSky.stars(160)
		T.check(#s == 160)
		for _, v in s do
			T.near(v[1] * v[1] + v[2] * v[2] + v[3] * v[3], 1, 1e-6, "unit direction")
			T.check(v[2] > 0.1, "above the horizon")
			T.between(v[4], 0.4, 1, "brightness")
		end
		T.check(HighSky.stars(5)[3][1] == HighSky.stars(5)[3][1], "deterministic")
	end)

	T.test("dome panels fit Roblox part limits and cover the sky without gaps", function()
		local cells = HighSky.cells()
		T.between(#cells, 100, 300, "panel count")
		local R = HighSky.DOME_RADIUS
		local caps = 0
		for _, c in cells do
			T.check(c.width > 0 and c.width <= 2048 and c.height > 0 and c.height <= 2048, "size within 2048 studs")
			if c.cap then
				caps += 1
			else
				T.between(c.elev, HighSky.HORIZON_DEG, HighSky.TOP_DEG, "band elevation")
			end
		end
		T.check(caps == 1, "one cap")
		-- Every direction above the dome's base is within half a panel of some panel centre.
		for elev = HighSky.HORIZON_DEG + 0.5, 89.5, 3 do
			for az = 0, 359, 7 do
				local x, y, z = HighSky.direction(elev, az)
				local covered = false
				for _, c in cells do
					local cx, cy, cz = HighSky.direction(c.elev, c.az)
					local dot = x * cx + y * cy + z * cz
					if dot > 0 then
						-- project onto the panel's plane (tangent at its centre)
						local px, py, pz = x / dot - cx, y / dot - cy, z / dot - cz
						-- panel axes: right = horizontal tangent, up = the rest
						local rx, rz = math.cos(math.rad(c.az)), math.sin(math.rad(c.az))
						local u = (px * rx + pz * rz) * R
						local vx, vy, vz = px - rx * (u / R), py, pz - rz * (u / R)
						local v = math.sqrt(vx * vx + vy * vy + vz * vz) * R
						if c.cap then
							u = x / dot * R
							v = z / dot * R
						end
						if math.abs(u) <= c.width / 2 and math.abs(v) <= c.height / 2 then
							covered = true
							break
						end
					end
				end
				T.check(covered, string.format("gap at elev %.1f az %d", elev, az))
			end
		end
	end)

	T.test("direction: azimuth 0 is forward (-Z), elevation 90 is straight up", function()
		local x, y, z = HighSky.direction(0, 0)
		T.near(z, -1, 1e-9)
		x, y, z = HighSky.direction(90, 123)
		T.near(y, 1, 1e-9)
		local _ = x
	end)
end }
