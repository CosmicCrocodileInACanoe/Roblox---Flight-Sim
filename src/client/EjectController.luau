--!strict
-- The pilot after pressing / (see Shared/Eject and server/EjectService): falls clear of
-- the aircraft, opens the parachute when they press / or Space (only then: it never
-- opens by itself), floats down steering with W A S D, and lands on foot. An altimeter
-- shows the height in free fall and turns amber, then red, as the ground comes up; hit
-- the ground without a canopy and it's over (the server ends the character). C swaps the camera between following
-- you and watching the aircraft you left (it flies on and crashes).
--
-- The character belongs to this client, so the parachute is flown here: a VectorForce
-- gives Eject.accel (drag and steering), an AlignOrientation keeps the body the right
-- way up (flat in free fall, hanging under the canopy). The server shows the canopy to
-- everyone when told "open" and takes it away on "landed".

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ChatKey = require(script.Parent.ChatKey)

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Eject = require(Shared.Eject)
local Units = require(Shared.Units)
local WorldGen = require(Shared.WorldGen)

local SPM = Units.STUDS_PER_METER
local MPS = Units.METERS_PER_STUD

local EjectController = {}
EjectController.__index = EjectController

export type Hooks = {
	notify: (string, number?) -> (),
	-- the aircraft the pilot left (it flies on, then lies where it crashed)
	getAircraft: () -> Model?,
}

function EjectController.new(remotes: Folder, hooks: Hooks)
	local self = setmetatable({}, EjectController) :: any
	self.remotes = remotes
	self.hooks = hooks
	self.active = false
	self.phase = "none" -- "freefall" | "open" | "swim" | "ground" | "none"
	self.view = "me" -- "me" | "aircraft"
	self.t = 0
	self.lastSink = 0
	self:buildAltimeter()
	return self
end

-- The free-fall altimeter: a big height readout and what to do, at the top of the screen.
function EjectController:buildAltimeter()
	local gui = Instance.new("ScreenGui")
	gui.Name = "Altimeter"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 30
	gui.Enabled = false
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0, 70)
	frame.Size = UDim2.fromOffset(340, 86)
	frame.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
	frame.BackgroundTransparency = 0.25
	frame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame
	local alt = Instance.new("TextLabel")
	alt.Name = "Height"
	alt.BackgroundTransparency = 1
	alt.Size = UDim2.new(1, 0, 0, 50)
	alt.Font = Enum.Font.GothamBlack
	alt.TextSize = 40
	alt.TextColor3 = Color3.new(1, 1, 1)
	alt.Text = ""
	alt.Parent = frame
	local hint = Instance.new("TextLabel")
	hint.Name = "Hint"
	hint.BackgroundTransparency = 1
	hint.Position = UDim2.new(0, 0, 0, 50)
	hint.Size = UDim2.new(1, 0, 0, 30)
	hint.Font = Enum.Font.GothamBold
	hint.TextSize = 18
	hint.TextColor3 = Color3.fromRGB(143, 208, 255)
	hint.Text = ""
	hint.Parent = frame
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	self.altGui, self.altFrame, self.altLabel, self.altHint = gui, frame, alt, hint
end

local ALT_COLORS = {
	ok = Color3.fromRGB(14, 18, 26),
	warn = Color3.fromRGB(190, 120, 20),
	pull = Color3.fromRGB(200, 30, 30),
}
local ALT_HINTS = {
	ok = "Free fall! Press / or Space to open your parachute",
	warn = "Getting low: open your parachute (/ or Space)",
	pull = "OPEN YOUR PARACHUTE NOW! (/ or Space)",
}

