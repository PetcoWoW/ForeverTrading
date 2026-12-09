# Wolf's paper-trading lab: Invest, held the way people hold it.
#
# (Dec 9, Jay: "it shows this item is 48g, only buy it at 33g - what does that tell somebody? It might never go down to
# that price... what if they're just stuck holding it?") Flip and the brain's calls were graded (flip.py, calls.py);
# Invest never was. This replays every day, asks Wolf's own Invest page (Make gold > Invest: Leveling, Futures, Hold)
# what it suggests, and holds it the way a player would:
#   buy       a BUY / STOCK row: bought at that day's low. A "buy under X" row: an order at X for 7 days, filled only
#             if the day's low ever reached it (how often it does is the point)
#   size      two days of the item's sales, at most a tenth of the gold
#   sell      from the next day: a share of each day's strict sales at the day's low after the cut, only when that
#             doesn't lose (never under what you paid); the rest held to the end of the record, then valued at the
#             last day's low after the cut - "stuck" is how much of it never sold
# The same days, two yardsticks: random picks (the same count, from materials that sell at least once a day) and
# the plain rule "buy anything 15% under its 14-day average" (Wolf's own Buy-below setting, the wish price).
# Each in gold per 1,000g put in, how much sold, days to sell, and the median item's move over the same days.
#   python3 tools/study/lab/invest.py --history ~/labdata/history-us.json.gz --days 20787-20791 --last 20795
import argparse, json, os, random, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, feedgen, flip, phases

ALL = [110, 111, 113, 114, 116, 117, 119, 120, 121, 123, 124, 125]
CUT = 0.05
P = dict(
    gold=1000 * 10000,   # gold put to Invest
    size_days=2,         # how much to buy: this many days of the item's sales
    item_share=0.1,      # at most this share of the gold in one item
    order_days=7,        # a "buy under X" order stands this long
    sell_share=0.3,      # of a day's sales you get when yours is the cheapest (flip.P's)
    deposit=0.30,        # deposit per 24h listing, a share of the vendor price, lost when it expires
)

ASK = r'''
local FT = ...
local out = {}
local T = FT.Tabs and FT.Tabs.signals
if not T then return out end
T.search, T.levelProf = nil, nil
local B = FT.Brain
local function add(lane, row, under)
  out[#out + 1] = { lane = lane, id = row.id, signal = row.signal, under = under, price = FT.Price(row.id) }
end
local ok, rows = pcall(T.LevelMatRows)
for _, r in ipairs(ok and rows or {}) do
  local s = FT.An.Stats(r.id)
  local b = s and s.price and B and B.Call(r.id, s)
  local under = b and (b.entry or (b.market and b.market.normal and b.market.normal * 0.9))
  add("leveling", r, under)
end
ok, rows = pcall(T.FutureRows)
for _, r in ipairs(ok and rows or {}) do
  local bet = FT.Bets and FT.Bets.For(r.id)
  add("futures", r, bet and (bet.act or bet.floor))
end
ok, rows = pcall(T.HoldRows)
for _, r in ipairs(ok and rows or {}) do add("hold", r, nil) end
return out
'''


def wolf_rows(house, D, extra=(), hour=20):
    import wolf
    now = D * 86400 + hour * 3600
    w = wolf.Wolf(feedgen.build(house, D, now), now, 10 ** 9)
    ask = w.lua.eval("function(...) " + ASK + " end")
    rows = [dict(r.items()) for r in ask(w.ns).values()]
    vendor = {i: w.vendor(i) for i in set(r["id"] for r in rows) | set(extra)}
    err = w.errors()
    del w
    return rows, vendor, err


FIRST = 20787  # Nov 30 2026: the daily lows before it are raw minimums (README)


def avg14(house, item, D):
    xs = [house.low(item, d) for d in range(max(D - 14, FIRST), D)]
    xs = [x for x in xs if x]
    return sum(xs) / len(xs) if len(xs) >= 3 else None


def hold(house, item, buy_day, price, qty, last, vendor, p):
    """sell down from the day after buying; returns (gold back, sold, days to the last sale, fees)"""
    left, got, fees, last_sale = qty, 0.0, 0.0, None
    floor = price / (1 - CUT)
    for d in range(buy_day + 1, last + 1):
        lo = house.low(item, d)
        n = house.sales(item, d)[0]
        if lo and lo >= floor:
            # posted at the day's low (in your bags until it pays: a deposit only on what's posted and comes back)
            sold = min(left, int(p["sell_share"] * n)) if n else 0
            if sold:
                got += sold * lo * (1 - CUT)
                left -= sold
                last_sale = d
            post = min(left, max(1, int(p["sell_share"] * (n or 0))))
            if left > 0:
                fees += p["deposit"] * vendor * post
        if left == 0:
            break
    marked = 0.0
    if left > 0:
        lo = house.low(item, last) or price
        marked = left * lo * (1 - CUT)
    return got, marked, qty - left, (last_sale - buy_day) if last_sale else None, fees


