--!strict
-- The launch site: a concrete island off the south coast with a launch pad, a service
-- tower, the rocket workshop building, a control bunker and floodlights. Rockets built
-- in the workshop are put on the pad (see RocketService).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Rocket = require(Shared.Rocket)

local LaunchSiteBuilder = {}

local function part(parent: Instance, size: Vector3, cf: CFrame, color: Color3, material: Enum.Material, name: string?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if name then
		p.Name = name
	end
	p.Parent = parent
	return p
end

local function sign(p: BasePart, face: Enum.NormalId, text: string, color: Color3)
	local g = Instance.new("SurfaceGui")
	g.Face = face
	g.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	g.PixelsPerStud = 12
	g.LightInfluence = 0.4
	g.Parent = p
	local l = Instance.new("TextLabel")
	l.Size = UDim2.fromScale(1, 1)
	l.BackgroundTransparency = 1
	l.Text = text
	l.TextScaled = true
	l.Font = Enum.Font.GothamBlack
	l.TextColor3 = color
	l.Parent = g
end

-- Returns the folder and the part count.
function LaunchSiteBuilder.build(parent: Instance): (Folder, number)
	local site = Rocket.SITE
	local folder = Instance.new("Folder")
	folder.Name = "LaunchSite"
	folder.Parent = parent
	local n = 0
	local function add(size: Vector3, pos: Vector3, color: Color3, material: Enum.Material, name: string?): Part
		n += 1
		return part(folder, size, CFrame.new(pos), color, material, name)
	end
	local cx, cz, top = site.x, site.z, site.ground
	local concrete = Color3.fromRGB(176, 174, 168)
	local white = Color3.fromRGB(232, 234, 236)
	local red = Color3.fromRGB(196, 56, 44)
	local dark = Color3.fromRGB(40, 42, 46)

	-- the island: rock under, a concrete apron on top, a sandy rim
	add(Vector3.new(1300, 120, 1100), Vector3.new(cx, top - 64, cz), Color3.fromRGB(110, 104, 96), Enum.Material.Slate)
	add(Vector3.new(1360, 6, 1160), Vector3.new(cx, -1, cz), Color3.fromRGB(214, 198, 160), Enum.Material.Sand)
	local apron = add(Vector3.new(1200, 4, 1000), Vector3.new(cx, top - 2, cz), concrete, Enum.Material.Concrete, "Apron")
	apron:SetAttribute("Ground", true)

	-- launch pad: a raised block with a dark flame pit and a deflector ramp
	local padH = site.padTop - top
	add(Vector3.new(140, padH, 140), Vector3.new(cx, top + padH / 2, cz), Color3.fromRGB(150, 150, 146), Enum.Material.Concrete, "LaunchPad")
	add(Vector3.new(44, 0.4, 44), Vector3.new(cx, site.padTop + 0.2, cz), dark, Enum.Material.Metal, "FlamePit")
	for _, s in { -1, 1 } do
		-- hold-down posts around the pit
		add(Vector3.new(3, 6, 3), Vector3.new(cx + s * 26, site.padTop + 3, cz + 26), Color3.fromRGB(90, 92, 96), Enum.Material.DiamondPlate)
		add(Vector3.new(3, 6, 3), Vector3.new(cx + s * 26, site.padTop + 3, cz - 26), Color3.fromRGB(90, 92, 96), Enum.Material.DiamondPlate)
	end
	-- flame trench opening on the downrange side
	add(Vector3.new(40, padH - 2, 30), Vector3.new(cx, top + padH / 2 - 1, cz + 80), dark, Enum.Material.Concrete)

	-- service tower: a red lattice next to the pad with an access arm near the top
	local tx = cx - 52
	local towerH = 170
	for _, ox in { -9, 9 } do
		for _, oz in { -9, 9 } do
			add(Vector3.new(2, towerH, 2), Vector3.new(tx + ox, site.padTop + towerH / 2, cz + oz), red, Enum.Material.Metal)
		end
	end
	for y = 12, towerH, 14 do
		add(Vector3.new(20, 1.2, 1.2), Vector3.new(tx, site.padTop + y, cz - 9), red, Enum.Material.Metal)
		add(Vector3.new(20, 1.2, 1.2), Vector3.new(tx, site.padTop + y, cz + 9), red, Enum.Material.Metal)
		add(Vector3.new(1.2, 1.2, 20), Vector3.new(tx - 9, site.padTop + y, cz), red, Enum.Material.Metal)
		add(Vector3.new(1.2, 1.2, 20), Vector3.new(tx + 9, site.padTop + y, cz), red, Enum.Material.Metal)
	end
	add(Vector3.new(22, 1, 22), Vector3.new(tx, site.padTop + towerH, cz), Color3.fromRGB(120, 120, 120), Enum.Material.DiamondPlate)
	add(Vector3.new(30, 1.6, 5), Vector3.new(tx + 24, site.padTop + 60, cz), Color3.fromRGB(200, 200, 200), Enum.Material.Metal, "AccessArm")
	local beacon = add(Vector3.new(3, 3, 3), Vector3.new(tx, site.padTop + towerH + 2, cz), red, Enum.Material.Neon)
	beacon:SetAttribute("Beacon", true)

	-- floodlights at the corners of the pad
	for _, s in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
		local lx, lz = cx + s[1] * 130, cz + s[2] * 130
		add(Vector3.new(2, 60, 2), Vector3.new(lx, top + 30, lz), Color3.fromRGB(150, 150, 150), Enum.Material.Metal)
		local lamp = add(Vector3.new(8, 4, 2), Vector3.new(lx, top + 61, lz), Color3.fromRGB(255, 250, 230), Enum.Material.Neon)
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Range = 60
		light.Brightness = 2
		light.Angle = 70
		light.Parent = lamp
		lamp.CFrame = CFrame.lookAt(lamp.Position, Vector3.new(cx, site.padTop + 40, cz))
	end

	-- the rocket workshop: a tall assembly building with a big door facing the pad
	local wx, wz = cx + 360, cz - 260
	local building = add(Vector3.new(200, 210, 150), Vector3.new(wx, top + 105, wz), white, Enum.Material.Concrete, "Workshop")
	add(Vector3.new(70, 180, 2), Vector3.new(wx - 40, top + 90, wz + 76), Color3.fromRGB(80, 86, 96), Enum.Material.Metal, "WorkshopDoor")
	local banner = add(Vector3.new(120, 40, 1), Vector3.new(wx + 40, top + 170, wz + 75.6), Color3.fromRGB(30, 70, 150), Enum.Material.SmoothPlastic)
	sign(banner, Enum.NormalId.Back, "ROCKET WORKSHOP", white)
	local nameBoard = add(Vector3.new(1, 36, 150), Vector3.new(wx - 100.6, top + 170, wz), Color3.fromRGB(30, 70, 150), Enum.Material.SmoothPlastic)
	sign(nameBoard, Enum.NormalId.Left, "OPEN SKIES SPACE CENTER", white)
	local _ = building

	-- control bunker and a road
	add(Vector3.new(60, 18, 40), Vector3.new(cx - 300, top + 9, cz + 260), Color3.fromRGB(150, 146, 136), Enum.Material.Concrete, "Bunker")
	add(Vector3.new(50, 3, 1), Vector3.new(cx - 300, top + 12, cz + 239.6), Color3.fromRGB(20, 30, 46), Enum.Material.Glass)
	add(Vector3.new(30, 0.4, 560), Vector3.new(cx + 160, top + 0.2, cz - 40), Color3.fromRGB(60, 62, 66), Enum.Material.Asphalt)

	-- where people stand after a flight
	local exit = add(Vector3.new(16, 1, 16), Vector3.new(wx - 40, top + 0.5, wz + 110), Color3.fromRGB(28, 92, 172), Enum.Material.SmoothPlastic, "RocketExit")
	exit.CanCollide = true

	return folder, n
end

return LaunchSiteBuilder
