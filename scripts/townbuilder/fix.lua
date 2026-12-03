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

-- The outpost fix. Placing a building inside a town makes the game create a temporary "Your Outpost" for it.
-- A moment after the building loads we move it into the real town, hand its visuals to that town, and delete
-- the temporary outpost.
--
-- HARD RULE: never call townList:destroy on anything but the outpost THIS placement just created. Every step
-- below is guarded for that (one fix per placement, only the building we placed, name/position checks).

local config = require("townbuilder.config")
local log = require("townbuilder.log")
local util = require("townbuilder.util")
local S = require("townbuilder.state")

local on, dbg, trace = log.on, log.dbg, log.trace
local townInfo, nameOfTown = util.townInfo, util.nameOfTown

-- "Nowhere" is the game's placeholder for unoccupied land, not a real town.
local function isNowhere(t)
    if t == nil then
        return false
    end
    local okn, n = pcall(function()
        return t:getName()
    end)
    return okn and n == "Nowhere"
end

-- The real town for a building: the one whose radius contains it, else the nearest that isn't "Nowhere".
local function findRealTown(b, outpost, list)
    local near = list:getNearestWithinItsRadius(b:getPosition(), true)
    if not isNowhere(near) then
        return near
    end
    dbg("fix: skipping " .. townInfo(near) .. ", looking for next nearest town")
    local except = outpost
    for _ = 1, 8 do
        local okn, cand = pcall(function()
            return list:getNearest(b:getPosition(), nil, except)
        end)
        if not okn or cand == nil then
            dbg("fix: getNearest failed: " .. tostring(cand))
            return nil
        end
        if not isNowhere(cand) then
            return cand
        end
        dbg("fix: skipping " .. townInfo(cand))
        except = cand
    end
    return nil
end

