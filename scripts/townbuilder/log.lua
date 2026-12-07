-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Logging, on-screen messages and the crash-guarded hook registration.

local config = require("townbuilder.config")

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

-- On-screen message, with before/after breadcrumbs to pinpoint a crash.
function log.notify(msg)
    log.trace("notify: before '" .. msg .. "'")
    local ok, err = pcall(function()
        getGameWorld():showPlayerAMessage(msg, false)
    end)
    log.trace("notify: after ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err))))
end

-- Every hook goes through on(): any Lua error is caught, written to the trace file (with traceback) and
-- the KenshiLua log, and the handler returns nothing (= leave the game's default behaviour alone).
-- A hook that fails 5 times is switched off so it can't spam or loop.
local unpack_ = unpack or table.unpack
local hookErrors, hookSeq = {}, 0

local function tracebackHandler(err)
    local traceback = ""
    -- (a host may have no debug library; indexing it here would raise an error inside the handler itself)
    if type(debug) == "table" and type(debug.traceback) == "function" then
        pcall(function()
            traceback = debug.traceback("", 2)
        end)
    end
    return tostring(err) .. traceback
end

-- Hot reload runs a changed module again in the same game session. Every hook a module registers is remembered in
-- a registry stored on the shared Events table (script globals are private to each script, Events is not), and a
-- module calls log.module("name") first: that removes the hooks its previous run registered, so a reload replaces
-- a module's hooks instead of stacking a second copy.
local sharedEvents = type(Events) == "table" and Events or {}
local registry = sharedEvents.TownBuilder_registry
if type(registry) ~= "table" then
    registry = { byModule = {} }
    sharedEvents.TownBuilder_registry = registry
end
local currentModule = "?"

function log.module(name)
    currentModule = name
    local ids = registry.byModule[name]
    if ids ~= nil then
        for _, handlerId in ipairs(ids) do
            pcall(Events.off, handlerId)
        end
    end
    registry.byModule[name] = {}
end

function log.on(event, handler)
    hookSeq = hookSeq + 1
    local id = event .. "#" .. hookSeq
    local moduleName = currentModule
    local handlerId = Events.on(event, function(...)
        if (hookErrors[id] or 0) >= 5 then
            return nil
        end
        local args = { count = select("#", ...), ... }
        -- (extra args are captured in a closure: Lua 5.1/LuaJIT xpcall may not forward them)
        local result = {
            xpcall(function()
                return handler(unpack_(args, 1, args.count))
            end, tracebackHandler),
        }
        if result[1] then
            return unpack_(result, 2)
        end
        hookErrors[id] = (hookErrors[id] or 0) + 1
        local msg = "ERROR in " .. id .. " (#" .. hookErrors[id] .. "): " .. tostring(result[2])
        log.trace(msg)
        pcall(print, "[TownBuilder] " .. msg)
        if hookErrors[id] >= 5 then
            log.trace("hook " .. id .. " DISABLED after 5 errors")
        end
        return nil
    end)
    local list = registry.byModule[moduleName]
    if list == nil then
        list = {}
        registry.byModule[moduleName] = list
    end
    list[#list + 1] = handlerId
end

-- Version info for bug reports: written to both the KenshiLua log and the trace file.
-- Every probe is wrapped, so a missing API just logs "?" instead of failing.
local function probe(label, read)
    local ok, value = pcall(read)
    local line = "env: " .. label .. " = " .. ((ok and value ~= nil) and tostring(value) or "?")
    print("[TownBuilder] " .. line)
    log.trace(line)
end

local function keysOf(tbl)
    local keys = {}
    for name in pairs(tbl) do
        keys[#keys + 1] = tostring(name)
    end
    table.sort(keys)
    return table.concat(keys, ",")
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

function log.logEnvironment()
    log.trimTrace()
    log.trace("==== TownBuilder start ====")
    log.trace(
        "env: lua=" .. tostring(_VERSION) .. " jit=" .. tostring(jit and jit.version) .. " io=" .. tostring(io ~= nil)
            .. " os=" .. tostring(jit and jit.os)
    )
    pcall(function()
        log.trace(
            "env: getGameWorld=" .. tostring(getGameWorld ~= nil)
                .. " getSharedKing=" .. tostring(getSharedKing ~= nil)
        )
    end)

    probe("Lua", function()
        local jitInfo = ""
        if jit then
            jitInfo = " / " .. tostring(jit.version) .. " on " .. tostring(jit.os) .. " " .. tostring(jit.arch)
        end
        return tostring(_VERSION) .. jitInfo
    end)
    probe("Kenshi version", function()
        local version = BinaryVersion.getKenshiVersion()
        local ok, text = pcall(function()
            return version:getVersion()
        end)
        return (ok and text ~= nil) and tostring(text) or tostring(version)
    end)
    probe("KenshiLua version", function()
        local version = KenshiLua.version
        if type(version) == "function" then
            local ok, result = pcall(version, KenshiLua)
            if not ok or result == nil then
                ok, result = pcall(version)
            end
            return result
        end
        return version or KenshiLua.VERSION
    end)
    probe("BinaryVersion keys", function()
        return keysOf(BinaryVersion)
    end)
    probe("BinaryVersion_KenshiPlatform keys", function()
        return keysOf(BinaryVersion_KenshiPlatform)
    end)
    probe("KenshiLua keys", function()
        return keysOf(KenshiLua)
    end)
    probe("RE_Kenshi version", function()
        return RE_Kenshi.version or RE_Kenshi.VERSION or RE_KENSHI_VERSION or RE_KenshiVersion
    end)
    -- Anything else the globals reveal about versions (names containing "version"):
    pcall(function()
        for name, value in pairs(_G) do
            local label = tostring(name)
            if label:lower():find("version") and type(value) ~= "function" then
                local line = "env: global " .. label .. " = " .. tostring(value)
                print("[TownBuilder] " .. line)
                log.trace(line)
            end
        end
    end)
end

return log
