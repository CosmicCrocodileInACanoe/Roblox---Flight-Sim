--!strict
-- Hides the small detail parts (panel lines, door handles, wipers: attribute FineDetail)
-- of aircraft that are too far from the camera for anyone to see them, so a busy airport
-- draws about as many parts as before the detail was added. Yours is always near you, so
-- it always has everything.

local Workspace = game:GetService("Workspace")

local AircraftParts = require(script.Parent.AircraftParts)

local DetailLod = {}

DetailLod.HIDE_AT = 1300 -- studs from the camera
DetailLod.SHOW_AT = 1100
local STEP = 0.4 -- s

local state: { [Model]: { hidden: boolean, stamp: number } } = {}
local clock = 0

function DetailLod.update(dt: number, localModel: Model?)
	clock += dt
	if clock < STEP then
		return
	end
	clock = 0
	local cam = Workspace.CurrentCamera
	local folder = Workspace:FindFirstChild("Aircraft")
	if not cam or not folder then
		return
	end
	for m in state do
		if m.Parent ~= folder then
			state[m] = nil
		end
	end
	local eye = cam.CFrame.Position
	for _, m in folder:GetChildren() do
		local core = m:IsA("Model") and m.PrimaryPart
		if not core or m == localModel then
			continue -- (the camera itself hides and shows parts of your own aircraft)
		end
		local model = m :: Model
		local s = state[model] or { hidden = false, stamp = 0 }
		state[model] = s
		local d = (core.Position - eye).Magnitude
		local hide = if s.hidden then d > DetailLod.SHOW_AT else d > DetailLod.HIDE_AT
		local lists = AircraftParts.get(model)
		if hide ~= s.hidden or (hide and lists.stamp ~= s.stamp) then
			for _, p in lists.fine do
				p.LocalTransparencyModifier = if hide then 1 else 0
			end
		end
		s.hidden, s.stamp = hide, lists.stamp
	end
end

return DetailLod
