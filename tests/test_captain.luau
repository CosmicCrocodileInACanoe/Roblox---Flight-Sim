--!nonstrict
-- The captain (Shared/Captain): whole passenger flights, from the runway (or the water) to
-- parked at the destination, over the real terrain, for every aircraft; and what it does
-- when the passenger presses the Events button.
local CS = require("./CaptainSim")
local Captain = require("../src/shared/Captain")
local Registry = require("../src/shared/AircraftRegistry")
local U = require("../src/shared/Units")

local function whole(T, id, opts)
	local cfg = Registry.get(id)
	local out = CS.fly(cfg, opts)
	local p = CS.problem(cfg, opts, out)
	T.check(p == nil, `{cfg.displayName} {opts.from} to {opts.to}: {p}`)
	return out
end

return { name = "Captain: riding as a passenger", run = function(T)
	-- over the mountains, into the canyon, and up to the summit
	for _, r in { { "meridian200", "RDV", "CYN" }, { "celestia800", "SMT", "JDK" }, { "wren172", "ALP", "SMT" }, { "wasph2", "ALP", "CYN" } } do
		T.test(string.format("%s: %s to %s, clear of the mountains", r[1], r[2], r[3]), function()
			whole(T, r[1], { from = r[2], to = r[3], seconds = 2400 })
		end)
	end

	T.test("a seaplane takes off from the water, an approach start lands straight away", function()
		whole(T, "rainmaker", { from = "HBR", to = "RDV", spawn = "water" })
		local out = whole(T, "kestrel72", { from = "HBR", to = "RDV", spawn = "approach" })
		T.check(out.time < 220, string.format("%.0f s", out.time))
	end)

	T.test("waits while passengers board", function()
		local cfg = Registry.get("meridian200")
		local out = CS.fly(cfg, { from = "HBR", to = "RDV", seconds = 40, onFrame = function(_, cap)
			cap.hold = true
		end })
		T.check(out.captain.phase == "wait", out.captain.phase)
		T.check(out.sim:groundSpeed() < 0.5, "stayed put")
		T.check(out.sim.ctl.parkingBrake, "brake on")
	end)

	-- Events the passenger can set off. The captain flies on.
	local function trigger(id, atS)
		local done = false
		return function(s, _, t)
			if not done and t > atS then
				done = true
				s.model:setFailure(id, true)
			end
		end
	end
	T.test("one engine out: carries on and lands", function()
		for _, id in { "meridian200", "atlas400" } do
			local cfg = Registry.get(id)
			local out = CS.fly(cfg, { from = "HBR", to = "RDV", onFrame = trigger("leftEngine", 100) })
			T.check(out.captain.done, id .. " " .. out.captain.phase)
			T.check(not out.sim.model.damage.destroyed, id .. " in one piece")
			T.check(CS.problem(cfg, { to = "RDV" }, out) == nil or string.find(CS.problem(cfg, { to = "RDV" }, out), "Engine"), tostring(CS.problem(cfg, { to = "RDV" }, out)))
		end
	end)
	T.test("every engine out: glides down and flares instead of falling", function()
		for _, id in { "kestrel72", "meridian200", "wren172" } do
			local cfg = Registry.get(id)
			local hit = false
			local glided = false
			local vy, kt
			local out = CS.fly(cfg, { from = "HBR", to = "RDV", seconds = 600, onFrame = function(s, cap, t)
				if not hit and t > 110 then
					hit = true
					for _, e in s.model.engines do
						e.failed = true
						e.running = false
					end
				end
				glided = glided or cap.phase == "glide"
				if cap.phase == "glide" and (s.env.agl or 0) < 1.5 and not vy then
					vy, kt = s.vy, s.model.result.ias * U.KTS_PER_MPS
				end
			end })
			T.check(glided, id .. " glides")
			T.check(vy and vy > -5, string.format("%s: hit the ground at %.1f m/s", id, vy or -99))
			T.check(kt > cfg.speeds.vref * 0.6, string.format("%s: still flying, %.0f kt", id, kt))
			T.check(out.captain.phase == "stop" or out.captain.phase == "arrived", id .. " is down: " .. out.captain.phase)
		end
	end)
	T.test("engines that stopped by themselves are started again", function()
		local cfg = Registry.get("meridian200")
		local hit = false
		local opts = { from = "HBR", to = "RDV", onFrame = function(s, _, t)
			if not hit and t > 110 then
				hit = true
				s.model:stopEngines()
			end
		end }
		local out = CS.fly(cfg, opts)
		T.check(CS.problem(cfg, opts, out) == nil, tostring(CS.problem(cfg, opts, out)))
	end)

	T.test("only takes over on the ground when lined up on a runway with room", function()
		local strips = { { x = 0, z = 0, heading = 0, surfaceY = 0, lengthM = 2600 }, { x = 0, z = -2600, heading = 180, surfaceY = 0, lengthM = 2600 } }
		T.check(Captain.linedUp(strips, 0, -90, 0) == strips[1], "at the start")
		T.check(Captain.linedUp(strips, 5, -2500, 182) == strips[2], "at the other end")
		T.check(Captain.linedUp(strips, 0, -90, 90) == nil, "pointing across it")
		T.check(Captain.linedUp(strips, 340, -90, 0) == nil, "at a gate")
		T.check(Captain.linedUp(strips, 0, -2300, 0) == nil, "no room left")
	end)

	T.test("after Fix all it carries on from where it is", function()
		local cfg = Registry.get("meridian200")
		local cap = Captain.new(cfg, { strips = CS.strips("RDV"), terrain = CS.obstacle, destName = "x", start = "air", x = 0, z = 0, heading = 90 })
		cap.phase, cap.done = "arrived", true
		Captain.resume(cap, true)
		T.check(cap.phase == "enroute" and not cap.done)
		Captain.resume(cap, false, nil)
		T.check(cap.phase == "arrived")
		Captain.resume(cap, false, CS.strips("HBR")[1])
		T.check(cap.phase == "wait")
	end)
end }
