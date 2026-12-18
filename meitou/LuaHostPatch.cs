using HarmonyLib;
using Meitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// Installs TownBuilder's MeitouClient adapter (<see cref="MeitouAdapter"/>) into its own Lua (scripts/init/townbuilder.lua, run by Meitou's built-in
/// KenshiLua host). The C# only exposes facts and applies commands; every decision is made in Lua (ARCHITECTURE.md). When the Lua is not
/// running or does not answer, the callers keep the base game's behaviour.
/// </summary>
[HarmonyPatch(typeof(KenshiLuaApi), nameof(KenshiLuaApi.Install))]
static class LuaInstallPatch
{
    const string ModId = "TownBuilder";

    static void Postfix(LuaSandbox sandbox, string modId)
    {
        if (modId != ModId) return;

        // townbuilder.host() == "meitou" is how scripts/townbuilder/ports/adapter.lua picks adapters/meitou.lua
        MeitouAdapter.Install(sandbox);
        FoodRunPatch.Install(sandbox);
        ProbeAdapter.Install(sandbox);
        TownBuilderMod.Log("TownBuilder: Lua functions exposed to " + modId);
    }
}

/// <summary>
/// One town around a point, as a question to the Lua gives it (whether it is "foreign", and what follows, is the Lua's to say).
/// </summary>
readonly record struct TownFact(string Name, double Radius, double Distance, bool PlayerOwned, bool Nest, string Faction);
