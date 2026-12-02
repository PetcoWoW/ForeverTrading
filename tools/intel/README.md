# Intel (Update 82)

What Wolf can't see in prices, in one file the hourly feed carries to every full Wolf (and the companion).

- **The file:** `intel.json` in the `intel` branch (never `main`: a commit there would make a new Wolf). The feed
  workflow fetches it, `tolua.mjs` checks it field by field and turns it into data (`FT.FEED.intel`). A bad file is
  skipped, not shipped. It's JSON, so nothing in it can run as code.
- **The format** (`v: 1`): `switches` (intel, bets, sightings, learned, pack, realm, companion, reports; `kinds` to turn
  a kind off; `off` to turn single entries off), `sources` (`{ name, trust 0-1 }`), `block` (parts of a link never
  taken: gold, boosts, carries), `entries`. An entry: `id`, `kind` (rule, coming, meta, discovery, recipe - any other
  shows as a plain line), `text` (Wolf's own words, under 400 characters), `items` / `make` / `mats` (item ids),
  `lean` (up, down, hold), `strength` (1-3), `src`, `url`, `seen`, `on` (its day, for the calendar), `untilDay`
  (YYYY-MM-DD), `scope` (all; region:EU; faction:Horde; realm:Name), `status` (open, found, wrong). An entry with the
  id of one in `Data/Extra7.lua` replaces it.
- **The daily run:** reads Blizzard's hotfix and patch posts and the sites that cover and datamine Forever (Icy Veins,
  Warcraft Tavern, Wowhead, Conquest Capped and the like), keeps only facts Wolf can't see (rule changes, what's
  coming, meta shifts, discoveries, recipes found or not), writes them in Wolf's own words with a link, and drafts the
  day's file to the `intel-draft` branch. **For now Jay approves each day's draft** before it's copied to `intel`;
  once the grades show it's reliable, it publishes on its own.
- **Never:** gold sellers, boosting or carry services, buy lists or opinion. Wolf reasons its own way to those.
- **Check a file:** `node tools/intel/tolua.mjs intel.json` prints the Lua it would ship (or why it was skipped).
