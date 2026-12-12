#!/usr/bin/env python3
"""(Update 124) Every herb and ore node's spawns, from ForeverDB, for tools/gather/build.py.

  python3 -I tools/gather/dump.py <forever-db checkout> <out.json>

ForeverDB (github.com/foreverfraddons/forever-db, GPL-3.0): spz (Forever's own map positions, per uiMap, 0-1000),
spw (world positions, per continent, for the nodes with no map positions), umap (map names and kinds) and umaa
(where each map sits in the world, in yards). The node names, skills and what each yields: tools/gather/nodes.json
(Classic's, the same on Forever).
"""
import os, sys, json
from lupa import LuaRuntime, lua_type

FDB, OUT = sys.argv[1], sys.argv[2]
HERE = os.path.dirname(os.path.abspath(__file__))
lua = LuaRuntime(unpack_returned_tuples=True)
for d in ["ForeverDB", "ForeverDB_Full"]:
    for f in sorted(os.listdir(os.path.join(FDB, d))):
        if f.endswith(".lua"):
            lua.execute(open(os.path.join(FDB, d, f), encoding="utf-8").read())
G = lua.globals()
D, F = G.ForeverDB, G.ForeverDBFull

def py(x):
    if lua_type(x) == "table":
        ks = list(x.keys())
        if ks and all(isinstance(k, int) for k in ks) and sorted(ks) == list(range(1, len(ks) + 1)):
            return [py(x[k]) for k in sorted(ks)]
        return {str(k): py(v) for k, v in x.items()}
    return x

NODES = json.load(open(os.path.join(HERE, "nodes.json")))
want = set(NODES["herbs"]) | set(NODES["ores"])
objs = {}
for k, v in D.obj.items():
    n = v if lua_type(v) != "table" else v[1]
    if n in want:
        objs[str(k)] = n
out = {"obj": objs, "spw": {}, "spz": {}}
for key, src in [("spw", D.spw), ("spz", F.spz)]:
    for k in objs:
        for cand in ["o" + k, int(k), k]:
            v = src[cand]
            if v is not None:
                out[key][k] = py(v)
                break
out["umap"] = py(D.umap)
out["umaa"] = {k: py(v) for k, v in D.umaa.items()}
items = {}
for k, v in D.item.items():
    n = v[1] if lua_type(v) == "table" else None
    if n:
        items.setdefault(n, int(k))
out["items"] = {n: items.get(n) for n in set(NODES["yields"].values())}
json.dump(out, open(OUT, "w"))
print(len(objs), "node objects;", len(out["spz"]), "with map positions,", len(out["spw"]), "with world positions")
