#!/usr/bin/env python3
"""(Update 124) Gathering routes for Wolf: one loop per zone for herbs and one for ore, written into
WolfData/Spots.lua (between the "routes" markers) as FT.ROUTES.

  python3 -I tools/gather/build.py <nodes.json from tools/gather/dump.py>

Each zone's nodes (Forever's own map positions; world positions put on the map by the zone's bounds where a node has
none) are grouped into stops (k-means, a stop every 8 nodes or so, 24 at most), and the stops joined into a loop
(nearest neighbour, then 2-opt). Shipped per route: the zone (uiMap), its kind, the loop's length in yards, a first
estimate of nodes an hour, what its nodes are (item, count, skill) and the stops (map x,y in thousandths). Wolf works
out gold an hour in game from today's prices and the character's skill; a player's own runs replace the estimate.

The estimate: the farm study's loops (WolfData/Spots.lua) found 35-45 nodes an hour; a route with the middle density
of nodes along its loop gets 42, a denser or sparser one more or fewer by the square root of how much (15 to 48).
"""
import os, sys, json, math, random

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = sys.argv[1]
SPOTS = os.path.join(ROOT, "WolfData", "Spots.lua")
BEGIN, END = "-- (Update 124) gathering routes: tools/gather/build.py writes from here", "-- routes end"

NODES = json.load(open(os.path.join(HERE, "nodes.json")))
r = json.load(open(SRC))
umap, umaa, items = r["umap"], r["umaa"], r["items"]

# the zones (uiMap kind 3) and where they sit in the world
zones = {}
def g(v, i):  # a Lua list read either way (a list, or a dict keyed "1", "2"...)
    return v[i - 1] if isinstance(v, list) else v[str(i)]
for v in umaa.values():
    m = int(g(v, 1))
    u = umap.get(str(m))
    if not u or u[2] != 3:
        continue
    zones[m] = {"name": u[0], "cont": int(g(v, 2)), "minx": g(v, 8), "miny": g(v, 9), "maxx": g(v, 11), "maxy": g(v, 12)}
for z in zones.values():
    z["w"] = z["maxy"] - z["miny"]   # yards across (the map's x)
    z["h"] = z["maxx"] - z["minx"]   # yards down (the map's y)

def to_map(cont, wx, wy):
    best = None
    for m, z in zones.items():
        if z["cont"] == cont and z["minx"] <= wx <= z["maxx"] and z["miny"] <= wy <= z["maxy"]:
            a = z["w"] * z["h"]
            if best is None or a < best[0]:
                best = (a, m, (z["maxy"] - wy) / z["w"], (z["maxx"] - wx) / z["h"])
    return best and best[1:]

def skill_of(name):
    return NODES["herbs"].get(name, NODES["ores"].get(name))

def kind_of(name):
    return "herb" if name in NODES["herbs"] else "ore"

# every node point: zone -> kind -> [(x, y, name)] (x, y: 0-1 on the zone's map)
points = {}
def add(m, x, y, name):
    if m not in zones or not (0 <= x <= 1 and 0 <= y <= 1):
        return
    points.setdefault(m, {}).setdefault(kind_of(name), []).append((x, y, name))
for k, name in r["obj"].items():
    if k in r["spz"]:
        for m, pts in r["spz"][k].items():
            for i in range(0, len(pts) - 1, 2):
                add(int(m), pts[i] / 1000, pts[i + 1] / 1000, name)
    elif k in r["spw"]:
        for lst in r["spw"][k]:
            cont = lst[0]
            for i in range(1, len(lst) - 1, 2):
                hit = to_map(cont, lst[i], lst[i + 1])
                if hit:
                    add(hit[0], hit[1], hit[2], name)

def dedupe(pts):
    seen, out = set(), []
    for x, y, n in pts:
        key = (n, round(x * 300), round(y * 300))
        if key not in seen:
            seen.add(key)
            out.append((x, y, n))
    return out

def kmeans(xy, k, seed=1):
    rnd = random.Random(seed)
    cs = rnd.sample(xy, k)
    for _ in range(25):
        groups = [[] for _ in cs]
        for p in xy:
            j = min(range(len(cs)), key=lambda i: (p[0] - cs[i][0]) ** 2 + (p[1] - cs[i][1]) ** 2)
            groups[j].append(p)
        cs = [(sum(p[0] for p in g) / len(g), sum(p[1] for p in g) / len(g)) if g else cs[i] for i, g in enumerate(groups)]
    return cs, [len(g) for g in groups]

