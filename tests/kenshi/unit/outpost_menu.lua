-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The F8 menu (internal/menu.lua): both key hooks with their debounce, the close button, an option button, and the report button
-- with and without the native plugin picking the request up.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock
w.load()
local config = require("townbuilder.shared.config")

local function exists(name)
    local f = io.open(name, "r")
    if f then f:close() end
    return f ~= nil
end

-- the game-bound key hook opens it too; the raw key event for the same press does not toggle it twice
mock.advance(1)
mock.fire("MainBarGUI::pressedKey", nil, 66)
mock.fire("InputHandler::keyDownEvent", nil, 66)
local menu = mock.menu
t.ok(menu ~= nil, "F8 through MainBarGUI::pressedKey builds the menu")
t.eq(menu:getVisible(), true, "and shows it, once for both hooks")
t.ok(t.effect(mock, "menu Window caption: TOWN BUILDER"), "with its title")
t.eq(#menu.children, #config.MENU_OPTIONS + 1, "a button per option plus the report button")
-- another key: nothing
mock.advance(1)
mock.fire("InputHandler::keyDownEvent", nil, 30)
t.eq(menu:getVisible(), true, "another key leaves it alone")

-- the window's close button hides it; another button of the frame does not
menu.on_eventWindowButtonPressed(menu, "minimize")
t.eq(menu:getVisible(), true, "a frame button other than close does nothing")
menu.on_eventWindowButtonPressed(menu, "close")
t.eq(menu:getVisible(), false, "close hides the menu")
mock.advance(1)
mock.fire("InputHandler::keyDownEvent", nil, 66)
t.eq(menu:getVisible(), true, "F8 shows it again (the same window)")
t.eq(mock.menu, menu, "no second window is built")

-- an option button flips its option and saves it
local before = config.FORCE_PLACEMENT
menu.children[2].on_eventMouseButtonClick()
t.eq(config.FORCE_PLACEMENT, not before, "the FORCE_PLACEMENT button flips it")
local f = io.open("TownBuilder_settings.txt", "r")
local saved = f:read("*a")
f:close()
t.ok(saved:find("FORCE_PLACEMENT=" .. tostring(not before), 1, true) ~= nil, "and saves it")
t.ok(t.traced("settings (changed in the F8 menu): CLICK_PLACEMENT=") and t.traced("FORCE_PLACEMENT=" .. tostring(not before)),
    "and the trace writes down every setting")

-- the report button: the request file is written; the plugin is not running, so after 3 s it is removed and the player told
local report = menu.children[#menu.children]
report.on_eventMouseButtonClick()
t.ok(exists("TownBuilder_send.request"), "the report button writes the request file")
local from = #mock.effects + 1
mock.run(2)
t.ok(not t.effect(mock, "report plugin is not running", from), "within 3 s nothing is said")
mock.run(2)
t.ok(t.effect(mock, "message: Town Builder: the report plugin is not running", from), "after 3 s: the plugin is missing")
t.ok(not exists("TownBuilder_send.request"), "and the stale request is removed")
from = #mock.effects + 1
mock.run(5)
t.ok(not t.effect(mock, "report plugin", from), "said only once")

-- the plugin picked it up (deleted the file): nothing said
report.on_eventMouseButtonClick()
os.remove("TownBuilder_send.request")
from = #mock.effects + 1
mock.run(5)
t.ok(not t.effect(mock, "report plugin", from), "the plugin took the request: nothing said")

t.done()
