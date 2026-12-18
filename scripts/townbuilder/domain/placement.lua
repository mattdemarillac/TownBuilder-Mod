-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The placement rules: may a click place a building where the game says "too close to a town", does a building placed inside a
-- town join it instead of founding an outpost, and may a building of yours there be dismantled. Pure: given the towns around the spot,
-- the facts the game reports and the settings, the answer.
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

-- May the click place here -> allow, force (place even if the game's final check refuses). That check can refuse a building that only
-- the collision flag holds back (small ones such as campfires inside a town) once every other check passed: those are placed too.
--   facts: { collisionOnly } or nil
function placement.place(towns, settings, facts)
    if not placement.foreignAround(towns) then
        return false, false
    end
    return settings.CLICK_PLACEMENT, settings.FORCE_PLACEMENT or (facts ~= nil and facts.collisionOnly == true)
end

-- May the game's "cannot dismantle" be lifted: the game says no to any building in a town that is not your outpost, yours included.
--   facts: { yours }
function placement.dismantle(facts)
    return facts ~= nil and facts.yours == true
end

-- Should a building placed here join the town instead of founding an outpost
function placement.join(towns, settings)
    if not placement.foreignAround(towns) then
        return false
    end
    return settings.FIX_OUTPOST
end

return placement
