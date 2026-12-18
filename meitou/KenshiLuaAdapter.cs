using System.Diagnostics;
using System.Reflection;
using HarmonyLib;
using Meitou.Lua;
using Meitou.Simulation.Population;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The MeitouClient adapter for TownBuilder's ports (scripts/townbuilder/ports/), which are written on KenshiLua's API: this presents, under
/// Meitou, the KenshiLua objects the ports ask for: the world, the towns, factions
/// with their war managers, characters, records. They are built from the facts <see cref="BailiffSystem"/> publishes, and the calls that change
/// something are queued for its serial step. Nothing here decides anything: the rules stay in the Lua domain (application/events.lua, domain/events/bailiff.lua), which runs
/// unchanged on both games (ARCHITECTURE.md). Runs on the UI frame, where the Lua runs.
/// </summary>
static class KenshiLuaAdapter
{
    static LuaSandbox? sandbox;
    static Script script = null!;
    static BailiffSnapshot Snap => BailiffSystem.Current;

    static readonly Stopwatch Clock = Stopwatch.StartNew();
    static readonly Dictionary<int, Table> Towns = [];
    static readonly Dictionary<string, Table> Records = [];
    static readonly List<DynValue> ChooseHandlers = [];
    static readonly HashSet<string> Announced = [];
    static double lastFrame = -10;

    // ------------------------------------------------------------------------------------------------------------ install

    internal static void Install(LuaSandbox lua)
    {
        sandbox = lua;
        script = (Script)typeof(LuaSandbox).GetProperty("Script", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)!.GetValue(lua)!;
        Towns.Clear();
        Records.Clear();
        ChooseHandlers.Clear();
        Announced.Clear();

        // the host keeps its handler list private: note the handlers registered for the race event (the native hook), then register as before
        var registerHost = script.Globals.Get("registerHandler");
        script.Globals["registerHandler"] = Fn(args =>
        {
            if (args.Count > 1 && args[0].Type == DataType.String && args[0].String == "Faction::chooseARace") ChooseHandlers.Add(args[1]);
            return script.Call(registerHost, [.. Enumerable.Range(0, args.Count).Select(i => args[i])]);
        });

        // texts.lua reads the language from settings.cfg, as under the original game
        LanguageAdapter.Install(script);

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

        // the world
        var world = script.Call(script.Globals.Get("getGameWorld")).Table;
        world["getTimeStamp_inGameHours"] = Fn(_ => DynValue.NewTable(Stamp(Snap.Days)));
        world["showPlayerAMessage"] = Fn(args =>
        {
            string text = Arg(args, 1).CastToString() ?? "";
            BailiffSystem.Enqueue((w, _) => w.Post(text));
            return DynValue.True;
        });
        world["getCharacterUpdateList"] = Fn(_ => DynValue.NewTable(CharacterList()));
        world["gamedata"] = DynValue.NewTable(GameData());
        var player = new Table(script);
        player["getAllPlayerCharacters"] = Fn(_ => DynValue.NewTable(PlayerCharacters()));
        world["player"] = player;

        script.Globals["getSharedKing"] = Fn(_ =>
        {
            var townList = new Table(script);
            townList["getAllTowns"] = Fn(_ => DynValue.NewTable(Array([.. Snap.Towns.Select(t => DynValue.NewTable(Town(t)))])));
            var king = new Table(script);
            king["townList"] = townList;
            return DynValue.NewTable(king);
        });

        // dialogue objects: the game made them from the records the data phase registered; nothing to build or link (the native plugin's
        // TownBuilder_createDialogue / TownBuilder_getDialogue, which infrastructure/records.lua calls)
        script.Globals["TownBuilder_getDialogue"] = Fn(args => DynValue.NewTable(Line(Arg(args, 0))));
        script.Globals["TownBuilder_createDialogue"] = Fn(args => DynValue.NewTable(Line(Arg(args, 0))));
    }

    // ------------------------------------------------------------------------------------------------------------ every frame

    /// <summary>
    /// Once per UI frame, after the Lua host's tick: the native hooks the shared Lua listens for, fired with the facts.
    /// </summary>
    internal static void Frame()
    {
        if (sandbox is null || sandbox.Faulted) return;

        // whatever the Lua (a developer probe included) or a bridge throws stays here: it must never reach the game
        try
        {
            FrameInner();
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled("Lua frame failed, ignored: " + e.GetType().Name + ": " + e.Message);
        }
    }

