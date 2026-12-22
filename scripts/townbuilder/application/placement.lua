-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Placement, the use case: the game asks through the port for_placing (questions "placement", "join" and "dismantle") and the rules
-- (domain/placement.lua) answer from the settings, so changing a rule never needs a DLL rebuilt. A setting changed in the game's own
-- menu (for_running "setting") updates them.

local config = require("townbuilder.shared.config")
local log = require("townbuilder.shared.log")
local rules = require("townbuilder.domain.placement")
local placing = require("townbuilder.ports.for_placing")
local running = require("townbuilder.ports.for_running")
running.module("placement")

placing.answer("placement", function(towns, facts)
    return rules.place(towns, config, facts)
end)

placing.answer("join", function(towns)
    return rules.join(towns, config)
end)

placing.answer("dismantle", function(_, facts)
    return rules.dismantle(facts)
end)

-- The game's own menu changed a value (MeitouClient's Settings > Mods holds them; the original game has the F8 menu instead).
running.on("setting", function(key, value)
    local before = config[key]
    config[key] = value and true or false
    if before ~= config[key] then
        log.settings(key .. " changed in the game's menu")
    end
end)

return {}
