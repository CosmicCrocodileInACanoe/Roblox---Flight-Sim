--!strict
-- The rocket flight display: height, speed, the top and bottom of the orbit, stage, fuel
-- and throttle, a small map of the orbit round the planet, big messages ("LIFTOFF!",
-- "You reached SPACE!"), buttons for every control, and the end-of-flight panel.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rocket = require(Shared.Rocket)

local RocketHud = {}
RocketHud.__index = RocketHud

local PANEL = Color3.fromRGB(12, 16, 24)
local WHITE = Color3.fromRGB(240, 244, 248)
local DIM = Color3.fromRGB(150, 160, 172)
local KEY = Color3.fromRGB(143, 208, 255)
local GOOD = Color3.fromRGB(70, 200, 110)
local WARN = Color3.fromRGB(240, 170, 50)
local BAD = Color3.fromRGB(235, 80, 70)
local ORANGE = Color3.fromRGB(240, 130, 40)

local function make(className: string, props: { [string]: any }): any
	local inst = Instance.new(className) :: any
	for k, v in props do
		if k ~= "Parent" then
			inst[k] = v
		end
	end
	if props.Parent then
		inst.Parent = props.Parent
	end
	return inst
end

local function round(inst: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = inst
end

function RocketHud.fmtDist(m: number): string
	if m == math.huge then
		return "escape!"
	end
	if math.abs(m) >= 10000 then
		return string.format("%.1f km", m / 1000)
	elseif math.abs(m) >= 1000 then
		return string.format("%.2f km", m / 1000)
	end
	return string.format("%d m", math.floor(m + 0.5))
end

function RocketHud.fmtTime(t: number): string
	if t == math.huge or t ~= t then
		return "-"
	end
	t = math.max(0, t)
	local m = math.floor(t / 60)
	local s = math.floor(t % 60)
	return string.format("%d:%02d", m, s)
end

local BUTTONS = {
	{ id = "stage", text = "STAGE", key = "Space", color = ORANGE },
	{ id = "autoOrbit", text = "AUTO ORBIT", key = "1" },
	{ id = "goHome", text = "COME HOME", key = "2" },
	{ id = "prograde", text = "POINT FORWARD", key = "F" },
	{ id = "retrograde", text = "POINT BACK", key = "G" },
	{ id = "chute", text = "PARACHUTE", key = "P" },
	{ id = "warpUp", text = "TIME FASTER", key = "." },
	{ id = "warpDown", text = "TIME NORMAL", key = "," },
	{ id = "relaunch", text = "RELAUNCH", key = "R" },
	{ id = "workshop", text = "WORKSHOP", key = "M" },
}

function RocketHud.new(callbacks: { [string]: () -> () })
	local self = setmetatable({}, RocketHud) :: any
	self.callbacks = callbacks
	local gui = make("ScreenGui", {
		Name = "RocketHud", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 8,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	self.gui = gui

	-- top readouts
	local top = make("Frame", {
		Parent = gui, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 12),
		Size = UDim2.fromOffset(790, 92), BackgroundColor3 = PANEL, BackgroundTransparency = 0.25,
	})
	round(top, 12)
	local grid = make("UIGridLayout", { Parent = top, CellSize = UDim2.fromOffset(122, 40), CellPadding = UDim2.fromOffset(4, 4), SortOrder = Enum.SortOrder.LayoutOrder })
	make("UIPadding", { Parent = top, PaddingLeft = UDim.new(0, 8), PaddingTop = UDim.new(0, 4) })
	local _ = grid
	self.values = {}
	local order = 0
	local function readout(id: string, title: string)
		order += 1
		local f = make("Frame", { Parent = top, BackgroundTransparency = 1, LayoutOrder = order })
		make("TextLabel", {
			Parent = f, Text = title, Size = UDim2.new(1, 0, 0, 14), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = DIM, TextXAlignment = Enum.TextXAlignment.Left,
		})
		self.values[id] = make("TextLabel", {
			Parent = f, Text = "-", Position = UDim2.fromOffset(0, 14), Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBlack, TextSize = 20, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Left,
		})
	end
	readout("alt", "HEIGHT")
	readout("speed", "SPEED")
	readout("vs", "CLIMB")
	readout("apo", "HIGHEST POINT")
	readout("peri", "LOWEST POINT")
	readout("tapo", "TO HIGHEST")
	readout("stage", "STAGE")
	readout("twr", "PUSH / WEIGHT")
	readout("mass", "MASS")
	readout("warp", "TIME")
	readout("mode", "AUTOPILOT")
	readout("view", "WHERE")

	-- throttle and fuel bars (left)
	local bars = make("Frame", {
		Parent = gui, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -260),
		Size = UDim2.fromOffset(120, 220), BackgroundColor3 = PANEL, BackgroundTransparency = 0.25,
	})
	round(bars, 12)
	local function bar(x: number, title: string, color: Color3): Frame
		make("TextLabel", {
			Parent = bars, Text = title, Position = UDim2.fromOffset(x - 10, 196), Size = UDim2.fromOffset(56, 18),
			BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 11, TextColor3 = DIM,
		})
		local back = make("Frame", { Parent = bars, Position = UDim2.fromOffset(x, 12), Size = UDim2.fromOffset(36, 180), BackgroundColor3 = Color3.fromRGB(40, 46, 58) })
		round(back, 6)
		local fill = make("Frame", { Parent = back, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.fromScale(1, 0.5), BackgroundColor3 = color })
		round(fill, 6)
		return fill
	end
	self.throttleBar = bar(14, "THROTTLE", ORANGE)
	self.fuelBar = bar(70, "FUEL", GOOD)

	-- orbit map (bottom left)
	local map = make("Frame", {
		Parent = gui, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 16, 1, -16),
		Size = UDim2.fromOffset(230, 230), BackgroundColor3 = Color3.fromRGB(4, 6, 14), BackgroundTransparency = 0.15,
		ClipsDescendants = true,
	})
	round(map, 12)
	self.map = map
	self.planet = make("Frame", { Parent = map, AnchorPoint = Vector2.new(0.5, 0.5), BackgroundColor3 = Color3.fromRGB(40, 100, 190) })
	round(self.planet, 999)
	self.atmo = make("UIStroke", { Parent = self.planet, Color = Color3.fromRGB(120, 180, 255), Thickness = 2, Transparency = 0.4 })
	self.dots = {}
	for i = 1, 64 do
		local d = make("Frame", {
			Parent = map, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(3, 3),
			BackgroundColor3 = Color3.fromRGB(255, 255, 255), BorderSizePixel = 0, Visible = false, ZIndex = 2,
		})
		self.dots[i] = d
	end
	self.marker = make("Frame", {
		Parent = map, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(9, 9),
		BackgroundColor3 = ORANGE, BorderSizePixel = 0, ZIndex = 3,
	})
	round(self.marker, 99)
	self.padMarker = make("Frame", {
		Parent = map, AnchorPoint = Vector2.new(0.5, 0.5), Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = GOOD, BorderSizePixel = 0, ZIndex = 3,
	})
	make("TextLabel", {
		Parent = map, Text = "ORBIT MAP", Position = UDim2.fromOffset(8, 4), Size = UDim2.fromOffset(200, 16),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 4,
	})

	-- buttons (right)
	local col = make("Frame", {
		Parent = gui, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, -14, 0.55, 0),
		Size = UDim2.fromOffset(170, #BUTTONS * 46), BackgroundTransparency = 1,
	})
	make("UIListLayout", { Parent = col, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder })
	self.buttons = {}
	for i, b in BUTTONS do
		local btn = make("TextButton", {
			Parent = col, LayoutOrder = i, Size = UDim2.new(1, 0, 0, 40), BackgroundColor3 = b.color or Color3.fromRGB(34, 42, 56),
			BackgroundTransparency = 0.1, Text = "", AutoButtonColor = true,
		})
		round(btn, 8)
		make("TextLabel", {
			Parent = btn, Text = b.text, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(1, -50, 1, 0), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Left,
		})
		make("TextLabel", {
			Parent = btn, Text = b.key, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -8, 0, 0), Size = UDim2.new(0, 44, 1, 0),
			BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = KEY, TextXAlignment = Enum.TextXAlignment.Right,
		})
		btn.Activated:Connect(function()
			local cb = self.callbacks[b.id]
			if cb then
				cb()
			end
		end)
		self.buttons[b.id] = btn
	end

	-- hold-down buttons for touch screens (and mice): tilt and throttle
	self.held = { turn = 0, throttle = 0 }
	local pad = make("Frame", {
		Parent = gui, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -40), Size = UDim2.fromOffset(470, 56),
		BackgroundTransparency = 1,
	})
	make("UIListLayout", { Parent = pad, FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center })
	local function holdButton(text: string, field: string, value: number)
		local b = make("TextButton", {
			Parent = pad, Text = text, Size = UDim2.fromOffset(110, 52), BackgroundColor3 = Color3.fromRGB(34, 42, 56), BackgroundTransparency = 0.15,
			Font = Enum.Font.GothamBlack, TextSize = 16, TextColor3 = WHITE,
		})
		round(b, 10)
		b.MouseButton1Down:Connect(function()
			self.held[field] = value
		end)
		local function up()
			if self.held[field] == value then
				self.held[field] = 0
			end
		end
		b.MouseButton1Up:Connect(up)
		b.MouseLeave:Connect(up)
	end
	holdButton("◀ TILT", "turn", -1)
	holdButton("TILT ▶", "turn", 1)
	holdButton("THROTTLE −", "throttle", -1)
	holdButton("THROTTLE +", "throttle", 1)

	-- help line
	self.help = make("TextLabel", {
		Parent = gui, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -10), Size = UDim2.fromOffset(900, 22),
		BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextSize = 15, TextColor3 = KEY,
		Text = "SPACE stage   A / D tilt   SHIFT / CTRL throttle   Z full   X cut   right-drag look   wheel zoom   H hide",
		TextStrokeTransparency = 0.5,
	})

	-- big message
	self.message = make("TextLabel", {
		Parent = gui, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.3), Size = UDim2.fromOffset(900, 60),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBlack, TextSize = 40, TextColor3 = WHITE, Text = "",
		TextStrokeTransparency = 0.3, TextWrapped = true,
	})
	self.sub = make("TextLabel", {
		Parent = gui, AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0.3, 34), Size = UDim2.fromOffset(900, 30),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 20, TextColor3 = KEY, Text = "",
		TextStrokeTransparency = 0.4, TextWrapped = true,
	})
	self.messageUntil = 0

	-- fade for jumping between the map and space
	self.fade = make("Frame", { Parent = gui, Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 1, ZIndex = 20 })

	-- end-of-flight panel
	local panel = make("Frame", {
		Parent = gui, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.55), Size = UDim2.fromOffset(460, 300),
		BackgroundColor3 = PANEL, BackgroundTransparency = 0.05, Visible = false, ZIndex = 10,
	})
	round(panel, 14)
	self.panel = panel
	self.panelTitle = make("TextLabel", {
		Parent = panel, Text = "", Position = UDim2.fromOffset(20, 14), Size = UDim2.new(1, -40, 0, 40), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack, TextSize = 30, TextColor3 = WHITE, ZIndex = 11,
	})
	self.panelBody = make("TextLabel", {
		Parent = panel, Text = "", Position = UDim2.fromOffset(24, 60), Size = UDim2.new(1, -48, 0, 160), BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium, TextSize = 18, TextColor3 = WHITE, TextWrapped = true, ZIndex = 11,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	})
	local function panelButton(text: string, x: number, color: Color3, id: string)
		local b = make("TextButton", {
			Parent = panel, Text = text, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, x, 1, -18), Size = UDim2.fromOffset(200, 50),
			BackgroundColor3 = color, Font = Enum.Font.GothamBlack, TextSize = 20, TextColor3 = WHITE, ZIndex = 11,
		})
		round(b, 10)
		b.Activated:Connect(function()
			local cb = self.callbacks[id]
			if cb then
				cb()
			end
		end)
	end
	panelButton("FLY AGAIN", 20, Color3.fromRGB(30, 160, 90), "relaunch")
	panelButton("WORKSHOP", 240, Color3.fromRGB(40, 90, 200), "workshop")
	return self
