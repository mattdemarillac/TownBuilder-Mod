-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The KenshiLua adapter: the ports (ports/for_*.lua) for the original game, outside the domain. KenshiLua's bindings and hooks, and
-- TownBuilderNative.dll for the few hooks Lua cannot reach (placement click, green preview, "too close" message, dismantle). Everything game-specific lives under adapters/kenshilua/:
--   hooks (../hooks)  crash-guarded Events registration with hot-reload bookkeeping
--   describe          positions and readable descriptions of game objects
--   state             what the placement hooks and the outpost fix share
--   placement         build-mode hooks; the native plugin's events; asks the domain "placement"
--   outpost           the outpost fix: a building placed inside a town joins it (asks the domain "join")
--   towns             the towns where you have buildings (learned as buildings load), census
--   campaigns         records, starting/holding/ending an event's campaign, relations, money
--   records           game-data records and dialogue objects from plain Lua tables
--   ownership         quiet ownership / import logging (config.LOG_OWNERSHIP)
--   debugger          general-purpose in-game debugger, driven from the probe file (Developer mode)
--   menu              in-game settings window (F8)
--   environment       version info for bug reports
-- At require time this only builds the adapter: its modules load in adapter.start(), once the domain has loaded (they require the adapter
-- back, to ask the domain).

local config = require("townbuilder.domain.config")
local log = require("townbuilder.domain.log")
local hooks = require("townbuilder.adapters.hooks")

local adapter = { name = "kenshilua" }

-- ------------------------------------------------------------------ driving: for_running, for_placing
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
    -- the original game has no menu of its own for the mod (F8 is ours, menu.lua): kept for completeness
    setting = { hook = "TownBuilder_SettingChanged", wrap = function(fn) return function(key, value) fn(key, value) end end },
}

function adapter.module(name)
    hooks.module(name)
end

function adapter.on(event, fn)
    local spec = events[event]
    if spec == nil then
        error("adapter.on: unknown event " .. tostring(event))
    end
    hooks.on(spec.hook, spec.wrap(fn))
end

local answers = {}

function adapter.answer(question, fn)
    answers[question] = fn
end

-- The adapter asks the domain (for_placing); nothing (a missing or failing answer) means no.
function adapter.ask(question, ...)
    local fn = answers[question]
    if fn == nil then
        return nil
    end
    return hooks.guard("answer:" .. question, fn, ...)
end

-- ------------------------------------------------------------------ driven: for_reading_the_world
function adapter.day()
    return getGameWorld():getTimeStamp_inGameHours():getTotalDays()
end

function adapter.placing()
    local state = require("townbuilder.adapters.kenshilua.state")
    local util = require("townbuilder.domain.util")
    -- no live preview for a moment: not placing (or just confirmed)
    if (util.now() - state.hoverAt) > 0.3 then
        return nil
    end
    return { town = state.hoverName }
end

function adapter.playerTowns()
    return require("townbuilder.adapters.kenshilua.towns").playerTowns()
end

function adapter.playerPositions()
    return require("townbuilder.adapters.kenshilua.towns").playerPositions()
end

function adapter.census(townId)
    return require("townbuilder.adapters.kenshilua.towns").census(townId)
end

function adapter.factionBusy(factionId)
    return require("townbuilder.adapters.kenshilua.campaigns").busy(factionId)
end

function adapter.playerMoney()
    return require("townbuilder.adapters.kenshilua.campaigns").playerMoney()
end

-- The `language=` line of the game's settings.cfg (the game writes it at every start).
function adapter.language()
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

-- ------------------------------------------------------------------ driven: for_telling_the_player, for_holding_events, for_developing
function adapter.notify(text)
    getGameWorld():showPlayerAMessage(text, false)
end

function adapter.prepareEvent(def)
    return require("townbuilder.adapters.kenshilua.campaigns").prepare(def)
end

function adapter.startEvent(def, townId, race)
    return require("townbuilder.adapters.kenshilua.campaigns").start(def, townId, race)
end

function adapter.visitPhase(visitId)
    return require("townbuilder.adapters.kenshilua.campaigns").phase(visitId)
end

function adapter.holdVisit(visitId)
    return require("townbuilder.adapters.kenshilua.campaigns").hold(visitId)
end

function adapter.affectRelations(factionId, amount)
    return require("townbuilder.adapters.kenshilua.campaigns").affectRelations(factionId, amount)
end

function adapter.enableHotReload()
    KenshiLua.enableHotReload()
end

-- (no setFoodTowns, for_feeding: the original game has no hook for its food-run rule. Probe files: plain io.)

-- ------------------------------------------------------------------ the adapter's own modules (the composition root calls start)
function adapter.start()
    require("townbuilder.adapters.kenshilua.environment").report()
    require("townbuilder.adapters.kenshilua.towns").install()
    require("townbuilder.adapters.kenshilua.campaigns").install()
    for _, name in ipairs({ "placement", "outpost", "ownership", "debugger", "menu" }) do
        if name ~= "ownership" or config.LOG_OWNERSHIP then
            local ok, err = pcall(require, "townbuilder.adapters.kenshilua." .. name)
            if not ok then
                log.dbg("FAILED to load module '" .. name .. "': " .. tostring(err))
            end
        end
    end
end

return adapter
