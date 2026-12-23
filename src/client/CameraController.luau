--!strict
-- The flight cameras (Shared/CameraViews): chase, cockpit, cabin, wing, tail, belly, tower and
-- free, with mouse look, zoom and impact shake.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Units = require(Shared.Units)
local MathUtil = require(Shared.MathUtil)
local Airports = require(Shared.Airports)
local WorldGen = require(Shared.WorldGen)
local CameraViews = require(Shared.CameraViews)
local CabinLayout = require(Shared.CabinLayout)
local CabinInterior = require(script.Parent.CabinInterior)
local Effects = require(script.Parent.Effects)

local SPM = Units.STUDS_PER_METER

local CameraController = {}
CameraController.__index = CameraController

CameraController.MODES = CameraViews.MODES
-- Seconds without looking around (right mouse drag or right stick) before the chase and
-- cockpit views ease back to straight ahead.
CameraController.RECENTER_DELAY = 10

local defaultPitch = CameraViews.defaultPitch

function CameraController.new()
	local self = setmetatable({}, CameraController) :: any
	self.mode = "chase"
	self.model = nil :: Model?
	self.cfg = nil
	self.yaw = 0
	self.pitch = math.rad(-8)
	self.zoom = 1
	self.camCF = nil :: CFrame?
	self.dragging = false
	self.lastLook = os.clock()
	self.towerPos = nil :: Vector3?
	self.connections = {}
	-- Right-mouse look is polled every frame in update() (see lookInput), so it works even
	-- when another script or a GUI swallows the mouse button events.
	self.lastMouse = nil :: Vector2?
	table.insert(self.connections, UserInputService.InputChanged:Connect(function(input, processed)
		if not self.model then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			self.zoom = math.clamp(self.zoom * (1 - input.Position.Z * 0.1), CameraViews.ZOOM.min, CameraViews.maxZoom(self.mode))
		elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
			local p = input.Position
			if p.Magnitude > 0.15 then
				self.lastLook = os.clock()
				self.yaw -= p.X * 0.05
				self.pitch = math.clamp(self.pitch + p.Y * 0.04, math.rad(-85), math.rad(if self.mode == "free" then 85 else 70))
			end
		end
	end))
	return self
end

-- Radius (metres) of a sphere around the CoM that holds the whole aircraft.
local function aircraftRadius(cfg: any): number
	local f = cfg.geometry and cfg.geometry.fuselage
	local half = if f then math.max(-f.noseZ, f.tailEndZ) else 20
	return math.max(cfg.aero.wingSpan / 2, half)
end

-- The real model's size in body metres, for the wing, tail and belly mounts: every
-- visible outside part (not the invisible Core or the cockpit interior), and the lowest
-- point of the fuselage that isn't landing gear.
local function measure(model: Model, cfg: any): CameraViews.Extents?
	local core = model.PrimaryPart
	if not core then
		return nil
	end
	local inv = core.CFrame:Inverse()
	local MPS = Units.METERS_PER_STUD
	local g = cfg.geometry and cfg.geometry.fuselage
	local hw = if g then (g.halfWidth or g.radius or 1) else 1
	local e = { minX = math.huge, maxX = -math.huge, minY = math.huge, maxY = -math.huge, minZ = math.huge, maxZ = -math.huge }
	local belly = math.huge
	local count = 0
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") and d ~= core and d.Transparency < 1 and not d:GetAttribute("CockpitOnly") then
			local compModel = d:FindFirstAncestorWhichIsA("Model")
			local comp = (d:GetAttribute("Component") :: string?) or (if compModel then compModel.Name else "")
			local c = cfg.components and cfg.components[comp]
			local isGear = c ~= nil and c.gear == true
			local rel = inv * d.CFrame
			local h = d.Size / 2
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local p = rel:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz)) * MPS
						e.minX, e.maxX = math.min(e.minX, p.X), math.max(e.maxX, p.X)
						e.minY, e.maxY = math.min(e.minY, p.Y), math.max(e.maxY, p.Y)
						e.minZ, e.maxZ = math.min(e.minZ, p.Z), math.max(e.maxZ, p.Z)
						if not isGear and math.abs(p.X) < hw * 0.5 and p.Y < 0 then
							belly = math.min(belly, p.Y)
						end
					end
				end
			end
			count += 1
		end
	end
	if count == 0 then
		return nil
	end
	local out: CameraViews.Extents = e :: any
	if belly < math.huge then
		out.bellyY = belly
	end
	return out
