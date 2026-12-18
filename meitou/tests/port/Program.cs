// Runs TownBuilder's real Lua (scripts/) in MeitouClient's Lua sandbox (MoonSharp, Lua 5.2) with the real KenshiLua prelude, through the C#
// host port (HostPort), against a made-up snapshot of the world. Checks what the Lua asks of the world (the commands HostPort queues), the
// answers it gives, and that no Lua error happens. Exit code 0 when every check passes.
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

// ------------------------------------------------------------------------------------------------ the sandbox, as Meitou's Lua host makes it
var harmony = new Harmony("townbuilder.port.tests");
// only the install patch: the others patch the game's simulation, which does not run here
harmony.CreateClassProcessor(typeof(TownBuilderMod).Assembly.GetType("TownBuilderMeitou.LuaInstallPatch")!).Patch();

var sandbox = new LuaSandbox("TownBuilder", new LuaLimits(), 1, Print, Print);
var bridge = DispatchProxy.Create<ILuaWorldBridge, NullBridge>();
KenshiLuaApi.Install(sandbox, "TownBuilder", root, bridge, () => ["TownBuilder"], () => true, Print);
var script = HostPort.ScriptOf(sandbox);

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
HostSnapshot World(double days, params HostCampaign[] campaigns) => new(
    days, 5000, Player, "Nameless",
    [new HostTown("Bast", Bast, Guild, "Traders Guild", 2, 50, 4, "hiver", "Hiver", 1000, 1000, 875, ["1921-gamedata.base", "shack"])],
    [
        new HostPerson(1010, 1000, Guild, false, "hiver", "Hiver"),
        new HostPerson(1020, 1000, Guild, false, "hiver", "Hiver"),
        new HostPerson(1030, 1000, Guild, false, "hiver", "Hiver"),
        new HostPerson(990, 1000, Guild, false, "greenlander", "Greenlander"),
        new HostPerson(995, 1000, 7, true, "greenlander", "Greenlander"), // an enemy: not counted
        new HostPerson(5000, 5000, Guild, false, "shek", "Shek"),          // far away: not counted
    ],
    [new HostPerson(1050, 1050, Player, false, "", "")],
    campaigns, [], ["Nameless", "Traders Guild"]);

HostSystem.Current = World(1.2);

var actions = (ConcurrentQueue<Action<World, PopulationSystem>>)typeof(HostSystem)
    .GetField("Actions", BindingFlags.NonPublic | BindingFlags.Static)!.GetValue(null)!;
int Queued()
{
    int n = actions.Count;
    actions.Clear();
    return n;
}

// the Lua's clock is os.clock under KenshiLua; the sandbox's is whatever the prelude gives: frames are spaced in wall time
void Frames(int count, int ms = 0)
{
    for (int i = 0; i < count; i++)
    {
        HostPort.Frame();
        if (ms > 0) Thread.Sleep(ms);
    }
}

// ------------------------------------------------------------------------------------------------ load
sandbox.Load("init/townbuilder.lua", File.ReadAllText(Path.Combine(scripts, "init", "townbuilder.lua")));
Check(sandbox.LastError is null && !sandbox.Faulted, "the mod loads (" + (sandbox.LastError ?? "no error") + ")");
Check(lines.Any(l => l.Contains("loaded (meitou)")), "it picked the Meitou adapter");
Check(!lines.Any(l => l.Contains("FAILED")), "every module loaded" + string.Concat(lines.Where(l => l.Contains("FAILED")).Select(l => "\n      " + l)));

Frames(3);
Check(sandbox.LastError is null, "frames run");

