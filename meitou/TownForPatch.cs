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

        List<TownFact> around = [];
        foreach (var town in sites)
        {
            float dx = town.Position.X - site.Position.X;
            float dz = town.Position.Z - site.Position.Z;
            double distance = Math.Sqrt(dx * dx + dz * dz);
            if (distance >= town.Town.Radius) continue;

            bool nest = town.Town.Type is TownType.Nest or TownType.NestMarker;
            around.Add(new TownFact(town.Town.Name, town.Town.Radius, distance, false, nest, town.Town.Faction ?? ""));
        }

        // whether the site joins that town is the Lua's to say (event TownBuilder_JoinCandidate); no Lua, an outpost as in the base game
        if (!LuaBridge.AnyForeign(around)
            || !LuaBridge.Ask("TownBuilder_JoinCandidate", "join", around, site.Record.ToString(), (double)site.Position.X, (double)site.Position.Z))
            return true;

        __result = 0;
        TownBuilderMod.Log($"site {site.Record} placed inside {around[0].Name}: joins the town, no outpost");
        return false;
    }
}