--!strict
-- Keyboard / gamepad input -> raw pilot controls. Digital keys ramp smoothly so a tap
-- is a small input and a hold is a full deflection. Uses ContextActionService with a
-- high priority and sinks the keys while flying, so the default character controls
-- (including Space = jump out of the seat) never fire mid-flight.

local ContextActionService = game:GetService("ContextActionService")
local UserInputService = game:GetService("UserInputService")

local InputController = {}
InputController.__index = InputController

local PRIORITY = Enum.ContextActionPriority.High.Value + 50

-- Bindings come from Shared.Controls (the single source for keys and the help popup).
local Controls = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared").Controls)

-- Legacy list for the menu: { keys, label }.
InputController.BINDINGS = {}
for _, r in Controls.rows() do
	table.insert(InputController.BINDINGS, { r.keys, r.label })
end

export type Raw = {
	pitch: number, roll: number, yaw: number, throttle: number,
	flaps: number, gearDown: boolean, brake: number, parkingBrake: boolean,
	speedbrake: number, reverse: boolean, trim: number,
	nozzle: number, -- VTOL nozzle / rotor angle wanted, 0 (flying) .. 1 (hover), in thirds
}

function InputController.new(callbacks: { [string]: () -> () })
	local self = setmetatable({}, InputController) :: any
	self.callbacks = callbacks
	self.held = {} :: { [string]: boolean }
	self.raw = {
		pitch = 0, roll = 0, yaw = 0, throttle = 0, flaps = 1, gearDown = true,
		brake = 0, parkingBrake = false, speedbrake = 0, reverse = false, trim = 0,
		nozzle = 0,
	} :: Raw
	self.vtol = false -- the current aircraft can swing its thrust down (FlightController sets it)
	self.maxFlaps = 5
	self.gamepad = { lx = 0, ly = 0, lt = 0, rt = 0, lb = false, rb = false }
	-- on-screen controls (mouse / touch): held buttons and a virtual stick
	self.virtualHeld = {} :: { [string]: boolean }
	self.stick = { x = 0, y = 0, active = false }
	self.bound = false
	return self
end

local HOLD_KEYS: { [Enum.KeyCode]: string } = {}
local PRESS_KEYS: { [Enum.KeyCode]: string } = {}
for _, b in Controls.KEYMAP do
	for _, name in b.keys do
		local ok, code = pcall(function()
			return (Enum.KeyCode :: any)[name]
		end)
		if ok and code then
			if b.kind == "hold" then
				HOLD_KEYS[code] = b.action
			else
				PRESS_KEYS[code] = b.action
			end
		else
			warn("[Controls] unknown key name: " .. name)
		end
	end
end

function InputController:_handle(_actionName: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	local key = input.KeyCode
	if input.UserInputType == Enum.UserInputType.Gamepad1 then
		if key == Enum.KeyCode.Thumbstick1 then
			self.gamepad.lx = input.Position.X
			self.gamepad.ly = input.Position.Y
			return Enum.ContextActionResult.Sink
		elseif key == Enum.KeyCode.ButtonR2 then
			self.gamepad.rt = input.Position.Z
			return Enum.ContextActionResult.Sink
		elseif key == Enum.KeyCode.ButtonL2 then
			self.gamepad.lt = input.Position.Z
			return Enum.ContextActionResult.Sink
		end
	end
	local hold = HOLD_KEYS[key]
	if hold then
		self.held[hold] = state == Enum.UserInputState.Begin or state == Enum.UserInputState.Change
		return Enum.ContextActionResult.Sink
	end
	local press = PRESS_KEYS[key]
	if press then
		if state == Enum.UserInputState.Begin then
			self:_press(press)
		end
		return Enum.ContextActionResult.Sink
	end
	if key == Enum.KeyCode.Space or key == Enum.KeyCode.ButtonA then
		return Enum.ContextActionResult.Sink -- never jump out of the seat
	end
	return Enum.ContextActionResult.Pass
end

-- On-screen controls ----------------------------------------------------------------
function InputController:press(name: string)
	self:_press(name)
end

function InputController:setVirtualHeld(action: string, on: boolean)
	self.virtualHeld[action] = on or nil
end

-- x: -1 (left) .. 1 (right); y: -1 (push, nose down) .. 1 (pull, nose up)
function InputController:setStick(x: number, y: number, active: boolean)
	self.stick.x, self.stick.y, self.stick.active = math.clamp(x, -1, 1), math.clamp(y, -1, 1), active
end

function InputController:setThrottle(v: number)
	self.raw.throttle = math.clamp(v, 0, 1)
end

function InputController:_press(name: string)
	local raw = self.raw
	if name == "gear" then
		raw.gearDown = not raw.gearDown
	elseif name == "flapsDown" then
		raw.flaps = math.min(self.maxFlaps, raw.flaps + 1)
	elseif name == "flapsUp" then
		raw.flaps = math.max(1, raw.flaps - 1)
	elseif name == "parkingBrake" then
		raw.parkingBrake = not raw.parkingBrake
	elseif name == "speedbrake" then
		raw.speedbrake = if raw.speedbrake < 0.25 then 0.5 elseif raw.speedbrake < 0.75 then 1 else 0
	elseif name == "nozzlesDown" and self.vtol then
		-- notches: 0, 30, 60, 90 deg (as thirds of the way down)
		raw.nozzle = math.min(3, math.floor(raw.nozzle * 3 + 0.5) + 1) / 3
	elseif name == "nozzlesUp" and self.vtol then
		raw.nozzle = math.max(0, math.floor(raw.nozzle * 3 + 0.5) - 1) / 3
	end
	local cb = self.callbacks[name]
	if cb then
		cb()
	end
end

-- Roblox chat opens with / by default, and / ejects while flying: move the chat key to
-- ' while the flight keys are bound, and put it back after (the chat window and its
-- button work as usual either way).
local CHAT_KEY_IN_FLIGHT = Enum.KeyCode.Quote
local function chatConfig(): any
	local ok, cfg = pcall(function()
		return game:GetService("TextChatService"):FindFirstChildOfClass("ChatInputBarConfiguration")
	end)
	return if ok then cfg else nil