end

function RocketHud:show(text: string, sub: string?, seconds: number?, color: Color3?)
	self.message.Text = text
	self.message.TextColor3 = color or WHITE
	self.sub.Text = sub or ""
	self.messageUntil = os.clock() + (seconds or 4)
end

function RocketHud:flash()
	self.fade.BackgroundTransparency = 0
	TweenService:Create(self.fade, TweenInfo.new(0.7), { BackgroundTransparency = 1 }):Play()
end

function RocketHud:setVisible(on: boolean)
	self.gui.Enabled = on
end

function RocketHud:toggle()
	self.gui.Enabled = not self.gui.Enabled
end

function RocketHud:showPanel(title: string, body: string, color: Color3?)
	self.panelTitle.Text = title
	self.panelTitle.TextColor3 = color or WHITE
	self.panelBody.Text = body
	self.panel.Visible = true
end

function RocketHud:hidePanel()
	self.panel.Visible = false
end

-- s: the Rocket flight state. extra: { warp, mode, hold, view }
function RocketHud:update(s: any, extra: any)
	if os.clock() > self.messageUntil then
		self.message.Text = ""
		self.sub.Text = ""
	end
	local v = self.values
	local h = Rocket.altitude(s)
	local speed = math.sqrt(s.vx * s.vx + s.vy * s.vy)
	local vUp = Rocket.localVelocity(s)
	local o = Rocket.orbit(s)
	v.alt.Text = RocketHud.fmtDist(h)
	v.speed.Text = string.format("%d m/s", math.floor(speed + 0.5))
	v.vs.Text = string.format("%+d m/s", math.floor(vUp + 0.5))
	if s.landed then
		v.apo.Text, v.peri.Text, v.tapo.Text = "-", "-", "-"
	else
		v.apo.Text = RocketHud.fmtDist(o.apo)
		v.apo.TextColor3 = if o.apo > Rocket.SPACE_LINE then GOOD else WHITE
		v.peri.Text = if o.peri < -Rocket.PLANET_RADIUS * 0.5 then "ground" else RocketHud.fmtDist(o.peri)
		v.peri.TextColor3 = if o.peri > Rocket.ATMO_TOP then GOOD elseif o.peri > 0 then WARN else WHITE
		v.tapo.Text = if vUp > 0 then RocketHud.fmtTime(o.timeToApo) else "passed"
	end
	v.stage.Text = string.format("%d of %d", s.sections - s.bottom + 1, s.sections)
	local mass = Rocket.mass(s)
	local twr = s.lastThrust / (mass * Rocket.G0)
	v.twr.Text = string.format("%.2f", twr)
	v.twr.TextColor3 = if s.lastThrust <= 0 then DIM elseif twr < 1 and h < Rocket.ATMO_TOP then WARN else WHITE
	v.mass.Text = string.format("%.1f t", mass / 1000)
	v.warp.Text = if extra.warp > 1 then string.format("%dx faster", extra.warp) else "normal"
	v.warp.TextColor3 = if extra.warp > 1 then WARN else WHITE
	v.mode.Text = extra.mode or "off"
	v.mode.TextColor3 = if extra.mode and extra.mode ~= "off" then GOOD else DIM
	v.view.Text = if h >= Rocket.SPACE_LINE then "SPACE" elseif h >= 10000 then "high sky" else "sky"
	if s.landed then
		v.view.Text = if s.water then "at sea" else "on ground"
	end
	v.view.TextColor3 = if h >= Rocket.SPACE_LINE then KEY else WHITE

	self.throttleBar.Size = UDim2.fromScale(1, s.throttle)
	local left, full = Rocket.stageFuel(s)
	self.fuelBar.Size = UDim2.fromScale(1, if full > 0 then left / full else 0)
	self.fuelBar.BackgroundColor3 = if full > 0 and left / full < 0.15 then BAD else GOOD

	for id, b in self.buttons do
		local on = (id == "autoOrbit" and extra.mode == "orbit") or (id == "goHome" and extra.mode == "home")
			or (id == "prograde" and extra.hold == "prograde") or (id == "retrograde" and extra.hold == "retrograde")
			or (id == "chute" and s.chute ~= "stowed")
		if id ~= "stage" then
			b.BackgroundColor3 = if on then Color3.fromRGB(30, 140, 80) else Color3.fromRGB(34, 42, 56)
		end
	end
	self.buttons.warpUp.Visible = extra.maxWarp > 1
	self.buttons.warpDown.Visible = extra.warp > 1

	if os.clock() >= (self.mapAt or 0) then
		self.mapAt = os.clock() + 0.2
		self:drawMap(s, o)
	end
