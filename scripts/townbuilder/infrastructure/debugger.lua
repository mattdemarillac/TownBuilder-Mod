-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- General-purpose in-game debugger (Developer mode). Not tied to any feature. It is driven from the probe file
-- (TownBuilder_probe.lua, see probe.lua), where it is the table `d`; everything it prints goes to
-- TownBuilder_probe_out.log. Tools:
--   d.inspect(obj [, {depth=1, methods=true}])   every field (and method name) of any game object, read live
--   d.find(root, "text" [, maxDepth])            search an object graph for a field or value matching the text
--   d.watch("name", function() return ... end)   re-evaluated every second, logs when the value changes
--   d.unwatch("name") / d.watches()
--   d.snap("name", obj) / d.since("name", obj)   snapshot an object's fields, later print what changed
--   d.tap("Event::name" [, {max=20, deep=false, when=function(...) return true end}])
--                                                log every call of any KenshiLua callback with its arguments;
--                                                the callback docs are read to keep override hooks behaving
--   d.untap("Event::name") / d.taps()
--   d.fields(obj) / d.methods(obj)               plain lists

local config = require("townbuilder.shared.config")
local log = require("townbuilder.shared.log")
local hooks = require("townbuilder.infrastructure.hooks")
hooks.module("ports.debugger")

local OUT = "TownBuilder_probe_out.log"
local DOCS = "../../workshop/content/233860/3817000612/docs/CallbacksReference.md"

local D = {}

local function out(text)
    pcall(function()
        local file = io.open(OUT, "a")
        if file then
            file:write(text .. "\n")
            file:close()
        end
    end)
end
D.out = out

