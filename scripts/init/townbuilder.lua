-- TownBuilder: build inside town boundaries; log building ownership changes.

local LOG_OWNERSHIP   = true   -- quiet ownership logging: import events + faction *changes* only
local SHOW_TOWN_NOTICE = true   -- on-screen tip + "you are in <town>" + confirmation messages
local PLACE_KEY       = 210    -- OIS KC_INSERT: press while a green/blue preview is shown to place it anyway (override in TownBuilder_config.txt)
local FRESH_SECONDS   = 0.5    -- only act on a preview seen this recently (guards against stale pointers)

local TRACE            = true   -- write breadcrumbs to TownBuilder_trace.log (survives a hard crash; the KenshiLua log may not)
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
      .. " os=" .. tostring(jit and jit.os) .. " PLACE_KEY=" .. tostring(PLACE_KEY))
pcall(function() trace("env: getGameWorld=" .. tostring(getGameWorld ~= nil) .. " getSharedKing=" .. tostring(getSharedKing ~= nil)) end)

-- Version info for bug reports: written to both the KenshiLua log and the trace file.
-- Every probe is wrapped, so a missing API just logs "?" instead of failing.
local function probe(label, fn)
    local ok, v = pcall(fn)
    local line = "env: " .. label .. " = " .. ((ok and v ~= nil) and tostring(v) or "?")
    print("[TownBuilder] " .. line); trace(line)
