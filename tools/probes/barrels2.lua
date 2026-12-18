-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
-- Stage 2 of the barrel question (MeitouClient): for each hungry character of mine, the game's own eating inputs; then the stores.
local function g(f)
    local ok, v = pcall(f)
    if ok then return tostring(v) end
    return "ERR " .. tostring(v):sub(1, 100)
end
local function props(h, limit)
    local out = {}
    for _, m in ipairs(rt.members(h)) do
        if not m:find("(", 1, true) and not m:find("<", 1, true) then out[#out + 1] = m end
    end
    return table.concat(out, "; "):sub(1, limit or 900)
end

local world = rt.world()
local feed = rt.static("Meitou.Simulation.Items.FeedSystem")
local chars = world.Characters
print("== hungry characters of mine")
for _, c in ipairs(rt.characters({ "Name", "Medical.Hunger", "Medical.Fed" })) do
    if c.mine and type(c["Medical.Hunger"]) == "number" and c["Medical.Hunger"] < 2.6 then
        local cold = chars:Cold(c.slot)
        local line = c.Name .. ": hunger=" .. string.format("%.2f", c["Medical.Hunger"]) .. " fed=" .. tostring(c["Medical.Fed"])
        line = line .. " eatDesire=" .. g(function() return feed:EatDesire(world, c.slot, cold) end)
        line = line .. " carriesFood=" .. g(function() return feed:CarriesFood(cold, cold.Race, not cold.Medical.HasStatsObject) end)
        line = line .. " items=" .. g(function() return cold.Inventory.Items.Count end)
        line = line .. " backpack=" .. g(function() return cold.Inventory.Backpack ~= nil end)
        line = line .. " mouth=" .. g(function() return cold.Mouth ~= nil end)
        print(line)
    end
end

print("== Machine properties: " .. props(world.Machines.All[1], 1200))
print("== MachineData properties: " .. g(function() return props(world.Machines.All[1].Data, 1200) end))
print("== ItemInstance properties: " .. g(function() return props(world.Machines.All[1].Storage.Items[1], 600) end))
print("== stores with items (Data.Name / item count)")
for i, row in ipairs(rt.pluck(world.Machines.All, { "Data.Name", "Data.StringId", "Storage.Items.Count", "Owner", "Site" })) do
    local n = row["Storage.Items.Count"]
    if type(n) == "number" and n > 0 then
        print(i, tostring(row["Data.Name"]), tostring(row["Data.StringId"]), "items=" .. n, "owner=" .. tostring(row.Owner), tostring(row.Site))
    end
end
