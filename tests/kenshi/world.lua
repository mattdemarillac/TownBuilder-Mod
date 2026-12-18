-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The mock KenshiLua world the scenario (run.lua) and the unit tests (unit/*.lua) share: factions, towns, your people, MyGUI and
-- a saved settings file. Each test runs in its own luajit, so it gets a fresh world.
--     local w = require("world")(root)     -- package.path must already reach tests/kenshi/
--     w.load()                             -- run scripts/init/townbuilder.lua
-- w.mock is mock.lua; w.traders, w.nobles, w.bast, w.stack, w.you, w.engineer, w.walker are the scenario's objects.

return function(root, opts)
    opts = opts or {}
    package.path = root .. "/scripts/?.lua;" .. root .. "/scripts/?/init.lua;" .. package.path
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
    settings:write(opts.settings or "MENU_KEY=66\nBAILIFF=true\n")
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

    local w = { mock = mock, traders = traders, nobles = nobles, bast = bast, stack = stack, you = you, engineer = engineer,
        walker = walker, npcFaction = npcFaction, widget = widget, effect = effect, section = section }
    function w.load()
        dofile(root .. "/scripts/init/townbuilder.lua")
    end
    return w
end
