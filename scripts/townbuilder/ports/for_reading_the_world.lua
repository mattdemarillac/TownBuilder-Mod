-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port: the facts the domain reads from the game, on KenshiLua's bindings. Ids (town, faction) and a race are opaque: the domain
-- stores them and hands them back, nothing more.
--
--   day()                   game days since the start, with the time of day after the point; nil if unknown
--   placing()               nil when no building is being placed, else { town = name or nil }
--   playerTowns()           the towns where you have buildings: { {id, name, x, z, radius, factionId, factionName, factionIsPlayer,
--                           buildings = { [record id or name] = true }} }
--   playerPositions()       { {x, z} } of your characters
--   census(townId)          who is in the town and not an enemy of yours (no animals, no fogmen):
--                           { ok, count, races = { [name] = n }, topRace, topRaceName, error }
--   factionBusy(factionId)  true while the faction is running a campaign (it can run only one)
--   playerMoney()           your money, or nil
--   language()              the game's language code (en_GB, ru_RU...), or nil
-- Requires nothing at load: the bailiff's data phase under MeitouClient loads it too, for the language.

local world = {}

local function towns() return require("townbuilder.infrastructure.towns") end
local function campaigns() return require("townbuilder.infrastructure.campaigns") end

function world.day()
    return getGameWorld():getTimeStamp_inGameHours():getTotalDays()
end

function world.placing()
    local state = require("townbuilder.infrastructure.state")
    local util = require("townbuilder.shared.util")
    -- no live preview for a moment: not placing (or just confirmed)
    if (util.now() - state.hoverAt) > 0.3 then
        return nil
    end
    return { town = state.hoverName }
end

function world.playerTowns() return towns().playerTowns() end
function world.playerPositions() return towns().playerPositions() end
function world.census(townId) return towns().census(townId) end
function world.factionBusy(factionId) return campaigns().busy(factionId) end
function world.playerMoney() return campaigns().playerMoney() end

-- The `language=` line of the game's settings.cfg (the game writes it at every start).
function world.language()
    local code
    pcall(function()
        local file = io.open("settings.cfg", "r")
        if file == nil then
            return
        end
        for line in file:lines() do
            local value = line:match("^%s*language%s*=%s*([%w_%-]+)")
            if value ~= nil then
                code = value
                break
            end
        end
        file:close()
    end)
    return code
end

-- the towns where you have buildings are learned as buildings load
function world.install()
    towns().install()
end

return world
