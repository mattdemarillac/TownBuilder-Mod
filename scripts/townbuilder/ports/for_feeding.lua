-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port, optional: the game's food-run rule (your people fetch food only in towns where you own property).
--
--   setFoodTowns(townIds)   these towns count as yours for that rule
-- Present only where the game offers it (townbuilder.setFoodTowns, MeitouClient); nil on the original game, and the domain checks.

local feeding = {}

if type(townbuilder) == "table" and type(townbuilder.setFoodTowns) == "function" then
    function feeding.setFoodTowns(townIds)
        local towns = require("townbuilder.ports.internal.towns")
        local sites = {}
        for _, id in ipairs(townIds) do
            local town = towns.townObject(id)
            if town ~= nil and town._site ~= nil then
                sites[#sites + 1] = town._site
            end
        end
        townbuilder.setFoodTowns(sites)
    end
end

return feeding
