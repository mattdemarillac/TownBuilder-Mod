using System.Numerics;
using HarmonyLib;
using Meitou.Data.Gameplay;
using Meitou.Data.Gameplay.Construction;
using Meitou.Modding;

namespace TownBuilderMeitou;

/// <summary>
/// Lets the player build inside towns that nobody of the player's faction owns, by lifting the town block when the ghost stands within a town's radius.
/// </summary>
public sealed class TownBuilderMod : IMod
{
    static ModContext? context;

    public void Initialize(ModContext modContext)
    {
        context = modContext;
        modContext.Harmony.PatchAll(typeof(TownBuilderMod).Assembly);
        modContext.Log("TownBuilder: building inside towns enabled");
    }

    /// <summary>
    /// Whether the point lies within the radius of any town the player's faction does not own.
    /// </summary>
    internal static bool InsideForeignTown(Vector2 at, IReadOnlyList<PlacementTown> towns, string playerFactionId)
    {
        foreach (var town in towns)
        {
            if (town.Town.Type is TownType.NestMarker or TownType.Nest) continue;
            if (town.PlayerOwned || (playerFactionId.Length > 0 && town.Town.Faction == playerFactionId)) continue;
            if (Vector2.DistanceSquared(at, town.Position) < town.Radius * town.Radius) return true;
        }

        return false;
    }

    static long lastLogTicks;

    internal static void Log(string text) => context?.Log(text);

    /// <summary>
    /// Logs at most once a second: the ghost check asks every frame.
    /// </summary>
    internal static void LogThrottled(string text)
    {
        long now = Environment.TickCount64;
        if (now - lastLogTicks < 1000) return;

        lastLogTicks = now;
        Log(text);
    }
}

[HarmonyPatch(typeof(PlacementRules), nameof(PlacementRules.TownBlock))]
static class TownBlockPatch
{
    static void Postfix(Vector2 at, IReadOnlyList<PlacementTown> towns, string playerFactionId, ref PlacementFailure __result)
    {
        if (__result != PlacementFailure.TooCloseToTown) return;
        if (!TownBuilderMod.InsideForeignTown(at, towns, playerFactionId)) return;

        __result = PlacementFailure.None;
        TownBuilderMod.LogThrottled($"town block lifted at {at.X:0},{at.Y:0}");
    }
}
