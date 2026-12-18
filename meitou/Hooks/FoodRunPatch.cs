using HarmonyLib;
using Meitou.Simulation.Kidnap;
using Meitou.Simulation.Locks;

namespace TownBuilderMeitou;

/// <summary>
/// The game gives no "Getting food" errand (<c>TownDutySystem.NpcFoodDesire</c>) in a town of another faction unless the player owns property
/// there (<c>FixtureRegistry.OwnsPropertyIn</c>, a bought house). The towns the Lua names (<see cref="FoodTowns"/>: the ones where the
/// player has built) count as property for that one question, and only while NpcFoodDesire asks it: every other rule of the game, and every
/// other caller of OwnsPropertyIn, is untouched. The Lua decides which towns; this only looks the answer up.
/// </summary>
static class FoodRunPatch
{
    /// <summary>True while this thread is inside NpcFoodDesire.</summary>
    [ThreadStatic]
    static bool asking;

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
            if (!__result && asking && FoodTowns.Contains(site)) __result = true;
        }
    }
}
