--!strict
-- Keeps every hangar-built plane in this client's registry: each player's saved design
-- arrives as two player attributes (HangarService sets them), and this client builds the
-- same config from it, so models of those planes (anyone's) work everywhere the game
-- looks an aircraft up by its AircraftId. Calls onMine(id) when your own design changes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Hangar = require(Shared.Hangar)
local Registry = require(Shared.AircraftRegistry)

local HangarSync = {}

local mineHandlers: { (string) -> () } = {}

local function register(p: Player): string?
	local id = p:GetAttribute("HangarAircraftId")
	local encoded = p:GetAttribute("HangarDesign")
	if type(id) ~= "string" or type(encoded) ~= "string" or not Hangar.isCustomId(id) then
		return nil
	end
	if not Registry.get(id) then
		local ok, cfg = pcall(Hangar.toConfig, Hangar.decode(encoded), id)
		if not ok then
			warn("[Hangar] could not build " .. p.Name .. "'s plane: " .. tostring(cfg))
			return nil
		end
		Registry.register(id, cfg)
	end
	return id
end

local function track(p: Player)
	local function update()
		local id = register(p)
		if id and p == Players.LocalPlayer then
			for _, fn in mineHandlers do
				task.spawn(fn, id)
			end
		end
	end
	p:GetAttributeChangedSignal("HangarAircraftId"):Connect(update)
	update()
end

function HangarSync.start()
	Players.PlayerAdded:Connect(track)
	for _, p in Players:GetPlayers() do
		track(p)
	end
end

function HangarSync.onMine(fn: (string) -> ())
	table.insert(mineHandlers, fn)
	local id = register(Players.LocalPlayer)
	if id then
		task.spawn(fn, id)
	end
end

-- Your saved design (or nil if you haven't built one yet).
function HangarSync.myDesign(): any?
	local encoded = Players.LocalPlayer:GetAttribute("HangarDesign")
	if type(encoded) ~= "string" then
		return nil
	end
	return Hangar.decode(encoded)
end

return HangarSync
