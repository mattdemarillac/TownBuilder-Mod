// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The gateway (native/src/gateway.c): connecting to KenshiLua, the functions it registers, and the events it fires and their answers.
#include <string.h>

#include "../../native/src/gateway.h"
#include "fakes.h"

static void *dialogueLine = (void *)0x1234;
static void *createDialogue(void *gameData) { return gameData == (void *)0x99 ? dialogueLine : NULL; }

static void start(void) {
    fakeReset();
    gateway_init(fakeFinder, createDialogue, createDialogue);
}

// ---- "Lua" handlers
static int answerAllow = 1, answerForce = 0, answerDismantle = 1;
static void answers(const FakeEvent *e) {
    if (strcmp(e->name, "TownBuilder_PlacementCandidate") == 0) fakeCall("TownBuilder_setAllow", answerAllow, answerForce);
    if (strcmp(e->name, "TownBuilder_DismantleCandidate") == 0) fakeCall("TownBuilder_setDismantle", answerDismantle, 0);
}

static int nestedAnswered = -1;
static void reenters(const FakeEvent *e) {
    (void)e;
    int allow = 0;
    nestedAnswered = gateway_dismantle_candidate((void *)0x5, &allow);
}

static void connecting(void) {
    fakeReset();
    gateway_init(NULL, NULL, NULL);
    CHECK(!gateway_connect(), "no way to find KenshiLua: not connected");
    gateway_init(fakeFinderMissing, NULL, NULL);
    CHECK(!gateway_connect(), "KenshiLua not loaded: not connected");

    start();
    fakeGetApiStatus = 3;
    CHECK(!gateway_connect() && !gateway_connect(), "a failed handshake: not connected (and tried again)");
    start();
    fakeApi.abiVersion = 2;
    CHECK(!gateway_connect(), "another ABI version: not connected");
    start();
    fakeApi.pushNil = NULL;
    CHECK(!gateway_connect(), "an API without a function the gateway uses: not connected");
    start();
    fakeInitialized = 0;
    CHECK(!gateway_connect(), "Lua not up yet: not connected");
    fakeInitialized = 1;
    CHECK(gateway_connect(), "...connected once it is");

    start();
    fakeRegisterStatus = 2;
    CHECK(!gateway_connect() && !gateway_connect(), "registerFunction refused: not connected");

    start();
    CHECK(gateway_connect() && gateway_connect(), "connected, and stays connected");
    CHECK(fakeRegistered("TownBuilder_setAllow") && fakeRegistered("TownBuilder_setDismantle")
        && fakeRegistered("TownBuilder_createDialogue") && fakeRegistered("TownBuilder_getDialogue"), "the four functions are registered");
}

static void frames(void) {
    start();
    fakeInitialized = 0;
    gateway_frame();
    fakeInitialized = 1;
    for (int i = 0; i < 59; i++) gateway_frame();
    CHECK(!fakeRegistered("TownBuilder_setAllow"), "the frame tries to connect only every 60th frame");
    gateway_frame();
    CHECK(fakeRegistered("TownBuilder_setAllow"), "...and connects on it");
    gateway_frame();
    fakeThread = 2;
    int allow = 0, force = 0;
    CHECK(!gateway_placement_candidate((void *)1, 1, 1, 0, 0, &allow, &force) && fakeEventCount == 0,
        "an event from a thread other than Lua's: not fired");
}

static void events(void) {
    start();
    fakeHandler = answers;
    int allow = 0, force = 0;
    answerAllow = 1; answerForce = 1;
    CHECK(gateway_placement_candidate((void *)7, 1, 0, 1, 1, &allow, &force) && allow && force, "placement: the Lua's answer");
    const FakeEvent *e = &fakeEvents[0];
    CHECK(strcmp(e->name, "TownBuilder_PlacementCandidate") == 0 && e->object == (void *)7
        && strcmp(e->type, "KenshiLua.PreviewBuilding") == 0 && e->nargs == 5, "...asked with the preview and four facts");
    CHECK(e->bools[0] == 1 && e->bools[1] == 0 && e->bools[2] == 1 && e->bools[3] == 1, "...leftUp, inside, blue, collisionOnly");
    CHECK(gateway_click_placement_on(), "...click placement stays on");
    answerAllow = 0;
    CHECK(gateway_placement_candidate((void *)7, 0, 1, 0, 0, &allow, &force) && !allow, "the Lua says no");
    CHECK(!gateway_click_placement_on(), "...so click placement is off");

    fakeHandler = NULL;
    allow = 5;
    CHECK(!gateway_placement_candidate((void *)7, 0, 1, 0, 0, &allow, &force) && allow == 5, "no handler: no answer, nothing set");

    fakeHandler = answers;
    answerDismantle = 1;
    CHECK(gateway_dismantle_candidate((void *)8, &allow) && allow, "dismantle: the Lua's answer");
    e = &fakeEvents[fakeEventCount - 1];
    CHECK(strcmp(e->name, "TownBuilder_DismantleCandidate") == 0 && strcmp(e->type, "KenshiLua.Building") == 0 && e->nargs == 1,
        "...asked with the building");
    answerDismantle = 0;
    CHECK(gateway_dismantle_candidate((void *)8, &allow) && !allow, "...no");

    gateway_placement_refused((void *)9);
    CHECK(strcmp(fakeEvents[fakeEventCount - 1].name, "TownBuilder_PlacementRefused") == 0
        && fakeEvents[fakeEventCount - 1].nargs == 1, "refused: told with the preview");
    gateway_forced_placement((void *)9);
    CHECK(strcmp(fakeEvents[fakeEventCount - 1].name, "TownBuilder_ForcedPlacement") == 0, "forced: told");

    fakeDispatchStatus = 4;
    for (int i = 0; i < 6; i++) {
        CHECK(!gateway_dismantle_candidate((void *)8, &allow), "a failed dispatch: no answer");
    }
    fakeDispatchStatus = 0;

    fakeNoState = 1;
    int before = fakeEventCount;
    CHECK(!gateway_dismantle_candidate((void *)8, &allow) && fakeEventCount == before, "no Lua state: nothing fired");
    fakeNoState = 0;

    fakeHandler = reenters;
    gateway_forced_placement((void *)9);
    CHECK(nestedAnswered == 0, "an event while one of ours is dispatched: not fired");
}

static void dialogues(void) {
    start();
    gateway_connect();
    fakeTestObject = (void *)0x99;
    CHECK(fakeCall("TownBuilder_createDialogue", 0, 0) == 1 && fakeState.object == dialogueLine
        && strcmp(fakeState.objectType, "KenshiLua.DialogLineData") == 0, "createDialogue: the game's dialogue object");
    CHECK(fakeCall("TownBuilder_getDialogue", 0, 0) == 1 && fakeState.object == dialogueLine, "getDialogue: the same");
    fakeTestObject = (void *)0x98;
    CHECK(fakeCall("TownBuilder_getDialogue", 0, 0) == 1 && fakeState.nils == 1, "a record without one: nil");
    fakeTestObject = NULL;
    CHECK(fakeCall("TownBuilder_getDialogue", 0, 0) == 1 && fakeState.nils == 2, "not a GameData: nil");

    // the gateway keeps its own copy of the API from the handshake
    start();
    fakeApi.testObject = NULL;
    fakeTestObject = (void *)0x99;
    gateway_connect();
    CHECK(fakeCall("TownBuilder_getDialogue", 0, 0) == 1 && fakeState.nils == 1, "a KenshiLua without testObject: nil");
}

void test_gateway(void) {
    connecting();
    frames();
    events();
    dialogues();
}
