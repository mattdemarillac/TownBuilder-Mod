-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Small helpers for the domain: time and distances. Nothing here reads a game object (those helpers are in ports/internal/describe.lua).

local util = {}

function util.now()
    local ok, clock = pcall(os.clock)
    return ok and clock or 0
end

-- Distance on the ground (x, z) between two {x, z} points, or nil if either is missing.
function util.distBetween(from, to)
    if not from or not to then
        return nil
    end
    local dx, dz = from.x - to.x, from.z - to.z
    return math.sqrt(dx * dx + dz * dz)
end

return util
