#!/usr/bin/env python3
"""The leveling study (Update 69): checks every route step of routes.py against Forever's own data and prices it.

  python3 tools/study/leveling/study.py <forever-db checkout> <Data/Feed.lua of a release> > study.md

For each step: the recipe is in Forever's recipe list (Data/Recipes.lua, the Blizzard API's static-forever data) and
its materials there are the guide's; every material is a Forever item; what it costs at the two followed auction
houses (Normal Horde 114, PvP Alliance 110) at what it really sold for (the robot's 7 days), else what's listed.
Vendor materials are counted apart (the game tells the addon what a merchant asks). Writes markdown.
"""
import os, re, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from routes import ROUTES
from lupa import LuaRuntime

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
FDB = sys.argv[1] if len(sys.argv) > 1 else "/tmp/fdb2"
FEED = sys.argv[2] if len(sys.argv) > 2 else None
PROF = {"alchemy": 171, "blacksmithing": 164, "enchanting": 333, "engineering": 202, "leatherworking": 165,
        "tailoring": 197, "firstaid": 129, "cooking": 185}
NAME = {"alchemy": "Alchemy", "blacksmithing": "Blacksmithing", "enchanting": "Enchanting", "engineering": "Engineering",
        "leatherworking": "Leatherworking", "tailoring": "Tailoring", "firstaid": "First Aid", "cooking": "Cooking"}
# sold by vendors everywhere (the merchant's price is known in game)
VENDOR = {"Empty Vial", "Leaded Vial", "Crystal Vial", "Coarse Thread", "Fine Thread", "Silken Thread", "Heavy Silken Thread",
          "Rune Thread", "Salt", "Gray Dye", "Blue Dye", "Red Dye", "Black Dye", "Green Dye", "Orange Dye", "Bleach",
          "Weak Flux", "Strong Flux", "Mild Spices", "Hot Spices", "Soothing Spices", "Copper Rod", "Silver Rod", "Golden Rod",
          "Truesilver Rod", "Arcanite Rod", "Mote of Magic", "Simple Wood", "Maple Seed", "Stranglethorn Seed",
          "Refreshing Spring Water", "Bottle of Dalaran Noir", "Alterac Swiss"}
HOUSES = {114: "Normal Horde", 110: "PvP Alliance"}

# ---- Forever's items and recipes ----
lua = LuaRuntime(unpack_returned_tuples=True)
for f in sorted(x for x in os.listdir(os.path.join(FDB, "ForeverDB")) if x.endswith(".lua")):
    lua.execute(open(os.path.join(FDB, "ForeverDB", f), encoding="utf-8").read())
D = lua.globals().ForeverDB
byName = collections.defaultdict(list)
itemName = {}
for k, v in D.item.items():
    n = v[1]
    if n:
        byName[n].append(int(k))
        itemName[int(k)] = n

rec = collections.defaultdict(list)  # (prof, name) -> [(rid, out, qty, {mat: n})]
src = open(os.path.join(ROOT, "Data", "Recipes.lua"), encoding="utf-8").read()
for m in re.finditer(r'^\[(\d+)\]=\{(\d+),(\d+),([\d.]+),"((?:[^"\\]|\\.)*)"((?:,\d+,\d+)*)\}', src, re.M):
    rid, prof, out, qty, name, rest = int(m[1]), int(m[2]), int(m[3]), float(m[4]), m[5].replace('\\"', '"'), m[6]
    nums = [int(x) for x in rest.split(",") if x]
    mats = {nums[i]: nums[i + 1] for i in range(0, len(nums), 2)}
    rec[(prof, name)].append((rid, out, qty, mats))
dead = set(int(x) for x in re.findall(r"\[(\d+)\]=true", re.search(r"FT.SRC_DEAD = \{([^}]*)\}",
    open(os.path.join(ROOT, "WolfData", "Sources.lua"), encoding="utf-8").read()).group(1)))

# ---- prices: the feed's two houses ----
def b36(s): return int(s, 36) if s else None
price = {}
if FEED:
    text = open(FEED, encoding="utf-8").read()
    for hid in HOUSES:
        m = re.search(r"\[%d\] = \{ t = \d+.*?data = \"([^\"]*)\"" % hid, text)
        d = {}
        if m:
            for e in m[1].split(";"):
                if not e: continue
                i, rest = e.split("=")
                f = rest.split(",")
                p, q, n, sold, value, hours = (b36(x) for x in f[:6])
                d[int(i)] = {"p": p, "q": q or 0, "sold": sold or 0, "avg": (value / sold) if sold else None, "hours": hours or 0}
        price[hid] = d

def item_id(name):
    ids = byName.get(name, [])
    return ids[0] if ids else None

CUR = {"prof": None}
def made_cost(hid, iid, depth=0):
    """what one costs made yourself: its recipe's materials (vendor ones left out), per item made"""
    if depth > 3: return None
    for (p, n), v in rec.items():
        if p != CUR["prof"]: continue
        for rid, out, qty, rm in v:
            if out == iid:
                total = 0
                for m, c in rm.items():
                    if itemName.get(m) in VENDOR: continue
                    u, _ = unit_price(hid, m, depth + 1)
                    if u is None: return None
                    total += u * c
                return total / max(qty, 1)
    return None

def unit_price(hid, iid, depth=0):
    """(Update 69 study) the market's price, or making it when that's cheaper (bolts, oils, stones you make on the way)"""
    p, how = market_price(hid, iid)
    m = made_cost(hid, iid, depth)
    if m is not None and (p is None or m < p): return m, "made"
    return p, how

