// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The game's memory as the hooks read it (Kenshi 1.0.65, offsets from KenshiLib's headers). Reads only; nothing here decides.
#ifndef TB_GAME_H
#define TB_GAME_H

#include <stddef.h>

// PreviewBuilding: the building under the cursor in build mode. Field offsets and vtable slots.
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

// getPlacementResultMaterialName's argument: the preview's colour
#define PLACEMENT_VALID 0    // green
#define PLACEMENT_OUTSIDE 1  // blue: "too close to a town"

unsigned char preview_flag(const void *preview, int offset);
void *vtable_slot(const void *self, int offset);
// Every check except the town one passes: nothing physically in the way. (The indoors flag is not required: it is 0 on ordinary
// open ground inside a town, where the game's own final check still accepts the placement.)
int preview_other_checks_pass(const void *preview);
// Inside a town's area (the game refuses every click there and shows the "too close" message).
int preview_inside_town(const void *preview);
// Refused on the collision flag alone (small buildings such as campfires inside a town): the game's final check may say no for that.
int preview_collision_only(const void *preview);
void preview_describe(const void *preview, char *out, size_t size);

// MSVC 2010 x64 std::string: a 16-byte inline buffer or a heap pointer, size at +0x10, capacity at +0x18.
const char *msvc_string_data(const void *str);
// Copies the string into out (NUL-terminated) and returns 1, or returns 0 if it is empty or does not fit.
int msvc_string_copy(const void *str, char *out, size_t size);

#endif
