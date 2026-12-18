-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The outpost fix (internal/outpost.lua): a building placed inside a town is moved into it and the temporary outpost the game made
-- for it is destroyed. Above all: its guards. A real town, an NPC town, a town of yours with other buildings, an outpost we can't
-- show is ours, or one a building failed to leave, must NEVER be destroyed.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock
w.load()
local config = require("townbuilder.shared.config")
local you, bast = w.you, w.bast
local townList = mock.townList

local function alive(town)
    for _, each in ipairs(mock.towns) do
        if each == town then return true end
    end
    return false
end

local function destroyedSince(from)
    return t.effect(mock, "destroy town", from)
end

-- One click placement at x, z, as the game does it: the native plugin forces the placement, the player confirms, the game makes a
-- temporary outpost (opts.outpost: its name, opts.noTown: none is made) and the building(s) load in it (opts.buildings: names, or
-- builders given the outpost that return a building). opts.before(buildings, outpost) runs between the load and the fix.
local seq = 0
local function place(x, z, opts)
    opts = opts or {}
    seq = seq + 1
    mock.advance(20) -- well after the last placement
    local from = #mock.effects + 1
    local ghost = mock.preview(x, z, "Ghost" .. seq)
    mock.fire("TownBuilder_ForcedPlacement", ghost)
    mock.fire("PreviewBuilding::_NV_placeFinalPreviewBuilding", ghost)
    mock.fire("BuildModeWindow::confirm", {}, {})
    mock.advance(0.5)
    local outpost = opts.existing
    if not opts.existing then
        outpost = mock.town(opts.outpost or "Your Outpost", you, x, z, 400, { outpost = true })
        mock.fire("Town::_CONSTRUCTOR", outpost, { getName = function() return outpost.name end }, nil)
    end
    local list = {}
    for i, spec in ipairs(opts.buildings or { "Shack" .. seq }) do
        local b
        if type(spec) == "function" then
            b = spec(outpost, x, z)
        else
            b = mock.building(spec, "shack-record", you, outpost, x, z)
        end
        list[i] = b
        mock.fire("Building::_NV_setFaction", b, you, nil)
        mock.fire("Building::_NV_onBuildingLoaded", b)
    end
    if opts.before then opts.before(list, outpost) end
    mock.run(3)
    return outpost, list, from
end

-- ------------------------------------------------------------------ the fix itself
local outpost, list, from = place(1010, 1010)
t.ok(t.effect(mock, "changeTown Shack1 Your Outpost -> Bast", from), "the building moves into Bast")
t.ok(t.effect(mock, "moveBuildingsTo Your Outpost -> Bast", from), "its visuals are handed to Bast")
t.ok(t.effect(mock, "setPlayerBuildings Bast", from), "Bast learns you have buildings there")
t.ok(t.effect(mock, "destroy town Your Outpost", from), "the temporary outpost is destroyed")
t.ok(not alive(outpost) and alive(bast), "the outpost is gone; Bast stays")
t.ok(t.effect(mock, "message: Town Builder: building added to Bast (no outpost created)", from), "the player is told")

-- two ghosts confirmed together: one outpost, both moved, "2 buildings" said
outpost, list, from = place(1020, 1020, { buildings = { "Hut A", "Hut B" } })
t.ok(t.effect(mock, "changeTown Hut A Your Outpost -> Bast", from) and t.effect(mock, "changeTown Hut B Your Outpost -> Bast", from),
    "both buildings of one confirm move")
t.ok(t.effect(mock, "message: Town Builder: 2 buildings added to Bast", from), "and the message counts them")

-- no notices: moved and destroyed, nothing said
config.SHOW_TOWN_NOTICE = false
outpost, list, from = place(1030, 1030)
t.ok(destroyedSince(from) and not t.effect(mock, "message:", from), "notices off: fixed without a message")
config.SHOW_TOWN_NOTICE = true

-- visuals off: the outpost's manager is not handed over
config.MOVE_VISUALS = false
outpost, list, from = place(1040, 1040)
t.ok(destroyedSince(from) and not t.effect(mock, "moveBuildingsTo", from), "MOVE_VISUALS off: no visuals moved")
config.MOVE_VISUALS = true

-- a building of a real town loading just after a placement, but far from it: not ours, never touched
outpost, list, from = place(1050, 1050, { buildings = { "Shack-near", function()
    return mock.building("Far Tower", "tower-record", w.nobles, w.stack, 20000, 20000)
end } })
t.ok(t.traced("ignoring loaded building Far Tower"), "a building far from the placement is ignored")
t.ok(not t.effect(mock, "changeTown Far Tower", from), "and never moved")
t.ok(alive(w.stack), "its town is never touched")

-- ------------------------------------------------------------------ guards: never destroy a real town
-- 1. the building stands in a real NPC town (not an outpost): nothing is done at all
outpost, list, from = place(1060, 1060, { existing = bast, buildings = { function(_, x, z)
    -- the game made no outpost here, but a Town was constructed (e.g. something else) just now
    mock.fire("Town::_CONSTRUCTOR", {}, { getName = function() return "Something" end }, nil)
    return mock.building("Shed", "shed-record", you, bast, x, z)
end } })
t.ok(t.traced("fix: building not in an outpost, skipping"), "a building in a real town: skipped")
t.ok(not destroyedSince(from) and alive(bast), "Bast is never destroyed")
t.ok(not t.effect(mock, "changeTown Shed", from), "and the building is not moved")

