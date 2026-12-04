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
        LuaBridge.Attach(sandbox);
        TownBuilderMod.Log("TownBuilder: Lua functions exposed to " + modId);
    }
}

/// <summary>
/// Calls the global functions TownBuilder's Lua defines (scripts/townbuilder/meitou.lua).
/// </summary>
static class LuaBridge
{
    static LuaSandbox? sandbox;
    static bool synced;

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
