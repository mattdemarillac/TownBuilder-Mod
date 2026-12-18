-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port, optional: the game's food-run rule (your people fetch food only in towns where you own property).
--
--   setFoodTowns(townIds)   these towns count as yours for that rule
-- Absent (nil) where the game has no hook for it (the original game).

return require("townbuilder.ports.port").make("for_feeding", {}, { "setFoodTowns" })
