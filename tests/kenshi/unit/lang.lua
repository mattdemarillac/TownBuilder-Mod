-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- texts.lua: the language comes from settings.cfg; a language file by full code or by language; a missing text falls back to
-- English; placeholders.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
require("world")(root)

local function language(code)
    local f = io.open("settings.cfg", "w")
    if code then
        f:write("width=1920\nlanguage = " .. code .. "\n")
    end
    f:close()
    for name in pairs(package.loaded) do
        if name:find("^townbuilder%.domain%.texts") or name:find("^townbuilder%.domain%.lang") then
            package.loaded[name] = nil
        end
    end
    return require("townbuilder.domain.texts")
end

local en = require("townbuilder.domain.lang.en")
-- the first key (sorted: pairs has no stable order) whose English text has {1} and no other placeholder
local keys = {}
for k in pairs(en) do keys[#keys + 1] = k end
table.sort(keys)
local key
for _, k in ipairs(keys) do
    local v = en[k]
    if type(v) == "string" and v:find("{1}", 1, true) and not v:find("{[2-9]}") then key = k break end
end
assert(key, "an English text with a placeholder")

for _, code in ipairs({ "de_DE", "es_ES", "fr_FR", "ja_JP", "ko_KR", "pt_BR", "ru_RU", "zh_CN" }) do
    local texts = language(code)
    local file = require("townbuilder.domain.lang." .. code)
    local text = texts.t(key, "X")
    t.ok(text:find("X", 1, true) ~= nil and not text:find("{1}", 1, true), code .. ": the placeholder is filled")
    t.eq(text, (file[key] or en[key]):gsub("{1}", "X"), code .. ": its own text, or English where it has none")
end

-- no de_AT.lua and no de.lua: English
t.eq(language("de_AT").t(key, "Y"), (en[key]:gsub("{1}", "Y")), "de_AT: neither de_AT.lua nor de.lua, so English")
t.eq(language("en_US").language, "en_US", "en_US: English, no lookup")
t.eq(language(nil).language, "en_GB", "no language line: en_GB")
t.eq(language("xx").t(key, "Z"), (en[key]:gsub("{1}", "Z")), "a code without a region and no file: English")
t.eq(language("de_DE").t("no such key"), "no such key", "a key no language has: the key itself")
t.ok(not language("en_GB").t(key):find("{", 1, true), "a missing argument: the placeholder becomes empty")
t.done()