# (Dec 9, measured) a visit at an ordinary hour pays more than the day's lowest (the daily low is the cheapest hour):
# the median hour's lowest price against the day's, by price band (the hourly books, 12 houses, Dec 5-9)
VISIT = [(1000, 1.249), (10000, 1.143), (100000, 1.051), (None, 1.006)]


def visit(price):
    for top, k in VISIT:
        if top is None or price < top:
            return price * k


RIVALS = 0.5  # (Dec 9) when a rival's rule flags the same dip: they get there first this share of the time


def contested(house, item, d, price):
    """would a TSM-style sniper (under 80% of its 14-day average) or Goonberg Terminal's flip (5%+ under its 14-day
    market value, the last 3 days triple, after the cut) take this too? (flip.rival_deals' reading of their rules)"""
    vals = [(x, flip.day_value(house, item, x)) for x in range(d - 14, d)]
    vals = [(x, v) for x, v in vals if v]
    if len(vals) < 6:
        return False
    avg = sum(v for _, v in vals) / len(vals)
    w = [(3 if x >= d - 3 else 1) for x, _ in vals]
    mv = sum(v * k for (_, v), k in zip(vals, w)) / sum(w)
    return price <= avg * 0.8 or price * 1.05 <= mv * (1 - CUT)


def fill(house, item, d, price, rng):
    """(price paid, contested) on day d: a dip (20%+ under the day before) is caught at its price only if it's still
    listed when you look (about a third; half that when a rival's rule wants it too); anything else at an ordinary
    visit's price. None: missed"""
    prev = house.low(item, d - 1)
    if prev and price <= prev * 0.8:
        c = contested(house, item, d, price)
        ok = rng.random() < flip.fill_for(price, flip.P) * (RIVALS if c else 1)
        return (price, c) if ok else None
    return (visit(price), False)


def seen(house, item, d, price, rng):
    """(Dec 9) no buy orders on the auction house: a price under the day before is bought only if it's still listed
    when you look - a dip of 20%+ is there about a third of the hours (flip.FILL_BY_BAND, measured); anything else is
    the going price, there all day"""
    prev = house.low(item, d - 1)
    if prev and price <= prev * 0.8:
        return rng.random() < flip.fill_for(price, flip.P)
    return True


def trade(house, item, D, price, last, vendor, gold, p, contested=False):
    pd = flip.per_day(house, item, D)
    days = p["size_days"]
    prev = house.low(item, D - 1)
    if prev and price <= prev * 0.8:
        days = flip.P["depth"]  # (Dec 9) at a dip only a few sit at the cheap price: half a day's sales, as Flip
    qty = int(min(max(1, pd * days), gold * p["item_share"] / max(price, 1)))
    if qty < 1:
        return None
    if contested:
        p = dict(p, sell_share=p["sell_share"] * RIVALS)  # the rival sells the same stock beside you
    got, marked, sold, days, fees = hold(house, item, D, price, qty, last, vendor, p)
    cost = qty * price
    return {"id": item, "day": D, "cost": cost, "got": got, "marked": marked, "fees": fees,
            "pnl": got + marked - fees - cost, "qty": qty, "sold": sold, "days": days}


def market_move(house, D, last):
    moves = []
    for item in house.items:
        a, b = house.low(item, D), house.low(item, last)
        if a and b and flip.per_day(house, item, D) >= 1:
            moves.append(b / a - 1)
    return st.median(moves) if moves else 0


def per_half(name, ts, move):
    lines = []
    for h in ("odd houses", "even houses"):
        sub = [t for t in ts if phases.half(t["house"]) == h]
        lines.append(report(f"  {name}, {h}", sub, move))
    return "\n".join(lines)


def run_house(house, days, last, p, rng, log=print):
    out = {k: [] for k in ("wolf-buy", "wolf-under", "random", "rule15")}
    orders = {"placed": 0, "filled": 0}
    lanes = {}
    for D in days:
        pool = [i for i in house.items if house.low(i, D) and flip.per_day(house, i, D) >= 1]
        rows, vendor, err = wolf_rows(house, D, pool)
        log(f"  {house.id} {data.day_str(D)}: {len(rows)} Invest rows" + (f", {err} errors" if err else ""))
        buys = [r for r in rows if r["signal"] in ("BUY", "STOCK")]
        for r in rows:
            lanes.setdefault((r["lane"], r["signal"]), 0)
            lanes[(r["lane"], r["signal"])] += 1
        for r in buys:
            lo = house.low(r["id"], D)
            f = lo and fill(house, r["id"], D, lo, rng)
            if f:
                t = trade(house, r["id"], D, f[0], last, vendor.get(r["id"], 0), p["gold"], p, f[1])
                if t:
                    t["lane"] = r["lane"]
                    t["house"] = house.id
                    out["wolf-buy"].append(t)
        for r in rows:
            if r["signal"] in ("BUY", "STOCK") or not r.get("under"):
                continue
            orders["placed"] += 1
            for d in range(D, min(D + p["order_days"], last + 1)):
                lo = house.low(r["id"], d)
                # no buy orders: X is reached at the day's cheapest hours, caught only if you're there (as a dip)
                c = lo and contested(house, r["id"], d, r["under"])
                if lo and lo <= r["under"] and rng.random() < flip.fill_for(r["under"], flip.P) * (RIVALS if c else 1):
                    orders["filled"] += 1
                    t = trade(house, r["id"], d, r["under"], last, vendor.get(r["id"], 0), p["gold"], p)
                    if t:
                        t["lane"] = r["lane"]
                        t["house"] = house.id
                        out["wolf-under"].append(t)
                    break
        # the yardsticks, from materials that sell (class 7, the robot's trade goods) at least once a day
        for item in rng.sample(pool, min(len(buys), len(pool))):
            f = fill(house, item, D, house.low(item, D), rng)
            t = f and trade(house, item, D, f[0], last, vendor.get(item, 0), p["gold"], p, f[1])
            if t:
                t["house"] = house.id
                out["random"].append(t)
        for item in pool:
            # decided on yesterday's low against the average before it, bought today (no same-day look-ahead)
            a = avg14(house, item, D - 1)
            y = house.low(item, D - 1)
            lo = house.low(item, D)
            if a and y and lo and y <= a * 0.85 and flip.per_day(house, item, D) >= 3:
                f = fill(house, item, D, lo, rng)
                t = f and trade(house, item, D, f[0], last, vendor.get(item, 0), p["gold"], p, f[1])
                if t:
                    t["house"] = house.id
                    out["rule15"].append(t)
    return out, orders, lanes


