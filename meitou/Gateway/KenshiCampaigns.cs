using System.Diagnostics;
using Meitou.Simulation.Population;
using MoonSharp.Interpreter;
using static TownBuilderMeitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// KenshiLua's faction war manager as infrastructure/campaigns.lua uses it: the campaigns and requests a faction runs, making campaign data,
/// starting a campaign, and the handle of a running one. A start is queued for <see cref="BailiffSystem"/>'s serial step. The race an event's
/// people are of comes from the Lua's Faction::chooseARace handler, as the native hook asks it. No rule is here.
/// </summary>
static class KenshiCampaigns
{
    static BailiffSnapshot Snap => BailiffSystem.Current;

    static readonly Stopwatch Clock = Stopwatch.StartNew();

    /// <summary>The Lua's handlers for Faction::chooseARace, noted as they register (Meitou's host keeps its list private).</summary>
    static readonly List<DynValue> ChooseHandlers = [];

    internal static void Reset() => ChooseHandlers.Clear();

    /// <summary>registerHandler(event, fn) as the host has it, noting the race hook's handlers on the way.</summary>
    internal static Func<CallbackArguments, DynValue> RegisterHandler(DynValue host) => args =>
    {
        if (args.Count > 1 && args[0].Type == DataType.String && args[0].String == "Faction::chooseARace") ChooseHandlers.Add(args[1]);
        return LuaScript.Call(host, All(args));
    };

    internal static Table WarManager(int faction)
    {
        var mgr = new Table(LuaScript);
        var meta = new Table(LuaScript);
        meta["__index"] = Fn(args =>
        {
            switch (Arg(args, 1).CastToString())
            {
                case "activeCampaigns":
                    return DynValue.NewTable(Array([.. Snap.Campaigns.Where(c => c.Faction == faction)
                        .Select(c => DynValue.NewTable(CampaignHandle(faction, c.CampaignId, c.Site)))]));
                case "campaignRequests":
                    return DynValue.NewTable(Array([.. Snap.Requests.Where(r => r.Faction == faction).Select(r =>
                    {
                        var request = new Table(LuaScript);
                        var data = new Table(LuaScript);
                        data["getDisplayName"] = Fn(_ => DynValue.NewString(r.DisplayName));
                        var target = new Table(LuaScript);
                        target["getName"] = Fn(_ => DynValue.NewString(KenshiWorld.TownAt(r.Site)?.Get("getName").Function is { } ? Snap.Towns.FirstOrDefault(t => t.Site == r.Site)?.Name ?? "?" : "?"));
                        request["data"] = data;
                        request["target"] = target;
                        request["timeToStart"] = DynValue.NewTable(KenshiWorld.Stamp(Snap.Days + r.DaysLeft));
                        return DynValue.NewTable(request);
                    })]));
                case "myTowns":
                    return DynValue.NewTable(new Table(LuaScript)); // the game picks the home town itself when none is given
                default:
                    return DynValue.Nil;
            }
        });
        mgr.MetaTable = meta;

        mgr["_createCampaignData"] = Fn(args =>
        {
            var data = new Table(LuaScript);
            data["stringID"] = Arg(args, 1).Table.Get("stringID");
            data["reset"] = Fn(_ => DynValue.Nil);
            data["_addDataFrom"] = Fn(_ => DynValue.Nil);
            return DynValue.NewTable(data);
        });

        // now:        triggerCampaign(town, data, home)
        // scheduled:  triggerCampaign(town, gd, hoursMin, hoursMax, home, flag, faction)
        mgr["triggerCampaign"] = Fn(args =>
        {
            var town = Arg(args, 1).Table;
            string sid = Arg(args, 2).Table.Get("stringID").String;
            int site = (int)town.Get("_site").Number;
            float hours = 0;
            if (args.Count > 4 && Arg(args, 4).Type != DataType.Nil)
            {
                hours = (float)(Arg(args, 3).CastToNumber() ?? 0);
            }
            else
            {
                // the event's people are of the race it asks for (the native Faction::chooseARace hook); here that picks the campaign copy forcing it
                string? squad = BailiffData.CampaignSquads.GetValueOrDefault(sid);
                string? race = AskRace(faction, squad);
                if (race is not null && BailiffData.RaceVariants.TryGetValue(sid + "|" + race, out string? variant)) sid = variant;
            }

            string requested = sid;
            BailiffSystem.Enqueue((w, population) =>
            {
                bool queued = population.RequestCampaign(w, faction, requested, CampaignTown.OfSite(site), hours);
                TownBuilderMod.Log($"bailiff: request {requested} at site {site} for faction {faction} in {hours:0.#} h: {(queued ? "queued" : "refused")}");
            });
            return DynValue.NewTable(CampaignHandle(faction, requested, site));
        });
        return mgr;
    }

    static string? AskRace(int faction, string? squad)
    {
        foreach (var handler in ChooseHandlers)
        {
            try
            {
                var template = new Table(LuaScript);
                template["stringID"] = squad ?? "";
                var race = LuaScript.Call(handler, DynValue.NewTable(KenshiWorld.Faction(faction, null)), DynValue.Nil, DynValue.NewTable(template), DynValue.Nil);
                if (race.Type == DataType.Table && race.Table.Get("stringID") is { Type: DataType.String } id) return id.String;
            }
            catch (Exception e)
            {
                TownBuilderMod.LogThrottled("bailiff race hook failed: " + e.Message);
            }
        }

        return null;
    }

    /// <summary>
    /// A campaign as infrastructure/campaigns.lua holds it: identity and phase read from the live campaign. A request is not a campaign until
    /// the game's request pass starts it, so until then it reads as phase 0, and one the game dropped reads as gone.
    /// </summary>
    static Table CampaignHandle(int faction, string sid, int site)
    {
        double askedAt = Clock.Elapsed.TotalSeconds;
        bool seen = false;
        var handle = new Table(LuaScript);
        handle["uniqueID"] = sid + "@" + site;
        var meta = new Table(LuaScript);
        meta["__index"] = Fn(args =>
        {
            if (Arg(args, 1).CastToString() != "currentPhase") return DynValue.Nil;

            var live = Snap.Campaigns.FirstOrDefault(c => c.Faction == faction && c.CampaignId == sid && c.Site == site);
            if (live is not null)
            {
                seen = true;
                return DynValue.NewNumber(live.Phase);
            }

            if (seen) throw new ScriptRuntimeException("campaign gone");
            if (Snap.Requests.Any(r => r.Faction == faction && r.CampaignId == sid && r.Site == site)) return DynValue.NewNumber(0);
            if (Clock.Elapsed.TotalSeconds - askedAt > 5) throw new ScriptRuntimeException("campaign gone");
            return DynValue.NewNumber(0);
        });
        meta["__newindex"] = Fn(args =>
        {
            if (Arg(args, 1).CastToString() == "currentPhase" && Arg(args, 2).CastToNumber() is { } phase
                && Snap.Campaigns.FirstOrDefault(c => c.Faction == faction && c.CampaignId == sid && c.Site == site) is { } live)
            {
                int id = live.Id, value = (int)phase;
                BailiffSystem.Enqueue((_, population) =>
                {
                    foreach (var war in population.Wars)
                    {
                        foreach (var campaign in war.Actives)
                        {
                            if (campaign.Id == id) campaign.Phase = value;
                        }
                    }
                });
            }

            return DynValue.Nil; // timeWithNoEnemies: the game has no such clock here
        });
        handle.MetaTable = meta;
        return handle;
    }
}
