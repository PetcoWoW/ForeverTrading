-- Wolf: how each dungeon is farmed (v0.63, the farm study v2). From the guides (Icy Veins' class goldmaking guides,
-- Wowhead's Maraudon and mage AoE guides, warcrafttavern, players' forum threads; Nov 28, 2026), judged against the
-- loot tables Wolf already counts: who can solo it, how, and what pays. Shown on Farm it > Dungeons and each
-- dungeon's card. solo: the classes that do; how: the run in a line.
local _, FT = ...
FT.DUNGEON_FARMS = {
    ["Wailing Caverns"] = { solo = "any class at 40+", how = "Deviate Scales from the raptors and crocolisks (Skinning)" },
    ["Shadowfang Keep"] = { solo = "any class at 45+", how = "a quick full clear for cloth and greens" },
    ["Razorfen Kraul"] = { solo = "any class at 50+", how = "boars and quilboars: a full clear" },
    ["SM Graveyard"] = { solo = "any class at 45+", how = "a fast clear; mages AoE the halls" },
    ["SM Library"] = { solo = "any class at 50+", how = "Arcanist Doan's room and the humanoids: cloth and coin" },
    ["SM Armory"] = { solo = "any class at 55+", how = "Herod's halls: mages pull and AoE the trash" },
    ["SM Cathedral"] = { solo = "warrior, paladin, mage, warlock at 58+", how = "the courtyard and nave: humanoids, cloth and coin" },
    ["Razorfen Downs"] = { solo = "mage, warlock, hunter at 55+", how = "quilboar packs: Mageweave and coin" },
    ["Uldaman"] = { solo = "any class at 55+", how = "troggs and dwarves: cloth, coin, and the vault's gems" },
    ["Zul'Farrak"] = { solo = "mage (AoE) at 52+", how = "the graveyard and the stair event: mages pull everything and AoE it - an almost pure gold farm (Mageweave into bandages)" },
    ["Maraudon"] = { solo = "hunter, warlock, mage at 58+", how = "Princess runs and the inner halls: Ghost Mushroom, Blindweed and Mithril on the way" },
    ["Sunken Temple"] = { solo = "warrior, paladin, mage at 60", how = "the dragonkin: scales and hides (Skinning)" },
    ["Blackrock Depths"] = { solo = "mage, warlock at 60", how = "the Ring of Law and set routes; Dark Iron ore and coin" },
    ["Dire Maul East"] = { solo = "mage, warlock, hunter at 60", how = "the Whip Lashers by the Conservatory (AoE), Alzzin's herbs and the Rich Thorium veins past him (Herbalism, Mining)" },
    ["Dire Maul North"] = { solo = "hunter at 60", how = "Tribute runs; Gordok Mastiffs for skinners (Skinning 280: ~60-80g an hour by one guide)" },
    ["Dire Maul West"] = { solo = "mage, warlock at 60", how = "the satyr and arcane trash before Immol'thar" },
    ["Stratholme Live"] = { solo = "mage, paladin at 60", how = "the Scarlet halls: Runecloth and coin" },
    ["Stratholme Undead"] = { solo = "paladin, mage at 60", how = "the undead streets: Runecloth, Essence of Undeath" },
    ["Lower Blackrock Spire"] = { solo = "mage, warlock at 60 (well geared)", how = "orc packs: Runecloth, coin, Blackrock gear" },
}
