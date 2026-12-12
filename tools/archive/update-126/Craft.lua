-- Wolf: what your recipes cost and bring in. Written for Wolf (Dec 2026, the standalone rewrite).
-- The recipes are your characters' (read from their profession windows, and from Mastercraft for every character
-- it knows); the materials are priced the cheapest way you can get them.
local ADDON, FT = ...
local L = FT.L

local C = {}
FT.Craft = C

---------------------------------------------------------------------------
-- Your recipes: one per item made and name, with who knows it
---------------------------------------------------------------------------
local known      -- the recipes, in the order first seen
local makers     -- item made -> the recipes making it

-- An evaluation is kept until the prices, the recipes or the settings change: one set per auction house (an item
-- window may look at the other house for a moment, and coming back shouldn't price everything again).
local judged, judgedAt, judgedBy = {}, nil, {}
local function ForgetJudged() wipe(judged) end
local function HouseJudged()
    local house = FT.houseKey or "?"
    if house == judgedAt then return end
    if judgedAt then judgedBy[judgedAt] = judged end
    judged, judgedAt = judgedBy[house] or {}, house
end
local function ForgetRecipes()
    known, makers = nil, nil
    ForgetJudged()
end
FT.On("FT_RECIPES_CHANGED", ForgetRecipes)
FT.On("FT_SOURCES_CHANGED", ForgetRecipes)
FT.On("FT_HOUSE_CHANGED", HouseJudged)
FT.On("FT_HOUSE_USE", HouseJudged)
for _, event in ipairs({ "FT_PRICES_CHANGED", "FT_LIVE_UPDATED", "FT_SETTINGS_CHANGED" }) do FT.On(event, ForgetJudged) end
FT.On("FT_SCAN_DONE", function(mode) if mode ~= "mine" then ForgetJudged() end end)

local function Gather()
    local byKey, names = {}, nil
    known, makers = {}, {}
    -- What a recipe makes. The classic "craft" window (poisons) doesn't always say, and Mastercraft reads it without
    -- one: then the item of the recipe's own name ("Deadly Poison" makes Deadly Poison). Enchantments make no item.
    local function Makes(seen)
        if seen.output or type(seen.name) ~= "string" then return seen.output end
        names = names or FT.NameIndex()
        return names[seen.name]
    end
    local function Take(profession, seen, who)
        if type(seen) ~= "table" or type(seen.reagents) ~= "table" or not seen.reagents[1] then return end
        local item = Makes(seen)
        if type(item) ~= "number" then return end
        local key = item .. ":" .. tostring(seen.name)
        local r = byKey[key]
        if r then
            -- (a full list of materials over one read short)
            if r.incomplete and not seen.incomplete then r.reagents, r.incomplete = seen.reagents, nil end
        else
            local makes = seen.outputQty
            r = { key = key, name = seen.name, icon = seen.icon, prof = FT.ProfKey(profession), output = item,
                outputQty = (type(makes) == "number" and makes > 0) and makes or 1, reagents = seen.reagents,
                incomplete = seen.incomplete, knownBy = {} }
            byKey[key] = r
            known[#known + 1] = r
            makers[item] = makers[item] or {}
            table.insert(makers[item], r)
        end
        -- the game's own id of the recipe (the profession window opens it by that), the first one seen
        local gameID = seen.id or seen.recipeID or seen.spellID
        if not r.id and type(gameID) == "number" then r.id = gameID end
        if who then r.knownBy[who] = true end
    end
    for guid, professions in pairs(FT.db.recipes) do
        local char = FT.db.chars[guid]
        if char and type(professions) == "table" and FT.SameSide(char.side) then
            for profession, book in pairs(professions) do
                if type(book) == "table" then
                    for _, seen in ipairs(book.list or {}) do Take(profession, seen, char.name) end
                end
            end
        end
    end
end

function C.List()
    if not known then Gather() end
    return known
end

function C.ByOutput(itemID)
    return C.List() and makers[itemID]
end

-- every item your recipes make or use
function C.EachItem(fn)
    for _, r in ipairs(C.List()) do
        fn(r.output)
        for _, part in ipairs(r.reagents) do
            if part.itemID then fn(part.itemID) end
        end
    end
end

-- the professions there are, sorted
function C.Professions()
    local out, has = {}, {}
    for _, r in ipairs(C.List()) do
        if not has[r.prof] then has[r.prof], out[#out + 1] = true, r.prof end
    end
    table.sort(out)
    return out
end

function C.KnownByText(r)
    local who = {}
    for name in pairs(r.knownBy) do who[#who + 1] = name end
    table.sort(who)
    return table.concat(who, ", ")
end

---------------------------------------------------------------------------
-- What a material costs: the cheapest way to get it
---------------------------------------------------------------------------
local Materials

-- The auction house's price apiece for `qty`: up the order book when the book is as fresh as the price (a few
-- cheap lots aren't the price of all you need), else the lowest price.
local function AtTheHouse(itemID, qty)
    local price, at = FT.Price(itemID)
    if not price or not (qty and qty > 1) then return price end
    local book = FT.Hist.Book(itemID)
    local fresh = book and book.levels and book.levels[1] and book.source ~= "mastercraft"
        and (book.t or 0) >= (at or 0) - 600
    local total = fresh and FT.Hist.CostToBuy(itemID, qty)
    return total and total / qty or price
end

local function VendorWord(how) return how == "estimate" and "vendor~" or "vendor" end

-- Apiece, how ("ah", "vendor", "vendor~" when the vendor's price is a guess, "craft") and the recipe when crafted.
-- depth: how far down a chain of crafts (two at most); visiting: the recipes on the way (none twice).
local function Cheapest(itemID, depth, visiting, qty)
    -- (89.10, Jay: "it's putting all the white vendor stuff in the auction house to buy") what a vendor sells comes
    -- from the vendor, always: its price, else the auction house's as a guess; never "ah" (no list buys it there)
    if FT.VendorOnly(itemID) then
        local paid, how = FT.VendorBuy(itemID)
        if paid then return paid, VendorWord(how) end
        local guess = AtTheHouse(itemID, qty)
        if guess then return guess, "vendor~" end
    end
    local best, how, recipe
    local function Offer(price, way, r)
        if price and (not best or price < best) then best, how, recipe = price, way, r end
    end
    Offer(AtTheHouse(itemID, qty), "ah")
    local paid, guessed = FT.VendorBuy(itemID)
    Offer(paid, VendorWord(guessed))
    -- (Update 73) what the Black Market sells at a fixed price (Black Lotus, Arcane Crystal) is never dearer
    Offer(FT.PriceCap and FT.PriceCap(itemID), "vendor")
    if FT.S.cheapestWay and depth < 2 then
        for _, r in ipairs(makers[itemID] or {}) do
            if not visiting[r.key] then
                visiting[r.key] = true
                local total, whole = Materials(r, depth + 1, visiting)
                visiting[r.key] = nil
                if whole and total then Offer(total / r.outputQty, "craft", r) end
            end
        end
    end
    return best, how, recipe
end

-- One craft's materials: their total, whether every one has a price (and the recipe's list is whole), each
-- material's line, and the first with no price.
Materials = function(r, depth, visiting)
    local total, whole, lines, missing = 0, not r.incomplete, {}, nil
    for _, part in ipairs(r.reagents) do
        local qty = part.qty or 1
        local unit, how, via = Cheapest(part.itemID, depth, visiting, qty)
        lines[#lines + 1] = { itemID = part.itemID, qty = qty, unit = unit, source = how, via = via, total = unit and unit * qty }
        if unit then
            total = total + unit * qty
        else
            whole, missing = false, missing or part.itemID
        end
    end
    return total, whole, lines, missing
end

-- (Update 77) for how many too: Level it up asks for 40 at once, and 40 cost more than the cheapest one
function C.UnitCost(itemID, qty)
    C.List()
    return Cheapest(itemID, 0, {}, qty)
end

-- (v0.66) what a sale leaves after the auction house's cut: always (a profit before it isn't one)
local function Cut() return 1 - FT.Cut() end

---------------------------------------------------------------------------
-- One recipe evaluated:
--   cost, complete, parts, missing; sellUnit (the fair price, not one blown up by a buyout), rawUnit, spike;
--   revenue and via ("ah" or "vendor", whichever brings more), vendorRevenue, depositLoss; profit, margin, roi;
--   and its words: liquidity, risks, signal, strength, reason, sell, sellStrength, sellReason
---------------------------------------------------------------------------
local function Pct(x) return math.floor((x or 0) * 100 + 0.5) end

-- the signal and its reason, in order of what matters first
local function Verdict(e)
    if not e.complete then
        return "NODATA", 0, string.format(L["No price for %s"], e.missing and FT.Item(e.missing) or L["a material"])
    elseif not e.revenue then
        return "NODATA", 0, L["No price for the crafted item"]
    elseif e.profit <= 0 then
        return "AVOID", 3, string.format(L["Loses %s per craft"], FT.Money(-e.profit, "short"))
    elseif e.profit < FT.S.minProfit or (e.margin or 0) * 100 < FT.S.minMargin then
        return "WATCH", 1, string.format(L["Small profit: %s (%d%%)"], FT.Money(e.profit, "short"), Pct(e.margin))
    elseif e.via == "ah" and e.risks[1] then
        -- falling fast, fallen since the last check, flooded, more sellers, rarely listed, falling for a week: by
        -- the time yours is listed the price may be lower still, or it may not sell
        return "RISKY", 2, table.concat(e.risks, "; ")
    end
    return "CRAFT", (e.margin or 0) >= 0.3 and 3 or 2, string.format(L["Profit %s (%d%%)"], FT.Money(e.profit, "short"), Pct(e.margin))
end

-- (89, the performance pass) the words are worked out the first time one is read: wording every recipe priced made
-- them all for the few ever shown (the biggest churn at login)
local function Word(e)
    e.liquidity = FT.An.Liquidity(e.stats)
    e.risks = FT.An.Risks(e.stats, e.liquidity)
    e.signal, e.strength, e.reason = Verdict(e)
    if e.spike and e.reason then
        local counted = FT.C("accent", string.format(L["buyout? counted at %s"], FT.Money(e.sellUnit, "short")))
        e.reason = e.reason .. "  ||  " .. counted
    end
    e.sell, e.sellStrength, e.sellReason = FT.An.SellSignal(e.stats)
end
local WORDED = {}
for _, k in ipairs({ "liquidity", "risks", "signal", "strength", "reason", "sell", "sellStrength", "sellReason" }) do WORDED[k] = true end
local Wordy = { __index = function(e, k)
    if not WORDED[k] or rawget(e, "worded") then return nil end
    rawset(e, "worded", true)
    Word(e)
    return rawget(e, k)
end }

-- (Update 74, the rulebook 7) a slow seller comes back unsold and loses its deposit each time: about 15% of what a
-- vendor pays, a listing, for each time it'll likely be listed again (three at most)
local function DepositsLost(itemID, vendorPays, qty)
    local rate = FT.Sales and FT.Sales.Rate(itemID)
    local perDay = rate and rate.perDay
    if not (perDay and perDay < 1 and vendorPays and vendorPays > 0) then return nil end
    local again = math.min(3, math.max(0, math.ceil(1 / math.max(perDay, 0.05)) - 1))
    return math.floor(vendorPays * qty * 0.15 * again)
end

function C.Eval(r)
    if judged[r.key] then return judged[r.key] end
    C.List()
    local e = {}
    e.cost, e.complete, e.parts, e.missing = Materials(r, 0, { [r.key] = true })
    local stats = FT.An.Stats(r.output)
    e.stats, e.rawUnit, e.spike = stats, stats.price, stats.spike
    e.sellUnit = stats.sale or stats.price
    local made = r.outputQty
    local atHouse = e.sellUnit and e.sellUnit * made * Cut()
    local vendorPays = FT.VendorSell(r.output)
    e.vendorRevenue = vendorPays and vendorPays * made
    if atHouse and (not e.vendorRevenue or atHouse >= e.vendorRevenue) then
        e.revenue, e.via = atHouse, "ah"
    elseif e.vendorRevenue then
        e.revenue, e.via = e.vendorRevenue, "vendor"
    end
    if e.via == "ah" then
        e.depositLoss = DepositsLost(r.output, vendorPays, made)
        if e.depositLoss then e.revenue = e.revenue - e.depositLoss end
    end
    if e.complete and e.revenue then
        e.profit = e.revenue - e.cost
        if e.revenue > 0 then e.margin = e.profit / e.revenue end
        if e.cost > 0 then e.roi = e.profit / e.cost end
    end
    setmetatable(e, Wordy)
    judged[r.key] = e
    return e
end

-- of the recipes making an item (several characters, ranks), the one that brings the most
function C.Best(itemID)
    local best, most
    for _, r in ipairs(C.ByOutput(itemID) or {}) do
        local profit = C.Eval(r).profit or -math.huge
        if not best or profit > most then best, most = r, profit end
    end
    return best
end

-- (Update 69) "you craft it" on a row (Market, PvP, Raids): which of yours makes it and what one craft leaves after
-- the cut; nil when none of yours does. Kept for one build of the market (the lists ask on every scroll).
local marks, marksOf = {}, nil
function C.Mark(itemID)
    local rows = FT.Market.Rows()
    if rows ~= marksOf then marks, marksOf = {}, rows end
    local m = itemID and marks[itemID]
    if not m then
        m = { C.MarkNow(itemID) }
        if itemID then marks[itemID] = m end
    end
    return m[1], m[2], m[3]
end

function C.MarkNow(itemID)
    local r = itemID and C.Best(itemID)
    if not (r and next(r.knownBy or {})) then return nil end
    local e = C.Eval(r)
    if not (e.complete and e.profit) then
        return FT.C("accent", string.format(L["you craft it (%s)"], C.KnownByText(r))), r
    end
    local each = e.profit / math.max(r.outputQty or 1, 1)
    local word = each > 0 and "you craft it: +%s each" or "you craft it: no profit now"
    return FT.C(each > 0 and "up" or "dim", string.format(L[word], FT.Money(math.floor(math.abs(each) + 0.5), "short"))), r, each
end

-- the materials bought at the auction house (or with no price yet): what the live searches follow
function C.MarketMaterials(r)
    local out = {}
    for _, line in ipairs(C.Eval(r).parts or {}) do
        local id = line.itemID
        local bought = line.source == "ah" or not line.unit
        if id and id ~= r.output and bought and not FT.VendorOnly(id) then out[#out + 1] = id end
    end
    return out
end

-- Where a recipe comes from (v0.43): { items = { the recipe's items }, trainer = true (no recipe item: a trainer),
-- vendor = { n = merchant, z = zone, p = price, l = limited, by = who saw it }, line/how (v0.50: Merchant's Favor,
-- a vendor, a drop, a quest), ah = { id, price, listed } (the cheapest listed now, else the last price seen,
-- listed = 0) }; nil when the recipe data doesn't say
function C.RecipeSource(r)
    if not (r and type(r.name) == "string" and FT.RECIPE_ITEMS) then return nil end
    local items = FT.RECIPE_ITEMS[r.name:lower()]
    if not (items and items[1]) then return { items = {}, trainer = true } end
    local out = { items = items }
    local vendors = FT.db and FT.db.recipeVendors
    for _, id in ipairs(items) do
        out.vendor = out.vendor or (vendors and vendors[id]) or nil
        if not out.line and FT.Where then out.line, out.how = FT.Where.RecipeLine(id) end
        local stats = FT.An and FT.An.Stats(id)
        if stats and stats.price then
            local listed, held = stats.listed or 0, out.ah
            local better = not held or (listed > 0 and (held.listed == 0 or stats.price < held.price))
            if better then out.ah = { id = id, price = stats.price, listed = listed } end
        end
    end
    return out
end

function C.Find(key)
    for _, r in ipairs(C.List()) do
        if r.key == key then return r end
    end
    -- (Update 80) a recipe none of yours knows: "db:<the game's id>" (Production plans for a partner too)
    if type(key) ~= "string" or key:sub(1, 3) ~= "db:" then return nil end
    -- (Update 87, Jay: "none of yours knows it" on a potion he knows) one added before Wolf read the profession
    -- window was the game's list's; once one of yours knows it, it's yours (the same item: of the same name first)
    local game = FT.RECIPE_DB and FT.RECIPE_DB[tonumber(key:sub(4)) or 0]
    if game then
        local sameItem
        for _, r in ipairs(C.List()) do
            if r.output == game[2] then
                if r.name == game[4] then return r end
                sameItem = sameItem or r
            end
        end
        if sameItem then return sameItem end
    end
    for _, r in ipairs(C.AllRecipes()) do
        if r.key == key then return r end
    end
    return nil
end

---------------------------------------------------------------------------
-- The margin's history: what one craft cost and brought in, day by day ({ t, day, revenue, cost, profit }, oldest
-- first). A day with no price takes the last within three days before; today is today's evaluation; what comes
-- from a vendor or a craft of yours doesn't move with the auction house.
---------------------------------------------------------------------------
local function Days(itemID, days)
    local byDay = {}
    for _, d in ipairs(FT.Hist.Daily(itemID, days)) do byDay[d.day] = d.c end
    local function On(day)
        for back = 0, 3 do
            local price = byDay[day - back]
            if price then return price end
        end
        return nil
    end
    return On
end

function C.History(r, days)
    days = days or 30
    local now, today = C.Eval(r), FT.Day()
    local made = Days(r.output, days + 3)
    local priced = {}
    for i, part in ipairs(r.reagents) do
        local line, onDay = now.parts[i], Days(part.itemID, days + 3)
        local fixed = line and line.source and line.source ~= "ah" and line.unit
        priced[i] = function(day) return fixed or onDay(day) end
    end
    local out = {}
    for day = today - days + 1, today do
        local price = (day == today and now.sellUnit) or made(day)
        local cost = price and 0
        for i, part in ipairs(r.reagents) do
            if not cost then break end
            local unit = priced[i](day)
            if day == today and now.parts[i] and now.parts[i].unit then unit = now.parts[i].unit end
            cost = unit and cost + unit * (part.qty or 1)
        end
        if cost then
            local revenue = price * r.outputQty * Cut()
            out[#out + 1] = { t = FT.DayStart(day), day = day, revenue = revenue, cost = cost, profit = revenue - cost }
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
    [186] = "Mining", [197] = "Tailoring", [202] = "Engineering", [333] = "Enchanting", [755] = "Jewelcrafting",
}
C.PROF_NAMES = PROF_NAMES

-- (Update 122, the memory) Wolf's one recipe index: Craft, the brain (Extra/Logic5) and Futures each built their
-- own (about 6 MB between them on a full price file); now all three read these
local byReagent -- [materialID] = { recipe, ... } (recipes shaped like C.List()'s)
local allRecipes -- every recipe once: the ones your characters know, then the rest of WoW Forever's
local recipeFor -- [itemID] = the recipe that makes it: one your characters know if any, else the game's

local function BuildUses()
    byReagent = {}
    allRecipes = {}
    recipeFor = {}
    local outputs = {} -- output:name of the known ones, so a recipe in both lists counts once (the known one)
    local function Index(r)
        local seen = {}
        allRecipes[#allRecipes + 1] = r
        if not recipeFor[r.output] then recipeFor[r.output] = r end
        for _, rg in ipairs(r.reagents) do
            if rg.itemID and not seen[rg.itemID] then
                seen[rg.itemID] = true
                byReagent[rg.itemID] = byReagent[rg.itemID] or {}
                table.insert(byReagent[rg.itemID], r)
            end
        end
    end
    -- (Update 119, the lag) output -> name -> true: a joined "output:name" key for 2,300 recipes was 2,300 strings to sweep
    local function Has(o, n) local t = outputs[o]; return t ~= nil and t[tostring(n)] == true end
    for _, r in ipairs(C.List()) do
        outputs[r.output] = outputs[r.output] or {}
        outputs[r.output][tostring(r.name)] = true
        Index(r)
    end
    for id, d in pairs(FT.RECIPE_DB or {}) do
        local prof, output, qty, name = d[1], d[2], d[3], d[4]
        -- (v0.50: a recipe whose items aren't in Forever - Season of Discovery leftovers - is no recipe at all)
        local dead = FT.Where and FT.Where.Dead(id)
        if not dead and not Has(output, name) then
            local reagents = {}
            for k = 5, #d - 1, 2 do reagents[#reagents + 1] = { itemID = d[k], qty = d[k + 1] } end
            Index({ key = "db:" .. id, id = id, name = name, prof = PROF_NAMES[prof] or "?", output = output,
                outputQty = qty > 0 and qty or 1, reagents = reagents, knownBy = {} })
        end
    end
end
FT.On("FT_RECIPES_CHANGED", function() byReagent = nil; allRecipes = nil; recipeFor = nil end)

-- true when some recipe (yours or the game's) makes it
function C.ByOutputAll(id)
    if not recipeFor then BuildUses() end
    return id ~= nil and recipeFor[id] ~= nil
end

-- the recipe that makes an item: one of yours if a character knows it, else the game's (nil: none)
function C.RecipeFor(id)
    if not recipeFor then BuildUses() end
    return id and recipeFor[id] or nil
end

-- how many of a material one craft of a recipe takes (0: none)
function C.QtyIn(r, itemID)
    for _, rg in ipairs(r.reagents) do if rg.itemID == itemID then return rg.qty or 1 end end
    return 0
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
                        out[#out + 1] = { who = c.name or "?", name = name, recipe = r, profit = e.profit, days = C.CooldownDays(r) or 1, at = at }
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
-- (Update 112) a recipe learned (or forgotten) changes what you can make: worked out again, not at the next prices
FT.On("FT_RECIPES_CHANGED", function() profitList = nil end)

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
        local v, skill
        if FT.Enchant then v, skill = FT.Enchant.Value(r.output) end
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

-- what it breaks into by the table: { { itemID, chance, average count }, ... }, the skill it needs, and the table's row
-- (95.12: what your own disenchants of that row teach is kept per row); nil if it doesn't
local function TableOutcome(itemID)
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
                return out, b[2], "g" .. i .. (weapon and "w" or "a")
            end
        end
    elseif quality == 3 then
        for i, b in ipairs(BLUE) do
            if ilvl <= b[1] or i == #BLUE then
                if b[3] == SHARD.lbril and ilvl >= 56 then return { { b[3], 0.995, 1 }, { NEXUS, 0.005, 1 } }, b[2], "b" .. i end
                return { { b[3], 1, 1 } }, b[2], "b" .. i
            end
        end
    elseif quality == 4 and ilvl >= 56 then
        return { { NEXUS, 1, ilvl <= 60 and 1 or 1.5 } }, ilvl <= 60 and 225 or 300, ilvl <= 60 and "e1" or "e2"
    end
    return nil
end

---------------------------------------------------------------------------
-- (95.12, from Goonberg Terminal) Disenchant odds learned from your own disenchants. The table above is Classic's
-- (nobody has published Forever's); every disenchant you do is written down by its table row - which materials came
-- out, how many - and blended in: the table counts as PRIOR disenchants, so after 20 of your own from a row the odds
-- are half yours, after 100 mostly yours. Amounts the same way (the table counts as QTY_PRIOR results). Saved
-- account-wide (FT.db.deLearn): { [row] = { n = disenchants, m = { [material] = { h = times, q = how many } } } }.
---------------------------------------------------------------------------
local PRIOR, QTY_PRIOR = 20, 10
local DE_SPELL = 13262
local MATS = {}
for _, t in ipairs({ DUST, ESS, SHARD }) do for _, id in pairs(t) do MATS[id] = true end end
MATS[NEXUS] = true

local function Learned(row)
    local db = FT.db and FT.db.deLearn
    return db and row and db[row] or nil
end

function E.Outcome(itemID)
    local out, skill, row = TableOutcome(itemID)
    if not out then return nil end
    local l = Learned(row)
    if not (l and (l.n or 0) > 0) then return out, skill, row, 0 end
    local blended, done = {}, {}
    for _, o in ipairs(out) do
        local m = l.m[o[1]] or { h = 0, q = 0 }
        done[o[1]] = true
        blended[#blended + 1] = { o[1], (o[2] * PRIOR + m.h) / (PRIOR + l.n), (o[3] * QTY_PRIOR + m.q) / (QTY_PRIOR + m.h) }
    end
    -- a material the table doesn't have for this row, but your disenchants gave
    for id, m in pairs(l.m) do
        if not done[id] and m.h > 0 then blended[#blended + 1] = { id, m.h / (PRIOR + l.n), m.q / m.h } end
    end
    return blended, skill, row, l.n
end

-- how many of your own disenchants back an item's odds (0: the table alone)
function E.LearnedCount(itemID)
    local _, _, _, n = E.Outcome(itemID)
    return n or 0
end

-- one disenchant: the item, and what came out ({ [material] = how many })
function E.Learn(itemID, got)
    local _, _, row = TableOutcome(itemID)
    if not (row and FT.db) then return end
    FT.db.deLearn = FT.db.deLearn or {}
    local l = FT.db.deLearn[row] or { n = 0, m = {} }
    l.n = l.n + 1
    for id, q in pairs(got) do
        local m = l.m[id] or { h = 0, q = 0 }
        m.h, m.q = m.h + 1, m.q + q
        l.m[id] = m
    end
    FT.db.deLearn[row] = l
    FT.Fire("FT_PRICES_CHANGED") -- (the values are worked out again)
end

-- Watching: Disenchant names its target as it's sent (the item's name: the one in your bags by that name), and what
-- the loot lines bring in the next seconds is what it gave
local pending
local function BagItemNamed(name)
    if not (name and C_Container and C_Container.GetContainerNumSlots) then return nil end
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local id = info and info.itemID
            if id and FT.Name(id) == name then return id end
        end
    end
    return nil
end
FT.On("UNIT_SPELLCAST_SENT", function(unit, target, _, spellID)
    if unit ~= "player" or spellID ~= DE_SPELL then return end
    local id = BagItemNamed(target)
    pending = id and { id = id, t = GetTime(), got = {}, done = false } or nil
end)
FT.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit ~= "player" or spellID ~= DE_SPELL or not pending then return end
    local p = pending
    p.cast = GetTime()
    C_Timer.After(10, function()
        if pending == p and next(p.got) then E.Learn(p.id, p.got) end
        if pending == p then pending = nil end
    end)
end)
FT.On("UNIT_SPELLCAST_FAILED", function(unit, _, spellID) if unit == "player" and spellID == DE_SPELL then pending = nil end end)
FT.On("UNIT_SPELLCAST_INTERRUPTED", function(unit, _, spellID) if unit == "player" and spellID == DE_SPELL then pending = nil end end)
FT.On("CHAT_MSG_LOOT", function(msg)
    local p = pending
    if not (p and p.cast and GetTime() - p.cast <= 10 and type(msg) == "string") then return end
    -- your own loot only (the game's "You receive loot" line), a disenchanting material
    if LOOT_ITEM_SELF and not msg:find((LOOT_ITEM_SELF:gsub("%%s.*$", "")), 1, true) then return end
    local id = tonumber(msg:match("|Hitem:(%d+)"))
    if not (id and MATS[id]) then return end
    local q = tonumber(msg:match("x(%d+)%.?$")) or 1
    p.got[id] = (p.got[id] or 0) + q
end)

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
