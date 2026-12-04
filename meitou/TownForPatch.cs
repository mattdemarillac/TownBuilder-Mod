using System.Numerics;
using HarmonyLib;
using Meitou.Data.Gameplay;
using Meitou.Data.Gameplay.Construction;
using Meitou.Simulation;
using Meitou.Simulation.Construction;
using Meitou.Simulation.Population;

namespace TownBuilderMeitou;

/// <summary>
/// A site placed inside a real town joins that town instead of founding a "Your Outpost": its town stays 0, so the final pass
/// (<c>AssignFinalTowns</c>) gives it the closest containing town.
/// </summary>
[HarmonyPatch(typeof(ConstructionSystem), "TownFor")]
static class TownForPatch
{
    static bool Prefix(World world, BuildSite site, ref int __result)
    {
        if (site.Parent is not null) return true;
        if (world.SystemOf<PopulationSystem>()?.Data.Sites is not { } sites) return true;

        foreach (var town in sites)
        {
            if (town.Town.Type is TownType.Nest or TownType.NestMarker) continue;

            float dx = town.Position.X - site.Position.X;
            float dz = town.Position.Z - site.Position.Z;
            if (dx * dx + dz * dz >= town.Town.Radius * town.Town.Radius) continue;

            // Lua decides (config.FIX_OUTPOST); the facts it gets are the site record and the town's name
            if (!LuaBridge.Ask("TownBuilder_JoinTown", true, site.Record.ToString(), town.Town.Name)) return true;

            __result = 0;
            TownBuilderMod.Log($"site {site.Record} placed inside {town.Town.Name}: joins the town, no outpost");
            return false;
        }

        return true;
    }
}
