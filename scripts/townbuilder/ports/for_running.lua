-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driving port: what the game tells the domain as it runs.
--
--   on(event, fn)   "tick" (context)       every frame, or as often as the game can (context: something the developer probe may use)
--                   "setting" (key, value)  the game's own menu changed a setting (MeitouClient's Settings > Mods)
--                   "lineSaid" (lineId)     a dialogue line's effects ran
--   module(name)    hot reload: a module's earlier handlers are replaced, not doubled (call it first, with the module's name)

return require("townbuilder.ports.port").make("for_running", { "on", "module" })
