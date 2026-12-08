-- Wolf: the markets with steady buyers Wolf didn't track before (Update 74, the methods study): what reputation
-- grinders hand in, what WoW Forever's Waylaid Crates ask for, and the vendor recipes sold one at a time. Each item
-- that one of them asks for says so on its page; a crate in your bags is one of Today's moves.
local _, FT = ...
local L = FT.L

-- what reputation grinders buy in bulk: { item = "who hands it in" }
FT.TURNINS = {
    [14047] = "Runecloth: every capital city's repeatable reputation quest (20 a turn-in)",
    [4338] = "Mageweave: a capital city's cloth turn-in",
    [4306] = "Silk: a capital city's cloth turn-in",
    [2592] = "Wool: a capital city's cloth turn-in",
    [4234] = "Heavy Leather: Thorium Brotherhood, to Friendly",
    [3356] = "Kingsblood: Thorium Brotherhood, to Friendly",
    [3575] = "Iron Bars: Thorium Brotherhood, to Friendly",
    [18945] = "Dark Iron Residue: Thorium Brotherhood, to Honored",
    [17010] = "Fiery Core: Thorium Brotherhood, past Honored",
    [17011] = "Lava Core: Thorium Brotherhood, past Honored",
    [17012] = "Core Leather: Thorium Brotherhood, past Honored",
    [11382] = "Blood of the Mountain: Thorium Brotherhood",
    [11370] = "Dark Iron Ore: Thorium Brotherhood",
    [15994] = "Thorium Widgets: the Darkmoon Faire's tickets",
    [11404] = "Evil Bat Eyes: the Darkmoon Faire's tickets",
    [5134] = "Small Furry Paws: the Darkmoon Faire's tickets",
    [11407] = "Torn Bear Pelts: the Darkmoon Faire's tickets",
    [4582] = "Soft Bushy Tails: the Darkmoon Faire's tickets",
    [5117] = "Vibrant Plumes: the Darkmoon Faire's tickets",
}

-- WoW Forever's Waylaid Crates: the bundle each is filled with (the cheapest one players report), and the Merchant's
-- Favor it brings (the Artisan ones: expected, not confirmed). { crate, level, item, qty, favor }
FT.CRATES = {
    { "Apprentice Fabrics", 10, 4231, 2, 10 }, { "Journeyman Fabrics", 10, 4233, 2, 20 },
    { "Expert Fabrics", 20, 4236, 2, 30 }, { "Artisan Fabrics", 35, 8172, 2, 40 },
    { "Apprentice Herbs", 10, 765, 20, 5 }, { "Journeyman Herbs", 10, 2453, 10, 10 },
    { "Earthly Expert Herbs", 20, 3821, 10, 15 }, { "Flowering Expert Herbs", 20, 8831, 20, 15 },
    { "Earthly Artisan Herbs", 35, 13464, 10, 20 }, { "Flowering Artisan Herbs", 35, 13467, 20, 20 },
    { "Apprentice Parts", 10, 4361, 16, 10 }, { "Journeyman Parts", 10, 4375, 7, 20 },
    { "Expert Parts", 20, 4387, 8, 30 }, { "Artisan Parts", 35, 16000, 2, 40 },
    { "Apprentice Ingots", 10, 2841, 10, 10 }, { "Journeyman Ingots", 10, 2842, 10, 20 },
    { "Expert Ingots", 20, 3577, 10, 30 }, { "Artisan Ingots", 35, 6037, 10, 40 },
    { "Apprentice Textiles", 10, 2318, 20, 5 }, { "Journeyman Textiles", 10, 2319, 20, 10 },
    { "Expert Textiles", 20, 4234, 20, 15 }, { "Artisan Textiles", 35, 4304, 20, 20 },
    { "Apprentice Ore", 10, 2770, 20, 5 }, { "Journeyman Ore", 10, 2772, 20, 10 },
    { "Expert Ore", 20, 2776, 10, 15 }, { "Artisan Ore", 35, 7911, 10, 20 },
    { "Apprentice Curiosities", 10, 10939, 4, 5 }, { "Journeyman Curiosities", 10, 11138, 6, 10 },
    { "Expert Curiosities", 20, 11135, 4, 15 }, { "Artisan Curiosities", 35, 14343, 6, 20 },
}

