#!/bin/sh
# Line coverage of scripts/: runs the scenario (tests/kenshi/run.lua) and every unit test (tests/kenshi/unit/*.lua), each in a
# fresh luajit in an empty folder, with tests/coverage/hook.lua recording the lines, then reports. Exit 0 only at 100%.
#   tests/coverage/run.sh                 the files below 100%
#   COVER_VERBOSE=1 tests/coverage/run.sh  and their missed lines
#   COVER_ONLY=outpost_ tests/coverage/run.sh   only the scenario and the unit tests whose name starts with outpost_
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
n=0
for test in "$root/tests/kenshi/run.lua" "$root"/tests/kenshi/unit/*.lua; do
    [ -f "$test" ] || continue
    case "$test" in */unit/*) case "$(basename "$test")" in "${COVER_ONLY:-}"*) ;; *) continue ;; esac ;; esac
    n=$((n + 1))
    mkdir "$work/$n"
    (cd "$work/$n" && COVER_OUT="$work/hits.$n" luajit -e "dofile('$here/hook.lua')" "$test" "$root") > "$work/out.$n" 2>&1 \
        || { cat "$work/out.$n"; echo "coverage: $(basename "$test") failed"; exit 1; }
done
luajit "$here/report.lua" "$root" "$work"/hits.*
