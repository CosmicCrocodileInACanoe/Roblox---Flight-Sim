--!strict
-- Flies the player's rocket. The physics is the pure Rocket module (the same one the
-- offline tests fly); this file turns keys and buttons into its inputs, places the
-- rocket model in the world every frame, runs the camera, switches to the view from
-- space up high, and tells the server about stage separations, the parachute and crashes.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rocket = require(Shared.Rocket)
local RocketPilot = require(Shared.RocketPilot)
local Units = require(Shared.Units)

local Client = script.Parent
local RocketHud = require(Client.RocketHud)
local RocketFx = require(Client.RocketFx)
local SpaceView = require(Client.SpaceView)

local RocketController = {}
RocketController.__index = RocketController

local SPM = Units.STUDS_PER_METER
local MPS = Units.METERS_PER_STUD
local RENDER_NAME = "RocketFlight"
local SINK_NAME = "RocketKeys"

local function remote(remotes: Folder, name: string): RemoteEvent
	return remotes:WaitForChild(name) :: RemoteEvent
end

-- hooks: onWorkshop(), onRelaunch(design), onEnded()
function RocketController.new(model: Model, design: any, slotX: number, remotes: Folder, hooks: any)
	local self = setmetatable({}, RocketController) :: any
	self.model = model
	self.root = model.PrimaryPart or model:WaitForChild("Root") :: BasePart
	self.design = design
	self.slotX = slotX or 0
	self.remotes = remotes
	self.hooks = hooks
	self.alive = true
	local site = Rocket.SITE
	self.state = Rocket.newState(design, (site.padTop + 0.6) * MPS)
	self.pilot = nil :: any
	self.hold = nil :: string?
	self.warpIndex = 1
	self.synced = {}
	self.syncTimer = 0
	self.ended = false
	self.space = SpaceView.new()
	self.camYaw = -math.pi / 2 -- look from the side: downrange is to the right
	self.camPitch = math.rad(-8)
	self.camDist = nil :: number?
	self.dragging = false
	self.connections = {}
	self.lastView = "world"
	self.heatWarned = false

	self.hud = RocketHud.new({
		stage = function()
			self:stage()
		end,
		autoOrbit = function()
			self:toggleAuto("orbit")
		end,
		goHome = function()
			self:toggleAuto("home")
		end,
		prograde = function()
			self:toggleHold("prograde")
		end,
		retrograde = function()
			self:toggleHold("retrograde")
		end,
		chute = function()
			self:armChute()
		end,
		warpUp = function()
			self:warp(1)
		end,
		warpDown = function()
			self:warp(-99)
		end,
		relaunch = function()
			self.hooks.onRelaunch(self.design)
		end,
		workshop = function()
			self.hooks.onWorkshop()
		end,
	})
	self.hud:show("READY ON THE PAD", "Press SPACE (or STAGE) to light the engines. Press 1 to let the autopilot fly to orbit.", 8)

	-- keys
	ContextActionService:BindActionAtPriority(SINK_NAME, function(_name, inputState, io)
		if inputState == Enum.UserInputState.Begin then
			self:onKey(io.KeyCode)
		end
		return Enum.ContextActionResult.Sink
	end, false, 3000, Enum.KeyCode.Space)
	table.insert(self.connections, UserInputService.InputBegan:Connect(function(io, processed)
		if processed then
			return
		end
		if io.UserInputType == Enum.UserInputType.MouseButton2 then
			self.dragging = true
			UserInputService.MouseBehavior = Enum.MouseBehavior.LockCurrentPosition
		elseif io.UserInputType == Enum.UserInputType.Keyboard and io.KeyCode ~= Enum.KeyCode.Space then
			self:onKey(io.KeyCode)
		end
	end))
	table.insert(self.connections, UserInputService.InputEnded:Connect(function(io)
		if io.UserInputType == Enum.UserInputType.MouseButton2 then
			self.dragging = false
			UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		end
	end))
	table.insert(self.connections, UserInputService.InputChanged:Connect(function(io, processed)
		if io.UserInputType == Enum.UserInputType.MouseMovement and self.dragging then
			self.camYaw -= io.Delta.X * 0.006
			self.camPitch = math.clamp(self.camPitch - io.Delta.Y * 0.006, -1.45, 1.45)
		elseif io.UserInputType == Enum.UserInputType.MouseWheel and not processed then
			local d = self.camDist or self:defaultDist()
			self.camDist = math.clamp(d * (1 - io.Position.Z * 0.12), 15, 2500)
		end
	end))

	-- no jumping out of the seat with the space bar
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		self.humanoid = humanoid
		pcall(function()
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		end)
	end

	local cam = Workspace.CurrentCamera
	self.oldCameraType = cam.CameraType
	cam.CameraType = Enum.CameraType.Scriptable
	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt)
		local ok, err = pcall(self.frame, self, dt)
		if not ok then
			warn("[Rocket] " .. tostring(err))
		end
	end)
	return self
