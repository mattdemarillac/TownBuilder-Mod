using System.Numerics;
using HarmonyLib;
using Meitou.Data.Gameplay;
using Meitou.Data.Gameplay.Construction;

var town = PlacementTown.Outpost(new Vector2(0, 0), 1000, false);
var towns = new List<PlacementTown> { town };
var building = new BuildingBuildData { Id = "b", Name = "b" };
Console.WriteLine("before: " + PlacementRules.TownBlock(building, new Vector2(100, 100), towns, "player"));
var harmony = new Harmony("test");
harmony.PatchAll(System.Reflection.Assembly.LoadFrom(args[0]));
Console.WriteLine("inside: " + PlacementRules.TownBlock(building, new Vector2(100, 100), towns, "player"));
Console.WriteLine("edge (outside radius, within 2.5x): " + PlacementRules.TownBlock(building, new Vector2(1500, 0), towns, "player"));
