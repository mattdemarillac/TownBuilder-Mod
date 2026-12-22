using Meitou.Lua;
using MoonSharp.Interpreter;
using static TownBuilderMeitou.Lua;

namespace TownBuilderMeitou;

/// <summary>
/// The gateway: everything this mod lets TownBuilder's Lua call, registered here and nowhere else. The Lua's ports
/// (scripts/townbuilder/ports/) are written on KenshiLua's API and the native plugin's functions; Meitou's built-in KenshiLua host provides
/// part of that API, and this provides the rest, so the same Lua runs unchanged on both games (ARCHITECTURE.md). The groups follow
/// tools/luals/townbuilder.lua, which declares the same surface for the Lua side; meitou/tests/port checks the two agree.
/// The events fired into the Lua are the other half: <see cref="LuaEvents"/>. The work behind each name is in Gateway/.
/// </summary>
static class LuaGateway
{
    internal static void Install(LuaSandbox sandbox)
    {
        var script = ScriptOf(sandbox);
        Use(script);
        KenshiWorld.Reset();
        KenshiCampaigns.Reset();
        KenshiRecords.Reset();
        var globals = script.Globals;

        // ---------------------------------------------------------------------------------------------- KenshiLua's API
        // what the ports use that Meitou's KenshiLua host lacks or has differently; the rest (Events, getGameWorld, ...) is the host's own

        // registerHandler: as the host's, noting the Lua's Faction::chooseARace handlers (the race an event's people are of)
        globals["registerHandler"] = Fn(KenshiCampaigns.RegisterHandler(globals.Get("registerHandler")));
        // print: as the host's, keeping the recent lines for the diagnostic report
        var hostPrint = globals.Get("print");
        globals["print"] = Fn(args =>
        {
            DiagnosticReport.Remember(string.Join("\t", All(args).Select(a => a.CastToString())));
            return hostPrint.Type == DataType.Nil ? DynValue.Nil : script.Call(hostPrint, All(args));
        });
        // io.open("settings.cfg"): the game's language line (the Lua reads it as under the original game); every other path is the host's
        Language.Install(script);

        // GameWorld
        var world = script.Call(globals.Get("getGameWorld")).Table;
        world["getTimeStamp_inGameHours"] = Fn(KenshiWorld.TimeStamp);
        world["showPlayerAMessage"] = Fn(KenshiWorld.Message);
        world["getCharacterUpdateList"] = Fn(KenshiWorld.CharacterUpdateList);
        world["gamedata"] = DynValue.NewTable(KenshiRecords.GameData());
        var player = new Table(script);
        player["getAllPlayerCharacters"] = Fn(KenshiWorld.PlayerCharacters);
        world["player"] = player;
        // getSharedKing().townList:getAllTowns(); a town's faction has its warMgr (Gateway/KenshiCampaigns.cs)
        globals["getSharedKing"] = Fn(KenshiWorld.SharedKing);

        // ---------------------------------------------------------------------------------------------- the native plugin's functions
        // the same names TownBuilderNative.dll registers under the original game

        globals["TownBuilder_setAllow"] = Fn(args => LuaEvents.Answer("allow", args));
        globals["TownBuilder_createDialogue"] = Fn(KenshiRecords.Dialogue);
        globals["TownBuilder_getDialogue"] = Fn(KenshiRecords.Dialogue);
        globals["TownBuilder_setFoodTowns"] = Fn(FoodTowns.Set);

        // ---------------------------------------------------------------------------------------------- MeitouClient's own
        // only here; the Lua checks each with type() first

        globals["TownBuilder_setJoin"] = Fn(args => LuaEvents.Answer("join", args));
        var townbuilder = new Table(script);
        townbuilder["townsAt"] = Fn(LuaEvents.TownsAround);
        townbuilder["takeProbe"] = Fn(Probe.Take);
        townbuilder["compile"] = Fn(Probe.Compile);
        townbuilder["appendProbeOut"] = Fn(Probe.AppendOut);
        globals["townbuilder"] = townbuilder;

        InstallRt(script);

        LuaEvents.Attach(sandbox);
    }

    /// <summary>rt: walking the live backend by reflection, for developer probes only (Gateway/Reflect.cs).</summary>
    internal static void InstallRt(Script script)
    {
        Reflect.Install(script);
        var rt = new Table(script);
        rt["world"] = Fn(Reflect.World);
        rt["population"] = Fn(Reflect.Population);
        rt["static"] = Fn(Reflect.Static);
        rt["type"] = Fn(Reflect.TypeName);
        rt["items"] = Fn(Reflect.ItemsOf);
        rt["members"] = Fn(Reflect.Members);
        rt["pluck"] = Fn(Reflect.Pluck);
        rt["characters"] = Fn(Reflect.Characters);
        script.Globals["rt"] = rt;
    }
}
