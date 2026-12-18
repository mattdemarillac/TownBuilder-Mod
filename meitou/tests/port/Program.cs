// Runs TownBuilder's real Lua (scripts/) in MeitouClient's Lua sandbox (MoonSharp, Lua 5.2) with the real KenshiLua prelude, through this
// mod's gateway (LuaGateway: the KenshiLua API the ports are written on, presented from a made-up snapshot of the world). Checks what
// the Lua asks of the world (the commands the adapter queues), the answers it gives, and that no Lua error happens. Exit code 0 when every
// check passes.
//
//   cd meitou && dotnet build -c Release && cd tests/port && dotnet run -c Release
using System.Collections.Concurrent;
using System.Reflection;
using HarmonyLib;
using Meitou.Lua;
using Meitou.Simulation;
using Meitou.Simulation.Population;
using MoonSharp.Interpreter;
using TownBuilderMeitou;

string root = FindRoot();
string scripts = Path.Combine(root, "scripts");
var lines = new List<string>();
int failures = 0;

void Check(bool ok, string what)
{
    Console.WriteLine((ok ? "ok    " : "FAIL  ") + what);
    if (!ok) failures++;
}

void Print(string text)
{
    lines.Add(text);
    if (Environment.GetEnvironmentVariable("PORT_VERBOSE") == "1") Console.WriteLine("  lua: " + text);
}

// ------------------------------------------------------------------------------------------------ the data phase
// BailiffData runs the event file in a bare script before any Lua host exists (texts.lua reads the language through a port)
var dataErrors = new List<string>();
var built = BailiffData.Build(File.ReadAllText(Path.Combine(scripts, "townbuilder", "domain", "events", "bailiff.lua")), scripts,
    _ => null, () => [], dataErrors.Add, out _);
Check(built.Count > 30 && built.Any(r => r.StringId == "NV_bailiff_campaign-TownBuilder.mod"),
    $"the data phase builds the bailiff's records from the same file ({built.Count})");

// ------------------------------------------------------------------------------------------------ the sandbox, as Meitou's Lua host makes it
var harmony = new Harmony("townbuilder.port.tests");
// only the install patch: the others patch the game's simulation, which does not run here
harmony.CreateClassProcessor(typeof(TownBuilderMod).Assembly.GetType("TownBuilderMeitou.LuaInstallPatch")!).Patch();

var sandbox = new LuaSandbox("TownBuilder", new LuaLimits(), 1, Print, Print);
var bridge = DispatchProxy.Create<ILuaWorldBridge, NullBridge>();
KenshiLuaApi.Install(sandbox, "TownBuilder", root, bridge, () => ["TownBuilder"], () => true, Print);
var script = (Script)typeof(LuaSandbox).GetProperty("Script", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)!.GetValue(sandbox)!;

// require, as Meitou's host does it: a module from the mod's scripts folder, run once in the same script
var required = new Dictionary<string, DynValue>();
sandbox.Expose("", "require", args =>
{
    string name = args[0].String;
    if (required.TryGetValue(name, out var done)) return done;

    string file = Path.Combine(scripts, name.Replace('.', '/') + ".lua");
    if (!File.Exists(file)) throw new ScriptRuntimeException($"require: module '{name}' not found");

    var result = script.DoString(File.ReadAllText(file), null, name);
    return required[name] = result.IsNil() ? DynValue.True : result;
});

// what the data phase would have made
BailiffData.CampaignSquads["NV_bailiff_campaign-TownBuilder.mod"] = "NV_bailiff_squad-TownBuilder.mod";
BailiffData.RaceVariants["NV_bailiff_campaign-TownBuilder.mod|hiver"] = "NV_bailiff_campaign-TownBuilder.mod_race_hiver";
TownBuilderMod.Settings.TaxVisits = true;

// ------------------------------------------------------------------------------------------------ the world
const int Bast = 3, Guild = 1, Player = 0;
BailiffSnapshot World(double days, params BailiffCampaign[] campaigns) => new(
    days, 5000, Player, "Nameless",
    [new BailiffTown("Bast", Bast, Guild, "Traders Guild", 2, 50, 4, "hiver", "Hiver", 1000, 1000, 875, ["1921-gamedata.base", "shack"])],
    [
        new BailiffPerson(1010, 1000, Guild, false, "hiver", "Hiver"),
        new BailiffPerson(1020, 1000, Guild, false, "hiver", "Hiver"),
        new BailiffPerson(1030, 1000, Guild, false, "hiver", "Hiver"),
        new BailiffPerson(990, 1000, Guild, false, "greenlander", "Greenlander"),
        new BailiffPerson(995, 1000, 7, true, "greenlander", "Greenlander"), // an enemy: not counted
    ],
    [new BailiffPerson(1050, 1050, Player, false, "", "")],
    campaigns, [], ["Nameless", "Traders Guild"]);

