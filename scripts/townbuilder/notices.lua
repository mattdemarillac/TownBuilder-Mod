-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- On-screen messages while placing: a one-time tip and a "you are in <town>" notice.
-- Reads only plain text stored by placement.lua, never the preview object itself.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
log.module("notices")
local util = require("townbuilder.util")
local state = require("townbuilder.state")

local notice = { town = nil, at = -100 }
-- the tip shows once per build-mode session
local hintShown, lastActive = false, -100

log.on("MainBarGUI::_NV_update", function(self)
    -- the tips talk about clicking to place inside a town: only true while click placement is on
    if not config.SHOW_TOWN_NOTICE or not config.CLICK_PLACEMENT then
        return
    end
    log.traceFirst("tick", "hook: MainBarGUI update fired (notice handler)", 2)
    local now = util.now()
    -- no live preview: not placing (or just confirmed)
    if (now - state.hoverAt) > 0.3 then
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
        log.notify("Town Builder: click to place a building inside a town")
        -- hold the town notice back for a moment so the tip is readable
        notice.at = util.now()
    end
    local name = state.hoverName
    if name ~= nil and (util.now() - notice.at) > 3 and (name ~= notice.town or (util.now() - notice.at) > 6) then
        log.notify("Town Builder: you are in " .. name .. " - click to place here")
        notice.at = util.now()
        notice.town = name
    end
    if name == nil then
        notice.town = nil
    end
end)
