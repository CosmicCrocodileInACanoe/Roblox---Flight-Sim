--!strict
-- Ejecting and jumping out (see Shared/Eject). The owner presses /, the client sends
-- RequestEject("eject"); the server checks the pilot is sitting in their own aircraft,
-- unseats them, puts them outside it (above the canopy for an ejection seat, outside the
-- front left door otherwise) with the aircraft's speed plus the seat's or the jump's push,
-- and gives them a parachute pack that everyone can see. The client then flies the
-- parachute (client/EjectController) and says "open" when the canopy opens and "landed"
-- when they touch down; the server shows the canopy and takes it away again.
--
-- The aircraft is left as it is: the owner's client keeps simulating it, and with nobody
-- at the controls it flies on and then crashes (FlightController pilotless mode).
-- Low and slow on the ground there is no parachute: the pilot steps out next to it.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Eject = require(Shared.Eject)
local Registry = require(Shared.AircraftRegistry)
local GameConfig = require(Shared.GameConfig)
local Units = require(Shared.Units)
local WorldGen = require(Shared.WorldGen)

local SPM = Units.STUDS_PER_METER
local MPS = Units.METERS_PER_STUD
local GROUP = GameConfig.CollisionGroups.Parachutist

local EjectService = {}

export type Hooks = {
	remotes: Folder,
	getAircraft: (Player) -> Model?,
	-- the pilot is leaving in the air: the aircraft must not be parked (anchored) where it is
	markExited: (Player) -> (),
	notify: (Player, string) -> (),
}

type Chute = {
	kind: string,
	phase: string, -- "freefall" | "open"
	pack: Model,
	cells: { BasePart },
	lines: { BasePart },
	seat: { BasePart },
	started: number,
}

local hooks: Hooks
local chutes: { [Player]: Chute } = {}
local lastRequest: { [Player]: number } = {}

local CANOPY_COLORS = { Color3.fromRGB(240, 110, 24), Color3.fromRGB(245, 245, 240) }

local function weldedPart(parent: Instance, hrp: BasePart, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, visible: boolean): BasePart
	local p = Instance.new("Part")
	p.Size = size
	p.CFrame = hrp.CFrame * offset
	p.Color = color
	p.Material = material
	p.Transparency = if visible then 0 else 1
	p.Anchored = false
	p.Massless = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = visible
	p.CollisionGroup = GROUP
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	local w = Instance.new("WeldConstraint")
	w.Part0 = hrp
	w.Part1 = p
	w.Parent = p
	p.Parent = parent
	return p
end

-- The pack on the pilot's back, the folded canopy and lines (hidden until it opens) and,
-- for an ejection seat, the seat under them. Studs (1 stud = 0.28 m); the character
-- faces -Z, so +Z is their back.
local function buildChute(character: Model, hrp: BasePart, kind: string): Chute
	local pack = Instance.new("Model")
	pack.Name = "Parachute"
	pack.Parent = character
	weldedPart(pack, hrp, Vector3.new(1.7, 2.1, 0.9), CFrame.new(0, 0.3, 1.0), Color3.fromRGB(40, 60, 46), Enum.Material.Fabric, true)
	-- a ram-air canopy: seven cells on an arc about 5.5 m above the pilot, 7 m across
	local cells = {}
	local n, arcR, height = 7, 16, 19
	for i = 1, n do
		local a = math.rad(-42 + 84 * (i - 1) / (n - 1))
		local off = CFrame.new(math.sin(a) * arcR, height - arcR * (1 - math.cos(a)), -0.5) * CFrame.Angles(0, 0, -a)
		local c = weldedPart(pack, hrp, Vector3.new(arcR * 2 * math.sin(math.rad(42) / (n - 1)) + 0.5, 1.6, 9.5), off, CANOPY_COLORS[(i % 2) + 1], Enum.Material.Fabric, false)
		c.Name = "Cell"
		c:SetAttribute("Order", math.abs(i - (n + 1) / 2))
		table.insert(cells, c)
	end
	-- suspension lines from the shoulders up to the outer cells, front and back
	local lines = {}
	for _, side in { -1, 1 } do
		local tip = cells[if side < 0 then 1 else n]
		for _, fz in { -3.8, 3.8 } do
			local from = Vector3.new(side * 0.8, 1.4, 0.4)
			local top = hrp.CFrame:PointToObjectSpace(tip.CFrame:PointToWorldSpace(Vector3.new(0, -0.8, fz)))
			local len = (top - from).Magnitude
			local mid = (top + from) / 2
			local l = weldedPart(pack, hrp, Vector3.new(0.08, 0.08, len), CFrame.lookAt(mid, top), Color3.fromRGB(230, 230, 230), Enum.Material.SmoothPlastic, false)
			l.Name = "Line"
			table.insert(lines, l)
		end
	end
	local seat = {}
	if kind == Eject.SEAT then
		local grey = Color3.fromRGB(70, 74, 80)
		table.insert(seat, weldedPart(pack, hrp, Vector3.new(2.3, 0.7, 2.3), CFrame.new(0, -1.9, 0.1), grey, Enum.Material.Metal, true))
		table.insert(seat, weldedPart(pack, hrp, Vector3.new(2.3, 3.6, 0.6), CFrame.new(0, 0.2, 1.6), grey, Enum.Material.Metal, true))
		table.insert(seat, weldedPart(pack, hrp, Vector3.new(1.2, 0.6, 0.7), CFrame.new(0, 2.2, 1.6), Color3.fromRGB(230, 190, 30), Enum.Material.SmoothPlastic, true))
	end
	return { kind = kind, phase = "freefall", pack = pack, cells = cells, lines = lines, seat = seat, started = os.clock() }
