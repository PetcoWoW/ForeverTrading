# Wolf's paper-trading lab: the raid-opening trades (Dec 9 study), each tested on the record and picked for today.
#   stock     pre-raid stocking: buy the raid consumables and raid materials (Wolf's pre-raid study lists, Nov 26 -
#             known before, no hindsight) on Dec 2, sell them down into the run-up (to Dec 8)
#   chain     a finished item rising (its low up 25%+ in 3 days, 5+ sold a day) whose material hasn't moved yet (up
#             5% or less, 3+ sold a day): buy the material, sell it down (Jay's Light Feather logic)
#   craft     buy the materials, make it, sell it: product after the cut 15%+ over what the materials cost (vendor
#             reagents at the vendor's price), 5+ products sold a day; sold down from the next day
# Every buy goes through the lab's realism: a dip is bought only if it's still there (about a third), at most half a
# day's sales of it; selling is a share of what really sells, never under what it cost (invest.py).
#   python3 tools/study/lab/trades.py --history ~/labdata/history-us.json.gz
import argparse, json, os, random, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, flip, invest, anchors, phases

ALL = invest.ALL
MEGA = (110, 111, 113, 114)
CUT = 0.05


COOLDOWN = {14342, 12360, 15409}  # Mooncloth, Arcanite Bar, Refined Deeprock Salt (Craft.lua)
SHORT = {"transmute: iron to gold", "transmute: mithril to truesilver"}


def timed():
    """outputs of crafts with a cooldown (Wolf's own rule, Craft.lua: C.CooldownDays): made once a day or less, so
    never in bulk"""
    import re
    out = set(COOLDOWN)
    for l in open(os.path.join(anchors.ROOT, "Data", "Recipes.lua"), encoding="utf-8"):
        m = re.match(r'\[(\d+)\]=\{(\d+),(\d+),(\d+),"((?:[^"\\]|\\.)*)"', l)
        if m and m.group(5).startswith("Transmute") and m.group(5).lower() not in SHORT:
            out.add(int(m.group(3)))
    return out


def per1000(ts):
    cost = sum(t["cost"] for t in ts)
    return (sum(t["pnl"] for t in ts) / cost * 1000) if cost else 0


def line(name, ts):
    if not ts:
        return f"| {name} | 0 | | | |"
    sold = sum(t["sold"] for t in ts) / max(1, sum(t["qty"] for t in ts))
    win = sum(1 for t in ts if t["pnl"] > 0) / len(ts)
    return f"| {name} | {len(ts)} | {per1000(ts):+.0f}g | {win:.0%} | {sold:.0%} |"


def buy(house, item, D, last, vendor, rng, p=invest.P):
    """bought on day D at what a visit pays (a dip only if caught), decided on what was known before D"""
    lo = house.low(item, D)
    f = lo and invest.fill(house, item, D, lo, rng)
    if not f:
        return None
    t = invest.trade(house, item, D, f[0], last, vendor.get(item, 0), p["gold"], p, f[1])
    if t:
        t["house"] = house.id
    return t


