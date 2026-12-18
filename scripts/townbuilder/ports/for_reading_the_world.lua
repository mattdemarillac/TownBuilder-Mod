-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port: the facts the domain reads from the game. Ids (town, faction) and a race are opaque: the domain stores them and hands
-- them back, nothing more.
--
--   day()                   game days since the start, with the time of day after the point; nil if unknown
--   placing()               nil when no building is being placed, else { town = name or nil }
--   playerTowns()           the towns where you have buildings: { {id, name, x, z, radius, factionId, factionName, factionIsPlayer,
--                           buildings = { [record id or name] = true }} }
--   playerPositions()       { {x, z} } of your characters
--   census(townId)          who is in the town and not an enemy of yours (no animals, no fogmen):
--                           { ok, count, races = { [name] = n }, topRace, topRaceName, error }
--   factionBusy(factionId)  true while the faction is running a campaign (it can run only one)
--   playerMoney()           your money, or nil
--   language()              the game's language code (en_GB, ru_RU...), or nil

return require("townbuilder.ports.port").make("for_reading_the_world",
    { "day", "placing", "playerTowns", "playerPositions", "census", "factionBusy", "playerMoney", "language" })
