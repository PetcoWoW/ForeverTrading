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
import data, feedgen, flip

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


def seen(house, item, d, price, rng):
    """(Dec 9) no buy orders on the auction house: a price under the day before is bought only if it's still listed
    when you look - a dip of 20%+ is there about a third of the hours (flip.FILL_BY_BAND, measured); anything else is
    the going price, there all day"""
    prev = house.low(item, d - 1)
    if prev and price <= prev * 0.8:
        return rng.random() < flip.fill_for(price, flip.P)
    return True


def trade(house, item, D, price, last, vendor, gold, p):
    pd = flip.per_day(house, item, D)
    days = p["size_days"]
    prev = house.low(item, D - 1)
    if prev and price <= prev * 0.8:
        days = flip.P["depth"]  # (Dec 9) at a dip only a few sit at the cheap price: half a day's sales, as Flip
    qty = int(min(max(1, pd * days), gold * p["item_share"] / max(price, 1)))
    if qty < 1:
        return None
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
            if lo and seen(house, r["id"], D, lo, rng):
                t = trade(house, r["id"], D, lo, last, vendor.get(r["id"], 0), p["gold"], p)
                if t:
                    t["lane"] = r["lane"]
                    out["wolf-buy"].append(t)
        for r in rows:
            if r["signal"] in ("BUY", "STOCK") or not r.get("under"):
                continue
            orders["placed"] += 1
            for d in range(D, min(D + p["order_days"], last + 1)):
                lo = house.low(r["id"], d)
                if lo and lo <= r["under"] and seen(house, r["id"], d, r["under"], rng):
                    orders["filled"] += 1
                    t = trade(house, r["id"], d, r["under"], last, vendor.get(r["id"], 0), p["gold"], p)
                    if t:
                        t["lane"] = r["lane"]
                        out["wolf-under"].append(t)
                    break
        # the yardsticks, from materials that sell (class 7, the robot's trade goods) at least once a day
        for item in rng.sample(pool, min(len(buys), len(pool))):
            t = trade(house, item, D, house.low(item, D), last, vendor.get(item, 0), p["gold"], p)
            if t:
                out["random"].append(t)
        for item in pool:
            a = avg14(house, item, D)
            lo = house.low(item, D)
            if a and lo <= a * 0.85 and flip.per_day(house, item, D) >= 3 and seen(house, item, D, lo, rng):
                t = trade(house, item, D, lo, last, vendor.get(item, 0), p["gold"], p)
                if t:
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
    print(f"\n\"Buy under\" orders: {orders['filled']} of {orders['placed']} ever reached their price within "
          f"{P['order_days']} days ({f:.0%}).")
    print("Rows by lane and signal: " + ", ".join(f"{l}/{s} {n}" for (l, s), n in sorted(lanes.items())))
    if a.out:
        json.dump({k: v for k, v in allt.items()}, open(a.out, "w"))


if __name__ == "__main__":
    main()
