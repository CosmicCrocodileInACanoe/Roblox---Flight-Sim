--!strict
-- Server authority for aircraft: spawn/reset, seating and network ownership, validation
-- of client reports (damage, systems), detachment into physical debris with budgets,
-- and motion sanity checks. The owning client simulates its own aircraft's physics
-- (smooth, responsive flight); the server never trusts client-reported rewards.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Registry = require(Shared.AircraftRegistry)
local Airports = require(Shared.Airports)
local GameConfig = require(Shared.GameConfig)
local Units = require(Shared.Units)
local Assist = require(Shared.Assist)
local Selection = require(Shared.Selection)
local Stunts = require(Shared.Stunts)
local AircraftBuilder = require(Shared.AircraftBuilder)
local Hangar = require(Shared.Hangar)
local Airlines = require(Shared.Airlines)
local CrashService = require(script.Parent.CrashService)
local CraterService = require(script.Parent.CraterService)
local EmergencyService = require(script.Parent.EmergencyService)
local EjectService = require(script.Parent.EjectService)
local SkydiveService = require(script.Parent.SkydiveService)
local Rescue = require(Shared.Rescue)
local Crash = require(Shared.Crash)
local WorldGen = require(Shared.WorldGen)

local AircraftService = {}

local remotes: Folder
local aircraftFolder: Folder
local debrisFolder: Folder
local onTelemetry: ((Player, any, any) -> ())? = nil
local regionGate: any = nil
local onSpawned: ((Player, any, any) -> ())? = nil

type PlayerState = {
	pendingSpawn: any?,
	aircraft: Model?,
	options: any?,
	lastSpawn: number,
	lastRepair: number?,
	debris: { { model: Model, t: number } },
	samples: { { t: number, pos: Vector3, vel: Vector3 } },
	damageBudget: number,
	systemsBudget: number,
	systems: any,
	protectedUntil: number,
	exited: boolean,
	seated: boolean?, -- the pilot has sat in this aircraft's seat at least once
}

local states: { [Player]: PlayerState } = {}
local allDebris: { { model: Model, t: number, owner: Player? } } = {}

local VALID_STATES = { normal = true, degraded = true, failed = true, detached = true }

local function getState(p: Player): PlayerState
	local s = states[p]
	if not s then
		s = {
			aircraft = nil, options = nil, lastSpawn = -math.huge, debris = {}, samples = {},
			damageBudget = 0, systemsBudget = 0, systems = {}, protectedUntil = 0, exited = false,
		}
		states[p] = s
	end
	return s
end

local function notify(p: Player, text: string)
	(remotes:FindFirstChild("Notify") :: RemoteEvent):FireClient(p, text)
end
AircraftService.notify = notify

-- Gear height: CoM height above ground when resting on the gear (metres).
local function restHeight(cfg: any): number
	local u = cfg.gear.units[2] -- fallback
	for _, g in cfg.gear.units do
		if g.brakes then -- the first main gear leg
			u = g
			break
		end
	end
	return -(u.pos[2] - u.strutLength - u.wheelRadius) - u.staticCompression * u.travel
end

local function setCollisionGroup(model: Instance, group: string)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = group
		end
	end
end

local function destroyDebrisOf(p: Player)
	local s = getState(p)
	for _, d in s.debris do
		if d.model.Parent then
			d.model:Destroy()
		end
	end
	s.debris = {}
end

local function destroyAircraft(p: Player)
	local s = getState(p)
	EmergencyService.clear(p) -- the responders go home
	if s.aircraft then
		s.aircraft:Destroy()
		s.aircraft = nil
	end
	if p.Parent then
		p.ReplicationFocus = nil
	end
	s.samples = {}
	s.systems = {}
end

-- Options validation --------------------------------------------------------------
-- The default aircraft if the request names none (or a locked/unknown one).
local function defaultAircraftId(): string
	local cfg = Registry.get("kestrel72")
	if cfg and cfg.unlocked then
		return "kestrel72"
	end
	return Selection.flyableAircraft(Registry)[1]
end

