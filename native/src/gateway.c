// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The gateway. What the Lua can call (registered on connect, the table FUNCTIONS) and what it is told (the events below), the same
// surface tools/luals/townbuilder.lua declares for the Lua side and meitou/LuaGateway.cs provides under MeitouClient.
//
//   functions                        answer to / does
//     TownBuilder_setAllow(allow, force)    TownBuilder_PlacementCandidate
//     TownBuilder_setDismantle(allow)       TownBuilder_DismantleCandidate
//     TownBuilder_createDialogue(gameData)  the game's DialogDataManager::_createData: a dialogue object for a record the Lua made
//     TownBuilder_getDialogue(gameData)     DialogDataManager::getData: the record's dialogue object, nil if none
//     TownBuilder_setFoodTowns(town, ...)   these towns count as yours for the game's food-run rule (hooks.c)
//   events
//     TownBuilder_PlacementCandidate(preview, leftUp, insideTown, blue, collisionOnly)
//     TownBuilder_PlacementRefused(preview)
//     TownBuilder_ForcedPlacement(preview)
//     TownBuilder_DismantleCandidate(building)
#include "gateway.h"

#include <string.h>

#include "log.h"
#include "platform.h"

static LuaApi api;
static int ready = 0;           // connected, functions registered
static int failLogged = 0;      // a failed handshake is logged once (and tried again later)
static int dispatchLogs = 0;
static int frames = 0;
static unsigned long luaThread = 0;
static int dispatching = 0;     // an event of ours is being dispatched: a hook the Lua calls into must not fire another
static LuaApiFinder findApi = NULL;
static DialogGetFn dialogCreate = NULL, dialogGet = NULL;

// The Lua's answers, set while an event is dispatched.
static int allowSet = 0, allowAnswer = 0, forceAnswer = 0;
static int dismantleSet = 0, dismantleAnswer = 0;
static volatile int clickPlacementOn = 1;

// The food towns, double-buffered: the Lua writes the spare list on its thread and then flips, the AI threads read the live one. A town is
// only compared by address, never read.
#define FOOD_TOWNS_MAX 64
static const void *foodTowns[2][FOOD_TOWNS_MAX];
static volatile int foodCount[2];
static volatile int foodLive = 0;

// ---- what the Lua can call

static int luaSetAllow(lua_State *L) {
    allowAnswer = api.toBoolean(L, 1) != 0;
    forceAnswer = api.toBoolean(L, 2) != 0;
    allowSet = 1;
    return 0;
}

static int luaSetDismantle(lua_State *L) {
    dismantleAnswer = api.toBoolean(L, 1) != 0;
    dismantleSet = 1;
    return 0;
}

static int luaSetFoodTowns(lua_State *L) {
    int spare = 1 - foodLive, n = 0, args = api.getTop ? api.getTop(L) : 0;
    for (int i = 1; i <= args && n < FOOD_TOWNS_MAX; i++) {
        void *town = api.testObject ? api.testObject(L, i, "KenshiLua.TownBase") : NULL;
        if (town) foodTowns[spare][n++] = town;
    }
    foodCount[spare] = n;
    foodLive = spare;
    return 0;
}

static int pushDialogue(lua_State *L, DialogGetFn fn) {
    void *gameData = api.testObject ? api.testObject(L, 1, "KenshiLua.GameData") : NULL;
    void *line = (gameData && fn) ? fn(gameData) : NULL;
    if (!line) { api.pushNil(L); return 1; }
    api.pushObject(L, line, "KenshiLua.DialogLineData");
    return 1;
}

static int luaCreateDialogue(lua_State *L) { return pushDialogue(L, dialogCreate); }
static int luaGetDialogue(lua_State *L) { return pushDialogue(L, dialogGet); }

static const LuaReg FUNCTIONS[] = {
    { "TownBuilder_setAllow", luaSetAllow },
    { "TownBuilder_setDismantle", luaSetDismantle },
    { "TownBuilder_createDialogue", luaCreateDialogue },
    { "TownBuilder_getDialogue", luaGetDialogue },
    { "TownBuilder_setFoodTowns", luaSetFoodTowns },
    { NULL, NULL },
};

// ---- connecting

