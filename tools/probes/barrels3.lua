-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
-- Stage 3 (MeitouClient): the food barrels, and for each hungry character: room in the bags for the barrel's food, and distance to it.
local function g(f)
    local ok, v = pcall(f)
    if ok then return tostring(v) end
    return "ERR " .. tostring(v):sub(1, 100)
end
local world = rt.world()
local chars = world.Characters

-- the barrels: stores whose data name mentions food
local barrels = {}
for i, row in ipairs(rt.pluck(world.Machines.All, { "Data.Name", "Storage.Items.Count", "Closed", "Broken", "Active", "Position", "PutPriority", "TakePriority", "Site" })) do
    local name = tostring(row["Data.Name"])
    if name:lower():find("food", 1, true) or name:lower():find("barrel", 1, true) then
        print(string.format("#%d %s items=%s closed=%s broken=%s active=%s take=%s put=%s pos=%s site=%s", i, name, tostring(row["Storage.Items.Count"]),
            tostring(row.Closed), tostring(row.Broken), tostring(row.Active), tostring(row.TakePriority), tostring(row.PutPriority),
            tostring(row.Position), tostring(row.Site)))
        barrels[#barrels + 1] = i
    end
end

for _, i in ipairs(barrels) do
    local m = world.Machines.All[i]
    print("-- contents of #" .. i)
    local shown = 0
    for _, row in ipairs(rt.pluck(m.Storage.Items, { "Name", "IsFood", "Nutrition", "Death", "Owner", "Mark", "Width", "Height" })) do
        if shown < 8 then
            shown = shown + 1
            print(string.format("   %s food=%s nutrition=%s death=%s owner=%s mark=%s size=%sx%s", tostring(row.Name), tostring(row.IsFood),
                tostring(row.Nutrition), tostring(row.Death), tostring(row.Owner), tostring(row.Mark), tostring(row.Width), tostring(row.Height)))
        end
    end
end

print("== hungry characters: room and distance")
local first = barrels[1] and world.Machines.All[barrels[1]]
local foodItem
if first then
    for _, it in ipairs(rt.items(first.Storage.Items)) do
        if it.IsFood then foodItem = it break end
    end
end
for _, c in ipairs(rt.characters({ "Name", "Medical.Hunger", "@Position" })) do
    if c.mine and type(c["Medical.Hunger"]) == "number" and c["Medical.Hunger"] < 2.5 then
        local cold = chars:Cold(c.slot)
        local room = foodItem and g(function() return cold.Inventory:HasRoomFor(foodItem) end) or "no food item"
        local dist = first and g(function()
            local a, b = c["@Position"], first.Position
            local dx, dz = a.X - b.X, a.Z - b.Z
            return math.floor(math.sqrt(dx * dx + dz * dz))
        end) or "?"
        local own = g(function() return cold.Inventory.Items[1].Name end)
        print(string.format("%s: roomForBarrelFood=%s distanceToBarrel=%s faction=%s place=%s", c.Name, room, dist, g(function() return cold.Faction end), g(function() return world.Sight:PlaceOf(c.slot) end)))
    end
end
print("barrel place=" .. (first and g(function() return world.Sight:PlaceAt(first.Position) end) or "?"))
