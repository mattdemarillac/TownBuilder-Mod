-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driving port: the player changes the domain's settings (shared/config.lua). On the original game that is the F8 window
-- (internal/menu.lua, KenshiLua MyGUI); MeitouClient holds the switches in its own Settings > Mods and pushes each change through
-- for_running's "setting" event.

local settings = {}

function settings.install()
    require("townbuilder.infrastructure.menu")
end

return settings
