-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port: running an event (domain/events.lua) as the game's own campaign at a town.
--
--   prepareEvent(def)                -> true | false, why       the event's records exist and can run
--   startEvent(def, townId, race)    -> true, visitId | false, why
--   visitPhase(visitId)              -> the campaign's phase (1 there, 2 going home), or nil once it is gone
--   holdVisit(visitId)               -> true | false, why       keep it at the town (the game sends it home)
--   affectRelations(factionId, n)    -> true | false, why       change that faction's relations with you

return require("townbuilder.ports.port").make("for_holding_events",
    { "prepareEvent", "startEvent", "visitPhase", "holdVisit", "affectRelations" })
