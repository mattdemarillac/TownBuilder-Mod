-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder: build inside existing towns, without creating a player outpost.
-- Entry point only. Hexagonal (ARCHITECTURE.md): the core decides, the host port (townbuilder/host.lua) is its only way to the game,
-- and an adapter implements the port for each game (townbuilder/adapters/kenshi, townbuilder/adapters/meitou).
-- The core, in scripts/townbuilder/ (loaded with require):
--   config     settings
--   log        trace file, log, on-screen messages
--   util       time and distance helpers
--   texts      everything the player reads (lang/*.lua)
--   placement  the placement rules: click placement inside towns, joining a town instead of founding an outpost
--   notices    placement tip and "you are in <town>" messages
--   events     event framework (events/*.lua; the bailiff): when, where, outcomes
--   food       which towns you build in count for the game's food-run rule (where the host can apply it)
--   probe      developer probe file (Developer mode)

local log = require("townbuilder.log")
log.start()

local host = require("townbuilder.host")

-- Load each module; if one fails, say so loudly and carry on with the rest.
for _, name in ipairs({ "placement", "notices", "events", "food", "probe" }) do
    local ok, err = pcall(require, "townbuilder." .. name)
    if not ok then
        log.dbg("FAILED to load module '" .. name .. "': " .. tostring(err))
    end
end

-- then the adapter's own modules (hooks the core does not know about: the outpost fix, the F8 menu...)
local ok, err = pcall(host.start)
if not ok then
    log.dbg("FAILED to start the " .. tostring(host.name) .. " adapter: " .. tostring(err))
end

log.dbg("loaded (" .. tostring(host.name) .. ")")
