--!strict
-- Riding a skydive plane (see Shared/Skydive and server/SkydiveService). While you sit
-- in the cabin: a panel shows what the pilot is doing, the height and the jump light,
-- and / or J jumps out (or climbs out when the plane is parked). Space is held back so
-- it can't pop you off the seat by accident. Once you jump, the server's "Ejected"
-- hands you to EjectController: the parachute is yours to open.

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ContextActionService = game:GetService("ContextActionService")
local ChatKey = require(script.Parent.ChatKey)

local SkydiveController = {}
SkydiveController.__index = SkydiveController

export type Hooks = {
	notify: (string, number?) -> (),
}

function SkydiveController.new(remotes: Folder, hooks: Hooks)
	local self = setmetatable({}, SkydiveController) :: any
	self.remotes = remotes
	self.hooks = hooks
	self.riding = false
	self.plane = nil
	self.lastPlane = nil
	self:buildPanel()
	return self
end

function SkydiveController:buildPanel()
	local gui = Instance.new("ScreenGui")
	gui.Name = "SkydivePanel"
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 25
	gui.Enabled = false
	local frame = Instance.new("Frame")
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0, 60)
	frame.Size = UDim2.fromOffset(420, 110)
	frame.BackgroundColor3 = Color3.fromRGB(14, 18, 26)
	frame.BackgroundTransparency = 0.2
	frame.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = frame
	local light = Instance.new("Frame")
	light.Name = "Light"
	light.Position = UDim2.fromOffset(16, 16)
	light.Size = UDim2.fromOffset(44, 44)
	light.BackgroundColor3 = Color3.fromRGB(220, 30, 30)
	light.Parent = frame
	local lc = Instance.new("UICorner")
	lc.CornerRadius = UDim.new(1, 0)
	lc.Parent = light
	local function label(name: string, y: number, h: number, size: number, font: Enum.Font, color: Color3): TextLabel
		local t = Instance.new("TextLabel")
		t.Name = name
		t.BackgroundTransparency = 1
		t.Position = UDim2.fromOffset(74, y)
		t.Size = UDim2.new(1, -86, 0, h)
		t.Font = font
		t.TextSize = size
		t.TextColor3 = color
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextWrapped = true
		t.Text = ""
		t.Parent = frame
		return t
	end
	self.status = label("Status", 10, 28, 22, Enum.Font.GothamBlack, Color3.new(1, 1, 1))
	self.height = label("Height", 40, 24, 18, Enum.Font.GothamBold, Color3.fromRGB(200, 210, 220))
	self.hint = label("Hint", 68, 34, 16, Enum.Font.GothamMedium, Color3.fromRGB(143, 208, 255))
	self.light = light
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	self.gui = gui
end

-- The server sat us in `plane`.
function SkydiveController:start(plane: Model)
	self:stop()
	self.riding = true
	self.plane = plane
	self.lastPlane = plane
	self.gui.Enabled = true
	local character = Players.LocalPlayer.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	local cam = Workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Custom
	cam.FieldOfView = 70
	if hum then
		cam.CameraSubject = hum
	end
	ChatKey.hold("skydive")
	ContextActionService:BindActionAtPriority("SkydiveControls", function(_, state, input)
		if state ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Sink
		end
		if input.KeyCode == Enum.KeyCode.Space or input.KeyCode == Enum.KeyCode.ButtonA then
			return Enum.ContextActionResult.Sink -- (Space would pop you off the seat)
		end
		;(self.remotes:FindFirstChild("RequestSkydive") :: RemoteEvent):FireServer("jump")
		return Enum.ContextActionResult.Sink
	end, false, Enum.ContextActionPriority.High.Value + 70, Enum.KeyCode.Slash, Enum.KeyCode.J, Enum.KeyCode.ButtonX, Enum.KeyCode.Space, Enum.KeyCode.ButtonA)
	self:update()
end

function SkydiveController:update()
	if not self.riding then
		return
	end
	local plane = self.plane
	if not plane or not plane.Parent then
		self:stop()
		return
	end
	local status = plane:GetAttribute("SkydiveStatus")
	local light = plane:GetAttribute("JumpLight")
	local h = plane:GetAttribute("HeightM")
	local leave = plane:GetAttribute("CanLeave")
	self.status.Text = if type(status) == "string" then status else "Skydive plane"
	local m = if type(h) == "number" then math.floor(h / 10 + 0.5) * 10 else 0
	self.height.Text = "Height: " .. (if m >= 1000 then string.format("%d,%03d m", m // 1000, m % 1000) else string.format("%d m", m))
	local green = light == "green"
	self.light.BackgroundColor3 = if green then Color3.fromRGB(40, 220, 60) else Color3.fromRGB(220, 30, 30)
	if leave == "step" then
		self.hint.Text = "Parked. Press / or J to climb out, or stay on for the ride up"
	elseif leave == "moving" then
		self.hint.Text = "Sit tight while the plane is rolling"
	elseif leave == "low" then
		self.hint.Text = "Too low to jump: wait for the climb"
	elseif green then
		self.hint.Text = "Press / or J to JUMP! Then open your parachute yourself (/ or Space)"
	else
		self.hint.Text = "Press / or J to jump whenever you like. Best on the green light"
	end
end

function SkydiveController:stop()
	if not self.riding then
		return
	end
	self.riding = false
	self.plane = nil
	self.gui.Enabled = false
	ContextActionService:UnbindAction("SkydiveControls")
	ChatKey.release("skydive")
end

function SkydiveController:isRiding(): boolean
	return self.riding
end

-- The plane we last rode (the parachute camera can watch it fly on).
function SkydiveController:getPlane(): Model?
	local p = self.lastPlane
	if p and p.Parent then
		return p
	end
	return nil
end

return SkydiveController
