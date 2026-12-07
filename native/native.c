// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// TownBuilder native plugin. Thin layer: hooks the places Lua cannot reach (placement click, preview colour,
// the "too close" message, canDismantle) and hands decisions to the Lua scripts through KenshiLua events.
#include <windows.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <winhttp.h>

typedef int (*AddHookFn)(void *target, void *hook, void **original);
typedef long long (*GetRealAddressFn)(void *stub);

/* Keep a log bounded: if it is over maxBytes, rewrite it with only its newest keepBytes (cut at a line boundary). */
static void trim_log(const char *path, long maxBytes, long keepBytes) {
    FILE *f = fopen(path, "rb");
    long size, start;
    char *buf;
    size_t got;
    if (!f) return;
    if (fseek(f, 0, SEEK_END) != 0 || (size = ftell(f)) <= maxBytes) { fclose(f); return; }
    start = size - keepBytes;
    buf = (char *)malloc((size_t)keepBytes + 1);
    if (!buf || fseek(f, start, SEEK_SET) != 0) { free(buf); fclose(f); return; }
    got = fread(buf, 1, (size_t)keepBytes, f);
    fclose(f);
    {
        size_t skip = 0;
        while (skip < got && buf[skip] != '\n') skip++;
        if (skip < got) skip++;
        f = fopen(path, "wb");
        if (f) { fwrite(buf + skip, 1, got - skip, f); fclose(f); }
    }
    free(buf);
}

static void log_line(const char *fmt, long long a, long long b, long long c) {
    FILE *f = fopen("TownBuilder_native.log", "a");
    if (!f) return;
    fprintf(f, fmt, a, b, c);
    fputc('\n', f);
    fclose(f);
}

static void log_text(const char *prefix, const char *text) {
    FILE *f = fopen("TownBuilder_native.log", "a");
    if (!f) return;
    fprintf(f, "%s%s\n", prefix, text);
    fclose(f);
}

static const char *stdStringData(const void *str);

typedef unsigned char (*CanDismantleFn)(void *self);
static CanDismantleFn canDismantleOriginal = NULL;
static int calls = 0;

typedef unsigned char (*IsThePlayerFn)(void *self);
static IsThePlayerFn isThePlayer = NULL;
static int overrides = 0;

// The game says no (the building sits in a town that is not our outpost): allow it for our own buildings.
static unsigned char canDismantleHook(void *self) {
    unsigned char result = canDismantleOriginal(self);
    if (!result && isThePlayer && isThePlayer(self)) {
        if (overrides < 10) {
            log_line("canDismantle(self=%llx): original=0 but ours -> allowing (override %lld)", (long long)self, overrides, 0);
        }
        overrides++;
        return 1;
    }
    if (calls < 3) {
        log_line("canDismantle(self=%llx) -> %lld (not ours or already true)", (long long)self, result, 0);
    }
    calls++;
    return result;
}


typedef struct lua_State lua_State;
typedef int (*lua_CFunction)(lua_State *L);

#pragma pack(push, 8)
typedef struct {
    const char *name;
    lua_CFunction function;
} LuaReg;

typedef struct {
    unsigned int abiVersion;
    unsigned int structSize;
    int (*isInitialized)(void);
    lua_State *(*getState)(void);
    const char *(*getVersion)(void);
    int (*getVersionMajor)(void);
    int (*getVersionMinor)(void);
    int (*getVersionPatch)(void);
    int (*runScript)(const char *, char *, size_t);
    int (*runString)(const char *, const char *, char *, size_t);
    int (*dispatchEvent)(const char *, int, char *, size_t);
    int (*registerFunction)(const char *, lua_CFunction, char *, size_t);
    int (*registerModule)(const char *, lua_CFunction, char *, size_t);
    int (*pushObject)(lua_State *, void *, const char *);
    void *(*checkObject)(lua_State *, int, const char *);
    void *(*testObject)(lua_State *, int, const char *);
    int (*resolveScriptPath)(const char *, char *, size_t);
    void (*logInfo)(const char *);
    void (*logWarning)(const char *);
    void (*logError)(const char *);
    void (*logDebug)(const char *);
    void (*pushNil)(lua_State *);
    void (*pushNumber)(lua_State *, double);
    void (*pushInteger)(lua_State *, ptrdiff_t);
    void (*pushString)(lua_State *, const char *);
    void (*pushLString)(lua_State *, const char *, size_t);
    void (*pushBoolean)(lua_State *, int);
    double (*toNumber)(lua_State *, int);
    ptrdiff_t (*toInteger)(lua_State *, int);
    int (*toBoolean)(lua_State *, int);
    const char *(*toLString)(lua_State *, int, size_t *);
    int (*type)(lua_State *, int);
    int (*getTop)(lua_State *);
    void (*setTop)(lua_State *, int);
    void (*newTable)(lua_State *);
    void (*pushCFunction)(lua_State *, lua_CFunction);
    void (*pushValue)(lua_State *, int);
    void (*getField)(lua_State *, int, const char *);
    void (*setField)(lua_State *, int, const char *);
    void (*getGlobal)(lua_State *, const char *);
    void (*setGlobal)(lua_State *, const char *);
    void (*registerFunctions)(lua_State *, const LuaReg *);
} LuaApi;
#pragma pack(pop)

