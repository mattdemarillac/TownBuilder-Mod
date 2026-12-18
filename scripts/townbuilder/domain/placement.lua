-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The placement rules: may a click place a building where the game says "too close to a town", and does a building placed inside a
-- town join it instead of founding an outpost. Pure: given the towns around the spot and the settings, the answer.
--   towns: { {name, radius, distance, playerOwned, nest, faction} }, or nil when the game asks only once it already knows the spot is
--   inside such a town. settings: { CLICK_PLACEMENT, FORCE_PLACEMENT, FIX_OUTPOST } (shared/config.lua).

local placement = {}

-- Whether any of the towns around the spot belongs to someone else (not yours, not a nest): only then is there anything to lift.
function placement.foreignAround(towns)
    if towns == nil then
        return true
    end
    for _, town in ipairs(towns) do
        if not town.nest and not town.playerOwned then
            return true
        end
    end
    return false
end

-- May the click place here -> allow, force (skip the game's final check)
function placement.place(towns, settings)
    if not placement.foreignAround(towns) then
        return false, false
    end
    return settings.CLICK_PLACEMENT, settings.FORCE_PLACEMENT
end

-- Should a building placed here join the town instead of founding an outpost
function placement.join(towns, settings)
    if not placement.foreignAround(towns) then
        return false
    end
    return settings.FIX_OUTPOST
end

return placement
