-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
-- Stage 5 (MeitouClient): the game's food-run desire (NpcFoodDesire) is 0 outside a town, and in a town whose owner is neither the character's
-- faction nor the player's unless the player owns property there. Which town is each hungry character standing in, and who owns it?
local function g(f)
    local ok, v = pcall(f)
    if ok then return tostring(v) end
    return "ERR " .. tostring(v):sub(1, 140)
end
local world = rt.world()
local data = rt.population().Data
local ai = rt.static("Meitou.Simulation.Ai.AiSystem")
local barrel
for _, m in ipairs(rt.items(world.Machines.All)) do
    if g(function() return m.Data.Name end) == "Food Barrel" then barrel = m break end
end
print("player faction " .. g(function() return world.Player.Faction end))
local function townInfo(label, pos)
    local town = ai:TownAt(data, world, pos)
    print(string.format("%s: none=%s site=%s owner=%s ownsPropertyHere=%s", label, g(function() return town.IsNone end), g(function() return town.Site end),
        g(function() return town:Owner(world, data) end), g(function() return world.Fixtures:OwnsPropertyIn(town.Site, world.Player.Faction) end)))
end
if barrel then townInfo("FOOD BARREL", barrel.Position) end
for _, c in ipairs(rt.characters({ "Name", "Medical.Hunger", "@Position" })) do
    if c.mine and type(c["Medical.Hunger"]) == "number" and c["Medical.Hunger"] < 2.5 then
        townInfo(c.Name, c["@Position"])
    end
end
