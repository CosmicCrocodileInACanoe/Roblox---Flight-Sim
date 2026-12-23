--!nonstrict
-- The flight camera's views: the eight of them in order, and the wing, tail and belly
-- cameras placed outside the airframe on every aircraft.
local Registry = require("../src/shared/AircraftRegistry")
local CameraViews = require("../src/shared/CameraViews")

return { name = "Camera views", run = function(T)
	T.test("C cycles chase, cockpit, cabin, wing, tail, belly, tower, free and back", function()
		local want = { "chase", "cockpit", "cabin", "wing", "tail", "belly", "tower", "free" }
		T.check(#CameraViews.MODES == #want)
		local m = "chase"
		for i = 1, #want do
			T.check(CameraViews.MODES[i] == want[i], want[i])
			T.check(CameraViews.LABELS[want[i]] ~= nil, "label for " .. want[i])
			m = CameraViews.next(m)
		end
		T.check(m == "chase", "full circle")
		T.check(CameraViews.next("nonsense") == "chase")
		T.check(CameraViews.maxZoom("free") > CameraViews.maxZoom("chase"), "the free camera zooms further out")
	end)

	for _, id in Registry.order do
		local cfg = Registry.get(id)
		T.test(cfg.displayName .. ": wing, tail and belly cameras sit outside the airframe", function()
			local g = cfg.geometry.fuselage
			local hw = g.halfWidth or g.radius
			local R = g.radius or hw
			local wing = CameraViews.mount(cfg, "wing")
			local tail = CameraViews.mount(cfg, "tail")
			local belly = CameraViews.mount(cfg, "belly")
			for _, m in { wing, tail, belly } do
				local d = 0
				for k = 1, 3 do
					T.check(m.pos[k] == m.pos[k] and m.look[k] == m.look[k], "finite")
					d += (m.look[k] - m.pos[k]) ^ 2
				end
				T.check(math.sqrt(d) > 1, "looks somewhere")
			end
			-- wing: beside the left of the fuselage, looking out to the left
			T.check(wing.pos[1] < -hw, string.format("wing camera outside the fuselage: %.2f vs %.2f", wing.pos[1], hw))
			T.check(wing.look[1] < wing.pos[1], "looking outboard")
			-- tail: above the top of the fin (or the body), looking forward
			local vs = cfg.geometry.vstab
			local top = if vs and vs.rootLE then vs.rootLE[2] + vs.height else R
			T.check(tail.pos[2] > top, string.format("above the fin: %.2f vs %.2f", tail.pos[2], top))
			T.check(tail.look[3] < tail.pos[3], "looking forward")
			-- belly: under the fuselage, looking down
			T.check(belly.pos[2] < -R * 0.9, string.format("under the belly: %.2f vs radius %.2f", belly.pos[2], R))
			T.check(belly.look[2] < belly.pos[2], "looking down")
		end)
	end

	T.test("Twinspan 6: wing camera out of the left hull, tail and belly on the crew hull", function()
		local cfg = Registry.get("twinspan6")
		local g = cfg.geometry.fuselage
		local half = g.twin.spacing / 2
		local crewX = (g.twin.crewSide or 1) * half
		local wing = CameraViews.mount(cfg, "wing")
		T.check(wing.pos[1] < -half - (g.halfWidth or g.radius), string.format("outside the left hull: %.2f", wing.pos[1]))
		T.near(CameraViews.mount(cfg, "tail").pos[1], crewX, 1e-9, "tail camera over the crew hull")
		T.near(CameraViews.mount(cfg, "belly").pos[1], crewX, 1e-9, "belly camera under the crew hull")
	end)

	T.test("measured extents win over the config's guess (the game measures the real model)", function()
		local cfg = Registry.get("meridian200")
		local ext = CameraViews.extentsFromConfig(cfg)
		ext.bellyY = -5
		T.near(CameraViews.mount(cfg, "belly", ext).pos[2], -5.35, 1e-9)
	end)
end }
