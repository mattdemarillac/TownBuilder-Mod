-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Event framework: starts game-native events (a campaign with its announcement and conversation) on real towns where
-- you have buildings. Each event is one file in events/ (see events/bailiff.lua). This module owns what is common:
-- the schedule, the gates, the choice of town, the start, the outcomes and what they cost you. The game is reached
-- only through the ports (for_reading_the_world: towns, census; for_holding_events: starting and holding a visit).
-- Vanilla rolls never pick real towns, so only these events ever start there, and vanilla towns are never raided.

local config = require("townbuilder.domain.config")
local log = require("townbuilder.domain.log")
local holding = require("townbuilder.ports.for_holding_events")
local running = require("townbuilder.ports.for_running")
local world = require("townbuilder.ports.for_reading_the_world")
running.module("events")
local util = require("townbuilder.domain.util")
local texts = require("townbuilder.domain.texts")

local dbg = log.dbg
local events = { defs = {}, state = {} }

local ROLL_HOUR = 12 -- a due visit is decided at midday...
local ROLL_WINDOW = 3 -- ...any time in the three game hours after it, so a town learned late (buildings load as you move) still gets its roll
local TICK_SECONDS = 2

for _, name in ipairs({ "bailiff" }) do
    package.loaded["townbuilder.domain.events." .. name] = nil -- always the current file: require would hand back a stale copy after a hot reload
    local ok, def = pcall(require, "townbuilder.domain.events." .. name)
    if ok then
        events.defs[#events.defs + 1] = def
    else
        dbg("events: FAILED to load event '" .. name .. "': " .. tostring(def))
    end
end

-- the game clock in days (fractional: the part after the point is the time of day)
local function today()
    local ok, days = pcall(world.day)
    if ok then
        return days
    end
    return nil
end

-- Whether you have one of the buildings an event requires in the town (def.requires: record ids, or names when ids cannot be read).
local function hasRequired(def, town)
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

-- The towns where you have buildings (facts from the game), each { id, name, x, z, radius, factionId, factionName, factionIsPlayer, buildings }.
local function candidateTowns()
    local ok, found = pcall(world.playerTowns)
    if not ok or type(found) ~= "table" then
        dbg("events: town scan failed: " .. tostring(found))
        return {}
    end
    return found
end

local function playerPositions()
    local ok, list = pcall(world.playerPositions)
    return ok and type(list) == "table" and list or {}
end

local function nearPlayer(town, range)
    for _, pos in ipairs(playerPositions()) do
        if pos ~= nil and town.x ~= nil and util.distBetween(pos, town) <= range then
            return true
        end
    end
    return false
end

-- A town another faction owns: the ones an event may come to.
local function foreign(town)
    return town.factionId ~= nil and not town.factionIsPlayer
end

-- How many of your characters are inside the town (its radius + 300) and the distance of the closest one.
local function playersInTown(town)
    local radius = (type(town.radius) == "number" and town.radius or 2500) + 300
    local count, nearest = 0, math.huge
    for _, pos in ipairs(playerPositions()) do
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

-- ---------------------------------------------------------------- starting
local active = {} -- running visits: visit id -> { def, factionId, factionName, said, town (name), townFacts }

-- Start one event on one town now. Returns true + visit id, or false + the reason.
function events.start(def, town, census)
    local race = def.race and def.race(census) or nil
    local ok, started, info = pcall(holding.startEvent, def, town.id, race)
    if not ok then
        return false, "startEvent failed: " .. tostring(started)
    end
    if not started then
        return false, info
    end
    active[info] = { def = def, factionId = town.factionId, factionName = town.factionName, said = {}, town = town.name, townFacts = town }
    return true, info
end

-- ---------------------------------------------------------------- outcomes
-- Which of an event's tracked dialogue lines were said during a visit, and what to do when the campaign retreats.
running.on("lineSaid", function(sid)
    if next(active) == nil then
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
    local ctx = {
        factionName = entry.factionName or "?",
        affectRelations = function(amount)
            local ok, err = pcall(holding.affectRelations, entry.factionId, amount)
            if not ok then
                dbg("events: relations " .. tostring(amount) .. " failed: " .. tostring(err))
            end
        end,
        playerMoney = function()
            local ok, money = pcall(world.playerMoney)
            return ok and money or nil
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
    if entry.townFacts ~= nil and playersInTown(entry.townFacts) > 0 then
        entry.stayed = entry.stayed + (now - last)
    end
    if entry.stayed > def.staySeconds or now - entry.holdStart > 1200 then
        return false
    end
    local called, held, why = pcall(holding.holdVisit, entry.id)
    local ok, err = called and held, called and why or held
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
        entry.id = id
        local ok, phase = pcall(holding.visitPhase, id)
        if not ok or phase == nil then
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
    local towns = candidateTowns()
    if force or townsSeen[def.id] ~= #towns then
        townsSeen[def.id] = #towns
        dbg("events: pass for '" .. def.id .. "' on day " .. string.format("%.2f", day) .. ": " .. #towns .. " towns with your buildings")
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
                return foreign(entry) and hasRequired(def, entry) and nearPlayer(entry, def.range)
            end)
            if okE and eligible then
                local count, dist = playersInTown(entry)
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
                    return foreign(entry) and hasRequired(def, entry)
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
            if not foreign(entry) then
                return "town is yours"
            end
            if not force and not hasRequired(def, entry) then
                return "none of the required buildings (a Well or its upgrades) seen there"
            end
            local key = def.id .. "|" .. entry.name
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
                if not nearPlayer(entry, def.range) then
                    if closing then
                        return fail(texts.t("bailiff.whyNobodyNear"), "visit failed: none of your characters were near")
                    end
                    return nil -- someone may still arrive before the window closes
                end
            end
            if world.factionBusy(entry.factionId) then
                if closing and not force then
                    return fail(texts.t("bailiff.whyBusy", entry.factionName), "faction busy")
                end
                return "faction busy" -- it may be free again before the window closes
            end
            if not force then
                handled[key] = noons
                dayDone[def.id] = noons
            end
            local census = world.census(entry.id)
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
            local ready, whyNot = holding.prepareEvent(def)
            if not ready then
                return "event not ready: " .. tostring(whyNot)
            end
            local started, info = events.start(def, entry, census)
            if not started then
                return info
            end
            log.notify(def.noticeComing(entry.name, entry.factionName)) -- you may be elsewhere: always told where he is
            dbg("events: '" .. def.id .. "' started at '" .. entry.name .. "' (" .. tostring(entry.factionName)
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

running.on("tick", function()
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

if type(Events) == "table" then
    Events.TownBuilder_events = events -- the live copy, for the developer probe (require returns a stale one after a hot reload)
end

return events
