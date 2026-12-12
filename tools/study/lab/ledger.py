# Wolf's paper-trading lab: the live paper ledger (Dec 9 study).
#
# A backtest can be tuned until it lies; a ledger can't. Each day, every trade rule's picks are written down as of
# that morning - decided on prices up to the day before, before anyone knows how they turn out - then graded against
# every day's prices that follow. The robot runs it once a day (WolfRobot: .github/workflows/ledger.yml) and keeps it
# in its private repository; entries older than 28 days are dropped (Blizzard's API terms).
#
# The rules (the study's five trades, Wolf's own Invest for the gate, and random picks as the yardstick), all through
# the lab's realism (invest.py): a dip is caught only if still listed (half that when a rival wants it), anything else
# at an ordinary visit's price, at most half a day's sales at a dip, sold as a share of real sales at the day's low,
# never under cost, the 5% cut and deposits; out after 14 days at the day's low.
#   flip      Wolf Flip's deals for the day's dips (Wolf itself)
#   craft     a crafted item 15%+ over its materials after the cut, 5+ sold a day, no cooldown crafts
#   dump      yesterday 15% under its 2-week average, still selling 3+ a day: bought today
#   hold      Wolf's Hold list (near the vendor floor), bought today
#   sell      raid stock to sell now: graded on whether holding on would have lost (the price 3 and 7 days later)
#   invest    Wolf's own Invest BUY / STOCK rows (the gate the rebuild has to beat)
#   random    items that sell 5+ a day, picked at random (the yardstick)
#
#   python3 tools/study/lab/ledger.py --history history-us.json.gz --ledger ledger.json --card SCORECARD.md
import argparse, datetime, json, os, random, statistics as st, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import data, flip, invest, phases

HOUSES = invest.ALL
KEEP_DAYS = 28
HOLD_DAYS = 14
PER_RULE = 10  # picks a rule writes down a house a day at most (the best first)
CUT = 0.05


def rng_for(*key):
    return random.Random("-".join(map(str, key)))


def wolf_picks(house, D):
    """Wolf itself on the morning of D: Flip's deals for the day's dips, its Hold list, its Invest buys"""
    import feedgen, wolf
    now = D * 86400 + 20 * 3600
    w = wolf.Wolf(feedgen.build(house, D, now), now, 10 ** 9)
    rows = [dict(r.items()) for r in w.lua.eval("function(...) " + invest.ASK + " end")(w.ns).values()]
    browse = {}
    for i in house.items:
        lo, prev = house.low(i, D), house.low(i, D - 1)
        if lo and prev and lo <= prev * 0.8:
            q = max(1, round(flip.per_day(house, i, D) * flip.P["depth"]))
            browse[i] = {"p": lo, "q": q, "cheap": q}
    deals, _ = w.flip(browse, flip_max=40)
    deals = [d for d in deals if d.get("how", "resale") == "resale"]
    ids = {r["id"] for r in rows} | {d["id"] for d in deals}
    vendor = {i: w.vendor(i) or 0 for i in ids}
    del w
    return rows, deals, vendor


def craft_picks(house, D, rec, vb, timed):
    out = []
    for made, rs in rec.items():
        pd = flip.per_day(house, made, D)
        lo = house.low(made, D - 1)
        if pd < 5 or not lo or made in vb or made in timed:
            continue
        for n, mats in rs:
            cost = 0
            for m, k in mats:
                pr = vb.get(m) or house.low(m, D - 1)
                if not pr:
                    cost = None
                    break
                cost += pr * k
            if cost and lo * (1 - CUT) >= cost / n * 1.15:
                out.append((made, n, mats, (lo * (1 - CUT) - cost / n) * min(pd, 40)))
                break
    out.sort(key=lambda x: -x[3])
    return out[:PER_RULE]


