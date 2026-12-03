-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder settings. Flip a flag here, or override PLACE_KEY from TownBuilder_config.txt.

local settings = {
    -- quiet ownership logging: import events + faction *changes* only
    LOG_OWNERSHIP = true,
    -- on-screen tip, "you are in <town>" and confirmation messages
    SHOW_TOWN_NOTICE = true,
    -- OIS KC_INSERT: press while a build preview is shown to place it anyway
    PLACE_KEY = 210,
    -- only act on a preview seen this recently (guards against stale pointers)
    FRESH_SECONDS = 0.5,

    -- write breadcrumbs to TownBuilder_trace.log (survives a hard crash; the KenshiLua log may not)
    TRACE = true,
    TRACE_FILE = "TownBuilder_trace.log",

    -- move the building to the real town
    FIX_OUTPOST = true,
    -- EXPERIMENT: also take the building off the outpost's list and add it to the real town's list
    -- (Town:removeBuilding / Town:addBuilding), in case the game only looks at the town's own list
    REGISTER_WITH_TOWN = false,
    -- hand the outpost's building visuals (interior etc.) to the real town before deleting it
    MOVE_VISUALS = true,
    -- then delete the outpost this placement created (set false if it crashes)
    DESTROY_OUTPOST = true,
}

-- Optional TownBuilder_config.txt (in the Kenshi folder) with a line like  PLACE_KEY=211  to rebind the key
-- (OIS codes: Insert 210, Delete 211, F8 66, F9 67). Useful if Insert clashes with another mod.
pcall(function()
    local file = io.open("TownBuilder_config.txt", "r")
    if not file then
        return
    end
    for line in file:lines() do
        local keyCode = line:match("^%s*PLACE_KEY%s*=%s*(%d+)")
        if keyCode then
            settings.PLACE_KEY = tonumber(keyCode)
        end
    end
    file:close()
end)

return settings
