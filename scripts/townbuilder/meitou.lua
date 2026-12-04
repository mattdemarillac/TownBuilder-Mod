-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- TownBuilder under Meitou: the entry point for its built-in KenshiLua host. The functions in the global `townbuilder`
-- table come from the C# mod (meitou/LuaHostPatch.cs). Proof of the bridge for now.

KenshiLua.log("TownBuilder (Lua): host=" .. tostring(townbuilder.host()) .. " ping=" .. tostring(townbuilder.ping("hello from lua")))
