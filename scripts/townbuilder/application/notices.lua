-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- On-screen messages while placing: a one-time tip and a "you are in <town>" notice. What is being placed, and where, comes from the
-- game (world.placing); this decides what to say and when.

local config = require("townbuilder.shared.config")
local log = require("townbuilder.shared.log")
local running = require("townbuilder.ports.for_running")
local world = require("townbuilder.ports.for_reading_the_world")
running.module("notices")
local util = require("townbuilder.shared.util")
local texts = require("townbuilder.shared.texts")

local notice = { town = nil, at = -100 }
-- the tip shows once per build-mode session
local hintShown, lastActive = false, -100

running.on("tick", function()
    -- the tips talk about clicking to place inside a town: only true while click placement is on
    if not config.SHOW_TOWN_NOTICE or not config.CLICK_PLACEMENT then
        return
    end
    log.traceFirst("tick", "hook: tick fired (notice handler)", 2)
    local now = util.now()
    local placing = world.placing()
    if placing == nil then
        notice.town = nil
        -- left build mode: the tip shows again next time
        if (now - lastActive) > 5 then
            hintShown = false
        end
        return
    end
    lastActive = now
    if not hintShown then
        hintShown = true
        log.notify(texts.t("notice.clickToPlace"))
        -- hold the town notice back for a moment so the tip is readable
        notice.at = util.now()
    end
    local name = placing.town
    if name ~= nil and (util.now() - notice.at) > 3 and (name ~= notice.town or (util.now() - notice.at) > 6) then
        log.notify(texts.t("notice.inTown", name))
        notice.at = util.now()
        notice.town = name
    end
    if name == nil then
        notice.town = nil
    end
end)

return {}
