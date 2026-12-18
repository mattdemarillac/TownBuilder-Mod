using System.Numerics;
using Meitou.Data;
using Meitou.Data.Fcs;
using Meitou.Modding;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// The bailiff's game data (dialogue, lines, actions, squad, campaign). The Lua file scripts/townbuilder/domain/events/bailiff.lua holds them as plain
/// tables, the same ones the native build turns into records at run time; Meitou only takes records in its data phase, before any Lua host
/// exists, so this reads the same tables with a throwaway script and queues them as records. No bailiff logic is here.
/// </summary>
internal static class BailiffData
{
    const string File = "scripts/townbuilder/domain/events/bailiff.lua";

    /// <summary>
    /// Facts about the records made here, for the Lua adapter (TownBuilder_campaignSquad, TownBuilder_raceVariant): a campaign's first squad
    /// template, and the copy of a campaign that forces a race ("campaign|race" to the copy's id).
    /// </summary>
    internal static readonly Dictionary<string, string> CampaignSquads = new(StringComparer.Ordinal);
    internal static readonly Dictionary<string, string> RaceVariants = new(StringComparer.Ordinal);

    public static void Register(ModDataContext context)
    {
        string path = Path.Combine(context.Folder, File);
        if (!System.IO.File.Exists(path))
        {
            context.Log($"bailiff data: {File} not found in the mod folder, no bailiff records");
            return;
        }

        var records = Build(System.IO.File.ReadAllText(path), Path.Combine(context.Folder, "scripts"), context.Data.Find, () => RacesInUse(context.Data), context.LogError, out string? leaderSid);
        foreach (var record in records)
        {
            context.Apply(record);
            if (record.Type == (int)FcsRecordType.FactionCampaign && record.References.TryGetValue("squads to use", out var squads) && squads.Count > 0)
            {
                CampaignSquads[record.StringId] = squads[0].TargetStringId;
            }
        }
        context.Log($"bailiff data: {records.Count} records queued" + (leaderSid is null ? "" : $", own captain {leaderSid}"));
    }

    /// <summary>
    /// What the bailiff file asks of the shared Lua before the game's Lua host exists: <c>require</c> of the mod's own modules (texts.lua and
    /// its language files), and the two adapter functions texts.lua reaches through the port for_reading_the_world for the language.
    /// </summary>
    static void Shared(Script script, string scriptsFolder)
    {
        var loaded = new Dictionary<string, DynValue>();
        script.Globals["require"] = DynValue.NewCallback((_, args) =>
        {
            string name = args[0].CastToString();
            if (loaded.TryGetValue(name, out var done)) return done;

            string path = Path.Combine(scriptsFolder, name.Replace('.', Path.DirectorySeparatorChar) + ".lua");
            if (!System.IO.File.Exists(path)) throw new ScriptRuntimeException($"module '{name}' not found");

            var result = script.DoString(System.IO.File.ReadAllText(path), null, name);
            return loaded[name] = result.IsNil() ? DynValue.True : result;
        });
        var adapter = new Table(script);
        adapter["host"] = DynValue.NewCallback((_, _) => DynValue.NewString("meitou"));
        adapter["language"] = DynValue.NewCallback((_, _) => DynValue.NewString(MeitouAdapter.Language));
        script.Globals["townbuilder"] = adapter;
    }

    /// <summary>
    /// The records for the bailiff file's text: the captain's copy first (when the file asks for one), then every spec in file order.
    /// </summary>
    internal static List<FcsRecord> Build(string luaSource, string scriptsFolder, Func<string, GameRecord?> find, Func<IEnumerable<string>> races,
        Action<string> logError, out string? leaderSid)
    {
        var records = new List<FcsRecord>();
        var script = new Script(CoreModules.Preset_SoftSandbox);
        Shared(script, scriptsFolder);
        var def = script.DoString(luaSource).Table;
        var specs = def.Get("specs").Table.Values.Select(v => v.Table).ToList();

        // the captain: a copy under our own id, so the campaign's leader lookup finds our squad template and not the game's
        string? copyOf = null;
        leaderSid = null;
        if (def.Get("meitou").Table is { } meitou)
        {
            copyOf = meitou.Get("leaderCopyOf").String;
            leaderSid = meitou.Get("leaderSid").String;
            var source = copyOf is null ? null : find(copyOf);
            if (source is null || leaderSid is null)
            {
                logError($"bailiff data: the captain {copyOf} is not in the game data, so the squad would use the game's own template");
                copyOf = leaderSid = null;
            }
            else
            {
                records.Add(Copy(source, leaderSid, meitou.Get("leaderName").String ?? "TB bailiff captain"));
            }
        }

        var remap = leaderSid is null ? null : new Dictionary<string, string> { [copyOf!] = leaderSid };
        foreach (var spec in specs) records.Add(ToRecord(spec, remap, null));

        // one copy of the captain, squad template and campaign per race, each forcing that race (see the file's `meitou` block)
        string? suffix = def.Get("meitou").Table?.Get("variantSuffix").String;
        string squadSid = def.Get("squad").String, campaignSid = def.Get("campaign").String;
        string? ownCaptain = leaderSid;
        var captain = records.FirstOrDefault(r => r.StringId == ownCaptain);
        if (captain is not null && suffix is not null)
        {
            foreach (string race in races())
            {
                var forRace = new Dictionary<string, string>
                {
                    [copyOf!] = leaderSid + suffix + race,
                    [squadSid] = squadSid + suffix + race,
                };
                // shown to the player: the race's own name, not its record id
                string raceName = find(race)?.Name is { Length: > 0 } named ? named : race;
                var variantCaptain = Clone(captain, leaderSid + suffix + race, captain.Name + " (" + raceName + ")");
                records.Add(variantCaptain);
                foreach (var spec in specs)
                {
                    string sid = spec.Get("sid").String;
                    if (sid != squadSid && sid != campaignSid) continue;
                    var variant = ToRecord(spec, forRace, race);
                    variant.StringId = sid + suffix + race;
                    if (sid == campaignSid) RaceVariants[campaignSid + "|" + race] = variant.StringId;
                    variant.Name += " (" + raceName + ")";
                    records.Add(variant);
                }
            }
        }

        return records;
    }