void gateway_init(LuaApiFinder find, DialogGetFn create, DialogGetFn get) {
    findApi = find;
    dialogCreate = create;
    dialogGet = get;
    ready = failLogged = dispatchLogs = frames = dispatching = 0;
    luaThread = 0;
    clickPlacementOn = 1;
    foodCount[0] = foodCount[1] = 0;
}

static int failed(const char *why, long long status) {
    if (!failLogged) { log_line(why, status, 0, 0); failLogged = 1; }
    return 0;
}

int gateway_connect(void) {
    if (ready) return 1;
    LuaGetApiFn getApi = findApi ? findApi() : NULL;
    if (!getApi) return 0;  // KenshiLua not loaded (yet)
    memset(&api, 0, sizeof(api));
    int status = getApi(1u, &api, sizeof(api));
    if (status != 0 || api.abiVersion != 1u || !api.isInitialized || !api.getState || !api.dispatchEvent || !api.registerFunction
        || !api.pushObject || !api.pushBoolean || !api.toBoolean || !api.pushNil) {
        return failed("bridge: handshake failed status=%lld", status);
    }
    if (!api.isInitialized()) return 0;  // Lua not up yet: try again later
    char error[512] = { 0 };
    for (const LuaReg *f = FUNCTIONS; f->name; f++) {
        status = api.registerFunction(f->name, f->function, error, sizeof(error));
        if (status != 0) {
            if (!failLogged) log_text("bridge: registerFunction failed: ", f->name);
            return failed("bridge: registerFunction status=%lld", status);
        }
    }
    ready = 1;
    log_line("bridge: connected to KenshiLua (structSize=%lld, dialogue create=%llx get=%llx)", (long long)api.structSize,
        (long long)dialogCreate, (long long)dialogGet);
    return 1;
}

void gateway_frame(void) {
    luaThread = platform_thread_id();
    if (!ready && (frames++ % 60) == 0) gateway_connect();
}

// ---- firing events

// Fires an event with an object and some booleans. 0 = dispatched; -1 = not now (no Lua, another thread, or inside our own event).
static int fire(const char *name, void *object, const char *type, const int *bools, int nbools) {
    if (dispatching) return -1;
    if (luaThread != 0 && platform_thread_id() != luaThread) return -1;
    if (!gateway_connect()) return -1;
    lua_State *L = api.getState();
    if (!L) return -1;
    api.pushObject(L, object, type);
    for (int i = 0; i < nbools; i++) api.pushBoolean(L, bools[i]);
    char error[512] = { 0 };
    dispatching = 1;
    int status = api.dispatchEvent(name, 1 + nbools, error, sizeof(error));
    dispatching = 0;
    if (status != 0 && dispatchLogs < 5) {
        log_text("bridge: dispatch failed: ", name);
        log_text("  ", error);
        dispatchLogs++;
    }
    return status;
}

int gateway_placement_candidate(void *preview, int leftUp, int inside, int blue, int collisionOnly, int *allow, int *force) {
    int facts[4] = { leftUp, inside, blue, collisionOnly };
    allowSet = 0;
    if (fire("TownBuilder_PlacementCandidate", preview, "KenshiLua.PreviewBuilding", facts, 4) != 0 || !allowSet) return 0;
    *allow = allowAnswer;
    *force = forceAnswer;
    clickPlacementOn = allowAnswer;
    return 1;
}

void gateway_placement_refused(void *preview) {
    fire("TownBuilder_PlacementRefused", preview, "KenshiLua.PreviewBuilding", NULL, 0);
}

void gateway_forced_placement(void *preview) {
    fire("TownBuilder_ForcedPlacement", preview, "KenshiLua.PreviewBuilding", NULL, 0);
}

int gateway_dismantle_candidate(void *building, int *allow) {
    dismantleSet = 0;
    if (fire("TownBuilder_DismantleCandidate", building, "KenshiLua.Building", NULL, 0) != 0 || !dismantleSet) return 0;
    *allow = dismantleAnswer;
    return 1;
}

int gateway_click_placement_on(void) {
    return clickPlacementOn;
}

int gateway_food_town(const void *town) {
    int live = foodLive, n = foodCount[live];
    for (int i = 0; i < n; i++) {
        if (foodTowns[live][i] == town) return 1;
    }
    return 0;
}
