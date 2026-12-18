using System.Reflection;
using Meitou.Lua;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// Small helpers for building what the Lua sees: the sandbox's script, callbacks, argument reads, arrays.
/// </summary>
static class Lua
{
    /// <summary>The script of the TownBuilder sandbox; set by <see cref="LuaGateway.Install"/>.</summary>
    internal static Script LuaScript { get; private set; } = null!;

    internal static void Use(Script script) => LuaScript = script;

    /// <summary>LuaSandbox keeps its Script non-public: reach it by reflection.</summary>
    internal static Script ScriptOf(LuaSandbox sandbox) =>
        (Script)typeof(LuaSandbox).GetProperty("Script", BindingFlags.Instance | BindingFlags.Public | BindingFlags.NonPublic)!.GetValue(sandbox)!;

    internal static DynValue Fn(Func<CallbackArguments, DynValue> body) => DynValue.NewCallback((_, args) => body(args));

    internal static DynValue Arg(CallbackArguments args, int index) => args.Count > index ? args[index] : DynValue.Nil;

    internal static DynValue[] All(CallbackArguments args) => [.. Enumerable.Range(0, args.Count).Select(i => args[i])];

    internal static Table Array(IEnumerable<DynValue> items)
    {
        var table = new Table(LuaScript);
        int i = 1;
        foreach (var item in items) table[i++] = item;
        return table;
    }
}
