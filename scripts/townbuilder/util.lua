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

local M = {}

function M.now()
    local ok, t = pcall(os.clock)
    return ok and t or 0
end

-- Plain {x,y,z} copy of an object's position, or nil.
function M.posOf(obj)
    local ok, r = pcall(function()
        local v = obj:getPosition()
        return { x = v.x, y = v.y, z = v.z }
    end)
    if ok and r and type(r.x) == "number" and type(r.z) == "number" then
        return r
    end
    return nil
end

function M.distBetween(a, b)
    if not a or not b then
        return nil
    end
    local dx, dz = a.x - b.x, a.z - b.z
    return math.sqrt(dx * dx + dz * dz)
end

function M.nameOfTown(t)
    local ok, n = pcall(function()
        return t:getName()
    end)
    return ok and tostring(n) or nil
end

-- One-line summary of a PreviewBuilding's placement flags.
function M.flags(self)
    local ok, s = pcall(function()
        return string.format(
            "inTown=%s coll=%s chars=%s floor=%s indoors=%s slope=%s nodes=%s blocked=%s ground=%s",
            tostring(self.inTown ~= nil), tostring(self.collisionOK), tostring(self.charactersOK),
            tostring(self.floorOk), tostring(self.indoorsOK), tostring(self.slopeOK),
            tostring(self.nodesOk), tostring(self.blockedBuildings), tostring(self.validGround)
        )
    end)
    return ok and s or "flags-error"
end

-- One-line summary of a town.
function M.townInfo(t)
    if t == nil then
        return "nil"
    end
    local parts = {}
    local function probe(label, fn)
        local ok, v = pcall(fn)
        parts[#parts + 1] = label .. "=" .. (ok and tostring(v) or "?")
    end
    probe("name", function() return t:getName() end)
    probe("outpost", function() return t:isOutpost() end)
    probe("playerBldgs", function() return t.playerHasBuildingsInThisTown end)
    probe("level", function() return t.playerTownLevel end)
    probe("radius", function() return t:getRadius() end)
    return table.concat(parts, " ")
end

-- Readable construction state of a building.
function M.buildInfo(b)
    local okS, st = pcall(function()
        return b:getBuildState()
    end)
    if not okS or st == nil then
        return "buildState=?"
    end
    local parts = {}
    local fields = {
        "isComplete", "isPaused", "isDismantled", "constructionProgress",
        "totalMats", "buildersThisFrame", "buildTimeMult", "pathThreshold",
    }
    for _, f in ipairs(fields) do
        local okf, v = pcall(function()
            return st[f]
        end)
        parts[#parts + 1] = f .. "=" .. (okf and tostring(v) or "?")
    end
    local okm, mm = pcall(function()
        return st:materialsEmpty()
    end)
    parts[#parts + 1] = "materialsEmpty=" .. (okm and tostring(mm) or "?")
    local okd, d = pcall(function()
        return tostring(b.designation)
    end)
    parts[#parts + 1] = "designation=" .. (okd and d or "?")
    return table.concat(parts, " ")
end

return M