    static void FrameInner()
    {
        LuaBridge.EnsureSynced();
        double now = Clock.Elapsed.TotalSeconds;
        if (now - lastFrame >= 0.5)
        {
            lastFrame = now;
            // Building::_NV_onBuildingLoaded: a building of the player's, its town and its record; once for each kind of building in a town
            foreach (var fact in Snap.Towns)
            {
                foreach (string record in fact.Records)
                {
                    if (!Announced.Add(fact.Site + "|" + record)) continue;

                    var town = Town(fact);
                    var building = new Table(script);
                    building["getFaction"] = Fn(_ => DynValue.NewTable(Faction(Snap.PlayerFactionIndex, null)));
                    building["getTown"] = Fn(_ => DynValue.NewTable(town));
                    building["getName"] = Fn(_ => DynValue.NewString(record));
                    building["getGameData"] = Fn(_ =>
                    {
                        var data = new Table(script);
                        data["stringID"] = record;
                        return DynValue.NewTable(data);
                    });
                    sandbox.CallGlobal("__kl_dispatch", "Building::_NV_onBuildingLoaded", building);
                }
            }
        }

        // Dialogue::_doActions: a line's effects ran
        while (BailiffSystem.SaidLines.TryDequeue(out string? id))
        {
            var line = new Table(script);
            line["getStringID"] = Fn(_ => DynValue.NewString(id));
            sandbox.CallGlobal("__kl_dispatch", "Dialogue::_doActions", DynValue.Nil, line);
        }

        sandbox.CallGlobal("__kl_dispatch", "MainBarGUI::_NV_update", DynValue.Nil);
    }

    // ------------------------------------------------------------------------------------------------------------ objects

    static Table Stamp(double days)
    {
        var t = new Table(script);
        t["getTotalDays"] = Fn(_ => DynValue.NewNumber(days));
        t["getTotalHours"] = Fn(_ => DynValue.NewNumber(days * 24));
        return t;
    }

    /// <summary>
    /// A faction. <paramref name="hostileToPlayer"/> is how a character of it sees it: whether it is an enemy of the player is a fact reported
    /// per person; null for the faction as such.
    /// </summary>
    static Table Faction(int index, bool? hostileToPlayer)
    {
        var f = new Table(script);
        f["index"] = index;
        f["getName"] = Fn(_ => DynValue.NewString(index >= 0 && index < Snap.FactionNames.Count ? Snap.FactionNames[index] : "?"));
        f["isThePlayer"] = Fn(_ => DynValue.NewBoolean(index == Snap.PlayerFactionIndex));
        var relations = new Table(script);
        relations["isEnemy"] = Fn(args => DynValue.NewBoolean(hostileToPlayer == true && Arg(args, 1).Type == DataType.Table
            && Arg(args, 1).Table.Get("index").CastToNumber() == Snap.PlayerFactionIndex));
        relations["affectRelations"] = Fn(args =>
        {
            float delta = (float)(Arg(args, 2).CastToNumber() ?? 0);
            BailiffSystem.Enqueue((w, population) =>
            {
                int player = w.Player.Faction;
                if (player < 0 || index < 0) return;

                var cause = new Meitou.Simulation.Factions.RelationCause(Meitou.Simulation.Factions.RelationCauseType.Dialogue, default, default, default);
                Meitou.Simulation.Factions.PlayerRelations.Add(w, population.Data.Relations, index, player, delta, cause);
            });
            return DynValue.True;
        });
        f["relations"] = relations;
        f["warMgr"] = DynValue.NewTable(WarManager(index));
        return f;
    }

    static Table Town(BailiffTown fact)
    {
        if (!Towns.TryGetValue(fact.Site, out var t)) Towns[fact.Site] = t = new Table(script);
        t["_site"] = fact.Site;
        t["getName"] = Fn(_ => DynValue.NewString(fact.Name));
        t["getFaction"] = Fn(_ => DynValue.NewTable(Faction(fact.Faction, null)));
        t["getRadius"] = Fn(_ => DynValue.NewNumber(fact.Radius));
        t["getPosition"] = Fn(_ => DynValue.NewTable(Position(fact.X, fact.Z)));
        t["isOutpost"] = Fn(_ => DynValue.False);
        t["playerHasBuildingsInThisTown"] = fact.Buildings > 0;
        t["playerTownLevel"] = 0;
        return t;
    }

    static Table? TownAt(int site)
    {
        foreach (var fact in Snap.Towns)
        {
            if (fact.Site == site) return Town(fact);
        }

        return Towns.GetValueOrDefault(site);
    }

    static Table Position(double x, double z)
    {
        var p = new Table(script);
        p["x"] = x;
        p["y"] = 0.0;
        p["z"] = z;
        return p;
    }

    static Table Person(BailiffPerson p, bool isPlayer)
    {
        var c = new Table(script);
        c["name"] = p.RaceName;
        c["isPlayerCharacter"] = Fn(_ => DynValue.NewBoolean(isPlayer));
        c["isAnimal"] = Fn(_ => DynValue.Nil);
        c["getPosition"] = Fn(_ => DynValue.NewTable(Position(p.X, p.Z)));
        c["getFaction"] = Fn(_ => DynValue.NewTable(Faction(p.Faction, isPlayer ? null : p.Hostile)));
        c["getRace"] = Fn(_ =>
        {
            var data = new Table(script);
            data["name"] = p.RaceName;
            data["stringID"] = p.Race;
            var race = new Table(script);
            race["name"] = p.RaceName;
            race["data"] = data;
            return DynValue.NewTable(race);
        });
        c["getMoney"] = Fn(_ => DynValue.NewNumber(Snap.Money));
        return c;
    }

