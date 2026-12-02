-- Wolf: the phase playbook (Update 83; this file was one of 80.1's spares). How Classic's auction houses moved around
-- raid openings, from the 2019 servers and the 2024-25 Anniversary realms (players' price notes on the Blizzard
-- forums and Reddit, Almar's phase guides, Bitts' guides). Kept as directions and timing relative to the event - never
-- as gold amounts: Forever's own prices decide how much, and Extra\UI8.lua's record (FT.db.web, route "phase")
-- grades every lean it adds; one that keeps being wrong here fades to half.
--
-- What Classic showed, again and again:
--   * an announced raid date lifts the rare raid materials (Black Lotus about doubled after BWL's date came out);
--     Forever caps the rarest at the Black Market, so that pressure lands on the uncapped ones instead
--   * raid consumables and resistance potions climb in the weeks before an opening
--   * the first two raid weeks burn the stockpiles: consumables keep climbing after the opening, then settle
--   * resistance gear and its materials are bought once: they hold until guilds have the bosses on farm (about a
--     month), then fall hard
--   * one-time attunement and gear materials bought early don't pay much: their demand is fleeting
--   * news of more supply (a spawn change, a hotfix) drops a price at once, before any supply arrives
local _, FT = ...

FT.PLAYBOOK = {
    -- roles: who an item is to a raid opening. lean: +1 up, -1 down; from/to: days from the event (negative: before)
    windows = {
        { role = "consumable", from = -28, to = -15, lean = 0.3, why = "raid consumables climb ahead of an opening" },
        { role = "consumable", from = -14, to = -1, lean = 0.6, why = "raid consumables climb ahead of an opening" },
        { role = "consumable", from = 0, to = 14, lean = 0.4, why = "the first raid weeks burn the stockpiles" },
        { role = "consumable", from = 15, to = 35, lean = -0.2, why = "after the first raid weeks, consumables settle" },
        { role = "resistance", from = -21, to = -1, lean = 0.7, why = "resistance is wanted before an opening" },
        { role = "resistance", from = 0, to = 21, lean = 0.3, why = "resistance holds until the bosses are on farm" },
        { role = "resistance", from = 22, to = 60, lean = -0.6, why = "once the bosses are on farm, resistance falls" },
        { role = "rare", from = -28, to = -1, lean = 0.5, why = "a raid date lifts the rare raid materials" },
        { role = "rare", from = 0, to = 21, lean = 0.2, why = "a raid date lifts the rare raid materials" },
        -- (Update 84, the raid enchant study) every raider enchants once before an opening, through an enchanter: the
        -- materials climb into it and the first week, then fall back as the sets are done
        { role = "raidenchant", from = -28, to = -15, lean = 0.3, why = "raiders enchant before an opening: it goes into raid enchants" },
        { role = "raidenchant", from = -14, to = 7, lean = 0.6, why = "raiders enchant before an opening: it goes into raid enchants" },
        { role = "raidenchant", from = 8, to = 21, lean = 0.1, why = "raiders enchant before an opening: it goes into raid enchants" },
        { role = "raidenchant", from = 22, to = 45, lean = -0.3, why = "the raid enchants are done: their materials settle" },
    },
    -- items by role, beyond what Wolf reads itself (raid consumables: the calendar's kinds; resistance: names)
    rare = {
        [13468] = true, -- Black Lotus (capped at the Black Market: the cap takes the climb, see Extra\UI8.lua)
        [12363] = true, -- Arcane Crystal
        [7076] = true, [7078] = true, [7080] = true, [7082] = true, [12808] = true, -- Essences of Earth, Fire, Water, Air, Undeath
    },
    resistance = {
        [7068] = true, -- Elemental Fire (fire protection potions)
        [4402] = true, -- Small Flame Sac
    },
    -- words in an item's name that make it a resistance item
    resistWords = { "Protection Potion", "Resistance" },
}
