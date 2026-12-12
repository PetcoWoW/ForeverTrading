# Wolf's paper-trading lab: the market's record.
#
# Reads the price feed's history (the feed-history branch: history-<region>.json.gz, what the hourly robot keeps)
# and gives, per auction house and item, what the lab needs to replay a past day:
#   low(item, day)        the day's lowest price (the robot's robust low: the cheapest 5% of what was listed)
#   sales(item, day)      (sold, gold value, expired) seen that day
#   watched(day)          seconds the robot watched the house that day (sales are only counted while watched)
# Days are UTC day numbers (unix time / 86400), as in the feed.
import gzip, json, os, datetime

DAY0 = datetime.date(1970, 1, 1)
STRICT = os.environ.get("WOLF_LAB_STRICT", "1") != "0"


def day_str(d):
    return str(DAY0 + datetime.timedelta(days=int(d)))


class House:
    def __init__(self, hid, raw):
        self.id = int(hid)
        self.items = {}
        for k, it in raw["items"].items():
            l = {int(d): v for d, v in (it.get("l") or {}).items()}
            s = {int(d): v for d, v in (it.get("s") or {}).items()}
            hp = {int(h): v for h, v in (it.get("hp") or {}).items()}
            self.items[int(k)] = (l, s, hp)
        self.watched_s = {int(d): v for d, v in (raw.get("watched") or {}).items()}
        self.seen = {int(d) for d in (raw.get("seen") or {})}

    def low(self, item, day):
        r = self.items.get(item)
        return r[0].get(day) if r else None

    def sales(self, item, day):
        # (sold, value, expired). From Update 91 the robot also keeps a strict count (only listings that were among
        # the cheapest when they vanished: sellers taking theirs off don't count); the lab uses it where it exists
        r = self.items.get(item)
        v = r[1].get(day) if r else None
        if not v:
            return (0, 0, 0)
        if STRICT and len(v) >= 5:
            return (v[3], v[4], v[2])
        return (v[0], v[1], v[2])

    def hourly(self, item):
        r = self.items.get(item)
        return r[2] if r else {}

    def watched(self, day):
        return self.watched_s.get(day, 0)

    def sales_days(self):
        # days the robot watched at least 6 hours (a day it barely saw tells little)
        return sorted(d for d, w in self.watched_s.items() if w >= 6 * 3600)

    def avg_sale(self, item, day):
        n, v, _ = self.sales(item, day)
        return v / n if n > 0 else None


def load(path):
    raw = json.load(gzip.open(path))
    return {int(h): House(h, r) for h, r in raw.items()}


def default_path():
    return os.environ.get("WOLF_LAB_HISTORY", os.path.expanduser("~/labdata/history-us.json.gz"))
