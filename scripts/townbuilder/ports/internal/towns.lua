-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): the towns where you have buildings, and who is in them. The game's town list does not say where the player has
-- buildings, so they are learned as buildings load; that, and reading the towns, factions and characters, is this module. The domain
-- gets plain facts from it (for_reading_the_world.playerTowns, for_reading_the_world.census) and decides everything.

local log = require("townbuilder.domain.log")
local hooks = require("townbuilder.ports.internal.hooks")
local describe = require("townbuilder.ports.internal.describe")
local util = require("townbuilder.domain.util")

local dbg = log.dbg
local towns = {}

-- Kept on the shared Events table so a hot reload does not forget them (they are only learned when buildings load; script globals are
-- private per script, Events is not).
local shared = type(Events) == "table" and Events or {}
shared.TownBuilder_playerTowns = shared.TownBuilder_playerTowns or {} -- town name -> its TownBase (or true)
shared.TownBuilder_playerBuildings = shared.TownBuilder_playerBuildings or {} -- town name -> { [record id] = true, [name] = true }
local playerTowns = shared.TownBuilder_playerTowns
local playerBuildings = shared.TownBuilder_playerBuildings

-- name -> town object and faction name -> faction object, from the last playerTowns(): the ids the domain hands back are names
local townObjects, factionObjects = {}, {}

-- The towns learned so far: name -> TownBase (or true when only the name is known). For the outpost fix's builder checks.
function towns.learned()
    return playerTowns
end

function towns.install()
    hooks.module("ports.towns")
    local buildingReads = 0
    hooks.on("Building::_NV_onBuildingLoaded", function(self)
        local ok, name, townObj = pcall(function()
            if self:getFaction():isThePlayer() then
                local t = self:getTown()
                return describe.nameOfTown(t), t
            end
            return nil
        end)
        if ok and name ~= nil then
            if not playerTowns[name] then
                dbg("events: town with your buildings: " .. tostring(name))
            end
            -- keep the TownBase from the building: the entries in the town list are plain RootObjects without getRadius
            playerTowns[name] = townObj or true
            local seen = playerBuildings[name]
            if seen == nil then
                seen = {}
                playerBuildings[name] = seen
            end
            local okId, id = pcall(function() return self:getGameData().stringID end)
            local okName, buildingName = pcall(function() return self:getName() end)
            if okId and id ~= nil then
                seen[tostring(id)] = true
            end
            if okName and buildingName ~= nil then
                seen[tostring(buildingName)] = true
            end
            if buildingReads < 4 then -- the first few reads, so a log shows whether a building's record can be read
                buildingReads = buildingReads + 1
                dbg("events: building in " .. tostring(name) .. ": record " .. (okId and tostring(id) or ("unreadable: " .. tostring(id)))
                    .. ", name " .. (okName and tostring(buildingName) or "unreadable"))
            end
        end
    end)
end

-- ------------------------------------------------------------------ the player
function towns.playerFaction()
    local ok, faction = pcall(function()
        return getGameWorld().player:getAllPlayerCharacters()[1]:getFaction()
    end)
    if ok then
        return faction
    end
    return nil
end