typedef int (*LuaGetApiFn)(unsigned int requestedVersion, LuaApi *outApi, size_t outApiSize);

static LuaApi luaApi;
static int luaApiReady = 0;       // handshake done and TownBuilder_setAllow registered
static int luaApiTried = 0;       // gave up after a failed handshake: do not retry every frame
static int luaAnswerSet = 0, luaAnswer = 0;
static int luaForce = 0; // Lua's second answer: place even when the game's own verification refuses (config FORCE_PLACEMENT)
static volatile int featureOn = 1;   // Lua's last answer to the placement question (default: on)
static int bridgeLogs = 0;

// Lua calls this from a TownBuilder_PlacementCandidate handler: TownBuilder_setAllow(true/false).
static int luaSetAllow(lua_State *L) {
    luaAnswer = luaApi.toBoolean(L, 1) != 0;
    luaForce = luaApi.toBoolean(L, 2) != 0;
    luaAnswerSet = 1;
    return 0;
}

// Dialogue objects. The game builds one DialogLineData per dialogue record when data loads; a record that Lua creates
// later has none, and no Lua binding can make one. KenshiLib exports the game's own functions by name; Lua builds the
// records and calls these to get the objects (then links them with DialogLineData:setupChildren).
typedef void *(*DialogGetFn)(void *gameData);
static DialogGetFn dialogCreate = NULL; // DialogDataManager::_createData
static DialogGetFn dialogGet = NULL;    // DialogDataManager::getData

static int pushDialogue(lua_State *L, DialogGetFn fn) {
    void *gameData = luaApi.testObject ? luaApi.testObject(L, 1, "KenshiLua.GameData") : NULL;
    void *line = (gameData && fn) ? fn(gameData) : NULL;
    if (!line) { luaApi.pushNil(L); return 1; }
    luaApi.pushObject(L, line, "KenshiLua.DialogLineData");
    return 1;
}
// TownBuilder_createDialogue(gameData) -> DialogLineData or nil
static int luaCreateDialogue(lua_State *L) { return pushDialogue(L, dialogCreate); }
// TownBuilder_getDialogue(gameData) -> DialogLineData or nil (nil if it has none)
static int luaGetDialogue(lua_State *L) { return pushDialogue(L, dialogGet); }

static int ensureLuaBridge(void) {
    if (luaApiReady) return 1;
    HMODULE module = GetModuleHandleA("KenshiLua.dll");
    if (!module) return 0;
    LuaGetApiFn getApi = (LuaGetApiFn)GetProcAddress(module, "KenshiLua_GetApi");
    if (!getApi) {
        if (!luaApiTried) { log_line("bridge: KenshiLua_GetApi missing", 0, 0, 0); luaApiTried = 1; }
        return 0;
    }
    memset(&luaApi, 0, sizeof(luaApi));
    int status = getApi(1u, &luaApi, sizeof(luaApi));
    if (status != 0 || luaApi.abiVersion != 1u || !luaApi.isInitialized || !luaApi.dispatchEvent
        || !luaApi.registerFunction || !luaApi.pushObject || !luaApi.pushBoolean || !luaApi.toBoolean) {
        if (!luaApiTried) { log_line("bridge: handshake failed status=%lld", status, 0, 0); luaApiTried = 1; }
        return 0;
    }
    if (!luaApi.isInitialized()) return 0;  // Lua not up yet: try again later
    char error[512] = { 0 };
    status = luaApi.registerFunction("TownBuilder_setAllow", luaSetAllow, error, sizeof(error));
    if (status != 0) {
        if (!luaApiTried) { log_line("bridge: registerFunction failed status=%lld", status, 0, 0); luaApiTried = 1; }
        return 0;
    }
    status = luaApi.registerFunction("TownBuilder_createDialogue", luaCreateDialogue, error, sizeof(error));
    log_line("bridge: TownBuilder_createDialogue registered status=%lld (create=%llx)", status, (long long)dialogCreate, 0);
    status = luaApi.registerFunction("TownBuilder_getDialogue", luaGetDialogue, error, sizeof(error));
    log_line("bridge: TownBuilder_getDialogue registered status=%lld (get=%llx)", status, (long long)dialogGet, 0);
    luaApiReady = 1;
    log_line("bridge: connected to KenshiLua (structSize=%lld)", (long long)luaApi.structSize, 0, 0);
    return 1;
}

