-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Food runs in towns you build in. The game gives your people no "Getting food" errand (fetching food from a barrel or store) in a town of
-- another faction unless you own a house there, so characters in your base in such a town starve beside a full barrel. The towns where you
-- have buildings count as yours for that one rule: this module says which towns, the game applies it (feeding.setFoodTowns: the native
-- plugin's hook on the original game, MeitouClient's patch there). Without either, it does nothing.

local config = require("townbuilder.shared.config")
local log = require("townbuilder.shared.log")
local feeding = require("townbuilder.ports.for_feeding")
local running = require("townbuilder.ports.for_running")
local world = require("townbuilder.ports.for_reading_the_world")
running.module("food")
local util = require("townbuilder.shared.util")

if type(feeding.setFoodTowns) ~= "function" then
    return {}
end

local lastTell, lastSites = -100, ""

running.on("tick", function()
    local now = util.now()
    if now - lastTell < 5 then
        return nil
    end
    lastTell = now
    local ids = {}
    if config.FOOD_RUNS then
        local ok, towns = pcall(world.playerTowns)
        if ok and type(towns) == "table" then
            for _, town in ipairs(towns) do
                ids[#ids + 1] = town.id
            end
        end
    end
    feeding.setFoodTowns(ids)
    local names = {}
    for _, id in ipairs(ids) do names[#names + 1] = tostring(id) end
    local key = table.concat(names, ",")
    if key ~= lastSites then
        lastSites = key
        log.dbg("food runs allowed in towns: " .. (key == "" and "none" or key))
    end
    return nil
end)

return {}
