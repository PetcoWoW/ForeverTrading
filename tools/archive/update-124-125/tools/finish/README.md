# The finish check (Update 125)

Every release goes through three layers before it ships. Jay: "an AI slop detector... a little detail checker,
making sure that it looks like an actual good finished product."

## 1. Automatic (blocks the release)

Runs with `bash tools/test/both.sh` (both builds):

- **layout** step, every page at the min / std / max window sizes, with item names as long as the game's
  (`mock.realNames`):
  - no text on top of other text (OVERLAP)
  - every line a player reads passes `mock.layout.Slop` (tools/test/layout.lua): no inside words ("lanes", "the
    book", "positions", "verdict", "signal", "untested"), no "buy under", no code leaks or unfilled blanks, no line
    starting or ending on a separator, no move over 300% (the Market table's raw change aside), no "0 an hour", no
    one-line text over 160 letters (SLOP)
  - cut-off text is listed (CUT) for review
- **finish check** step: one item, one opinion (Invest's picks against Gathering's after-run advice and Today's
  moves) and no pick bigger than what's listed.

## 2. A reviewer that didn't build it

Pictures and text of every changed page (`WOLF_SHOTS=<dir>` on the layout step, then `tools/test/shots.py`), read by a
separate reviewer as a player would: what's the page for in 3 seconds, robotic or vague wording, the same thing said
twice, names that don't match, anything contradictory or unfinished. Its MUST FIX list is fixed and re-checked.
(The pictures are text placements, not the game's look: no coin icons, no wrapping, fake item names.)

## 3. Two minutes in game (Jay)

The checklist for the update, in its release notes to Jay: the pages that changed, what to hover and click, and what
only the real game shows (fonts, the maps, how faint something is).
