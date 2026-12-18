-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The F8 menu when MyGUI can't make a widget (KenshiLua's createWindowReal and createWidgetReal may return nil): no window,
-- nothing shown and no error, and F8 tries again; a button it can't make is left out, the rest of the menu works.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock
w.load()
local config = require("townbuilder.domain.config")

local makeWindow = MyGUI.createWindowReal
MyGUI.createWindowReal = function() return nil end
mock.advance(1)
mock.fire("InputHandler::keyDownEvent", nil, 66)
t.ok(t.traced("menu: MyGUI could not create the window"), "no window: logged")
t.ok(not t.traced("ERROR"), "and no error")
t.ok(not t.effect(mock, "menu to front"), "nothing is shown")

-- the next F8 tries again; this time the window comes, but MyGUI fails the first option's button and the report button
local made = 0
MyGUI.createWindowReal = function(...)
    local window = makeWindow(...)
    local createChild = window.createWidgetReal
    window.createWidgetReal = function(self, kind, skin, x, y, wd, h, align, name)
        made = made + 1
        if name == "TownBuilder_Opt1" or name == "TownBuilder_Report" then
            return nil
        end
        return createChild(self, kind, skin, x, y, wd, h, align, name)
    end
    return window
end
mock.advance(1)
mock.fire("InputHandler::keyDownEvent", nil, 66)
t.eq(mock.menu:getVisible(), true, "F8 again: the window is made and shown")
t.ok(t.traced("menu: MyGUI could not create the button for " .. config.MENU_OPTIONS[1].key), "the missing option button is logged")
t.ok(t.traced("menu: MyGUI could not create the report button"), "and the missing report button")
t.eq(#mock.menu.children, #config.MENU_OPTIONS - 1, "the other option buttons are there")
t.eq(made, #config.MENU_OPTIONS + 1, "every button was asked for")

-- an option button that was made still works
local key = config.MENU_OPTIONS[2].key
local before = config[key]
mock.menu.children[1].on_eventMouseButtonClick()
t.eq(config[key], not before, "the second option's button flips its setting")
t.ok(not t.traced("ERROR"), "no error anywhere")

t.done()
