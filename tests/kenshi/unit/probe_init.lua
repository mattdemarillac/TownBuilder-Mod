-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- scripts/init/townbuilder.lua: a domain module or a port that fails is reported, and the rest still loads.
local root = assert(arg[1]); package.path = (arg[0]:match("^(.*)/unit/[^/]*$")) .. "/?.lua;" .. package.path
local t = require("t")
local w = require("world")(root)

package.preload["townbuilder.application.notices"] = function() error("notices broke") end
package.preload["townbuilder.ports.for_holding_events"] = function()
    return { install = function() error("holding broke") end }
end
w.load()

t.ok(t.traced("==== TownBuilder start ===="), "the session is marked in the trace")
t.ok(t.traced("FAILED to load module 'notices': ") and t.traced("notices broke"), "a domain module that fails is reported")
t.ok(t.traced("FAILED to install port 'for_holding_events': ") and t.traced("holding broke"), "a port that fails is reported")
t.ok(package.loaded["townbuilder.application.placement"] ~= nil, "the module before it loaded")
t.ok(package.loaded["townbuilder.application.probe"] ~= nil, "the modules after it loaded")
t.ok(package.loaded["townbuilder.ports.for_changing_settings"] ~= nil, "the ports after it installed")
t.ok(not t.traced("FAILED to load module 'placement'"), "only the broken module is reported")
t.ok(t.traced(":00 loaded\n"), "loading finishes")

t.done()
