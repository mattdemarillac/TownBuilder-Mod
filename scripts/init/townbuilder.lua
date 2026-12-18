-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder: build inside existing towns, without creating a player outpost.
-- Entry point. The scripts are layered (ARCHITECTURE.md), all under scripts/townbuilder/:
--   domain/          the rules, pure: no game, no ports (placement, visits, the events in events/)
--   application/     the use cases: they drive the rules through the ports (placement answers, notices, the event scheduler, food,
--                    the developer probe)
--   ports/           for_*.lua: the interface to the game, written on KenshiLua's API and the native plugin's TownBuilder_* functions
--                    and events. Those are the definitions: the original game has them, MeitouClient's C# mod provides the same
--   infrastructure/  the KenshiLua code behind the ports (towns, campaigns, records, the outpost fix, the F8 menu, the debugger)
--   shared/          used by every layer: settings (config), log, texts and lang/, time and distance helpers (util)

local log = require("townbuilder.shared.log")
log.start()

-- the use cases; if a module fails, say so loudly and carry on with the rest
for _, name in ipairs({ "placement", "notices", "events", "food", "probe" }) do
    local ok, err = pcall(require, "townbuilder.application." .. name)
    if not ok then
        log.dbg("FAILED to load module '" .. name .. "': " .. tostring(err))
    end
end

-- the ports' own hooks on the game (learning towns as buildings load, the race override, the native plugin's events, the outpost fix,
-- the F8 menu, diagnostics)
for _, name in ipairs({ "for_developing", "for_reading_the_world", "for_holding_events", "for_placing", "for_changing_settings" }) do
    local ok, err = pcall(function()
        require("townbuilder.ports." .. name).install()
    end)
    if not ok then
        log.dbg("FAILED to install port '" .. name .. "': " .. tostring(err))
    end
end

log.dbg("loaded")
