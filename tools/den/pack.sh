#!/usr/bin/env bash
# Wolf's Den, packed: tools/den/pack.sh <out dir> [prices file] [version]
# <out dir>/WolfDen: the TOC, the recipes (Wolf's Data/Recipes.lua, as WolfDen.RECIPE_DB), the daily prices (the
# robot's FEED_DEN_OUT file; without one, the empty Prices.lua) and Wolf's logo.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
OUT=$1; PRICES=${2:-}; VERSION=${3:-}
rm -rf "$OUT/WolfDen" && mkdir -p "$OUT/WolfDen"
cp "$ROOT/WolfDen/WolfDen.toc" "$ROOT/WolfDen/Prices.lua" "$OUT/WolfDen/"
for ext in tga blp png; do [ -f "$ROOT/media/logo.$ext" ] && cp "$ROOT/media/logo.$ext" "$OUT/WolfDen/logo.$ext"; done
python3 - "$ROOT/Data/Recipes.lua" "$OUT/WolfDen/Recipes.lua" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
import re
head = "local ADDON, FT = ...\n"
assert s.count(head) == 1, "Data/Recipes.lua: its start isn't what it was"
s = s.replace(head, "WolfDen = WolfDen or {}\n")
# its tables (RECIPE_DB, ENCHANT_DB, RECIPE_ITEMS): each FT.X = { at a line's start becomes WolfDen.X = {
s, n = re.subn(r"(?m)^FT\.([A-Z_]+) = \{", r"WolfDen.\1 = {", s)
assert n >= 1 and "FT." not in s, "Data/Recipes.lua: something besides its tables uses FT"
s = s.replace("-- Wolf of Booty Bay: every crafting recipe", "-- Wolf's Den: every crafting recipe", 1)
open(sys.argv[2], "w", encoding="utf-8").write(s)
PY
if [ -n "$PRICES" ]; then
  grep -q '^WolfDen.FEED = {$' "$PRICES" || { echo "pack: $PRICES isn't a Den price file" >&2; exit 1; }
  cp "$PRICES" "$OUT/WolfDen/Prices.lua"
fi
if [ -n "$VERSION" ]; then sed -i "s/^## Version: .*/## Version: $VERSION/" "$OUT/WolfDen/WolfDen.toc"; fi
echo "packed $OUT/WolfDen ($(du -sk "$OUT/WolfDen" | cut -f1) KB)"
