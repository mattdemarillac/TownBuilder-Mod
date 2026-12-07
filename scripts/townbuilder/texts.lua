-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Everything the player reads: one place, so the mod can be translated by adding a file.
--
-- To translate: copy lang/en.lua to lang/<code>.lua (the game's code: ru_RU, de_DE, zh_CN ...) and translate the values; leave the keys.
-- A text that is missing in a language shows in English. {1}, {2} stand for names and numbers the mod fills in: keep them.
--
-- The language is the `language=` line of the game's settings.cfg: the game writes it at every start. Under Meitou the C# mod answers
-- the read of that file (the Lua is the same on both games).

local texts = {}

local english = require("townbuilder.lang.en")

-- "ru_RU" -> { "ru_RU", "ru" }; the exact code first, then the language alone
local function candidates(code)
    local list = { code }
    local short = code:match("^([%a]+)[_%-]")
    if short ~= nil then
        list[#list + 1] = short
    end
    return list
end

local function readLanguage()
    local code
    pcall(function()
        local file = io.open("settings.cfg", "r")
        if file == nil then
            return
        end
        for line in file:lines() do
            local value = line:match("^%s*language%s*=%s*([%w_%-]+)")
            if value ~= nil then
                code = value
                break
            end
        end
        file:close()
    end)
    return code
end

local language = readLanguage() or "en_GB"
local chosen = english
if language:match("^en") == nil then
    for _, code in ipairs(candidates(language)) do
        local ok, found = pcall(require, "townbuilder.lang." .. code)
        if ok and type(found) == "table" then
            chosen = found
            break
        end
    end
end

texts.language = language

-- The text for `key` with {1}, {2}... replaced by the extra arguments.
function texts.t(key, ...)
    local text = chosen[key] or english[key] or key
    local args = { ... }
    return (text:gsub("{(%d+)}", function(index)
        local value = args[tonumber(index)]
        return value == nil and "" or tostring(value)
    end))
end

return texts
