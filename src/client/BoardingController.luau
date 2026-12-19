--!strict
-- Passengers boarding before departure (see Shared/Boarding), local and visual only:
-- the front left door opens, airstairs stand against it, an apron bus pulls up off the
-- left side and the passengers walk over, climb the stairs and go in, while you sit in
-- the cockpit. Everything here is anchored and can't be touched, hit by rays or
-- collided with, so it never gets in the way of the aircraft. When the aircraft starts
-- to move the doors close on whoever is still outside and it all goes.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Boarding = require(Shared.Boarding)
local Eject = require(Shared.Eject)
local Units = require(Shared.Units)
local WorldGen = require(Shared.WorldGen)
local ResponderModels = require(script.Parent.ResponderModels)

local SPM = Units.STUDS_PER_METER

local BoardingController = {}
BoardingController.__index = BoardingController

function BoardingController.new(notify: (string, number?) -> ())
	local self = setmetatable({}, BoardingController) :: any
	self.notify = notify
	self.active = false
	return self
end

local function effectsFolder(): Folder
	local f = Workspace:FindFirstChild("LocalEffects")
	if not f then
		local nf = Instance.new("Folder")
		nf.Name = "LocalEffects"
		nf.Parent = Workspace
		f = nf
	end
	return f :: Folder
end

local function block(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material?, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	if shape then
		p.Shape = shape
	end
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = size.Magnitude > 4
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local STEEL = Color3.fromRGB(176, 180, 186)
local WHITE = Color3.fromRGB(236, 238, 240)
local DARK = Color3.fromRGB(34, 38, 44)
local GLASS = Color3.fromRGB(46, 64, 82)
local BLUE = Color3.fromRGB(30, 84, 170)
local TYRE = Color3.fromRGB(24, 24, 26)

-- `base`: on the ground under the door, -Z pointing straight out from the fuselage.
-- Local point (side, up, out) metres -> world.
local function at(base: CFrame, out: number, up: number, side: number): Vector3
	return base:PointToWorldSpace(Vector3.new(side, up, -out) * SPM)
end

local function buildStairs(folder: Instance, base: CFrame, h: number, run: number)
	local m = Instance.new("Model")
	m.Name = "Airstairs"
	m.Parent = folder
	local width = 1.4
	local steps = math.max(2, math.ceil(h / 0.2))
	local foot = 0.6 + run
	for i = 1, steps do
		local f = i / steps
		local out = foot - run * f
		local up = h * f
		local p = at(base, out, up - 0.04, 0)
		block(m, Vector3.new(width, 0.08, run / steps + 0.06) * SPM, CFrame.lookAt(p, p + base.LookVector), STEEL, Enum.Material.DiamondPlate)
	end
	-- top platform at the sill
	local top = at(base, 0.3, h - 0.05, 0)
	block(m, Vector3.new(width + 0.2, 0.1, 0.7) * SPM, CFrame.lookAt(top, top + base.LookVector), STEEL, Enum.Material.DiamondPlate)
	-- handrails and the frame under the stairs
	for _, sx in { -1, 1 } do
		local a = at(base, foot, 0.95, sx * width / 2)
		local b = at(base, 0.2, h + 0.95, sx * width / 2)
		block(m, Vector3.new(0.06 * SPM, 0.06 * SPM, (b - a).Magnitude), CFrame.lookAt((a + b) / 2, b), WHITE, Enum.Material.Metal)
		local c = at(base, foot, 0.05, sx * width / 2)
		local d = at(base, 0.6, h - 0.1, sx * width / 2)
		block(m, Vector3.new(0.12 * SPM, 0.25 * SPM, (d - c).Magnitude), CFrame.lookAt((c + d) / 2, d), WHITE, Enum.Material.Metal)
		-- a post down to the ground under the top
		local post = at(base, 0.6, h / 2, sx * width / 2)
		block(m, Vector3.new(0.12, h, 0.12) * SPM, CFrame.new(post), STEEL, Enum.Material.Metal)
	end
end

-- An apron bus, parked along the aircraft with its doors toward it.
local function buildBus(folder: Instance, base: CFrame, out: number)
	local m = Instance.new("Model")
	m.Name = "ApronBus"
	m.Parent = folder
	local len, w, hgt = 11, 2.6, 2.9
	local c = at(base, out + w / 2 + 0.3, 0, 3)
	-- the bus runs along the fuselage: its length on the base's X (side) axis
	local frame = CFrame.lookAt(c, c + base.RightVector)
	local function part(size: Vector3, pos: Vector3, color: Color3, material: Enum.Material?, shape: Enum.PartType?, rot: CFrame?)
		block(m, size * SPM, frame * CFrame.new(pos * SPM) * (rot or CFrame.new()), color, material, shape)
	end
	part(Vector3.new(w, hgt - 0.5, len), Vector3.new(0, 0.5 + (hgt - 0.5) / 2, 0), WHITE)
	part(Vector3.new(w + 0.04, 0.9, len - 0.8), Vector3.new(0, 1.9, 0), GLASS, Enum.Material.Glass)
	part(Vector3.new(w + 0.05, 0.3, len), Vector3.new(0, 0.75, 0), BLUE)
	part(Vector3.new(w - 0.2, 0.15, len - 0.4), Vector3.new(0, hgt + 0.05, 0), Color3.fromRGB(200, 202, 206))
	for _, z in { -len * 0.33, len * 0.33 } do
		for _, sx in { -1, 1 } do
			part(Vector3.new(0.4, 1, 1), Vector3.new(sx * (w / 2 - 0.15), 0.5, z), TYRE, Enum.Material.Rubber, Enum.PartType.Cylinder)
		end
		-- the wide doors on the aircraft's side (the bus's +X faces the aircraft)
		part(Vector3.new(0.06, 2.1, 1.6), Vector3.new(w / 2 + 0.03, 1.45, z * 0.6), DARK)
	end
