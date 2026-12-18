using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The towns the Lua says count as yours for the game's food-run rule (application/food.lua through for_feeding): the towns where you have
/// built. Registered by <see cref="LuaGateway"/> as townbuilder.setFoodTowns; Hooks/FoodRunPatch reads it.
/// </summary>
static class FoodTowns
{
    /// <summary>The town sites, replaced whole (read on the simulation thread, written on the UI frame).</summary>
    static volatile HashSet<int> sites = [];

    internal static bool Contains(int site) => sites.Contains(site);

    /// <summary>townbuilder.setFoodTowns(sites)</summary>
    internal static DynValue Set(CallbackArguments args)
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
    }
}
