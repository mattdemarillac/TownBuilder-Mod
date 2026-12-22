-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Logging: the trace file, the log and on-screen messages. Part of the domain: it reaches the game only through a port (for_telling_the_player).

local config = require("townbuilder.shared.config")

local log = {}

local traceCount = {}

-- Append a line to TownBuilder_trace.log. Opened and closed per line so it survives a hard crash.
function log.trace(msg)
    if not config.TRACE then
        return
    end
    pcall(function()
        local file = io.open(config.TRACE_FILE, "a")
        if file then
            file:write(os.date("%Y-%m-%d %H:%M:%S ") .. msg .. "\n")
            file:close()
        end
    end)
end

-- First few times only, so a per-frame hook doesn't flood the file.
function log.traceFirst(key, msg, limit)
    traceCount[key] = (traceCount[key] or 0) + 1
    if traceCount[key] <= (limit or 3) then
        log.trace(msg)
    end
end

-- KenshiLua log + trace file.
function log.dbg(msg)
    print("[TownBuilder] " .. msg)
    log.trace(msg)
end

-- On-screen message (through the port), with before/after breadcrumbs to pinpoint a crash.
function log.notify(msg)
    log.trace("notify: before '" .. msg .. "'")
    local ok, err = pcall(function()
        require("townbuilder.ports.for_telling_the_player").notify(msg)
    end)
    log.trace("notify: after ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err))))
end

-- Keep the trace file bounded: at session start, if it is over TRACE_MAX_BYTES, rewrite it with only its newest
-- TRACE_KEEP_BYTES (cut at a line boundary).
function log.trimTrace()
    pcall(function()
        local file = io.open(config.TRACE_FILE, "rb")
        if not file then
            return
        end
        local size = file:seek("end")
        if size <= config.TRACE_MAX_BYTES then
            file:close()
            return
        end
        file:seek("set", size - config.TRACE_KEEP_BYTES)
        local tail = file:read("*a")
        file:close()
        local newline = tail:find("\n", 1, true)
        if newline then
            tail = tail:sub(newline + 1)
        end
        local out = io.open(config.TRACE_FILE, "wb")
        if out then
            out:write(tail)
            out:close()
        end
    end)
end

-- The F8 menu's settings as they are now, on one line of the trace (so a diagnostic report shows what the player had on).
function log.settings(why)
    local parts = {}
    for _, option in ipairs(config.MENU_OPTIONS) do
        parts[#parts + 1] = option.key .. "=" .. tostring(config[option.key])
    end
    for _, key in ipairs(config.ALSO_LOGGED) do
        parts[#parts + 1] = key .. "=" .. tostring(config[key])
    end
    log.trace("settings (" .. why .. "): " .. table.concat(parts, " "))
end

-- Session start: trim the trace file, mark the start in it, and write down the settings.
function log.start()
    log.trimTrace()
    log.trace("==== TownBuilder start ====")
    log.settings("start")
end

return log