    // a set: the characters are the keys, as in the game's list
    static Table CharacterList()
    {
        var list = new Table(script);
        foreach (var p in Snap.Players) list.Set(DynValue.NewTable(Person(p, true)), DynValue.True);
        foreach (var p in Snap.People) list.Set(DynValue.NewTable(Person(p, false)), DynValue.True);
        return list;
    }

    static Table PlayerCharacters() => Array([.. Snap.Players.Select(p => DynValue.NewTable(Person(p, true)))]);

    // ------------------------------------------------------------------------------------------------------------ war managers

    static Table WarManager(int faction)
    {
        var mgr = new Table(script);
        var meta = new Table(script);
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
                        var request = new Table(script);
                        var data = new Table(script);
                        data["getDisplayName"] = Fn(_ => DynValue.NewString(r.DisplayName));
                        var target = new Table(script);
                        target["getName"] = Fn(_ => DynValue.NewString(TownAt(r.Site)?.Get("getName").Function is { } ? Snap.Towns.FirstOrDefault(t => t.Site == r.Site)?.Name ?? "?" : "?"));
                        request["data"] = data;
                        request["target"] = target;
                        request["timeToStart"] = DynValue.NewTable(Stamp(Snap.Days + r.DaysLeft));
                        return DynValue.NewTable(request);
                    })]));
                case "myTowns":
                    return DynValue.NewTable(new Table(script)); // the game picks the home town itself when none is given
                default:
                    return DynValue.Nil;
            }
        });
        mgr.MetaTable = meta;

        mgr["_createCampaignData"] = Fn(args =>
        {
            var data = new Table(script);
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
                var template = new Table(script);
                template["stringID"] = squad ?? "";
                var race = script.Call(handler, DynValue.NewTable(Faction(faction, null)), DynValue.Nil, DynValue.NewTable(template), DynValue.Nil);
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
    /// A campaign as infrastructure/campaigns.lua holds it: identity and phase read from the live campaign. A request is not a campaign until the game's request
    /// pass starts it, so until then it reads as phase 0, and one the game dropped reads as gone.
    /// </summary>
    static Table CampaignHandle(int faction, string sid, int site)
    {
        double askedAt = Clock.Elapsed.TotalSeconds;
        bool seen = false;
        var handle = new Table(script);
        handle["uniqueID"] = sid + "@" + site;
        var meta = new Table(script);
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

    // ------------------------------------------------------------------------------------------------------------ records

    // the records exist (the data phase registered them): lookups find them, creating or changing one is a no-op
    static Table GameData()
    {
        var data = new Table(script);
        data["getData"] = Fn(args =>
        {
            string? sid = Arg(args, 1).CastToString();
            if (string.IsNullOrEmpty(sid)) return DynValue.Nil;

            if (!Records.TryGetValue(sid, out var record)) Records[sid] = record = Record(sid);
            return DynValue.NewTable(record);
        });
        data["createNewData"] = Fn(_ => DynValue.Nil);
        return data;
    }

    static Table Record(string sid)
    {
        var rec = new Table(script);
        rec["stringID"] = sid;
        rec["name"] = sid;
        foreach (string map in new[] { "fdata", "idata", "bdata", "sdata" })
        {
            var t = new Table(script);
            t["has"] = Fn(_ => DynValue.True);
            t["remove"] = Fn(_ => DynValue.Nil);
            rec[map] = t;
        }

        rec["findInList"] = Fn(_ => DynValue.True);
        rec["addToList"] = Fn(_ => DynValue.Nil);
        return rec;
    }

    static Table Line(DynValue record)
    {
        string sid = record.Type == DataType.Table ? record.Table.Get("stringID").CastToString() ?? "" : "";
        var line = new Table(script);
        line["getStringID"] = Fn(_ => DynValue.NewString(sid));
        line["setupChildren"] = Fn(_ => DynValue.Nil);
        line["hasChildren"] = Fn(_ => DynValue.True);
        return line;
    }

    // ------------------------------------------------------------------------------------------------------------ helpers

    static DynValue Fn(Func<CallbackArguments, DynValue> body) => DynValue.NewCallback((_, args) => body(args));

    static DynValue Arg(CallbackArguments args, int index) => args.Count > index ? args[index] : DynValue.Nil;

    static Table Array(IEnumerable<DynValue> items)
    {
        var table = new Table(script);
        int i = 1;
        foreach (var item in items) table[i++] = item;
        return table;
    }
}

/// <summary>
/// After each UI frame of the Lua host, the adapter fires the hooks the shared Lua listens for.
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

    static void Postfix() => KenshiLuaAdapter.Frame();
}
