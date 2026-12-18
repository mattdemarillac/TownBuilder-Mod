// Copyright (C) 2026 Matthew de Marillac. GPL-3.0-or-later, see LICENSE.

// The native plugin's unit tests: its portable C (native/src/, all but plugin_win.c) on Linux, against fakes of the game, KenshiLua
// and the operating system. tests/native/run.sh builds and runs them with line coverage.
#include "fakes.h"

void test_gateway(void);
void test_hooks(void);
void test_report(void);

int main(void) {
    test_gateway();
    test_hooks();
    test_report();
    printf("native: %d checks, %d failed\n", checks, failures);
    return failures ? 1 : 0;
}
