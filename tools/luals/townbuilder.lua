---@meta
-- Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

-- Type definitions for lua-language-server (LuaLS): what TownBuilder adds to KenshiLua's API. KenshiLua's own definitions
-- (luals/generated/kenshilua.lua in Genpretz/KenshiLua) describe the game; this file describes the rest the scripts may use:
-- our native plugin's functions and events, MeitouClient's extras, and our state kept on the shared Events table.
-- Never loaded by the game. CI (.github/workflows/test.yml) checks scripts/ against both files.

-- Each section below names who provides it in [brackets]; the contract checks read those tags (tools/lint_native.py for the native
-- plugin, meitou/tests/port for MeitouClient): each provider must register exactly what its sections declare.

-- ------------------------------------------------------------------ [native, meitou] native/src/gateway.c and meitou/LuaGateway.cs

-- The answer to TownBuilder_PlacementCandidate: may the click place here, and should it skip the game's final check.
---@param allow boolean
---@param force boolean
function TownBuilder_setAllow(allow, force) end

-- The game's own DialogDataManager::_createData: a dialogue object for a record Lua made. nil if it can't.
---@param gameData GameData
---@return DialogLineData|nil
function TownBuilder_createDialogue(gameData) end

-- The record's existing dialogue object (DialogDataManager::getData), nil if it has none.
---@param gameData GameData
---@return DialogLineData|nil
function TownBuilder_getDialogue(gameData) end

-- These towns count as yours for the game's food-run rule (your people fetch food only in their own faction's towns, or where you own a
-- house). Replaces the list given before.
---@param ... TownBase
function TownBuilder_setFoodTowns(...) end

-- ------------------------------------------------------------------ [native] native/src/gateway.c only; the Lua checks type() first

-- The answer to TownBuilder_DismantleCandidate: may the building be dismantled though the game says no.
---@type fun(allow: boolean)|nil
TownBuilder_setDismantle = nil

-- ------------------------------------------------------------------ [meitou] meitou/LuaGateway.cs only; the Lua checks type() first

-- The answer to TownBuilder_JoinCandidate: should the site join the town instead of founding an outpost.
---@type fun(join: boolean)|nil
TownBuilder_setJoin = nil

---@class TownBuilder.TownFact
---@field name string
---@field radius number
---@field distance number
---@field playerOwned boolean
---@field nest boolean
---@field faction string

---@class TownBuilder.Meitou
---@field townsAt? fun(): TownBuilder.TownFact[]       the towns around the spot being asked about
---@field takeProbe? fun(): string|nil                read the probe file and mark it done
---@field appendProbeOut? fun(text: string)           append to the probe's output file
---@field compile? fun(source: string, env: table): function|nil, string|nil

---@type TownBuilder.Meitou|nil
townbuilder = nil

-- MeitouClient's reflection helpers, for developer probes (meitou/Gateway/Reflect.cs)
---@class TownBuilder.Rt
---@field world fun(): any                          the live World
---@field population fun(): any                     the live PopulationSystem
---@field static fun(typeName: string): any         a .NET type, for its static members
---@field type fun(handle: any): string             a handle's .NET type name
---@field items fun(handle: any): any[]             what a collection holds
---@field members fun(object: any): string[]        the names (and types) of what an object has
---@field pluck fun(handle: any, paths: string[]): table[]   one row per element with those paths read
---@field characters fun(paths: string[]): table[]  one row per living character

---@type TownBuilder.Rt|nil
rt = nil

-- ------------------------------------------------------------------ our state on Events (kept across a hot reload; each module
-- creates its table at load, before any use)

---@class KenshiLua.Events
---@field TownBuilder_registry table             hooks.lua: module name -> its handler ids
---@field TownBuilder_playerTowns table          towns.lua: town name -> its TownBase (or true)
---@field TownBuilder_playerBuildings table      towns.lua: town name -> { [record id or name] = true }
---@field TownBuilder_taps table                 debugger.lua: event name -> its tap
---@field TownBuilder_debugger table             debugger.lua: the debugger, for the probe
---@field TownBuilder_events table               events.lua: state of the running events
