#!/bin/sh
# Pre-upload check for the Lua scripts. Needs luajit (the game's own Lua) and python3.
#   1. every script parses (luajit -bl)
#   2. every global a script reads is provided by Lua, KenshiLua.dll, our native plugin, or our own scripts
#   3. each layer of scripts/townbuilder/ requires only the layers it may (tools/lint_layers.py)
#      and the native plugin registers and fires what the Lua side declares and handles (tools/lint_native.py)
#   4. the scripts against a mock KenshiLua world give the expected effects (tests/kenshi/check.sh; --update accepts a deliberate change)
cd "$(dirname "$0")/.." || exit 1
status=0
for f in $(find scripts tools -name '*.lua'); do
    if ! out=$(luajit -bl "$f" 2>&1 >/dev/null); then
        echo "SYNTAX $f: $out"; status=1
    fi
done
python3 -I tools/lint_globals.py || status=1
python3 -I tools/lint_layers.py || status=1
python3 -I tools/lint_native.py || status=1
tests/kenshi/check.sh || status=1
[ $status -eq 0 ] && echo "lint ok"
exit $status
