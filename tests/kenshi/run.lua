-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Runs TownBuilder's scripts against the mock KenshiLua world (mock.lua) through a fixed scenario, and prints every side
-- effect the game would see, one per line. Run it from an empty folder (the scripts write their settings and trace there):
--     cd "$(mktemp -d)" && luajit /path/to/tests/kenshi/run.lua /path/to/repo
-- tests/kenshi/check.sh does that and compares the output with tests/kenshi/expected.txt.

local root = assert(arg[1], "usage: run.lua <repo root>")
local here = arg[0]:match("^(.*)/[^/]*$") or "."
package.path = root .. "/scripts/?.lua;" .. root .. "/scripts/?/init.lua;" .. here .. "/?.lua;" .. package.path

local mock = require("mock")
local effect = mock.effect

local function section(name) effect("== " .. name) end

-- ------------------------------------------------------------------ the world
-- MyGUI as KenshiLua 0.3.14 gives it, recording what the menu does
local function widget(kind)
    local w = { kind = kind, visible = false }
    function w:setCaption(text) effect("menu " .. kind .. " caption: " .. tostring(text)) end
    function w:on(event, fn) self["on_" .. event] = fn end
    function w:setVisible(v) self.visible = v; effect("menu " .. kind .. " visible " .. tostring(v)) end
    function w:getVisible() return self.visible end
    function w:createWidgetReal(t) local child = widget(t); w.children = w.children or {}; w.children[#w.children + 1] = child; return child end
    w.createWidgetRealT = w.createWidgetReal
    function w:upLayerItem() effect("menu to front") end
    return w
end
MyGUI = {
    createWindowReal = function() mock.menu = widget("Window"); return mock.menu end,
    bringToFront = function() effect("menu to front") end,
}

-- the settings file the player saved: bailiff on
local settings = io.open("TownBuilder_settings.txt", "w")
settings:write("MENU_KEY=66\nBAILIFF=true\n")
settings:close()

-- factions and towns
-- (mock.lua keeps its faction() local; build the NPC factions the same way it builds the player's)
local function npcFaction(name)
    local proto = mock.factions.Nameless
    local f = {}
    for k, v in pairs(proto) do f[k] = v end
    f.name, f.player = name, false
    f.getName = function() return name end
    f.isThePlayer = function() return false end
    f.relations = {
        isEnemy = function(_, other) return f.enemies ~= nil and f.enemies[other.name] == true end,
        affectRelations = function(_, other, amount)
            effect("relations " .. name .. " with " .. tostring(other and other.name) .. " " .. tostring(amount))
        end,
        getFactionRelation = function() return 0 end,
    }
    f.warMgr = {
        activeCampaigns = {},
        myTowns = {},
        _createCampaignData = proto.warMgr._createCampaignData,
        triggerCampaign = function(self, town, data, home)
            local default = { name = "Greenlander", stringID = "race-greenlander" }
            local template = { stringID = mock.bailiffSquad, name = "TB Bailiff retinue" }
            local race = mock.fire("Faction::chooseARace", f, { name = "captain" }, template, default) or default
            local campaign = { uniqueID = 7000 + #self.activeCampaigns, currentPhase = 0, timeWithNoEnemies = 0 }
            self.activeCampaigns[#self.activeCampaigns + 1] = campaign
            mock.campaign = campaign
            effect("triggerCampaign " .. name .. " at " .. town:getName() .. " data " .. tostring(data.stringID)
                .. " home " .. tostring(home and home:getName()) .. " race " .. tostring(race.name))
            return campaign
        end,
    }
    mock.factions[name] = f
    return f
end

local traders = npcFaction("Traders Guild")
local nobles = npcFaction("United Cities")
local bast = mock.town("Bast", traders, 1000, 1000, 875)
local stack = mock.town("Stack", nobles, 20000, 20000, 1500)
traders.warMgr.myTowns = { bast, stack }
local you = mock.player

-- your people: a builder near Bast, and someone else
local engineer = mock.character("Ada", you, 1100, 1050, { jobs = { 125 } })
local walker = mock.character("Bo", you, 950, 980, { jobs = { 3 } })
-- people in Bast: three Hivers and one Greenlander; a dog; an enemy
mock.character("Hiver A", traders, 1010, 990, { race = "Hiver" })
mock.character("Hiver B", traders, 1020, 990, { race = "Hiver" })
mock.character("Hiver C", traders, 1030, 990, { race = "Hiver" })
mock.character("Green D", traders, 1040, 990, { race = "Greenlander" })
mock.character("Dog", traders, 1050, 990, { animal = true })

-- ------------------------------------------------------------------ load the mod
section("load")
dofile(root .. "/scripts/init/townbuilder.lua")
mock.run(1)

-- ------------------------------------------------------------------ placing: notices and the click question
section("placing in Bast")
local ghost = mock.preview(1010, 1010, "Shack")
for _ = 1, 8 do
    mock.fire("PreviewBuilding::_NV_placementVerification", ghost, false)
    mock.advance(0.1)
    mock.fire("MainBarGUI::_NV_update", {})
end
mock.advance(3.5)
mock.fire("PreviewBuilding::_NV_placementVerification", ghost, false)
mock.fire("MainBarGUI::_NV_update", {})

section("click question")
mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false)

-- ------------------------------------------------------------------ the forced placement and the outpost fix
section("forced placement")
mock.fire("TownBuilder_ForcedPlacement", ghost)
mock.fire("TownBuilder_PlacementRefused", ghost)
mock.fire("PreviewBuilding::_NV_placeFinalPreviewBuilding", ghost)
mock.fire("BuildModeWindow::confirm", {}, {})
mock.advance(0.5)
local outpost = mock.town("Your Outpost", you, 1010, 1010, 400, { outpost = true })
mock.fire("Town::_CONSTRUCTOR", outpost, { getName = function() return "Your Outpost" end }, nil)
local shack = mock.building("Shack", "shack-record", you, outpost, 1010, 1010)
mock.fire("Building::_NV_setFaction", shack, you, nil)
mock.fire("Building::_NV_onBuildingLoaded", shack)
-- a building of a real town streaming in at the same moment, far away: never taken for ours
local far = mock.building("Tower", "tower-record", nobles, stack, 20000, 20000)
mock.fire("Building::_NV_onBuildingLoaded", far)
mock.run(3)
-- the builder checks run 10 s and 60 s later
mock.run(62, 2)

-- ------------------------------------------------------------------ the bailiff
section("bailiff: your Well in Bast")
local well = mock.building("Well", "1921-gamedata.base", you, bast, 990, 1000)
mock.fire("Building::_NV_onBuildingLoaded", well)
mock.bailiffSquad = require("townbuilder.domain.events.bailiff").squad
section("bailiff: day 4 noon (not a visit day)")
mock.days = 4.52
mock.run(4, 2)
section("bailiff: day 5 noon")
mock.days = 5.52
mock.run(4, 2)
section("bailiff: he arrives and announces")
local def = require("townbuilder.domain.events.bailiff")
local announced
for sid, tag in pairs(def.tracks) do
    if tag == "announced" then announced = sid end
end
mock.campaign.currentPhase = 1
mock.fire("Dialogue::_doActions", {}, { getStringID = function() return announced end })
mock.run(4, 2)
section("bailiff: the game sends him home; he waits his 120 s, then leaves")
for _ = 1, 70 do
    mock.campaign.currentPhase = 2
    mock.run(2, 2)
end
section("bailiff: day 10, nobody near")
engineer.x, engineer.z, walker.x, walker.z = 50000, 50000, 50000, 50000
traders.warMgr.activeCampaigns = {}
mock.days = 10.52
mock.run(4, 2)
mock.days = 10.66
mock.run(4, 2)

-- ------------------------------------------------------------------ settings and the menu
section("setting changed by the host")
mock.fire("TownBuilder_SettingChanged", "CLICK_PLACEMENT", false)
mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false)
section("F8 menu")
mock.fire("InputHandler::keyDownEvent", nil, 66)
if mock.menu and mock.menu.children and mock.menu.children[1] then
    mock.menu.children[1].on_eventMouseButtonClick()
end
mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false)
mock.advance(1)
mock.fire("InputHandler::keyDownEvent", nil, 66)

local saved = io.open("TownBuilder_settings.txt", "r")
effect("settings file: " .. saved:read("*a"):gsub("\n", " "))
saved:close()

for _, line in ipairs(mock.effects) do mock.print(line) end
