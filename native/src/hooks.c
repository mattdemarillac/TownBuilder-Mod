// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
#include "hooks.h"

#include <stdio.h>
#include <string.h>

#include "game.h"
#include "gateway.h"
#include "log.h"

GameFunctions game;

static volatile int blueSeen = 0;      // the blue "too close" colour was asked for since the last placement update
static volatile int hoverCanForce = 0; // the preview under the cursor would be placed by a click
static char lastFlags[160] = "none";
static int dismantleLogs, flagLogs, clickLogs, refusedLogs, colourLogs, staleLogs, hiddenLogs, foodLogs;
static __thread int askingFood;        // this thread is inside the game's food-errand scoring

void hooks_reset(void) {
    blueSeen = hoverCanForce = 0;
    snprintf(lastFlags, sizeof lastFlags, "none");
    dismantleLogs = flagLogs = clickLogs = refusedLogs = colourLogs = staleLogs = hiddenLogs = foodLogs = 0;
    askingFood = 0;
}

// ---- dismantle

unsigned char hook_can_dismantle(void *building) {
    unsigned char result = game.canDismantle(building);
    int allow = 0;
    if (result || !gateway_dismantle_candidate(building, &allow) || !allow) return result;
    if (dismantleLogs < 10) {
        log_line("canDismantle(%llx): the game says no, the Lua says yes", (long long)building, 0, 0);
        dismantleLogs++;
    }
    return 1;
}

// ---- click placement inside towns

// The widget under the cursor (NULL = none), or (void *)1 if MyGUI cannot be asked: a menu click is also a left-click release, so a
// click is never placed while the cursor is (or may be) over the GUI.
static void *widgetUnderCursor(void) {
    if (!game.guiInputManager || !game.guiMouseFocus) return (void *)1;
    void *manager = game.guiInputManager();
    if (!manager) return (void *)1;
    return game.guiMouseFocus(manager);
}

static void logClick(void *widget) {
    if (flagLogs >= 40) return;
    log_line("click flags %lld (forcible=%lld overGui=%lld)", flagLogs, hoverCanForce, widget != NULL);
    char name[96] = "?";
    if (widget && widget != (void *)1 && game.guiWidgetName) msvc_string_copy(game.guiWidgetName(widget), name, sizeof name);
    if (widget) log_text("  widget under cursor: ", name);
    log_text("  ", lastFlags);
    flagLogs++;
}

static void logRefused(const unsigned char *preview) {
    char bytes[256];
    int len = 0;
    for (int i = 0x70; i < 0xA8; i++) len += snprintf(bytes + len, sizeof bytes - (size_t)len, "%02x%s", preview[i], (i % 8 == 7) ? " " : "");
    log_text("refused by the game's check, raw bytes 0x70..0xA7: ", bytes);
}

void hook_placement_update(void *preview, void *hit, unsigned char *rightUp, unsigned char *leftUp) {
    void *widget = widgetUnderCursor();
    int clicked = leftUp && *leftUp && widget == NULL;
    int inside = preview_inside_town(preview);
    int candidate = widget == NULL && preview_other_checks_pass(preview) && (inside || blueSeen);
    int allow = 0, force = 0;
    if (candidate) gateway_placement_candidate(preview, clicked, inside, blueSeen, preview_collision_only(preview), &allow, &force);
    hoverCanForce = candidate && allow;
    blueSeen = 0;
    preview_describe(preview, lastFlags, sizeof lastFlags);
    if (leftUp && *leftUp) logClick(widget);
    if (clicked && hoverCanForce) {
        unsigned char verified = ((VerifyFn)vtable_slot(preview, VT_PLACEMENT_VERIFICATION))(preview);
        if (clickLogs < 20) {
            log_line("click blocked by town: verification=%lld force=%lld", verified, force, 0);
            clickLogs++;
        }
        if (!verified && refusedLogs < 20) {
            // everything about the preview that could explain it: the raw flag bytes, and (through the Lua) the town and the building
            logRefused((const unsigned char *)preview);
            gateway_placement_refused(preview);
            refusedLogs++;
        }
        if (verified || force) {
            PlaceFinalFn placeFinal = (PlaceFinalFn)vtable_slot(preview, VT_PLACE_FINAL);
            gateway_forced_placement(preview);
            hoverCanForce = 0;
            placeFinal(preview); // may destroy the preview: do not touch it afterwards
            *leftUp = 0;
            return;
        }
    }
    game.placementUpdate(preview, hit, rightUp, leftUp);
}

const void *hook_material_name(int result) {
    if (result == PLACEMENT_OUTSIDE) blueSeen = 1;
    if (result != PLACEMENT_VALID && hoverCanForce) {
        if (colourLogs < 3) { log_line("preview colour: %lld -> valid (1=blue 2=red)", result, 0, 0); colourLogs++; }
        result = PLACEMENT_VALID;
    } else if (result != PLACEMENT_VALID && staleLogs < 12) {
        log_line("colour %lld stays (not forcible); last flags:", result, 0, 0);
        log_text("  ", lastFlags);
        staleLogs++;
    }
    return game.materialName(result);
}

// ---- the "too close to another town" message

static int hideTownMessage(const void *message) {
    char text[208];
    if (!gateway_click_placement_on()) return 0; // click placement is off: the game's normal message
    if (!msvc_string_copy(message, text, sizeof text) || !strstr(text, "too close to another town")) return 0;
    if (hiddenLogs < 5) { log_line("hid message: too close to another town", 0, 0, 0); hiddenLogs++; }
    return 1;
}

void hook_message(void *world, const void *message, unsigned char queued) {
    if (!hideTownMessage(message)) game.message(world, message, queued);
}

void hook_message_with_log(void *world, const void *message, unsigned char queued) {
    if (!hideTownMessage(message)) game.messageWithLog(world, message, queued);
}

void hook_message_d(void *world, const void *message, unsigned char queued) {
    if (!hideTownMessage(message)) game.messageD(world, message, queued);
}

// ---- food runs

float hook_score_food(void *ai, const void *subject, const void *position) {
    askingFood++;
    float score = game.scoreFood(ai, subject, position);
    askingFood--;
    return score;
}

float hook_score_food_animals(void *ai, const void *subject, const void *position) {
    askingFood++;
    float score = game.scoreFoodAnimals(ai, subject, position);
    askingFood--;
    return score;
}

static unsigned char hasHQ(HasResidentHQFn original, const void *town, void *faction) {
    unsigned char result = original(town, faction);
    if (result || !askingFood || !gateway_food_town(town)) return result;
    if (foodLogs < 5) {
        log_line("food run: town %llx counts as yours (you have built there)", (long long)town, 0, 0);
        foodLogs++;
    }
    return 1;
}

unsigned char hook_town_has_hq(const void *town, void *faction) { return hasHQ(game.townHasHQ, town, faction); }
unsigned char hook_town_base_has_hq(const void *town, void *faction) { return hasHQ(game.townBaseHasHQ, town, faction); }

// ---- every frame

void hook_main_bar(void *self) {
    gateway_frame();
    game.mainBar(self);
}
