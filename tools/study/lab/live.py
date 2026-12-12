# Wolf's paper-trading lab: the five raid-opening trades, picked for today on one house (Dec 9 study).
# Reads the record to the last whole day and asks Wolf itself (Flip, Hold) where it has a call.
#   python3 tools/study/lab/live.py --house 110
import argparse, gzip, json, os, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, flip, invest, feedgen

CUT = 0.05


def g(c):
    c = int(round(c))
    gold, s, cc = c // 10000, (c // 100) % 100, c % 100
    return (f"{gold}g " if gold else "") + (f"{s}s" if s or gold else f"{cc}c") if gold or s else f"{cc}c"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--house", type=int, default=110)
    ap.add_argument("--day", type=int, default=20795)
    ap.add_argument("--out")
    a = ap.parse_args()
    H = data.load(data.default_path())
    h = H[a.house]
    D = a.day
    names = json.load(gzip.open(os.path.expanduser("~/labdata/arch/items-us.json.gz")))["items"]
    nm = lambda i: names.get(str(i), {}).get("n", str(i))
    now = json.load(open(os.path.expanduser("~/labdata/now.json")))
    tr = json.load(open(os.path.expanduser("~/labdata/trades.json")))
    out = {}

    # 2. sell into the launch: raid consumables and materials, up since Nov 30, selling
    rows = []
    for i in set(now["kinds"]["consumables"]) | set(now["kinds"]["raidmats"]):
        a0, b = h.low(i, 20787), h.low(i, D)
        pd = flip.per_day(h, i, D + 1)
        if a0 and b and pd >= 5:
            rows.append((b / a0 - 1, i, a0, b, pd))
    rows.sort(reverse=True)
    out["sell"] = [(nm(i), g(a0), g(b), f"{m:+.0%}", round(pd)) for m, i, a0, b, pd in rows[:8]]

    # 3. crafts: consumables 15%+ over their materials after the cut, 5+ sold a day
    crafts = [x for x in tr["live"]["craft"] if x[0] == a.house and names.get(str(x[1]), {}).get("c") == "Consumable"]
    crafts.sort(key=lambda x: -(x[2] * (1 - CUT) - x[3]) * min(x[5], 20))
    out["craft"] = [(nm(x[1]), g(x[3]), g(x[2]), f"{x[4]:+.0%}", round(x[5])) for x in crafts[:8]]

    # 4. buy the dump: raid materials that sell 5+ a day, and the price that would be 15% under their average
    watch = []
    for i in set(now["kinds"]["raidmats"]) | set(now["kinds"]["consumables"]):
        av = invest.avg14(h, i, D + 1)
        b = h.low(i, D)
        pd = flip.per_day(h, i, D + 1)
        if av and b and pd >= 5:
            watch.append((pd * b, i, b, av, av * 0.85, pd))
    watch.sort(reverse=True)
    out["dump"] = [(nm(i), g(b), g(av), g(trig), round(pd)) for _, i, b, av, trig, pd in watch[:8]]

    # 1 and 5: Wolf itself, this morning's feed
    import wolf
    nowt = (D + 1) * 86400 + 12 * 3600
    w = wolf.Wolf(feedgen.build(h, D + 1, nowt), nowt, 10 ** 9)
    ask = w.lua.eval("function(...) " + invest.ASK + " end")
    rows = [dict(r.items()) for r in ask(w.ns).values()]
    hold = [r for r in rows if r["lane"] == "hold" and r["signal"] == "STOCK"]
    out["hold"] = [(nm(r["id"]), g(r["price"] or 0), g(w.vendor(r["id"]) or 0), round(flip.per_day(h, r["id"], D + 1)))
                   for r in hold[:8]]
    browse = {}
    for i in h.items:
        lo, prev = h.low(i, D + 1), h.low(i, D)
        if lo and prev and lo <= prev * 0.8:
            q = max(1, round(flip.per_day(h, i, D + 1) * 0.5))
            browse[i] = {"p": lo, "q": q, "cheap": q}
    deals, cands = w.flip(browse, flip_max=40)
    deals = [d for d in deals if d.get("how", "resale") == "resale"]
    deals.sort(key=lambda d: -(d.get("gain") or 0))
    out["flip"] = [(nm(d["id"]), g(d["price"]), g(d["post"]), d["qty"], g(d.get("gain") or 0), d.get("conf")) for d in deals[:8]]
    for k, v in out.items():
        print(f"\n{k}")
        for r in v:
            print("  ", r)
    if a.out:
        json.dump(out, open(a.out, "w"))


if __name__ == "__main__":
    main()