def market_price(hid, iid):
    e = price.get(hid, {}).get(iid)
    if not e: return None, "none listed"
    if e["sold"] >= 3 and e["avg"]:
        return min(e["avg"], e["p"] or e["avg"]), "sold"
    if e["p"]:
        return e["p"], ("listed" if e["q"] >= 5 else "thin")
    return None, "none listed"

def money(c):
    if c is None: return "?"
    g = c / 10000
    return ("%.0fg" % g) if g >= 10 else ("%.1fg" % g) if g >= 1 else ("%ds" % round(c / 100))

def check(prof, step):
    """problems with a step against Forever's data, and the step's cost per house"""
    frm, to, name, crafts, mats, where = step
    issues = []
    pid = PROF[prof]
    rs = rec.get((pid, name))
    if not rs and prof != "enchanting":
        # (a few guides write a recipe by what it makes)
        rs = [r for (p, n), v in rec.items() if p == pid for r in v if itemName.get(r[1]) == name] or None
    if not rs:
        if not (prof == "enchanting" and name.startswith("Enchant ")):
            issues.append("recipe not in Forever's recipe list")
    else:
        rid, out, qty, rm = rs[0]
        if rid in dead: issues.append("recipe can't be made in Forever (an item it needs or makes isn't in the game)")
        # (89.14) a step written without materials takes the recipe's own: nothing to compare
        want = {item_id(n): c / crafts for n, c in mats.items()} if mats is not None else {i: rm[i] for i in rm}
        for iid, per in want.items():
            if iid is None: continue
            have = rm.get(iid)
            if have is None: issues.append("Forever's recipe doesn't use %s" % itemName.get(iid, iid))
            elif abs(have * qty - per * qty) > 0.01 and abs(have - per) > 0.51:
                issues.append("%s: Forever's recipe takes %s each, the guide %s" % (itemName.get(iid), have, round(per, 2)))
        for iid in rm:
            if iid not in want: issues.append("the guide leaves out %s (%d each)" % (itemName.get(iid, iid), rm[iid]))
    if mats is None:
        # (89.14) the recipe's own reagents, by name, for the costing below
        mats = {itemName.get(i, str(i)): c * crafts for i, c in (rs[0][3].items() if rs else [])}
    cost, vend, thin = {}, [], set()
    for hid in HOUSES:
        total = 0
        for n, c in mats.items():
            if n in VENDOR:
                if hid == 114: vend.append(n)
                continue
            iid = item_id(n)
            if iid is None:
                issues.append("%s isn't a Forever item" % n) if hid == 114 else None
                continue
            p, how = unit_price(hid, iid)
            if p is None:
                thin.add(n + " (none listed)")
                continue
            if how == "thin": thin.add(n + " (few listed)")
            total += p * c
        cost[hid] = total
    return issues, cost, vend, thin

out = ["# The leveling study: every profession 1-300 in WoW Forever", "",
       "Main path: wow-professions.com's Forever guides. Deviations: Wowhead's Forever guides and the main guide's own alternatives. "
       "Each step checked against Forever's own recipe list (the Blizzard API's Forever data) and priced at today's prices "
       "(what it sold for in the robot's last 7 days, else listed) at Normal Horde and PvP Alliance. Vendor materials not counted.", ""]
for prof, r in ROUTES.items():
    CUR["prof"] = PROF[prof]
    out.append("## " + NAME[prof])
    out.append("")
    out.append("| Skill | Recipe | Crafts | Normal Horde | PvP Alliance | Check |")
    out.append("|---|---|---|---|---|---|")
    tot = {h: 0 for h in HOUSES}
    mains = []
    for st in r["main"]:
        issues, cost, vend, thin = check(prof, st)
        for h in HOUSES: tot[h] += cost[h]
        mains.append((st, cost))
        flag = "; ".join(issues + (["thin: " + ", ".join(sorted(thin))] if thin else [])) or "ok"
        out.append("| %d-%d | %s | %d | %s | %s | %s |" % (st[0], st[1], st[2], st[3], money(cost[114]), money(cost[110]), flag))
    out.append("| | **Total** | | **%s** | **%s** | |" % (money(tot[114]), money(tot[110])))
    out.append("")
    out.append("Deviations:")
    out.append("")
    for alt in r["alt"]:
        who, st = alt[0], alt[1:]
        issues, cost, vend, thin = check(prof, st)
        # the main steps the deviation replaces (overlapping its range), pro rata
        rep = {h: 0 for h in HOUSES}
        for mst, mc in mains:
            lo, hi = max(st[0], mst[0]), min(st[1], mst[1])
            if hi > lo and mst[1] > mst[0]:
                for h in HOUSES: rep[h] += mc[h] * (hi - lo) / (mst[1] - mst[0])
        cmp = []
        for h in HOUSES:
            d = cost[h] - rep[h]
            cmp.append("%s %s vs %s (%s)" % (HOUSES[h], money(cost[h]), money(rep[h]),
                       "cheaper by " + money(-d) if d < 0 else "dearer by " + money(d)))
        flag = "; ".join(issues + (["thin: " + ", ".join(sorted(thin))] if thin else []))
        out.append("- %d-%d %s x%d (%s, %s): %s%s" % (st[0], st[1], st[2], st[3], who, st[5], "; ".join(cmp),
                   (" - " + flag) if flag else ""))
    for n in r.get("notes", []):
        out.append("- Note: " + n)
    out.append("")
print("\n".join(out))
