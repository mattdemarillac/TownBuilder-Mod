-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The MeitouClient adapter: the port (host.lua) over the functions TownBuilderMeitou.dll exposes in the global `townbuilder` table. The C#
-- only exposes facts and applies commands (HostPort.cs); every rule is in the core. Ids are what the C# gives: a town is its site index, a
-- faction its index, a visit a string, a race its record id.
--
-- C# -> Lua: events on the Events table ("TownBuilder_Tick", "TownBuilder_LineSaid", "TownBuilder_SettingChanged") and questions through
-- the global function TownBuilder_ask(question, towns), whose return values are the answer.
--
-- At require time this only builds the port, and requires nothing: MeitouClient's data phase loads it too (texts.lua asks it for the
-- language), in a bare script with no Events table and no game.

local tb = townbuilder

local host = { name = "meitou" }

local function hooks()
    return require("townbuilder.adapters.hooks")
end

-- ------------------------------------------------------------------ events and questions
local eventNames = { tick = "TownBuilder_Tick", lineSaid = "TownBuilder_LineSaid", setting = "TownBuilder_SettingChanged" }

function host.module(name)
    hooks().module(name)
end

function host.on(event, fn)
    local hookName = eventNames[event]
    if hookName == nil then
        error("host.on: unknown event " .. tostring(event))
    end
    hooks().on(hookName, function(...)
        fn(...)
    end)
end

local answers = {}

function host.answer(question, fn)
    answers[question] = fn
end

-- The C# asks; nothing (no answer, or one that failed) means no.
function TownBuilder_ask(question, towns)
    local fn = answers[question]
    if fn == nil then
        return nil
    end
    return hooks().guard("answer:" .. tostring(question), fn, towns)
end

-- ------------------------------------------------------------------ facts and commands: the C# functions as they are
local direct = {
    "day", "playerTowns", "playerPositions", "census", "factionBusy", "playerMoney", "language",
    "notify", "visitPhase", "holdVisit", "affectRelations",
    -- optional: present when the C# offers them
    "setFoodTowns", "takeProbe", "appendProbeOut", "compile",
}
for _, name in ipairs(direct) do
    if type(tb) == "table" and type(tb[name]) == "function" then
        host[name] = tb[name]
    end
end

-- what is being placed, and where: the C# does not report it (Meitou shows its own placement hints)
function host.placing()
    return nil
end

-- An event's records were made in the data phase (BailiffData.cs reads the same event file): the C# says whether they are there.
function host.prepareEvent(def)
    return tb.prepareEvent(def.campaign)
end

function host.startEvent(def, townId, race)
    return tb.startEvent(def.campaign, townId, race)
end

-- the developer probe's dump(): the members of a backend object, through the C# reflection bridge (Reflect.cs, Developer mode)
if type(rt) == "table" and type(rt.members) == "function" then
    host.members = rt.members
end

function host.enableHotReload()
    if type(KenshiLua) == "table" and type(KenshiLua.enableHotReload) == "function" then
        KenshiLua.enableHotReload()
    end
end

function host.start()
    require("townbuilder.log").dbg("host: MeitouClient")
end

return host
