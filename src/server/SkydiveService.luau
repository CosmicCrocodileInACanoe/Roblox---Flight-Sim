--!strict
-- Skydive planes (see Shared/Skydive): bot-flown jump planes that go round and round a
-- circuit above Harbor City (two of them, half a circuit apart) and Ridgeview (one).
-- Players ride as passengers and jump out whenever they like (/ or J); the parachute is
-- theirs to open (EjectService, client/EjectController).
--
-- Getting on: the SKYDIVE button in the menu (RequestSkydive "board") puts you on the
-- plane that will reach its green light soonest, wherever it is; or walk up to a parked
-- plane and use its "Board" prompt by the door.
--
-- Each plane is an ordinary aircraft model (AircraftBuilder) flown along the path the
-- server works out every frame: the Core is put where the path says, with the path's
-- velocity, and a force holds it up against gravity, so clients see smooth movement
-- (the server owns it). Nothing on it collides, touches or blocks raycasts: player
-- aircraft taking off from the same runway pass straight through.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Skydive = require(Shared.Skydive)
local Airports = require(Shared.Airports)
local Registry = require(Shared.AircraftRegistry)
local AircraftBuilder = require(Shared.AircraftBuilder)
local Eject = require(Shared.Eject)
local Units = require(Shared.Units)
local AudioConfig = require(Shared.AudioConfig)

local SPM = Units.STUDS_PER_METER

local SkydiveService = {}

export type Hooks = {
	remotes: Folder,
	-- the player's own flight (or rocket) ends: they're going skydiving instead
	leaveFlight: (Player) -> (),
	cleanupParachute: (Player) -> (),
	isParachuting: (Player) -> boolean,
	-- out of a plane they ride in (EjectService.launch)
	launch: (Player, Model, Seat?, any, Vector3, boolean) -> (),
	notify: (Player, string) -> (),
}

type Plane = {
	name: string,
	model: Model,
	core: BasePart,
	force: VectorForce,
	seats: { Seat },
	prompt: ProximityPrompt,
	light: BasePart,
	sound: Sound?,
	layout: any,
	plan: Skydive.Plan,
	state: Skydive.State,
	rest: number, -- m: the Core's height above the runway when on its wheels
	vel: Vector3,
	lastStatus: string,
	statusTimer: number,
}

local hooks: Hooks
local planes: { Plane } = {}
local riders: { [Player]: { plane: Plane, seat: Seat, character: Model } } = {}
local lastRequest: { [Player]: number } = {}
local folder: Folder

-- Where the plan's pose puts the Core in the world.
local function worldCFrame(pl: Plane, pose: Skydive.Pose): CFrame
	local l = pl.layout
	local x, z = Airports.fromRunway(l, pose.a * SPM, pose.c * SPM)
	local y = l.y + (pose.h + pl.rest) * SPM
	-- the heading: the runway's heading turned by yaw (to the right)
	local fx = l.ax * math.cos(pose.yaw) + l.rx * math.sin(pose.yaw)
	local fz = l.az * math.cos(pose.yaw) + l.rz * math.sin(pose.yaw)
	local pos = Vector3.new(x, y, z)
	return CFrame.lookAt(pos, pos + Vector3.new(fx, 0, fz)) * CFrame.Angles(pose.pitch, 0, 0) * CFrame.Angles(0, 0, -pose.bank)
end

local function worldVelocity(pl: Plane, pose: Skydive.Pose, cf: CFrame): Vector3
	local look = cf.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.zero
	if pl.state.phase == "taxi" then
		-- (taxiing back nose first: along the heading)
		return flat * pose.speed * SPM
	end
	return (flat * pose.speed + Vector3.new(0, pose.climb, 0)) * SPM
end

