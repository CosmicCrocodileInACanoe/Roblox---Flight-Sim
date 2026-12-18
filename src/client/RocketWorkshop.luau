--!strict
-- The rocket workshop: pick parts from the catalogue and stack them, paint them, check
-- the numbers (how far each stage can push, whether it lifts off, whether it can reach
-- space or orbit), then LAUNCH. The rocket is built from the top down: new parts go
-- under the selected one.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rocket = require(Shared.Rocket)
local RocketBuilder = require(Shared.RocketBuilder)

local RocketWorkshop = {}
RocketWorkshop.__index = RocketWorkshop

local PANEL = Color3.fromRGB(14, 18, 26)
local BTN = Color3.fromRGB(34, 42, 56)
local SEL = Color3.fromRGB(40, 110, 200)
local WHITE = Color3.fromRGB(240, 244, 248)
local DIM = Color3.fromRGB(150, 160, 172)
local KEY = Color3.fromRGB(143, 208, 255)
local GOOD = Color3.fromRGB(30, 160, 90)

local W, H = 1180, 700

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

local function partStats(p: any): string
	local bits = {}
	if p.thrust > 0 then
		table.insert(bits, string.format("%d kN", math.floor(p.thrust / 1000 + 0.5)))
	end
	if p.fuel > 0 then
		table.insert(bits, string.format("%.0f t fuel", p.fuel / 1000))
	end
	if p.crew > 0 then
		table.insert(bits, string.format("%d crew", p.crew))
	end
	table.insert(bits, string.format("%.2f t", (p.dry + p.fuel) / 1000))
	table.insert(bits, if p.size == "L" then "wide" else "narrow")
	return table.concat(bits, " · ")
end

