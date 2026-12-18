-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driving port: what the game tells the domain as it runs. Implemented on KenshiLua's events (the interface every game must provide:
-- MeitouClient's C# mod fires the same ones).
--
--   on(event, fn)   "tick" (mainBar)        every frame (MainBarGUI::_NV_update; the developer probe may use the MainBarGUI)
--                   "setting" (key, value)  the game's own menu changed a setting (TownBuilder_SettingChanged: MeitouClient's
--                                           Settings > Mods; the original game has the F8 menu instead, for_changing_settings)
--                   "lineSaid" (lineId)     a dialogue line's effects ran (Dialogue::_doActions)
--   module(name)    hot reload: a module's earlier handlers are replaced, not doubled (call it first, with the module's name)

local hooks = require("townbuilder.ports.internal.hooks")

local running = {}

local events = {
    tick = { hook = "MainBarGUI::_NV_update", wrap = function(fn) return function(mainBar) fn(mainBar) end end },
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
    setting = { hook = "TownBuilder_SettingChanged", wrap = function(fn) return function(key, value) fn(key, value) end end },
}

function running.module(name)
    hooks.module(name)
end

function running.on(event, fn)
    local spec = events[event]
    if spec == nil then
        error("for_running.on: unknown event " .. tostring(event))
    end
    hooks.on(spec.hook, spec.wrap(fn))
end

return running
