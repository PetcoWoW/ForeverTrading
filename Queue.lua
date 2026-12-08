-- Wolf: Production (the craft queue until Update 80) - recipes and how many crafts of each, and what to buy for
-- them: every material together, less what all your characters hold (bags, bank, mail) and what your crew shares,
-- each at its cheapest (the auction house walked up its order book for the whole amount, a vendor, or crafting it
-- yourself), with what the crafts bring and how long they take to sell (FT.Sales). Per recipe: how many you can make
-- from what you hold and what runs out first, what each brings after the cut and the listing, what crafting adds
-- over selling the materials raw, and the batch the market takes in three days. Kept per server and side.
local ADDON, FT = ...

local Q = {}
FT.Queue = Q

-- (Update 80) what you hold of an item: all your characters (FT.Port), and your crew's share (FT.Crew)
local function Have(id)
    local n = FT.Port and FT.Port.Count(id) or 0
    if FT.Crew and FT.Crew.Count then n = n + FT.Crew.Count(id) end
    return n
end
Q.Have = Have

local function Store()
    local side = FT.Side()
    side.queue = side.queue or {}
    return side.queue
end

local function Said() FT.Debounce("queueChanged", 0.1, function() FT.Fire("FT_QUEUE_CHANGED") end) end

local MOST = 9999 -- crafts of one recipe

-- how many crafts of a recipe are queued (0: none)
function Q.Count(key)
    return key and Store()[key] or 0
end

function Q.Set(key, crafts)
    if not key then return end
    local queue = Store()
    crafts = math.floor(crafts or 0)
    -- (Update 81) Wolf Beta: Production a recipe at a time (the full Wolf makes as many as you like)
    if FT.LITE and crafts > 0 then
        for other in pairs(queue) do
            if other ~= key then queue[other] = nil end
        end
    end
    queue[key] = crafts > 0 and math.min(crafts, MOST) or nil
    Said()
end

function Q.Add(key, crafts)
    Q.Set(key, Q.Count(key) + (crafts or 1))
end

function Q.Clear()
    wipe(Store())
    Said()
end

-- how many recipes are queued
function Q.Size()
    local n = 0
    for _ in pairs(Store()) do n = n + 1 end
    return n
end