end

function RocketHud:drawMap(s: any, o: any)
	local R = Rocket.PLANET_RADIUS
	local size = 230
	local reach = R + math.max(Rocket.ATMO_TOP, math.min(if o.apo == math.huge then 300000 else o.apo, 400000), Rocket.altitude(s)) + 30000
	local scale = (size / 2 - 8) / reach
	local cx, cy = size / 2, size / 2
	local pr = R * scale
	self.planet.Size = UDim2.fromOffset(pr * 2, pr * 2)
	self.planet.Position = UDim2.fromOffset(cx, cy)
	local function at(x: number, y: number): UDim2
		return UDim2.fromOffset(cx + x * scale, cy - y * scale)
	end
	self.marker.Position = at(s.x, s.y)
	self.padMarker.Position = at(0, R)
	local pts = if s.landed then {} else Rocket.path(s, #self.dots, if o.period < math.huge then nil else 1800)
	for i, d in self.dots do
		local p = pts[i]
		if p then
			d.Visible = true
			d.Position = at(p[1], p[2])
			local inAir = math.sqrt(p[1] * p[1] + p[2] * p[2]) - R < Rocket.ATMO_TOP
			d.BackgroundColor3 = if inAir then Color3.fromRGB(255, 170, 90) else Color3.fromRGB(255, 255, 255)
		else
			d.Visible = false
		end
	end
end

function RocketHud:destroy()
	self.gui:Destroy()
end

return RocketHud
