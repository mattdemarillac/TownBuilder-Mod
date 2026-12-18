-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- events/bailiff.lua: the outcome on finishing a visit, the gate and the race rule; for_reading_the_world.lua: the facts the domain
-- reads (day, placing, language and the forwards to towns/campaigns).
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

local def = require("townbuilder.domain.events.bailiff")

-- a fake ctx for onFinish, recording what it was asked to do
local function ctx(money)
    local c = { relations = {}, notices = {}, factionName = "Traders Guild" }
    c.playerMoney = function() return money end
    c.affectRelations = function(n) c.relations[#c.relations + 1] = n end
    c.notify = function(text) c.notices[#c.notices + 1] = text end
    return c
end

-- poor: ignoring him costs nothing
local c = ctx(100)
def.onFinish({ announced = true }, c)
t.eq(#c.relations, 0, "too poor to be asked: no relations change")
t.eq(#c.notices, 0, "too poor to be asked: no notice")

-- announced and ignored: -5 and the game's wording
c = ctx(5000)
def.onFinish({ announced = true }, c)
t.eq(c.relations[1], -5, "ignored: relations -5")
t.ok(c.notices[1] ~= nil and c.notices[1]:find("Traders Guild", 1, true) and c.notices[1]:find("5", 1, true),
    "ignored: the notice names the faction and the amount")

-- paid, refused or nothing to take: onFinish adds nothing (the dialogue did it)
for _, outcome in ipairs({ "paid", "refused", "nothing" }) do
    c = ctx(5000)
    def.onFinish({ announced = true, [outcome] = true }, c)
    t.eq(#c.relations, 0, outcome .. ": no extra relations change")
end
-- money unknown: treated as able to pay
c = ctx(nil)
def.onFinish({ announced = true }, c)
t.eq(c.relations[1], -5, "money unknown and ignored: relations -5")
-- never announced: nothing
c = ctx(5000)
def.onFinish({}, c)
t.eq(#c.relations, 0, "never announced: nothing")

-- the gate and the race
local ok, why = def.gate({ count = 0 })
t.eq(ok, false, "nobody in town: no visit")
t.eq(why, "nobody in the town to collect from", "nobody in town: the reason")
t.eq(def.gate({ count = 2 }), true, "someone in town: a visit")
local hiver = { name = "Hiver" }
t.eq(def.race({ topRace = hiver }), hiver, "the race is the town's most common")
t.ok(def.noticeFailed("Bast", "why"):find("Bast", 1, true) ~= nil, "noticeFailed names the town")
t.ok(def.noticeComing("Bast", "Traders Guild"):find("Traders Guild", 1, true) ~= nil, "noticeComing names the faction")
t.eq(def.meitou.campaignFor("race-hiver"), def.campaign .. "_race_race-hiver", "Meitou: the campaign copy for a race")

-- ------------------------------------------------------------------ for_reading_the_world
local world = require("townbuilder.ports.for_reading_the_world")
mock.days = 7.25
t.eq(world.day(), 7.25, "day: the game clock in days")

-- language: the language= line of settings.cfg
t.eq(world.language(), nil, "language: no settings.cfg, nil")
local f = io.open("settings.cfg", "w")
f:write("width=1920\n  language = ru_RU\nlanguage=de_DE\n")
f:close()
t.eq(world.language(), "ru_RU", "language: the first language line")
f = io.open("settings.cfg", "w")
f:write("width=1920\nheight=1080\n")
f:close()
t.eq(world.language(), nil, "language: no language line, nil")
os.remove("settings.cfg")

-- placing: a live preview within 0.3 s
local state = require("townbuilder.infrastructure.state")
state.hoverAt, state.hoverName = mock.clock, "Bast"
local placing = world.placing()
t.eq(placing and placing.town, "Bast", "placing: the town under the preview")
mock.advance(1)
t.eq(world.placing(), nil, "placing: no preview for a moment, nil")

-- the forwards
t.eq(type(world.playerTowns()), "table", "playerTowns: a list")
t.eq(#world.playerPositions(), 2, "playerPositions: your two characters")
t.eq(world.census("nowhere").ok, false, "census: an unknown town is not ok")
t.eq(world.factionBusy("nobody"), true, "factionBusy: an unknown faction counts as busy")
t.eq(world.playerMoney(), 4000, "playerMoney: the pooled money")
world.install()
mock.fire("Building::_NV_onBuildingLoaded", mock.building("Well", "1921-gamedata.base", w.you, w.bast, 990, 1000))
t.ok(require("townbuilder.infrastructure.towns").learned().Bast ~= nil, "install: towns are learned as buildings load")

t.done()
