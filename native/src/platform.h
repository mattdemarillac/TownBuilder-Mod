// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The little the portable code needs from the operating system. plugin_win.c implements it in the game; tests/native/fake_platform.c
// in the tests.
#ifndef TB_PLATFORM_H
#define TB_PLATFORM_H

// The calling thread's id.
unsigned long platform_thread_id(void);

#endif
