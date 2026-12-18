using MoonSharp.Interpreter;
using static TownBuilderMeitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// Game data and dialogue objects as infrastructure/records.lua uses them. Under Meitou the records already exist (the data phase registered
/// them, <see cref="BailiffData"/>): a lookup finds one, creating or changing one is a no-op, and a record's dialogue object is already made
/// and linked. Registered by <see cref="LuaGateway"/>.
/// </summary>
static class KenshiRecords
{
    static readonly Dictionary<string, Table> Records = [];

    internal static void Reset() => Records.Clear();

    /// <summary>GameWorld.gamedata: getData(stringID), createNewData(...)</summary>
    internal static Table GameData()
    {
        var data = new Table(LuaScript);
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
        var rec = new Table(LuaScript);
        rec["stringID"] = sid;
        rec["name"] = sid;
        foreach (string map in new[] { "fdata", "idata", "bdata", "sdata" })
        {
            var t = new Table(LuaScript);
            t["has"] = Fn(_ => DynValue.True);
            t["remove"] = Fn(_ => DynValue.Nil);
            rec[map] = t;
        }

        rec["findInList"] = Fn(_ => DynValue.True);
        rec["addToList"] = Fn(_ => DynValue.Nil);
        return rec;
    }

    /// <summary>TownBuilder_createDialogue(gameData) and TownBuilder_getDialogue(gameData): the record's dialogue object</summary>
    internal static DynValue Dialogue(CallbackArguments args)
    {
        var record = Arg(args, 0);
        string sid = record.Type == DataType.Table ? record.Table.Get("stringID").CastToString() ?? "" : "";
        var line = new Table(LuaScript);
        line["getStringID"] = Fn(_ => DynValue.NewString(sid));
        line["setupChildren"] = Fn(_ => DynValue.Nil);
        line["hasChildren"] = Fn(_ => DynValue.True);
        return DynValue.NewTable(line);
    }
}
