-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Food runs in towns you build in. The game gives your people no "Getting food" errand (fetching food from a barrel or store) in a town of
-- another faction unless you own a house there, so characters in your base in such a town starve beside a full barrel. The towns where you
-- have buildings count as yours for that one rule: this module says which towns, the host applies it. MeitouClient only (the host answers
-- through townbuilder.setFoodTowns); the original game has no such hook.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
log.module("food")
local util = require("townbuilder.util")

if type(townbuilder) ~= "table" or type(townbuilder.setFoodTowns) ~= "function" then
    return {}
end

local lastTell, lastSites = -100, ""

log.on("MainBarGUI::_NV_update", function()
    local now = util.now()
    if now - lastTell < 5 then
        return nil
    end
    lastTell = now
    local sites = {}
    if config.FOOD_RUNS then
        pcall(function()
            for _, town in ipairs(getSharedKing().townList:getAllTowns()) do
                if town.playerHasBuildingsInThisTown and town._site then
                    sites[#sites + 1] = town._site
                end
            end
        end)
    end
    townbuilder.setFoodTowns(sites)
    local key = table.concat(sites, ",")
    if key ~= lastSites then
        lastSites = key
        log.dbg("food runs allowed in town sites: " .. (key == "" and "none" or key))
    end
    return nil
end)

return {}
