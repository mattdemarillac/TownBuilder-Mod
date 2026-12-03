-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder: build inside existing towns, without creating a player outpost.
-- Entry point only. The logic lives in scripts/townbuilder/*.lua (loaded with require):
--   config     settings (and the optional TownBuilder_config.txt)
--   log        trace file, KenshiLua log, on-screen messages, crash-guarded hook registration
--   util       small helpers for times, positions and descriptions
--   state      state shared between the modules
--   placement  build-mode hooks and the Insert key
--   notices    "press Insert" tip and "you are in <town>" messages
--   fix        the outpost fix: move the building to the real town, delete the temporary outpost
--   ownership  quiet ownership / import logging

local config = require("townbuilder.config")
local log = require("townbuilder.log")

log.logEnvironment()

-- Load each module; if one fails, say so loudly and carry on with the rest.
for _, name in ipairs({ "placement", "fix", "notices", "ownership" }) do
    if name ~= "ownership" or config.LOG_OWNERSHIP then
        local ok, err = pcall(require, "townbuilder." .. name)
        if not ok then
            log.dbg("FAILED to load module '" .. name .. "': " .. tostring(err))
        end
    end
end

log.dbg("loaded (place key = Insert)")
