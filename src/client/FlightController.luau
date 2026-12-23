--!strict
-- Client-side flight controller for the locally owned aircraft.
--
-- Every frame (RunService.PreSimulation, i.e. before the physics step):
--   1. read the assembly's velocity/orientation and convert studs -> SI body axes,
--   2. ray-cast each landing-gear strut and sample water depth at hull points,
--   3. run Assist + FlightModel (pure modules shared with the offline tests),
--   4. convert the resulting SI force/moment to Roblox units and write them to the
--      aircraft's VectorForce/Torque (world-relative),
--   5. detect impacts (unexplained velocity changes + Touched contacts) and report
--      damage to the server, animate control surfaces/gear/fans, update telemetry.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Units = require(Shared.Units)
local FlightModel = require(Shared.FlightModel)
local Assist = require(Shared.Assist)
local Damage = require(Shared.Damage)
local Crash = require(Shared.Crash)
local GameConfig = require(Shared.GameConfig)
local Registry = require(Shared.AircraftRegistry)
local WorldGen = require(Shared.WorldGen)
local Stunts = require(Shared.Stunts)
local Airports = require(Shared.Airports)
local Wildfire = require(Shared.Wildfire)
local Autopilot = require(Shared.Autopilot)
local Captain = require(Shared.Captain)
local Selection = require(Shared.Selection)
local Controls = require(Shared.Controls)
local Hazards = require(Shared.Hazards)
local Rescue = require(Shared.Rescue)
local Eject = require(Shared.Eject)
local Effects = require(script.Parent.Effects)

local MPS = Units.METERS_PER_STUD
local SPM = Units.STUDS_PER_METER

local FlightController = {}
FlightController.__index = FlightController

local function finite(v: Vector3): boolean
	return v.X == v.X and v.Y == v.Y and v.Z == v.Z and math.abs(v.X) < 1e15 and math.abs(v.Y) < 1e15 and math.abs(v.Z) < 1e15
end

