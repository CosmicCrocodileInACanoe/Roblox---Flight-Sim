--!strict
-- The hangar: build your own plane from parts, paint each part, then fly it.
--
-- A big shed (local to this player, high above the map so nothing else is in view)
-- with the plane on the floor. The left panel picks parts (nose, body length and width,
-- wing shape, size, position and height, tail, engines, landing gear) or paints them
-- (pick a part in the list or click it on the plane, then a colour). The right panel
-- shows the numbers that matter (weight, power, take-off and landing speeds, top speed)
-- and the balance: a yellow ball marks the centre of mass and a blue one the centre of
-- lift. Keep the blue one a little behind the yellow one, or leave Auto-balance on.
-- Right-drag (or the arrow buttons) turns the view, the wheel zooms.
--
-- Everything the plane is comes from Shared.Hangar; this file is only the shed and the
-- buttons. Save sends the design to the server (HangarService), which registers it, and
-- FLY IT then opens the menu with your plane picked.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Hangar = require(Shared.Hangar)
local AircraftBuilder = require(Shared.AircraftBuilder)
local Units = require(Shared.Units)

local S = Units.STUDS_PER_METER

local HangarUI = {}
HangarUI.__index = HangarUI

local PANEL = Color3.fromRGB(14, 18, 26)
local BTN = Color3.fromRGB(34, 42, 56)
local BTN_ON = Color3.fromRGB(40, 120, 220)
local CARD = Color3.fromRGB(24, 32, 46)
local WHITE = Color3.fromRGB(240, 244, 248)
local DIM = Color3.fromRGB(150, 160, 172)
local KEY = Color3.fromRGB(143, 208, 255)
local GOOD = Color3.fromRGB(30, 160, 90)
local WARN = Color3.fromRGB(235, 150, 50)
local BAD = Color3.fromRGB(220, 70, 60)

-- The shed: far above the map, closed on every side.
local ORIGIN = Vector3.new(0, 7000, 0)
local ROOM = Vector3.new(700, 170, 700) -- studs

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

local function rgb(t: { number }): Color3
	return Color3.fromRGB(t[1], t[2], t[3])
end

