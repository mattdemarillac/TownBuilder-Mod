-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port: messages to the player.
--
--   notify(text)   an on-screen message

return require("townbuilder.ports.port").make("for_telling_the_player", { "notify" })
