-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driving port: the game asks the domain about placing (and removing) a building, and the domain answers (application/placement.lua).
--
--   answer(question, fn)   fn(towns, facts) answers the question; one handler per question:
--     "placement" -> allow, force   may a click place where the game says "too close to a town"? force: even if the game's final
--                                   check refuses. facts: { collisionOnly } (the preview is refused on the collision flag alone)
--     "join"      -> boolean        a building placed inside a town: join it instead of founding an outpost?
--     "dismantle" -> boolean        the game says a building cannot be dismantled; may it? facts: { yours }
--   towns: { {name, radius, distance, playerOwned, nest, faction} } around the spot when the game reports them
--   (townbuilder.townsAt), or nil when it only asks once it already knows the spot is inside such a town.
--
-- Implemented on the native plugin's interface (TownBuilderNative.dll; MeitouClient's C# mod provides the same where it has the
-- question): the events TownBuilder_PlacementCandidate, TownBuilder_JoinCandidate and TownBuilder_DismantleCandidate ask,
-- TownBuilder_setAllow, TownBuilder_setJoin and TownBuilder_setDismantle answer (infrastructure/placement.lua). Where the game creates
-- an outpost anyway, the outpost fix asks "join" and moves the building (infrastructure/outpost.lua).

local hooks = require("townbuilder.infrastructure.hooks")

local placing = {}
local answers = {}

function placing.answer(question, fn)
    answers[question] = fn
end

-- The port asks the domain; nothing (no answer, or one that failed) means no.
function placing.ask(question, towns, facts)
    local fn = answers[question]
    if fn == nil then
        return nil
    end
    return hooks.guard("answer:" .. question, fn, towns, facts)
end

function placing.install()
    require("townbuilder.infrastructure.placement")
    require("townbuilder.infrastructure.outpost")
end

return placing