end

local function setCharacterGroup(character: Model, group: string)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			d.CollisionGroup = group
		end
	end
end

-- Loose parts that fall away (the canopy glass, the empty seat): no collisions with
-- aircraft or debris, gone after a while.
local function drop(parts: { BasePart }, vel: Vector3, life: number)
	local folder = Workspace:FindFirstChild("Debris") or Workspace
	local m = Instance.new("Model")
	m.Name = "EjectDebris"
	for _, p in parts do
		for _, w in p:GetChildren() do
			if w:IsA("WeldConstraint") then
				w:Destroy()
			end
		end
		p.Massless = false
		p.CanCollide = true
		p.CollisionGroup = GROUP
		p.Parent = m
	end
	m.Parent = folder
	for _, p in parts do
		p.AssemblyLinearVelocity = vel
	end
	task.delay(life, function()
		m:Destroy()
	end)
end

function EjectService.cleanup(p: Player)
	local c = chutes[p]
	chutes[p] = nil
	if c and c.pack.Parent then
		c.pack:Destroy()
	end
	local character = p.Character
	if character then
		if character:GetAttribute("Parachute") ~= nil then
			character:SetAttribute("Parachute", nil)
		end
		local hum = character:FindFirstChildOfClass("Humanoid")
		if hum and hum.PlatformStand then
			hum.PlatformStand = false
		end
		local hrp = character:FindFirstChild("HumanoidRootPart")
		if hrp and hrp:IsA("BasePart") and hrp.CollisionGroup == GROUP then
			setCharacterGroup(character, GameConfig.CollisionGroups.World)
		end
	end
end

local function rayParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local list: { Instance } = {}
	for _, name in { "Aircraft", "Debris", "LocalEffects", "Responders" } do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(list, f)
		end
	end
	for _, pl in Players:GetPlayers() do
		if pl.Character then
			table.insert(list, pl.Character)
		end
	end
	params.FilterDescendantsInstances = list
	return params
end

local function groundBelow(pos: Vector3, params: RaycastParams): number
	local hit = Workspace:Raycast(pos + Vector3.new(0, 20, 0), Vector3.new(0, -20000, 0), params)
	local y = if hit then hit.Position.Y else -math.huge
	if WorldGen.meshHeight(pos.X, pos.Z) < WorldGen.SEA_LEVEL - 1 then
		y = math.max(y, WorldGen.SEA_LEVEL)
	end
	return if y == -math.huge then WorldGen.SEA_LEVEL else y
end