-- 2. no Town was constructed for this placement: the building landed in a town of yours that already has other buildings.
-- It is not taken for the new one.
local fort = mock.town("Fort Ada", you, 1500, 1500, 300, { outpost = true })
mock.building("Fort Wall", "wall-record", you, fort, 1500, 1500)
outpost, list, from = place(1500, 1500, { existing = fort })
t.ok(alive(fort) and not destroyedSince(from), "your own outpost with other buildings is never destroyed")
t.ok(not t.effect(mock, "changeTown", from), "and nothing is moved out of it")
t.eq(#require("townbuilder.infrastructure.state").pendingBuildings, 0, "the building was never pending")

-- 3. the town found for the building is the very town it stands in (the game reports it as a real town): NOT touched
local saved = townList.getNearestWithinItsRadius
local home = mock.town("Hometown", you, 2500, 2500, 400, { outpost = true })
townList.getNearestWithinItsRadius = function() return home end
outpost, list, from = place(2500, 2500, { existing = home, buildings = { function(_, x, z)
    mock.fire("Town::_CONSTRUCTOR", {}, { getName = function() return "Hometown" end }, nil)
    return mock.building("Home Hut", "hut-record", you, home, x, z)
end } })
townList.getNearestWithinItsRadius = saved
t.ok(t.traced("fix: building is already in 'Hometown' (a real town) - nothing to fix, NOT touching it"),
    "the building's own town as the real town: nothing to fix")
t.ok(alive(home) and not destroyedSince(from), "and it is not destroyed")

-- 4. an outpost not named "Your Outpost", and the building no longer where we placed it: can't show it is ours, so kept
outpost, list, from = place(1100, 1100, { outpost = "Nameless Outpost", before = function(buildings)
    buildings[1].x, buildings[1].z = 1400, 1100 -- 300 away from the placement, still in Bast
end })
t.ok(t.effect(mock, "changeTown Shack" .. seq .. " Nameless Outpost -> Bast", from), "the building still moves into Bast")
t.ok(t.traced("fix: NOT destroying 'Nameless Outpost' - can't confirm it is the outpost we just created"),
    "but an outpost we can't confirm is ours is kept")
t.ok(alive(outpost) and not destroyedSince(from), "and is not destroyed")
-- the same name with the building where we placed it: confirmed by position, destroyed
outpost, list, from = place(1110, 1110, { outpost = "Nameless Outpost" })
t.ok(not alive(outpost) and t.effect(mock, "destroy town Nameless Outpost", from), "confirmed by position: destroyed")

-- 5. a building that fails to move, in a batch: the outpost would be orphaned, so kept; a building already elsewhere is left
outpost, list, from = place(1120, 1120, { buildings = { "Good Hut", function(_, x, z)
    return mock.building("Bast Hut", "hut-record", you, bast, x, z)
end, function(o, x, z)
    local b = mock.building("Stuck Hut", "hut-record", you, o, x, z)
    b._changeTown = function() error("can't move") end
    return b
end } })
t.ok(t.traced("fix: Bast Hut is already in Bast"), "a building already in another town is left there")
t.ok(t.traced("fix: move failed for a building:"), "a failed move is logged")
t.ok(t.traced("fix: moved=1 failed=1"), "one moved, one failed")
t.ok(t.traced("fix: NOT destroying 'Your Outpost' - 1 building(s) failed to move"), "so the outpost is kept")
t.ok(alive(outpost) and not destroyedSince(from), "and not destroyed")

-- 6. DESTROY_OUTPOST off: moved, never destroyed
config.DESTROY_OUTPOST = false
outpost, list, from = place(1130, 1130)
config.DESTROY_OUTPOST = true
t.ok(t.effect(mock, "changeTown Shack" .. seq .. " Your Outpost -> Bast", from), "DESTROY_OUTPOST off: the building moves")
t.ok(alive(outpost) and not destroyedSince(from), "but the outpost is kept")

-- 7. no real town anywhere near: kept as a normal outpost
outpost, list, from = place(40000, 40000)
t.ok(t.effect(mock, "message: Town Builder: no town to join here - kept as a normal outpost", from), "no town: the player is told")
t.ok(alive(outpost) and not destroyedSince(from) and not t.effect(mock, "changeTown", from), "and nothing is moved or destroyed")

-- 8. the town found can't be used as a Town
local odd = mock.town("Odd Town", w.traders, 30000, 30000, 800)
odd.isTown = function() return nil end
outpost, list, from = place(30010, 30010)
t.ok(t.effect(mock, "message: Town Builder: Odd Town can't take buildings - kept as a normal outpost", from),
    "a town that can't take buildings: the player is told")
t.ok(alive(outpost) and alive(odd) and not destroyedSince(from), "neither town is destroyed")

-- 9. "Your Outpost" that already holds another building of yours (the game put the new one into an outpost you had): the new
-- building moves, but the outpost and the other building stay, and its visuals are not handed over (that would take the other's too)
outpost, list, from = place(1140, 1140, { before = function(_, into)
    mock.building("Old Farm", "farm-record", you, into, 1300, 1300)
end })
t.ok(t.effect(mock, "changeTown Shack" .. seq .. " Your Outpost -> Bast", from), "an outpost with another building: the new one moves")
t.ok(alive(outpost) and not destroyedSince(from), "but the outpost is not destroyed")
t.ok(not t.effect(mock, "moveBuildingsTo", from), "and its buildings manager is not handed to Bast")
t.ok(t.traced("1 other building(s) in it"), "the reason is logged")

-- 10. the outpost's buildings can't be read: kept, as it can't be shown to be empty
outpost, list, from = place(1150, 1150, { before = function(_, into)
    into.getBuildingsManager = function() error("no manager") end
end })
t.ok(alive(outpost) and not destroyedSince(from), "an outpost whose buildings can't be read is not destroyed")
t.ok(t.traced("can't read its buildings"), "the reason is logged")

-- ------------------------------------------------------------------ "Nowhere" is not a town
local nowhere = mock.town("Nowhere", w.traders, 45000, 45000, 3000)
local oasis = mock.town("Oasis", w.traders, 47000, 45000, 500)
local savedNearest = townList.getNearest
local function answers(...)
    local queue = { ... }
    local asked = 0
    townList.getNearest = function()
        asked = asked + 1
        local a = queue[math.min(asked, #queue)]
        if a == "error" then error("getNearest broke") end
        if a == "none" then return nil end
        return a
    end
end
-- Nowhere, then Oasis: the building joins Oasis
answers(nowhere, oasis)
outpost, list, from = place(45000, 45000)
t.ok(t.traced("fix: skipping name=Nowhere"), "Nowhere is skipped")
t.ok(t.effect(mock, "changeTown Shack" .. seq .. " Your Outpost -> Oasis", from), "the next nearest real town takes it")
t.ok(alive(nowhere) and alive(oasis) and not alive(outpost), "only the temporary outpost is destroyed")
-- Nowhere, then nothing: kept
answers(nowhere, "none")
outpost, list, from = place(45010, 45010)
t.ok(t.traced("fix: getNearest failed: nil"), "no next town")
t.ok(alive(outpost) and alive(nowhere) and not destroyedSince(from), "kept, nothing destroyed")
-- getNearest raises: kept
answers("error")
outpost, list, from = place(45020, 45020)
t.ok(t.traced("fix: getNearest failed: ") and t.traced("getNearest broke"), "a failing getNearest is logged")
t.ok(alive(outpost) and not destroyedSince(from), "kept, nothing destroyed")
-- Nowhere all the way: gives up after 8 tries
answers(nowhere)
outpost, list, from = place(45030, 45030)
t.ok(t.effect(mock, "message: Town Builder: no town to join here", from), "only Nowhere around: no town")
t.ok(alive(outpost) and alive(nowhere) and not destroyedSince(from), "kept, nothing destroyed")
townList.getNearest = savedNearest

-- ------------------------------------------------------------------ the hooks' error paths
-- the building can't be read at the fix: the fix fails as a whole, nothing destroyed, and the confirm is used up
outpost, list, from = place(1140, 1140, { before = function(buildings)
    buildings[1].getTown = function() error("freed building") end
end })
t.ok(t.traced("fix error: ") and t.traced("freed building"), "a fix that raises is logged")
t.ok(alive(outpost) and alive(bast) and not destroyedSince(from), "and destroys nothing")
t.eq(#require("townbuilder.infrastructure.state").placements, 0, "the confirm is used up")

-- a building whose name can't be read as it loads, and a faction that can't be read: logged, nothing else
outpost, list, from = place(1150, 1150, { buildings = { function(o, x, z)
    local b = mock.building("Unreadable", "x-record", you, o, x, z)
    b.getName = function() error("no name") end
    mock.fire("Building::_NV_setFaction", b, { getName = function() error("no faction") end }, nil)
    return b
end } })
t.ok(t.traced("setFaction report error: "), "a faction that can't be read is logged")
t.ok(t.traced("onBuildingLoaded report error: "), "a loaded building that can't be read is logged")
t.ok(alive(outpost) and not destroyedSince(from), "and it is not fixed")

-- long after any placement, nothing is logged or touched
mock.advance(60)
from = #mock.effects + 1
local late = mock.building("Late Hut", "hut-record", you, bast, 1010, 1010)
mock.fire("Building::_NV_setFaction", late, you, nil)
mock.fire("Building::_NV_onBuildingLoaded", late)
mock.fire("Town::_CONSTRUCTOR", {}, { getName = function() return "X" end }, nil)
mock.run(3)
t.ok(not t.traced("new building setFaction: Late Hut"), "a building long after a placement is not reported")
t.ok(not t.effect(mock, "changeTown", from) and not destroyedSince(from), "nor touched")

t.done()
