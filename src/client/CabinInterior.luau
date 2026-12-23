--!strict
-- The inside of an airliner around your window seat (Shared/CabinLayout says what goes
-- where). Only exists while you look out of that seat, only on your screen, and touches
-- nothing: plain anchored blocks carried along with the aircraft each frame. The hull
-- around you is hidden meanwhile, so what you see out of the window is the real wing,
-- engines and world.

local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Units = require(Shared.Units)
local CabinLayout = require(Shared.CabinLayout)
local Airlines = require(Shared.Airlines)

local SPM = Units.STUDS_PER_METER
local HULL = { ForwardFuselage = true, Fuselage = true, AftFuselage = true }

local CabinInterior = {}
CabinInterior.__index = CabinInterior

local function rgb(c: { number }): Color3
	return Color3.fromRGB(math.floor(c[1] + 0.5), math.floor(c[2] + 0.5), math.floor(c[3] + 0.5))
end

local function build(b: CabinLayout.Box): Part
	local p = Instance.new("Part")
	p.Name = b.kind
	p.Shape = if b.ball then Enum.PartType.Ball else Enum.PartType.Block
	p.Size = Vector3.new(b.size[1], b.size[2], b.size[3]) * SPM
	p.Color = rgb(b.color)
	p.Material = if b.glow then Enum.Material.Neon elseif b.kind == "seat" or b.kind == "floor" then Enum.Material.Fabric else Enum.Material.SmoothPlastic
	p.TopSurface, p.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	p.Anchored = true
	p.CanCollide, p.CanTouch, p.CanQuery = false, false, false
	p.CastShadow = false
	return p
end

function CabinInterior.new(model: Model, cfg: any, seat: CabinLayout.Seat)
	local self = setmetatable({}, CabinInterior) :: any
	self.model = model
	self.seat = seat
	self.parts = {} :: { BasePart }
	self.offsets = {} :: { CFrame }
	self.cframes = {} :: { CFrame }
	self.hidden = {} :: { [BasePart]: boolean }
	local folder = Instance.new("Folder")
	folder.Name = "CabinInterior"
	self.folder = folder
	local airline = Airlines.get(model:GetAttribute("Airline"))
	local livery = cfg.geometry.livery
	for _, b in CabinLayout.interior(cfg, if airline then airline.stripe else livery and livery.stripe) do
		local p = build(b)
		table.insert(self.parts, p)
		table.insert(self.offsets, CFrame.new(Vector3.new(b.pos[1], b.pos[2], b.pos[3]) * SPM) * CFrame.Angles(math.rad(b.tilt or 0), 0, 0))
		p.Parent = folder
	end
	local core = model.PrimaryPart
	if core then
		self:follow(core.CFrame)
		-- the hull you sit in (a twin-fuselage aircraft keeps its other one)
		for _, d in model:GetDescendants() do
			self:hide(d, core)
		end
		-- dents and repaired parts arriving meanwhile
		self.added = model.DescendantAdded:Connect(function(d)
			task.defer(function()
				if self.folder and core.Parent then
					self:hide(d, core)
				end
			end)
		end)
	end
	folder.Parent = Workspace
	return self
end

function CabinInterior:hide(d: Instance, core: BasePart)
	if not d:IsA("BasePart") or d == core or self.hidden[d] or not d:IsDescendantOf(self.model) then
		return
	end
	local owner = d:FindFirstAncestorWhichIsA("Model")
	local comp = (d:GetAttribute("Component") :: string?) or (if owner then owner.Name else "")
	if not HULL[comp] then
		return
	end
	local x = core.CFrame:PointToObjectSpace(d.Position).X / SPM
	if math.abs(x - self.seat.centerX) < self.seat.halfWidth * 1.6 + 0.3 then
		self.hidden[d] = true
		d.LocalTransparencyModifier = 1
	end
end

-- Carry the interior along with the aircraft (same frame as the camera, so it never
-- shakes against it).
function CabinInterior:follow(cf: CFrame)
	for i, o in self.offsets do
		self.cframes[i] = cf * o
	end
	Workspace:BulkMoveTo(self.parts, self.cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

function CabinInterior:destroy()
	if self.added then
		self.added:Disconnect()
		self.added = nil
	end
	for part in self.hidden do
		if part.Parent then
			-- (a part with a dent skin stays hidden: the skin shows instead)
			local skinned = part.Name ~= "DentSkin" and part:FindFirstChild("DentSkin") ~= nil
			part.LocalTransparencyModifier = if skinned then 1 else 0
		end
	end
	self.hidden = {}
	if self.folder then
		self.folder:Destroy()
		self.folder = nil
	end
end

return CabinInterior
