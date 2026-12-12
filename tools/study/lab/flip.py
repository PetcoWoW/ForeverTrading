# Wolf's paper-trading lab: Flip with paper gold.
#
# 1. Ask Wolf (wolf.py), for every day replayed, which deals Flip would make from what the auction house showed at
#    the visit (that day's low, against Wolf's own price from the feed). Cached: Wolf runs once a day, not per path.
# 2. Trade them with paper gold, many times over (each path draws which deals were still there when you looked),
#    against what the market really did the days after: sells only at prices that traded, a share of each day's
#    sales, behind anything cheaper; the cut, deposits on what expires, Wolf's own reposting rule.
# 3. The same, buying at random from the same pool (what luck alone makes), to see whether Wolf's picks beat it.
# Every assumption is in P below, named, so each can be pushed to see what the result leans on.
import json, os, random, statistics as st

P = dict(
    gold=1000 * 10000,      # starting gold (copper)
    share=50,               # Flip with: % of the gold on you
    visit_hour=20,          # the daily visit, UTC hour (20 UTC: midday in the US)
    depth=0.5,              # cheap stock at the dip, in days of the item's sales (the lab has no order books)
    fill=None,              # chance the dip is still there when you look: None = measured by price band (below)
    share_low=0.3,          # of a day's sales you get when yours is the cheapest (matching: newest first)
    share_mid=0.0,          # ... when cheaper ones are listed but sales went through at your price or more (off: the
                            #     robot's "sold" includes sellers taking theirs off, so its average price runs high)
    visits=1,               # visits a day (each a chance the dip is there)
    rivals=1.0,             # share of the dips still yours when you're there (other flippers take the rest)
    cut=0.05,               # the house's cut
    deposit=0.30,           # deposit per 24h listing, as a share of the vendor price (lost when it expires)
    hold=7,                 # days a flip is kept (Wolf forgets one after a week), then valued at the market
    item_share=0.2,         # Wolf: one item at most a fifth of the flipping gold
    min_gain=2000,          # Wolf: at least 20s
    compete=None,           # measured competition (compete.py --out): who gets to the dips first, and how long you stay
                            # the cheapest when you sell. None = off (the old guesses above)
)
# measured from the robot's hourly lows (48 hours, all 12 houses): the share of hours a dip of 20%+ under the day
# before was still listed, by price band (tools/study/lab/README.md)
FILL_BY_BAND = [(1000, 0.38), (10000, 0.37), (100000, 0.34), (None, 0.33)]


# (Dec 6) the competition, measured per house and by how much the item really sells (compete.py): on a day with a dip
# 20%+ under the day before, the share of its hours the dip was listed (the chance it's there when you look); and how often the lowest price gets undercut from one hour to the
# next. On a mega house the dips are mostly gone within the hour and the low is beaten about every other hour
SALES_BANDS = [(5, "<5"), (50, "5-50"), (None, "50+")]


def sales_band(per_day):
    for top, name in SALES_BANDS:
        if top is None or per_day < top:
            return name


def load_compete(path):
    rows = json.load(open(path))["rows"]
    acc = {}
    for r in rows:
        for key in ((r["house"], sales_band(r["per_day"])), (r["house"], None)):
            a = acc.setdefault(key, [0, 0, 0, 0])
            a[0] += r["inday"][0]; a[1] += r["inday"][1]; a[2] += r["down"][0]; a[3] += r["down"][1]
    out = {}
    for key, (s1, n1, dn, steps) in acc.items():
        out[key] = (s1 / n1 if n1 >= 240 else None, dn / steps if steps >= 100 else None)
    return out


def compete_for(house_id, per_day, p):
    t = p.get("compete")
    if not t:
        return None, None
    fill, under = t.get((house_id, sales_band(per_day)), (None, None))
    hf, hu = t.get((house_id, None), (None, None))
    return (fill if fill is not None else hf), (under if under is not None else hu)


def sell_share(house_id, per_day, p):
    """of a day's sales, what you get with yours at the lowest. Measured: you stay the cheapest about 1/undercut hours
    (a fresh listing at the low sells first), so your share is those hours of the day's, times how often you repost"""
    _, under = compete_for(house_id, per_day, p)
    if under is None:
        return p["share_low"]
    hours = 1 / max(under, 1 / 24)
    return min(p["share_low"], hours / 24 * p["visits"])


def fill_for(price, p, house_id=None, per_day=None):
    if p["fill"] is not None:
        return p["fill"]
    if house_id is not None:
        fill, _ = compete_for(house_id, per_day or 0, p)
        if fill is not None:
            return fill
    for top, v in FILL_BY_BAND:
        if top is None or price < top:
            return v


def per_day(house, item, day, week=7):
    sold = sum(house.sales(item, d)[0] for d in range(day - week, day))
    w = sum(house.watched(d) for d in range(day - week, day))
    return sold / (w / 86400) if w >= 6 * 3600 else 0


