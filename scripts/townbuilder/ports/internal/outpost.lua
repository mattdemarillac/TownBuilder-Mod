-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): the outpost fix. Whether a building placed inside a town joins it is the answer the domain gives (port for_placing,
-- question "join"); this is how the original game is made to do it. Placing a building inside a town makes the game create a temporary "Your Outpost" for it.
-- A moment after the building loads we move it into the real town, hand its visuals to that town, and delete
-- the temporary outpost.
--
-- HARD RULE: never call townList:destroy on anything but the outpost THIS placement just created. Every step
-- below is guarded for that (one fix per placement, only the building we placed, name/position checks).

local config = require("townbuilder.domain.config")
local log = require("townbuilder.domain.log")
local hooks = require("townbuilder.ports.internal.hooks")
hooks.module("ports.outpost")
local util = require("townbuilder.domain.util")
local describe = require("townbuilder.ports.internal.describe")
local towns = require("townbuilder.ports.internal.towns")
local texts = require("townbuilder.domain.texts")
local state = require("townbuilder.ports.internal.state")
local placing = require("townbuilder.ports.for_placing")

local on, dbg, trace = hooks.on, log.dbg, log.trace
local townInfo, nameOfTown = describe.townInfo, describe.nameOfTown

-- Who could be building this? Log every player character: their jobs (BUILD is TaskType 2), how far they are
-- from the site, and whether they are down or unconscious. Answers "builders did nothing" from the log.
local function logBuilders(building, label)
    local ok, err = pcall(function()
        local sitePos = describe.posOf(building)
        local characters = getGameWorld().player:getAllPlayerCharacters() or {}
        dbg(label .. ": " .. #characters .. " player characters")
        for index = 1, math.min(#characters, 40) do
            local character = characters[index] ---@cast character -nil -- within the list's length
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
            local distance = util.distBetween(describe.posOf(character), sitePos)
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
    dbg("fix: [" .. tag .. "] build: " .. describe.buildInfo(building))
    dbg("fix: [" .. tag .. "] where: " .. describe.townNames(building))
end

-- TaskType numbers (KenshiLib Enums.h): BUILD is the order a right-click on a building site gives, JOB_BUILDER is the
-- Engineer job.
local TASK_BUILD = 2
local TASK_JOB_BUILDER = 125

-- Hand the moved buildings to the player's builders. The game offers a build site to the Engineer job through the
-- temporary outpost it made for the placement; once the building lives in the real town (not the player's) and the
-- outpost is gone, nobody is offered it and the builders stand idle ("Aimless"). So give each Engineer near the site the
-- same order a right-click on the site would: a BUILD order on the building, queued after whatever they are doing.
local function assignBuilders(buildings)
    if not config.ASSIGN_BUILDERS then
        return
    end
    local ok, err = pcall(function()
        local characters = getGameWorld().player:getAllPlayerCharacters() or {}
        local sitePos = describe.posOf(buildings[1])
        local assigned = 0
        for index = 1, math.min(#characters, 40) do
            local character = characters[index] ---@cast character -nil -- within the list's length
            local okName, name = pcall(function()
                return character:getName()
            end)
            name = tostring(okName and name or "?")
            local okOrder, result = pcall(function()
                local isBuilder = false
                for slot = 0, character:getPermajobCount() - 1 do
                    local job = character:getPermajob(slot)
                    if tonumber(job) == TASK_JOB_BUILDER or tostring(job) == tostring(TASK_JOB_BUILDER) then
                        isBuilder = true
                    end
                end
                if not isBuilder then
                    return "no Engineer job"
                end
                local distance = util.distBetween(describe.posOf(character), sitePos)
                if distance ~= nil and distance > config.BUILDER_RANGE then
                    return "too far (" .. string.format("%.0f", distance) .. ")"
                end
                local tasks = character:getAI():getTaskSystem()
                for _, building in ipairs(buildings) do
                    tasks:addOrder(TASK_BUILD, building:getHandle(), building:getPosition(), false, true)
                end
                assigned = assigned + 1
                return "ordered to build " .. #buildings .. " building(s)"
            end)
            dbg("fix: builders: " .. name .. ": " .. (okOrder and tostring(result) or ("order failed: " .. tostring(result))))
        end
        dbg("fix: builders: " .. assigned .. " character(s) given the build order")
    end)
    if not ok then
        dbg("fix: builders: assign failed: " .. tostring(err))
    end
end

-- Waking the Engineers. An Engineer does not notice a new building site on its own: the AI only picks a new goal when
-- something makes it, and a character stuck on an old choice (the site it was working on is gone, finished or moved to
-- another town) never looks again. Telling the AI to choose again (setNeedGOAP) is enough: the game's own site finder
-- then offers the site, and its own priorities decide whether the character takes it (an Engineer who also farms may
-- well keep farming). So the rule is not "this character looks idle" but a fact: each Engineer is nudged ONCE for each
-- unfinished building of the player's, at placement and again when one turns up later (a half-built building left from
-- earlier, or one in another town). Buildings are looked up fresh each time and never kept: a dismantled building's
-- object points at freed memory.
local woken = {} -- "<character handle>|<building handle>" -> true; pruned when the building is gone or finished

local function handleText(value)
    local okText, text = pcall(function()
        return value:toString()
    end)
    return okText and tostring(text) or "?"
end

local function isEngineer(character)
    for slot = 0, character:getPermajobCount() - 1 do
        if tonumber(character:getPermajob(slot)) == TASK_JOB_BUILDER then
            return true
        end
    end
    return false
end

local function nameOf(object)
    return tostring(select(2, pcall(function() return object:getName() end)))
end

-- Is this town within BUILDER_RANGE of any of these positions (its radius counts)? A town we cannot measure counts as in range.
local function townInRange(town, positions)
    local okRange, inRange = pcall(function()
        local centre = describe.posOf(town)
        local okRadius, radius = pcall(function()
            return town:getRadius()
        end)
        radius = okRadius and tonumber(radius) or 0
        for _, position in ipairs(positions) do
            local distance = util.distBetween(centre, position)
            if distance == nil or distance <= config.BUILDER_RANGE + radius then
                return true
            end
        end
        return false
    end)
    return not okRange or inRange
end

-- The player's unfinished buildings in towns near the given positions (the Engineers): towns out of range are not even
-- looked into, so the cost stays small however big the base is.
local function unfinishedPlayerBuildings(positions)
    local sites = {}
    for name, town in pairs(towns.learned()) do
        if type(town) ~= "boolean" and name ~= "Your Outpost" and townInRange(town, positions) then
            pcall(function()
                for building in pairs(town.buildingsManager.buildingEntities) do
                    local ok = pcall(function()
                        if building:getFaction():isThePlayer() then
                            local buildState = building:getBuildState()
                            if not buildState.isComplete and not buildState.isDismantled then
                                sites[#sites + 1] = building
                            end
                        end
                    end)
                    if not ok then
                        break
                    end
                end
            end)
        end
    end
    return sites
end

-- Nudge every Engineer in range of one of these buildings that has not been nudged for it yet. Returns how many.
local function wakeEngineers(sites, reason)
    local count = 0
    local characters = getGameWorld().player:getAllPlayerCharacters() or {}
    for index = 1, math.min(#characters, 60) do
        local character = characters[index] ---@cast character -nil -- within the list's length
        pcall(function()
            if not isEngineer(character) then
                return
            end
            local here = describe.posOf(character)
            local who = handleText(character:getHandle())
            local fresh = {}
            for _, site in ipairs(sites) do
                local key = who .. "|" .. handleText(site:getHandle())
                if not woken[key] then
                    local distance = util.distBetween(here, describe.posOf(site))
                    if distance ~= nil and distance <= config.BUILDER_RANGE then
                        woken[key] = true
                        fresh[#fresh + 1] = nameOf(site) .. " (" .. string.format("%.0f", distance) .. " away)"
                    end
                end
            end
            if #fresh > 0 then
                character:getAI():getTaskSystem():setNeedGOAP()
                count = count + 1
                dbg("fix: engineers: " .. nameOf(character) .. " told to look again (" .. reason .. "): "
                    .. table.concat(fresh, ", "))
            end
        end)
    end
    return count
end

-- Right after a placement: the buildings just moved into the real town.
local function wakeEngineersFor(buildings)
    if not config.WAKE_ENGINEERS then
        return
    end
    local ok, err = pcall(function()
        local count = wakeEngineers(buildings, "new building")
        dbg("fix: engineers: " .. count .. " Engineer(s) told about " .. #buildings .. " new building(s)")
    end)
    if not ok then
        dbg("fix: engineers: error: " .. tostring(err))
    end
end

-- Every ENGINEER_CHECK_SECONDS: unfinished buildings near an Engineer that it has not been told about (from the save, another town).
local lastEngineerCheck = 0
local function keepEngineersBusy()
    if not config.WAKE_ENGINEERS then
        return
    end
    local now = util.now()
    if now - lastEngineerCheck < config.ENGINEER_CHECK_SECONDS then
        return
    end
    lastEngineerCheck = now
    pcall(function()
        -- nothing to do without Engineers; and only towns near an Engineer are looked into
        local positions = {}
        local characters = getGameWorld().player:getAllPlayerCharacters() or {}
        for index = 1, math.min(#characters, 60) do
            local character = characters[index] ---@cast character -nil -- within the list's length
            pcall(function()
                if isEngineer(character) then
                    positions[#positions + 1] = describe.posOf(character)
                end
            end)
        end
        if #positions == 0 then
            return
        end
        local sites = unfinishedPlayerBuildings(positions)
        -- forget buildings that are gone or finished, so a rebuilt or new one is announced again
        local present = {}
        for _, site in ipairs(sites) do
            present[handleText(site:getHandle())] = true
        end
        for key in pairs(woken) do
            if not present[key:match("|(.*)$") or ""] then
                woken[key] = nil
            end
        end
        if #sites > 0 then
            wakeEngineers(sites, "unfinished building")
        end
    end)
end

-- Builder diagnostic. The Engineer job offers a build site to a character only if the game's own condition check passes
-- (a list of conditions about the target). When a placed building is not being built, the log has to
-- say WHICH condition failed, so the cause can be fixed at the source. Asked 10 s and 60 s after each placement.
-- Never keep a Building object across frames: the player can dismantle it at any moment and the object then points at freed
-- memory (calling it crashed the game). Keep its handle and look the building up again when the diagnosis is due.
local diagnoses = {} -- { at = time, handle = hand, label = text }

local function diagnoseBuilders(building, label)
    local ok, err = pcall(function()
        local handle, pos = building:getHandle(), building:getPosition()
        local okBs, buildState = pcall(function()
            return building:getBuildState()
        end)
        dbg(string.format("fix: builder-check[%s] site %s progress=%s complete=%s", label,
            tostring(select(2, pcall(function() return building:getName() end))),
            okBs and tostring(buildState.constructionProgress) or "?", okBs and tostring(buildState.isComplete) or "?"))
        local characters = getGameWorld().player:getAllPlayerCharacters() or {}
        for index = 1, math.min(#characters, 40) do
            local character = characters[index] ---@cast character -nil -- within the list's length
            local okCharacter, report = pcall(function()
                local job
                for slot = 0, character:getPermajobCount() - 1 do
                    if tonumber(character:getPermajob(slot)) == TASK_JOB_BUILDER then
                        job = character:getPermajobData(slot)
                    end
                end
                if job == nil then
                    return nil -- not an Engineer
                end
                local ai = character:getAI()
                local tasks = ai:getTaskSystem()
                local function say(fn)
                    local okFn, value = pcall(fn)
                    return okFn and tostring(value) or "?"
                end
                local parts = {}
                for _, finder in ipairs({ false, true }) do
                    local okReq, complete = pcall(function()
                        return job:isRequirementsComplete(ai, finder)
                    end)
                    parts[#parts + 1] = string.format("targetFinder=%s -> complete=%s", tostring(finder),
                        okReq and tostring(complete) or ("error " .. tostring(complete)))
                end
                parts[#parts + 1] = "complaint=" .. say(function() return job:getRequirementComplaint(ai, true) end)
                    .. " subject=" .. say(function() return job.subject:toString() end)
                return string.format("%s | goal=%s pathImpossible=%s hasOrders=%s", table.concat(parts, " | "),
                    say(function() return tasks:getCurrentGoalString() end),
                    say(function() return tasks:isPathImpossible(handle) end),
                    say(function() return tasks:hasOrders() end))
            end)
            if okCharacter and report ~= nil then
                dbg("fix: builder-check[" .. label .. "] " .. tostring(select(2, pcall(function() return character:getName() end)))
                    .. ": " .. report)
            elseif not okCharacter then
                dbg("fix: builder-check[" .. label .. "] failed: " .. tostring(report))
            end
        end
    end)
    if not ok then
        dbg("fix: builder-check[" .. label .. "] error: " .. tostring(err))
    end
end

local function scheduleDiagnosis(building)
    local okHandle, handle = pcall(function()
        return building:getHandle()
    end)
    if not okHandle then
        return
    end
    local now = util.now()
    diagnoses[#diagnoses + 1] = { at = now + 10, handle = handle, label = "+10s" }
    diagnoses[#diagnoses + 1] = { at = now + 60, handle = handle, label = "+60s" }
end

-- The building behind a handle, or nil if it was dismantled or destroyed since.
local function liveBuilding(handle)
    local okLive, building = pcall(function()
        if not handle:isValid() then
            return nil
        end
        return handle:getBuilding()
    end)
    return okLive and building or nil
end

local function runDueDiagnoses()
    local now = util.now()
    for index = #diagnoses, 1, -1 do
        local entry = diagnoses[index]
        if now >= entry.at then
            table.remove(diagnoses, index)
            local building = liveBuilding(entry.handle)
            if building ~= nil then
                diagnoseBuilders(building, entry.label)
            else
                dbg("fix: builder-check[" .. entry.label .. "] skipped: the site is gone (dismantled or destroyed)")
            end
        end
    end
end

-- Everything that follows a building's move into the real town, for the builders.
local function afterMove(buildings)
    assignBuilders(buildings)
    scheduleDiagnosis(buildings[1])
end

-- How many buildings the outpost holds besides this placement's, or nil if that cannot be read. Compared by handle: two
-- Lua objects may stand for the same building.
local function otherBuildingsIn(outpost, buildings)
    local ok, others = pcall(function()
        local ours = {}
        for _, building in ipairs(buildings) do
            ours[handleText(building:getHandle())] = true
        end
        local count = 0
        for building in pairs(outpost:getBuildingsManager().buildingEntities) do
            if not ours[handleText(building:getHandle())] then
                count = count + 1
            end
        end
        return count
    end)
    if not ok then
        return nil
    end
    return others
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
    local placedDistance = state.distanceToPlacement(describe.posOf(first))
    local verified = placedDistance ~= nil and placedDistance <= 60
    dbg(
        "fix: candidate outpost '" .. tostring(outpostName) .. "' buildings=" .. #buildings .. " placed-distance="
            .. tostring(placedDistance and string.format("%.0f", placedDistance) or "unknown")
    )

    local townList = getSharedKing().townList
    local nearest = findRealTown(first, outpost, townList)
    if nearest == nil then
        dbg("fix: no real town in range, leaving outpost")
        log.notify(texts.t("fix.noTown"))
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
    -- and that holds nothing but this placement's buildings (counted now: moving the visuals empties its manager)
    local others = otherBuildingsIn(outpost, buildings)

    logState(first, "before move")
    dbg("fix: moving " .. #buildings .. " building(s) to " .. townInfo(nearest))
    local realTown = nearest:isTown()
    if realTown == nil then
        dbg("fix: result can't be used as a Town, leaving outpost")
        log.notify(texts.t("fix.cantTake", tostring(nameOfTown(nearest))))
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
        afterMove(buildings)
        return
    end
    if not isNewOutpost then
        dbg("fix: NOT destroying '" .. tostring(outpostName) .. "' - can't confirm it is the outpost we just created")
        afterMove(buildings)
        return
    end
    if others ~= 0 then
        dbg(
            "fix: NOT destroying '" .. tostring(outpostName) .. "' - "
                .. (others == nil and "can't read its buildings" or (others .. " other building(s) in it"))
        )
        afterMove(buildings)
        return
    end
    if failed > 0 then
        dbg("fix: NOT destroying '" .. tostring(outpostName) .. "' - " .. failed .. " building(s) failed to move")
        afterMove(buildings)
        return
    end
    if config.MOVE_VISUALS then
        moveVisuals(first, outpost, realTown)
    end
    wakeEngineersFor(buildings)
    destroyOutpost(townList, outpost, outpostName)
    logState(first, "after outpost destroyed")
    afterMove(buildings)
    logBuilders(first, "builders@fix")
    if config.SHOW_TOWN_NOTICE then
        local okName, townName = pcall(function()
            return realTown:getName()
        end)
        local shownName = tostring(okName and townName or "town")
        local count = #buildings == 1 and "building" or (#buildings .. " buildings")
        log.notify(texts.t("fix.added", count, shownName))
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
    if not state.recent() then
        return
    end
    local ok, err = pcall(function()
        dbg("building loaded: " .. tostring(self:getName()) .. " town: " .. townInfo(self:getTown()))
        if (util.now() - state.townBornAt) < 8 and placing.ask("join") then
            local distance = state.distanceToPlacement(describe.posOf(self))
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
    keepEngineersBusy()
    if #diagnoses > 0 then
        runDueDiagnoses()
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
