// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// TownBuilder native plugin, the Windows side: RE_Kenshi loads it and calls startPlugin. This file finds the game's functions
// (KenshiLib's exports, MyGUI, Steam), installs the hooks (hooks.c) and the gateway to the Lua (gateway.c), and runs the F8 report's
// send (report.c builds it). Everything else is portable C, tested on Linux (tests/native/).
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <winhttp.h>

#include "gateway.h"
#include "hooks.h"
#include "log.h"
#include "platform.h"
#include "report.h"

typedef int (*AddHookFn)(void *target, void *hook, void **original);
typedef long long (*GetRealAddressFn)(void *stub);

unsigned long platform_thread_id(void) {
    return GetCurrentThreadId();
}

static LuaGetApiFn findKenshiLua(void) {
    HMODULE module = GetModuleHandleA("KenshiLua.dll");
    return module ? (LuaGetApiFn)GetProcAddress(module, "KenshiLua_GetApi") : NULL;
}

// ---- hooks

static HMODULE kenshiLib;
static AddHookFn addHook;
static GetRealAddressFn realAddress;

// Hooks one KenshiLib export; logs how it went.
static void hook(const char *what, const char *symbol, void *replacement, void **original) {
    void *stub = (void *)GetProcAddress(kenshiLib, symbol);
    if (!stub) { log_text("hook: export missing: ", what); return; }
    void *target = (void *)realAddress(stub);
    int status = addHook(target, replacement, original);
    log_line("hook: target=%llx status=%lld", (long long)target, status, 0);
    log_text("  ", what);
}

static void locateGui(void) {
    HMODULE gui = GetModuleHandleA("MyGUIEngine_x64.dll");
    if (gui) {
        game.guiInputManager = (GuiInstanceFn)GetProcAddress(gui, "?getInstancePtr@?$Singleton@VInputManager@MyGUI@@@MyGUI@@SAPEAVInputManager@2@XZ");
        game.guiMouseFocus = (GuiMouseFocusFn)GetProcAddress(gui, "?getMouseFocusWidget@InputManager@MyGUI@@QEBAPEAVWidget@2@XZ");
        game.guiWidgetName = (GuiWidgetNameFn)GetProcAddress(gui,
            "?getName@Widget@MyGUI@@QEBAAEBV?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@XZ");
    }
    log_line(game.guiInputManager && game.guiMouseFocus ? "MyGUI mouse-focus lookup located"
        : "MyGUI mouse-focus lookup NOT found: click placement disabled", 0, 0, 0);
}

#define STD_STRING "V?$basic_string@DU?$char_traits@D@std@@V?$allocator@D@2@@std@@"

static void installHooks(void) {
    hook("Building::canDismantle", "?_NV_canDismantle@Building@@QEBA_NXZ", (void *)hook_can_dismantle, (void **)&game.canDismantle);
    locateGui();
    hook("PreviewBuilding::_NV_buildingPlacementUpdate", "?_NV_buildingPlacementUpdate@PreviewBuilding@@QEAAXAEAVphysHit@@AEA_N1@Z",
        (void *)hook_placement_update, (void **)&game.placementUpdate);
    hook("PreviewBuilding::getPlacementResultMaterialName",
        "?getPlacementResultMaterialName@PreviewBuilding@@SAAEB" STD_STRING "W4PlacementResult@1@@Z",
        (void *)hook_material_name, (void **)&game.materialName);
    hook("GameWorld::showPlayerAMessage", "?showPlayerAMessage@GameWorld@@QEAAXAEB" STD_STRING "_N@Z",
        (void *)hook_message, (void **)&game.message);
    hook("GameWorld::showPlayerAMessage_withLog", "?showPlayerAMessage_withLog@GameWorld@@QEAAXAEB" STD_STRING "_N@Z",
        (void *)hook_message_with_log, (void **)&game.messageWithLog);
    hook("GameWorld::showPlayerAMessageD", "?showPlayerAMessageD@GameWorld@@QEAAXAEB" STD_STRING "_N@Z",
        (void *)hook_message_d, (void **)&game.messageD);
    hook("AI::scoreGetFood_inHomeTown", "?_NV_scoreGetFood_inHomeTown@AI@@QEAAMAEBVhand@@AEBVVector3@Ogre@@@Z",
        (void *)hook_score_food, (void **)&game.scoreFood);
    hook("AI::scoreGetFood_inHomeTown_andFeedAnimals",
        "?_NV_scoreGetFood_inHomeTown_andFeedAnimals@AI@@QEAAMAEBVhand@@AEBVVector3@Ogre@@@Z",
        (void *)hook_score_food_animals, (void **)&game.scoreFoodAnimals);
    hook("Town::hasResidentHQ", "?_NV_hasResidentHQ@Town@@QEBA_NPEAVFaction@@@Z", (void *)hook_town_has_hq, (void **)&game.townHasHQ);
    hook("TownBase::hasResidentHQ", "?_NV_hasResidentHQ@TownBase@@QEBA_NPEAVFaction@@@Z", (void *)hook_town_base_has_hq,
        (void **)&game.townBaseHasHQ);
    // KenshiLua accepts registerFunction only on its own thread: the gateway connects from the main bar's per-frame update
    hook("MainBarGUI::_NV_update", "?_NV_update@MainBarGUI@@QEAAXXZ", (void *)hook_main_bar, (void **)&game.mainBar);
}

// ---- the F8 report

// The player's Steam name, from the Steam client the game already runs in (steam_api64.dll). The confirmation shows it before a send,
// and the report carries it so a report can be answered.
typedef void *(*SteamClientFn)(void);
typedef int (*SteamHandleFn)(void);
typedef void *(*GetFriendsFn)(void *client, int user, int pipe, const char *version);
typedef const char *(*GetPersonaNameFn)(void *friends);

