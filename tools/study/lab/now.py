# Wolf's paper-trading lab: where the market stands, by kind of item (Dec 9, the raid-opening study).
#   price     each kind's median daily low against Nov 30 (items that sell 3+ a day), day by day
#   stock     what's listed (the hourly books' median that day) against Dec 5, the first day of books
#   sales     strict sales a day, Dec 1-3 against Dec 6-8
# Kinds from Wolf itself: the raid consumables and the raid materials (Raid & PvP), the leveling materials (the
# brain's candidates that levelers use, raid-driven ones out).
#   python3 tools/study/lab/now.py --history ~/labdata/history-us.json.gz --hours ~/labdata/arch/us-2026-12-hours.json.gz
import argparse, gzip, json, os, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, feedgen, flip

FIRST = 20787  # Nov 30
MEGA = (110, 111, 113, 114)
KINDS = r'''
local FT = ...
local F, B = FT.Futures, FT.Brain
local out = { consumables = {}, raidmats = {}, leveling = {} }
for _, x in ipairs(F.Consumables("all") or {}) do out.consumables[#out.consumables + 1] = x.id end
for _, x in ipairs(F.Materials(60) or {}) do if x.id then out.raidmats[#out.raidmats + 1] = x.id end end
for _, x in ipairs(F.EnchantMats and F.EnchantMats(20) or {}) do out.raidmats[#out.raidmats + 1] = x.id end
for _, id in ipairs(B.Candidates() or {}) do
  local profs = B.Profs(id)
  local raid = false
  local imp = B.Importance(id, nil)
  for _, t in ipairs(imp and imp.tags or {}) do if t == "raid" or t == "tier" then raid = true end end
  if next(profs) ~= nil and not raid then out.leveling[#out.leveling + 1] = id end
end
return out
'''


def kinds(H, day):
    import wolf
    now = day * 86400 + 20 * 3600
    w = wolf.Wolf(feedgen.build(H[110], day, now), now, 10 ** 9)
    r = w.lua.eval("function(...) " + KINDS + " end")(w.ns)
    out = {k: sorted(set(int(v) for v in r[k].values())) for k in ("consumables", "raidmats", "leveling")}
    out["raidmats"] = [i for i in out["raidmats"] if i not in set(out["consumables"])]
    return out


def dec(v):
    return [int(x, 36) for x in v.split(".")]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--hours", default=os.path.expanduser("~/labdata/arch/us-2026-12-hours.json.gz"))
    ap.add_argument("--last", type=int, default=20795)
    ap.add_argument("--out")
    a = ap.parse_args()
    H = data.load(a.history)
    K = kinds(H, a.last)
    print({k: len(v) for k, v in K.items()})
    days = list(range(FIRST, a.last + 1))
    res = {"path": {}, "stock": {}, "sales": {}, "movers": {}}
    for k, ids in K.items():
        path = []
        for d in days:
            rs = []
            for hid, h in H.items():
                for i in ids:
                    a0, b = h.low(i, FIRST), h.low(i, d)
                    if a0 and b and flip.per_day(h, i, FIRST + 3) >= 3:
                        rs.append(b / a0 - 1)
            path.append(round(st.median(rs) * 100, 1) if rs else None)
        res["path"][k] = path
        s1, s2 = [], []
        for hid, h in H.items():
            for i in ids:
                x = sum(h.sales(i, d)[0] for d in (20788, 20789, 20790))
                y = sum(h.sales(i, d)[0] for d in (20793, 20794, 20795))
                if x >= 9:
                    s1.append(x); s2.append(y)
        res["sales"][k] = (sum(s1), sum(s2), len(s1))
        # the week's biggest movers on the mega houses (sell 5+ a day)
        mv = []
        for hid in MEGA:
            h = H[hid]
            for i in ids:
                a0, b = h.low(i, FIRST), h.low(i, a.last)
                if a0 and b and flip.per_day(h, i, a.last) >= 5:
                    mv.append((b / a0 - 1, hid, i, a0, b))
        mv.sort()
        res["movers"][k] = {"down": mv[:6], "up": mv[-6:][::-1]}
    hours = json.load(gzip.open(a.hours))["houses"]
    for k, ids in K.items():
        sid = set(str(i) for i in ids)
        first, last = [], []
        for hid, items in hours.items():
            for item, hb in items.items():
                if item not in sid:
                    continue
                by = sorted((int(h), dec(v)) for h, v in hb.items())
                d0 = [x[1][4] for x in by if x[0] // 24 == 20792]
                d1 = [x[1][4] for x in by if x[0] // 24 == 20795]
                if len(d0) >= 12 and len(d1) >= 12 and st.median(d0) > 0:
                    first.append(st.median(d0)); last.append(st.median(d1))
        ratio = [b / a0 for a0, b in zip(first, last)]
        res["stock"][k] = (round((st.median(ratio) - 1) * 100, 1) if ratio else None, len(ratio),
                           round((sum(last) / sum(first) - 1) * 100, 1) if first else None)
    print("days", [data.day_str(d) for d in days])
    for k in K:
        print(f"\n{k}: price vs Nov 30 (median %): {res['path'][k]}")
        print(f"  listed Dec 8 vs Dec 5: median item {res['stock'][k][0]}%, all of it {res['stock'][k][2]}% ({res['stock'][k][1]} item-houses)")
        s = res["sales"][k]
        print(f"  strict sales Dec 1-3: {s[0]}, Dec 6-8: {s[1]} ({s[2]} item-houses)")
        for side in ("up", "down"):
            print(f"  {side}: " + "; ".join(f"{i}@{hid} {m:+.0%} ({a0}->{b})" for m, hid, i, a0, b in res["movers"][k][side]))
    if a.out:
        json.dump({"kinds": K, **{k: v for k, v in res.items() if k != "movers"},
                   "movers": {k: {s: [list(x) for x in v[s]] for s in v} for k, v in res["movers"].items()},
                   "days": days}, open(a.out, "w"))


if __name__ == "__main__":
    main()
