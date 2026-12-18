#!/bin/sh
# The native plugin's unit tests, with line coverage of its portable C (native/src/, all but plugin_win.c, which is only the Windows
# glue: symbol lookups, the hook install, the report's message box and HTTP post). Needs gcc and gcov. Fails below 100%.
#   tests/native/run.sh            run
#   COVER_VERBOSE=1 tests/native/run.sh   also list the lines not run
set -e
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
src="gateway hooks game report log"
for f in $src; do cp "$root/native/src/$f.c" "$work/"; done
cd "$work"
cflags="-std=gnu11 -O0 -g -Wall -Wextra -Werror -I$root/native/src"
for f in $src; do gcc $cflags --coverage -c "$f.c" -o "$f.o"; done
gcc $cflags -c "$here/fakes.c" "$here/test_gateway.c" "$here/test_hooks.c" "$here/test_report.c" "$here/main.c"
gcc --coverage -Wl,--wrap=malloc -o tests ./*.o
mkdir run && (cd run && ../tests)
total=0; ran=0
for f in $src; do
    gcov -n "$f.c" -o "$f.o" > /dev/null
    gcov "$f.c" -o "$f.o" > /dev/null
    lines=$(grep -cE '^ *([0-9]+\*?|#####):' "$f.c.gcov" || true)
    missed=$(grep -cE '^ *#####:' "$f.c.gcov" || true)
    total=$((total + lines)); ran=$((ran + lines - missed))
    if [ "$missed" -gt 0 ]; then
        echo "native coverage: $f.c misses $missed line(s)"
        [ -n "$COVER_VERBOSE" ] && grep -E '^ *#####:' "$f.c.gcov"
    fi
done
echo "native coverage: $ran/$total lines of native/src (portable)"
[ "$ran" -eq "$total" ]
