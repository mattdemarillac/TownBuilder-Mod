-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- infrastructure/records.lua: game-data records from Lua specs (made, reused and updated, registered by hand when createNewData does
-- not), and the native plugin's dialogue objects.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

local records = require("townbuilder.infrastructure.records")
local gamedata = getGameWorld().gamedata
local realCreate, realGet, realAdd = gamedata.createNewData, gamedata.getData, gamedata.addNewData

-- ------------------------------------------------------------------ find
t.eq(records.find("nothing", 1), nil, "find: no such record")
local realWorld = getGameWorld
getGameWorld = function() error("no world yet") end
t.eq(records.find("x", 1), nil, "find: the container cannot be read, nil")
getGameWorld = realWorld

-- ------------------------------------------------------------------ make: a new record, every kind of value
local spec = { type = 31, sid = "rec-a", name = "A", bools = { on = true, off = false }, ints = { n = 3.7 },
    floats = { f = 2 }, strings = { s = "x" }, lists = { { "lines", "child-1" }, { "squad", "sq", 2, 100, 0 } } }
local gd = records.make(spec)
t.ok(gd ~= nil, "make: a record")
t.eq(gd.bdata.on, true, "make: a bool")
t.eq(gd.bdata.off, false, "make: a false bool stays a bool")
t.eq(gd.idata.n, 3, "make: an int is floored")
t.eq(gd.fdata.f, 2.0, "make: a float goes straight into fdata")
t.eq(gd.sdata.s, "x", "make: a string")
t.ok(gd:findInList("lines", "child-1") and gd:findInList("squad", "sq"), "make: the list entries")
t.ok(t.effect(mock, "createNewData 31 rec-a"), "make: createNewData was called")
t.ok(t.traced("rec-a; values not stored: none"), "make: every value read back")

-- ------------------------------------------------------------------ make: an existing record is reused and brought up to date
gd.idata.f = 2 -- an earlier build stored the float as an int
local from = #mock.effects + 1
local spec2 = { type = 31, sid = "rec-a", name = "A", floats = { f = 5 },
    lists = { { "lines", "child-1" }, { "lines", "child-2" } } }
local again = records.make(spec2)
t.eq(again, gd, "make again: the same record")
t.ok(not t.effect(mock, "createNewData", from), "make again: nothing created")
t.eq(gd.idata.f, nil, "make again: the int copy of a float is removed")
t.eq(gd.fdata.f, 5.0, "make again: the float is updated")
t.ok(gd:findInList("lines", "child-2"), "make again: the new list entry is added")
t.ok(t.traced("rec-a already exists, reusing it (1 list entries added)"), "make again: one entry added")
-- a spec with no floats and no lists
t.eq(records.make({ type = 31, sid = "rec-a", name = "A" }), gd, "make again: a bare spec reuses it too")

-- ------------------------------------------------------------------ make: failures
gamedata.createNewData = function() error("engine says no") end
local made, why = records.make({ type = 31, sid = "rec-b", name = "B" })
t.eq(made, nil, "createNewData raises: nil")
t.ok(why:find("createNewData failed for rec-b", 1, true) and why:find("engine says no", 1, true), "createNewData raises: the reason")
gamedata.createNewData = function() return nil end
made, why = records.make({ type = 31, sid = "rec-b", name = "B" })
t.ok(made == nil and why:find("createNewData failed for rec-b: nil", 1, true), "createNewData returns nil: the reason")

-- filling fails: a record without add()
gamedata.createNewData = function(_, ty, sid) local r = realCreate(_, ty, sid, "C"); r.add = nil; return r end
made, why = records.make({ type = 31, sid = "rec-c", name = "C", ints = { n = 1 } })
t.ok(made == nil and why:find("filling rec-c failed", 1, true), "filling fails: nil and the reason")

-- values that do not stick are reported
gamedata.createNewData = function(_, ty, sid, name)
    local r = realCreate(_, ty, sid, name)
    r.add = function() end
    r.addString = function() end
    r.addToList = function() end
    return r
end
made = records.make({ type = 31, sid = "rec-d", name = "D", bools = { b = true }, ints = { i = 1 }, strings = { s = "s" },
    lists = { { "lines", "x" } } })
