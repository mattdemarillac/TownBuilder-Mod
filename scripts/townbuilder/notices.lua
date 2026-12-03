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

-- On-screen messages while placing: a one-time "press Insert" tip and a "you are in <town>" notice.
-- Reads only plain text stored by placement.lua, never the preview object itself.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
local util = require("townbuilder.util")
local state = require("townbuilder.state")

local notice = { town = nil, at = -100 }
-- the "press Insert" tip shows once per build-mode session
local hintShown, lastActive = false, -100

log.on("MainBarGUI::_NV_update", function(self)
    if not config.SHOW_TOWN_NOTICE then
        return
    end
    log.traceFirst("tick", "hook: MainBarGUI update fired (notice handler)", 2)
    local now = util.now()
    -- no live preview: not placing (or just confirmed)
    if (now - state.hoverAt) > 0.3 then
        notice.town = nil
        -- left build mode: the tip shows again next time
        if (now - lastActive) > 5 then
            hintShown = false
        end
        return
    end
    lastActive = now
    if not hintShown then
        hintShown = true
        log.notify("Town Builder: press Insert to place a building inside a town")
        -- hold the town notice back for a moment so the tip is readable
        notice.at = util.now()
    end
    local name = state.hoverName
    if name ~= nil and (util.now() - notice.at) > 3 and (name ~= notice.town or (util.now() - notice.at) > 6) then
        log.notify("Town Builder: you are in " .. name .. " - press Insert to place here")
        notice.at = util.now()
        notice.town = name
    end
    if name == nil then
        notice.town = nil
    end
end)