// Fire a Lua event with the preview and some booleans. Returns the dispatch status (0 = ok), -1 if unavailable.
static int fireEvent(const char *name, void *preview, int a, int b, int c, int nbools) {
    if (!ensureLuaBridge()) return -1;
    lua_State *L = luaApi.getState();
    if (!L) return -1;
    luaApi.pushObject(L, preview, "KenshiLua.PreviewBuilding");
    int bools[3] = { a, b, c };
    for (int i = 0; i < nbools; i++) luaApi.pushBoolean(L, bools[i]);
    char error[512] = { 0 };
    int status = luaApi.dispatchEvent(name, 1 + nbools, error, sizeof(error));
    if (status != 0 && bridgeLogs < 5) {
        log_line("bridge: dispatch failed status=%lld", status, 0, 0);
        log_line(error, 0, 0, 0);
        bridgeLogs++;
    }
    return status;
}

// ---- Click placement inside towns ------------------------------------------------------------------------
// PreviewBuilding field offsets (KenshiLib, Kenshi 1.0.65) and vtable slots.
#define PB_COLLISION_OK 0x88
#define PB_CHARACTERS_OK 0x89
#define PB_FLOOR_OK 0x8A
#define PB_INDOORS_OK 0x8B
#define PB_SLOPE_OK 0x8C
#define PB_NODES_OK 0x8D
#define PB_BLOCKED_BUILDINGS 0x8E
#define PB_VALID_GROUND 0x8F
#define PB_IN_TOWN 0x90
#define VT_PLACE_FINAL 0xC0
#define VT_PLACEMENT_VERIFICATION 0xC8

typedef void (*PlacementUpdateFn)(void *self, void *hit, unsigned char *rightUp, unsigned char *leftUp);
static PlacementUpdateFn placementUpdateOriginal = NULL;
typedef unsigned char (*VerifyFn)(void *self);
typedef void (*PlaceFinalFn)(void *self);
static int clickLogs = 0;

static unsigned char flagAt(void *self, int offset) {
    return *((unsigned char *)self + offset);
}

static void *vtableSlot(void *self, int offset) {
    return *(void **)(*(char **)self + offset);
}

// All the checks except the town one pass: nothing physically in the way.
static int otherChecksPass(void *self) {
    // The indoors flag is deliberately not required: it is 0 on ordinary open ground inside a town, where the game's
    // own final check (verification) still accepts the placement. That check decides when the click lands.
    return flagAt(self, PB_CHARACTERS_OK) && flagAt(self, PB_FLOOR_OK)
        && flagAt(self, PB_SLOPE_OK) && flagAt(self, PB_NODES_OK) && flagAt(self, PB_VALID_GROUND)
        && !flagAt(self, PB_BLOCKED_BUILDINGS);
}

// The preview is inside a town's area (the game refuses every click there and shows the "too close" message).
static int insideTown(void *self) {
    return *(void **)((char *)self + PB_IN_TOWN) != NULL;
}

// A blue ("outside") colour was requested for the preview since the last placement update: too close to a town
// even though not inside one.
static volatile int blueSeen = 0;

// Set every frame by the placement hook: the preview under the cursor can be placed by a click.
static volatile int hoverCanForce = 0;
static char lastFlags[160] = "none";
static int flagLogs = 0;

static void describeFlags(void *self, char *out) {
    sprintf(out, "inTown=%d coll=%d chars=%d floor=%d indoors=%d slope=%d nodes=%d blocked=%d ground=%d",
        *(void **)((char *)self + PB_IN_TOWN) != NULL, flagAt(self, PB_COLLISION_OK), flagAt(self, PB_CHARACTERS_OK),
        flagAt(self, PB_FLOOR_OK), flagAt(self, PB_INDOORS_OK), flagAt(self, PB_SLOPE_OK), flagAt(self, PB_NODES_OK),
        flagAt(self, PB_BLOCKED_BUILDINGS), flagAt(self, PB_VALID_GROUND));
}

// Ask Lua whether this blocked-only-by-town preview may be placed. Default (no bridge, no answer) is yes.
static int decideAllow(void *self, int leftUp, int inside, int blue) {
    luaAnswerSet = 0;
    int status = fireEvent("TownBuilder_PlacementCandidate", self, leftUp, inside, blue, 3);
    if (status == 0 && luaAnswerSet) {
        featureOn = luaAnswer;   // Lua's last answer: when it says no, behave like vanilla (message included)
        return luaAnswer;
    }
    return 1;
}

