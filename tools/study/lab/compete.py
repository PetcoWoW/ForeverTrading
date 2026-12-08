# Wolf's paper-trading lab: how hard the competition is, measured (not guessed).
#
# (Dec 6, Jay: "the lab needs way more resistance because we're on a mega server... flip bots... people hoarding
# materials... people constantly looking to snipe") Reads the robot's hour-by-hour order books (the feed-archive
# branch: <region>-<YYYY-MM>-hours.json.gz, the busiest ~500 items of each house, from Dec 5 2026) and the daily
# record (history-<region>.json.gz: strict sales), and says, by kind of item:
#   dips      how often an item's low sits 20%+ under its usual (snapshots an hour apart: a dip sniped within the hour
#             never shows - what shows is what the market left lying)
#   survive   of those dips, the share still there an hour later (and two)
#   recover   the share whose low is back within 5% of usual within 6 and 24 hours (can a buyer resell?)
#   undercut  how often the low drops from one hour to the next (the price war at the bottom)
#   look      on a day with a dip (20%+ under the day before), the share of its hours the dip was listed: the chance
#             it's there when you look (what the lab uses)
#   lowstack  how many sit at the very lowest price (a wall to sell behind)
#   supply    days of supply: what's listed over what really sells a day (hoarded walls are deep)
#
#   python3 tools/study/lab/compete.py --hours ~/labdata/arch/us-2026-12-hours.json.gz \
#       --history ~/labdata/history-us.json.gz
import argparse, gzip, json, statistics, sys, os
sys.path.insert(0, os.path.dirname(__file__))
import data


def b36(s):
    return int(s, 36)


def decode(v):
    p, p25, p50, at, q = (b36(x) for x in v.split("."))
    return p, p25, p50, at, q


BANDS = [(0, 100, "under 1s"), (100, 1000, "1s-10s"), (1000, 10000, "10s-1g"), (10000, 100000, "1g-10g"),
         (100000, 10 ** 12, "10g+")]
LIQ = [(0, 5, "sells <5/day"), (5, 50, "5-50/day"), (50, 10 ** 9, "50+/day")]


