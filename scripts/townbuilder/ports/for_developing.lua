-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port, optional: the developer probe (domain/probe.lua, Developer mode). Each function is absent (nil) where the game does not
-- need or offer it; the probe falls back to plain io.
--
--   takeProbe() -> source            read the probe file and mark it done (a game whose Lua cannot rename files)
--   appendProbeOut(text)             append to the probe's output file (a game whose Lua cannot write files)
--   compile(source, env) -> chunk    compile with an environment (a sandbox without load)
--   enableHotReload()                reload changed scripts while the game runs
--   members(object) -> { names }     the members of a game object, for dump()
-- .adapter names the adapter ("kenshilua", "meitou").

return require("townbuilder.ports.port").make("for_developing", {},
    { "takeProbe", "appendProbeOut", "compile", "enableHotReload", "members" })
