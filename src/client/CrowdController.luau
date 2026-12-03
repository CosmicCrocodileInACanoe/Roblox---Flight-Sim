--!strict
-- Draws the people on foot that Shared/Crowd places: pedestrians in the cities and
-- towns, travellers outside each terminal and ground crew on the apron. Everything here
-- is local to this client (nothing replicates), the parts never collide or block
-- raycasts, and only the walkers near the camera exist at all, so the cost stays flat
-- however big the map gets. People run from an aircraft that comes rolling at them.

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Crowd = require(Shared.Crowd)
local RegionStream = require(Shared.RegionStream)

local function getWorldAttribute(name: string): any
	return ReplicatedStorage:GetAttribute(name)
end
-- people only appear in a world region once the server has built its town and airport
local function zoneReady(zone: any): boolean
	return RegionStream.builtAt(zone.x, zone.z, getWorldAttribute)
end

local CrowdController = {}
CrowdController.__index = CrowdController

local SKIN = {
	Color3.fromRGB(255, 220, 190), Color3.fromRGB(234, 192, 158), Color3.fromRGB(198, 144, 104),
	Color3.fromRGB(150, 100, 70), Color3.fromRGB(105, 70, 50), Color3.fromRGB(240, 205, 170),
}
local SHIRTS = {
	Color3.fromRGB(200, 60, 55), Color3.fromRGB(52, 96, 170), Color3.fromRGB(235, 235, 230),
	Color3.fromRGB(60, 140, 90), Color3.fromRGB(240, 190, 60), Color3.fromRGB(40, 40, 46),
	Color3.fromRGB(150, 90, 160), Color3.fromRGB(120, 170, 210), Color3.fromRGB(230, 130, 70),
}
local PANTS = {
	Color3.fromRGB(40, 52, 84), Color3.fromRGB(30, 30, 34), Color3.fromRGB(110, 100, 86),
	Color3.fromRGB(70, 74, 80), Color3.fromRGB(150, 140, 118),
}
local CREW_VEST = { Color3.fromRGB(255, 140, 20), Color3.fromRGB(220, 240, 40) }
local CREW_PANTS = Color3.fromRGB(34, 40, 60)
local BAGS = { Color3.fromRGB(30, 30, 34), Color3.fromRGB(40, 60, 110), Color3.fromRGB(150, 40, 40), Color3.fromRGB(90, 90, 96) }

-- Body sizes in studs (1 stud = 0.28 m, so this person is about 1.75 m tall).
local HIP_Y, SHOULDER_Y = 3.0, 5.1
local LEG = Vector3.new(0.6, 3.0, 0.65)
local TORSO = Vector3.new(1.55, 2.35, 0.8)
local ARM = Vector3.new(0.45, 2.2, 0.5)
local HEAD = Vector3.new(0.95, 1.0, 0.95)
local BAG = Vector3.new(1.2, 1.9, 0.7)

type Rig = { parts: { BasePart }, bag: BasePart }

local function newPart(name: string, size: Vector3, parent: Instance): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function newRig(): Rig
	local m = Instance.new("Model")
	m.Name = "Person"
	local parts = {
		newPart("Torso", TORSO, m),
		newPart("Head", HEAD, m),
		newPart("LeftLeg", LEG, m),
		newPart("RightLeg", LEG, m),
		newPart("LeftArm", ARM, m),
		newPart("RightArm", ARM, m),
	}
	local bag = newPart("Bag", BAG, m)
	return { parts = parts, bag = bag }
end

