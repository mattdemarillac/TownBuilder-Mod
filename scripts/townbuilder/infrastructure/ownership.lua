-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): quiet ownership logging: import events, a summary of who owns the loaded buildings after an import,
-- and faction *changes* of buildings. Diagnostic only; it changes nothing.

local log = require("townbuilder.shared.log")
local hooks = require("townbuilder.infrastructure.hooks")
hooks.module("ports.ownership")
local util = require("townbuilder.shared.util")

local on, dbg = hooks.on, log.dbg

local function factionNameOf(building)
    local ok, faction = pcall(function()
        return building:getFaction()
    end)
    if not ok or faction == nil then
        return "nil"
    end
    local okName, name = pcall(function()
        return faction:getName()
    end)
    return okName and tostring(name) or tostring(faction)
end

local function nameOf(building)
    local ok, name = pcall(function()
        return building:getName()
    end)
    return ok and tostring(name) or "?"
end

on("TitleScreen::importGame", function()
    dbg("== IMPORT: importGame clicked")
end)
on("GameWorld::initialiseNewGameWorld", function()
    dbg("== initialiseNewGameWorld")
end)

-- Import diagnostics: after an import, summarise which factions own the loaded buildings,
-- and list each building owned by the player's faction with the town it ended up in.
local importAt, lastLoadAt, byFaction, playerList, loaded = nil, 0, {}, {}, 0

on("TitleScreen::importGame", function()
    importAt = util.now()
    byFaction = {}
    playerList = {}
    loaded = 0
end)

on("Building::_NV_onBuildingLoaded", function(self)
    loaded = loaded + 1
    if importAt == nil then
        return
    end
    lastLoadAt = util.now()
    local factionName = factionNameOf(self)
    byFaction[factionName] = (byFaction[factionName] or 0) + 1
    if factionName == "Nameless" then
        local okTown, townName = pcall(function()
            return self:getTown():getName()
        end)
        playerList[#playerList + 1] = nameOf(self) .. " @ " .. (okTown and tostring(townName) or "?")
    end
end)

on("MainBarGUI::_NV_update", function(self)
    if importAt ~= nil and lastLoadAt > importAt and (util.now() - lastLoadAt) > 5 then
        local parts = {}
        for factionName, count in pairs(byFaction) do
            parts[#parts + 1] = factionName .. "=" .. count
        end
        dbg("== IMPORT SUMMARY: buildings loaded=" .. loaded .. " by faction: " .. table.concat(parts, ", "))
        dbg("== IMPORT player-owned (Nameless) buildings: " .. #playerList .. " -> " .. table.concat(playerList, "; "))
        importAt = nil
    end
end)

on("Building::_NV_setFaction", function(self, faction, platoon)
    local newName = "nil"
    if faction ~= nil then
        local ok, name = pcall(function()
            return faction:getName()
        end)
        newName = ok and tostring(name) or tostring(faction)
    end
    local currentName = factionNameOf(self)
    if currentName ~= newName then
        dbg(
            "setFaction CHANGE " .. nameOf(self) .. " " .. currentName .. " -> " .. newName
                .. " (buildings loaded so far: " .. loaded .. ")"
        )
    end
end)
