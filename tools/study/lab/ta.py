# Wolf's paper-trading lab: does technical analysis on the price chart call the next hours?
#
# (Dec 6, Jay: "a smart layer... views it as a graph and does some TA in the background") The classic chart signals,
# computed on each item's hourly lowest price (the robot's hourly order books, the busiest ~500 items a house, from
# Dec 5 2026), each from the hours before only:
#   momentum    the last 12 hours' move (does a trend carry on, or snap back?)
#   bands       today's price against its 24-hour average, in its own usual swings (Bollinger's z)
#   rsi         the 12-hour relative strength index (over 70: bought up; under 30: sold down)
#   support     sitting at the bottom (or top) of its 24-hour range
#   cross       the 6-hour average against the 18-hour one (a "golden" or "death" cross)
# Graded on the next 6 hours: how often the signal had the direction right, the move after each kind of reading, and
# - fitted on the odd-numbered houses, graded on the even - how much it cuts the error of "the price stays put".
#   python3 tools/study/lab/ta.py --hours ~/labdata/arch2/us-2026-12-hours.json.gz [--ahead 6]
import argparse, gzip, json, math, os, statistics as st


def dec(v):
    return [int(x, 36) for x in v.split(".")]


def rsi(xs):
    up = sum(max(0, b - a) for a, b in zip(xs, xs[1:]))
    dn = sum(max(0, a - b) for a, b in zip(xs, xs[1:]))
    if up + dn == 0:
        return 50
    return 100 * up / (up + dn)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--hours", default=os.path.expanduser("~/labdata/arch2/us-2026-12-hours.json.gz"))
    ap.add_argument("--ahead", type=int, default=6)
    ap.add_argument("--out", default=None)
    a = ap.parse_args()
    B = json.load(gzip.open(a.hours))["houses"]
    K = a.ahead
    obs = {}   # signal -> [(fit?, x, y)]   x = the signal's value (signed: + means "up next"), y = next K hours' log move
    buckets = {}

    def add(name, fit, x, y, bucket):
        obs.setdefault(name, []).append((fit, x, y))
        buckets.setdefault((name, bucket), []).append(y)

    for hid, items in B.items():
        fit = int(hid) % 2 == 1
        for item, hb in items.items():
            s = {int(k): dec(v)[0] for k, v in hb.items()}
            for h in sorted(s):
                past = [s.get(h - k) for k in range(23, -1, -1)]
                if any(p is None or p <= 0 for p in past) or (h + K) not in s:
                    continue
                lp = [math.log(p) for p in past]
                now = lp[-1]
                y = math.log(s[h + K]) - now
                # momentum: the last 12 hours
                m = now - lp[-13]
                add("momentum (12h move)", fit, m, y, "up 10%+" if m > 0.1 else "down 10%+" if m < -0.1 else "flat")
                # bands: z against the 24h mean
                mu, sd = st.mean(lp), st.pstdev(lp)
                if sd > 0.01:
                    z = (now - mu) / sd
                    add("bands (24h z)", fit, -z, y, "over +2" if z > 2 else "under -2" if z < -2 else "+1 to +2" if z > 1 else "-1 to -2" if z < -1 else "inside")
                # rsi
                r = rsi(past[-13:])
                add("rsi (12h)", fit, (50 - r) / 50, y, "over 70" if r > 70 else "under 30" if r < 30 else "30-70")
                # support / resistance
                lo, hi = min(lp), max(lp)
                if hi - lo > 0.05:
                    pos = (now - lo) / (hi - lo)
                    add("range position (24h)", fit, 0.5 - pos, y, "at the bottom" if pos < 0.1 else "at the top" if pos > 0.9 else "middle")
                # moving average cross
                f6, s18 = st.mean(lp[-6:]), st.mean(lp[-18:])
                c = f6 - s18
                add("cross (6h vs 18h)", fit, c, y, "6h over 18h by 5%+" if c > 0.05 else "6h under 18h by 5%+" if c < -0.05 else "close")

    print(f"next {K} hours after each reading (all houses):")
    for (name, b), ys in sorted(buckets.items()):
        if len(ys) < 200:
            continue
        print(f"  {name:22s} {b:22s} n={len(ys):7d}  median {(math.exp(st.median(ys)) - 1) * 100:+5.1f}%  "
              f"up {sum(y > 0 for y in ys) / len(ys):4.0%}  down {sum(y < 0 for y in ys) / len(ys):4.0%}")
    print()
    print(f"fitted on the odd houses, graded on the even ({K} hours ahead):")
    print(f"  {'signal':22s} {'cases':>7s}  {'b up/down':>13s}  {'naive err':>9s}  {'with it':>8s}  better  right way")
    out = {}
    for name, xs in obs.items():
        f = [(x, y) for fit, x, y in xs if fit and x != 0]
        t = [(x, y) for fit, x, y in xs if not fit]
        # (the chart's signals are lopsided: a spike fades, a dip mostly doesn't bounce) a separate slope for each
        # side, least absolute deviation by a median of y/x, on the fit houses
        def slope(side):
            r = [y / x for x, y in f if (x > 0) == side and abs(x) > 1e-6]
            return st.median(r) if len(r) >= 50 else 0
        bp, bn = slope(True), slope(False)
        guess = lambda x: (bp if x > 0 else bn) * x
        naive = st.mean(abs(y) for _, y in t)
        withit = st.mean(abs(y - guess(x)) for x, y in t)
        moving = [(x, y) for x, y in t if guess(x) != 0 and y != 0]
        right = sum(1 for x, y in moving if guess(x) * y > 0) / len(moving) if moving else 0
        out[name] = {"n": len(t), "b_up": bp, "b_down": bn, "naive": naive, "with": withit, "right": right}
        print(f"  {name:22s} {len(t):7d}  {bp:+6.3f}/{bn:+6.3f}  {naive:9.4f}  {withit:8.4f}  {(1 - withit / naive) * 100:+5.1f}%  {right:6.0%}")
    if a.out:
        json.dump(out, open(a.out, "w"), indent=1)


if __name__ == "__main__":
    main()
