-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Driven port: messages to the player.
--
--   notify(text)   an on-screen message

local player = {}

function player.notify(text)
    getGameWorld():showPlayerAMessage(text, false)
end

return player
