-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The outpost fix. Placing a building inside a town makes the game create a temporary "Your Outpost" for it.
-- A moment after the building loads we move it into the real town, hand its visuals to that town, and delete
-- the temporary outpost.
--
-- HARD RULE: never call townList:destroy on anything but the outpost THIS placement just created. Every step
-- below is guarded for that (one fix per placement, only the building we placed, name/position checks).

local config = require("townbuilder.config")
local log = require("townbuilder.log")
local util = require("townbuilder.util")
local state = require("townbuilder.state")

local on, dbg, trace = log.on, log.dbg, log.trace
local townInfo, nameOfTown = util.townInfo, util.nameOfTown

-- Who could be building this? Log every player character: their jobs (BUILD is TaskType 2), how far they are
-- from the site, and whether they are down or unconscious. Answers "builders did nothing" from the log.
local function logBuilders(building, label)
    local ok, err = pcall(function()
        local sitePos = util.posOf(building)
        local characters = getGameWorld().player:getAllPlayerCharacters()
        dbg(label .. ": " .. #characters .. " player characters")
        for index = 1, math.min(#characters, 40) do
            local character = characters[index]
            local okName, name = pcall(function()
                return character:getName()
            end)
            local jobs = {}
            local okCount, count = pcall(function()
                return character:getPermajobCount()
            end)
            for slot = 0, (okCount and count or 0) - 1 do
                local okJob, jobName = pcall(function()
                    return character:getPermajobName(slot)
                end)
                local okType, jobType = pcall(function()
                    return character:getPermajob(slot)
                end)
                local shownName = tostring(okJob and jobName or "?")
                jobs[#jobs + 1] = shownName .. "(" .. tostring(okType and jobType or "?") .. ")"
            end
            local distance = util.distBetween(util.posOf(character), sitePos)
            local okDown, down = pcall(function()
                return character:isDown()
            end)
            local okKo, knockedOut = pcall(function()
                return character:isUnconcious()
            end)
            dbg(string.format("%s: %s jobs=[%s] distance=%s down=%s ko=%s", label, tostring(okName and name or "?"),
                table.concat(jobs, ","), distance and string.format("%.0f", distance) or "?",
                tostring(okDown and down), tostring(okKo and knockedOut)))
        end
    end)
    if not ok then
        dbg(label .. ": builder report failed: " .. tostring(err))
    end
end

-- Watch a building's construction: log when the first builder arrives, when progress starts, and a status
-- line every 10 seconds. Read every frame (buildersThisFrame resets each frame) but only for a short while,
-- because the building could be removed later and reading a freed object would crash the game.
local function addWatch(building, label, seconds)
    local now = util.now()
    state.buildWatches[#state.buildWatches + 1] = {
        building = building,
        label = label,
        startedAt = now,
        untilTime = now + seconds,
        nextStatusAt = now + 10,
    }
end

local function updateWatch(watch)
    local buildState = watch.building:getBuildState()
    local elapsed = util.now() - watch.startedAt
    if buildState.buildersThisFrame > 0 and not watch.firstBuilderAt then
        watch.firstBuilderAt = elapsed
        dbg(string.format("watch[%s]: first builder after %.1fs", watch.label, elapsed))
    end
    if buildState.constructionProgress > 0 and not watch.firstProgressAt then
        watch.firstProgressAt = elapsed
        dbg(string.format("watch[%s]: progress started after %.1fs (progress=%s)",
            watch.label, elapsed, tostring(buildState.constructionProgress)))
    end
    if buildState.isComplete and not watch.completeAt then
        watch.completeAt = elapsed
        dbg(string.format("watch[%s]: COMPLETE after %.1fs", watch.label, elapsed))
    end
    if elapsed >= 20 and not watch.firstBuilderAt and not watch.warned then
        watch.warned = true
        dbg(string.format("watch[%s]: NO builder after 20s", watch.label))
        logBuilders(watch.building, "builders@20s")
    end
    if util.now() >= watch.nextStatusAt then
        watch.nextStatusAt = util.now() + 10
        dbg(string.format("watch[%s]: t=%.0fs firstBuilder=%s town=%s %s", watch.label, elapsed,
            tostring(watch.firstBuilderAt and string.format("%.1fs", watch.firstBuilderAt)),
            tostring(nameOfTown(watch.building:getTown())), util.buildInfo(watch.building)))
    end
end

-- "Nowhere" is the game's placeholder for unoccupied land, not a real town.
local function isNowhere(town)
    if town == nil then
        return false
    end
    local okName, name = pcall(function()
        return town:getName()
    end)
    return okName and name == "Nowhere"
end

-- The real town for a building: the one whose radius contains it, else the nearest that isn't "Nowhere".
local function findRealTown(building, outpost, townList)
    local nearest = townList:getNearestWithinItsRadius(building:getPosition(), true)
    if not isNowhere(nearest) then
        return nearest
    end
    dbg("fix: skipping " .. townInfo(nearest) .. ", looking for next nearest town")
    local except = outpost
    for _ = 1, 8 do
        local okNearest, candidate = pcall(function()
            return townList:getNearest(building:getPosition(), nil, except)
        end)
        if not okNearest or candidate == nil then
            dbg("fix: getNearest failed: " .. tostring(candidate))
            return nil
        end
        if not isNowhere(candidate) then
            return candidate
        end
        dbg("fix: skipping " .. townInfo(candidate))
        except = candidate
    end
    return nil
end

-- Diagnostics for the parked "dismantle button / builders" issue: log the building's state at each step.
local function logState(building, tag)
    local parts = {}
    for _, method in ipairs({ "canDismantle", "isPublic", "isForSale", "getBuildState" }) do
        local okMethod, value = pcall(function()
            return building[method](building)
        end)
        parts[#parts + 1] = method .. "=" .. (okMethod and tostring(value) or "?")
    end
    local okDismantled, dismantled = pcall(function()
        return building.isDismantled
    end)
    parts[#parts + 1] = "isDismantled=" .. (okDismantled and tostring(dismantled) or "?")
    local okPlayer, hasPlayerBuildings = pcall(function()
        return building:getTown():isTown():isPlayerBuildingsInThisTown()
    end)
    parts[#parts + 1] = "townHasPlayerBldgs=" .. (okPlayer and tostring(hasPlayerBuildings) or "?")
    dbg("fix: [" .. tag .. "] " .. table.concat(parts, " ") .. " town=" .. tostring(nameOfTown(building:getTown())))
    dbg("fix: [" .. tag .. "] build: " .. util.buildInfo(building))
    dbg("fix: [" .. tag .. "] where: " .. util.townNames(building))
end

-- The building's graphics/interior live in its town's TownBuildingsManager. _changeTown only changes the
-- pointer, so hand the outpost's manager contents to the real town's manager BEFORE the outpost is destroyed.
local function moveVisuals(building, outpost, realTown)
    local ok, err = pcall(function()
        local fromManager = outpost:getBuildingsManager()
        local toManager = realTown:getBuildingsManager()
        trace(
            "visuals: fromManager=" .. tostring(fromManager) .. " toManager=" .. tostring(toManager)
                .. " building.buildingsManager=" .. tostring(building.buildingsManager)
        )
        if fromManager ~= nil and toManager ~= nil then
            fromManager:moveBuildingsTo(toManager)
            trace("visuals: moveBuildingsTo done; building.buildingsManager=" .. tostring(building.buildingsManager))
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
local function destroyOutpost(townList, outpost, outpostName)
    dbg("fix: destroying new outpost '" .. tostring(outpostName) .. "'")
    trace("fix: calling townList:destroy")
    townList:destroy(outpost)
    dbg("fix: destroyed")
end

-- The whole fix for a batch of buildings. One confirm puts every ghost we placed into ONE temporary outpost, so
-- all of them are moved into the real town before that outpost is deleted. If any building fails to move, the
-- outpost is left alone rather than orphaning it.
local function fixBatch(buildings)
    local first = buildings[1]
    local outpost = first:getTown()
    if outpost == nil or not outpost:isOutpost() then
        dbg("fix: building not in an outpost, skipping")
        return
    end
    local outpostName = nameOfTown(outpost)
    local placedDistance = state.distanceToPlacement(util.posOf(first))
    local verified = placedDistance ~= nil and placedDistance <= 60
    dbg(
        "fix: candidate outpost '" .. tostring(outpostName) .. "' buildings=" .. #buildings .. " placed-distance="
            .. tostring(placedDistance and string.format("%.0f", placedDistance) or "unknown")
    )

    local townList = getSharedKing().townList
    local nearest = findRealTown(first, outpost, townList)
    if nearest == nil then
        dbg("fix: no real town in range, leaving outpost")
        log.notify("Town Builder: no town to join here - kept as a normal outpost")
        return
    end
    if nameOfTown(nearest) == outpostName then
        dbg(
            "fix: building is already in '" .. tostring(outpostName)
                .. "' (a real town) - nothing to fix, NOT touching it"
        )
        return
    end
    -- only ever destroy a town we can show is the outpost this placement created
    local isNewOutpost = outpostName ~= nameOfTown(nearest) and (outpostName == "Your Outpost" or verified)

    logState(first, "before move")
    dbg("fix: moving " .. #buildings .. " building(s) to " .. townInfo(nearest))
    local realTown = nearest:isTown()
    if realTown == nil then
        dbg("fix: result can't be used as a Town, leaving outpost")
        log.notify("Town Builder: " .. tostring(nameOfTown(nearest)) .. " can't take buildings - kept as a normal outpost")
        return
    end

    local moved, failed = 0, 0
    for _, building in ipairs(buildings) do
        local okMove, err = pcall(function()
            local current = building:getTown()
            if current ~= nil and nameOfTown(current) == outpostName and current:isOutpost() then
                building:_changeTown(realTown)
                moved = moved + 1
            else
                dbg("fix: " .. tostring(building:getName()) .. " is already in " .. tostring(nameOfTown(current)))
            end
        end)
        if not okMove then
            failed = failed + 1
            dbg("fix: move failed for a building: " .. tostring(err))
        end
    end
    dbg("fix: moved=" .. moved .. " failed=" .. failed .. " first now in " .. townInfo(first:getTown()))
    logState(first, "after move")
    refreshTown(realTown)
    logState(first, "after recalc")

    if not config.DESTROY_OUTPOST then
        return
    end
    if not isNewOutpost then
        dbg("fix: NOT destroying '" .. tostring(outpostName) .. "' - can't confirm it is the outpost we just created")
        return
    end
    if failed > 0 then
        dbg("fix: NOT destroying '" .. tostring(outpostName) .. "' - " .. failed .. " building(s) failed to move")
        return
    end
    if config.MOVE_VISUALS then
        moveVisuals(first, outpost, realTown)
    end
    destroyOutpost(townList, outpost, outpostName)
    logState(first, "after outpost destroyed")
    for index = 1, math.min(#buildings, 3) do
        addWatch(buildings[index], "insert", 120)
    end
    logBuilders(first, "builders@fix")
    if config.SHOW_TOWN_NOTICE then
        local okName, townName = pcall(function()
            return realTown:getName()
        end)
        local shownName = tostring(okName and townName or "town")
        local count = #buildings == 1 and "building" or (#buildings .. " buildings")
        log.notify("Town Builder: " .. count .. " added to " .. shownName .. " (no outpost created)")
    end
end

-- Track the temporary outpost's creation and the building that lands in it. -------------------------------

on("Town::_CONSTRUCTOR", function(self, data, defaultVal)
    if state.recent() then
        local ok, dataName = pcall(function()
            return data:getName()
        end)
        state.townBornAt = util.now()
        dbg("Town constructed shortly after placement! data=" .. (ok and tostring(dataName) or "?"))
    end
    return nil
end)

on("Building::_NV_setFaction", function(self, faction, platoon)
    if not state.recent() then
        return
    end
    local ok, err = pcall(function()
        local factionName = faction and faction:getName() or "nil"
        dbg("new building setFaction: " .. tostring(self:getName()) .. " -> " .. tostring(factionName)
            .. " town: " .. townInfo(self:getTown()))
    end)
    if not ok then
        dbg("setFaction report error: " .. tostring(err))
    end
end)

on("Building::_NV_onBuildingLoaded", function(self)
    local sinceConfirm = util.now() - state.confirmAt
    if not state.recent() and sinceConfirm < 3 and sinceConfirm >= 0 then
        -- control sample: what a normally-placed building looks like
        pcall(function()
            trace(
                "vanilla-placed building: " .. tostring(self:getName()) .. " town="
                    .. tostring(nameOfTown(self:getTown())) .. " " .. util.buildInfo(self)
            )
            trace("vanilla-placed building where: " .. util.townNames(self))
            if not state.vanillaWatched then
                state.vanillaWatched = true
                addWatch(self, "vanilla", 60)
            end
        end)
    end
    if not state.recent() then
        return
    end
    local ok, err = pcall(function()
        dbg("building loaded: " .. tostring(self:getName()) .. " town: " .. townInfo(self:getTown()))
        if config.FIX_OUTPOST and (util.now() - state.townBornAt) < 8 then
            local distance = state.distanceToPlacement(util.posOf(self))
            if distance == nil or distance > 60 then
                dbg("ignoring loaded building " .. tostring(self:getName()) .. ": "
                    .. (distance and string.format("%.0f", distance) or "unknown") .. " units from where we placed")
            else
                state.pendingBuildings[#state.pendingBuildings + 1] = self
                state.pendingAt = util.now()
                trace("pending building accepted (dist=" .. string.format("%.0f", distance) .. ", total="
                    .. #state.pendingBuildings .. ")")
            end
        end
    end)
    if not ok then
        dbg("onBuildingLoaded report error: " .. tostring(err))
    end
end)

-- Main-thread per-frame tick: do the town surgery a moment after the building exists. ---------------------

on("MainBarGUI::_NV_update", function(self)
    local watches = state.buildWatches
    for index = #watches, 1, -1 do
        local watch = watches[index]
        local ok, err = pcall(updateWatch, watch)
        if not ok then
            dbg("watch[" .. watch.label .. "] error: " .. tostring(err))
        end
        if not ok or util.now() > watch.untilTime or watch.completeAt then
            dbg(string.format("watch[%s]: ended (firstBuilder=%s progressStarted=%s complete=%s)", watch.label,
                tostring(watch.firstBuilderAt), tostring(watch.firstProgressAt), tostring(watch.completeAt)))
            table.remove(watches, index)
        end
    end
    -- wait until the whole batch has loaded (nothing new for 1.5 s), then fix it in one go
    if #state.pendingBuildings == 0 or (util.now() - state.pendingAt) < 1.5 then
        return
    end
    local buildings = state.pendingBuildings
    -- this confirm is now used up, whatever happens below
    local ok, err = pcall(fixBatch, buildings)
    state.consumePlacement()
    if not ok then
        dbg("fix error: " .. tostring(err))
    end
end)
