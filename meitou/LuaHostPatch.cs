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
        LuaBridge.Attach(sandbox);
        TownBuilderMod.Log("TownBuilder: Lua functions exposed to " + modId);
    }
}

/// <summary>
/// One town as the Lua sees it.
/// </summary>
readonly record struct TownFact(string Name, double Radius, double Distance, bool PlayerOwned, bool Nest, string Faction);

/// <summary>
/// Calls the global functions TownBuilder's Lua defines (scripts/townbuilder/meitou.lua).
/// </summary>
static class LuaBridge
{
    static LuaSandbox? sandbox;
    static bool synced;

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
    internal static bool Ask(string function, IReadOnlyList<TownFact> around, params object[] args)
    {
        facts = around;
        try
        {
            return Ask(function, false, args);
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

        sandbox.CallGlobal("TownBuilder_SettingChanged", key, value);
        Report("TownBuilder_SettingChanged");
    }

    /// <summary>
    /// Asks a yes/no question of the Lua; <paramref name="fallback"/> when it is not running or gives no boolean.
    /// </summary>
    internal static bool Ask(string function, bool fallback, params object[] args)
    {
        if (sandbox is null || sandbox.Faulted) return fallback;

        try
        {
            if (!synced)
            {
                synced = true;
                TownBuilderMod.PushSettings();
            }

            DynValue answer = sandbox.CallGlobal(function, args);
            Report(function);
            return answer.Type == DataType.Boolean ? answer.Boolean : fallback;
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
