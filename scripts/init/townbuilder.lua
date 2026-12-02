-- TownBuilder: build inside town boundaries; log building ownership changes.

local LOG_OWNERSHIP   = true   -- quiet ownership logging: import events + faction *changes* only
local DEBUG_PLACEMENT = false
local CLEAR_INTOWN    = false  -- experiment (did nothing useful in v3 logs)
local PLACE_KEY       = 210    -- OIS KC_INSERT: press while a green/blue preview is shown to place it anyway (override in TownBuilder_config.txt)
local FRESH_SECONDS   = 0.25   -- only act on a preview verified this recently (guards against stale pointers)

local TRACE            = true   -- write breadcrumbs to TownBuilder_trace.log (survives a hard crash; the KenshiLua log may not)
local USE_VERIFY_HOOK = true   -- false = track the preview via placePreview instead of the verification override (crash-safe mode)
local TRACE_FILE      = "TownBuilder_trace.log"
local traceCount = {}
local function trace(msg)
    if not TRACE then return end
    pcall(function()
        local f = io.open(TRACE_FILE, "a")
        if f then f:write(os.date("%Y-%m-%d %H:%M:%S ") .. msg .. "\n"); f:close() end
    end)
end
local function traceFirst(key, msg, n)   -- first few times only, so a per-frame hook doesn't flood the file
    traceCount[key] = (traceCount[key] or 0) + 1
    if traceCount[key] <= (n or 3) then trace(msg) end
end
local function dbg(msg) print("[TownBuilder] " .. msg); trace(msg) end

-- Optional TownBuilder_config.txt (in the Kenshi folder) with a line like  PLACE_KEY=211  to rebind the key
-- (OIS codes: Insert 210, Delete 211, F8 66, F9 67). Useful if Insert clashes with another mod.
pcall(function()
    local f = io.open("TownBuilder_config.txt", "r")
    if not f then return end
    for line in f:lines() do
        local k, v = line:match("^%s*PLACE_KEY%s*=%s*(%d+)")
        if k then PLACE_KEY = tonumber(k) end
    end
    f:close()
end)

trace("==== TownBuilder start ====")
trace("env: lua=" .. tostring(_VERSION) .. " jit=" .. tostring(jit and jit.version) .. " io=" .. tostring(io ~= nil)
      .. " os=" .. tostring(jit and jit.os) .. " USE_VERIFY_HOOK=" .. tostring(USE_VERIFY_HOOK) .. " PLACE_KEY=" .. tostring(PLACE_KEY))
pcall(function() trace("env: getGameWorld=" .. tostring(getGameWorld ~= nil) .. " getSharedKing=" .. tostring(getSharedKing ~= nil)) end)

local function notify(msg)   -- on-screen message, with before/after breadcrumbs to pinpoint a crash
    trace("notify: before '" .. msg .. "'")
    local ok, err = pcall(function() getGameWorld():showPlayerAMessage(msg, false) end)
    trace("notify: after ok=" .. tostring(ok) .. (ok and "" or (" err=" .. tostring(err))))
end

