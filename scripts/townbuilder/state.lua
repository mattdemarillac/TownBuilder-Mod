-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Mutable state shared between the TownBuilder modules.

local util = require("townbuilder.util")

local state = {
    -- the town under the preview, looked up while the preview is alive and stored as plain text
    hoverName = nil,
    hoverAt = -100,
    hoverLookupAt = -100,

    -- placements we forced (by a click) and not yet confirmed: each {x, z, at}. Several ghosts can be placed
    -- before one confirm; only buildings that load next to one of these are treated as "new".
    placements = {},
    placedAt = -100,
    -- when any build was last confirmed (for comparing with vanilla placements)
    confirmAt = -100,

    -- the temporary outpost's Town was constructed at this time
    townBornAt = -100,
    -- buildings waiting for the town fix (one confirm can create many), and when the last one loaded
    pendingBuildings = {},
    pendingAt = 0,

    -- construction watches (see fix.lua): how long until a builder shows up, and whether progress starts
    buildWatches = {},
    -- the first normally-placed building after a confirm is watched as a control sample
    vanillaWatched = false,
}

-- Remember one forced placement ({x, y, z} or nil if the position could not be read).
function state.addPlacement(pos)
    local now = util.now()
    state.placedAt = now
    local kept = {}
    for _, placement in ipairs(state.placements) do
        if now - placement.at < 600 then
            kept[#kept + 1] = placement
        end
    end
    state.placements = kept
    if pos then
        kept[#kept + 1] = { x = pos.x, z = pos.z, at = now }
    end
end

-- Distance from `pos` to the closest remembered placement, or nil if there are none.
function state.distanceToPlacement(pos)
    local best
    for _, placement in ipairs(state.placements) do
        local distance = util.distBetween(pos, placement)
        if distance and (best == nil or distance < best) then
            best = distance
        end
    end
    return best
end

-- A forced placement is waiting to be built: from the moment it was placed, and again from the confirm
-- (ghosts can sit unconfirmed for a while), for 8 seconds.
function state.recent()
    if #state.placements == 0 then
        return false
    end
    return (util.now() - math.max(state.placedAt, state.confirmAt)) < 8
end

-- One confirm = one fix; never let a later building load be mistaken for it.
function state.consumePlacement()
    state.placedAt, state.townBornAt, state.pendingBuildings, state.placements = -100, -100, {}, {}
end

return state