end

function InputController:bind()
	if self.bound then
		return
	end
	self.bound = true
	local chat = chatConfig()
	if chat then
		pcall(function()
			if chat.KeyboardKeyCode ~= CHAT_KEY_IN_FLIGHT then
				self.chatKey = chat.KeyboardKeyCode
			end
			chat.KeyboardKeyCode = CHAT_KEY_IN_FLIGHT
		end)
	end
	local keys = {}
	for k in HOLD_KEYS do
		table.insert(keys, k)
	end
	for k in PRESS_KEYS do
		table.insert(keys, k)
	end
	table.insert(keys, Enum.KeyCode.Space)
	table.insert(keys, Enum.KeyCode.ButtonA)
	table.insert(keys, Enum.KeyCode.Thumbstick1)
	table.insert(keys, Enum.KeyCode.ButtonR2)
	table.insert(keys, Enum.KeyCode.ButtonL2)
	ContextActionService:BindActionAtPriority("FlightControls", function(a, s, i)
		return self:_handle(a, s, i)
	end, false, PRIORITY, table.unpack(keys))
end

function InputController:unbind()
	if not self.bound then
		return
	end
	self.bound = false
	ContextActionService:UnbindAction("FlightControls")
	local chat = chatConfig()
	if chat and self.chatKey then
		pcall(function()
			chat.KeyboardKeyCode = self.chatKey
		end)
	end
	table.clear(self.held)
	table.clear(self.virtualHeld)
	self.stick.active = false
end

local function ramp(current: number, target: number, rate: number, dt: number): number
	local d = target - current
	local maxStep = rate * dt
	if math.abs(d) <= maxStep then
		return target
	end
	return current + math.sign(d) * maxStep
end

-- Advance continuous axes. Returns the raw control table.
function InputController:update(dt: number): Raw
	local raw, gp = self.raw, self.gamepad
	local h = setmetatable({}, { __index = function(_, k)
		return self.held[k] or self.virtualHeld[k]
	end }) :: any
	local function axis(neg: string, pos: string): number
		return (if h[pos] then 1 else 0) - (if h[neg] then 1 else 0)
	end
	local pitchT = axis("pitchDown", "pitchUp")
	local rollT = axis("rollLeft", "rollRight")
	local yawT = axis("yawLeft", "yawRight")
	-- gamepad overrides when deflected (deadzone 0.12)
	if math.abs(gp.ly) > 0.12 then
		pitchT = -gp.ly
	end
	if math.abs(gp.lx) > 0.12 then
		rollT = gp.lx
	end
	local st = self.stick
	if st.active then
		pitchT, rollT = st.y, st.x
	end
	-- Keyboard: ramp up over ~0.35 s, return to centre faster.
	local function rate(cur: number, tgt: number): number
		return if math.abs(tgt) > math.abs(cur) then 2.8 else 4.5
	end
	raw.pitch = ramp(raw.pitch, pitchT, rate(raw.pitch, pitchT), dt)
	raw.roll = ramp(raw.roll, rollT, rate(raw.roll, rollT), dt)
	raw.yaw = ramp(raw.yaw, yawT, rate(raw.yaw, yawT), dt)

	local thr = axis("throttleDown", "throttleUp")
	if gp.rt > 0.05 or gp.lt > 0.05 then
		thr = gp.rt - gp.lt
	end
	raw.throttle = math.clamp(raw.throttle + thr * 0.45 * dt, 0, 1)
	raw.brake = if h.brake then 1 else 0
	raw.reverse = h.reverse == true
	raw.waterDrop = h.waterDrop == true
	raw.trim = math.clamp(raw.trim + axis("trimDown", "trimUp") * 0.25 * dt, -1, 1)
	return raw
end

function InputController.isTyping(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil
end

return InputController
