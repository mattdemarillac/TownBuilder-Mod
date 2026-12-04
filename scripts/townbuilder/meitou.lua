-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder under Meitou: the entry point for its built-in KenshiLua host. The C# mod (meitou/) exposes facts
-- (townbuilder.townsAt: the towns whose radius holds the point) and applies the answers; the decisions are made here, from
-- the same config as the RE_Kenshi build. The C# calls these globals.

local config = require("townbuilder.config")

-- A town the player does not own and that is not a nest: somewhere a building may be put without founding an outpost.
local function foreignTownAt()
    for _, town in ipairs(townbuilder.townsAt()) do
        if not town.nest and not town.playerOwned then
            return town
        end
    end
    return nil
end

-- Meitou's Settings > Mods menu holds the switches; the C# tells us when one changes (and once at the start).
function TownBuilder_SettingChanged(key, value)
    config[key] = value and true or false
end

-- The game says "too close to a town". May the click place a building here anyway?
function TownBuilder_PlacementCandidate(x, z)
    return config.CLICK_PLACEMENT and foreignTownAt() ~= nil
end

-- A building site was placed. Should it join the town it stands in instead of founding an outpost?
function TownBuilder_JoinTown(record, x, z)
    return config.FIX_OUTPOST and foreignTownAt() ~= nil
end

KenshiLua.log("TownBuilder (Lua): host=" .. tostring(townbuilder.host()) .. ", deciding placement and join-town")
