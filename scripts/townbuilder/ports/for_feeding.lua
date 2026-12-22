-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port: the game's food-run rule (your people fetch food only in towns of their own faction, or where you own a house).
--
--   setFoodTowns(townIds)   these towns count as yours for that rule
-- On TownBuilder_setFoodTowns(town, ...) (the native plugin; MeitouClient's C# provides the same), with the game's town objects. nil where
-- neither is loaded, and the use case checks.

local feeding = {}

if type(TownBuilder_setFoodTowns) == "function" then
    function feeding.setFoodTowns(townIds)
        local towns = require("townbuilder.infrastructure.towns")
        local list = {}
        for _, id in ipairs(townIds) do
            local town = towns.townObject(id)
            if town ~= nil then
                list[#list + 1] = town
            end
        end
        TownBuilder_setFoodTowns((unpack or table.unpack)(list))
    end
end

return feeding
