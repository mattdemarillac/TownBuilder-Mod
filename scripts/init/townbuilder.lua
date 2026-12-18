-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder: build inside existing towns, without creating a player outpost.
-- Entry point. Hexagonal, all under scripts/townbuilder/ (ARCHITECTURE.md):
--   domain/   the rules and settings; it reaches the game only through the ports
--     config     settings
--     log        trace file, log, on-screen messages
--     util       time and distance helpers
--     texts      everything the player reads (lang/*.lua)
--     placement  the placement rules: click placement inside towns, joining a town instead of founding an outpost
--     notices    placement tip and "you are in <town>" messages
--     events     event framework (events/*.lua; the bailiff): when, where, outcomes
--     food       which towns you build in count for the game's food-run rule (where the game offers it)
--     probe      developer probe file (Developer mode)
--   ports/    the interface to the game, named for what each is for (for_*.lua), written on KenshiLua's API and the native plugin's
--             TownBuilder_* functions and events. Those are the definitions: the original game has them, MeitouClient's C# mod provides
--             the same. ports/internal/ holds the KenshiLua code behind them (towns, campaigns, records, the outpost fix, the F8 menu).

local log = require("townbuilder.domain.log")
log.start()

-- the domain; if a module fails, say so loudly and carry on with the rest
for _, name in ipairs({ "placement", "notices", "events", "food", "probe" }) do
    local ok, err = pcall(require, "townbuilder.domain." .. name)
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