end

-- A new flight on the ground: the passengers get on. `model` is the aircraft.
function BoardingController:start(model: Model, cfg: any, input: any?)
	self:stop()
	local core = model.PrimaryPart
	local total = Boarding.passengers(cfg)
	if not core or total <= 0 then
		return
	end
	local cf = core.CFrame
	local d = Eject.door(cfg)
	local door = cf:PointToWorldSpace(Vector3.new(d.side * d.x, d.y, d.z) * SPM)
	local outW = cf:VectorToWorldSpace(Vector3.new(d.side, 0, 0))
	local out = Vector3.new(outW.X, 0, outW.Z)
	out = if out.Magnitude > 0.1 then out.Unit else Vector3.new(-1, 0, 0)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { model }
	for _, name in { "Aircraft", "Debris", "LocalEffects", "Responders" } do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(ignore, f)
		end
	end
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(ignore, p.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local probe = door + out * 4
	local hit = Workspace:Raycast(probe + Vector3.new(0, 30, 0), Vector3.new(0, -300, 0), params)
	local gy = if hit then hit.Position.Y else math.max(WorldGen.meshHeight(probe.X, probe.Z), WorldGen.SEA_LEVEL)
	local h = math.max(0, (door.Y - gy) / SPM) -- sill height, metres
	local ground = Vector3.new(door.X, gy, door.Z)
	local base = CFrame.lookAt(ground, ground + out)

	local folder = Instance.new("Folder")
	folder.Name = "Boarding"
	folder.Parent = effectsFolder()
	local run = Boarding.stairsRun(h)
	if run > 0 then
		buildStairs(folder, base, h, run)
	end
	buildBus(folder, base, Boarding.P.busOutM)
	local exit = ResponderModels.exitDoor()
	exit.Parent = folder
	;(exit.PrimaryPart :: BasePart).CFrame = CFrame.lookAt(door, door + out) * CFrame.new(0, -0.3, 0)

	local shares = Boarding.people(total)
	local every = Boarding.every(#shares)
	local people = {}
	for i, share in shares do
		table.insert(people, { share = share, at = (i - 1) * every + 1.5, look = math.random(), model = nil :: Model?, done = false })
	end
	-- Hold the aircraft while they get on (a runway start has the engines running and no
	-- brake: it would creep off at idle and close the doors at once).
	self.input = input
	if input and input.raw then
		input.raw.parkingBrake = true
	end
	self.active = true
	self.model = model
	self.core = core
	self.start = cf.Position
	self.released = nil :: number?
	self.base = base
	self.h = h
	self.t = 0
	self.total = total
	self.aboard = 0
	self.people = people
	self.folder = folder
	self.nextNote = 10
	self.notify(Boarding.startMessage(total), 7)
end

function BoardingController:update(dt: number)
	if not self.active then
		return
	end
	local core = self.core :: BasePart
	if not core.Parent or not self.model.Parent then
		self:stop()
		return
	end
	-- Where the aircraft came to rest: it is held (anchored) until the flight controller
	-- is ready, then drops onto its gear. Measure moving off from where it settled, not
	-- from where it was built, so the jolt of a restart doesn't close the doors at once.
	local braked = self.input ~= nil and self.input.raw ~= nil and self.input.raw.parkingBrake == true
	if core.Anchored or braked then
		if core.Anchored then
			self.released = nil
		else
			self.released = (self.released or 0) + dt
		end
		self.start = core.Position
	else
		self.released = (self.released or 0) + dt
		if self.released < Boarding.P.settleS then
			self.start = core.Position
		end
	end
	-- the aircraft is moving off: doors closed
	local moved = Vector3.new(core.Position.X - self.start.X, 0, core.Position.Z - self.start.Z).Magnitude / SPM
	local v = core.AssemblyLinearVelocity
	local speed = Vector3.new(v.X, 0, v.Z).Magnitude / SPM
	if Boarding.movedOff(self.released, moved, speed, braked) then
		self:finish()
		return
	end
	self.t += dt
	local base = self.base :: CFrame
	local left = 0
	for i, p in self.people do
		if p.done then
			continue
		end
		left += 1
		local e = self.t - p.at
		if e < 0 then
			continue
		end
		if not p.model then
			p.model = ResponderModels.person(p.look)
			;(p.model :: Model).Parent = self.folder
		end
		local pl = Boarding.at(e, self.h, i)
		if pl.state == "inside" then
			p.done = true
			left -= 1
			if p.model then
				p.model:Destroy()
				p.model = nil
			end
			self.aboard += p.share
			continue
		end
		local pos = at(base, pl.out, pl.up, pl.side)
		if pl.state == "walk" then
			pos += Vector3.new(0, math.abs(math.sin((self.t + p.look) * 9)) * 0.25, 0)
		end
		;((p.model :: Model).PrimaryPart :: BasePart).CFrame = CFrame.lookAt(pos, pos - base.LookVector)
	end
	if self.t >= self.nextNote and left > 0 then
		self.nextNote += 10
		self.notify(string.format("Boarding: %d of %d passengers on board...", math.min(self.aboard, self.total), self.total), 3)
	end
	if left == 0 then
		self:finish()
	end
end

-- Boarding is over (everyone on, or the aircraft moved): say so and clear up.
function BoardingController:finish()
	if not self.active then
		return
	end
	local aboard, total = math.min(self.aboard, self.total), self.total
	self.notify(Boarding.doneMessage(aboard, total), 5)
	self:stop()
end

function BoardingController:stop()
	self.active = false
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
	self.people = {}
end

return BoardingController
