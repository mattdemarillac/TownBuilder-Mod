-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder settings. Flip a flag here.

local settings = {
    -- developer mode: hot reload plus the probe file (F8 switch)
    DEV_MODE = false,

    -- quiet ownership logging: import events + faction *changes* only
    LOG_OWNERSHIP = true,
    -- on-screen tip, "you are in <town>" and confirmation messages
    SHOW_TOWN_NOTICE = true,

    -- write breadcrumbs to TownBuilder_trace.log (survives a hard crash; the KenshiLua log may not)
    TRACE = true,
    TRACE_FILE = "TownBuilder_trace.log",

    -- a plain click may place a building where the game says "too close to a town" (needs TownBuilderNative.dll)
    CLICK_PLACEMENT = true,
    FORCE_PLACEMENT = false, -- place on click even where the game's own check refuses (only after every other check passed)

    -- bailiff visits: the faction that owns a town you build in sends a tribute collector (F8 switch)
    BAILIFF = false,

    -- move the building to the real town
    FIX_OUTPOST = true,
    -- hand the outpost's building visuals (interior etc.) to the real town before deleting it
    MOVE_VISUALS = true,
    -- then delete the outpost this placement created (set false if it crashes)
    DESTROY_OUTPOST = true,
}

-- Options the in-game menu (F8) can change, and where it saves them. A saved value overrides the default above.
settings.MENU_KEY = 66 -- OIS key code of the menu hotkey (66 = F8)
settings.SETTINGS_FILE = "TownBuilder_settings.txt"
settings.MENU_OPTIONS = {
    { key = "CLICK_PLACEMENT", label = "Place on click inside towns" },
    { key = "FORCE_PLACEMENT", label = "Force placement past the game's check" },
    { key = "SHOW_TOWN_NOTICE", label = "Town notices" },
    { key = "FIX_OUTPOST", label = "Move building to real town" },
    { key = "BAILIFF", label = "Bailiff visits (tribute)" },
    { key = "DEV_MODE", label = "Developer mode (hot reload + probe file)" },
}

-- Load saved choices (lines of KEY=true|false); unknown keys are ignored.
pcall(function()
    local file = io.open(settings.SETTINGS_FILE, "r")
    if not file then
        return
    end
    for line in file:lines() do
        local key, value = line:match("^%s*([%w_]+)%s*=%s*(%a+)%s*$")
        for _, option in ipairs(settings.MENU_OPTIONS) do
            if option.key == key and (value == "true" or value == "false") then
                settings[key] = (value == "true")
            end
        end
    end
    file:close()
end)

function settings.save()
    local ok = pcall(function()
        local file = assert(io.open(settings.SETTINGS_FILE, "w"))
        for _, option in ipairs(settings.MENU_OPTIONS) do
            file:write(option.key .. "=" .. tostring(settings[option.key] and true or false) .. "\n")
        end
        file:close()
    end)
    return ok
end

return settings
