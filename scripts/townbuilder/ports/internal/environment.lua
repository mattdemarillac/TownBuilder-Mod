-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): version info for bug reports, written to both the KenshiLua log and the trace file.
-- Every probe is wrapped, so a missing API just logs "?" instead of failing.

local log = require("townbuilder.domain.log")

local environment = {}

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

function environment.report()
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
            -- a call that failed both ways gives no version, not its error text
            return ok and result or nil
        end
        return version or rawget(KenshiLua, "VERSION")
    end)
    probe("BinaryVersion keys", function()
        return keysOf(BinaryVersion)
    end)
    probe("BinaryVersion_KenshiPlatform keys", function()
        return keysOf(rawget(_G, "BinaryVersion_KenshiPlatform"))
    end)
    probe("KenshiLua keys", function()
        return keysOf(KenshiLua)
    end)
    probe("RE_Kenshi version", function()
        -- globals RE_Kenshi may or may not set (none is in KenshiLua's API), read without assuming they exist
        local re = rawget(_G, "RE_Kenshi")
        return re.version or re.VERSION or rawget(_G, "RE_KENSHI_VERSION") or rawget(_G, "RE_KenshiVersion")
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

return environment
