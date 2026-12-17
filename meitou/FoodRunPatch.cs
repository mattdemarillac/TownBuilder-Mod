using HarmonyLib;
using Meitou.Lua;
using Meitou.Simulation.Kidnap;
using Meitou.Simulation.Locks;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The game gives no "Getting food" errand (<c>TownDutySystem.NpcFoodDesire</c>) in a town of another faction unless the player owns property
/// there (<c>FixtureRegistry.OwnsPropertyIn</c>, a bought house). The towns the Lua names (<c>townbuilder.setFoodTowns</c>: the ones where the
/// player has built) count as property for that one question, and only while NpcFoodDesire asks it: every other rule of the game, and every
/// other caller of OwnsPropertyIn, is untouched. The Lua decides which towns; this only looks the answer up.
/// </summary>
static class FoodRunPatch
{
    /// <summary>The town sites the Lua allowed, replaced whole (read on the simulation thread, written on the UI frame).</summary>
    static volatile HashSet<int> sites = [];

    /// <summary>True while this thread is inside NpcFoodDesire.</summary>
    [ThreadStatic]
    static bool asking;

    internal static void Install(LuaSandbox sandbox)
    {
        sandbox.Expose("townbuilder", "setFoodTowns", args =>
        {
            var next = new HashSet<int>();
            if (args.Count > 0 && args[0].Type == DataType.Table)
            {
                foreach (var v in args[0].Table.Values)
                {
                    if (v.Type == DataType.Number) next.Add((int)v.Number);
                }
            }

            sites = next;
            return DynValue.True;
        });
    }

    [HarmonyPatch(typeof(TownDutySystem), "NpcFoodDesire")]
    static class Ask
    {
        static void Prefix() => asking = true;

        static void Finalizer() => asking = false;
    }

    [HarmonyPatch(typeof(FixtureRegistry), nameof(FixtureRegistry.OwnsPropertyIn))]
    static class Property
    {
        static void Postfix(int site, ref bool __result)
        {
            if (!__result && asking && sites.Contains(site)) __result = true;
        }
    }
}
