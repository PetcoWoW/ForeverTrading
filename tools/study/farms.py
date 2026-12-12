# The farm study v2 (v0.63): where to farm, from the data first.
#   Mobs: cMaNGOS's whole loot tables (coin, vendor loot and grays, what trades) and spawn/respawn times; ForeverDB's
#   zones (its spawn points per zone: how many there are in one place) and skinning tables. Gold an hour at what
#   things actually sell for (the price robot's hour-by-hour sales; a listing only when nothing's been seen to sell,
#   at 60% for gear and patterns), with the auction house's cut.
#   Nodes: ForeverDB's gathering nodes (herbs, ore) per zone and what a node gives.
# python3 tools/study/farms.py <forever-db> <Feed.lua> <cMaNGOS dump.sql.gz> <out.json>
import collections, json, os, re, sys
from lupa import LuaRuntime, lua_type

FDB, FEED, CDB, OUT = sys.argv[1:5]
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sources"))
from cmangos import CMaNGOS

lua = LuaRuntime(unpack_returned_tuples=True)
for folder in ("ForeverDB", "ForeverDB_Full"):
    for f in sorted(os.listdir(os.path.join(FDB, folder))):
        if f.endswith(".lua"):
            lua.execute(open(os.path.join(FDB, folder, f), encoding="utf-8").read())
G = lua.globals()
D, F = G.ForeverDB, G.ForeverDBFull
T = lambda x: dict(x.items()) if lua_type(x) == "table" else x
umap = {int(k): T(v).get(1) for k, v in D.umap.items()}

def zone_points(key):
    """[(points, zone)] most first: where a creature or object stands in the open world"""
    z = F.spz[key] if F.spz else None
    out = collections.Counter()
    for m, pts in (z.items() if z is not None else []):
        name = umap.get(int(m))
        if name:
            out[name] += len(T(pts) or {})
    return out.most_common()

def pairs_list(x):
    t = T(x) or {}
    vals = [t[k] for k in sorted(t)]
    return [(vals[i], vals[i + 1]) for i in range(0, len(vals) - 1, 2)]

# ---- prices: what sells (the robot's sales), else the listing ------------------------------------------------
B36 = lambda s: int(s, 36) if s else 0
listed, soldv, soldn, hours = collections.defaultdict(list), collections.Counter(), collections.Counter(), collections.Counter()
for m in re.finditer(r'data = "([^"]*)"', open(FEED, encoding="utf-8").read()):
    for part in m.group(1).split(";"):
        mm = re.match(r"(\d+)=([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*)", part)
        if not mm:
            continue
        i = int(mm.group(1))
        p = B36(mm.group(2))
        if p:
            listed[i].append(p)
        soldn[i] += B36(mm.group(5)); soldv[i] += B36(mm.group(6)); hours[i] = max(hours[i], B36(mm.group(7)))