BailiffSystem.Current = World(1.2);

var actions = (ConcurrentQueue<Action<World, PopulationSystem>>)typeof(BailiffSystem)
    .GetField("Actions", BindingFlags.NonPublic | BindingFlags.Static)!.GetValue(null)!;
int Queued()
{
    int n = actions.Count;
    actions.Clear();
    return n;
}

// the Lua's clock is wall time here: frames are spaced so its two-second passes run
void Frames(int count, int ms = 0)
{
    for (int i = 0; i < count; i++)
    {
        LuaEvents.Frame();
        if (ms > 0) Thread.Sleep(ms);
    }
}

// ------------------------------------------------------------------------------------------------ load
sandbox.Load("init/townbuilder.lua", File.ReadAllText(Path.Combine(scripts, "init", "townbuilder.lua")));
Check(sandbox.LastError is null && !sandbox.Faulted, "the mod loads (" + (sandbox.LastError ?? "no error") + ")");
Check(lines.Any(l => l.EndsWith("] loaded")), "the entry point ran to the end");
Check(!lines.Any(l => l.Contains("FAILED")), "every module and port loaded" + string.Concat(lines.Where(l => l.Contains("FAILED")).Select(l => "\n      " + l)));

Frames(3);
Check(sandbox.LastError is null, "frames run");

// ------------------------------------------------------------------------------------------------ the gateway against its contract
// tools/luals/townbuilder.lua declares, for the Lua side, what the gateway adds to KenshiLua's API: the two must name the same things
var (declaredGlobals, declaredFields) = Contract(Path.Combine(root, "tools", "luals", "townbuilder.lua"));
foreach (string name in declaredGlobals)
{
    Check(script.Globals.Get(name).Type is DataType.Function or DataType.ClrFunction or DataType.Table, $"contract: the gateway provides {name}");
}

foreach (var (table, fields) in declaredFields)
{
    var exposed = script.Globals.Get(table);
    var have = exposed.Type == DataType.Table ? exposed.Table.Keys.Select(k => k.CastToString()).ToHashSet() : [];
    Check(fields.SetEquals(have), $"contract: {table}.* is exactly what is declared"
        + (fields.SetEquals(have) ? "" : $" (only exposed: {string.Join(", ", have.Except(fields))}; only declared: {string.Join(", ", fields.Except(have))})"));
}

var ourGlobals = script.Globals.Keys.Select(k => k.CastToString()).Where(n => n is not null && n.StartsWith("TownBuilder_")).ToHashSet();
Check(ourGlobals.SetEquals(declaredGlobals.Where(n => n.StartsWith("TownBuilder_"))), "contract: every TownBuilder_* global is declared, and no more"
    + $" ({string.Join(", ", ourGlobals.Order())})");

// ------------------------------------------------------------------------------------------------ questions (the native plugin's events)
TownFact foreign = new("Bast", 875, 100, false, false, "Traders Guild");
TownFact nest = new("Nest", 500, 100, false, true, "Beak Things");
TownFact mine = new("Home", 500, 100, true, false, "Nameless");
bool Placement(params TownFact[] around) => LuaEvents.PlacementCandidate(around);
bool Join(params TownFact[] around) => LuaEvents.JoinCandidate(around, "site", 0.0, 0.0);
Check(Placement(foreign), "placement inside another faction's town: allowed");
Check(!Placement(nest, mine), "placement among nests and your own towns: not lifted (the rule is in the Lua)");
Check(Join(nest, foreign), "a site inside a foreign town joins it");
Check(!Join(nest), "...not a site among nests only");
LuaEvents.SettingChanged("FIX_OUTPOST", false);
Check(!Join(foreign), "...not with 'Move building to real town' off");
LuaEvents.SettingChanged("FIX_OUTPOST", true);
LuaEvents.SettingChanged("CLICK_PLACEMENT", false);
Check(!Placement(foreign), "...placement not with 'Place on click' off");
LuaEvents.SettingChanged("CLICK_PLACEMENT", true);

// ------------------------------------------------------------------------------------------------ the bailiff
Queued();
BailiffSystem.Current = World(4.52);
Frames(3, 1100);
Check(Queued() == 0, "day 4 noon: not a visit day, nothing asked of the world");

BailiffSystem.Current = World(5.52);
Frames(3, 1100);
int asked = Queued();
Check(asked == 2, $"day 5 noon: the campaign is requested and the player told ({asked} commands)");
Check(lines.Any(l => l.Contains("started at 'Bast'")), "the visit started at Bast");
string variant = "NV_bailiff_campaign-TownBuilder.mod_race_hiver";
Check(lines.Any(l => l.Contains(variant)), "with the Hiver copy of the campaign (the town's most common race)");

