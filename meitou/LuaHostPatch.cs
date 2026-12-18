using System.Reflection;
using HarmonyLib;
using Meitou.Lua;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The bridge between this C# mod and TownBuilder's own Lua (scripts/init/townbuilder.lua, run by Meitou's built-in KenshiLua host).
/// The C# only exposes facts and applies answers; every decision is made in Lua (ARCHITECTURE.md). A global <c>townbuilder</c> table
/// exists only under Meitou, so the Lua can tell the two games apart. When the Lua is not running or does not answer, the callers fall
/// back to the mod's original behaviour.
/// </summary>
[HarmonyPatch(typeof(KenshiLuaApi), nameof(KenshiLuaApi.Install))]
static class LuaInstallPatch
{
    const string ModId = "TownBuilder";

    static void Postfix(LuaSandbox sandbox, string modId)
    {
        if (modId != ModId) return;

        sandbox.Expose("townbuilder", "host", _ => DynValue.NewString("meitou"));
        // The towns whose radius holds the point being asked about: { name, radius, distance, playerOwned, nest, faction } each.
        sandbox.Expose("townbuilder", "townsAt", _ => LuaBridge.TownsTable(sandbox));
        // the answers, as the native plugin's TownBuilder_setAllow is: the shared Lua calls them from its handlers
        sandbox.Expose("", "TownBuilder_setAllow", args => LuaBridge.Answer("allow", args.Count > 0 && args[0].CastToBool()));
        sandbox.Expose("", "TownBuilder_setJoin", args => LuaBridge.Answer("join", args.Count > 0 && args[0].CastToBool()));
        FoodRunPatch.Install(sandbox);
        ProbeAdapter.Install(sandbox);
        KenshiLuaAdapter.Install(sandbox);
        LuaBridge.Attach(sandbox);
        TownBuilderMod.Log("TownBuilder: Lua functions exposed to " + modId);
    }
}

/// <summary>
/// One town as the Lua sees it.
/// </summary>
readonly record struct TownFact(string Name, double Radius, double Distance, bool PlayerOwned, bool Nest, string Faction)
{
    /// <summary>A town the player does not own and that is not a nest: a fact; what to do about it is the Lua's to say.</summary>
    public bool Foreign => !Nest && !PlayerOwned;
}

/// <summary>
/// Fires the events TownBuilder's shared Lua listens for, as the native plugin does, and collects the answers it gives through the exposed functions.
/// </summary>
static class LuaBridge
{
    static LuaSandbox? sandbox;
    static bool synced;
    static readonly Dictionary<string, bool> answers = [];

    /// <summary>What a handler gave through TownBuilder_setAllow / TownBuilder_setJoin.</summary>
    /// <summary>
    /// Gives the Lua the menu values once (the Lua's own defaults hold until then); the adapter calls it on the first frame the Lua runs.
    /// </summary>
    internal static void EnsureSynced()
    {
        if (synced || sandbox is null || sandbox.Faulted) return;

        synced = true;
        TownBuilderMod.PushSettings();
    }

    /// <summary>Whether any of the towns is one the player neither owns nor is a nest.</summary>
    internal static bool AnyForeign(IReadOnlyList<TownFact> towns)
    {
        foreach (var town in towns)
        {
            if (town.Foreign) return true;
        }

        return false;
    }

    internal static DynValue Answer(string key, bool value)
    {
        answers[key] = value;
        return DynValue.True;
    }

    /// <summary>
    /// The towns around the point of the question being asked, for <c>townbuilder.townsAt()</c>; empty outside a question.
    /// </summary>
    static IReadOnlyList<TownFact> facts = [];

    internal static DynValue TownsTable(LuaSandbox lua)
    {
        // LuaSandbox.Script is not public: reach it by reflection
        var script = (Script)typeof(LuaSandbox).GetProperty("Script", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)!.GetValue(lua)!;
        Table list = new(script);
        int index = 1;
        foreach (var fact in facts)
        {
            Table row = new(script);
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

    /// <summary>
    /// Asks a question with <paramref name="around"/> as the towns <c>townsAt()</c> returns while it runs.
    /// </summary>
    internal static bool Ask(string function, string answer, IReadOnlyList<TownFact> around, params object[] args)
    {
        facts = around;
        try
        {
            return Ask(function, answer, false, args);
        }
        finally
        {
            facts = [];
        }
    }

    /// <summary>
    /// Takes the sandbox of a (re)started Lua mod; the menu values go to it again before the next question.
    /// </summary>
    internal static void Attach(LuaSandbox lua)
    {
        sandbox = lua;
        synced = false;
    }

    /// <summary>
    /// Tells Lua one menu value changed (the Meitou menu holds them; Lua's config follows).
    /// </summary>
    internal static void Push(string key, bool value)
    {
        if (sandbox is null || sandbox.Faulted) return;

        sandbox.CallGlobal("__kl_dispatch", "TownBuilder_SettingChanged", key, value);
        Report("TownBuilder_SettingChanged");
    }

    /// <summary>
    /// Fires an event and returns the yes/no the Lua's handler gave; <paramref name="fallback"/> when it is not running or gives none.
    /// </summary>
    internal static bool Ask(string function, string answer, bool fallback, params object[] args)
    {
        if (sandbox is null || sandbox.Faulted) return fallback;

        try
        {
            EnsureSynced();
            answers.Remove(answer);
            object[] dispatch = new object[args.Length + 1];
            dispatch[0] = function;
            Array.Copy(args, 0, dispatch, 1, args.Length);
            sandbox.CallGlobal("__kl_dispatch", dispatch);
            Report(function);
            return answers.TryGetValue(answer, out bool given) ? given : fallback;
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled($"{function} failed: {e.Message}");
            return fallback;
        }
    }

    static void Report(string function)
    {
        if (sandbox?.LastError is { } error) TownBuilderMod.LogThrottled($"Lua {function}: {error}");
    }
}
