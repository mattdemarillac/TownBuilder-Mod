using System.Collections.Concurrent;
using System.Numerics;
using Meitou.Simulation;
using Meitou.Simulation.Factions;
using Meitou.Simulation.Population;

namespace TownBuilderMeitou;

/// <summary>
/// The world side of the MeitouClient adapter (<see cref="MeitouAdapter"/>): facts for the Lua, and the Lua's commands applied. It decides nothing
/// (ARCHITECTURE.md). Each half second (serial step) it publishes an immutable <see cref="TownBuilderSnapshot"/> for the Lua, which runs on the UI
/// frame and may not read the live world, and applies the actions the Lua queued since. The queued actions are applied in the tick that finds
/// them, like the Lua host's own actions (they are not recorded commands).
/// </summary>
public sealed class WorldSnapshotSystem : ITickSystem
{
    const int PeriodTicks = 15;

    /// <summary>The live world and population, for the developer probe's reflection bridge only (Reflect.cs).</summary>
    internal static volatile World? LiveWorld;
    internal static volatile PopulationSystem? LivePopulation;

    /// <summary>
    /// What the Lua reads: the last snapshot, replaced whole.
    /// </summary>
    internal static volatile TownBuilderSnapshot Current = TownBuilderSnapshot.Empty;

    /// <summary>
    /// What the Lua asked for, applied in the next serial step.
    /// </summary>
    static readonly ConcurrentQueue<Action<World, PopulationSystem>> Actions = new();

    long lastTick = -PeriodTicks;

    internal static void Enqueue(Action<World, PopulationSystem> action) => Actions.Enqueue(action);

    /// <summary>
    /// The string ids of the dialogue lines whose effects have run since the last frame (the driving port for_running's "lineSaid" event).
    /// </summary>
    internal static readonly ConcurrentQueue<string> SaidLines = new();

    public void Schedule(World world)
    {
        LiveWorld = world;
        LivePopulation = world.SystemOf<PopulationSystem>();
        if (world.SystemOf<PopulationSystem>() is not { } population) return;

        while (Actions.TryDequeue(out var action))
        {
            try
            {
                action(world, population);
            }
            catch (Exception e)
            {
                TownBuilderMod.Log("host action failed: " + e.Message);
            }
        }

        if (world.Tick - lastTick < PeriodTicks) return;

        lastTick = world.Tick;
        try
        {
            Current = Publish(world, population);
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled("host snapshot failed: " + e.Message);
        }
    }

