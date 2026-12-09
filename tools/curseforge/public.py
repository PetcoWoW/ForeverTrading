# The CurseForge build of Wolf (Update 109, Jay: "beta should get everything ... one singular Wolf"): every feature,
# the farm study included. What differs: its prices and recipes come from Wolf's Den (its own addon on CurseForge, a
# required dependency, refreshed every 6 hours), so the hourly price file and the recipe list stay out of its own
# download; it never points to the companion; its home is CurseForge. (Wolf Lite v0.64-80, Wolf Beta 81-108.)
# Run by the release robot on a copy of the addon folder: python3 tools/curseforge/public.py <addon folder>
import os, re, sys
d = sys.argv[1]
# (Wolf's Den) the prices and recipes come from Wolf's Den (Data/Extra1.lua takes the Den's)
open(os.path.join(d, "Data", "Feed.lua"), "w").write(
    "-- Wolf on CurseForge: the prices come from Wolf's Den, and your own scans.\nlocal ADDON, FT = ...\nFT.FEED = FT.FEED or nil\n")
open(os.path.join(d, "Data", "Recipes.lua"), "w").write(
    "-- Wolf on CurseForge: every crafting recipe comes from Wolf's Den.\nlocal ADDON, FT = ...\n")
core = os.path.join(d, "Core.lua")
s = open(core).read()
assert "local PUBLIC = false" in s
s = s.replace("local PUBLIC = false", "local PUBLIC = true", 1)
open(core, "w").write(s)
toc = os.path.join(d, "WolfOfBootyBay.toc")
t = open(toc).read()
t = re.sub(r"(?m)^## X-Website:.*\n", "", t)
t = re.sub(r"(?m)^## X-Commit: (\w+)", r"## X-Commit: lite-\1", t)  # (never the companion's own: it puts that back)
open(toc, "w").write(t)
# the full Wolf's notes stay with it (the changelog names the farms; the README, the repository)
for f in ("CHANGELOG.md", "README.md"):
    if os.path.exists(os.path.join(d, f)): os.remove(os.path.join(d, f))
print("curseforge build:", d)