local function pick<T>(list: { T }, u: number): T
	return list[1 + math.floor(u * #list) % #list]
end

local function dress(rig: Rig, w: Crowd.Walker)
	local u = w.look
	local skin = pick(SKIN, (u * 7.31) % 1)
	local torso, head, l1, l2, a1, a2 = table.unpack(rig.parts)
	head.Color = skin
	local pants, shirt
	if w.graph.role == "crew" then
		shirt = pick(CREW_VEST, (u * 3.7) % 1)
		pants = CREW_PANTS
	else
		shirt = pick(SHIRTS, (u * 13.7) % 1)
		pants = pick(PANTS, (u * 5.3) % 1)
	end
	torso.Color = shirt
	l1.Color, l2.Color = pants, pants
	-- short sleeves show skin on about half the people
	local arms = if (u * 17.9) % 1 < 0.5 then skin else shirt
	a1.Color, a2.Color = arms, arms
	rig.bag.Color = pick(BAGS, (u * 23.1) % 1)
end

local function hasBag(w: Crowd.Walker): boolean
	return w.graph.role == "traveler" and (w.look * 31.3) % 1 < 0.45
end

function CrowdController.new()
	local self = setmetatable({}, CrowdController)
	self.manager = Crowd.newManager()
	self.rigs = {} :: { [Crowd.Walker]: Rig }
	self.pool = {} :: { Rig }
	self.folder = nil :: Folder?
	self.dangerTimer = 0
	self.dangers = {} :: { Crowd.Danger }
	return self
end

-- Moving aircraft near the ground. Parked or slow ones are ignored, so the ground crew
-- do not run from the aircraft at their own gate.
function CrowdController:scanDangers(cam: Vector3)
	local list = {}
	local folder = Workspace:FindFirstChild("Aircraft")
	if folder then
		for _, m in folder:GetChildren() do
			local core = if m:IsA("Model") then m.PrimaryPart else nil
			if core then
				local p = core.Position
				if (p.X - cam.X) ^ 2 + (p.Z - cam.Z) ^ 2 < 2500 ^ 2 then
					local v = core.AssemblyLinearVelocity
					local speed = Vector3.new(v.X, 0, v.Z).Magnitude
					if speed > 8 then
						table.insert(list, { x = p.X, y = p.Y, z = p.Z, r = math.clamp(90 + speed * 1.5, 90, 450) })
					end
				end
			end
		end
	end
	self.dangers = list
end

function CrowdController:update(dt: number)
	if ReplicatedStorage:GetAttribute("WorldReady") ~= true then
		return
	end
	local cam = Workspace.CurrentCamera
	if not cam then
		return
	end
	if not self.folder then
		local f = Instance.new("Folder")
		f.Name = "Crowd"
		f.Parent = Workspace
		self.folder = f
	end
	local p = cam.CFrame.Position
	self.dangerTimer -= dt
	if self.dangerTimer <= 0 then
		self.dangerTimer = 0.2
		self:scanDangers(p)
	end
	local citiesReady = ReplicatedStorage:GetAttribute("WorldComplete") == true
	local walkers = Crowd.update(self.manager, math.min(dt, 0.1), p.X, p.Y, p.Z, self.dangers, citiesReady, zoneReady)

	-- release rigs whose walker has gone
	local live: { [Crowd.Walker]: boolean } = {}
	for _, w in walkers do
		live[w] = true
	end
	for w, rig in self.rigs do
		if not live[w] then
			(rig.parts[1].Parent :: Instance).Parent = nil
			table.insert(self.pool, rig)
			self.rigs[w] = nil
		end
	end

	local parts: { BasePart } = {}
	local cframes: { CFrame } = {}
	for _, w in walkers do
		local rig = self.rigs[w]
		if not rig then
			rig = table.remove(self.pool) or newRig()
			dress(rig, w)
			local model = rig.parts[1].Parent :: Instance
			rig.bag.Parent = if hasBag(w) then model else nil
			model.Parent = self.folder
			self.rigs[w] = rig
		end
		local root = CFrame.new(w.x, w.y, w.z) * CFrame.Angles(0, w.yaw, 0)
		local swing = if w.moving then math.sin(w.phase) * (if w.running then 0.85 else 0.55) else 0
		local lean = if w.running then CFrame.Angles(-0.18, 0, 0) else CFrame.identity
		local body = root * CFrame.new(0, HIP_Y, 0) * lean
		local torso, head, l1, l2, a1, a2 = table.unpack(rig.parts)
		table.insert(parts, torso)
		table.insert(cframes, body * CFrame.new(0, TORSO.Y / 2, 0))
		table.insert(parts, head)
		table.insert(cframes, body * CFrame.new(0, TORSO.Y + HEAD.Y / 2 + 0.05, 0))
		local hip = root * CFrame.new(0, HIP_Y, 0)
		table.insert(parts, l1)
		table.insert(cframes, hip * CFrame.new(-0.4, 0, 0) * CFrame.Angles(swing, 0, 0) * CFrame.new(0, -LEG.Y / 2, 0))
		table.insert(parts, l2)
		table.insert(cframes, hip * CFrame.new(0.4, 0, 0) * CFrame.Angles(-swing, 0, 0) * CFrame.new(0, -LEG.Y / 2, 0))
		local shoulder = body * CFrame.new(0, SHOULDER_Y - HIP_Y, 0)
		local armSwing = swing * 0.8
		table.insert(parts, a1)
		table.insert(cframes, shoulder * CFrame.new(-(TORSO.X / 2 + ARM.X / 2), 0, 0) * CFrame.Angles(-armSwing, 0, 0) * CFrame.new(0, -ARM.Y / 2, 0))
		if rig.bag.Parent then
			-- right hand pulls a wheeled case along behind
			table.insert(parts, a2)
			table.insert(cframes, shoulder * CFrame.new(TORSO.X / 2 + ARM.X / 2, 0, 0) * CFrame.Angles(-0.5, 0, 0) * CFrame.new(0, -ARM.Y / 2, 0))
			table.insert(parts, rig.bag)
			table.insert(cframes, root * CFrame.new(1.1, BAG.Y / 2 + 0.3, 1.6) * CFrame.Angles(-0.35, 0, 0))
		else
			table.insert(parts, a2)
			table.insert(cframes, shoulder * CFrame.new(TORSO.X / 2 + ARM.X / 2, 0, 0) * CFrame.Angles(armSwing, 0, 0) * CFrame.new(0, -ARM.Y / 2, 0))
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

return CrowdController