end

function RocketController:defaultDist(): number
	local hStuds = (self.state.height - Rocket.bottomOffset(self.state)) * SPM
	return math.max(hStuds * 1.7, 40)
end

-- Keyboard -----------------------------------------------------------------------------

function RocketController:onKey(k: Enum.KeyCode)
	if k == Enum.KeyCode.Space then
		self:stage()
	elseif k == Enum.KeyCode.Z then
		self.state.throttle = 1
	elseif k == Enum.KeyCode.X then
		self.state.throttle = 0
	elseif k == Enum.KeyCode.One then
		self:toggleAuto("orbit")
	elseif k == Enum.KeyCode.Two then
		self:toggleAuto("home")
	elseif k == Enum.KeyCode.F then
		self:toggleHold("prograde")
	elseif k == Enum.KeyCode.G then
		self:toggleHold("retrograde")
	elseif k == Enum.KeyCode.P then
		self:armChute()
	elseif k == Enum.KeyCode.Period then
		self:warp(1)
	elseif k == Enum.KeyCode.Comma then
		self:warp(-1)
	elseif k == Enum.KeyCode.R then
		self.hooks.onRelaunch(self.design)
	elseif k == Enum.KeyCode.M then
		self.hooks.onWorkshop()
	elseif k == Enum.KeyCode.H then
		self.hud:toggle()
	elseif k == Enum.KeyCode.C then
		self.camYaw, self.camPitch, self.camDist = -math.pi / 2, math.rad(-8), nil
	end
end

function RocketController:stage()
	if self.ended then
		return
	end
	self:handle(Rocket.stage(self.state))
end

function RocketController:armChute()
	self:handle(Rocket.armChute(self.state))
end

function RocketController:toggleAuto(mode: string)
	if self.pilot and self.pilot.mode == mode then
		self.pilot = nil
		self.hud:show("Autopilot off", nil, 2)
		return
	end
	self.pilot = RocketPilot.new(mode)
	self.hold = nil
	if mode == "orbit" then
		self.hud:show("AUTOPILOT: TO ORBIT", "Sit back! It stages by itself. Press 1 again to take over.", 5, Color3.fromRGB(70, 200, 110))
	else
		self.hud:show("AUTOPILOT: COMING HOME", "Burning backwards to drop into the air, then the parachute.", 5, Color3.fromRGB(70, 200, 110))
	end
end

function RocketController:toggleHold(mode: string)
	self.pilot = nil
	self.hold = if self.hold == mode then nil else mode
end