function towns.playerPositions()
    local list = {}
    pcall(function()
        local characters = getGameWorld().player:getAllPlayerCharacters() or {}
        for index = 1, #characters do
            local character = characters[index] ---@cast character -nil -- within the list's length
            local pos = describe.posOf(character)
            if pos ~= nil then
                list[#list + 1] = { x = pos.x, z = pos.z }
            end
        end
    end)
    return list
end

-- ------------------------------------------------------------------ the towns
local loggedTown = {}

-- for_reading_the_world.playerTowns(): the towns where you have buildings ('Your Outpost', the game's temporary town around a fresh placement, never is one)
function towns.playerTowns()
    local found = {}
    local okAll, errAll = pcall(function()
        local all = getSharedKing().townList:getAllTowns()
        for index = 1, #all do
            local town = all[index]
            local name = describe.nameOfTown(town)
            if name ~= nil and name ~= "Your Outpost" and playerTowns[name] then
                -- each read is separate: one that errors counts as unknown, it must not hide the town
                local stored = playerTowns[name]
                if type(stored) ~= "boolean" and describe.nameOfTown(stored) == name then
                    town = stored
                end
                ---@cast town TownBase -- getAllTowns is typed as RootObjects; each one is a town
                local okOut, outpost = pcall(function() return town:isOutpost() end)
                local okFac, faction = pcall(function() return town:getFaction() end)
                if not okFac then
                    faction = nil
                end
                if not loggedTown[name] then
                    loggedTown[name] = true
                    dbg("events: candidate '" .. name .. "': isOutpost ok=" .. tostring(okOut) .. " " .. tostring(outpost)
                        .. ", faction ok=" .. tostring(okFac) .. " " .. tostring(okFac and faction and faction:getName()))
                end
                local pos = describe.posOf(town)
                local okR, radius = pcall(function() return town:getRadius() end)
                local factionName
                if faction ~= nil then
                    local okName, fname = pcall(function() return faction:getName() end)
                    factionName = okName and tostring(fname) or nil
                end
                local okPlayer, isPlayer = pcall(function() return faction ~= nil and faction:isThePlayer() end)
                townObjects[name] = town
                if factionName ~= nil then
                    factionObjects[factionName] = faction
                end
                found[#found + 1] = {
                    id = name, name = name,
                    x = pos and pos.x, z = pos and pos.z,
                    radius = (okR and type(radius) == "number") and radius or nil,
                    factionId = factionName, factionName = factionName,
                    factionIsPlayer = okPlayer and isPlayer == true,
                    buildings = playerBuildings[name] or {},
                }
            end
        end
    end)
    if not okAll then
        dbg("events: town scan failed: " .. tostring(errAll))
    end
    return found
end

function towns.townObject(id)
    return townObjects[id]
end

function towns.factionObject(id)
    return factionObjects[id]
end

-- ------------------------------------------------------------------ census: who is in town and not an enemy of you
-- Counts loaded people within the town's radius + 300: not yours, not animals, not fogmen, not enemies of the player.
function towns.census(id)
    local town = townObjects[id]
    local me = towns.playerFaction()
    local result = { count = 0, races = {}, ok = false }
    if town == nil then
        result.error = "unknown town " .. tostring(id)
        return result
    end
    local okAll, err = pcall(function()
        local center = describe.posOf(town)
        local okR, townRadius = pcall(function() return town:getRadius() end)
        if not okR or type(townRadius) ~= "number" then
            townRadius = 2500
            dbg("events: census: town has no readable radius, using " .. townRadius)
        end
        local radius = townRadius + 300
        local best = 0
        local list = getGameWorld():getCharacterUpdateList()
        dbg("events: census list is a " .. type(list) .. " " .. tostring(list))
        local seen, skipped, firstError = 0, {}, nil
        local function skip(why) skipped[why] = (skipped[why] or 0) + 1 end
        for character in pairs(list) do
            seen = seen + 1
            local okOne, errOne = pcall(function()
                if character:isPlayerCharacter() then
                    return skip("yours")
                end
                if character:isAnimal() ~= nil then
                    return skip("animal")
                end
                local pos = describe.posOf(character)
                if pos == nil or util.distBetween(pos, center) > radius then
                    return skip("far or no position")
                end
                local faction = character:getFaction()
                if me ~= nil and faction ~= nil and (faction.relations:isEnemy(me) or me.relations:isEnemy(faction)) then
                    return skip("enemy")
                end
                local race = character:getRace()
                local name = tostring(race.data.name)
                if name:lower():find("fog", 1, true) then
                    return skip("fogman")
                end
                result.count = result.count + 1
                result.races[name] = (result.races[name] or 0) + 1
                if result.races[name] > best then
                    best = result.races[name]
                    result.topRace = race.data
                    result.topRaceName = name
                end
            end)
            if not okOne then
                skip("error")
                if firstError == nil then
                    firstError = tostring(errOne)
                    dbg("events: census: first character error: " .. firstError)
                end
            end
        end
        local parts = {}
        for why, count in pairs(skipped) do parts[#parts + 1] = why .. "=" .. count end
        local races = {}
        for name, count in pairs(result.races) do races[#races + 1] = name .. "=" .. count end
        dbg("events: census at '" .. tostring(describe.nameOfTown(town)) .. "' radius " .. tostring(radius) .. ": iterated " .. seen
            .. ", counted " .. result.count .. ", skipped [" .. table.concat(parts, " ") .. "], races ["
            .. table.concat(races, " ") .. "], top " .. tostring(result.topRaceName))
        result.ok = true
    end)
    if not okAll then
        result.error = tostring(err)
    end
    return result
end

return towns