-- callbacks: onLaunch(design), onBack()
function RocketWorkshop.new(callbacks: any)
	local self = setmetatable({}, RocketWorkshop) :: any
	self.callbacks = callbacks
	self.design = Rocket.fromPreset("orbiter") :: any
	self.selected = nil :: number?
	self.category = "command"

	local gui = make("ScreenGui", {
		Name = "RocketWorkshop", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 12, Enabled = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
	})
	self.gui = gui
	local backdrop = make("Frame", { Parent = gui, Size = UDim2.fromScale(1, 1), BackgroundColor3 = Color3.new(0, 0, 0), BackgroundTransparency = 0.35 })
	local frame = make("Frame", {
		Parent = backdrop, AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(W, H), BackgroundColor3 = PANEL, BackgroundTransparency = 0.04,
	})
	round(frame, 14)
	local scale = Instance.new("UIScale")
	scale.Parent = frame
	local cam = workspace.CurrentCamera
	local function fit()
		local vp = cam.ViewportSize
		scale.Scale = math.clamp(math.min(vp.X / (W + 30), vp.Y / (H + 30)), 0.4, 1.2)
	end
	fit()
	cam:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

	make("TextLabel", {
		Parent = frame, Text = "ROCKET WORKSHOP", Position = UDim2.fromOffset(22, 12), Size = UDim2.fromOffset(400, 36),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBlack, TextSize = 28, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Left,
	})
	make("TextLabel", {
		Parent = frame, Text = "Build from the top down: new parts go under the one you picked in the stack.",
		Position = UDim2.fromOffset(22, 46), Size = UDim2.fromOffset(700, 20), BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium, TextSize = 15, TextColor3 = DIM, TextXAlignment = Enum.TextXAlignment.Left,
	})

	-- presets along the top right
	local presets = make("Frame", { Parent = frame, AnchorPoint = Vector2.new(1, 0), Position = UDim2.new(1, -20, 0, 14), Size = UDim2.fromOffset(560, 40), BackgroundTransparency = 1 })
	make("UIListLayout", { Parent = presets, FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Right, Padding = UDim.new(0, 6) })
	for _, pr in Rocket.PRESETS do
		local b = make("TextButton", {
			Parent = presets, Text = pr.name, Size = UDim2.fromOffset(110, 36), BackgroundColor3 = BTN,
			Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = WHITE, TextWrapped = true,
		})
		round(b, 8)
		b.Activated:Connect(function()
			self.design = Rocket.fromPreset(pr.id)
			self.selected = nil
			self:setInfo(pr.name .. ": " .. pr.desc)
			self:refresh()
		end)
	end
	local clear = make("TextButton", {
		Parent = presets, Text = "CLEAR", Size = UDim2.fromOffset(70, 36), BackgroundColor3 = Color3.fromRGB(90, 40, 40),
		Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = WHITE,
	})
	round(clear, 8)
	clear.Activated:Connect(function()
		self.design = { parts = {}, colors = {}, materials = {}, name = "My rocket" }
		self.selected = nil
		self:refresh()
	end)

	-- left: catalogue
	local left = make("Frame", { Parent = frame, Position = UDim2.fromOffset(20, 76), Size = UDim2.fromOffset(340, H - 150), BackgroundTransparency = 1 })
	local tabs = make("Frame", { Parent = left, Size = UDim2.new(1, 0, 0, 72), BackgroundTransparency = 1 })
	local tg = make("UIGridLayout", { Parent = tabs, CellSize = UDim2.new(0.333, -4, 0, 33), CellPadding = UDim2.fromOffset(4, 4) })
	local _ = tg
	self.tabButtons = {}
	for _, c in Rocket.CATEGORIES do
		local b = make("TextButton", {
			Parent = tabs, Text = c.name, BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = WHITE, TextWrapped = true,
		})
		round(b, 6)
		b.Activated:Connect(function()
			self.category = c.id
			self:refreshCatalogue()
		end)
		self.tabButtons[c.id] = b
	end
	self.catalogue = make("ScrollingFrame", {
		Parent = left, Position = UDim2.fromOffset(0, 80), Size = UDim2.new(1, 0, 1, -170), BackgroundTransparency = 1,
		ScrollBarThickness = 6, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, BorderSizePixel = 0,
	})
	make("UIListLayout", { Parent = self.catalogue, Padding = UDim.new(0, 5), SortOrder = Enum.SortOrder.LayoutOrder })
	self.info = make("TextLabel", {
		Parent = left, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 84),
		BackgroundColor3 = Color3.fromRGB(24, 32, 46), Text = "Click a part to add it under the selected one.",
		Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = KEY, TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top,
	})
	round(self.info, 8)
	make("UIPadding", { Parent = self.info, PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 6) })

	-- middle: 3D preview and paint
	local mid = make("Frame", { Parent = frame, Position = UDim2.fromOffset(372, 76), Size = UDim2.fromOffset(400, H - 150), BackgroundTransparency = 1 })
	local vp = make("ViewportFrame", {
		Parent = mid, Size = UDim2.new(1, 0, 1, -114), BackgroundColor3 = Color3.fromRGB(30, 40, 58),
		Ambient = Color3.fromRGB(160, 160, 170), LightColor = Color3.fromRGB(255, 250, 240), LightDirection = Vector3.new(-1, -1, -0.6),
	})
	round(vp, 10)
	self.viewport = vp
	local vcam = Instance.new("Camera")
	vcam.FieldOfView = 40
	vcam.Parent = vp
	vp.CurrentCamera = vcam
	self.vcam = vcam
	self.spin = 0
	local paint = make("Frame", { Parent = mid, AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 0, 1, -52), Size = UDim2.new(1, 0, 0, 54), BackgroundTransparency = 1 })
	make("TextLabel", {
		Parent = paint, Text = "PAINT THE PICKED PART", Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = DIM, TextXAlignment = Enum.TextXAlignment.Left,
	})
	local swatches = make("Frame", { Parent = paint, Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 32), BackgroundTransparency = 1 })
	make("UIListLayout", { Parent = swatches, FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) })
	for ci, c in Rocket.COLORS do
		local b = make("TextButton", {
			Parent = swatches, Text = "", Size = UDim2.fromOffset(34, 32), BackgroundColor3 = Color3.fromRGB(c.rgb[1], c.rgb[2], c.rgb[3]),
		})
		round(b, 6)
		b.Activated:Connect(function()
			if self.selected and self.design.parts[self.selected] then
				self.design.colors[self.selected] = ci
				self:refresh()
			else
				self:setInfo("Pick a part in the stack (right) first, then a colour.")
			end
		end)
	end

	-- material of the picked part (changes its weight and how hard a landing it survives)
	local mat = make("Frame", { Parent = mid, AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 50), BackgroundTransparency = 1 })
	make("TextLabel", {
		Parent = mat, Text = "MATERIAL OF THE PICKED PART", Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = DIM, TextXAlignment = Enum.TextXAlignment.Left,
	})
	local matRow = make("Frame", { Parent = mat, Position = UDim2.fromOffset(0, 20), Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1 })
	make("UIListLayout", { Parent = matRow, FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) })
	self.materialButtons = {}
	for mi, m in Rocket.MATERIALS do
		local b = make("TextButton", {
			Parent = matRow, Text = m.name, Size = UDim2.new(1 / #Rocket.MATERIALS, -6, 1, 0), BackgroundColor3 = BTN,
			Font = Enum.Font.GothamBold, TextSize = 12, TextColor3 = WHITE, TextWrapped = true,
		})
		round(b, 6)
		b.Activated:Connect(function()
			if self.selected and self.design.parts[self.selected] then
				self.design.materials = self.design.materials or {}
				self.design.materials[self.selected] = mi
				self:setInfo(m.name .. ": " .. m.desc)
				self:refresh()
			else
				self:setInfo("Pick a part in the stack (right) first, then a material.")
			end
		end)
		self.materialButtons[mi] = b
	end

	-- right: the stack and the numbers
	local right = make("Frame", { Parent = frame, Position = UDim2.fromOffset(786, 76), Size = UDim2.fromOffset(374, H - 150), BackgroundTransparency = 1 })
	make("TextLabel", {
		Parent = right, Text = "YOUR ROCKET (top to bottom)", Size = UDim2.new(1, 0, 0, 18), BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = DIM, TextXAlignment = Enum.TextXAlignment.Left,
	})
	self.stack = make("ScrollingFrame", {
		Parent = right, Position = UDim2.fromOffset(0, 22), Size = UDim2.new(1, 0, 0, 270), BackgroundColor3 = Color3.fromRGB(20, 26, 36),
		ScrollBarThickness = 6, CanvasSize = UDim2.new(), AutomaticCanvasSize = Enum.AutomaticSize.Y, BorderSizePixel = 0,
	})
	round(self.stack, 8)
	make("UIListLayout", { Parent = self.stack, Padding = UDim.new(0, 3), SortOrder = Enum.SortOrder.LayoutOrder })
	make("UIPadding", { Parent = self.stack, PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 8), PaddingTop = UDim.new(0, 4) })
	self.stats = make("TextLabel", {
		Parent = right, Position = UDim2.fromOffset(0, 300), Size = UDim2.new(1, 0, 1, -300), BackgroundTransparency = 1,
		Font = Enum.Font.GothamMedium, TextSize = 14, TextColor3 = WHITE, TextWrapped = true, RichText = true,
		TextXAlignment = Enum.TextXAlignment.Left, TextYAlignment = Enum.TextYAlignment.Top, Text = "",
	})

	-- bottom buttons
	local back = make("TextButton", {
		Parent = frame, Text = "BACK", AnchorPoint = Vector2.new(0, 1), Position = UDim2.new(0, 20, 1, -16), Size = UDim2.fromOffset(150, 52),
		BackgroundColor3 = BTN, Font = Enum.Font.GothamBold, TextSize = 20, TextColor3 = WHITE,
	})
	round(back, 10)
	back.Activated:Connect(function()
		self.callbacks.onBack()
	end)
	local launch = make("TextButton", {
		Parent = frame, Text = "LAUNCH!", AnchorPoint = Vector2.new(1, 1), Position = UDim2.new(1, -20, 1, -16), Size = UDim2.fromOffset(240, 56),
		BackgroundColor3 = GOOD, Font = Enum.Font.GothamBlack, TextSize = 26, TextColor3 = WHITE,
	})
	round(launch, 10)
	launch.Activated:Connect(function()
		local info = Rocket.analyze(self.design)
		if not info.ok then
			self:setInfo(info.problems[1] or "This rocket can't fly yet.")
			return
		end
		self.callbacks.onLaunch(self.design)
	end)
	self.launchButton = launch
	self.status = make("TextLabel", {
		Parent = frame, Text = "", AnchorPoint = Vector2.new(0.5, 1), Position = UDim2.new(0.5, 0, 1, -30), Size = UDim2.fromOffset(600, 24),
		BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 16, TextColor3 = KEY,
	})

	RunService.RenderStepped:Connect(function(dt)
		if gui.Enabled then
			self.spin += dt * 0.35
			self:placeCamera()
		end
	end)
	self:refreshCatalogue()
	self:refresh()
	return self
