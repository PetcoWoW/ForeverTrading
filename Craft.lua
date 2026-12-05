-- Wolf: what your recipes cost and bring in.
-- Recipes come from Mastercraft (every character it knows) and from your own profession windows.
local ADDON, FT = ...
local L = FT.L

local C = {}
FT.Craft = C

local recipes = nil   -- list of recipes (one per output item and name)
local byOutput = nil  -- itemID -> recipes that make it
local evalCache = {}

local function Invalidate()
    recipes, byOutput = nil, nil
    wipe(evalCache)
end
FT.On("FT_RECIPES_CHANGED", Invalidate)
FT.On("FT_SOURCES_CHANGED", Invalidate)
FT.On("FT_PRICES_CHANGED", function() wipe(evalCache) end)
-- per auction house (an item window may look at the other one for a moment)
local evalCaches, evalKey = {}, nil
local function UseEvalCache()
    local key = FT.houseKey or "?"
    if key == evalKey then return end
    if evalKey then evalCaches[evalKey] = evalCache end
    evalCache = evalCaches[key] or {}
    evalKey = key
end
FT.On("FT_HOUSE_CHANGED", UseEvalCache)
FT.On("FT_HOUSE_USE", UseEvalCache)
FT.On("FT_LIVE_UPDATED", function() wipe(evalCache) end)
FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end wipe(evalCache) end)
FT.On("FT_SETTINGS_CHANGED", function() wipe(evalCache) end)

