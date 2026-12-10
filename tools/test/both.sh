#!/usr/bin/env bash
# (the cleanup, Dec 2026) The load test on both builds at once - Wolf, and the CurseForge build (tools/curseforge/
# public.py, with Wolf's Den) - one per CPU core. About 3 minutes for everything.
#   bash tools/test/both.sh                    every step
#   bash tools/test/both.sh "step,another"     only those steps (a few seconds)
#   WOLF_GOLDEN=1 bash tools/test/both.sh ...  rewrite the golden files from this run (Wolf's)
# Prints each build's errors and its slowest steps; exit 1 if either has an error.
cd "$(dirname "$0")/../.." || exit 1
REPO=$(pwd)
T=$(mktemp -d)
npm ls --prefix "$T/n" luaparse >/dev/null 2>&1 || npm i --silent --prefix "$T/n" luaparse >/dev/null 2>&1
python3 -c "import lupa" 2>/dev/null || pip install -q lupa --break-system-packages >/dev/null 2>&1
gunzip -c tools/test/feeds/hourly.lua.gz > "$T/hourly.lua"
gunzip -c tools/test/feeds/base.lua.gz > "$T/base.lua"
mkdir -p "$T/W"
git ls-files -co --exclude-standard | grep -v '\.new$' | tar -cf - -T - 2>/dev/null | (cd "$T/W" && tar -xf -)
cp -r "$T/W" "$T/B"
python3 "$T/W/tools/curseforge/public.py" "$T/B" >/dev/null
bash "$T/W/tools/den/pack.sh" "$T/den" >/dev/null
start=$(date +%s)
for v in W B; do
  ( WOLF_MS_SLACK=2 WOLF_DEN=$([ $v = B ] && echo "$T/den") WOLF_ONLY="$1" WOLF_SLOW=${WOLF_SLOW:-5} \
    python3 "$T/$v/tools/test/loadtest.py" "$T/$v" "$T/hourly.lua" "$T/base.lua" > "$T/out$v" 2>&1 ) &
done
# (Update 119) login memory and frames, as the game's memory list sees them: the peak with garbage, the slowest frame
if [[ -z "$1" ]]; then
  ( python3 "$T/W/tools/test/memtest.py" "$T/W" "$T/hourly.lua" --seconds 120 --top 0 \
      --budget-held 56000 --budget-peak 100000 --budget-frame 60 > "$T/outM" 2>&1; echo "exit $?" >> "$T/outM" ) &
fi
wait
fail=0
if [[ -f "$T/outM" ]]; then
  echo "Memory at login: $(grep -E "held after login" "$T/outM" | sed "s/^ *//"); $(grep -E "peak while running" "$T/outM" | sed "s/^ *//"); $(grep -E 'slowest frames' "$T/outM" | cut -d, -f1 | sed 's/^ *//')"
  grep -E "OVER BUDGET|ERRORS" "$T/outM" && fail=1
fi
for v in W B; do
  name=$([ $v = W ] && echo "Wolf" || echo "CurseForge build")
  e=$(grep -E 'errors, ' "$T/out$v" | tail -1)
  echo "$name: $e"
  grep -E "^ERROR" "$T/out$v" | sort | uniq -c | head -15
  grep -E "^SLOW" "$T/out$v" | head -5 | sed 's/^/  /'
  [[ "$e" == "0 errors, 0 distinct" ]] || fail=1
done
# the golden files a WOLF_GOLDEN run wrote: back into the repository
if [[ -n "$WOLF_GOLDEN" ]]; then cp "$T"/W/tools/test/*.txt "$REPO/tools/test/" 2>/dev/null; echo "goldens copied back"; fi
echo "both builds: $(( $(date +%s) - start ))s  (outputs in $T)"
exit $fail