def tour(cs):
    n = len(cs)
    d = lambda a, b: math.hypot(cs[a][0] - cs[b][0], cs[a][1] - cs[b][1])
    order, left = [0], set(range(1, n))
    while left:
        j = min(left, key=lambda b: d(order[-1], b))
        order.append(j)
        left.remove(j)
    better = True
    while better:
        better = False
        for i in range(1, n - 1):
            for j in range(i + 1, n):
                a, b, c, e = order[i - 1], order[i], order[j], order[(j + 1) % n]
                if d(a, c) + d(b, e) < d(a, b) + d(c, e) - 1e-9:
                    order[i:j + 1] = reversed(order[i:j + 1])
                    better = True
    return order

routes = []
for m in sorted(points):
    z = zones[m]
    for kind in ("herb", "ore"):
        pts = dedupe(points[m].get(kind, []))
        if len(pts) < 40:
            continue
        xy = [(x * z["w"], y * z["h"]) for x, y, _ in pts]
        k = max(6, min(24, len(xy) // 8))
        cs, sizes = kmeans(xy, k)
        keep = [i for i, s in enumerate(sizes) if s >= 3]
        cs = [cs[i] for i in keep]
        order = tour(cs)
        stops = [cs[i] for i in order]
        length = sum(math.hypot(stops[i][0] - stops[i - 1][0], stops[i][1] - stops[i - 1][1]) for i in range(len(stops)))
        dens = len(pts) / max(length, 1)
        count = {}
        for _, _, n in pts:
            count[n] = count.get(n, 0) + 1
        what = []
        for n, c in sorted(count.items(), key=lambda x: -x[1]):
            item = items.get(NODES["yields"][n])
            if item:
                what.append("%d:%d:%d" % (item, c, skill_of(n)))
        w = ";".join("%d,%d" % (round(x / z["w"] * 1000), round(y / z["h"] * 1000)) for x, y in stops)
        routes.append({"z": m, "zn": z["name"], "k": kind, "len": round(length), "dens": dens, "pts": len(pts),
                       "t": ",".join(what), "w": w})

# nodes an hour: the farm study's loops found 35-45 (WolfData/Spots.lua); a route as dense as the middle one gets 42,
# denser or sparser by the square root of how much, kept between 15 and 48
for kind in ("herb", "ore"):
    ds = sorted(x["dens"] for x in routes if x["k"] == kind)
    mid = ds[len(ds) // 2] if ds else 1
    for x in routes:
        if x["k"] == kind:
            x["rate"] = max(15, min(48, round(42 * math.sqrt(x["dens"] / mid))))
lines = [BEGIN, "-- (ForeverDB's node positions, GPL-3.0: see NOTICE.) FT.ROUTES[i] = { z = uiMap, zn = zone, k = herb/ore,",
         "-- len = a lap in yards, rate = nodes an hour (first estimate), pts = spawn points, t = \"item:points:skill,...\",",
         "-- w = \"x,y;...\" the stops (map thousandths) }", "FT.ROUTES = {"]
for x in routes:
    lines.append('    { z = %d, zn = "%s", k = "%s", len = %d, rate = %d, pts = %d, t = "%s", w = "%s" },' % (
        x["z"], x["zn"].replace('"', '\\"'), x["k"], x["len"], x["rate"], x["pts"], x["t"], x["w"]))
lines += ["}", END]
src = open(SPOTS, encoding="utf-8").read()
block = "\n".join(lines) + "\n"
if BEGIN in src:
    a = src.index(BEGIN)
    b = src.index(END, a) + len(END) + 1
    src = src[:a] + block + src[b:]
else:
    src = src.rstrip("\n") + "\n\n" + block
open(SPOTS, "w", encoding="utf-8").write(src)
print(len(routes), "routes:", sum(1 for x in routes if x["k"] == "herb"), "herb,", sum(1 for x in routes if x["k"] == "ore"), "ore ->", SPOTS)
for x in routes[:4]:
    print(" ", x["zn"], x["k"], x["pts"], "points,", x["len"], "yd,", x["rate"], "nodes/h,", x["t"][:60])
