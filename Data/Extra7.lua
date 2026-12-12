-- Wolf: Intel's starting file (Update 82; this file was one of 80.1's spares). What Extra\Logic13.lua reads before
-- the hourly feed brings the current one (FT.FEED.intel, the same shape). The feed's switches, sources and entries
-- win over these; an entry of the same id is replaced whole.
local _, FT = ...

FT.INTEL_BASE = {
    v = 1,
    -- features: on in 82, built but off, or a slot for later (the feed can turn any of them on or off)
    switches = {
        intel = true,       -- Intel at all
        bets = true,        -- recipes nobody has found yet, and the materials waiting on them
        sightings = true,   -- a recipe item or its crafted item on the AH: found
        learned = true,     -- a character of yours learning it: found
        pack = false,       -- (built, off) sightings shared by your Wolf Pack
        realm = false,      -- (built, off) entries for one realm, region or faction
        companion = false,  -- (slot) the companion's faster lane
        reports = false,    -- (slot) players' reports, which need a server Wolf doesn't have
    },
    -- who Wolf reads, and how far it trusts each to start with (its graded record moves it from there)
    sources = {
        blizzard = { name = "Blizzard", trust = 0.95 },
        wolf = { name = "Wolf", trust = 0.85 },
        icyveins = { name = "Icy Veins", trust = 0.7 },
        warcrafttavern = { name = "Warcraft Tavern", trust = 0.7 },
        wowhead = { name = "Wowhead", trust = 0.9 }, -- (Update 113, Jay: the most accurate source)
        maxdps = { name = "MaxDPS", trust = 0.8 },
        conquestcapped = { name = "Conquest Capped", trust = 0.65 },
        gameleap = { name = "GameLeap", trust = 0.6 },
        patchbot = { name = "PatchBot", trust = 0.8 },
        mobalytics = { name = "Mobalytics", trust = 0.55 },
    },
    -- never taken, however good the writing: sites that sell gold, boosts or carries
    block = { "timesaver", "iggm", "expcarry", "wowvendor", "dotgg", "g2g.", "eldorado.", "playerauctions", "mmogah",
        "overgear", "skycoach", "lfcarry", "epiccarry", "boosthive", "gamingcy", "u4gm", "mmoexp", "z2u.", "conquestcapped",
        "rankedboost", "leprestore" },
    entries = {
        { id = "hyjal-flasks", kind = "recipe", make = { 274273, 274274, 274275, 274276 }, mats = { 248822, 248821, 248823 },
            lean = "hold", strength = 2, src = "conquestcapped", seen = "2026-11-15", status = "open",
            url = "https://conquestcapped.com/guides/wow-forever/wow-forever-new-recipes/",
            text = "Nobody has found the recipes for the four Hyjal flasks yet. Death Lotus, Demonsage and Marefoil fell with no one able to make them; once a source turns up (likely the raids, from Dec 9), they're raid demand." },
        { id = "frozen-heart", kind = "recipe", make = { 249469 }, mats = { 11382, 12808, 14343 },
            lean = "hold", strength = 2, src = "conquestcapped", seen = "2026-11-15", status = "open",
            url = "https://conquestcapped.com/guides/wow-forever/wow-forever-new-recipes/",
            text = "Nobody has found Formula: Frozen Heart of the Mountain yet, a top trinket for 19 of 27 specs at level 50. Blood of the Mountain is the thin one if it turns up." },
        { id = "enh-str", kind = "meta", lean = "up", strength = 2, src = "icyveins", seen = "2026-11-12",
            url = "https://www.icy-veins.com/wow-forever/news/shaman-class-tuning-went-live-wow-forever-hotfixes-november-12th/",
            text = "Enhancement Shamans now want Strength and Attack Power, not Intellect and Spell Power: mail and leather Strength gear gains buyers, caster cloth loses them." },
        { id = "pally-tank-sp", kind = "meta", lean = "up", strength = 1, src = "warcrafttavern", seen = "2026-11-17",
            url = "https://www.warcrafttavern.com/forever/news/cozy-sleeping-bag-shendralas-wow-forever-hotfixes-for-november-17/",
            text = "Paladin tanks are meant to favor Spell Power (the Soulforge set swapped Strength for it)." },
        { id = "shaman-2027", kind = "coming", strength = 1, src = "icyveins", seen = "2026-11-20", untilDay = "2027-03-31",
            url = "https://www.icy-veins.com/wow-forever/news/shaman-adjustments-are-coming-in-early-2027-wow-forever/",
            text = "More Shaman changes are coming in early 2027: what Shamans gear for may move again." },
    },
}
