-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Developer probe (config.DEV_MODE, the F8 "Developer mode" switch): every couple of seconds, if TownBuilder_probe.lua exists in the Kenshi folder,
-- run it inside the live game, write what it print()s (and any error) to TownBuilder_probe_out.log, then rename it
-- to TownBuilder_probe.lua.done. It lets a developer test ideas against a loaded save without restarting the game.
-- It runs whatever file is there, so leave Developer mode off unless you are developing.

local config = require("townbuilder.domain.config")
local log = require("townbuilder.domain.log")
local developing = require("townbuilder.ports.for_developing")
local running = require("townbuilder.ports.for_running")
running.module("probe")
local util = require("townbuilder.domain.util")

local PROBE, OUT = "TownBuilder_probe.lua", "TownBuilder_probe_out.log"
local lastCheck = 0

-- A game whose Lua cannot write or rename files (MeitouClient) does those two things itself (developing.takeProbe / developing.appendProbeOut);
-- otherwise plain io does.

local function append(text)
    if developing.appendProbeOut then
        pcall(developing.appendProbeOut, text)
        return
    end
    pcall(function()
        local file = io.open(OUT, "a")
        if file then
            file:write(text .. "\n")
            file:close()
        end
    end)
end

local function runProbe(mainBar)
    local source
    if developing.takeProbe then
        source = developing.takeProbe() -- also marks it done
    else
        local file = io.open(PROBE, "r")
        if not file then
            return
        end
        source = file:read("*a")
        file:close()
        -- mark it done first, so a probe that crashes the game is not run again on the next start
        if not os.rename(PROBE, PROBE .. ".done") then
            os.remove(PROBE)
        end
    end
    if not source then
        return
    end
    append("=== probe run " .. os.date("%Y-%m-%d %H:%M:%S") .. " (" .. #source .. " bytes)")
    -- the loaded modules, so a probe can read settings and call mod functions (require is not available here)
    local modules = { config = config, log = log, util = util }
    modules.d = (type(Events) == "table" and Events.TownBuilder_debugger) or nil
    pcall(function() modules.events = (type(Events) == "table" and Events.TownBuilder_events) or require("townbuilder.domain.events") end) -- the live copy: require may hand back a stale one after a hot reload
    modules.ports = {
        world = require("townbuilder.ports.for_reading_the_world"),
        holding = require("townbuilder.ports.for_holding_events"),
        player = require("townbuilder.ports.for_telling_the_player"),
        running = running,
        developing = developing,
    }
    if developing.adapter == "kenshilua" then
        pcall(function() modules.records = require("townbuilder.adapters.kenshilua.records") end)
    end
    -- dump(x, depth): the properties and fields of a backend object (MeitouClient: a handle from rt.world() etc.), nested `depth` levels;
    -- only where the game can list an object's members (developing.members)
    local function dump(x, depth, indent)
        indent = indent or ""
        if type(x) ~= "table" or not developing.members then
            append(indent .. tostring(x))
            return
        end
        append(indent .. tostring(x))
        if (depth or 0) <= 0 then
            return
        end
        for _, member in ipairs(developing.members(x)) do
            if not member:find("(", 1, true) then
                local name = member:match("^(%S+)")
                local ok, value = pcall(function() return x[name] end)
                if ok and type(value) == "table" then
                    append(indent .. "  " .. name .. " =")
                    dump(value, depth - 1, indent .. "    ")
                else
                    append(indent .. "  " .. name .. " = " .. tostring(ok and value or ("ERR " .. tostring(value))))
                end
            end
        end
    end
    local env = setmetatable({
        dump = dump,
        tb = modules,
        d = modules.d, -- the debugger (debugger.lua)
        mainBar = mainBar, -- what the game's tick passed along (the original game: the MainBarGUI; reach the map screen etc. through it)
        print = function(...)
            local parts = {}
            for index = 1, select("#", ...) do
                parts[#parts + 1] = tostring((select(index, ...)))
            end
            append(table.concat(parts, "\t"))
        end,
    }, { __index = _G })
    local chunk, err
    if developing.compile then -- a sandbox without load (MeitouClient)
        chunk, err = developing.compile(source, env)
    elseif setfenv and loadstring then -- LuaJIT (Lua 5.1)
        chunk, err = loadstring(source, "probe")
        if chunk then
            setfenv(chunk, env)
        end
    else -- plain Lua 5.2: the environment goes to load
        chunk, err = load(source, "probe", "t", env)
    end
    if not chunk then
        append("COMPILE ERROR: " .. tostring(err))
        return
    end
    local ok, result = xpcall(chunk, function(e)
        if type(debug) == "table" and debug.traceback then
            return debug.traceback(tostring(e), 2)
        end
        return tostring(e)
    end)
    append(ok and ("=== done" .. (result ~= nil and (" -> " .. tostring(result)) or ""))
        or ("RUNTIME ERROR: " .. tostring(result)))
end

-- Registered always, but does nothing until Developer mode is on, so the F8 switch works without a restart.
local hotReloadAsked = false

running.on("tick", function(mainBar)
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
            if developing.enableHotReload then
                developing.enableHotReload()
            end
        end)
        log.dbg("dev mode: hot reload requested ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err)))
            .. "; probe watching " .. PROBE)
    end
    runProbe(mainBar)
    return nil
end)
