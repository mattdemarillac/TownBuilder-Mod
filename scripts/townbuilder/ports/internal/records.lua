-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): makes game-data records from plain Lua tables, so an event's content is readable code instead of a .mod.
-- A spec is { type=, sid=, name=, bools={}, floats={}, ints={}, strings={}, lists={ {list, sid, v0, v1, v2}, ... } }.
-- gd:add(name, number, ...) always lands in the int map (the float overload is never picked), so floats are
-- assigned straight into gd.fdata instead.

local log = require("townbuilder.domain.log")
local dbg = log.dbg
local records = {}

local function container()
    return getGameWorld().gamedata
end

function records.find(sid, itemType_)
    local ok, found = pcall(function()
        return container():getData(sid, itemType_)
    end)
    if ok then
        return found
    end
    return nil
end

-- Create one record (or return the existing one). Returns the GameData, or nil + a reason.
function records.make(spec)
    local existing = records.find(spec.sid, spec.type)
    if existing ~= nil then
        -- bring list entries added since it was made (a code update during a session) into the record
        local added = 0
        pcall(function()
            for name, value in pairs(spec.floats or {}) do
                if existing.idata:has(name) then existing.idata:remove(name) end -- an earlier build stored it as an int
                existing.fdata[name] = value + 0.0
            end
            for _, entry in ipairs(spec.lists or {}) do
                if not existing:findInList(entry[1], entry[2]) then
                    existing:addToList(entry[1], entry[2], entry[3] or 0, entry[4] or 0, entry[5] or 0)
                    added = added + 1
                end
            end
        end)
        dbg("records: " .. spec.sid .. " already exists, reusing it (" .. added .. " list entries added)")
        return existing
    end
    local ok, gd = pcall(function()
        return container():createNewData(spec.type, spec.sid, spec.name)
    end)
    if not ok or gd == nil then
        return nil, "createNewData failed for " .. spec.sid .. ": " .. tostring(gd)
    end
    dbg("records: createNewData ok for " .. spec.sid .. " (" .. spec.name .. ", type " .. tostring(spec.type) .. ")")
    local filled, err = pcall(function()
        for name, value in pairs(spec.bools or {}) do
            gd:add(name, value and true or false, "", true)
        end
        for name, value in pairs(spec.ints or {}) do
            gd:add(name, math.floor(value), "", true)
        end
        for name, value in pairs(spec.floats or {}) do
            gd.fdata[name] = value + 0.0
        end
        for name, value in pairs(spec.strings or {}) do
            gd:addString(name, value, "", true)
        end
        for _, entry in ipairs(spec.lists or {}) do
            gd:addToList(entry[1], entry[2], entry[3] or 0, entry[4] or 0, entry[5] or 0)
        end
    end)
    if not filled then
        return nil, "filling " .. spec.sid .. " failed: " .. tostring(err)
    end
    -- read back what we wrote from the real maps
    local problems = {}
    pcall(function()
        for name in pairs(spec.bools or {}) do if not gd.bdata:has(name) then problems[#problems + 1] = name end end
        for name in pairs(spec.ints or {}) do if not gd.idata:has(name) then problems[#problems + 1] = name end end
        for name in pairs(spec.floats or {}) do if not gd.fdata:has(name) then problems[#problems + 1] = name end end
        for name in pairs(spec.strings or {}) do if not gd.sdata:has(name) then problems[#problems + 1] = name end end
        for _, entry in ipairs(spec.lists or {}) do
            if not gd:findInList(entry[1], entry[2]) then problems[#problems + 1] = entry[1] .. "->" .. entry[2] end
        end
    end)
    dbg("records: filled " .. spec.sid .. "; values not stored: " .. (#problems == 0 and "none" or table.concat(problems, ", ")))
    -- createNewData may not register the record: look it up, and register it ourselves if it is missing
    if records.find(spec.sid, spec.type) == nil then
        dbg("records: " .. spec.sid .. " not found after createNewData, registering with addNewData")
        local okAdd, errAdd = pcall(function()
            container():addNewData(gd, spec.sid)
        end)
        dbg("records: addNewData -> " .. tostring(okAdd) .. " " .. tostring(errAdd))
        if records.find(spec.sid, spec.type) == nil then
            return nil, "record " .. spec.sid .. " was created but cannot be found again"
        end
    end
    return gd
end

-- Dialogue records need the game's own DialogLineData objects, which no Lua binding can make. The native plugin
-- (TownBuilderNative.dll) exposes TownBuilder_createDialogue / TownBuilder_getDialogue for it.
-- Create one object per record, then link the children. Returns true, or false + the reason.
local function getLine(gd)
    local ok, line = pcall(function() return TownBuilder_getDialogue(gd) end)
    return ok, line
end

function records.makeDialogue(gameDatas, force)
    local made = {}
    dbg("records: TownBuilder_createDialogue is a " .. type(TownBuilder_createDialogue) .. "; making " .. #gameDatas .. " dialogue objects")
    if type(TownBuilder_createDialogue) ~= "function" then
        return false, "the native plugin function TownBuilder_createDialogue is missing (TownBuilderNative.dll not loaded or too old)"
    end
    for _, gd in ipairs(gameDatas) do
        local okA, line = getLine(gd)
        if line == nil or force then
            local okB, b = pcall(function() return TownBuilder_createDialogue(gd) end)
            dbg("records: createDialogue(" .. tostring(gd.stringID) .. ") -> ok=" .. tostring(okB) .. " " .. tostring(b))
            if not okB or b == nil then
                return false, "TownBuilder_createDialogue failed for " .. tostring(gd.stringID) .. ": " .. tostring(b)
            end
            line = b
        end
        made[#made + 1] = line
    end
    for _, line in ipairs(made) do
        local okS, errS = pcall(function() line:setupChildren() end)
        dbg("records: setupChildren(" .. tostring(select(2, pcall(function() return line:getStringID() end))) .. ") -> ok=" .. tostring(okS) .. " " .. tostring(errS))
    end
    return true
end

-- Do the dialogue objects exist and are the roots wired to their children?
function records.dialogueReady(rootGameDatas, allGameDatas)
    if type(TownBuilder_getDialogue) ~= "function" then
        return false, "TownBuilder_getDialogue is missing"
    end
    for _, gd in ipairs(allGameDatas) do
        local ok, line = getLine(gd)
        if not ok or line == nil then
            dbg("records: dialogueReady: no object for " .. tostring(gd.stringID) .. " " .. tostring(line))
            return false, "no dialogue object for " .. tostring(gd.stringID)
        end
    end
    for _, gd in ipairs(rootGameDatas) do
        local ok, has = pcall(function() return select(2, getLine(gd)):hasChildren() end)
        dbg("records: dialogueReady: " .. tostring(gd.stringID) .. " hasChildren -> ok=" .. tostring(ok) .. " " .. tostring(has))
        if not ok or not has then
            return false, "dialogue " .. tostring(gd.stringID) .. " has no children linked"
        end
    end
    return true
end

return records
