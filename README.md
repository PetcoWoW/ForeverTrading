# Wolf

The WoW Forever auction house as a stock market: a ticker tape, 7-day trend lines, gainers and losers, charts, plain-English
"what to do" signals, deals and your net worth across every character.

Copyright (c) 2026 PetcoWoW. All rights reserved: you're welcome to use Wolf and read its code, not to copy it
(see `LICENSE`). Where items come from ships beside it as **Wolf Data**, a separate addon under the GNU GPL v3, built
from [ForeverDB](https://github.com/foreverfraddons/forever-db) (QuestieDB, VMaNGOS, cMaNGOS, AllTheThings, pfQuest and
the [Drop Tables](https://github.com/valcheffnet/DropTables) contributors, CC BY-SA 4.0): see `WolfData/NOTICE`.

## Install

1. **The addon:** [Wolf on CurseForge](https://www.curseforge.com/wow/addons/wolf-ah-stock-market) - install it with the CurseForge app. New
   versions arrive through CurseForge. Or take the newest zip from this repository's **Releases** page and put the
   `WolfOfBootyBay` folder into `World of Warcraft/<your Forever client>/Interface/AddOns/`.
2. Wolf works with Auctionator: its scans and yours keep the prices fresh, and Wolf users in your guild share theirs.

**Two lanes (v0.61):** every build goes to this repository's releases at once (the prices companion below, and
WowUp); CurseForge gets a version when it's released there, after it's been played with for a while.

Restart the game fully the first time (new addon files load at launch, not on `/reload`), then type `/wolf`.

## The window (v0.68)

Four tabs: **Today** (what you own and what the last prices did to it, a calendar of what's coming, your best moves,
your bags, your movers, and your auctions or what you picked up), **Market** (search any item: the verdict first, one chart, when it
sells, the market with a buy/sell calculator, what it makes or costs to make, where it comes from), **Make gold**
(Flip it, Craft it, Farm it with Drops, Dungeons and open-world Spots ranked by steady gold an hour, Raids, PvP), **You** (Holdings with your worth at a glance: what it is, where it is, how liquid, in gold and shares; Sessions, with farming tracked by itself,
Characters, Journal) and **Calculator** (sums with a cheat sheet; the item box suggests as you type). Every call is one of six verdicts: BUY, SELL, HOLD, WAIT, CRAFT, FARM. The search box at the top
works from any page. Today's calendar shows what's coming; its Coming up, Raids and PvP say how sure Wolf is. **Craft it** has Level it up and Worth learning. Every item that trades says where it comes from (ForeverDB and
Wolf's notes on Forever's new items).

**The Wolf network:** Wolf users in your guild and group share the prices that changed after a scan (no `/reload`),
what sold, farm rates per mob and watchlist deals, in hidden addon messages; a price far from what's known waits
until a second user agrees. Settings > Exchange.

## The Wolf prices companion (Windows)

A small program by the clock that keeps the prices fresh: every 15 minutes it asks the price robot (this
repository's releases) whether there are newer prices, and if so puts them in the addon folder. It never shows a
notification, a window or a sound on its own - safe on stream. In game, when you open the auction house and newer
prices are waiting, chat says so with a **[Load them]** link (the game reads files only at login or `/reload`).

**It keeps Wolf itself up to date too** (companion 1.1): a new Wolf - a new version or a fix - is swapped in while
you play, checked against its fingerprint, and your next `/reload` loads it, with your prices and settings kept. One
with new files (the game reads the file list only at launch) waits until you close the game - rare: Wolf keeps
spare files in its list (Extra\, Data\Extra*.lua) for new code to go into. Off: "Keep Wolf
updated" in its tray menu. A copy made with git is never touched.

- **Getting it:** handed out by the author to friends and guildmates. Setup finds World of Warcraft and the addon,
  installs for your Windows user only (no admin rights) and starts with Windows if you leave that ticked.
- **What it touches:** the addon's price file (`Interface/AddOns/WolfOfBootyBay/Data/Feed.lua`), a one-line note
  beside it (`Data/Companion.lua`: when it last checked), its settings and log in `%APPDATA%\WolfPrices`, and
  itself in `%LOCALAPPDATA%\Programs\WolfPrices`. Nothing else: no accounts, no game memory, no data sent anywhere.
- **Updates itself** quietly from its own release, only when the download matches its published SHA-256.
- **Remove it:** Windows Settings > Apps > Wolf prices > Uninstall.
- **Source:** [`companion/`](companion/) (C#, .NET Framework 4.8, part of Windows). It's built from that source by
  [`.github/workflows/companion.yml`](.github/workflows/companion.yml) on GitHub's own Windows machines, which
  also test it against a pretend game folder.
- Windows shows "Windows protected your PC" the first time for programs it hasn't seen much yet: More info >
  Run anyway.

## The price feed

Every release carries the prices of every WoW Forever auction house, built hourly from Blizzard Entertainment's Game
Data API by Wolf's price robot (kept in its own private repository): the lowest price, how many are listed, what sold over the last 7 days and the daily lows
of the last 28 days.

Auction data and recipes from Blizzard Entertainment's Game Data API. Not affiliated with or endorsed by Blizzard
Entertainment. Blizzard's API terms (section 2(s)) allow 30 days for anything from their API: the robot keeps 28 days
of prices and its archive is a rolling 28 days; what the lab learns is kept as findings, not as prices.
So the addon has prices before your first scan, charts for the days you didn't scan, and "sells ~N a day" from
a whole week of watching. Your own scans and prices from other players still win when they are newer. Fresh
feed: the prices companion fetches it, then `/reload`. Settings > Sources turns it off.

Don't run ForeverTrading at the same time: two scanners do the same work twice.

## Recipes (Best use)

`Data/Recipes.lua` holds every crafting recipe of WoW Forever (about 2,300), read from the Blizzard API by
`tools/recipes/build.mjs`. The `recipes` workflow refreshes it every Monday and commits it when something changed.
It's what **Best use** ranks: every recipe a material goes into, and what one of it brings in each. You'll find it
on an item's page (Best crafts) and in Where to farm.

## Settings that matter (Settings > General)

- **Words**: Plain English (default) swaps trader terms for plain ones - "Hype meter" instead of RSI,
  "How fast it sells" instead of liquidity. Trader terms brings the originals back.
- **Meme mode** (Settings > Alerts, off to start): CASH OUT / HODL / APE IN in place of SELL / HOLD / BUY.
- **Font**: the game's own wide font (default) or the narrow condensed one.
- **Text size** and **Window scale** (up to 150%).

## Commands

`/wolf` window · `/wolf scan` full scan · `/wolf scan mine` your items · `/wolf stop` ·
`/wolf share` ask guild and group for prices · `/wolf words plain | trader` · `/wolf reset` · `/wolf credits`

## Prices from other players

The price exchange speaks ForeverTrading's protocol, so you swap prices with ForeverTrading users in your
guild or group as well as with other Wolf users.

## Inspired by

Wolf began as a reworking of [ForeverTrading](https://github.com/thewoolfi/ForeverTrading) by thewoolfi, a WoW Forever
auction house addon, and grew from there into its own addon, written anew. Thanks for showing the way.