end

function CameraController:attach(model: Model, cfg: any)
	self.model = model
	self.cfg = cfg
	self.radius = aircraftRadius(cfg)
	local okMeasure, ext = pcall(measure, model, cfg)
	self.extents = if okMeasure then ext else nil
	self.mounts = {}
	for mode in CameraViews.MOUNTED do
		local ok, m = pcall(CameraViews.mount, cfg, mode, self.extents)
		if ok then
			self.mounts[mode] = m
		end
	end
	self.seat = CabinLayout.seat(cfg)
	self.camCF = nil
	self.yaw = 0
	self.pitch = math.rad(-8)
	self:setMode(self.mode)
	local cam = Workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	RunService:UnbindFromRenderStep("FlightCamera")
	RunService:BindToRenderStep("FlightCamera", Enum.RenderPriority.Camera.Value + 1, function(dt)
		self:update(dt)
	end)
end

function CameraController:detach()
	RunService:UnbindFromRenderStep("FlightCamera")
	if self.dragging then
		self.dragging = false
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
	self:leaveCabin()
	self:applyCockpitVisibility(false)
	self.model = nil
	local cam = Workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = 70
	local character = Players.LocalPlayer.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
end

function CameraController:applyCockpitVisibility(inCockpit: boolean)
	local model = self.model
	if not model then
		return
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d:GetAttribute("HideInCockpit") then
				-- a part with a dent skin stays hidden: the skin (tagged too) shows instead
				local skinned = d.Name ~= "DentSkin" and d:FindFirstChild("DentSkin") ~= nil
				d.LocalTransparencyModifier = if inCockpit or skinned then 1 else 0
			elseif d:GetAttribute("CockpitOnly") then
				-- glass keeps some transparency inside (CockpitTransparency attribute)
				local inside = d:GetAttribute("CockpitTransparency")
				d.Transparency = if inCockpit then (if type(inside) == "number" then inside else 0) else 1
			end
		end
	end
	local character = Players.LocalPlayer.Character
	if character then
		for _, d in character:GetDescendants() do
			if d:IsA("BasePart") or d:IsA("Decal") then
				(d :: any).LocalTransparencyModifier = if inCockpit then 1 else 0
			end
		end
	end
end

-- The passenger's view: in an airliner, an interior built around the window seat with the
-- hull itself out of the way; otherwise the seat beside the pilot.
function CameraController:enterCabin()
	if self.model and self.seat and self.seat.kind == "cabin" then
		self.interior = CabinInterior.new(self.model, self.cfg, self.seat)
	end
end

function CameraController:leaveCabin()
	if self.interior then
		self.interior:destroy()
		self.interior = nil
	end
end

-- Where this view looks when nobody drags it (radians: left, up).
function CameraController:restAngles(): (number, number)
	if self.mode == "cabin" and self.seat then
		return math.rad(self.seat.yaw), math.rad(self.seat.pitch)
	end
	return 0, defaultPitch(self.mode)
end

