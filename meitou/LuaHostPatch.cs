using HarmonyLib;
using Meitou.Lua;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// Gives TownBuilder's own Lua (scripts/init/townbuilder.lua, run by Meitou's built-in KenshiLua host) the functions it cannot get
/// from that host. They sit in a global <c>townbuilder</c> table that exists only under Meitou, so the Lua can tell the two games apart.
/// The C# only exposes things; the decisions stay in Lua (ARCHITECTURE.md).
/// </summary>
[HarmonyPatch(typeof(KenshiLuaApi), nameof(KenshiLuaApi.Install))]
static class LuaInstallPatch
{
    const string ModId = "TownBuilder";

    static void Postfix(LuaSandbox sandbox, string modId)
    {
        if (modId != ModId) return;

        sandbox.Expose("townbuilder", "host", _ => DynValue.NewString("meitou"));
        sandbox.Expose("townbuilder", "ping", args => DynValue.NewString("pong: " + (args.Count > 0 ? args[0].CastToString() : "")));
        TownBuilderMod.Log("TownBuilder: Lua functions exposed to " + modId);
    }
}
