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

-- Mutable state shared between the TownBuilder modules.

local util = require("townbuilder.util")

local state = {
    -- the PreviewBuilding Insert will place, and when we last saw it (observed only, never altered)
    current = nil,
    currentAt = 0,

    -- the town under the preview, looked up while the preview is alive and stored as plain text
    hoverName = nil,
    hoverAt = -100,
    hoverLookupAt = -100,

    -- placement we made with Insert: when, and where ({x,y,z}) so only that building is treated as "new"
    placedAt = -100,
    placedPos = nil,
    -- when any build was last confirmed (for comparing with vanilla placements)
    confirmAt = -100,

    -- the temporary outpost's Town was constructed at this time
    townBornAt = -100,
    -- building waiting for the town fix, and when it loaded
    pendingBuilding = nil,
    pendingAt = 0,

    -- {building=building, untilTime=time, nextAt=time}: periodic construction-state log after a fix
    buildWatch = nil,
}

-- A placement of ours happened within the last 8 seconds.
function state.recent()
    return (util.now() - state.placedAt) < 8
end

-- One placement = one fix; never let a later building load be mistaken for it.
function state.consumePlacement()
    state.placedAt, state.townBornAt, state.pendingBuilding, state.placedPos = -100, -100, nil, nil
end

return state