def report(name, ts, move):
    if not ts:
        return f"| {name} | 0 | | | | | |"
    cost = sum(t["cost"] for t in ts)
    pnl = sum(t["pnl"] for t in ts)
    per1000 = pnl / cost * 1000 if cost else 0
    win = sum(1 for t in ts if t["pnl"] > 0) / len(ts)
    sold = sum(t["sold"] for t in ts) / max(1, sum(t["qty"] for t in ts))
    days = [t["days"] for t in ts if t["days"] is not None]
    return (f"| {name} | {len(ts)} | {per1000:+.0f}g | {win:.0%} | {sold:.0%} | "
            f"{(st.median(days) if days else 0):.0f} | {move:+.1%} |")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--days", required=True)
    ap.add_argument("--last", type=int, required=True)
    ap.add_argument("--houses", default=",".join(map(str, ALL)))
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out")
    a = ap.parse_args()
    lo, hi = map(int, a.days.split("-"))
    days = list(range(lo, hi + 1))
    H = data.load(a.history)
    rng = random.Random(a.seed)
    allt = {k: [] for k in ("wolf-buy", "wolf-under", "random", "rule15")}
    orders = {"placed": 0, "filled": 0}
    lanes, moves = {}, []
    for hid in map(int, a.houses.split(",")):
        out, o, ln = run_house(H[hid], days, a.last, P, rng)
        for k in allt:
            allt[k] += out[k]
        orders["placed"] += o["placed"]; orders["filled"] += o["filled"]
        for k, v in ln.items():
            lanes[k] = lanes.get(k, 0) + v
        moves += [market_move(H[hid], D, a.last) for D in days]
    move = st.median(moves) if moves else 0
    print(f"\nInvest, decided {data.day_str(lo)} to {data.day_str(hi)}, outcomes to {data.day_str(a.last)}\n")
    print("| Picks | Trades | Gold per 1,000g in | Won | Sold | Days to sell | Market |")
    print("|---|---|---|---|---|---|---|")
    for k, name in (("wolf-buy", "Wolf's BUY / STOCK rows"), ("wolf-under", "Wolf's \"buy under\" rows, when filled"),
                    ("random", "Random materials"), ("rule15", "Any 15% under its average")):
        print(report(name, allt[k], move))
    for lane in ("leveling", "futures", "hold"):
        ts = [t for t in allt["wolf-buy"] if t.get("lane") == lane]
        print(report(f"  Wolf's buys: {lane}", ts, move))
    f = orders["filled"] / orders["placed"] if orders["placed"] else 0
    print("\nOut of sample (each half of the houses on its own):")
    for k, name in (("wolf-buy", "Wolf's BUY / STOCK"), ("random", "Random"), ("rule15", "15% under (the dump rule)")):
        print(per_half(name, allt[k], move))
    by = {k: phases.split(v) for k, v in allt.items()}
    names = sorted({ph for v in by.values() for ph in v}, key=phases.ORDER.index)
    if len(names) > 1:
        for ph in names:
            print(f"\nPhase: {ph}")
            for k, name in (("wolf-buy", "Wolf's BUY / STOCK rows"), ("random", "Random materials"), ("rule15", "Any 15% under its average")):
                print(report(name, by[k].get(ph, []), move))
    else:
        print(f"\nAll decisions in one phase: {names[0] if names else '-'}")
    print(f"\n\"Buy under\" orders: {orders['filled']} of {orders['placed']} ever reached their price within "
          f"{P['order_days']} days ({f:.0%}).")
    print("Rows by lane and signal: " + ", ".join(f"{l}/{s} {n}" for (l, s), n in sorted(lanes.items())))
    if a.out:
        json.dump({k: v for k, v in allt.items()}, open(a.out, "w"))


if __name__ == "__main__":
    main()
