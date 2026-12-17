--!strict
-- Rockets on the server: builds a player's rocket on the launch pad, seats them in it and
-- hands its physics to their client (RocketController flies it). Stage separations,
-- parachutes, crashes and leaving the rocket come back here as RocketEvent messages so
-- everyone sees them.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Debris = game:GetService("Debris")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rocket = require(Shared.Rocket)
local RocketBuilder = require(Shared.RocketBuilder)

local RocketService = {}

type State = { model: Model?, design: any?, lastRequest: number, hidden: { [Instance]: number } }

local states: { [Player]: State } = {}
local remotes: Folder
local folder: Folder
local debrisFolder: Folder
local hooks: any = {}

local function getState(p: Player): State
	local s = states[p]
	if not s then
		s = { model = nil, design = nil, lastRequest = -math.huge, hidden = {} }
		states[p] = s
	end
	return s
end

local function notify(p: Player, text: string)
	local r = remotes:FindFirstChild("Notify") :: RemoteEvent?
	if r then
		r:FireClient(p, text)
	end
end

-- Hide or show the player's character (it sits inside the rocket).
local function setCharacterHidden(p: Player, s: State, hidden: boolean)
	local character = p.Character
	if hidden then
		if not character then
			return
		end
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") or d:IsA("Decal") then
				if s.hidden[d] == nil then
					s.hidden[d] = (d :: any).Transparency
				end
				(d :: any).Transparency = 1
			end
		end
	else
		for d, t in s.hidden do
			if d.Parent then
				(d :: any).Transparency = t
			end
		end
		table.clear(s.hidden)
	end
end

local function unsit(p: Player, model: Model)
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.SeatPart and humanoid.SeatPart:IsDescendantOf(model) then
		humanoid.Sit = false
		local weld = humanoid.SeatPart:FindFirstChild("SeatWeld")
		if weld then
			weld:Destroy()
		end
		return true
	end
	return false
end

-- Removes the player's rocket. Puts them back on the island if they were in it.
function RocketService.remove(p: Player, keepCharacterWhere: boolean?)
	local s = getState(p)
	local model = s.model
	s.model = nil
	if model then
		local wasIn = unsit(p, model)
		setCharacterHidden(p, s, false)
		model:Destroy()
		if wasIn and not keepCharacterWhere then
			local character = p.Character
			local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local exit = Workspace:FindFirstChild("RocketExit", true) :: BasePart?
			if hrp and exit then
				task.defer(function()
					if hrp.Parent then
						hrp.AssemblyLinearVelocity = Vector3.zero
						hrp.CFrame = exit.CFrame + Vector3.new(0, 4, 0)
					end
				end)
			end
		end
	else
		setCharacterHidden(p, s, false)
	end
end

function RocketService.hasRocket(p: Player): boolean
	return getState(p).model ~= nil
end

local function sitPilot(seat: Seat, humanoid: Humanoid, character: Model)
	local hrp = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local function attempt()
		humanoid.Sit = false
		if hrp then
			for _, j in hrp:GetJoints() do
				if j.Name == "SeatWeld" and j:IsA("JointInstance") then
					j:Destroy()
				end
			end
			hrp.CFrame = seat.CFrame + Vector3.new(0, 3, 0)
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

