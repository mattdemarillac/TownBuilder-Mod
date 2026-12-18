-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): build-mode hooks. The town under the preview (for for_reading_the_world.placing), and the events from the native plugin
-- (TownBuilderNative.dll) that let a plain click place a building inside a town: the plugin asks, the domain answers (port for_placing,
-- question "placement"), the plugin applies it.

local log = require("townbuilder.shared.log")
local hooks = require("townbuilder.infrastructure.hooks")
hooks.module("ports.placement")
local util = require("townbuilder.shared.util")
local describe = require("townbuilder.infrastructure.describe")
local state = require("townbuilder.infrastructure.state")
local placing = require("townbuilder.ports.for_placing")

local on, dbg, trace = hooks.on, log.dbg, log.trace

-- Observer only: it never changes the game's answer (it always returns nil).
-- The town under the preview is looked up HERE, while the preview is known to be alive, and stored as plain
-- text. The per-frame tick in notices.lua never touches the preview object (it can be destroyed between
-- frames, e.g. when a normal settlement is confirmed, and reading a destroyed object crashes the game).
on("PreviewBuilding::_NV_placementVerification", function(self, defaultVal)
    log.traceFirst("verify", "hook: placementVerification fired (defaultVal=" .. tostring(defaultVal) .. ")")
    local seenAt = util.now()
    state.hoverAt = seenAt
    if (seenAt - state.hoverLookupAt) > 0.2 then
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

-- The towns around the spot being asked about, where the game reports them (townbuilder.townsAt); nil otherwise.
local function townsAround()
    if type(townbuilder) == "table" and type(townbuilder.townsAt) == "function" then
        local ok, towns = pcall(townbuilder.townsAt)
        if ok and type(towns) == "table" then
            return towns
        end
    end
    return nil
end

-- Events fired by the native plugin (TownBuilderNative.dll), which hooks what Lua cannot reach. The rules live in the domain, so changing
-- them never needs a rebuild of the DLL.

-- A preview that nothing physically blocks except "too close to a town": may a click place it? The plugin only asks once it knows the
-- spot is inside a town, so the domain gets no town list. The answer goes back through the native function TownBuilder_setAllow.
on("TownBuilder_PlacementCandidate", function(preview, leftUp, insideTown, blue, collisionOnly)
    log.traceFirst("candidate", "event: PlacementCandidate (leftUp=" .. tostring(leftUp) .. " insideTown="
        .. tostring(insideTown) .. " blue=" .. tostring(blue) .. " collisionOnly=" .. tostring(collisionOnly) .. ")")
    if type(TownBuilder_setAllow) == "function" then
        local allow, force = placing.ask("placement", townsAround(), { collisionOnly = collisionOnly == true })
        TownBuilder_setAllow(allow == true, force == true)
    end
end)

-- The game says a building cannot be dismantled (it stands in a town that is not your outpost): may it? The answer goes back through
-- the native function TownBuilder_setDismantle. The plugin asks only when the game says no.
on("TownBuilder_DismantleCandidate", function(building)
    if type(TownBuilder_setDismantle) == "function" then
        local ok, yours = pcall(function()
            return building:getFaction():isThePlayer()
        end)
        TownBuilder_setDismantle(placing.ask("dismantle", nil, { yours = ok and yours == true }) == true)
    end
end)

-- Where the game is about to found an outpost for a site that stands inside a town, it may ask first whether the site should join that
-- town (MeitouClient). The original game founds the outpost and the outpost fix moves the building after the fact (outpost.lua).
on("TownBuilder_JoinCandidate", function(record, x, z)
    if type(TownBuilder_setJoin) == "function" then
        TownBuilder_setJoin(placing.ask("join", townsAround()) == true)
    end
end)

-- The native plugin is about to place a building itself (a click the game would have refused). Record it so the
-- outpost fix knows which building is ours.
local forcedByClick = false
on("TownBuilder_ForcedPlacement", function(preview)
    local pos = describe.posOf(preview)
    state.addPlacement(pos)
    forcedByClick = true
    trace("click placement forced by native plugin: pos=" .. (pos and (pos.x .. "," .. pos.z) or "nil")
        .. " pending placements=" .. #state.placements)
end)

-- The game's own placement check said no. Write down what is around the preview, so a refusal can be explained from
-- a report: the town and who owns it, whether a world-state override replaced it, the relation, and the building.
on("TownBuilder_PlacementRefused", function(preview)
    local function read(f)
        local ok, value = pcall(f)
        if not ok then
            return "?"
        end
        return value == nil and "nil" or tostring(value)
    end
    local parts = { describe.flags(preview) }
    parts[#parts + 1] = "building=" .. read(function() return preview:getName() end)
    local list = getSharedKing().townList
    local okTown, town = pcall(function() return list and list:getNearestWithinItsRadius(preview:getPosition(), true) end)
    if not okTown then
        town = nil
    end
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
    dbg("placeFinalPreviewBuilding " .. describe.flags(self) .. (forcedByClick and " (forced by click)" or ""))
    forcedByClick = false
end)

on("BuildModeWindow::confirm", function(self, widget)
    state.confirmAt = util.now()
    state.vanillaWatched = false
    -- preview is about to be destroyed: forget it
    state.hoverName, state.hoverAt = nil, -100
    dbg("BuildModeWindow::confirm")
end)
