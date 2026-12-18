-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- infrastructure/towns.lua: towns learned as your buildings load, their facts, your faction and positions, and the census of who is
-- in a town.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

local towns = require("townbuilder.infrastructure.towns")
towns.install()

-- ------------------------------------------------------------------ the player
t.eq(towns.playerFaction(), w.you, "playerFaction: your faction")
local pos = towns.playerPositions()
t.eq(#pos, 2, "playerPositions: both of your characters")
t.eq(pos[1].x, 1100, "playerPositions: x of the first")
local realWorld = getGameWorld
getGameWorld = function() error("no world") end
t.eq(towns.playerFaction(), nil, "playerFaction: unreadable, nil")
t.eq(#towns.playerPositions(), 0, "playerPositions: unreadable, empty")
getGameWorld = realWorld

-- ------------------------------------------------------------------ learning towns
t.eq(#towns.playerTowns(), 0, "no buildings yet: no towns")
mock.fire("Building::_NV_onBuildingLoaded", mock.building("Tower", "tower-record", w.nobles, w.stack, 20000, 20000))
t.eq(towns.learned().Stack, nil, "someone else's building: not learned")
local well = mock.building("Well", "1921-gamedata.base", w.you, w.bast, 990, 1000)
mock.fire("Building::_NV_onBuildingLoaded", well)
t.eq(towns.learned().Bast, w.bast, "your building: its town is learned")
t.ok(t.traced("events: town with your buildings: Bast"), "the first building in a town is traced")
-- a building whose record and name cannot be read: the town is still learned
local odd = mock.building("Odd", "odd", w.you, w.bast, 995, 1000)
odd.getGameData = function() error("no data") end
odd.getName = function() error("no name") end
mock.fire("Building::_NV_onBuildingLoaded", odd)
t.ok(t.traced("record unreadable: ") and t.traced("no data, name unreadable"), "an unreadable building is traced as such")
for i = 1, 4 do
    mock.fire("Building::_NV_onBuildingLoaded", mock.building("Shed" .. i, "shed", w.you, w.bast, 990, 1000))
end
t.ok(not t.traced("building in Bast: record shed, name Shed3"), "only the first four reads are traced")

local list = towns.playerTowns()
t.eq(#list, 1, "playerTowns: Bast")
local bast = list[1]
t.eq(bast.id, "Bast", "playerTowns: the id is the name")
t.eq(bast.x, 1000, "playerTowns: position")
t.eq(bast.radius, 875, "playerTowns: radius")
t.eq(bast.factionName, "Traders Guild", "playerTowns: the faction")
t.eq(bast.factionIsPlayer, false, "playerTowns: not yours")
t.ok(bast.buildings["1921-gamedata.base"] and bast.buildings.Well and bast.buildings.Shed1, "playerTowns: your buildings, by id and name")
t.eq(towns.townObject("Bast"), w.bast, "townObject: by id")
t.eq(towns.factionObject("Traders Guild"), w.traders, "factionObject: by id")

-- a town learned by name only, whose faction cannot be read
towns.learned().Stack = true
local realGetFaction = w.stack.getFaction
w.stack.getFaction = function() error("no faction") end
local stackFacts
for _, entry in ipairs(towns.playerTowns()) do
    if entry.name == "Stack" then stackFacts = entry end
end
t.ok(stackFacts ~= nil, "a town known only by name is listed")
t.eq(stackFacts.factionId, nil, "unreadable faction: no faction id")
t.eq(stackFacts.factionIsPlayer, false, "unreadable faction: not yours")
w.stack.getFaction = realGetFaction
towns.learned().Stack = nil

-- the town list itself fails
local realKing = getSharedKing
getSharedKing = function() error("no king") end
t.eq(#towns.playerTowns(), 0, "the town list cannot be read: none")
t.ok(t.traced("events: town scan failed:"), "the town list cannot be read: traced")
getSharedKing = realKing
towns.playerTowns()

-- ------------------------------------------------------------------ census
local c = towns.census("nowhere")
t.eq(c.ok, false, "census: unknown town is not ok")
t.eq(c.error, "unknown town nowhere", "census: unknown town error")

c = towns.census("Bast")
t.eq(c.ok, true, "census: ok")
t.eq(c.count, 4, "census: three Hivers and a Greenlander (no dog, not yours)")
t.eq(c.topRaceName, "Hiver", "census: Hivers are the most")
t.eq(c.races.Greenlander, 1, "census: one Greenlander")

-- an enemy, a fogman, someone far away, someone who errors
local bandits = w.npcFaction("Dust Bandits")
bandits.enemies = { Nameless = true }
mock.character("Bandit", bandits, 1000, 1000)
mock.character("Fog", w.traders, 1000, 1000, { race = "Fogman" })
mock.character("Far", w.traders, 9000, 9000)
local broken = mock.character("Broken", w.traders, 1000, 1000)
broken.isPlayerCharacter = function() error("bad character") end
local broken2 = mock.character("Broken2", w.traders, 1000, 1000)
broken2.isPlayerCharacter = function() error("worse character") end
-- the player's side counts an enemy too
w.you.enemies = { ["United Cities"] = true }
mock.character("Noble", w.nobles, 1000, 1000)
c = towns.census("Bast")
t.eq(c.count, 4, "census: enemies, fogmen, far and broken are not counted")
t.ok(t.traced("enemy=2") and t.traced("fogman=1") and t.traced("far or no position=1") and t.traced("error=2"),
    "census: the skips are traced")
t.ok(t.traced("census: first character error:"), "census: the first error is traced")
w.you.enemies = nil

-- no readable radius: 2500 is used, so "Far" at 9000 is still out but one at 2500 away is in
local realRadius = w.bast.getRadius
w.bast.getRadius = function() return nil end
mock.character("Edge", w.traders, 3400, 1000)
c = towns.census("Bast")
t.ok(t.traced("census: town has no readable radius, using 2500"), "census: no radius, 2500 is traced")
t.eq(c.count, 6, "census: the default radius reaches 2400 away (and the Noble is no enemy now)")
w.bast.getRadius = realRadius

-- the character list cannot be read
local gameWorld = getGameWorld()
local realList = gameWorld.getCharacterUpdateList
gameWorld.getCharacterUpdateList = function() error("no list") end
c = towns.census("Bast")
t.eq(c.ok, false, "census: no character list, not ok")
t.ok(c.error:find("no list", 1, true) ~= nil, "census: the error")
gameWorld.getCharacterUpdateList = realList

t.done()