function CameraController:setMode(mode: string)
	self:leaveCabin()
	self.mode = mode
	self.yaw, self.pitch = self:restAngles()
	self.zoom = math.min(self.zoom, CameraViews.maxZoom(mode))
	if mode == "free" and self.model and self.model.PrimaryPart then
		-- start behind the aircraft, then the view stays put while it turns
		local look = self.model.PrimaryPart.CFrame.LookVector
		self.yaw = if Vector3.new(look.X, 0, look.Z).Magnitude > 0.05 then math.atan2(-look.X, -look.Z) else 0
		self.pitch = math.rad(-12)
	end
	local beside = mode == "cabin" and self.seat ~= nil and self.seat.kind == "seat"
	self:applyCockpitVisibility(mode == "cockpit" or beside)
	if mode == "cabin" then
		self:enterCabin()
	end
	self.towerPos = nil
	if mode == "tower" and self.model and self.model.PrimaryPart then
		local pos = self.model.PrimaryPart.Position
		local id = Airports.nearest(pos.X, pos.Z)
		local l = Airports.layout(id)
		local dist = (Vector3.new(l.cx, pos.Y, l.cz) - pos).Magnitude
		if dist < 9000 then
			local tx, tz = Airports.fromRunway(l, l.terminalHalfLen + 120 * SPM, (l.terminalNear + l.terminalFar) / 2)
			self.towerPos = Vector3.new(tx, l.y + 50 * SPM, tz)
		else
			-- "spotter" camera ahead of the aircraft
			local cf = self.model.PrimaryPart.CFrame
			local ahead = cf.Position + Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z).Unit * 900 + cf.RightVector * 120
			self.towerPos = ahead + Vector3.new(0, 30, 0)
		end
	end
end