// "Cursor is over a GUI widget": the same question the game asks before it accepts a world click, answered by
// MyGUI itself (InputManager::getMouseFocusWidget). A menu click is also a left-click release, so a click is
// never forced while the cursor is over a widget. If MyGUI cannot be queried, treat it as over the GUI.
typedef void *(*GetInstancePtrFn)(void);
typedef void *(*GetMouseFocusWidgetFn)(void *inputManager);
typedef const void *(*WidgetGetNameFn)(void *widget);
static GetInstancePtrFn inputManagerInstance = NULL;
static GetMouseFocusWidgetFn mouseFocusWidget = NULL;
static WidgetGetNameFn widgetGetName = NULL;

static void locateMouseOverGui(void) {
    HMODULE gui = GetModuleHandleA("MyGUIEngine_x64.dll");
    if (gui) {
        inputManagerInstance = (GetInstancePtrFn)GetProcAddress(gui, "?getInstancePtr@?$Singleton@VInputManager@MyGUI@@@MyGUI@@SAPEAVInputManager@2@XZ");
        mouseFocusWidget = (GetMouseFocusWidgetFn)GetProcAddress(gui, "?getMouseFocusWidget@InputManager@MyGUI@@QEBAPEAVWidget@2@XZ");
        widgetGetName = (WidgetGetNameFn)GetProcAddress(gui, "?getName@Widget@MyGUI@@QEBAAEBV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@XZ");
    }
    if (inputManagerInstance && mouseFocusWidget) {
        log_line("MyGUI mouse-focus lookup located", 0, 0, 0);
    } else {
        log_line("MyGUI mouse-focus lookup NOT found: click placement disabled", 0, 0, 0);
    }
}

// The widget under the cursor (NULL = none), or (void *)1 if it cannot be determined.
static void *widgetUnderCursor(void) {
    if (!inputManagerInstance || !mouseFocusWidget) return (void *)1;
    void *manager = inputManagerInstance();
    if (!manager) return (void *)1;
    return mouseFocusWidget(manager);
}

static void placementUpdateHook(void *self, void *hit, unsigned char *rightUp, unsigned char *leftUp) {
    void *widget = widgetUnderCursor();
    int overGui = widget != NULL;   // unknown counts as "over the GUI": never force
    int clicked = leftUp && *leftUp && !overGui;
    int candidate = !overGui && otherChecksPass(self) && (insideTown(self) || blueSeen);
    hoverCanForce = candidate ? decideAllow(self, clicked, insideTown(self), blueSeen) : 0;
    blueSeen = 0;
    describeFlags(self, lastFlags);
    if (leftUp && *leftUp && flagLogs < 40) {
        log_line("click flags %lld (forcible=%lld overGui=%lld)", (long long)flagLogs, (long long)hoverCanForce,
            (long long)overGui);
        if (widget && widget != (void *)1 && widgetGetName) {
            const void *name = widgetGetName(widget);
            char text[96] = "?";
            if (name) {
                const char *data = stdStringData(name);
                unsigned long long size = *(const unsigned long long *)((const char *)name + 0x10);
                if (data && size > 0 && size < 90) { memcpy(text, data, (size_t)size); text[size] = 0; }
            }
            log_text("  widget under cursor: ", text);
        }
        log_line(lastFlags, 0, 0, 0);
        flagLogs++;
    }
    if (clicked && hoverCanForce) {
        VerifyFn verify = (VerifyFn)vtableSlot(self, VT_PLACEMENT_VERIFICATION);
        unsigned char verified = verify(self);
        // The game's own check can also fail on the collision flag alone (small buildings such as campfires inside a
        // town). Every other check already passed (otherChecksPass), so place anyway and log that it happened.
        int pastCollision = !verified && !flagAt(self, PB_COLLISION_OK) && flagAt(self, PB_INDOORS_OK);
        if (clickLogs < 20) {
            log_line("click blocked by town: verification=%lld pastCollision=%lld indoorsOk=%lld", (long long)verified,
                (long long)pastCollision, (long long)flagAt(self, PB_INDOORS_OK));
            clickLogs++;
        }
        if (!verified) {
            // The game said no. Record everything about the preview that could explain it: the raw bytes around the
            // flags (a flag we do not know about may be the reason) and, through Lua, the town, owner and building.
            static int refusedLogs = 0;
            if (refusedLogs < 20) {
                char bytes[256];
                int len = 0;
                for (int i = 0x70; i < 0xA8; i++) {
                    len += sprintf(bytes + len, "%02x%s", ((unsigned char *)self)[i], (i % 8 == 7) ? " " : "");
                }
                log_text("refused by the game's check, raw bytes 0x70..0xA7: ", bytes);
                fireEvent("TownBuilder_PlacementRefused", self, 0, 0, 0, 0);
                refusedLogs++;
            }
        }
        int forcedByConfig = luaForce && !verified && !pastCollision;
        static int forceLogs = 0;
        if (forcedByConfig && forceLogs < 20) {
            log_line("forcing the placement past the game's own check (FORCE_PLACEMENT is on)", 0, 0, 0);
            forceLogs++;
        }
        if (verified || pastCollision || forcedByConfig) {
            PlaceFinalFn placeFinal = (PlaceFinalFn)vtableSlot(self, VT_PLACE_FINAL);
            fireEvent("TownBuilder_ForcedPlacement", self, 0, 0, 0, 0);
            hoverCanForce = 0;
            // the preview may be destroyed by this call: do not touch self afterwards
            placeFinal(self);
            *leftUp = 0;
            return;
        }
    }
    placementUpdateOriginal(self, hit, rightUp, leftUp);
}

