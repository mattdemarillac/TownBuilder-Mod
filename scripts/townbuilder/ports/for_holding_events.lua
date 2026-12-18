-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port: running an event (application/events.lua) as the game's own campaign at a town, on KenshiLua's bindings (internal/campaigns.lua,
-- internal/records.lua) and the native plugin's dialogue functions.
--
--   prepareEvent(def)                -> true | false, why       the event's records exist and can run
--   startEvent(def, townId, race)    -> true, visitId | false, why
--   visitPhase(visitId)              -> the campaign's phase (1 there, 2 going home), or nil once it is gone
--   holdVisit(visitId)               -> true | false, why       keep it at the town (the game sends it home)
--   affectRelations(factionId, n)    -> true | false, why       change that faction's relations with you

local holding = {}

local function campaigns() return require("townbuilder.infrastructure.campaigns") end

function holding.prepareEvent(def) return campaigns().prepare(def) end
function holding.startEvent(def, townId, race) return campaigns().start(def, townId, race) end
function holding.visitPhase(visitId) return campaigns().phase(visitId) end
function holding.holdVisit(visitId) return campaigns().hold(visitId) end
function holding.affectRelations(factionId, amount) return campaigns().affectRelations(factionId, amount) end

-- the race override while an event spawns its people (Faction::chooseARace)
function holding.install()
    campaigns().install()
end

return holding
