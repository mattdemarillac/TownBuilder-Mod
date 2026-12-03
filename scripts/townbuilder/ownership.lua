-- Quiet ownership logging: import events, a summary of who owns the loaded buildings after an import,
-- and faction *changes* of buildings. Diagnostic only; it changes nothing.

local log = require("townbuilder.log")
local util = require("townbuilder.util")

local on, dbg = log.on, log.dbg

local function who(b)
    local ok, f = pcall(function()
        return b:getFaction()
    end)
    if not ok or f == nil then
        return "nil"
    end
    local ok2, n = pcall(function()
        return f:getName()
    end)
    return ok2 and tostring(n) or tostring(f)
end

local function name(b)
    local ok, n = pcall(function()
        return b:getName()
    end)
    return ok and tostring(n) or "?"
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
    local f = who(self)
    byFaction[f] = (byFaction[f] or 0) + 1
    if f == "Nameless" then
        local okt, t = pcall(function()
            return self:getTown():getName()
        end)
        playerList[#playerList + 1] = name(self) .. " @ " .. (okt and tostring(t) or "?")
    end
end)

on("MainBarGUI::_NV_update", function(self)
    if importAt ~= nil and lastLoadAt > importAt and (util.now() - lastLoadAt) > 5 then
        local parts = {}
        for k, v in pairs(byFaction) do
            parts[#parts + 1] = k .. "=" .. v
        end
        dbg("== IMPORT SUMMARY: buildings loaded=" .. loaded .. " by faction: " .. table.concat(parts, ", "))
        dbg("== IMPORT player-owned (Nameless) buildings: " .. #playerList .. " -> " .. table.concat(playerList, "; "))
        importAt = nil
    end
end)

on("Building::_NV_setFaction", function(self, faction, platoon)
    local fn = "nil"
    if faction ~= nil then
        local ok, n = pcall(function()
            return faction:getName()
        end)
        fn = ok and tostring(n) or tostring(faction)
    end
    local cur = who(self)
    if cur ~= fn then
        dbg(
            "setFaction CHANGE " .. name(self) .. " " .. cur .. " -> " .. fn
                .. " (buildings loaded so far: " .. loaded .. ")"
        )
    end
end)
