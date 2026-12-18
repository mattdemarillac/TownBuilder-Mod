using System.Diagnostics;
using Meitou.Lua;
using MoonSharp.Interpreter;
using static TownBuilderMeitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// Every event this mod fires into TownBuilder's Lua, the same events KenshiLua and the native plugin fire under the original game
/// (scripts/townbuilder/ports/for_running.lua, for_placing.lua), and the answers the Lua gives back through the gateway. The other half of
/// the surface is <see cref="LuaGateway"/>: what the Lua can call.
///
///   every UI frame (<see cref="Frame"/>)
///     MainBarGUI::_NV_update                    the tick
///     Building::_NV_onBuildingLoaded (building) a building of yours in a town, once per kind and town (the Lua learns its towns from these)
///     Dialogue::_doActions (nil, line)          a dialogue line's effects ran
///   when the menu changes (<see cref="SettingChanged"/>)
///     TownBuilder_SettingChanged (key, value)
///   when the game asks (they return the Lua's answer; no Lua or no answer: no)
///     TownBuilder_PlacementCandidate (...)      may a click place here       answer: TownBuilder_setAllow
///     TownBuilder_JoinCandidate (record, x, z)  should the site join the town answer: TownBuilder_setJoin
///   while a question runs, townbuilder.townsAt() gives the towns around the spot (<see cref="TownsAround"/>)
/// </summary>
static class LuaEvents
{
    static LuaSandbox? sandbox;
    static bool synced;
    static readonly Dictionary<string, bool> answers = [];
    static IReadOnlyList<TownFact> around = [];
    static readonly HashSet<string> announced = [];
    static readonly Stopwatch Clock = Stopwatch.StartNew();
    static double lastBuildings = -10;

    /// <summary>Takes the sandbox of a (re)started Lua mod; the menu values go to it again before the next event.</summary>
    internal static void Attach(LuaSandbox lua)
    {
        sandbox = lua;
        synced = false;
        announced.Clear();
    }

    static bool Running => sandbox is not null && !sandbox.Faulted;

    // ------------------------------------------------------------------------------------------------------------ every frame

    /// <summary>Once per UI frame, after the Lua host's tick (Hooks/FramePatch). Nothing the Lua throws reaches the game.</summary>
    internal static void Frame()
    {
        if (!Running) return;

        try
        {
            EnsureSynced();
            double now = Clock.Elapsed.TotalSeconds;
            if (now - lastBuildings >= 0.5)
            {
                lastBuildings = now;
                foreach (var town in BailiffSystem.Current.Towns)
                {
                    foreach (string record in town.Records)
                    {
                        if (announced.Add(town.Site + "|" + record)) Tick("Building::_NV_onBuildingLoaded", KenshiWorld.Building(town, record));
                    }
                }
            }

            while (BailiffSystem.SaidLines.TryDequeue(out string? id))
            {
                var line = new Table(LuaScript);
                line["getStringID"] = Fn(_ => DynValue.NewString(id));
                Tick("Dialogue::_doActions", DynValue.Nil, line);
            }

            Tick("MainBarGUI::_NV_update", DynValue.Nil);
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled("Lua frame failed, ignored: " + e.GetType().Name + ": " + e.Message);
        }
    }

    // ------------------------------------------------------------------------------------------------------------ settings

    /// <summary>Gives the Lua the menu values once (its own defaults hold until then), before the first event it gets.</summary>
    static void EnsureSynced()
    {
        if (synced || !Running) return;

        synced = true;
        TownBuilderMod.PushSettings();
    }

    /// <summary>TownBuilder_SettingChanged: one menu value changed (Meitou's menu holds them; the Lua's config follows).</summary>
    internal static void SettingChanged(string key, bool value)
    {
        if (!Running) return;

        Fire("TownBuilder_SettingChanged", key, value);
    }

    // ------------------------------------------------------------------------------------------------------------ questions

    /// <summary>TownBuilder_PlacementCandidate: the game says "too close to a town"; may a click place anyway?</summary>
    internal static bool PlacementCandidate(IReadOnlyList<TownFact> towns) =>
        Ask("TownBuilder_PlacementCandidate", "allow", towns, DynValue.Nil, false, true, false);

    /// <summary>TownBuilder_JoinCandidate: a site placed inside a town; should it join the town instead of founding an outpost?</summary>
    internal static bool JoinCandidate(IReadOnlyList<TownFact> towns, string record, double x, double z) =>
        Ask("TownBuilder_JoinCandidate", "join", towns, record, x, z);

    /// <summary>TownBuilder_setAllow(allow) / TownBuilder_setJoin(join): the answer to the question being asked.</summary>
    internal static DynValue Answer(string key, CallbackArguments args)
    {
        answers[key] = args.Count > 0 && args[0].CastToBool();
        return DynValue.True;
    }

    /// <summary>townbuilder.townsAt(): the towns around the spot of the question being asked; empty outside a question.</summary>
    internal static DynValue TownsAround(CallbackArguments _)
    {
        var list = new Table(LuaScript);
        int index = 1;
        foreach (var fact in around)
        {
            var row = new Table(LuaScript);
            row["name"] = fact.Name;
            row["radius"] = fact.Radius;
            row["distance"] = fact.Distance;
            row["playerOwned"] = fact.PlayerOwned;
            row["nest"] = fact.Nest;
            row["faction"] = fact.Faction;
            list[index++] = row;
        }

        return DynValue.NewTable(list);
    }

    static bool Ask(string name, string answer, IReadOnlyList<TownFact> towns, params object[] args)
    {
        if (!Running) return false;

        around = towns;
        try
        {
            EnsureSynced();
            answers.Remove(answer);
            Fire(name, args);
            return answers.TryGetValue(answer, out bool given) && given;
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled($"{name} failed: {e.Message}");
            return false;
        }
        finally
        {
            around = [];
        }
    }

    // ------------------------------------------------------------------------------------------------------------ firing

    /// <summary>Fires a KenshiLua event through the host's dispatcher, as the game's own hooks do, and logs a Lua error it left.</summary>
    static void Fire(string name, params object[] args)
    {
        Tick(name, args);
        if (sandbox!.LastError is { } error) TownBuilderMod.LogThrottled($"Lua {name}: {error}");
    }

    /// <summary>The same for the per-frame events: their errors are the Lua's own to log (its hooks are crash-guarded).</summary>
    static void Tick(string name, params object[] args)
    {
        object[] dispatch = new object[args.Length + 1];
        dispatch[0] = name;
        System.Array.Copy(args, 0, dispatch, 1, args.Length);
        sandbox!.CallGlobal("__kl_dispatch", dispatch);
    }
}

/// <summary>One town around a spot, as the Lua sees it in townbuilder.townsAt().</summary>
readonly record struct TownFact(string Name, double Radius, double Distance, bool PlayerOwned, bool Nest, string Faction);
