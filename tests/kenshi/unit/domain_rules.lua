-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- The pure rules in domain/: no game world, no ports, only facts in and answers out.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
package.path = root .. "/scripts/?.lua;" .. package.path
local t = require("t")
local placement = require("townbuilder.domain.placement")
local visits = require("townbuilder.domain.visits")

-- ------------------------------------------------------------------ placement
local foreign = { name = "Bast", playerOwned = false, nest = false }
local nest = { name = "Nest", playerOwned = false, nest = true }
local mine = { name = "Home", playerOwned = true, nest = false }
local on = { CLICK_PLACEMENT = true, FORCE_PLACEMENT = false, FIX_OUTPOST = true }
local off = { CLICK_PLACEMENT = false, FORCE_PLACEMENT = true, FIX_OUTPOST = false }

t.ok(placement.foreignAround(nil), "no list: the game only asks inside such a town")
t.ok(placement.foreignAround({ nest, foreign }), "a foreign town among others")
t.ok(not placement.foreignAround({ nest, mine }), "nests and your own towns only: nothing to lift")
t.ok(not placement.foreignAround({}), "no towns: nothing to lift")
local allow, force = placement.place({ foreign }, on)
t.ok(allow == true and force == false, "placement in a foreign town follows the settings")
allow, force = placement.place({ foreign }, off)
t.ok(allow == false and force == true, "...both of them")
allow, force = placement.place({ mine }, on)
t.ok(allow == false and force == false, "placement among your own towns: never lifted")
allow, force = placement.place({ foreign }, on, { collisionOnly = true })
t.ok(allow == true and force == true, "refused on collision alone: forced even with FORCE_PLACEMENT off")
allow, force = placement.place({ foreign }, on, { collisionOnly = false })
t.ok(allow == true and force == false, "...not otherwise")
t.eq(placement.dismantle({ yours = true }), true, "your building may be dismantled")
t.eq(placement.dismantle({ yours = false }), false, "...not someone else's")
t.eq(placement.dismantle(nil), false, "...nor with nothing known")
t.eq(placement.join({ foreign }, on), true, "join a foreign town")
t.eq(placement.join({ foreign }, off), false, "...not with FIX_OUTPOST off")
t.eq(placement.join({ nest }, on), false, "...never a nest")

-- ------------------------------------------------------------------ visits
local def = { requires = { ids = { "well" }, names = { "Well" } }, range = 1000 }
local bast = { name = "Bast", x = 0, z = 0, radius = 500, factionId = 1, factionIsPlayer = false, buildings = { well = true } }
local stack = { name = "Stack", x = 5000, z = 0, radius = 500, factionId = 2, factionIsPlayer = false, buildings = { Well = true } }
local yours = { name = "Home", x = 0, z = 5000, radius = 500, factionId = 0, factionIsPlayer = true, buildings = { well = true } }
local bare = { name = "Bare", x = -5000, z = 0, radius = 500, factionId = 3, factionIsPlayer = false, buildings = {} }

t.ok(visits.foreign(bast) and not visits.foreign(yours), "another faction's town is foreign; yours is not")
t.ok(not visits.foreign({ factionIsPlayer = false }), "a town with no faction is not")
t.ok(visits.hasRequired(def, bast) and visits.hasRequired(def, stack), "a required building by record id, or by name")
t.ok(not visits.hasRequired(def, bare), "none of them: no")
t.ok(visits.hasRequired({}, bare), "an event that requires nothing")
t.ok(not visits.hasRequired(def, { name = "x" }), "a town with no building list")

local nearBast = { { x = 100, z = 0 }, { x = 200, z = 0 } }
local nearStack = { { x = 5100, z = 0 }, { x = 5050, z = 0 }, { x = 4900, z = 0 } }
t.ok(visits.nearPlayer(bast, nearBast, 1000) and not visits.nearPlayer(stack, nearBast, 1000), "near: within range")
t.ok(not visits.nearPlayer({ name = "?" }, nearBast, 1000), "a town without a position is never near")
local count, closest = visits.playersInTown(bast, nearBast)
t.ok(count == 2 and closest == 100, "two of yours in Bast, the closest 100 away")
count = visits.playersInTown({ x = 0, z = 0 }, { { x = 2700, z = 0 } })
t.eq(count, 1, "a town with no radius counts as 2500 (+300)")

t.eq(visits.pick(def, { bast, stack, yours, bare }, nearBast), bast, "pick: the foreign town with a well where you are")
local everywhere = {}
for _, p in ipairs(nearBast) do everywhere[#everywhere + 1] = p end
for _, p in ipairs(nearStack) do everywhere[#everywhere + 1] = p end
t.eq(visits.pick(def, { bast, stack }, everywhere), stack, "pick: the town with the most of your characters")
t.eq(visits.pick(def, { bast, stack }, { { x = 2400, z = 0 }, { x = 2700, z = 0 } }), nil, "pick: none near")
local tie = { { x = 600, z = 0 }, { x = 4500, z = 0 } }
t.eq(visits.pick({ range = 1000 }, { bast, stack }, tie), stack, "a tie: the closest")
local broken = setmetatable({}, { __index = function() error("freed") end })
t.eq(visits.pick(def, { broken, bast }, nearBast), bast, "a town whose facts can't be read is passed over")

t.done()
