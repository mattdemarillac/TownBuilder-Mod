-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Which adapter the ports are bound to: the one for the game that is running (ARCHITECTURE.md). MeitouClient's C# mod says so through
-- its `townbuilder` table (HostPort.cs); otherwise this is the original game, under KenshiLua.
-- The domain never requires this: it requires the ports (for_*.lua), which call the adapter chosen here.

if type(townbuilder) == "table" and type(townbuilder.host) == "function" and townbuilder.host() == "meitou" then
    return require("townbuilder.adapters.meitou")
end
return require("townbuilder.adapters.kenshilua")