-- ------------------------------------------------------------------ values
local function describe(v, seen)
    local t = type(v)
    if t == "nil" then return "nil" end
    if t == "string" then return string.format("%q", v) end
    if t == "number" then
        if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
        return string.format("%.4g", v)
    end
    if t == "boolean" or t == "function" then return tostring(v) end
    if t == "table" then
        local n = 0
        for _ in pairs(v) do n = n + 1 end
        if v.x ~= nil and v.z ~= nil then
            return string.format("(%.0f, %.0f, %.0f)", v.x, v.y or 0, v.z)
        end
        return "{" .. n .. " entries}"
    end
    -- userdata: type name, plus a name if it has one, plus the length for containers
    local text = tostring(v)
    local extra = {}
    pcall(function()
        local name = v.name
        if type(name) ~= "string" then name = v:getName() end
        if type(name) == "string" and name ~= "" then extra[#extra + 1] = string.format("%q", name) end
    end)
    pcall(function()
        local n = #v
        if type(n) == "number" and n >= 0 then extra[#extra + 1] = "len " .. n end
    end)
    return text .. (#extra > 0 and (" " .. table.concat(extra, " ")) or "")
end
D.describe = describe

local function sortedKeys(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

function D.fields(obj)
    local list = {}
    local mt = getmetatable(obj)
    if type(obj) == "table" and mt == nil then
        for _, k in ipairs(sortedKeys(obj)) do list[#list + 1] = k end
    elseif type(mt) == "table" and type(mt.__getters) == "table" then
        for _, k in ipairs(sortedKeys(mt.__getters)) do list[#list + 1] = k end
    end
    return list
end

function D.methods(obj)
    local list = {}
    local mt = getmetatable(obj)
    if type(mt) == "table" then
        for _, k in ipairs(sortedKeys(mt)) do
            local v = mt[k]
            if type(v) == "function" and type(k) == "string" and k:sub(1, 2) ~= "__" and k:sub(1, 4) ~= "_NV_" then
                list[#list + 1] = k
            end
        end
    end
    return list
end

local function typeName(obj)
    local mt = getmetatable(obj)
    if type(mt) == "table" and mt.__name then return tostring(mt.__name) end
    return type(obj)
end

local function readField(obj, key)
    local ok, v = pcall(function() return obj[key] end)
    if ok then return v end
    return "<error: " .. tostring(v) .. ">"
end

-- ------------------------------------------------------------------ inspect
function D.inspect(obj, opts)
    opts = opts or {}
    local depth = opts.depth or 0
    local seen = opts.seen or {}
    local indent = opts.indent or ""
    if type(obj) ~= "table" and type(obj) ~= "userdata" then
        out(indent .. describe(obj))
        return
    end
    out(indent .. "[" .. typeName(obj) .. "] " .. describe(obj))
    local mt = getmetatable(obj)
    if type(mt) == "table" and type(mt.__isa) == "table" then
        local parents = {}
        for _, k in ipairs(sortedKeys(mt.__isa)) do parents[#parents + 1] = tostring(k) end
        out(indent .. "  isa: " .. table.concat(parents, ", "))
    end
    if type(obj) == "userdata" then
        local id = tostring(obj)
        if seen[id] then out(indent .. "  (seen)") return end
        seen[id] = true
    end
    for _, key in ipairs(D.fields(obj)) do
        local value = readField(obj, key)
        out(indent .. "  ." .. tostring(key) .. " = " .. (type(value) == "string" and value:sub(1, 1) == "<" and value or describe(value)))
        if depth > 0 and (type(value) == "userdata") and type(getmetatable(value)) == "table" then
            D.inspect(value, { depth = depth - 1, seen = seen, indent = indent .. "    ", methods = false })
        end
    end
    if opts.methods ~= false then
        out(indent .. "  methods: " .. table.concat(D.methods(obj), " "))
    end
end

-- ------------------------------------------------------------------ find
function D.find(root, text, maxDepth)
    maxDepth = maxDepth or 3
    local pattern = tostring(text):lower()
    local seen, hits, visited = {}, 0, 0
    local function walk(obj, path, depth)
        if hits >= 60 or visited > 3000 then return end
        local id = tostring(obj)
        if type(obj) == "userdata" then
            if seen[id] then return end
            seen[id] = true
        end
        visited = visited + 1
        for _, key in ipairs(D.fields(obj)) do
            local value = readField(obj, key)
            local label = describe(value)
            if tostring(key):lower():find(pattern, 1, true) or (type(value) ~= "userdata" and label:lower():find(pattern, 1, true)) then
                hits = hits + 1
                out("  " .. path .. "." .. tostring(key) .. " = " .. label)
            end
            if depth < maxDepth and type(value) == "userdata" and type(getmetatable(value)) == "table" then
                walk(value, path .. "." .. tostring(key), depth + 1)
            end
        end
    end
    out("find '" .. tostring(text) .. "' from " .. describe(root) .. " depth " .. maxDepth)
    walk(root, "root", 0)
    out("find done: " .. hits .. " hits, " .. visited .. " objects")
end

-- ------------------------------------------------------------------ watches
local watches = {}
function D.watch(name, fn)
    watches[name] = { fn = fn, last = nil, first = true }
    out("watching '" .. name .. "'")
end
function D.unwatch(name) watches[name] = nil end
function D.watches()
    for name, w in pairs(watches) do out("watch '" .. name .. "' = " .. tostring(w.last)) end
end

local lastTick = 0
hooks.on("MainBarGUI::_NV_update", function()
    if not config.DEV_MODE then return nil end
    local now = os.clock()
    if now - lastTick < 1 then return nil end
    lastTick = now
    for name, w in pairs(watches) do
        local ok, v = pcall(w.fn)
        local text = ok and describe(v) or ("<error: " .. tostring(v) .. ">")
        if w.first or text ~= w.last then
            out(os.date("%H:%M:%S") .. " WATCH " .. name .. ": " .. (w.first and "" or (tostring(w.last) .. " -> ")) .. text)
            w.last, w.first = text, false
        end
    end
    return nil
end)

-- ------------------------------------------------------------------ snapshots
local snaps = {}
local function snapshot(obj)
    local s = {}
    for _, key in ipairs(D.fields(obj)) do s[key] = describe(readField(obj, key)) end
    return s
end
function D.snap(name, obj)
    snaps[name] = snapshot(obj)
    out("snapshot '" .. name .. "' of " .. describe(obj))
end
function D.since(name, obj)
    local before, now, changed = snaps[name], snapshot(obj), 0
    if not before then out("no snapshot '" .. name .. "'") return end
    for _, key in ipairs(sortedKeys(now)) do
        if before[key] ~= now[key] then
            changed = changed + 1
            out("  ." .. tostring(key) .. ": " .. tostring(before[key]) .. " -> " .. tostring(now[key]))
        end
    end
    out("since '" .. name .. "': " .. changed .. " fields changed")
end

-- ------------------------------------------------------------------ taps
-- The callback docs say whether an event is an override (its handler's return replaces the result: it must return the
-- default value, the last argument) and name the arguments. Read once, if the file can be found.
local docs
local function docInfo(event)
    if docs == nil then
        docs = {}
        pcall(function()
            local file = io.open(DOCS, "r")
            if not file then return end
            local current
            for line in file:lines() do
                local name = line:match("^####%s+`([^`]+)`")
                if name then
                    current = { override = false }
                    docs[name] = current
                elseif current then
                    if line:find("Override", 1, true) then current.override = true end
                    local args = line:match("Lua Signature%*%*:%s*`function%((.-)%)")
                    if args then current.args = args end
                end
            end
            file:close()
        end)
    end
    return docs[event]
end

local shared = type(Events) == "table" and Events or {}
shared.TownBuilder_taps = shared.TownBuilder_taps or {}
local taps = shared.TownBuilder_taps
for event, tap in pairs(taps) do pcall(Events.off, tap.id) taps[event] = nil end -- a reload replaces old taps

function D.tap(event, opts)
    opts = opts or {}
    if taps[event] then D.untap(event) end
    local info = docInfo(event)
    local names = {}
    if info and info.args then
        for n in info.args:gmatch("[%w_]+") do names[#names + 1] = n end
    end
    local tap = { count = 0, max = opts.max or 20 }
    local ok, id = pcall(Events.on, event, function(...)
        local n = select("#", ...)
        local args = { ... }
        local last = args[n]
        if tap.count < tap.max and (opts.when == nil or select(2, pcall(opts.when, ...)) == true) then
            tap.count = tap.count + 1
            local parts = {}
            for i = 1, n do
                parts[#parts + 1] = (names[i] or ("arg" .. i)) .. "=" .. describe(args[i])
            end
            out(os.date("%H:%M:%S") .. " TAP " .. event .. " #" .. tap.count .. " (" .. table.concat(parts, ", ") .. ")")
            if opts.deep then
                for i = 1, n do
                    if type(args[i]) == "userdata" then D.inspect(args[i], { methods = false, indent = "    " }) end
                end
            end
            if tap.count == tap.max then out("TAP " .. event .. ": limit reached, no more output") end
        end
        -- an override must hand back its default (the last argument) or the hooked function changes behaviour
        if info and info.override then return last end
        return nil
    end)
    if not ok then
        out("tap failed for " .. event .. ": " .. tostring(id))
        return
    end
    tap.id = id
    taps[event] = tap
    out("tapping " .. event .. (info and (info.override and " (override: returns its default)" or " (observer)") or " (no docs found)")
        .. (info and info.args and (" args: " .. info.args) or ""))
end
function D.untap(event)
    local tap = taps[event]
    if tap then pcall(Events.off, tap.id) taps[event] = nil end
end
function D.taps()
    for event, tap in pairs(taps) do out("tap " .. event .. " fired " .. tap.count .. "/" .. tap.max) end
end

shared.TownBuilder_debugger = D
return D