function FlightController.new(model: Model, options: any, spawnPoint: any, remotes: Folder, input: any)
	local self = setmetatable({}, FlightController) :: any
	local cfg = Registry.get(model:GetAttribute("AircraftId") :: string)
	if options.mode == Stunts.MODE then
		-- racing: steeper banks and quicker pulls in Easy (a copy; the registry is untouched)
		cfg = Stunts.raceTune(cfg)
	end
	self.cfg = cfg
	self.model = model
	self.remotes = remotes
	self.input = input
	self.options = options
	self.spawn = spawnPoint
	self.core = model.PrimaryPart :: BasePart
	self.force = self.core:WaitForChild("AeroForce") :: VectorForce
	self.torque = self.core:WaitForChild("AeroTorque") :: Torque
	self.started = false
	self.alive = true
	self.time = 0
	self.crashed = false
	self.crashSite = nil :: Vector3?
	-- Sinking (Shared/Rescue): nil, or { kind = "ditch" | "water_crash", t, half, full }
	self.sink = nil :: any
	self.wetTime = 0 -- seconds a landplane has been sitting in the water
	self.dryTime = 0 -- seconds a sinking aircraft has been out of the water
	self.landCrashReported = false

	local enginesRunning = model:GetAttribute("EnginesRunning") == true
	local gearDown = model:GetAttribute("GearDown") ~= false
	local flaps = (model:GetAttribute("Flaps") :: number?) or 1
	self.fm = FlightModel.new(cfg, { enginesRunning = enginesRunning, gearDown = gearDown, flaps = flaps, toughness = Assist.toughness(options.assist), breakApart = GameConfig.crash.breakApart })
	self.toughness = Assist.toughness(options.assist)
	self.env = FlightModel.newEnv(cfg)
	self.ctl = FlightModel.newControls()
	self.assist = Assist.new(options.assist)

	-- Initialise pilot controls to match the spawn state.
	local raw = input.raw
	raw.throttle = (model:GetAttribute("Throttle") :: number?) or 0
	raw.flaps = flaps
	raw.gearDown = gearDown
	-- Every start on the ground (a gate or the runway, first flight or respawn) begins
	-- with the parking brake set, so the aircraft can't creep off at idle: release it (P).
	raw.parkingBrake = spawnPoint.kind == "gate" or spawnPoint.kind == "runway"
	raw.speedbrake = 0
	raw.trim = 0
	raw.pitch, raw.roll, raw.yaw = 0, 0, 0
	-- (a helicopter's rotor always pushes up: its "nozzle" stays down)
	raw.nozzle = if cfg.helicopter then 1 else 0
	input.maxFlaps = #cfg.aero.flaps.labels
	input.vtol = cfg.vtol ~= nil and not cfg.helicopter
	if spawnPoint.kind == "approach" then
		self.assist.autoTrim = 0.75
	elseif spawnPoint.kind == "air" then
		self.assist.autoTrim = 0.1
	end
	if options.assist == "simulation" then
		raw.trim = self.assist.autoTrim
	end

	-- Sandbox failures
	local ok, failures = pcall(function()
		return HttpService:JSONDecode((model:GetAttribute("Failures") :: string?) or "{}")
	end)
	if ok and type(failures) == "table" then
		for k, v in failures do
			if v == true then
				self.fm:setFailure(k, true)
			end
		end
	end

	self.connections = {}
	self.gearCfg = {}
	for i, u in cfg.gear.units do
		self.gearCfg[u.name] = { index = i, cfg = u }
	end

	-- Contact tracking for impact localisation.
	self.lastTouch = {} :: { [string]: number }
	self.lastContactPoint = {} :: { [string]: Vector3 } -- body metres
	self.lastImpactReport = {} :: { [string]: number }
	self.touchCount = {} :: { [string]: number }
	local character = Players.LocalPlayer.Character
	self.character = character -- (Main: a newer character means this flight is over)
	self:collectParts()

	self.rayParams = RaycastParams.new()
	self.rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { model }
	if character then
		table.insert(ignore, character)
	end
	local debrisFolder = Workspace:FindFirstChild("Debris")
	if debrisFolder then
		table.insert(ignore, debrisFolder)
	end
	local fx = Workspace:FindFirstChild("LocalEffects")
	if fx then
		table.insert(ignore, fx)
	end
	self.rayParams.FilterDescendantsInstances = ignore

	-- Impact detector state
	self.prevV = nil :: Vector3?
	self.prevW = nil :: Vector3?
	self.prevAccel = Vector3.zero
	self.compRefs = {}
	for name, c in cfg.components do
		self.compRefs[name] = Vector3.new(c.ref[1], c.ref[2], c.ref[3])
	end
	self.lastImpact = {} :: { [string]: number }
	self.impactCount = 0 -- read by SoundController
	self.impactDv = 0
	self.lastTouchdownIndex = 0
	self.systemsTimer = 0
	self.lastSystems = ""
	self.touchdownFlash = nil :: any
	self.telemetry = {}
	self.nav = { destination = options.destination }
	-- water bomber: drops are batched and reported a few times a second
	self.dropKg = 0
	self.dropTimer = 0
	self.fxTimer = 0
	self.airportTimer = 0
	self.groundY = 0

	if options.passenger and options.mode ~= Stunts.MODE then
		self:boardAsPassenger(true)
	end

	remotes.ControllerReady:FireServer(model)
	return self
end

-- Find the animated joints, effects and hull parts, and listen for contacts on the hull.
-- Run again after Fix all, which puts new parts on the aircraft.
function FlightController:collectParts()
	for _, c in self.connections do
		c:Disconnect()
	end
	self.connections = {}
	local model = self.model
	-- Collect animated joints and hull parts.
	self.surfaces = {}
	self.gearMotors = {}
	self.fans = {}
	self.smoke = {}
	self.hullParts = {}
	self.afterburners = {}
	self.landingLight = nil :: SpotLight?
	for _, d in model:GetDescendants() do
		if d:IsA("Motor6D") then
			if d:GetAttribute("Surface") then
				table.insert(self.surfaces, d)
			elseif d:GetAttribute("GearName") then
				self.gearMotors[d:GetAttribute("GearName") :: string] = d
			elseif d:GetAttribute("EngineIndex") then
				-- (several per engine on a helicopter: main rotor(s), tail rotor, pusher)
				table.insert(self.fans, { motor = d, angle = 0, index = d:GetAttribute("EngineIndex") :: number, scale = (d:GetAttribute("SpinScale") :: number?) or 1 })
			end
		elseif d:IsA("ParticleEmitter") and d.Name == "FailureSmoke" then
			local comp = (d:FindFirstAncestorWhichIsA("Model") :: Model).Name
			self.smoke[comp] = d
		elseif d:IsA("BasePart") and d:GetAttribute("AfterburnerIndex") then
			table.insert(self.afterburners, { part = d, index = d:GetAttribute("AfterburnerIndex") :: number, light = d:FindFirstChild("AfterburnerLight") :: PointLight? })
		elseif d:IsA("SpotLight") and d.Name == "LandingLight" then
			self.landingLight = d
		elseif d:IsA("BasePart") and d.CanTouch and d:GetAttribute("Component") then
			table.insert(self.hullParts, d)
		end
	end

	local character = Players.LocalPlayer.Character
	local function isForeign(hit: BasePart): boolean
		if hit:IsDescendantOf(model) then
			return false
		end
		if character and hit:IsDescendantOf(character) then
			return false
		end
		if hit:GetAttribute("DebrisOwner") == Players.LocalPlayer.UserId then
			return false
		end
		local fx = Workspace:FindFirstChild("LocalEffects")
		if fx and hit:IsDescendantOf(fx) then
			return false
		end
		local parentModel = hit:FindFirstAncestorWhichIsA("Model")
		if parentModel and parentModel:FindFirstChildOfClass("Humanoid") then
			return false
		end
		return true
	end
	for _, p in self.hullParts do
		local comp = p:GetAttribute("Component") :: string
		table.insert(self.connections, p.Touched:Connect(function(hit)
			-- Torn-off sections keep this connection; they are debris now, not the aircraft.
			if isForeign(hit) and p:IsDescendantOf(model) then
				self.lastTouch[comp] = self.time
				local core = self.core
				if core and core.Parent then
					self.lastContactPoint[comp] = core.CFrame:PointToObjectSpace(p.Position) * MPS
				end
				self.touchCount[comp] = (self.touchCount[comp] or 0) + 1
				self.lastContactPart = p
			end
		end))
		table.insert(self.connections, p.TouchEnded:Connect(function(hit)
			if isForeign(hit) then
				self.touchCount[comp] = math.max(0, (self.touchCount[comp] or 0) - 1)
			end
		end))
	end
end

-- CoM height above the ground when resting on the main gear (metres).
local function restHeight(cfg: any): number
	local u = cfg.gear.units[2]
	for _, g in cfg.gear.units do
		if g.brakes then
			u = g
			break
		end
	end
	return -(u.pos[2] - u.strutLength - u.wheelRadius) - u.staticCompression * u.travel
end

-- Fix all (the server has already put new parts on the aircraft): everything back to
-- 100% here too, keeping position, speed, engines, fuel and the pilot's controls. A
-- wreck that is lying still on its side or roof is stood back up on its wheels.
function FlightController:repairInPlace()
	self.fm:repairAll()
	self.crashed = false
	self.crashSite = nil
	local wasSinking = self.sink ~= nil
	self.sink = nil
	self.wetTime, self.dryTime = 0, 0
	self.landCrashReported = false
	self.peakDv, self.peakDvTime = 0, nil
	self.eventUntil = nil
	table.clear(self.lastImpact)
	table.clear(self.lastTouch)
	table.clear(self.lastContactPoint)
	table.clear(self.lastImpactReport)
	table.clear(self.touchCount)
	self.lastContactPart = nil
	self.prevV, self.prevW = nil, nil
	self.prevAccel = Vector3.zero
	self:collectParts()
	self:standUp(wasSinking)
	if self.captain then
		-- the captain carries on: flying, or from the runway if it still stands on one
		local airborne = self.env.agl > 5
		Captain.resume(self.captain, airborne, if airborne then nil else self:linedUp())
	end
end

-- Back on its wheels (or afloat) after Fix all, if it was lying still on its side.
function FlightController:standUp(wasSinking: boolean)
	local core = self.core
	if not core.Parent or core.Anchored then
		return
	end
	local cf = core.CFrame
	-- Sinking (or sunk): back up to the surface, level, floating as it would on arrival.
	local pos0 = cf.Position
	if wasSinking or (pos0.Y < WorldGen.SEA_LEVEL + 4 and WorldGen.meshHeight(pos0.X, pos0.Z) < WorldGen.SEA_LEVEL - 1) then
		local look = cf.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude < 1e-3 then
			flat = Vector3.new(0, 0, -1)
		end
		local h = if Rescue.isWaterCapable(self.cfg) then Rescue.waterRestHeight(self.cfg) else Rescue.floatHeight(self.cfg)
		local y = WorldGen.SEA_LEVEL + math.max(h, 0) * SPM + 0.5
		local p = Vector3.new(pos0.X, y, pos0.Z)
		core.CFrame = CFrame.lookAt(p, p + flat.Unit)
		core.AssemblyLinearVelocity = Vector3.zero
		core.AssemblyAngularVelocity = Vector3.zero
		return
	end
	local slow = core.AssemblyLinearVelocity.Magnitude * MPS < 15
	if slow and cf.UpVector.Y < 0.8 then
		local look = cf.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude < 1e-3 then
			flat = Vector3.new(-cf.UpVector.X, 0, -cf.UpVector.Z)
		end
		if flat.Magnitude < 1e-3 then
			flat = Vector3.new(0, 0, -1)
		end
		local pos = cf.Position
		local hit = Workspace:Raycast(pos + Vector3.new(0, 60, 0), Vector3.new(0, -400, 0), self.rayParams)
		local gy = if hit then hit.Position.Y else pos.Y
		if gy < WorldGen.SEA_LEVEL then
			gy = WorldGen.SEA_LEVEL
		end
		local y = gy + restHeight(self.cfg) * SPM + 0.3
		core.CFrame = CFrame.lookAt(Vector3.new(pos.X, y, pos.Z), Vector3.new(pos.X, y, pos.Z) + flat.Unit)
		core.AssemblyLinearVelocity = Vector3.zero
		core.AssemblyAngularVelocity = Vector3.zero
	end
end

function FlightController:destroy()
	self.alive = false
	for _, c in self.connections do
		c:Disconnect()
	end
	self.connections = {}
	if self.force.Parent then
		self.force.Force = Vector3.zero
		self.torque.Torque = Vector3.zero
	end
end

-- Commands that only the person flying gives (a passenger's keys do nothing).
local PILOT_ONLY = { engines = true, autoland = true, autoScoop = true, nozzlesDown = true, nozzlesUp = true, refillWater = true }

function FlightController:command(name: string)
	local fm = self.fm
	if self.captain and PILOT_ONLY[name] then
		self:say(string.format("You're a passenger: the captain is flying. Press %s to take the controls", Controls.firstKey("passenger") or "7"))
		return
	end
	if name == "engines" then
		if fm:enginesRunning() or fm.engines[1].starting then
			fm:stopEngines()
		else
			fm:startEngines()
		end
	elseif name == "autoland" then
		if self.autopilot and self.autopilot.mode == "land" then
			self:disengageAutopilot("Autoland off: you have control")
		else
			self:engageAutoland()
		end
	elseif name == "passenger" then
		if self.captain then
			self:takeControls()
		else
			self:boardAsPassenger(false)
		end
	elseif name == "autoScoop" then
		if self.autopilot and self.autopilot.mode == "scoop" then
			self:disengageAutopilot("Auto refill off: you have control")
		else
			self:engageAutoScoop()
		end
	elseif name == "nozzlesDown" or name == "nozzlesUp" then
		local vt = self.cfg.vtol
		if self.cfg.helicopter then
			self:say("A helicopter always hovers: throttle above the middle climbs, the middle holds the height, below comes down")
			return
		end
		if not vt then
			self:say("Only VTOL aircraft (Hoverhawk V1, Heron TR) can swing their thrust down")
			return
		end
		local deg = math.floor(self.input.raw.nozzle * (vt.maxDeg or 90) + 0.5)
		local what = if vt.crossShaft then "Rotors" else "Nozzles"
		if deg >= (vt.maxDeg or 90) then
			self:say(string.format("%s down %d deg: hover. Throttle middle holds the height, above climbs, below descends", what, deg))
		elseif deg <= 0 then
			self:say(what .. " forward: flying like a plane. Keep your speed up")
		else
			self:say(string.format("%s %d deg", what, deg))
		end
	elseif name == "refillWater" then
		local tank = self.cfg.waterTank
		if not tank then
			self:say("Only water bombers carry water")
		elseif fm.water >= tank.capacity - 1 then
			self:say("The water tank is already full")
		else
			fm.water = tank.capacity
			self:say("Water tank refilled")
		end
	elseif name == "assist" then
		local was = self.assist.mode
		self.assist.mode = Assist.nextMode(was)
		if self.assist.mode == "simulation" then
			self.input.raw.trim = self.assist.autoTrim -- hand the auto-trim to the pilot
		elseif was == "simulation" then
			self.assist.autoTrim = self.input.raw.trim
			self.input.raw.trim = 0
		end
	end
end

-- The pilot ejected or jumped out (/): nobody is at the controls any more. The aircraft
-- keeps flying itself for a moment, then winds down into a spiral and crashes
-- (Shared/Eject.pilotless). On the ground it just stops.
function FlightController:abandon(onGround: boolean)
	if self.pilotless then
		return
	end
	if self.captain and not onGround then
		-- the captain is still in there: it flies on to its destination without you
		self.pilotless = { t = 0, throttle0 = 0, onGround = false, raw = table.clone(self.input.raw), captain = true }
		return
	end
	self.captain = nil
	self:disengageAutopilot(nil) -- (hands its throttle, flaps and trim back first)
	local r = table.clone(self.input.raw)
	if onGround then
		r.parkingBrake = true
	end
	self.pilotless = { t = 0, throttle0 = r.throttle, onGround = onGround, raw = r }
end

function FlightController:pilotlessControls(dt: number): any
	local pl = self.pilotless
	pl.t += dt
	if pl.captain then
		return pl.raw
	end
	local c = Eject.pilotless(pl.t, pl.throttle0, pl.onGround)
	local r = pl.raw
	r.pitch, r.roll, r.yaw, r.throttle, r.brake = c.pitch, c.roll, c.yaw, c.throttle, c.brake
	r.reverse, r.waterDrop = false, false
	if not c.hold and self.assist.mode ~= "simulation" then
		-- hands off: the controls pass straight through, trimmed where they were
		r.trim = self.assist.autoTrim
		self.assist.mode = "simulation"
	end
	return r
end

-- A one-line message for the HUD (shown as a toast by Hud:update).
function FlightController:say(text: string)
	self.noticeId = (self.noticeId or 0) + 1
	self.notice = { id = self.noticeId, text = text }
end

-- Autopilot --------------------------------------------------------------------------
-- The autopilot works in metres; the world is in studs. (only: one airport's id)
local function runwayStrips(only: string?): { any }
	local out = {}
	for _, id in Airports.order do
		if only and id ~= only then
			continue
		end
		local l = Airports.layout(id)
		for _, e in l.ends do
			table.insert(out, { id = id .. " " .. e.ident, x = e.thx * MPS, z = e.thz * MPS, heading = e.heading, surfaceY = l.y * MPS, lengthM = l.lengthM })
		end
	end
	return out
end

-- Riding as a passenger (Shared/Captain) ------------------------------------------------
-- The captain flies the whole way while you sit in the cabin. Events, Fix all, the
-- cameras and / (jump out) all keep working.
local function obstacleHeight(xm: number, zm: number): number
	return WorldGen.obstacleHeight(xm * SPM, zm * SPM) * MPS
end

-- The runway end this aircraft is standing on, lined up with room to take off.
function FlightController:linedUp(): any?
	local cf = self.core.CFrame
	local p = cf.Position * MPS
	return Captain.linedUp(runwayStrips(), p.X, p.Z, Units.headingFromXZ(cf.LookVector.X, cf.LookVector.Z), Selection.minRunwayM(self.cfg))
end

-- Where the captain is going: the chosen destination, or somewhere sensible.
function FlightController:captainDestination(): string
	local pos = self.core.Position
	local here = Airports.nearest(pos.X, pos.Z)
	local dest = self.nav.destination or self.options.destination
	local onGround = self.fm.result.onGround or (self.spawn and self.spawn.speed == 0 and not self.started)
	if type(dest) == "string" and Airports.list[dest] and not (onGround and dest == here) then
		return dest
	end
	if onGround then
		local routes = Selection.routesFrom(here)
		if routes[1] then
			return routes[1].to
		end
	end
	return here
end

function FlightController:boardAsPassenger(atStart: boolean)
	if self.crashed or self.pilotless or self.captain then
		return
	end
	if self.options.mode == Stunts.MODE then
		self:say("Nobody rides along in a ring race: you fly this one")
		return
	end
	local r = self.fm.result
	local cf = self.core.CFrame
	local p = cf.Position * MPS
	local heading = Units.headingFromXZ(cf.LookVector.X, cf.LookVector.Z)
	local start = "air"
	local line: any = { x = p.X, z = p.Z, heading = heading }
	if atStart then
		local kind = self.spawn and self.spawn.kind
		start = if kind == "water" then "water" elseif (self.spawn and (self.spawn.speed or 0) > 10) then "air" else "ground"
	elseif r.onFloats then
		start = "water"
	elseif r.onGround or self.env.agl < 3 then
		start = "ground"
	end
	if start == "ground" and not self.cfg.helicopter then
		line = self:linedUp()
		if not line then
			if not atStart then
				self:say("The captain can take over in the air, or lined up on a runway")
				return
			end
			line = { x = p.X, z = p.Z, heading = heading }
		end
	end
	if start == "air" and not self.cfg.helicopter and self.fm.nozzle > 0.05 then
		self:say("The captain flies it like a plane: swing the thrust forward first (" .. (Controls.firstKey("nozzlesUp") or "5") .. ")")
		return
	end
	self:disengageAutopilot(nil)
	local dest = self:captainDestination()
	self.nav.destination = dest
	self.captain = Captain.new(self.cfg, {
		strips = runwayStrips(dest), terrain = obstacleHeight, destName = Airports.list[dest].city, start = start,
		x = line.x, z = line.z, heading = line.heading, trim = if start == "air" then self.ctl.trim else nil,
	})
	if start == "ground" and atStart and not self.cfg.helicopter and not self:linedUp() then
		Captain.resume(self.captain, false, nil) -- (put back somewhere off the runway)
		self:say(string.format("The captain can't take off from here: %s takes the controls, %s starts again", Controls.firstKey("passenger") or "7", Controls.firstKey("reset") or "R"))
	end
	self.captain.thr = math.max(0.3, self.ctl.throttle or 0)
	if not atStart then
		self:say(string.format("The captain has the controls: flying you to %s. Sit back! %s takes them back", Airports.list[dest].city, Controls.firstKey("passenger") or "7"))
	end
end

function FlightController:takeControls()
	local cap = self.captain
	if not cap then
		return
	end
	self.captain = nil
	-- the levers stay where the captain left them
	local raw, ctl = self.input.raw, self.ctl
	raw.throttle, raw.flaps, raw.gearDown = ctl.throttle, ctl.flaps, ctl.gearDown
	raw.parkingBrake = ctl.parkingBrake
	raw.speedbrake = 0
	raw.pitch, raw.roll, raw.yaw = 0, 0, 0
	if self.assist.mode == "simulation" then
		raw.trim = ctl.trim
	else
		self.assist.autoTrim = ctl.trim
	end
	if self.cfg.helicopter then
		raw.throttle = 0.5 -- (the middle holds the height)
	end
	self:say(string.format("You have the controls! Press %s to hand them back to the captain", Controls.firstKey("passenger") or "7"))
end

-- One frame with the captain flying.
function FlightController:stepCaptain(cf: CFrame, vWorld: Vector3, raw: any, dt: number): boolean
	local cap = self.captain
	if self.crashed then
		return false
	end
	cap.hold = self.boardingHold ~= nil and self.boardingHold()
	local look = cf.LookVector
	local p = cf.Position * MPS
	Captain.step(cap, self.ctl, { x = p.X, y = p.Y, z = p.Z, vx = vWorld.X, vy = vWorld.Y, vz = vWorld.Z, heading = Units.headingFromXZ(look.X, look.Z) }, self.env, self.fm, dt)
	-- the passenger's keys do nothing, and the levers follow the captain's hands
	local ctl = self.ctl
	raw.throttle, raw.flaps, raw.gearDown = ctl.throttle, ctl.flaps, ctl.gearDown
	raw.parkingBrake, raw.speedbrake = ctl.parkingBrake, 0
	raw.nozzle = if self.cfg.helicopter then 1 else 0
	if cap.phase ~= self.captainPhase then
		self.captainPhase = cap.phase
		local line = Captain.announcement(cap)
		if line and not self.pilotless then
			self:say(line)
		end
	end
	return true
end

function FlightController:engageAutoland()
	if self.crashed then
		return
	end
	if self.fm.failures.autopilotFail then
		self:say("The autopilot has failed. Fix all (Y) repairs it")
		return
	end
	local r = self.fm.result
	if r.onGround or r.onFloats then
		self:say("Autoland works in the air: take off first")
		return
	end
	if not self.fm:enginesRunning() then
		self:say("Autoland needs the engines running")
		return
	end
	if self.cfg.helicopter then
		-- no runway needed: stop, then come straight down where it is
		self.autopilot = Autopilot.newHeliLand(self.cfg)
		self:say(string.format("Autoland on: slowing down and landing right here. Move the stick or press %s to take over", Controls.firstKey("autoland") or "the autoland key"))
		return
	end
	if self.fm.nozzle > 0.05 then
		self:say("Autoland flies like a plane: swing the thrust forward first (" .. (Controls.firstKey("nozzlesUp") or "5") .. ")")
		return
	end
	local pos = self.core.Position
	local look = self.core.CFrame.LookVector
	local rw = Autopilot.pickRunway(runwayStrips(), pos.X * MPS, pos.Z * MPS, Units.headingFromXZ(look.X, look.Z))
	if not rw then
		return
	end
	self.autopilot = Autopilot.newLand(self.cfg, rw, self.ctl.trim)
	self:say(string.format("Autoland on: runway %s. Move the stick or press %s to take over", rw.id, Controls.firstKey("autoland") or "the autoland key"))
end

function FlightController:engageAutoScoop()
	local tank = self.cfg.waterTank
	if not tank or self.crashed then
		self:say("Auto refill is for water bombers")
		return
	end
	if self.fm.failures.autopilotFail then
		self:say("The autopilot has failed. Fix all (Y) repairs it")
		return
	end
	if self.fm.water >= tank.capacity - 1 then
		self:say("The water tank is already full")
		return
	end
	if not self.fm:enginesRunning() then
		self:say("Auto refill needs the engines running")
		return
	end
	if self.fm.result.onGround then
		self:say("Auto refill works in the air: take off first")
		return
	end
	local pos = self.core.Position
	local look = self.core.CFrame.LookVector
	local function isSea(xm: number, zm: number): boolean
		-- deep enough water, well clear of the shore
		return WorldGen.meshHeight(xm * SPM, zm * SPM) < WorldGen.SEA_LEVEL - 25
	end
	local strip = Autopilot.findScoopStrip(isSea, pos.X * MPS, pos.Z * MPS, Units.headingFromXZ(look.X, look.Z))
	if not strip then
		self:say("No open sea close enough for a scoop run")
		return
	end
	strip.surfaceY = WorldGen.SEA_LEVEL * MPS
	self.autopilot = Autopilot.newScoop(self.cfg, strip, self.ctl.trim)
	if self.fm.result.onFloats then
		self.autopilot.phase = "skim"
	end
	local d = math.sqrt((strip.x - pos.X * MPS) ^ 2 + (strip.z - pos.Z * MPS) ^ 2)
	self:say(string.format("Auto refill on: scooping %.1f km away. Move the stick to take over", d / 1000))
end

function FlightController:disengageAutopilot(text: string?)
	local ap = self.autopilot
	if not ap then
		return
	end
	self.autopilot = nil
	-- hand the controls back where the autopilot left them
	local raw, ctl = self.input.raw, self.ctl
	raw.throttle = ctl.throttle
	raw.flaps = ctl.flaps
	raw.gearDown = ctl.gearDown
	raw.parkingBrake = ctl.parkingBrake
	raw.speedbrake = 0
	if self.assist.mode == "simulation" then
		raw.trim = ap.trim
	else
		self.assist.autoTrim = ap.trim
	end
	if text then
		self:say(text)
	end
end

-- One autopilot frame: fly, and hand back on stick input, a crash or the end of the job.
function FlightController:stepAutopilot(cf: CFrame, vWorld: Vector3, raw: any, dt: number)
	local ap = self.autopilot
	if math.abs(raw.pitch) > 0.4 or math.abs(raw.roll) > 0.4 then
		self:disengageAutopilot(if ap.mode == "land" then "Autoland off: you have control" else "Auto refill off: you have control")
		return false
	end
	if self.crashed then
		self:disengageAutopilot()
		return false
	end
	local look = cf.LookVector
	local p = cf.Position * MPS
	local st = { x = p.X, y = p.Y, z = p.Z, vx = vWorld.X, vy = vWorld.Y, vz = vWorld.Z, heading = Units.headingFromXZ(look.X, look.Z) }
	Autopilot.step(ap, self.ctl, st, self.env, self.fm, dt)
	-- the autopilot flies a VTOL as a plane: thrust forward (a helicopter's stays down)
	if not self.cfg.helicopter then
		self.ctl.nozzle = 0
		raw.nozzle = 0
	end
	-- keep the pilot's levers in step so nothing jumps when the autopilot lets go
	raw.throttle = self.ctl.throttle
	raw.flaps = self.ctl.flaps
	raw.gearDown = self.ctl.gearDown
	raw.parkingBrake = self.ctl.parkingBrake
	if ap.done then
		if ap.mode == "land" then
			self:disengageAutopilot("Autoland: landed and stopped. Parking brake on")
		else
			self:disengageAutopilot("Auto refill: tank full, level and climbing. You have control")
		end
	end
	return true
end

function FlightController:setFailure(kind: string, on: boolean)
	self.fm:setFailure(kind, on)
end

-- Failures and weather hazards (HUD Events button): break things through the normal
-- damage model, so the server tears the real parts off as in a crash. Returns the plan's
-- message (or why nothing happened).
function FlightController:applyHazard(plan: any): string
	if self.crashed then
		return "The aircraft has already crashed. Press R to reset"
	end
	self.eventUntil = self.time + 1.5
	local dents = Hazards.apply(self.fm, plan)
	local cf = self.core.CFrame
	for _, d in dents do
		local ref = self.compRefs[d.component]
		if ref then
			local dir = Vector3.new(math.random() - 0.5, -0.6, math.random() - 0.5).Unit
			self.lastImpact[d.component] = d.dv
			self.remotes.ReportImpact:FireServer(self.model, d.component, ref, dir, d.dv)
			local pos = cf:PointToWorldSpace(ref * SPM)
			Effects.debrisPuff(pos, 1.5)
			Effects.sparks(pos, 2)
		end
	end
	if self.autopilot and (self.fm.failures.autopilotFail or self.fm.failures.pitot) then
		self:disengageAutopilot()
	end
	if plan.quiet then
		-- a systems failure: no bang, just a nudge
		Effects.shake(0.25)
		return plan.message
	end
	self.impactCount += 1 -- impact sound
	self.impactDv = 16
	Effects.shake(0.9)
	return plan.message
end

local function reportDamage(self: any, ev: any)
	local remotes = self.remotes
	local comp = ev.component
	local c = self.fm.damage.components[comp]
	-- The hardest hit of this moment counts too: when the fuselage breaks up, every part
	-- that goes with it came off in that same crash.
	local dv = self.lastImpact[comp] or 0
	if self.peakDv and self.time - (self.peakDvTime or -math.huge) < 0.5 then
		dv = math.max(dv, self.peakDv)
	end
	remotes.ReportDamage:FireServer(self.model, comp, ev.state, ev.health, dv, c and c.detachedWithParent or false)
end

-- Main per-frame step.
function FlightController:step(dt: number)
	if not self.alive then
		return
	end
	local core = self.core
	if not core.Parent or not self.model.Parent then
		self:destroy()
		return
	end
	if self.model:GetAttribute("OwnerUserId") == nil then
		return -- left behind as a wreck when the pilot respawned; the new aircraft takes over
	end
	dt = math.clamp(dt, 1 / 240, 1 / 20)
	self.time += dt
	local raw = if self.pilotless then self:pilotlessControls(dt) else self.input:update(dt)

	if not self.started then
		if not core.Anchored then
			self.started = true
			self.startTime = self.time
			local spd = (self.model:GetAttribute("SpawnSpeed") :: number?) or 0
			core.AssemblyLinearVelocity = core.CFrame.LookVector * (spd * SPM)
			core.AssemblyAngularVelocity = Vector3.zero
			if self.spawn and self.spawn.kind == "runway" and raw.parkingBrake and not self.captain then
				self:say(string.format("Parking brake is on: press %s to release it, then add throttle", Controls.firstKey("parkingBrake") or "P"))
			end
		else
			-- Still held while the server hands the aircraft over: show the real throttle
			-- and engine state on the panel and HUD instead of a blank "idle, engines off".
			local t = self.telemetry
			t.throttle = raw.throttle
			t.n1 = {}
			for i, e in self.fm.engines do
				t.n1[i] = { n1 = e.n1, running = e.running, starting = e.starting, failed = e.failed, reverser = e.reverser, afterburner = e.afterburner, ram = e.cfg.ramjet ~= nil }
			end
			t.onGround = true
			t.parkingBrake = raw.parkingBrake
			t.gearExt, t.gearCmd, t.flapPos = self.fm.gearExtension, self.fm.gearCommand, self.fm.flapPos
			self:updateVisuals(dt)
			return
		end
	end

	local cf = core.CFrame
	local fm, env, cfg = self.fm, self.env, self.cfg
	local vWorld = core.AssemblyLinearVelocity * MPS -- m/s
	local wWorld = core.AssemblyAngularVelocity
	local wind = self.windProvider and self.windProvider(cf.Position, self.time) or Vector3.zero
	self.lastWind = wind
	local vb = cf:VectorToObjectSpace(vWorld)
	local vab = cf:VectorToObjectSpace(vWorld - wind)
	local wb = cf:VectorToObjectSpace(wWorld)
	local ub = cf:VectorToObjectSpace(Vector3.yAxis)
	env.vgx, env.vgy, env.vgz = vb.X, vb.Y, vb.Z
	env.vax, env.vay, env.vaz = vab.X, vab.Y, vab.Z
	env.wx, env.wy, env.wz = wb.X, wb.Y, wb.Z
	env.ux, env.uy, env.uz = ub.X, ub.Y, ub.Z
	env.altitude = cf.Position.Y * MPS

	-- Height above ground
	local down = -Vector3.yAxis * 6000
	local hit = Workspace:Raycast(cf.Position, down, self.rayParams)
	-- CoM height above the wheels' contact points at rest (the main gear)
	local mainGear = cfg.gear.units[2] or cfg.gear.units[1]
	local restH = -(mainGear.pos[2] - mainGear.strutLength - mainGear.wheelRadius)
	env.agl = if hit then (cf.Position.Y - hit.Position.Y) * MPS - restH else 1e4
	self.groundY = if hit then hit.Position.Y else WorldGen.SEA_LEVEL
	-- over the sea the water surface counts as the ground (seaplanes, ditching)
	env.agl = math.min(env.agl, (cf.Position.Y - WorldGen.SEA_LEVEL) * MPS - restH)

	-- Gear struts
	local strutDir = -cf.UpVector
	for i, u in cfg.gear.units do
		local h = env.gearHits[i]
		local origin = cf:PointToWorldSpace(Vector3.new(u.pos[1], u.pos[2], u.pos[3]) * SPM)
		local len = (u.strutLength + u.wheelRadius + 0.6) * SPM
		local r = Workspace:Raycast(origin, strutDir * len, self.rayParams)
		if r and r.Instance.CanCollide then
			local n = cf:VectorToObjectSpace(r.Normal)
			h.hit = true
			h.dist = (r.Position - origin).Magnitude * MPS
			h.nx, h.ny, h.nz = n.X, n.Y, n.Z
		else
			h.hit = false
		end
	end

	-- Water depth at hull points (only near sea level, only over the sea).
	-- A sinking aircraft sees the surface lowered by the sink offset, so it settles lower.
	local nearWater = cf.Position.Y < 120
	local sink = self.sink
	local offsetM = if sink then Rescue.sinkOffset(sink.kind, sink.t, sink.half, sink.full) else 0
	for i, hp in cfg.hullPoints do
		local d = -1
		if nearWater then
			local wp = cf:PointToWorldSpace(Vector3.new(hp[1], hp[2], hp[3]) * SPM)
			if wp.Y < WorldGen.SEA_LEVEL and WorldGen.meshHeight(wp.X, wp.Z) < WorldGen.SEA_LEVEL - 1 then
				d = (WorldGen.SEA_LEVEL - wp.Y) * MPS - offsetM
				if d <= 0 then
					d = -1
				end
			end
		end
		env.hullDepth[i] = d
	end

	-- water bombers refill from a hose when parked at an airport
	if cfg.waterTank then
		self.airportTimer -= dt
		if self.airportTimer <= 0 then
			self.airportTimer = 0.5
			local inside = false
			for _, id in Airports.order do
				if Airports.isInsideAirport(Airports.layout(id), cf.Position.X, cf.Position.Z) then
					inside = true
				end
			end
			env.refillAllowed = inside
		end
	end

	local flown = false
	if self.captain then
		flown = self:stepCaptain(cf, vWorld, raw, dt)
	elseif self.autopilot then
		flown = self:stepAutopilot(cf, vWorld, raw, dt)
	end
	if not flown then
		Assist.apply(self.assist, raw, self.ctl, env, fm, dt)
	end
	local r = fm:step(env, self.ctl, dt)
	if cfg.waterTank then
		self:waterBomber(dt, cf, r)
	end

	-- Apply forces (SI body -> Roblox world units)
	local mass = fm:currentMass()
	local assemblyMass = core.AssemblyMass
	local coreMass = core.Mass
	local kF = assemblyMass / (mass * MPS)
	local kT = coreMass / (cfg.mass * MPS * MPS)
	local fWorld = cf:VectorToWorldSpace(Vector3.new(r.fx, r.fy, r.fz))
	local mWorld = cf:VectorToWorldSpace(Vector3.new(r.mx, r.my, r.mz))
	if self.crashed then
		fWorld, mWorld = Vector3.zero, Vector3.zero
		local wet = false
		for i in cfg.hullPoints do
			if (env.hullDepth[i] or -1) > 0 then
				wet = true
				break
			end
		end
		if wet then
			-- a wreck in the sea still floats (and sinks with the offset above)
			local bx, by, bz, bmx, bmy, bmz = Rescue.waterForces(cfg, mass, env)
			fWorld = cf:VectorToWorldSpace(Vector3.new(bx, by, bz))
			mWorld = cf:VectorToWorldSpace(Vector3.new(bmx, bmy, bmz))
		end
	end
	-- Parked: the parking brake holds the aircraft still on the ground. The tyre model's
	-- friction fades to nothing at zero speed, so on its own the brakes only slow a creep
	-- (and a slope or idle thrust keeps it moving): stop it dead, as real brakes do.
	local parkedHold = false
	if not self.crashed and self.ctl.parkingBrake and (r.wheelsOnGround or 0) >= 2 and not fm.failures.brakeFail then
		local hv = Vector3.new(core.AssemblyLinearVelocity.X, 0, core.AssemblyLinearVelocity.Z)
		if hv.Magnitude * MPS < 2.5 then
			parkedHold = true
			fWorld = Vector3.new(0, fWorld.Y, 0)
			mWorld = Vector3.new(mWorld.X, 0, mWorld.Z)
		end
	end
	if finite(fWorld) and finite(mWorld) then
		self.force.Force = fWorld * kF
		self.torque.Torque = mWorld * kT
	else
		self.force.Force = Vector3.zero
		self.torque.Torque = Vector3.zero
	end
	if parkedHold then
		local v0 = core.AssemblyLinearVelocity
		core.AssemblyLinearVelocity = Vector3.new(0, v0.Y, 0)
		local w0 = core.AssemblyAngularVelocity
		core.AssemblyAngularVelocity = Vector3.new(w0.X, 0, w0.Z)
	end
	-- A crashed wreck grinds to a stop on the ground and stops rolling, as real wreckage
	-- does, and stays near where it crashed (Crash.DEBRIS), instead of skating on.
	if self.crashed then
		self:settleWreck(dt, core)
	end
	-- Hazards (tornado swirl) spin the airframe directly: the wind field is sampled at
	-- the centre of mass only, so a vortex's roll across the wings is added here.
	if self.spinProvider and not self.crashed then
		local spin = self.spinProvider(cf, self.time)
		if spin and finite(spin) and spin.Magnitude > 0 then
			core.AssemblyAngularVelocity += spin * dt
		end
	end

	self:detectImpacts(dt, cf, vWorld, wWorld, fWorld, mass)

	-- Damage events -> server
	for _, ev in Damage.drainEvents(fm.damage) do
		if ev.state == "section" then
			local cause = if self.time < (self.eventUntil or 0) then "event" else nil
			self.remotes.ReportSection:FireServer(self.model, ev.component, ev.section, self.lastImpact[ev.component] or 0, cause)
			local lp = self.lastContactPoint[ev.component] or self.compRefs[ev.component]
			if lp then
				local pos = cf:PointToWorldSpace(lp * SPM)
				Effects.debrisPuff(pos, 1.5)
				Effects.sparks(pos, 3)
			end
			Effects.shake(0.6)
			continue
		end
		reportDamage(self, ev)
		if ev.state == "detached" then
			local ref = self.compRefs[ev.component]
			if ref then
				local pos = cf:PointToWorldSpace(ref * SPM)
				Effects.debrisPuff(pos, 2)
				Effects.sparks(pos, 3)
			end
			Effects.shake(0.8)
		end
	end
	if fm.damage.destroyed and not self.crashed then
		self.crashed = true
		Effects.shake(2)
		-- Boom: the server sets off the explosion and digs a crater if we're on land.
		local dv = if self.time - (self.peakDvTime or -math.huge) < 1.5 then self.peakDv or 0 else vWorld.Magnitude
		self.remotes.ReportCrash:FireServer(self.model, cf.Position, math.max(dv, 0))
	end

	self:updateSinking(dt, cf, vWorld, r)

	-- Touchdown report
	if fm.touchdownCount > self.lastTouchdownIndex then
		self.lastTouchdownIndex = fm.touchdownCount
		local vsFpm = (self.prevV and self.prevV.Y or vWorld.Y) * Units.FPM_PER_MPS
		self.remotes.ReportTouchdown:FireServer({ vsFpm = vsFpm })
		self.touchdownFlash = { vsFpm = vsFpm, t = self.time, g = r.gLoad }
		for _, g in fm.gears do
			if g.onGround then
				local p = cf:PointToWorldSpace(Vector3.new(g.cpx, g.cpy, g.cpz) * SPM)
				Effects.tyreSmoke(p)
			end
		end
		if vsFpm < -500 then
			Effects.shake(math.clamp(-vsFpm / 900, 0.2, 1.5))
		end
	end

	self:updateTelemetry(cf, vWorld, r, raw)
	self:reportSystems(dt)
	self:updateVisuals(dt)
	self.prevV = vWorld
	self.prevW = wWorld
end

function FlightController:settleWreck(dt: number, core: BasePart)
	local now = self.time
	local grounded = false
	for comp, n in self.touchCount do
		local last = self.lastTouch[comp]
		if n > 0 and last and now - last < 1.5 then
			grounded = true
			break
		end
	end
	local pos = core.Position
	if grounded and not self.crashSite then
		self.crashSite = pos
	end
	local v = core.AssemblyLinearVelocity * MPS
	local w = core.AssemblyAngularVelocity
	if grounded then
		local hs = Vector3.new(v.X, 0, v.Z).Magnitude
		if hs > 1e-3 then
			local k = Crash.scrapeSpeed(hs, dt) / hs
			v = Vector3.new(v.X * k, v.Y, v.Z * k)
		end
	end
	local site = self.crashSite
	if site then
		local off = (pos - site) * MPS
		local vx, vz = Crash.holdNearSite(off.X, off.Z, v.X, v.Z, dt)
		v = Vector3.new(vx, v.Y, vz)
	end
	w *= Crash.spinFactor(grounded, dt)
	local nv = v * SPM
	if finite(nv) and finite(w) then
		core.AssemblyLinearVelocity = nv
		core.AssemblyAngularVelocity = w
	end
end

-- Sinking and calling the emergency services (Shared/Rescue). A wreck in the sea, or a
-- landplane sitting in the water, starts to sink; a wreck on land calls fire trucks,
-- ambulances and police. Seaplanes and amphibians on the water in one piece are fine.
function FlightController:updateSinking(dt: number, cf: CFrame, vWorld: Vector3, r: any)
	local cfg = self.cfg
	local wet = false
	for i in cfg.hullPoints do
		if (self.env.hullDepth[i] or -1) > 0 then
			wet = true
			break
		end
	end
	local landplaneWet = r.inWater and not Rescue.isWaterCapable(cfg)
	local sink = self.sink
	if sink then
		sink.t += dt
		if wet then
			self.dryTime = 0
		else
			self.dryTime += dt
			-- skipped off the water and flew away (not: sunk so deep it sits on the bottom)
			if self.dryTime > 5 and not self.crashed and cf.Position.Y > WorldGen.SEA_LEVEL + 10 then
				self.sink = nil
				self.wetTime = 0
			end
		end
		return
	end
	local kind: string? = nil
	if self.crashed and wet then
		kind = Rescue.WATER_CRASH
	elseif not self.crashed and landplaneWet then
		self.wetTime += dt
		if self.wetTime >= Rescue.SINK.wetToStartS then
			kind = Rescue.DITCH
		end
	else
		self.wetTime = math.max(0, self.wetTime - dt * 2)
	end
	if kind then
		local half, full = Rescue.sinkDepths(cfg)
		self.sink = { kind = kind, t = 0, half = half, full = full }
		self.dryTime = 0
		self.remotes.ReportEmergency:FireServer(self.model, kind)
		return
	end
	if self.crashed and not self.landCrashReported then
		local pos = cf.Position
		local overSea = WorldGen.meshHeight(pos.X, pos.Z) < WorldGen.SEA_LEVEL - 1
		if not overSea and vWorld.Magnitude < 20 and self.env.agl < 40 then
			self.landCrashReported = true
			self.remotes.ReportEmergency:FireServer(self.model, Rescue.LAND_CRASH)
		end
	end
end

-- Impacts: velocity changes the aerodynamic/gear forces cannot explain came from a
-- collision. Attribute them to components that were in contact, at those points.
function FlightController:detectImpacts(dt: number, cf: CFrame, v: Vector3, w: Vector3, fWorld: Vector3, mass: number)
	local fm = self.fm
	local prevV, prevW = self.prevV, self.prevW
	local expectedAccel = self.prevAccel
	self.prevAccel = fWorld / mass + Vector3.new(0, -Units.G, 0)
	if not prevV or not prevW then
		return
	end
	if self.time - (self.startTime or 0) < 1.0 then
		return -- let the aircraft settle after spawning
	end
	local dvUnexpected = (v - prevV) - expectedAccel * dt
	local dw = w - prevW
	local now = self.time
	local hitSomething = false
	local maxDv = 0
	for comp, ref in self.compRefs do
		local last = self.lastTouch[comp]
		if last and now - last < 0.15 and Damage.isAttached(fm.damage, comp) then
			local rWorld = cf:VectorToWorldSpace(ref)
			local dvp = (dvUnexpected + dw:Cross(rWorld)).Magnitude
			if dvp > 1.5 then
				self.lastImpact[comp] = dvp
				Damage.applyImpact(fm.damage, comp, dvp)
				hitSomething = true
				maxDv = math.max(maxDv, dvp)
				local point = self.lastContactPoint[comp] or ref
				local dvWorld = dvUnexpected + dw:Cross(rWorld)
				self:crashResponse(comp, point, dvWorld, dvp, cf, v, w, true)
				if dvp > 4 then
					local pos = cf:PointToWorldSpace(point * SPM)
					Effects.sparks(pos, dvp / 4)
					Effects.dust(pos, dvp / 5)
				end
			end
		end
		-- Sliding contact wear (belly landings, engine pods on the runway, ...)
		if (self.touchCount[comp] or 0) > 0 and last and now - last < 1.5 then
			local rWorld = cf:VectorToWorldSpace(ref)
			local speed = (v + w:Cross(rWorld)).Magnitude
			if speed > 3 then
				Damage.applyScrape(fm.damage, comp, speed, dt)
				if math.random() < dt * 12 then
					local pos = cf:PointToWorldSpace((self.lastContactPoint[comp] or ref) * SPM) + Vector3.new(0, -2, 0)
					if speed > 20 then
						local vp = v + w:Cross(rWorld)
						Effects.sparkShower(pos, -vp, speed / 25)
					else
						Effects.sparks(pos, speed / 20)
					end
				end
			end
		end
	end
	-- Hard hit without a reported contact (very fast impacts): blame the leading side.
	local mag = dvUnexpected.Magnitude
	if not hitSomething and mag > 7 then
		local dir = -dvUnexpected.Unit
		local best, bestDot = nil, -math.huge
		for comp, ref in self.compRefs do
			if Damage.isAttached(fm.damage, comp) then
				local d = cf:VectorToWorldSpace(ref):Dot(dir)
				if d > bestDot then
					best, bestDot = comp, d
				end
			end
		end
		if best then
			self.lastImpact[best] = mag
			Damage.applyImpact(fm.damage, best, mag)
			maxDv = mag
			self:crashResponse(best, self.compRefs[best], dvUnexpected, mag, cf, v, w, false)
		end
	end
	if maxDv > 0 then
		self.impactCount += 1
		self.impactDv = maxDv
		-- hardest hit in the last moment, for the crash explosion/crater size
		if maxDv >= (self.peakDv or 0) or self.time - (self.peakDvTime or -math.huge) > 1.5 then
			self.peakDv, self.peakDvTime = maxDv, self.time
		end
	end
	if maxDv > 5 then
		Effects.shake(math.clamp(maxDv / 25, 0.1, 1.5))
	end
	-- Water spray
	if fm.result.waterImpact > 2 then
		Effects.spray(cf.Position + Vector3.new(0, -4, 0), fm.result.waterImpact / 3)
	end
end

-- Dents (server), break points and shards for one localised impact.
--   point: body metres; dvWorld: world-frame velocity change (m/s) at the contact.
--   v, w: world velocity (m/s) and angular velocity (rad/s) of the aircraft.
function FlightController:crashResponse(comp: string, point: Vector3, dvWorld: Vector3, dv: number, cf: CFrame, v: Vector3, w: Vector3, allowSection: boolean)
	local fm = self.fm
	local prof = Crash.profiles(self.cfg, Crash.crashToughness(self.toughness))[comp]
	if not prof then
		return
	end
	local dirBody = cf:VectorToObjectSpace(dvWorld)
	if dirBody.Magnitude > 1e-6 then
		dirBody = dirBody.Unit
	else
		dirBody = Vector3.zero
	end
	if dv > prof.dentThreshold then
		local last = self.lastImpactReport[comp]
		if not last or self.time - last >= GameConfig.crash.impactReportMinInterval then
			self.lastImpactReport[comp] = self.time
			self.remotes.ReportImpact:FireServer(self.model, comp, point, dirBody, dv)
		end
	end
	local c = fm.damage.components[comp]
	if allowSection and c then
		-- With break-apart off (default), sections only tear off in truly extreme hits.
		local tearDv = if GameConfig.crash.breakApart then dv else dv / GameConfig.crash.extremeSectionFactor
		local sec = Crash.sectionToBreak(prof, { point.X, point.Y, point.Z }, tearDv, c.sectionsLost)
		if sec then
			Damage.breakSection(fm.damage, comp, sec.id, sec.lost)
			self.lastImpact[comp] = dv
		end
	end
	local rWorld = cf:VectorToWorldSpace(point)
	local pos = cf:PointToWorldSpace(point * SPM)
	local velStuds = (v + w:Cross(rWorld)) * SPM
	local n = Crash.shardCount(prof, dv)
	if n > 0 then
		Effects.shards(pos, velStuds, n)
	end
	if dv > 6 then
		Effects.sparkShower(pos, dvWorld, dv / 6 * prof.sparkScale) -- sprays back off the obstacle
	end
end

-- Water bomber: show the curtain or the scoop spray, and tell the server where the
-- water lands (it decides which fires that reaches).
function FlightController:waterBomber(dt: number, cf: CFrame, r: any)
	local core = self.core
	local vel = core.AssemblyLinearVelocity
	self.fxTimer -= dt
	local bh = self.cfg.geometry.fuselage.boatHull
	local belly = cf:PointToWorldSpace(Vector3.new(0, (bh and bh.keelY or -1.5) - 0.3, 0) * SPM)
	if r.dropping then
		self.dropKg += r.dropRate * dt
		if self.fxTimer <= 0 then
			self.fxTimer = 0.08
			Effects.waterCurtain(belly, vel, r.dropRate / self.cfg.waterTank.dropRate)
		end
	elseif r.scooping and self.fxTimer <= 0 then
		self.fxTimer = 0.12
		local probes = cf:PointToWorldSpace(Vector3.new(0, bh and bh.keelY or -1.5, (bh and bh.probesZ) or 2) * SPM)
		Effects.spray(probes, 1.2)
	end
	self.dropTimer += dt
	if self.dropKg > 0 and (self.dropTimer >= 0.25 or not r.dropping) then
		self.dropTimer = 0
		local x, z = Wildfire.impactPoint(belly.X, belly.Y, belly.Z, vel.X, vel.Z, self.groundY)
		local heightM = math.max(0, (belly.Y - self.groundY) * MPS)
		self.remotes.WaterDrop:FireServer(self.model, x, z, self.dropKg, heightM)
		self.dropKg = 0
	end
end

local SYS_RATE = 0.25
function FlightController:reportSystems(dt: number)
	self.systemsTimer += dt
	if self.systemsTimer < SYS_RATE then
		return
	end
	self.systemsTimer = 0
	local fm = self.fm
	local data = {
		GearDown = fm.gearCommand,
		Flaps = math.floor(fm.flapPos * 10 + 0.5) / 10,
		Speedbrake = math.floor(fm.speedbrakePos * 10 + 0.5) / 10,
		ParkingBrake = self.ctl.parkingBrake,
		EnginesRunning = fm:enginesRunning(),
		N1_1 = math.floor(fm.engines[1] and fm.engines[1].n1 or 0),
		N1_2 = math.floor(fm.engines[2] and fm.engines[2].n1 or 0),
		Reverse = (fm.engines[1] and fm.engines[1].reverser or 0) > 0.5,
		Crashed = self.crashed,
	}
	local key = HttpService:JSONEncode(data)
	if key ~= self.lastSystems then
		self.lastSystems = key
		self.remotes.ReportSystems:FireServer(self.model, data)
	end
end

function FlightController:updateTelemetry(cf: CFrame, v: Vector3, r: any, raw: any)
	local t = self.telemetry
	local fm = self.fm
	local look = cf.LookVector
	local pitch, bank = Assist.attitude(self.env.ux, self.env.uy, self.env.uz)
	-- what the airspeed indicator shows (a blocked pitot tube lies); iasTrue is real
	t.ias = (r.iasIndicated or r.ias) * Units.KTS_PER_MPS
	t.iasTrue = r.ias * Units.KTS_PER_MPS
	t.mach = r.mach or 0
	t.tas = r.tas * Units.KTS_PER_MPS
	t.gs = Vector3.new(v.X, 0, v.Z).Magnitude * Units.KTS_PER_MPS
	t.altFt = cf.Position.Y * MPS * Units.FT_PER_M
	t.raFt = math.max(0, self.env.agl) * Units.FT_PER_M
	t.vsFpm = v.Y * Units.FPM_PER_MPS
	t.heading = Units.headingFromXZ(look.X, look.Z)
	t.track = if t.gs > 5 then Units.headingFromXZ(v.X, v.Z) else t.heading
	t.pitch = math.deg(pitch)
	t.bank = math.deg(bank)
	t.aoa = math.deg(r.alpha)
	t.beta = math.deg(r.beta)
	t.wingAlpha = math.deg(r.wingAlpha or 0)
	t.stallAlpha = math.deg(r.stallAlpha or 0)
	t.gLoad = r.gLoad
	t.lift, t.drag, t.thrust = r.lift, r.drag, r.thrust
	t.stall, t.stallWarning = r.stall, r.stallWarning
	t.onGround = r.onGround
	t.inWater = r.inWater
	-- what the engines are actually given (Easy mode's speed floor can add power)
	t.throttle = self.ctl.throttle
	t.throttleAuto = self.ctl.throttle > raw.throttle + 0.02
	if not self.engineIndex then
		self.engineIndex = {}
		for i, ecfg in self.cfg.engines do
			self.engineIndex[ecfg.component] = i
		end
	end
	t.engineIndex, t.engineCount = self.engineIndex, #self.cfg.engines
	t.n1 = {}
	for i, e in fm.engines do
		t.n1[i] = { n1 = e.n1, running = e.running, starting = e.starting, failed = e.failed, reverser = e.reverser, afterburner = e.afterburner, ram = e.cfg.ramjet ~= nil }
	end
	t.flapLabel = self.cfg.aero.flaps.labels[math.clamp(math.floor(fm.flapPos + 0.5), 1, #self.cfg.aero.flaps.labels)]
	t.flapCmd = self.cfg.aero.flaps.labels[self.ctl.flaps]
	local vt = self.cfg.vtol
	t.vtol = vt ~= nil and not self.cfg.helicopter
	t.helicopter = self.cfg.helicopter ~= nil
	if t.helicopter then
		t.rotorRpm = r.rotorRpm or 0
		t.autorotating = r.autorotating == true
		t.tailRotorLost = r.tailRotorLost == true
	end
	if t.vtol then
		t.nozzleDeg = fm.nozzle * (vt.maxDeg or 90)
		t.nozzleCmdDeg = (self.input.raw.nozzle or 0) * (vt.maxDeg or 90)
		t.nozzleName = if vt.crossShaft then "ROTORS" else "NOZZLES"
		t.hovering = Assist.hovering(fm)
	end
	t.flapPos = fm.flapPos
	t.gearExt = fm.gearExtension
	t.gearCmd = fm.gearCommand
	t.brake = self.ctl.brake
	t.parkingBrake = self.ctl.parkingBrake
	t.speedbrake = fm.speedbrakePos
	t.trim = r.trim or self.ctl.trim -- includes a trim runaway
	t.cabinWarning, t.hypoxia, t.surging = r.cabinWarning, r.hypoxia or 0, r.surging
	t.assist = self.assist.mode
	t.fuel = fm.fuel
	t.fuelFlow = r.fuelFlow
	t.waterTank = self.cfg.waterTank
	t.autopilot = if self.autopilot then { mode = self.autopilot.mode, message = self.autopilot.message } else nil
	t.captain = if self.captain then { phase = self.captain.phase, message = self.captain.message, dest = self.captain.destName } else nil
	t.notice = self.notice
	t.water = fm.water
	t.scooping, t.dropping, t.refilling = r.scooping, r.dropping, r.refilling
	t.crashed = self.crashed
	t.sinking = if self.sink then { kind = self.sink.kind, left = Rescue.secondsLeft(self.sink.kind, self.sink.t) } else nil
	t.fault = r.fault
	t.ownership = if self.core.ReceiveAge == 0 then "client (local)" else "server/other"
	t.wheels = r.wheelsOnGround
	t.gears = fm.gears
	t.damage = fm.damage
	t.failures = fm.failures
	t.wind = self.lastWind
	t.position = cf.Position
	t.touchdownFlash = self.touchdownFlash
	t.time = self.time
	t.speeds = self.cfg.speeds
end

function FlightController:updateVisuals(dt: number)
	local fm, cfg = self.fm, self.cfg
	local flapDeg = FlightModel.notchLerp(cfg.aero.flaps.deflectionDeg, fm.flapPos)
	for _, m in self.surfaces do
		if not m.Parent or not m:IsDescendantOf(self.model) then
			continue
		end
		local kind = m:GetAttribute("Surface")
		local side = (m:GetAttribute("Side") :: number?) or 1
		local angle = 0
		if kind == "Aileron" then
			angle = -side * fm.aileron
		elseif kind == "Flap" then
			angle = math.rad(flapDeg)
		elseif kind == "Elevator" then
			angle = -(fm.elevator + self.ctl.trim * cfg.aero.trim.maxDeflection)
		elseif kind == "Rudder" then
			angle = fm.rudder
		elseif kind == "Spoiler" then
			angle = -math.rad(50) * fm.speedbrakePos
		elseif kind == "Nozzle" then
			-- VTOL nozzles / tiltrotor nacelles: back (or forward) -> down (or up)
			angle = fm.nozzle * math.rad(cfg.vtol and cfg.vtol.maxDeg or 90)
		end
		m.Transform = CFrame.Angles(angle, 0, 0)
	end
	-- Gear: retraction rotation + strut compression
	for name, m in self.gearMotors do
		if not m.Parent or not m:IsDescendantOf(self.model) then
			continue
		end
		local gc = self.gearCfg[name]
		local u = gc.cfg
		local gs = fm.gears[gc.index]
		local a = math.rad(u.retractAngleDeg) * (1 - fm.gearExtension)
		if Damage.state(fm.damage, u.component) == "failed" then
			-- Collapsed leg: buckled most of the way up and squashed to the stop.
			a = math.max(a, math.rad(u.retractAngleDeg) * 0.6)
			gs = { compression = u.travel, steer = gs.steer }
		end
		local rot = if u.retractAxis == "x" then CFrame.Angles(a, 0, 0) else CFrame.Angles(0, 0, a)
		local comp = math.min(gs.compression, u.travel) * SPM
		local steer = CFrame.Angles(0, -gs.steer, 0)
		m.Transform = rot * CFrame.new(0, comp, 0) * steer
	end
	-- Fans
	for _, f in self.fans do
		local e = fm.engines[f.index]
		if e and f.motor.Parent and f.motor:IsDescendantOf(self.model) then
			-- a helicopter's rotors turn with the rotor speed (they windmill with the
			-- engines off, in an autorotation), everything else with its engine's N1
			local rate = if cfg.helicopter then (fm.rotor or 0) * 0.85 else e.n1 / 100
			f.angle = (f.angle + rate * 9 * f.scale * dt) % (math.pi * 2)
			f.motor.Transform = CFrame.Angles(f.angle, 0, 0)
		end
	end
	-- Failure smoke
	for i, e in fm.engines do
		local comp = cfg.engines[i].component
		local sm = self.smoke[comp]
		if sm then
			sm.Enabled = e.failed and Damage.isAttached(fm.damage, comp)
		end
	end
	if self.landingLight then
		self.landingLight.Enabled = fm.gearExtension > 0.9
	end
	-- Afterburner flames: fade in with reheat, with a little flicker
	for _, ab in self.afterburners do
		local e = fm.engines[ab.index]
		if ab.part.Parent and ab.part:IsDescendantOf(self.model) then
			local k = if e then e.afterburner else 0
			ab.part.Transparency = if k < 0.02 then 1 else 1 - k * (0.55 + 0.15 * math.random())
			if ab.light then
				ab.light.Brightness = k * 4
			end
		end
	end
end

return FlightController
