#!/usr/bin/env bash
# Every check, in one go: bash tools/test/run.sh   (quick: bash tools/test/run.sh quick - one load test only)
# Installs what it needs (luaparse, lupa) the first time. Prints a summary at the end; exit 1 if anything failed.
cd "$(dirname "$0")/../.." || exit 1
T=$(mktemp -d)
# (the cleanup) a copy of the files as they are now: an edit made while it runs can't mix into it
mkdir -p "$T/src" && git ls-files -co --exclude-standard | tar -cf - -T - 2>/dev/null | (cd "$T/src" && tar -xf -)
npm ls --prefix "$T/n" luaparse >/dev/null 2>&1 || npm i --silent --prefix "$T/n" luaparse >/dev/null 2>&1
export NODE_PATH="$T/n/node_modules"
python3 -c "import lupa" 2>/dev/null || pip install -q lupa --break-system-packages >/dev/null 2>&1
gunzip -c tools/test/feeds/hourly.lua.gz > "$T/hourly.lua"
gunzip -c tools/test/feeds/base.lua.gz > "$T/base.lua"
cd "$T/src" || exit 1
fail=0
line() { printf '%-28s %s\n' "$1" "$2"; }
node tools/test/luacheck.js . >"$T/lc.txt" 2>&1 && line "lua syntax" ok || { line "lua syntax" FAIL; cat "$T/lc.txt"; fail=1; }
node tools/test/latelocal.js . >"$T/ll.txt" 2>&1 && line "locals in order" ok || { line "locals in order" FAIL; cat "$T/ll.txt"; fail=1; }
node tools/test/audit.js . >"$T/au.txt" 2>&1 && line "audit" ok || { line "audit" FAIL; tail -5 "$T/au.txt"; fail=1; }
# (the cleanup, Dec 2026) dead code (a value or function nothing uses: where a disconnected feature hides), and every
# formatted message's values
node tools/test/dead.js . >"$T/dd.txt" 2>&1 && line "no dead code" ok || { line "no dead code" FAIL; cat "$T/dd.txt"; fail=1; }
node tools/test/formats.js . >"$T/fm.txt" 2>&1 && line "message values" ok || { line "message values" FAIL; cat "$T/fm.txt"; fail=1; }
node tools/test/multret.js . >"$T/mr.txt" 2>&1 && line "second returns" ok || { line "second returns" FAIL; cat "$T/mr.txt"; fail=1; }
# (the price robot and its tests live in the private PetcoWoW/WolfRobot since Dec 8, 2026)
# every item that trades has a source (tools/sources/build.py writes the list of the ones it can't place)
g=$(head -1 tools/sources/gaps.txt 2>/dev/null | grep -oE "[0-9]+$")
if [[ "$g" == "0" ]]; then line "item sources: no gaps" ok; else line "item sources: no gaps" FAIL; sed -n 2,20p tools/sources/gaps.txt; fail=1; fi
# (Update 77) the numbers against the market: vendor items, craft costs, the brain, lists not near-empty
python3 tools/test/truth.py . "$T/hourly.lua" >"$T/tr.txt" 2>&1 && line "truth checks" ok || { line "truth checks" FAIL; grep -E "TRUTH FAIL|^truth" "$T/tr.txt" | head -12; fail=1; }
# the load test in each look and text size, and without the hourly feed: two at a time (one per CPU core)
load() { # look text feed label out
  WOLF_MS_SLACK=${SLACK:-2} WOLF_LOOK=$1 WOLF_TEXT=$2 python3 tools/test/loadtest.py . "$3" >"$5" 2>&1
}
judge() { # out label
  local e l
  e=$(grep -E "errors, " "$1" | tail -1); l=$(grep -E "^layout:" "$1" | tail -1)
  if [[ "$e" == "0 errors, 0 distinct" && "$l" == *"0 overlapping text pairs, 0 texts cut short"* ]]; then line "$2" ok
  else line "$2" FAIL; grep -E "^ERROR|^(OVERLAP|CUT|SPILL|OUT|LOOSE)|MS OVER" "$1" | sort | uniq -c | head -60; fail=1; fi
}
if [[ "$1" == "quick" ]]; then
  load classic 0 "$T/hourly.lua" "" "$T/lt1.txt"; judge "$T/lt1.txt" "load test"
else
  load classic 0 "$T/hourly.lua" "" "$T/lt1.txt" & load classic 2 "$T/hourly.lua" "" "$T/lt2.txt" & wait
  judge "$T/lt1.txt" "load test classic, text 0"; judge "$T/lt2.txt" "load test classic, text 2"
  load dark 0 "$T/hourly.lua" "" "$T/lt3.txt" & load dark 2 "$T/hourly.lua" "" "$T/lt4.txt" & wait
  judge "$T/lt3.txt" "load test dark, text 0"; judge "$T/lt4.txt" "load test dark, text 2"
  # (alone: its speed test keeps the exact budgets - the paired runs get twice the room, the other one's work being noise)
  SLACK=1 load classic 0 "$T/base.lua" "" "$T/lt5.txt"; judge "$T/lt5.txt" "load test, no hourly feed (exact speed budgets)"
fi
rm -rf "$T"
[[ $fail == 0 ]] && echo "ALL GOOD" || echo "SOMETHING FAILED"
exit $fail
