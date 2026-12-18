using Meitou.Lua;
public static class Nasty
{
    static int x = 7;
    static int[] arr = [10, 20, 30];
    public static ref int RefProp => ref x;
    public static Span<int> SpanProp => arr;
    public static int Plain => 42;
    public static string Text => "hello";
    public static int[] Arr => arr;
    public static int Boom() => throw new InvalidOperationException("boom");
    public static int Add(int a, int b) => a + b;
    public static object? Nothing => null;
}
public static class Program
{
    public static int Main()
    {
        var output = new List<string>();
        var sb = new LuaSandbox("t", new LuaLimits(), 1, output.Add, output.Add);
        TownBuilderMeitou.LuaGateway.InstallRt(TownBuilderMeitou.Lua.ScriptOf(sb));
        const string code = """
            local n = rt.static("Nasty")
            local function t(label, f) local ok, v = pcall(f); print(label, ok, tostring(v)) end
            t("plain", function() return n.Plain end)
            t("text", function() return n.Text end)
            t("ref", function() return n.RefProp end)
            t("span", function() return n.SpanProp end)
            t("boom", function() return n:Boom() end)
            t("add", function() return n:Add(2, 3) end)
            t("bad args", function() return n:Add("x", {}) end)
            t("wrong count", function() return n:Add(1) end)
            t("missing", function() return n.NoSuchThing end)
            t("nothing", function() return n.Nothing end)
            t("arr1", function() return n.Arr[2] end)
            t("arrlen", function() return #n.Arr end)
            t("items", function() return #rt.items(n.Arr) end)
            t("members", function() return #rt.members(n) end)
            t("pluck", function() return rt.pluck(n.Arr, {"Length", "Nope"})[1]["Nope"] end)
            t("chars no world", function() return rt.characters({"Name"}) end)
            t("world nil", function() return rt.world() end)
            t("nil handle index", function() return rt.world().Characters end)
            t("static missing", function() return rt.static("No.Such.Type") end)
            return "survived"
            """;
        var result = sb.Load("test", code);
        foreach (var line in output) Console.WriteLine(line);
        Console.WriteLine("RESULT " + result + " error=" + sb.LastError + " faulted=" + sb.Faulted);
        // the food-run patches must apply to the game's own methods
        var harmony = new HarmonyLib.Harmony("test.foodrun");
        foreach (var name in new[] { "Ask", "Property" })
        {
            var type = typeof(TownBuilderMeitou.Reflect).Assembly.GetType("TownBuilderMeitou.FoodRunPatch+" + name)!;
            harmony.CreateClassProcessor(type).Patch();
        }

        Console.WriteLine("PATCHED " + string.Join(", ", harmony.GetPatchedMethods().Select(m => m.DeclaringType!.Name + "." + m.Name)));
        return 0;
    }
}
