#!/bin/sh
# Cross-compile the native plugin for Windows x64 (needs gcc-mingw-w64-x86-64). Output: ../TownBuilderNative.dll
# Warnings are errors (CI builds it the same way). The portable parts are unit-tested on Linux: tests/native/run.sh.
set -e
cd "$(dirname "$0")"
x86_64-w64-mingw32-gcc -std=gnu11 -O2 -Wall -Wextra -Wno-cast-function-type -Werror -shared -o "${1:-../TownBuilderNative.dll}" \
    src/plugin_win.c src/gateway.c src/hooks.c src/game.c src/report.c src/log.c src/native.def -static-libgcc -lwinhttp
