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
local S = require("townbuilder.state")

local on, dbg, trace = log.on, log.dbg, log.trace

-- Observer only: records which preview is active (placePreview does NOT fire in the normal build flow,
-- this does). It never changes the game's answer: it always returns nil.
-- The town under the preview is looked up HERE, while the preview is known to be alive, and stored as plain
-- text. The per-frame tick in notices.lua never touches the preview object (it can be destroyed between
-- frames, e.g. when a normal settlement is confirmed, and reading a destroyed object crashes the game).
on("PreviewBuilding::_NV_placementVerification", function(self, defaultVal)
    log.traceFirst("verify", "hook: placementVerification fired (defaultVal=" .. tostring(defaultVal) .. ")")
    local t0 = util.now()
    S.current, S.currentAt = self, t0
    S.hoverAt = t0
    if config.SHOW_TOWN_NOTICE and (t0 - S.hoverLookupAt) > 0.2 then
        S.hoverLookupAt = t0
        local name
        pcall(function()
            local t = getSharedKing().townList:getNearestWithinItsRadius(self:getPosition(), true)
            if t ~= nil then
                local okn, n = pcall(function()
                    return t:getName()
                end)
                if okn and n ~= nil and n ~= "Nowhere" then
                    name = tostring(n)
                end
            end
        end)
        S.hoverName = name
    end
    return nil
end)

-- The preview Insert will place; only observed, never altered.
on("PreviewBuilding::_NV_placePreview", function(self, pos, rot, floor)
    log.traceFirst("placePreview", "hook: placePreview fired")
    S.current, S.currentAt = self, util.now()
end)

on("PreviewBuilding::_NV_placeFinalPreviewBuilding", function(self)
    S.current, S.hoverName, S.hoverAt = nil, nil, -100
    dbg("placeFinalPreviewBuilding " .. util.flags(self))
end)

-- Insert: place the preview even where the game says "too close to another town".
on("InputHandler::keyDownEvent", function(self, key)
    if key ~= config.PLACE_KEY then
        return
    end
    trace("key: place key pressed (" .. tostring(key) .. ")")
    if S.current == nil or (util.now() - S.currentAt) > config.FRESH_SECONDS then
        dbg("place key: no fresh preview (is build mode active?)")
        return
    end
    local pv = S.current
    S.current = nil
    local ok, err = pcall(function()
        if not pv:placementVerification() then
            error("verification failed")
        end
        dbg("place key: placing " .. util.flags(pv))
        S.placedAt = util.now()
        S.placedPos = util.posOf(pv)
        trace("place key: placedPos=" .. (S.placedPos and (S.placedPos.x .. "," .. S.placedPos.z) or "nil"))
        pv:placeFinalPreviewBuilding()
    end)
    dbg("place key result: " .. tostring(ok) .. " " .. tostring(err))
end)

on("BuildModeWindow::confirm", function(self, widget)
    S.confirmAt = util.now()
    -- preview is about to be destroyed: forget it
    S.current, S.hoverName, S.hoverAt = nil, nil, -100
    dbg("BuildModeWindow::confirm")
end)
