-- Wolf: the web's starting weights (Update 83; this file was one of 80.1's spares). What Extra\UI8.lua uses until
-- the hourly feed brings the weights learned from every day of prices kept (FT.FEED.web, tools/web/learn.mjs).
-- From the learner's first run (Dec 1, 29 days, the twelve auction houses pooled): a route's weight is earned only
-- once its record is clearly better than a coin flip.
local _, FT = ...

FT.WEB_BASE = {
    v = 1,
    types = {
        cost = { w = 0.243, hit = 0.53, ex = 0.009 },       -- a material moves, then what it makes follows
        margin = { w = 0.453, hit = 0.626, ex = 0.031 },    -- crafting turns profitable, then its materials rise
        sibling = { w = 0.143, hit = 0.518, ex = 0.0017 },  -- crafts sharing a material move together (a small edge)
        revert = { w = 0.737, hit = 0.592, ex = 0.033 },    -- a spike turns back (the Outlook's own table carries it)
        pullback = { w = 0, hit = 0.499, ex = 0 },          -- a craft spikes, its materials fall back: not proven
        substitute = { w = 0, hit = 0.501, ex = 0 },        -- same kind of craft: not proven
        intel = { w = 0.5, hit = 0.5, ex = 0.03 },          -- an Intel fact's lean, times its source's trust
        phase = { w = 0.4, hit = 0.5, ex = 0.05 },          -- a Classic phase-playbook prior (Data\Extra9.lua)
        recipe = { w = 0, hit = 0.5, ex = 0 },              -- (Update 84) a recipe item follows what it teaches: not proven yet
        farmrush = { w = 0, hit = 0.5, ex = 0 },            -- (Update 88) a spot's drop jumps, its other drops fall: until proven
        coloot = { w = 0, hit = 0.5, ex = 0 },              -- (Update 88) the same in a dungeon's loot: until proven
        levelroute = { w = 0, hit = 0.5, ex = 0 },          -- (Update 88) a leveling route's material moves, the next follow: until proven
    },
}

---------------------------------------------------------------------------
-- (Update 84) The raid enchants: what Forever's raiders enchant before an opening, by role, and what each enchant is
-- made of - from the raid enchant study (ConquestCapped's slot-by-slot picks, Metabot's Forever reagents, Dec 2026).
-- Forever's enchants are applied by an enchanter through the trade window (no scrolls), so every raider's enchant
-- becomes demand for its materials. The brain reads it as a raid demand that comes once, just before an opening
-- (Data\Extra9.lua's "raidenchant" windows); the web's record grades it.
---------------------------------------------------------------------------
-- the share of a raid each role is (an estimate: Forever publishes no class mix)
local ROLE_SHARE = { str = 0.20, agi = 0.20, caster = 0.30, healer = 0.25, tank = 0.05 }

-- { name, slot, roles, reagents { id, qty, ... }, formula (the formula item, where known) }
FT.RAID_ENCHANTS = {
    { "Crusader", "weapon", { "str", "agi", "tank" }, { 14344, 4, 12811, 2 }, formula = 16252 },
    { "Weapon - Agility", "weapon", { "agi" }, { 14344, 6, 16203, 6, 16204, 4, 7082, 2 } },
    { "Weapon - Mighty Intellect", "weapon", { "caster" }, { 14344, 15, 16203, 12, 16204, 20 } },
    { "Weapon - Healing Power", "weapon", { "healer" }, { 14344, 4, 16203, 8, 12803, 6, 7080, 6, 12811, 1 } },
    { "Necklace - Strength", "neck", { "str" }, { 11175, 4, 11178, 4, 11176, 10, 249410, 4, 249425, 4 }, formula = 249496 },
    { "Necklace - Agility", "neck", { "agi" }, { 11175, 2, 11178, 8, 11176, 6, 249410, 4, 249430, 4 }, formula = 249504 },
    { "Necklace - Spell Power", "neck", { "caster" }, { 11175, 5, 11178, 3, 11176, 8, 249409, 4, 249430, 4 }, formula = 249502 },
    { "Necklace - Healing Power", "neck", { "healer" }, { 11175, 3, 11178, 5, 11176, 4, 249391, 4, 249424, 4 }, formula = 249503 },
    { "Necklace - Deflection", "neck", { "tank" }, { 11175, 8, 11178, 2, 11176, 2, 249409, 4, 249430, 4 }, formula = 249505 },
    { "Cloak - Agility", "cloak", { "str", "agi", "tank" }, { 16203, 3, 16204, 9, 7078, 1 }, formula = 274399 },
    { "Cloak - Greater Resistance", "cloak", { "caster", "healer" }, { 16202, 1, 7077, 1, 7075, 1, 7079, 1, 7081, 1, 7972, 1 } },
    { "Chest - Greater Stats", "chest", { "str", "agi", "caster", "healer" }, { 14344, 4, 16204, 15, 16203, 10 }, formula = 16253 },
    { "Chest - Major Stamina", "chest", { "tank" }, { 16204, 6, 14343, 1 } },
    { "Bracer - Superior Strength", "wrist", { "str", "agi" }, { 16204, 6, 16203, 6 } },
    { "Bracer - Greater Spellpower", "wrist", { "caster" }, { 16203, 3, 16204, 9, 12808, 12, 8831, 2 }, formula = 274401 },
    { "Bracer - Healing Power", "wrist", { "healer" }, { 14344, 2, 16204, 20, 16203, 4, 12803, 6 } },
    { "Bracer - Superior Stamina", "wrist", { "tank" }, { 16204, 15 } },
    { "Gloves - Superior Strength", "hands", { "str" }, { 20725, 4, 16203, 8, 7076, 4 }, formula = 274398 },
    { "Gloves - Greater Agility", "hands", { "agi", "tank" }, { 16202, 2, 16204, 2 } },
    { "Gloves - Minor Haste", "hands", { "caster", "healer" }, { 11178, 1, 8153, 1 } },
    { "Boots - Greater Agility", "feet", { "str", "agi", "tank" }, { 16203, 8 } },
    { "Boots - Greater Stamina", "feet", { "caster" }, { 11176, 6 } },
    { "Boots - Spirit", "feet", { "healer" }, { 16203, 2, 16202, 1 } },
}

-- each material's raid demand: how many a raider of the mix takes, on average, and the enchants that use it
-- { [id] = { per = n, names = { ... } } }; and each known formula's enchant
FT.RAID_ENCHANT_MATS, FT.RAID_ENCHANT_FORMULAS = {}, {}
for _, e in ipairs(FT.RAID_ENCHANTS) do
    local share = 0
    for _, r in ipairs(e[3]) do share = share + (ROLE_SHARE[r] or 0) end
    local rg = e[4]
    for i = 1, #rg, 2 do
        local id, qty = rg[i], rg[i + 1]
        local m = FT.RAID_ENCHANT_MATS[id] or { per = 0, names = {} }
        m.per = m.per + qty * share
        m.names[#m.names + 1] = e[1]
        FT.RAID_ENCHANT_MATS[id] = m
    end
    if e.formula then FT.RAID_ENCHANT_FORMULAS[e.formula] = e[1] end
end