-- The canopy glass and the pilot figure vanish from the aircraft (they've gone).
local HIDE_ON_EJECT = { Canopy = true, CanopyInner = true, CanopyFrame = true, CanopyFrameInner = true }
local HIDE_PILOT = { PilotHelmet = true, PilotVisor = true, PilotBody = true }

local function eject(p: Player)
	local model = hooks.getAircraft(p)
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not model or not character or not humanoid or not hrp or humanoid.Health <= 0 or chutes[p] then
		return
	end
	local seat = model:FindFirstChild("PilotSeat", true)
	if not seat or not seat:IsA("Seat") or seat.Occupant ~= humanoid then
		return -- not sitting in it (already out, or still being seated)
	end
	local core = model.PrimaryPart
	local cfg = Registry.get(model:GetAttribute("AircraftId") :: string)
	if not core or not cfg then
		return
	end
	local vel = if core.Anchored then Vector3.zero else core.AssemblyLinearVelocity
	EjectService.launch(p, model, seat, cfg, vel, false)
end

-- Out of `model` (the pilot's own aircraft, or a skydive plane they ride in: `ride`),
-- moving at `vel` (studs/s): off the seat, outside the aircraft, falling with a
-- parachute pack (or standing beside it on the ground). Tells the owner's client.
function EjectService.launch(p: Player, model: Model, seat: Seat?, cfg: any, vel: Vector3, ride: boolean)
	local character = p.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local core = model.PrimaryPart
	if not character or not humanoid or not hrp or not core or chutes[p] then
		return
	end
	local cf = core.CFrame
	local params = rayParams()
	local gy = groundBelow(cf.Position, params)
	local aglM = (cf.Position.Y - gy) * MPS - Eject.restHeight(cfg)
	local onGround = (core.Anchored and not ride) or Eject.onGround(aglM, vel.Magnitude * MPS)
	local kind = if ride then Eject.DOOR else Eject.kind(cfg)
	local off, kick = Eject.exitPoint(cfg, kind, onGround)
	local pos = cf:PointToWorldSpace(Vector3.new(off[1], off[2], off[3]) * SPM)
	local standUp = humanoid.HipHeight + hrp.Size.Y / 2
	if onGround then
		pos = Vector3.new(pos.X, groundBelow(pos, params) + standUp + 0.2, pos.Z)
	else
		vel += cf:VectorToWorldSpace(Vector3.new(kick[1], kick[2], kick[3]) * SPM)
		if not ride then
			hooks.markExited(p) -- keep it flying: an empty aircraft in the air is not parked
		end
	end

	-- out of the seat, and (their own aircraft's) seat can't take them back
	if seat then
		if not ride then
			seat.Disabled = true
		end
		for _, j in seat:GetChildren() do
			if j.Name == "SeatWeld" and j:IsA("JointInstance") then
				j:Destroy()
			end
		end
	end
	for _, j in hrp:GetJoints() do
		if j.Name == "SeatWeld" and j:IsA("JointInstance") then
			j:Destroy()
		end
	end
	humanoid.Sit = false
	if not ride then
		model:SetAttribute("Pilotless", true)
	end
	p.ReplicationFocus = nil

	local look = cf.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	hrp.CFrame = CFrame.lookAt(pos, pos + flat)
	hrp.AssemblyLinearVelocity = vel
	hrp.AssemblyAngularVelocity = Vector3.zero

	-- through the aircraft's parts on the way out (it can't knock them about, or be hit)
	setCharacterGroup(character, GROUP)
	if onGround then
		task.delay(1.5, function()
			if not chutes[p] and character.Parent then
				setCharacterGroup(character, GameConfig.CollisionGroups.World)
			end
		end)
	else
		chutes[p] = buildChute(character, hrp, kind)
		character:SetAttribute("Parachute", "freefall")
		if kind == Eject.SEAT and not ride then
			-- the canopy blows off first: a glass shell thrown up and back
			local c = cfg.geometry and cfg.geometry.fuselage and cfg.geometry.fuselage.canopy
			if c then
				local glass = Instance.new("Part")
				glass.Name = "Canopy"
				glass.Shape = Enum.PartType.Ball
				local d = math.max(c.halfWidth * 2, c.height * 2, 0.6) * SPM
				glass.Size = Vector3.new(d, d, d)
				glass.Color = Color3.fromRGB(90, 120, 140)
				glass.Material = Enum.Material.Glass
				glass.Transparency = 0.45
				glass.CanQuery = false
				glass.CanTouch = false
				glass.CFrame = cf * CFrame.new(0, (c.y + c.height) * SPM, (c.z0 + c.z1) / 2 * SPM)
				glass.Parent = Workspace
				drop({ glass }, vel + cf.UpVector * 10 * SPM + cf.LookVector * -6 * SPM, 12)
			end
		end
	end
	for _, d in (if ride then {} else model:GetDescendants()) do
		if d:IsA("BasePart") and (HIDE_PILOT[d.Name] or (kind == Eject.SEAT and not onGround and HIDE_ON_EJECT[d.Name])) then
			d.Transparency = 1
		end
	end

	;(hooks.remotes:FindFirstChild("Ejected") :: RemoteEvent):FireClient(p, kind, onGround, pos, vel)
end

local function openChute(p: Player)
	local c = chutes[p]
	if not c or c.phase ~= "freefall" then
		return
	end
	c.phase = "open"
	local character = p.Character
	if character then
		character:SetAttribute("Parachute", "open")
	end
	-- the empty seat falls away
	if #c.seat > 0 then
		local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local v = if hrp then hrp.AssemblyLinearVelocity else Vector3.zero
		drop(c.seat, v, 15)
		c.seat = {}
	end
	-- the canopy fills from the middle out
	task.spawn(function()
		for step = 0, 3 do
			if chutes[p] ~= c then
				return
			end
			for _, cell in c.cells do
				if (cell:GetAttribute("Order") :: number) <= step then
					cell.Transparency = 0
					cell.CastShadow = true
				end
			end
			if step == 2 then
				for _, l in c.lines do
					l.Transparency = 0
				end
			end
			task.wait(0.15)
		end
	end)
end

local function landed(p: Player)
	local c = chutes[p]
	if not c then
		return
	end
	-- the canopy sinks down behind them and goes
	local parts = {}
	for _, cell in c.cells do
		table.insert(parts, cell)
	end
	for _, l in c.lines do
		table.insert(parts, l)
	end
	if c.phase == "open" then
		local character = p.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		drop(parts, if hrp then hrp.AssemblyLinearVelocity * 0.3 else Vector3.zero, 6)
	end
	EjectService.cleanup(p) -- removes the pack and puts the character back to normal
end

local function onRequest(p: Player, action: any)
	if type(action) ~= "string" then
		return
	end
	local now = os.clock()
	if now - (lastRequest[p] or -math.huge) < 0.25 then
		return
	end
	lastRequest[p] = now
	if action == "eject" then
		eject(p)
	elseif action == "open" then
		openChute(p)
	elseif action == "landed" then
		landed(p)
	elseif action == "splat" and chutes[p] then
		-- free fall into the ground (or opened far too late): the client knows its speed
		landed(p)
		local hum = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.Health = 0
		end
	end
end

function EjectService.isParachuting(p: Player): boolean
	return chutes[p] ~= nil
end

function EjectService.init(h: Hooks)
	hooks = h
	;(h.remotes:FindFirstChild("RequestEject") :: RemoteEvent).OnServerEvent:Connect(onRequest)
	Players.PlayerRemoving:Connect(function(p)
		chutes[p] = nil
		lastRequest[p] = nil
	end)
	-- a parachute that never reported landing (the client went quiet): tidy it up once
	-- the pilot is standing on something
	task.spawn(function()
		while true do
			task.wait(2)
			for p, c in chutes do
				local character = p.Character
				local hum = character and character:FindFirstChildOfClass("Humanoid")
				if not character or not c.pack.Parent or not hum or hum.Health <= 0 then
					chutes[p] = nil
				elseif os.clock() - c.started > 8 then
					local hrp = character:FindFirstChild("HumanoidRootPart") :: BasePart?
					if hrp and hrp.AssemblyLinearVelocity.Magnitude < 2 then
						local hit = Workspace:Raycast(hrp.Position, Vector3.new(0, -(hum.HipHeight + hrp.Size.Y / 2 + 2), 0), rayParams())
						if hit then
							landed(p)
						end
					end
				end
			end
		end
	end)
end

return EjectService
