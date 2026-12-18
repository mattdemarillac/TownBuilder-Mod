-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The Kenshi adapter: the port (host.lua) for the original game. KenshiLua's bindings and hooks, and TownBuilderNative.dll for the few hooks
-- Lua cannot reach (placement click, green preview, "too close" message, dismantle). Everything game-specific lives under adapters/kenshi/:
--   hooks (../hooks)  crash-guarded Events registration with hot-reload bookkeeping
--   describe          positions and readable descriptions of game objects
--   state             what the placement hooks and the outpost fix share
--   placement         build-mode hooks; the native plugin's events; asks the core "placement"
--   outpost           the outpost fix: a building placed inside a town joins it (asks the core "join")
--   towns             the towns where you have buildings (learned as buildings load), census
--   campaigns         records, starting/holding/ending an event's campaign, relations, money
--   records           game-data records and dialogue objects from plain Lua tables
--   ownership         quiet ownership / import logging (config.LOG_OWNERSHIP)
--   debugger          general-purpose in-game debugger, driven from the probe file (Developer mode)
--   menu              in-game settings window (F8)
--   environment       version info for bug reports
-- At require time this only builds the port: the modules load in host.start(), once the core has loaded (they require the port back).

local config = require("townbuilder.config")
local log = require("townbuilder.log")
local hooks = require("townbuilder.adapters.hooks")

local host = { name = "kenshi" }

-- ------------------------------------------------------------------ events and questions
local events = {
    -- every frame, with the MainBarGUI (the developer probe hands it on)
    tick = { hook = "MainBarGUI::_NV_update", wrap = function(fn) return function(mainBar) fn(mainBar) end end },
    -- a dialogue line ran its effects: its record id
    lineSaid = {
        hook = "Dialogue::_doActions",
        wrap = function(fn)
            return function(self, dialogLine)
                local ok, sid = pcall(function() return dialogLine:getStringID() end)
                if ok then
                    fn(sid)
                end
            end
        end,
    },
    -- the original game has no host menu (F8 is ours, menu.lua): kept for a host that fires it
    setting = { hook = "TownBuilder_SettingChanged", wrap = function(fn) return function(key, value) fn(key, value) end end },
}

function host.module(name)
    hooks.module(name)
end

function host.on(event, fn)
    local spec = events[event]
    if spec == nil then
        error("host.on: unknown event " .. tostring(event))
    end
    hooks.on(spec.hook, spec.wrap(fn))
end

local answers = {}

function host.answer(question, fn)
    answers[question] = fn
end

-- The adapter asks the core; nothing (a missing or failing answer) means no.
function host.ask(question, ...)
    local fn = answers[question]
    if fn == nil then
        return nil
    end
    return hooks.guard("answer:" .. question, fn, ...)
end

-- ------------------------------------------------------------------ facts
function host.day()
    return getGameWorld():getTimeStamp_inGameHours():getTotalDays()
end

function host.placing()
    local state = require("townbuilder.adapters.kenshi.state")
    local util = require("townbuilder.util")
    -- no live preview for a moment: not placing (or just confirmed)
    if (util.now() - state.hoverAt) > 0.3 then
        return nil
    end
    return { town = state.hoverName }
end

function host.playerTowns()
    return require("townbuilder.adapters.kenshi.towns").playerTowns()
end

function host.playerPositions()
    return require("townbuilder.adapters.kenshi.towns").playerPositions()
end

function host.census(townId)
    return require("townbuilder.adapters.kenshi.towns").census(townId)
end

function host.factionBusy(factionId)
    return require("townbuilder.adapters.kenshi.campaigns").busy(factionId)
end

function host.playerMoney()
    return require("townbuilder.adapters.kenshi.campaigns").playerMoney()
end

-- The `language=` line of the game's settings.cfg (the game writes it at every start).
function host.language()
    local code
    pcall(function()
        local file = io.open("settings.cfg", "r")
        if file == nil then
            return
        end
        for line in file:lines() do
            local value = line:match("^%s*language%s*=%s*([%w_%-]+)")
            if value ~= nil then
                code = value
                break
            end
        end
        file:close()
    end)
    return code
end

-- ------------------------------------------------------------------ commands
function host.notify(text)
    getGameWorld():showPlayerAMessage(text, false)
end

function host.prepareEvent(def)
    return require("townbuilder.adapters.kenshi.campaigns").prepare(def)
end

function host.startEvent(def, townId, race)
    return require("townbuilder.adapters.kenshi.campaigns").start(def, townId, race)
end

function host.visitPhase(visitId)
    return require("townbuilder.adapters.kenshi.campaigns").phase(visitId)
end

function host.holdVisit(visitId)
    return require("townbuilder.adapters.kenshi.campaigns").hold(visitId)
end

function host.affectRelations(factionId, amount)
    return require("townbuilder.adapters.kenshi.campaigns").affectRelations(factionId, amount)
end

function host.enableHotReload()
    KenshiLua.enableHotReload()
end

-- (no host.setFoodTowns: the original game has no hook for its food-run rule. Probe files: plain io.)

-- ------------------------------------------------------------------ the adapter's own modules
function host.start()
    require("townbuilder.adapters.kenshi.environment").report()
    require("townbuilder.adapters.kenshi.towns").install()
    require("townbuilder.adapters.kenshi.campaigns").install()
    for _, name in ipairs({ "placement", "outpost", "ownership", "debugger", "menu" }) do
        if name ~= "ownership" or config.LOG_OWNERSHIP then
            local ok, err = pcall(require, "townbuilder.adapters.kenshi." .. name)
            if not ok then
                log.dbg("FAILED to load module '" .. name .. "': " .. tostring(err))
            end
        end
    end
end

return host