def rose(house, item, D, back=3):
    a, b = house.low(item, D - back), house.low(item, D)
    return (b / a - 1) if a and b else None


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--last", type=int, default=20795)
    ap.add_argument("--live", type=int, default=20795)
    ap.add_argument("--seed", type=int, default=3)
    ap.add_argument("--out")
    a = ap.parse_args()
    H = data.load(a.history)
    rng = random.Random(a.seed)
    vs, vb, rec = anchors.vendor_data(H, a.last)
    now = json.load(open(os.path.expanduser("~/labdata/now.json")))
    kinds = now["kinds"]
    out = {}

    # 1. pre-raid stocking, Dec 2 -> Dec 8
    st_, rnd = [], []
    for hid in ALL:
        h = H[hid]
        for i in set(kinds["consumables"]) | set(kinds["raidmats"]):
            if flip.per_day(h, i, 20789) >= 5:
                t = buy(h, i, 20789, a.last, vs, rng)
                if t:
                    t["kind"] = "consumable" if i in kinds["consumables"] else "raid material"
                    st_.append(t)
        pool = [i for i in h.items if flip.per_day(h, i, 20789) >= 5]
        for i in rng.sample(pool, min(len(pool), 69)):
            t = buy(h, i, 20789, a.last, vs, rng)
            if t:
                rnd.append(t)
    out["stock"] = st_
    print("\n1. Pre-raid stocking: bought Dec 2, sold down to Dec 8 (12 houses)\n")
    print("| Picks | Trades | Gold per 1,000g in | Won | Sold |")
    print("|---|---|---|---|---|")
    print(line("Raid consumables", [t for t in st_ if t["kind"] == "consumable"]))
    print(line("Raid materials", [t for t in st_ if t["kind"] == "raid material"]))
    print(line("Random items that sell 5+ a day", rnd))

    # 2. the chain: a rising product, its material not yet
    made_by = {}
    for made, rs in rec.items():
        for n, mats in rs:
            for m, k in mats:
                if m not in vb:
                    made_by.setdefault(m, set()).add(made)
    chain, ctrl, picks = [], [], []
    for D in (20789, 20790, 20791):
        for hid in ALL:
            h = H[hid]
            for m, prods in made_by.items():
                if flip.per_day(h, m, D) < 3:
                    continue
                rm = rose(h, m, D - 1)
                if rm is None or rm > 0.05:
                    continue
                hot = [p for p in prods if (rose(h, p, D - 1) or 0) >= 0.25 and flip.per_day(h, p, D) >= 5]
                t = buy(h, m, D, a.last, vs, rng)
                if not t:
                    continue
                if hot:
                    t["why"] = hot
                    chain.append(t)
                else:
                    ctrl.append(t)
    out["chain"] = chain
    print("\n2. The chain: a material whose product is rising, bought Dec 2-4, sold down to Dec 8\n")
    print("| Picks | Trades | Gold per 1,000g in | Won | Sold |")
    print("|---|---|---|---|---|")
    print(line("Product rising, material not yet", chain))
    print(line("Same materials, product not rising", ctrl))

    # 3. craft it: product over the materials, sold down (no cooldown crafts: once a day can't be bulk)
    cd = timed()
    print(f"cooldown outputs left out: {len(cd)}")
    crafts = []
    for D in (20789, 20790, 20791):
        for hid in MEGA:
            h = H[hid]
            for made, rs in rec.items():
                pd = flip.per_day(h, made, D)
                lo = h.low(made, D - 1)
                if pd < 5 or not lo or made in vb or made in cd:
                    continue
                for n, mats in rs:
                    cost, ok = 0, True
                    for m, k in mats:
                        pr = vb.get(m) or h.low(m, D - 1)
                        if not pr:
                            ok = False
                            break
                        cost += pr * k
                    if not ok or lo * (1 - CUT) < cost / n * 1.15:
                        continue
                    # (decided on yesterday's prices) the materials bought today, at what a visit pays
                    cost = 0
                    for m, k in mats:
                        pr = vb.get(m) or (h.low(m, D) and invest.visit(h.low(m, D)))
                        if not pr:
                            ok = False
                            break
                        cost += pr * k
                    if not ok:
                        continue
                    each = cost / n
                    qty = int(min(pd * 0.5, invest.P["gold"] * invest.P["item_share"] / max(each, 1)))
                    if qty < 1:
                        continue
                    got, marked, sold, days, fees = invest.hold(h, made, D, each, qty, a.last, vs.get(made, 0), invest.P)
                    crafts.append({"house": hid, "id": made, "day": D, "cost": qty * each, "qty": qty, "sold": sold,
                                   "pnl": got + marked - fees - qty * each, "margin": lo * (1 - CUT) / each - 1})
                    break
    out["craft"] = crafts
    print("\n3. Craft it: product 15%+ over its materials after the cut, made Dec 2-4, sold down to Dec 8 (4 mega houses)\n")
    print("| Picks | Trades | Gold per 1,000g in | Won | Sold |")
    print("|---|---|---|---|---|")
    print(line("Crafted and sold", crafts))

    # live picks, from the last whole day
    D = a.live
    live = {"chain": [], "craft": []}
    for hid in MEGA:
        h = H[hid]
        for m, prods in made_by.items():
            if flip.per_day(h, m, D) < 3:
                continue
            rm = rose(h, m, D)
            hot = [(p, rose(h, p, D)) for p in prods if (rose(h, p, D) or 0) >= 0.25 and flip.per_day(h, p, D) >= 5]
            if rm is not None and rm <= 0.05 and hot:
                live["chain"].append((hid, m, h.low(m, D), rm, hot[:3], flip.per_day(h, m, D)))
        for made, rs in rec.items():
            pd = flip.per_day(h, made, D)
            lo = h.low(made, D)
            if pd < 5 or not lo or made in vb or made in cd:
                continue
            for n, mats in rs:
                cost = 0
                for m, k in mats:
                    pr = vb.get(m) or h.low(m, D)
                    if not pr:
                        cost = None
                        break
                    cost += pr * k
                if cost and lo * (1 - CUT) >= cost / n * 1.15:
                    live["craft"].append((hid, made, lo, cost / n, lo * (1 - CUT) / (cost / n) - 1, pd))
                    break
    out["live"] = live
    if a.out:
        json.dump(out, open(a.out, "w"))
    print("\nOut of sample (each half of the houses on its own):")
    for k, name in (("stock", "Stocking"), ("craft", "Crafting"), ("chain", "Chain")):
        for h in ("odd houses", "even houses"):
            sub = [t for t in out[k] if phases.half(t["house"]) == h]
            print(line(f"{name}, {h}", sub))
    print(line("Random, odd houses", [t for t in rnd if phases.half(t["house"]) == "odd houses"]))
    print(line("Random, even houses", [t for t in rnd if phases.half(t["house"]) == "even houses"]))
    ph = sorted({phases.of(t["day"]) for k in ("stock", "chain", "craft") for t in out[k]}, key=phases.ORDER.index)
    print(f"\nPhases decided in: {', '.join(ph)}")
    print(f"\nlive chains {len(live['chain'])}, live crafts {len(live['craft'])}")


if __name__ == "__main__":
    main()