def record(H, ledger, D, log=print):
    """write down every rule's picks for day D (decided on what was known before D), once"""
    if str(D) in ledger["days"]:
        return 0
    import anchors, trades
    _, vb, rec = anchors.vendor_data(H, D - 1)
    timed = trades.timed()
    n0 = len(ledger["entries"])

    def add(rule, house, item, price, qty, vendor=0, **kw):
        if price and qty >= 1:
            ledger["entries"].append(dict(rule=rule, house=house.id, item=item, day=D, price=round(price),
                                          qty=int(qty), vendor=vendor, phase=phases.of(D), **kw))

    for hid in HOUSES:
        h = H[hid]
        rows, deals, vendor = wolf_picks(h, D)
        deals.sort(key=lambda d: -(d.get("gain") or 0))
        for d in deals[:PER_RULE]:
            # Flip's dip: caught only if still listed at the visit (and a rival may want it)
            c = invest.contested(h, d["id"], D, d["price"])
            if rng_for("flip", hid, d["id"], D).random() < flip.fill_for(d["price"], flip.P) * (invest.RIVALS if c else 1):
                add("flip", h, d["id"], d["price"], min(d["qty"], max(1, flip.per_day(h, d["id"], D) * flip.P["depth"])),
                    vendor.get(d["id"], 0), ask=round(d["post"]), contested=c)
        for lane, rule in (("hold", "hold"), (None, "invest")):
            picks = [r for r in rows if r["signal"] in ("BUY", "STOCK") and (r["lane"] == lane if lane else r["lane"] != "hold")]
            for r in picks[:PER_RULE]:
                lo = h.low(r["id"], D)
                f = lo and invest.fill(h, r["id"], D, lo, rng_for(rule, hid, r["id"], D))
                if f:
                    qty = min(max(1, flip.per_day(h, r["id"], D) * invest.P["size_days"]),
                              invest.P["gold"] * invest.P["item_share"] / max(f[0], 1))
                    add(rule, h, r["id"], f[0], qty, vendor.get(r["id"], 0), contested=f[1])
        for made, n, mats, _ in craft_picks(h, D, rec, vb, timed):
            cost = 0
            for m, k in mats:
                pr = vb.get(m) or (h.low(m, D) and invest.visit(h.low(m, D)))
                if not pr:
                    cost = None
                    break
                cost += pr * k
            if cost:
                each = cost / n
                qty = min(flip.per_day(h, made, D) * 0.5, invest.P["gold"] * invest.P["item_share"] / max(each, 1))
                add("craft", h, made, each, qty)
        dump = []
        for i in h.items:
            a, y, lo = invest.avg14(h, i, D - 1), h.low(i, D - 1), h.low(i, D)
            pd = flip.per_day(h, i, D)
            if a and y and lo and y <= a * 0.85 and pd >= 3:
                dump.append((pd * y, i, lo))
        dump.sort(reverse=True)
        for _, i, lo in dump[:PER_RULE]:
            f = invest.fill(h, i, D, lo, rng_for("dump", hid, i, D))
            if f:
                qty = min(max(1, flip.per_day(h, i, D) * invest.P["size_days"]), invest.P["gold"] * invest.P["item_share"] / max(f[0], 1))
                add("dump", h, i, f[0], qty, contested=f[1])
        # raid stock to sell now: up 25%+ in the week before, still selling well (graded as a call, not a buy)
        sell = []
        for i in h.items:
            a, y = h.low(i, D - 8), h.low(i, D - 1)
            if a and y and y >= a * 1.25 and flip.per_day(h, i, D) >= 5:
                sell.append((flip.per_day(h, i, D) * y, i, y))
        sell.sort(reverse=True)
        for _, i, y in sell[:PER_RULE]:
            add("sell", h, i, y, 1)
        pool = [i for i in h.items if h.low(i, D) and flip.per_day(h, i, D) >= 5]
        r = rng_for("random", hid, D)
        for i in r.sample(pool, min(PER_RULE, len(pool))):
            f = invest.fill(h, i, D, h.low(i, D), r)
            if f:
                qty = min(max(1, flip.per_day(h, i, D) * invest.P["size_days"]), invest.P["gold"] * invest.P["item_share"] / max(f[0], 1))
                add("random", h, i, f[0], qty, contested=f[1])
        log(f"  {hid} {data.day_str(D)}: {sum(1 for e in ledger['entries'][n0:] if e['house'] == hid)} entries")
    ledger["days"].append(str(D))
    return len(ledger["entries"]) - n0