-- Diagnostics for the parked "dismantle button / builders" issue: log the building's state at each step.
local function logState(b, tag)
    local parts = {}
    for _, m in ipairs({ "canDismantle", "isPublic", "isForSale", "getBuildState" }) do
        local okm, v = pcall(function()
            return b[m](b)
        end)
        parts[#parts + 1] = m .. "=" .. (okm and tostring(v) or "?")
    end
    local okd, dis = pcall(function()
        return b.isDismantled
    end)
    parts[#parts + 1] = "isDismantled=" .. (okd and tostring(dis) or "?")
    local okp, pb = pcall(function()
        return b:getTown():isTown():isPlayerBuildingsInThisTown()
    end)
    parts[#parts + 1] = "townHasPlayerBldgs=" .. (okp and tostring(pb) or "?")
    dbg("fix: [" .. tag .. "] " .. table.concat(parts, " ") .. " town=" .. tostring(nameOfTown(b:getTown())))
    dbg("fix: [" .. tag .. "] build: " .. util.buildInfo(b))
end

-- The building's graphics/interior live in its town's TownBuildingsManager. _changeTown only changes the
-- pointer, so hand the outpost's manager contents to the real town's manager BEFORE the outpost is destroyed.
local function moveVisuals(b, outpost, realTown)
    local ok, err = pcall(function()
        local fromM = outpost:getBuildingsManager()
        local toM = realTown:getBuildingsManager()
        trace(
            "visuals: fromManager=" .. tostring(fromM) .. " toManager=" .. tostring(toM)
                .. " building.buildingsManager=" .. tostring(b.buildingsManager)
        )
        if fromM ~= nil and toM ~= nil then
            fromM:moveBuildingsTo(toM)
            trace("visuals: moveBuildingsTo done; building.buildingsManager=" .. tostring(b.buildingsManager))
        end
    end)
    dbg("fix: move visuals to real town ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err))))
end

-- Tell the real town that the player now has buildings there (workers then pick the job up).
local function refreshTown(realTown)
    local ok, err = pcall(function()
        realTown:setPlayerBuildingsInThisTown()
        realTown:recalculatePlayerTownLevel()
    end)
    dbg("fix: setPlayerBuildingsInThisTown ok=" .. tostring(ok) .. " " .. (ok and "" or tostring(err)))
    dbg("fix: town now " .. townInfo(realTown))
end

-- Delete the temporary outpost (only called once it is confirmed to be the one we created).
local function destroyOutpost(list, outpost, outpostName)
    dbg("fix: destroying new outpost '" .. tostring(outpostName) .. "'")
    trace("fix: calling townList:destroy")
    list:destroy(outpost)
    dbg("fix: destroyed")
end

-- The whole fix for one building. `placedPos` is where Insert placed it.
local function fixBuilding(b, placedPos)
    local outpost = b:getTown()
    if outpost == nil or not outpost:isOutpost() then
        dbg("fix: building not in an outpost, skipping")
        return
    end
    local outpostName = nameOfTown(outpost)
    local dPlaced = util.distBetween(util.posOf(b), placedPos)
    local verified = dPlaced ~= nil and dPlaced <= 60
    dbg(
        "fix: candidate outpost '" .. tostring(outpostName) .. "' placed-distance="
            .. tostring(dPlaced and string.format("%.0f", dPlaced) or "unknown")
    )

    local list = getSharedKing().townList
    local near = findRealTown(b, outpost, list)
    if near == nil then
        dbg("fix: no real town in range, leaving outpost")
        return
    end
    if nameOfTown(near) == outpostName then
        dbg(
            "fix: building is already in '" .. tostring(outpostName)
                .. "' (a real town) - nothing to fix, NOT touching it"
        )
        return
    end
    -- only ever destroy a town we can show is the outpost this placement created
    local isNewOutpost = outpostName ~= nameOfTown(near) and (outpostName == "Your Outpost" or verified)

    logState(b, "before move")
    dbg("fix: moving building to " .. townInfo(near))
    local realTown = near:isTown()
    if realTown == nil then
        dbg("fix: result can't be used as a Town, leaving outpost")
        return
    end
    b:_changeTown(realTown)
    dbg("fix: building town now " .. townInfo(b:getTown()))
    logState(b, "after move")

    local okf, fac = pcall(function()
        return b:getFaction():getName()
    end)
    dbg("fix: building faction = " .. (okf and tostring(fac) or "?"))
    refreshTown(realTown)
    logState(b, "after recalc")

    if not config.DESTROY_OUTPOST then
        return
    end
    if not isNewOutpost then
        dbg("fix: NOT destroying '" .. tostring(outpostName) .. "' - can't confirm it is the outpost we just created")
        return
    end
    if config.MOVE_VISUALS then
        moveVisuals(b, outpost, realTown)
    end
    destroyOutpost(list, outpost, outpostName)
    logState(b, "after outpost destroyed")
    S.buildWatch = { b = b, untilT = util.now() + 45, nextAt = util.now() + 5 }
    if config.SHOW_TOWN_NOTICE then
        local okt, tn = pcall(function()
            return realTown:getName()
        end)
        log.notify("Town Builder: building added to " .. tostring(okt and tn or "town") .. " (no outpost created)")
    end
end

-- Track the temporary outpost's creation and the building that lands in it. -------------------------------

on("Town::_CONSTRUCTOR", function(self, data, defaultVal)
    if S.recent() then
        local ok, n = pcall(function()
            return data:getName()
        end)
        S.townBornAt = util.now()
        dbg("Town constructed shortly after placement! data=" .. (ok and tostring(n) or "?"))
    end
    return nil
end)

on("Building::_NV_setFaction", function(self, faction, platoon)
    if not S.recent() then
        return
    end
    local ok, err = pcall(function()
        local fn = faction and faction:getName() or "nil"
        dbg("new building setFaction: " .. tostring(self:getName()) .. " -> " .. tostring(fn)
            .. " town: " .. townInfo(self:getTown()))
    end)
    if not ok then
        dbg("setFaction report error: " .. tostring(err))
    end
end)

on("Building::_NV_onBuildingLoaded", function(self)
    local sinceConfirm = util.now() - S.confirmAt
    if not S.recent() and sinceConfirm < 3 and sinceConfirm >= 0 then
        -- control sample: what a normally-placed building looks like
        pcall(function()
            trace(
                "vanilla-placed building: " .. tostring(self:getName()) .. " town="
                    .. tostring(nameOfTown(self:getTown())) .. " " .. util.buildInfo(self)
            )
        end)
    end
    if not S.recent() then
        return
    end
    local ok, err = pcall(function()
        dbg("building loaded: " .. tostring(self:getName()) .. " town: " .. townInfo(self:getTown()))
        if config.FIX_OUTPOST and S.pendingBuilding == nil and (util.now() - S.townBornAt) < 8 then
            local d = util.distBetween(util.posOf(self), S.placedPos)
            if d ~= nil and d > 60 then
                dbg("ignoring loaded building " .. tostring(self:getName()) .. ": " .. string.format("%.0f", d)
                    .. " units from where we placed")
            else
                S.pendingBuilding, S.pendingAt = self, util.now()
                local dist = d and string.format("%.0f", d) or "unknown"
                trace("pending building accepted (dist=" .. dist .. ")")
            end
        end
    end)
    if not ok then
        dbg("onBuildingLoaded report error: " .. tostring(err))
    end
end)

-- Main-thread per-frame tick: do the town surgery a moment after the building exists. ---------------------

on("MainBarGUI::_NV_update", function(self)
    local w = S.buildWatch
    if w ~= nil and util.now() >= w.nextAt then
        if util.now() > w.untilT then
            S.buildWatch = nil
        else
            w.nextAt = util.now() + 5
            pcall(function()
                dbg("watch: " .. tostring(w.b:getName()) .. " town=" .. tostring(nameOfTown(w.b:getTown()))
                    .. " " .. util.buildInfo(w.b))
            end)
        end
    end
    if S.pendingBuilding == nil or (util.now() - S.pendingAt) < 0.5 then
        return
    end
    local b = S.pendingBuilding
    local placedPos = S.placedPos
    -- this placement is now used up, whatever happens below
    S.consumePlacement()
    local ok, err = pcall(fixBuilding, b, placedPos)
    if not ok then
        dbg("fix error: " .. tostring(err))
    end
end)
