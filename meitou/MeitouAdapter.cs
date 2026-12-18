using System.Diagnostics;
using System.Reflection;
using HarmonyLib;
using Meitou.Lua;
using Meitou.Localisation;
using Meitou.Simulation.Factions;
using Meitou.Simulation.Population;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The C# half of TownBuilder's MeitouClient adapter (adapters/meitou.lua is the Lua half): it implements the ports the Lua domain owns
/// (scripts/townbuilder/ports/for_*.lua) on MeitouClient. Facts out
/// as plain tables read from the last <see cref="TownBuilderSnapshot"/>, commands in as queued world actions applied by <see cref="WorldSnapshotSystem"/>,
/// events and questions to the Lua. Nothing here decides anything (ARCHITECTURE.md). Runs on the UI frame, where the Lua runs.
/// </summary>
static class MeitouAdapter
{
    static LuaSandbox? sandbox;
    static Script script = null!;
    static bool synced;
    static TownBuilderSnapshot Snap => WorldSnapshotSystem.Current;

    static readonly Stopwatch Clock = Stopwatch.StartNew();

    /// <summary>The visits started from the Lua: id to what the game was asked for.</summary>
    static readonly Dictionary<string, Visit> Visits = [];

    sealed class Visit(int faction, string campaign, int site, double askedAt)
    {
        public int Faction { get; } = faction;
        public string Campaign { get; } = campaign;
        public int Site { get; } = site;
        public double AskedAt { get; } = askedAt;
        public bool Seen { get; set; }
    }

    // ------------------------------------------------------------------------------------------------------------ install

    internal static void Install(LuaSandbox lua)
    {
        sandbox = lua;
        script = ScriptOf(lua);
        synced = false;
        Visits.Clear();

        // the Lua's own output goes to Meitou's console; keep the recent lines for the diagnostic report
        var printHost = script.Globals.Get("print");
        script.Globals["print"] = Fn(args =>
        {
            var line = new System.Text.StringBuilder();
            for (int i = 0; i < args.Count; i++)
            {
                if (i > 0) line.Append('\t');
                line.Append(args[i].CastToString());
            }

            DiagnosticReport.Remember(line.ToString());
            return printHost.Type == DataType.Nil ? DynValue.Nil : script.Call(printHost, [.. Enumerable.Range(0, args.Count).Select(i => args[i])]);
        });

        lua.Expose("townbuilder", "host", _ => DynValue.NewString("meitou"));
        lua.Expose("townbuilder", "language", _ => DynValue.NewString(Language));

        // facts
        lua.Expose("townbuilder", "day", _ => DynValue.NewNumber(Snap.Days));
        lua.Expose("townbuilder", "playerTowns", _ => DynValue.NewTable(PlayerTowns()));
        lua.Expose("townbuilder", "playerPositions", _ => DynValue.NewTable(List(Snap.Players.Select(p => Point(p.X, p.Z)))));
        lua.Expose("townbuilder", "census", args => DynValue.NewTable(Census(Int(args, 0))));
        lua.Expose("townbuilder", "factionBusy", args =>
        {
            int faction = Int(args, 0);
            return DynValue.NewBoolean(faction < 0 || Snap.Campaigns.Any(c => c.Faction == faction) || Snap.Requests.Any(r => r.Faction == faction));
        });
        lua.Expose("townbuilder", "playerMoney", _ => DynValue.NewNumber(Snap.Money));

        // commands
        lua.Expose("townbuilder", "notify", args =>
        {
            string text = Arg(args, 0).CastToString() ?? "";
            WorldSnapshotSystem.Enqueue((w, _) => w.Post(text));
            return DynValue.True;
        });
        lua.Expose("townbuilder", "prepareEvent", args =>
        {
            string campaign = Arg(args, 0).CastToString() ?? "";
            return BailiffData.CampaignSquads.ContainsKey(campaign)
                ? DynValue.True
                : DynValue.NewTuple(DynValue.False, DynValue.NewString($"the data phase made no record {campaign}"));
        });
        lua.Expose("townbuilder", "startEvent", args => StartEvent(Arg(args, 0).CastToString() ?? "", Int(args, 1), Arg(args, 2).CastToString()));
        lua.Expose("townbuilder", "visitPhase", args => VisitPhase(Arg(args, 0).CastToString() ?? ""));
        lua.Expose("townbuilder", "holdVisit", args => HoldVisit(Arg(args, 0).CastToString() ?? ""));
        lua.Expose("townbuilder", "affectRelations", args =>
        {
            int faction = Int(args, 0);
            float amount = (float)(Arg(args, 1).CastToNumber() ?? 0);
            if (faction < 0) return DynValue.NewTuple(DynValue.False, DynValue.NewString("no such faction"));

            WorldSnapshotSystem.Enqueue((w, population) =>
            {
                int player = w.Player.Faction;
                if (player < 0) return;

                var cause = new RelationCause(RelationCauseType.Dialogue, default, default, default);
                PlayerRelations.Add(w, population.Data.Relations, faction, player, amount, cause);
            });
            return DynValue.True;
        });
    }

