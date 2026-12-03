-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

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

    -- construction watches (see fix.lua): how long until a builder shows up, and whether progress starts
    buildWatches = {},
    -- the first normally-placed building after a confirm is watched as a control sample
    vanillaWatched = false,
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
