-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Developer probe (config.DEV_MODE, the F8 "Developer mode" switch): every couple of seconds, if TownBuilder_probe.lua exists in the Kenshi folder,
-- run it inside the live game, write what it print()s (and any error) to TownBuilder_probe_out.log, then rename it
-- to TownBuilder_probe.lua.done. It lets a developer test ideas against a loaded save without restarting the game.
-- It runs whatever file is there, so leave Developer mode off unless you are developing.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
log.module("probe")
local util = require("townbuilder.util")

local PROBE, OUT = "TownBuilder_probe.lua", "TownBuilder_probe_out.log"
local lastCheck = 0

local function append(text)
    pcall(function()
        local file = io.open(OUT, "a")
        if file then
            file:write(text .. "\n")
            file:close()
        end
    end)
end

local function runProbe(mainBar)
    local file = io.open(PROBE, "r")
    if not file then
        return
    end
    local source = file:read("*a")
    file:close()
    -- mark it done first, so a probe that crashes the game is not run again on the next start
    if not os.rename(PROBE, PROBE .. ".done") then
        os.remove(PROBE)
    end
    append("=== probe run " .. os.date("%Y-%m-%d %H:%M:%S") .. " (" .. #source .. " bytes)")
    -- the loaded modules, so a probe can read settings and call mod functions (require is not available here)
    local modules = { config = config, log = log, util = util }
    modules.d = (type(Events) == "table" and Events.TownBuilder_debugger) or nil
    pcall(function() modules.events = (type(Events) == "table" and Events.TownBuilder_events) or require("townbuilder.events") end) -- the live copy: require may hand back a stale one after a hot reload
    pcall(function() modules.records = require("townbuilder.records") end)
    local env = setmetatable({
        tb = modules,
        d = modules.d, -- the debugger (debugger.lua)
        mainBar = mainBar, -- the MainBarGUI the per-frame hook was called with (reach the map screen etc. through it)
        print = function(...)
            local parts = {}
            for index = 1, select("#", ...) do
                parts[#parts + 1] = tostring((select(index, ...)))
            end
            append(table.concat(parts, "\t"))
        end,
    }, { __index = _G })
    local chunk, err = loadstring(source, "probe")
    if not chunk then
        append("COMPILE ERROR: " .. tostring(err))
        return
    end
    setfenv(chunk, env)
    local ok, result = xpcall(chunk, debug.traceback)
    append(ok and ("=== done" .. (result ~= nil and (" -> " .. tostring(result)) or ""))
        or ("RUNTIME ERROR: " .. tostring(result)))
end

-- Registered always, but does nothing until Developer mode is on, so the F8 switch works without a restart.
local hotReloadAsked = false

log.on("MainBarGUI::_NV_update", function(mainBar)
    if not config.DEV_MODE then
        return nil
    end
    local now = util.now()
    if now - lastCheck < 2 then
        return nil
    end
    lastCheck = now
    if not hotReloadAsked then
        hotReloadAsked = true
        local ok, err = pcall(function()
            KenshiLua.enableHotReload()
        end)
        log.dbg("dev mode: hot reload requested ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err)))
            .. "; probe watching " .. PROBE)
    end
    runProbe(mainBar)
    return nil
end)
