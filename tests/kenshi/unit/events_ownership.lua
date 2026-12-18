-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- infrastructure/ownership.lua (config.LOG_OWNERSHIP): import markers, the summary of who owns the buildings loaded after an import,
-- and buildings changing faction. It only writes the trace.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

require("townbuilder.infrastructure.ownership")

local function traceText()
    local f = io.open("TownBuilder_trace.log", "r")
    local all = f and f:read("*a") or ""
    if f then f:close() end
    return all
end

-- before any import: buildings load, no summary
mock.fire("Building::_NV_onBuildingLoaded", mock.building("Early", "r", w.you, w.bast, 0, 0))
mock.run(10, 1)
t.ok(not t.traced("IMPORT SUMMARY"), "no import: no summary")

mock.fire("GameWorld::initialiseNewGameWorld")
t.ok(t.traced("== initialiseNewGameWorld"), "a new game world is marked")
mock.fire("TitleScreen::importGame")
t.ok(t.traced("== IMPORT: importGame clicked"), "an import is marked")

mock.advance(1)
mock.fire("Building::_NV_onBuildingLoaded", mock.building("Well", "1921-gamedata.base", w.you, w.bast, 990, 1000))
mock.fire("Building::_NV_onBuildingLoaded", mock.building("Tower", "tower", w.nobles, w.stack, 20000, 20000))
local homeless = mock.building("Tent", "tent", w.you, nil, 5, 5)
mock.fire("Building::_NV_onBuildingLoaded", homeless)
local nobody = mock.building("Ruin", "ruin", nil, nil, 5, 5)
mock.fire("Building::_NV_onBuildingLoaded", nobody)
local nameless = mock.building("Odd", "odd", { getName = function() error("no name") end }, nil, 5, 5)
mock.fire("Building::_NV_onBuildingLoaded", nameless)

mock.run(3, 1)
t.ok(not t.traced("IMPORT SUMMARY"), "still loading (under 5 s since the last): no summary yet")
mock.run(4, 1)
t.ok(t.traced("== IMPORT SUMMARY: buildings loaded=5 by faction:"), "the summary counts the buildings loaded since the import")
local all = traceText()
t.ok(all:find("Nameless=2", 1, true) and all:find("United Cities=1", 1, true) and all:find("nil=1", 1, true),
    "the summary counts by faction (no faction: nil)")
t.ok(all:find("player%-owned %(Nameless%) buildings: 2 %-> Well @ Bast; Tent @ %?") ~= nil,
    "your buildings are listed with their town (none: ?)")
local _, summaries = all:gsub("IMPORT SUMMARY", "")
mock.run(10, 1)
local _, after = traceText():gsub("IMPORT SUMMARY", "")
t.eq(after, summaries, "the summary is written once")

-- faction changes
local shack = mock.building("Shack", "shack", w.traders, w.bast, 0, 0)
mock.fire("Building::_NV_setFaction", shack, w.you, nil)
t.ok(t.traced("setFaction CHANGE Shack Traders Guild -> Nameless (buildings loaded so far: 5)"), "a faction change is traced")
mock.fire("Building::_NV_setFaction", shack, w.traders, nil)
local _, changes = traceText():gsub("setFaction CHANGE Shack", "")
t.eq(changes, 1, "the same faction again: not a change")
mock.fire("Building::_NV_setFaction", shack, nil, nil)
t.ok(t.traced("setFaction CHANGE Shack Traders Guild -> nil"), "to no faction")
local unnamed = { getName = function() error("x") end }
setmetatable(unnamed, { __tostring = function() return "faction-object" end })
local noName = mock.building("Hut", "hut", w.traders, w.bast, 0, 0)
noName.getName = function() error("no name") end
mock.fire("Building::_NV_setFaction", noName, unnamed, nil)
t.ok(t.traced("setFaction CHANGE ? Traders Guild -> faction-object"), "unreadable names: ? and the object")

t.done()