    static FcsRecord Clone(FcsRecord source, string sid, string name)
    {
        var copy = new FcsRecord { StringId = sid, Name = name, Type = source.Type };
        foreach (var (k, v) in source.Bools) copy.Bools[k] = v;
        foreach (var (k, v) in source.Ints) copy.Ints[k] = v;
        foreach (var (k, v) in source.Floats) copy.Floats[k] = v;
        foreach (var (k, v) in source.Vector3S) copy.Vector3S[k] = v;
        foreach (var (k, v) in source.Vector4S) copy.Vector4S[k] = v;
        foreach (var (k, v) in source.Strings) copy.Strings[k] = v;
        foreach (var (k, v) in source.Filenames) copy.Filenames[k] = v;
        foreach (var (k, v) in source.References) copy.References[k] = [.. v];
        return copy;
    }

    /// <summary>
    /// Every race some faction draws its people from (weight above 0), in the game data's order, mods' included.
    /// </summary>
    static IEnumerable<string> RacesInUse(GameDatabase data) => data.OfType(FcsRecordType.Faction)
        .SelectMany(f => f.GetReferences("races")).Where(r => r.Values.Value0 > 0 && data.Find(r.TargetStringId)?.Type == FcsRecordType.Race)
        .Select(r => r.TargetStringId).Distinct();

    static FcsRecord Copy(GameRecord source, string sid, string name)
    {
        var record = new FcsRecord { StringId = sid, Name = name, RecordType = source.Type };
        foreach (var (k, v) in source.Bools) record.Bools[k] = v;
        foreach (var (k, v) in source.Ints) record.Ints[k] = v;
        foreach (var (k, v) in source.Floats) record.Floats[k] = v;
        foreach (var (k, v) in source.Vector3S) record.Vector3S[k] = v;
        foreach (var (k, v) in source.Vector4S) record.Vector4S[k] = v;
        foreach (var (k, v) in source.Strings) record.Strings[k] = v;
        foreach (var (k, v) in source.Filenames) record.Filenames[k] = v;
        foreach (string list in source.ReferenceLists)
        {
            record.References[list] = [.. source.GetReferences(list)
                .Select(r => new FcsReference(r.TargetStringId, r.Values.Value0, r.Values.Value1, r.Values.Value2))];
        }

        return record;
    }

    /// <summary>
    /// One spec table { type, sid, name, bools, floats, ints, strings, lists } as a record. A list entry is { list, target, v0, v1, v2 }.
    /// </summary>
    static FcsRecord ToRecord(Table spec, Dictionary<string, string>? remap, string? forceRace)
    {
        var record = new FcsRecord
        {
            StringId = spec.Get("sid").String,
            Name = spec.Get("name").String,
            Type = (int)spec.Get("type").Number,
        };
        foreach (var (k, v) in Pairs(spec, "bools")) record.Bools[k.String] = v.Boolean;
        foreach (var (k, v) in Pairs(spec, "floats")) record.Floats[k.String] = (float)v.Number;
        foreach (var (k, v) in Pairs(spec, "ints")) record.Ints[k.String] = (int)Math.Floor(v.Number);
        foreach (var (k, v) in Pairs(spec, "strings")) record.Strings[k.String] = v.String;
        if (spec.Get("lists").Table is { } lists)
        {
            foreach (var entry in lists.Values.Select(v => v.Table))
            {
                string list = entry.Get(1).String;
                string target = entry.Get(2).String;
                // only the lists that name the captain or the squad template: the template's leader, the campaign's special leader and squads to use
                if (remap is not null && list is "leader" or "special leader" or "squads to use" && remap.TryGetValue(target, out var to)) target = to;
                if (!record.References.TryGetValue(list, out var refs)) record.References[list] = refs = [];
                refs.Add(new FcsReference(target, Num(entry, 3), Num(entry, 4), Num(entry, 5)));
            }
        }

        if (forceRace is not null) record.References["race override"] = [new FcsReference(forceRace, 100, 0, 0)];
        return record;
    }

    static int Num(Table entry, int index) => entry.Get(index) is { Type: DataType.Number } n ? (int)n.Number : 0;

    static IEnumerable<(DynValue Key, DynValue Value)> Pairs(Table spec, string field) =>
        spec.Get(field).Table?.Pairs.Select(p => (p.Key, p.Value)) ?? [];
}
