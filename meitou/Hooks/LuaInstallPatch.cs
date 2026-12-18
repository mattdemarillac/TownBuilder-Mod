using HarmonyLib;
using Meitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// When Meitou's KenshiLua host sets up TownBuilder's Lua (scripts/init/townbuilder.lua), before any script runs: the gateway goes in.
/// </summary>
[HarmonyPatch(typeof(KenshiLuaApi), nameof(KenshiLuaApi.Install))]
static class LuaInstallPatch
{
    const string ModId = "TownBuilder";

    static void Postfix(LuaSandbox sandbox, string modId)
    {
        if (modId != ModId) return;

        LuaGateway.Install(sandbox);
        TownBuilderMod.Log("TownBuilder: Lua gateway installed for " + modId);
    }
}
