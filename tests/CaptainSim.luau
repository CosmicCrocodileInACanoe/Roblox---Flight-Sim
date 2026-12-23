--!nonstrict
-- Flies whole passenger flights offline: Shared/Captain at the controls of the real
-- FlightModel, over the real terrain, from one airport to another.
local Sim = require("./SimHarness")
local U = require("../src/shared/Units")
local Captain = require("../src/shared/Captain")
local AP = require("../src/shared/Autopilot")
local Airports = require("../src/shared/Airports")
local WorldGen = require("../src/shared/WorldGen")
local Selection = require("../src/shared/Selection")
local Rescue = require("../src/shared/Rescue")

local CaptainSim = {}
local MPS, SPM = U.METERS_PER_STUD, U.STUDS_PER_METER

function CaptainSim.obstacle(x, z)
	return WorldGen.obstacleHeight(x * SPM, z * SPM) * MPS
end

function CaptainSim.strips(id)
	local out = {}
	local l = Airports.layout(id)
	for _, e in l.ends do
		table.insert(out, { id = id .. " " .. e.ident, x = e.thx * MPS, z = e.thz * MPS, heading = e.heading, surfaceY = l.y * MPS, lengthM = l.lengthM })
	end
	return out
end

-- opts: { from, to, spawn? (kind or id), seconds?, onFrame?(sim, captain, t) }
function CaptainSim.fly(cfg, opts)
	local sp
	for _, s in Selection.spawnList(opts.from, cfg, "airline", opts.to) do
		if s.kind == (opts.spawn or "runway") or s.id == opts.spawn then
			sp = s
			break
		end
	end
	assert(sp, "no such start")
	local x, z = sp.x * MPS, sp.z * MPS
	local water = sp.kind == "water"
	local air = sp.kind == "approach" or sp.kind == "air"
	local s = Sim.new(cfg, { enginesRunning = sp.enginesRunning, flaps = sp.flaps, gearDown = sp.gearDown, x = x, y = sp.y * MPS, z = z, headingDeg = sp.heading, speed = sp.speed, water = water, nozzle = if cfg.helicopter then 1 else nil })
	s.ctl.gearDown = sp.gearDown
	local function ground(px, pz)
		return math.max(WorldGen.meshHeight(px * SPM, pz * SPM), WorldGen.SEA_LEVEL) * MPS
	end
	local fromY = Airports.layout(opts.from).y * MPS
	s.groundY = if water then 0 else fromY
	if water then
		s.py = Rescue.waterRestHeight(cfg) + 0.05
	elseif not air then
		s:settleOnGround()
	end
	local cap = Captain.new(cfg, { strips = CaptainSim.strips(opts.to), terrain = CaptainSim.obstacle, destName = opts.to, start = if water then "water" elseif air then "air" else "ground", x = x, z = z, heading = sp.heading })
	local out = { sim = s, captain = cap, minClear = math.huge, maxBank = 0, touchdown = nil, phases = {} }
	local last
	local near = { CaptainSim.strips(opts.from), CaptainSim.strips(opts.to) }
	for i = 1, 60 * (opts.seconds or 1500) do
		-- the airports are flat; everywhere else is the terrain
		if i % 6 == 0 and not (water and s.py < 30) then
			local g = ground(s.px, s.pz)
			for k, strips in near do
				local before, cross = AP.stripCoords(strips[1], s.px, s.pz)
				if math.abs(cross) < 400 and before < 600 and -before < strips[1].lengthM + 600 then
					g = strips[1].surfaceY
				end
			end
			s.groundY = g
			if water then
				s.water = false
			end
		end
		s:prepareEnv()
		local _, bank, hdg = s:attitude()
		if opts.onFrame then
			opts.onFrame(s, cap, i / 60)
		end
		Captain.step(cap, s.ctl, { x = s.px, y = s.py, z = s.pz, vx = s.vx, vy = s.vy, vz = s.vz, heading = hdg }, s.env, s.model, 1 / 60)
		local vyb = s.vy
		local r = s:frame()
		out.maxBank = math.max(out.maxBank, math.abs(bank))
		if cap.phase ~= last then
			last = cap.phase
			table.insert(out.phases, last)
		end
		if cap.phase == "enroute" and cap.phaseT > 30 or cap.phase == "fly" and cap.phaseT > 60 and math.sqrt((s.px - near[2][1].x) ^ 2 + (s.pz - near[2][1].z) ^ 2) > 2500 then
			if i % 30 == 0 then
				local c = s.py - CaptainSim.obstacle(s.px, s.pz)
				if c < out.minClear then
					out.minClear, out.minAt = c, { s.px, s.pz, cap.phase }
				end
			end
		end
		if (cap.phase == "land" or cap.phase == "stop") and not out.touchdown and r.wheelsOnGround > 0 then
			out.touchdown = vyb * U.FPM_PER_MPS
		end
		out.time = i / 60
		if cap.done or not s:isFinite() then
			break
		end
	end
	return out
end

-- Why this flight didn't end parked on the destination's runway in one piece, or nil.
function CaptainSim.problem(cfg, opts, out): string?
	local s, cap = out.sim, out.captain
	if not cap.done then
		return string.format("not there after %.0f s (%s, %s)", out.time, cap.phase, cap.message)
	end
	local before, cross = AP.stripCoords(CaptainSim.strips(opts.to)[1], s.px, s.pz)
	local len = CaptainSim.strips(opts.to)[1].lengthM
	if before > 10 or -before > len + 10 or math.abs(cross) > 20 then
		return string.format("parked off the runway (%.0f m along, %.0f m across)", -before, cross)
	end
	for name, c in s.model.damage.components do
		if c.state ~= "normal" then
			return name .. " " .. c.state
		end
	end
	if out.minClear < 60 then
		return string.format("only %.0f m above the hills", out.minClear)
	end
	return nil
end

return CaptainSim
