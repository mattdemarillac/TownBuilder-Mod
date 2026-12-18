-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Crash-guarded registration on the game's event table (`Events`, which KenshiLua and MeitouClient's Lua host both provide). Only the
-- adapters use it: the domain subscribes through the port (for_running.on), never to a game hook by name.
--
-- Every handler goes through on(): any Lua error is caught, written to the trace file (with traceback) and the log, and the handler
-- returns nothing (= leave the game's default behaviour alone). A handler that fails 5 times is switched off so it can't spam or loop.
--
-- Hot reload runs a changed module again in the same game session. Every handler a module registers is remembered in a registry stored
-- on the shared Events table (script globals are private to each script, Events is not), and a module calls hooks.module("name") first:
-- that removes the handlers its previous run registered, so a reload replaces a module's handlers instead of stacking a second copy.

local log = require("townbuilder.domain.log")

local hooks = {}

local unpack_ = unpack or table.unpack
local hookErrors, hookSeq = {}, 0

local function tracebackHandler(err)
    local traceback = ""
    -- (a game's Lua may have no debug library; indexing it here would raise an error inside the handler itself)
    if type(debug) == "table" and type(debug.traceback) == "function" then
        pcall(function()
            traceback = debug.traceback("", 2)
        end)
    end
    return tostring(err) .. traceback
end

local function registry()
    local shared = type(Events) == "table" and Events or {}
    local found = shared.TownBuilder_registry
    if type(found) ~= "table" then
        found = { byModule = {} }
        shared.TownBuilder_registry = found
    end
    return found
end

local currentModule = "?"

function hooks.module(name)
    currentModule = name
    local byModule = registry().byModule
    local ids = byModule[name]
    if ids ~= nil then
        for _, handlerId in ipairs(ids) do
            pcall(Events.off, handlerId)
        end
    end
    byModule[name] = {}
end

-- Calls handler(...) guarded as described above; returns its results, or nothing if it failed.
function hooks.guard(id, handler, ...)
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
end

function hooks.on(event, handler)
    hookSeq = hookSeq + 1
    local id = event .. "#" .. hookSeq
    local moduleName = currentModule
    local handlerId = Events.on(event, function(...)
        return hooks.guard(id, handler, ...)
    end)
    local byModule = registry().byModule
    local list = byModule[moduleName]
    if list == nil then
        list = {}
        byModule[moduleName] = list
    end
    list[#list + 1] = handlerId
end

return hooks
