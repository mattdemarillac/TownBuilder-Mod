-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- infrastructure/campaigns.lua: an event's records made once, the faction's campaign started with the chosen race, held at the town,
-- its phase read; a faction busy; relations; your money.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

local records = require("townbuilder.infrastructure.records")
local towns = require("townbuilder.infrastructure.towns")
local campaigns = require("townbuilder.infrastructure.campaigns")
local def = require("townbuilder.domain.events.bailiff")
mock.bailiffSquad = def.squad
towns.install()
campaigns.install()

-- ------------------------------------------------------------------ prepare
local realMake, realMakeDialogue, realReady = records.make, records.makeDialogue, records.dialogueReady

records.make = function() return nil, "no records today" end
local ok, why = campaigns.prepare(def)
t.ok(ok == false and why == "no records today", "prepare: a record cannot be made")
records.make = realMake

records.makeDialogue = function() return false, "no dialogue plugin" end
ok, why = campaigns.prepare(def)
t.ok(ok == false and why == "no dialogue plugin", "prepare: the dialogue objects cannot be made")
records.makeDialogue = realMakeDialogue

records.dialogueReady = function() return false, "not linked" end
ok, why = campaigns.prepare(def)
t.ok(ok == false and why == "not linked", "prepare: the dialogue is not ready")
records.dialogueReady = realReady

local from = #mock.effects + 1
t.eq(campaigns.prepare(def), true, "prepare: ready")
t.ok(t.effect(mock, "createDialogue " .. def.dialogueRoots[1], from), "prepare: the dialogue objects are made")
t.ok(mock.records[def.campaign] ~= nil, "prepare: the campaign record exists")
from = #mock.effects + 1
t.eq(campaigns.prepare(def), true, "prepare again: ready")
t.ok(not t.effect(mock, "createDialogue", from), "prepare again: nothing remade")

-- ------------------------------------------------------------------ start
ok, why = campaigns.start(def, "Bast", nil)
t.ok(ok == false and why == "unknown town Bast", "start: a town not learned yet")

mock.fire("Building::_NV_onBuildingLoaded", mock.building("Well", "1921-gamedata.base", w.you, w.bast, 990, 1000))
mock.fire("Building::_NV_onBuildingLoaded", mock.building("Hut", "hut", w.you, w.stack, 20000, 20000))
towns.playerTowns()

-- the campaign record is missing (an event whose records were never made)
local ghost = { id = "ghost", campaign = "no-such-campaign", squad = "x" }
ok, why = campaigns.start(ghost, "Bast", nil)
t.ok(ok == false and why == "campaign record missing", "start: no campaign record")

-- the manager will not make the campaign data
local realCreate = w.traders.warMgr._createCampaignData
w.traders.warMgr._createCampaignData = function() error("bad data") end
ok, why = campaigns.start(def, "Bast", nil)
t.ok(ok == false and why:find("_createCampaignData failed", 1, true) and why:find("bad data", 1, true), "start: no campaign data")
w.traders.warMgr._createCampaignData = function() return nil end
ok, why = campaigns.start(def, "Bast", nil)
t.ok(ok == false and why == "_createCampaignData failed: nil", "start: campaign data nil")
w.traders.warMgr._createCampaignData = realCreate

-- the game will not start it
local realTrigger = w.traders.warMgr.triggerCampaign
w.traders.warMgr.triggerCampaign = function() error("not today") end
ok, why = campaigns.start(def, "Bast", nil)
t.ok(ok == false and why:find("the game would not start the campaign", 1, true) and why:find("not today", 1, true),
    "start: triggerCampaign raises")
w.traders.warMgr.triggerCampaign = realTrigger

-- started: the race applies to our squad only, and it sets out from the farthest town of the faction within 30000
local hiver = { name = "Hiver", stringID = "race-hiver" }
local far = mock.town("Far Away", w.traders, 90000, 90000, 500)
local near = mock.town("Near", w.traders, 3000, 1000, 500)
local broken = { getPosition = function() error("no position") end }
w.traders.warMgr.myTowns = { w.bast, w.stack, far, near, broken }
from = #mock.effects + 1
local started, id = campaigns.start(def, "Bast", hiver)
t.eq(started, true, "start: started")
t.ok(t.effect(mock, "triggerCampaign Traders Guild at Bast data " .. def.campaign .. " home Stack race Hiver", from),
    "start: from Stack (the farthest within 30000), with the chosen race")
t.eq(id, mock.campaign.uniqueID, "start: the visit id is the campaign's uniqueID")

-- a town with no other town of its faction near sets out from itself
w.traders.warMgr.myTowns = {}
from = #mock.effects + 1
local started2, id2 = campaigns.start(def, "Bast", nil)
t.ok(started2 and t.effect(mock, "home Bast race Greenlander", from), "start: no home town, it sets out from the town; no race, the default")

-- outside an event spawn the game's own choice stands
local default = { name = "Shek" }
t.eq(mock.fire("Faction::chooseARace", w.traders, { name = "guard" }, { stringID = "other", name = "Other" }, default), default,
    "chooseARace: not spawning an event, the default")

-- ------------------------------------------------------------------ phase and hold
t.eq(campaigns.phase(id), 0, "phase: just started")
t.eq(campaigns.phase(424242), nil, "phase: an unknown visit")
local campaign = mock.campaign
campaign.currentPhase = 2
t.eq(campaigns.hold(id2), true, "hold: held")
t.eq(campaign.currentPhase, 1, "hold: back to phase 1")
t.eq(type(campaign.timeWithNoEnemies), "table", "hold: the no-enemies clock restarted")
ok, why = campaigns.hold(424242)
t.ok(ok == false and why == "no such visit", "hold: an unknown visit")
local realWorld = getGameWorld
getGameWorld = function() error("no clock") end
ok, why = campaigns.hold(id2)
t.ok(ok == false and why:find("no clock", 1, true), "hold: the clock cannot be read")
t.eq(campaigns.playerMoney(), nil, "playerMoney: unreadable, nil")
getGameWorld = realWorld
campaign.currentPhase = nil
t.eq(campaigns.phase(id2), nil, "phase: the campaign is gone")
campaign.currentPhase = 1
t.eq(campaigns.phase(id2), nil, "phase: a gone campaign is forgotten")

-- ------------------------------------------------------------------ busy, relations, money
t.eq(campaigns.busy("Traders Guild"), true, "busy: running a campaign")
w.traders.warMgr.activeCampaigns = {}
t.eq(campaigns.busy("Traders Guild"), false, "busy: no campaign")
t.eq(campaigns.busy("Nobody"), true, "busy: an unknown faction")
w.traders.warMgr = nil
t.eq(campaigns.busy("Traders Guild"), true, "busy: no war manager")

from = #mock.effects + 1
t.eq(campaigns.affectRelations("Traders Guild", -5), true, "relations: changed")
t.ok(t.effect(mock, "relations Traders Guild with Nameless -5", from), "relations: with you")
ok, why = campaigns.affectRelations("Nobody", -5)
t.ok(ok == false and why == "unknown faction Nobody", "relations: an unknown faction")
w.traders.relations.affectRelations = function() error("no relations") end
ok, why = campaigns.affectRelations("Traders Guild", -5)
t.ok(ok == false and why:find("no relations", 1, true), "relations: the game refuses")

t.eq(campaigns.playerMoney(), 4000, "playerMoney: the pooled money")

t.done()
