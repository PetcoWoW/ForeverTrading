# Wolf's paper-trading lab: do prices drift toward where the anchors say they end up?
#
# (Dec 6, the forecast design: "forecast the destination, not the path") For every item, house and day, the anchors:
#   floor      what a vendor pays for one (nobody sells under it for long: they'd vendor it)
#   craft      what it costs to make, from its recipe at that day's material prices (a vendor's for vendor reagents):
#              a ceiling, as long as enough crafters know the recipe
#   peers      the same item's price on the four mega houses that day (the busiest markets find a level first)
# Then: where the price was outside an anchor, did it move toward it over the next 1 and 3 days, more than the plain
# guess "the price stays where it is"? Graded on the robot's daily lows (the cheapest 5% of what was listed), from
# Nov 30 (the days before aren't trustworthy).
#
#   python3 tools/study/lab/anchors.py --history ~/labdata/history-us.json.gz [--out ~/labdata/anchors.json]
import argparse, json, math, os, re, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, feedgen

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", ".."))
FIRST = 20787  # Nov 30 2026
MEGA = (110, 111, 113, 114)


def recipes():
    out = {}
    for line in open(os.path.join(ROOT, "Data", "Recipes.lua"), encoding="utf-8"):
        m = re.match(r'\[(\d+)\]=\{(\d+),(\d+),(\d+),"(?:[^"\\]|\\.)*"((?:,\d+,\d+)*)\}', line)
        if not m:
            continue
        made, n = int(m.group(3)), int(m.group(4))
        mats = [int(x) for x in m.group(5).strip(",").split(",")] if m.group(5) else []
        mats = list(zip(mats[0::2], mats[1::2]))
        if made and n and mats:
            out.setdefault(made, []).append((n, mats))
    return out


def vendor_data(H, day):
    """from Wolf itself: what a vendor pays for each item, and what a vendor sells it for (reagents)"""
    import wolf
    house = H[110]
    w = wolf.Wolf(feedgen.build(house, day, day * 86400 + 20 * 3600), day * 86400 + 20 * 3600, 10 ** 9)
    ids = set()
    for h in H.values():
        ids |= set(h.items)
    rec = recipes()
    for r in rec.values():
        for _, mats in r:
            ids |= {m for m, _ in mats}
    sell = w.lua.eval("function(FT, id) return FT.VendorSell(id) end")
    buy = w.lua.eval("function(FT, id) if FT.VendorItem(id) then return (FT.VendorBuy(id)) end end")
    vs, vb = {}, {}
    for i in ids:
        s = sell(w.ns, i)
        if s:
            vs[i] = s
        b = buy(w.ns, i)
        if b:
            vb[i] = b
    return vs, vb, rec


