-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder: build inside existing towns, without creating a player outpost.
-- Entry point and composition root. Hexagonal, ports and adapters (ARCHITECTURE.md), all under scripts/townbuilder/:
--   domain/    the hexagon: every rule and setting, pure Lua, no game objects
--     config     settings
--     log        trace file, log, on-screen messages
--     util       time and distance helpers
--     texts      everything the player reads (lang/*.lua)
--     placement  the placement rules: click placement inside towns, joining a town instead of founding an outpost
--     notices    placement tip and "you are in <town>" messages
--     events     event framework (events/*.lua; the bailiff): when, where, outcomes
--     food       which towns you build in count for the game's food-run rule (where the game can apply it)
--     probe      developer probe file (Developer mode)
--   ports/     the contracts the domain owns, named for what they are for (for_*.lua); adapter.lua binds them to the running game
--   adapters/  outside the hexagon, one per game: kenshilua (+ TownBuilderNative.dll), meitou (+ TownBuilderMeitou.dll)

local log = require("townbuilder.domain.log")
log.start()

-- the adapter for the game that is running (the ports call it)
local adapter = require("townbuilder.ports.adapter")

-- the domain; if a module fails, say so loudly and carry on with the rest
for _, name in ipairs({ "placement", "notices", "events", "food", "probe" }) do
    local ok, err = pcall(require, "townbuilder.domain." .. name)
    if not ok then
        log.dbg("FAILED to load module '" .. name .. "': " .. tostring(err))
    end
end

-- then the adapter's own modules (what only the game side does: the outpost fix, the F8 menu...)
local ok, err = pcall(adapter.start)
if not ok then
    log.dbg("FAILED to start the " .. tostring(adapter.name) .. " adapter: " .. tostring(err))
end

log.dbg("loaded (" .. tostring(adapter.name) .. ")")
