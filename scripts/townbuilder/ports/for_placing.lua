-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driving port: the game asks the domain about placing a building. The domain answers (domain/placement.lua); the adapter asks
-- where the game decides (the native plugin's click, MeitouClient's TownBlock and TownFor patches) and applies the answer.
--
--   answer(question, fn)   fn(towns) answers the question; one handler per question:
--     "placement" -> allow, force   may a click place where the game says "too close to a town"?
--     "join"      -> boolean        a building placed inside a town: join it instead of founding an outpost?
--   towns: { {name, radius, distance, playerOwned, nest, faction} } around the spot, or nil when the game only asks once it already
--   knows the spot is inside such a town.

return require("townbuilder.ports.port").make("for_placing", { "answer" })
