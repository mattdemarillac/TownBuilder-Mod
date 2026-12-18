using HarmonyLib;
using Meitou.Modding;
using Meitou.Simulation;

namespace TownBuilderMeitou;

/// <summary>
/// TownBuilder under MeitouClient: the mod's entry point and its menu (Settings > Mods). Everything the Lua can call is in
/// <see cref="LuaGateway"/>, every event it gets in <see cref="LuaEvents"/>; the patches into the game are in Hooks/, the simulation-side
/// snapshot in World/, the data-phase records in Data/.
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
        modContext.AddSystem("townbuilder_bailiff", _ => new BailiffSystem(), SystemAnchor.End);
        modContext.Harmony.PatchAll(typeof(TownBuilderMod).Assembly);
        modContext.Log("TownBuilder: building inside towns enabled");
    }

    /// <summary>
    /// Sends the menu values to the Lua, under the names its config uses.
    /// </summary>
    internal static void PushSettings()
    {
        LuaEvents.SettingChanged("CLICK_PLACEMENT", Settings.ClickPlacement);
        LuaEvents.SettingChanged("FIX_OUTPOST", Settings.JoinTown);
        LuaEvents.SettingChanged("BAILIFF", Settings.TaxVisits);
        LuaEvents.SettingChanged("FOOD_RUNS", Settings.FoodRuns);
        LuaEvents.SettingChanged("DEV_MODE", Settings.DeveloperMode);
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
