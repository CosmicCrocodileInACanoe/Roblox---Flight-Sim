-- Dev helper: part counts per aircraft and per component (run via tests/dev/partcount.sh)
local Mock = require("../RobloxMock")
local Registry = require("../../src/shared/AircraftRegistry")
local src = require("../generated/AircraftBuilder_src")
local B = Mock.loadModule(src, "AircraftBuilder", "../../src/shared/", function(p) return require(p) end)
local okOnly, only = pcall(require, "../generated/only_preview")
for _, id in (if okOnly then only else Registry.order) do
	local m = B.build(Registry.get(id), Mock.CFrame.new(0, 0, 0))
	local total, per = 0, {}
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			total += 1
			local c = d:GetAttribute("Component") or "?"
			per[c] = (per[c] or 0) + 1
		end
	end
	local keys = {}
	for k in per do table.insert(keys, k) end
	table.sort(keys)
	local s = {}
	for _, k in keys do table.insert(s, k .. "=" .. per[k]) end
	print(string.format("%-14s %4d  %s", id, total, table.concat(s, " ")))
end