end

function RocketWorkshop:setInfo(text: string)
	self.info.Text = text
end

function RocketWorkshop:setStatus(text: string)
	self.status.Text = text
end

function RocketWorkshop:refreshCatalogue()
	for id, b in self.tabButtons do
		b.BackgroundColor3 = if id == self.category then SEL else BTN
	end
	for _, c in self.catalogue:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local order = 0
	for _, p in Rocket.PARTS do
		if p.category ~= self.category then
			continue
		end
		order += 1
		local b = make("TextButton", {
			Parent = self.catalogue, LayoutOrder = order, Size = UDim2.new(1, -8, 0, 50), BackgroundColor3 = BTN, Text = "", AutoButtonColor = true,
		})
		round(b, 8)
		make("TextLabel", {
			Parent = b, Text = p.name, Position = UDim2.fromOffset(10, 4), Size = UDim2.new(1, -20, 0, 22), BackgroundTransparency = 1,
			Font = Enum.Font.GothamBold, TextSize = 15, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Left,
		})
		make("TextLabel", {
			Parent = b, Text = partStats(p), Position = UDim2.fromOffset(10, 26), Size = UDim2.new(1, -20, 0, 18), BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium, TextSize = 12, TextColor3 = DIM, TextXAlignment = Enum.TextXAlignment.Left,
		})
		b.MouseEnter:Connect(function()
			self:setInfo(p.name .. ": " .. p.desc)
		end)
		b.Activated:Connect(function()
			self:add(p.id)
		end)
	end
