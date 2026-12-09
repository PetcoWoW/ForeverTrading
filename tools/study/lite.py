# Wolf Beta (Update 81; Wolf Lite from v0.64 to 80): the CurseForge build leaves the farm study out. Run by the release robot on a copy of the
# addon folder: two spots every guide already names stay as a sample (Farm it > Spots shows what it does), the
# dungeon run notes go. python3 tools/study/lite.py <addon folder>
import os, re, sys
d = sys.argv[1]
KEEP = ("Exiles", "Rocs")
# (the spots are Wolf Data's: beside the addon folder in a release, inside it in a checkout)
p = next(x for x in (os.path.join(d, "..", "WolfData", "Spots.lua"), os.path.join(d, "WolfData", "Spots.lua")) if os.path.exists(x))
lines = open(p).read().split("\n")
out = [l for l in lines if not l.startswith("    { n = ") or any(l.startswith('    { n = "%s"' % k) for k in KEEP)]
assert sum(1 for l in out if l.startswith("    { n = ")) == len(KEEP), "the sample spots"
open(p, "w").write("\n".join(out))
open(os.path.join(d, "Data", "Extra2.lua"), "w").write(
    "-- Wolf Beta: the dungeon run notes come with the full Wolf.\nlocal _, FT = ...\nFT.DUNGEON_FARMS = {}\n")
# (Wolf's Den) Wolf Beta's prices and recipes come from Wolf's Den, its own addon on CurseForge (a required
# dependency, updated daily): the hourly price file and the recipe list stay out of Beta's own download
# (Data/Extra1.lua takes the Den's)
open(os.path.join(d, "Data", "Feed.lua"), "w").write(
    "-- Wolf Beta: the prices come from Wolf's Den (daily), or your own scans.\nlocal ADDON, FT = ...\nFT.FEED = FT.FEED or nil\n")
open(os.path.join(d, "Data", "Recipes.lua"), "w").write(
    "-- Wolf Beta: every crafting recipe comes from Wolf's Den.\nlocal ADDON, FT = ...\n")
# (Update 90, Jay) the leveling routes are Wolf Beta's too: the routes are the public guide's; the farm study stays the full Wolf's
core = os.path.join(d, "Core.lua")
s = open(core).read()
assert "local LITE = false" in s
s = s.replace("local LITE = false", "local LITE = true", 1)
# (Update 86, Jay) big updates go to the companion only; Wolf Beta gets their fixes as a hotfix of the update it's
# on, labelled as one ("Update 85.6"): tools/curseforge/lite-version.txt says which ("0.85 6"; no file: the same
# update as the full Wolf)
asf = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "curseforge", "lite-version.txt")
if os.path.exists(asf):
    mm, hot = open(asf).read().split()[:2]
    s = re.sub(r'local RELEASE = "v\d+\.\d+', 'local RELEASE = "v' + mm, s, count=1)
    s = re.sub(r"local HOTFIX = \d+", "local HOTFIX = " + hot, s, count=1)
    toc0 = os.path.join(d, "WolfOfBootyBay.toc")
    t0 = open(toc0).read()
    t0 = re.sub(r"(?m)^## Version: \d+\.\d+", "## Version: " + mm, t0, count=1)
    open(toc0, "w").write(t0)
open(core, "w").write(s)
toc = os.path.join(d, "WolfOfBootyBay.toc")
t = open(toc).read()
t = re.sub(r"(?m)^## X-Website:.*\n", "", t)
t = re.sub(r"(?m)^## X-Commit: (\w+)", r"## X-Commit: lite-\1", t)  # (never the full one's: the companion puts that back)
t = re.sub(r"(?m)^## Title: (.*)$", lambda m: "## Title: " + m.group(1) + " Beta", t, count=1)
open(toc, "w").write(t)
# the full Wolf's notes stay with it (the changelog names the farms; the README, the repository)
for f in ("CHANGELOG.md", "README.md"):
    if os.path.exists(os.path.join(d, f)): os.remove(os.path.join(d, f))
print("beta:", d)
