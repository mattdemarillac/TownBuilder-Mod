-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- ports/internal/describe.lua: positions and one-line summaries of towns, previews and buildings; a missing member is "?",
-- never an error.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)

local describe = require("townbuilder.ports.internal.describe")

-- a table whose every read raises
local broken = setmetatable({}, { __index = function() error("gone") end })

-- posOf
local p = describe.posOf(w.bast)
t.ok(p and type(p.x) == "number" and type(p.z) == "number", "posOf: a town's position")
t.eq(describe.posOf({}), nil, "posOf: no getPosition")
t.eq(describe.posOf({ getPosition = function() return { x = "a", z = 1 } end }), nil, "posOf: not numbers")

-- nameOfTown
t.eq(describe.nameOfTown(w.bast), w.bast:getName(), "nameOfTown")
t.eq(describe.nameOfTown(nil), nil, "nameOfTown: nil town")

-- flags
local flags = describe.flags({ inTown = {}, collisionOK = true, validGround = false })
t.ok(flags:find("inTown=true coll=true", 1, true) and flags:find("ground=false", 1, true), "flags: " .. flags)
t.eq(describe.flags(broken), "flags-error", "flags: an unreadable preview")

-- townInfo
t.eq(describe.townInfo(nil), "nil", "townInfo: nil")
local info = describe.townInfo(w.bast)
t.ok(info:find("name=" .. w.bast:getName(), 1, true) and info:find("outpost=false", 1, true), "townInfo: " .. info)
t.eq(describe.townInfo(broken), "name=? outpost=? playerBldgs=? level=? radius=?", "townInfo: every probe fails")

-- townNames
local building = {
    getTown = function() return w.bast end,
    getTownHandle = function() return "h1" end,
    visible = true,
}
local names = describe.townNames(building)
t.ok(names:find("getTown=" .. w.bast:getName(), 1, true), "townNames: getTown " .. names)
t.ok(names:find("getRealTown=?", 1, true), "townNames: a missing method is ?")
t.ok(names:find("townHandle=h1", 1, true) and names:find("visible=true", 1, true), "townNames: handle and fields")
names = describe.townNames(broken)
t.ok(names:find("townHandle=?", 1, true) and names:find("destroyed=?", 1, true), "townNames: unreadable " .. names)

-- buildInfo
t.eq(describe.buildInfo({}), "buildState=?", "buildInfo: no getBuildState")
t.eq(describe.buildInfo({ getBuildState = function() return nil end }), "buildState=?", "buildInfo: no build state")

local state = {
    isComplete = false, constructionProgress = 0.5,
    mats = {
        -- named by getName
        { mat = { getName = function() return "Iron" end }, amountOfMaterials = 2, buildMatsTotal = 5,
            getNumRemaining = function() return 3 end },
        -- named by its name field, no remaining count
        { mat = { name = "Stone" }, amountOfMaterials = 1, buildMatsTotal = 1 },
        -- no name at all
        { mat = nil, amountOfMaterials = 0, buildMatsTotal = 2 },
    },
    materialsEmpty = function() return false end,
}
local bi = describe.buildInfo({ getBuildState = function() return state end, designation = "DES" })
t.ok(bi:find("isComplete=false", 1, true) and bi:find("constructionProgress=0.5", 1, true), "buildInfo: fields " .. bi)
t.ok(bi:find("materialsEmpty=false", 1, true), "buildInfo: materialsEmpty")
t.ok(bi:find("mats=[Iron 2/5 (left 3); Stone 1/1 (left ?); ? 0/2 (left ?)]", 1, true), "buildInfo: materials " .. bi)
t.ok(bi:find("designation=DES", 1, true), "buildInfo: designation")

local brokenState = setmetatable({}, { __index = function() error("gone") end })
bi = describe.buildInfo(setmetatable({ getBuildState = function() return brokenState end },
    { __index = function() error("gone") end }))
t.ok(bi:find("isComplete=?", 1, true) and bi:find("materialsEmpty=?", 1, true) and bi:find("mats=[?]", 1, true)
    and bi:find("designation=?", 1, true), "buildInfo: every probe fails " .. bi)

t.done()