// Preview colour: PLACEMENT_OUTSIDE (1) is the blue "too close to a town" material, PLACEMENT_VALID (0) is green.
typedef const void *(*MaterialNameFn)(int result);
static MaterialNameFn materialNameOriginal = NULL;
static int colourLogs = 0, staleLogs = 0;

static const void *materialNameHook(int result) {
    if (result == 1) blueSeen = 1;
    if (result != 0 && hoverCanForce) {
        if (colourLogs < 3) {
            log_line("preview colour: %lld -> valid (1=blue 2=red)", result, 0, 0);
            colourLogs++;
        }
        result = 0;
    } else if (result != 0 && staleLogs < 12) {
        log_line("colour %lld stays (not forcible); last flags:", result, 0, 0);
        log_line(lastFlags, 0, 0, 0);
        staleLogs++;
    }
    return materialNameOriginal(result);
}

// ---- Hide the "Can't build too close to another town." message --------------------------------------------
// MSVC2010 x64 std::string: 16-byte inline buffer or heap pointer, size at +0x10, capacity at +0x18.
static const char *stdStringData(const void *str) {
    unsigned long long capacity = *(const unsigned long long *)((const char *)str + 0x18);
    return capacity >= 16 ? *(const char *const *)str : (const char *)str;
}

static int isTownBlockMessage(const void *str) {
    if (!str) return 0;
    const char *text = stdStringData(str);
    unsigned long long size = *(const unsigned long long *)((const char *)str + 0x10);
    if (!text || size == 0 || size > 200) return 0;
    char buffer[208];
    memcpy(buffer, text, (size_t)size);
    buffer[size] = 0;
    return strstr(buffer, "too close to another town") != NULL;
}

typedef void (*MessageFn)(void *world, const void *message, unsigned char queued);
static MessageFn messageOriginal = NULL, messageLogOriginal = NULL, messageDOriginal = NULL;
static int hiddenLogs = 0;

static int hideTownMessage(const void *message) {
    if (!featureOn) return 0;   // click placement is switched off: show the game's normal message
    if (!isTownBlockMessage(message)) return 0;
    if (hiddenLogs < 5) { log_line("hid message: too close to another town", 0, 0, 0); hiddenLogs++; }
    return 1;
}
static void messageHook(void *world, const void *message, unsigned char queued) {
    if (!hideTownMessage(message)) messageOriginal(world, message, queued);
}
static void messageLogHook(void *world, const void *message, unsigned char queued) {
    if (!hideTownMessage(message)) messageLogOriginal(world, message, queued);
}
static void messageDHook(void *world, const void *message, unsigned char queued) {
    if (!hideTownMessage(message)) messageDOriginal(world, message, queued);
}

static void hookMessage(HMODULE lib, AddHookFn addHook, GetRealAddressFn realAddress, const char *name, void *hook, void **original) {
    void *stub = (void *)GetProcAddress(lib, name);
    if (!stub) { log_line("message stub missing", 0, 0, 0); return; }
    int status = addHook((void *)realAddress(stub), hook, original);
    log_line("message hook status=%lld", status, 0, 0);
}

