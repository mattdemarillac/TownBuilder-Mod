-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- In-game settings window (KenshiLua MyGUI). F8 toggles it; each button flips one option in config and saves it
-- to TownBuilder_settings.txt. The Meitou build has its own menu (Settings > Mods), see meitou/.

local config = require("townbuilder.config")
local log = require("townbuilder.log")
local util = require("townbuilder.util")

local window, buttons = nil, {}

local function caption(option)
    return string.upper(option.label) .. ": " .. (config[option.key] and "ON" or "OFF")
end

-- Sizes are fractions of the screen (like KenshiLua's own windows), so the text stays readable at any resolution
-- or UI scale. Buttons use the same skin as the KenshiLua hub.
local function build()
    local rows = #config.MENU_OPTIONS
    window = MyGUI.createWindowReal("Kenshi_WindowCX", 0.36, 0.25, 0.28, 0.06 + 0.075 * rows, "TownBuilder_Menu", "Window")
    window:setCaption("TOWN BUILDER")
    window:on("eventWindowButtonPressed", function(sender, name)
        if name == "close" then
            window:setVisible(false)
        end
    end)
    local step = 0.9 / rows
    for index, option in ipairs(config.MENU_OPTIONS) do
        local button = window:createWidgetReal("Button", "Kenshi_Button2", 0.04, 0.02 + step * (index - 1), 0.92,
            step * 0.82, 0, "TownBuilder_Opt" .. index)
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

-- MainBarGUI::pressedKey only sees keys the game has bound (it never reported F8), so listen to the raw key event.
-- Both hooks may fire for one press: the debounce keeps it to one toggle.
local lastToggle = -100
local function onKey(source, keycode)
    log.traceFirst("key_" .. source, "hook: " .. source .. " keycode=" .. tostring(keycode), 8)
    if keycode == config.MENU_KEY and (util.now() - lastToggle) > 0.3 then
        lastToggle = util.now()
        toggle()
    end
end

log.on("InputHandler::keyDownEvent", function(self, keycode)
    onKey("keyDownEvent", keycode)
end)
log.on("MainBarGUI::pressedKey", function(self, keycode)
    onKey("pressedKey", keycode)
end)

log.dbg("menu ready (F8)")
