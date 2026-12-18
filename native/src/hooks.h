// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The game's functions this plugin hooks, where Lua cannot reach. Each hook reads what the game is doing, asks the Lua through the
// gateway (gateway.h), and applies the answer; none decides anything itself. plugin_win.c installs them and sets the originals.
#ifndef TB_HOOKS_H
#define TB_HOOKS_H

typedef unsigned char (*CanDismantleFn)(void *building);
typedef void (*PlacementUpdateFn)(void *preview, void *hit, unsigned char *rightUp, unsigned char *leftUp);
typedef unsigned char (*VerifyFn)(void *preview);
typedef void (*PlaceFinalFn)(void *preview);
typedef const void *(*MaterialNameFn)(int result);
typedef void (*MessageFn)(void *world, const void *message, unsigned char queued);
typedef void (*MainBarUpdateFn)(void *self);
typedef void *(*GuiInstanceFn)(void);
typedef void *(*GuiMouseFocusFn)(void *inputManager);
typedef const void *(*GuiWidgetNameFn)(void *widget);

// The originals the hooks call on (set by the hook install), and MyGUI's own "what is under the cursor" (InputManager).
typedef struct {
    CanDismantleFn canDismantle;              // Building::_NV_canDismantle
    PlacementUpdateFn placementUpdate;        // PreviewBuilding::_NV_buildingPlacementUpdate
    MaterialNameFn materialName;              // PreviewBuilding::getPlacementResultMaterialName
    MessageFn message, messageWithLog, messageD;  // GameWorld::showPlayerAMessage, _withLog, D
    MainBarUpdateFn mainBar;                  // MainBarGUI::_NV_update
    GuiInstanceFn guiInputManager;            // MyGUI::Singleton<InputManager>::getInstancePtr
    GuiMouseFocusFn guiMouseFocus;            // MyGUI::InputManager::getMouseFocusWidget
    GuiWidgetNameFn guiWidgetName;            // MyGUI::Widget::getName
} GameFunctions;

extern GameFunctions game;

// The game says a building cannot be dismantled (it stands in a town that is not your outpost): the Lua may say it can.
unsigned char hook_can_dismantle(void *building);
// Each frame in build mode: a click on a preview that only the town blocks places it, if the Lua says so.
void hook_placement_update(void *preview, void *hit, unsigned char *rightUp, unsigned char *leftUp);
// The preview's colour: green while a click would place it.
const void *hook_material_name(int result);
// The "Can't build too close to another town." message: hidden while click placement is on.
void hook_message(void *world, const void *message, unsigned char queued);
void hook_message_with_log(void *world, const void *message, unsigned char queued);
void hook_message_d(void *world, const void *message, unsigned char queued);
// Each UI frame, on the thread Lua runs on.
void hook_main_bar(void *self);

// Forgets the per-frame state and the log counters (a new game session, and the tests).
void hooks_reset(void);

#endif
