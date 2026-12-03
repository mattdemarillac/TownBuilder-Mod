-- TownBuilder - build inside existing towns in Kenshi
-- Copyright (C) 2026 Matthew de Marillac
--
-- This program is free software: you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation, either version 3 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with this program.  If not, see <https://www.gnu.org/licenses/>.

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