-- the vendor recipes sold one at a time (a few copies, then a long restock): the ones that resell best. By the
-- recipe's name (the craft it teaches), Classic's list; a vendor seen selling one as limited counts too.
local LIMITED = {
    "Rage Potion", "Holy Protection Potion", "Shadow Protection Potion", "Free Action Potion", "Fire Protection Potion",
    "Nature Protection Potion", "Frost Oil", "Transmute: Mithril to Truesilver", "Ghost Dye", "Transmute: Earth to Water",
    "Solid Iron Maul", "Hardened Iron Shortsword", "Moonsteel Broadsword", "Massive Iron Axe", "Golden Scale Coif",
    "Mithril Scale Bracers", "Heavy Timbermaw Belt", "Undermine Clam Chowder", "Enchant Chest - Major Health",
    "Enchant Weapon - Agility", "Enchant 2H Weapon - Lesser Intellect", "Lovingly Crafted Boomstick",
    "Gnomish Universal Remote", "Minor Recombobulator", "Blue Firework", "Green Firework", "Red Firework",
    "Ice Deflector", "Goblin Jumper Cables", "Accurate Scope", "Ez-Thro Dynamite II", "Gnomish Cloaking Device",
    "Mechanical Dragonling", "Deadly Scope", "Deepdive Helmet", "Mithril Mechanical Dragonling",
    "Gyrofreeze Ice Reflector", "Thorium Widget", "Thorium Tube", "Delicate Arcanite Converter",
    "Murloc Scale Belt", "Murloc Scale Breastplate", "Black Whelp Tunic", "Red Whelp Gloves", "Herbalist's Gloves",
    "Heavy Leather Ball", "Green Leather Armor", "Barbaric Leggings", "Thick Murloc Armor", "Gem-Studded Leather Belt",
    "Shadowskin Gloves", "Stormshroud Pants", "Warbear Harness", "Warbear Woolies", "Might of the Timbermaw",
    "Lava Belt", "Red Linen Bag", "Blue Overalls", "Red Woolen Bag", "Greater Adept's Robe", "Azure Silk Cloak",
    "Icy Cloak", "Crimson Silk Robe", "Lavender Mageweave Shirt", "Pink Mageweave Shirt", "Tuxedo Shirt",
    "Tuxedo Pants", "Tuxedo Jacket", "White Wedding Dress", "Wisdom of the Timbermaw",
}

local limitedIDs
local function LimitedIDs()
    if limitedIDs then return limitedIDs end
    limitedIDs = {}
    for _, name in ipairs(LIMITED) do
        for _, id in ipairs(FT.RECIPE_ITEMS and FT.RECIPE_ITEMS[name:lower()] or {}) do limitedIDs[id] = name end
    end
    return limitedIDs
end

-- a recipe item sold one at a time by a vendor: its name (nil: not one)
function FT.LimitedRecipe(id)
    if not id then return nil end
    local seen = FT.db and FT.db.recipeVendors and FT.db.recipeVendors[id]
    return LimitedIDs()[id] or (seen and seen.l and (FT.Name(id) or "?")) or nil
end

-- the crates that ask for an item: { { crate, level, item, qty, favor }, ... } (nil: none)
local crateBy
function FT.CratesFor(id)
    if not crateBy then
        crateBy = {}
        for _, c in ipairs(FT.CRATES) do
            crateBy[c[3]] = crateBy[c[3]] or {}
            table.insert(crateBy[c[3]], c)
        end
    end
    return crateBy[id]
end

-- a crate by its name ("Expert Parts"), from the item's name in your bags ("Waylaid Crate: Expert Parts")
function FT.CrateNamed(itemName)
    local key = itemName and itemName:match("^Waylaid Crate: (.+)$") or itemName and itemName:match("^Waylaid Supplies: (.+)$")
    if not key then return nil end
    for _, c in ipairs(FT.CRATES) do if c[1] == key then return c end end
    return nil
end

-- the demand lines an item's page shows (who buys it besides the auction house's usual buyers)
function FT.DemandLines(id)
    local out = {}
    if FT.TURNINS[id] then out[#out + 1] = string.format(L["Reputation grinders buy it: %s"], L[FT.TURNINS[id]]) end
    local crates = FT.CratesFor(id)
    if crates then
        local c = crates[1]
        out[#out + 1] = string.format(L["Waylaid Crates ask for it: %d for %s (%d Merchant's Favor)"], c[4], L[c[1]], c[5])
    end
    local rec = FT.LimitedRecipe(id)
    if rec then out[#out + 1] = L["A vendor sells it one at a time: it resells on the auction house"] end
    return out
end

-- (the limited recipes that resell: in Make gold's Cheap right now) { deal rows }: bought from the vendor (its price
-- as seen, else an estimate), listed here where it sells - a gold or more after the cut, with sales behind it
local flipsFor, flipsCache
function FT.RecipeFlips()
    local rows = FT.Market and FT.Market.Rows and FT.Market.Rows()
    if flipsFor == rows and flipsCache then return flipsCache end
    local out = {}
    local ids = {}
    for id in pairs(LimitedIDs()) do ids[id] = true end
    for id, v in pairs(FT.db and FT.db.recipeVendors or {}) do if v.l then ids[id] = true end end
    local cut = FT.Cut()
    for id in pairs(ids) do
        local seen = FT.db and FT.db.recipeVendors and FT.db.recipeVendors[id]
        local buy = (seen and seen.p) or FT.VendorBuy(id)
        local ah = FT.Price(id)
        local rate = FT.Sales.Rate(id)
        local month = FT.Feed and FT.Feed.Month and select(2, FT.Feed.Month(id))
        local sells = (rate and (rate.sold or 0) >= 1) or (month and month >= 2)
        if buy and buy > 0 and ah and sells then
            local per = ah * (1 - cut) - buy
            if per >= 10000 then
                out[#out + 1] = { id = id, kind = "RECIPE", unit = buy, target = ah, perUnit = per, profit = per, qty = 1,
                    cost = buy, t = time(), worst = 0 }
            end
        end
    end
    table.sort(out, function(a, b) return a.profit > b.profit end)
    flipsFor, flipsCache = rows, out
    return out
end