def wolf_deals(house, days, p, cache=None, log=print):
    """Flip's deals per day, from Wolf itself: {day: {"deals": [...], "pool": [...]}}"""
    import feedgen, wolf
    if cache and os.path.exists(cache):
        got = json.load(open(cache))
        if all(str(d) in got for d in days):
            return {int(k): v for k, v in got.items()}
    out = {}
    for D in days:
        now = D * 86400 + p["visit_hour"] * 3600
        w = wolf.Wolf(feedgen.build(house, D, now), now, 10 ** 9)  # a deep purse: Wolf sizes, the lab caps by the path's gold
        browse, pool = {}, []
        for item in house.items:
            lo, prev = house.low(item, D), house.low(item, D - 1)
            if not (lo and prev):
                continue
            pd = per_day(house, item, D)
            if lo <= prev * 0.8:
                cheap = max(1, round(pd * p["depth"]))
                browse[item] = {"p": lo, "q": cheap, "cheap": cheap}
            if pd >= 5 and lo <= prev * 0.8:
                pool.append({"id": item, "price": lo, "post": prev, "perDay": pd})
        deals, cands = w.flip(browse, flip_max=40)
        # (95.5) the lab replays resale: a deal for a vendor or to disenchant pays on the spot, and isn't a flip to test
        deals = [d for d in deals if d.get("how", "resale") == "resale"]
        for d in deals:
            d["vendor"] = w.vendor(d["id"])
        for x in pool:
            x["vendor"] = w.vendor(x["id"])
        out[D] = {"deals": deals, "cands": cands, "pool": pool, "browse": len(browse), "errors": w.errors()}
        log(f"  {D}: {len(browse)} dips shown, {len(cands)} candidates, {len(deals)} deals")
        del w
    if cache:
        json.dump({str(k): v for k, v in out.items()}, open(cache, "w"))
    return out


# (Dec 6, Jay: "simulate how the most popular add-ons ... put those as players") Rival traders on their own rules,
# from the same days of the same house (the lab's own reading of their logic - not their code):
#   goonberg  Goonberg Terminal's flip: a 14-day market value (the daily values, the last 3 days counted triple);
#             a deal is under it by 5%+ after the cut; sold at that value (at the last 3 days' if that's lower: it's
#             falling); as many as sell in 3 days
#   tsm       a TradeSkillMaster-style default sniper: under 80% of the 14-day average, posted at the average
def day_value(house, item, d):
    n, v, _ = house.sales(item, d)
    if n and v:
        return v / n
    return house.low(item, d)


def rival_deals(house, D, rule, p):
    out = []
    for item in house.items:
        lo = house.low(item, D)
        if not lo:
            continue
        pd = per_day(house, item, D)
        if pd < 1:
            continue
        vals = [(d, day_value(house, item, d)) for d in range(D - 14, D)]
        vals = [(d, v) for d, v in vals if v]
        if len(vals) < 6:
            continue
        if rule == "goonberg":
            w = [(3 if d >= D - 3 else 1) for d, _ in vals]
            mv = sum(v * k for (_, v), k in zip(vals, w)) / sum(w)
            last3 = [v for d, v in vals if d >= D - 3]
            post = min(mv, sum(last3) / len(last3)) if last3 else mv
            if lo * 1.05 <= post * (1 - p["cut"]):
                out.append({"id": item, "price": lo, "post": post, "perDay": pd, "qty": max(1, int(pd * 3))})
        elif rule == "tsm":
            avg = sum(v for _, v in vals) / len(vals)
            if lo <= avg * 0.8:
                out.append({"id": item, "price": lo, "post": avg, "perDay": pd, "qty": max(1, int(pd * p["depth"]))})
    # the biggest gains first, as a trader would take them
    out.sort(key=lambda d: -(d["post"] * (1 - p["cut"]) - d["price"]) * d["qty"])
    return out[:40]