end

function RocketWorkshop:add(id: string)
	local d = self.design
	if #d.parts >= Rocket.MAX_PARTS then
		self:setInfo(string.format("That's the most parts a rocket can have (%d).", Rocket.MAX_PARTS))
		return
	end
	local at = if self.selected then self.selected + 1 else #d.parts + 1
	table.insert(d.parts, at, id)
	table.insert(d.colors, at, Rocket.defaultColor(id))
	d.materials = d.materials or {}
	for k = #d.materials + 1, at - 1 do
		d.materials[k] = 1
	end
	table.insert(d.materials, math.min(at, #d.materials + 1), 1)
	self.selected = at
	self:setInfo(Rocket.byId[id].name .. ": " .. Rocket.byId[id].desc)
	self:refresh()
end

function RocketWorkshop:move(i: number, step: number)
	local d = self.design
	local j = i + step
	if j < 1 or j > #d.parts then
		return
	end
	d.parts[i], d.parts[j] = d.parts[j], d.parts[i]
	d.colors[i], d.colors[j] = d.colors[j], d.colors[i]
	d.materials = d.materials or {}
	d.materials[i], d.materials[j] = d.materials[j] or 1, d.materials[i] or 1
	self.selected = j
	self:refresh()
end

function RocketWorkshop:remove(i: number)
	local d = self.design
	table.remove(d.parts, i)
	table.remove(d.colors, i)
	if d.materials and d.materials[i] ~= nil then
		table.remove(d.materials, i)
	end
	if self.selected then
		if self.selected >= i then
			self.selected -= 1
		end
		if self.selected < 1 then
			self.selected = if #d.parts > 0 then 1 else nil
		end
	end
	self:refresh()
end

function RocketWorkshop:refresh()
	local d = self.design
	-- the stack list
	for _, c in self.stack:GetChildren() do
		if c:IsA("GuiObject") then
			c:Destroy()
		end
	end
	local function matTag(i: number): string
		local m = Rocket.materialOf(d, i)
		return if m.id == "aluminium" then "" else " (" .. m.name .. ")"
	end
	local pickedMat = if self.selected and d.parts[self.selected] then (d.materials and d.materials[self.selected] or 1) else nil
	for mi, b in self.materialButtons do
		b.BackgroundColor3 = if pickedMat == mi then SEL else BTN
	end
	local section = Rocket.layout(d)
	local nSections = 0
	for _, s in section do
		nSections = math.max(nSections, s)
	end
	for i, id in d.parts do
		local p = Rocket.byId[id]
		local row = make("TextButton", {
			Parent = self.stack, LayoutOrder = i, Size = UDim2.new(1, 0, 0, 32), Text = "", AutoButtonColor = true,
			BackgroundColor3 = if self.selected == i then SEL else BTN,
		})
		round(row, 6)
		local c = Rocket.COLORS[d.colors[i] or 1]
		local chip = make("Frame", { Parent = row, Position = UDim2.fromOffset(6, 8), Size = UDim2.fromOffset(16, 16), BackgroundColor3 = Color3.fromRGB(c.rgb[1], c.rgb[2], c.rgb[3]) })
		round(chip, 4)
		make("TextLabel", {
			Parent = row, Text = (if p.attach then "   ↳ " else "") .. p.name .. matTag(i), Position = UDim2.fromOffset(28, 0), Size = UDim2.new(1, -150, 1, 0),
			BackgroundTransparency = 1, Font = Enum.Font.GothamBold, TextSize = 13, TextColor3 = WHITE, TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		make("TextLabel", {
			Parent = row, Text = string.format("stage %d", nSections - section[i] + 1), AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -96, 0, 0), Size = UDim2.fromOffset(54, 32), BackgroundTransparency = 1,
			Font = Enum.Font.GothamMedium, TextSize = 11, TextColor3 = DIM,
		})
		local function small(text: string, x: number, fn: () -> ())
			local b = make("TextButton", {
				Parent = row, Text = text, AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(1, x, 0.5, 0), Size = UDim2.fromOffset(26, 26),
				BackgroundColor3 = Color3.fromRGB(50, 60, 78), Font = Enum.Font.GothamBold, TextSize = 14, TextColor3 = WHITE,
			})
			round(b, 5)
			b.Activated:Connect(fn)
		end
		small("▲", -62, function()
			self:move(i, -1)
		end)
		small("▼", -32, function()
			self:move(i, 1)
		end)
		small("✕", -2, function()
			self:remove(i)
		end)
		row.Activated:Connect(function()
			self.selected = if self.selected == i then nil else i
			self:setInfo(p.name .. ": " .. p.desc)
			self:refresh()
		end)
	end

	-- the numbers
	local lines = {}
	if #d.parts == 0 then
		table.insert(lines, "Empty. Pick a ready-made rocket above, or start with a command part.")
	else
		local info = Rocket.analyze(d)
		table.insert(lines, string.format("<b>Height</b> %.1f m   <b>Mass</b> %.1f t   <b>Crew</b> %d", info.height, info.mass / 1000, info.crew))
		for n, st in info.stages do
			if st.thrust > 0 then
				table.insert(lines, string.format("<b>Stage %d</b>: push %d m/s, thrust/weight %.2f%s", n, math.floor(st.dv + 0.5),
					if n == 1 then st.twr else st.twrVac, if n == 1 then " at launch" else " in space"))
			end
		end
		local function yes(b: boolean): string
			return if b then '<font color="#5fd38a">YES</font>' else '<font color="#e06a5a">not yet</font>'
		end
		table.insert(lines, string.format("<b>Total push</b> %d m/s", math.floor(info.totalDv + 0.5)))
		table.insert(lines, string.format("Can reach space (about %d m/s): %s", Rocket.DV_SPACE, yes(info.canSpace)))
		table.insert(lines, string.format("Can reach orbit (about %d m/s): %s", Rocket.DV_ORBIT, yes(info.canOrbit)))
		for _, pr in info.problems do
			table.insert(lines, '<font color="#ff7a6a">✖ ' .. pr .. "</font>")
		end
		for _, w in info.warnings do
			table.insert(lines, '<font color="#f0b040">! ' .. w .. "</font>")
		end
		self.launchButton.BackgroundColor3 = if info.ok then GOOD else Color3.fromRGB(70, 76, 86)
	end
	self.stats.Text = table.concat(lines, "\n")
	self:rebuildPreview()
end

function RocketWorkshop:rebuildPreview()
	if self.previewModel then
		self.previewModel:Destroy()
		self.previewModel = nil
	end
	local d = self.design
	if #d.parts == 0 then
		self.previewHeight = 10
		return
	end
	local ok, model, height = pcall(RocketBuilder.build, d, CFrame.new(), false)
	if not ok then
		warn("[Workshop] preview: " .. tostring(model))
		return
	end
	for _, p in (model :: Model):GetDescendants() do
		if p:IsA("BasePart") then
			p.Anchored = true
		end
	end
	;(model :: Model).Parent = self.viewport
	self.previewModel = model
	self.previewHeight = height
end

function RocketWorkshop:placeCamera()
	local h = self.previewHeight or 10
	local centre = Vector3.new(0, h / 2, 0)
	local dist = h * 1.55 + 14
	local eye = centre + Vector3.new(math.sin(self.spin) * dist, h * 0.15, math.cos(self.spin) * dist)
	self.vcam.CFrame = CFrame.lookAt(eye, centre)
end

function RocketWorkshop:show()
	self.gui.Enabled = true
	self:setStatus("")
end

function RocketWorkshop:hide()
	self.gui.Enabled = false
end

function RocketWorkshop:isOpen(): boolean
	return self.gui.Enabled
end

return RocketWorkshop
