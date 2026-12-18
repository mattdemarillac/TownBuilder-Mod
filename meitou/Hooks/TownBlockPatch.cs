using System.Numerics;
using HarmonyLib;
using Meitou.Data.Gameplay;
using Meitou.Data.Gameplay.Construction;

namespace TownBuilderMeitou;

/// <summary>
/// The game refuses a placement as "too close to a town": whether a click may place anyway is the Lua's to say (TownBuilder_PlacementCandidate,
/// the event the native plugin fires under the original game). Build mode and the simulation's confirm step both call TownBlock.
/// </summary>
[HarmonyPatch(typeof(PlacementRules), nameof(PlacementRules.TownBlock))]
static class TownBlockPatch
{
    static void Postfix(Vector2 at, IReadOnlyList<PlacementTown> towns, string playerFactionId, ref PlacementFailure __result)
    {
        if (__result != PlacementFailure.TooCloseToTown) return;
        // the game says "too close to a town": whether a click may place anyway is the Lua's to say (the same event the native plugin fires);
        // no Lua, no lift
        var around = TownsHolding(at, towns, playerFactionId);
        if (around.Count == 0) return;
        if (!LuaEvents.PlacementCandidate(around)) return;

        __result = PlacementFailure.None;
        TownBuilderMod.LogThrottled($"town block lifted at {at.X:0},{at.Y:0}");
    }

    /// <summary>
    /// The towns whose radius holds the point: the facts the Lua decides from.
    /// </summary>
    static List<TownFact> TownsHolding(Vector2 at, IReadOnlyList<PlacementTown> towns, string playerFactionId)
    {
        List<TownFact> held = [];
        foreach (var town in towns)
        {
            float distance = Vector2.Distance(at, town.Position);
            if (distance >= town.Radius) continue;

            bool ours = town.PlayerOwned || (playerFactionId.Length > 0 && town.Town.Faction == playerFactionId);
            bool nest = town.Town.Type is TownType.NestMarker or TownType.Nest;
            held.Add(new TownFact(town.Town.Name, town.Radius, distance, ours, nest, town.Town.Faction ?? ""));
        }

        return held;
    }
}
