// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The hooks (native/src/hooks.c) against fake game memory: a preview with its flags and vtable, MSVC strings, and the game's originals.
#include <stdint.h>
#include <string.h>

#include "../../native/src/game.h"
#include "../../native/src/gateway.h"
#include "../../native/src/hooks.h"
#include "fakes.h"

// ---- a fake PreviewBuilding: vtable pointer first, flags at their offsets
typedef struct {
    _Alignas(8) unsigned char bytes[0x100];
} Preview;

static unsigned char verifyAnswer;
static int verifyCalls, placeCalls, updateCalls;
static unsigned char verify(void *p) { (void)p; verifyCalls++; return verifyAnswer; }
static void placeFinal(void *p) { (void)p; placeCalls++; }
static void *vtable[0x100 / sizeof(void *)];

static void makePreview(Preview *p, int inTown) {
    memset(p, 0, sizeof *p);
    void **vt = vtable;
    memcpy(p->bytes, &vt, sizeof vt);
    vtable[VT_PLACEMENT_VERIFICATION / sizeof(void *)] = (void *)verify;
    vtable[VT_PLACE_FINAL / sizeof(void *)] = (void *)placeFinal;
    p->bytes[PB_CHARACTERS_OK] = p->bytes[PB_FLOOR_OK] = p->bytes[PB_SLOPE_OK] = 1;
    p->bytes[PB_NODES_OK] = p->bytes[PB_VALID_GROUND] = p->bytes[PB_COLLISION_OK] = 1;
    void *town = inTown ? (void *)p : NULL;
    memcpy(p->bytes + PB_IN_TOWN, &town, sizeof town);
}

// ---- an MSVC std::string (inline when short)
typedef struct {
    _Alignas(8) char buf[16];
    unsigned long long size, capacity;
} MsvcString;

static void makeString(MsvcString *s, const char *text) {
    memset(s, 0, sizeof *s);
    s->size = strlen(text);
    if (s->size < 16) { memcpy(s->buf, text, s->size); s->capacity = 15; }
    else { const char *heap = text; memcpy(s->buf, &heap, sizeof heap); s->capacity = s->size; }
}

// ---- the game's originals
static unsigned char dismantleOriginal;
static unsigned char canDismantle(void *b) { (void)b; return dismantleOriginal; }
static void placementUpdate(void *p, void *h, unsigned char *r, unsigned char *l) { (void)p; (void)h; (void)r; (void)l; updateCalls++; }
static int lastMaterial = -1;
static const void *materialName(int result) { lastMaterial = result; return "material"; }
static int shown;
static void message(void *w, const void *m, unsigned char q) { (void)w; (void)m; (void)q; shown++; }
static int mainBarCalls;
static void mainBar(void *self) { (void)self; mainBarCalls++; }
static void *manager = (void *)0x10, *focus = NULL;
static MsvcString widgetName;
static void *inputManager(void) { return manager; }
static void *mouseFocus(void *m) { (void)m; return focus; }
static const void *nameOf(void *w) { (void)w; return &widgetName; }

// ---- the "Lua"
static int allowAnswer, forceAnswer, dismantleAnswer, asked;
static void lua(const FakeEvent *e) {
    if (strcmp(e->name, "TownBuilder_PlacementCandidate") == 0) { asked++; fakeCall("TownBuilder_setAllow", allowAnswer, forceAnswer); }
    if (strcmp(e->name, "TownBuilder_DismantleCandidate") == 0) fakeCall("TownBuilder_setDismantle", dismantleAnswer, 0);
}

static int fired(const char *name) {
    int n = 0;
    for (int i = 0; i < fakeEventCount && i < 64; i++) n += strcmp(fakeEvents[i].name, name) == 0;
    return n;
}

static void start(void) {
    fakeReset();
    gateway_init(fakeFinder, NULL, NULL);
    hooks_reset();
    fakeHandler = lua;
    memset(&game, 0, sizeof game);
    game.canDismantle = canDismantle;
    game.placementUpdate = placementUpdate;
    game.materialName = materialName;
    game.message = game.messageWithLog = game.messageD = message;
    game.mainBar = mainBar;
    game.guiInputManager = inputManager;
    game.guiMouseFocus = mouseFocus;
    game.guiWidgetName = nameOf;
    manager = (void *)0x10;
    focus = NULL;
    allowAnswer = 1; forceAnswer = 0; dismantleAnswer = 1; asked = 0;
    verifyAnswer = 1; verifyCalls = placeCalls = updateCalls = shown = mainBarCalls = 0;
}