-- The shed's floor, walls, roof, lights and a few props.
local function buildRoom(): Folder
	local folder = Instance.new("Folder")
	folder.Name = "HangarRoom"
	local function block(name: string, size: Vector3, pos: Vector3, color: Color3, material: Enum.Material?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Size = size
		p.CFrame = CFrame.new(ORIGIN + pos)
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = folder
		return p
	end
	local W, H, D = ROOM.X, ROOM.Y, ROOM.Z
	-- polished concrete floor with painted lines and a turntable disc
	block("Floor", Vector3.new(W, 2, D), Vector3.new(0, -1, 0), Color3.fromRGB(150, 152, 156), Enum.Material.Concrete)
	local disc = block("Turntable", Vector3.new(0.4, 220, 220), Vector3.new(0, 0.2, 0), Color3.fromRGB(70, 74, 82), Enum.Material.DiamondPlate)
	disc.Shape = Enum.PartType.Cylinder
	disc.CFrame = CFrame.new(ORIGIN + Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.rad(90))
	for _, x in { -150, 150 } do
		block("FloorLine", Vector3.new(2, 0.1, D - 40), Vector3.new(x, 0.05, 0), Color3.fromRGB(240, 200, 40))
	end
	block("FloorLine", Vector3.new(W - 40, 0.1, 2), Vector3.new(0, 0.05, -250), Color3.fromRGB(240, 200, 40))
	-- corrugated walls, a big door at the back, a roof with skylights
	local wall = Color3.fromRGB(196, 200, 206)
	block("WallN", Vector3.new(W, H, 2), Vector3.new(0, H / 2, -D / 2), wall, Enum.Material.CorrodedMetal)
	block("WallS", Vector3.new(W, H, 2), Vector3.new(0, H / 2, D / 2), Color3.fromRGB(120, 126, 134), Enum.Material.DiamondPlate)
	block("WallE", Vector3.new(2, H, D), Vector3.new(W / 2, H / 2, 0), wall, Enum.Material.CorrodedMetal)
	block("WallW", Vector3.new(2, H, D), Vector3.new(-W / 2, H / 2, 0), wall, Enum.Material.CorrodedMetal)
	block("Roof", Vector3.new(W, 2, D), Vector3.new(0, H + 1, 0), Color3.fromRGB(90, 94, 100), Enum.Material.Metal)
	-- roof trusses
	for z = -D / 2 + 50, D / 2 - 50, 100 do
		block("Truss", Vector3.new(W, 6, 4), Vector3.new(0, H - 4, z), Color3.fromRGB(60, 64, 72), Enum.Material.Metal)
	end
	-- light panels: neon strips with lights under them
	for x = -240, 240, 120 do
		for z = -240, 240, 120 do
			local lamp = block("Lamp", Vector3.new(30, 1, 8), Vector3.new(x, H - 8, z), Color3.fromRGB(255, 250, 235), Enum.Material.Neon)
			local light = Instance.new("SurfaceLight")
			light.Face = Enum.NormalId.Bottom
			light.Angle = 120
			light.Range = 60
			light.Brightness = 3
			light.Color = Color3.fromRGB(255, 246, 228)
			light.Shadows = true
			light.Parent = lamp
		end
	end
	local fill = block("FillLight", Vector3.new(1, 1, 1), Vector3.new(0, 60, 120), Color3.new(1, 1, 1))
	fill.Transparency = 1
	local pl = Instance.new("PointLight")
	pl.Range = 60
	pl.Brightness = 1.5
	pl.Parent = fill
	-- props: tool chests, a parts rack and a banner
	for i, x in { -300, -270 } do
		block("ToolChest", Vector3.new(14, 18, 8), Vector3.new(x, 9, -330 + i * 0.1), Color3.fromRGB(200, 40, 40), Enum.Material.Metal)
	end
	for k = 0, 3 do
		block("RackShelf", Vector3.new(60, 1.5, 12), Vector3.new(280, 10 + k * 16, -330), Color3.fromRGB(60, 90, 160), Enum.Material.Metal)
	end
	block("RackPost", Vector3.new(2, 64, 2), Vector3.new(250, 32, -330), Color3.fromRGB(60, 90, 160), Enum.Material.Metal)
	block("RackPost", Vector3.new(2, 64, 2), Vector3.new(310, 32, -330), Color3.fromRGB(60, 90, 160), Enum.Material.Metal)
	local banner = block("Banner", Vector3.new(160, 30, 1), Vector3.new(0, H - 40, -D / 2 + 2), Color3.fromRGB(28, 92, 172))
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Back
	sg.CanvasSize = Vector2.new(800, 150)
	sg.Parent = banner
	make("TextLabel", {
		Parent = sg, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = "OPEN SKIES HANGAR",
		Font = Enum.Font.GothamBlack, TextScaled = true, TextColor3 = Color3.new(1, 1, 1),
	})
	return folder
end

function HangarUI.new(callbacks: any)
	local self = setmetatable({}, HangarUI) :: any
	self.callbacks = callbacks
	self.design = Hangar.default()
	self.autoBalance = true
	self.paintSlot = "Fuselage"
	self.tab = "parts"
	self.open = false
	self.yaw, self.pitch, self.dist = math.rad(-140), math.rad(18), 120
	self.dirty = false
	self.rebuildAt = 0

	local gui = make("ScreenGui", {
		Name = "Hangar", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 12, Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	self.gui = gui
	local scale = Instance.new("UIScale")
	scale.Parent = gui
	local cam = Workspace.CurrentCamera
	local function fit()
		local vp = cam.ViewportSize
		scale.Scale = math.clamp(math.min(vp.X / 1280, vp.Y / 760), 0.5, 1.25)
	end
	fit()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

	-- Title bar
	make("TextLabel", {
		Parent = gui, Text = "HANGAR", Position = UDim2.fromOffset(20, 12), Size = UDim2.fromOffset(300, 40),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBlack, TextColor3 = WHITE, TextSize = 34,
		TextXAlignment = Enum.TextXAlignment.Left, TextStrokeTransparency = 0.6,
	})
	self.status = make("TextLabel", {
		Parent = gui, Text = "Pick parts on the left. Right-drag to look around, wheel to zoom.",
		AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.new(0.5, 0, 0, 16), Size = UDim2.fromOffset(560, 30),
		BackgroundColor3 = PANEL, BackgroundTransparency = 0.3, Font = Enum.Font.GothamMedium, TextColor3 = KEY,
		TextSize = 16, TextWrapped = true,
	})
	round(self.status, 8)

	-- Left panel: tabs + scrolling content
	local left = make("Frame", {
		Parent = gui, Position = UDim2.fromOffset(16, 60), Size = UDim2.new(0, 360, 1, -140),
		BackgroundColor3 = PANEL, BackgroundTransparency = 0.08,
	})
	round(left, 12)
	self.left = left
	local tabParts = make("TextButton", {
		Parent = left, Text = "PARTS", Position = UDim2.fromOffset(10, 10), Size = UDim2.new(0.5, -15, 0, 40),
		BackgroundColor3 = BTN_ON, Font = Enum.Font.GothamBlack, TextColor3 = WHITE, TextSize = 20,
	})
	round(tabParts, 8)
	local tabPaint = make("TextButton", {
		Parent = left, Text = "PAINT", Position = UDim2.new(0.5, 5, 0, 10), Size = UDim2.new(0.5, -15, 0, 40),
		BackgroundColor3 = BTN, Font = Enum.Font.GothamBlack, TextColor3 = WHITE, TextSize = 20,
	})
	round(tabPaint, 8)
	self.tabParts, self.tabPaint = tabParts, tabPaint
	tabParts.Activated:Connect(function()
		self:setTab("parts")
	end)
	tabPaint.Activated:Connect(function()
		self:setTab("paint")
	end)
	local function scroller(): ScrollingFrame
		local sf = make("ScrollingFrame", {
			Parent = left, Position = UDim2.fromOffset(10, 58), Size = UDim2.new(1, -20, 1, -68),
			BackgroundTransparency = 1, BorderSizePixel = 0, ScrollBarThickness = 6, CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
		})
		local l = Instance.new("UIListLayout")
		l.Padding = UDim.new(0, 6)
		l.SortOrder = Enum.SortOrder.LayoutOrder
		l.Parent = sf
		return sf
	end
	self.partsList = scroller()
	self.paintList = scroller()
	self.paintList.Visible = false

	-- Right panel: name, stats, balance, presets
	local right = make("Frame", {
		Parent = gui, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -16, 0, 60), Size = UDim2.new(0, 300, 1, -140),
		BackgroundColor3 = PANEL, BackgroundTransparency = 0.08,
	})
	round(right, 12)
	make("TextLabel", {
		Parent = right, Text = "NAME", Position = UDim2.fromOffset(14, 10), Size = UDim2.new(1, -28, 0, 18),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextColor3 = DIM, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
	})
	local nameBox = make("TextBox", {
		Parent = right, Text = self.design.name, PlaceholderText = "Name your plane", Position = UDim2.fromOffset(14, 30),
		Size = UDim2.new(1, -28, 0, 36), BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE,
		TextSize = 18, ClearTextOnFocus = false,
	})
	round(nameBox, 8)
	nameBox.FocusLost:Connect(function()
		local d = Hangar.sanitize({ name = nameBox.Text })
		self.design.name = if nameBox.Text:match("%S") then d.name else self.design.name
		nameBox.Text = self.design.name
	end)
	self.nameBox = nameBox
	self.statsLabel = make("TextLabel", {
		Parent = right, Text = "", RichText = true, Position = UDim2.fromOffset(14, 76), Size = UDim2.new(1, -28, 0, 250),
		BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextColor3 = WHITE, TextSize = 15, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	})
	-- balance bar: where the centre of lift sits against the centre of mass
	make("TextLabel", {
		Parent = right, Text = "BALANCE", Position = UDim2.fromOffset(14, 330), Size = UDim2.new(1, -28, 0, 18),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextColor3 = DIM, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
	})
	local bar = make("Frame", { Parent = right, Position = UDim2.fromOffset(14, 352), Size = UDim2.new(1, -28, 0, 16), BackgroundColor3 = BTN })
	round(bar, 6)
	local zones = { { 0, 0.18, BAD }, { 0.18, 0.3, WARN }, { 0.3, 0.7, GOOD }, { 0.7, 0.85, WARN }, { 0.85, 1, BAD } }
	for _, z in zones do
		make("Frame", { Parent = bar, Position = UDim2.fromScale(z[1], 0), Size = UDim2.fromScale(z[2] - z[1], 1), BackgroundColor3 = z[3], BackgroundTransparency = 0.35, BorderSizePixel = 0 })
	end
	self.balanceMark = make("Frame", { Parent = bar, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5), Size = UDim2.fromOffset(6, 24), BackgroundColor3 = WHITE, BorderSizePixel = 0 })
	make("TextLabel", {
		Parent = right, Text = "tail-heavy              good              nose-heavy", Position = UDim2.fromOffset(14, 370), Size = UDim2.new(1, -28, 0, 16),
		BackgroundTransparency = 1, Font = Enum.Font.Gotham, TextColor3 = DIM, TextSize = 12,
	})
	self.balanceText = make("TextLabel", {
		Parent = right, Text = "", Position = UDim2.fromOffset(14, 390), Size = UDim2.new(1, -28, 0, 56),
		BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextColor3 = WHITE, TextSize = 14, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	})
	local balBtn = make("TextButton", {
		Parent = right, Text = "", Position = UDim2.fromOffset(14, 448), Size = UDim2.new(1, -28, 0, 34),
		BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 15,
	})
	round(balBtn, 8)
	balBtn.Activated:Connect(function()
		self.autoBalance = not self.autoBalance
		self:changed()
	end)
	self.balanceButton = balBtn
	local markBtn = make("TextButton", {
		Parent = right, Text = "", Position = UDim2.fromOffset(14, 488), Size = UDim2.new(1, -28, 0, 30),
		BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 14,
	})
	round(markBtn, 8)
	self.showMarkers = true
	markBtn.Activated:Connect(function()
		self.showMarkers = not self.showMarkers
		self:refreshMarkers()
		self:refreshPanels()
	end)
	self.markerButton = markBtn
	make("TextLabel", {
		Parent = right, Text = "START FROM", Position = UDim2.fromOffset(14, 526), Size = UDim2.new(1, -28, 0, 18),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextColor3 = DIM, TextSize = 13, TextXAlignment = Enum.TextXAlignment.Left,
	})
	local presets = make("ScrollingFrame", {
		Parent = right, Position = UDim2.fromOffset(14, 546), Size = UDim2.new(1, -28, 1, -556), BackgroundTransparency = 1,
		BorderSizePixel = 0, ScrollBarThickness = 4, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y,
	})
	local pg = Instance.new("UIGridLayout")
	pg.CellSize = UDim2.new(0.5, -4, 0, 32)
	pg.CellPadding = UDim2.fromOffset(6, 6)
	pg.Parent = presets
	for _, pr in Hangar.PRESETS do
		local b = make("TextButton", {
			Parent = presets, Text = pr.label, BackgroundColor3 = CARD, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 14,
		})
		round(b, 6)
		b.Activated:Connect(function()
			local d = Hangar.sanitize(pr.design)
			self.design = d
			self.nameBox.Text = d.name
			self.autoBalance = true
			self:changed()
			self:setStatus(`Started from the {pr.label}. Change any part you like!`)
		end)
	end

	-- Bottom bar: back, save, fly
	local function bottomButton(text: string, x: number, w: number, color: Color3, size: number): TextButton
		local b = make("TextButton", {
			Parent = gui, Text = text, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, x, 1, -16), Size = UDim2.fromOffset(w, 54),
			BackgroundColor3 = color, Font = Enum.Font.GothamBlack, TextColor3 = WHITE, TextSize = size,
		})
		round(b, 10)
		return b
	end
	bottomButton("BACK", -260, 150, BTN, 20).Activated:Connect(function()
		self:hide()
		self.callbacks.onClose()
	end)
	bottomButton("SAVE", -80, 170, BTN_ON, 22).Activated:Connect(function()
		self:save(false)
	end)
	bottomButton("FLY IT!", 130, 210, GOOD, 26).Activated:Connect(function()
		self:save(true)
	end)
	-- view buttons for touch screens
	local function viewButton(text: string, x: number, fn: () -> ())
		local b = make("TextButton", {
			Parent = gui, Text = text, AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, x, 1, -80), Size = UDim2.fromOffset(44, 40),
			BackgroundColor3 = PANEL, BackgroundTransparency = 0.25, Font = Enum.Font.GothamBlack, TextColor3 = WHITE, TextSize = 20,
		})
		round(b, 8)
		b.Activated:Connect(fn)
	end
	viewButton("<", -75, function()
		self.yaw -= math.rad(30)
	end)
	viewButton(">", -25, function()
		self.yaw += math.rad(30)
	end)
	viewButton("+", 25, function()
		self.dist = math.max(self.minDist or 20, self.dist * 0.8)
	end)
	viewButton("-", 75, function()
		self.dist = math.min(self.maxDist or 600, self.dist * 1.25)
	end)

	self:buildPartsList()
	self:buildPaintList()
	return self
