-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- debugger.lua (the probe's `d`): describe, fields/methods, inspect, find, watches, snapshots and taps, all written to
-- TownBuilder_probe_out.log.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

local config = require("townbuilder.shared.config")
local OUT = "TownBuilder_probe_out.log"

-- the callback docs the tap reads; the real path is outside the test folder, so io.open is pointed at a local copy
local DOCS = "../../workshop/content/233860/3817000612/docs/CallbacksReference.md"
local docs = io.open("CallbacksReference.md", "w")
docs:write([[
# Callbacks
#### `Test::override`
An **Override** callback.
- **Lua Signature**: `function(self, amount, default)`
#### `Test::observer`
- **Lua Signature**: `function(who)`
#### `Test::bare`
No signature here.
]])
docs:close()
local realOpen = io.open
io.open = function(path, mode)
    if path == DOCS then return realOpen("CallbacksReference.md", mode) end
    return realOpen(path, mode)
end

local D = require("townbuilder.infrastructure.debugger")
t.eq(Events.TownBuilder_debugger, D, "the debugger is shared on Events for the probe")

-- the output since the last call
local function output()
    local f = realOpen(OUT, "r")
    if not f then return "" end
    local all = f:read("*a")
    f:close()
    realOpen(OUT, "w"):close()
    return all
end
local function has(text, all) return all:find(text, 1, true) ~= nil end

-- a game object: userdata with KenshiLua-style metatable (getters, isa, methods)
local function object(name, fields, opts)
    opts = opts or {}
    local u = newproxy(true)
    local mt = getmetatable(u)
    local getters = {}
    for k in pairs(fields) do getters[k] = true end
    if opts.broken then getters.broken = true end
    mt.__getters = getters
    mt.__name = opts.typeName
    mt.__isa = opts.isa
    mt.__index = function(_, k)
        if k == "broken" then error("cannot read") end
        if k == "getName" then return mt.getName end
        return fields[k]
    end
    mt.__len = opts.len and function() return opts.len end or nil
    mt.getName = function() return name end
    mt.doThing = function() end
    mt._NV_hidden = function() end
    mt.notAFunction = 5
    return u, fields
end

-- ------------------------------------------------------------------ describe
t.eq(D.describe(nil), "nil", "describe nil")
t.eq(D.describe("hi"), '"hi"', "describe a string is quoted")
t.eq(D.describe(42), "42", "describe a whole number")
t.eq(D.describe(1.23456), "1.235", "describe a fraction")
t.eq(D.describe(1e20), "1e+20", "describe a huge number")
t.eq(D.describe(true), "true", "describe a boolean")
t.ok(D.describe(print):find("^function"), "describe a function")
t.eq(D.describe({ x = 1.4, z = 2.6 }), "(1, 0, 3)", "describe a position (y defaults to 0)")
t.eq(D.describe({ x = 1, y = 2, z = 3 }), "(1, 2, 3)", "describe a position")
t.eq(D.describe({ 1, 2, a = 3 }), "{3 entries}", "describe a table counts entries")
local town = object("Hub", { size = 3 }, { len = 4 })
local d = D.describe(town)
t.ok(d:find("^userdata") and has('"Hub"', d) and has("len 4", d), "describe a userdata: its name and length (" .. d .. ")")
local named = object("ignored", { name = "Field name" })
t.ok(has('"Field name"', D.describe(named)), "describe a userdata prefers its name field")
local bare = newproxy(false)
t.eq(D.describe(bare), tostring(bare), "describe a bare userdata is just its type")

-- ------------------------------------------------------------------ fields / methods
local f = D.fields({ b = 1, a = 2 })
t.eq(table.concat(f, ","), "a,b", "fields of a plain table, sorted")
t.eq(table.concat(D.fields(town), ","), "size", "fields of an object come from its getters")
t.eq(#D.fields(setmetatable({}, {})), 0, "a table with a metatable but no getters has no fields")
t.eq(#D.fields(5), 0, "a number has no fields")
t.eq(table.concat(D.methods(town), ","), "doThing,getName", "methods: functions only, no __ or _NV_ ones")
t.eq(#D.methods({}), 0, "a plain table has no methods")

-- ------------------------------------------------------------------ out
D.out("hello")
t.eq(output(), "hello\n", "out appends a line to the probe output")

-- ------------------------------------------------------------------ inspect
output()
D.inspect(7)
t.eq(output(), "7\n", "inspect a plain value prints it")

local child = object("Child", { hp = 10 }, { typeName = "Character" })
local parent, pf = object("Parent", { child = child, label = "<raw>", broken = nil }, { typeName = "Town", isa = { Base = true, Alpha = true }, broken = true })
pf.self = parent
getmetatable(parent).__getters.self = true
D.inspect(parent, { depth = 1 })
local all = output()
t.ok(has("[Town] userdata", all), "inspect: the type name heads it")
t.ok(has("isa: Alpha, Base", all), "inspect: the parent types, sorted")
t.ok(has(".broken = <error: ", all), "inspect: a field that fails to read shows the error")
t.ok(has('.label = <raw>', all), "inspect: a value starting with < is printed raw")
t.ok(has("    [Character] userdata", all) and has("      .hp = 10", all), "inspect: depth 1 goes into the child")
t.ok(has("    (seen)", all), "inspect: an object already shown is not shown again")
t.ok(has("  methods: doThing getName", all), "inspect: methods listed at the top level")

D.inspect({ a = 1 }, { methods = false })
all = output()
t.ok(has("[table] {1 entries}", all) and has(".a = 1", all) and not has("methods:", all),
    "inspect a plain table, methods off")

-- ------------------------------------------------------------------ find
D.find(parent, "HP")
all = output()
t.ok(has("find 'HP' from userdata", all) and has("depth 3", all), "find: header with the default depth")
t.ok(has("  root.child.hp = 10", all), "find: matches a key deep in the graph")
t.ok(has("find done: 1 hits, 2 objects", all), "find: the self-reference is visited once (" .. all .. ")")
D.find(parent, "raw", 0)
all = output()
t.ok(has("root.label = <raw>", all) or has('root.label = "<raw>"', all), "find: matches a value (" .. all .. ")")
t.ok(has("find done: 1 hits, 1 objects", all), "find: depth 0 stays at the root")
-- the hit cap: 70 matching fields stop at 60
local many = {}
for i = 1, 70 do many["key" .. i] = object("k", { key = i }) end
local wide = object("Wide", many)
D.find(wide, "key", 1)
all = output()
t.ok(has("find done: 100 hits, 31 objects", all), "find: no deeper walks after 60 hits (" .. all:match("find done[^\n]*") .. ")")

-- ------------------------------------------------------------------ watches
config.DEV_MODE = false
local value, fail = 1, false
D.watch("v", function()
    if fail then error("watch broke") end
    return value
end)
t.ok(has("watching 'v'", output()), "watch: announced")
mock.clock = 10
mock.fire("MainBarGUI::_NV_update")
t.eq(output(), "", "watch: nothing outside developer mode")
config.DEV_MODE = true
mock.fire("MainBarGUI::_NV_update")
t.ok(has(" WATCH v: 1", output()), "watch: the first value is logged")
mock.clock = 10.5
value = 2
mock.fire("MainBarGUI::_NV_update")
t.eq(output(), "", "watch: not re-evaluated within a second")
mock.clock = 12
mock.fire("MainBarGUI::_NV_update")
t.ok(has(" WATCH v: 1 -> 2", output()), "watch: a change is logged with the old value")
mock.clock = 14
mock.fire("MainBarGUI::_NV_update")
t.eq(output(), "", "watch: an unchanged value is not logged")
fail = true
mock.clock = 16
mock.fire("MainBarGUI::_NV_update")
t.ok(has("2 -> <error: ", output()), "watch: an error is logged as the value")
D.watches()
t.ok(has("watch 'v' = <error: ", output()), "watches: lists each watch's last value")
D.unwatch("v")
D.watches()
t.eq(output(), "", "unwatch: removed")

-- ------------------------------------------------------------------ snapshots
local snapObj, sf = object("S", { hp = 10, name = "S" })
D.snap("s", snapObj)
t.ok(has("snapshot 's' of userdata", output()), "snap: announced")
sf.hp = 4
D.since("s", snapObj)
all = output()
t.ok(has("  .hp: 10 -> 4", all) and has("since 's': 1 fields changed", all), "since: lists the changed field")
D.since("nope", snapObj)
t.ok(has("no snapshot 'nope'", output()), "since: unknown snapshot")

-- ------------------------------------------------------------------ taps
D.tap("Test::override", { max = 2, deep = true })
t.ok(has("tapping Test::override (override: returns its default) args: self, amount, default", output()),
    "tap: an override event, with the documented arguments")
local actor = object("Actor", { hp = 1 })
t.eq(mock.fire("Test::override", actor, 5, "dflt"), "dflt", "tap: an override hands back its default")
all = output()
t.ok(has(" TAP Test::override #1 (self=userdata", all) and has("amount=5, default=\"dflt\")", all),
    "tap: the call is logged with argument names (" .. all .. ")")
t.ok(has("    [userdata] userdata", all) and has(".hp = 1", all), "tap deep: userdata arguments are inspected")
mock.fire("Test::override", 1, 2, 3)
all = output()
t.ok(has("#2", all) and has("TAP Test::override: limit reached, no more output", all), "tap: the limit is announced")
t.eq(mock.fire("Test::override", 1, 2, 3), 3, "tap: past the limit it still returns the default")
t.eq(output(), "", "tap: past the limit nothing is logged")

D.tap("Test::observer", { when = function(who) return who == "me" end })
t.ok(has("tapping Test::observer (observer) args: who", output()), "tap: an observer event")
t.eq(mock.fire("Test::observer", "you"), nil, "tap: an observer returns nothing")
t.eq(output(), "", "tap: the when filter skips a call")
mock.fire("Test::observer", "me", "extra")
t.ok(has('(who="me", arg2="extra")', output()), "tap: unnamed arguments are numbered")

D.tap("Test::bare")
t.ok(has("tapping Test::bare (observer)", output()), "tap: a documented event without a signature")
D.tap("Test::unknown")
t.ok(has("tapping Test::unknown (no docs found)", output()), "tap: an undocumented event")

D.taps()
all = output()
t.ok(has("tap Test::override fired 2/2", all) and has("tap Test::observer fired 1/20", all), "taps: lists counts")

-- tapping again replaces the old tap
local before = mock.handlerCount("Test::observer")
D.tap("Test::observer")
t.eq(mock.handlerCount("Test::observer"), before, "tap again: the old handler is removed")
D.untap("Test::observer")
t.eq(mock.handlerCount("Test::observer"), before - 1, "untap: handler removed")
D.untap("Test::observer") -- no tap: nothing happens
t.eq(mock.handlerCount("Test::observer"), before - 1, "untap twice is harmless")

-- Events.on failing
local realOn = Events.on
Events.on = function() error("no such event") end
D.tap("Test::bad")
Events.on = realOn
t.ok(has("tap failed for Test::bad: ", output()), "tap: a failure to register is logged")

-- a reload removes the old taps
t.ok(mock.handlerCount("Test::override") == 1, "the override tap is live before the reload")
package.loaded["townbuilder.infrastructure.debugger"] = nil
local D2 = require("townbuilder.infrastructure.debugger")
t.eq(mock.handlerCount("Test::override"), 0, "reload: old taps are switched off")
D2.taps()
t.eq(output(), "", "reload: no taps remain")

-- the output file can't be opened: out stays quiet
io.open = function() return nil end
D2.out("lost")
io.open = realOpen
t.eq(output(), "", "out: no file, no error")

t.done()
