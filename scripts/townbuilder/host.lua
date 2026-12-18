-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The port: everything TownBuilder's core asks of the game, and the only way it reaches the game. The core (config, placement, notices,
-- events, food, the bailiff) is written against this contract and never touches a game object, a KenshiLua binding or a C# type.
-- Each game has an adapter that implements it (ARCHITECTURE.md):
--   adapters/kenshi  the original game: KenshiLua bindings, plus TownBuilderNative.dll for the hooks Lua cannot reach
--   adapters/meitou  MeitouClient: a thin Lua layer over the functions the C# mod exposes in the `townbuilder` table
--
-- Contract. Ids (town, faction, visit) and a race are opaque values: the core stores them and hands them back, nothing more.
--
--   host.name                                 "kenshi" | "meitou"
--   Events the core listens to; the adapter calls the handler:
--   host.on(event, fn)                        "tick" ()                      every frame (or as often as the host can)
--                                             "setting" (key, value)         the host's own menu changed a setting
--                                             "lineSaid" (lineId)            a dialogue line's effects ran
--   host.answer(question, fn)                 the game asks, the core answers (one handler per question):
--                                             "placement" (towns) -> allow, force   may a click place where the game says
--                                                                                     "too close to a town"?
--                                             "join" (towns) -> boolean             a building placed inside a town: join it
--                                                                                     instead of founding an outpost?
--                                             towns: { {name, radius, distance, playerOwned, nest, faction} } around the spot,
--                                             or nil when the host only asks once it already knows the spot is inside a town
--   Facts:
--   host.day()                                game days since the start, with the time of day after the point; nil if unknown
--   host.placing()                            nil when no building is being placed, else { town = name or nil }
--   host.playerTowns()                        the towns of other factions where you have buildings:
--                                             { {id, name, x, z, radius, factionId, factionName, factionIsPlayer,
--                                                buildings = { [record id or name] = true }} }
--   host.playerPositions()                    { {x, z} } of your characters
--   host.census(townId)                       who is in the town and not an enemy of yours (no animals, no fogmen):
--                                             { ok, count, races = { [name] = n }, topRace, topRaceName, error }
--   host.factionBusy(factionId)               true while the faction is running a campaign (it can run only one)
--   host.playerMoney()                        your money, or nil
--   host.language()                           the game's language code (en_GB, ru_RU...), or nil
--   Commands:
--   host.notify(text)                         an on-screen message
--   host.prepareEvent(def)                    -> true | false, why        the event's records exist and can run
--   host.startEvent(def, townId, race)        -> true, visitId | false, why
--   host.visitPhase(visitId)                  -> the campaign's phase (1 there, 2 going home), or nil once it is gone
--   host.holdVisit(visitId)                   -> true | false, why        keep it at the town (the game sends it home)
--   host.affectRelations(factionId, amount)   -> true | false, why        change that faction's relations with you
--   Optional (nil when the host cannot):
--   host.setFoodTowns(townIds)                towns where your people may fetch food as if you owned a house there
--   host.takeProbe() / host.appendProbeOut(text) / host.compile(source, env) / host.enableHotReload() / host.members(object)
--                                             developer probe (probe.lua)
--   Bookkeeping:
--   host.module(name)                         hot reload: a module's earlier host.on handlers are replaced, not doubled
--   host.start()                              loads the adapter's own modules (called once, after the core)

if type(townbuilder) == "table" and type(townbuilder.host) == "function" and townbuilder.host() == "meitou" then
    return require("townbuilder.adapters.meitou")
end
return require("townbuilder.adapters.kenshi")