    static TownBuilderSnapshot Publish(World world, PopulationSystem population)
    {
        var data = population.Data;
        int player = world.Player.Faction;
        var table = world.Characters;

        // the player's characters (their places) and everyone else with a place, once
        List<Vector2> mine = [];
        List<SnapshotPerson> players = [];
        var people = new List<(Vector2 At, int Faction, string Race, string RaceName)>();
        var next = table.Next;
        for (int slot = 0; slot < table.HighWater && slot < next.Length; slot++)
        {
            if (!next[slot].Alive || table.Cold(slot) is not { } cold) continue;

            var at = new Vector2(next[slot].Position.X, next[slot].Position.Z);
            if (cold.IsPlayer || player >= 0 && cold.Faction == player)
            {
                mine.Add(at);
                players.Add(new SnapshotPerson(at.X, at.Y, cold.Faction, false, "", ""));
                continue;
            }

            if (cold.Animal is not null || cold.Race is not { } race) continue;

            people.Add((at, cold.Faction, race.StringId, race.Name));
        }

        // NPC towns the player has a building in
        List<SnapshotTown> towns = [];
        HashSet<SnapshotPerson> near = [];
        foreach (var site in data.Sites)
        {
            var town = site.Town;
            if (town.Type is Meitou.Data.Gameplay.TownType.Nest or Meitou.Data.Gameplay.TownType.NestMarker) continue;

            int owner = site.Index < data.SiteFactions.Count ? data.SiteFactions[site.Index] : -1;
            if (owner == player) continue;

            float radius = town.Radius;
            var here = world.Buildings.All.Where(b => b.Owner == player && !b.Destroyed
                && Vector2.Distance(new Vector2(b.Position.X, b.Position.Z), new Vector2(site.Position.X, site.Position.Z)) < radius).ToList();
            int buildings = here.Count;
            if (buildings == 0) continue;
            // the kinds of building there (record ids): a fact for the Lua, which decides what an event requires
            var records = here.Select(b => b.Record).Distinct(StringComparer.Ordinal).ToList();

            var centre = new Vector2(site.Position.X, site.Position.Z);
            float nearest = mine.Count == 0 ? float.MaxValue : mine.Min(p => Vector2.Distance(p, centre));

            // who is in town: not the player's, no animals, not an enemy of the player, no fogmen (as the native build counts them)
            var races = new Dictionary<string, (string Name, int Count)>();
            int count = 0;
            foreach (var p in people)
            {
                if (Vector2.Distance(p.At, centre) > radius + 300) continue;
                if (player >= 0 && data.Relations.IsHostile(p.Faction, player)) continue;
                if (p.RaceName.Contains("fog", StringComparison.OrdinalIgnoreCase)) continue;

                count++;
                races[p.Race] = (p.RaceName, races.GetValueOrDefault(p.Race).Count + 1);
            }

            var top = races.OrderByDescending(r => r.Value.Count).ThenBy(r => r.Key, StringComparer.Ordinal).FirstOrDefault();
            towns.Add(new SnapshotTown(town.Name, site.Index, owner, owner >= 0 ? data.Factions[owner].Name : "", buildings, nearest, count,
                top.Key ?? "", top.Key is null ? "" : top.Value.Name, centre.X, centre.Y, radius, records));
            foreach (var p in people)
            {
                if (Vector2.Distance(p.At, centre) > radius + 300) continue;
                near.Add(new SnapshotPerson(p.At.X, p.At.Y, p.Faction, player >= 0 && data.Relations.IsHostile(p.Faction, player), p.Race, p.RaceName));
            }
        }

        List<SnapshotCampaign> campaigns = [];
        List<SnapshotRequest> requests = [];
        foreach (var war in population.Wars)
        {
            foreach (var active in war.Actives)
            {
                campaigns.Add(new SnapshotCampaign(active.Id, active.CampaignId, war.Faction, active.Target.Site, active.Phase,
                    population.CampaignOf(active.CampaignId)?.DisplayName ?? ""));
            }

            foreach (var request in war.Requests)
            {
                requests.Add(new SnapshotRequest(request.CampaignId, war.Faction, request.Target.Site, (request.Due - world.GameHours) / 24,
                    population.CampaignOf(request.CampaignId)?.DisplayName ?? ""));
            }
        }

        return new TownBuilderSnapshot(world.GameHours / 24, world.Player.Money, player, player >= 0 ? data.Factions[player].Name : "", towns, [.. near],
            players, campaigns, requests, [.. data.Factions.Select(f => f.Name)]);
    }
}

internal sealed record SnapshotTown(string Name, int Site, int Faction, string FactionName, int Buildings, double NearestPlayer, int Count,
    string TopRace, string TopRaceName, double X, double Z, double Radius, IReadOnlyList<string> Records);

internal sealed record SnapshotPerson(double X, double Z, int Faction, bool Hostile, string Race, string RaceName);

internal sealed record SnapshotCampaign(int Id, string CampaignId, int Faction, int Site, int Phase, string DisplayName);

internal sealed record SnapshotRequest(string CampaignId, int Faction, int Site, double DaysLeft, string DisplayName);

internal sealed record TownBuilderSnapshot(double Days, long Money, int PlayerFactionIndex, string PlayerFaction, IReadOnlyList<SnapshotTown> Towns,
    IReadOnlyList<SnapshotPerson> People, IReadOnlyList<SnapshotPerson> Players, IReadOnlyList<SnapshotCampaign> Campaigns,
    IReadOnlyList<SnapshotRequest> Requests, IReadOnlyList<string> FactionNames)
{
    internal static readonly TownBuilderSnapshot Empty = new(0, 0, -1, "", [], [], [], [], [], []);
}
