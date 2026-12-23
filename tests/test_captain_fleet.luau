--!nonstrict
-- Every aircraft's captain flies a whole passenger flight (see tests/test_captain.luau).
local CS = require("./CaptainSim")
local Registry = require("../src/shared/AircraftRegistry")

local function whole(T, id, opts)
	local cfg = Registry.get(id)
	local out = CS.fly(cfg, opts)
	local p = CS.problem(cfg, opts, out)
	T.check(p == nil, `{cfg.displayName} {opts.from} to {opts.to}: {p}`)
	return out
end

return { name = "Captain: the whole fleet", run = function(T)
	for _, id in Registry.order do
		if id == Registry.stuntAircraftId and not Registry.get(id).unlocked then
			continue
		end
		T.test(Registry.get(id).displayName .. ": flies the whole route from Harbor City to Ridgeview", function()
			local out = whole(T, id, { from = "HBR", to = "RDV" })
			T.check(out.maxBank < 40, string.format("banked %.0f deg", out.maxBank))
			if out.touchdown then
				T.check(out.touchdown > -700, string.format("touchdown %.0f fpm", out.touchdown))
			end
		end)
	end
end }
