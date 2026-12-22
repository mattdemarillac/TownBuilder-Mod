-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Placing: the placement rules (application/placement.lua) as the native plugin asks them (internal/placement.lua), with and without
-- the towns around the spot; the refusal report; and the on-screen notices (application/notices.lua).
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock
w.load()
local config = require("townbuilder.shared.config")

local function messages(from)
    local list = {}
    for i = from, #mock.effects do
        local text = mock.effects[i]:match("^message: (.*)$")
        if text then list[#list + 1] = text end
    end
    return list
end

-- ------------------------------------------------------------------ the "placement" question
local ghost = mock.preview(1010, 1010, "Shack")
local function allow(towns)
    townbuilder = { townsAt = function() return towns end }
    local from = #mock.effects + 1
    mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false)
    return mock.effects[from]
end
config.CLICK_PLACEMENT, config.FORCE_PLACEMENT = true, true
t.eq(allow(nil), "setAllow true true", "no town list (the plugin knows it is a town): the settings answer")
t.eq(allow({ { name = "Bast" } }), "setAllow true true", "someone else's town around: the settings answer")
t.eq(allow({ { name = "Mine", playerOwned = true }, { name = "Nest", nest = true } }), "setAllow false false",
    "only your own towns and nests around: nothing to lift")
t.eq(allow({}), "setAllow false false", "no town around: nothing to lift")
t.eq(allow({ { name = "Mine", playerOwned = true }, { name = "Bast" } }), "setAllow true true",
    "a foreign town among your own: the settings answer")
config.FORCE_PLACEMENT = false
t.eq(allow({ { name = "Bast" } }), "setAllow true false", "force off: allowed but not forced")
-- refused on the collision flag alone (a campfire inside a town): placed even with force off
townbuilder = { townsAt = function() return { { name = "Bast" } } end }
local first = #mock.effects + 1
mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false, true)
t.eq(mock.effects[first], "setAllow true true", "collision only: forced past the game's final check")

-- ------------------------------------------------------------------ the "dismantle" question
local function dismantle(building)
    local at = #mock.effects + 1
    mock.fire("TownBuilder_DismantleCandidate", building)
    return mock.effects[at]
end
local function building(isPlayer)
    return { getFaction = function() return { isThePlayer = function() return isPlayer end } end }
end
t.eq(dismantle(building(true)), "setDismantle true", "a building of yours the game will not let go: it may be dismantled")
t.eq(dismantle(building(false)), "setDismantle false", "someone else's: no")
t.eq(dismantle({ getFaction = function() error("gone") end }), "setDismantle false", "a building that cannot be read: no")
local setDismantle = TownBuilder_setDismantle
TownBuilder_setDismantle = nil
t.eq(dismantle(building(true)), nil, "MeitouClient (no TownBuilder_setDismantle): not answered")
TownBuilder_setDismantle = setDismantle
-- townsAt that fails or returns something else: as if there were no list
townbuilder = { townsAt = function() error("not now") end }
local from = #mock.effects + 1
mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false)
t.eq(mock.effects[from], "setAllow true false", "a failing townsAt: no list, so the settings answer")
townbuilder = { townsAt = function() return "nope" end }
from = #mock.effects + 1
mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false)
t.eq(mock.effects[from], "setAllow true false", "a townsAt that is not a list: no list")
-- the game's own menu switches click placement off
mock.fire("TownBuilder_SettingChanged", "CLICK_PLACEMENT", false)
t.ok(t.traced("settings (CLICK_PLACEMENT changed in the game's menu): CLICK_PLACEMENT=false"), "a change in the game's menu is logged")
t.eq(allow({ { name = "Bast" } }), "setAllow false false", "the game's menu switched click placement off")
mock.fire("TownBuilder_SettingChanged", "CLICK_PLACEMENT", 1)
t.eq(config.CLICK_PLACEMENT, true, "a truthy setting value is stored as true")

