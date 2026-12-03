-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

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

-- Which materials a construction site needs: "name delivered/total (remaining)" for each. lektor is 1-based.
local function materialsInfo(buildState)
    local ok, text = pcall(function()
        local parts = {}
        local mats = buildState.mats
        for index = 1, #mats do
            local mat = mats[index]
            local okName, name = pcall(function()
                return mat.mat:getName()
            end)
            if not okName then
                okName, name = pcall(function()
                    return mat.mat.name
                end)
            end
            local okLeft, left = pcall(function()
                return mat:getNumRemaining()
            end)
            parts[#parts + 1] = string.format("%s %s/%s (left %s)", okName and tostring(name) or "?",
                tostring(mat.amountOfMaterials), tostring(mat.buildMatsTotal), okLeft and tostring(left) or "?")
        end
        return table.concat(parts, "; ")
    end)
    return ok and text or "?"
end

-- Every way the game can name the town a building belongs to. For a moved building these may disagree:
-- getTown() is the pointer we changed, getCurrentTownLocation() is where the game thinks it physically is.
function util.townNames(building)
    local parts = {}
    for _, method in ipairs({ "getTown", "getRealTown", "getCurrentTownLocation" }) do
        local ok, town = pcall(function()
            return building[method](building)
        end)
        parts[#parts + 1] = method .. "=" .. (ok and tostring(util.nameOfTown(town)) or "?")
    end
    local okHandle, handle = pcall(function()
        return building:getTownHandle()
    end)
    parts[#parts + 1] = "townHandle=" .. (okHandle and tostring(handle) or "?")
    for _, field in ipairs({ "isFurnitureOf", "isOutsideFurniture", "entitiesLoaded", "visible", "destroyed" }) do
        local okField, value = pcall(function()
            return building[field]
        end)
        parts[#parts + 1] = field .. "=" .. (okField and tostring(value) or "?")
    end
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
    parts[#parts + 1] = "mats=[" .. materialsInfo(buildState) .. "]"
    local okDesignation, designation = pcall(function()
        return tostring(building.designation)
    end)
    parts[#parts + 1] = "designation=" .. (okDesignation and designation or "?")
    return table.concat(parts, " ")
end

return util
