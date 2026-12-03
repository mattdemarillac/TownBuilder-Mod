-- TownBuilder - build inside existing towns in Kenshi
-- Copyright (C) 2026 Matthew de Marillac
--
-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <https://www.gnu.org/licenses/>.

-- Small helpers: time, positions, and readable descriptions of towns and buildings.
-- Every probe of the game API is wrapped in pcall, so a missing member logs "?" instead of failing.

local util = {}

function util.now()
    local ok, clock = pcall(os.clock)
    return ok and clock or 0
end

-- Plain {x,y,z} copy of an object's position, or nil.
function util.posOf(obj)
    local ok, pos = pcall(function()
        local vec = obj:getPosition()
        return { x = vec.x, y = vec.y, z = vec.z }
    end)
    if ok and pos and type(pos.x) == "number" and type(pos.z) == "number" then
        return pos
    end
    return nil
end

function util.distBetween(from, to)
    if not from or not to then
        return nil
    end
    local dx, dz = from.x - to.x, from.z - to.z
    return math.sqrt(dx * dx + dz * dz)
end

function util.nameOfTown(town)
    local ok, name = pcall(function()
        return town:getName()
    end)
    return ok and tostring(name) or nil
end

-- One-line summary of a PreviewBuilding's placement flags.
function util.flags(preview)
    local ok, summary = pcall(function()
        return string.format(
            "inTown=%s coll=%s chars=%s floor=%s indoors=%s slope=%s nodes=%s blocked=%s ground=%s",
            tostring(preview.inTown ~= nil), tostring(preview.collisionOK), tostring(preview.charactersOK),
            tostring(preview.floorOk), tostring(preview.indoorsOK), tostring(preview.slopeOK),
            tostring(preview.nodesOk), tostring(preview.blockedBuildings), tostring(preview.validGround)
        )
    end)
    return ok and summary or "flags-error"
end

-- One-line summary of a town.
function util.townInfo(town)
    if town == nil then
        return "nil"
    end
    local parts = {}
    local function probe(label, read)
        local ok, value = pcall(read)
        parts[#parts + 1] = label .. "=" .. (ok and tostring(value) or "?")
    end
    probe("name", function() return town:getName() end)
    probe("outpost", function() return town:isOutpost() end)
    probe("playerBldgs", function() return town.playerHasBuildingsInThisTown end)
    probe("level", function() return town.playerTownLevel end)
    probe("radius", function() return town:getRadius() end)
    return table.concat(parts, " ")
end

-- Readable construction state of a building.
function util.buildInfo(building)
    local okState, buildState = pcall(function()
        return building:getBuildState()
    end)
    if not okState or buildState == nil then
        return "buildState=?"
    end
    local parts = {}
    local fields = {
        "isComplete", "isPaused", "isDismantled", "constructionProgress",
        "totalMats", "buildersThisFrame", "buildTimeMult", "pathThreshold",
    }
    for _, field in ipairs(fields) do
        local okField, value = pcall(function()
            return buildState[field]
        end)
        parts[#parts + 1] = field .. "=" .. (okField and tostring(value) or "?")
    end
    local okEmpty, empty = pcall(function()
        return buildState:materialsEmpty()
    end)
    parts[#parts + 1] = "materialsEmpty=" .. (okEmpty and tostring(empty) or "?")
    local okDesignation, designation = pcall(function()
        return tostring(building.designation)
    end)
    parts[#parts + 1] = "designation=" .. (okDesignation and designation or "?")
    return table.concat(parts, " ")
end

return util
