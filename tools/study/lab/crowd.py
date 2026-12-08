# Wolf's paper-trading lab: does a crowded item (a deep wall of supply) fall? Does a thin one rise?
#
# (Dec 6, the forecast design: "Crowding: spotting trades the whole server already made") Days of supply = what's
# listed (the hourly books' median that day) / what really sells a day (the strict count, the 3 days before), against
# the next day's move of the daily low, whole days only. First run, Dec 6 2026 - ONE whole day (Dec 5 to 6), the
# busiest ~500 items a house: more supply went with falls (1-3 days of supply: 49% fell 5%+, 19% rose; 10+ days, 42
# cases: 40% against 14%), thin supply was even (32% / 37%). Counting the partial Dec 7 as well flipped it (walls
# flat, thin rising). Inconclusive: nothing shipped (no "crowded" warning, no "thin" signal). Rerun weekly as the
# hourly books grow; ship only what holds on 2+ weeks of whole days, house by house.
#   python3 tools/study/lab/crowd.py --history ~/labdata/history-us.json.gz --hours ~/labdata/arch2/us-2026-12-hours.json.gz
import argparse, gzip, json, math, os, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data


def dec(v):
    return [int(x, 36) for x in v.split(".")]


BANDS = [(1, "<1 day"), (3, "1-3 days"), (10, "3-10 days"), (None, "10+ days")]


def band(sd):
    for top, name in BANDS:
        if top is None or sd < top:
            return name


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--hours", default=os.path.expanduser("~/labdata/arch2/us-2026-12-hours.json.gz"))
    a = ap.parse_args()
    H = data.load(a.history)
    B = json.load(gzip.open(a.hours))["houses"]
    whole = max(max(h.sales_days()) for h in H.values())  # the last whole day of sales
    res = {}
    for hid, items in B.items():
        h = H.get(int(hid))
        if not h:
            continue
        size = "mega" if hid in ("110", "111", "113", "114") else "other"
        for item, hb in items.items():
            it = int(item)
            byday = {}
            for k, v in hb.items():
                byday.setdefault(int(k) // 24, []).append(dec(v))
            for d, xs in byday.items():
                # whole days only: today and the day after it are partial
                if len(xs) < 18 or d + 1 > whole:
                    continue
                listed = st.median(x[4] for x in xs)
                per = sum(h.sales(it, x)[0] for x in (d - 3, d - 2, d - 1)) / 3
                p0, p1 = h.low(it, d), h.low(it, d + 1)
                if not (p0 and p1) or per <= 0:
                    continue
                y = math.log(p1 / p0)
                for key in ((size, band(listed / per)), ("all", band(listed / per))):
                    res.setdefault(key, []).append(y)
    print("days of supply listed -> the next day (whole days only)")
    for size in ("all", "mega", "other"):
        for _, b in BANDS:
            xs = res.get((size, b), [])
            if len(xs) < 30:
                continue
            print(f"  {size:5s} {b:9s} n={len(xs):5d}  median {(math.exp(st.median(xs)) - 1) * 100:+5.1f}%  "
                  f"down 5%+ {sum(x <= math.log(.95) for x in xs) / len(xs):4.0%}  up 5%+ {sum(x >= math.log(1.05) for x in xs) / len(xs):4.0%}")


if __name__ == "__main__":
    main()
