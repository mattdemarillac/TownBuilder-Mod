-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Event framework: starts game-native events (a campaign with its announcement and conversation) on real towns where
-- you have buildings. Each event is one file in events/ (see events/bailiff.lua). This module owns what is common:
-- making the records, the schedule, the gates, the roll, the start, the cooldown and the census of who is in town.
-- Vanilla rolls never pick real towns, so only these events ever start there, and vanilla towns are never raided.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
log.module("events")
local util = require("townbuilder.util")
local records = require("townbuilder.records")
local texts = require("townbuilder.texts")

local dbg = log.dbg
local events = { defs = {}, state = {} }

local ROLL_HOUR = 12 -- a due visit is decided at midday...
local ROLL_WINDOW = 3 -- ...any time in the three game hours after it, so a town learned late (buildings load as you move) still gets its roll
local TICK_SECONDS = 2

for _, name in ipairs({ "bailiff" }) do
    package.loaded["townbuilder.events." .. name] = nil -- always the current file: require would hand back a stale copy after a hot reload
    local ok, def = pcall(require, "townbuilder.events." .. name)
    if ok then
        events.defs[#events.defs + 1] = def
    else
        dbg("events: FAILED to load event '" .. name .. "': " .. tostring(def))
    end
end

-- the game clock in days (fractional: the part after the point is the time of day)
local function today()
    local ok, days = pcall(function()
        return getGameWorld():getTimeStamp_inGameHours():getTotalDays()
    end)
    if ok then
        return days
    end
    return nil
end

-- ---------------------------------------------------------------- towns where the player has buildings
-- kept on a shared table so a hot reload does not forget them (they are only learned when buildings load)
-- (script globals are private per script; the shared Events table is not)
local shared = type(Events) == "table" and Events or {}
shared.TownBuilder_playerTowns = shared.TownBuilder_playerTowns or {}
local playerTowns = shared.TownBuilder_playerTowns -- name -> true
events.playerTowns = playerTowns

-- town name -> { [record id] = true, [building name] = true } of your buildings seen there (what an event may require, see def.requires)
shared.TownBuilder_playerBuildings = shared.TownBuilder_playerBuildings or {}
local playerBuildings = shared.TownBuilder_playerBuildings
local buildingReads = 0
log.on("Building::_NV_onBuildingLoaded", function(self)
    local ok, name, townObj = pcall(function()
        if self:getFaction():isThePlayer() then
            local t = self:getTown()
            return util.nameOfTown(t), t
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

-- Whether you have one of the buildings an event requires in the town (def.requires: record ids, or names when ids cannot be read).
local function hasRequired(def, townName)
    local need = def.requires
    if need == nil then
        return true
    end
    local seen = playerBuildings[townName] or {}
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

local loggedTown = {}
local function candidateTowns()
    local found = {}
    local okAll, errAll = pcall(function()
        local towns = getSharedKing().townList:getAllTowns()
        for index = 1, #towns do
            local town = towns[index]
            local name = util.nameOfTown(town)
            -- 'Your Outpost' is the game's temporary town made around a fresh placement (the outpost fix merges it away): never a target
            if name ~= nil and name ~= "Your Outpost" and playerTowns[name] then
                -- each check is separate: one that errors counts as "no", it must not hide the town
                local stored = playerTowns[name]
                if type(stored) ~= "boolean" and util.nameOfTown(stored) == name then
                    town = stored
                end
                local okOut, outpost = pcall(function() return town:isOutpost() end)
                local okFac, faction = pcall(function() return town:getFaction() end)
                if not loggedTown[name] then
                    loggedTown[name] = true
                    dbg("events: candidate '" .. name .. "': isOutpost ok=" .. tostring(okOut) .. " " .. tostring(outpost)
                        .. ", faction ok=" .. tostring(okFac)
                        .. " " .. tostring(okFac and faction and faction:getName()))
                end
                found[#found + 1] = { town = town, name = name }
            end
        end
    end)
    if not okAll then
        dbg("events: town scan failed: " .. tostring(errAll))
    end
    return found
end

-- ---------------------------------------------------------------- player side
local function playerFaction()
    local ok, faction = pcall(function()
        return getGameWorld().player:getAllPlayerCharacters()[1]:getFaction()
    end)
    if ok then
        return faction
    end
    return nil
end

local function playerPositions()
    local list = {}
    pcall(function()
        local characters = getGameWorld().player:getAllPlayerCharacters()
        for index = 1, #characters do
            list[#list + 1] = util.posOf(characters[index])
        end
    end)
    return list
end

local function nearPlayer(town, range)
    local here = util.posOf(town)
    for _, pos in ipairs(playerPositions()) do
        if pos ~= nil and here ~= nil and util.distBetween(pos, here) <= range then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------- census: who is in town and not an enemy of you
-- Counts loaded people within the town's radius: not yours, not animals, not fogmen, not enemies of the player.
-- Returns { count, topRace (GameData or nil), races = { name = n }, ok }. ok is false if the character list cannot be read.
function events.census(town, me)
    local result = { count = 0, races = {}, ok = false }
    local okAll, err = pcall(function()
        local center = util.posOf(town)
        local okR, townRadius = pcall(function() return town:getRadius() end)
        if not okR or type(townRadius) ~= "number" then
            townRadius = 2500
            dbg("events: census: town has no readable radius, using " .. townRadius)
        end
        local radius = townRadius + 300
        local raceData, best = {}, 0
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
                local pos = util.posOf(character)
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
                raceData[name] = race.data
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
        dbg("events: census at '" .. tostring(util.nameOfTown(town)) .. "' radius " .. tostring(radius) .. ": iterated " .. seen
            .. ", counted " .. result.count .. ", skipped [" .. table.concat(parts, " ") .. "], races ["
            .. table.concat(races, " ") .. "], top " .. tostring(result.topRaceName))
        result.ok = true
    end)
    if not okAll then
        result.error = tostring(err)
    end
    return result
end

-- How many of your characters are inside the town (its radius + 300) and the distance of the closest one.
local function playersInTown(town)
    local here = util.posOf(town)
    local okR, radius = pcall(function() return town:getRadius() end)
    radius = (okR and type(radius) == "number" and radius or 2500) + 300
    local count, nearest = 0, math.huge
    for _, pos in ipairs(playerPositions()) do
        if pos ~= nil and here ~= nil then
            local d = util.distBetween(pos, here)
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

-- ---------------------------------------------------------------- making the records
-- Creates the event's records and the dialogue objects once, and checks them. Returns true, or false + the reason.
local function ensure(def)
    local st = events.state[def.id]
    if st and st.ready and records.dialogueReady(st.roots, st.dialogueDatas) then
        return true
    end
    st = { dialogueDatas = {}, roots = {} }
    events.state[def.id] = st
    local byId = {}
    for _, spec in ipairs(def.specs) do
        local gd, why = records.make(spec)
        if gd == nil then
            st.failed = why
            return false, why
        end
        byId[spec.sid] = gd
    end
    local roots, all = {}, {}
    for _, sid in ipairs(def.dialogueRoots) do roots[#roots + 1] = byId[sid] end
    for _, sid in ipairs(def.dialogueRoots) do all[#all + 1] = byId[sid] end
    for _, sid in ipairs(def.dialogueLines) do all[#all + 1] = byId[sid] end
    local made, why = records.makeDialogue(all, true) -- rebuilt on every load of this module: the records may have been repaired
    if not made then
        st.failed = why
        return false, why
    end
    local ready, why2 = records.dialogueReady(roots, all)
    if not ready then
        st.failed = why2
        return false, why2
    end
    st.dialogueDatas = all
    st.roots = roots
    st.ready = true
    dbg("events: '" .. def.id .. "' records ready (" .. #def.specs .. " records, " .. #all .. " dialogue objects)")
    return true
end

-- ---------------------------------------------------------------- starting
local active = {} -- running visits: campaign uniqueID -> { def, faction, said } (see outcomes below)
local function homeFor(manager, town)
    local here = util.posOf(town)
    local home
    for index = 1, #manager.myTowns do
        local other = manager.myTowns[index]
        local okPos, pos = pcall(util.posOf, other)
        if okPos and pos ~= nil and other ~= town and util.distBetween(pos, here) < 30000
            and (home == nil or util.distBetween(pos, here) > util.distBetween(util.posOf(home), here)) then
            home = other
        end
    end
    return home or town
end

local dataCache = {}
local function campaignData(def, faction, manager)
    local key = def.id .. "|" .. tostring(faction:getName())
    if dataCache[key] == nil then
        local gd = records.find(def.campaign, itemType.FACTION_CAMPAIGN)
        if gd == nil then
            return nil, "campaign record missing"
        end
        local okData, made = pcall(function() return manager:_createCampaignData(gd) end)
        dbg("events: _createCampaignData for " .. key .. " -> ok=" .. tostring(okData) .. " " .. tostring(made))
        if not okData or made == nil then
            return nil, "_createCampaignData failed: " .. tostring(made)
        end
        -- the manager keeps the first CampaignData it built for a record: bring it up to date with the record
        pcall(function()
            made:reset()
            made:_addDataFrom(gd)
        end)
        dataCache[key] = made
    end
    return dataCache[key]
end

-- the race override: while an event is spawning its people, they are of the town's most common race
local spawning = nil
local raceCalls = 0
log.on("Faction::chooseARace", function(self, character, squadTemplate, defaultVal)
    raceCalls = raceCalls + 1
    local templateId = squadTemplate and squadTemplate.stringID
    local applied = spawning ~= nil and spawning.race ~= nil and (spawning.template == nil or templateId == spawning.template)
    if spawning ~= nil or raceCalls <= 3 then
        dbg("events: chooseARace #" .. raceCalls .. " faction=" .. tostring(self:getName()) .. " character="
            .. tostring(character and character.name) .. " template=" .. tostring(squadTemplate and squadTemplate.name)
            .. " default=" .. tostring(defaultVal and defaultVal.name) .. " during an event spawn=" .. tostring(spawning ~= nil)
            .. " -> " .. (applied and tostring(spawning.race.name) or "default"))
    end
    if applied then
        return spawning.race
    end
    return defaultVal
end)

-- Start one event on one town now. Returns true + campaign id, or false + the reason.
function events.start(def, entry, census)
    local faction = entry.town:getFaction()
    local manager = faction.warMgr
    local data, why = campaignData(def, faction, manager)
    if data == nil then
        return false, why or "could not make the campaign data"
    end
    local home = homeFor(manager, entry.town)
    spawning = { race = def.race and def.race(census) or nil, template = def.squad }
    dbg("events: starting '" .. def.id .. "' at '" .. entry.name .. "': faction " .. tostring(faction:getName()) .. ", home "
        .. tostring(util.nameOfTown(home)) .. ", campaign data " .. tostring(data) .. ", race "
        .. tostring(spawning.race and spawning.race.name) .. ", active campaigns before " .. tostring(#manager.activeCampaigns))
    local ok, campaign = pcall(function()
        return manager:triggerCampaign(entry.town, data, home)
    end)
    spawning = nil
    dbg("events: triggerCampaign -> ok=" .. tostring(ok) .. " " .. tostring(campaign) .. "; active campaigns after "
        .. tostring(pcall(function() return #manager.activeCampaigns end) and #manager.activeCampaigns))
    if not ok or campaign == nil then
        return false, "the game would not start the campaign: " .. tostring(campaign)
    end
    active[campaign.uniqueID] = { def = def, faction = faction, campaign = campaign, said = {}, town = entry.name, townObj = entry.town }
    return true, campaign.uniqueID
end

-- ---------------------------------------------------------------- outcomes
-- Which of an event's tracked dialogue lines were said during a visit, and what to do when the campaign retreats.
log.on("Dialogue::_doActions", function(self, dialogLine)
    if next(active) == nil then
        return nil
    end
    local okSid, sid = pcall(function() return dialogLine:getStringID() end)
    if not okSid then
        return nil
    end
    for _, entry in pairs(active) do
        local outcome = entry.def.tracks and entry.def.tracks[sid]
        if outcome then
            entry.said[outcome] = true
            dbg("events: '" .. entry.def.id .. "' outcome seen: " .. outcome)
        end
    end
    return nil
end)

-- The engine sets a campaign's phase directly (CampaignInstance::changePhase is never called for it), so the end of a
-- visit is found by polling: phase 2 (retreating) or a campaign that has gone from the war manager.
local function finishVisit(id, entry, why)
    active[id] = nil
    local def = entry.def
    local seen = {}
    for outcome in pairs(entry.said) do seen[#seen + 1] = outcome end
    table.sort(seen)
    dbg("events: '" .. def.id .. "' visit over (" .. why .. "), outcomes: " .. (#seen > 0 and table.concat(seen, ",") or "none"))
    if not def.onFinish then
        return
    end
    local me = playerFaction()
    local ctx = {
        factionName = (function() local ok, n = pcall(function() return entry.faction:getName() end) return ok and n or "?" end)(),
        affectRelations = function(amount)
            local ok, err = pcall(function() entry.faction.relations:affectRelations(me, amount, 1.0) end)
            dbg("events: relations " .. tostring(amount) .. " with " .. tostring(me and me:getName()) .. ": ok=" .. tostring(ok)
                .. (ok and "" or (" " .. tostring(err))))
        end,
        playerMoney = function()
            local ok, money = pcall(function() return getGameWorld().player:getAllPlayerCharacters()[1]:getMoney() end)
            return ok and money or nil -- money is pooled in Kenshi: any character reads the total
        end,
        notify = function(text) log.notify(text) end,
    }
    dbg("events: running onFinish for '" .. def.id .. "'")
    local ok, err = pcall(def.onFinish, entry.said, ctx)
    dbg("events: onFinish done ok=" .. tostring(ok))
    if not ok then
        dbg("events: '" .. def.id .. "' onFinish failed: " .. tostring(err))
    end
end

-- A visit with no enemies at the town is sent home by the game the moment it arrives (the campaign's phase goes to 2 and
-- its "time with no enemies" starts). The bailiff is there to talk, so until the visit has ended its way (paid, refused,
-- nothing to take) or def.staySeconds are up, the phase is put back to 1 and the no-enemies clock restarted.
local function holdVisit(entry)
    local def = entry.def
    if not def.staySeconds or entry.said.paid or entry.said.refused or entry.said.nothing then
        return false
    end
    local now = util.now()
    -- the stay clock runs only while one of your characters is in his town (you may be minding another town), up to a 20 minute cap
    entry.holdStart = entry.holdStart or now
    entry.stayed = entry.stayed or 0
    local last = entry.holdLast or now
    entry.holdLast = now
    if entry.townObj ~= nil and playersInTown(entry.townObj) > 0 then
        entry.stayed = entry.stayed + (now - last)
    end
    if entry.stayed > def.staySeconds or now - entry.holdStart > 1200 then
        return false
    end
    local ok, err = pcall(function()
        entry.campaign.timeWithNoEnemies = getGameWorld():getTimeStamp_inGameHours()
        entry.campaign.currentPhase = 1
    end)
    if not ok and not entry.holdLogged then
        entry.holdLogged = true
        dbg("events: could not hold '" .. def.id .. "': " .. tostring(err))
        entry.holdStart = now - 1201 -- cannot hold: let him go
        return false
    end
    if not entry.holdLogged then
        entry.holdLogged = true
        dbg("events: holding '" .. def.id .. "' at the town for up to " .. def.staySeconds .. " seconds")
    end
    return true
end

local function checkVisits()
    for id, entry in pairs(active) do
        local ok, phase = pcall(function() return entry.campaign.currentPhase end)
        if not ok then
            finishVisit(id, entry, "campaign gone")
        elseif phase >= 2 and holdVisit(entry) then
            -- held: he waits for someone to talk to him a while longer
        elseif phase >= 2 then
            finishVisit(id, entry, "phase " .. tostring(phase))
        end
    end
end

-- ---------------------------------------------------------------- the schedule
local lastTick = 0
local handled = {}   -- "event|town" -> the midday (count) it has been dealt with: a visit, a failure or the daily notice
local dayDone = {}   -- event id -> the midday (count) a town was chosen for: one town a day
local townsSeen = {} -- event id -> how many towns the last pass knew about, to log only changes

-- The messages about why a visit did not happen are for testing: only with Developer mode on. (Where the bailiff has appeared and the
-- relations change after a visit are the player's.)
local function devNotice(text)
    if config.DEV_MODE then
        log.notify(text)
    end
end

-- closing: the window is over, so a visit day on which nobody was near the town is a failed visit
local function pass(def, force, closing)
    local day = today()
    if day == nil then
        return
    end
    local noons = math.floor(day - ROLL_HOUR / 24 + 1e-6)
    local me = playerFaction()
    local towns = candidateTowns()
    if force or townsSeen[def.id] ~= #towns then
        townsSeen[def.id] = #towns
        dbg("events: pass for '" .. def.id .. "' on day " .. string.format("%.2f", day) .. ": " .. #towns
            .. " towns with your buildings, player faction " .. tostring(me and me:getName()))
    end
    -- he comes on every def.everyDays-th game day (day 5, 10, 15...): nothing is rolled
    if not force and def.everyDays ~= nil and noons % def.everyDays ~= 0 then
        return
    end
    -- one town only: of those he may visit, the one with the most of your characters in it (ties: the closest)
    local picked = towns
    if not force then
        if dayDone[def.id] == noons then
            return
        end
        picked = {}
        local best, bestCount, bestDist = nil, 0, math.huge
        for _, entry in ipairs(towns) do
            local okE, eligible = pcall(function()
                local faction = entry.town:getFaction()
                return faction ~= nil and not faction:isThePlayer() and hasRequired(def, entry.name) and nearPlayer(entry.town, def.range)
            end)
            if okE and eligible then
                local count, dist = playersInTown(entry.town)
                if count > bestCount or (count == bestCount and dist < bestDist) then
                    best, bestCount, bestDist = entry, count, dist
                end
            end
        end
        if best ~= nil then
            picked = { best }
        elseif closing then
            -- nobody of yours near any town he could visit: one failure for the day (the first such town is named)
            for _, entry in ipairs(towns) do
                local okE, eligible = pcall(function()
                    local faction = entry.town:getFaction()
                    return faction ~= nil and not faction:isThePlayer() and hasRequired(def, entry.name)
                end)
                if okE and eligible then
                    dayDone[def.id] = noons
                    devNotice(def.noticeFailed(entry.name, texts.t("bailiff.whyNobodyNear")))
                    break
                end
            end
            return
        end
    end
    for _, entry in ipairs(picked) do
        local okTown, reason = pcall(function()
            local faction = entry.town:getFaction()
            if faction == nil or faction:isThePlayer() then
                return "town is yours"
            end
            if not force and not hasRequired(def, entry.name) then
                return "none of the required buildings (a Well or its upgrades) seen there"
            end
            local key = def.id .. "|" .. entry.name
            local manager = faction.warMgr
            -- A visit that cannot happen today is told to the player. He tries again at the next midday.
            local function fail(why, reason)
                handled[key] = noons
                dayDone[def.id] = noons
                devNotice(def.noticeFailed(entry.name, why))
                return reason
            end
            if not force then
                if handled[key] == noons then
                    return nil
                end
                -- he comes, if one of your characters is near
                if not nearPlayer(entry.town, def.range) then
                    if closing then
                        return fail(texts.t("bailiff.whyNobodyNear"), "visit failed: none of your characters were near")
                    end
                    return nil -- someone may still arrive before the window closes
                end
            end
            if manager == nil or #manager.activeCampaigns > 0 then
                if closing and not force then
                    return fail(texts.t("bailiff.whyBusy", faction:getName()), "faction busy")
                end
                return "faction busy" -- it may be free again before the window closes
            end
            if not force then
                handled[key] = noons
                dayDone[def.id] = noons
            end
            local census = events.census(entry.town, me)
            if not census.ok then
                return "census failed: " .. tostring(census.error)
            end
            local allowed, why = def.gate(census)
            if not allowed then
                if not force then
                    devNotice(def.noticeFailed(entry.name, texts.t("bailiff.whyNobodyThere")))
                end
                return why
            end
            local ready, whyNot = ensure(def)
            if not ready then
                return "event not ready: " .. tostring(whyNot)
            end
            local started, info = events.start(def, entry, census)
            if not started then
                return info
            end
            log.notify(def.noticeComing(entry.name, faction:getName())) -- you may be elsewhere: always told where he is
            dbg("events: '" .. def.id .. "' started at '" .. entry.name .. "' (" .. tostring(faction:getName())
                .. ", race " .. tostring(census.topRaceName) .. ", campaign " .. tostring(info) .. ")")
            return nil
        end)
        if not okTown then
            dbg("events: '" .. def.id .. "' error at '" .. entry.name .. "': " .. tostring(reason))
        elseif reason ~= nil then
            -- the same reason for the same town is only logged once a day (a pass repeats every tick in the window)
            local said = def.id .. "|" .. entry.name .. "|" .. tostring(reason)
            if force or handled[said] ~= noons then
                handled[said] = noons
                dbg("events: '" .. def.id .. "' at '" .. entry.name .. "': not started: " .. tostring(reason))
            end
        end
    end
end

events.pass = pass -- pass(def, true) starts a visit now, whatever the day (developer probe)

log.on("MainBarGUI::_NV_update", function()
    local now = util.now()
    if now - lastTick < TICK_SECONDS then
        return nil
    end
    lastTick = now
    checkVisits()
    local day = today()
    if day == nil then
        return nil
    end
    -- the window opens at ROLL_HOUR; when it has closed, visit days nobody was near for are failed
    local hour = (day % 1) * 24
    local closing = hour >= ROLL_HOUR + ROLL_WINDOW and hour < ROLL_HOUR + ROLL_WINDOW + 1
    if hour < ROLL_HOUR or (hour >= ROLL_HOUR + ROLL_WINDOW and not closing) then
        return nil
    end
    for _, def in ipairs(events.defs) do
        if config[def.setting] then
            pass(def, false, closing)
        end
    end
    return nil
end)

shared.TownBuilder_events = events -- the live copy, for the developer probe (require returns a stale one after a hot reload)

return events
