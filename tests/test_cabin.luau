--!nonstrict
-- Riding as a passenger, and the airlines: the seat and the interior around it on every
-- aircraft, the starts and destinations offered, and what each airline paints on the side.
local Registry = require("../src/shared/AircraftRegistry")
local Airlines = require("../src/shared/Airlines")
local Airports = require("../src/shared/Airports")
local CabinLayout = require("../src/shared/CabinLayout")
local Selection = require("../src/shared/Selection")

local function inside(b, p, margin)
	for k = 1, 3 do
		if math.abs(p[k] - b.pos[k]) > b.size[k] / 2 + margin then
			return false
		end
	end
	return true
end

return { name = "Passengers and airlines", run = function(T)
	for _, id in Registry.order do
		local cfg = Registry.get(id)
		local g = cfg.geometry.fuselage
		T.test(cfg.displayName .. ": a passenger seat with a clear view out", function()
			local seat = CabinLayout.seat(cfg)
			local boxes = CabinLayout.interior(cfg, { 200, 40, 40 })
			for k = 1, 3 do
				T.check(seat.eye[k] == seat.eye[k], "finite")
			end
			if not CabinLayout.hasCabin(cfg) then
				T.check(seat.kind == "seat" and #boxes == 0, "sits up front")
				T.near(math.abs(seat.eye[1]), math.abs(cfg.cameras.cockpit[1]), 1e-9, "next to the pilot")
				return
			end
			T.check(seat.kind == "cabin")
			T.check(#boxes > 60 and #boxes <= 800, `{#boxes} blocks`)
			T.check(seat.eye[3] > g.cabinStartZ and seat.eye[3] < g.cabinEndZ, "in the cabin")
			T.check(math.abs(seat.eye[1] - seat.centerX) < (g.halfWidth or g.radius), "inside the hull")
			local lo, hi = math.huge, -math.huge
			for _, b in boxes do
				for k = 1, 3 do
					T.check(b.size[k] > 0 and b.size[k] == b.size[k] and b.pos[k] == b.pos[k], b.kind .. " has a size")
				end
				T.check(math.abs(b.pos[1] - seat.centerX) < g.radius * 1.05, b.kind .. " inside the hull")
				T.check(not inside(b, seat.eye, 0.03), b.kind .. " is not in your face")
				lo, hi = math.min(lo, b.pos[3] - b.size[3] / 2), math.max(hi, b.pos[3] + b.size[3] / 2)
			end
			T.check(lo > g.cabinStartZ - 0.3 and hi < g.cabinEndZ + 0.3, string.format("within the cabin: %.1f to %.1f", lo, hi))
			-- the way it first looks goes out through the window
			local yaw, pitch = math.rad(seat.yaw), math.rad(seat.pitch)
			local dir = { -math.sin(yaw) * math.cos(pitch), math.sin(pitch), -math.cos(yaw) * math.cos(pitch) }
			for step = 1, 60 do
				local d = step * 0.02
				local p = { seat.eye[1] + dir[1] * d, seat.eye[2] + dir[2] * d, seat.eye[3] + dir[3] * d }
				for _, b in boxes do
					T.check(not inside(b, p, 0), `{b.kind} blocks the window`)
				end
			end
		end)
	end

	T.test("a passenger flight always has a destination and never starts at a gate", function()
		for _, airport in Airports.order do
			local dests = Selection.passengerDestinations(airport)
			T.check(#dests > 0 and not table.find(dests, airport), airport)
			for _, id in { "kestrel72", "meridian200", "celestia800", "wren172", "wasph2" } do
				local cfg = Registry.get(id)
				for _, mode in { "airline", "free", "sandbox" } do
					local list = Selection.passengerSpawns(airport, cfg, mode, dests[1])
					T.check(#list > 0, "somewhere to start")
					for _, s in list do
						T.check(s.kind ~= "gate")
						local sp, dest = Selection.resolvePassenger(s.id, airport, cfg, mode, nil)
						T.check(sp.id == s.id, "gets the start asked for")
						T.check(Airports.list[dest] ~= nil)
						if s.kind == "approach" then
							T.check(dest == s.airport, "lands where it is approaching")
						end
					end
					T.check(Selection.resolvePassenger(airport .. "-gate1", airport, cfg, mode, nil).kind ~= "gate")
					T.check(Selection.resolvePassenger({}, airport, cfg, mode, nil).kind ~= "gate", "junk is safe")
				end
			end
		end
	end)

	T.test("airlines: ids are unique, and anything a client sends is safe", function()
		local seen = {}
		for _, a in Airlines.list do
			T.check(not seen[a.id] and a.id ~= Airlines.OWN, a.id)
			seen[a.id] = true
			T.check(#a.title > 0 and #a.title <= 14, a.title)
			T.check(Airlines.sanitize(a.id) == a.id)
		end
		T.check(#Airlines.list >= 8, "plenty to choose from")
		T.check(#Airlines.options == #Airlines.list + 1 and Airlines.options[1] == Airlines.OWN)
		for _, junk in { 5, "nope", {}, true } do
			T.check(Airlines.sanitize(junk) == Airlines.OWN)
		end
		T.check(Airlines.sanitize(nil) == Airlines.OWN)
	end)

	T.test("choosing an airline paints a copy: the aircraft itself keeps its own colours", function()
		for _, id in Registry.order do
			local cfg = Registry.get(id)
			local before = cfg.geometry.livery
			local name, body = before.airline, before.body
			for _, a in Airlines.list do
				local painted = Airlines.apply(cfg, a.id)
				if Airlines.fits(cfg) then
					T.check(painted ~= cfg and painted.geometry.livery.airline == a.title, id)
					T.check(painted.id == cfg.id and painted.aero == cfg.aero, "flies the same")
				else
					T.check(painted == cfg, "fighters keep their own paint")
				end
			end
			T.check(Airlines.apply(cfg, Airlines.OWN) == cfg)
			T.check(cfg.geometry.livery == before and before.airline == name and before.body == body, "untouched")
		end
	end)
end }
