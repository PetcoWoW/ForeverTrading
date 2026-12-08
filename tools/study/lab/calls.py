# Wolf's paper-trading lab: were the brain's calls right?
#   python3 tools/study/lab/calls.py [--days FIRST-LAST] [--last DAY] [--houses ...]
# For every day replayed, asks Wolf's brain for its call on every item that sells (BUY / SELL / HOLD / WAIT, with
# its size and the price to act at), then checks what the price did over the next days (the robot's daily lows):
#   BUY   bought at the call's price if the day's low reached it; right when it was worth more after the cut later
#   SELL  right when the price then fell
#   HOLD  (for who has it) right when it didn't fall more than the market
#   WAIT  (don't buy yet) right when the price then fell or stayed - a better price came, or no harm waiting
# Every move is also put against the market's (the median item's) over the same days, so a call isn't credited for
# a tide that lifted everything.
import argparse, json, os, statistics as st, sys, collections
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, feedgen, flip

ALL = [110, 111, 113, 114, 116, 117, 119, 120, 121, 123, 124, 125]
CUT = 0.05


def later(house, item, D, last, ahead=3):
    xs = [house.low(item, d) for d in range(D + 1, min(D + ahead, last) + 1)]
    xs = [x for x in xs if x]
    return st.median(xs) if xs else None


def grade_day(house, D, last, hour=20):
    import wolf
    now = D * 86400 + hour * 3600
    w = wolf.Wolf(feedgen.build(house, D, now), now, 1000 * 10000)
    ids = [i for i in house.items if flip.per_day(house, i, D) >= 1 and house.low(i, D)]
    calls = w.calls(ids)
    moves = {}
    for i in ids:
        nxt = later(house, i, D, last)
        if nxt:
            moves[i] = nxt / house.low(i, D) - 1
    tide = st.median(moves.values()) if moves else 0
    rows = []
    for c in calls:
        i = c["id"]
        if i not in moves:
            continue
        lo = house.low(i, D)
        m = moves[i]
        r = {"id": i, "verdict": c.get("verdict"), "size": c.get("size") or "", "tag": c.get("tag") or "",
             "move": m, "vs": m - tide}
        v = r["verdict"]
        if v == "BUY":
            act = c.get("act")
            if act and lo <= act:
                paid = lo
                r["filled"] = True
                r["ret"] = (lo * (1 + m)) * (1 - CUT) / paid - 1
                r["right"] = r["ret"] > 0
            else:
                r["filled"] = False
        elif v == "SELL":
            r["right"] = m < 0
        elif v == "HOLD":
            r["right"] = m >= tide - 0.02
        elif v == "WAIT":
            r["right"] = m <= 0.02
        rows.append(r)
    return rows, tide


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--days", default="20788-20790")
    ap.add_argument("--last", type=int, default=20791)
    ap.add_argument("--houses", default=",".join(map(str, ALL)))
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--out", default="calls-result.json")
    a = ap.parse_args()
    d0, d1 = map(int, a.days.split("-"))
    H = data.load(a.history)
    allrows, tides = [], []
    for hid in map(int, a.houses.split(",")):
        for D in range(d0, d1 + 1):
            rows, tide = grade_day(H[hid], D, a.last)
            for r in rows:
                r["house"], r["day"] = hid, D
            allrows += rows
            tides.append(tide)
            print(f"  {hid} {data.day_str(D)}: {len(rows)} calls, market {tide:+.1%}", flush=True)
    by = collections.defaultdict(list)
    for r in allrows:
        by[(r["verdict"], r["size"])].append(r)
    out = {"tide": st.median(tides), "groups": {}}
    print(f"\nmarket over the next days (median item): {st.median(tides):+.1%}")
    for (v, sz), rs in sorted(by.items(), key=lambda kv: (str(kv[0][0]), str(kv[0][1]))):
        graded = [r for r in rs if "right" in r]
        g = {"calls": len(rs), "graded": len(graded),
             "right": sum(r["right"] for r in graded) / len(graded) if graded else None,
             "move": st.median([r["move"] for r in rs]), "vs_market": st.median([r["vs"] for r in rs])}
        if v == "BUY":
            f = [r for r in rs if r.get("filled")]
            g["filled"] = len(f) / len(rs) if rs else 0
            g["ret"] = st.median([r["ret"] for r in f]) if f else None
            g["avg_ret"] = st.mean([r["ret"] for r in f]) if f else None
        out["groups"][f"{v} {sz}".strip()] = g
        right = f"{g['right']:.0%}" if g["right"] is not None else "-"
        extra = f"  filled {g['filled']:.0%}  return median {g['ret']:+.1%} mean {g['avg_ret']:+.1%}" if v == "BUY" and g.get("ret") is not None else ""
        print(f"{(str(v) + ' ' + str(sz)).strip():14s} calls {len(rs):6d}  right {right:>4s}  move {g['move']:+.1%}  vs market {g['vs_market']:+.1%}{extra}")
    json.dump(out, open(a.out, "w"), indent=1)


if __name__ == "__main__":
    main()
