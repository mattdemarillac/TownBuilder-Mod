-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The placement rules: may a click place a building where the game says "too close to a town", and does a building placed inside a
-- town join it instead of founding an outpost. The game asks through the port for_placing (questions "placement" and "join"); the answers come
-- from the settings, so changing a rule never needs a DLL rebuilt.

local config = require("townbuilder.domain.config")
local placing = require("townbuilder.ports.for_placing")
local running = require("townbuilder.ports.for_running")
running.module("placement")

-- Whether any of the towns around the spot belongs to someone else (not yours, not a nest): only then is there anything to lift.
-- No list means the game asked only once it already knew the spot is inside such a town.
local function foreignAround(towns)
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

placing.answer("placement", function(towns)
    if not foreignAround(towns) then
        return false, false
    end
    return config.CLICK_PLACEMENT, config.FORCE_PLACEMENT
end)

placing.answer("join", function(towns)
    if not foreignAround(towns) then
        return false
    end
    return config.FIX_OUTPOST
end)

-- The game's own menu changed a value (MeitouClient's Settings > Mods holds them; the original game has the F8 menu instead).
running.on("setting", function(key, value)
    config[key] = value and true or false
end)

return {}
