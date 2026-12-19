--!nonstrict
-- Passengers boarding before departure: who boards, when, and the walk from the bus up
-- the stairs and in.
local Registry = require("../src/shared/AircraftRegistry")
local Boarding = require("../src/shared/Boarding")
local Rescue = require("../src/shared/Rescue")

return { name = "Boarding", run = function(T)
	T.test("on the ground at an airport everyone but the pilot boards; single-seaters, races and air starts don't", function()
		local airliner = Registry.get("meridian200")
		T.check(Boarding.passengers(airliner) == Rescue.passengers(airliner) - 1)
		T.check(Boarding.applies(airliner, "gate", "free"))
		T.check(Boarding.applies(airliner, "runway", "missions"))
		T.check(not Boarding.applies(airliner, "approach", "free"), "on approach they're already aboard")
		T.check(not Boarding.applies(airliner, "air", "free"))
		T.check(not Boarding.applies(airliner, "water", "free"))
		T.check(not Boarding.applies(airliner, "gate", "stunts"), "races start at once")
		T.check(not Boarding.applies(Registry.get("starlancef4"), "gate", "free"), "a single-seat fighter")
		T.check(Boarding.applies(Registry.get("bumble"), "gate", "free"), "a two-seater takes one passenger")
		T.check(Boarding.passengers(Registry.get("bumble")) == 1)
	end)

	T.test("the people drawn stand for every passenger", function()
		for _, n in { 1, 3, 23, 24, 25, 179, 549 } do
			local people = Boarding.people(n)
			local sum = 0
			for _, s in people do
				sum += s
				T.check(s >= 1)
			end
			T.check(sum == n, string.format("%d: %d", n, sum))
			T.check(#people == math.min(n, Boarding.P.maxPeople))
		end
	end)

	T.test("each person walks to the stairs, climbs to the sill and goes in", function()
		for _, h in { 0, 0.3, 1.2, 3.5, 5.5 } do
			local prevOut, prevUp = math.huge, -1
			local sawWalk, sawClimb = false, false
			local trip = Boarding.tripS(h)
			for k = 0, 400 do
				local e = trip * k / 380
				local p = Boarding.at(e, h, 3)
				T.check(p.out <= prevOut + 1e-9, "always heading in")
				T.check(p.up >= prevUp - 1e-9, "never down")
				T.check(p.up <= h + 1e-9, "never above the sill")
				prevOut, prevUp = p.out, p.up
				sawWalk = sawWalk or p.state == "walk"
				sawClimb = sawClimb or p.state == "climb"
				if p.state == "walk" then
					T.check(p.up == 0, "walking on the ground")
				end
				-- on the stairs: their height matches the stairs' slope
				local run = Boarding.stairsRun(h)
				if p.state == "climb" and run > 0 and p.out > 0.6 then
					local stairsUp = h * (1 - (p.out - 0.6) / run)
					T.near(p.up, stairsUp, 0.05, "on the steps")
				end
			end
			T.check(sawWalk and sawClimb, "walks and climbs")
			T.check(Boarding.at(trip + 0.01, h, 3).state == "inside", "aboard at the end")
			T.check(Boarding.at(trip - 0.05, h, 3).state ~= "inside", "not before")
		end
		T.check(Boarding.stairsRun(0.3) == 0, "a light aircraft: no stairs")
		T.check(Boarding.stairsRun(3) > 3, "an airliner: a long flight of stairs")
	end)

	T.test("boarding takes about half a minute, whatever the size of the aircraft", function()
		for _, id in Registry.order do
			local cfg = Registry.get(id)
			local n = Boarding.passengers(cfg)
			if n > 0 then
				local d = Boarding.duration(n, 3)
				T.between(d, 12, 45, cfg.displayName)
			end
		end
	end)

	T.test("a restart boards again: settling and the restart jolt never close the doors", function()
		local P = Boarding.P
		T.check(not Boarding.movedOff(nil, 50, 30), "still held: never")
		T.check(not Boarding.movedOff(0.2, 5, 8), "a jolt just after release doesn't count")
		T.check(not Boarding.movedOff(P.settleS - 0.01, 5, 8), "still settling")
		T.check(not Boarding.movedOff(P.settleS + 1, 0.5, 0.2), "rocking on the gear")
		T.check(not Boarding.movedOff(P.settleS + 1, 3, 0.1), "slid a little and stopped")
		T.check(Boarding.movedOff(P.settleS + 1, 3, 3), "taxiing away: doors close")
		T.check(not Boarding.movedOff(P.settleS + 1, 3, 3, true), "parking brake on (a runway start creeping at idle): still boarding")
		-- every flight on the ground boards, the first or a restart (R) alike: nothing
		-- in applies() depends on earlier flights
		local airliner = Registry.get("meridian200")
		for _ = 1, 3 do
			T.check(Boarding.applies(airliner, "gate", "free"))
		end
	end)

	T.test("messages", function()
		T.check(string.find(Boarding.startMessage(179), "179 passengers are") ~= nil)
		T.check(string.find(Boarding.startMessage(1), "1 passenger is") ~= nil)
		T.check(string.find(Boarding.doneMessage(10, 10), "all 10") ~= nil)
		T.check(string.find(Boarding.doneMessage(4, 10), "4 of 10") ~= nil)
	end)
end }