-- ------------------------------------------------------------------ the "join" question
local joined = {}
TownBuilder_setJoin = function(v) joined[#joined + 1] = tostring(v) end
local function join(towns)
    townbuilder = { townsAt = function() return towns end }
    mock.fire("TownBuilder_JoinCandidate", "shack-record", 1010, 1010)
    return joined[#joined]
end
config.FIX_OUTPOST = true
t.eq(join({ { name = "Bast" } }), "true", "a site inside someone else's town joins it")
t.eq(join({ { name = "Mine", playerOwned = true } }), "false", "a site in your own town does not")
t.eq(join(nil), "true", "no list: joins")
config.FIX_OUTPOST = false
t.eq(join({ { name = "Bast" } }), "false", "the outpost fix switched off: no join")
config.FIX_OUTPOST = true
TownBuilder_setJoin = nil
mock.fire("TownBuilder_JoinCandidate", "shack-record", 1010, 1010)
t.eq(#joined, 4, "without TownBuilder_setJoin (the original game) nothing is answered")
townbuilder = nil

-- without the native plugin's answer function, a candidate changes nothing
local savedAllow = TownBuilder_setAllow
TownBuilder_setAllow = nil
from = #mock.effects + 1
mock.fire("TownBuilder_PlacementCandidate", ghost, true, true, false)
t.eq(#mock.effects, from - 1, "no TownBuilder_setAllow: no answer")
TownBuilder_setAllow = savedAllow

-- ------------------------------------------------------------------ the refusal report
local broken = mock.preview(1010, 1010, "Shack")
broken.getName = function() error("freed") end
mock.fire("TownBuilder_PlacementRefused", broken)
t.ok(t.traced("refused: inTown=false"), "a refusal is traced with the preview's flags")
t.ok(t.traced("building=? town=Bast"), "a name that can't be read is '?'; the town around is named")
t.ok(t.traced("owner=Traders Guild relation=0 radius=875 yourBuildingsHere=false"), "with its owner, relation and radius")
mock.fire("TownBuilder_PlacementRefused", mock.preview(60000, 60000, "Hut"))
t.ok(t.traced("building=Hut town=none"), "a refusal in the open says town=none")
-- the town lookup itself fails: reported as in the open
local nearest = mock.townList.getNearestWithinItsRadius
mock.townList.getNearestWithinItsRadius = function() error("no towns") end
mock.fire("TownBuilder_PlacementRefused", mock.preview(1010, 1010, "Barn"))
mock.townList.getNearestWithinItsRadius = nearest
t.ok(t.traced("building=Barn town=none"), "a town lookup that fails says town=none")

-- ------------------------------------------------------------------ notices
local function hover(x, z, name)
    mock.fire("PreviewBuilding::_NV_placementVerification", mock.preview(x, z, name), false)
    mock.fire("MainBarGUI::_NV_update", {})
end
config.SHOW_TOWN_NOTICE, config.CLICK_PLACEMENT = true, true
mock.advance(20) -- out of build mode long enough that the tip shows again
from = #mock.effects + 1
hover(1010, 1010)
t.eq(table.concat(messages(from), "|"), "Town Builder: click to place a building inside a town", "the tip comes first, alone")
for _ = 1, 8 do mock.advance(0.5); hover(1010, 1010) end
t.eq(table.concat(messages(from), "|"), "Town Builder: click to place a building inside a town|"
    .. "Town Builder: you are in Bast - click to place here", "then, after 3 s, the town notice")
-- out of the town (still placing): the town is forgotten, so coming back says it again
from = #mock.effects + 1
mock.advance(0.5); hover(60000, 60000)
for _ = 1, 8 do mock.advance(0.5); hover(1010, 1010) end
t.eq(table.concat(messages(from), "|"), "Town Builder: you are in Bast - click to place here",
    "leaving the town and coming back says it again (no tip: same session)")
-- the notice switched off: nothing at all, even after leaving build mode
config.SHOW_TOWN_NOTICE = false
mock.advance(20)
from = #mock.effects + 1
for _ = 1, 10 do mock.advance(0.5); hover(1010, 1010) end
t.eq(#messages(from), 0, "notices off: no tip and no town notice")
-- click placement off: the tips would be wrong, so none
config.SHOW_TOWN_NOTICE, config.CLICK_PLACEMENT = true, false
from = #mock.effects + 1
for _ = 1, 10 do mock.advance(0.5); hover(1010, 1010) end
t.eq(#messages(from), 0, "click placement off: no tips")

t.done()
