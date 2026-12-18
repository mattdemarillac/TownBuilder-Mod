-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- A small stand-in for the KenshiLua world, enough to run TownBuilder's scripts outside the game (luajit, Lua 5.1 like
-- KenshiLua). It provides the globals the scripts read (Events, getGameWorld, getSharedKing, the native plugin's
-- functions...) and writes every side effect the game would see to mock.effects, so two versions of the scripts can be
-- run through the same scenario and compared. Not a model of the game: just what TownBuilder touches.

local mock = { effects = {}, clock = 0, days = 1.0 }

-- the scripts' print() goes to KenshiLua's log; here only the effects are printed (the trace file keeps the rest)
local realPrint = print
mock.print = realPrint
print = function() end

local function effect(text)
    mock.effects[#mock.effects + 1] = text
end
mock.effect = effect

-- ------------------------------------------------------------------ time
os.clock = function() return mock.clock end -- util.now()
local realDate = os.date
os.date = function(fmt, t) return realDate(fmt, t or 0) end -- stable stamps in the trace

function mock.advance(seconds) mock.clock = mock.clock + seconds end

-- ------------------------------------------------------------------ events
local handlers, nextId = {}, 0
Events = {}
function Events.on(name, fn)
    nextId = nextId + 1
    handlers[#handlers + 1] = { id = nextId, name = name, fn = fn }
    return nextId
end
function Events.off(id)
    for i = #handlers, 1, -1 do
        if handlers[i].id == id then table.remove(handlers, i) end
    end
end
-- Fire an event: every handler runs; the first non-nil result is the answer (as an override callback).
function mock.fire(name, ...)
    local answer
    local list = {}
    for _, h in ipairs(handlers) do
        if h.name == name then list[#list + 1] = h end
    end
    for _, h in ipairs(list) do
        local result = h.fn(...)
        if answer == nil and result ~= nil then answer = result end
    end
    return answer
end
function mock.handlerCount(name)
    local n = 0
    for _, h in ipairs(handlers) do
        if name == nil or h.name == name then n = n + 1 end
    end
    return n
end

KenshiLua = { version = "0.3.14-alpha", enableHotReload = function() end }
BinaryVersion = { getKenshiVersion = function() return { getVersion = function() return "1.0.65" end } end }
itemType = { FACTION_CAMPAIGN = 93, BUILDING = 1, DIALOGUE = 18, DIALOGUE_LINE = 19 }

-- ------------------------------------------------------------------ objects
local function pos(x, z) return { x = x, y = 0, z = z } end

local function handle(kind, name, getter)
    return {
        toString = function() return kind .. ":" .. name end,
        isValid = function() return getter() ~= nil end,
        getBuilding = function() return getter() end,
    }
end

local factions = {}
local function faction(name, isPlayer)
    local f = { name = name, player = isPlayer, relationsDelta = 0 }
    f.getName = function() return name end
    f.isThePlayer = function() return isPlayer end
    f.relations = {
        isEnemy = function(_, other) return f.enemies ~= nil and f.enemies[other.name] == true end,
        affectRelations = function(_, other, amount, mult)
            effect("relations " .. name .. " with " .. tostring(other and other.name) .. " " .. tostring(amount))
        end,
        getFactionRelation = function() return 0 end,
    }
    f.warMgr = {
        activeCampaigns = {},
        myTowns = {},
        _createCampaignData = function(_, gd)
            return { stringID = gd.stringID, reset = function() end, _addDataFrom = function() end }
        end,
        triggerCampaign = function(_, town, data, home)
            -- the game builds the squad: the race comes from the Faction::chooseARace override
            local default = { name = "Greenlander", stringID = "race-greenlander" }
            local template = { stringID = mock.bailiffSquad, name = "TB Bailiff retinue" }
            local race = mock.fire("Faction::chooseARace", f, { name = "captain" }, template, default) or default
            local campaign = { uniqueID = 7000 + #f.warMgr.activeCampaigns, currentPhase = 0, timeWithNoEnemies = 0 }
            f.warMgr.activeCampaigns[#f.warMgr.activeCampaigns + 1] = campaign
            mock.campaign = campaign
            effect("triggerCampaign " .. name .. " at " .. town:getName() .. " data " .. tostring(data.stringID)
                .. " home " .. tostring(home and home:getName()) .. " race " .. tostring(race.name))
            return campaign
        end,
    }
    factions[name] = f
    return f
end
mock.factions = factions

local player = faction("Nameless", true)
mock.player = player

local towns = {}
local function town(name, owner, x, z, radius, opts)
    opts = opts or {}
    local t = { name = name, owner = owner, x = x, z = z, radius = radius, outpost = opts.outpost or false,
        playerHasBuildingsInThisTown = false, playerTownLevel = 0 }
    t.buildingsManager = { buildingEntities = {} }
    t.getName = function() return t.name end
    t.getFaction = function() return t.owner end
    t.getRadius = function() return t.radius end
    t.getPosition = function() return pos(t.x, t.z) end
    t.isOutpost = function() return t.outpost end
    t.isTown = function() return t end
    t.getGameData = function() return { stringID = "town-" .. name } end
    t.getBuildingsManager = function() return t.buildingsManager end
    t.buildingsManager.moveBuildingsTo = function(_, to)
        effect("moveBuildingsTo " .. t.name .. " -> " .. tostring(to.owner_town and to.owner_town.name))
    end
    t.buildingsManager.owner_town = t
    t.setPlayerBuildingsInThisTown = function() t.playerHasBuildingsInThisTown = true; effect("setPlayerBuildings " .. t.name) end
    t.recalculatePlayerTownLevel = function() end
    t.isPlayerBuildingsInThisTown = function() return t.playerHasBuildingsInThisTown end
    towns[#towns + 1] = t
    return t
end
mock.town = town
mock.towns = towns

local function contains(t, p)
    local dx, dz = p.x - t.x, p.z - t.z
    return math.sqrt(dx * dx + dz * dz) <= t.radius
end

local townList = {
    getAllTowns = function() return towns end,
    -- realTownsOnly (the game's second argument): skip the player's outposts
    getNearestWithinItsRadius = function(_, p, realTownsOnly)
        local best, bestD
        for _, t in ipairs(towns) do
            local d = math.sqrt((p.x - t.x) ^ 2 + (p.z - t.z) ^ 2)
            if d <= t.radius and not (realTownsOnly and t.outpost) and (bestD == nil or d < bestD) then best, bestD = t, d end
        end
        return best
    end,
    getNearest = function(_, p, _, except)
        local best, bestD
        for _, t in ipairs(towns) do
            local d = math.sqrt((p.x - t.x) ^ 2 + (p.z - t.z) ^ 2)
            if t ~= except and (bestD == nil or d < bestD) then best, bestD = t, d end
        end
        return best
    end,
    destroy = function(_, t)
        effect("destroy town " .. t.name)
        for i = #towns, 1, -1 do
            if towns[i] == t then table.remove(towns, i) end
        end
    end,
}
mock.townList = townList

local buildings = {}
local function building(name, record, owner, inTown, x, z)
    local b = { name = name, record = record, owner = owner, town = inTown, x = x, z = z, complete = false }
    b.getName = function() return b.name end
    b.getFaction = function() return b.owner end
    b.getTown = function() return b.town end
    b.getRealTown = b.getTown
    b.getCurrentTownLocation = b.getTown
    b.getTownHandle = function() return "town-handle" end
    b.getPosition = function() return pos(b.x, b.z) end
    b.getGameData = function() return { stringID = b.record } end
    b.getHandle = function() return handle("building", b.name, function() if b.gone then return nil end return b end) end
    b._changeTown = function(_, to) effect("changeTown " .. b.name .. " " .. b.town.name .. " -> " .. to.name); b.town = to end
    b.getBuildState = function()
        return { isComplete = b.complete, isDismantled = false, constructionProgress = 0, mats = {},
            materialsEmpty = function() return false end }
    end
    b.canDismantle = function() return true end
    b.isPublic = function() return false end
    b.isForSale = function() return false end
    buildings[#buildings + 1] = b
    if inTown then inTown.buildingsManager.buildingEntities[b] = true end
    return b
end
mock.building = building

local characters = {}
local function character(name, fac, x, z, opts)
    opts = opts or {}
    local c = { name = name, faction = fac, x = x, z = z, jobs = opts.jobs or {}, race = opts.race, animal = opts.animal }
    c.getName = function() return c.name end
    c.getFaction = function() return c.faction end
    c.getPosition = function() return pos(c.x, c.z) end
    c.isPlayerCharacter = function() return c.faction == player end
    c.isAnimal = function() return c.animal end
    c.getRace = function()
        local r = c.race or "Greenlander"
        return { data = { name = r, stringID = "race-" .. r:lower() } }
    end
    c.getMoney = function() return mock.money end
    c.isDown = function() return false end
    c.isUnconcious = function() return false end
    c.getHandle = function() return handle("character", c.name, function() return c end) end
    c.getPermajobCount = function() return #c.jobs end
    c.getPermajob = function(_, slot) return c.jobs[slot + 1] end
    c.getPermajobName = function(_, slot) return "job" .. tostring(c.jobs[slot + 1]) end
    c.getPermajobData = function()
        return { isRequirementsComplete = function() return true end, getRequirementComplaint = function() return "" end,
            subject = { toString = function() return "subject" end } }
    end
    local tasks = {
        setNeedGOAP = function() effect("setNeedGOAP " .. c.name) end,
        addOrder = function(_, kind, h) effect("addOrder " .. c.name .. " " .. tostring(kind)) end,
        getCurrentGoalString = function() return "Idle" end,
        isPathImpossible = function() return false end,
        hasOrders = function() return false end,
    }
    c.getAI = function() return { getTaskSystem = function() return tasks end } end
    characters[#characters + 1] = c
    return c
end
mock.character = character
mock.characters = characters
mock.money = 4000

-- ------------------------------------------------------------------ game data
local records = {}
local function map()
    local m = {}
    return setmetatable(m, { __index = {
        has = function(self, k) return rawget(self, k) ~= nil end,
        remove = function(self, k) rawset(self, k, nil) end,
    } })
end
local function gameData(itemTypeId, sid, name)
    local gd = { stringID = sid, name = name, type = itemTypeId, fdata = map(), idata = map(), bdata = map(), sdata = map(),
        lists = {} }
    function gd:add(key, value) if type(value) == "boolean" then self.bdata[key] = value else self.idata[key] = value end end
    function gd:addString(key, value) self.sdata[key] = value end
    function gd:addToList(list, target, v0, v1, v2)
        self.lists[#self.lists + 1] = list .. "->" .. tostring(target)
    end
    function gd:findInList(list, target)
        for _, e in ipairs(self.lists) do
            if e == list .. "->" .. tostring(target) then return true end
        end
        return false
    end
    function gd:getName() return name end
    return gd
end
local container = {
    getData = function(_, sid) return records[sid] end,
    createNewData = function(_, itemTypeId, sid, name)
        local gd = gameData(itemTypeId, sid, name)
        records[sid] = gd
        effect("createNewData " .. tostring(itemTypeId) .. " " .. sid)
        return gd
    end,
    addNewData = function(_, gd, sid) records[sid] = gd end,
}
mock.records = records

local dialogues = {}
TownBuilder_createDialogue = function(gd)
    local line = { sid = gd.stringID }
    line.getStringID = function() return line.sid end
    line.setupChildren = function() line.linked = true end
    line.hasChildren = function() return line.linked == true end
    dialogues[gd.stringID] = line
    effect("createDialogue " .. gd.stringID)
    return line
end
TownBuilder_getDialogue = function(gd) return dialogues[gd.stringID] end

-- ------------------------------------------------------------------ the native plugin's answer
TownBuilder_setAllow = function(allow, force)
    effect("setAllow " .. tostring(allow) .. " " .. tostring(force))
end
TownBuilder_setDismantle = function(allow)
    effect("setDismantle " .. tostring(allow))
end

-- ------------------------------------------------------------------ world
local world = {
    player = {
        getAllPlayerCharacters = function()
            local list = {}
            for _, c in ipairs(characters) do
                if c.faction == player then list[#list + 1] = c end
            end
            return list
        end,
        getFaction = function() return player end,
    },
    gamedata = container,
}
function world:getTimeStamp_inGameHours()
    return { getTotalDays = function() return mock.days end, getTotalHours = function() return mock.days * 24 end }
end
function world:showPlayerAMessage(text, queued)
    effect("message: " .. tostring(text))
end
function world:getCharacterUpdateList()
    local set = {}
    for _, c in ipairs(characters) do set[c] = true end
    return set
end
getGameWorld = function() return world end
getSharedKing = function() return { townList = townList } end

-- A preview (the ghost being placed) at x, z.
function mock.preview(x, z, name)
    return { name = name or "ghost", getName = function() return name or "ghost" end, getPosition = function() return pos(x, z) end,
        inTown = nil, collisionOK = true, charactersOK = true, floorOk = true, indoorsOK = true, slopeOK = true, nodesOk = true,
        blockedBuildings = false, validGround = true }
end

-- Run the per-frame hook for `seconds`, `step` seconds a frame.
function mock.run(seconds, step)
    step = step or 0.5
    local t = 0
    while t < seconds do
        mock.advance(step)
        mock.fire("MainBarGUI::_NV_update", {})
        t = t + step
    end
end

return mock
