-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Build-mode hooks: the town under the preview, and the events from the native plugin that let a plain click
-- place a building inside a town.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
log.module("placement")
local util = require("townbuilder.util")
local state = require("townbuilder.state")

local on, dbg, trace = log.on, log.dbg, log.trace

-- Observer only: it never changes the game's answer (it always returns nil).
-- The town under the preview is looked up HERE, while the preview is known to be alive, and stored as plain
-- text. The per-frame tick in notices.lua never touches the preview object (it can be destroyed between
-- frames, e.g. when a normal settlement is confirmed, and reading a destroyed object crashes the game).
on("PreviewBuilding::_NV_placementVerification", function(self, defaultVal)
    log.traceFirst("verify", "hook: placementVerification fired (defaultVal=" .. tostring(defaultVal) .. ")")
    local seenAt = util.now()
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

-- Events fired by the native plugin (TownBuilderNative.dll), which hooks what Lua cannot reach. The rules live
-- here, so changing them never needs a rebuild of the DLL.

-- A preview that nothing physically blocks except "too close to a town": may a click place it? The default is
-- yes; the answer goes back through the native function TownBuilder_setAllow.
log.on("TownBuilder_PlacementCandidate", function(preview, leftUp, insideTown, blue)
    log.traceFirst("candidate", "event: PlacementCandidate (leftUp=" .. tostring(leftUp) .. " insideTown="
        .. tostring(insideTown) .. " blue=" .. tostring(blue) .. ")")
    if type(TownBuilder_setAllow) == "function" then
        TownBuilder_setAllow(config.CLICK_PLACEMENT, config.FORCE_PLACEMENT)
    end
end)

-- The host tells us when one of its own menu values changes (Meitou's Settings > Mods menu holds them; the RE_Kenshi build
-- has no such menu and never fires this).
log.on("TownBuilder_SettingChanged", function(key, value)
    config[key] = value and true or false
end)

-- The native plugin is about to place a building itself (a click the game would have refused). Record it so the
-- outpost fix knows which building is ours.
local forcedByClick = false
log.on("TownBuilder_ForcedPlacement", function(preview)
    local pos = util.posOf(preview)
    state.addPlacement(pos)
    forcedByClick = true
    trace("click placement forced by native plugin: pos=" .. (pos and (pos.x .. "," .. pos.z) or "nil")
        .. " pending placements=" .. #state.placements)
end)

-- The game's own placement check said no. Write down what is around the preview, so a refusal can be explained from
-- a report: the town and who owns it, whether a world-state override replaced it, the relation, and the building.
log.on("TownBuilder_PlacementRefused", function(preview)
    local function read(f)
        local ok, value = pcall(f)
        if not ok then
            return "?"
        end
        return value == nil and "nil" or tostring(value)
    end
    local parts = { util.flags(preview) }
    parts[#parts + 1] = "building=" .. read(function() return preview:getName() end)
    local list = getSharedKing().townList
    local town = read(function() return list:getNearestWithinItsRadius(preview:getPosition(), true) ~= nil end) == "true"
        and list:getNearestWithinItsRadius(preview:getPosition(), true) or nil
    if town ~= nil then
        parts[#parts + 1] = "town=" .. read(function() return town:getName() end)
        parts[#parts + 1] = "townRecord=" .. read(function() return town:getGameData().stringID end)
        parts[#parts + 1] = "replacedBy=" .. read(function()
            local replacement = town:isTown().replacementTown
            return replacement and replacement.stringID or "none"
        end)
        parts[#parts + 1] = "owner=" .. read(function() return town:getFaction():getName() end)
        parts[#parts + 1] = "relation=" .. read(function()
            return town:getFaction().relations:getFactionRelation(getGameWorld().player:getFaction())
        end)
        parts[#parts + 1] = "radius=" .. read(function() return town:getRadius() end)
        parts[#parts + 1] = "yourBuildingsHere=" .. read(function() return town:isTown().playerHasBuildingsInThisTown end)
    else
        parts[#parts + 1] = "town=none"
    end
    local text = "refused: " .. table.concat(parts, " ")
    dbg(text)
    trace(text)
end)

on("PreviewBuilding::_NV_placeFinalPreviewBuilding", function(self)
    state.hoverName, state.hoverAt = nil, -100
    dbg("placeFinalPreviewBuilding " .. util.flags(self) .. (forcedByClick and " (forced by click)" or ""))
    forcedByClick = false
end)

on("BuildModeWindow::confirm", function(self, widget)
    state.confirmAt = util.now()
    state.vanillaWatched = false
    -- preview is about to be destroyed: forget it
    state.hoverName, state.hoverAt = nil, -100
    dbg("BuildModeWindow::confirm")
end)
