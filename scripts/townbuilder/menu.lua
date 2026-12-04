-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- In-game settings window (KenshiLua MyGUI). F8 toggles it; each button flips one option in config and saves it
-- to TownBuilder_settings.txt. The Meitou build has its own menu (Settings > Mods), see meitou/.

local config = require("townbuilder.config")
local log = require("townbuilder.log")

local window, buttons = nil, {}

local function caption(option)
    return option.label .. ": " .. (config[option.key] and "ON" or "OFF")
end

local function build()
    local width, height = 340, 60 + 36 * #config.MENU_OPTIONS
    local viewW, viewH = MyGUI.getViewSize()
    window = MyGUI.createWindow("Kenshi_WindowCX", math.floor((viewW - width) / 2), math.floor((viewH - height) / 2),
        width, height, "TownBuilder_Menu", "Window")
    window:setCaption("Town Builder")
    window:on("eventWindowButtonPressed", function(sender, name)
        if name == "close" then
            window:setVisible(false)
        end
    end)
    for index, option in ipairs(config.MENU_OPTIONS) do
        local button = window:createWidget("Button", "Kenshi_Button1", 20, 10 + 36 * (index - 1), width - 60, 30, 0,
            "TownBuilder_Opt" .. index)
        button:setCaption(caption(option))
        button:on("eventMouseButtonClick", function()
            config[option.key] = not config[option.key]
            button:setCaption(caption(option))
            config.save()
            log.dbg("menu: " .. option.key .. " = " .. tostring(config[option.key]))
        end)
        buttons[index] = button
    end
end

local function toggle()
    if window == nil then
        build()
        window:setVisible(true)
    else
        window:setVisible(not window:getVisible())
    end
    if window:getVisible() then
        MyGUI.bringToFront(window)
    end
end

log.on("MainBarGUI::pressedKey", function(self, keycode)
    log.traceFirst("key", "hook: pressedKey keycode=" .. tostring(keycode), 5)
    if keycode == config.MENU_KEY then
        toggle()
    end
end)

log.dbg("menu ready (F8)")