static void dismantle(void) {
    start();
    dismantleOriginal = 1;
    CHECK(hook_can_dismantle((void *)1) == 1 && fakeEventCount == 0, "the game says yes: yes, the Lua is not asked");
    dismantleOriginal = 0;
    for (int i = 0; i < 11; i++) {
        CHECK(hook_can_dismantle((void *)1) == 1, "the game says no, the Lua yes: yes");
    }
    dismantleAnswer = 0;
    CHECK(hook_can_dismantle((void *)1) == 0, "the Lua says no too: no");
    fakeHandler = NULL;
    CHECK(hook_can_dismantle((void *)1) == 0, "no answer: the game's no");
}

static void clicks(void) {
    Preview p;
    unsigned char left = 1, right = 0;

    start();
    makePreview(&p, 1);
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(placeCalls == 1 && left == 0 && updateCalls == 0, "a click inside a town the Lua allows: placed, the click consumed");
    CHECK(fired("TownBuilder_ForcedPlacement") == 1, "...and the Lua told first");
    CHECK(fakeEvents[0].bools[0] == 1 && fakeEvents[0].bools[1] == 1, "...asked as a click inside a town");

    start();
    makePreview(&p, 1);
    p.bytes[PB_COLLISION_OK] = 0;
    p.bytes[PB_INDOORS_OK] = 1;
    left = 1;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(fakeEvents[0].bools[3] == 1, "refused on collision alone: the Lua is told so");

    start();
    makePreview(&p, 1);
    verifyAnswer = 0;
    for (int i = 0; i < 21; i++) {
        left = 1;
        hook_placement_update(&p, NULL, &right, &left);
    }
    CHECK(placeCalls == 0 && updateCalls == 21, "the game's final check says no, no force: the game handles the click");
    CHECK(fired("TownBuilder_PlacementRefused") == 20, "...the Lua told why (the first 20 times)");

    start();
    makePreview(&p, 1);
    verifyAnswer = 0;
    forceAnswer = 1;
    left = 1;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(placeCalls == 1, "...placed anyway when the Lua forces it");

    start();
    makePreview(&p, 1);
    allowAnswer = 0;
    left = 1;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(placeCalls == 0 && updateCalls == 1 && asked == 1, "the Lua says no: the game handles the click");

    start();
    makePreview(&p, 1);
    fakeHandler = NULL;
    left = 1;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(placeCalls == 0 && updateCalls == 1, "no Lua answer: the game handles the click");

    start();
    makePreview(&p, 0);
    left = 1;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(asked == 0 && updateCalls == 1, "not in a town and not blue: not a candidate, the Lua is not asked");

    start();
    makePreview(&p, 1);
    p.bytes[PB_BLOCKED_BUILDINGS] = 1;
    left = 1;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(asked == 0 && updateCalls == 1, "something in the way: not a candidate");

    start();
    makePreview(&p, 1);
    left = 0;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(asked == 1 && placeCalls == 0 && updateCalls == 1, "hovering, no click: asked, nothing placed");
    hook_placement_update(&p, NULL, &right, NULL);
    CHECK(updateCalls == 2, "no click state at all: the game's update");
}

static void gui(void) {
    Preview p;
    unsigned char left = 1, right = 0;

    start();
    makePreview(&p, 1);
    focus = (void *)0x20;
    makeString(&widgetName, "BuildButton");
    for (int i = 0; i < 41; i++) {
        left = 1;
        hook_placement_update(&p, NULL, &right, &left);
    }
    CHECK(asked == 0 && placeCalls == 0 && updateCalls == 41, "a click on the GUI: never placed, the Lua not asked");

    start();
    makePreview(&p, 1);
    manager = NULL;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(asked == 0 && updateCalls == 1, "MyGUI has no input manager: as if over the GUI");

    start();
    makePreview(&p, 1);
    game.guiInputManager = NULL;
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(asked == 0 && updateCalls == 1, "MyGUI not found: as if over the GUI");
}

static void colour(void) {
    Preview p;
    unsigned char left = 0, right = 0;

    start();
    makePreview(&p, 0);
    hook_material_name(PLACEMENT_OUTSIDE);
    CHECK(lastMaterial == PLACEMENT_OUTSIDE, "blue, nothing to place: stays blue");
    hook_placement_update(&p, NULL, &right, &left);
    CHECK(asked == 1, "...and the next update asks (blue means too close to a town)");
    for (int i = 0; i < 4; i++) hook_material_name(PLACEMENT_OUTSIDE);
    CHECK(lastMaterial == PLACEMENT_VALID, "the Lua allows it: green");
    for (int i = 0; i < 13; i++) hook_material_name(2);
    CHECK(lastMaterial == PLACEMENT_VALID, "...red too");

    start();
    for (int i = 0; i < 13; i++) hook_material_name(2);
    CHECK(lastMaterial == 2, "not placeable: the game's colour");
    hook_material_name(PLACEMENT_VALID);
    CHECK(lastMaterial == PLACEMENT_VALID, "green stays green");
}

