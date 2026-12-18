-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- probe.lua and for_developing.lua on a game whose Lua cannot write files or load code (MeitouClient): the game hands over the probe
-- (townbuilder.takeProbe), takes the output (townbuilder.appendProbeOut), compiles (townbuilder.compile) and lists an object's members
-- (rt.members) for dump(). Also: a hot reload that fails, and an internal module that fails to load.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root, { settings = "MENU_KEY=66\nDEV_MODE=true\n" })
local mock = w.mock

local queue, output, compiled = {}, {}, 0
townbuilder = {
    takeProbe = function() return table.remove(queue, 1) end,
    appendProbeOut = function(text) output[#output + 1] = text end,
    compile = function(source, env)
        compiled = compiled + 1
        local chunk, err = loadstring(source, "probe")
        if chunk then setfenv(chunk, env) end
        return chunk, err
    end,
    notAFunction = 1,
}
rt = { members = function(object) return rawget(object, "_members") or {} end }
KenshiLua.enableHotReload = function() error("no reload here") end
package.preload["townbuilder.infrastructure.debugger"] = function() error("debugger broke") end
w.load()

local developing = require("townbuilder.ports.for_developing")
t.eq(developing.takeProbe, townbuilder.takeProbe, "takeProbe comes from the game")
t.eq(developing.appendProbeOut, townbuilder.appendProbeOut, "appendProbeOut comes from the game")
t.eq(developing.compile, townbuilder.compile, "compile comes from the game")
t.eq(developing.members, rt.members, "members comes from rt")
t.ok(developing.records ~= nil, "install hands probes the record maker")
t.ok(t.traced("FAILED to load module 'debugger': "), "an internal module that fails is reported")
t.ok(t.traced("debugger broke"), "with its error")

local function tick()
    mock.advance(2)
    mock.fire("MainBarGUI::_NV_update", {})
end
local function joined() return table.concat(output, "\n") end

-- nothing to take: nothing written
tick()
t.ok(t.traced("dev mode: hot reload requested ok=false err="), "a failed hot reload request is logged")
t.ok(t.traced("no reload here"), "with its error")
t.eq(#output, 0, "no probe: no output")

-- a probe through the game's own functions, with dump() over members
queue[1] = [[
local obj = setmetatable({
    _members = { "name : string", "count", "method()", "child", "oops" },
    name = "N", count = 3,
    child = { _members = { "leaf", "deep" }, leaf = "L", deep = { _members = { "x" }, x = 1 } },
}, { __index = function() error("unreadable") end })
dump(obj, 2)
dump(obj)
print(tb.records ~= nil)
]]
tick()
local out = joined()
t.eq(compiled, 1, "the game compiles the probe")
t.ok(out:find("=== probe run ", 1, true) ~= nil, "the run goes to the game's output")
t.ok(out:find("\n  name = N\n", 1, true) ~= nil, "dump lists a member by its name (the type after it is dropped)")
t.ok(out:find("\n  count = 3\n", 1, true) ~= nil, "a number member")
t.ok(not out:find("method", 1, true), "methods are skipped")
t.ok(out:find("\n  child =\n    table: ", 1, true) ~= nil, "a table member is dumped nested")
t.ok(out:find("\n      leaf = L\n", 1, true) ~= nil, "one level down")
t.ok(out:find("\n      deep =\n        table: ", 1, true) ~= nil, "the last level is printed, not opened")
t.ok(not out:find("x = 1", 1, true), "nothing past the depth")
t.ok(out:find("\n  oops = ERR ", 1, true) ~= nil and out:find("unreadable", 1, true) ~= nil,
    "a member that errors when read shows the error")
t.ok(out:find("\ntrue\n=== done", 1, true) ~= nil, "probes see the record maker")
local _, tops = out:gsub("\ntable: ", "")
local _, names = out:gsub("name = N", "")
t.eq(tops, 2, "each dump prints its object")
t.eq(names, 1, "dump without a depth does not list members")

-- a compile error the game reports
output = {}
queue[1] = "not lua at all"
tick()
t.ok(joined():find("COMPILE ERROR: ", 1, true) ~= nil, "the game's compile error is reported")

-- the game's output function failing does not break the probe
output = {}
townbuilder.appendProbeOut = function() error("disk full") end
developing.appendProbeOut = townbuilder.appendProbeOut
queue[1] = "return 1"
t.ok(pcall(tick), "an output function that fails is contained")
t.eq(#queue, 0, "and the probe was taken")

t.done()