end

-- Parts tab ------------------------------------------------------------------------

local function sectionTitle(parent: Instance, order: number, text: string)
	make("TextLabel", {
		Parent = parent, Text = text, LayoutOrder = order, Size = UDim2.new(1, -8, 0, 22), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBlack, TextColor3 = KEY, TextSize = 15, TextXAlignment = Enum.TextXAlignment.Left,
	})
end

function HangarUI:buildPartsList()
	local list = self.partsList
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end
	self.optionButtons = {}
	self.steppers = {}

	-- A row of choice buttons for one design field.
	local function choices(field: string, items: { any }, labelOf: ((any) -> string)?, perRow: number?)
		local n = perRow or math.min(#items, 3)
		local rows = math.ceil(#items / n)
		local f = make("Frame", { Parent = list, LayoutOrder = nextOrder(), Size = UDim2.new(1, -8, 0, rows * 44 - 4), BackgroundTransparency = 1 })
		local grid = Instance.new("UIGridLayout")
		grid.CellSize = UDim2.new(1 / n, -4, 0, 40)
		grid.CellPadding = UDim2.fromOffset(4, 4)
		grid.SortOrder = Enum.SortOrder.LayoutOrder
		grid.Parent = f
		for i, it in items do
			local value = if type(it) == "table" then it.id else it
			local b = make("TextButton", {
				Parent = f, LayoutOrder = i, Text = if labelOf then labelOf(it) else (if type(it) == "table" then it.label else tostring(it)),
				BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 14, TextWrapped = true,
			})
			round(b, 7)
			if type(it) == "table" and it.desc then
				b.MouseEnter:Connect(function()
					self:setStatus(`{it.label}: {it.desc}`)
				end)
			end
			b.Activated:Connect(function()
				self.design[field] = value
				self:changed()
			end)
			table.insert(self.optionButtons, { button = b, field = field, value = value })
		end
		return f
	end
	-- A "- value +" row for a number field.
	local function stepper(title: string, fn: (number) -> (), text: () -> string)
		local f = make("Frame", { Parent = list, LayoutOrder = nextOrder(), Size = UDim2.new(1, -8, 0, 40), BackgroundColor3 = CARD })
		round(f, 7)
		make("TextLabel", {
			Parent = f, Text = title, Position = UDim2.fromOffset(10, 0), Size = UDim2.new(0, 110, 1, 0), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold, TextColor3 = DIM, TextSize = 14, TextXAlignment = Enum.TextXAlignment.Left,
		})
		local value = make("TextLabel", {
			Parent = f, Text = "", Position = UDim2.fromOffset(160, 0), Size = UDim2.new(1, -206, 1, 0), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 15,
		})
		local minus = make("TextButton", {
			Parent = f, Text = "-", Position = UDim2.fromOffset(118, 4), Size = UDim2.fromOffset(36, 32), BackgroundColor3 = BTN_ON,
			Font = Enum.Font.GothamBlack, TextColor3 = WHITE, TextSize = 22,
		})
		round(minus, 6)
		local plus = make("TextButton", {
			Parent = f, Text = "+", AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -6, 0, 4), Size = UDim2.fromOffset(36, 32),
			BackgroundColor3 = BTN_ON, Font = Enum.Font.GothamBlack, TextColor3 = WHITE, TextSize = 22,
		})
		round(plus, 6)
		minus.Activated:Connect(function()
			fn(-1)
			self:changed()
		end)
		plus.Activated:Connect(function()
			fn(1)
			self:changed()
		end)
		table.insert(self.steppers, { label = value, text = text })
	end

	local d = function(): any
		return self.design
	end

	sectionTitle(list, nextOrder(), "NOSE AND COCKPIT")
	choices("nose", Hangar.NOSES, nil, 3)
	sectionTitle(list, nextOrder(), "BODY")
	choices("body", Hangar.BODIES, nil, 3)
	stepper("Length", function(k: number)
		d().sections = math.clamp(d().sections + k, Hangar.MIN_SECTIONS, Hangar.MAX_SECTIONS)
	end, function(): string
		return `{d().sections} section{if d().sections == 1 then "" else "s"}`
	end)
	sectionTitle(list, nextOrder(), "WINGS")
	choices("wing", Hangar.WINGS, nil, 3)
	stepper("Size", function(k: number)
		d().wingSize = math.clamp(d().wingSize + k, 1, #Hangar.WING_SPAN_R)
	end, function(): string
		return `{d().wingSize} of {#Hangar.WING_SPAN_R}`
	end)
	stepper("Position", function(k: number)
		self.autoBalance = false -- moving the wing by hand turns auto-balance off
		d().wingPos = math.clamp(d().wingPos + k * 0.02, 0, 1)
	end, function(): string
		return if self.autoBalance then `{math.floor(d().wingPos * 100 + 0.5)}% (auto)` else `{math.floor(d().wingPos * 100 + 0.5)}% back`
	end)
	choices("wingMount", Hangar.MOUNTS, function(m: any): string
		return m.label .. " wing"
	end, 3)
	sectionTitle(list, nextOrder(), "TAIL")
	choices("tail", Hangar.TAILS, nil, 3)
	stepper("Tail size", function(k: number)
		d().tailSize = math.clamp(d().tailSize + k, 1, #Hangar.TAIL_SIZES)
	end, function(): string
		return `{d().tailSize} of {#Hangar.TAIL_SIZES}`
	end)
	sectionTitle(list, nextOrder(), "ENGINES")
	choices("engine", Hangar.ENGINES, nil, 3)
	choices("engineSize", { 1, 2, 3 }, function(i: any): string
		return ({ "Small", "Medium", "Large" })[i]
	end, 3)
	self.countRow = choices("engineCount", { 1, 2, 4, 6 }, function(i: any): string
		return if i == 1 then "One" elseif i == 2 then "Two" elseif i == 4 then "Four" else "Six"
	end, 4)
	self.mountRow = choices("engineMount", { "wing", "rear" }, function(m: any): string
		return if m == "wing" then "On the wings" else "On the tail"
	end, 2)
	sectionTitle(list, nextOrder(), "LANDING GEAR")
	choices("gear", Hangar.GEARS, nil, 3)

	-- Materials: pick a part group, then what it is built from
	sectionTitle(list, nextOrder(), "MATERIALS")
	self.matGroup = self.matGroup or "body"
	self.matGroupButtons, self.materialButtons, self.extraButtons = {}, {}, {}
	local function grid(n: number, count: number): Frame
		local rows = math.ceil(count / n)
		local f = make("Frame", { Parent = list, LayoutOrder = nextOrder(), Size = UDim2.new(1, -8, 0, rows * 44 - 4), BackgroundTransparency = 1 })
		local g = Instance.new("UIGridLayout")
		g.CellSize = UDim2.new(1 / n, -4, 0, 40)
		g.CellPadding = UDim2.fromOffset(4, 4)
		g.SortOrder = Enum.SortOrder.LayoutOrder
		g.Parent = f
		return f
	end
	local function button(parent: Instance, order: number, text: string, onHover: string?, fn: () -> ()): TextButton
		local b = make("TextButton", {
			Parent = parent, LayoutOrder = order, Text = text, BackgroundColor3 = BTN, Font = Enum.Font.GothamBold,
			TextColor3 = WHITE, TextSize = 14, TextWrapped = true,
		})
		round(b, 7)
		if onHover then
			b.MouseEnter:Connect(function()
				self:setStatus(onHover)
			end)
		end
		b.Activated:Connect(fn)
		return b
	end
	local groupRow = grid(4, #Hangar.MATERIAL_GROUPS)
	for i, g in Hangar.MATERIAL_GROUPS do
		self.matGroupButtons[g.id] = button(groupRow, i, g.label, `Pick what the {string.lower(g.label)} are built from.`, function()
			self.matGroup = g.id
			self:refreshPanels()
		end)
	end
	local matRow = grid(3, #Hangar.MATERIALS)
	for i, m in Hangar.MATERIALS do
		self.materialButtons[m.id] = button(matRow, i, m.label, `{m.label}: {m.desc}`, function()
			self.design.materials[self.matGroup] = m.id
			self:changed()
			self:setStatus(`{Hangar.byId(Hangar.MATERIAL_GROUPS, self.matGroup).label}: {m.label}. {m.desc}`)
		end)
	end
	local allRow = grid(1, 1)
	button(allRow, 1, "Build the whole plane from this material", nil, function()
		local m = self.design.materials[self.matGroup]
		for _, g in Hangar.MATERIAL_GROUPS do
			self.design.materials[g.id] = m
		end
		self:changed()
	end)

	-- Add-ons: tap to fit or remove
	sectionTitle(list, nextOrder(), "ADD-ONS (tap to fit or remove)")
	local exRow = grid(2, #Hangar.EXTRAS)
	for i, e in Hangar.EXTRAS do
		self.extraButtons[e.id] = button(exRow, i, e.label, `{e.label}: {e.desc}`, function()
			local d = self.design
			local at = table.find(d.extras, e.id)
			if at then
				table.remove(d.extras, at)
			else
				-- winglets and tip tanks both sit on the wing tips: fitting one removes the other
				local other = if e.id == "winglets" then "tiptanks" elseif e.id == "tiptanks" then "winglets" else nil
				local o = other and table.find(d.extras, other)
				if o then
					table.remove(d.extras, o)
				end
				table.insert(d.extras, e.id)
			end
			self:changed()
			if not table.find(self.design.extras, e.id) and not at then
				self:setStatus(`{e.label} can't go on a biplane's wings.`)
			end
		end)
	end
	make("Frame", { Parent = list, LayoutOrder = nextOrder(), Size = UDim2.new(1, -8, 0, 8), BackgroundTransparency = 1 })
end

-- Paint tab --------------------------------------------------------------------------

function HangarUI:buildPaintList()
	local list = self.paintList
	make("TextLabel", {
		Parent = list, LayoutOrder = 1, Text = "Pick a part (or click it on the plane), then a colour.",
		Size = UDim2.new(1, -8, 0, 36), BackgroundTransparency = 1, Font = Enum.Font.GothamMedium, TextColor3 = DIM,
		TextSize = 14, TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left,
	})
	self.slotFrame = make("Frame", { Parent = list, LayoutOrder = 2, Size = UDim2.new(1, -8, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1 })
	local sl = Instance.new("UIListLayout")
	sl.Padding = UDim.new(0, 4)
	sl.SortOrder = Enum.SortOrder.LayoutOrder
	sl.Parent = self.slotFrame
	sectionTitle(list, 3, "COLOURS")
	local pal = make("Frame", { Parent = list, LayoutOrder = 4, Size = UDim2.new(1, -8, 0, 5 * 44), BackgroundTransparency = 1 })
	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.new(0.25, -6, 0, 38)
	grid.CellPadding = UDim2.fromOffset(6, 6)
	grid.Parent = pal
	for _, c in Hangar.PALETTE do
		local b = make("TextButton", { Parent = pal, Text = "", BackgroundColor3 = rgb(c), AutoButtonColor = true })
		round(b, 8)
		make("UIStroke", { Parent = b, Color = Color3.new(0, 0, 0), Thickness = 1, Transparency = 0.5 })
		b.Activated:Connect(function()
			self.design.paint[self.paintSlot] = { c[1], c[2], c[3] }
			self:changed(true)
		end)
	end
	local all = make("TextButton", {
		Parent = list, LayoutOrder = 5, Text = "Paint the whole plane this colour", Size = UDim2.new(1, -8, 0, 38),
		BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 14,
	})
	round(all, 8)
	all.Activated:Connect(function()
		local c = Hangar.colourOf(self.design, self.paintSlot)
		for _, slot in Hangar.paintSlots(self.design) do
			if slot ~= "Stripe" and slot ~= "Logo" then
				self.design.paint[slot] = { c[1], c[2], c[3] }
			end
		end
		self:changed(true)
	end)
	local bare = make("TextButton", {
		Parent = list, LayoutOrder = 7, Text = "Bare material (no paint) on this part", Size = UDim2.new(1, -8, 0, 38),
		BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 14,
	})
	round(bare, 8)
	bare.Activated:Connect(function()
		local slot = self.paintSlot
		self.design.paint[slot] = nil
		local shared = slot:find("Engine") ~= nil and self.design.paint.Engine ~= nil
		if shared then
			-- (the engines share one colour: bare metal goes on every engine using it)
			self.design.paint.Engine = nil
		end
		self:changed(true)
		local mat = Hangar.materialOf(self.design, slot)
		local what = if shared then "Engines" else Hangar.partLabel(slot)
		self:setStatus(`{what}: bare {string.lower(mat.label)}.`)
	end)
	local engines = make("TextButton", {
		Parent = list, LayoutOrder = 6, Text = "Same colour on every engine", Size = UDim2.new(1, -8, 0, 38),
		BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 14,
	})
	round(engines, 8)
	engines.Activated:Connect(function()
		local c = Hangar.colourOf(self.design, self.paintSlot)
		for _, slot in Hangar.paintSlots(self.design) do
			if slot:find("Engine") then
				self.design.paint[slot] = { c[1], c[2], c[3] }
			end
		end
		self:changed(true)
	end)
end

function HangarUI:refreshSlots()
	for _, ch in self.slotFrame:GetChildren() do
		if ch:IsA("GuiButton") then
			ch:Destroy()
		end
	end
	for i, slot in Hangar.paintSlots(self.design) do
		local on = slot == self.paintSlot
		local b = make("TextButton", {
			Parent = self.slotFrame, LayoutOrder = i, Text = "      " .. Hangar.partLabel(slot), Size = UDim2.new(1, 0, 0, 32),
			BackgroundColor3 = if on then BTN_ON else BTN, Font = Enum.Font.GothamBold, TextColor3 = WHITE, TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		round(b, 6)
		local sw = make("Frame", { Parent = b, Position = UDim2.fromOffset(8, 7), Size = UDim2.fromOffset(18, 18), BackgroundColor3 = rgb(Hangar.colourOf(self.design, slot)) })
		round(sw, 4)
		b.Activated:Connect(function()
			self:selectSlot(slot)
		end)
	end
end

function HangarUI:selectSlot(slot: string)
	self.paintSlot = slot
	self:refreshSlots()
	self:refreshHighlight()
	self:setStatus(`Painting: {Hangar.partLabel(slot)}. Pick a colour.`)
end

function HangarUI:setTab(tab: string)
	self.tab = tab
	self.partsList.Visible = tab == "parts"
	self.paintList.Visible = tab == "paint"
	self.tabParts.BackgroundColor3 = if tab == "parts" then BTN_ON else BTN
	self.tabPaint.BackgroundColor3 = if tab == "paint" then BTN_ON else BTN
	if tab == "paint" then
		self:refreshSlots()
		self:setStatus("Click a part on the plane, or pick it in the list, then pick a colour.")
	end
	self:refreshHighlight()
end

function HangarUI:setStatus(text: string)
	self.status.Text = text
end

-- Changes ----------------------------------------------------------------------------

-- Something in the design changed: tidy it, balance it, refresh the panels, and rebuild
-- the plane on the floor (a moment later, so quick clicks build once).
function HangarUI:changed(paintOnly: boolean?)
	local name = self.design.name
	self.design = Hangar.sanitize(self.design)
	self.design.name = name
	if self.autoBalance and not paintOnly then
		self.design = Hangar.autoBalance(self.design)
	end
	-- a part that no longer exists can't be the one being painted
	if not table.find(Hangar.paintSlots(self.design), self.paintSlot) then
		self.paintSlot = "Fuselage"
	end
	self:refreshPanels()
	if self.tab == "paint" then
		self:refreshSlots()
	end
	self.dirty = true
	self.rebuildAt = os.clock() + (if paintOnly then 0.05 else 0.15)
end

function HangarUI:refreshPanels()
	local d = self.design
	local eng = Hangar.byId(Hangar.ENGINES, d.engine)
	for _, o in self.optionButtons do
		local on = d[o.field] == o.value
		local allowed = true
		if o.field == "engineCount" then
			allowed = table.find(eng.counts, o.value) ~= nil
		elseif o.field == "engineMount" then
			allowed = eng.mounts ~= nil and d.engineCount == 2 or o.value == "wing"
		elseif o.field == "wingMount" then
			allowed = d.wing ~= "biplane" or o.value == "low" -- (a biplane's lower wing is always low)
		end
		o.button.BackgroundColor3 = if on then BTN_ON elseif allowed then BTN else Color3.fromRGB(26, 30, 38)
		o.button.TextColor3 = if allowed then WHITE else Color3.fromRGB(90, 96, 106)
		o.button.Active = allowed
		o.button.AutoButtonColor = allowed
	end
	self.mountRow.Visible = eng.mounts ~= nil and d.engineCount == 2
	for id, b in self.matGroupButtons do
		b.BackgroundColor3 = if id == self.matGroup then BTN_ON else BTN
	end
	local current = d.materials[self.matGroup]
	for id, b in self.materialButtons do
		b.BackgroundColor3 = if id == current then BTN_ON else BTN
	end
	for id, b in self.extraButtons do
		local on = Hangar.has(d, id)
		local allowed = d.wing ~= "biplane" or (id ~= "winglets" and id ~= "tiptanks")
		b.BackgroundColor3 = if on then BTN_ON elseif allowed then BTN else Color3.fromRGB(26, 30, 38)
		b.TextColor3 = if allowed then WHITE else Color3.fromRGB(90, 96, 106)
		local label = Hangar.byId(Hangar.EXTRAS, id).label
		b.Text = if on then "✓ " .. label else label
	end
	for _, s in self.steppers do
		s.label.Text = s.text()
	end
	local ok, st = pcall(Hangar.stats, d)
	if not ok then
		self.statsLabel.Text = "Can't work this one out: " .. tostring(st)
		return
	end
	self.stats = st
	local function line(k: string, v: string): string
		return `<font color="#96a0ac">{k}</font>  <b>{v}</b>`
	end
	local powerColour = if st.twr < 0.15 then "#ff6a5a" elseif st.twr < 0.22 then "#ffb347" else "#5ad27a"
	self.statsLabel.Text = table.concat({
		line("Weight", string.format("%s kg", tostring(math.floor(st.mass / 10 + 0.5) * 10))),
		line("Wingspan", string.format("%.1f m", st.spanM)) .. "   " .. line("Length", string.format("%.1f m", st.lengthM)),
		line("Engine push", string.format("%.0f kN", st.thrustKn)),
		line("Push / weight", string.format('<font color="%s">%.2f</font>', powerColour, st.twr)),
		line("Take-off speed", `{st.rotateKt} kt`),
		line("Landing speed", `{st.vrefKt} kt`),
		line("Cruise", `{st.cruiseKt} kt`) .. "   " .. line("Top", `{st.topKt} kt`),
		line("Runway needed", `{st.runwayM} m`),
		line("Seats", tostring(st.seats)) .. "   " .. line("Fuel", string.format("%s kg", tostring(math.floor(st.fuelKg / 10 + 0.5) * 10))),
		line("Airframe", string.format("%.1fx as strong", st.strength)) .. "   " .. line("Max g", string.format("%.1f", st.gLimit)),
		`<font color="{powerColour}">{st.powerText}</font>`,
	}, "\n")
	-- balance: margin 0 (tail-heavy) .. 1 (nose-heavy) across the bar
	self.balanceMark.Position = UDim2.fromScale(math.clamp(st.margin, 0, 1), 0.5)
	self.balanceText.Text = st.balanceText
	self.balanceText.TextColor3 = if st.balanceGood then Color3.fromRGB(120, 230, 150) else Color3.fromRGB(255, 170, 120)
	self.balanceButton.Text = if self.autoBalance then "Auto-balance: ON (moves the wing)" else "Auto-balance: OFF (tap to turn on)"
	self.balanceButton.BackgroundColor3 = if self.autoBalance then GOOD else BTN
	self.markerButton.Text = if self.showMarkers then "Centre of mass / lift balls: shown" else "Centre of mass / lift balls: hidden"
end

-- The plane on the floor ----------------------------------------------------------

function HangarUI:rebuild()
	self.dirty = false
	local ok, cfg = pcall(Hangar.toConfig, self.design, "hangar_preview")
	if not ok then
		self:setStatus("That combination didn't work: " .. tostring(cfg))
		return
	end
	self.cfg = cfg
	-- wheels on the floor: the main wheels' bottom below the centre of mass
	local u = cfg.gear.units[2]
	local rest = -(u.pos[2] - u.strutLength - u.wheelRadius)
	local cf = CFrame.new(ORIGIN + Vector3.new(0, rest * S + 0.6, 0)) * CFrame.Angles(0, math.rad(180), 0)
	local built, model = pcall(AircraftBuilder.build, cfg, cf)
	if not built then
		self:setStatus("Couldn't build that: " .. tostring(model))
		return
	end
	if self.model then
		self.model:Destroy()
	end
	model.Name = "HangarPlane"
	for _, p in model:GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
			p.CanTouch = false
			p.CanCollide = false
			-- clickable for painting: the visible parts only (not the invisible core box
			-- or joint parts, which would catch the clicks)
			p.CanQuery = p.Transparency < 1 and p:GetAttribute("Component") ~= nil
		end
	end
	model.Parent = self.room
	self.model = model
	self.centre = cf.Position
	-- camera distance to fit the plane
	local size = math.max(cfg.aero.wingSpan, if self.stats then self.stats.lengthM else 10) * S
	self.minDist = size * 0.5
	self.maxDist = math.min(ROOM.X * 0.6, size * 3)
	self.fitDist = math.clamp(size * 1.15, 30, self.maxDist)
	if not self.distSet then
		self.dist = self.fitDist
	else
		self.dist = math.clamp(self.dist, self.minDist, self.maxDist)
	end
	self:refreshMarkers()
	self:refreshHighlight()
end

local function marker(name: string, color: Color3, text: string): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = Enum.PartType.Ball
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Transparency = 0.15
	p.CastShadow = false
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromOffset(160, 26)
	bb.StudsOffset = Vector3.new(0, 4, 0)
	bb.AlwaysOnTop = true
	bb.Parent = p
	make("TextLabel", {
		Parent = bb, Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Text = text, Font = Enum.Font.GothamBlack,
		TextColor3 = color, TextStrokeTransparency = 0.3, TextSize = 16,
	})
	local h = Instance.new("Highlight")
	h.FillTransparency = 0.2
	h.OutlineTransparency = 0
	h.FillColor = color
	h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	h.Parent = p
	return p
end

function HangarUI:refreshMarkers()
	if not self.comMarker then
		self.comMarker = marker("CentreOfMass", Color3.fromRGB(255, 220, 40), "centre of mass")
		self.colMarker = marker("CentreOfLift", Color3.fromRGB(60, 170, 255), "centre of lift")
	end
	local st = self.stats
	local core = self.model and self.model.PrimaryPart
	local show = self.showMarkers and core ~= nil and st ~= nil and self.open
	for _, m in { self.comMarker, self.colMarker } do
		m.Parent = if show then self.room else nil
	end
	if not show then
		return
	end
	local size = math.clamp((self.cfg and self.cfg.aero.wingSpan or 10) * S * 0.035, 2, 14)
	self.comMarker.Size = Vector3.one * size
	self.colMarker.Size = Vector3.one * size
	local cf = core.CFrame
	self.comMarker.CFrame = cf * CFrame.new(0, size * 0.6, 0)
	self.colMarker.CFrame = cf * CFrame.new(Vector3.new(st.col[1], 0, st.col[3]) * S + Vector3.new(0, size * 0.6, 0))
end

-- Outline the part being painted (paint tab) and the part under the mouse.
function HangarUI:refreshHighlight()
	if not self.highlight then
		local h = Instance.new("Highlight")
		h.FillTransparency = 1
		h.OutlineColor = Color3.fromRGB(255, 230, 60)
		h.OutlineTransparency = 0
		h.DepthMode = Enum.HighlightDepthMode.Occluded
		self.highlight = h
		local hv = Instance.new("Highlight")
		hv.FillColor = Color3.new(1, 1, 1)
		hv.FillTransparency = 0.75
		hv.OutlineTransparency = 1
		hv.DepthMode = Enum.HighlightDepthMode.Occluded
		self.hoverHighlight = hv
	end
	local target = nil
	if self.model and self.tab == "paint" then
		local slot = self.paintSlot
		if slot == "Stripe" or slot == "Logo" then
			slot = if slot == "Stripe" then "Fuselage" else "VerticalStab"
		end
		target = self.model:FindFirstChild(slot)
	end
	self.highlight.Adornee = target
	self.highlight.Parent = if target then self.room else nil
end

function HangarUI:partUnderMouse(): string?
	if not self.model then
		return nil
	end
	local cam = Workspace.CurrentCamera
	local m = UserInputService:GetMouseLocation()
	local ray = cam:ViewportPointToRay(m.X, m.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { self.model }
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 2000, params)
	if not hit then
		return nil
	end
	local comp = hit.Instance:GetAttribute("Component")
	return Hangar.slotForComponent(if type(comp) == "string" then comp else nil)
end

-- Saving and flying ---------------------------------------------------------------

function HangarUI:save(thenFly: boolean)
	self.nameBox:ReleaseFocus()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local before = Players.LocalPlayer:GetAttribute("HangarAircraftId")
	;(remotes:WaitForChild("SaveDesign") :: RemoteEvent):FireServer(self.design)
	self:setStatus("Saving...")
	local token = {}
	self.saveToken = token
	task.spawn(function()
		local t0 = os.clock()
		while os.clock() - t0 < 6 do
			local id = Players.LocalPlayer:GetAttribute("HangarAircraftId")
			if id ~= before and type(id) == "string" then
				break
			end
			task.wait(0.1)
		end
		if self.saveToken ~= token then
			return
		end
		local id = Players.LocalPlayer:GetAttribute("HangarAircraftId")
		if type(id) ~= "string" or id == before then
			self:setStatus("The server didn't answer. Try Save again in a moment.")
			return
		end
		if thenFly then
			local st = self.stats
			self:hide()
			self.callbacks.onFly(id, st)
		else
			self:setStatus(`Saved "{self.design.name}". It's in the menu's aircraft list too.`)
		end
	end)
end

-- Open / close -------------------------------------------------------------------------

function HangarUI:show(design: any?)
	if self.open then
		return
	end
	self.open = true
	if design then
		self.design = Hangar.sanitize(design)
		self.autoBalance = false -- keep the saved wing position
	end
	self.nameBox.Text = self.design.name
	if not self.room then
		self.room = buildRoom()
	end
	self.room.Parent = Workspace
	self.gui.Enabled = true
	local cam = Workspace.CurrentCamera
	self.savedCamera = { type = cam.CameraType, subject = cam.CameraSubject, cf = cam.CFrame, fov = cam.FieldOfView }
	cam.CameraType = Enum.CameraType.Scriptable
	cam.FieldOfView = 60
	-- the player's character would walk off while we build: hold it still
	local char = Players.LocalPlayer.Character
	local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		self.anchoredRoot = not root.Anchored and root or nil
		root.Anchored = true
	end
	self:changed()
	self:rebuild()
	self:setTab(self.tab)

	local dragging = false
	self.conns = {
		UserInputService.InputBegan:Connect(function(io, processed)
			if io.UserInputType == Enum.UserInputType.MouseButton2 then
				dragging = true
			elseif io.UserInputType == Enum.UserInputType.MouseButton1 and not processed then
				local slot = self:partUnderMouse()
				if slot then
					self:setTab("paint")
					self:selectSlot(slot)
				end
			end
		end),
		UserInputService.InputEnded:Connect(function(io)
			if io.UserInputType == Enum.UserInputType.MouseButton2 then
				dragging = false
			end
		end),
		UserInputService.InputChanged:Connect(function(io, processed)
			if io.UserInputType == Enum.UserInputType.MouseMovement and dragging then
				self.yaw -= io.Delta.X * 0.008
				self.pitch = math.clamp(self.pitch + io.Delta.Y * 0.006, math.rad(-5), math.rad(80))
			elseif io.UserInputType == Enum.UserInputType.MouseWheel and not processed then
				self.distSet = true
				self.dist = math.clamp(self.dist * (if io.Position.Z > 0 then 0.88 else 1.14), self.minDist or 20, self.maxDist or 600)
			elseif io.UserInputType == Enum.UserInputType.MouseMovement then
				-- hover: light up the part under the mouse
				local slot = self:partUnderMouse()
				local m = slot and self.model and self.model:FindFirstChild(slot)
				if self.hoverHighlight then
					self.hoverHighlight.Adornee = m
					self.hoverHighlight.Parent = if m then self.room else nil
				end
			end
		end),
		-- touch: one finger drags the view
		UserInputService.TouchMoved:Connect(function(touch, processed)
			if not processed then
				self.yaw -= touch.Delta.X * 0.008
				self.pitch = math.clamp(self.pitch + touch.Delta.Y * 0.006, math.rad(-5), math.rad(80))
			end
		end),
		RunService.RenderStepped:Connect(function(dt)
			self:step(dt)
		end),
	}
end

function HangarUI:step(dt: number)
	if self.dirty and os.clock() >= self.rebuildAt then
		self:rebuild()
	end
	local cam = Workspace.CurrentCamera
	cam.CameraType = Enum.CameraType.Scriptable
	local centre = self.centre or (ORIGIN + Vector3.new(0, 15, 0))
	local look = centre + Vector3.new(0, 4, 0)
	local dir = Vector3.new(math.cos(self.pitch) * math.sin(self.yaw), math.sin(self.pitch), math.cos(self.pitch) * math.cos(self.yaw))
	local eye = look + dir * self.dist
	-- stay inside the shed
	local lo = ORIGIN + Vector3.new(-ROOM.X / 2 + 10, 3, -ROOM.Z / 2 + 10)
	local hi = ORIGIN + Vector3.new(ROOM.X / 2 - 10, ROOM.Y - 12, ROOM.Z / 2 - 10)
	eye = Vector3.new(math.clamp(eye.X, lo.X, hi.X), math.clamp(eye.Y, lo.Y, hi.Y), math.clamp(eye.Z, lo.Z, hi.Z))
	local target = CFrame.lookAt(eye, look)
	cam.CFrame = cam.CFrame:Lerp(target, math.clamp(dt * 10, 0, 1))
	cam.Focus = CFrame.new(look)
end

function HangarUI:hide()
	if not self.open then
		return
	end
	self.open = false
	self.saveToken = nil
	for _, c in self.conns or {} do
		c:Disconnect()
	end
	self.conns = nil
	self.gui.Enabled = false
	if self.model then
		self.model:Destroy()
		self.model = nil
	end
	if self.room then
		self.room.Parent = nil
	end
	local cam = Workspace.CurrentCamera
	local saved = self.savedCamera
	if saved then
		cam.CameraType = saved.type
		cam.CameraSubject = saved.subject
		cam.FieldOfView = saved.fov
		cam.CFrame = saved.cf
	end
	if self.anchoredRoot then
		self.anchoredRoot.Anchored = false
		self.anchoredRoot = nil
	end
end

function HangarUI:isOpen(): boolean
	return self.open
end

return HangarUI