-- Hold the right mouse button and drag to look around. Polled each frame:
--   * the cursor is locked in place while held (re-asserted every frame, because
--     Roblox's default camera script resets MouseBehavior);
--   * movement comes from GetMouseDelta when the lock holds, otherwise from the
--     change in cursor position, so it works either way.
function CameraController:lookInput()
	local held = UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
	if held then
		local loc = UserInputService:GetMouseLocation()
		if not self.dragging then
			self.dragging = true
			self.lastMouse = loc
		end
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
		local d = UserInputService:GetMouseDelta()
		if d.Magnitude < 1e-3 and self.lastMouse then
			d = loc - self.lastMouse
		end
		self.lastMouse = loc
		self.lastLook = os.clock() -- holding the look button counts as looking, even if still
		self.yaw -= d.X * 0.006
		self.pitch = math.clamp(self.pitch - d.Y * 0.006, math.rad(-85), math.rad(if self.mode == "free" then 85 else 70))
	elseif self.dragging then
		self.dragging = false
		self.lastMouse = nil
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	end
end

-- Next view; returns its name for the HUD.
function CameraController:cycle(): string
	self:setMode(CameraViews.next(self.mode))
	return CameraViews.label(self.mode)
end

function CameraController:update(dt: number)
	local model = self.model
	if not model then
		return
	end
	local core = model.PrimaryPart
	if not core or not core.Parent then
		return
	end
	local cam = Workspace.CurrentCamera
	local cf = core.CFrame
	self:lookInput()
	-- nobody has looked around for a while: drift back to straight ahead
	-- (the free camera stays wherever it was put)
	local idle = os.clock() - self.lastLook
	if self.mode ~= "free" then
		local restYaw, restPitch = self:restAngles()
		self.yaw = MathUtil.recenter(self.yaw, restYaw, idle, CameraController.RECENTER_DELAY, dt)
		self.pitch = MathUtil.recenter(self.pitch, restPitch, idle, CameraController.RECENTER_DELAY, dt)
	end
	local shake = Effects.shakeAmount
	Effects.shakeAmount = math.max(0, shake - dt * 1.8)
	local shakeCF = CFrame.new()
	if shake > 0.01 then
		local s = shake * 0.6
		shakeCF = CFrame.Angles((math.random() - 0.5) * 0.02 * s, (math.random() - 0.5) * 0.02 * s, (math.random() - 0.5) * 0.01 * s)
	end

	if self.mode == "cockpit" or self.mode == "cabin" then
		local eye = if self.mode == "cabin" then self.seat.eye else self.cfg.cameras.cockpit
		local pos = cf:PointToWorldSpace(Vector3.new(eye[1], eye[2], eye[3]) * SPM)
		local look = CFrame.Angles(0, self.yaw, 0) * CFrame.Angles(self.pitch, 0, 0)
		cam.CFrame = CFrame.new(pos) * cf.Rotation * look * shakeCF
		cam.FieldOfView = CameraViews.FOV[self.mode]
		if self.interior then
			self.interior:follow(cf)
		end
	elseif CameraViews.MOUNTED[self.mode] and self.mounts and self.mounts[self.mode] then
		-- bolted to the airframe: moves and banks with it
		local m = self.mounts[self.mode]
		local pos = cf:PointToWorldSpace(Vector3.new(m.pos[1], m.pos[2], m.pos[3]) * SPM)
		local at = cf:PointToWorldSpace(Vector3.new(m.look[1], m.look[2], m.look[3]) * SPM)
		local base = CFrame.lookAt(pos, at, cf.UpVector)
		local look = CFrame.Angles(0, self.yaw, 0) * CFrame.Angles(self.pitch, 0, 0)
		cam.CFrame = base * look * shakeCF
		cam.FieldOfView = CameraViews.FOV[self.mode] or 70
	elseif self.mode == "free" then
		-- orbit round the aircraft in world axes (it can turn under the camera)
		local orbit = CFrame.Angles(0, self.yaw, 0) * CFrame.Angles(self.pitch, 0, 0)
		local minDist = (self.radius * 1.3 + 6) * SPM
		local dist = math.max(self.cfg.cameras.chaseDistance * SPM * self.zoom, minDist)
		local target = cf.Position
		local camPos = target + orbit:VectorToWorldSpace(Vector3.new(0, 0, dist))
		camPos = self:aboveGround(camPos, model)
		cam.CFrame = CFrame.lookAt(camPos, target) * shakeCF
		cam.FieldOfView = CameraViews.FOV.free
	elseif self.mode == "tower" and self.towerPos then
		local target = cf.Position
		cam.CFrame = CFrame.lookAt(self.towerPos, target) * shakeCF
		local dist = (target - self.towerPos).Magnitude
		cam.FieldOfView = math.clamp(math.deg(2 * math.atan(260 / math.max(dist, 1))), 6, 70)
	else
		-- Chase: follow heading and pitch with lag, ignore most of the roll.
		local look = cf.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude < 0.05 then
			flat = Vector3.new(cf.UpVector.X, 0, cf.UpVector.Z)
		end
		flat = flat.Unit
		local pitchA = math.asin(math.clamp(look.Y, -1, 1)) * 0.7
		local basis = CFrame.lookAt(Vector3.zero, flat) * CFrame.Angles(pitchA, 0, 0)
		local alpha = 1 - math.exp(-dt * 5)
		local lagged = if self.camCF then (self.camCF :: CFrame):Lerp(basis, alpha) else basis
		self.camCF = lagged
		local orbit = lagged * CFrame.Angles(0, self.yaw, 0) * CFrame.Angles(self.pitch, 0, 0)
		-- never closer than the aircraft's own size, or the camera ends up inside the
		-- fuselage or a wing and the aircraft seems to vanish (faces are one-sided)
		local minDist = (self.radius * 1.3 + 6) * SPM
		local dist = math.max(self.cfg.cameras.chaseDistance * SPM * self.zoom, minDist)
		local height = self.cfg.cameras.chaseHeight * SPM * math.sqrt(self.zoom)
		local target = cf.Position + Vector3.new(0, height * 0.35, 0)
		local camPos = target + orbit:VectorToWorldSpace(Vector3.new(0, height * 0.5, dist))
		camPos = self:aboveGround(camPos, model)
		cam.CFrame = CFrame.lookAt(camPos, target + lagged.LookVector * 20) * shakeCF
		cam.FieldOfView = 70
	end
end

-- Keep an outside camera above the ground and water (looking up from below the runway
-- would hide everything).
function CameraController:aboveGround(camPos: Vector3, model: Model): Vector3
	self.rayParams = self.rayParams or RaycastParams.new()
	local params = self.rayParams :: RaycastParams
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { model, Players.LocalPlayer.Character :: any }
	params.IgnoreWater = false
	local hit = Workspace:Raycast(camPos + Vector3.new(0, 400, 0), Vector3.new(0, -800, 0), params)
	-- (the sea surface can't be hit by rays, so it gets its own floor)
	local floorY = math.max(if hit then hit.Position.Y else -math.huge, WorldGen.SEA_LEVEL) + 3 * SPM
	if camPos.Y < floorY then
		return Vector3.new(camPos.X, floorY, camPos.Z)
	end
	return camPos
end

return CameraController