local function sanitizeOptions(raw: any, p: Player?): any?
	if type(raw) ~= "table" then
		return nil
	end
	-- Any unlocked registry aircraft, or your own plane from the hangar; anything else
	-- falls back to the default type.
	local aircraftId = defaultAircraftId()
	if type(raw.aircraftId) == "string" then
		local c = Registry.get(raw.aircraftId)
		local mine = not Hangar.isCustomId(raw.aircraftId) or (p ~= nil and Hangar.ownerOf(raw.aircraftId) == p.UserId)
		if c and c.unlocked and mine then
			aircraftId = raw.aircraftId
		end
	end
	local cfg = Registry.get(aircraftId)
	if not cfg then
		return nil
	end
	local mode = "free"
	for _, m in GameConfig.modes do
		if raw.mode == m.id then
			mode = m.id
		end
	end
	-- Stunts always flies the stunt plane, whatever the aircraft picker says.
	if mode == Stunts.MODE then
		local stuntCfg = Registry.get(Registry.stuntAircraftId)
		if stuntCfg then
			aircraftId = Registry.stuntAircraftId
			cfg = stuntCfg
		end
	end
	local assist = "easy"
	for _, m in Assist.MODES do
		if raw.assist == m then
			assist = m
		end
	end
	-- Departure airport: as asked, else the requested spawn's airport, else the first.
	local requested = if type(raw.spawnId) == "string" then Airports.getSpawn(raw.spawnId) else nil
	local airport = Airports.order[1]
	if type(raw.airport) == "string" and Airports.list[raw.airport] then
		airport = raw.airport
	elseif requested and requested.kind ~= "air" and Airports.list[requested.airport] then
		airport = requested.airport
	end
	local destination = nil
	if type(raw.destination) == "string" and Airports.list[raw.destination] then
		destination = raw.destination
	end
	-- The spawn must be one the menu offers for this airport, aircraft and mode (so a big
	-- aircraft never gets a stand or runway it doesn't fit); otherwise the first runway.
	local passenger = raw.passenger == true and mode ~= Stunts.MODE
	local sp
	if passenger then
		sp, destination = Selection.resolvePassenger(raw.spawnId, airport, cfg, mode, destination)
	else
		sp = Selection.resolveSpawn(raw.spawnId, airport, cfg, mode, destination)
	end
	if not sp then
		return nil
	end
	local failures = {}
	if mode == "sandbox" and type(raw.failures) == "table" then
		for _, f in GameConfig.failures do
			if raw.failures[f.id] == true then
				failures[f.id] = true
			end
		end
	end
	return {
		aircraftId = aircraftId,
		airport = airport,
		spawnId = sp.id,
		mode = mode,
		assist = assist,
		destination = destination,
		failures = failures,
		airlineId = Airlines.sanitize(raw.airlineId),
		passenger = passenger, -- riding along: a captain flies (Shared/Captain)
	}
end

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function groundBelow(x: number, z: number, fromY: number): number?
	rayParams.FilterDescendantsInstances = { aircraftFolder, debrisFolder }
	local r = Workspace:Raycast(Vector3.new(x, fromY + 200, z), Vector3.new(0, -2000, 0), rayParams)
	return if r then r.Position.Y else nil
end

-- Wingspan (metres) of a spawned aircraft model, for spacing checks.
local function modelSpanM(model: Model): number
	local id = model:GetAttribute("AircraftId")
	local cfg = if type(id) == "string" then Registry.get(id) else nil
	if not cfg then
		return 40
	end
	return (Selection.dimensions(cfg))
end

-- Is another player's aircraft parked close enough to this spot that an aircraft with
-- wingspan `spanM` would overlap it? The radius grows with both aircraft's size.
local function spotOccupied(x: number, z: number, spanM: number, except: Player): boolean
	for p, s in states do
		if p ~= except and s.aircraft and s.aircraft.PrimaryPart then
			local pos = s.aircraft.PrimaryPart.Position
			local needM = (spanM + modelSpanM(s.aircraft)) * 0.5 + 5
			local radius = math.max(160, needM * Units.STUDS_PER_METER)
			if (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(x, 0, z)).Magnitude < radius then
				return true
			end
		end
	end
	return false
end

-- Choose the spawn, moving to a free slot when the requested one is taken. A taken
-- runway start tries the other runway end before falling back to a free gate; only
-- spots that fit this aircraft (Selection.spawnList) are considered.
local function resolveSpawn(p: Player, options: any, cfg: any): any
	local sp = (Airports.getSpawn(options.spawnId) or Stunts.getSpawn(options.spawnId) or Selection.findWaterSpawn(options.spawnId)) :: any
	local spanM = (Selection.dimensions(cfg))
	if sp.kind == "water" then
		-- Everyone's water start is the same spot. Once spawn protection ends, two
		-- seaplanes floating inside each other would collide, so move along the line
		-- abreast to the first clear stretch of open sea.
		if not spotOccupied(sp.x, sp.z, spanM, p) then
			return sp
		end
		local h = math.rad(sp.heading)
		local rx, rz = math.cos(h), math.sin(h) -- perpendicular to the take-off heading
		local step = math.max(160, (spanM + 25) * Units.STUDS_PER_METER)
		for i = 1, 12 do
			local off = math.ceil(i / 2) * step * (if i % 2 == 1 then 1 else -1)
			local x, z = sp.x + rx * off, sp.z + rz * off
			if WorldGen.meshHeight(x, z) < WorldGen.SEA_LEVEL - 25 and not spotOccupied(x, z, spanM, p) then
				local alt = table.clone(sp)
				alt.x, alt.z = x, z
				return alt
			end
		end
		return sp
	end
	if sp.kind ~= "gate" and sp.kind ~= "runway" then
		return sp
	end
	if not spotOccupied(sp.x, sp.z, spanM, p) then
		return sp
	end
	-- (a captain can't start from a gate, so a passenger flight never moves to one)
	local list = (if options.passenger then Selection.passengerSpawns else Selection.spawnList)(options.airport, cfg, options.mode, options.destination)
	local order = if sp.kind == "runway" then { "runway", "gate" } else { "gate", "runway" }
	for _, kind in order do
		for _, alt in list do
			if alt.kind == kind and alt.id ~= sp.id and not spotOccupied(alt.x, alt.z, spanM, p) then
				if kind ~= sp.kind then
					notify(p, if kind == "gate" then "Runways are busy, starting at a gate instead." else "Gates are full, starting on the runway instead.")
				end
				return alt
			end
		end
	end
	return sp
end

local placeAircraft: (Player, PlayerState, any, any, any, CFrame, boolean) -> ()
local retireWreck: (Player) -> ()

-- Seat the pilot. A humanoid still marked as sitting (its last seat was just destroyed,
-- as on a reset) can ignore Seat:Sit, so stand it up first and retry for a moment.
local function sitPilot(seat: Seat, humanoid: Humanoid, character: Model?)
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local function attempt()
		humanoid.Sit = false
		if hrp then
			for _, j in hrp:GetJoints() do
				if j.Name == "SeatWeld" and j:IsA("JointInstance") then
					j:Destroy() -- left over from a seat that no longer exists
				end
			end
			-- next to the seat first, so Sit() never drags the character across the map
			hrp.CFrame = seat.CFrame + Vector3.new(0, 3, 0)
			-- and still: after a restart the character is still moving at the old
			-- flight's speed, which would shove the new aircraft off its spot (and
			-- close the boarding doors before anyone got on)
			hrp.AssemblyLinearVelocity = Vector3.zero
			hrp.AssemblyAngularVelocity = Vector3.zero
		end
		seat:Sit(humanoid)
	end
	attempt()
	task.spawn(function()
		for _ = 1, 15 do
			task.wait(0.1)
			if not seat.Parent or not humanoid.Parent or humanoid.Health <= 0 or seat.Occupant == humanoid then
				return
			end
			attempt()
		end
	end)
end

function AircraftService.spawn(p: Player, rawOptions: any)
	local s = getState(p)
	local now = os.clock()
	if now - s.lastSpawn < GameConfig.rateLimits.spawnSeconds then
		return
	end
	if ReplicatedStorage:GetAttribute("WorldReady") ~= true then
		-- hold the latest request and serve it as soon as the world is ready
		local first = s.pendingSpawn == nil
		s.pendingSpawn = rawOptions
		notify(p, "The world is still being built. Your flight starts as soon as it is ready...")
		if first then
			task.spawn(function()
				while ReplicatedStorage:GetAttribute("WorldReady") ~= true do
					ReplicatedStorage:GetAttributeChangedSignal("WorldReady"):Wait()
				end
				local o = s.pendingSpawn
				s.pendingSpawn = nil
				if o ~= nil and p.Parent then
					s.lastSpawn = -math.huge
					AircraftService.spawn(p, o)
				end
			end)
		end
		return
	end
	local options = sanitizeOptions(rawOptions, p)
	if not options then
		notify(p, "Spawn request rejected.")
		return
	end
	-- A world region is built the first time someone heads there: wait for it, then go.
	if regionGate then
		local spawnPoint = Airports.getSpawn(options.spawnId)
		local need = { options.airport, options.destination, if spawnPoint then spawnPoint.airport else nil }
		local pending = regionGate.pendingFor(need)
		if pending then
			local first = s.pendingSpawn == nil
			s.pendingSpawn = rawOptions
			notify(p, `Building {pending.name} for the first time on this server. Your flight starts as soon as it is ready...`)
			if first then
				task.spawn(function()
					regionGate.waitFor(need)
					local o = s.pendingSpawn
					s.pendingSpawn = nil
					if o ~= nil and p.Parent then
						s.lastSpawn = -math.huge
						AircraftService.spawn(p, o)
					end
				end)
			end
			return
		end
	end
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		notify(p, "Waiting for your character to load...")
		return
	end
	s.lastSpawn = now
	s.options = options
	s.exited = false
	SkydiveService.forget(p) -- (off a skydive plane: the fresh character below unseats them)

	-- A crashed aircraft stays where it fell, with its debris, until Fix all.
	local hadAircraft = s.aircraft ~= nil
	retireWreck(p)
	destroyAircraft(p)
	-- Coming from another flight (R, or FLY again): a fresh character, exactly as for the
	-- first flight. Reusing the old one brought its seated state and the old flight's
	-- speed into the new cockpit: it bounced out of the seat, which parked (froze) the new
	-- aircraft, jolted it around the tarmac, kept the flight controller from starting (the
	-- panel read idle with the engines off) and stopped the passengers boarding.
	if hadAircraft or humanoid.SeatPart ~= nil or humanoid.Sit then
		p:LoadCharacter()
		if not p.Parent or not p.Character then
			return
		end
	end

	local cfg = Registry.get(options.aircraftId)
	local sp = resolveSpawn(p, options, cfg)
	local y = sp.y
	if sp.kind == "gate" or sp.kind == "runway" then
		local gy = groundBelow(sp.x, sp.z, sp.y)
		y = (gy or sp.y) + restHeight(cfg) * Units.STUDS_PER_METER + 0.3
	elseif sp.kind == "water" then
		-- seaplanes and amphibians: floating level on the floats or hull
		y = WorldGen.SEA_LEVEL + Rescue.waterRestHeight(cfg) * Units.STUDS_PER_METER + 0.2
	end
	local cf = CFrame.new(sp.x, y, sp.z) * CFrame.Angles(0, -math.rad(sp.heading), 0) * CFrame.Angles(math.rad(sp.pitchDeg or 0), 0, 0)
	placeAircraft(p, s, options, cfg, sp, cf, false)
end

-- Build the aircraft at `cf`, seat the pilot and hand it to the client. `repaired`
-- (Fix all) keeps the current mission/race going instead of starting a new one.
placeAircraft = function(p: Player, s: PlayerState, options: any, cfg: any, sp: any, cf: CFrame, repaired: boolean)
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	local model = AircraftBuilder.build(Airlines.apply(cfg, options.airlineId), cf)
	model.Name = `{cfg.displayName} ({p.Name})`
	model:SetAttribute("OwnerUserId", p.UserId)
	model:SetAttribute("Airline", options.airlineId)
	model:SetAttribute("SpawnId", sp.id)
	model:SetAttribute("SpawnSpeed", sp.speed)
	model:SetAttribute("SpawnKind", sp.kind)
	model:SetAttribute("EnginesRunning", sp.enginesRunning)
	model:SetAttribute("GearDown", sp.gearDown)
	model:SetAttribute("Flaps", sp.flaps)
	model:SetAttribute("Throttle", sp.throttle)
	model:SetAttribute("Mode", options.mode)
	model:SetAttribute("Assist", options.assist)
	model:SetAttribute("Toughness", Assist.toughness(options.assist))
	model:SetAttribute("Failures", HttpService:JSONEncode(options.failures))
	model:SetAttribute("Destination", options.destination or "")
	setCollisionGroup(model, "AircraftProtected")
	s.protectedUntil = os.clock() + GameConfig.spawnProtectionSeconds
	model.Parent = aircraftFolder
	s.aircraft = model

	local seat = model:FindFirstChild("PilotSeat", true) :: Seat
	s.seated = false
	;(s :: any).pilotCharacter = character
	EjectService.cleanup(p) -- off the parachute (a new flight after ejecting)
	sitPilot(seat, humanoid, character)
	-- stream the world around the aircraft, not wherever the character started
	p.ReplicationFocus = model.PrimaryPart

	;(remotes:FindFirstChild("AircraftAssigned") :: RemoteEvent):FireClient(p, model, options, sp, repaired)
	if onSpawned and not repaired then
		onSpawned(p, options, sp)
	end
end

-- Fix all ------------------------------------------------------------------------------
-- Every part back on and good as new, right where the aircraft is. The Core (the only
-- massive part: forces, velocity, network owner) and the pilot's seat stay, and a fresh
-- copy of every component is welded back onto the Core. Dents, bends, collapses and torn
-- off parts (debris) are gone, and the flight just carries on.
local DAMAGE_ATTRS = { "Dmg_", "Health_", "BendDeg_", "CrushM_", "Collapsed_", "Section_", "OnFire_", "FireCount" }

local function clearDamageAttributes(model: Model)
	for name in model:GetAttributes() do
		for _, prefix in DAMAGE_ATTRS do
			if string.sub(name, 1, #prefix) == prefix then
				model:SetAttribute(name, nil)
				break
			end
		end
	end
	model:SetAttribute("Exploded", nil)
	model:SetAttribute("Failures", "{}")
end
AircraftService.clearDamageAttributes = clearDamageAttributes

-- The pilot's seat, wherever it is now: on the aircraft, or in a torn-off nose.
local function findSeat(s: PlayerState, model: Model): Seat?
	local seat = model:FindFirstChild("PilotSeat", true)
	if seat and seat:IsA("Seat") then
		return seat
	end
	for _, d in s.debris do
		local ds = d.model.Parent and d.model:FindFirstChild("PilotSeat", true)
		if ds and ds:IsA("Seat") then
			return ds
		end
	end
	return nil
end

local function repairInPlace(p: Player, s: PlayerState, model: Model, cfg: any): boolean
	local core = model.PrimaryPart
	if not core or not core.Parent then
		return false
	end
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = findSeat(s, model)
	local keepSeat = seat ~= nil and humanoid ~= nil and seat.Occupant == humanoid
	-- (in the same airline's colours)
	local fresh = AircraftBuilder.build(Airlines.apply(cfg, Airlines.sanitize(model:GetAttribute("Airline"))), core.CFrame)
	local freshCore = fresh.PrimaryPart :: BasePart
	local freshSeat = fresh:FindFirstChild("PilotSeat", true) :: Seat
	-- Joints to the fresh Core go to the real one (same pose, so the offsets match).
	for _, d in fresh:GetDescendants() do
		if d:IsA("WeldConstraint") or d:IsA("JointInstance") then
			local j = d :: any
			if j.Part0 == freshCore then
				j.Part0 = core
			end
			if j.Part1 == freshCore then
				j.Part1 = core
			end
		end
	end
	if keepSeat and seat then
		-- unhook the seat (and the pilot sitting in it) from the old structure
		for _, j in seat:GetChildren() do
			if j:IsA("WeldConstraint") then
				j:Destroy()
			end
		end
		seat.Parent = model
	end
	for _, c in model:GetChildren() do
		if c ~= core and c ~= seat then
			c:Destroy()
		end
	end
	core.Size = freshCore.Size
	core.CustomPhysicalProperties = freshCore.CustomPhysicalProperties
	for _, c in fresh:GetChildren() do
		if c ~= freshCore then
			c.Parent = model
		end
	end
	if keepSeat and seat then
		local comp = freshSeat.Parent :: Model
		seat.CFrame = freshSeat.CFrame -- the pilot comes along on the seat weld
		freshSeat:Destroy()
		seat.Parent = comp
		local w = Instance.new("WeldConstraint")
		w.Name = "Weld"
		w.Part0 = comp.PrimaryPart
		w.Part1 = seat
		w.Parent = seat
	elseif humanoid then
		s.seated = false
		sitPilot(freshSeat, humanoid, character)
	end
	fresh:Destroy()
	destroyDebrisOf(p) -- the torn-off parts are back on the aircraft
	clearDamageAttributes(model)
	-- Late damage reports about the old parts must not break the new ones.
	model:SetAttribute("RepairedAt", os.clock())
	setCollisionGroup(model, "AircraftProtected")
	s.protectedUntil = os.clock() + GameConfig.spawnProtectionSeconds
	if not core.Anchored then
		pcall(function()
			core:SetNetworkOwner(p)
		end)
	end
	;(remotes:FindFirstChild("AircraftRepaired") :: RemoteEvent):FireClient(p, model)
	return true
end

-- Fallback when there is nothing left to repair in place: a new aircraft right here.
local function rebuildHere(p: Player, s: PlayerState, old: Model, options: any, cfg: any)
	local core = old.PrimaryPart :: BasePart
	local cf = core.CFrame
	local v = core.AssemblyLinearVelocity * Units.METERS_PER_STUD
	local sys = s.systems or {}
	local look = cf.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(0, 0, -1)
	end
	local heading = -math.deg(math.atan2(-flat.Unit.X, -flat.Unit.Z))
	local forward = v:Dot(look)
	local gy = groundBelow(cf.Position.X, cf.Position.Z, cf.Position.Y)
	if gy and gy < WorldGen.SEA_LEVEL then
		gy = WorldGen.SEA_LEVEL
	end
	local y = (gy or cf.Position.Y) + restHeight(cfg) * Units.STUDS_PER_METER + 0.3
	local sp = {
		id = "repair", kind = "air", x = cf.Position.X, y = cf.Position.Y, z = cf.Position.Z, heading = heading,
		pitchDeg = 0, speed = math.max(forward, 0), enginesRunning = sys.EnginesRunning ~= false,
		gearDown = sys.GearDown ~= false, flaps = if type(sys.Flaps) == "number" then sys.Flaps else 1,
		throttle = 0.5,
	}
	if forward < 25 then
		sp.kind, sp.y, sp.speed, sp.throttle = "runway", y, 0, 0
		cf = CFrame.new(sp.x, y, sp.z) * CFrame.Angles(0, -math.rad(heading), 0)
	end
	destroyAircraft(p)
	destroyDebrisOf(p)
	placeAircraft(p, s, options, cfg, sp, cf, true)
end

function AircraftService.repair(p: Player)
	local s = getState(p)
	local old = s.aircraft
	local options = s.options
	if not old or not options or not old.PrimaryPart then
		return
	end
	if old:GetAttribute("Pilotless") then
		-- the pilot ejected: Fix all would sit them back in it in mid-air
		notify(p, "You're not in the aircraft any more. Press R (or the menu) to fly again.")
		return
	end
	local now = os.clock()
	if now - (s.lastRepair or -math.huge) < GameConfig.crash.repairCooldown then
		return
	end
	s.lastRepair = now
	local cfg = Registry.get(old:GetAttribute("AircraftId") :: string)
	if not cfg then
		return
	end
	-- Menu failures are fixed too, for this flight and for R resets after it.
	options = table.clone(options)
	options.failures = {}
	s.options = options
	s.exited = false
	EmergencyService.clear(p)
	if not repairInPlace(p, s, old, cfg) then
		rebuildHere(p, s, old, options, cfg)
	end
	notify(p, "Fixed! Every part is back on and good as new.")
end

function AircraftService.reset(p: Player)
	local s = getState(p)
	local st = s :: any
	if s.options and not st.resetting then
		st.resetting = true
		-- (spawn gives the pilot a fresh character for the new aircraft)
		local ok, err = pcall(function()
			s.lastSpawn = -math.huge
			AircraftService.spawn(p, s.options)
		end)
		st.resetting = false
		if not ok then
			error(err, 0)
		end
	end
end

-- Client says its flight controller is running: release the aircraft to its physics.
local function onControllerReady(p: Player, model: any)
	local s = getState(p)
	if typeof(model) ~= "Instance" or model ~= s.aircraft then
		return
	end
	local core = (model :: Model).PrimaryPart
	if core and core.Anchored then
		core.Anchored = false
		core:SetNetworkOwner(p)
	end
end

-- Detachment ---------------------------------------------------------------------
local function trimDebris()
	-- global and per-player caps, oldest first
	table.sort(allDebris, function(a, b)
		return a.t < b.t
	end)
	local totalPieces = 0
	for _, d in allDebris do
		if d.model.Parent then
			totalPieces += 1
		end
	end
	while totalPieces > GameConfig.debris.maxPiecesTotal and #allDebris > 0 do
		local d = table.remove(allDebris, 1) :: any
		if d.model.Parent then
			d.model:Destroy()
			totalPieces -= 1
		end
	end
end

-- Count a debris model against the per-player and global caps, and schedule cleanup.
local function registerDebris(p: Player, debris: Model)
	local s = getState(p)
	local entry = { model = debris, t = os.clock(), owner = p }
	table.insert(s.debris, entry)
	table.insert(allDebris, entry)
	while #s.debris > GameConfig.debris.maxPiecesPerPlayer do
		local old = table.remove(s.debris, 1) :: any
		if old.model.Parent then
			old.model:Destroy()
		end
	end
	trimDebris()
	-- No timer: debris from a crash stays in the world until the owner presses Fix all
	-- (or leaves the game). Only the caps above remove the oldest pieces.
end

-- After a hard crash the wreck itself stays too when the pilot respawns (R, a new
-- flight, or a new character): it becomes debris, still and owned by the server, and the
-- pilot's seat is removed so nobody is left sitting in it. Fix all clears it with the rest.
retireWreck = function(p: Player)
	local s = getState(p)
	for _, d in s.debris do
		local seat = d.model.Parent and d.model:FindFirstChild("PilotSeat", true)
		if seat then
			seat:Destroy() -- a torn-off cockpit stays, without the pilot in it
		end
	end
	local model = s.aircraft
	if not model or not model.Parent then
		return
	end
	local crashed = model:GetAttribute("Exploded") == true or (s.systems and s.systems.Crashed == true)
	if not crashed then
		return
	end
	s.aircraft = nil
	local seat = model:FindFirstChild("PilotSeat", true)
	if seat then
		seat:Destroy()
	end
	local core = model.PrimaryPart
	if core then
		for _, name in { "AeroForce", "AeroTorque" } do
			local f = core:FindFirstChild(name)
			if f then
				f:Destroy()
			end
		end
		pcall(function()
			core:SetNetworkOwner(nil)
		end)
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = GameConfig.CollisionGroups.Debris
			d:SetAttribute("DebrisOwner", p.UserId)
			CrashService.makeGritty(d)
		end
	end
	if core then
		CrashService.settle(core, model, nil)
	end
	model.Name = `Wreck_{p.UserId}`
	model:SetAttribute("DebrisOwner", p.UserId)
	model:SetAttribute("OwnerUserId", nil)
	model.Parent = debrisFolder
	registerDebris(p, model)
end

-- `shatterDv`: the part came off in a fast crash (m/s); it breaks into small pieces.
local function detachComponent(p: Player, model: Model, compName: string, cfg: any, shatterDv: number?)
	local comp = model:FindFirstChild(compName)
	if not comp or not comp:IsA("Model") then
		return
	end
	local root = comp.PrimaryPart
	if not root then
		return
	end
	-- Momentum: remember how the aircraft was moving so the piece keeps it.
	local core = model.PrimaryPart
	local v = if core then core.AssemblyLinearVelocity else Vector3.zero
	local w = if core then core.AssemblyAngularVelocity else Vector3.zero
	local origin = if core then core.Position else root.Position
	local joint = root:FindFirstChild("Joint")
	if joint then
		joint:Destroy()
	end
	local debris = Instance.new("Model")
	debris.Name = `Debris_{p.UserId}_{compName}`
	debris:SetAttribute("DebrisOwner", p.UserId)
	-- Collect this component and every descendant component (they stay welded to it).
	local names = { compName }
	local i = 1
	while i <= #names do
		for name, c in cfg.components do
			if c.parent == names[i] then
				table.insert(names, name)
			end
		end
		i += 1
	end
	for _, n in names do
		local m = model:FindFirstChild(n)
		if m then
			m.Parent = debris
		end
	end
	local seat = debris:FindFirstChild("PilotSeat", true)
	for _, d in debris:GetDescendants() do
		if d:IsA("BasePart") then
			if d.CanCollide then
				d.Massless = false
			end
			d.CollisionGroup = GameConfig.CollisionGroups.Debris
			d:SetAttribute("DebrisOwner", p.UserId)
			CrashService.makeGritty(d)
		end
	end
	debris.PrimaryPart = root
	debris.Parent = debrisFolder
	-- The pilot rides along if the cockpit section separates; otherwise debris is
	-- simulated by the server so it can't be used to fling other players.
	if not seat then
		if not root.Anchored then
			pcall(function()
				root:SetNetworkOwner(nil)
			end)
		end
	end
	if core and not root.Anchored then
		local away = root.Position - origin
		CrashService.inherit(root, v, w, origin, if away.Magnitude > 1e-3 then away.Unit else Vector3.zero, 1.5)
	end
	if not shatterDv then
		-- torn, not cut: the end that was attached becomes ragged skin and broken ribs
		CrashService.tearEdge(p, debris, root, origin, nil, v, w, origin)
	end
	registerDebris(p, debris)
	CrashService.track(p, debris, Crash.profiles(cfg)[compName])
	CrashService.fx("shards", root.Position, 2, root.AssemblyLinearVelocity, p)
	if shatterDv then
		local profiles = Crash.profiles(cfg)
		local chunks = 0
		for _, n in names do
			chunks += profiles[n].maxChunks
		end
		CrashService.shatter(p, debris, profiles[compName], shatterDv, chunks)
	end
end

local function maxRecentSpeed(s: PlayerState, window: number): number
	local now = os.clock()
	local best = 0
	for i = #s.samples, 1, -1 do
		local smp = s.samples[i]
		if now - smp.t > window then
			break
		end
		best = math.max(best, smp.vel.Magnitude * Units.METERS_PER_STUD)
	end
	return best
end

local function onReportDamage(p: Player, model: any, compName: any, state: any, health: any, impactSpeed: any, withParent: any)
	local s = getState(p)
	if typeof(model) ~= "Instance" or model ~= s.aircraft then
		return
	end
	if type(compName) ~= "string" or type(state) ~= "string" or not VALID_STATES[state] then
		return
	end
	if type(health) ~= "number" or health ~= health or type(impactSpeed) ~= "number" or impactSpeed ~= impactSpeed then
		return
	end
	s.damageBudget += 1
	if s.damageBudget > GameConfig.rateLimits.damageReportsPerSecond then
		return
	end
	if Crash.justRepaired((model :: Model):GetAttribute("RepairedAt"), os.clock()) then
		return -- about the parts Fix all just replaced
	end
	local cfg = Registry.get((model :: Model):GetAttribute("AircraftId") :: string)
	if not cfg or not cfg.components[compName] then
		return
	end
	-- Collapse (break-apart off): may arrive while the component is already "failed".
	if state == "failed" and health <= 0.001 then
		CrashService.collapse(model :: Model, cfg, compName)
	end
	-- States only get worse.
	local prev = (model :: Model):GetAttribute("Dmg_" .. compName) :: string?
	local rank = { normal = 0, degraded = 1, failed = 2, detached = 3 }
	if prev and rank[prev] >= rank[state] then
		return
	end
	-- Plausibility: a claimed big impact must match motion the server actually saw.
	-- (Damage only ever affects the reporting player's own aircraft.)
	if state == "detached" and impactSpeed > 0 then
		local seen = maxRecentSpeed(s, 3)
		if impactSpeed > seen * 1.6 + 12 then
			return
		end
	end
	;(model :: Model):SetAttribute("Dmg_" .. compName, state)
	;(model :: Model):SetAttribute("Health_" .. compName, math.clamp(health, 0, 1))
	-- A part broken by a hard hit catches fire (and keeps burning if it comes off).
	if (state == "failed" or state == "detached") and impactSpeed >= Crash.STRENGTH.fireDv and CrashService.burns(compName) then
		if impactSpeed <= maxRecentSpeed(s, 3) * 1.6 + 12 then
			CrashService.ignite(model :: Model, compName)
		end
	end
	-- A fast crash shatters what comes off: this hit, or one in the last moment (the
	-- fuselage breaking up sends every part that goes with it in the same instant).
	local now = os.clock()
	if Crash.shouldShatter(impactSpeed) and impactSpeed <= maxRecentSpeed(s, 3) * 1.6 + 12 then
		(model :: Model):SetAttribute("ShatterAt", now)
		;(model :: Model):SetAttribute("ShatterDv", impactSpeed)
	end
	if state == "detached" and withParent ~= true then
		local at = (model :: Model):GetAttribute("ShatterAt") :: number?
		local fastDv = if at and now - at < 1 then (model :: Model):GetAttribute("ShatterDv") :: number? else nil
		detachComponent(p, model :: Model, compName, cfg, fastDv)
	end

end

local SYSTEM_KEYS = {
	GearDown = "boolean", Flaps = "number", Speedbrake = "number", ParkingBrake = "boolean",
	EnginesRunning = "boolean", N1_1 = "number", N1_2 = "number", Reverse = "boolean",
	Elevator = "number", Aileron = "number", Rudder = "number", Lights = "boolean", Crashed = "boolean",
}

local function onReportSystems(p: Player, model: any, data: any)
	local s = getState(p)
	if typeof(model) ~= "Instance" or model ~= s.aircraft or type(data) ~= "table" then
		return
	end
	s.systemsBudget += 1
	if s.systemsBudget > GameConfig.rateLimits.systemsReportsPerSecond then
		return
	end
	for k, t in SYSTEM_KEYS do
		local v = data[k]
		if type(v) == t then
			if t == "number" then
				if v ~= v then
					continue
				end
				v = math.clamp(v, -200, 200)
			end
			s.systems[k] = v
			;(model :: Model):SetAttribute("Sys_" .. k, v)
		end
	end
end

-- Monitoring ----------------------------------------------------------------------
local monitorAccum = 0
local function monitor(dt: number)
	monitorAccum += dt
	if monitorAccum < 0.1 then
		return
	end
	local step = monitorAccum
	monitorAccum = 0
	local now = os.clock()
	for p, s in states do
		s.damageBudget = math.max(0, s.damageBudget - GameConfig.rateLimits.damageReportsPerSecond * step)
		s.systemsBudget = math.max(0, s.systemsBudget - GameConfig.rateLimits.systemsReportsPerSecond * step)
		local model = s.aircraft
		if not model or not model.Parent then
			continue
		end
		local core = model.PrimaryPart
		if not core then
			continue
		end
		if s.protectedUntil > 0 and now > s.protectedUntil then
			s.protectedUntil = 0
			-- Stunts racers stay ghosts to each other: everyone starts at the same gate.
			local racing = s.options ~= nil and s.options.mode == Stunts.MODE
			setCollisionGroup(model, if GameConfig.aircraftCollide and not racing then GameConfig.CollisionGroups.Aircraft else "AircraftProtected")
		end
		if core.Anchored then
			-- Parked because the pilot got up: once they are back in the seat, let go again.
			if s.exited then
				local character = p.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local seat = model:FindFirstChild("PilotSeat", true) :: Seat?
				if humanoid and seat and seat.Occupant == humanoid then
					s.exited = false
					core.Anchored = false
					pcall(function()
						core:SetNetworkOwner(p)
					end)
				end
			end
			continue
		end
		local pos, vel = core.Position, core.AssemblyLinearVelocity
		local last = s.samples[#s.samples]
		-- Sanity: impossible speed or teleport -> reset.
		local speedMps = vel.Magnitude * Units.METERS_PER_STUD
		if speedMps ~= speedMps or speedMps > GameConfig.limits.maxSpeed then
			notify(p, "Aircraft reset: impossible speed detected.")
			task.spawn(AircraftService.reset, p) -- (it waits for a fresh character)
			continue
		end
		if last and (pos - last.pos).Magnitude > GameConfig.limits.maxTeleportStudsPerSample * math.max(1, (now - last.t) / 0.1) then
			notify(p, "Aircraft reset: invalid position change.")
			task.spawn(AircraftService.reset, p) -- (it waits for a fresh character)
			continue
		end
		if pos.Y < -600 then
			destroyAircraft(p)
			notify(p, "Aircraft lost. Press R to reset.")
			continue
		end
		table.insert(s.samples, { t = now, pos = pos, vel = vel })
		while #s.samples > 60 do
			table.remove(s.samples, 1)
		end
		-- Pilot left the seat: park the aircraft if it is slow.
		local character = p.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local seat = model:FindFirstChild("PilotSeat", true) :: Seat?
		if humanoid and seat and seat.Occupant == humanoid then
			s.seated = true
		elseif humanoid and seat and s.seated and not s.exited and os.clock() - s.lastSpawn > 3 then
			-- (not in the first seconds: the pilot settling into a fresh seat isn't leaving)
			-- only once the pilot has actually sat down: a slow Sit() must not park
			-- (anchor) a freshly reset aircraft on the runway
			s.exited = true
			if speedMps < 5 then
				core.Anchored = true
			end
		end
		if onTelemetry then
			onTelemetry(p, s, model)
		end
	end
	-- Expire debris records
	for i = #allDebris, 1, -1 do
		if not allDebris[i].model.Parent then
			table.remove(allDebris, i)
		end
	end
end

-- Takes the player's aircraft away (they are switching to a rocket).
function AircraftService.remove(p: Player)
	destroyAircraft(p)
end

function AircraftService.getState(p: Player): PlayerState
	return getState(p)
end

function AircraftService.setTelemetryHandler(fn: (Player, any, any) -> ())
	onTelemetry = fn
end

-- RegionService (or anything with pendingFor / waitFor): spawns at a world region wait
-- until the region is built.
function AircraftService.setRegionGate(gate: any)
	regionGate = gate
end

function AircraftService.setSpawnHandler(fn: (Player, any, any) -> ())
	onSpawned = fn
end

function AircraftService.init(remoteFolder: Folder)
	remotes = remoteFolder
	aircraftFolder = Instance.new("Folder")
	aircraftFolder.Name = "Aircraft"
	aircraftFolder.Parent = Workspace
	debrisFolder = Instance.new("Folder")
	debrisFolder.Name = "Debris"
	debrisFolder.Parent = Workspace

	;(remotes:FindFirstChild("RequestSpawn") :: RemoteEvent).OnServerEvent:Connect(function(p: Player, raw: any)
		local ok, err = xpcall(AircraftService.spawn, debug.traceback, p, raw)
		if not ok then
			warn("[Spawn] failed for " .. p.Name .. ": " .. tostring(err))
			notify(p, "Could not create the aircraft (see Output, F9): " .. tostring(err):split("\n")[1])
		end
	end)
	;(remotes:FindFirstChild("RequestReset") :: RemoteEvent).OnServerEvent:Connect(function(p: Player)
		local ok, err = xpcall(AircraftService.reset, debug.traceback, p)
		if not ok then
			warn("[Reset] failed for " .. p.Name .. ": " .. tostring(err))
			notify(p, "Could not reset (see Output, F9): " .. tostring(err):split("\n")[1])
		end
	end)
	;(remotes:FindFirstChild("RequestRepair") :: RemoteEvent).OnServerEvent:Connect(function(p: Player)
		local ok, err = xpcall(AircraftService.repair, debug.traceback, p)
		if not ok then
			warn("[FixAll] failed for " .. p.Name .. ": " .. tostring(err))
			notify(p, "Could not fix the aircraft (see Output, F9): " .. tostring(err):split("\n")[1])
		end
	end)
	;(remotes:FindFirstChild("RequestLeave") :: RemoteEvent).OnServerEvent:Connect(function(p: Player)
		-- off to the hangar: the aircraft goes and the pilot is back on foot at the terminal
		local s = getState(p)
		if s.aircraft then
			destroyAircraft(p)
			p:LoadCharacter()
		end
	end)
	;(remotes:FindFirstChild("ControllerReady") :: RemoteEvent).OnServerEvent:Connect(onControllerReady)
	;(remotes:FindFirstChild("ReportDamage") :: RemoteEvent).OnServerEvent:Connect(onReportDamage)
	;(remotes:FindFirstChild("ReportSystems") :: RemoteEvent).OnServerEvent:Connect(onReportSystems)

	-- The pilot's character goes (respawn, leaving): their flight goes with it. Not when
	-- it is an older character than the one flying (spawn swaps in a fresh character for a
	-- new flight; with deferred events this can arrive after the new aircraft exists).
	local function onCharacterRemoving(p: Player, char: Model)
		local s = getState(p) :: any
		if s.pilotCharacter and s.pilotCharacter ~= char then
			return
		end
		EjectService.cleanup(p)
		retireWreck(p)
		destroyAircraft(p)
	end
	Players.PlayerRemoving:Connect(function(p)
		destroyAircraft(p)
		destroyDebrisOf(p)
		states[p] = nil
	end)
	Players.PlayerAdded:Connect(function(p)
		p.CharacterRemoving:Connect(function(char)
			onCharacterRemoving(p, char)
		end)
	end)
	for _, p in Players:GetPlayers() do
		p.CharacterRemoving:Connect(function(char)
			onCharacterRemoving(p, char)
		end)
	end
	CraterService.init({
		remotes = remotes,
		-- set a component on fire, on the aircraft or on the piece it broke off as
		ignite = function(p: Player, model: Model, compName: string, intensity: number?): boolean
			if model:FindFirstChild(compName) then
				return CrashService.ignite(model, compName, intensity)
			end
			for _, d in getState(p).debris do
				if d.model.Parent and d.model:FindFirstChild(compName) then
					return CrashService.ignite(d.model, compName, intensity)
				end
			end
			return false
		end,
		getAircraft = function(p: Player): Model?
			return getState(p).aircraft
		end,
		maxRecentSpeed = function(p: Player, window: number): number
			return maxRecentSpeed(getState(p), window)
		end,
		ignore = function(): { Instance }
			local list: { Instance } = { aircraftFolder, debrisFolder }
			for _, pl in Players:GetPlayers() do
				if pl.Character then
					table.insert(list, pl.Character)
				end
			end
			local fires = Workspace:FindFirstChild("Wildfires")
			if fires then
				table.insert(list, fires)
			end
			return list
		end,
	})
	EjectService.init({
		remotes = remotes,
		getAircraft = function(p: Player): Model?
			return getState(p).aircraft
		end,
		markExited = function(p: Player)
			getState(p).exited = true
		end,
		notify = notify,
	})
	SkydiveService.init({
		remotes = remotes,
		leaveFlight = function(p: Player)
			if getState(p).aircraft then
				destroyAircraft(p)
			end
		end,
		cleanupParachute = EjectService.cleanup,
		isParachuting = EjectService.isParachuting,
		launch = EjectService.launch,
		notify = notify,
	})
	EmergencyService.init({
		remotes = remotes,
		getAircraft = function(p: Player): Model?
			return getState(p).aircraft
		end,
		notify = notify,
	})
	CrashService.init({
		remotes = remotes,
		debrisFolder = debrisFolder,
		getAircraft = function(p: Player): Model?
			return getState(p).aircraft
		end,
		registerDebris = registerDebris,
		maxRecentSpeed = function(p: Player, window: number): number
			return maxRecentSpeed(getState(p), window)
		end,
	})
	RunService.Heartbeat:Connect(monitor)
end

return AircraftService
