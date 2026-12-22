// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The gateway: everything this plugin gives TownBuilder's Lua, and every event it fires into it (gateway.c lists both). The hooks
// (hooks.c) report what the game is doing through these and apply the answers; the rules are in the Lua (scripts/townbuilder/).
#ifndef TB_GATEWAY_H
#define TB_GATEWAY_H

#include "kenshilua.h"

typedef void *(*DialogGetFn)(void *gameData);

// Where KenshiLua's API comes from: returns KenshiLua_GetApi, or NULL while KenshiLua.dll is not loaded.
typedef LuaGetApiFn (*LuaApiFinder)(void);

// The game's own functions behind TownBuilder_createDialogue and TownBuilder_getDialogue (DialogDataManager::_createData, ::getData).
void gateway_init(LuaApiFinder find, DialogGetFn create, DialogGetFn get);
// Connects to KenshiLua and registers the functions, once. 1 when connected. KenshiLua accepts registerFunction only on its own thread.
int gateway_connect(void);
// Each UI frame, on the thread Lua runs on (the main bar's update): notes that thread, and connects (every 60th frame until it does).
void gateway_frame(void);

// ---- events; each returns whether the Lua answered, the answer in *out. No Lua, no answer: the caller does what the game does.

// TownBuilder_PlacementCandidate(preview, leftUp, insideTown, blue, collisionOnly): may a click place this preview, which only the
// town blocks? Answer TownBuilder_setAllow(allow, force): force = place even if the game's final check refuses.
int gateway_placement_candidate(void *preview, int leftUp, int inside, int blue, int collisionOnly, int *allow, int *force);
// TownBuilder_PlacementRefused(preview): the game's final check said no (the Lua writes down why).
void gateway_placement_refused(void *preview);
// TownBuilder_ForcedPlacement(preview): the plugin is about to place the preview itself.
void gateway_forced_placement(void *preview);
// TownBuilder_DismantleCandidate(building): the game says a building cannot be dismantled; may it? Answer TownBuilder_setDismantle(allow).
int gateway_dismantle_candidate(void *building, int *allow);

// The Lua's last answer to the placement question (on until it says otherwise): whether click placement is on at all.
int gateway_click_placement_on(void);
// Whether the town is one the Lua named with TownBuilder_setFoodTowns (the towns where you have built). Safe from any thread.
int gateway_food_town(const void *town);

#endif