// ------------------------------------------------------------------------------------------------ questions
TownFact foreign = new("Bast", 875, 100, false, false, "Traders Guild");
TownFact nest = new("Nest", 500, 100, false, true, "Beak Things");
TownFact mine = new("Home", 500, 100, true, false, "Nameless");
Check(HostPort.Yes(HostPort.Ask("placement", [foreign])), "placement inside another faction's town: allowed");
Check(!HostPort.Yes(HostPort.Ask("placement", [nest, mine])), "placement among nests and your own towns: not lifted");
Check(HostPort.Yes(HostPort.Ask("join", [nest, foreign])), "a site inside a foreign town joins it");
HostPort.Setting("FIX_OUTPOST", false);
Check(!HostPort.Yes(HostPort.Ask("join", [foreign])), "...not with 'Move building to real town' off");
HostPort.Setting("FIX_OUTPOST", true);
HostPort.Setting("CLICK_PLACEMENT", false);
Check(!HostPort.Yes(HostPort.Ask("placement", [foreign])), "...placement not with 'Place on click' off");
HostPort.Setting("CLICK_PLACEMENT", true);
Check(HostPort.Ask("nonsense", [foreign]).All(v => v.IsNil()), "an unknown question has no answer");

// ------------------------------------------------------------------------------------------------ the bailiff
Queued();
HostSystem.Current = World(4.52);
Frames(3, 1100);
Check(Queued() == 0, "day 4 noon: not a visit day, nothing asked of the world");

HostSystem.Current = World(5.52);
Frames(3, 1100);
int asked = Queued();
Check(asked == 2, $"day 5 noon: the campaign is requested and the player told ({asked} commands)");
Check(lines.Any(l => l.Contains("census at") || l.Contains("started at 'Bast'")), "the visit started at Bast");
string visit = "NV_bailiff_campaign-TownBuilder.mod_race_hiver@" + Bast;
Check(lines.Any(l => l.Contains(visit)), "with the Hiver copy of the campaign (the town's most common race)");

// the game starts it, he arrives and announces
var live = new HostCampaign(70, "NV_bailiff_campaign-TownBuilder.mod_race_hiver", Guild, Bast, 1, "TB Bailiff Visit");
HostSystem.Current = World(5.55, live);
Frames(3, 1100);
string announce = sandbox.Eval("for sid, tag in pairs(require('townbuilder.events.bailiff').tracks) do if tag == 'announced' then return sid end end").CastToString() ?? "";
Check(announce.Length > 0, "the event file tracks an announcement line");
HostSystem.SaidLines.Enqueue(announce);
Frames(1);
Check(lines.Any(l => l.Contains("outcome seen: announced")), "the announcement line is seen");

// the game sends him home: held at the town
Queued();
HostSystem.Current = World(5.6, live with { Phase = 2 });
Frames(3, 1100);
Check(Queued() >= 1 && lines.Any(l => l.Contains("holding 'bailiff'")), "phase 2: he is held at the town");

// he goes: the campaign is gone
HostSystem.Current = World(5.7);
Frames(3, 1100);
int after = Queued();
Check(lines.Any(l => l.Contains("visit over")), "the visit ends when the campaign is gone");
Check(after == 2 && lines.Any(l => l.Contains("relations -5") || l.Contains("onFinish done ok=true")), $"onFinish: relations and a message ({after} commands)");

// food runs: the towns go to the food-run patch
Check(lines.Any(l => l.Contains("food runs allowed in towns: " + Bast)), "food runs: the towns with your buildings");

Check(!lines.Any(l => l.Contains("ERROR") || l.Contains("[error:")), "no Lua error" + string.Concat(lines.Where(l => l.Contains("ERROR") || l.Contains("[error:")).Take(5).Select(l => "\n      " + l)));

Console.WriteLine(failures == 0 ? "port: all checks passed" : $"port: {failures} check(s) failed (PORT_VERBOSE=1 shows the Lua's output)");
return failures == 0 ? 0 : 1;

static string FindRoot()
{
    for (var dir = new DirectoryInfo(AppContext.BaseDirectory); dir is not null; dir = dir.Parent)
    {
        if (File.Exists(Path.Combine(dir.FullName, "scripts", "init", "townbuilder.lua"))) return dir.FullName;
    }

    throw new InvalidOperationException("the mod's folder (with scripts/init/townbuilder.lua) is not above " + AppContext.BaseDirectory);
}

/// <summary>A world bridge that answers nothing: the port does not use it.</summary>
public class NullBridge : DispatchProxy
{
    protected override object? Invoke(MethodInfo? targetMethod, object?[]? args)
    {
        var type = targetMethod?.ReturnType;
        return type is null || type == typeof(void) || !type.IsValueType ? null : Activator.CreateInstance(type);
    }
}
