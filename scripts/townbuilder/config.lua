-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder settings. Flip a flag here.

local settings = {
    -- quiet ownership logging: import events + faction *changes* only
    LOG_OWNERSHIP = true,
    -- on-screen tip, "you are in <town>" and confirmation messages
    SHOW_TOWN_NOTICE = true,

    -- write breadcrumbs to TownBuilder_trace.log (survives a hard crash; the KenshiLua log may not)
    TRACE = true,
    TRACE_FILE = "TownBuilder_trace.log",

    -- a plain click may place a building where the game says "too close to a town" (needs TownBuilderNative.dll)
    CLICK_PLACEMENT = true,

    -- move the building to the real town
    FIX_OUTPOST = true,
    -- hand the outpost's building visuals (interior etc.) to the real town before deleting it
    MOVE_VISUALS = true,
    -- then delete the outpost this placement created (set false if it crashes)
    DESTROY_OUTPOST = true,
}

return settings