local function makePart(parent: Instance, core: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = core.CFrame * offset
	p.Color = color
	p.Material = material
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local w = Instance.new("WeldConstraint")
	w.Part0 = core
	w.Part1 = p
	w.Parent = p
	p.Parent = parent
	return p
end

local function freeSeat(pl: Plane): Seat?
	for _, s in pl.seats do
		if s.Occupant == nil then
			local taken = false
			for _, r in riders do
				if r.seat == s then
					taken = true
				end
			end
			if not taken then
				return s
			end
		end
	end
	return nil
end

local function sitIn(p: Player, pl: Plane, seat: Seat)
	local character = p.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not hum or not hrp or hum.Health <= 0 then
		return
	end
	riders[p] = { plane = pl, seat = seat, character = character }
	local function attempt()
		hum.Sit = false
		for _, j in hrp:GetJoints() do
			if j.Name == "SeatWeld" and j:IsA("JointInstance") then
				j:Destroy()
			end
		end
		hrp.CFrame = seat.CFrame + seat.CFrame.UpVector * 2
		hrp.AssemblyLinearVelocity = pl.vel
		hrp.AssemblyAngularVelocity = Vector3.zero
		seat:Sit(hum)
	end
	attempt()
	task.spawn(function()
		for _ = 1, 20 do
			task.wait(0.1)
			if riders[p] == nil or riders[p].seat ~= seat or not hum.Parent or hum.Health <= 0 then
				return
			end
			if seat.Occupant == hum then
				pcall(function()
					pl.core:SetNetworkOwner(nil)
				end)
				p.ReplicationFocus = pl.core
				;(hooks.remotes:FindFirstChild("SkydiveBoarded") :: RemoteEvent):FireClient(p, pl.model)
				return
			end
			attempt()
		end
		-- couldn't seat them (it happens: try the menu's button again)
		if riders[p] and riders[p].seat == seat then
			riders[p] = nil
			hooks.notify(p, "Couldn't get you a seat on the skydive plane. Try again.")
		end
	end)
end

-- Put `p` on `pl` (or the best plane), ending whatever they were doing.
local function board(p: Player, pl: Plane?)
	if riders[p] then
		return
	end
	if not pl then
		local best, bestScore = nil, -math.huge
		for _, cand in planes do
			if freeSeat(cand) then
				local score = Skydive.progress(cand.state, cand.plan)
				if score > bestScore then
					best, bestScore = cand, score
				end
			end
		end
		pl = best
	end
	if not pl then
		hooks.notify(p, "Every skydive plane is full right now. Try again in a minute!")
		return
	end
	local seat = freeSeat(pl)
	if not seat then
		hooks.notify(p, "That plane is full. Try the SKYDIVE button in the menu for another one.")
		return
	end
	local plane = pl :: Plane
	-- off their own aircraft, rocket or parachute: a fresh character, as for a new flight
	local character = p.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local busy = hooks.isParachuting(p) or (hum ~= nil and (hum.SeatPart ~= nil or hum.Sit or hum.Health <= 0)) or hum == nil
	hooks.leaveFlight(p)
	hooks.cleanupParachute(p)
	if busy then
		p:LoadCharacter()
		if not p.Parent or not p.Character then
			return
		end
		local newChar = p.Character :: Model
		newChar:WaitForChild("HumanoidRootPart", 5)
	end
	sitIn(p, plane, seat)
	hooks.notify(p, "You're on the " .. plane.name .. "! The pilot will fly you up to " .. string.format("%d", Skydive.P.jumpAltM) .. " m. Press / or J to jump.")
end

local function jump(p: Player)
	local r = riders[p]
	if not r then
		return
	end
	local pl = r.plane
	local how = Skydive.canLeave(pl.state, pl.plan)
	if how == "low" then
		hooks.notify(p, "Too low to jump! Wait until the plane has climbed higher.")
		return
	elseif how == "moving" then
		hooks.notify(p, "Wait until the plane stops before you climb out.")
		return
	end
	riders[p] = nil
	local cfg = Registry.get(Skydive.P.aircraftId)
	hooks.launch(p, pl.model, r.seat, cfg, pl.vel, true)
end

