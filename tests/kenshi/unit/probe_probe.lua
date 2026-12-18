-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- probe.lua on a game whose Lua has io (the original game): Developer mode runs TownBuilder_probe.lua every couple of seconds, writes
-- what it prints to TownBuilder_probe_out.log and renames it to .done; compile and runtime errors are reported; it does nothing while
-- Developer mode is off.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root, { settings = "MENU_KEY=66\nDEV_MODE=true\n" })
local mock = w.mock
w.load()
local config = require("townbuilder.shared.config")
t.eq(config.DEV_MODE, true, "the saved settings turn Developer mode on")

local PROBE, OUT = "TownBuilder_probe.lua", "TownBuilder_probe_out.log"

local function write(name, text)
    local f = assert(io.open(name, "w"))
    f:write(text)
    f:close()
end
local function read(name)
    local f = io.open(name, "r")
    if not f then return nil end
    local all = f:read("*a")
    f:close()
    return all
end
local function exists(name) return read(name) ~= nil end
-- one tick, far enough after the last check that the probe looks again
local function tick(mainBar)
    mock.advance(2)
    mock.fire("MainBarGUI::_NV_update", mainBar or {})
end
-- run a probe and return only the output it added
local function probe(source, mainBar)
    write(PROBE, source)
    local before = read(OUT) or ""
    tick(mainBar)
    return (read(OUT) or ""):sub(#before + 1)
end

-- no probe file: hot reload is asked for once, nothing is written
tick()
t.ok(t.traced("dev mode: hot reload requested ok=true; probe watching TownBuilder_probe.lua"), "Developer mode asks for hot reload")
t.ok(not exists(OUT), "no probe file: no output")

-- a probe: print, the modules, the main bar, dump without a member lister, a result
Events.TownBuilder_debugger = { name = "debugger" }
local out = probe([[
print("hi", 1, nil)
print(mainBar.name, d == tb.d, tb.d.name, tb.config.DEV_MODE, tb.ports.developing ~= nil, tb.events ~= nil)
dump(5)
dump({}, 2)
return 42
]], { name = "MainBar" })
t.ok(out:find("=== probe run ", 1, true) ~= nil, "a run is headed")
t.ok(out:find("hi\t1\tnil\n", 1, true) ~= nil, "print() goes to the output file, tab-separated")
t.ok(out:find("MainBar\ttrue\tdebugger\ttrue\ttrue\ttrue\n", 1, true) ~= nil, "the probe sees the main bar, the debugger and the modules")
t.ok(out:find("\n5\n", 1, true) ~= nil, "dump of a plain value prints it")
t.ok(out:find("\ntable: ", 1, true) ~= nil, "dump of a table without a member lister prints it once")
t.ok(out:find("=== done -> 42\n", 1, true) ~= nil, "the result is reported")
t.ok(not exists(PROBE) and exists(PROBE .. ".done"), "the probe file is renamed to .done")
Events.TownBuilder_debugger = nil

-- within two seconds of the last look: not run
write(PROBE, "print('early')")
mock.advance(1)
mock.fire("MainBarGUI::_NV_update", {})
t.ok(exists(PROBE), "checked at most every two seconds")
os.remove(PROBE)

-- no result
out = probe("local x = 1")
t.ok(out:find("=== done\n", 1, true) ~= nil and not out:find("->", 1, true), "no result: just done")

-- a compile error
out = probe("this is not lua")
t.ok(out:find("COMPILE ERROR: ", 1, true) ~= nil, "a compile error is reported")
t.ok(not out:find("=== done", 1, true), "and nothing runs")

-- a runtime error, with a traceback
out = probe("error('kaboom')")
t.ok(out:find("RUNTIME ERROR: ", 1, true) ~= nil and out:find("kaboom", 1, true) ~= nil, "a runtime error is reported")
t.ok(out:find("stack traceback", 1, true) ~= nil, "with a traceback")

-- a runtime error where the game has no debug library: just the message
local realDebug = debug
write(PROBE, "error('nodebug')")
mock.advance(2)
debug = nil
mock.fire("MainBarGUI::_NV_update", {})
debug = realDebug
out = read(OUT)
t.ok(out:find("RUNTIME ERROR: [^\n]*nodebug\n") ~= nil, "no debug library: the message")
t.ok(not out:find("nodebug\nstack traceback", 1, true), "and no traceback")

-- the file cannot be renamed: it is removed instead, so it does not run again
os.remove(PROBE .. ".done")
local realRename = os.rename
os.rename = function() return nil, "denied" end
out = probe("print('removed')")
os.rename = realRename
t.ok(out:find("removed\n", 1, true) ~= nil, "a probe that cannot be renamed still runs")
t.ok(not exists(PROBE) and not exists(PROBE .. ".done"), "and is removed")

-- plain Lua 5.2 (no setfenv): the environment goes to load
local realSetfenv = setfenv
setfenv = nil
out = probe("print('via load', tb ~= nil)")
setfenv = realSetfenv
t.ok(out:find("via load\ttrue\n", 1, true) ~= nil, "without setfenv the probe still gets its environment")

-- Developer mode off (the F8 switch): the probe waits
config.DEV_MODE = false
write(PROBE, "print('off')")
tick()
tick()
t.ok(exists(PROBE), "Developer mode off: the probe is not run")
t.ok(not read(OUT):find("off\n", 1, true), "and writes nothing")
config.DEV_MODE = true
out = probe("print('on again')")
t.ok(out:find("on again\n", 1, true) ~= nil, "switched back on: it runs without a restart")

t.done()
