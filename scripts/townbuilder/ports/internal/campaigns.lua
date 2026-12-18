-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): running an event (the bailiff) as a game campaign. The domain decides when, where and with which race (events.lua); this
-- makes the records and dialogue objects, starts the faction's campaign, holds it at the town and reads its phase.

local log = require("townbuilder.domain.log")
local hooks = require("townbuilder.ports.internal.hooks")
local describe = require("townbuilder.ports.internal.describe")
local records = require("townbuilder.ports.internal.records")
local towns = require("townbuilder.ports.internal.towns")
local util = require("townbuilder.domain.util")

local dbg = log.dbg
local campaigns = {}

-- ------------------------------------------------------------------ making the records
local prepared = {} -- event id -> { ready, roots, dialogueDatas }

-- for_holding_events.prepareEvent(def): creates the event's records and the dialogue objects once, and checks them.
function campaigns.prepare(def)
    local st = prepared[def.id]
    if st and st.ready and records.dialogueReady(st.roots, st.dialogueDatas) then
        return true
    end
    st = { dialogueDatas = {}, roots = {} }
    prepared[def.id] = st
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

-- ------------------------------------------------------------------ starting
local running = {} -- visit id (campaign uniqueID) -> the campaign

-- The faction's town farthest from the target within 30000, where the visit sets out from (the town itself when it has none).
local function homeFor(manager, town)
    local here = describe.posOf(town)
    local home
    for index = 1, #manager.myTowns do
        local other = manager.myTowns[index]
        local okPos, pos = pcall(describe.posOf, other)
        if okPos and pos ~= nil and other ~= town and util.distBetween(pos, here) < 30000
            and (home == nil or util.distBetween(pos, here) > util.distBetween(describe.posOf(home), here)) then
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

-- the race override: while an event is spawning its people, they are of the race the domain chose
---@type { race: table, template: string|nil }|nil
local spawning = nil
local raceCalls = 0

function campaigns.install()
    hooks.module("ports.campaigns")
    hooks.on("Faction::chooseARace", function(self, character, squadTemplate, defaultVal)
        raceCalls = raceCalls + 1
        local templateId = squadTemplate and squadTemplate.stringID
        local race = nil -- the race the domain chose, when this spawn is the event's
        if spawning ~= nil and spawning.race ~= nil and (spawning.template == nil or templateId == spawning.template) then
            race = spawning.race
        end
        if spawning ~= nil or raceCalls <= 3 then
            dbg("events: chooseARace #" .. raceCalls .. " faction=" .. tostring(self:getName()) .. " character="
                .. tostring(character and character.name) .. " template=" .. tostring(squadTemplate and squadTemplate.name)
                .. " default=" .. tostring(defaultVal and defaultVal.name) .. " during an event spawn=" .. tostring(spawning ~= nil)
                .. " -> " .. (race ~= nil and tostring(race.name) or "default"))
        end
        if race ~= nil then
            return race
        end
        return defaultVal
    end)
end

-- for_holding_events.startEvent(def, townId, race): the town's faction starts the event's campaign there now.
function campaigns.start(def, townId, race)
    local town = towns.townObject(townId)
    if town == nil then
        return false, "unknown town " .. tostring(townId)
    end
    local faction = town:getFaction()
    local manager = faction.warMgr
    local data, why = campaignData(def, faction, manager)
    if data == nil then
        return false, why or "could not make the campaign data"
    end
    local home = homeFor(manager, town)
    spawning = { race = race, template = def.squad }
    dbg("events: starting '" .. def.id .. "' at '" .. tostring(townId) .. "': faction " .. tostring(faction:getName()) .. ", home "
        .. tostring(describe.nameOfTown(home)) .. ", campaign data " .. tostring(data) .. ", race "
        .. tostring(race and race.name) .. ", active campaigns before " .. tostring(#manager.activeCampaigns))
    local ok, campaign = pcall(function()
        return manager:triggerCampaign(town, data, home)
    end)
    spawning = nil
    dbg("events: triggerCampaign -> ok=" .. tostring(ok) .. " " .. tostring(campaign) .. "; active campaigns after "
        .. tostring(pcall(function() return #manager.activeCampaigns end) and #manager.activeCampaigns))
    if not ok or campaign == nil then
        return false, "the game would not start the campaign: " .. tostring(campaign)
    end
    running[campaign.uniqueID] = campaign
    return true, campaign.uniqueID
end

-- for_holding_events.visitPhase(visitId): the campaign's phase, or nil once the game has let it go.
function campaigns.phase(id)
    local campaign = running[id]
    if campaign == nil then
        return nil
    end
    local ok, phase = pcall(function() return campaign.currentPhase end)
    if not ok or phase == nil then
        running[id] = nil
        return nil
    end
    return phase
end

-- for_holding_events.holdVisit(visitId): back to phase 1 with its "time with no enemies" restarted, so the game does not send it home yet.
function campaigns.hold(id)
    local campaign = running[id]
    if campaign == nil then
        return false, "no such visit"
    end
    local ok, err = pcall(function()
        campaign.timeWithNoEnemies = getGameWorld():getTimeStamp_inGameHours()
        campaign.currentPhase = 1
    end)
    if not ok then
        return false, tostring(err)
    end
    return true
end

-- for_reading_the_world.factionBusy(factionId): a faction runs one campaign at a time (no war manager: it cannot run one at all).
function campaigns.busy(factionId)
    local faction = towns.factionObject(factionId)
    if faction == nil then
        return true
    end
    local ok, busy = pcall(function()
        local manager = faction.warMgr
        return manager == nil or #manager.activeCampaigns > 0
    end)
    return not ok or busy
end

-- for_holding_events.affectRelations(factionId, amount)
function campaigns.affectRelations(factionId, amount)
    local faction = towns.factionObject(factionId)
    local me = towns.playerFaction()
    if faction == nil then
        return false, "unknown faction " .. tostring(factionId)
    end
    local ok, err = pcall(function() faction.relations:affectRelations(me, amount, 1.0) end)
    dbg("events: relations " .. tostring(amount) .. " with " .. tostring(me and me:getName()) .. ": ok=" .. tostring(ok)
        .. (ok and "" or (" " .. tostring(err))))
    if not ok then
        return false, tostring(err)
    end
    return true
end

-- for_reading_the_world.playerMoney(): money is pooled in Kenshi, any character reads the total
function campaigns.playerMoney()
    local ok, money = pcall(function() return getGameWorld().player:getAllPlayerCharacters()[1]:getMoney() end)
    return ok and money or nil
end

return campaigns