local function buildPlane(name: string, layout: any, offsetS: number): Plane?
	local cfg = Registry.get(Skydive.P.aircraftId)
	if not cfg then
		warn("[Skydive] no aircraft " .. Skydive.P.aircraftId)
		return nil
	end
	local plan = Skydive.plan(layout.lengthM, layout.side)
	local st = Skydive.new()
	-- planes sharing a runway start part of the way round
	local t = 0
	while t < offsetS do
		Skydive.step(st, plan, 0.25)
		t += 0.25
	end
	local pl: any = {
		name = name, layout = layout, plan = plan, state = st,
		rest = Eject.restHeight(cfg), vel = Vector3.zero, lastStatus = "", statusTimer = 0,
	}
	local cf = worldCFrame(pl, Skydive.pose(st, plan))
	local model = AircraftBuilder.build(cfg, cf)
	model.Name = name
	model:SetAttribute("Skydive", true)
	local core = model.PrimaryPart :: BasePart
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.CollisionGroup = "AircraftProtected"
		end
	end
	-- the bot pilot's seat stays empty (the pilot figure in the cockpit flies it)
	local pilotSeat = model:FindFirstChild("PilotSeat", true)
	if pilotSeat and pilotSeat:IsA("Seat") then
		pilotSeat.Disabled = true
	end
	local force = core:FindFirstChild("AeroForce") :: VectorForce
	local torque = core:FindFirstChild("AeroTorque")
	if torque then
		torque:Destroy()
	end
	-- passenger seats
	local seats = {}
	for i, s in Skydive.seats(cfg, Skydive.P.seats) do
		local seat = Instance.new("Seat")
		seat.Name = "JumperSeat" .. i
		seat.Size = Vector3.new(1.8, 0.4, 1.8)
		seat.Transparency = 1
		seat.Anchored = false
		seat.Massless = true
		seat.CanCollide = false
		seat.CanTouch = false -- only the prompt or the menu seats you
		seat.CanQuery = false
		seat.CFrame = core.CFrame * CFrame.new(Vector3.new(s[1], s[2], s[3]) * SPM)
		local w = Instance.new("WeldConstraint")
		w.Part0 = core
		w.Part1 = seat
		w.Parent = seat
		seat.Parent = model
		table.insert(seats, seat)
	end
	-- the jump light above the front left door, and the boarding prompt beside it
	local door = Eject.door(cfg)
	local light = makePart(model, core, "JumpLight", Vector3.new(0.5, 0.5, 0.5),
		CFrame.new(Vector3.new(-(door.x + 0.05), door.y + 1.9, door.z - 0.6) * SPM), Color3.fromRGB(230, 30, 30), Enum.Material.Neon)
	light.Shape = Enum.PartType.Ball
	local promptPart = makePart(model, core, "BoardingDoor", Vector3.new(1, 6, 4),
		CFrame.new(Vector3.new(-(door.x + 0.3), door.y + 0.9, door.z) * SPM), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	promptPart.Transparency = 1
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Board"
	prompt.ObjectText = "Skydive plane"
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptPart
	-- a turboprop drone everyone nearby hears
	local sound: Sound? = nil
	local drone = AudioConfig.sounds and AudioConfig.sounds.propDrone
	local id = drone and drone.id and drone.id[1]
	if id then
		local snd = Instance.new("Sound")
		snd.Name = "Engines"
		snd.SoundId = "rbxassetid://" .. tostring(id)
		snd.Looped = true
		snd.Volume = 0.6
		snd.RollOffMode = Enum.RollOffMode.InverseTapered
		snd.RollOffMinDistance = 60
		snd.RollOffMaxDistance = 3000
		snd.Parent = core
		snd:Play()
		sound = snd
	end
	model.Parent = folder
	core.Anchored = false
	pcall(function()
		core:SetNetworkOwner(nil)
	end)
	pl.model, pl.core, pl.force, pl.seats, pl.prompt, pl.light, pl.sound = model, core, force, seats, prompt, light, sound
	prompt.Triggered:Connect(function(p: Player)
		if Skydive.canLeave(pl.state, pl.plan) == "step" then
			board(p, pl)
		end
	end)
	-- off the seat some other way (a jump key we didn't catch, a reset): if it was in
	-- the air, that's a jump
	for _, seat in seats do
		seat:GetPropertyChangedSignal("Occupant"):Connect(function()
			if seat.Occupant ~= nil then
				return
			end
			for p, r in riders do
				if r.seat == seat then
					local character = p.Character
					local hum = character and character:FindFirstChildOfClass("Humanoid")
					if character ~= r.character then
						riders[p] = nil -- a new character (a new flight, a reset): not a jump
					elseif hum and hum.Health > 0 and hum.SeatPart == nil then
						task.defer(function()
							if riders[p] == r and hum.SeatPart == nil then
								riders[p] = nil
								if Skydive.pose(pl.state, pl.plan).airborne then
									hooks.launch(p, pl.model, nil, Registry.get(Skydive.P.aircraftId), pl.vel, true)
								end
							end
						end)
					end
				end
			end
		end)
	end
	return pl :: Plane
end

local function update(dt: number)
	for _, pl in planes do
		if not pl.model.Parent or not pl.core.Parent then
			continue
		end
		Skydive.step(pl.state, pl.plan, dt)
		local pose = Skydive.pose(pl.state, pl.plan)
		local cf = worldCFrame(pl, pose)
		local vel = worldVelocity(pl, pose, cf)
		pl.vel = vel
		pl.core.CFrame = cf
		pl.core.AssemblyLinearVelocity = vel
		pl.core.AssemblyAngularVelocity = Vector3.zero
		pl.force.Force = Vector3.new(0, pl.core.AssemblyMass * Workspace.Gravity, 0)
		pl.statusTimer -= dt
		if pl.statusTimer <= 0 then
			pl.statusTimer = 0.25
			local text, light = Skydive.status(pl.state, pl.plan)
			if text ~= pl.lastStatus then
				pl.lastStatus = text
				pl.model:SetAttribute("SkydiveStatus", text)
			end
			pl.model:SetAttribute("JumpLight", light)
			pl.model:SetAttribute("HeightM", math.floor(pose.h + 0.5))
			pl.model:SetAttribute("CanLeave", Skydive.canLeave(pl.state, pl.plan))
			pl.light.Color = if light == "green" then Color3.fromRGB(40, 230, 60) else Color3.fromRGB(230, 30, 30)
			pl.prompt.Enabled = pl.state.phase == "board" and freeSeat(pl) ~= nil
			if pl.sound then
				pl.sound.PlaybackSpeed = if pose.speed > 1 or pl.state.phase == "fly" then 0.85 + 0.4 * math.clamp(pose.speed / 80, 0, 1) else 0.7
			end
		end
	end
end

local function onRequest(p: Player, action: any)
	if type(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastRequest[p] or -math.huge) < 0.3 then
		return
	end
	lastRequest[p] = now
	if action == "board" then
		board(p, nil)
	elseif action == "jump" then
		jump(p)
	end
end

function SkydiveService.isRiding(p: Player): boolean
	return riders[p] ~= nil
end

-- A new flight (or rocket) for `p`: they're not on a skydive plane any more.
function SkydiveService.forget(p: Player)
	riders[p] = nil
end

function SkydiveService.init(h: Hooks)
	hooks = h
	folder = Instance.new("Folder")
	folder.Name = "SkydivePlanes"
	folder.Parent = Workspace
	;(h.remotes:FindFirstChild("RequestSkydive") :: RemoteEvent).OnServerEvent:Connect(function(p: Player, action: any)
		local ok, err = xpcall(onRequest, debug.traceback, p, action)
		if not ok then
			warn("[Skydive] " .. tostring(err))
			hooks.notify(p, "Skydiving went wrong (see Output, F9): " .. tostring(err):split("\n")[1])
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		riders[p] = nil
		lastRequest[p] = nil
	end)
	-- Harbor City gets two planes, half a circuit apart; Ridgeview one
	local hbr = Airports.layout("HBR")
	local cycle = Skydive.cycleSeconds(Skydive.plan(hbr.lengthM, hbr.side))
	for _, spec in { { "Skydive Plane 1 (Harbor City)", "HBR", 0 }, { "Skydive Plane 2 (Harbor City)", "HBR", cycle / 2 }, { "Skydive Plane (Ridgeview)", "RDV", cycle / 4 } } do
		local ok, res = pcall(buildPlane, spec[1], Airports.layout(spec[2]), spec[3])
		if ok and res then
			table.insert(planes, res)
		else
			warn("[Skydive] could not build " .. spec[1] .. ": " .. tostring(res))
		end
	end
	RunService.Heartbeat:Connect(function(dt)
		local ok, err = pcall(update, math.min(dt, 0.1))
		if not ok then
			warn("[Skydive] " .. tostring(err))
		end
	end)
end

return SkydiveService
