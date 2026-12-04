-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder under Meitou: the entry point for its built-in KenshiLua host. The C# mod (meitou/) exposes facts and applies
-- the answers; the decisions are made here, from the same config as the RE_Kenshi build. The C# calls these globals.

local config = require("townbuilder.config")

-- Meitou's Settings > Mods menu holds the switches; the C# tells us when one changes (and once at the start).
function TownBuilder_SettingChanged(key, value)
    config[key] = value and true or false
end

-- The ghost stands inside a town that is not the player's: may the click place a building here?
function TownBuilder_PlacementCandidate(x, z)
    return config.CLICK_PLACEMENT
end

-- A building site was placed inside a town: should it join that town instead of founding an outpost?
function TownBuilder_JoinTown(record, townName)
    return config.FIX_OUTPOST
end

KenshiLua.log("TownBuilder (Lua): host=" .. tostring(townbuilder.host()) .. ", answering placement and join-town")
