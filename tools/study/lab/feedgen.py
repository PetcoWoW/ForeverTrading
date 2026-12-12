# Wolf's paper-trading lab: the price feed as it would have been on a past day.
#
# Writes a Data/Feed.lua (the same format tools/feed/build.mjs writes) holding one house as Wolf would have read it
# at `now` on day D: "the price now" is the last whole day's low (the hourly feed's lowest, at day resolution), the
# week of sales is the 7 whole days before D, the daily lows are the 30 days up to D-1. Nothing from day D or later
# goes in: the lab can't peek. The house is written under the id Wolf's test login uses (110: PvP Alliance), so
# any house replays through the same client.
SHIP_DAYS, SALES_DAYS, DAILY_SALES = 30, 7, 14


def b36(n):
    if n is None:
        return ""
    n = int(round(n))
    if n == 0:
        return "0"
    s, neg = "", n < 0
    n = abs(n)
    while n:
        n, r = divmod(n, 36)
        s = "0123456789abcdefghijklmnopqrstuvwxyz"[r] + s
    return ("-" if neg else "") + s


def build(house, day, now, slot=110):
    days = list(range(day - SHIP_DAYS + 1, day + 1))
    week = [d for d in range(day - SALES_DAYS, day)]
    watched = sum(house.watched(d) for d in week)
    parts, sold_parts, month_parts = [], [], []
    rate_days = list(range(day - DAILY_SALES, day))
    for item in sorted(house.items):
        l, s, _ = house.items[item]
        p = l.get(day - 1)
        sold = value = expired = 0
        for d in week:
            x = s.get(d)
            if x:
                sold += x[0]; value += x[1]; expired += x[2]
        if sold == 0:
            ms = mv = 0
            for d in days[:-1]:
                x = s.get(d)
                if x:
                    ms += x[0]; mv += x[1]
            if ms > 0:
                month_parts.append(f"{item}={b36(mv / ms)},{b36(ms)};")
        per_day = sold / max(watched / 86400, 1e-9) if watched else 0
        q = max(1, round(per_day)) if p is not None else None
        lows = [b36(l.get(d)) if d < day else "" for d in days]
        parts.append(f"{item}=" + ",".join([b36(p) if p is not None else "", b36(q), b36(1 if q else None), b36(sold),
                                             b36(value), b36(watched / 3600), b36(expired)] + lows) + ";")
        rates = []
        for d in rate_days:
            w = house.watched(d) / 3600
            if w < 6:
                rates.append("")
            else:
                x = s.get(d)
                rates.append(b36(((x[0] if x else 0) / w) * 24 * 10))
        if any(v not in ("", "0") for v in rates):
            sold_parts.append(f"{item}=" + ",".join(rates) + ";")
    seen = [d for d in days if d < day and d in house.seen]
    t = now - 1800
    return f'''local ADDON, FT = ...
FT.FEED = {{
    v = 1,
    built = {t},
    days = {SHIP_DAYS},
    regions = {{
        [1] = {{
            name = "us",
            houses = {{
                [{slot}] = {{ t = {t}, firstDay = {days[0]}, seen = "{",".join(map(str, seen))}", data = "{"".join(parts)}", soldFirst = {rate_days[0]}, sold = "{"".join(sold_parts)}", hourFirst = {now // 3600 - 47}, hourly = "", month = "{"".join(month_parts)}", est = 0, own = {round(watched / 3600)} }},
            }},
        }},
    }},
}}
'''