def craft_cost(house, item, day, rec, vb):
    best = None
    for n, mats in rec.get(item, []):
        cost = 0
        for m, k in mats:
            p = vb.get(m) or house.low(m, day)
            if not p:
                cost = None
                break
            cost += p * k
        if cost is not None:
            c = cost / n
            best = c if best is None else min(best, c)
    return best


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--out", default=None)
    a = ap.parse_args()
    H = data.load(a.history)
    last = max(max(h.sales_days()) for h in H.values())
    vs, vb, rec = vendor_data(H, last - 1)
    print(f"vendor sell prices {len(vs)}, vendor reagents {len(vb)}, crafted items {len(rec)}")
    days = list(range(FIRST, last))   # the last day is partial
    peers = {}
    for d in days:
        for hid in MEGA:
            for item in H[hid].items:
                p = H[hid].low(item, d)
                if p:
                    peers.setdefault((item, d), []).append(p)
    # cases: (anchor, side, k) -> list of (log move toward the anchor's side, naive error, anchored error, hit)
    cases = {}

    def add(key, p0, p1, target, alpha):
        # the anchored guess: part of the way from today's price toward the anchor
        guess = math.exp(math.log(p0) + alpha * (math.log(target) - math.log(p0)))
        naive = abs(math.log(p1) - math.log(p0))
        anch = abs(math.log(p1) - math.log(guess))
        hit = (p1 - p0) * (target - p0) > 0
        cases.setdefault(key, []).append((naive, anch, hit, math.log(p1 / p0) * (1 if target > p0 else -1)))

    for hid, house in H.items():
        size = "mega" if hid in MEGA else "other"
        for item in house.items:
            for d in days:
                p0 = house.low(item, d)
                if not p0:
                    continue
                n, _, _ = house.sales(item, d)
                for k, alpha in ((1, 0.25), (3, 0.5)):
                    if d + k >= last:
                        continue
                    p1 = house.low(item, d + k)
                    if not p1:
                        continue
                    v = vs.get(item)
                    if v and p0 < v * 0.95:
                        add(("under the vendor floor", "up", k, size), p0, p1, v, alpha)
                    c = craft_cost(house, item, d, rec, vb)
                    if c and p0 > c * 1.25:
                        add(("over the craft cost", "down", k, size), p0, p1, c, alpha)
                    if c and p0 < c * 0.8:
                        add(("under the craft cost", "up", k, size), p0, p1, c, alpha)
                    if hid not in MEGA:
                        ps = peers.get((item, d))
                        if ps and len(ps) >= 3:
                            m = st.median(ps)
                            if p0 > m * 1.25:
                                add(("over the mega houses", "down", k, size), p0, p1, m, alpha)
                            elif p0 < m * 0.8:
                                add(("under the mega houses", "up", k, size), p0, p1, m, alpha)
    print(f"{'anchor':26s} {'k':>2s} {'houses':6s} {'cases':>7s}  {'toward':>6s}  {'median move':>11s}  {'naive err':>9s}  {'anchored err':>12s}  better")
    out = {}
    for key in sorted(cases):
        xs = cases[key]
        if len(xs) < 30:
            continue
        naive = st.mean(x[0] for x in xs)
        anch = st.mean(x[1] for x in xs)
        hit = sum(x[2] for x in xs) / len(xs)
        mv = st.median(x[3] for x in xs)
        out["|".join(map(str, key))] = {"n": len(xs), "toward": hit, "move": mv, "naive": naive, "anchored": anch}
        print(f"{key[0]:26s} {key[2]:2d} {key[3]:6s} {len(xs):7d}  {hit:6.0%}  {mv * 100:+10.1f}%  {naive:9.3f}  {anch:12.3f}  "
              f"{(1 - anch / naive) * 100:+5.1f}%")
    # (the strength of each anchor's pull, fitted on the first half of the days, graded on the second half: the
    # guess is "the log price moves b times its log distance to the anchor", b per anchor and horizon, against
    # "it stays where it is". Craft cost from auction house materials only: vendor reagent prices aren't real yet)
    print()
    print("out of sample (fit on the early days, graded on the later ones):")
    print(f"{'anchor':22s} {'k':>2s} {'houses':6s} {'cases':>6s}  {'pull b':>6s}  {'naive err':>9s}  {'anchored':>8s}  better  right way")
    split = days[len(days) // 2]
    obs = {}
    for hid, house in H.items():
        size = "mega" if hid in MEGA else "other"
        for item in house.items:
            for d in days:
                p0 = house.low(item, d)
                if not p0:
                    continue
                c = craft_cost(house, item, d, rec, {}) if item in rec else None
                ps = peers.get((item, d)) if hid not in MEGA else None
                m = st.median(ps) if ps and len(ps) >= 3 else None
                for k in (1, 3):
                    if d + k >= last:
                        continue
                    p1 = house.low(item, d + k)
                    if not p1:
                        continue
                    y = math.log(p1 / p0)
                    for name, anchor in (("craft cost", c), ("mega houses", m)):
                        if anchor and abs(math.log(anchor / p0)) >= math.log(1.25):
                            obs.setdefault((name, k, size), []).append((d < split, math.log(anchor / p0), y))
                            # and split by house instead of by day (too few days yet for 3 days ahead): fit on the
                            # odd-numbered houses, grade on the even
                            obs.setdefault((name + " (by house)", k, size), []).append((hid % 2 == 1, math.log(anchor / p0), y))
    for key in sorted(obs):
        xs = obs[key]
        fit = [(x, y) for early, x, y in xs if early]
        test = [(x, y) for early, x, y in xs if not early]
        if len(fit) < 100 or len(test) < 100:
            continue
        # least absolute deviation would be fairer to outliers; a median of y/x is close and simple
        b = st.median(y / x for x, y in fit)
        b = max(0.0, min(1.0, b))
        naive = st.mean(abs(y) for x, y in test)
        anch = st.mean(abs(y - b * x) for x, y in test)
        right = sum(1 for x, y in test if y * x > 0) / len(test)
        out["oos|" + "|".join(map(str, key))] = {"n": len(test), "b": b, "naive": naive, "anchored": anch, "right": right}
        print(f"{key[0]:22s} {key[1]:2d} {key[2]:6s} {len(test):6d}  {b:6.2f}  {naive:9.3f}  {anch:8.3f}  {(1 - anch / naive) * 100:+5.1f}%  {right:6.0%}")
    if a.out:
        json.dump(out, open(a.out, "w"), indent=1)


if __name__ == "__main__":
    main()
