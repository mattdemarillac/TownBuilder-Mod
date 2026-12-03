#!/bin/sh
# Cross-compile the native plugin for Windows x64 (needs gcc-mingw-w64-x86-64). Output: ../plugin/TownBuilderNative.dll
set -e
cd "$(dirname "$0")"
x86_64-w64-mingw32-gcc -std=gnu11 -O2 -Wall -shared -o ../plugin/TownBuilderNative.dll native.c native.def -static-libgcc
