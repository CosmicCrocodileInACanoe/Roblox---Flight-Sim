-- Dev helper: part names in one component: luau tests/dev/compnames.luau (ids in generated/only_preview, component in generated/only_comp)
local Mock = require("../RobloxMock")
local Registry = require("../../src/shared/AircraftRegistry")
local src = require("../generated/AircraftBuilder_src")
local B = Mock.loadModule(src, "AircraftBuilder", "../../src/shared/", function(p) return require(p) end)
local id, comp = table.unpack(require("../generated/only_comp"))
local m = B.build(Registry.get(id), Mock.CFrame.new(0, 0, 0))
local n = {}
for _, d in m:GetDescendants() do
	if d:IsA("BasePart") and d:GetAttribute("Component") == comp then
		n[d.Name] = (n[d.Name] or 0) + 1
	end
end
for k, v in n do print(k, v) end
