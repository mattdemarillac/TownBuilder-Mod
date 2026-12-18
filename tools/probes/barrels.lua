-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
-- Why do my people not take food from barrels? (MeitouClient.) Stage 1: my characters' hunger/stomach/task, and what the backend's store
-- types are called. Only bulk reads (rt.characters / rt.pluck): no per-element loops, nothing here can throw into the game.
local function g(f)
    local ok, v = pcall(f)
    if ok then return tostring(v) end
    return "ERR " .. tostring(v):sub(1, 100)
end
local function names(h) return g(function() return table.concat(rt.members(h), "; ") end) end

local world = rt.world()
print("== my characters")
for _, c in ipairs(rt.characters({ "Name", "Medical.Hunger", "Medical.Fed", "Medical.Dead", "@Task" })) do
    if c.mine then
        print(string.format("%s (slot %d): hunger=%s fed=%s dead=%s task=%s", tostring(c.Name), c.slot, tostring(c["Medical.Hunger"]),
            tostring(c["Medical.Fed"]), tostring(c["Medical.Dead"]), tostring(c["@Task"])))
    end
end

print("== machines: " .. g(function() return world.Machines.Count end))
local first = g(function() return rt.type(world.Machines.All[1]) end)
print("first machine type: " .. first)
print("Machine members: " .. names(world.Machines.All[1]):sub(1, 900))
print("Storage members: " .. g(function() return names(world.Machines.All[1].Storage):sub(1, 700) end))
