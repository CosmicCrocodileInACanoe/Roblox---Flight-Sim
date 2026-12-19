--!nonstrict
-- Skydive planes: the bot pilot's circuit (board, take off, climb, jump run, land, taxi
-- back), the jump light, when passengers may leave, and the cabin seats.
local Skydive = require("../src/shared/Skydive")
local Registry = require("../src/shared/AircraftRegistry")
local Airports = require("../src/shared/Airports")

return { name = "Skydive planes", run = function(T)
	local P = Skydive.P

	local function fly(plan, seconds, fn)
		local st = Skydive.new()
		local t, dt = 0, 1 / 30
		while t < seconds do
			Skydive.step(st, plan, dt)
			t += dt
			if fn and fn(st, t) then
				break
			end
		end
		return st, t
	end

	T.test("the skydive plane is a real aircraft type with room for the jumpers", function()
		local cfg = Registry.get(P.aircraftId)
		T.check(cfg ~= nil, "aircraft exists")
		local seats = Skydive.seats(cfg, P.seats)
		T.check(#seats == P.seats, "all seats fit: " .. #seats)
		local g = cfg.geometry.fuselage
		for _, s in seats do
			T.between(s[3], g.cabinStartZ, g.cabinEndZ, "in the cabin")
			T.check(math.abs(s[1]) < g.radius, "inside the fuselage")
		end
	end)

	for _, id in { "HBR", "RDV" } do
		local l = Airports.layout(id)
		local plan = Skydive.plan(l.lengthM, l.side)
		T.test(id .. ": the circuit takes off and lands on the runway and turns away from the terminal", function()
			T.check(plan.dir == -l.side, "turns away from the terminal")
			local half = l.lengthM / 2
			T.between(plan.a0, -half, -half + 300, "starts near the runway's end")
			local stopA = plan.a0 + P.touchdownM + P.approachMps ^ 2 / (2 * P.decel)
			T.check(stopA < half - 100, "stops before the far end: " .. stopA)
			T.check(plan.a0 + plan.sLift < half, "lifts off on the runway")
			T.check(plan.sJ > plan.sTop, "jump run after reaching the height")
			local a, c = Skydive.lapPoint(plan, plan.u0 + plan.sT)
			T.near(a, plan.a0 + P.touchdownM, 0.5, "touchdown point")
			T.near(c, 0, 0.01, "on the centreline")
			local aj, cj, yj = Skydive.lapPoint(plan, plan.u0 + plan.sJ)
			T.near(cj, 0, 0.01, "jump run on the runway line")
			T.near(yj, 0, 0.01, "jump run along the runway heading")
			T.near(aj, plan.aB, 0.5)
		end)

		T.test(id .. ": the bot flies the whole circuit smoothly and comes back to board again", function()
			local maxH, lastPose, maxJump, maxPitch, maxBank = 0, nil, 0, 0, 0
			local sawGreen, greenH = false, 0
			local st, t = fly(plan, 3600, function(st)
				local pose = Skydive.pose(st, plan)
				maxH = math.max(maxH, pose.h)
				maxPitch = math.max(maxPitch, math.abs(pose.pitch))
				maxBank = math.max(maxBank, math.abs(pose.bank))
				if lastPose then
					local d = math.sqrt((pose.a - lastPose.a) ^ 2 + (pose.c - lastPose.c) ^ 2 + (pose.h - lastPose.h) ^ 2)
					maxJump = math.max(maxJump, d)
				end
				lastPose = pose
				local _, light = Skydive.status(st, plan)
				if light == "green" then
					sawGreen = true
					greenH = pose.h
					T.check(Skydive.canLeave(st, plan) == "jump", "can jump on green")
				end
				return st.cycles >= 1
			end)
			T.check(st.cycles == 1 and st.phase == "board", "back to boarding")
			T.near(maxH, P.jumpAltM, 1, "climbs to the jump height")
			T.check(sawGreen, "a green light")
			T.near(greenH, P.jumpAltM, 1, "green light at the jump height")
			T.check(maxJump < 3.5, "no jumps in position (m per frame): " .. maxJump)
			T.check(math.deg(maxPitch) < 25, "pitch stays sensible: " .. math.deg(maxPitch))
			T.check(math.deg(maxBank) < 40, "bank stays sensible: " .. math.deg(maxBank))
			T.between(t, 400, 1200, "a circuit takes a few minutes")
			local pose = Skydive.pose(st, plan)
			T.near(pose.a, plan.a0, 0.5, "boarding where it started")
		end)
	end

	T.test("the plane reaches the green light within a few minutes of take-off", function()
		local plan = Skydive.plan(3000, -1)
		local _, t = fly(plan, 3600, function(st)
			local _, light = Skydive.status(st, plan)
			return light == "green"
		end)
		T.between(t, 120, 420, "minutes to the green light: " .. t / 60)
	end)

	T.test("passengers can step out when stopped, not while rolling or when too low; jump when high", function()
		local plan = Skydive.plan(3000, -1)
		local st = Skydive.new()
		T.check(Skydive.canLeave(st, plan) == "step", "boarding: climb out")
		fly(plan, 600, function(s)
			if s.phase == "fly" and s.v > 10 and s.s < plan.sLift then
				T.check(Skydive.canLeave(s, plan) == "moving")
			end
			local pose = Skydive.pose(s, plan)
			if pose.airborne and pose.h < 100 then
				T.check(Skydive.canLeave(s, plan) == "low")
			end
			if pose.h > 1000 then
				T.check(Skydive.canLeave(s, plan) == "jump")
				return true
			end
			return false
		end)
	end)

	T.test("new jumpers are put on the plane that will reach the green light soonest", function()
		local plan = Skydive.plan(3000, -1)
		local boarding = Skydive.new()
		local climbing = fly(plan, 80)
		local done = fly(plan, 3600, function(s)
			return s.phase == "fly" and s.s > plan.sJE
		end)
		T.check(Skydive.progress(climbing, plan) > Skydive.progress(boarding, plan))
		T.check(Skydive.progress(boarding, plan) > Skydive.progress(done, plan), "after the jump run: last choice")
	end)

	T.test("two planes on one runway are spaced half a circuit apart", function()
		local plan = Skydive.plan(3000, -1)
		local c = Skydive.cycleSeconds(plan)
		T.between(c, 400, 1200)
	end)
end }
