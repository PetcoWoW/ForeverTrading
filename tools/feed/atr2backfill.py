# Auctionator's price history -> a backfill file for the price robot (tools/feed/backfill/<house>-auctionator.json.gz)
# Reads a player's SavedVariables\Auctionator.lua (never run as code: its Lua strings are read by hand), takes the
# price database of one realm type and faction ("PvE Horde"), and writes daily lows by unix day:
#   { seen: [days with a whole scan], items: { itemID: { unixDay: low } } }
# Auctionator's database (version 8) keeps each realm's prices as CBOR, split over several strings; a day is
# counted from Jan 1 2020. Gear kept by item level ("gr:id:ilvl") counts for its item when the item has no own line.
# Only prices go in: nothing else of the file (settings, lists, posting history) is read.
# python3 tools/feed/atr2backfill.py <Auctionator.lua> "<realm key, e.g. PvE Horde>" <out.json.gz>
import gzip, json, re, sys
import cbor2

DAY0 = 18262          # Jan 1 2020 in unix days: Auctionator's day 0
SCAN_DAY_ITEMS = 150  # a day with this many items priced was a whole scan (Wolf's rule, Sources/Auctionator.lua)

def lua_strings(text, start, end):
    """The quoted Lua strings between two offsets, as bytes."""
    out, i = [], start
    while True:
        i = text.find(b'"', i, end)
        if i < 0:
            return out
        i += 1
        buf = bytearray()
        while i < end:
            c = text[i]
            if c == 0x22:  # "
                i += 1
                break
            if c == 0x5C:  # backslash
                n = text[i + 1]
                if 0x30 <= n <= 0x39:
                    m = re.match(rb"\d{1,3}", text[i + 1:i + 4])
                    buf.append(int(m.group(0)) & 0xFF)
                    i += 1 + len(m.group(0))
                    continue
                buf.append({0x6E: 10, 0x72: 13, 0x74: 9, 0x61: 7, 0x62: 8, 0x66: 12, 0x76: 11}.get(n, n))
                i += 2
                if n == 0x0A:  # a backslash-newline is a newline (already appended)
                    pass
                continue
            buf.append(c)
            i += 1
        out.append(bytes(buf))

def key_str(k):
    return k.decode("utf-8", "replace") if isinstance(k, (bytes, bytearray)) else str(k)

def main(src, realm, dst):
    text = open(src, "rb").read()
    db = text.find(b"AUCTIONATOR_PRICE_DATABASE = {")
    if db < 0:
        sys.exit("no price database in that file")
    head = text.find(('["%s"] = {' % realm).encode(), db)
    if head < 0:
        keys = re.findall(rb'\["([^"]+)"\] = \{', text[db:db + 200000])
        sys.exit("no %r in it; it has: %s" % (realm, ", ".join(k.decode() for k in keys)))
    end = text.find(b'["serialized"]', head)
    chunks = lua_strings(text, head + len(realm) + 8, end)
    entries = {}
    for ch in chunks:
        part = cbor2.loads(ch)
        for k, v in part.items():
            entries[key_str(k)] = v
    items, per_day = {}, {}
    gear = {}
    for k, e in entries.items():
        if not isinstance(e, dict):
            continue
        e = {key_str(a): b for a, b in e.items()}
        h = {key_str(a): b for a, b in (e.get("h") or {}).items()}
        l = {key_str(a): b for a, b in (e.get("l") or {}).items()}
        lows = {}
        for dk, high in h.items():
            if not dk.isdigit() or not isinstance(high, (int, float)):
                continue
            low = l.get(dk, high)
            if isinstance(low, (int, float)) and low > 0:
                lows[int(dk) + DAY0] = int(low)
        if not lows:
            continue
        m = re.match(r"^gr:(\d+):", k)
        if m:
            g = gear.setdefault(m.group(1), {})
            for d, p in lows.items():
                g[d] = min(g.get(d, p), p)
        elif k.isdigit():
            items[k] = lows
    for iid, lows in gear.items():
        items.setdefault(iid, lows)
    for lows in items.values():
        for d in lows:
            per_day[d] = per_day.get(d, 0) + 1
    seen = sorted(d for d, n in per_day.items() if n >= SCAN_DAY_ITEMS)
    out = {"seen": seen, "items": {k: {str(d): p for d, p in sorted(v.items())} for k, v in sorted(items.items(), key=lambda x: int(x[0]))}}
    with gzip.open(dst, "wt", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"))
    days = sorted(per_day)
    print("%s: %d items, days %s .. %s (%d), whole scans on %d days" % (realm, len(items),
          days[0] if days else "-", days[-1] if days else "-", len(days), len(seen)))

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3])
