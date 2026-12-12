# Wolf's paper-trading lab: when a price rises, do the hoarders dump into it?
#
# (Dec 9, Jay: "it's a mega server... there's a ton of people hoarding things") An investment pays only if a rise
# holds long enough to sell into. On a mega server, stock held back comes out the moment a price climbs: the rise
# brings its own supply and gives itself back. Measured, not guessed, from the robot's hour-by-hour order books
# (the busiest ~500 items a house, from Dec 5 2026):
#   a rise    the hour's lowest price 15%+ over its median of the 24 hours before
#   surge     what's listed 6 and 24 hours after, against the 24 hours before (did stock come out?)
#   held      the lowest price 24 hours after the rise still 10%+ over where it started
# split by how deep the wall was before the rise (days of supply: listed over what really sells a day), and by
# whether the stock surged. What holds is what Invest can sell into; what gives back is what it can't.
#   python3 tools/study/lab/hoard.py --hours ~/labdata/arch/us-2026-12-hours.json.gz --history ~/labdata/history-us.json.gz
import argparse, gzip, json, os, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data


def dec(v):
    return [int(x, 36) for x in v.split(".")]


WALLS = [(1, "under 1 day"), (3, "1-3 days"), (10, "3-10 days"), (None, "10+ days")]


def wall(sd):
    for top, name in WALLS:
        if top is None or sd < top:
            return name


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--hours", default=os.path.expanduser("~/labdata/arch/us-2026-12-hours.json.gz"))
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--rise", type=float, default=0.15)
    ap.add_argument("--out")
    a = ap.parse_args()
    houses = json.load(gzip.open(a.hours))["houses"]
    hist = data.load(a.history)
    cases = []
    for hid, items in houses.items():
        house = hist.get(int(hid))
        sdays = house.sales_days()[-7:] if house else []
        for item, hb in items.items():
            by = {int(h): dec(v) for h, v in hb.items()}
            hrs = sorted(by)
            if len(hrs) < 48:
                continue
            sold = [house.sales(int(item), d)[0] for d in sdays] if house else []
            per_day = st.mean(sold) if sold else 0
            if per_day < 1:
                continue
            last_rise = -999
            for h in hrs:
                before = [by[x] for x in range(h - 24, h) if x in by]
                if len(before) < 16 or h - last_rise < 24:
                    continue
                ref_p = st.median(b[0] for b in before)
                ref_q = st.median(b[4] for b in before)
                p, q = by[h][0], by[h][4]
                if ref_p <= 0 or p < ref_p * (1 + a.rise):
                    continue
                after6 = by.get(h + 6) or by.get(h + 7) or by.get(h + 5)
                after24 = by.get(h + 24) or by.get(h + 25) or by.get(h + 23)
                if not after24:
                    continue
                last_rise = h
                cases.append({
                    "house": int(hid), "item": int(item), "hour": h, "rise": p / ref_p - 1,
                    "wall": ref_q / per_day, "q6": (after6[4] / ref_q) if (after6 and ref_q) else None,
                    "q24": after24[4] / ref_q if ref_q else None,
                    "held": after24[0] >= ref_p * 1.10, "keep": after24[0] / p - 1, "per_day": per_day,
                })
    print(f"\nRises of {a.rise:.0%}+ over the day before, and the 24 hours after ({len(cases)} rises, "
          f"{len(set((c['house'], c['item']) for c in cases))} items, 12 houses)\n")
    print("| Wall before the rise | Rises | Held 24h later | Median give-back | Stock surged 50%+ |")
    print("|---|---|---|---|---|")
    for _, name in WALLS:
        cs = [c for c in cases if wall(c["wall"]) == name]
        if not cs:
            continue
        held = sum(c["held"] for c in cs) / len(cs)
        give = st.median(c["keep"] for c in cs)
        surge = [c for c in cs if c["q24"] is not None]
        sr = sum(1 for c in surge if c["q24"] >= 1.5) / len(surge) if surge else 0
        print(f"| {name} | {len(cs)} | {held:.0%} | {give:+.0%} | {sr:.0%} |")
    s = [c for c in cases if c["q24"] is not None]
    for label, cs in (("stock surged 50%+", [c for c in s if c["q24"] >= 1.5]),
                      ("stock didn't surge", [c for c in s if c["q24"] < 1.5])):
        if cs:
            print(f"\nWhen {label}: {len(cs)} rises, {sum(c['held'] for c in cs) / len(cs):.0%} held, "
                  f"median {st.median(c['keep'] for c in cs):+.0%} over the next 24 hours")
    if a.out:
        json.dump(cases, open(a.out, "w"))


if __name__ == "__main__":
    main()