listed = {i: sorted(v)[len(v) // 2] for i, v in listed.items()}
cm = CMaNGOS(CDB, FDB)
CUT = 0.05
def worth(i):
    """(copper a piece after the cut, how) - what it sells for"""
    it = cm.items.get(i) or {}
    vendor = it.get("sellprice") or 0
    if it.get("quality") == 0 or it.get("bonding") == 1 or i not in listed:
        return vendor, "vendor"
    p = listed[i]
    if soldn[i] >= 2:
        v = min(p, soldv[i] / soldn[i])
        how = "sold"
    elif it.get("class") in (2, 4, 9):
        v, how = p * 0.6, "listed (no sale seen)"
    else:
        v, how = p, "listed"
    v = v * (1 - CUT)
    return (max(v, vendor), how) if v >= vendor else (vendor, "vendor")

def per_day(i):
    return soldn[i] / max(1.0, hours[i] / 24.0) if hours[i] else 0

# ForeverDB's skinning: item -> { npc, chance (per 10000), ... }; turned around: npc -> [(item, chance)]
skin_of = collections.defaultdict(list)
for k, v in (F.skin.items() if F.skin is not None else []):
    for npc, ch in pairs_list(v):
        skin_of[int(npc)].append((int(k), ch))

# ---- mobs ---------------------------------------------------------------------------------------------------
BAD = re.compile(r"(?i)guard|peacekeeper|trigger|\(|dummy|totem|invisible|bunny|target|grunt|sentinel|watchman|defender|spirit healer")
JACKPOT, JACKPOT_P = 20000, 0.05
mobs = []
for n, c in cm.ctpl.items():
    sp = cm.sp.get(n)
    if not sp or c["npcflags"] or c["creaturetype"] == 8 or c["rank"] in (2, 3, 4) or BAD.search(c["name"] or ""):
        continue
    lv = c["minlevel"] or 1
    if lv > 60 or re.search(r"(?i)anubisath|colossal|qiraji|stormpike|frostwolf", c["name"] or ""):
        continue
    zp = zone_points("c%d" % n)
    if not zp:
        continue
    zone, pts = zp[0]
    if zone == "Alterac Valley" or pts < 6:
        continue
    f = cm.mob(n, set(listed))
    if not f:
        continue
    spawns, resp, floor, trade = f
    elite = c["rank"] == 1
    kph = min(30 if elite else 90, pts * 3600.0 / max(resp, 60))
    # coin: ForeverDB's (measured on Forever: its average), else cMaNGOS's range
    g = F.gold[n] if F.gold else None
    coin = (T(g).get(1) or 0) if g is not None else ((c["minlootgold"] or 0) + (c["maxlootgold"] or 0)) / 2.0
    floor = floor - ((c["minlootgold"] or 0) + (c["maxlootgold"] or 0)) / 2.0 + coin
    vendor_loot = floor - coin
    steady_trade, jackpot, notable = 0.0, 0.0, []
    for i, e in trade.items():
        w, how = worth(i)
        v = w * e
        if e < JACKPOT_P and w >= JACKPOT:
            jackpot += v
        else:
            steady_trade += v
        if v * kph >= 5000:
            notable.append((v * kph, i, e, how))
    notable.sort(reverse=True)
    # skinning (ForeverDB's skinning tables): ~1 skin a skinnable kill, a little slower (~15%)
    skin, skin_items = 0.0, {}
    for i, ch in skin_of.get(n, []):
        w, _ = worth(i)
        skin += w * ch / 10000.0
        skin_items[i] = round(ch / 10000.0 * 0.85, 4)   # (skinning a kill takes a moment: ~15% fewer kills)
    mobs.append({
        "id": n, "name": c["name"], "level": "%d-%d" % (lv, c["maxlevel"] or lv), "lv": lv, "elite": elite,
        "zone": zone, "points": pts, "respawn": resp, "kph": round(kph),
        "coin_h": round(coin * kph), "vendor_h": round(vendor_loot * kph), "trade_h": round(steady_trade * kph),
        "steady_h": round((coin + vendor_loot + steady_trade) * kph), "rare_h": round(jackpot * kph),
        "skin_h": round(skin * kph * 0.85), "items": {i: round(e, 5) for i, e in trade.items() if e >= 0.0005}, "skin": skin_items, "notable": [(cm.items.get(i, {}).get("name"), round(v), round(e, 4), how) for v, i, e, how in notable[:4]],
    })

# ---- nodes --------------------------------------------------------------------------------------------------
nodes = []
# ForeverDB's object drops: item -> { object, chance, ... }; turned around: object -> [(item, chance)]
odrop_of = collections.defaultdict(list)
for k, v in (F.odrop.items() if F.odrop is not None else []):
    for obj, ch in pairs_list(v):
        odrop_of[int(obj)].append((int(k), ch))
for k, v in D.obj.items():
    name = T(v).get(1) or ""
    if not re.search(r"(?i)vein|deposit|^(peacebloom|silverleaf|earthroot|mageroyal|briarthorn|stranglekelp|bruiseweed|wild steelbloom|grave moss|kingsblood|liferoot|fadeleaf|goldthorn|khadgar's whisker|wintersbite|firebloom|purple lotus|arthas' tears|sungrass|blindweed|ghost mushroom|gromsblood|golden sansam|dreamfoil|mountain silversage|plaguebloom|icecap|black lotus)$", name):
        continue
    key = "o%s" % k
    zp = zone_points(key)
    drops = odrop_of.get(int(k), [])
    per_node = 0.0
    for i, ch in drops:
        w, _ = worth(int(i))
        # (a node gives a few: ~2.5 ore a vein, ~1.6 herbs a plant, besides its gems)
        per_node += w * ch / 10000.0 * ((2.5 if re.search(r"(?i)vein|deposit", name) else 1.6) if ch >= 5000 else 1)
    items = {}
    for i, ch in drops:
        items[int(i)] = round(ch / 10000.0 * ((2.5 if re.search(r"(?i)vein|deposit", name) else 1.6) if ch >= 5000 else 1), 4)
    for zone, pts in zp[:3]:
        if pts >= 8:
            nodes.append({"node": name, "zone": zone, "points": pts, "per_node": round(per_node), "items": items})

json.dump({"mobs": mobs, "nodes": nodes}, open(OUT, "w"))
print("mobs %d, node spots %d" % (len(mobs), len(nodes)))