def grade(H, ledger, last):
    """every entry against every day's prices since (recomputed from the start each time: the same answer every run)"""
    for e in ledger["entries"]:
        h = H.get(e["house"])
        if not h or last <= e["day"]:
            continue
        if e["rule"] == "sell":
            # a sell call is right when holding on would have lost: the price 3 and 7 days later
            p3, p7 = h.low(e["item"], e["day"] + 3), h.low(e["item"], e["day"] + 7)
            e["later3"] = round(p3 / e["price"] - 1, 3) if p3 and e["day"] + 3 <= last else None
            e["later7"] = round(p7 / e["price"] - 1, 3) if p7 and e["day"] + 7 <= last else None
            continue
        end = min(last, e["day"] + HOLD_DAYS)
        p = dict(invest.P)
        if e.get("contested"):
            p["sell_share"] *= invest.RIVALS
        if e["rule"] == "flip" and e.get("ask"):
            # Flip posts at its own price, matching the lowest when beaten, never under cost after the cut
            got, marked, sold, days, fees = invest.hold(h, e["item"], e["day"], e["price"], e["qty"], end, e["vendor"], p)
        else:
            got, marked, sold, days, fees = invest.hold(h, e["item"], e["day"], e["price"], e["qty"], end, e["vendor"], p)
        cost = e["qty"] * e["price"]
        e.update(got=round(got), marked=round(marked), fees=round(fees), sold=sold, pnl=round(got + marked - fees - cost),
                 closed=sold >= e["qty"] or end >= e["day"] + HOLD_DAYS)


def card(ledger, last, names=None):
    nm = (lambda i: (names or {}).get(str(i), {}).get("n", str(i)))
    lines = [f"# Wolf's paper ledger, graded to {data.day_str(last)}", "",
             "Every rule's picks, written down the morning they were made and graded against the prices since "
             "(tools/study/lab/ledger.py). Gold per 1,000g put in counts what sold plus what's left at today's lowest "
             "price after the cut. The sell rule is graded on whether holding on would have lost.", ""]
    rules = ["flip", "craft", "dump", "hold", "invest", "random"]
    for ph in phases.ORDER:
        es = [e for e in ledger["entries"] if e["phase"] == ph and "pnl" in e]
        sl = [e for e in ledger["entries"] if e["phase"] == ph and e["rule"] == "sell" and e.get("later3") is not None]
        if not es and not sl:
            continue
        lines += [f"## {ph}", "", "| Rule | Picks | Gold per 1,000g | Won | Sold | Odd houses | Even houses |", "|---|---|---|---|---|---|---|"]
        for r in rules:
            xs = [e for e in es if e["rule"] == r]
            if not xs:
                continue

            def k(ys):
                c = sum(e["qty"] * e["price"] for e in ys)
                return f"{sum(e['pnl'] for e in ys) / c * 1000:+.0f}g" if c else ""
            won = sum(1 for e in xs if e["pnl"] > 0) / len(xs)
            sold = sum(e["sold"] for e in xs) / max(1, sum(e["qty"] for e in xs))
            lines.append(f"| {r} | {len(xs)} | {k(xs)} | {won:.0%} | {sold:.0%} | "
                         f"{k([e for e in xs if e['house'] % 2])} | {k([e for e in xs if not e['house'] % 2])} |")
        if sl:
            right = sum(1 for e in sl if e["later3"] <= 0) / len(sl)
            lines += ["", f"Sell calls: {len(sl)}, right {right:.0%} of the time after 3 days "
                      f"(median price then {st.median(e['later3'] for e in sl):+.0%})"
                      + (f", after 7 days {st.median(e['later7'] for e in sl if e.get('later7') is not None):+.0%}"
                         if any(e.get("later7") is not None for e in sl) else "")]
        best = sorted((e for e in es if e["rule"] != "random"), key=lambda e: -e["pnl"])[:5]
        if best:
            lines += ["", "Best picks: " + "; ".join(f"{e['rule']} {nm(e['item'])} on {e['house']} "
                                                       f"{e['pnl'] / 10000:+.0f}g" for e in best)]
        lines.append("")
    return "\n".join(lines)


