-- Wolf: a spare file (Update 76.1). Holds (Update 77): the brain's knowledge base - what Classic's history and
-- Forever's changes teach about why an item matters, kept by hand as Blizzard reveals more. The brain (Extra/Logic5)
-- reads it; prices never live here. From the education study (30 Nov 2026) and Jay's reviews of the test runs.
local _, FT = ...

FT.BRAIN_KB = {
    -- consumables Classic raids and PvP burned that the pre-raid study doesn't list (rank on its 1-34 scale, uses a
    -- raid night, how sure: 1 confirmed, 0.7 several guides, 0.4 one guide or Classic only)
    extra = {
        [10646] = { rank = 8, uses = 2, conf = 0.4 },  -- Goblin Sapper Charge: a Classic raid and PvP staple
        [15993] = { rank = 14, uses = 3, conf = 0.4 }, -- Thorium Grenade
        [18641] = { rank = 16, uses = 3, conf = 0.4 }, -- Dense Dynamite
        [6049] = { rank = 20, uses = 2, conf = 0.7 },  -- Fire Protection Potion
        [5634] = { rank = 22, uses = 1, conf = 0.4 },  -- Free Action Potion
    },
    -- Did Forever replace it? A new item that does the old job in some content splits its demand (share kept)
    replaced = {
        [13510] = { tag = "splits", share = 0.4 }, -- Flask of the Titans: Natural flasks win in Hyjal and the Barrow Deeps
        [13511] = { tag = "splits", share = 0.4 }, -- Flask of Distilled Wisdom
        [13512] = { tag = "splits", share = 0.4 }, -- Flask of Supreme Power
        [13513] = { tag = "splits", share = 0.4 }, -- Flask of Chromatic Resistance
    },
    -- the same job in a weaker and a stronger version: which one players actually buy ("other": the other one)
    substitutes = {
        [6049] = { other = 13457, wins = "other" }, -- raiders buy Greater Fire Protection; the plain one is for alts
        [6052] = { other = 13458, wins = "other" },
        [6048] = { other = 13459, wins = "other" },
        [9172] = { other = 3823, wins = "other" },  -- most buy Lesser Invisibility: the extra seconds rarely matter
        [3823] = { other = 9172, wins = "this" },
    },
    -- rare spawns and single sources: cornered on a megaserver (spikes trusted less, buys smaller)
    cornerable = { [13468] = true, [248822] = true, [12363] = true, [7910] = true },
    -- smelting it is a Mining skill-up: the ore keeps value even when its bar is little used
    skillSkip = { [2775] = true, [2776] = true, [7911] = true },
}
