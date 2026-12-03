-- TownBuilder - build inside existing towns in Kenshi
-- Copyright (C) 2026 Matthew de Marillac
--
-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <https://www.gnu.org/licenses/>.

-- Logging, on-screen messages and the crash-guarded hook registration.

local config = require("townbuilder.config")

local M = {}

local traceCount = {}

-- Append a line to TownBuilder_trace.log. Opened and closed per line so it survives a hard crash.
function M.trace(msg)
    if not config.TRACE then
        return
    end
    pcall(function()
        local f = io.open(config.TRACE_FILE, "a")
        if f then
            f:write(os.date("%Y-%m-%d %H:%M:%S ") .. msg .. "\n")
            f:close()
        end
    end)
end

-- First few times only, so a per-frame hook doesn't flood the file.
function M.traceFirst(key, msg, n)
    traceCount[key] = (traceCount[key] or 0) + 1
    if traceCount[key] <= (n or 3) then
        M.trace(msg)
    end
end

-- KenshiLua log + trace file.
function M.dbg(msg)
    print("[TownBuilder] " .. msg)
    M.trace(msg)
end

-- On-screen message, with before/after breadcrumbs to pinpoint a crash.
function M.notify(msg)
    M.trace("notify: before '" .. msg .. "'")
    local ok, err = pcall(function()
        getGameWorld():showPlayerAMessage(msg, false)
    end)
    M.trace("notify: after ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err))))
end

-- Every hook goes through on(): any Lua error is caught, written to the trace file (with traceback) and
-- the KenshiLua log, and the handler returns nothing (= leave the game's default behaviour alone).
-- A hook that fails 5 times is switched off so it can't spam or loop.
local unpack_ = unpack or table.unpack
local hookErrors, hookSeq = {}, 0

local function tracebackHandler(e)
    local tb = ""
    pcall(function()
        tb = debug.traceback("", 2)
    end)
    return tostring(e) .. tb
end

function M.on(event, fn)
    hookSeq = hookSeq + 1
    local id = event .. "#" .. hookSeq
    Events.on(event, function(...)
        if (hookErrors[id] or 0) >= 5 then
            return nil
        end
        local args = { n = select("#", ...), ... }
        -- (extra args are captured in a closure: Lua 5.1/LuaJIT xpcall may not forward them)
        local r = {
            xpcall(function()
                return fn(unpack_(args, 1, args.n))
            end, tracebackHandler),
        }
        if r[1] then
            return unpack_(r, 2)
        end
        hookErrors[id] = (hookErrors[id] or 0) + 1
        local msg = "ERROR in " .. id .. " (#" .. hookErrors[id] .. "): " .. tostring(r[2])
        M.trace(msg)
        pcall(print, "[TownBuilder] " .. msg)
        if hookErrors[id] >= 5 then
            M.trace("hook " .. id .. " DISABLED after 5 errors")
        end
        return nil
    end)
end

-- Version info for bug reports: written to both the KenshiLua log and the trace file.
-- Every probe is wrapped, so a missing API just logs "?" instead of failing.
local function probe(label, fn)
    local ok, v = pcall(fn)
    local line = "env: " .. label .. " = " .. ((ok and v ~= nil) and tostring(v) or "?")
    print("[TownBuilder] " .. line)
    M.trace(line)
end

local function keysOf(t)
    local keys = {}
    for name in pairs(t) do
        keys[#keys + 1] = tostring(name)
    end
    table.sort(keys)
    return table.concat(keys, ",")
end

function M.logEnvironment()
    M.trace("==== TownBuilder start ====")
    M.trace(
        "env: lua=" .. tostring(_VERSION) .. " jit=" .. tostring(jit and jit.version) .. " io=" .. tostring(io ~= nil)
            .. " os=" .. tostring(jit and jit.os) .. " PLACE_KEY=" .. tostring(config.PLACE_KEY)
    )
    pcall(function()
        M.trace(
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
        local v = BinaryVersion.getKenshiVersion()
        local ok, str = pcall(function()
            return v:getVersion()
        end)
        return (ok and str ~= nil) and tostring(str) or tostring(v)
    end)
    probe("KenshiLua version", function()
        local v = KenshiLua.version
        if type(v) == "function" then
            local ok, r = pcall(v, KenshiLua)
            if not ok or r == nil then
                ok, r = pcall(v)
            end
            return r
        end
        return v or KenshiLua.VERSION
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
        for k, v in pairs(_G) do
            local name = tostring(k)
            if name:lower():find("version") and type(v) ~= "function" then
                local line = "env: global " .. name .. " = " .. tostring(v)
                print("[TownBuilder] " .. line)
                M.trace(line)
            end
        end
    end)
end

return M
