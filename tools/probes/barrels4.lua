-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
-- Stage 4 (MeitouClient): the checks the game's food-store finder makes on the food barrel, per hungry character.
local function g(f)
    local ok, v = pcall(f)
    if ok then return tostring(v) end
    return "ERR " .. tostring(v):sub(1, 140)
end
local world = rt.world()
local chars = world.Characters
local barrel
for _, m in ipairs(rt.items(world.Machines.All)) do
    if g(function() return m.Data.Name end) == "Food Barrel" then barrel = m break end
end
if not barrel then print("no Food Barrel") return end
local site = barrel.Site
print("barrel site " .. site .. " tick=" .. g(function() return world.Tick end))
local b = world.Buildings:Find(site)
print("building: found=" .. tostring(b ~= nil))
if b then
    print("  Complete=" .. g(function() return b.Complete end) .. " Owner=" .. g(function() return b.Owner end)
        .. " Destroyed=" .. g(function() return b.Destroyed end) .. " Parent=" .. g(function() return b.Parent end)
        .. " Record=" .. g(function() return b.Record end))
end
print("player faction index: " .. g(function() return world.Player.Faction end))
for _, c in ipairs(rt.characters({ "Name", "Medical.Hunger", "Faction" })) do
    if c.mine and type(c["Medical.Hunger"]) == "number" and c["Medical.Hunger"] < 2.5 then
        local cold = chars:Cold(c.slot)
        print(string.format("%s: faction=%s unreachable=%s storageRank(Take)=%s", c.Name, tostring(c.Faction),
            g(function() return cold:IsUnreachable(site, world.Tick) end), g(function() return world:StorageRank(cold, site, "Take", nil) end)))
    end
end
