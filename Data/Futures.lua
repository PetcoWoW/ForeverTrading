-- Wolf: the pre-raid study as data (the Futures page). What raiders across every class are expected to
-- use before the first raids (9 December 2026), from the guide sites that check against the Forever database
-- (RankedBoost, Method, the Warcraft wiki, Icy Veins) and the crafted pre-raid lists (Frostyboost), cross-checked:
-- one site alone is a guess. The study: "WoW Forever pre-raid study - what raiders will need" (26 Nov 2026).
-- Prices, trends and materials are never written here: they come live from the market and the recipe data.
--   rank: 1 = what the most raiders burn the most of   roles: who uses it   uses: how many a raider goes through
--   on a raid night   conf: confirmed (several sources) / likely (one strong source) / unknown (recipe or numbers
--   not published)   raids: where it matters most, when only some   note: one line on why
local ADDON, FT = ...

FT.FUTURES = {
    studied = "2026-11-26",
    -- (Update 73, the study of 29 November) the raids open together, in every region at once, weekly resets
    -- (Update 112) 3:00 pm PST, worldwide (Blizzard, "Forever Raids Go Live December 9"): 23:00 UTC, not 15:00
    opens = 1796857200, -- 9 December 2026, 23:00 UTC
    -- the Black Market vendor (Mister Graphed, Powderfuse Port) sells these at a fixed price, any amount: a ceiling
    caps = { [13468] = 500000, [12363] = 500000 },
    -- what the new key materials are, and where they come from
    matNotes = {
        [248822] = "Death Lotus: any herb in Mount Hyjal, only with the Lotus Claw glove enchant; every Natural flask takes one",
        [248821] = "Demonsage: a new Forever herb, for the Natural flasks",
        [248823] = "Marefoil: a new Forever herb, for the Natural flasks and engineering",
    },
    -- comes only from disenchanting Hyjal Summit and Barrow Deeps loot (from 9 December): the crafted tier pieces and
    -- the new enchanting relics take it (found on the market by its name)
    raidOnly = { name = "Malleable Essence of Nature", note = "Only from disenchanting Hyjal Summit and Barrow Deeps loot. Crafted tier pieces take 3, enchanting's new Idols, Librams and Totems take 1: expect a high start that falls as more raiders disenchant." },
    -- (Update 80, the raid gear study of 1 December) the raid-only material's id in the recipe data: every recipe that takes
    -- it is a raid craft (the crafted tier pieces, the raid epics, enchanting's relics), found from the recipes
    malleable = 274030,
    -- their materials whose supply a cooldown caps: a rush comes out of what's made already
    tierCapped = {
        [15407] = "Cured Rugged Hide: one per Refined Deeprock Salt, and a Salt Shaker makes one every 71 hours",
        [12360] = "Arcanite Bar: an alchemist's transmute, once every 47 hours",
        [14342] = "Mooncloth: a tailor's cooldown, once every 95 hours",
        [251290] = "Legionite Bar: an alchemist's transmute, once every 47 hours",
    },
    -- Onyxia week: fire resistance
    fire = {
        { id = 13457, note = "Greater Fire Protection Potion: absorbs fire damage; Blizzard's one confirmed prep for Onyxia" },
        { id = 6049, note = "Fire Protection Potion: the cheaper one, for the trash and the alts" },
    },
    consumables = {
        { id = 13444, rank = 1, roles = "casters, healers, hunters", uses = 4, conf = "confirmed", note = "Every raid, several a night" },
        { id = 13457, rank = 2, roles = "everyone", uses = 2, conf = "confirmed", raids = "Onyxia", note = "The only prep Blizzard confirmed: fire resistance for Onyxia" },
        { id = 13454, rank = 3, roles = "casters", uses = 2, conf = "confirmed", note = "Every caster's spell damage elixir; stacks with a flask" },
        { id = 13452, rank = 4, roles = "agility melee, hunters", uses = 2, conf = "confirmed", note = "Rogues, ferals and hunters, every night" },
        { id = 250351, rank = 5, roles = "strength melee", uses = 2, conf = "confirmed", note = "New: replaces Greater Strength; Honored with Merchant's Favor to make" },
        { id = 250333, rank = 6, roles = "healers", uses = 2, conf = "confirmed", note = "New: +40 healing; Friendly with Merchant's Favor to make" },
        { id = 274274, rank = 7, roles = "melee, hunters, casters, healers", uses = 1, conf = "confirmed", raids = "Hyjal, Barrow Deeps", note = "Flask of Natural Aggression: +crit in Hyjal and the Barrow Deeps; Alchemy 300 (Death Lotus, Demonsage, Mountain Silversage)" },
        { id = 274275, rank = 8, roles = "melee, tanks", uses = 1, conf = "confirmed", raids = "Hyjal, Barrow Deeps", note = "Flask of Natural Precision: less dodged and parried in the Hyjal raids; Alchemy 300 (Death Lotus, Marefoil, Dreamfoil)" },
        { id = 274273, rank = 9, roles = "melee, hunters, casters", uses = 1, conf = "confirmed", raids = "Hyjal, Barrow Deeps", note = "Flask of Natural Accuracy: +hit in the Hyjal raids; Alchemy 300 (Death Lotus, Demonsage, Golden Sansam)" },
        { id = 274276, rank = 10, roles = "melee, hunters, casters, healers", uses = 1, conf = "confirmed", raids = "Hyjal, Barrow Deeps", note = "Flask of Natural Swiftness: +haste in the Hyjal raids; Alchemy 300 (Death Lotus, Marefoil, Icecap)" },
        { id = 13512, rank = 11, roles = "casters", uses = 1, conf = "confirmed", note = "The caster flask (Black Lotus)" },
        { id = 13510, rank = 12, roles = "tanks, melee", uses = 1, conf = "confirmed", note = "The tank and melee flask (Black Lotus)" },
        { id = 13511, rank = 13, roles = "healers", uses = 1, conf = "confirmed", note = "The healer flask (Black Lotus)" },
        { id = 250943, rank = 14, roles = "melee, hunters", uses = 2, conf = "confirmed", note = "New: +80 attack power for 30 sec; Method lists it for rogues" },
        { id = 250937, rank = 15, roles = "casters", uses = 2, conf = "confirmed", note = "New: +47 spell damage for 30 sec" },
        { id = 13446, rank = 16, roles = "everyone", uses = 2, conf = "confirmed", note = "Now made with First Aid, not Alchemy" },
        { id = 9264, rank = 17, roles = "shadow casters", uses = 2, conf = "confirmed", note = "Warlocks and shadow priests; a guide suggests it for Barrow Deeps" },
        { id = 250341, rank = 18, roles = "healers", uses = 1, conf = "confirmed", note = "New: 20 mana every 5 sec" },
        { id = 250337, rank = 19, roles = "casters, healers", uses = 2, conf = "confirmed", note = "New: +25 intellect, +2% crit" },
        { id = 250329, rank = 20, roles = "tanks", uses = 1, conf = "confirmed", note = "New: +400 health, +500 armor" },
        { id = 13458, rank = 21, roles = "everyone", uses = 1, conf = "likely", raids = "Barrow Deeps", note = "Nature threats per one guide; not confirmed" },
        { id = 13459, rank = 22, roles = "everyone", uses = 1, conf = "likely", raids = "Barrow Deeps", note = "Shadow threats per one guide; not confirmed" },
        { id = 250949, rank = 23, roles = "healers", uses = 2, conf = "confirmed", note = "New: +88 healing for 30 sec; few on the market" },
        { id = 13442, rank = 24, roles = "warriors", uses = 2, conf = "confirmed", note = "Rage and strength in one" },
        { id = 250350, rank = 25, roles = "rogues, ferals", uses = 1, conf = "confirmed", note = "Strength and agility; not with Mongoose" },
        { id = 246948, rank = 26, roles = "melee", uses = 1, conf = "confirmed", note = "New: +35 attack power" },
        { id = 13455, rank = 27, roles = "tanks", uses = 1, conf = "confirmed", note = "+2,000 armor for 2 min" },
        { id = 249870, rank = 28, roles = "healers", uses = 2, conf = "confirmed", note = "Food: +44 healing" },
        { id = 20452, rank = 29, roles = "strength melee", uses = 2, conf = "confirmed", note = "Food: +20 strength" },
        { id = 250072, rank = 30, roles = "agility melee, hunters", uses = 2, conf = "confirmed", note = "Food: +20 agility" },
        { id = 13933, rank = 31, roles = "casters", uses = 2, conf = "confirmed", note = "Food: spell damage" },
        { id = 250068, rank = 32, roles = "tanks", uses = 2, conf = "confirmed", note = "Food: +20 stamina" },
        { id = 12643, rank = 33, roles = "melee (blunt)", uses = 2, conf = "confirmed", note = "Weapon buff; the sharpening stones and oils of Classic aren't on the market yet" },
        { id = 250328, rank = 34, roles = "hunters", uses = 1, conf = "confirmed", note = "Agility and intellect; one or Mongoose" },
        { id = 9206, rank = 35, roles = "rogues", uses = 1, conf = "confirmed", note = "+25 Strength for an hour: a rogue's Strength beside the Mongoose (no crit, so the crit isn't doubled)" },
    },
    -- (Update 112, Jay: "make sure the raid consumables being recommended are actually accurate... only use Wowhead as
    -- a resource for consumables") each role's kit, by hand, from Wowhead's WoW: Forever pages only (checked 9 December
    -- 2026): the Consumables for Raiding stacking guide; Fury and Protection Warrior, Combat Rogue, Marksmanship Hunter,
    -- Frost Mage, Affliction/Destruction Warlock and Holy Priest consumables; durations from Wowhead's item tooltips.
    -- Its rules: one flask; one Well Fed food; elixirs one per stat, and one 2% crit (Mongoose, Grizzly, Owl, Sages,
    -- Whale); one oil or stone per weapon; every potion shares one 2-minute cooldown, runes another. Only what the auction
    -- house sells: Wowhead's Juju Power/Might and R.O.I.D.S. never reach it, so their auction-house stand-ins are listed.
    -- min: how long one lasts (a night of `hours` takes hours*60/min); pull: one per boss pull; n: a set number.
    -- only: who in the role it's for (shown, not counted). hyjal: the Natural flask Wowhead puts first in Mount Hyjal,
    -- Hyjal Summit and the Barrow Deeps - its recipe drops in those raids, so it's used once it's on the auction house.
    night = { all = { hours = 3, pulls = 8 }, hyjal = { hours = 3, pulls = 8 }, onyxia = { hours = 1, pulls = 2 } },
    kits = {
        tank = {
            { id = 13510, flask = true, n = 2, why = "Flask of the Titans: +1,200 health" },
            { id = 274275, hyjal = true, n = 2, why = "Flask of Natural Precision: Wowhead's first pick for tanks in the Hyjal raids" },
            { id = 250329, min = 30, why = "Elixir of the Phalanx: +400 health, +500 armor" },
            { id = 9206, min = 60, why = "Elixir of Greater Strength: +25 Strength (Juju Power's stand-in)" },
            { id = 13452, min = 30, why = "Elixir of the Mongoose: +25 Agility, +2% crit" },
            { id = 250071, pull = 1, why = "Steaming Stag Steak: +20 Strength for 15 min (eat before each boss)" },
            { id = 12404, min = 30, why = "Dense Sharpening Stone: +8 damage for 30 min (Dense Weightstone on a mace or hammer)" },
            { id = 13455, pull = 1, why = "Greater Stoneshield Potion: +2,000 armor" },
            { id = 13442, pull = 1, only = "warriors", why = "Mighty Rage Potion" },
            { id = 13446, n = 3, why = "Major Healing Potion: for the bad pulls (shares the potion cooldown)" },
        },
        melee = {
            { id = 13510, flask = true, n = 2, why = "Flask of the Titans: Wowhead's Fury flask" },
            { id = 9206, min = 60, why = "Elixir of Greater Strength: +25 Strength (Juju Power's stand-in)" },
            { id = 13452, min = 30, why = "Elixir of the Mongoose: +25 Agility, +2% crit" },
            { id = 246948, min = 20, why = "Distilled Firewater: +35 attack power for 20 min (Juju Might's stand-in)" },
            { id = 250329, min = 30, why = "Elixir of the Phalanx: +400 health, +500 armor" },
            { id = 20452, pull = 1, why = "Smoked Desert Dumplings: +20 Strength for 15 min" },
            { id = 12404, min = 30, why = "Dense Sharpening Stone: one per weapon (Dense Weightstone on a mace or hammer)" },
            { id = 13442, pull = 1, why = "Mighty Rage Potion: Wowhead's Fury combat potion" },
            { id = 250943, pull = 1, only = "paladins and druids: instead of Mighty Rage", why = "Major Frenzy Potion: +80 attack power for 30 sec" },
        },
        rogue = {
            { id = 13510, flask = true, n = 2, why = "Flask of the Titans" },
            { id = 274275, hyjal = true, n = 2, why = "Flask of Natural Precision: Wowhead's first rogue flask in the Hyjal raids" },
            { id = 13452, min = 30, why = "Elixir of the Mongoose: +25 Agility, +2% crit" },
            { id = 9206, min = 60, why = "Elixir of Greater Strength: +25 Strength (Juju Power's stand-in)" },
            { id = 246948, min = 20, why = "Distilled Firewater: +35 attack power for 20 min" },
            { id = 250072, pull = 1, why = "Swiftstrike Steak: +20 Agility for 15 min" },
            { id = 250943, pull = 1, why = "Major Frenzy Potion: +80 attack power for 30 sec" },
        },
        hunter = {
            { id = 13511, flask = true, n = 2, why = "Flask of Distilled Wisdom: Wowhead's hunter flask until the Natural ones are out" },
            { id = 274274, hyjal = true, n = 2, why = "Flask of Natural Aggression: Wowhead's hunter flask in the Hyjal raids" },
            { id = 13452, min = 30, why = "Elixir of the Mongoose: +25 Agility, +2% crit" },
            { id = 250341, min = 30, why = "Greater Mageblood Elixir: 20 mana every 5 sec" },
            { id = 250335, min = 30, why = "Elixir of Greater Fortitude: +400 health" },
            { id = 250072, pull = 1, why = "Swiftstrike Steak: +20 Agility for 15 min" },
            { id = 20747, min = 30, why = "Lesser Mana Oil: 10 mana every 5 sec on your weapon" },
            { id = 250943, pull = 1, why = "Major Frenzy Potion" },
            { id = 13444, n = 3, why = "Major Mana Potion (shares the potion cooldown)" },
        },
        caster = {
            { id = 13512, flask = true, n = 2, why = "Flask of Supreme Power: +150 spell damage" },
            { id = 13454, min = 60, why = "Greater Arcane Elixir: +35 spell damage for an hour" },
            { id = 250337, min = 30, why = "Elixir of the Owl: +25 Intellect, +2% crit (or any cheaper 2% crit elixir)" },
            { id = 250341, min = 30, why = "Greater Mageblood Elixir: 20 mana every 5 sec" },
            { id = 9264, min = 30, only = "warlocks and shadow priests", why = "Elixir of Shadow Power: +40 Shadow damage" },
            { id = 13933, pull = 1, why = "Lobster Stew: +28 spell damage for 15 min (or Baked Salmon)" },
            { id = 20750, min = 30, why = "Wizard Oil: +24 spell damage on your weapon" },
            { id = 13444, pull = 1, why = "Major Mana Potion" },
            { id = 250937, n = 2, why = "Major Spellblasting Potion: +47 spell damage for 30 sec (shares the potion cooldown)" },
        },
        healer = {
            { id = 13511, flask = true, n = 2, why = "Flask of Distilled Wisdom: +2,000 mana" },
            { id = 250333, min = 30, why = "Greater Cleric's Elixir: +40 healing" },
            { id = 250341, min = 30, why = "Greater Mageblood Elixir: 20 mana every 5 sec" },
            { id = 250348, min = 30, why = "Elixir of the Whale: +25 Spirit, +2% crit" },
            { id = 249870, pull = 1, why = "Sage's Tea: +44 healing for 15 min" },
            { id = 20747, min = 30, why = "Lesser Mana Oil: 10 mana every 5 sec, +20 healing" },
            { id = 13444, pull = 1, why = "Major Mana Potion" },
            { id = 250949, n = 2, why = "Major Mender's Potion: +88 healing for 30 sec (shares the potion cooldown)" },
            { id = 20520, n = 4, why = "Dark Rune: mana on its own cooldown, beside the potions" },
        },
    },
    -- Onyxia's Lair: everyone's fire resistance, on top of the kit
    kitFire = { id = 13457, pull = 1, why = "Greater Fire Protection Potion: Onyxia's fire" },
    -- the crafted pre-raid BiS pieces: how many specs' lists name each (one source so far: Frostyboost)
    gear = {
        { id = 252483, specs = 8, who = "Fury, all Hunters, all Rogues, Shockadin", slot = "Chest" },
        { id = 19169, specs = 4, who = "Arms, Ret, Enhancement, Survival", slot = "Two-hand" },
        { id = 18510, specs = 4, who = "Holy Paladin, Disc and Holy Priest, Resto Shaman", slot = "Back" },
        { id = 252605, specs = 4, who = "all Hunters, Enhancement", slot = "Head" },
        { id = 12640, specs = 3, who = "Fury, Arms, Ret", slot = "Head" },
        { id = 252484, specs = 3, who = "Arms, Ret, Enhancement", slot = "Chest" },
        { id = 279263, specs = 3, who = "Prot Warrior, Prot and Shockadin Paladin", slot = "Feet" },
        { id = 18282, specs = 3, who = "all Hunters", slot = "Ranged" },
        { id = 14146, specs = 3, who = "Arcane, Fire, Shadow Priest", slot = "Hands" },
        { id = 22384, specs = 2, who = "Fury, Combat", slot = "One-hand" },
        { id = 14152, specs = 2, who = "Arcane, Fire", slot = "Chest" },
        { id = 250619, specs = 2, who = "BM and MM Hunter", slot = "Two-hand" },
        { id = 14140, specs = 2, who = "Disc and Holy Priest", slot = "Head" },
        { id = 14154, specs = 2, who = "Disc and Holy Priest", slot = "Chest" },
        { id = 19047, specs = 2, who = "Disc and Holy Priest", slot = "Waist" },
    },
}

-- (Update 73) PvP by level: what each battleground bracket can drink. The kit list's items with the level they need,
-- and the lower-level potions the 30-59 Darkspear Islands and the 10-29 Warsong Gulch brackets use
FT.PVP_LEVELS = {
    [5634] = 20, [2459] = 1, [13446] = 45, [20008] = 47, [3387] = 46, [13455] = 46, [18253] = 50, [13510] = 50,
    [13459] = 48, [13457] = 48, [14530] = 58, [13444] = 49, [13442] = 46, [8529] = 32,
}
FT.PVP_LOWER = {
    { 858, 3, "Lesser Healing Potion" }, { 929, 12, "Healing Potion" }, { 1710, 21, "Greater Healing Potion" },
    { 3928, 35, "Superior Healing Potion" }, { 3385, 14, "Lesser Mana Potion" }, { 3827, 22, "Mana Potion" },
    { 6149, 31, "Greater Mana Potion" }, { 13443, 41, "Superior Mana Potion" },
}
FT.PVP_BRACKETS = { { 10, 19 }, { 20, 29 }, { 30, 39 }, { 40, 49 }, { 50, 59 }, { 60, 60 } }