function EjectController:updateAltimeter(agl: number)
	if not self.altGui then
		return
	end
	local show = self.active and (self.phase == "freefall" or self.phase == "open")
	self.altGui.Enabled = show
	if not show then
		return
	end
	local m = math.max(0, math.floor(agl / 10 + 0.5) * 10)
	self.altLabel.Text = if m >= 1000 then string.format("%d,%03d m", m // 1000, m % 1000) else string.format("%d m", m)
	if self.phase == "open" then
		self.altFrame.BackgroundColor3 = ALT_COLORS.ok
		self.altHint.Text = "Canopy open. Steer with W A S D"
	else
		local w = Eject.altitudeWarning(agl)
		local flash = w == "pull" and (os.clock() % 0.5) < 0.25
		self.altFrame.BackgroundColor3 = if flash then Color3.fromRGB(90, 10, 10) else ALT_COLORS[w]
		self.altHint.Text = if self.wantOpen then "Opening as soon as you're clear..." else ALT_HINTS[w]
	end
end

local function parts(): (Model?, Humanoid?, BasePart?)
	local character = Players.LocalPlayer.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local hrp = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return character, hum, hrp
end

function EjectController:start(kind: string, onGround: boolean, pos: Vector3, vel: Vector3)
	self:stop()
	local character, hum, hrp = parts()
	if not character or not hum or not hrp then
		return
	end
	self.active = true
	self.kind = kind
	self.t = 0
	self.openAt = nil
	self.wantOpen = false
	self.lastSink = 0
	self.view = "me"
	-- we own the character: put it where the server did, at the aircraft's speed
	local look = hrp.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	flatLook = if flatLook.Magnitude > 1e-3 then flatLook.Unit else Vector3.new(0, 0, -1)
	hrp.CFrame = CFrame.lookAt(pos, pos + flatLook)
	hrp.AssemblyLinearVelocity = vel
	hrp.AssemblyAngularVelocity = Vector3.zero

	self.rayParams = RaycastParams.new()
	self.rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { character }
	for _, name in { "Aircraft", "Debris", "LocalEffects", "Responders" } do
		local f = Workspace:FindFirstChild(name)
		if f then
			table.insert(ignore, f)
		end
	end
	self.rayParams.FilterDescendantsInstances = ignore

	if onGround then
		self.phase = "ground"
		hum.PlatformStand = false
	else
		self.phase = "freefall"
		hum.PlatformStand = true
		local att = Instance.new("Attachment")
		att.Name = "EjectAttachment"
		att.Parent = hrp
		local vf = Instance.new("VectorForce")
		vf.Name = "ParachuteForce"
		vf.Attachment0 = att
		vf.RelativeTo = Enum.ActuatorRelativeTo.World
		vf.ApplyAtCenterOfMass = true
		vf.Force = Vector3.zero
		vf.Parent = hrp
		local ao = Instance.new("AlignOrientation")
		ao.Name = "ParachuteAttitude"
		ao.Mode = Enum.OrientationAlignmentMode.OneAttachment
		ao.Attachment0 = att
		ao.Responsiveness = 10
		ao.MaxTorque = 1e7
		ao.CFrame = hrp.CFrame.Rotation
		ao.Parent = hrp
		self.att, self.vf, self.ao = att, vf, ao
	end
	local cam = Workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.CameraSubject = hum
	cam.FieldOfView = 70

	-- / or Space opens the parachute; C swaps the camera (the chat key moves to ' until
	-- you're down)
	if not onGround then
		ChatKey.hold("parachute")
	end
	ContextActionService:BindActionAtPriority("EjectControls", function(_, state, input)
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		if input.KeyCode == Enum.KeyCode.C or input.KeyCode == Enum.KeyCode.ButtonR3 then
			self:toggleView()
			return Enum.ContextActionResult.Sink
		end
		if self.phase == "freefall" then
			self.wantOpen = true
			return Enum.ContextActionResult.Sink
		elseif self.phase == "open" then
			return Enum.ContextActionResult.Sink -- (a jump would fight the parachute)
		end
		return Enum.ContextActionResult.Pass -- on the ground Space jumps and / chats as usual
	end, false, Enum.ContextActionPriority.High.Value + 60, Enum.KeyCode.Slash, Enum.KeyCode.Space, Enum.KeyCode.ButtonA, Enum.KeyCode.C, Enum.KeyCode.ButtonR3)
end

function EjectController:toggleView()
	if self.view == "me" and self.hooks.getAircraft() then
		self.view = "aircraft"
		local cam = Workspace.CurrentCamera
		cam.CameraType = Enum.CameraType.Scriptable
		RunService:UnbindFromRenderStep("EjectCamera")
		RunService:BindToRenderStep("EjectCamera", Enum.RenderPriority.Camera.Value + 1, function()
			self:watchAircraft()
		end)
		self.hooks.notify("Camera: watching your aircraft (C to look at yourself)", 3)
	else
		self:followMe()
	end
end

function EjectController:followMe()
	self.view = "me"
	RunService:UnbindFromRenderStep("EjectCamera")
	local _, hum = parts()
	local cam = Workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = 70
	if hum then
		cam.CameraSubject = hum
	end
end

-- From just behind your shoulder, looking at the aircraft, zoomed in as it gets far away.
function EjectController:watchAircraft()
	local model = self.hooks.getAircraft()
	local core = model and model.PrimaryPart
	local _, _, hrp = parts()
	if not core or not core.Parent or not hrp then
		self:followMe()
		return
	end
	local target = core.Position
	local me = hrp.Position + Vector3.new(0, 3, 0)
	local d = target - me
	local dir = if d.Magnitude > 1 then d.Unit else Vector3.new(0, 0, -1)
	local camPos = me - dir * 9 + Vector3.new(0, 2, 0)
	local cam = Workspace.CurrentCamera
	cam.CFrame = CFrame.lookAt(camPos, target)
	local ext = model:GetExtentsSize()
	local size = math.max(ext.X, ext.Z, 20)
	local dist = (target - camPos).Magnitude
	cam.FieldOfView = math.clamp(math.deg(2 * math.atan(size * 1.2 / math.max(dist, 1))), 5, 70)
end

-- Height of the character's feet above the ground or the sea (metres).
function EjectController:heightAboveGround(hrp: BasePart, hum: Humanoid): number
	local pos = hrp.Position
	local hit = Workspace:Raycast(pos, Vector3.new(0, -8000, 0), self.rayParams)
	local gy = if hit then hit.Position.Y else -math.huge
	if WorldGen.meshHeight(pos.X, pos.Z) < WorldGen.SEA_LEVEL - 1 then
		gy = math.max(gy, WorldGen.SEA_LEVEL)
	end
	if gy == -math.huge then
		gy = WorldGen.meshHeight(pos.X, pos.Z)
	end
	return (pos.Y - gy - hum.HipHeight - hrp.Size.Y / 2) * MPS
end

-- Before each physics step: the parachute's force and the body's attitude.
function EjectController:step(dt: number)
	if not self.active or self.phase == "ground" or self.phase == "none" then
		return
	end
	local character, hum, hrp = parts()
	if not character or not hum or not hrp or not self.vf or not self.vf.Parent then
		self:stop()
		return
	end
	if self.phase == "swim" then
		self:swim(hum, hrp)
		return
	end
	self.t += dt
	local agl = self:heightAboveGround(hrp, hum)
	if self.phase == "freefall" and Eject.shouldOpen(self.kind, self.t, self.wantOpen) then
		self.phase = "open"
		self.openAt = self.t
		;(self.remotes:FindFirstChild("RequestEject") :: RemoteEvent):FireServer("open")
		self.hooks.notify("Parachute open! Steer with W A S D. Press C to watch your aircraft.", 6)
	end
	local open = Eject.openFraction(if self.openAt then self.t - self.openAt else nil)
	local v = hrp.AssemblyLinearVelocity * MPS
	self:updateAltimeter(agl)
	local move = hum.MoveDirection
	local mx, mz = move.X, move.Z
	local ax, ay, az = Eject.accel(v.X, v.Y, v.Z, open, mx, mz)
	self.vf.Force = Vector3.new(ax, ay, az) * SPM * hrp.AssemblyMass

	-- attitude: flat and face down in free fall, hanging upright under the canopy,
	-- facing where you're steering (or drifting)
	local flat = Vector3.new(v.X, 0, v.Z)
	if move.Magnitude > 0.1 then
		flat = Vector3.new(mx, 0, mz)
	end
	if flat.Magnitude < 0.3 then
		local lv = hrp.CFrame.LookVector
		flat = Vector3.new(lv.X, 0, lv.Z)
	end
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	local base = CFrame.lookAt(Vector3.zero, flat)
	local tilt = math.rad(-70) * (1 - open)
	self.ao.CFrame = base * CFrame.Angles(tilt, 0, 0)

	-- touchdown: on the ground, on a roof, or in the sea
	local feetY = hrp.Position.Y - hum.HipHeight - hrp.Size.Y / 2
	local inSea = feetY < WorldGen.SEA_LEVEL + 1 and WorldGen.meshHeight(hrp.Position.X, hrp.Position.Z) < WorldGen.SEA_LEVEL - 1
	-- (not FloorMaterial: it isn't kept up to date while PlatformStand is on)
	if agl < 0.3 or inSea then
		-- (the speed from the frame before: the ground has already stopped this one)
		self:land(inSea, math.max(self.lastSink, -v.Y), open)
		return
	end
	self.lastSink = -v.Y
end

function EjectController:removeForces()
	for _, k in { "vf", "ao", "att" } do
		local inst = self[k]
		if inst then
			inst:Destroy()
		end
		self[k] = nil
	end
end

-- In the sea (the sea surface is a picture, not water you can stand in): float at the
-- surface, head and shoulders out, and swim with W A S D until the ground comes up under
-- you near the shore.
function EjectController:swim(hum: Humanoid, hrp: BasePart)
	local pos = hrp.Position
	if WorldGen.meshHeight(pos.X, pos.Z) > WorldGen.SEA_LEVEL - 1 then
		-- the beach: stand up and walk
		self:removeForces()
		self.phase = "ground"
		self.hooks.notify("You made it to the shore!", 4)
		return
	end
	local stand = hum.HipHeight + hrp.Size.Y / 2
	local targetY = WorldGen.SEA_LEVEL + stand * 0.25
	local vy = hrp.AssemblyLinearVelocity.Y
	local g = Workspace.Gravity
	local ay = g + (targetY - pos.Y) * 6 - vy * 4
	self.vf.Force = Vector3.new(0, math.clamp(ay, 0, g * 3) * hrp.AssemblyMass, 0)
end

function EjectController:land(inSea: boolean, sink: number?, open: number?)
	local _, hum, hrp = parts()
	local remote = self.remotes:FindFirstChild("RequestEject") :: RemoteEvent
	local how = Eject.landing(sink or 0, open or 1)
	if how == "fatal" then
		-- no canopy (or far too late): the server ends the character and you respawn
		self:removeForces()
		self.phase = "none"
		self.active = false
		ContextActionService:UnbindAction("EjectControls")
		ChatKey.release("parachute")
		self:updateAltimeter(0)
		remote:FireServer("splat")
		self.hooks.notify(if (open or 0) < 0.5
			then "You hit the " .. (if inSea then "sea" else "ground") .. " before opening your parachute! Next time press / or Space in time."
			else "You opened your parachute far too late! Next time open it higher up.", 8)
		return
	end
	if inSea and self.vf then
		-- keep the force (now buoyancy) and drop the attitude hold: you swim upright
		if self.ao then
			self.ao:Destroy()
			self.ao = nil
		end
		self.phase = "swim"
	else
		self:removeForces()
		self.phase = "ground"
	end
	if hum then
		hum.PlatformStand = false
		hum:ChangeState(Enum.HumanoidStateType.GettingUp)
	end
	if hrp then
		-- stand up straight
		local lv = hrp.CFrame.LookVector
		local flat = Vector3.new(lv.X, 0, lv.Z)
		hrp.CFrame = CFrame.lookAt(hrp.Position, hrp.Position + (if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)))
	end
	remote:FireServer("landed")
	ChatKey.release("parachute")
	self:updateAltimeter(0)
	self.hooks.notify(if inSea
		then "Splashdown! Swim to the shore with W A S D, or press M for the menu or R to fly again."
		elseif how == "hard" then "Oof, a hard landing, but you're OK! Walk around, or press M for the menu or R to fly again."
		else "You landed safely! Walk around, or press M for the menu or R to fly again.", 8)
end

-- A new flight, a new character or the menu's hangar / rockets: back to normal.
function EjectController:stop()
	if not self.active then
		return
	end
	self.active = false
	self.phase = "none"
	ContextActionService:UnbindAction("EjectControls")
	ChatKey.release("parachute")
	RunService:UnbindFromRenderStep("EjectCamera")
	self:removeForces()
	self:updateAltimeter(0)
	local _, hum = parts()
	if hum and hum.PlatformStand then
		hum.PlatformStand = false
	end
	self.view = "me"
end

function EjectController:isActive(): boolean
	return self.active
end

return EjectController