static void installClickHook(HMODULE lib, AddHookFn addHook, GetRealAddressFn realAddress) {
    void *stub = (void *)GetProcAddress(lib, "?_NV_buildingPlacementUpdate@PreviewBuilding@@QEAAXAEAVphysHit@@AEA_N1@Z");
    if (!stub) { log_line("placementUpdate stub missing", 0, 0, 0); return; }
    void *target = (void *)realAddress(stub);
    int status = addHook(target, (void *)placementUpdateHook, (void **)&placementUpdateOriginal);
    log_line("click hook target=%llx status=%lld", (long long)target, status, 0);

    void *materialStub = (void *)GetProcAddress(lib,
        "?getPlacementResultMaterialName@PreviewBuilding@@SAAEBV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@W4PlacementResult@1@@Z");
    if (!materialStub) { log_line("material stub missing", 0, 0, 0); return; }
    void *materialTarget = (void *)realAddress(materialStub);
    int materialStatus = addHook(materialTarget, (void *)materialNameHook, (void **)&materialNameOriginal);
    log_line("colour hook target=%llx status=%lld", (long long)materialTarget, materialStatus, 0);

    static const char *const base = "@GameWorld@@QEAAXAEBV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@_N@Z";
    char name[200];
    sprintf(name, "?showPlayerAMessage%s", base);
    hookMessage(lib, addHook, realAddress, name, (void *)messageHook, (void **)&messageOriginal);
    sprintf(name, "?showPlayerAMessage_withLog%s", base);
    hookMessage(lib, addHook, realAddress, name, (void *)messageLogHook, (void **)&messageLogOriginal);
    sprintf(name, "?showPlayerAMessageD%s", base);
    hookMessage(lib, addHook, realAddress, name, (void *)messageDHook, (void **)&messageDOriginal);
}

// ---- F8 diagnostic report -----------------------------------------------------------------------------------
// The button builds a report (mod list, environment, settings, log tails), writes it to
// TownBuilder_report.txt, and posts it to the developer's Google Form. Nothing is ever
// sent without that confirmation. Home directory / user names are replaced before anything is written or sent.
// Create the form with one "Paragraph" question, open its pre-filled link to read the entry id, and fill these in.
#define REPORT_FORM_ID "1FAIpQLSd19JtT7Pa5Z0WM9qCXaU0h0mztVDn7pkpvbbvuRs38YEsdnw"        // the long id in .../forms/d/e/<ID>/viewform
#define REPORT_ENTRY   "entry.922763205"            // the paragraph question's entry id
#define REPORT_MAX     40000

static size_t reportAppend(char *out, size_t cap, size_t len, const char *text) {
    size_t n = strlen(text);
    if (len + n >= cap) n = cap - len - 1;
    memcpy(out + len, text, n);
    out[len + n] = 0;
    return len + n;
}

static size_t reportFile(char *out, size_t cap, size_t len, const char *title, const char *path, size_t maxBytes) {
    char head[160];
    sprintf(head, "\n==== %s ====\n", title);
    len = reportAppend(out, cap, len, head);
    FILE *f = fopen(path, "rb");
    if (!f) return reportAppend(out, cap, len, "(not found)\n");
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    long start = size > (long)maxBytes ? size - (long)maxBytes : 0;
    fseek(f, start, SEEK_SET);
    size_t room = cap - len - 1;
    size_t want = (size_t)(size - start);
    if (want > room) want = room;
    size_t got = fread(out + len, 1, want, f);
    fclose(f);
    out[len + got] = 0;
    return len + got;
}

static void reportReplace(char *buf, size_t cap, const char *needle, const char *rep) {
    size_t nl = strlen(needle), rl = strlen(rep);
    if (nl < 3) return;
    char *tmp = (char *)malloc(cap);
    if (!tmp) return;
    size_t o = 0;
    for (const char *p = buf; *p && o + rl + 1 < cap;) {
        if (strncmp(p, needle, nl) == 0) { memcpy(tmp + o, rep, rl); o += rl; p += nl; }
        else tmp[o++] = *p++;
    }
    tmp[o] = 0;
    memcpy(buf, tmp, o + 1);
    free(tmp);
}

static void reportRedact(char *buf, size_t cap) {
    char cwd[MAX_PATH] = "";
    GetCurrentDirectoryA(MAX_PATH, cwd);
    static const char *const roots[] = { "\\home\\", "/home/", "\\Users\\", "/Users/" };
    for (int i = 0; i < 4; i++) {
        const char *at = strstr(cwd, roots[i]);
        if (at) {
            char name[64];
            const char *p = at + strlen(roots[i]);
            size_t n = strcspn(p, "\\/");
            if (n > 0 && n < sizeof name) { memcpy(name, p, n); name[n] = 0; reportReplace(buf, cap, name, "user"); }
        }
    }
    const char *u = getenv("USERNAME");
    if (u) reportReplace(buf, cap, u, "user");
    u = getenv("USER");
    if (u) reportReplace(buf, cap, u, "user");
}

// The player's Steam name, read from the Steam client the game already runs in (steam_api64.dll). The F8 window
// shows it before the player confirms a send, and the report carries it so a report can be answered.
typedef void *(*SteamClientFn)(void);
typedef int (*SteamHandleFn)(void);
typedef void *(*GetFriendsFn)(void *client, int user, int pipe, const char *version);
typedef const char *(*GetPersonaNameFn)(void *friends);

