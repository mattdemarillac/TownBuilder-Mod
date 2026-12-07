-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The bailiff: a tribute visit from the faction that owns a town where you have buildings.
-- Everything about the event is in this file: the records (campaign, announcement, conversation), the tribute
-- tiers, the gate and the race rule. townbuilder/events.lua runs it.

local TAG = "-TownBuilder.mod"
local function sid(name) return "NV_bailiff_" .. name .. TAG end

-- fixed tribute by what the player carries; the top rung is what the Empire's tax collector asks (3000)
local TIERS = {
    { from = 300, below = 2000, amount = 150 },
    { from = 2000, below = 6000, amount = 500 },
    { from = 6000, below = 15000, amount = 1500 },
    { from = 15000, below = 99999999, amount = 3000 },
}
local POOR_BELOW = TIERS[1].from
local REFUSE_RELATIONS = -25
local IGNORE_RELATIONS = -5 -- leaving without paying, refusing or being told there is nothing to take

-- game days -> "3 days 21 hours"
local function duration(days)
    local hours = math.floor(days * 24 + 0.5)
    local d, h = math.floor(hours / 24), hours % 24
    local parts = {}
    if d > 0 then parts[#parts + 1] = d .. (d == 1 and " day" or " days") end
    if h > 0 or d == 0 then parts[#parts + 1] = h .. (h == 1 and " hour" or " hours") end
    return table.concat(parts, " ")
end

-- DialogActionEnum / condition ids (from the game data): 12 pause, 8 take money, 4 relations, 38 retreat; money is 2
local ACTION = { pause = 12, take = 8, relations = 4, retreat = 38 }
local CONDITION_PLAYER_MONEY = 2
local LESS, MORE = 1, 2

local specs, rootIds, lineIds, actionIds = {}, {}, {}, {}
local tracks = {} -- line sid -> what saying it means for the visit's outcome
local DIALOGUE, LINE, ACTION_T, CAMPAIGN = 18, 19, 31, 93
local n = 0
local function nextId(prefix)
    n = n + 1
    return sid(prefix .. n)
end

local function action(key, code)
    local id = sid("action_" .. key)
    specs[#specs + 1] = { type = ACTION_T, sid = id, name = "TB bailiff: " .. key, ints = { ["action name"] = code } }
    actionIds[#actionIds + 1] = id
    return id
end
local function condition(key, compare)
    local id = sid("cond_" .. key)
    specs[#specs + 1] = { type = ACTION_T, sid = id, name = "TB bailiff: " .. key, ints = {
        ["compare by"] = compare, ["condition name"] = CONDITION_PLAYER_MONEY, ["tag"] = -1, ["who"] = 1 } }
    actionIds[#actionIds + 1] = id
    return id
end

local aPause = action("pause", ACTION.pause)
local aTake = action("take", ACTION.take)
local aRelations = action("relations", ACTION.relations)
local aRetreat = action("retreat", ACTION.retreat)
local cMore = condition("money more", MORE)
local cLess = condition("money less", LESS)

-- one dialogue line. speaker 0 = the bailiff, 1 = the player. children/conditions/effects are { sid, value } pairs.
local function line(name, speaker, text, opts)
    opts = opts or {}
    local id = nextId("line")
    local lists = {}
    for _, c in ipairs(opts.conditions or {}) do lists[#lists + 1] = { "conditions", c[1], c[2] } end
    for _, e in ipairs(opts.effects or {}) do lists[#lists + 1] = { "effects", e[1], e[2] } end
    for _, child in ipairs(opts.children or {}) do lists[#lists + 1] = { "lines", child } end
    if opts.interrupt then lists[#lists + 1] = { "interrupt", opts.interrupt } end
    specs[#specs + 1] = {
        type = LINE, sid = id, name = name,
        floats = { ["chance permanent"] = 100.0, ["chance temporary"] = 100.0 },
        ints = { ["repetition limit"] = 0, ["score bonus"] = 0, ["speaker"] = speaker, ["target is type"] = 0 },
        strings = { text0 = text, text1 = "" },
        lists = lists,
    }
    lineIds[#lineIds + 1] = id
    if opts.tag then tracks[id] = opts.tag end
    return id
end

local function dialogue(key, firstLines)
    local id = sid(key)
    local lists = {}
    for _, l in ipairs(firstLines) do lists[#lists + 1] = { "lines", l } end
    specs[#specs + 1] = {
        type = DIALOGUE, sid = id, name = "TB bailiff: " .. key,
        bools = { ["for enemies"] = false, ["locked"] = false, ["monologue"] = true, ["one at a time"] = false },
        floats = { ["chance permanent"] = 100.0, ["chance temporary"] = 100.0 },
        ints = { ["repetition limit"] = 0, ["score bonus"] = 0, ["target is type"] = 0 },
        strings = { tag = "" },
        lists = lists,
    }
    rootIds[#rootIds + 1] = id
    return id
end

-- the talk: a demand per money bracket (pay or refuse), or nothing to collect
local demands = {}
for _, tier in ipairs(TIERS) do
    local thanks = line("TB bailiff: thanks", 0, "The tribute is received. Until next time.", { effects = { { aRetreat, 0 } } })
    local pay = line("TB bailiff: pay", 1, "Fine. Take it. (" .. tier.amount .. " cats)", {
        effects = { { aTake, tier.amount } }, children = { thanks }, tag = "paid" })
    local warning = line("TB bailiff: warning", 0, "Then you have made an enemy today.", {
        effects = { { aRelations, REFUSE_RELATIONS }, { aRetreat, 0 } }, tag = "refused" })
    local refuse = line("TB bailiff: refuse", 1, "I will not pay.", { children = { warning } })
    demands[#demands + 1] = line("TB bailiff: demand", 0,
        "You hold property in this town. Tribute is due: " .. tier.amount .. " cats.", {
            conditions = { { cMore, tier.from - 1 }, { cLess, tier.below } }, children = { pay, refuse } })
end
demands[#demands + 1] = line("TB bailiff: nothing to take", 0, "You have nothing worth collecting. We will be back.", {
    conditions = { { cLess, POOR_BELOW } }, effects = { { aRetreat, 0 } }, tag = "nothing" })
local talk = dialogue("talk", demands)

-- the announcement: shouted on arrival; its first line lets the player interrupt into the talk
local a3 = line("TB bailiff: announce", 0, "Do not keep us waiting.", { effects = { { aPause, 20 } }, tag = "announced" })
local a2 = line("TB bailiff: announce", 0, "Send out whoever holds property here.", {
    effects = { { aPause, 20 } }, children = { a3 }, tag = "announced" })
local a1 = line("TB bailiff: announce", 0, "Open up! The bailiff has come to collect.", {
    effects = { { aPause, 20 } }, children = { a2 }, interrupt = talk, tag = "announced" })
local announce = dialogue("announce", { a1 })

-- the bailiff's escort: fresh people from the game's own Mercenary characters (the faction's existing platoons are its
-- garrisons: they ignore the campaign). Race comes from the town via the chooseARace override in events.lua.
local squadSid = sid("squad")
specs[#specs + 1] = {
    type = 52, sid = squadSid, name = "TB Bailiff retinue",
    bools = { ["patrol approaches towns"] = true, ["public day"] = true, ["roaming military"] = false },
    floats = { ["animal age random"] = 0.1, ["buy mult"] = 1.0, ["vendors refresh time"] = 24.0 },
    ints = { ["bed usage cost"] = 100, ["building designation"] = 2, ["crossbow levels"] = 1, ["force speed"] = 3,
        ["robotics levels"] = 1 },
    strings = { ["layout interior"] = "", ["layout exterior"] = "" },
    lists = {
        { "AI packages", "2672-gamedata.base", 0, 100, 0 }, -- Patrol map (short range)
        { "leader", "1289-gamedata.base", 1, 100, 0 },      -- Mercenary captain
        { "squad", "1227-gamedata.base", 2, 100, 0 },       -- Mercenary
        { "squad", "1292-gamedata.base", 1, 100, 0 },       -- Mercenary heavy
    },
}

-- non-hostile, announces on arrival, goes home on the retreat action. No squad list: the faction sends its own people.
local campaignSid = sid("campaign")
specs[#specs + 1] = {
    type = CAMPAIGN, sid = campaignSid, name = "TB Bailiff Visit",
    bools = { ["is hostile"] = false, ["territorial triggers"] = true },
    floats = { ["chance per day"] = 0.15, ["range far"] = 0.0, ["range near"] = 0.0, ["repeat limit"] = 4.0 },
    ints = { key = 0, ["num forces"] = 3, ["travel speed loaded"] = 4, ["travel speed unloaded"] = 4 },
    strings = { ["display name"] = "Bailiff Visit" },
    lists = {
        { "dialog announcement", announce },
        { "pt1 AI leader", "14548-gamedata.base" },
        { "pt1 AI others", "14541-gamedata.base" },
        { "retreat AI leader", "RETREAT_AND_REFRESH" },
        { "squads to use", squadSid, 100, 0, 0 },
        -- the engine fills a campaign from the faction's free platoons first (a Pacifier garrison, here). Naming the
        -- leader makes it spawn the squad template that has him as its leader: ours.
        { "special leader", "1289-gamedata.base", 0, 0, 0 }, -- Mercenary captain
    },
}

return {
    id = "bailiff",
    setting = "BAILIFF",
    label = "Town Tax Visits",
    campaign = campaignSid,
    squad = squadSid,      -- the race override applies only to this template
    -- on-screen messages (the game's normal message area)
    -- (the town comes first: the game's message area may cut a long line short)
    noticeDue = function(town, days) return town .. ": bailiff due in " .. duration(days) .. "." end,
    noticeFailed = function(town, why) return town .. ": bailiff visit failed, " .. why .. ". He tries again at midday." end,
    noticeReturn = function(town, days) return town .. ": bailiff gone, back in " .. duration(days) .. "." end,
    noticeSkipped = function(town) return town .. ": no bailiff coming today." end,
    noticeComing = function(town, faction) return town .. ": a " .. faction .. " bailiff is on his way." end,
    everyDays = 5,         -- after a visit, the next is scheduled in the game's events this many days out
    staySeconds = 120,     -- he waits this long (real seconds) at the town for someone to talk to him, paid or broke
    chance = 0.15,         -- a day with someone of yours near the town (none scheduled) brings him with this chance
    campaignName = "Bailiff Visit", -- how the scheduled request is recognised in the game's events
    range = 10000,         -- a player character must be this close to the town
    specs = specs,         -- creation order: actions, lines, dialogues, campaign
    -- Meitou only (the C# reads this before the world exists). Its campaign picks the FIRST squad template in data order whose
    -- leader matches `special leader`, and the game's own Mercenary guild template has the same captain and loads before ours.
    -- So the C# makes a copy of the captain under leaderSid and points the template's leader and the campaign's special leader at it.
    -- The game fixes a squad's race in its template (`race override`), and the squad is made later, when it loads, so a "race for this
    -- visit" cannot be set at the start as the native build does. Instead the C# makes one copy of the captain, the squad template and the
    -- campaign for every race the game's factions use, each forcing that race, named <sid><variantSuffix><race string id>; the event picks
    -- the campaign for the town's race with campaignFor (the base campaign, with the default race, when the race has no copy).
    meitou = {
        leaderCopyOf = "1289-gamedata.base", leaderSid = sid("leader"), leaderName = "TB bailiff captain",
        variantSuffix = "_race_",
        campaignFor = function(raceStringId) return campaignSid .. "_race_" .. raceStringId end,
    },
    dialogueRoots = rootIds,
    dialogueLines = lineIds,

    tracks = tracks,       -- line sid -> "announced" | "paid" | "refused" | "nothing"

    -- the visit is over (he is retreating). `said` is the set of outcomes seen. Ignoring him costs standing, like refusing,
    -- unless you carry too little to be asked for anything.
    onFinish = function(said, ctx)
        local money = ctx.playerMoney()
        if money ~= nil and money < POOR_BELOW then
            return -- nothing to take: not paying is not an insult
        end
        if said.announced and not (said.paid or said.refused or said.nothing) then
            ctx.affectRelations(IGNORE_RELATIONS)
            -- the game's own wording for a relations change (Dialogue::_doActions)
            ctx.notify("Relations with " .. tostring(ctx.factionName) .. " decreased by " .. tostring(-IGNORE_RELATIONS))
        end
    end,

    -- needs someone in the town who is not an enemy of the player (fogmen and animals are not counted)
    gate = function(census)
        if census.count < 1 then
            return false, "nobody in the town to collect from"
        end
        return true
    end,

    -- the bailiff is of the town's most common race
    race = function(census)
        return census.topRace
    end,
}
