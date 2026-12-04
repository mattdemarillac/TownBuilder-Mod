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

    /// <summary>
    /// The two switches of the in-game menu (Settings > Mods), same as the native build's F8 menu.
    /// </summary>
    internal static readonly TownBuilderSettings Settings = new();

    public void Initialize(ModContext modContext)
    {
        context = modContext;
        var group = modContext.AddSettings(Settings);
        group.Changed += _ => PushSettings();
        modContext.Harmony.PatchAll(typeof(TownBuilderMod).Assembly);
        LinuxEdgeScrollPatch.Apply(modContext.Harmony);
        modContext.Log("TownBuilder: building inside towns enabled");
    }

    /// <summary>
    /// Sends the menu values to the Lua, under the names its config uses.
    /// </summary>
    internal static void PushSettings()
    {
        LuaBridge.Push("CLICK_PLACEMENT", Settings.ClickPlacement);
        LuaBridge.Push("FIX_OUTPOST", Settings.JoinTown);
    }

    /// <summary>
    /// The towns whose radius holds the point: the facts the Lua decides from.
    /// </summary>
    internal static List<TownFact> TownsHolding(Vector2 at, IReadOnlyList<PlacementTown> towns, string playerFactionId)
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

public sealed class TownBuilderSettings
{
    [Setting("Place on click inside towns", Hint = "Off: the game's normal 'too close to another town' rule applies.")]
    public bool ClickPlacement { get; set; } = true;

    [Setting("Move building to real town", Hint = "Off: a site placed in a town founds its own outpost, as in the base game.")]
    public bool JoinTown { get; set; } = true;
}

[HarmonyPatch(typeof(PlacementRules), nameof(PlacementRules.TownBlock))]
static class TownBlockPatch
{
    static void Postfix(Vector2 at, IReadOnlyList<PlacementTown> towns, string playerFactionId, ref PlacementFailure __result)
    {
        if (__result != PlacementFailure.TooCloseToTown) return;
        // Lua decides from the towns around the ghost (townbuilder.townsAt) and config.CLICK_PLACEMENT; no Lua, no lift
        var around = TownBuilderMod.TownsHolding(at, towns, playerFactionId);
        if (!LuaBridge.Ask("TownBuilder_PlacementCandidate", around, (double)at.X, (double)at.Y)) return;

        __result = PlacementFailure.None;
        TownBuilderMod.LogThrottled($"town block lifted at {at.X:0},{at.Y:0}");
    }
}
