using MoonSharp.Interpreter;
using static TownBuilderMeitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// KenshiLua's world objects as the Lua ports use them (infrastructure/towns.lua, campaigns.lua): the time stamp, messages, characters, towns,
/// factions. Built from the facts <see cref="BailiffSystem"/> publishes; a call that changes something is queued for its serial step. No rule
/// is here. Registered by <see cref="LuaGateway"/>.
/// </summary>
static class KenshiWorld
{
    static BailiffSnapshot Snap => BailiffSystem.Current;

    static readonly Dictionary<int, Table> Towns = [];

    internal static void Reset() => Towns.Clear();

    // ------------------------------------------------------------------------------------------------------------ GameWorld

    /// <summary>GameWorld:getTimeStamp_inGameHours()</summary>
    internal static DynValue TimeStamp(CallbackArguments _) => DynValue.NewTable(Stamp(Snap.Days));

    /// <summary>GameWorld:showPlayerAMessage(text, queued)</summary>
    internal static DynValue Message(CallbackArguments args)
    {
        string text = Arg(args, 1).CastToString() ?? "";
        BailiffSystem.Enqueue((w, _) => w.Post(text));
        return DynValue.True;
    }

    /// <summary>GameWorld:getCharacterUpdateList(): a set, the characters are the keys, as in the game's list</summary>
    internal static DynValue CharacterUpdateList(CallbackArguments _)
    {
        var list = new Table(LuaScript);
        foreach (var p in Snap.Players) list.Set(DynValue.NewTable(Person(p, true)), DynValue.True);
        foreach (var p in Snap.People) list.Set(DynValue.NewTable(Person(p, false)), DynValue.True);
        return DynValue.NewTable(list);
    }

    /// <summary>GameWorld.player:getAllPlayerCharacters()</summary>
    internal static DynValue PlayerCharacters(CallbackArguments _) =>
        DynValue.NewTable(Array([.. Snap.Players.Select(p => DynValue.NewTable(Person(p, true)))]));

    /// <summary>getSharedKing(): its townList, with getAllTowns()</summary>
    internal static DynValue SharedKing(CallbackArguments _)
    {
        var townList = new Table(LuaScript);
        townList["getAllTowns"] = Fn(_ => DynValue.NewTable(Array([.. Snap.Towns.Select(t => DynValue.NewTable(Town(t)))])));
        var king = new Table(LuaScript);
        king["townList"] = townList;
        return DynValue.NewTable(king);
    }

    // ------------------------------------------------------------------------------------------------------------ objects

    internal static Table Stamp(double days)
    {
        var t = new Table(LuaScript);
        t["getTotalDays"] = Fn(_ => DynValue.NewNumber(days));
        t["getTotalHours"] = Fn(_ => DynValue.NewNumber(days * 24));
        return t;
    }

    /// <summary>
    /// A faction. <paramref name="hostileToPlayer"/> is how a character of it sees it: whether it is an enemy of the player is a fact reported
    /// per person; null for the faction as such.
    /// </summary>
    internal static Table Faction(int index, bool? hostileToPlayer)
    {
        var f = new Table(LuaScript);
        f["index"] = index;
        f["getName"] = Fn(_ => DynValue.NewString(index >= 0 && index < Snap.FactionNames.Count ? Snap.FactionNames[index] : "?"));
        f["isThePlayer"] = Fn(_ => DynValue.NewBoolean(index == Snap.PlayerFactionIndex));
        var relations = new Table(LuaScript);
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
        f["warMgr"] = DynValue.NewTable(KenshiCampaigns.WarManager(index));
        return f;
    }

    internal static Table Town(BailiffTown fact)
    {
        if (!Towns.TryGetValue(fact.Site, out var t)) Towns[fact.Site] = t = new Table(LuaScript);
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

    internal static Table? TownAt(int site)
    {
        foreach (var fact in Snap.Towns)
        {
            if (fact.Site == site) return Town(fact);
        }

        return Towns.GetValueOrDefault(site);
    }

    static Table Position(double x, double z)
    {
        var p = new Table(LuaScript);
        p["x"] = x;
        p["y"] = 0.0;
        p["z"] = z;
        return p;
    }

    static Table Person(BailiffPerson p, bool isPlayer)
    {
        var c = new Table(LuaScript);
        c["name"] = p.RaceName;
        c["isPlayerCharacter"] = Fn(_ => DynValue.NewBoolean(isPlayer));
        c["isAnimal"] = Fn(_ => DynValue.Nil);
        c["getPosition"] = Fn(_ => DynValue.NewTable(Position(p.X, p.Z)));
        c["getFaction"] = Fn(_ => DynValue.NewTable(Faction(p.Faction, isPlayer ? null : p.Hostile)));
        c["getRace"] = Fn(_ =>
        {
            var data = new Table(LuaScript);
            data["name"] = p.RaceName;
            data["stringID"] = p.Race;
            var race = new Table(LuaScript);
            race["name"] = p.RaceName;
            race["data"] = data;
            return DynValue.NewTable(race);
        });
        c["getMoney"] = Fn(_ => DynValue.NewNumber(Snap.Money));
        return c;
    }

    /// <summary>A building of the player's for Building::_NV_onBuildingLoaded: its faction, its town and its record.</summary>
    internal static Table Building(BailiffTown fact, string record)
    {
        var town = Town(fact);
        var building = new Table(LuaScript);
        building["getFaction"] = Fn(_ => DynValue.NewTable(Faction(Snap.PlayerFactionIndex, null)));
        building["getTown"] = Fn(_ => DynValue.NewTable(town));
        building["getName"] = Fn(_ => DynValue.NewString(record));
        building["getGameData"] = Fn(_ =>
        {
            var data = new Table(LuaScript);
            data["stringID"] = record;
            return DynValue.NewTable(data);
        });
        return building;
    }
}
