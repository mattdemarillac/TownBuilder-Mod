-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- log.lua (TRACE off, trimming a big trace file), config.lua (no settings file, parsing, save) and util.lua (distances, a clock that
-- fails).
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
require("world")(root, { settings = "MENU_KEY = 67 \nBAILIFF=true\nFORCE_PLACEMENT=maybe\nTRACE=false\n  DEV_MODE = true\nnonsense\n" })

local function read(name)
    local f = io.open(name, "rb")
    if not f then return nil end
    local all = f:read("*a")
    f:close()
    return all
end
local function write(name, text)
    local f = assert(io.open(name, "wb"))
    f:write(text)
    f:close()
end

-- ---------------------------------------------------------------- config
local config = require("townbuilder.shared.config")
t.eq(config.MENU_KEY, 67, "MENU_KEY from the settings file")
t.eq(config.BAILIFF, true, "a menu option from the settings file")
t.eq(config.DEV_MODE, true, "spaces around key and value are allowed")
t.eq(config.FORCE_PLACEMENT, false, "a value other than true/false is ignored")
t.eq(config.TRACE, true, "a key the menu does not offer is ignored")

config.BAILIFF, config.CLICK_PLACEMENT = false, false
t.eq(config.save(), true, "save succeeds")
local saved = read("TownBuilder_settings.txt")
t.ok(saved:find("^MENU_KEY=67\n") ~= nil, "save writes the key code first")
t.ok(saved:find("\nBAILIFF=false\n", 1, true) ~= nil and saved:find("CLICK_PLACEMENT=false\n", 1, true) ~= nil, "and each option")
t.ok(saved:find("\nDEV_MODE=true\n", 1, true) ~= nil, "true options as true")
t.ok(not saved:find("TRACE", 1, true), "only the menu's options")
config.SETTINGS_FILE = "no/such/folder/settings.txt"
t.eq(config.save(), false, "a file that cannot be written: save says so")

-- no settings file: the defaults
os.remove("TownBuilder_settings.txt")
package.loaded["townbuilder.shared.config"] = nil
local defaults = require("townbuilder.shared.config")
t.eq(defaults.MENU_KEY, 66, "no settings file: the default key")
t.eq(defaults.BAILIFF, false, "and the default options")
package.loaded["townbuilder.shared.config"] = config -- log.lua below shares the first copy
config.SETTINGS_FILE = "TownBuilder_settings.txt"

-- ---------------------------------------------------------------- log
local log = require("townbuilder.shared.log")
config.TRACE = false
log.trace("hidden line")
log.dbg("hidden dbg")
t.ok(read(config.TRACE_FILE) == nil, "TRACE off: no trace file")
config.TRACE = true

log.trace("shown line")
t.ok(t.traced("shown line"), "TRACE on: the line is written")

for i = 1, 5 do log.traceFirst("key", "first " .. i, 2) end
t.ok(t.traced("first 2") and not t.traced("first 3"), "traceFirst stops at its limit")
for i = 1, 5 do log.traceFirst("other", "default " .. i) end
t.ok(t.traced("default 3") and not t.traced("default 4"), "traceFirst's default limit is three")

-- trimming: a file under the limit is left alone
config.TRACE_MAX_BYTES, config.TRACE_KEEP_BYTES = 100, 30
write(config.TRACE_FILE, "short\n")
log.trimTrace()
t.eq(read(config.TRACE_FILE), "short\n", "a small trace file is not trimmed")

-- over it: the newest bytes, from the next whole line
local lines = {}
for i = 1, 20 do lines[i] = string.format("line %02d", i) end
write(config.TRACE_FILE, table.concat(lines, "\n") .. "\n")
log.trimTrace()
local trimmed = read(config.TRACE_FILE)
t.ok(#trimmed <= 30, "a big trace file is cut to its newest bytes")
t.ok(trimmed:find("^line %d%d\n") ~= nil, "starting at a whole line")
t.ok(trimmed:find("line 20\n$") ~= nil, "keeping the newest line")

-- a tail without a newline is kept whole
write(config.TRACE_FILE, string.rep("x", 150))
log.trimTrace()
t.eq(read(config.TRACE_FILE), string.rep("x", 30), "a tail with no line break is kept as it is")

-- no trace file: nothing happens
os.remove(config.TRACE_FILE)
log.trimTrace()
t.ok(read(config.TRACE_FILE) == nil, "no trace file: trimming creates none")

-- start: trims, then marks the session
write(config.TRACE_FILE, table.concat(lines, "\n") .. "\n")
log.start()
local started = read(config.TRACE_FILE)
t.ok(started:find("==== TownBuilder start ====\n[^\n]* settings %(start%): CLICK_PLACEMENT=false FORCE_PLACEMENT=false [^\n]*DEV_MODE=true FOOD_RUNS=true\n$")
    ~= nil, "start marks the session, then writes down every F8 setting")
t.ok(not started:find("line 01", 1, true), "after trimming")

-- notify goes through the port, with breadcrumbs either side
package.loaded["townbuilder.ports.for_telling_the_player"] = { notify = function(msg) error("no screen for " .. msg) end }
log.notify("hello")
t.ok(t.traced("notify: before 'hello'"), "notify leaves a breadcrumb before")
t.ok(t.traced("notify: after ok=false err=") and t.traced("no screen for hello"), "and after, with the port's error")

-- ---------------------------------------------------------------- util
local util = require("townbuilder.shared.util")
t.eq(util.distBetween({ x = 0, z = 0 }, { x = 3, z = 4 }), 5, "distance on the ground")
t.eq(util.distBetween(nil, { x = 3, z = 4 }), nil, "a missing point: no distance")
t.eq(util.distBetween({ x = 3, z = 4 }, nil), nil, "either one")
local realClock = os.clock
os.clock = function() return 12.5 end
t.eq(util.now(), 12.5, "now is the clock")
os.clock = function() error("no clock") end
t.eq(util.now(), 0, "a clock that fails: zero")
os.clock = realClock

t.done()
