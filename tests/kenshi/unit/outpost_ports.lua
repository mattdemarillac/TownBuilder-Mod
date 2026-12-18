-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The ports' plumbing: hooks.lua (crash guard, switch-off after 5 errors, hot-reload replacement, handlers outside a module),
-- for_running (unknown event, a dialogue line that cannot be read), for_placing (a question nobody answers) and state.lua (old
-- placements forgotten after 10 minutes).
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

-- hooks.on before any hooks.module: the handler is filed under "?" and still runs
local hooks = require("townbuilder.ports.internal.hooks")
local early = 0
hooks.on("Test::early", function() early = early + 1 end)
mock.fire("Test::early")
t.eq(early, 1, "a handler registered before any module still runs")
t.ok(type(Events.TownBuilder_registry.byModule["?"]) == "table", "it is remembered under the module '?'")

w.load()

-- ------------------------------------------------------------------ hooks.guard
t.eq(select("#", hooks.guard("ok", function(a, b) return a + b, "x" end, 2, 3)), 2, "a guarded handler's results come back")
t.eq(hooks.guard("ok", function(a, b) return a + b end, 2, 3), 5, "and their values")

-- a failing handler: its error is traced with a traceback, the caller gets nothing; after 5 errors it is switched off
local calls = 0
local function bad()
    calls = calls + 1
    error("boom " .. calls)
end
for i = 1, 5 do
    t.eq(hooks.guard("bad", bad), nil, "a failing handler returns nothing (#" .. i .. ")")
end
t.ok(t.traced("ERROR in bad (#1): "), "the first error is traced")
t.ok(t.traced("boom 1"), "with its message")
t.ok(t.traced("stack traceback"), "and a traceback")
t.ok(t.traced("hook bad DISABLED after 5 errors"), "the fifth error switches it off")
hooks.guard("bad", bad)
t.eq(calls, 5, "a switched-off handler is not called again")

-- a game Lua without the debug library: the error is still reported, without a traceback
local savedDebug = debug
debug = nil
hooks.guard("nodebug", function() error("no debug here") end)
debug = savedDebug
t.ok(t.traced("ERROR in nodebug (#1): "), "an error without the debug library is still traced")

-- a guarded event handler that fails leaves the game's default alone (the event answers nil)
hooks.module("test.failing")
hooks.on("Test::failing", function() error("handler broke") end)
t.eq(mock.fire("Test::failing"), nil, "a failing event handler answers nothing")
t.ok(t.traced("ERROR in Test::failing#"), "and its error is traced under the event's id")

-- ------------------------------------------------------------------ hot reload
local seen = {}
hooks.module("test.reload")
hooks.on("Test::reload", function() seen[#seen + 1] = "first" end)
hooks.on("Test::reload", function() seen[#seen + 1] = "first-b" end)
t.eq(mock.handlerCount("Test::reload"), 2, "a module's two handlers are registered")
-- the module runs again (hot reload): its earlier handlers are removed, the new one replaces them
hooks.module("test.reload")
hooks.on("Test::reload", function() seen[#seen + 1] = "second" end)
t.eq(mock.handlerCount("Test::reload"), 1, "a reload replaces the module's handlers instead of stacking them")
mock.fire("Test::reload")
t.eq(table.concat(seen, ","), "second", "only the reloaded handler runs")
-- another module's handlers are not touched by it
t.eq(mock.handlerCount("Test::early"), 1, "another module's handler survives the reload")

-- ------------------------------------------------------------------ for_running
local running = require("townbuilder.ports.for_running")
t.raises(function() running.on("noSuchEvent", function() end) end, "for_running.on: unknown event noSuchEvent",
    "an unknown event is an error")
running.module("test.running")
local said = {}
running.on("lineSaid", function(sid) said[#said + 1] = sid end)
mock.fire("Dialogue::_doActions", {}, { getStringID = function() return "line-1" end })
mock.fire("Dialogue::_doActions", {}, { getStringID = function() error("freed") end })
t.eq(table.concat(said, ","), "line-1", "a dialogue line that can't be read is skipped, not passed on")

-- ------------------------------------------------------------------ for_placing
local placing = require("townbuilder.ports.for_placing")
t.eq(placing.ask("nobody answers this"), nil, "a question without an answer: nil")
placing.answer("test.fails", function() error("answer broke") end)
t.eq(placing.ask("test.fails"), nil, "an answer that fails: nil")
t.ok(t.traced("ERROR in answer:test.fails"), "and the failure is traced")
placing.answer("test.towns", function(towns) return towns and #towns end)
t.eq(placing.ask("test.towns", { {}, {} }), 2, "the towns are handed to the answer")

-- ------------------------------------------------------------------ state
local state = require("townbuilder.ports.internal.state")
state.consumePlacement()
t.eq(state.recent(), false, "no placement: nothing recent")
t.eq(state.distanceToPlacement({ x = 0, z = 0 }), nil, "no placement: no distance")
state.addPlacement({ x = 0, z = 0 })
mock.advance(5)
t.eq(state.recent(), true, "a placement 5 s ago is recent")
mock.advance(4)
t.eq(state.recent(), false, "9 s later it is not")
state.confirmAt = mock.clock
t.eq(state.recent(), true, "a confirm starts the 8 s again")
state.addPlacement({ x = 100, z = 0 })
t.eq(#state.placements, 2, "a second placement within 10 minutes keeps the first")
t.eq(state.distanceToPlacement({ x = 90, z = 0 }), 10, "the distance is to the closest one")
mock.advance(601)
state.addPlacement(nil)
t.eq(#state.placements, 0, "placements older than 10 minutes are forgotten; an unreadable position adds none")
t.eq(state.recent(), false, "and with none left nothing is recent")
state.addPlacement({ x = 5, z = 5 })
state.consumePlacement()
t.eq(#state.placements + #state.pendingBuildings, 0, "consumePlacement forgets placements and pending buildings")
t.eq(state.townBornAt, -100, "and the outpost's birth time")

t.done()