static int steamName(char *out, size_t size) {
    snprintf(out, size, "unknown");
    HMODULE api = GetModuleHandleA("steam_api64.dll");
    if (!api) return 0;
    SteamClientFn client = (SteamClientFn)GetProcAddress(api, "SteamClient");
    SteamHandleFn user = (SteamHandleFn)GetProcAddress(api, "SteamAPI_GetHSteamUser");
    SteamHandleFn pipe = (SteamHandleFn)GetProcAddress(api, "SteamAPI_GetHSteamPipe");
    GetFriendsFn getFriends = (GetFriendsFn)GetProcAddress(api, "SteamAPI_ISteamClient_GetISteamFriends");
    GetPersonaNameFn personaName = (GetPersonaNameFn)GetProcAddress(api, "SteamAPI_ISteamFriends_GetPersonaName");
    if (!client || !user || !pipe || !getFriends || !personaName) return 0;
    void *c = client();
    if (!c) return 0;
    static const char *const versions[] = { "SteamFriends017", "SteamFriends016", "SteamFriends015", "SteamFriends014", "SteamFriends013" };
    for (int i = 0; i < 5; i++) {
        void *friends = getFriends(c, user(), pipe(), versions[i]);
        if (!friends) continue;
        const char *name = personaName(friends);
        if (name && name[0]) { snprintf(out, size, "%s", name); return 1; }
    }
    return 0;
}

static char *buildReport(void) {
    size_t cap = REPORT_MAX + 4096, len = 0;
    char *r = (char *)malloc(cap);
    if (!r) return NULL;
    r[0] = 0;
    char line[256];
    HMODULE ntdll = GetModuleHandleA("ntdll.dll");
    int wine = ntdll && GetProcAddress(ntdll, "wine_get_version");
    sprintf(line, "TownBuilder report\nplugin build: %s %s\nwine/proton: %s\n", __DATE__, __TIME__, wine ? "yes" : "no");
    len = reportAppend(r, cap, len, line);
    len = reportFile(r, cap, len, "currentVersion.txt", "currentVersion.txt", 300);
    len = reportFile(r, cap, len, "TownBuilder_settings.txt", "TownBuilder_settings.txt", 2000);
    len = reportFile(r, cap, len, "mods.cfg (load order)", "data/mods.cfg", 6000);
    len = reportFile(r, cap, len, "TownBuilder_native.log", "TownBuilder_native.log", 9000);
    len = reportFile(r, cap, len, "TownBuilder_trace.log", "TownBuilder_trace.log", 8000);
    len = reportFile(r, cap, len, "RE_Kenshi_log.txt", "RE_Kenshi_log.txt", 8000);
    reportRedact(r, cap);
    char name[128];
    steamName(name, sizeof name);
    char *out = (char *)malloc(cap + 160);
    if (!out) return r;
    sprintf(out, "Steam name: %s\n%s", name, r);
    free(r);
    return out;
}

static int reportPost(const char *report) {
    size_t n = strlen(report);
    char *body = (char *)malloc(n * 3 + 32);
    if (!body) return 0;
    size_t o = (size_t)sprintf(body, "%s=", REPORT_ENTRY);
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)report[i];
        if ((c >= '0' && c <= '9') || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '-' || c == '_' || c == '.' || c == '~')
            body[o++] = (char)c;
        else o += (size_t)sprintf(body + o, "%%%02X", c);
    }
    wchar_t path[160];
    swprintf(path, 160, L"/forms/d/e/%hs/formResponse", REPORT_FORM_ID);
    int ok = 0;
    HINTERNET s = WinHttpOpen(L"TownBuilder", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, NULL, NULL, 0);
    HINTERNET c = s ? WinHttpConnect(s, L"docs.google.com", INTERNET_DEFAULT_HTTPS_PORT, 0) : NULL;
    HINTERNET q = c ? WinHttpOpenRequest(c, L"POST", path, NULL, NULL, NULL, WINHTTP_FLAG_SECURE) : NULL;
    if (q && WinHttpSendRequest(q, L"Content-Type: application/x-www-form-urlencoded", (DWORD)-1L, body, (DWORD)o, (DWORD)o, 0)
        && WinHttpReceiveResponse(q, NULL)) {
        DWORD code = 0, size = sizeof code;
        WinHttpQueryHeaders(q, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, NULL, &code, &size, NULL);
        log_line("report post status=%lld", code, 0, 0);
        ok = code >= 200 && code < 300;
    }
    if (q) WinHttpCloseHandle(q);
    if (c) WinHttpCloseHandle(c);
    if (s) WinHttpCloseHandle(s);
    free(body);
    return ok;
}

