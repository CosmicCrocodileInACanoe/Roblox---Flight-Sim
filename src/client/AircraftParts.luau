--!strict
-- The parts of an aircraft model that something looks at many times a second (lights,
-- hinges, fine detail), found once and remembered. Aircraft have a thousand parts and
-- more, so walking through all of them every tick would cost more than drawing them.
-- The lists are made again after parts come or go (Fix all, a crash), at most twice a
-- second.

local AircraftParts = {}

export type Lists = {
	beacons: { BasePart },
	strobes: { BasePart },
	motors: { Motor6D },
	fine: { BasePart }, -- small detail parts (attribute FineDetail)
	stamp: number, -- goes up every time the lists are made again
}
type Entry = { lists: Lists, dirty: boolean, madeAt: number }

local REFRESH_S = 0.5
local entries: { [Model]: Entry } = {}

local function collect(model: Model, stamp: number): Lists
	local l: Lists = { beacons = {}, strobes = {}, motors = {}, fine = {}, stamp = stamp }
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			if d:GetAttribute("Beacon") then
				table.insert(l.beacons, d)
			elseif d:GetAttribute("Strobe") then
				table.insert(l.strobes, d)
			elseif d:GetAttribute("FineDetail") then
				table.insert(l.fine, d)
			end
		elseif d:IsA("Motor6D") then
			table.insert(l.motors, d)
		end
	end
	return l
end

function AircraftParts.get(model: Model): Lists
	local now = os.clock()
	local e = entries[model]
	if not e then
		local entry: Entry = { lists = collect(model, 1), dirty = false, madeAt = now }
		entries[model] = entry
		local conns: { RBXScriptConnection } = {}
		local function touch()
			entry.dirty = true
		end
		table.insert(conns, model.DescendantAdded:Connect(touch))
		table.insert(conns, model.DescendantRemoving:Connect(touch))
		table.insert(conns, model.AncestryChanged:Connect(function()
			if not model:IsDescendantOf(game) then
				entries[model] = nil
				for _, c in conns do
					c:Disconnect()
				end
			end
		end))
		return entry.lists
	end
	if e.dirty and now - e.madeAt > REFRESH_S then
		e.lists = collect(model, e.lists.stamp + 1)
		e.dirty = false
		e.madeAt = now
	end
	return e.lists
end

return AircraftParts