// the game starts it, he arrives and announces
var live = new BailiffCampaign(70, variant, Guild, Bast, 1, "TB Bailiff Visit");
BailiffSystem.Current = World(5.55, live);
Frames(3, 1100);
string announce = sandbox.Eval("for sid, tag in pairs(require('townbuilder.domain.events.bailiff').tracks) do if tag == 'announced' then return sid end end").CastToString() ?? "";
Check(announce.Length > 0, "the event file tracks an announcement line");
BailiffSystem.SaidLines.Enqueue(announce);
Frames(1);
Check(lines.Any(l => l.Contains("outcome seen: announced")), "the announcement line is seen");

// the game sends him home: held at the town
Queued();
BailiffSystem.Current = World(5.6, live with { Phase = 2 });
Frames(3, 1100);
Check(Queued() >= 1 && lines.Any(l => l.Contains("holding 'bailiff'")), "phase 2: he is held at the town");

// he goes: the campaign is gone
BailiffSystem.Current = World(5.7);
Frames(3, 1100);
int after = Queued();
Check(lines.Any(l => l.Contains("visit over")), "the visit ends when the campaign is gone");
Check(after == 2 && lines.Any(l => l.Contains("onFinish done ok=true")), $"onFinish: relations and a message ({after} commands)");

// food runs: the towns go to the food-run patch, by site
Check(FoodTowns.Contains(Bast), "food runs: the towns with your buildings reach the food-run patch");

Check(!lines.Any(l => l.Contains("ERROR") || l.Contains("[error:")), "no Lua error" + string.Concat(lines.Where(l => l.Contains("ERROR") || l.Contains("[error:")).Take(5).Select(l => "\n      " + l)));

Console.WriteLine(failures == 0 ? "port: all checks passed" : $"port: {failures} check(s) failed (PORT_VERBOSE=1 shows the Lua's output)");
return failures == 0 ? 0 : 1;

// What tools/luals/townbuilder.lua declares for MeitouClient: in the sections tagged [... meitou ...], the globals (function X(...),
// X = nil) and the fields of the townbuilder and rt tables.
static (HashSet<string> Globals, Dictionary<string, HashSet<string>> Fields) Contract(string file)
{
    var globals = new HashSet<string>();
    var fields = new Dictionary<string, HashSet<string>> { ["townbuilder"] = [], ["rt"] = [] };
    var classOf = new Dictionary<string, string> { ["TownBuilder.Meitou"] = "townbuilder", ["TownBuilder.Rt"] = "rt" };
    bool ours = false;
    string? inClass = null;
    foreach (string line in File.ReadLines(file))
    {
        var section = System.Text.RegularExpressions.Regex.Match(line, @"^-- -{10,} (\[([^\]]*)\])?");
        if (section.Success)
        {
            ours = section.Groups[2].Value.Split(',').Select(s => s.Trim()).Contains("meitou");
            continue;
        }

        if (!ours) continue;

        var fn = System.Text.RegularExpressions.Regex.Match(line, @"^function (\w+)\(");
        var nil = System.Text.RegularExpressions.Regex.Match(line, @"^(\w+) = nil");
        var cls = System.Text.RegularExpressions.Regex.Match(line, @"^---@class ([\w.]+)");
        var field = System.Text.RegularExpressions.Regex.Match(line, @"^---@field (\w+)\??");
        if (fn.Success) globals.Add(fn.Groups[1].Value);
        if (nil.Success) globals.Add(nil.Groups[1].Value);
        if (cls.Success) inClass = classOf.GetValueOrDefault(cls.Groups[1].Value);
        else if (field.Success && inClass is not null) fields[inClass].Add(field.Groups[1].Value);
        else if (!line.StartsWith("---")) inClass = null;
    }

    return (globals, fields);
}

static string FindRoot()
{
    for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
    {
        if (File.Exists(Path.Combine(dir.FullName, "scripts", "init", "townbuilder.lua"))) return dir.FullName;
    }

    throw new InvalidOperationException("the mod's folder (with scripts/init/townbuilder.lua) is not above " + AppContext.BaseDirectory);
}

/// <summary>A world bridge that answers nothing: the adapter does not use it.</summary>
public class NullBridge : DispatchProxy
{
    protected override object? Invoke(MethodInfo? targetMethod, object?[]? args)
    {
        var type = targetMethod?.ReturnType;
        return type is null || type == typeof(void) || !type.IsValueType ? null : Activator.CreateInstance(type);
    }
}
