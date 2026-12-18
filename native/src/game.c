// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.
#include "game.h"

#include <stdio.h>
#include <string.h>

unsigned char preview_flag(const void *preview, int offset) {
    return *((const unsigned char *)preview + offset);
}

void *vtable_slot(const void *self, int offset) {
    return *(void *const *)(*(const char *const *)self + offset);
}

int preview_other_checks_pass(const void *p) {
    return preview_flag(p, PB_CHARACTERS_OK) && preview_flag(p, PB_FLOOR_OK) && preview_flag(p, PB_SLOPE_OK)
        && preview_flag(p, PB_NODES_OK) && preview_flag(p, PB_VALID_GROUND) && !preview_flag(p, PB_BLOCKED_BUILDINGS);
}

int preview_inside_town(const void *p) {
    return *(void *const *)((const char *)p + PB_IN_TOWN) != NULL;
}

int preview_collision_only(const void *p) {
    return !preview_flag(p, PB_COLLISION_OK) && preview_flag(p, PB_INDOORS_OK);
}

void preview_describe(const void *p, char *out, size_t size) {
    snprintf(out, size, "inTown=%d coll=%d chars=%d floor=%d indoors=%d slope=%d nodes=%d blocked=%d ground=%d",
        preview_inside_town(p), preview_flag(p, PB_COLLISION_OK), preview_flag(p, PB_CHARACTERS_OK), preview_flag(p, PB_FLOOR_OK),
        preview_flag(p, PB_INDOORS_OK), preview_flag(p, PB_SLOPE_OK), preview_flag(p, PB_NODES_OK),
        preview_flag(p, PB_BLOCKED_BUILDINGS), preview_flag(p, PB_VALID_GROUND));
}

const char *msvc_string_data(const void *str) {
    unsigned long long capacity = *(const unsigned long long *)((const char *)str + 0x18);
    return capacity >= 16 ? *(const char *const *)str : (const char *)str;
}

int msvc_string_copy(const void *str, char *out, size_t size) {
    if (!str) return 0;
    const char *data = msvc_string_data(str);
    unsigned long long length = *(const unsigned long long *)((const char *)str + 0x10);
    if (!data || length == 0 || length >= size) return 0;
    memcpy(out, data, (size_t)length);
    out[length] = 0;
    return 1;
}
