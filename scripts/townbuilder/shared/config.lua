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
    -- at session start a trace file bigger than MAX is cut down to its newest KEEP bytes
    TRACE_MAX_BYTES = 1048576,
    TRACE_KEEP_BYTES = 262144,

    -- a plain click may place a building where the game says "too close to a town" (needs TownBuilderNative.dll)
    CLICK_PLACEMENT = true,
    FORCE_PLACEMENT = false, -- place on click even where the game's own check refuses (only after every other check passed)

    -- bailiff visits: the faction that owns a town you build in sends a tribute collector (F8 switch)
    BAILIFF = false,

    -- people fetch food from your barrels in a town you build in (the game gives no food run in another faction's town unless you own a
    -- house there; this lets your buildings count. Needs the native plugin, or MeitouClient)
    FOOD_RUNS = true,

    -- move the building to the real town
    FIX_OUTPOST = true,
    -- hand the outpost's building visuals (interior etc.) to the real town before deleting it
    MOVE_VISUALS = true,
    -- then delete the outpost this placement created (set false if it crashes)
    DESTROY_OUTPOST = true,
    -- tell Engineers to look for work again (once per unfinished building): when a building is placed, and when one turns up later
    WAKE_ENGINEERS = true,
    -- how often (seconds) towns near an Engineer are checked for unfinished buildings it has not been told about
    ENGINEER_CHECK_SECONDS = 10,
    -- stopgap, superseded by the retarget above: after the move, give the player's Engineers a build order on the new building (the game only offers the site to
    -- them through the outpost, which is deleted)
    ASSIGN_BUILDERS = false,
    -- only Engineers this close (game units) to the site are sent
    BUILDER_RANGE = 3000,
}

-- Options the in-game menu (F8) can change, and where it saves them. A saved value overrides the default above.
-- OIS key code of the menu hotkey. Optional: a line  MENU_KEY=67  in TownBuilder_settings.txt (Kenshi folder) overrides it.
-- Full list: osi-keycodes.md in the repo. OIS codes: F8 66, F9 67, F10 68, F11 87, F12 88, Insert 210, Delete 211, Home 199, End 207
-- (letters: Q 16 W 17 E 18 R 19 T 20 Y 21 U 22 I 23 O 24 P 25, A 30 S 31 D 32 F 33 G 34 H 35 J 36 K 37 L 38,
-- Z 44 X 45 C 46 V 47 B 48 N 49 M 50). Kenshi binds most letters, so an F-key is the safe choice.
settings.MENU_KEY = 66 -- F8
settings.SETTINGS_FILE = "TownBuilder_settings.txt"
-- settings the logs report besides the menu's (log.settings): not in the F8 menu, but MeitouClient's menu changes them
settings.ALSO_LOGGED = { "FOOD_RUNS" }
settings.MENU_OPTIONS = {
    { key = "CLICK_PLACEMENT" },
    { key = "FORCE_PLACEMENT" },
    { key = "SHOW_TOWN_NOTICE" },
    { key = "FIX_OUTPOST" },
    { key = "BAILIFF" },
    { key = "DEV_MODE" },
}

-- Load saved choices (lines of KEY=true|false); unknown keys are ignored.
pcall(function()
    local file = io.open(settings.SETTINGS_FILE, "r")
    if not file then
        return
    end
    for line in file:lines() do
        local keyCode = line:match("^%s*MENU_KEY%s*=%s*(%d+)%s*$")
        if keyCode then
            settings.MENU_KEY = tonumber(keyCode)
        end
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
        file:write("MENU_KEY=" .. tostring(settings.MENU_KEY) .. "\n")
        for _, option in ipairs(settings.MENU_OPTIONS) do
            file:write(option.key .. "=" .. tostring(settings[option.key] and true or false) .. "\n")
        end
        file:close()
    end)
    return ok
end

return settings