function RocketService.request(p: Player, raw: any)
	local s = getState(p)
	local now = os.clock()
	if now - s.lastRequest < 1.5 then
		return
	end
	s.lastRequest = now
	if ReplicatedStorage:GetAttribute("WorldReady") ~= true then
		notify(p, "The world is still being built. Try the launch again in a moment.")
		return
	end
	local design = Rocket.sanitize(raw)
	if not design then
		notify(p, "That rocket design could not be read.")
		return
	end
	local info = Rocket.analyze(design)
	if not info.ok then
		notify(p, info.problems[1] or "That rocket can't fly.")
		return
	end
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		notify(p, "Your character isn't ready yet. Try again in a moment.")
		return
	end
	-- one vehicle at a time: planes and old rockets go away
	if hooks.removeAircraft then
		hooks.removeAircraft(p)
	end
	RocketService.remove(p, true)

	local site = Rocket.SITE
	-- several rockets at once stand side by side on the pad, east of the first one (away
	-- from the service tower): take the first free spot
	local used = {}
	for other, st in states do
		if other ~= p and st.model then
			used[st.model:GetAttribute("SlotX") or 0] = true
		end
	end
	local offset = 0
	while used[offset] do
		offset += 34
	end
	local at = CFrame.new(site.x + offset, site.padTop + 0.6, site.z)
	local model, _height, _count = RocketBuilder.build(design, at, true)
	model.Name = "Rocket_" .. p.Name
	model:SetAttribute("OwnerId", p.UserId)
	local _, _, nSections = Rocket.layout(design)
	model:SetAttribute("Bottom", nSections)
	model:SetAttribute("Throttle", 0)
	model:SetAttribute("Ignited", false)
	model:SetAttribute("Chute", "stowed")
	model:SetAttribute("Heat", 0)
	model:SetAttribute("Air", 1)
	model:SetAttribute("SlotX", offset)
	local solids = {}
	for i, id in design.parts do
		if Rocket.byId[id].solid then
			table.insert(solids, tostring(i))
		end
	end
	model:SetAttribute("SolidParts", table.concat(solids, ","))
	model:SetAttribute("Burning", "")
	model.Parent = folder
	local root = model.PrimaryPart :: BasePart
	-- the client sets the rocket's position every frame: no gravity fight, no spin
	root.Anchored = false
	pcall(function()
		root:SetNetworkOwner(p)
	end)
	s.model = model
	s.design = design
	local seat = model:FindFirstChild("PilotSeat", true) :: Seat
	sitPilot(seat, humanoid, character)
	task.delay(0.3, function()
		if s.model == model then
			setCharacterHidden(p, s, true)
		end
	end)
	;(remotes:FindFirstChild("RocketAssigned") :: RemoteEvent):FireClient(p, model, design, offset)
end

-- Breaks off parts (a stage or a booster pair) into falling debris.
local function detach(model: Model, filter: (BasePart) -> boolean, velocity: Vector3?)
	local root = model.PrimaryPart
	local pieces = Instance.new("Model")
	pieces.Name = "Stage"
	local list = {}
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= root and filter(d) then
			table.insert(list, d)
		end
	end
	if #list == 0 then
		return
	end
	for _, d in list do
		for _, w in d:GetChildren() do
			if w:IsA("WeldConstraint") then
				w:Destroy()
			end
		end
	end
	-- weld the pieces to each other so they fall as one stage
	local base = list[1]
	for _, d in list do
		d.Parent = pieces
		if d ~= base then
			local w = Instance.new("WeldConstraint")
			w.Part0 = base
			w.Part1 = d
			w.Parent = d
		end
		d.Massless = false
	end
	pieces.PrimaryPart = base
	pieces.Parent = debrisFolder
	if velocity then
		base.AssemblyLinearVelocity = velocity
		base.AssemblyAngularVelocity = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * 0.6
	end
	pcall(function()
		base:SetNetworkOwner(nil)
	end)
	Debris:AddItem(pieces, 25)
end

local function explode(p: Player, s: State, pos: Vector3)
	local model = s.model
	if not model then
		return
	end
	s.model = nil
	unsit(p, model)
	setCharacterHidden(p, s, false)
	local e = Instance.new("Explosion")
	e.Position = pos
	e.BlastRadius = 30
	e.BlastPressure = 0
	e.DestroyJointRadiusPercent = 0
	e.Parent = Workspace
	local root = model.PrimaryPart
	for _, d in model:GetDescendants() do
		if d:IsA("WeldConstraint") then
			d:Destroy()
		end
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= root then
			if (d :: any).Transparency >= 1 then
				d:Destroy()
			else
				d.Massless = false
				d.CanCollide = true
				d.AssemblyLinearVelocity = Vector3.new(math.random() - 0.5, math.random() * 0.8 + 0.2, math.random() - 0.5) * 120
			end
		end
	end
	local character = p.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if hrp then
		-- out of the wreck, on the surface near it
		hrp.CFrame = CFrame.new(pos + Vector3.new(0, 12, 0))
	end
	model.Parent = debrisFolder
	if root then
		root:Destroy()
	end
	Debris:AddItem(model, 20)
	local fx = remotes:FindFirstChild("CrashFx") :: RemoteEvent?
	if fx then
		fx:FireAllClients("dust", pos, 6, nil)
		fx:FireAllClients("sparks", pos, 6, nil)
	end
end