t.ok(made ~= nil, "values not stored: still a record")
t.ok(t.traced("rec-d; values not stored: b, i, s, lines->x"), "values not stored: each is named")

-- createNewData does not register the record: addNewData does
gamedata.createNewData = function(_, ty, sid, name)
    local r = realCreate(_, ty, sid, name)
    mock.records[sid] = nil
    return r
end
made = records.make({ type = 31, sid = "rec-e", name = "E" })
t.ok(made ~= nil and mock.records["rec-e"] == made, "not registered: addNewData registers it")
t.ok(t.traced("rec-e not found after createNewData, registering with addNewData"), "not registered: traced")
-- ...and when addNewData does not either
gamedata.addNewData = function() end
made, why = records.make({ type = 31, sid = "rec-f", name = "F" })
t.ok(made == nil and why:find("rec-f was created but cannot be found again", 1, true), "never registered: nil and the reason")
gamedata.createNewData, gamedata.addNewData = realCreate, realAdd

-- ------------------------------------------------------------------ dialogue objects
local a = records.make({ type = 19, sid = "line-a", name = "a" })
local b = records.make({ type = 19, sid = "line-b", name = "b" })
local root1 = records.make({ type = 18, sid = "dlg-root", name = "root" })

t.eq(select(1, records.dialogueReady({ root1 }, { root1, a, b })), false, "dialogueReady: no objects yet")
t.ok(t.traced("dialogueReady: no object for dlg-root"), "dialogueReady: the missing object is traced")

local okMade = records.makeDialogue({ root1, a, b }, false)
t.eq(okMade, true, "makeDialogue: made")
t.ok(t.effect(mock, "createDialogue line-a") and t.effect(mock, "createDialogue dlg-root"), "makeDialogue: one object per record")
t.eq(records.dialogueReady({ root1 }, { root1, a, b }), true, "dialogueReady: objects exist and the root is linked")

-- existing objects are kept unless forced
from = #mock.effects + 1
records.makeDialogue({ a }, false)
t.ok(not t.effect(mock, "createDialogue", from), "makeDialogue: an existing object is reused")
records.makeDialogue({ a }, true)
t.ok(t.effect(mock, "createDialogue line-a", from), "makeDialogue force: made again")

-- a root whose children are not linked
local lonely = records.make({ type = 18, sid = "dlg-lonely", name = "lonely" })
TownBuilder_createDialogue(lonely)
local okR, whyR = records.dialogueReady({ lonely }, { lonely })
t.ok(okR == false and whyR:find("dlg-lonely has no children linked", 1, true), "dialogueReady: an unlinked root")

-- createDialogue fails
local realCreateDialogue, realGetDialogue = TownBuilder_createDialogue, TownBuilder_getDialogue
TownBuilder_createDialogue = function() error("native crash") end
local okD, whyD = records.makeDialogue({ records.make({ type = 19, sid = "line-z", name = "z" }) }, false)
t.ok(okD == false and whyD:find("TownBuilder_createDialogue failed for line-z", 1, true), "makeDialogue: createDialogue raises")
TownBuilder_createDialogue = function() return nil end
okD, whyD = records.makeDialogue({ a }, true)
t.ok(okD == false and whyD:find("failed for line-a: nil", 1, true), "makeDialogue: createDialogue returns nil")

-- setupChildren raising is logged, not fatal
TownBuilder_createDialogue = function(gd2) return { getStringID = function() return gd2.stringID end,
    setupChildren = function() error("no children") end } end
t.eq(records.makeDialogue({ a }, true), true, "makeDialogue: setupChildren failing is not fatal")
t.ok(t.traced("setupChildren(line-a) -> ok=false"), "makeDialogue: setupChildren failure traced")

-- the native plugin is missing
TownBuilder_createDialogue, TownBuilder_getDialogue = nil, nil
okD, whyD = records.makeDialogue({ a }, true)
t.ok(okD == false and whyD:find("TownBuilder_createDialogue is missing", 1, true), "makeDialogue: no native plugin")
okD, whyD = records.dialogueReady({ a }, { a })
t.ok(okD == false and whyD == "TownBuilder_getDialogue is missing", "dialogueReady: no native plugin")
TownBuilder_createDialogue, TownBuilder_getDialogue = realCreateDialogue, realGetDialogue
gamedata.getData = realGet

t.done()