-- Every hook goes through on(): any Lua error is caught, written to the trace file (with traceback) and
-- the KenshiLua log, and the handler returns nothing (= leave the game's default behaviour alone).
-- A hook that fails 5 times is switched off so it can't spam or loop.
local unpack_ = unpack or table.unpack
local hookErrors, hookSeq = {}, 0
local function tracebackHandler(e)
    local tb = ""
    pcall(function() tb = debug.traceback("", 2) end)
    return tostring(e) .. tb
end
local function on(event, fn)
    hookSeq = hookSeq + 1
    local id = event .. "#" .. hookSeq
    Events.on(event, function(...)
        if (hookErrors[id] or 0) >= 5 then return nil end
        local args = { n = select("#", ...), ... }
        -- (extra args are captured in a closure: Lua 5.1/LuaJIT xpcall may not forward them)
        local r = { xpcall(function() return fn(unpack_(args, 1, args.n)) end, tracebackHandler) }
        if r[1] then return unpack_(r, 2) end
        hookErrors[id] = (hookErrors[id] or 0) + 1
        local msg = "ERROR in " .. id .. " (#" .. hookErrors[id] .. "): " .. tostring(r[2])
        trace(msg)
        pcall(print, "[TownBuilder] " .. msg)
        if hookErrors[id] >= 5 then trace("hook " .. id .. " DISABLED after 5 errors") end
        return nil
    end)
end

local function flags(self)
    local ok, s = pcall(function()
        return string.format("inTown=%s coll=%s chars=%s floor=%s indoors=%s slope=%s nodes=%s blocked=%s ground=%s",
            tostring(self.inTown ~= nil), tostring(self.collisionOK), tostring(self.charactersOK),
            tostring(self.floorOk), tostring(self.indoorsOK), tostring(self.slopeOK),
            tostring(self.nodesOk), tostring(self.blockedBuildings), tostring(self.validGround))
    end)
    return ok and s or "flags-error"
end

local lastState = nil
local function logState(tag, self, extra)
    if not DEBUG_PLACEMENT then return end
    local st = tag .. " " .. flags(self) .. (extra or "")
    if st ~= lastState then lastState = st; dbg(st) end
end

local function onlyTownBlocks(self)
    if self.inTown == nil then return false end
    if not self.charactersOK then return false end
    if not self.floorOk then return false end
    if not self.indoorsOK then return false end
    if not self.slopeOK then return false end
    if not self.nodesOk then return false end
    if not self.validGround then return false end
    if self.blockedBuildings then return false end
    return true  -- collisionOK ignored: false in the "too close to a town" case
end


-- Diagnostics for the outpost question: what town does a newly placed building belong to?
local function townInfo(t)
    if t == nil then return "nil" end
    local parts = {}
    local ok, v = pcall(function() return t:getName() end); parts[#parts+1] = "name=" .. (ok and tostring(v) or "?")
    ok, v = pcall(function() return t:isOutpost() end);     parts[#parts+1] = "outpost=" .. (ok and tostring(v) or "?")
    ok, v = pcall(function() return t.playerHasBuildingsInThisTown end); parts[#parts+1] = "playerBldgs=" .. (ok and tostring(v) or "?")
    ok, v = pcall(function() return t.playerTownLevel end); parts[#parts+1] = "level=" .. (ok and tostring(v) or "?")
    ok, v = pcall(function() return t:getRadius() end);     parts[#parts+1] = "radius=" .. (ok and tostring(v) or "?")
    return table.concat(parts, " ")
end
local function townCount()
    local ok, n = pcall(function()
        local list = getSharedKing().townList:getAllTowns()
        local ok2, c = pcall(function() return #list end)
        if ok2 then return c end
        return list:size()
    end)
    return ok and n or "?"
end
local function reportPlacement(tag, pv, townsBefore)
    local ok, err = pcall(function()
        local b = pv.justBeenBuilt
        dbg(tag .. " towns before=" .. tostring(townsBefore) .. " after=" .. tostring(townCount()))
        if b ~= nil then
            dbg(tag .. " building=" .. tostring(b:getName()) .. " town: " .. townInfo(b:getTown()))
            local near = getSharedKing().townList:getNearestWithinItsRadius(b:getPosition(), true)
            dbg(tag .. " nearest non-player town in radius: " .. townInfo(near))
        else
            dbg(tag .. " justBeenBuilt is nil")
        end
    end)
    if not ok then dbg(tag .. " report error: " .. tostring(err)) end
end

local current, currentAt = nil, 0
local function now() local ok, t = pcall(os.clock); return ok and t or 0 end

local placedAt = -100
local function recent() return (now() - placedAt) < 8 end
local townBornAt = -100
local pendingBuilding, pendingAt = nil, 0
local FIX_OUTPOST = true      -- move the building to the real town
local DESTROY_OUTPOST = true  -- then delete the outpost this placement created (set false if it crashes)

if USE_VERIFY_HOOK then
on("PreviewBuilding::_NV_placementVerification", function(self, defaultVal)
    traceFirst("verify", "hook: placementVerification fired (defaultVal=" .. tostring(defaultVal) .. ")")
    current, currentAt = self, now()
    if defaultVal then logState("verify OK    ", self); return nil end
    local ok, r = pcall(onlyTownBlocks, self)
    logState("verify REJECT", self, " override=" .. tostring(ok and r))
    if ok and r then
        if CLEAR_INTOWN then pcall(function() self.inTown = nil end) end
        return true
    end
    return nil
end)
end

on("PreviewBuilding::_NV_placePreview", function(self, pos, rot, floor)
    traceFirst("placePreview", "hook: placePreview fired")
    if not USE_VERIFY_HOOK then current, currentAt = self, now() end
    if CLEAR_INTOWN then
        local ok, had = pcall(function() local h = self.inTown ~= nil; self.inTown = nil; return h end)
        if ok and had then logState("placePreview cleared inTown;", self) end
    end
end)

on("PreviewBuilding::_NV_placeFinalPreviewBuilding", function(self)
    current = nil
    dbg("placeFinalPreviewBuilding " .. flags(self))
end)
on("InputHandler::keyDownEvent", function(self, key)
    if key ~= PLACE_KEY then return end
    trace("key: place key pressed (" .. tostring(key) .. ")")
    if current == nil or (now() - currentAt) > FRESH_SECONDS then
        dbg("place key: no fresh preview (is build mode active?)")
        return
    end
    local pv = current
    current = nil
    local ok, err = pcall(function()
        if not pv:placementVerification() then error("verification failed") end
        dbg("place key: placing " .. flags(pv))
        local before = townCount()
        placedAt = now()
        pv:placeFinalPreviewBuilding()
    end)
    dbg("place key result: " .. tostring(ok) .. " " .. tostring(err))
end)


on("Town::_CONSTRUCTOR", function(self, data, defaultVal)
    if recent() then
        local ok, n = pcall(function() return data:getName() end)
        townBornAt = now()
        dbg("Town constructed shortly after placement! data=" .. (ok and tostring(n) or "?"))
    end
    return nil
end)
on("Building::_NV_setFaction", function(self, faction, platoon)
    if not recent() then return end
    local ok, err = pcall(function()
        local fn = faction and faction:getName() or "nil"
        dbg("new building setFaction: " .. tostring(self:getName()) .. " -> " .. tostring(fn)
            .. " town: " .. townInfo(self:getTown()))
    end)
    if not ok then dbg("setFaction report error: " .. tostring(err)) end
end)
on("Building::_NV_onBuildingLoaded", function(self)
    if not recent() then return end
    local ok, err = pcall(function()
        dbg("building loaded: " .. tostring(self:getName()) .. " town: " .. townInfo(self:getTown()))
        if FIX_OUTPOST and (now() - townBornAt) < 8 then
            pendingBuilding, pendingAt = self, now()
        end
    end)
    if not ok then dbg("onBuildingLoaded report error: " .. tostring(err)) end
end)

-- Hover notice: while a build preview is active, say which town you are in (the preview stays blue near towns).
local SHOW_TOWN_NOTICE = true
local noticeTown, noticeAt = nil, -100
local hintShown, lastActive = false, -100   -- the "press Insert" tip, once per build-mode session
on("MainBarGUI::_NV_update", function(self)
    if not SHOW_TOWN_NOTICE then return end
    traceFirst("tick", "hook: MainBarGUI update fired (notice handler)", 2)
    if current == nil or (now() - currentAt) > 0.5 then
        noticeTown = nil
        if (now() - lastActive) > 5 then hintShown = false end   -- left build mode: tip shows again next time
        return
    end
    lastActive = now()
    if not hintShown then
        hintShown = true
        notify("Town Builder: press Insert to place a building inside a town")
        noticeAt = now()   -- hold the town notice back for a moment so the tip is readable
    end
    pcall(function()
        local t = getSharedKing().townList:getNearestWithinItsRadius(current:getPosition(), true)
        local name
        if t ~= nil then
            local okn, n = pcall(function() return t:getName() end)
            if okn and n ~= nil and n ~= "Nowhere" then name = tostring(n) end
        end
        if name ~= nil and (now() - noticeAt) > 3 and (name ~= noticeTown or (now() - noticeAt) > 6) then
            notify("Town Builder: you are in " .. name .. " - press Insert to place here")
            noticeAt = now()
            noticeTown = name
        end
        if name == nil then noticeTown = nil end
    end)
end)

-- Main-thread per-frame tick: do the town surgery a moment after the building exists.
on("MainBarGUI::_NV_update", function(self)
    if pendingBuilding == nil or (now() - pendingAt) < 0.5 then return end
    local b = pendingBuilding
    pendingBuilding = nil
    local ok, err = pcall(function()
        local outpost = b:getTown()
        if outpost == nil or not outpost:isOutpost() then dbg("fix: building not in an outpost, skipping"); return end
        local list = getSharedKing().townList
        local near = list:getNearestWithinItsRadius(b:getPosition(), true)
        local function isNowhere(t)
            if t == nil then return false end
            local okn, n = pcall(function() return t:getName() end)
            return okn and n == "Nowhere"
        end
        if isNowhere(near) then
            dbg("fix: skipping " .. townInfo(near) .. ", looking for next nearest town")
            near = nil
            local except = outpost
            for i = 1, 8 do
                local okn, cand = pcall(function() return list:getNearest(b:getPosition(), nil, except) end)
                if not okn or cand == nil then dbg("fix: getNearest failed: " .. tostring(cand)); break end
                if not isNowhere(cand) then near = cand; break end
                dbg("fix: skipping " .. townInfo(cand))
                except = cand
            end
        end
        if near == nil then dbg("fix: no real town in range, leaving outpost"); return end
        dbg("fix: moving building to " .. townInfo(near))
        if near:isTown() == nil then dbg("fix: result can't be used as a Town, leaving outpost"); return end
        b:_changeTown(near:isTown())
        dbg("fix: building town now " .. townInfo(b:getTown()))
        local okf, fac = pcall(function() return b:getFaction():getName() end)
        dbg("fix: building faction = " .. (okf and tostring(fac) or "?"))
        local realTown = near:isTown()
        if realTown ~= nil then
            local okp, perr = pcall(function()
                realTown:setPlayerBuildingsInThisTown()
                realTown:recalculatePlayerTownLevel()
            end)
            dbg("fix: setPlayerBuildingsInThisTown ok=" .. tostring(okp) .. " " .. (okp and "" or tostring(perr)))
            dbg("fix: town now " .. townInfo(realTown))
        end
        if DESTROY_OUTPOST then
            dbg("fix: destroying new outpost")
            trace("fix: calling townList:destroy")
            list:destroy(outpost)
            dbg("fix: destroyed")
            if SHOW_TOWN_NOTICE then
                local okt, tn = pcall(function() return realTown ~= nil and realTown:getName() or near:getName() end)
                notify("Town Builder: building added to " .. tostring(okt and tn or "town") .. " (no outpost created)")
            end
        end
    end)
    if not ok then dbg("fix error: " .. tostring(err)) end
end)

on("BuildModeWindow::confirm", function(self, widget)
    dbg("BuildModeWindow::confirm")
end)

if LOG_OWNERSHIP then
    local function who(b)
        local ok, f = pcall(function() return b:getFaction() end)
        if not ok or f == nil then return "nil" end
        local ok2, n = pcall(function() return f:getName() end)
        return ok2 and tostring(n) or tostring(f)
    end
    local function name(b) local ok, n = pcall(function() return b:getName() end); return ok and tostring(n) or "?" end
    on("TitleScreen::importGame", function() dbg("== IMPORT: importGame clicked") end)
    on("GameWorld::initialiseNewGameWorld", function() dbg("== initialiseNewGameWorld") end)
    -- Import diagnostics: after an import, summarise which factions own the loaded buildings,
    -- and list each building owned by the player's faction with the town it ended up in.
    local importAt, lastLoadAt, byFaction, playerList, loaded = nil, 0, {}, {}, 0
    on("TitleScreen::importGame", function() importAt = now(); byFaction = {}; playerList = {}; loaded = 0 end)
    on("Building::_NV_onBuildingLoaded", function(self)
        loaded = loaded + 1
        if importAt == nil then return end
        lastLoadAt = now()
        local f = who(self)
        byFaction[f] = (byFaction[f] or 0) + 1
        if f == "Nameless" then
            local okt, t = pcall(function() return self:getTown():getName() end)
            playerList[#playerList+1] = name(self) .. " @ " .. (okt and tostring(t) or "?")
        end
    end)
    on("MainBarGUI::_NV_update", function(self)
        if importAt ~= nil and lastLoadAt > importAt and (now() - lastLoadAt) > 5 then
            local parts = {}
            for k, v in pairs(byFaction) do parts[#parts+1] = k .. "=" .. v end
            dbg("== IMPORT SUMMARY: buildings loaded=" .. loaded .. " by faction: " .. table.concat(parts, ", "))
            dbg("== IMPORT player-owned (Nameless) buildings: " .. #playerList .. " -> " .. table.concat(playerList, "; "))
            importAt = nil
        end
    end)
    on("Building::_NV_setFaction", function(self, faction, platoon)
        local fn = "nil"
        if faction ~= nil then local ok, n = pcall(function() return faction:getName() end); fn = ok and tostring(n) or tostring(faction) end
        local cur = who(self)
        if cur ~= fn then
            dbg("setFaction CHANGE " .. name(self) .. " " .. cur .. " -> " .. fn .. " (buildings loaded so far: " .. loaded .. ")")
        end
    end)
end

dbg("loaded (place key = Insert)")
