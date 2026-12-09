# Wolf's paper-trading lab: the market's phases (Dec 9 study). A rule that works in the run-up to a raid can fail in
# its launch week, so every test is graded per phase, and nothing is tuned across phases.
#   leveling          Nov 4 - Nov 29: the server levels; leveling materials are the market
#   run-up            Nov 30 - Dec 9: stocking for the raids (they open Dec 9, 3 pm PST: Blizzard)
#   launch week       Dec 10 - Dec 14: the first raid nights, stock held back comes out
#   raid weeks 2-3    Dec 15 - Dec 28: from the first reset (NA: Tuesdays, 7 am PST); stock gets burned
#   settled           Dec 29 on, until the next content (spring 2027)
# UTC day numbers (unix time / 86400).
import datetime

DAY0 = datetime.date(1970, 1, 1)


def day(y, m, d):
    return (datetime.date(y, m, d) - DAY0).days


PHASES = [
    (day(2026, 11, 4), "leveling"),
    (day(2026, 11, 30), "run-up"),
    (day(2026, 12, 10), "launch week"),
    (day(2026, 12, 15), "raid weeks 2-3"),
    (day(2026, 12, 29), "settled"),
]
ORDER = [name for _, name in PHASES]


def of(d):
    name = None
    for start, n in PHASES:
        if d >= start:
            name = n
    return name or "before launch"


def split(trades, key="day"):
    """{phase: [trades]} in phase order"""
    out = {}
    for t in trades:
        out.setdefault(of(t[key]), []).append(t)
    return {k: out[k] for k in ORDER if k in out}


# (Dec 9) out of sample: every result is shown on two halves of the houses (odd and even ids, each half with mega and
# smaller houses). A rule tuned on one half is checked on the other; a result that holds on only one is luck. From
# the second whole clean week (Dec 7-13 against Nov 30-Dec 6), by week too.
def half(house_id):
    return "odd houses" if int(house_id) % 2 else "even houses"


def week(d):
    return "week of Nov 30" if d < day(2026, 12, 7) else ("week of Dec 7" if d < day(2026, 12, 14) else "later")
