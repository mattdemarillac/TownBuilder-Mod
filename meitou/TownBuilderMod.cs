using System.Numerics;
using HarmonyLib;
using Meitou.Data.Gameplay;
using Meitou.Data.Gameplay.Construction;
using Meitou.Modding;
using Meitou.Simulation;

namespace TownBuilderMeitou;

/// <summary>
/// Lets the player build inside towns that nobody of the player's faction owns, by lifting the town block when the ghost stands within a town's radius.
/// </summary>
public sealed class TownBuilderMod : IMod, IModDataPhase
{
    static ModContext? context;

    /// <summary>
    /// The two switches of the in-game menu (Settings > Mods), same as the native build's F8 menu.
    /// </summary>
    internal static readonly TownBuilderSettings Settings = new();

    /// <summary>
    /// The bailiff's records: Meitou takes new records only in its data phase (see BailiffData).
    /// </summary>
    public void EditData(ModDataContext dataContext) => BailiffData.Register(dataContext);

    public void Initialize(ModContext modContext)
    {
        context = modContext;
        var group = modContext.AddSettings(Settings);
        group.Changed += _ => PushSettings();
        // (the id is the one the first release used: kept so saves and logs stay comparable)
        modContext.AddSystem("townbuilder_bailiff", _ => new WorldSnapshotSystem(), SystemAnchor.End);
        modContext.Harmony.PatchAll(typeof(TownBuilderMod).Assembly);
        modContext.Log("TownBuilder: building inside towns enabled");
    }

    /// <summary>
    /// Sends the menu values to the Lua, under the names its config uses.
    /// </summary>
    internal static void PushSettings()
    {
        MeitouAdapter.Setting("CLICK_PLACEMENT", Settings.ClickPlacement);
        MeitouAdapter.Setting("FIX_OUTPOST", Settings.JoinTown);
        MeitouAdapter.Setting("BAILIFF", Settings.TaxVisits);
        MeitouAdapter.Setting("FOOD_RUNS", Settings.FoodRuns);
        MeitouAdapter.Setting("DEV_MODE", Settings.DeveloperMode);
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

    internal static void Log(string text)
    {
        DiagnosticReport.Remember(text);
        context?.Log(text);
    }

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

    [Setting("Town tax visits", Hint = "A faction that owns a town where you have buildings sends a bailiff to collect tribute.")]
    public bool TaxVisits { get; set; } = false;

    [Setting("Food runs in towns you build in", Hint = "On: your people fetch food from your barrels in another faction's town where you have built. Off: the game's rule (no food run there unless you own a house).")]
    public bool FoodRuns { get; set; } = true;

    [Setting("Developer mode", Hint = "Runs TownBuilder_probe.lua from the mod folder inside the game and writes TownBuilder_probe_out.log next to it. Leave off unless you are developing.")]
    public bool DeveloperMode { get; set; } = false;

    [Setting("Send diagnostic report", Button = "Send", Hint = "Saves a report (settings, mod list, recent log; your user name is removed) and asks you to press again to send it to the developer.")]
    public Action DiagnosticReport { get; } = () => TownBuilderMeitou.DiagnosticReport.Press();
}

[HarmonyPatch(typeof(PlacementRules), nameof(PlacementRules.TownBlock))]
static class TownBlockPatch
{
    static void Postfix(Vector2 at, IReadOnlyList<PlacementTown> towns, string playerFactionId, ref PlacementFailure __result)
    {
        if (__result != PlacementFailure.TooCloseToTown) return;
        // the game says "too close to a town": whether a click may place anyway is the Lua's to say (the question the native plugin asks too);
        // no Lua, no lift
        var around = TownBuilderMod.TownsHolding(at, towns, playerFactionId);
        if (!MeitouAdapter.Yes(MeitouAdapter.Ask("placement", around))) return;

        __result = PlacementFailure.None;
        TownBuilderMod.LogThrottled($"town block lifted at {at.X:0},{at.Y:0}");
    }
}
