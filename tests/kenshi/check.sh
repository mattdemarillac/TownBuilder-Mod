#!/bin/sh
# Runs the scripts against the mock KenshiLua world and compares every side effect with expected.txt.
#   tests/kenshi/check.sh            compare
#   tests/kenshi/check.sh --update   accept the current output as expected
# Also fails if a hook raised an error (the trace file says ERROR).
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
(cd "$work" && luajit "$here/run.lua" "$root") > "$work/out.txt" 2>&1 || { cat "$work/out.txt"; echo "kenshi: run failed"; exit 1; }
if grep -q ERROR "$work/TownBuilder_trace.log" 2>/dev/null; then
    grep ERROR "$work/TownBuilder_trace.log"; echo "kenshi: a hook raised an error"; exit 1
fi
if [ "$1" = "--update" ]; then cp "$work/out.txt" "$here/expected.txt"; echo "kenshi: expected.txt updated"; exit 0; fi
if diff -u "$here/expected.txt" "$work/out.txt"; then echo "kenshi: ok ($(wc -l < "$work/out.txt") effects)"; else echo "kenshi: effects differ"; exit 1; fi
