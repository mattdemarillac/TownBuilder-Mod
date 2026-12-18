-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The rules of a visit (an event at a town, application/events.lua runs them): which towns an event may come to and which one it
-- picks. Pure: the towns and your characters' positions are facts handed in.
--   town: { id, name, x, z, radius, factionId, factionName, factionIsPlayer, buildings = { [record id or name] = true } }
--   positions: { {x, z} } of your characters
--   def: the event (domain/events/*.lua): def.requires { ids, names }, def.range

local util = require("townbuilder.shared.util")

local visits = {}

-- A town another faction owns: the ones an event may come to.
function visits.foreign(town)
    return town.factionId ~= nil and not town.factionIsPlayer
end

-- Whether you have one of the buildings the event requires in the town (record ids, or names when ids cannot be read).
function visits.hasRequired(def, town)
    local need = def.requires
    if need == nil then
        return true
    end
    local seen = town.buildings or {}
    for _, id in ipairs(need.ids or {}) do
        if seen[id] then
            return true
        end
    end
    for _, buildingName in ipairs(need.names or {}) do
        if seen[buildingName] then
            return true
        end
    end
    return false
end

-- Whether one of your characters is within `range` of the town.
function visits.nearPlayer(town, positions, range)
    for _, pos in ipairs(positions) do
        if pos ~= nil and town.x ~= nil and util.distBetween(pos, town) <= range then
            return true
        end
    end
    return false
end

-- How many of your characters are inside the town (its radius + 300) and the distance of the closest one.
function visits.playersInTown(town, positions)
    local radius = (type(town.radius) == "number" and town.radius or 2500) + 300
    local count, nearest = 0, math.huge
    for _, pos in ipairs(positions) do
        if pos ~= nil and town.x ~= nil then
            local d = util.distBetween(pos, town)
            if d ~= nil then
                nearest = math.min(nearest, d)
                if d <= radius then
                    count = count + 1
                end
            end
        end
    end
    return count, nearest
end

-- The one town the event comes to: of those it may visit (another faction's, with a required building, one of yours near), the one
-- with the most of your characters in it; ties go to the closest. nil if none. A town whose facts can't be read is passed over.
function visits.pick(def, towns, positions)
    local best, bestCount, bestDist = nil, 0, math.huge
    for _, town in ipairs(towns) do
        local ok, eligible = pcall(function()
            return visits.foreign(town) and visits.hasRequired(def, town) and visits.nearPlayer(town, positions, def.range)
        end)
        if ok and eligible then
            local count, dist = visits.playersInTown(town, positions)
            if count > bestCount or (count == bestCount and dist < bestDist) then
                best, bestCount, bestDist = town, count, dist
            end
        end
    end
    return best
end

return visits
