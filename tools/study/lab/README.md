# Wolf's paper-trading lab

Replays past days of the WoW Forever auction houses, asks **Wolf's own code** what it would have done each day, and
trades it with paper gold against what the market really did next. It answers one question: when Wolf makes a call,
how often is it right, and what does it make?

**28 days at most.** Everything the lab reads is Blizzard API data, and Blizzard's API terms (section 2(s)) allow 30
days. The robot keeps 28 days, the archive branch is a rolling 28 days, and local copies (`~/labdata`) are deleted
once they hold anything older: fetch fresh ones instead. What the lab learns is kept as findings (rates, fitted
pulls, the forecast doc), never as prices.

## Run it

```
# the record: the hourly robot's history (feed-history branch)
git fetch --depth=1 origin feed-history && git show FETCH_HEAD:history-us.json.gz > ~/labdata/history-us.json.gz

python3 tools/study/lab/run.py   --history ~/labdata/history-us.json.gz --days 20788-20790 --last 20791
python3 tools/study/lab/calls.py --history ~/labdata/history-us.json.gz --days 20788-20790 --last 20791
```

Days are UTC day numbers (20788 = Dec 1 2026). `--days` are the days Wolf decides on; `--last` is the last whole
day of outcomes. Needs `lupa` (the test harness's Lua).

## How it works

- `data.py` reads the record: per house and item, each day's low (the robot's robust low: the cheapest 5% of what
  was listed), what sold, and the hours watched.
- `feedgen.py` writes the price feed as it was the morning of a past day. Nothing from that day on goes in.
- `wolf.py` boots the real addon in the test harness (tools/test/wowmock.lua) with the clock on that day and that
  feed: about 3 seconds a day, nothing carried over.
- `flip.py` gets Flip's deals from Wolf for the dips the house showed at the visit, then trades them on many paths
  with paper gold. It also runs random picks from the same dips as the yardstick: what luck alone makes.
- `run.py` runs every house as its own account, plus stress tests.
- `calls.py` grades the brain's BUY / SELL / HOLD / WAIT calls on every item against the next days' prices, and
  against the market's own move over the same days.

## Assumptions (all named in `flip.P`; `run.py` pushes each one)

| Setting | Default | Why |
|---|---|---|
| A dip is still there when you look | 33-38% by price band | Measured: share of hours a 20%+ dip stayed listed (hourly lows, 48 h, 12 houses) |
| Visits a day | 1 | |
| Rivals | none | Stress: half the dips taken by others |
| Cheap stock at a dip | half a day's sales | No order books in the record; stress: 0.2 |
| Selling | 30% of a day's sales, only when yours is the day's lowest | The robot's "sold" includes sellers cancelling, so its average price runs high; selling above the low isn't counted |
| Deposit | 30% of the vendor price per 24 h listing, lost when it expires | Forever's formula isn't known; stress: double |
| Reposting | Wolf's rule: match the lowest when beaten, never under the price paid after the cut | |
| Held | 7 days, then valued at the day's low after the cut | Wolf forgets a flip after a week |

## What the record can't tell yet

- **Before Nov 29 the daily lows are raw minimums**: one misposted listing (Runecloth at 1c) was the day's price.
  Only use days from Nov 30 on.
- **Sales include cancellations.** A listing that vanishes early is counted as sold. Counts and average sale prices
  run high, so the lab only sells at the day's low.
- **Hourly lows are kept 48 hours**, and there are no order books, so dips are judged a day at a time.

From Dec 5 the robot keeps more for the lab (archive branch only, nothing shipped to players):

1. **A strict sales count** next to the usual one: a vanished listing counts only if it was within 10% of the
   item's price the hour before. The lab uses it where it exists (`WOLF_LAB_STRICT=0` for the old count).
2. **The busiest 500 items' order book, hour by hour, for good**: the price, the prices at 25% and 50% of what's
   listed, how many at the cheapest price, and how many in all. It's kept in the archive as
   `<region>-<YYYY-MM>-hours.json.gz`. Once there's a week of it, the lab can judge dips by the hour instead of
   the day.

## First results (Dec 1-3 decided, outcomes to Dec 4, 12 US houses)

Flip, 1,000g per house, 200 paths:

| | Gold per house per day | Win rate | Profit factor |
|---|---|---|---|
| Wolf | 23 (14 to 35) | 62% | 2.8 |
| Random from the same dips | 1 (-3 to 4) | 49% | 1.3 |

- Only 17% of flips had sold out by Dec 4. Most of the result is stock valued at the market, not yet gold.
- Every stress at once (rivals, thin dips, smaller sales share, double deposits): 3 gold (-4 to 8).
- Sure did no better than Likely per trade.

Brain calls (12 houses, 3 days, ~160,000 calls, 1-3 days on; the market's median move was flat):

| Call | Right | Price move |
|---|---|---|
| SELL | 56% | -2.0% |
| HOLD | 65% | |
| BUY full | 50% | median +0.2% after the cut |
| BUY half | 53% | median +2.8% after the cut |
| BUY small | 49% | median -0.7% after the cut |

Three days is a first read, not a verdict. Rerun it weekly. Tune settings once there are two clean weeks: on the
first week, then check them on the second.
