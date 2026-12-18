-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driving port: the game asks the domain about placing a building, and the domain answers (application/placement.lua).
--
--   answer(question, fn)   fn(towns) answers the question; one handler per question:
--     "placement" -> allow, force   may a click place where the game says "too close to a town"?
--     "join"      -> boolean        a building placed inside a town: join it instead of founding an outpost?
--   towns: { {name, radius, distance, playerOwned, nest, faction} } around the spot when the game reports them
--   (townbuilder.townsAt), or nil when it only asks once it already knows the spot is inside such a town.
--
-- Implemented on the native plugin's interface (TownBuilderNative.dll; MeitouClient's C# mod provides the same): the events
-- TownBuilder_PlacementCandidate and TownBuilder_JoinCandidate ask, TownBuilder_setAllow and TownBuilder_setJoin answer
-- (internal/placement.lua). Where the game creates an outpost anyway, the outpost fix asks "join" and moves the building (internal/outpost.lua).

local hooks = require("townbuilder.infrastructure.hooks")

local placing = {}
local answers = {}

function placing.answer(question, fn)
    answers[question] = fn
end

-- The port asks the domain; nothing (no answer, or one that failed) means no.
function placing.ask(question, towns)
    local fn = answers[question]
    if fn == nil then
        return nil
    end
    return hooks.guard("answer:" .. question, fn, towns)
end

function placing.install()
    require("townbuilder.infrastructure.placement")
    require("townbuilder.infrastructure.outpost")
end

return placing