def lua_stats(ledger, days=14):
    """the ledger's results per rule over the last `days`, as a line of Lua for the price feed (no prices): picks,
    gold per 1,000g, % won - Wolf shows them beside its calls (FT.Cases.Record). The sell rule: % of calls right."""
    es = ledger.get("entries", [])
    if not es:
        return ""
    newest = max(e["day"] for e in es)
    out = []
    for rule in ("craft", "flip", "dump", "hold", "invest", "random"):
        xs = [e for e in es if e["rule"] == rule and "pnl" in e and e["day"] > newest - days]
        cost = sum(e["qty"] * e["price"] for e in xs)
        if xs and cost:
            won = sum(1 for e in xs if e["pnl"] > 0) / len(xs)
            out.append(f"{rule} = {{ {len(xs)}, {round(sum(e['pnl'] for e in xs) / cost * 1000)}, {round(won * 100)} }}")
    sl = [e for e in es if e["rule"] == "sell" and e.get("later3") is not None and e["day"] > newest - days]
    if sl:
        out.append(f"sell = {{ {len(sl)}, 0, {round(sum(1 for e in sl if e['later3'] <= 0) / len(sl) * 100)} }}")
    if not out:
        return ""
    return "if FT.FEED then FT.FEED.lab = { " + ", ".join(out) + " } end"


def main():
    if len(sys.argv) >= 3 and sys.argv[1] == "--stats":
        # python3 ledger.py --stats ledger.json [FT|WolfDen]: the feed's line
        ledger = json.load(open(sys.argv[2])) if os.path.exists(sys.argv[2]) else {}
        line = lua_stats(ledger)
        if len(sys.argv) >= 4 and sys.argv[3] == "WolfDen":
            line = line.replace("if FT.FEED then FT.FEED.lab", "if WolfDen and WolfDen.FEED then WolfDen.FEED.lab")
        print(line)
        return
    ap = argparse.ArgumentParser()
    ap.add_argument("--history", default=data.default_path())
    ap.add_argument("--ledger", default=os.path.expanduser("~/labdata/ledger.json"))
    ap.add_argument("--card", default=None)
    ap.add_argument("--names", default=None, help="items-us.json.gz (the archive's item names)")
    ap.add_argument("--day", type=int, default=None, help="the day to write down (default: the last whole day)")
    a = ap.parse_args()
    H = data.load(a.history)
    last = max(max(h.sales_days() or [0]) for h in H.values())
    whole = last - 1  # the record's last day is still running
    ledger = json.load(open(a.ledger)) if os.path.exists(a.ledger) else {"v": 1, "days": [], "entries": []}
    D = a.day or whole
    n = record(H, ledger, D)
    print(f"wrote down {n} picks for {data.day_str(D)}")
    grade(H, ledger, whole)
    cutoff = whole - KEEP_DAYS
    ledger["entries"] = [e for e in ledger["entries"] if e["day"] > cutoff]
    ledger["days"] = [d for d in ledger["days"] if int(d) > cutoff]
    json.dump(ledger, open(a.ledger, "w"))
    if a.card:
        import gzip
        names = json.load(gzip.open(a.names))["items"] if a.names and os.path.exists(a.names) else None
        open(a.card, "w").write(card(ledger, whole, names))
        print(f"scorecard: {a.card}")


if __name__ == "__main__":
    main()
