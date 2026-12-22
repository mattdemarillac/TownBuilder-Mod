-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- food.lua and for_feeding.lua where the game offers the food-run rule (TownBuilder_setFoodTowns: the native plugin, MeitouClient): every
-- five seconds the towns you build in are handed over (as the game's town objects); FOOD_RUNS off hands over none; a change is logged once.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)
local mock = w.mock

local calls = {}
TownBuilder_setFoodTowns = function(...) calls[#calls + 1] = { ... } end
w.load()

local config = require("townbuilder.shared.config")
local world = require("townbuilder.ports.for_reading_the_world")
local towns = require("townbuilder.infrastructure.towns")
local feeding = require("townbuilder.ports.for_feeding")
t.eq(type(feeding.setFoodTowns), "function", "the port offers setFoodTowns where the game does")

-- the towns you build in, and the game's town objects behind them (Gone has none any more)
local bast, stack = { name = "Bast" }, { name = "Stack" }
local playerTowns = { { id = "Bast" }, { id = "Stack" }, { id = "Gone" } }
world.playerTowns = function() return playerTowns end
towns.townObject = function(id)
    if id == "Bast" then return bast end
    if id == "Stack" then return stack end
    return nil
end

local function tick()
    mock.fire("MainBarGUI::_NV_update", {})
end
local function count(text)
    local f = io.open("TownBuilder_trace.log", "r")
    local all = f:read("*a")
    f:close()
    local _, n = all:gsub(text:gsub("%p", "%%%0"), "")
    return n
end

calls = {}
mock.advance(5)
tick()
t.eq(#calls, 1, "the towns are handed over")
t.eq(#calls[1], 2, "only towns the game still has")
t.ok(calls[1][1] == bast and calls[1][2] == stack, "as the game's town objects")
t.eq(count("food runs allowed in towns: Bast,Stack,Gone"), 1, "the list is logged")

-- within five seconds: not again
mock.advance(1)
tick()
t.eq(#calls, 1, "at most every five seconds")

-- the same towns again: handed over, not logged again
mock.advance(5)
tick()
t.eq(#calls, 2, "handed over again after five seconds")
t.eq(count("food runs allowed in towns: Bast,Stack,Gone"), 1, "an unchanged list is not logged again")

-- the town list cannot be read: none
world.playerTowns = function() error("no towns") end
mock.advance(5)
tick()
t.eq(#calls[3], 0, "an unreadable town list hands over no towns")
t.eq(count("food runs allowed in towns: none"), 1, "and logs none")

-- an answer that is not a list: none
world.playerTowns = function() return "nonsense" end
mock.advance(5)
tick()
t.eq(#calls[4], 0, "a town list that is not a table hands over no towns")

-- FOOD_RUNS off: none, even with towns
world.playerTowns = function() return playerTowns end
mock.advance(5)
tick()
t.eq(count("food runs allowed in towns: Bast,Stack,Gone"), 2, "towns again: the change is logged")
config.FOOD_RUNS = false
mock.advance(5)
tick()
t.eq(#calls[6], 0, "FOOD_RUNS off hands over no towns")
t.eq(count("food runs allowed in towns: none"), 2, "the change back to none is logged")
config.FOOD_RUNS = true

-- neither the native plugin nor MeitouClient (no TownBuilder_setFoodTowns): the port is empty and the use case registers nothing
TownBuilder_setFoodTowns = nil
package.loaded["townbuilder.ports.for_feeding"] = nil
package.loaded["townbuilder.application.food"] = nil
t.eq(require("townbuilder.ports.for_feeding").setFoodTowns, nil, "no game function: no port function")
local before = mock.handlerCount("MainBarGUI::_NV_update")
t.eq(next(require("townbuilder.application.food")), nil, "food loads as an empty module")
t.eq(mock.handlerCount("MainBarGUI::_NV_update"), before - 1, "and its earlier tick handler is removed, no new one added")

t.done()
