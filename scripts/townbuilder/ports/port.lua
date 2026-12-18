-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- How a port is made. A port is a contract the domain owns: the functions it names, each answered by the adapter of the running game
-- (adapter.lua). Lua has no interfaces, so a port is a table of those functions, each calling the adapter's function of the same name.
-- A required function the adapter lacks is an error when called; an optional one is simply absent (nil) on a game that cannot do it,
-- and the domain checks before using it.

local port = {}

function port.make(name, required, optional)
    local adapter = require("townbuilder.ports.adapter")
    local made = { adapter = adapter.name }
    for _, fn in ipairs(required) do
        made[fn] = function(...)
            local impl = adapter[fn]
            if impl == nil then
                error(name .. ": the " .. tostring(adapter.name) .. " adapter has no " .. fn)
            end
            return impl(...)
        end
    end
    for _, fn in ipairs(optional or {}) do
        if type(adapter[fn]) == "function" then
            made[fn] = function(...)
                return adapter[fn](...)
            end
        end
    end
    return made
end

return port
