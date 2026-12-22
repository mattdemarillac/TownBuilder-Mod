-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Port internals (KenshiLua): the in-game settings window (KenshiLua MyGUI). F8 toggles it; each option button flips one option in config and saves it
-- to TownBuilder_settings.txt. The Meitou build has its own menu (Settings > Mods), see meitou/.

local config = require("townbuilder.shared.config")
local log = require("townbuilder.shared.log")
local hooks = require("townbuilder.infrastructure.hooks")
hooks.module("ports.menu")
local util = require("townbuilder.shared.util")
local texts = require("townbuilder.shared.texts")

---@type MyGUI.Window|nil
local window = nil
local buttons = {}
local requestedAt = nil   -- when the report button was clicked, until the native plugin has picked the request up

local function caption(option)
    return texts.t("menu.option", string.upper(texts.t("option." .. option.key)), texts.t(config[option.key] and "menu.on" or "menu.off"))
end

-- Sizes are fractions of the screen (like KenshiLua's own windows), so the text stays readable at any resolution
-- or UI scale. Buttons use the same skin as the KenshiLua hub. Returns the window, or nil if MyGUI could not make it; a button
-- MyGUI could not make is left out.
local function build()
    local rows = #config.MENU_OPTIONS + 1   -- options plus the report button
    local made = MyGUI.createWindowReal("Kenshi_WindowCX", 0.36, 0.25, 0.28, 0.06 + 0.075 * rows, "TownBuilder_Menu", "Window")
    if made == nil then
        log.dbg("menu: MyGUI could not create the window")
        return nil
    end
    made:setCaption(texts.t("menu.title"))
    made:on("eventWindowButtonPressed", function(sender, name)
        if name == "close" then
            made:setVisible(false)
        end
    end)
    local step = 0.9 / rows
    for index, option in ipairs(config.MENU_OPTIONS) do
        local button = made:createWidgetReal("Button", "Kenshi_Button2", 0.04, 0.02 + step * (index - 1), 0.92,
            step * 0.82, 0, "TownBuilder_Opt" .. index)
        if button == nil then
            log.dbg("menu: MyGUI could not create the button for " .. option.key)
        else
            button:setCaption(caption(option))
            button:on("eventMouseButtonClick", function()
                config[option.key] = not config[option.key]
                button:setCaption(caption(option))
                config.save()
                log.dbg("menu: " .. option.key .. " = " .. tostring(config[option.key]))
                log.settings("changed in the F8 menu")
            end)
            buttons[index] = button
        end
    end
    -- Report button: the native plugin watches for this request file, asks for confirmation, then sends the report.
    local report = made:createWidgetReal("Button", "Kenshi_Button2", 0.04, 0.02 + step * (rows - 1), 0.92,
        step * 0.82, 0, "TownBuilder_Report")
    if report == nil then
        log.dbg("menu: MyGUI could not create the report button")
        return made
    end
    report:setCaption(texts.t("menu.report"))
    report:on("eventMouseButtonClick", function()
        -- The native plugin watches for this file and shows the confirmation popup.
        local ok = pcall(function()
            local file = assert(io.open("TownBuilder_send.request", "w"))
            file:write("1")
            file:close()
        end)
        requestedAt = ok and util.now() or nil
        log.dbg("menu: report requested ok=" .. tostring(ok))
    end)
    return made
end

local function toggle()
    if window == nil then
        window = build()
        if window == nil then
            return
        end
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

hooks.on("InputHandler::keyDownEvent", function(self, keycode)
    onKey("keyDownEvent", keycode)
end)
hooks.on("MainBarGUI::pressedKey", function(self, keycode)
    onKey("pressedKey", keycode)
end)

-- The native plugin deletes the request file within a fraction of a second. If it is still there, the plugin is not
-- loaded: say so on screen, since otherwise the click would silently do nothing.
hooks.on("MainBarGUI::_NV_update", function(self)
    if requestedAt == nil or (util.now() - requestedAt) < 3 then
        return
    end
    requestedAt = nil
    local file = io.open("TownBuilder_send.request", "r")
    if file then
        file:close()
        os.remove("TownBuilder_send.request")
        log.notify(texts.t("menu.reportMissing"))
    end
end)

log.dbg("menu ready (F8)")
