using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The towns the Lua says count as yours for the game's food-run rule (application/food.lua through for_feeding): the towns where you have
/// built. Registered by <see cref="LuaGateway"/> as TownBuilder_setFoodTowns, the native plugin's function; Hooks/FoodRunPatch reads it.
/// </summary>
static class FoodTowns
{
    /// <summary>The town sites, replaced whole (read on the simulation thread, written on the UI frame).</summary>
    static volatile HashSet<int> sites = [];

    internal static bool Contains(int site) => sites.Contains(site);

    /// <summary>TownBuilder_setFoodTowns(town, ...): the towns as <see cref="KenshiWorld"/> gives them (each knows its site)</summary>
    internal static DynValue Set(CallbackArguments args)
    {
        var next = new HashSet<int>();
        for (int i = 0; i < args.Count; i++)
        {
            if (args[i].Type == DataType.Table && args[i].Table.Get("_site") is { Type: DataType.Number } site) next.Add((int)site.Number);
        }

        sites = next;
        return DynValue.True;
    }
}
