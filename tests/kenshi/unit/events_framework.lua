-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- application/events.lua against fake ports: the choice of town, every reason a visit does not start, the start, the outcomes seen, holding
-- the visit at the town and finishing it.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

local config = require("townbuilder.shared.config")

-- ------------------------------------------------------------------ the fake ports
local W -- what the world says
local H -- what holding does, and what it was asked
local function reset()
    W = { day = 5.52, towns = {}, positions = { { x = 1000, z = 1000 } }, busy = {}, money = 5000,
        census = { ok = true, count = 3, races = { Hiver = 3 }, topRace = { name = "Hiver" }, topRaceName = "Hiver" } }
    H = { ready = true, start = { true, "visit-1" }, phases = {}, hold = { true }, starts = {}, relations = {}, holds = 0 }
end
reset()
package.loaded["townbuilder.ports.for_reading_the_world"] = {
    day = function() if W.dayError then error("no clock") end return W.day end,
    playerTowns = function() if W.townsError then error("no towns") end return W.towns end,
    playerPositions = function() return W.positions end,
    census = function() return W.census end,
    factionBusy = function(f) if W.busyError then error("busy exploded") end return W.busy[f] == true end,
    playerMoney = function() return W.money end,
}
package.loaded["townbuilder.ports.for_holding_events"] = {
    prepareEvent = function() return H.ready, H.whyNot end,
    startEvent = function(def, townId, race)
        H.starts[#H.starts + 1] = { def = def, town = townId, race = race }
        if H.startError then error("start exploded") end
        return unpack(H.start)
    end,
    visitPhase = function(id) return H.phases[id] end,
    holdVisit = function() H.holds = H.holds + 1; if H.holdError then error("hold exploded") end return unpack(H.hold) end,
    affectRelations = function(f, n)
        if H.relationsError then error("relations exploded") end
        H.relations[#H.relations + 1] = f .. " " .. n
    end,
}

local function fresh()
    package.loaded["townbuilder.application.events"] = nil
    return require("townbuilder.application.events")
end

local function town(name, fields)
    local f = { id = name, name = name, x = 1000, z = 1000, radius = 875, factionId = "Traders Guild",
        factionName = "Traders Guild", factionIsPlayer = false, buildings = { Well = true } }
    for k, v in pairs(fields or {}) do f[k] = v end
    return f
end

local finished
local def = {
    id = "test", setting = "TEST_EVENT", range = 5000, staySeconds = 10,
    requires = { ids = { "well-id" }, names = { "Well" } },
    noticeFailed = function(townName, why) return "FAILED " .. townName .. ": " .. why end,
    noticeComing = function(townName, faction) return "COMING " .. townName .. " " .. faction end,
    gate = function(census) if census.count < 1 then return false, "empty town" end return true end,
    race = function(census) return census.topRace end,
    tracks = { ["line-hello"] = "announced", ["line-paid"] = "paid" },
    onFinish = function(said, ctx)
        finished = { said = said, money = ctx.playerMoney(), faction = ctx.factionName }
        ctx.affectRelations(-5)
        ctx.notify("RELATIONS " .. ctx.factionName)
    end,
}

local function count(text)
    local f = io.open("TownBuilder_trace.log", "r")
    local all = f and f:read("*a") or ""
    if f then f:close() end
    local _, n = all:gsub(text:gsub("%p", "%%%0"), "")
    return n
end

-- ------------------------------------------------------------------ loading the event files
package.preload["townbuilder.domain.events.bailiff"] = function() error("bad bailiff file") end
local events = fresh()
t.eq(#events.defs, 0, "an event file that fails to load is left out")
t.ok(t.traced("events: FAILED to load event 'bailiff'") and t.traced("bad bailiff file"), "the failure is traced")
package.preload["townbuilder.domain.events.bailiff"] = nil
events = fresh()
t.eq(events.defs[1].id, "bailiff", "the bailiff loads")
t.eq(Events.TownBuilder_events, events, "the live copy is on Events")

-- ------------------------------------------------------------------ the clock and the town scan fail
W.dayError = true
events.pass(def, true, false)
t.ok(not t.traced("pass for 'test'"), "no game clock: no pass")
config.BAILIFF = true
mock.run(2, 2) -- a tick: the clock cannot be read, nothing happens
t.eq(#H.starts, 0, "no game clock: no tick work")
W.dayError = nil
W.townsError = true
events.pass(def, true, false)
t.ok(t.traced("events: town scan failed:") and t.traced("no towns"), "town scan fails: traced")
t.ok(t.traced("pass for 'test' on day 5.52: 0 towns"), "town scan fails: no towns")
W.townsError = nil

-- ------------------------------------------------------------------ which towns he may come to
-- force: every town, whatever its owner or buildings
W.towns = { town("Home", { factionIsPlayer = true, factionId = "Nameless" }) }
events.pass(def, true, false)
t.ok(t.traced("'test' at 'Home': not started: town is yours"), "force on your own town: town is yours")
events.pass(def, true, false)
t.eq(count("'test' at 'Home': not started: town is yours"), 2, "force: the reason is logged each time")

-- the required buildings: by name, by id, none
local function eligible(buildings, req)
    events = fresh()
    reset()
    W.towns = { town("Bast", { buildings = buildings }) }
    local d = {}
    for k, v in pairs(def) do d[k] = v end
    d.requires = req
    events.pass(d, false, false)
    return #H.starts == 1
end
t.ok(eligible({ Well = true }, def.requires), "requires: a building by name")
t.ok(eligible({ ["well-id"] = true }, def.requires), "requires: a building by record id")
t.ok(not eligible({ Shack = true }, def.requires), "requires: none of them, no visit")
t.ok(not eligible({ Shack = true }, { ids = { "well-id" } }), "requires: ids only, none of them, no visit")
t.ok(eligible({}, nil), "requires nothing: any town")

-- the busiest town wins; a town with nobody near is not picked
events = fresh()
reset()
W.positions = { { x = 1000, z = 1000 }, { x = 5000, z = 5000 }, { x = 5010, z = 5000 } }
W.towns = { town("Quiet"), town("Busy", { x = 5000, z = 5000 }), town("Far", { x = 90000, z = 90000 }), town("Mine", { factionId = nil }) }
events.pass(def, false, false)
t.eq(#H.starts, 1, "one town a day")
t.eq(H.starts[1].town, "Busy", "the town with the most of your characters")
t.eq(H.starts[1].race.name, "Hiver", "the race from the census")
t.ok(t.effect(mock, "message: COMING Busy Traders Guild"), "the player is told where he is")
t.ok(t.traced("events: 'test' started at 'Busy' (Traders Guild, race Hiver, campaign visit-1)"), "the start is traced")
events.pass(def, false, false)
t.eq(#H.starts, 1, "the same day again: nothing more")

-- everyDays: not on other days
events = fresh()
reset()
W.towns = { town("Bast") }
events.pass(setmetatable({ everyDays = 3 }, { __index = def }), false, false)
t.eq(#H.starts, 0, "everyDays 3 on day 5: no visit")

-- ------------------------------------------------------------------ nobody near when the window closes
events = fresh()
reset()
config.DEV_MODE = true
W.positions = { { x = 90000, z = 90000 } }
W.towns = { town("Mine", { factionIsPlayer = true }), town("Bast"), town("Pinnacle") }
local from = #mock.effects + 1
events.pass(def, false, false)
t.ok(not t.effect(mock, "FAILED", from), "nobody near, window open: wait")
events.pass(def, false, true)
t.ok(t.effect(mock, "message: FAILED Bast: nobody of yours was near", from), "window closed: one failure, the first town he could visit")
t.ok(not t.effect(mock, "FAILED Pinnacle", from), "window closed: only one failure a day")
from = #mock.effects + 1
events.pass(def, false, true)
t.ok(not t.effect(mock, "FAILED", from), "the failure is told once")
-- closing with no town he could visit at all: no notice
events = fresh()
W.towns = { town("Mine", { factionIsPlayer = true }) }
from = #mock.effects + 1
events.pass(def, false, true)
t.ok(not t.effect(mock, "FAILED", from), "no town he could visit: nothing to tell")
-- without Developer mode the failure is not shown
config.DEV_MODE = false
events = fresh()
W.towns = { town("Bast") }
from = #mock.effects + 1
events.pass(def, false, true)
t.ok(not t.effect(mock, "FAILED", from), "Developer mode off: failures are not shown")
config.DEV_MODE = true

-- ------------------------------------------------------------------ the faction is busy
events = fresh()
reset()
W.towns = { town("Bast") }
W.busy["Traders Guild"] = true
events.pass(def, false, false)
events.pass(def, false, false)
t.eq(count("'test' at 'Bast': not started: faction busy"), 1, "busy in the window: logged once a day")
t.eq(#H.starts, 0, "busy: not started")
from = #mock.effects + 1
events.pass(def, false, true)
t.ok(t.effect(mock, "message: FAILED Bast: the Traders Guild were busy with another campaign", from), "busy when the window closes: failed")
events.pass(def, false, true)
t.eq(count("busy with another campaign"), 1, "busy: the failure is told once")
-- forced while busy: a reason, no failure
events.pass(def, true, false)
t.ok(count("'test' at 'Bast': not started: faction busy") >= 2, "busy, forced: the reason is logged")

-- the faction check raising
events = fresh()
reset()
W.towns = { town("Bast") }
W.busyError = true
events.pass(def, false, false)
t.ok(t.traced("events: 'test' error at 'Bast':") and t.traced("busy exploded"), "an error at a town is traced")
W.busyError = nil

-- ------------------------------------------------------------------ census, gate, records, start
events = fresh()
reset()
W.towns = { town("Bast") }
W.census = { ok = false, error = "no list" }
events.pass(def, false, false)
t.ok(t.traced("not started: census failed: no list"), "census fails: not started")

events = fresh()
reset()
W.towns = { town("Bast") }
W.census = { ok = true, count = 0, races = {} }
from = #mock.effects + 1
events.pass(def, false, false)
t.ok(t.traced("'test' at 'Bast': not started: empty town"), "gate shut: the gate's reason")
t.ok(t.effect(mock, "message: FAILED Bast: there was nobody there to collect from", from), "gate shut: the player is told")
from = #mock.effects + 1
events.pass(def, true, false)
t.ok(not t.effect(mock, "FAILED", from), "gate shut, forced: no notice")

events = fresh()
reset()
W.towns = { town("Bast") }
H.ready, H.whyNot = false, "no records"
events.pass(def, false, false)
t.ok(t.traced("not started: event not ready: no records"), "records not ready: not started")

events = fresh()
reset()
W.towns = { town("Bast") }
H.startError = true
events.pass(def, false, false)
t.ok(t.traced("not started: startEvent failed:") and t.traced("start exploded"), "startEvent raises: not started")
H.startError = nil

events = fresh()
reset()
W.towns = { town("Bast") }
H.start = { false, "the game would not" }
events.pass(def, false, false)
t.ok(t.traced("'test' at 'Bast': not started: the game would not"), "startEvent refuses: its reason")

-- a def with no race rule: no race
local ok, info = events.start(setmetatable({ race = false }, { __index = def }), town("Bast"), W.census)
t.ok(ok == false and H.starts[#H.starts].race == nil, "no race rule: no race asked for")

-- ------------------------------------------------------------------ a visit: outcomes, holding, finishing
local function visit(d, fields)
    events = fresh()
    reset()
    for k, v in pairs(fields or {}) do H[k] = v end
    W.towns = { town("Bast") }
    finished = nil
    local started, id = events.start(d or def, town("Bast"), W.census)
    assert(started, "visit started")
    return id
end

config.BAILIFF = false -- only the test event from here (the tick would roll the bailiff too)

-- a dialogue line with nobody visiting: nothing
events = fresh()
mock.fire("Dialogue::_doActions", {}, { getStringID = function() return "line-hello" end })
t.ok(not t.traced("outcome seen"), "a line said with no visit: nothing")

-- gone from the war manager: finished, outcomes reported
local id = visit()
H.phases[id] = 1
mock.fire("Dialogue::_doActions", {}, { getStringID = function() return "line-hello" end })
mock.fire("Dialogue::_doActions", {}, { getStringID = function() return "some-other-line" end })
t.ok(t.traced("events: 'test' outcome seen: announced"), "a tracked line: its outcome")
mock.run(2, 2)
t.eq(finished, nil, "phase 1: still there")
H.phases[id] = nil
from = #mock.effects + 1
mock.run(2, 2)
t.ok(t.traced("events: 'test' visit over (campaign gone), outcomes: announced"), "the campaign is gone: the visit is over")
t.ok(finished and finished.said.announced and finished.money == 5000 and finished.faction == "Traders Guild", "onFinish gets the outcomes and ctx")
t.eq(H.relations[1], "Traders Guild -5", "onFinish: relations with the town's faction")
t.ok(t.effect(mock, "message: RELATIONS Traders Guild", from), "onFinish: the player is told")

-- going home after paying: not held
id = visit()
H.phases[id] = 2
mock.fire("Dialogue::_doActions", {}, { getStringID = function() return "line-paid" end })
mock.run(2, 2)
t.eq(H.holds, 0, "paid: not held")
t.ok(t.traced("visit over (phase 2), outcomes: paid"), "paid: the visit is over")

-- no staySeconds: not held; no onFinish: nothing to run; relations failing and onFinish failing are only traced
id = visit(setmetatable({ staySeconds = false, onFinish = false }, { __index = def }))
H.phases[id] = 2
mock.run(2, 2)
t.eq(H.holds, 0, "no staySeconds: not held")
t.ok(t.traced("visit over (phase 2), outcomes: none") and finished == nil, "no onFinish: over, nothing run")

id = visit(nil, { relationsError = true })
H.phases[id] = nil
mock.run(2, 2)
t.ok(t.traced("events: relations -5 failed:") and t.traced("relations exploded"), "relations raising: traced")

id = visit(setmetatable({ onFinish = function() error("finish exploded") end }, { __index = def }))
H.phases[id] = nil
mock.run(2, 2)
t.ok(t.traced("events: 'test' onFinish failed:") and t.traced("finish exploded"), "onFinish raising: traced")

-- held while you are in town, up to staySeconds of your presence
id = visit()
H.phases[id] = 2
mock.run(2, 2)
t.eq(H.holds, 1, "sent home with nobody talked to: held")
t.ok(t.traced("events: holding 'test' at the town for up to 10 seconds"), "held: traced once")
mock.run(6, 2)
t.eq(H.holds, 4, "held each check")
t.eq(finished, nil, "held: not over")
W.positions = { { x = 90000, z = 90000 } } -- you leave: his clock stops
mock.run(20, 2)
t.eq(finished, nil, "nobody of yours in town: the stay clock stops")
W.positions = { { x = 1000, z = 1000 } }
mock.run(12, 2)
t.ok(finished ~= nil, "staySeconds of your presence: he leaves")
t.eq(count("holding 'test' at the town"), 1, "the hold is traced once")

-- the 20 minute cap, even with nobody there
id = visit()
H.phases[id] = 2
W.positions = {}
mock.run(1200, 100)
t.eq(finished, nil, "under 20 minutes: still held")
mock.run(200, 100)
t.ok(finished ~= nil, "after 20 minutes: he leaves")

-- holding fails: traced, then he is let go
id = visit(nil, { hold = { false, "no campaign" } })
H.phases[id] = 2
mock.run(2, 2)
t.ok(t.traced("events: could not hold 'test': no campaign"), "hold refused: traced")
t.ok(finished ~= nil, "hold refused: the visit is over")
id = visit(nil, { holdError = true })
H.phases[id] = 2
mock.run(2, 2)
t.ok(t.traced("could not hold 'test':") and t.traced("hold exploded"), "hold raising: traced")
t.ok(finished ~= nil, "hold raising: the visit is over")

-- a visit whose town facts have no position is still held by the clock (nobody counts as in town)
id = visit()
events.start(def, town("Nowhere", { x = nil, radius = "big" }), W.census)
H.phases[id] = 1
mock.run(2, 2)
t.eq(finished, nil, "a town without a position does not break the checks")

-- ------------------------------------------------------------------ the tick: the bailiff on its day, inside the window
events = fresh()
reset()
config.BAILIFF = true
W.towns = { town("Bast", { buildings = { ["1921-gamedata.base"] = true } }) }
W.day = 5.4 -- before midday
mock.run(2, 2)
t.eq(#H.starts, 0, "before midday: nothing")
W.day = 5.9 -- after the window and the closing hour
mock.run(2, 2)
t.eq(#H.starts, 0, "late in the day: nothing")
W.day = 5.52
mock.run(1, 1)
mock.run(2, 2)
t.eq(#H.starts, 1, "midday on day 5: the bailiff starts")
t.eq(H.starts[1].def.id, "bailiff", "the bailiff")

t.done()