static DWORD WINAPI reportThread(LPVOID unused) {
    (void)unused;
    for (;;) {
        Sleep(250);
        // The settings window's "Send diagnostic report" button (Lua) creates this file; consume it and run the report.
        if (GetFileAttributesA("TownBuilder_send.request") == INVALID_FILE_ATTRIBUTES) continue;
        DeleteFileA("TownBuilder_send.request");
        char *report = buildReport();
        if (!report) continue;
        FILE *f = fopen("TownBuilder_report.txt", "wb");
        if (f) { fputs(report, f); fclose(f); }
        UINT flags = MB_TOPMOST | MB_SETFOREGROUND;
        char name[128];
        steamName(name, sizeof name);
        char text[640];
        snprintf(text, sizeof text,
            "Send a TownBuilder diagnostic report to the developer?\n\n"
            "Steam name: %s\n\n"
            "It contains that name, your mod list, TownBuilder settings and recent logs.\n"
            "Your user name and home folder are removed. A copy is saved to TownBuilder_report.txt.", name);
        if (REPORT_FORM_ID[0] == 0) {
            MessageBoxA(NULL, "Report saved to TownBuilder_report.txt in the Kenshi folder.\nOnline sending is not configured.",
                "TownBuilder", MB_OK | flags);
        } else if (MessageBoxA(NULL, text, "TownBuilder", MB_YESNO | MB_ICONQUESTION | flags) == IDYES) {
            MessageBoxA(NULL, reportPost(report) ? "Report sent. Thank you!"
                : "Could not send. Report saved to TownBuilder_report.txt - please attach it manually.",
                "TownBuilder", MB_OK | flags);
        }
        free(report);
    }
    return 0;
}

// The bridge used to connect on the first placement event; the dialogue functions are needed earlier. KenshiLua only
// accepts registerFunction on its own thread, so connect from the main bar's per-frame update (the same thread Lua runs on).
typedef void (*MainBarUpdateFn)(void *self);
static MainBarUpdateFn mainBarOriginal = NULL;
static int mainBarFrames = 0;
static void mainBarHook(void *self) {
    if (!luaApiReady && (mainBarFrames++ % 60) == 0) ensureLuaBridge();
    mainBarOriginal(self);
}

void startPluginImpl() {
    trim_log("TownBuilder_native.log", 262144, 65536);
    CreateThread(NULL, 0, reportThread, NULL, 0, NULL);
    {
        FILE *lf = fopen("TownBuilder_native.log", "a");
        if (lf) { fprintf(lf, "native plugin loaded, build %s %s\n", __DATE__, __TIME__); fclose(lf); }
    }
    HMODULE lib = GetModuleHandleA("KenshiLib.dll");
    if (!lib) { log_line("KenshiLib.dll not found", 0, 0, 0); return; }
    AddHookFn addHook = (AddHookFn)GetProcAddress(lib, "?AddHook@KenshiLib@@YA?AW4HookStatus@1@PEAX0PEAPEAX@Z");
    GetRealAddressFn realAddress = (GetRealAddressFn)GetProcAddress(lib, "?GetRealAddress@KenshiLib@@YA_JPEAX@Z");
    isThePlayer = (IsThePlayerFn)GetProcAddress(lib, "?isThePlayer@Building@@QEBA_NXZ");
    dialogCreate = (DialogGetFn)GetProcAddress(lib, "?_createData@DialogDataManager@@SAPEAVDialogLineData@@PEAVGameData@@@Z");
    dialogGet = (DialogGetFn)GetProcAddress(lib, "?getData@DialogDataManager@@SAPEAVDialogLineData@@PEAVGameData@@@Z");
    log_line("dialogue: create=%llx get=%llx", (long long)dialogCreate, (long long)dialogGet, 0);
    log_line("isThePlayer=%llx", (long long)isThePlayer, 0, 0);
    void *stub = (void *)GetProcAddress(lib, "?_NV_canDismantle@Building@@QEBA_NXZ");
    log_line("addHook=%llx realAddress=%llx stub=%llx", (long long)addHook, (long long)realAddress, (long long)stub);
    if (!addHook || !realAddress || !stub) return;
    void *target = (void *)realAddress(stub);
    int status = addHook(target, (void *)canDismantleHook, (void **)&canDismantleOriginal);
    log_line("hook target=%llx status=%lld", (long long)target, status, 0);
    locateMouseOverGui();
    installClickHook(lib, addHook, realAddress);
    void *mainBarStub = (void *)GetProcAddress(lib, "?_NV_update@MainBarGUI@@QEAAXXZ");
    if (mainBarStub) {
        int mbStatus = addHook((void *)realAddress(mainBarStub), (void *)mainBarHook, (void **)&mainBarOriginal);
        log_line("main bar hook status=%lld", mbStatus, 0, 0);
    }
}
