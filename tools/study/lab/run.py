# Wolf's paper-trading lab: run it.
#   python3 tools/study/lab/run.py [--days FIRST-LAST] [--last DAY] [--paths N] [--houses 110,113,...]
# Asks Wolf for Flip's deals on each day (cached next to the history), trades them with paper gold on every house,
# then the same against random picks and under harder assumptions. Prints the numbers and writes lab-result.json.
import argparse, json, os, random, sys, copy
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, flip

ALL = [110, 111, 113, 114, 116, 117, 119, 120, 121, 123, 124, 125]


def pooled(H, plans, days, last, p, pick, n, seed=1):
    """every house traded as its own account with the same gold; per path, the houses' sums"""
    rng = random.Random(seed)
    paths = []
    for _ in range(n):
        trades, eq = [], None
        for hid, plan in plans.items():
            t, e = flip.simulate(H[hid], plan, days, last, p, rng, pick)
            trades += t
            eq = e if eq is None else [a + b for a, b in zip(eq, e)]
        paths.append((trades, eq))
    q = dict(p, gold=p["gold"] * len(plans))  # (drawdown against all the houses' gold)
    s = flip.summarize(paths, q, days)
    hd = len(plans) * len(days)
    s["per_house_day"] = tuple(x / hd for x in s["pnl"])
    # what of the result is still unsold, valued at the market
    marked = [sum(t["marked"] for t in tr if t.get("open")) / 10000 for tr, _ in paths]
    s["unsold_marked"] = sorted(marked)[len(marked) // 2]
    # (Dec 6) gold you actually have back: what sold, after the cut and fees, against what those units cost. What's
    # still on the shelf counts as nothing gained (on a mega house it may never sell at the low the mark assumes)
    real = []
    for tr, _ in paths:
        g = 0
        for t in tr:
            sold = t["qty"] - t.get("open", 0)
            g += t["got"] - t["fees"] - t["cost"] * (sold / t["qty"] if t["qty"] else 0)
        real.append(g / 10000 / hd)
    real.sort()
    s["realized_per_house_day"] = (real[len(real) // 10], real[len(real) // 2], real[len(real) * 9 // 10])
    return s


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", default="20788-20790")
    ap.add_argument("--last", type=int, default=20791)
    ap.add_argument("--paths", type=int, default=200)
    ap.add_argument("--houses", default=",".join(map(str, ALL)))
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--out", default="lab-result.json")
    ap.add_argument("--compete", default=os.path.expanduser("~/labdata/compete-1.json"),
                    help="compete.py --out: the measured competition (missing: those scenarios are skipped)")
    a = ap.parse_args()
    d0, d1 = map(int, a.days.split("-"))
    days = list(range(d0, d1 + 1))
    H = data.load(a.history)
    cache_dir = os.path.dirname(os.path.abspath(a.history))
    plans = {}
    for hid in map(int, a.houses.split(",")):
        plans[hid] = flip.wolf_deals(H[hid], days, flip.P, cache=os.path.join(cache_dir, f"plan-{hid}.json"),
                                     log=lambda m: None)
    scen = {
        "Wolf (as it is)": ({}, "wolf"),
        "Random from the same dips": ({}, "random"),
        "Wolf, two visits a day": ({"visits": 2}, "wolf"),
        "Wolf, rivals take half the dips": ({"rivals": 0.5}, "wolf"),
        "Wolf, a third of the sales share": ({"share_low": 0.1}, "wolf"),
        "Wolf, thin dips (0.2 day of stock)": ({"depth": 0.2}, "wolf"),
        "Wolf, double deposits": ({"deposit": 0.6}, "wolf"),
        "Wolf, all of it harder at once": ({"rivals": 0.5, "share_low": 0.1, "depth": 0.2, "deposit": 0.6}, "wolf"),
        "Wolf, 5,000g": ({"gold": 5000 * 10000}, "wolf"),
    }
    if os.path.exists(a.compete):
        t = flip.load_compete(a.compete)
        scen.update({
            "Wolf, measured competition": ({"compete": t}, "wolf"),
            # (Dec 6) the rivals, on the same days and the same measured competition
            "Goonberg-style, measured competition": ({"compete": t}, "goonberg"),
            "TSM-style sniper, measured competition": ({"compete": t}, "tsm"),
            "Random, measured competition": ({"compete": t}, "random"),
            "Wolf, measured, 3 visits a day": ({"compete": t, "visits": 3}, "wolf"),
            "Wolf, measured, double deposits": ({"compete": t, "deposit": 0.6}, "wolf"),
        })
    scen.update({
        "Wolf, flip with 100%": ({"share": 100}, "wolf"),
    })
    out = {"days": [data.day_str(d) for d in days], "last": data.day_str(a.last), "houses": list(plans),
           "deals_per_house_day": sum(len(pl[d]["deals"]) for pl in plans.values() for d in days) / (len(plans) * len(days)),
           "scenarios": {}}
    for name, (chg, pick) in scen.items():
        p = dict(flip.P, **chg)
        if "depth" in chg:  # (the depth decides how many Wolf sees: ask it again on its own cache)
            pl = {hid: flip.wolf_deals(H[hid], days, p, cache=os.path.join(cache_dir, f"plan-{hid}-d{chg['depth']}.json"),
                                       log=lambda m: None) for hid in plans}
        else:
            pl = plans
        s = pooled(H, pl, days, a.last, p, pick, a.paths)
        out["scenarios"][name] = s
        f = lambda t: f"{t[1]:,.0f} ({t[0]:,.0f} to {t[2]:,.0f})"
        print(f"{name:40s} gold/house/day {f(s['per_house_day'])}  win {s['win'][1]:.0%}  "
              f"sold {s['sold_full'][1]:.0%}  PF {s['pf'][1]:.1f}  trades {s['trades'][1]}  dd {s['dd'][1]:.1%}  "
              f"unsold@mkt {s['unsold_marked']:,.0f}g  realized/house/day {f(s['realized_per_house_day'])}", flush=True)
    json.dump(out, open(a.out, "w"), indent=1, default=str)


if __name__ == "__main__":
    main()