-- Materials, gathered: each once (as the first recipe needing it prices it: its unit, source, via), with how many
-- in all; then what you hold, what's left to buy and its cost (at the auction house up the order book for the
-- whole amount - a few cheap lots aren't the price of all -, else at its unit; nil: no price).
local function Need(list, index, parts, crafts)
    for _, part in ipairs(parts or {}) do
        local m = index[part.itemID]
        if not m then
            m = { id = part.itemID, need = 0, unit = part.unit, source = part.source, via = part.via }
            index[part.itemID] = m
            list[#list + 1] = m
        end
        m.need = m.need + crafts * (part.qty or 1)
    end
end

local function ToBuy(list)
    for _, m in ipairs(list) do
        m.have = Have(m.id)
        m.buy = math.max(0, m.need - m.have)
        if m.buy == 0 then
            m.cost = 0
        elseif m.unit then
            m.cost = (m.source == "ah" and FT.Hist.CostToBuy(m.id, m.buy)) or m.unit * m.buy
        end
    end
    -- what's to buy first, the dearest first
    table.sort(list, function(a, b)
        local aBuys, bBuys = a.buy > 0, b.buy > 0
        if aBuys ~= bBuys then return aBuys end
        return (a.cost or 0) > (b.cost or 0)
    end)
    return list
end

-- What the queue takes and brings:
--   rows   { r, e, crafts, makes, and the card's (Q.Card) } - the most profit first
--   mats   { id, need, have, buy, unit, source, via, cost (nil: no price) } - what's to buy first, the dearest first
--   totals { buy (the materials to buy), revenue, profit, withYours, crafts, missing (materials with no price) }
function Q.Plan()
    local rows, mats, index = {}, {}, {}
    local totals = { buy = 0, revenue = 0, profit = 0, crafts = 0, missing = 0 }
    for key, crafts in pairs(Store()) do
        local r = FT.Craft.Find(key)
        if r then
            local e = FT.Craft.Eval(r)
            local row = { r = r, e = e, crafts = crafts, makes = crafts * r.outputQty }
            row.profit = e.profit and crafts * e.profit or nil
            row.revenue = e.revenue and crafts * e.revenue or nil
            Q.Card(row)
            rows[#rows + 1] = row
            totals.crafts = totals.crafts + crafts
            totals.revenue = totals.revenue + (row.revenue or 0)
            totals.profit = totals.profit + (row.profit or 0)
            totals.withYours = (totals.withYours or 0) + (row.withYours or 0)
            Need(mats, index, e.parts, crafts)
        end
    end
    for _, m in ipairs(ToBuy(mats)) do
        if m.cost then
            totals.buy = totals.buy + m.cost
        elseif m.buy > 0 then
            totals.missing = totals.missing + 1
        end
    end
    local function Profit(row) return row.profit or -math.huge end
    table.sort(rows, function(a, b) return Profit(a) > Profit(b) end)
    return rows, mats, totals
end

-- (89.6, Jay: "the materials aren't resetting when changing recipes") one recipe's materials for its batch, as the
-- plan's: what the recipe picked in Mass craft needs (a plan's row { r, e, crafts }, or a recipe to add)
function Q.MatsFor(row)
    local mats = {}
    if row and row.e then Need(mats, {}, row.e.parts, row.crafts or 1) end
    return ToBuy(mats)
end

-- (Update 80.2) the gold to buy `n` of a material: up the listings at the auction house, else at its unit price
local function CostOf(part, n)
    if n <= 0 then return 0 end
    local c = part.source == "ah" and FT.Hist.CostToBuy(part.itemID, n) or nil
    return c or (part.unit and part.unit * n) or nil
end

-- (Update 80) one recipe's production card, onto its row:
--   canMake (from what you hold), scarce (the material that runs out first), cash (what you'd buy for one craft),
--   net (what one craft brings after the cut and the listing), raw (its materials sold as they are, after the cut),
--   adds (net - raw: what crafting adds), perDay (what sells a day), batch (what sells in three days)
local SELLER_SHARE = 0.2
local DAYS = 3
function Q.Card(row)
    local r, e = row.r, row.e
    local canMake, scarce, cash, raw = math.huge, nil, 0, 0
    local mine = math.huge -- (without the crew's share)
    local keep = 1 - FT.Cut()
    for _, part in ipairs(e.parts or {}) do
        local q = part.qty or 1
        local n = math.floor(Have(part.itemID) / q)
        if n < canMake then canMake, scarce = n, part.itemID end
        local own = FT.Port and FT.Port.Count(part.itemID) or 0
        mine = math.min(mine, math.floor(own / q))
        if Have(part.itemID) < q * row.crafts and part.unit then cash = cash + part.unit * q end
        local price = FT.Price(part.itemID) or part.unit
        if price and part.source ~= "vendor" then raw = raw + price * q * keep end
    end
    if canMake == math.huge then canMake = 0 end
    if mine == math.huge then mine = 0 end
    row.canMake, row.scarce, row.cash, row.canMine = canMake, scarce, cash, mine
    -- (Update 80) the crew's part: their materials in the batch, at market value (what goes back to them first)
    if FT.Crew and canMake > mine then
        local theirs = 0
        local n = math.min(row.crafts, canMake)
        for _, part in ipairs(e.parts or {}) do
            local q = (part.qty or 1) * n
            local own = FT.Port and FT.Port.Count(part.itemID) or 0
            local fromCrew = math.max(0, math.min(q - own, FT.Crew.Count(part.itemID)))
            local price = FT.Price(part.itemID) or part.unit or 0
            theirs = theirs + fromCrew * price
        end
        row.crewMats = theirs
    end
    -- one craft after the cut and the listing's deposit: the Calculator's sale of the whole batch (its cut, deposit,
    -- what's listed under it and how long the lot takes to sell), shared out per craft
    local sale = FT.Calc and FT.Calc.Sell and FT.Calc.Sell(r.output, math.max(1, row.makes), nil, 24)
    row.sale = sale
    if sale and sale.take then
        row.net = (sale.take - (sale.deposit or 0)) / math.max(1, row.crafts)
    else
        row.net = e.revenue
    end
    row.raw = raw
    row.adds = row.net and (row.net - raw) or nil
    local sales = e.stats and e.stats.sales
    row.perDay = sales and sales.perDay or nil
    -- (80.2: one seller's share, as the time to sell is)
    row.batch = row.perDay and math.max(1, math.floor(row.perDay * SELLER_SHARE * DAYS / math.max(r.outputQty, 1))) or nil
    -- (Update 80.2) one set of numbers, the Calculator's sale everywhere: what the batch brings (after the cut and the
    -- listing), and its profit two ways - buying every material at today's prices, and with what you hold (only the
    -- missing part bought: what you hold counts as free)
    row.revenue = row.net and row.net * row.crafts or nil
    row.costEach = e.complete and e.cost or nil
    row.profitEach = row.net and row.costEach and (row.net - row.costEach) or nil
    row.profit = row.profitEach and row.profitEach * row.crafts or nil
    local buy, priced = 0, true
    for _, part in ipairs(e.parts or {}) do
        local short = math.max(0, (part.qty or 1) * row.crafts - Have(part.itemID))
        local c = CostOf(part, short)
        if c then buy = buy + c else priced = false end
    end
    row.buyBatch = priced and buy or nil
    row.withYours = row.revenue and row.buyBatch and (row.revenue - row.buyBatch) or nil
    -- how long the batch takes to sell: what's listed under yours, then yours, at one seller's share of what sells a
    -- day (a fifth, as the Buy list sizes things: others post and undercut too)
    if row.perDay and row.perDay > 0 then
        row.days = ((sale and sale.ahead or 0) + row.makes) / (row.perDay * SELLER_SHARE)
    end
end

-- a recipe gone (Mastercraft forgot it, a character dropped the profession): out of the queue
FT.On("FT_RECIPES_CHANGED", function()
    C_Timer.After(1, function()
        if not FT.db then return end
        local gone = false
        local moved = {}
        for key, n in pairs(Store()) do
            local r = FT.Craft.Find(key)
            if not r then
                Store()[key] = nil
                gone = true
            elseif r.key ~= key then
                -- (Update 87) learned since it was added: kept under the known recipe
                moved[#moved + 1] = { key, r.key, n }
            end
        end
        for _, m in ipairs(moved) do
            Store()[m[1]] = nil
            Store()[m[2]] = (Store()[m[2]] or 0) + m[3]
            gone = true
        end
        if gone then Said() end
    end)
end)
