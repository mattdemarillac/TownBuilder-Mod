using System.Reflection;
using HarmonyLib;
using Meitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// After each UI frame of the Lua host: the per-frame events (<see cref="LuaEvents.Frame"/>).
/// </summary>
[HarmonyPatch]
static class FramePatch
{
    // Meitou 0.28 split Tick into Tick(events) => Tick(events, seconds), so naming it is ambiguous ("Ambiguous match found"):
    // patch the overload with the most parameters, the one that does the work (the only one before 0.28), so this fires once a step
    static MethodBase TargetMethod() =>
        AccessTools.GetDeclaredMethods(typeof(KenshiLuaHost))
            .Where(m => m.Name == nameof(KenshiLuaHost.Tick))
            .OrderByDescending(m => m.GetParameters().Length)
            .First();

    static void Postfix() => LuaEvents.Frame();
}
