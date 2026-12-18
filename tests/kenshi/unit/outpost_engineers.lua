-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The outpost fix and the builders (internal/outpost.lua): the build order (ASSIGN_BUILDERS), waking Engineers once per unfinished
-- building, the 10 s / 60 s builder diagnosis, and every way those can fail without touching the fix.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock
w.load()
local config = require("townbuilder.shared.config")
local you, bast, ada = w.you, w.bast, w.engineer

local function count(text, from)
    local n = 0
    for i = from or 1, #mock.effects do
        if mock.effects[i]:find(text, 1, true) then n = n + 1 end
    end
    return n
end

local function traceCount(text)
    local f = io.open("TownBuilder_trace.log", "r")
    local all = f and f:read("*a") or ""
    if f then f:close() end
    local n, at = 0, 1
    while true do
        local s, e = all:find(text, at, true)
        if not s then return n end
        n, at = n + 1, e + 1
    end
end

-- one click placement inside Bast at x, z (see outpost_fix.lua); opts.make(outpost) builds the building
local seq = 0
local function place(x, z, opts)
    opts = opts or {}
    seq = seq + 1
    mock.advance(20)
    local from = #mock.effects + 1
    local ghost = mock.preview(x, z, "Ghost" .. seq)
    mock.fire("TownBuilder_ForcedPlacement", ghost)
    mock.fire("BuildModeWindow::confirm", {}, {})
    mock.advance(0.5)
    local outpost = mock.town("Your Outpost", you, x, z, 400, { outpost = true })
    mock.fire("Town::_CONSTRUCTOR", outpost, { getName = function() return "Your Outpost" end }, nil)
    local b = opts.make and opts.make(outpost) or mock.building("Site" .. seq, "site-record", you, outpost, x, z)
    mock.fire("Building::_NV_onBuildingLoaded", b)
    mock.run(3)
    return b, from
end

-- ------------------------------------------------------------------ the build order (ASSIGN_BUILDERS)
local far = mock.character("Cy", you, 9000, 9000, { jobs = { 125 } })
local broken = mock.character("Broken", you, 1000, 1000, { jobs = { 125 } })
broken.getName = function() error("no name") end
broken.getPermajobCount = function() error("no jobs") end
config.ASSIGN_BUILDERS = true
local site, from = place(1010, 1010)
config.ASSIGN_BUILDERS = false
t.ok(t.effect(mock, "addOrder Ada 2", from), "the Engineer near the site is given a BUILD order")
t.ok(t.traced("fix: builders: Ada: ordered to build 1 building(s)"), "and that is logged")
t.ok(t.traced("fix: builders: Bo: no Engineer job") and not t.effect(mock, "addOrder Bo", from), "not someone without the job")
t.ok(t.traced("fix: builders: Cy: too far (") and not t.effect(mock, "addOrder Cy", from), "not an Engineer too far away")
t.ok(t.traced("fix: builders: ?: order failed: "), "a character that can't be read: the order fails, logged")
t.ok(t.traced("fix: builders: 1 character(s) given the build order"), "one character ordered")
t.ok(t.effect(mock, "destroy town Your Outpost", from), "the fix itself went through")
-- woken for the new building, once
t.ok(t.traced("fix: engineers: Ada told to look again (new building): " .. site.name), "Ada is told about the new site")
-- the diagnosis 10 s later skips the unreadable character and reports Ada
mock.run(10, 2)
t.ok(t.traced("fix: builder-check[+10s] site " .. site.name), "the +10 s builder check runs")
t.ok(t.traced("fix: builder-check[+10s] Ada: targetFinder=false -> complete=true"), "and reports the Engineer")
t.ok(t.traced("fix: builder-check[+10s] failed: "), "a character that can't be read is reported as failed")
for i = #mock.characters, 1, -1 do
    if mock.characters[i] == broken or mock.characters[i] == far then table.remove(mock.characters, i) end
end
mock.run(52, 2) -- the +60 s check

-- ------------------------------------------------------------------ nobody can be listed
local player = getGameWorld().player
local list = player.getAllPlayerCharacters
player.getAllPlayerCharacters = function() error("no characters") end
config.ASSIGN_BUILDERS = true
site, from = place(1020, 1020)
config.ASSIGN_BUILDERS = false
t.ok(t.effect(mock, "destroy town Your Outpost", from), "the fix goes through when no character can be listed")
t.ok(t.traced("fix: builders: assign failed: "), "the build order fails, logged")
t.ok(t.traced("fix: engineers: error: "), "waking fails, logged")
t.ok(t.traced("builders@fix: builder report failed: "), "the builder report fails, logged")
mock.run(10, 2)
t.ok(t.traced("fix: builder-check[+10s] error: "), "the builder check fails, logged")
player.getAllPlayerCharacters = list
mock.run(52, 2)

