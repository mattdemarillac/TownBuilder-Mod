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

-- Build-mode hooks: track the active preview, and the Insert key that places it inside a town.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
local util = require("townbuilder.util")
local state = require("townbuilder.state")

local on, dbg, trace = log.on, log.dbg, log.trace

-- Observer only: records which preview is active (placePreview does NOT fire in the normal build flow,
-- this does). It never changes the game's answer: it always returns nil.
-- The town under the preview is looked up HERE, while the preview is known to be alive, and stored as plain
-- text. The per-frame tick in notices.lua never touches the preview object (it can be destroyed between
-- frames, e.g. when a normal settlement is confirmed, and reading a destroyed object crashes the game).
on("PreviewBuilding::_NV_placementVerification", function(self, defaultVal)
    log.traceFirst("verify", "hook: placementVerification fired (defaultVal=" .. tostring(defaultVal) .. ")")
    local seenAt = util.now()
    state.current, state.currentAt = self, seenAt
    state.hoverAt = seenAt
    if config.SHOW_TOWN_NOTICE and (seenAt - state.hoverLookupAt) > 0.2 then
        state.hoverLookupAt = seenAt
        local name
        pcall(function()
            local town = getSharedKing().townList:getNearestWithinItsRadius(self:getPosition(), true)
            if town ~= nil then
                local okName, townName = pcall(function()
                    return town:getName()
                end)
                if okName and townName ~= nil and townName ~= "Nowhere" then
                    name = tostring(townName)
                end
            end
        end)
        state.hoverName = name
    end
    return nil
end)

-- The preview Insert will place; only observed, never altered.
on("PreviewBuilding::_NV_placePreview", function(self, pos, rot, floor)
    log.traceFirst("placePreview", "hook: placePreview fired")
    state.current, state.currentAt = self, util.now()
end)

on("PreviewBuilding::_NV_placeFinalPreviewBuilding", function(self)
    state.current, state.hoverName, state.hoverAt = nil, nil, -100
    dbg("placeFinalPreviewBuilding " .. util.flags(self))
end)

-- Insert: place the preview even where the game says "too close to another town".
on("InputHandler::keyDownEvent", function(self, key)
    if key ~= config.PLACE_KEY then
        return
    end
    trace("key: place key pressed (" .. tostring(key) .. ")")
    if state.current == nil or (util.now() - state.currentAt) > config.FRESH_SECONDS then
        dbg("place key: no fresh preview (is build mode active?)")
        return
    end
    local preview = state.current
    state.current = nil
    local ok, err = pcall(function()
        if not preview:placementVerification() then
            error("verification failed")
        end
        dbg("place key: placing " .. util.flags(preview))
        state.placedAt = util.now()
        state.placedPos = util.posOf(preview)
        trace("place key: placedPos=" .. (state.placedPos and (state.placedPos.x .. "," .. state.placedPos.z) or "nil"))
        preview:placeFinalPreviewBuilding()
    end)
    dbg("place key result: " .. tostring(ok) .. " " .. tostring(err))
end)

on("BuildModeWindow::confirm", function(self, widget)
    state.confirmAt = util.now()
    -- preview is about to be destroyed: forget it
    state.current, state.hoverName, state.hoverAt = nil, nil, -100
    dbg("BuildModeWindow::confirm")
end)