static void steamName(char *out, size_t size) {
    snprintf(out, size, "unknown");
    HMODULE api = GetModuleHandleA("steam_api64.dll");
    if (!api) return;
    SteamClientFn client = (SteamClientFn)GetProcAddress(api, "SteamClient");
    SteamHandleFn user = (SteamHandleFn)GetProcAddress(api, "SteamAPI_GetHSteamUser");
    SteamHandleFn pipe = (SteamHandleFn)GetProcAddress(api, "SteamAPI_GetHSteamPipe");
    GetFriendsFn getFriends = (GetFriendsFn)GetProcAddress(api, "SteamAPI_ISteamClient_GetISteamFriends");
    GetPersonaNameFn personaName = (GetPersonaNameFn)GetProcAddress(api, "SteamAPI_ISteamFriends_GetPersonaName");
    if (!client || !user || !pipe || !getFriends || !personaName) return;
    void *c = client();
    if (!c) return;
    static const char *const versions[] = { "SteamFriends017", "SteamFriends016", "SteamFriends015", "SteamFriends014", "SteamFriends013" };
    for (int i = 0; i < 5; i++) {
        void *friends = getFriends(c, user(), pipe(), versions[i]);
        const char *name = friends ? personaName(friends) : NULL;
        if (name && name[0]) { snprintf(out, size, "%s", name); return; }
    }
}

static char *buildReport(const char *name) {
    char cwd[MAX_PATH] = "";
    GetCurrentDirectoryA(MAX_PATH, cwd);
    HMODULE ntdll = GetModuleHandleA("ntdll.dll");
    int wine = ntdll && GetProcAddress(ntdll, "wine_get_version");
    const char *users[] = { getenv("USERNAME"), getenv("USER") };
    return report_build(wine, name, cwd, users, 2);
}

static int reportPost(const char *report) {
    size_t length = 0;
    char *body = report_form_body(report, &length);
    if (!body) return 0;
    wchar_t path[160];
    swprintf(path, 160, L"/forms/d/e/%hs/formResponse", REPORT_FORM_ID);
    int ok = 0;
    HINTERNET s = WinHttpOpen(L"TownBuilder", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY, NULL, NULL, 0);
    HINTERNET c = s ? WinHttpConnect(s, L"docs.google.com", INTERNET_DEFAULT_HTTPS_PORT, 0) : NULL;
    HINTERNET q = c ? WinHttpOpenRequest(c, L"POST", path, NULL, NULL, NULL, WINHTTP_FLAG_SECURE) : NULL;
    if (q && WinHttpSendRequest(q, L"Content-Type: application/x-www-form-urlencoded", (DWORD)-1L, body, (DWORD)length, (DWORD)length, 0)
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

// The settings window's "Send diagnostic report" button (Lua) creates TownBuilder_send.request; this consumes it and runs the report.
static DWORD WINAPI reportThread(LPVOID unused) {
    (void)unused;
    for (;;) {
        Sleep(250);
        if (GetFileAttributesA("TownBuilder_send.request") == INVALID_FILE_ATTRIBUTES) continue;
        DeleteFileA("TownBuilder_send.request");
        char name[128];
        steamName(name, sizeof name);
        char *report = buildReport(name);
        if (!report) continue;
        FILE *f = fopen("TownBuilder_report.txt", "wb");
        if (f) { fputs(report, f); fclose(f); }
        UINT flags = MB_TOPMOST | MB_SETFOREGROUND;
        char text[640];
        snprintf(text, sizeof text,
            "Send a TownBuilder diagnostic report to the developer?\n\n"
            "Steam name: %s\n\n"
            "It contains that name, your mod list, TownBuilder settings and recent logs.\n"
            "Your user name and home folder are removed. A copy is saved to TownBuilder_report.txt.", name);
        if (MessageBoxA(NULL, text, "TownBuilder", MB_YESNO | MB_ICONQUESTION | flags) == IDYES) {
            MessageBoxA(NULL, reportPost(report) ? "Report sent. Thank you!"
                : "Could not send. Report saved to TownBuilder_report.txt - please attach it manually.",
                "TownBuilder", MB_OK | flags);
        }
        free(report);
    }
    return 0;
}

// ---- start

void startPluginImpl(void) {
    log_trim(LOG_FILE, 262144, 65536);
    log_line("native plugin loaded, build " __DATE__ " " __TIME__, 0, 0, 0);
    CreateThread(NULL, 0, reportThread, NULL, 0, NULL);
    kenshiLib = GetModuleHandleA("KenshiLib.dll");
    if (!kenshiLib) { log_line("KenshiLib.dll not found", 0, 0, 0); return; }
    addHook = (AddHookFn)GetProcAddress(kenshiLib, "?AddHook@KenshiLib@@YA?AW4HookStatus@1@PEAX0PEAPEAX@Z");
    realAddress = (GetRealAddressFn)GetProcAddress(kenshiLib, "?GetRealAddress@KenshiLib@@YA_JPEAX@Z");
    gateway_init(findKenshiLua,
        (DialogGetFn)GetProcAddress(kenshiLib, "?_createData@DialogDataManager@@SAPEAVDialogLineData@@PEAVGameData@@@Z"),
        (DialogGetFn)GetProcAddress(kenshiLib, "?getData@DialogDataManager@@SAPEAVDialogLineData@@PEAVGameData@@@Z"));
    hooks_reset();
    if (!addHook || !realAddress) { log_line("KenshiLib AddHook/GetRealAddress missing", 0, 0, 0); return; }
    installHooks();
}
