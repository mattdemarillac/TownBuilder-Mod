using System.Collections;
using System.Globalization;
using System.Reflection;
using Meitou.Lua;
using MoonSharp.Interpreter;

namespace TownBuilderMeitou;

/// <summary>
/// Developer probe bridge: lets a probe's Lua walk the live Meitou backend by reflection, so any fact can be looked at without writing C# for it.
/// Roots: <c>rt.world()</c>, <c>rt.population()</c>, <c>rt.static("Full.Type.Name")</c>. A value that is a number, string, boolean or enum comes
/// back as a Lua value; anything else as a handle table: <c>h.Member</c> reads a property or field, <c>h:Method(args)</c> calls a method, <c>h[1]</c>
/// indexes a list or array, <c>rt.items(h)</c> lists what a collection holds, <c>rt.members(h)</c> names what an object has. It reads the live
/// world from the UI frame without a lock: a probe is read-only and a torn read just fails inside the probe's pcall. No logic lives here.
/// </summary>
static class Reflect
{
    const BindingFlags All = BindingFlags.Instance | BindingFlags.Static | BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.FlattenHierarchy;

    static readonly List<object> Handles = [];
    static Script script = null!;
    static Table meta = null!;

    /// <summary>Makes the handle metatable for the sandbox's script; <see cref="LuaGateway"/> then registers the functions below as rt.*.</summary>
    internal static void Install(Script lua)
    {
        script = lua;
        meta = new Table(script);
        meta["__index"] = DynValue.NewCallback((_, args) => Safe(() => Get(Target(args[0]), args[1])));
        meta["__len"] = DynValue.NewCallback((_, args) => DynValue.NewNumber(Target(args[0]) is ICollection c ? c.Count : Items(Target(args[0])).Count));
        meta["__tostring"] = DynValue.NewCallback((_, args) => Safe(() => DynValue.NewString(Describe(Target(args[0])))));
    }

    /// <summary>rt.world(): the live World</summary>
    internal static DynValue World(CallbackArguments _) => Safe(() => Wrap(BailiffSystem.LiveWorld));

    /// <summary>rt.population(): the live PopulationSystem</summary>
    internal static DynValue Population(CallbackArguments _) => Safe(() => Wrap(BailiffSystem.LivePopulation));

    /// <summary>rt.static("Full.Type.Name"): a type, for its static members</summary>
    internal static DynValue Static(CallbackArguments args) => Safe(() => Wrap(FindType(args[0].CastToString())));

    /// <summary>rt.type(h): the .NET type name of a handle</summary>
    internal static DynValue TypeName(CallbackArguments args) => Safe(() => DynValue.NewString(Target(args[0])?.GetType().FullName ?? "nil"));

    /// <summary>rt.items(h): what a collection holds</summary>
    internal static DynValue ItemsOf(CallbackArguments args) => Safe(() =>
    {
        var list = new Table(script);
        int i = 1;
        foreach (var item in Items(Target(args[0]))) list[i++] = Wrap(item);
        return DynValue.NewTable(list);
    });

    /// <summary>rt.members(h): the names (and types) of what an object has</summary>
    internal static DynValue Members(CallbackArguments args) => Safe(() =>
    {
        var obj = Target(args[0]);
        var type = obj as Type ?? obj?.GetType();
        var names = new SortedSet<string>(StringComparer.Ordinal);
        if (type is not null)
        {
            foreach (var m in type.GetMembers(All))
            {
                if (m is PropertyInfo p) names.Add(p.Name + " : " + p.PropertyType.Name);
                else if (m is FieldInfo f) names.Add(f.Name + " : " + f.FieldType.Name);
                else if (m is MethodInfo { IsSpecialName: false } mi) names.Add(mi.Name + "(" + string.Join(", ", mi.GetParameters().Select(x => x.ParameterType.Name + " " + x.Name)) + ") : " + mi.ReturnType.Name);
            }
        }

        var list = new Table(script);
        int i = 1;
        foreach (var n in names) list[i++] = n;
        return DynValue.NewTable(list);
    });