local function Build()
    local byKey = {}
    recipes, byOutput = {}, {}
    local nameIndex
    local function Add(prof, r, charName)
        if type(r) ~= "table" or type(r.reagents) ~= "table" or #r.reagents == 0 then return end
        -- The classic "craft" window (poisons) doesn't always say the item a recipe makes - Mastercraft reads it
        -- without one: then the item of the recipe's own name ("Deadly Poison" makes Deadly Poison).
        -- Enchantments make no item and stay out.
        local output = r.output
        if not output and type(r.name) == "string" then
            nameIndex = nameIndex or FT.NameIndex()
            output = nameIndex[r.name]
        end
        if type(output) ~= "number" then return end
        local key = output .. ":" .. tostring(r.name)
        local e = byKey[key]
        if not e then
            e = {
                key = key, name = r.name, icon = r.icon, prof = FT.ProfKey(prof), output = output,
                outputQty = (type(r.outputQty) == "number" and r.outputQty > 0) and r.outputQty or 1,
                reagents = r.reagents, incomplete = r.incomplete, knownBy = {},
            }
            byKey[key] = e
            recipes[#recipes + 1] = e
            byOutput[output] = byOutput[output] or {}
            table.insert(byOutput[output], e)
        elseif e.incomplete and not r.incomplete then
            e.reagents, e.incomplete = r.reagents, nil
        end
        -- the game's id of the recipe: it opens in the profession window by it
        local id = r.id or r.recipeID or r.spellID
        if type(id) == "number" and not e.id then e.id = id end
        if charName then e.knownBy[charName] = true end
    end
    for guid, profs in pairs(FT.db.recipes) do
        local c = FT.db.chars[guid]
        if c and FT.SameSide(c.side) and type(profs) == "table" then
            for prof, data in pairs(profs) do
                for _, r in ipairs(type(data) == "table" and data.list or {}) do Add(prof, r, c.name) end
            end
        end
    end
end

function C.List()
    if not recipes then Build() end
    return recipes
end

function C.ByOutput(itemID)
    if not recipes then Build() end
    return byOutput[itemID]
end

-- every item your recipes make or use
function C.EachItem(fn)
    for _, r in ipairs(C.List()) do
        fn(r.output)
        for _, rg in ipairs(r.reagents) do
            if rg.itemID then fn(rg.itemID) end
        end
    end
end

-- of the recipes that make an item (several characters, ranks), the one that brings the most
function C.Best(itemID)
    local best, bestProfit
    for _, r in ipairs(C.ByOutput(itemID) or {}) do
        local p = C.Eval(r).profit or -math.huge
        if not best or p > bestProfit then best, bestProfit = r, p end
    end
    return best
end

-- (Update 69) "you craft it" for a row (Market, PvP, Raids): which of your characters makes it, and what one craft
-- leaves after the AH's cut. nil: none of yours makes it
local markCache, markFor = {}, nil
function C.Mark(itemID)
    -- (once per market build: list rows ask on every scroll)
    local rows = FT.Market.Rows()
    if markFor ~= rows then markCache, markFor = {}, rows end
    local c = itemID and markCache[itemID]
    if c then return c[1], c[2], c[3] end
    local a, b, d = C.MarkNow(itemID)
    if itemID then markCache[itemID] = { a, b, d } end
    return a, b, d
end
function C.MarkNow(itemID)
    local r = itemID and C.Best(itemID)
    if not (r and r.knownBy and next(r.knownBy)) then return nil end
    local e = C.Eval(r)
    local per = (e.complete and e.profit) and e.profit / math.max(r.outputQty or 1, 1) or nil
    local who = C.KnownByText(r)
    if per == nil then return FT.C("accent", string.format(FT.L["you craft it (%s)"], who)), r end
    return FT.C(per > 0 and "up" or "dim", string.format(FT.L[per > 0 and "you craft it: +%s each" or "you craft it: no profit now"],
        FT.Money(math.floor(math.abs(per) + 0.5), "short"))), r, per
end

-- the materials of a recipe bought at the auction house (or with no price yet): what live searches follow
function C.MarketMaterials(r)
    local out = {}
    for _, part in ipairs(C.Eval(r).parts or {}) do
        local id = part.itemID
        if id and id ~= r.output and (part.source == "ah" or not part.unit) and not FT.VendorOnly(id) then
            out[#out + 1] = id
        end
    end
    return out
end

-- professions present, sorted
function C.Professions()
    local seen, out = {}, {}
    for _, r in ipairs(C.List()) do
        if not seen[r.prof] then
            seen[r.prof] = true
            out[#out + 1] = r.prof
        end
    end
    table.sort(out)
    return out
end

---------------------------------------------------------------------------
-- Cost
---------------------------------------------------------------------------
local RecipeCost

-- the auction house price of `qty`: walked up the order book when the book is as fresh as the price (a few
-- cheap lots aren't the price of all you need), else the lowest price
local function AHUnit(itemID, qty)
    local p, t = FT.Price(itemID)
    if not p then return nil end
    if qty and qty > 1 then
        local book = FT.Hist.Book(itemID)
        if book and book.source ~= "mastercraft" and book.levels and #book.levels > 0 and (book.t or 0) >= (t or 0) - 600 then
            local cost = FT.Hist.CostToBuy(itemID, qty)
            if cost then return cost / qty end
        end
    end
    return p
end

-- the cheapest way to get `qty` (one by default): auction house, vendor or crafting it yourself
-- returns unit cost, source ("ah", "vendor", "vendor~", "craft"), the recipe when crafted
local function UnitCost(itemID, depth, visiting, qty)
    local best, src, via
    -- (89.10, Jay: "it's putting all the white vendor stuff in the auction house to buy") a vendor sells it: from the
    -- vendor, always - its price, or the auction house's as a guess when the vendor's isn't known; never "ah", so no
    -- shopping list, Mass craft or Level it up buys it there
    if FT.VendorOnly(itemID) then
        local v, how = FT.VendorBuy(itemID)
        if v then return v, (how == "estimate") and "vendor~" or "vendor" end
        local p = AHUnit(itemID, qty)
        if p then return p, "vendor~" end
    end
    local p = AHUnit(itemID, qty)
    if p then best, src = p, "ah" end
    local v, how = FT.VendorBuy(itemID)
    if v and (not best or v < best) then best, src = v, (how == "estimate") and "vendor~" or "vendor" end
    -- (Update 73) the Black Market sells it at a fixed price (Black Lotus, Arcane Crystal): never dearer than that
    local cap = FT.PriceCap and FT.PriceCap(itemID)
    if cap and (not best or cap < best) then best, src = cap, "vendor" end
    if FT.S.cheapestWay and depth < 2 then
        for _, r in ipairs(byOutput[itemID] or {}) do
            if not visiting[r.key] then
                visiting[r.key] = true
                local cost, complete = RecipeCost(r, depth + 1, visiting)
                visiting[r.key] = nil
                if complete and cost then
                    local unit = cost / r.outputQty
                    if not best or unit < best then best, src, via = unit, "craft", r end
                end
            end
        end
    end
    return best, src, via
end

-- total cost of one craft, complete (every material has a price), parts, the first missing material
RecipeCost = function(r, depth, visiting)
    local total, complete, parts, missing = 0, not r.incomplete, {}, nil
    for _, rg in ipairs(r.reagents) do
        local qty = rg.qty or 1
        local unit, src, via = UnitCost(rg.itemID, depth, visiting, qty)
        parts[#parts + 1] = { itemID = rg.itemID, qty = qty, unit = unit, source = src, via = via,
            total = unit and unit * qty or nil }
        if unit then
            total = total + unit * qty
        else
            complete = false
            missing = missing or rg.itemID
        end
    end
    return total, complete, parts, missing
end

function C.UnitCost(itemID, qty)
    if not recipes then Build() end
    -- (Update 77) the quantity too: Level it up asks for 40 at once, and 40 cost more than the cheapest one
    return UnitCost(itemID, 0, {}, qty)
end

-- (v0.66) what a sale leaves after the auction house's cut: always (a profit before it isn't one)
local function Cut()
    return 1 - FT.Cut()
end

---------------------------------------------------------------------------
-- One recipe, everything about it
---------------------------------------------------------------------------
-- { cost, complete, parts, missing, sellUnit, revenue, via ("ah"/"vendor"), profit, margin, roi, stats,
--   liquidity, signal, strength, reason, sell (signal for the product), sellReason }
-- (89, the performance pass) an evaluation's words - its risks, signal, reason and sell call - worked out the first
-- time one is read: pricing every recipe made all of them for the few ever shown (the biggest churn at login)
local WORDS = { liquidity = true, risks = true, signal = true, strength = true, reason = true, sell = true,
    sellStrength = true, sellReason = true }
local function Words(e)
    e.liquidity = FT.An.Liquidity(e.stats)
    e.risks = FT.An.Risks(e.stats, e.liquidity)

    if not e.complete then
        e.signal, e.strength = "NODATA", 0
        local name = e.missing and FT.Item(e.missing)
        e.reason = string.format(L["No price for %s"], name or L["a material"])
    elseif not e.revenue then
        e.signal, e.strength, e.reason = "NODATA", 0, L["No price for the crafted item"]
    elseif e.profit <= 0 then
        e.signal, e.strength = "AVOID", 3
        e.reason = string.format(L["Loses %s per craft"], FT.Money(-e.profit, "short"))
    elseif e.profit < FT.S.minProfit or (e.margin or 0) * 100 < FT.S.minMargin then
        e.signal, e.strength = "WATCH", 1
        e.reason = string.format(L["Small profit: %s (%d%%)"], FT.Money(e.profit, "short"), math.floor((e.margin or 0) * 100 + 0.5))
    elseif e.via == "ah" and #e.risks > 0 then
        -- falling fast, fallen since the last check, flooded, more sellers, rarely listed, falling for a week:
        -- by the time yours is listed the price may be lower still, or it may not sell
        e.signal, e.strength = "RISKY", 2
        e.reason = table.concat(e.risks, "; ")
    else
        e.signal = "CRAFT"
        e.strength = ((e.margin or 0) >= 0.3) and 3 or 2
        e.reason = string.format(L["Profit %s (%d%%)"], FT.Money(e.profit, "short"), math.floor((e.margin or 0) * 100 + 0.5))
    end
    if e.spike and e.reason then
        e.reason = e.reason .. "  ||  " .. FT.C("accent", string.format(L["buyout? counted at %s"], FT.Money(e.sellUnit, "short")))
    end
    e.sell, e.sellStrength, e.sellReason = FT.An.SellSignal(e.stats)
end
local wordsMeta = { __index = function(e, k)
    if not WORDS[k] or rawget(e, "worded") then return nil end
    rawset(e, "worded", true)
    Words(e)
    return rawget(e, k)
end }

function C.Eval(r)
    local e = evalCache[r.key]
    if e then return e end
    if not recipes then Build() end
    e = {}
    local visiting = { [r.key] = true }
    e.cost, e.complete, e.parts, e.missing = RecipeCost(r, 0, visiting)
    e.stats = FT.An.Stats(r.output)
    -- a price blown up by a buyout isn't counted on: the fair price is
    e.sellUnit = e.stats.sale or e.stats.price
    e.rawUnit, e.spike = e.stats.price, e.stats.spike
    local qty = r.outputQty
    local ahRevenue = e.sellUnit and e.sellUnit * qty * Cut() or nil
    local vendorUnit = FT.VendorSell(r.output)
    local vendorRevenue = vendorUnit and vendorUnit * qty or nil
    if ahRevenue and (not vendorRevenue or ahRevenue >= vendorRevenue) then
        e.revenue, e.via = ahRevenue, "ah"
    elseif vendorRevenue then
        e.revenue, e.via = vendorRevenue, "vendor"
    end
    e.vendorRevenue = vendorRevenue
    -- (Update 74, the rulebook 7) a slow seller loses its deposit each time it comes back unsold: an estimate of
    -- those (about 15% of what a vendor pays, a listing) comes off what it earns
    local rate = e.via == "ah" and FT.Sales and FT.Sales.Rate(r.output)
    if rate and rate.perDay and rate.perDay < 1 and vendorUnit and vendorUnit > 0 then
        local relists = math.min(3, math.max(0, math.ceil(1 / math.max(rate.perDay, 0.05)) - 1))
        e.depositLoss = math.floor(vendorUnit * qty * 0.15 * relists)
        if e.revenue then e.revenue = e.revenue - e.depositLoss end
    end
    if e.complete and e.revenue then
        e.profit = e.revenue - e.cost
        e.margin = e.revenue > 0 and e.profit / e.revenue or nil
        e.roi = e.cost > 0 and e.profit / e.cost or nil
    end
    setmetatable(e, wordsMeta)
    evalCache[r.key] = e
    return e
end

-- Where a recipe comes from (v0.43): { items = { recipe itemIDs }, trainer = true (no recipe item: a trainer),
-- vendor = { n = merchant, z = zone, p = price, l = limited, by = who saw it }, ah = { id, price, listed } (the
-- cheapest one listed now, else the last price seen, listed = 0) }; nil when the recipe data doesn't say
function C.RecipeSource(r)
    if not (r and type(r.name) == "string" and FT.RECIPE_ITEMS) then return nil end
    local ids = FT.RECIPE_ITEMS[r.name:lower()]
    if not ids or #ids == 0 then return { items = {}, trainer = true } end
    local out = { items = ids }
    local vendors = FT.db and FT.db.recipeVendors
    for _, id in ipairs(ids) do
        if vendors and vendors[id] and not out.vendor then out.vendor = vendors[id] end
        -- v0.50: where the recipe item comes from (Merchant's Favor, a vendor, a drop, a quest), from the sources
        if not out.line and FT.Where then out.line, out.how = FT.Where.RecipeLine(id) end
        local st = FT.An and FT.An.Stats(id)
        if st and st.price then
            local listed = st.listed or 0
            local a = out.ah
            if not a or (listed > 0 and (a.listed == 0 or st.price < a.price)) then
                out.ah = { id = id, price = st.price, listed = listed }
            end
        end
    end
    return out
end

function C.Find(key)
    for _, r in ipairs(C.List()) do
        if r.key == key then return r end
    end
    -- (Update 80) a recipe none of yours knows (Production plans for a partner too)
    if type(key) == "string" and key:sub(1, 3) == "db:" then
        -- (Update 87, Jay: "none of yours knows it" on a potion he knows) added before Wolf read the profession
        -- window it was the game's list's; once one of yours knows it, it's that one (the same item, the same name)
        local d = FT.RECIPE_DB and FT.RECIPE_DB[tonumber(key:sub(4)) or 0]
        if d then
            local same
            for _, r in ipairs(C.List()) do
                if r.output == d[2] then
                    if r.name == d[4] then return r end
                    same = same or r
                end
            end
            if same then return same end
        end
        for _, r in ipairs(C.AllRecipes()) do
            if r.key == key then return r end
        end
    end
end

function C.KnownByText(r)
    local names = {}
    for name in pairs(r.knownBy) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ", ")
end

---------------------------------------------------------------------------
-- Margin history: what one craft cost and brought in, day by day
---------------------------------------------------------------------------
local function DayMap(itemID, days)
    local map = {}
    for _, c in ipairs(FT.Hist.Daily(itemID, days)) do map[c.day] = c.c end
    return map
end

-- price on `day`, or the last one up to 3 days before
local function At(map, day)
    for d = day, day - 3, -1 do
        if map[d] then return map[d] end
    end
end

-- list of { t, day, revenue, cost, profit } (oldest first)
function C.History(r, days)
    days = days or 30
    local today = FT.Day()
    local productMap = DayMap(r.output, days + 3)
    local reagentMaps, fixed = {}, {}
    local now = C.Eval(r)
    for i, rg in ipairs(r.reagents) do
        reagentMaps[i] = DayMap(rg.itemID, days + 3)
        local part = now.parts[i]
        -- vendor and craft-it-yourself costs don't move with the auction house
        if part and part.source and part.source ~= "ah" then fixed[i] = part.unit end
    end
    local out = {}
    for day = today - days + 1, today do
        local p = At(productMap, day)
        if day == today and now.sellUnit then p = now.sellUnit end
        if p then
            local cost, ok = 0, true
            for i, rg in ipairs(r.reagents) do
                local unit = fixed[i] or At(reagentMaps[i], day)
                if day == today and now.parts[i] and now.parts[i].unit then unit = now.parts[i].unit end
                if not unit then
                    ok = false
                    break
                end
                cost = cost + unit * (rg.qty or 1)
            end
            if ok then
                local revenue = p * r.outputQty * Cut()
                out[#out + 1] = { t = FT.DayStart(day), day = day, revenue = revenue, cost = cost, profit = revenue - cost }
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Best use of a material: every recipe it goes into (all of WoW Forever's, Data/Recipes.lua from the Blizzard
-- API, and the ones your characters know), and what one of it brings made into each
---------------------------------------------------------------------------
local PROF_NAMES = {
    [129] = "First Aid", [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [185] = "Cooking",
    [186] = "Mining", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting",
}
C.PROF_NAMES = PROF_NAMES

local byReagent -- [materialID] = { recipe, ... } (recipes shaped like C.List()'s)
local allRecipes -- every recipe once: the ones your characters know, then the rest of WoW Forever's

local byOutputAll
local function BuildUses()
    byReagent = {}
    allRecipes = {}
    local outputs = {} -- output:name of the known ones, so a recipe in both lists counts once (the known one)
    local function Index(r)
        local seen = {}
        allRecipes[#allRecipes + 1] = r
        for _, rg in ipairs(r.reagents) do
            if rg.itemID and not seen[rg.itemID] then
                seen[rg.itemID] = true
                byReagent[rg.itemID] = byReagent[rg.itemID] or {}
                table.insert(byReagent[rg.itemID], r)
            end
        end
    end
    for _, r in ipairs(C.List()) do
        outputs[r.output .. ":" .. tostring(r.name)] = true
        Index(r)
    end
    byOutputAll = {}
    for _, r in ipairs(C.List()) do byOutputAll[r.output] = true end
    for id, d in pairs(FT.RECIPE_DB or {}) do
        local prof, output, qty, name = d[1], d[2], d[3], d[4]
        -- (v0.50: a recipe whose items aren't in Forever - Season of Discovery leftovers - is no recipe at all)
        local dead = FT.Where and FT.Where.Dead(id)
        if not dead then byOutputAll[output] = true end
        if not dead and not outputs[output .. ":" .. tostring(name)] then
            local reagents = {}
            for k = 5, #d - 1, 2 do reagents[#reagents + 1] = { itemID = d[k], qty = d[k + 1] } end
            Index({ key = "db:" .. id, id = id, name = name, prof = PROF_NAMES[prof] or "?", output = output,
                outputQty = qty > 0 and qty or 1, reagents = reagents, knownBy = {} })
        end
    end
end
FT.On("FT_RECIPES_CHANGED", function() byReagent = nil; allRecipes = nil; byOutputAll = nil end)

-- true when some recipe (yours or the game's) makes it
function C.ByOutputAll(id)
    if not byOutputAll then BuildUses() end
    return id and byOutputAll[id] or false
end

function C.AllRecipes()
    if not allRecipes then BuildUses() end
    return allRecipes
end

---------------------------------------------------------------------------
-- Craft for profit: every recipe of WoW Forever whose product really sells, by the gold it should make a day
-- (profit per craft x how many of it sell a day, up to 20). Worked out in the background (2,300 recipes), kept
-- until new prices come.
---------------------------------------------------------------------------
local profitList, profitBusy, profitAt

-- crafts with a cooldown (Classic's; Blizzard's recipe data doesn't say): days between two crafts
-- (Update 74) WoW Forever's timers, an hour shorter each: Mooncloth 95h, Arcanite 47h, the Salt Shaker 71h, the
-- essence transmutes 23h (Iron to Gold and Mithril to Truesilver: 1h, no real cap)
local COOLDOWN_ITEMS = { [14342] = 95 / 24, [12360] = 47 / 24, [15409] = 71 / 24 } -- Mooncloth, Arcanite Bar, Refined Deeprock Salt
local SHORT_TRANSMUTE = { ["transmute: iron to gold"] = true, ["transmute: mithril to truesilver"] = true }
function C.CooldownDays(r)
    if COOLDOWN_ITEMS[r.output] then return COOLDOWN_ITEMS[r.output] end
    if type(r.name) == "string" and r.name:find("^Transmute") and not SHORT_TRANSMUTE[r.name:lower()] then return 23 / 24 end
    return nil
end

-- (Update 74, the methods study) your cooldowns: when each character's is ready again (read from its profession
-- window: { [charKey] = { [recipe name] = readyAt } }), and the ones ready now that pay - Today's first moves
function C.NoteCooldown(r, seconds)
    if not (r and r.name and FT.db and FT.charKey and C.CooldownDays(r)) then return end
    FT.db.cooldowns = FT.db.cooldowns or {}
    local mine = FT.db.cooldowns[FT.charKey] or {}
    FT.db.cooldowns[FT.charKey] = mine
    mine[r.name] = time() + math.max(0, seconds or 0)
end
function C.ReadyCooldowns(now)
    now = now or time()
    local out = {}
    for key, list in pairs(FT.db and FT.db.cooldowns or {}) do
        local c = FT.db.chars and FT.db.chars[key]
        if c and FT.SameSide(c.side) then
            for name, at in pairs(list) do
                if at <= now then
                    local r
                    for _, x in ipairs(C.AllRecipes() or {}) do if x.name == name then r = x break end end
                    local e = r and C.Eval(r)
                    if e and e.profit and e.profit > 0 then
                        out[#out + 1] = { who = c.name or "?", name = name, recipe = r, profit = e.profit, days = C.CooldownDays(r) or 1 }
                    end
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.profit / a.days > b.profit / b.days end)
    return out
end
-- a material with a timer: { days, how } - Mooncloth (Tailoring), Arcanite Bar (a transmute), Refined Deeprock Salt
-- (a Salt Shaker), and anything a transmute makes; nil when it has none
local TIMER_HOW = { [14342] = "Tailoring", [12360] = "Alchemy transmute", [15409] = "Salt Shaker" }
function C.TimerOf(itemID)
    if not itemID then return nil end
    if COOLDOWN_ITEMS[itemID] then return COOLDOWN_ITEMS[itemID], TIMER_HOW[itemID] end
    local r = FT.Futures and FT.Futures.Recipe and FT.Futures.Recipe(itemID)
    if r and type(r.name) == "string" and r.name:find("^Transmute") then return 1, "Alchemy transmute" end
    return nil
end

FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end profitList = nil end)
FT.On("FT_PRICES_CHANGED", function(source) if source ~= "live" then profitList = nil end end)

-- (Update 85.6, a Reddit post: 140 leatherworking blues a session, disenchanted to shards) how many a day a
-- craft-and-disenchant is worth: a tenth of what its main material (the one most of the value is in) sells a day,
-- 5 to 100 (it was 5 for every one - shards sell in the thousands a day)
local DE_SHARE, DE_MIN, DE_MAX = 0.10, 5, 100
function C.DECrafts(itemID, qty)
    local out = FT.Enchant and FT.Enchant.Outcome(itemID)
    local best, per, top = nil, 0, 0
    for _, o in ipairs(out or {}) do
        local w = (FT.Price(o[1]) or 0) * o[2] * o[3]
        if w > top then best, per, top = o[1], o[2] * o[3], w end
    end
    local rate = best and FT.Feed and FT.Feed.Rate and FT.Feed.Rate(best)
    if not (rate and rate.perDay and per > 0) then return DE_MIN, best end
    return math.max(DE_MIN, math.min(DE_MAX, rate.perDay * DE_SHARE / (per * (qty or 1)))), best, rate.perDay
end

-- the list (nil while it's being worked out) - done(list) once ready
function C.ProfitCrafts(done)
    if profitList then return profitList end
    if profitBusy then return nil end
    profitBusy = true
    local all = C.AllRecipes()
    local out = {}
    -- every profession's recipes, whoever knows them: the best of selling what it makes and disenchanting it
    FT.Job("craftProfit", #all, function(k)
        local r = all[k]
        -- (89, Jay: "what if you don't load all the recipes") a product with no market and nothing to disenchant into
        -- can't make the list: its materials aren't priced at all (the same test as below, before the work)
        local o = r.output
        if not (FT.Enchant and FT.Enchant.Value and FT.Enchant.Value(o)) then
            if not FT.Price(o) then return end
            local rt = FT.Sales.Rate(o)
            local pd = rt and (rt.sold or 0) >= 3 and rt.perDay or nil
            local unseen0 = not rt or (rt.hours or 0) < 6
            if not ((pd and pd >= 1) or (unseen0 and (select(4, FT.Price(o)) or 0) >= 5)) then return end
        end
        local e = C.Eval(r)
        if not (e.complete and e.cost and e.cost > 0) then return end
        local qty = r.outputQty or 1
        local rate = FT.Sales.Rate(r.output)
        local perDay = rate and (rate.sold or 0) >= 3 and rate.perDay or nil
        local unseen = not rate or (rate.hours or 0) < 6 -- no sales watched yet: not "doesn't sell"
        -- 1) sell it: the product's market must really move (or not be watched yet, and be listed)
        local sell
        if e.revenue and e.via == "ah" and e.revenue > e.cost then
            -- (89: the listed count is FT.Price's fourth value; the second, its time, let every unwatched product in)
            local listed = select(4, FT.Price(r.output))
            if perDay and perDay >= 1 then sell = { profit = e.revenue - e.cost, crafts = math.min(perDay / qty, 20) }
            elseif unseen and (listed or 0) >= 5 then sell = { profit = e.revenue - e.cost, crafts = 0.5, unseen = true } end
        end
        -- 2) disenchant it: its dust and essences sell whatever the product does
        local de
        local v, skill = FT.Enchant and FT.Enchant.Value(r.output)
        if v and v * qty > e.cost then
            local crafts, mat, matPerDay = C.DECrafts(r.output, qty)
            de = { profit = v * qty - e.cost, crafts = crafts, skill = skill, mat = mat, matPerDay = matPerDay }
        end
        local best = sell
        if sell then sell.mode = "sell" end
        if de and (not sell or de.profit > sell.profit) then
            best = de
            best.mode = "de"
        end
        if not best then return end
        local cd = C.CooldownDays(r)
        -- a cooldown caps it: one craft every few days, however much sells
        local crafts = cd and (1 / cd) or best.crafts
        out[#out + 1] = {
            id = r.output, recipe = r, eval = e, perDay = perDay, cooldown = cd, mode = best.mode,
            profit = best.profit, unseen = best.unseen, deSkill = best.skill, deValue = v and v * qty,
            deMat = best.mat, deMatPerDay = best.matPerDay, perDayCrafts = crafts,
            known = next(r.knownBy or {}) ~= nil, prof = r.prof,
            daily = best.profit * crafts * (best.unseen and 0.5 or 1),
        }
    end, function()
        table.sort(out, function(a, b) return a.daily > b.daily end)
        profitList, profitBusy, profitAt = out, false, time()
        FT.Fire("FT_CRAFTS_READY")
        if done then done(out) end
    end, done == nil and 2 or nil) -- made ahead (no one waiting): lighter on the frame rate
    return nil
end

-- the recipes a material goes into (nil: none)
function C.UsedIn(itemID)
    if not byReagent then BuildUses() end
    return byReagent[itemID]
end

-- what one of it brings sold as it is: the auction house after the cut, or a merchant
function C.RawValue(itemID)
    local s = FT.An.Stats(itemID)
    local ah = (s.sale or s.price) and (s.sale or s.price) * Cut() or nil
    local vendor = FT.VendorSell(itemID)
    if ah and (not vendor or ah >= vendor) then return ah, "ah" end
    return vendor, vendor and "vendor" or nil
end

-- { { recipe, eval, need = how many of it, each = what one of it brings that way (the product's price minus
--   the other materials, per one), known = someone of yours knows it }, ... }, the best first; raw, rawVia
function C.BestUse(itemID)
    local out = {}
    for _, r in ipairs(C.UsedIn(itemID) or {}) do
        local e = C.Eval(r)
        local need, mine = 0, 0
        for _, part in ipairs(e.parts or {}) do
            if part.itemID == itemID then
                need = need + part.qty
                mine = mine + (part.total or 0)
            end
        end
        local x = { recipe = r, eval = e, need = need, known = next(r.knownBy or {}) ~= nil }
        -- the other materials must have a price: else what's left for this one isn't known
        local othersPriced = true
        for _, part in ipairs(e.parts or {}) do
            if part.itemID ~= itemID and not part.unit then othersPriced = false end
        end
        if need > 0 and e.revenue and othersPriced then
            x.each = (e.revenue - (e.cost - mine)) / need
        end
        -- a product that really sells (3+ sales seen, one a day or more): its price can be counted on; one odd
        -- listing of a rare item isn't a market
        local rate = FT.Sales.Rate(r.output)
        x.perDay = rate and (rate.sold or 0) >= 3 and rate.perDay or nil
        x.sells = (x.perDay and x.perDay >= 1) or (e.via == "vendor") or false
        out[#out + 1] = x
    end
    table.sort(out, function(a, b)
        if (a.each ~= nil) ~= (b.each ~= nil) then return a.each ~= nil end
        if a.sells ~= b.sells then return a.sells end
        if a.each and a.each ~= b.each then return a.each > b.each end
        return (a.recipe.name or "") < (b.recipe.name or "")
    end)
    local raw, via = C.RawValue(itemID)
    return out, raw, via
end

---------------------------------------------------------------------------
-- Disenchanting (Classic's odds - nobody has published WoW Forever's yet; they may differ): what a green, blue or
-- purple weapon or armor piece breaks into, what that's worth sold at the auction house, and buy-to-disenchant
-- deals for the skill of your best enchanter.
---------------------------------------------------------------------------
local E = {}
FT.Enchant = E

local DUST = { strange = 10940, soul = 11083, vision = 11137, dream = 11176, illusion = 16204 }
local ESS = { lmagic = 10938, gmagic = 10939, lastral = 10998, gastral = 11082, lmystic = 11134, gmystic = 11135,
    lnether = 11174, gnether = 11175, leternal = 16202, geternal = 16203 }
local SHARD = { sglim = 10978, lglim = 11084, sglow = 11138, lglow = 11139, srad = 11177, lrad = 11178,
    sbril = 14343, lbril = 14344 }
local NEXUS = 20725

-- greens by item level: { up to ilvl, skill, dust {id, min, max}, essence {id, min, max}, shard id }
local GREEN = {
    { 15, 1, { DUST.strange, 1, 2 }, { ESS.lmagic, 1, 2 }, nil },
    { 20, 1, { DUST.strange, 2, 3 }, { ESS.gmagic, 1, 2 }, SHARD.sglim },
    { 25, 25, { DUST.strange, 4, 6 }, { ESS.lastral, 1, 2 }, SHARD.sglim },
    { 30, 50, { DUST.soul, 1, 2 }, { ESS.gastral, 1, 2 }, SHARD.lglim },
    { 35, 75, { DUST.soul, 2, 5 }, { ESS.lmystic, 1, 2 }, SHARD.sglow },
    { 40, 100, { DUST.vision, 1, 2 }, { ESS.gmystic, 1, 2 }, SHARD.lglow },
    { 45, 125, { DUST.vision, 2, 5 }, { ESS.lnether, 1, 2 }, SHARD.srad },
    { 50, 150, { DUST.dream, 1, 2 }, { ESS.gnether, 1, 2 }, SHARD.lrad },
    { 55, 175, { DUST.dream, 2, 5 }, { ESS.leternal, 1, 2 }, SHARD.sbril },
    { 60, 200, { DUST.illusion, 1, 2 }, { ESS.geternal, 1, 2 }, SHARD.lbril },
    { 65, 225, { DUST.illusion, 2, 5 }, { ESS.geternal, 2, 3 }, SHARD.lbril },
}
-- blues: { up to ilvl, skill, shard }
local BLUE = {
    { 25, 1, SHARD.sglim }, { 30, 50, SHARD.lglim }, { 35, 75, SHARD.sglow }, { 40, 100, SHARD.lglow },
    { 45, 125, SHARD.srad }, { 50, 150, SHARD.lrad }, { 55, 175, SHARD.sbril }, { 70, 200, SHARD.lbril },
}

-- what it breaks into: { { itemID, chance, average count }, ... } and the skill it needs; nil if it doesn't
function E.Outcome(itemID)
    -- weapons and armor only - told without asking the server (GetItemInfoInstant)
    -- (Update 85.6) crafted gear is known from Wolf's own data (FT.SRC_GEAR: quality x 1000 + item level, negative
    -- for a weapon) - a blue you've never seen, like Mender's Leather Shoes, has a value without the game's cache
    local quality, ilvl, classID
    local g = FT.SRC_GEAR and FT.SRC_GEAR[itemID]
    if g then
        classID = g < 0 and 2 or 4
        g = math.abs(g)
        quality, ilvl = math.floor(g / 1000), g % 1000
    else
        classID = select(6, FT.GetItemInfoInstant(itemID))
        if classID ~= 2 and classID ~= 4 then return nil end
        -- quality and item level need the full info: only for items the game already has (asking the server for
        -- thousands of items at once floods it and stutters the game)
        if C_Item and C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then return nil end
        quality, ilvl = select(3, FT.GetItemInfo(itemID))
    end
    if not (quality and ilvl) then return nil end
    -- (89.8) past the tables' last item level (Forever's new gear): the top row, as in Classic
    if quality == 2 then
        for i, b in ipairs(GREEN) do
            if ilvl <= b[1] or i == #GREEN then
                local weapon = classID == 2
                -- weapons give more essence, armor more dust (Classic: 75/20/5 flipped to 20/75/5)
                local pd, pe = weapon and 0.20 or 0.75, weapon and 0.75 or 0.20
                if not b[5] then pd, pe = weapon and 0.20 or 0.80, weapon and 0.80 or 0.20 end
                local out = {
                    { b[3][1], pd, (b[3][2] + b[3][3]) / 2 },
                    { b[4][1], pe, (b[4][2] + b[4][3]) / 2 },
                }
                if b[5] then out[3] = { b[5], 0.05, 1 } end
                return out, b[2]
            end
        end
    elseif quality == 3 then
        for i, b in ipairs(BLUE) do
            if ilvl <= b[1] or i == #BLUE then
                if b[3] == SHARD.lbril and ilvl >= 56 then return { { b[3], 0.995, 1 }, { NEXUS, 0.005, 1 } }, b[2] end
                return { { b[3], 1, 1 } }, b[2]
            end
        end
    elseif quality == 4 and ilvl >= 56 then
        return { { NEXUS, 1, ilvl <= 60 and 1 or 1.5 } }, ilvl <= 60 and 225 or 300
    end
    return nil
end

-- what disenchanting one is worth, its materials sold at the auction house after the cut, and the skill it needs
-- (nil: can't be disenchanted, or its likely materials have no price)
local valueCache, matCache = {}, {}
-- (89.8) and when new prices come in (a value worked out before the hourly prices were read stayed "none" all session)
for _, ev in ipairs({ "FT_SCAN_DONE", "FT_PRICES_CHANGED", "FT_HOUSE_CHANGED" }) do
    FT.On(ev, function() wipe(valueCache); wipe(matCache) end)
end

-- a material's price to count on: today's, or its average when that is lower (a spike doesn't last), and its
-- 30-day low (the worst case); nil when it hardly sells (seen a day: under one a day) - it can't be counted on
local function MatPrice(id)
    local c = matCache[id]
    if c == nil then
        c = false
        -- the light numbers (the market row's last days, the sale rate), not the whole stats: a Best use can value
        -- a hundred crafts at once
        local p = FT.Price(id)
        local row = FT.Market.Row(id)
        local spark = row and row.spark
        local lo = p
        if p and spark and #spark >= 3 then
            local days = {}
            for i = 1, #spark - 1 do days[#days + 1] = spark[i] end -- the last one may be today's
            table.sort(days)
            p = math.min(p, days[math.ceil(#days / 2)])
            lo = math.min(p, days[1])
        end
        -- the price feed's sale rate (quick; the full one reads your scans' history and is slow the first time)
        local sales = FT.Feed and FT.Feed.Rate and FT.Feed.Rate(id)
        if p and not (sales and sales.hours >= 24 and sales.perDay < 1) then c = { p = p, lo = lo or p } end
        matCache[id] = c
    end
    if not c then return nil end
    return c.p, c.lo
end

function E.Value(itemID)
    local c = valueCache[itemID]
    if c == nil then
        c = false
        local out, skill = E.Outcome(itemID)
        if out then
            local total, low, known = 0, 0, 0
            for _, o in ipairs(out) do
                local p, lo = MatPrice(o[1])
                if p then
                    total = total + p * (1 - FT.Cut()) * o[2] * o[3]
                    low = low + lo * (1 - FT.Cut()) * o[2] * o[3]
                    known = known + o[2]
                end
            end
            if known >= 0.9 then c = { v = total, low = low, skill = skill } end
        end
        -- an item the game hasn't loaded yet isn't remembered as "can't"
        local cached = not (C_Item and C_Item.IsItemDataCachedByID) or C_Item.IsItemDataCachedByID(itemID)
        if c or cached then valueCache[itemID] = c end
    end
    if not c then return nil end
    return c.v, c.skill, c.low
end

-- the best enchanting skill among your characters on this side (seen when each logs in), nil: no enchanter
function E.Skill()
    local best
    for _, c in pairs(FT.db.chars or {}) do
        if FT.SameSide(c.side) and type(c.enchanting) == "number" then best = math.max(best or 0, c.enchanting) end
    end
    return best
end

-- this character's professions and their skill, read from the skill list (enchanting for disenchanting)
local PROF_SET = { Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Leatherworking = true,
    Tailoring = true, Cooking = true, ["First Aid"] = true, Mining = true, Herbalism = true, Skinning = true, Fishing = true,
    Jewelcrafting = true, Inscription = true }
local function ReadSkill()
    local c = FT.charKey and FT.db.chars[FT.charKey]
    if not (c and GetNumSkillLines and GetSkillLineInfo) then return end
    local profs = {}
    local collapsed = false
    for i = 1, GetNumSkillLines() do
        local name, isHeader, isExpanded, rank = GetSkillLineInfo(i)
        if isHeader and not isExpanded then collapsed = true end
        local key = not isHeader and FT.ProfKey(name)
        if key and PROF_SET[key] and type(rank) == "number" then
            profs[key] = rank
            if key == "Enchanting" then c.enchanting = rank end
        end
    end
    -- (82.1) a collapsed header (Secondary Skills, on the Skills tab) hides its lines from the game's list: what
    -- was read before stays (an alt's First Aid vanished, and Level it up couldn't find its skill)
    if collapsed and type(c.profs) == "table" then
        for key, rank in pairs(c.profs) do if profs[key] == nil then profs[key] = rank end end
    end
    -- (Update 73.1) the skill list read (it always has weapons and languages): no profession at all is an answer
    -- too - kept as {} so Spots leaves the profession loops out (Dane's Gollum showed every mining loop)
    if next(profs) or GetNumSkillLines() > 0 then c.profs = profs end
end

-- (82.1) a profession's skill as its own window says it (opened, it's read: First Aid under a collapsed header too)
function C.NoteSkill(name, rank)
    local c = FT.charKey and FT.db and FT.db.chars and FT.db.chars[FT.charKey]
    local key = name and FT.ProfKey(name)
    if not (c and key and PROF_SET[key] and type(rank) == "number" and rank > 0) then return end
    c.profs = type(c.profs) == "table" and c.profs or {}
    if c.profs[key] ~= rank then
        c.profs[key] = rank
        if key == "Enchanting" then c.enchanting = rank end
        FT.Debounce("profSkill", 1, function() FT.Fire("FT_RECIPES_CHANGED") end)
    end
end

-- "Jay: Mining 300, Engineering 285 · Bankalt: Enchanting 300" (nil: none seen yet)
function C.CraftersText()
    local parts = {}
    for _, c in pairs(FT.db.chars or {}) do
        if FT.SameSide(c.side) and type(c.profs) == "table" then
            local list = {}
            for p, rank in pairs(c.profs) do list[#list + 1] = { p, rank } end
            table.sort(list, function(a, b) return a[2] > b[2] end)
            local bits = {}
            for _, x in ipairs(list) do bits[#bits + 1] = L[x[1]] .. " " .. x[2] end
            if #bits > 0 then parts[#parts + 1] = (c.name or "?") .. ": " .. table.concat(bits, ", ") end
        end
    end
    if #parts == 0 then return nil end
    table.sort(parts)
    return table.concat(parts, "  ·  ")
end
FT.On("FT_READY", function() C_Timer.After(3, ReadSkill) end)
FT.On("SKILL_LINES_CHANGED", function() FT.Debounce("enchSkill", 2, ReadSkill) end)
-- (Update 77) read at login too: Level it up started at 1 until the skill list happened to change
FT.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(3, ReadSkill) end)

-- Buy it to disenchant: armor and weapons listed under what they break into, for your enchanter's skill.
-- Shaped like FT.Deals' entries (kind "DE") so Make gold lists them with the rest.
-- Worked out a little each frame (thousands of items), kept a minute: the list there is returned meanwhile (empty
-- the first time), and FT_DEALS_READY says when the new one is done.
local dealsCache, dealsAt, dealsJob
FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end dealsAt = nil end)
function E.Deals()
    if dealsCache and dealsAt and GetTime() - dealsAt < 60 then return dealsCache end
    if dealsJob then return dealsCache or {} end
    local skill = E.Skill()
    if not skill then return {} end
    local out = {}
    local minProfit = FT.S.dealMin or 0
    local rows = FT.Market.Rows() or {}
    dealsJob = FT.Job("de-deals", #rows, function(k)
        local r = rows[k]
        local v, need, low = E.Value(r.id)
        if v and need and need <= skill and r.price and r.price > 0 and not r.gone then
            local profit = v - r.price
            -- a fifth over what it costs at the materials' prices to count on: the odds are Classic's, and a
            -- disenchant can roll low
            if profit > math.max(minProfit, r.price * 0.2) then
                out[#out + 1] = { id = r.id, kind = "DE", unit = r.price, target = math.floor(v), perUnit = profit,
                    qty = 1, cost = r.price, profit = profit, t = r.t or time(), noBook = true,
                    worst = math.max(0, math.floor(r.price - (low or 0))) }
            end
        end
    end, function()
        table.sort(out, function(a, b) return a.profit > b.profit end)
        dealsCache, dealsAt, dealsJob = out, GetTime(), nil
        FT.Fire("FT_DEALS_READY")
    end, 2)
    return dealsCache or {}
end

---------------------------------------------------------------------------
-- (Update 75) Enchanting for everyone: the materials themselves (dust, essences, shards) - who wants them and what
-- each costs bought outright or made by disenchanting what's listed now (an investor buys, an enchanter or a
-- guildie's enchanter disenchants)
---------------------------------------------------------------------------
E.MATS = { DUST.strange, DUST.soul, DUST.vision, DUST.dream, DUST.illusion,
    ESS.lmagic, ESS.gmagic, ESS.lastral, ESS.gastral, ESS.lmystic, ESS.gmystic, ESS.lnether, ESS.gnether, ESS.leternal, ESS.geternal,
    SHARD.sglim, SHARD.lglim, SHARD.sglow, SHARD.lglow, SHARD.srad, SHARD.lrad, SHARD.sbril, SHARD.lbril, NEXUS }
local IS_MAT = {}
for _, id in ipairs(E.MATS) do IS_MAT[id] = true end
function E.IsMat(id) return IS_MAT[id] == true end

-- the enchants raiders and PvPers buy most (Classic's; WoW Forever's own come from the recipes as they're seen)
local POPULAR = {
    ["Enchant Weapon - Crusader"] = "raid", ["Enchant Weapon - Healing Power"] = "raid", ["Enchant Weapon - Spell Power"] = "raid",
    ["Enchant Weapon - Lifestealing"] = "PvP", ["Enchant Weapon - Fiery Weapon"] = "PvP", ["Enchant 2H Weapon - Agility"] = "PvP",
    ["Enchant Weapon - Agility"] = "raid", ["Enchant Weapon - Mighty Intellect"] = "raid", ["Enchant Weapon - Superior Striking"] = "raid",
    ["Enchant Chest - Greater Stats"] = "raid", ["Enchant Chest - Major Health"] = "PvP", ["Enchant Chest - Major Mana"] = "raid",
    ["Enchant Bracer - Superior Stamina"] = "PvP", ["Enchant Bracer - Healing"] = "raid", ["Enchant Bracer - Superior Strength"] = "raid",
    ["Enchant Bracer - Greater Intellect"] = "raid", ["Enchant Gloves - Greater Agility"] = "raid", ["Enchant Gloves - Greater Strength"] = "raid",
    ["Enchant Gloves - Riding Skill"] = "PvP", ["Enchant Boots - Minor Speed"] = "PvP", ["Enchant Boots - Greater Agility"] = "raid",
    ["Enchant Boots - Greater Stamina"] = "PvP", ["Enchant Cloak - Greater Resistance"] = "raid", ["Enchant Cloak - Superior Defense"] = "raid",
    ["Enchant Shield - Greater Stamina"] = "PvP",
}

E.POPULAR = POPULAR

-- who wants it: { raid = "Crusader", pvp = "Lifestealing", level = "150-200" } (the first popular enchant of each,
-- and the skill range the leveling route burns it in); nil when nothing's known
local wantCache = {}
function E.Wants(id)
    local w = wantCache[id]
    if w ~= nil then return w or nil end
    w = {}
    -- (85.3) the enchantments themselves (FT.ENCHANT_DB): enchants make no item, so they were never in UsedIn
    local names = {}
    for _, d in pairs(FT.ENCHANT_DB or {}) do
        for k = 2, #d - 1, 2 do if d[k] == id then names[#names + 1] = { name = d[1] } end end
    end
    table.sort(names, function(a, b) return a.name < b.name end)
    for _, r in ipairs(C.UsedIn(id) or {}) do names[#names + 1] = r end
    for _, r in ipairs(names) do
        local tag = POPULAR[r.name or ""]
        local short = (r.name or ""):gsub("^Enchant [^-]+ %- ", "")
        if tag == "raid" and not w.raid then w.raid = short elseif tag == "PvP" and not w.pvp then w.pvp = short end
        if not w.any then w.any = short end
    end
    local route = FT.LEVEL_ROUTES and FT.LEVEL_ROUTES.Enchanting
    local lo, hi
    for _, step in ipairs(route and route.main or {}) do
        local mats = step[9] or {}
        for k = 1, #mats, 2 do
            if mats[k] == id then lo = math.min(lo or step[1], step[1]); hi = math.max(hi or step[2], step[2]) end
        end
    end
    if lo then w.level = lo .. "-" .. hi end
    if not next(w) then w = false end
    wantCache[id] = w
    return w or nil
end

-- what disenchanting listed gear gives each material: { [mat] = { { id, price, per (mats of it from one), net (its
-- price less what the rest of it brings, per mat of this), skill, quality }, ... cheapest first } } - worked out a
-- little each frame (every listed piece), kept a minute; FT_ENCHANT_READY when a new one is done
local srcCache, srcAt, srcJob
FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end srcAt = nil end)
function E.Sources()
    if srcCache and srcAt and GetTime() - srcAt < 60 then return srcCache end
    if srcJob then return srcCache or {} end
    local out = {}
    local rows = FT.Market.Rows() or {}
    local cut = 1 - FT.Cut()
    srcJob = FT.Job("de-sources", #rows, function(k)
        local r = rows[k]
        if not (r.price and r.price > 0) or r.gone then return end
        local res, skill = E.Outcome(r.id)
        if not res then return end
        local _, _, quality = FT.GetItemInfo(r.id)
        -- what the whole piece brings, for "the rest of it"
        local worth = 0
        for _, o in ipairs(res) do
            local p = MatPrice(o[1])
            if p then worth = worth + p * cut * o[2] * o[3] end
        end
        for _, o in ipairs(res) do
            local per = o[2] * o[3]
            if per >= 0.2 then
                local p = MatPrice(o[1])
                local rest = worth - (p and p * cut * per or 0)
                local net = math.max(0, r.price - rest) / per
                local list = out[o[1]]
                if not list then list = {}; out[o[1]] = list end
                list[#list + 1] = { id = r.id, price = r.price, per = per, net = net, skill = skill, quality = quality }
            end
        end
    end, function()
        for _, list in pairs(out) do table.sort(list, function(a, b) return a.net < b.net end) end
        srcCache, srcAt, srcJob = out, GetTime(), nil
        FT.Fire("FT_ENCHANT_READY")
    end, 2)
    return srcCache or {}
end
function E.Busy() return srcJob ~= nil end

---------------------------------------------------------------------------
-- Level it up (v0.50): the cheapest way to skill up this character's professions - each recipe it knows that
-- still gives a point (its colour when you last opened the profession window: orange always, yellow most times,
-- green now and then), what one craft costs you once what it makes is sold, and so what a point costs.
---------------------------------------------------------------------------
local CHANCE = { optimal = 1, medium = 0.75, easy = 0.25 }
C.SKILL_CHANCE = CHANCE

-- rows { r, e, diff, chance, net (a craft's cost less what it brings), perPoint, rank } for prof ("all": every
-- profession), the cheapest point first; nil when the profession window was never opened on this character
function C.LevelUp(prof)
    local mine = FT.charKey and FT.db.recipes and FT.db.recipes[FT.charKey]
    if type(mine) ~= "table" then return nil end
    local c = FT.db.chars[FT.charKey] or {}
    local byKey = {}
    for _, r in ipairs(C.List()) do byKey[r.key] = r end
    local out, any = {}, false
    for pname, data in pairs(mine) do
        local key = FT.ProfKey(pname)
        if (prof == nil or prof == "all" or key == prof) and type(data) == "table" then
            for _, x in ipairs(data.list or {}) do
                if x.diff then any = true end
                local chance = CHANCE[x.diff or ""]
                local r = chance and x.output and byKey[x.output .. ":" .. tostring(x.name)]
                if r then
                    local e = C.Eval(r)
                    if e.complete and e.cost then
                        -- what it makes: sold (or to a vendor), it pays part of the way
                        local back = e.revenue or 0
                        local net = e.cost - back
                        out[#out + 1] = { r = r, e = e, diff = x.diff, chance = chance, net = net, perPoint = net / chance,
                            rank = type(c.profs) == "table" and c.profs[key] or nil, prof = key }
                    end
                end
            end
        end
    end
    if not any and #out == 0 then return nil end
    table.sort(out, function(a, b)
        if a.perPoint ~= b.perPoint then return a.perPoint < b.perPoint end
        return a.r.key < b.r.key
    end)
    return out
end

---------------------------------------------------------------------------
-- Recipes worth learning (v0.50): recipes none of your characters know, for professions they have, that make
-- a profit and sell - and where to get each one (a trainer, a vendor, a drop, Merchant's Favor), what it costs on
-- the auction house, and how many crafts pay it back.
---------------------------------------------------------------------------
function C.WorthLearning(prof)
    local profs = FT.Me and FT.Me.Profs() or {}
    local out = {}
    for _, r in ipairs(C.AllRecipes()) do
        if next(r.knownBy) == nil and profs[r.prof] and (prof == nil or prof == "all" or r.prof == prof) then
            local e = C.Eval(r)
            local rate = e.stats and e.stats.sales
            local perDay = rate and (rate.hours or 0) >= 12 and rate.perDay or 0
            if e.complete and e.profit and e.profit > 0 and perDay >= 1 then
                local src = C.RecipeSource(r) or {}
                local cost = src.ah and src.ah.price or nil
                local x = { r = r, e = e, perDay = perDay, src = src, cost = cost,
                    payback = cost and math.max(1, math.ceil(cost / e.profit)) or nil,
                    -- (a recipe that takes a hundred crafts to pay back is a long way off)
                    score = e.profit * math.min(perDay, 10) / (1 + (cost and cost / (e.profit * 20) or 0)) }
                out[#out + 1] = x
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    while #out > 60 do table.remove(out) end
    return out
end

-- how to get a recipe, in a few words
function C.LearnText(x)
    local src = x.src or {}
    if src.trainer then return L["a trainer"] end
    local bits = {}
    if src.line then bits[#bits + 1] = src.line
    elseif src.vendor then bits[#bits + 1] = string.format(L["%s (vendor)  ·  %s"], src.vendor.n or "?", src.vendor.z or "?") end
    if src.ah then bits[#bits + 1] = string.format(L["AH %s"], FT.Money(src.ah.price, "short")) end
    if #bits == 0 then return FT.C("dim", L["not in Wolf's sources yet"]) end
    return table.concat(bits, "  ·  ")
end