    /// <summary>The game's language code, such as <c>en_GB</c> or <c>ru_RU</c>.</summary>
    internal static string Language => Loc.Language.Code;

    /// <summary>LuaSandbox.Script is not public: reach it by reflection.</summary>
    internal static Script ScriptOf(LuaSandbox lua) =>
        (Script)typeof(LuaSandbox).GetProperty("Script", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)!.GetValue(lua)!;

    // ------------------------------------------------------------------------------------------------------------ events and questions

    /// <summary>
    /// Once per UI frame, after the Lua host's tick: the menu values the first time, the dialogue lines said since, then the tick.
    /// </summary>
    internal static void Frame()
    {
        if (sandbox is null || sandbox.Faulted) return;

        // whatever the Lua (a developer probe included) throws stays here: it must never reach the game
        try
        {
            EnsureSynced();
            while (WorldSnapshotSystem.SaidLines.TryDequeue(out string? id)) Dispatch("TownBuilder_LineSaid", id);
            Dispatch("TownBuilder_Tick");
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled("Lua frame failed, ignored: " + e.GetType().Name + ": " + e.Message);
        }
    }

    /// <summary>
    /// Gives the Lua the menu values once (the Lua's own defaults hold until then).
    /// </summary>
    static void EnsureSynced()
    {
        if (synced || sandbox is null || sandbox.Faulted) return;

        synced = true;
        TownBuilderMod.PushSettings();
    }

    /// <summary>
    /// Tells the Lua one menu value changed (the Meitou menu holds them; the Lua's config follows).
    /// </summary>
    internal static void Setting(string key, bool value) => Dispatch("TownBuilder_SettingChanged", key, value);

    static void Dispatch(string name, params object[] args)
    {
        if (sandbox is null || sandbox.Faulted) return;

        object[] all = new object[args.Length + 1];
        all[0] = name;
        Array.Copy(args, 0, all, 1, args.Length);
        sandbox.CallGlobal("__kl_dispatch", all);
        if (sandbox.LastError is { } error) TownBuilderMod.LogThrottled($"Lua {name}: {error}");
    }

    /// <summary>
    /// Asks the Lua a question (TownBuilder_ask) about the towns around a point; the answer's values, or none when the Lua is not running,
    /// fails or has no answer (the callers then keep the base game's behaviour).
    /// </summary>
    internal static DynValue[] Ask(string question, IReadOnlyList<TownFact> around)
    {
        if (sandbox is null || sandbox.Faulted) return [];

        try
        {
            EnsureSynced();
            var answer = sandbox.CallGlobal("TownBuilder_ask", question, DynValue.NewTable(TownsTable(around)));
            if (sandbox.LastError is { } error) TownBuilderMod.LogThrottled($"Lua {question}: {error}");
            return answer.Type == DataType.Tuple ? answer.Tuple : [answer];
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled($"{question} failed: {e.Message}");
            return [];
        }
    }

    /// <summary>Whether the Lua's first answer is yes.</summary>
    internal static bool Yes(DynValue[] answer, int index = 0) => answer.Length > index && answer[index].CastToBool();

    static Table TownsTable(IReadOnlyList<TownFact> facts) => List(facts.Select(fact =>
    {
        Table row = new(script);
        row["name"] = fact.Name;
        row["radius"] = fact.Radius;
        row["distance"] = fact.Distance;
        row["playerOwned"] = fact.PlayerOwned;
        row["nest"] = fact.Nest;
        row["faction"] = fact.Faction;
        return row;
    }));

    // ------------------------------------------------------------------------------------------------------------ facts

    static Table PlayerTowns() => List(Snap.Towns.Select(fact =>
    {
        var town = new Table(script);
        town["id"] = fact.Site;
        town["name"] = fact.Name;
        town["x"] = fact.X;
        town["z"] = fact.Z;
        town["radius"] = fact.Radius;
        town["factionId"] = fact.Faction;
        town["factionName"] = fact.FactionName;
        town["factionIsPlayer"] = fact.Faction == Snap.PlayerFactionIndex;
        var buildings = new Table(script);
        foreach (string record in fact.Records) buildings[record] = true;
        town["buildings"] = buildings;
        return town;
    }));

    /// <summary>
    /// Who is in the town and not an enemy of the player (no animals, no fogmen): the people the snapshot found there.
    /// </summary>
    static Table Census(int site)
    {
        var result = new Table(script);
        var fact = Snap.Towns.FirstOrDefault(t => t.Site == site);
        if (fact is null)
        {
            result["ok"] = false;
            result["count"] = 0;
            result["races"] = new Table(script);
            result["error"] = $"no town with your buildings at site {site}";
            return result;
        }

        var counted = new Dictionary<string, (string Name, int Count)>(StringComparer.Ordinal);
        int count = 0;
        foreach (var person in Snap.People)
        {
            double dx = person.X - fact.X, dz = person.Z - fact.Z;
            if (Math.Sqrt(dx * dx + dz * dz) > fact.Radius + 300 || person.Hostile) continue;
            if (person.RaceName.Contains("fog", StringComparison.OrdinalIgnoreCase)) continue;

            count++;
            counted[person.Race] = (person.RaceName, counted.GetValueOrDefault(person.Race).Count + 1);
        }

        var races = new Table(script);
        foreach (var (_, (name, n)) in counted) races[name] = n;
        result["ok"] = true;
        result["count"] = count;
        result["races"] = races;
        var top = counted.OrderByDescending(r => r.Value.Count).ThenBy(r => r.Key, StringComparer.Ordinal).FirstOrDefault();
        if (top.Key is not null)
        {
            result["topRace"] = top.Key;
            result["topRaceName"] = top.Value.Name;
        }

        return result;
    }