    /// <summary>rt.pluck(collection, {"Name", "Medical.Hunger"}): one row per element with those paths read (a failed read is "ERR ...")</summary>
    internal static DynValue Pluck(CallbackArguments args) => Safe(() =>
    {
        var paths = PathList(args[1]);
        var rows = new Table(script);
        int n = 1;
        foreach (var item in Items(Target(args[0]))) rows[n++] = Row(item, paths, null);
        return DynValue.NewTable(rows);
    });

    /// <summary>
    /// rt.characters({"Name", "Medical.Hunger", "@Task"}): one row per living character of the live world: a path reads the character's cold
    /// record, "@Task" reads its tick state; `slot` and `mine` (of the player's side) are always in the row
    /// </summary>
    internal static DynValue Characters(CallbackArguments args) => Safe(() =>
    {
        var world = BailiffSystem.LiveWorld ?? throw new ScriptRuntimeException("no live world");
        var paths = PathList(args[0]);
        var rows = new Table(script);
        int n = 1;
        var table = world.Characters;
        for (int slot = 0; slot < table.HighWater && slot < table.Next.Length; slot++)
        {
            if (!table.Next[slot].Alive || table.Cold(slot) is not { } cold) continue;

            object state = table.Next[slot];
            var row = Row(cold, paths, state);
            row["slot"] = slot;
            row["mine"] = world.Player.Includes(cold);
            rows[n++] = row;
        }

        return DynValue.NewTable(rows);
    });

    static List<string> PathList(DynValue list) =>
        list.Type == DataType.Table ? [.. list.Table.Values.Select(v => v.CastToString())] : [];

    static Table Row(object? item, List<string> paths, object? state)
    {
        var row = new Table(script);
        foreach (var path in paths)
        {
            try
            {
                bool fromState = path.StartsWith('@');
                row[path] = Wrap(Eval(fromState ? state : item, fromState ? path[1..] : path));
            }
            catch (Exception e)
            {
                row[path] = "ERR " + e.GetType().Name;
            }
        }

        return row;
    }

    // a dotted path of properties and fields; nil along the way gives nil
    static object? Eval(object? root, string path)
    {
        object? cur = root;
        foreach (var part in path.Split('.'))
        {
            if (cur is null) return null;

            var type = cur as Type ?? cur.GetType();
            object? self = cur is Type ? null : cur;
            var prop = type.GetProperty(part, All, null, null, Type.EmptyTypes, null);
            if (prop is not null) cur = prop.GetValue(self);
            else if (type.GetField(part, All) is { } field) cur = field.GetValue(self);
            else throw new ScriptRuntimeException("no member " + part);
        }

        return cur;
    }

    /// <summary>
    /// Any .NET failure (a ref-returning member, a bad argument, a torn read) becomes a Lua error the probe's pcall can catch; nothing escapes
    /// into the Lua host.
    /// </summary>
    static DynValue Safe(Func<DynValue> read)
    {
        try
        {
            return read();
        }
        catch (InterpreterException)
        {
            throw;
        }
        catch (Exception e)
        {
            var real = e is TargetInvocationException { InnerException: { } inner } ? inner : e;
            throw new ScriptRuntimeException(real.GetType().Name + ": " + real.Message);
        }
    }

    /// <summary>Forgets the handles of the previous probe run.</summary>
    internal static void Reset() => Handles.Clear();

    static Type? FindType(string name) =>
        AppDomain.CurrentDomain.GetAssemblies().Select(a => a.GetType(name, false)).FirstOrDefault(t => t is not null);

    static DynValue Wrap(object? value)
    {
        switch (value)
        {
            case null: return DynValue.Nil;
            case bool b: return DynValue.NewBoolean(b);
            case string s: return DynValue.NewString(s);
            case Enum e: return DynValue.NewString(e.ToString());
            case char c: return DynValue.NewString(c.ToString());
        }

        if (value.GetType().IsPrimitive || value is decimal) return DynValue.NewNumber(System.Convert.ToDouble(value, CultureInfo.InvariantCulture));

        Handles.Add(value);
        var t = new Table(script) { MetaTable = meta };
        t["__h"] = DynValue.NewNumber(Handles.Count - 1);
        return DynValue.NewTable(t);
    }

