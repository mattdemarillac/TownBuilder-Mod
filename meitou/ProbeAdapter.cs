using MoonSharp.Interpreter;
using Meitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// Meitou's Lua may only read files, so the developer probe (scripts/townbuilder/probe.lua) cannot rename the probe file or append to its
/// output log itself. This exposes those two file actions, inside the mod's own folder, and nothing else: what a probe is, when it runs and
/// what it prints stay in Lua (ARCHITECTURE.md).
/// </summary>
static class ProbeAdapter
{
    const string Probe = "TownBuilder_probe.lua";
    const string Out = "TownBuilder_probe_out.log";

    static string Folder => Path.GetDirectoryName(typeof(ProbeAdapter).Assembly.Location) ?? ".";

    internal static void Install(LuaSandbox sandbox)
    {
        // the probe's source, once: the file is renamed to .done first, so a probe that crashes the game does not run again
        sandbox.Expose("townbuilder", "takeProbe", _ =>
        {
            try
            {
                string path = Path.Combine(Folder, Probe);
                if (!File.Exists(path)) return DynValue.Nil;

                Reflect.Reset();
                string source = File.ReadAllText(path);
                File.Move(path, path + ".done", true);
                return DynValue.NewString(source);
            }
            catch (Exception e)
            {
                TownBuilderMod.LogThrottled("probe: " + e.Message);
                return DynValue.Nil;
            }
        });
        Reflect.Install(sandbox);
        // Meitou's sandbox has no load()/loadstring: compile a probe's source into a function that sees the given environment table
        sandbox.Expose("townbuilder", "compile", args =>
        {
            var script = (Script)typeof(LuaSandbox).GetProperty("Script", System.Reflection.BindingFlags.Instance | System.Reflection.BindingFlags.Public
                | System.Reflection.BindingFlags.NonPublic)!.GetValue(sandbox)!;
            try
            {
                return script.LoadString(args[0].CastToString(), args[1].Table, "probe");
            }
            catch (InterpreterException e)
            {
                return DynValue.NewTuple(DynValue.Nil, DynValue.NewString(e.DecoratedMessage ?? e.Message));
            }
            catch (Exception e)
            {
                return DynValue.NewTuple(DynValue.Nil, DynValue.NewString(e.GetType().Name + ": " + e.Message));
            }
        });
        sandbox.Expose("townbuilder", "appendProbeOut", args =>
        {
            try
            {
                File.AppendAllText(Path.Combine(Folder, Out), (args.Count > 0 ? args[0].CastToString() : "") + "\n");
                return DynValue.True;
            }
            catch (Exception e)
            {
                TownBuilderMod.LogThrottled("probe output: " + e.Message);
                return DynValue.False;
            }
        });
    }
}