function RocketController:warp(step: number)
	local maxWarp = Rocket.maxWarp(self.state)
	local i = math.clamp(self.warpIndex + step, 1, #Rocket.WARPS)
	while i > 1 and Rocket.WARPS[i] > maxWarp do
		i -= 1
	end
	if step > 0 and i == self.warpIndex and maxWarp <= 1 then
		self.hud:show("Can't speed up time now", "Only while coasting in space with the engines off, or under the parachute.", 3)
	end
	self.warpIndex = i
end

-- Events from the physics -------------------------------------------------------------

local GOOD = Color3.fromRGB(70, 200, 110)
local KEYC = Color3.fromRGB(143, 208, 255)

function RocketController:handle(events: { any })
	local ev = self.remotes:FindFirstChild("RocketEvent") :: RemoteEvent?
	for _, e in events do
		local k = e.kind
		if k == "ignite" then
			if not self.state.launched then
				self.hud:show("IGNITION", nil, 2, Color3.fromRGB(255, 170, 70))
			end
		elseif k == "liftoff" then
			self.hud:show("LIFTOFF!", "Hold D to lean over slowly toward the right as you climb.", 4, Color3.fromRGB(255, 200, 80))
		elseif k == "drop" then
			self.hud:show("Stage separation", nil, 2)
			if ev then
				ev:FireServer("drop", e.section)
			end
			self.camDist = nil
		elseif k == "boosters" then
			self.hud:show("Boosters away", nil, 2)
			if ev then
				ev:FireServer("boosters", e.part)
			end
		elseif k == "chute_armed" then
			self.hud:show("Parachute armed", "It opens by itself below 12 km once you slow down.", 3, KEYC)
		elseif k == "no_chute" then
			self.hud:show("No parachute on this stage", nil, 2)
		elseif k == "chute_open" then
			self.hud:show("PARACHUTE OPEN", "You can press . to speed up time while you float down.", 4, GOOD)
		elseif k == "space" then
			self.hud:show("YOU REACHED SPACE!", "Above 30 km. Look at the planet below!", 6, KEYC)
		elseif k == "orbit" then
			self.hud:show("ORBIT!", "You're going round the planet. Press 2 to come home, or . to speed up time.", 8, GOOD)
		elseif k == "crash" then
			self:finish(e)
		elseif k == "landed" then
			-- touching down says nothing and doesn't end the flight: with fuel left the
			-- engines can lift it off again (the physics turns that into "takeoff")
			self.pilot = nil
			self.hold = nil
			self.warpIndex = 1
			self.heatWarned = false
		end
	end
end

function RocketController:summary(): string
	local s = self.state
	local lines = {
		string.format("Highest: %s", RocketHud.fmtDist(s.maxAlt)),
		string.format("Fastest: %d m/s", math.floor(s.maxSpeed + 0.5)),
		string.format("Flight time: %s", RocketHud.fmtTime(s.t)),
	}
	if s.reachedOrbit then
		table.insert(lines, "You made it to ORBIT!")
	elseif s.reachedSpace then
		table.insert(lines, "You made it to SPACE!")
	else
		table.insert(lines, "Space starts at 30 km. Try more fuel or another stage.")
	end
	return table.concat(lines, "\n")
end

-- The rocket broke on the ground or the sea: show how the flight went and the buttons to
-- fly again. The panel doesn't use the word "crashed" (the player asked for that).
function RocketController:finish(e: any)
	if self.ended then
		return
	end
	self.ended = true
	self.pilot = nil
	self.warpIndex = 1
	self.hud:showPanel("FLIGHT OVER", string.format("Hit the %s at %d m/s.\n", if e.water then "sea" else "ground", math.floor((e.speed or 0) + 0.5)) .. self:summary(),
		Color3.fromRGB(235, 80, 70))
	local ev = self.remotes:FindFirstChild("RocketEvent") :: RemoteEvent?
	if ev then
		ev:FireServer("crash", self.root.Position)
	end
end

-- Frame -------------------------------------------------------------------------------

function RocketController:groundBelow(pos: Vector3): (number, boolean)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { self.model }
	for _, name in { "Rockets", "RocketDebris", "Aircraft", "Debris" } do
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
	if Workspace.CurrentCamera then
		table.insert(ignore, Workspace.CurrentCamera)
	end
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = false
	local hit = Workspace:Raycast(pos + Vector3.new(0, 20, 0), Vector3.new(0, -4000, 0), params)
	if not hit then
		return 0, true
	end
	local y = hit.Position.Y
	local water = hit.Material == Enum.Material.Water or y < 1.5
	return math.max(y, 0) * MPS, water
end

function RocketController:frame(dt: number)
	if not self.alive then
		return
	end
	if not self.model.Parent or not self.root.Parent then
		-- after a crash the end-of-flight panel stays up until a button is pressed;
		-- otherwise the rocket was taken away (by the server): back to the workshop
		if not self.ended then
			self.ended = true
			self.hooks.onEnded()
		end
		return
	end
	local s = self.state
	dt = math.min(dt, 0.1)
	if not self.ended then
		local input: any = {}
		local turn = 0
		if UserInputService:IsKeyDown(Enum.KeyCode.D) or UserInputService:IsKeyDown(Enum.KeyCode.Right) then
			turn += 1
		end
		if UserInputService:IsKeyDown(Enum.KeyCode.A) or UserInputService:IsKeyDown(Enum.KeyCode.Left) then
			turn -= 1
		end
		turn = math.clamp(turn + self.hud.held.turn, -1, 1) -- on-screen buttons
		local typing = UserInputService:GetFocusedTextBox() ~= nil
		if typing then
			turn = 0
		end
		if turn ~= 0 then
			self.pilot = nil
			self.hold = nil
		end
		if not typing then
			local up = UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) or UserInputService:IsKeyDown(Enum.KeyCode.RightShift) or self.hud.held.throttle > 0
			local down = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl) or self.hud.held.throttle < 0
			if up then
				s.throttle = math.min(1, s.throttle + dt * 0.7)
				self.pilot = nil
			elseif down then
				s.throttle = math.max(0, s.throttle - dt * 0.7)
				self.pilot = nil
			end
		end
		input.turn = turn
		input.hold = self.hold
		if self.pilot then
			local pin, doStage = RocketPilot.update(self.pilot, s, dt)
			if doStage then
				self:handle(Rocket.stage(s))
			end
			input = pin
			if self.pilot.done then
				if self.pilot.message then
					self.hud:show(self.pilot.message, nil, 5)
				end
				self.pilot = nil
			end
		end
		-- time warp drops back as soon as it isn't allowed
		local maxWarp = Rocket.maxWarp(s)
		while self.warpIndex > 1 and Rocket.WARPS[self.warpIndex] > maxWarp do
			self.warpIndex -= 1
		end
		local warp = Rocket.WARPS[self.warpIndex]
		local base = self.lastPlace
		local env = { ground = 0, water = true }
		if s.view == "world" and base then
			env.ground, env.water = self:groundBelow(base)
		end
		self:handle(Rocket.advance(s, input, dt, warp, env))
		if s.heat > 0.5 and not self.heatWarned then
			self.heatWarned = true
			self.hud:show("RE-ENTRY HEAT!", "Point the base forward (G) so the heat shield takes it.", 4, Color3.fromRGB(255, 140, 60))
		end
	end

	-- place the rocket
	local place = Rocket.placement(s)
	local site = Rocket.SITE
	local dir = Vector3.new(site.dirX, 0, site.dirZ)
	local rot = CFrame.Angles(place.tilt, 0, 0)
	local pos: Vector3
	if place.view == "world" then
		pos = Vector3.new(site.x + self.slotX, 0, site.z) + dir * (place.down * SPM) + Vector3.new(0, (place.h) * SPM, 0)
		self.space:exit()
		self.space:updateClimb(place.h)
	else
		pos = Vector3.new(site.x + self.slotX, site.spaceY, site.z)
		self.space:enter()
		self.space:updateClimb(0)
		self.space:update(pos, place.h, place.phi)
	end
	if place.changed then
		self.hud:flash()
		if place.view == "world" then
			self.hud:show("Back in the air", nil, 2)
		end
	end
	self.lastPlace = pos + rot.UpVector * (Rocket.bottomOffset(s) * SPM)
	local cf = CFrame.new(pos) * rot
	self.root.CFrame = cf
	if place.view == "world" and not s.landed and not self.ended then
		local vUp, vT = Rocket.localVelocity(s)
		self.root.AssemblyLinearVelocity = (Vector3.new(0, vUp, 0) + dir * vT) * SPM
	else
		self.root.AssemblyLinearVelocity = Vector3.zero
	end
	self.root.AssemblyAngularVelocity = Vector3.zero

	-- camera: orbit round the middle of what is left of the rocket
	local cam = Workspace.CurrentCamera
	local mid = (Rocket.bottomOffset(s) + (s.height - Rocket.bottomOffset(s)) / 2) * SPM
	local focus = cf * Vector3.new(0, mid, 0)
	local dist = self.camDist or self:defaultDist()
	local offset = CFrame.Angles(0, self.camYaw, 0) * CFrame.Angles(self.camPitch, 0, 0) * Vector3.new(0, 0, dist)
	cam.CFrame = CFrame.lookAt(focus + offset, focus)
	cam.Focus = CFrame.new(focus)

	-- effects (set locally now; the server copies them to everyone)
	local burning = RocketFx.burningText(s)
	local air = Rocket.density(Rocket.altitude(s)) / 1.225
	local m = self.model
	m:SetAttribute("Burning", burning)
	m:SetAttribute("Throttle", s.throttle)
	m:SetAttribute("Chute", s.chute)
	m:SetAttribute("Heat", s.heat)
	m:SetAttribute("Air", air)
	self.syncTimer -= dt
	local sync = self.synced
	local changed = sync.burning ~= burning or sync.chute ~= s.chute or sync.bottom ~= s.bottom
		or math.abs((sync.throttle or -1) - s.throttle) > 0.04 or math.abs((sync.heat or -1) - s.heat) > 0.08
		or math.abs((sync.air or -1) - air) > 0.08
	if changed and self.syncTimer <= 0 then
		self.syncTimer = 0.2
		self.synced = { burning = burning, chute = s.chute, bottom = s.bottom, throttle = s.throttle, heat = s.heat, air = air }
		local ev = self.remotes:FindFirstChild("RocketEvent") :: RemoteEvent?
		if ev then
			ev:FireServer("state", {
				burning = burning, chute = s.chute, bottom = s.bottom, throttle = s.throttle, heat = s.heat, air = air, ignited = s.ignited,
			})
		end
	end

	self.hud:update(s, {
		warp = Rocket.WARPS[self.warpIndex],
		maxWarp = Rocket.maxWarp(s),
		mode = if self.pilot then self.pilot.mode else (self.hold or "off"),
		hold = self.hold,
	})
end

function RocketController:destroy()
	if not self.alive then
		return
	end
	self.alive = false
	RunService:UnbindFromRenderStep(RENDER_NAME)
	ContextActionService:UnbindAction(SINK_NAME)
	for _, c in self.connections do
		c:Disconnect()
	end
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	self.space:destroy()
	self.hud:destroy()
	local humanoid = self.humanoid
	if humanoid and humanoid.Parent then
		pcall(function()
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
		end)
	end
	local cam = Workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	local character = Players.LocalPlayer.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if hum then
		cam.CameraSubject = hum
	end
end

return RocketController