local VALID_CHUTE = { stowed = true, armed = true, open = true }

local function onEvent(p: Player, kind: any, a: any, b: any)
	local s = getState(p)
	local model = s.model
	if type(kind) ~= "string" then
		return
	end
	if kind == "leave" then
		RocketService.remove(p)
		return
	end
	if not model or not model.Parent then
		return
	end
	local root = model.PrimaryPart
	if kind == "state" and type(a) == "table" then
		-- flames, chute and heat glow for everyone
		local t = a.throttle
		if type(t) == "number" and t == t then
			model:SetAttribute("Throttle", math.clamp(math.floor(t * 20 + 0.5) / 20, 0, 1))
		end
		if type(a.ignited) == "boolean" then
			model:SetAttribute("Ignited", a.ignited)
		end
		if type(a.chute) == "string" and VALID_CHUTE[a.chute] then
			model:SetAttribute("Chute", a.chute)
		end
		if type(a.bottom) == "number" and a.bottom == a.bottom then
			model:SetAttribute("Bottom", math.clamp(math.floor(a.bottom), 1, Rocket.MAX_PARTS))
		end
		if type(a.heat) == "number" and a.heat == a.heat then
			model:SetAttribute("Heat", math.clamp(math.floor(a.heat * 10 + 0.5) / 10, 0, 1))
		end
		if type(a.air) == "number" and a.air == a.air then
			model:SetAttribute("Air", math.clamp(math.floor(a.air * 10 + 0.5) / 10, 0, 1))
		end
		if type(a.burning) == "string" and #a.burning <= 200 then
			model:SetAttribute("Burning", a.burning)
		end
	elseif kind == "drop" and type(a) == "number" and a == a then
		local section = math.floor(a)
		local vel = if root then root.AssemblyLinearVelocity * 0.97 else nil
		detach(model, function(d)
			return d:GetAttribute("Section") == section
		end, vel)
		model:SetAttribute("Bottom", math.max(1, section - 1))
	elseif kind == "boosters" and type(a) == "number" and a == a then
		local idx = math.floor(a)
		local vel = if root then root.AssemblyLinearVelocity * 0.97 else nil
		detach(model, function(d)
			return d:GetAttribute("BoosterOf") == idx
		end, vel)
	elseif kind == "crash" and typeof(a) == "Vector3" and a == a then
		local pos = a :: Vector3
		if root and (root.Position - pos).Magnitude > 600 then
			pos = root.Position
		end
		explode(p, s, pos)
	end
end

function RocketService.init(remoteFolder: Folder, opts: any?)
	remotes = remoteFolder
	hooks = opts or {}
	folder = Instance.new("Folder")
	folder.Name = "Rockets"
	folder.Parent = Workspace
	debrisFolder = Instance.new("Folder")
	debrisFolder.Name = "RocketDebris"
	debrisFolder.Parent = Workspace

	;(remotes:FindFirstChild("RequestRocket") :: RemoteEvent).OnServerEvent:Connect(function(p: Player, raw: any)
		local ok, err = xpcall(RocketService.request, debug.traceback, p, raw)
		if not ok then
			warn("[Rocket] launch failed for " .. p.Name .. ": " .. tostring(err))
			notify(p, "Could not build the rocket (see Output, F9): " .. tostring(err):split("\n")[1])
		end
	end)
	;(remotes:FindFirstChild("RocketEvent") :: RemoteEvent).OnServerEvent:Connect(function(p: Player, kind: any, a: any, b: any)
		local ok, err = xpcall(onEvent, debug.traceback, p, kind, a, b)
		if not ok then
			warn("[Rocket] event failed for " .. p.Name .. ": " .. tostring(err))
		end
	end)
	-- a plane request ends the rocket flight
	;(remotes:FindFirstChild("RequestSpawn") :: RemoteEvent).OnServerEvent:Connect(function(p: Player)
		if getState(p).model then
			RocketService.remove(p, true)
		end
	end)
	Players.PlayerRemoving:Connect(function(p)
		RocketService.remove(p, true)
		states[p] = nil
	end)
	local function watch(p: Player)
		p.CharacterRemoving:Connect(function()
			local s = getState(p)
			if s.model then
				s.model:Destroy()
				s.model = nil
			end
			table.clear(s.hidden)
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, p in Players:GetPlayers() do
		watch(p)
	end
end

return RocketService
