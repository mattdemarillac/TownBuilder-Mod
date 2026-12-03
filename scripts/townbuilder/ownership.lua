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

-- Quiet ownership logging: import events, a summary of who owns the loaded buildings after an import,
-- and faction *changes* of buildings. Diagnostic only; it changes nothing.

local log = require("townbuilder.log")
local util = require("townbuilder.util")

local on, dbg = log.on, log.dbg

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