def simulate(house, plan, days, last_day, p, rng, pick="wolf"):
    """One path. plan: wolf_deals' output. pick: "wolf", or "random" (the same number of buys from the dip pool)."""
    cash = p["gold"]
    lots, trades, equity = [], [], []
    for D in range(days[0], last_day + 1):
        # the visit: what sold since, then reposting (Wolf: match the lowest when beaten, never under the floor)
        for lot in lots:
            if lot["left"] <= 0 or D <= lot["day"]:
                continue
            lo = house.low(lot["id"], D)
            n, v, _ = house.sales(lot["id"], D)
            avg = v / n if n else None
            if lo is None or n == 0:
                fill = 0
            elif lot["ask"] <= lo:
                fill = sell_share(house.id, lot["perDay"], p) * n
            elif avg and lot["ask"] <= avg:
                fill = p["share_mid"] * n
            else:
                fill = 0
            sold = min(lot["left"], int(fill))
            if sold:
                cash += sold * lot["ask"] * (1 - p["cut"])
                lot["got"] += sold * lot["ask"] * (1 - p["cut"])
                lot["left"] -= sold
                if lot["left"] == 0:
                    lot["sold_day"] = D
            if lot["left"] > 0:
                # what didn't sell expired: its deposit is gone; repost (at the lowest, if that's over the floor)
                dep = p["deposit"] * lot["vendor"] * lot["left"]
                cash -= dep
                lot["fees"] += dep
                if lo is not None and lo < lot["ask"] and lo >= lot["floor"]:
                    lot["ask"] = lo
        # flips kept past the hold: valued at the market (sold at the day's low, after the cut)
        for lot in lots:
            if lot["left"] > 0 and D - lot["day"] >= p["hold"]:
                lo = house.low(lot["id"], D) or lot["ask"]
                lot["marked"] += lot["left"] * lo * (1 - p["cut"])
                cash += lot["left"] * lo * (1 - p["cut"])
                lot["left"] = 0
        # buying (on the days being replayed)
        if D in plan and D <= days[-1]:
            budget = cash * p["share"] / 100
            if pick == "wolf":
                wants = plan[D]["deals"]
            elif pick in ("goonberg", "tsm"):
                wants = rival_deals(house, D, pick, p)
                for d in wants:
                    d["vendor"] = plan[D].get("vendors", {}).get(d["id"]) or 0
            else:
                k = len(plan[D]["deals"])
                pool = plan[D]["pool"]
                wants = rng.sample(pool, min(k, len(pool))) if k else []
            for d in wants:
                price = d["price"]
                f = 1 - (1 - fill_for(price, p, house.id, d.get("perDay"))) ** p["visits"]
                if rng.random() > f * p["rivals"]:
                    continue  # gone before you looked
                qty = d.get("qty") or max(1, int(min(d["perDay"] * p["depth"], d["perDay"] * 0.3 * 3)))
                qty = min(qty, int(budget * p["item_share"] / max(price, 1)), int(cash / max(price, 1)))
                if qty < 1:
                    continue
                post = d["post"]
                if (post * (1 - p["cut"]) - price) * qty < p["min_gain"] and pick == "wolf":
                    continue
                cost = qty * price
                cash -= cost
                dep = p["deposit"] * d["vendor"] * qty  # posting it: the deposit comes back when it sells
                lots.append({"id": d["id"], "day": D, "qty": qty, "left": qty, "cost": cost, "ask": post,
                             "floor": price / (1 - p["cut"]), "vendor": d["vendor"], "got": 0, "marked": 0,
                             "fees": 0, "sold_day": None, "conf": d.get("conf"), "price": price,
                             "perDay": d.get("perDay") or 0})
                budget -= cost
        inv = sum(l["left"] * (house.low(l["id"], D) or l["ask"]) * (1 - p["cut"]) for l in lots)
        equity.append(cash + inv)
    # the end: what's left valued at the last day's market
    for lot in lots:
        if lot["left"] > 0:
            lo = house.low(lot["id"], last_day) or lot["ask"]
            lot["marked"] += lot["left"] * lo * (1 - p["cut"])
            lot["open"] = lot["left"]
            lot["left"] = 0
    for lot in lots:
        lot["pnl"] = lot["got"] + lot["marked"] - lot["cost"] - lot["fees"]
        trades.append(lot)
    return trades, equity


def summarize(paths, p, days):
    """paths: [(trades, equity)] -> the numbers, as medians with a 10-90% range over the paths"""
    def rng_(xs):
        xs = sorted(xs)
        if not xs:
            return (0, 0, 0)
        q = lambda f: xs[min(len(xs) - 1, int(f * (len(xs) - 1)))]
        return (q(0.1), q(0.5), q(0.9))
    per = {"pnl": [], "trades": [], "win": [], "sold_full": [], "spent": [], "dd": [], "pf": [], "days_to_sell": []}
    by_conf = {}
    for trades, equity in paths:
        pnl = sum(t["pnl"] for t in trades)
        per["pnl"].append(pnl / 10000)
        per["trades"].append(len(trades))
        wins = [t for t in trades if t["pnl"] > 0]
        per["win"].append(len(wins) / len(trades) if trades else 0)
        per["sold_full"].append(sum(1 for t in trades if t["sold_day"] is not None) / len(trades) if trades else 0)
        per["spent"].append(sum(t["cost"] for t in trades) / 10000)
        gw = sum(t["pnl"] for t in wins)
        gl = -sum(t["pnl"] for t in trades if t["pnl"] < 0)
        per["pf"].append(gw / gl if gl > 0 else (9.99 if gw > 0 else 0))
        dts = [t["sold_day"] - t["day"] for t in trades if t["sold_day"] is not None]
        if dts:
            per["days_to_sell"].append(st.median(dts))
        peak, dd = p["gold"], 0
        for e in equity:
            peak = max(peak, e)
            dd = max(dd, (peak - e) / peak)
        per["dd"].append(dd)
        for t in trades:
            c = by_conf.setdefault(t.get("conf"), {"n": 0, "win": 0, "pnl": 0})
            c["n"] += 1
            c["win"] += t["pnl"] > 0
            c["pnl"] += t["pnl"] / 10000
    n = len(paths)
    out = {k: rng_(v) for k, v in per.items()}
    out["per_day"] = tuple(x / len(days) for x in out["pnl"])
    out["by_conf"] = {str(k): {"trades": v["n"] / n, "win": v["win"] / max(v["n"], 1), "pnl": v["pnl"] / n}
                      for k, v in by_conf.items()}
    return out
