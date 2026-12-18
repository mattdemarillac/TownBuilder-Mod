-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Runs TownBuilder's scripts against the mock KenshiLua world (mock.lua) through a fixed scenario, and prints every side
-- effect the game would see, one per line. Run it from an empty folder (the scripts write their settings and trace there):
--     cd "$(mktemp -d)" && luajit /path/to/tests/kenshi/run.lua /path/to/repo
-- tests/kenshi/check.sh does that and compares the output with tests/kenshi/expected.txt.

local root = assert(arg[1], "usage: run.lua <repo root>")
local here = arg[0]:match("^(.*)/[^/]*$") or "."
package.path = root .. "/scripts/?.lua;" .. root .. "/scripts/?/init.lua;" .. here .. "/?.lua;" .. package.path

local w = require("world")(root)
local mock, effect, section = w.mock, w.effect, w.section
local traders, nobles, bast, stack, you, engineer, walker = w.traders, w.nobles, w.bast, w.stack, w.you, w.engineer, w.walker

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
