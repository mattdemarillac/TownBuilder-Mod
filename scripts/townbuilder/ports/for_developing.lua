-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port, optional: the developer probe (application/probe.lua, Developer mode). Each function is nil where the game does not need or
-- offer it; the probe falls back to plain io.
--
--   takeProbe() -> source            read the probe file and mark it done (a game whose Lua cannot rename files: townbuilder.takeProbe)
--   appendProbeOut(text)             append to the probe's output file (townbuilder.appendProbeOut)
--   compile(source, env) -> chunk    compile with an environment (a sandbox without load: townbuilder.compile)
--   enableHotReload()                reload changed scripts while the game runs (KenshiLua.enableHotReload)
--   members(object) -> { names }     the members of a game object, for dump() (rt.members)
--   records                          the record maker (internal/records.lua), for probes

local config = require("townbuilder.shared.config")
local log = require("townbuilder.shared.log")

local developing = {}

local tb = type(townbuilder) == "table" and townbuilder or {}
for _, name in ipairs({ "takeProbe", "appendProbeOut", "compile" }) do
    if type(tb[name]) == "function" then
        developing[name] = tb[name]
    end
end
if type(KenshiLua) == "table" and type(KenshiLua.enableHotReload) == "function" then
    function developing.enableHotReload()
        KenshiLua.enableHotReload()
    end
end
if type(rt) == "table" and type(rt.members) == "function" then
    developing.members = rt.members
end

-- version info for bug reports, the in-game debugger, and the quiet ownership logging
function developing.install()
    require("townbuilder.infrastructure.environment").report()
    developing.records = require("townbuilder.infrastructure.records")
    for _, name in ipairs({ "ownership", "debugger" }) do
        if name ~= "ownership" or config.LOG_OWNERSHIP then
            local ok, err = pcall(require, "townbuilder.infrastructure." .. name)
            if not ok then
                log.dbg("FAILED to load module '" .. name .. "': " .. tostring(err))
            end
        end
    end
end

return developing
