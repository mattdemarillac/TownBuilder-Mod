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