def band(p, table):
    for lo, hi, name in table:
        if lo <= p < hi:
            return name
    return table[-1][2]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--hours", default=os.path.expanduser("~/labdata/arch/us-2026-12-hours.json.gz"))
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--dip", type=float, default=0.8)
    ap.add_argument("--out", default=None)
    a = ap.parse_args()
    hours = json.load(gzip.open(a.hours))["houses"]
    hist = data.load(a.history)
    rows = []
    for hid, items in hours.items():
        house = hist.get(int(hid))
        days = house.sales_days() if house else []
        for item, hb in items.items():
            series = sorted((int(h), decode(v)) for h, v in hb.items())
            if len(series) < 12:
                continue
            lows = [x[1][0] for x in series]
            ref = statistics.median(lows)
            if ref <= 0:
                continue
            # what really sells a day (strict count), over the days the robot watched
            sold = []
            if house:
                for d in days[-7:]:
                    n, v, _ = house.sales(int(item), d)
                    sold.append(n)
            per_day = statistics.mean(sold) if sold else 0
            listed = statistics.median(x[1][4] for x in series)
            at_low = statistics.median(x[1][3] for x in series)
            hrs = [x[0] for x in series]
            by = {x[0]: x[1] for x in series}
            dips, survive1, survive2, rec6, rec24, seen1, seen2, seen6, seen24 = 0, 0, 0, 0, 0, 0, 0, 0, 0
            down, steps = 0, 0
            for i, h in enumerate(hrs):
                p = by[h][0]
                if i > 0 and hrs[i - 1] == h - 1:
                    steps += 1
                    if p < by[h - 1][0]:
                        down += 1
                is_dip = p <= ref * a.dip
                was_dip = (h - 1) in by and by[h - 1][0] <= ref * a.dip
                if is_dip and not was_dip:
                    dips += 1
                    if (h + 1) in by:
                        seen1 += 1
                        survive1 += by[h + 1][0] <= ref * a.dip
                    if (h + 2) in by:
                        seen2 += 1
                        survive2 += all(by.get(h + k, (10 ** 12,))[0] <= ref * a.dip for k in (1, 2))
                    for span, cnt in ((6, "6"), (24, "24")):
                        later = [by[h + k][0] for k in range(1, span + 1) if (h + k) in by]
                        if len(later) >= span // 2:
                            ok = any(x >= ref * 0.95 for x in later)
                            if span == 6:
                                seen6 += 1; rec6 += ok
                            else:
                                seen24 += 1; rec24 += ok
            # the lab's question: on a day with a dip (20%+ under the day before), the share of that day's hours it was
            # there - the chance it's there when you happen to look
            inday, dayhours = 0, 0
            byday = {}
            for h in hrs:
                byday.setdefault(h // 24, []).append(by[h][0])
            for d, ls in byday.items():
                prev = byday.get(d - 1)
                if not prev or len(prev) < 12 or len(ls) < 12:
                    continue
                bar = statistics.median(prev) * a.dip
                k = sum(1 for x in ls if x <= bar)
                if k:
                    inday += k
                    dayhours += len(ls)
            rows.append({
                "inday": (inday, dayhours),
                "house": int(hid), "item": int(item), "ref": ref, "per_day": per_day, "listed": listed,
                "at_low": at_low, "hours": len(hrs), "dips": dips, "s1": (survive1, seen1), "s2": (survive2, seen2),
                "r6": (rec6, seen6), "r24": (rec24, seen24), "down": (down, steps),
                "supply": (listed / per_day) if per_day > 0 else None,
            })

    def summarize(group):
        if not group:
            return None
        hours_total = sum(r["hours"] for r in group)
        dips = sum(r["dips"] for r in group)

        def frac(key):
            a_, b_ = sum(r[key][0] for r in group), sum(r[key][1] for r in group)
            return (a_ / b_) if b_ else None
        sup = [r["supply"] for r in group if r["supply"] is not None]
        return {
            "items": len(group),
            "dips_per_item_day": dips / max(1, hours_total) * 24,
            "survive_1h": frac("s1"), "survive_2h": frac("s2"),
            "recover_6h": frac("r6"), "recover_24h": frac("r24"),
            "undercut_per_hour": frac("down"), "there_when_you_look": frac("inday"),
            "lowstack_med": statistics.median(r["at_low"] for r in group),
            "supply_days_med": statistics.median(sup) if sup else None,
        }

    out = {"all": summarize(rows), "by_price": {}, "by_sales": {}, "by_house": {}}
    for _, _, name in BANDS:
        out["by_price"][name] = summarize([r for r in rows if band(r["ref"], BANDS) == name])
    for _, _, name in LIQ:
        out["by_sales"][name] = summarize([r for r in rows if band(r["per_day"], LIQ) == name])
    for hid in sorted({r["house"] for r in rows}):
        g = [r for r in rows if r["house"] == hid]
        s = summarize(g)
        s["listed_total"] = sum(r["listed"] for r in g)
        out["by_house"][hid] = s

    def pct(v):
        return "  -  " if v is None else f"{v * 100:4.0f}%"

    def line(name, s):
        if not s:
            return
        sup = s["supply_days_med"]
        print(f"{name:16s} {s['items']:5d}  {s['dips_per_item_day']:5.2f}  {pct(s['survive_1h'])}  {pct(s['survive_2h'])}  "
              f"{pct(s['recover_6h'])}  {pct(s['recover_24h'])}  {pct(s['undercut_per_hour'])}  {pct(s['there_when_you_look'])}  {s['lowstack_med']:7.0f}  "
              f"{'   -' if sup is None else f'{sup:6.1f}'}")
    head = "                 items  dips/d  1h    2h    rec6h rec24h  undercut look  lowstack supply(d)"
    print(f"dip = low at or under {a.dip:.0%} of its usual (the median hourly low)")
    print(head)
    line("all", out["all"])
    print("-- by price")
    for k, s in out["by_price"].items():
        line(k, s)
    print("-- by what really sells")
    for k, s in out["by_sales"].items():
        line(k, s)
    print("-- by house (listed: everything listed of these items)")
    for k, s in out["by_house"].items():
        line(f"{k} ({s['listed_total'] / 1000:.0f}k)", s)
    if a.out:
        json.dump({"summary": out, "rows": rows}, open(a.out, "w"))


if __name__ == "__main__":
    main()
