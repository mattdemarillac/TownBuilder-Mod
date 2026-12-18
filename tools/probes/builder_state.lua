-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
-- Why is nobody building? For each of your characters: the AI's current goal, whether it gave up on the site as
-- unreachable, its Engineer job targets; for each of your unfinished buildings: progress and delivered materials.
-- Run: copy to the Kenshi folder as TownBuilder_probe.lua with Developer mode on (F8); output goes to
-- TownBuilder_probe_out.log. Read-only: nothing here changes the game.
local function g(f)
    local ok, v = pcall(f)
    return ok and tostring(v) or "ERR " .. tostring(v):sub(1, 70)
end

local sites = {}
for name, town in pairs(Events.TownBuilder_playerTowns) do -- learned by the Kenshi adapter (adapters/kenshi/towns.lua), kept on Events
    if type(town) ~= "boolean" then
        for building in pairs(town.buildingsManager.buildingEntities) do -- a set: iterate with pairs, key = the building
            local ok, own = pcall(function() return building:getFaction():isThePlayer() end)
            if ok and own then
                local bs = building:getBuildState()
                if not bs.isComplete then
                    sites[#sites + 1] = building
                    print(string.format("site %s in %s: progress=%.2f mats present=%s/%s", g(function() return building:getName() end),
                        name, bs.constructionProgress, tostring(bs:getTotalMatsPresent()), tostring(bs.totalMats)))
                    for i = 1, #bs.mats do
                        print("   needs " .. tostring(bs.mats[i].mat.name) .. " " .. tostring(bs.mats[i].amountOfMaterials) .. "/" .. tostring(bs.mats[i].buildMatsTotal))
                    end
                end
            end
        end
    end
end

local characters = getGameWorld().player:getAllPlayerCharacters()
for i = 1, #characters do
    local c = characters[i]
    local tasks = c:getAI():getTaskSystem()
    print("== " .. tostring(c:getName()) .. " goal=" .. g(function() return tasks:getCurrentGoalString() end)
        .. " hasOrders=" .. g(function() return tasks:hasOrders() end)
        .. " failedGOAP='" .. g(function() return tasks.failedGOAPGoalDebugString end) .. "'")
    for slot = 0, c:getPermajobCount() - 1 do
        local job = c:getPermajobData(slot)
        print(string.format("   job %s(%s) subject=%s subTarget=%s", g(function() return c:getPermajobName(slot) end),
            g(function() return c:getPermajob(slot) end), g(function() return job.subject:toString() end),
            g(function() return job.currentSubTarget:toString() end)))
    end
    for _, site in ipairs(sites) do
        print("   site " .. g(function() return site:getName() end) .. ": pathImpossible="
            .. g(function() return tasks:isPathImpossible(site:getHandle()) end))
        for k = 1, #site:getBuildState().mats do
            local mat = site:getBuildState().mats[k].mat
            -- Inventory:countItems does not look inside a backpack; hasItem does
            print("      carries " .. tostring(mat.name) .. ": hasItem=" .. g(function() return c:hasItem(mat) end))
        end
    end
end
