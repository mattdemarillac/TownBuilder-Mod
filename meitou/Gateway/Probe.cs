using MoonSharp.Interpreter;
using static TownBuilderMeitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// Meitou's Lua may only read files and has no load(), so the developer probe (application/probe.lua) cannot rename the probe file, append to
/// its output log or compile its source itself. These do those three things, inside the mod's own folder, and nothing else: what a probe is,
/// when it runs and what it prints stay in Lua (ARCHITECTURE.md). Registered by <see cref="LuaGateway"/> as townbuilder.*.
/// </summary>
static class Probe
{
    const string ProbeFile = "TownBuilder_probe.lua";
    const string OutFile = "TownBuilder_probe_out.log";

    static string Folder => Path.GetDirectoryName(typeof(Probe).Assembly.Location) ?? ".";

    /// <summary>townbuilder.takeProbe(): the probe's source, once: the file is renamed to .done first, so a probe that crashes the game does not run again</summary>
    internal static DynValue Take(CallbackArguments _)
    {
        try
        {
            string path = Path.Combine(Folder, ProbeFile);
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
    }

    /// <summary>townbuilder.compile(source, env): a function of the source that sees the given environment table, or nil and the error</summary>
    internal static DynValue Compile(CallbackArguments args)
    {
        try
        {
            return LuaScript.LoadString(args[0].CastToString(), args[1].Table, "probe");
        }
        catch (InterpreterException e)
        {
            return DynValue.NewTuple(DynValue.Nil, DynValue.NewString(e.DecoratedMessage ?? e.Message));
        }
        catch (Exception e)
        {
            return DynValue.NewTuple(DynValue.Nil, DynValue.NewString(e.GetType().Name + ": " + e.Message));
        }
    }

    /// <summary>townbuilder.appendProbeOut(text): one line onto the probe's output log</summary>
    internal static DynValue AppendOut(CallbackArguments args)
    {
        try
        {
            File.AppendAllText(Path.Combine(Folder, OutFile), (args.Count > 0 ? args[0].CastToString() : "") + "\n");
            return DynValue.True;
        }
        catch (Exception e)
        {
            TownBuilderMod.LogThrottled("probe output: " + e.Message);
            return DynValue.False;
        }
    }
}