    static object? Target(DynValue v)
    {
        if (v.Type != DataType.Table) return null;

        var id = v.Table.RawGet("__h");
        return id is { Type: DataType.Number } && (int)id.Number < Handles.Count ? Handles[(int)id.Number] : null;
    }

    static string Describe(object? o) => o switch
    {
        null => "nil",
        Type t => "static " + t.FullName,
        ICollection c => o.GetType().Name + " (" + c.Count + ")",
        _ => o.GetType().Name + ": " + o,
    };

    static List<object?> Items(object? o) => o switch
    {
        null => [],
        string => [],
        Array a => [.. a.Cast<object?>()],
        IEnumerable e => [.. e.Cast<object?>()],
        _ => [],
    };

    static DynValue Get(object? obj, DynValue key)
    {
        if (obj is null) throw new ScriptRuntimeException("nil handle");

        if (key.Type == DataType.Number)
        {
            int i = (int)key.Number;
            if (obj is Array array) return i < 1 || i > array.Length ? DynValue.Nil : Wrap(array.GetValue(i - 1));
            if (obj is IList list) return i < 1 || i > list.Count ? DynValue.Nil : Wrap(list[i - 1]);
            var items = Items(obj);
            return i < 1 || i > items.Count ? DynValue.Nil : Wrap(items[i - 1]);
        }

        string name = key.CastToString();
        var type = obj as Type ?? obj.GetType();
        object? self = obj is Type ? null : obj;
        var flags = All;

        var prop = type.GetProperty(name, flags, null, null, Type.EmptyTypes, null);
        if (prop is not null) return Wrap(prop.GetValue(self));
        var field = type.GetField(name, flags);
        if (field is not null) return Wrap(field.GetValue(self));
        if (type.GetMethods(flags).Any(m => m.Name == name))
            return DynValue.NewCallback((_, args) => Safe(() => Call(self, type, name, args)));
        if (obj is IDictionary dict)
        {
            foreach (DictionaryEntry e in dict) if (Equals(e.Key?.ToString(), name)) return Wrap(e.Value);
        }

        return DynValue.Nil;
    }

    // h:Method(args): the first argument is the handle itself (colon call)
    static DynValue Call(object? self, Type type, string name, CallbackArguments args)
    {
        var given = new List<DynValue>();
        for (int i = 1; i < args.Count; i++) given.Add(args[i]);
        Exception? last = null;
        foreach (var m in type.GetMethods(All).Where(m => m.Name == name && !m.ContainsGenericParameters))
        {
            var ps = m.GetParameters();
            if (ps.Length != given.Count) continue;
            try
            {
                var values = ps.Select((p, i) => ToClr(given[i], p.ParameterType)).ToArray();
                return Wrap(m.Invoke(m.IsStatic ? null : self, values));
            }
            catch (Exception e)
            {
                last = e is TargetInvocationException { InnerException: { } inner } ? inner : e;
            }
        }

        throw new ScriptRuntimeException(last?.Message ?? $"no overload of {name} takes {given.Count} arguments");
    }

    static object? ToClr(DynValue v, Type to)
    {
        var target = Nullable.GetUnderlyingType(to) ?? to;
        switch (v.Type)
        {
            case DataType.Nil: return null;
            case DataType.Boolean: return v.Boolean;
            case DataType.String: return target.IsEnum ? Enum.Parse(target, v.String, true) : v.String;
            case DataType.Number: return target.IsEnum ? Enum.ToObject(target, (long)v.Number) : System.Convert.ChangeType(v.Number, target, CultureInfo.InvariantCulture);
            case DataType.Table: return Target(v);
            default: throw new ScriptRuntimeException("cannot pass " + v.Type);
        }
    }
}