    // ------------------------------------------------------------------------------------------------------------ visits

    /// <summary>
    /// The town's faction asks for the event's campaign there now; the copy of the campaign that forces the race, when the data phase made one.
    /// </summary>
    static DynValue StartEvent(string campaign, int site, string? race)
    {
        var town = Snap.Towns.FirstOrDefault(t => t.Site == site);
        if (town is null || town.Faction < 0) return DynValue.NewTuple(DynValue.False, DynValue.NewString($"no foreign town at site {site}"));

        string sid = campaign;
        if (race is not null && BailiffData.RaceVariants.TryGetValue(campaign + "|" + race, out string? variant)) sid = variant;

        int faction = town.Faction;
        WorldSnapshotSystem.Enqueue((w, population) =>
        {
            bool queued = population.RequestCampaign(w, faction, sid, CampaignTown.OfSite(site), 0);
            TownBuilderMod.Log($"event: request {sid} at site {site} for faction {faction}: {(queued ? "queued" : "refused")}");
        });
        string id = sid + "@" + site;
        Visits[id] = new Visit(faction, sid, site, Clock.Elapsed.TotalSeconds);
        return DynValue.NewTuple(DynValue.True, DynValue.NewString(id));
    }

    static SnapshotCampaign? Live(Visit visit) =>
        Snap.Campaigns.FirstOrDefault(c => c.Faction == visit.Faction && c.CampaignId == visit.Campaign && c.Site == visit.Site);

    /// <summary>
    /// The visit's campaign phase. A request is not a campaign until the game's request pass starts it, so until then it reads as 0; one the
    /// game dropped (or never started within 5 seconds) reads as gone (nil).
    /// </summary>
    static DynValue VisitPhase(string id)
    {
        if (!Visits.TryGetValue(id, out var visit)) return DynValue.Nil;

        if (Live(visit) is { } live)
        {
            visit.Seen = true;
            return DynValue.NewNumber(live.Phase);
        }

        bool requested = Snap.Requests.Any(r => r.Faction == visit.Faction && r.CampaignId == visit.Campaign && r.Site == visit.Site);
        if (visit.Seen || (!requested && Clock.Elapsed.TotalSeconds - visit.AskedAt > 5))
        {
            Visits.Remove(id);
            return DynValue.Nil;
        }

        return DynValue.NewNumber(0);
    }

    /// <summary>
    /// Keeps the visit at the town: its campaign back to phase 1 (the game here has no "time with no enemies" clock to restart).
    /// </summary>
    static DynValue HoldVisit(string id)
    {
        if (!Visits.TryGetValue(id, out var visit) || Live(visit) is not { } live)
            return DynValue.NewTuple(DynValue.False, DynValue.NewString("not running"));

        int campaignId = live.Id;
        WorldSnapshotSystem.Enqueue((_, population) =>
        {
            foreach (var war in population.Wars)
            {
                foreach (var campaign in war.Actives)
                {
                    if (campaign.Id == campaignId) campaign.Phase = 1;
                }
            }
        });
        return DynValue.True;
    }

    // ------------------------------------------------------------------------------------------------------------ helpers

    static DynValue Fn(Func<CallbackArguments, DynValue> body) => DynValue.NewCallback((_, args) => body(args));

    static DynValue Arg(CallbackArguments args, int index) => args.Count > index ? args[index] : DynValue.Nil;

    static int Int(CallbackArguments args, int index) => (int)(Arg(args, index).CastToNumber() ?? -1);

    static Table Point(double x, double z)
    {
        var p = new Table(script);
        p["x"] = x;
        p["z"] = z;
        return p;
    }

    static Table List(IEnumerable<Table> items)
    {
        var table = new Table(script);
        int i = 1;
        foreach (var item in items) table[i++] = item;
        return table;
    }
}

/// <summary>
/// After each UI frame of the Lua host, the adapter fires the Lua's tick (driving port for_running).
/// </summary>
[HarmonyPatch]
static class AdapterFramePatch
{
    // Meitou 0.28 split Tick into Tick(events) => Tick(events, seconds), so naming it is ambiguous ("Ambiguous match found"):
    // patch the overload with the most parameters, the one that does the work (the only one before 0.28), so this fires once a step
    static MethodBase TargetMethod() =>
        AccessTools.GetDeclaredMethods(typeof(KenshiLuaHost))
            .Where(m => m.Name == nameof(KenshiLuaHost.Tick))
            .OrderByDescending(m => m.GetParameters().Length)
            .First();

    static void Postfix() => MeitouAdapter.Frame();
}