end
probe("Lua", function() return tostring(_VERSION) .. (jit and (" / " .. tostring(jit.version) .. " on " .. tostring(jit.os) .. " " .. tostring(jit.arch)) or "") end)
probe("Kenshi version", function()
    local v = BinaryVersion.getKenshiVersion()
    local ok, str = pcall(function() return v:getVersion() end)
    return (ok and str ~= nil) and tostring(str) or tostring(v)
end)
probe("KenshiLua version", function()
    local v = KenshiLua.version
    if type(v) == "function" then local ok, r = pcall(v, KenshiLua); if not ok or r == nil then ok, r = pcall(v) end; return r end
    return v or KenshiLua.VERSION
end)
local function keysOf(t) local k = {}; for name in pairs(t) do k[#k+1] = tostring(name) end; table.sort(k); return table.concat(k, ",") end
probe("BinaryVersion keys", function() return keysOf(BinaryVersion) end)
probe("BinaryVersion_KenshiPlatform keys", function() return keysOf(BinaryVersion_KenshiPlatform) end)
probe("KenshiLua keys", function() return keysOf(KenshiLua) end)
probe("RE_Kenshi version", function() return RE_Kenshi.version or RE_Kenshi.VERSION or RE_KENSHI_VERSION or RE_KenshiVersion end)
-- Anything else the globals reveal about versions (names containing "version"):
pcall(function()
    for k, v in pairs(_G) do
        local name = tostring(k)
        if name:lower():find("version") and type(v) ~= "function" then
            local line = "env: global " .. name .. " = " .. tostring(v)
            print("[TownBuilder] " .. line); trace(line)
        end
    end
end)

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
local confirmAt = -100   -- when a build was last confirmed (any placement)
local function recent() return (now() - placedAt) < 8 end
local townBornAt = -100
local pendingBuilding, pendingAt = nil, 0
local placedPos = nil   -- {x,y,z} of the building WE placed, so only that building is ever treated as "new"

local function posOf(obj)   -- plain {x,y,z} copy of an object's position, or nil
    local ok, r = pcall(function() local v = obj:getPosition(); return { x = v.x, y = v.y, z = v.z } end)
    if ok and r and type(r.x) == "number" and type(r.z) == "number" then return r end
    return nil
end
local function distBetween(a, b)
    if not a or not b then return nil end
    local dx, dz = a.x - b.x, a.z - b.z
    return math.sqrt(dx * dx + dz * dz)
end
local function nameOfTown(t)
    local ok, n = pcall(function() return t:getName() end)
    return ok and tostring(n) or nil
end

local function buildInfo(b)   -- readable construction state of a building, every field probed safely
    local parts = {}
    local okS, st = pcall(function() return b:getBuildState() end)
    if not okS or st == nil then return "buildState=?" end
    for _, f in ipairs({ "isComplete", "isPaused", "isDismantled", "constructionProgress", "totalMats", "buildersThisFrame", "buildTimeMult", "pathThreshold" }) do
        local okf, v = pcall(function() return st[f] end)
        parts[#parts + 1] = f .. "=" .. (okf and tostring(v) or "?")
    end
    local okm, mm = pcall(function() return st:materialsEmpty() end)
    parts[#parts + 1] = "materialsEmpty=" .. (okm and tostring(mm) or "?")
    local okd, d = pcall(function() return tostring(b.designation) end)
    parts[#parts + 1] = "designation=" .. (okd and d or "?")
    return table.concat(parts, " ")
end
local buildWatch = nil   -- {b=building, untilT=time, nextAt=time}: periodic construction-state log after a fix

local function consumePlacement()   -- one placement = one fix; never let a later load be mistaken for it
    placedAt, townBornAt, pendingBuilding, placedPos = -100, -100, nil, nil
end
local FIX_OUTPOST = true      -- move the building to the real town
local REGISTER_WITH_TOWN = false -- EXPERIMENT: also register the building in the real town's building list (Town:addBuilding) and drop it from the outpost's
local MOVE_VISUALS    = true  -- hand the outpost's building visuals (interior etc.) to the real town before deleting it
local DESTROY_OUTPOST = true  -- then delete the outpost this placement created (set false if it crashes)

-- Observer only: records which preview is active (placePreview does NOT fire in the normal build flow, this does).
-- It never changes the game's answer: it always returns nil.
-- The town under the preview is looked up HERE, while the preview is known to be alive, and stored as plain
-- text. The per-frame tick below never touches the preview object (it can be destroyed between frames, e.g.
-- when a normal settlement is confirmed, and reading a destroyed object crashes the game).
local hoverName, hoverAt, hoverLookupAt = nil, -100, -100
on("PreviewBuilding::_NV_placementVerification", function(self, defaultVal)
    traceFirst("verify", "hook: placementVerification fired (defaultVal=" .. tostring(defaultVal) .. ")")
    local t0 = now()
    current, currentAt = self, t0
    hoverAt = t0
    if SHOW_TOWN_NOTICE and (t0 - hoverLookupAt) > 0.2 then
        hoverLookupAt = t0
        local name
        pcall(function()
            local t = getSharedKing().townList:getNearestWithinItsRadius(self:getPosition(), true)
            if t ~= nil then
                local okn, n = pcall(function() return t:getName() end)
                if okn and n ~= nil and n ~= "Nowhere" then name = tostring(n) end
            end
        end)
        hoverName = name
    end
    return nil
end)

on("PreviewBuilding::_NV_placePreview", function(self, pos, rot, floor)
    traceFirst("placePreview", "hook: placePreview fired")
    current, currentAt = self, now()   -- the preview Insert will place; only observed, never altered
end)

on("PreviewBuilding::_NV_placeFinalPreviewBuilding", function(self)
    current, hoverName, hoverAt = nil, nil, -100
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
        placedPos = posOf(pv)
        trace("place key: placedPos=" .. (placedPos and (placedPos.x .. "," .. placedPos.z) or "nil"))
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
    if not recent() and (now() - confirmAt) < 3 and (now() - confirmAt) >= 0 then
        pcall(function() trace("vanilla-placed building: " .. tostring(self:getName()) .. " town=" .. tostring(nameOfTown(self:getTown())) .. " " .. buildInfo(self)) end)
    end
    if not recent() then return end
    local ok, err = pcall(function()
        dbg("building loaded: " .. tostring(self:getName()) .. " town: " .. townInfo(self:getTown()))
        if FIX_OUTPOST and pendingBuilding == nil and (now() - townBornAt) < 8 then
            local d = distBetween(posOf(self), placedPos)
            if d ~= nil and d > 60 then
                dbg("ignoring loaded building " .. tostring(self:getName()) .. ": " .. string.format("%.0f", d) .. " units from where we placed")
            else
                pendingBuilding, pendingAt = self, now()
                trace("pending building accepted (dist=" .. tostring(d and string.format("%.0f", d) or "unknown") .. ")")
            end
        end
    end)
    if not ok then dbg("onBuildingLoaded report error: " .. tostring(err)) end
end)

-- Hover notice: while a build preview is active, say which town you are in (the preview stays blue near towns).
local noticeTown, noticeAt = nil, -100
local hintShown, lastActive = false, -100   -- the "press Insert" tip, once per build-mode session
on("MainBarGUI::_NV_update", function(self)
    if not SHOW_TOWN_NOTICE then return end
    traceFirst("tick", "hook: MainBarGUI update fired (notice handler)", 2)
    if (now() - hoverAt) > 0.3 then   -- no live preview: not placing (or just confirmed)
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
    local name = hoverName
    if name ~= nil and (now() - noticeAt) > 3 and (name ~= noticeTown or (now() - noticeAt) > 6) then
        notify("Town Builder: you are in " .. name .. " - press Insert to place here")
        noticeAt = now()
        noticeTown = name
    end
    if name == nil then noticeTown = nil end
end)

-- Main-thread per-frame tick: do the town surgery a moment after the building exists.
on("MainBarGUI::_NV_update", function(self)
    if buildWatch ~= nil and now() >= buildWatch.nextAt then
        local w = buildWatch
        if now() > w.untilT then buildWatch = nil
        else
            w.nextAt = now() + 5
            pcall(function() dbg("watch: " .. tostring(w.b:getName()) .. " town=" .. tostring(nameOfTown(w.b:getTown())) .. " " .. buildInfo(w.b)) end)
        end
    end
    if pendingBuilding == nil or (now() - pendingAt) < 0.5 then return end
    local b = pendingBuilding
    local pp = placedPos
    consumePlacement()   -- this placement is now used up, whatever happens below
    local ok, err = pcall(function()
        local outpost = b:getTown()
        if outpost == nil or not outpost:isOutpost() then dbg("fix: building not in an outpost, skipping"); return end
        local outpostName = nameOfTown(outpost)
        local dPlaced = distBetween(posOf(b), pp)
        local verified = dPlaced ~= nil and dPlaced <= 60
        dbg("fix: candidate outpost '" .. tostring(outpostName) .. "' placed-distance=" .. tostring(dPlaced and string.format("%.0f", dPlaced) or "unknown"))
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
        if nameOfTown(near) == outpostName then
            dbg("fix: building is already in '" .. tostring(outpostName) .. "' (a real town) - nothing to fix, NOT touching it")
            return
        end
        local isNewOutpost = outpostName ~= nameOfTown(near) and (outpostName == "Your Outpost" or verified)
        local function dismantleState(tag)
            local parts = {}
            for _, m in ipairs({ "canDismantle", "isPublic", "isForSale", "getBuildState" }) do
                local okm, v = pcall(function() return b[m](b) end)
                parts[#parts + 1] = m .. "=" .. (okm and tostring(v) or "?")
            end
            local okd, dis = pcall(function() return b.isDismantled end)
            parts[#parts + 1] = "isDismantled=" .. (okd and tostring(dis) or "?")
            local okp, pb = pcall(function() return b:getTown():isTown():isPlayerBuildingsInThisTown() end)
            parts[#parts + 1] = "townHasPlayerBldgs=" .. (okp and tostring(pb) or "?")
            dbg("fix: [" .. tag .. "] " .. table.concat(parts, " ") .. " town=" .. tostring(nameOfTown(b:getTown())))
            dbg("fix: [" .. tag .. "] build: " .. buildInfo(b))
        end
        dismantleState("before move")
        dbg("fix: moving building to " .. townInfo(near))
        if near:isTown() == nil then dbg("fix: result can't be used as a Town, leaving outpost"); return end
        b:_changeTown(near:isTown())
        dbg("fix: building town now " .. townInfo(b:getTown()))
        dismantleState("after move")
        if REGISTER_WITH_TOWN and isNewOutpost then
            trace("register: calling outpost:removeBuilding / realTown:addBuilding")
            local okr, errr = pcall(function()
                local rt = near:isTown()
                outpost:removeBuilding(b)
                rt:addBuilding(b, false, false, false)
            end)
            dbg("fix: register with town ok=" .. tostring(okr) .. (okr and "" or (" err=" .. tostring(errr))))
            dismantleState("after register")
        end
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
            dismantleState("after recalc")
        end
        if DESTROY_OUTPOST and not isNewOutpost then
            dbg("fix: NOT destroying '" .. tostring(outpostName) .. "' - can't confirm it is the outpost we just created")
        end
        if DESTROY_OUTPOST and isNewOutpost then
            if MOVE_VISUALS then
                -- The building's graphics/interior live in its town's TownBuildingsManager. _changeTown only changes the
                -- pointer, so hand the outpost's manager contents to the real town's manager BEFORE the outpost is destroyed.
                local okm, errm = pcall(function()
                    local fromM = outpost:getBuildingsManager()
                    local toM = realTown:getBuildingsManager()
                    trace("visuals: fromManager=" .. tostring(fromM) .. " toManager=" .. tostring(toM) .. " building.buildingsManager=" .. tostring(b.buildingsManager))
                    if fromM ~= nil and toM ~= nil then
                        fromM:moveBuildingsTo(toM)
                        trace("visuals: moveBuildingsTo done; building.buildingsManager=" .. tostring(b.buildingsManager))
                    end
                end)
                dbg("fix: move visuals to real town ok=" .. tostring(okm) .. (okm and "" or (" err=" .. tostring(errm))))
            end
            dbg("fix: destroying new outpost '" .. tostring(outpostName) .. "'")
            trace("fix: calling townList:destroy")
            list:destroy(outpost)
            dbg("fix: destroyed")
            dismantleState("after outpost destroyed")
            buildWatch = { b = b, untilT = now() + 45, nextAt = now() + 5 }
            if SHOW_TOWN_NOTICE then
                local okt, tn = pcall(function() return realTown ~= nil and realTown:getName() or near:getName() end)
                notify("Town Builder: building added to " .. tostring(okt and tn or "town") .. " (no outpost created)")
            end
        end
    end)
    if not ok then dbg("fix error: " .. tostring(err)) end
end)

on("BuildModeWindow::confirm", function(self, widget)
    confirmAt = now()
    current, hoverName, hoverAt = nil, nil, -100   -- preview is about to be destroyed: forget it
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