-- ------------------------------------------------------------------ a building gone before its check; one without a handle
-- (a handle that turns invalid once the building is dismantled, as the game's does)
site, from = place(1030, 1030, { make = function(o)
    local b = mock.building("Doomed", "site-record", you, o, 1030, 1030)
    b.getHandle = function()
        return { toString = function() return "building:Doomed" end, isValid = function() return not b.gone end,
            getBuilding = function() return b end }
    end
    return b
end })
site.gone = true -- dismantled
mock.run(62, 2)
t.eq(traceCount("fix: builder-check[+10s] skipped: the site is gone (dismantled or destroyed)"), 1,
    "a dismantled site is not looked at by the +10 s check")
t.eq(traceCount("fix: builder-check[+60s] skipped: the site is gone (dismantled or destroyed)"), 1, "nor by the +60 s one")
t.ok(not t.traced("builder-check[+10s] site " .. site.name), "it is never read")
site, from = place(1040, 1040, { make = function(o)
    local b = mock.building("NoHandle", "site-record", you, o, 1040, 1040)
    b.getHandle = function() error("no handle") end
    return b
end })
t.ok(t.effect(mock, "changeTown NoHandle Your Outpost -> Bast", from), "a building without a handle still moves")
t.ok(not t.effect(mock, "destroy town", from), "but its outpost is kept: it can't be shown to hold nothing else")
mock.run(62, 2)
t.ok(not t.traced("site NoHandle"), "but no builder check is scheduled for it")

-- ------------------------------------------------------------------ WAKE_ENGINEERS off
config.WAKE_ENGINEERS = false
site, from = place(1050, 1050)
mock.run(20, 2)
t.ok(t.effect(mock, "destroy town Your Outpost", from), "WAKE_ENGINEERS off: the fix goes through")
t.eq(count("setNeedGOAP", from), 0, "no Engineer is woken, at the fix or later")
config.WAKE_ENGINEERS = true

-- ------------------------------------------------------------------ keeping Engineers busy with unfinished buildings
-- what is already known (the sites above) is told about once; let that settle
mock.run(20, 2)
-- a half-built building in Bast from the save: Ada is told about it once
local old = mock.building("Old Hut", "hut-record", you, bast, 1200, 1000)
mock.fire("Building::_NV_onBuildingLoaded", old)
-- a town of yours far from any Engineer: not even looked into
local camp = mock.town("Far Camp", you, 60000, 60000, 100)
local farHut = mock.building("Far Hut", "hut-record", you, camp, 60000, 60000)
mock.fire("Building::_NV_onBuildingLoaded", farHut)
-- a town in range with a building that can't be read: the rest of the towns are still checked
local side = mock.town("Side Camp", you, 3000, 1000, 100)
local sideHut = mock.building("Side Hut", "hut-record", you, side, 3000, 1000)
mock.fire("Building::_NV_onBuildingLoaded", sideHut)
side.buildingsManager.buildingEntities = {} -- learned; now only an unreadable building is left in it
side.buildingsManager.buildingEntities[{ getFaction = function() error("freed") end }] = true
from = #mock.effects + 1
mock.run(12, 2)
t.ok(t.traced("fix: engineers: Ada told to look again (unfinished building): ") and t.traced("Old Hut (112 away)"),
    "Ada is told about the old site")
t.ok(not t.traced("Far Hut ("), "a site in a town out of range is never offered")
t.eq(count("setNeedGOAP Ada", from), 1, "she is woken once")
from = #mock.effects + 1
mock.run(24, 2)
t.eq(count("setNeedGOAP Ada", from), 0, "and not again for the same site")
-- finished: forgotten; then dismantled back to a site: told again
old.complete = true
mock.run(12, 2)
old.complete = false
from = #mock.effects + 1
mock.run(12, 2)
t.eq(count("setNeedGOAP Ada", from), 1, "a site finished and back again is told about again")
-- no Engineer at all: nothing is looked into
ada.jobs = {}
old.complete = true
mock.run(12, 2)
old.complete = false
from = #mock.effects + 1
mock.run(24, 2)
t.eq(count("setNeedGOAP", from), 0, "with no Engineer nobody is woken")

t.done()