static void messages(void) {
    MsvcString town, other;
    makeString(&town, "Can't build too close to another town.");
    makeString(&other, "Hello");

    start();
    for (int i = 0; i < 6; i++) hook_message(NULL, &town, 0);
    hook_message_with_log(NULL, &town, 0);
    hook_message_d(NULL, &town, 0);
    CHECK(shown == 0, "the town message is hidden while click placement is on");
    hook_message(NULL, &other, 0);
    hook_message_with_log(NULL, &other, 0);
    hook_message_d(NULL, &other, 0);
    hook_message(NULL, NULL, 0);
    CHECK(shown == 4, "every other message is shown");

    Preview p;
    unsigned char left = 0, right = 0;
    makePreview(&p, 1);
    allowAnswer = 0;
    hook_placement_update(&p, NULL, &right, &left);
    hook_message(NULL, &town, 0);
    CHECK(shown == 5, "the Lua said no to click placement: the town message is shown");
}

// ---- food runs: the game asks hasResidentHQ while it scores the food errand
static unsigned char hqOriginal;
static const void *askedTown;
static unsigned char lastHQ;
static unsigned char townHasHQ(const void *town, void *faction) { (void)town; (void)faction; return hqOriginal; }
static float scoreFood(void *ai, const void *subject, const void *position) {
    (void)ai; (void)subject; (void)position;
    lastHQ = hook_town_has_hq(askedTown, NULL);
    return 0.5f;
}
static float scoreFoodBase(void *ai, const void *subject, const void *position) {
    (void)ai; (void)subject; (void)position;
    lastHQ = hook_town_base_has_hq(askedTown, NULL);
    return 0.25f;
}

static void food(void) {
    static char bast, stack, other;
    start();
    game.townHasHQ = game.townBaseHasHQ = townHasHQ;
    game.scoreFood = scoreFood;
    game.scoreFoodAnimals = scoreFoodBase;
    hqOriginal = 0;
    gateway_connect();
    void *towns[] = { &bast, NULL, &stack };
    fakeCallObjects("TownBuilder_setFoodTowns", towns, 3);

    askedTown = &bast;
    CHECK(hook_score_food(NULL, NULL, NULL) == 0.5f && lastHQ == 1, "while the game scores the food errand: a town you built in counts");
    CHECK(hook_score_food_animals(NULL, NULL, NULL) == 0.25f && lastHQ == 1, "...in the animals' variant, and for TownBase too");
    askedTown = &stack;
    hook_score_food(NULL, NULL, NULL);
    CHECK(lastHQ == 1, "...every town named (an argument that is not a town is skipped)");
    askedTown = &other;
    hook_score_food(NULL, NULL, NULL);
    CHECK(lastHQ == 0, "a town not named: the game's answer");
    CHECK(hook_town_has_hq(&bast, NULL) == 0, "asked outside the food errand: the game's answer");
    hqOriginal = 1;
    CHECK(hook_town_has_hq(&other, NULL) == 1, "the game says yes: yes");
    hqOriginal = 0;
    askedTown = &bast;
    for (int i = 0; i < 6; i++) hook_score_food(NULL, NULL, NULL);
    CHECK(lastHQ == 1, "...every time (logged the first few)");

    fakeCallObjects("TownBuilder_setFoodTowns", towns, 0);
    hook_score_food(NULL, NULL, NULL);
    CHECK(lastHQ == 0, "an empty list: no town counts");

    static char many[70];
    void *list[70];
    for (int i = 0; i < 70; i++) list[i] = &many[i];
    fakeCallObjects("TownBuilder_setFoodTowns", list, 70);
    askedTown = &many[63];
    hook_score_food(NULL, NULL, NULL);
    CHECK(lastHQ == 1, "up to 64 towns");
    askedTown = &many[64];
    hook_score_food(NULL, NULL, NULL);
    CHECK(lastHQ == 0, "...and no more");
}

static void frame(void) {
    start();
    hook_main_bar(NULL);
    CHECK(mainBarCalls == 1 && fakeRegistered("TownBuilder_setAllow"), "each frame: the gateway connects, the game's update runs");
}

void test_hooks(void) {
    dismantle();
    clicks();
    gui();
    colour();
    messages();
    food();
    frame();
}
