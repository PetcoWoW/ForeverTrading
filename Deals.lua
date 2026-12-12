-- Wolf: good deals - what to buy at the auction house now, for a profit.
--  * To a vendor: listed under what a vendor pays for it. Bought and sold to the vendor, the profit is sure (no
--    cut, no waiting).
--  * To resell: listed far under its fair price on a steady market (listed most days, not flooded, no crowd of new
--    sellers, the cheap lots a small part of what's listed). Bought and listed again at the fair price - or just
--    under the next lot up - after the auction house's cut (FT.Cut).
-- With an order book as fresh as the price, a deal counts every cheap lot (your own left out); without one, only the
-- cheapest lot is sure. Every item with a price is looked at, a little each frame; again when prices change and the
-- page is open. A vendor's price is known only for items the game has loaded: the others are asked for quietly (a
-- new game or computer has seen hardly any), and the deals are looked for again as they come.
-- (Buying at one house to sell at the other - Blackwater's prices came too late to act on - is off since v0.28;
-- its code and its list are gone.)
local ADDON, FT = ...

local D = {}
FT.Deals = D

local FULL_EVERY = 600 -- every item again at least this often (prices age); in between only the changed ones
local LOAD_BATCH, LOAD_EVERY, LOAD_REBUILD = 40, 0.5, 15 -- vendor prices asked for: how many at a time, how often,
                                                         -- and how often the deals follow while they come

local deals = {}
local builtAt, building = nil, false
local again = false   -- asked for while looking: once more after
local dirty = true    -- prices changed since the last look
local fullAt, builtDay, fullNext = nil, nil, false
-- What each item counted in the last look (the totals go on item by item): 1 has a price, 2 has days of history,
-- 4 an error, 8 a deal under the minimum profit (16: two)
local counted = {}
-- the last look, for the page to say why it found nothing (and /wolf debug): { items, newest, history, small,
-- errors, firstError }
local info
local asked = {}      -- items whose vendor price was asked for this session
local loadQueue, loadAt, loader = {}, 1, nil

-- the settings: how far under its fair price a resale must be, the least profit shown
local function Thresholds()
    return (FT.S.dealBelow or 30) / 100, FT.S.dealMin or 0
end

-- our own auctions, not ours to buy: item -> unit price (rounded up) -> how many
local function OwnedMap()
    return FT.Owned and FT.Owned.Map and FT.Owned.Map() or {}
end

-- the cheapest one is likely ours (no order book to tell)
local function OursAt(mine, p) return mine and mine[math.ceil(p)] end

local FreshBook = function(id, t) return FT.FreshBook(id, t) end

-- The lots of a book under `limit` each, ours left out: how many to take (cap at most), what they cost, the
-- first price at or over the limit, and how many there were in all
local function TakeLots(book, limit, mine, cap)
    local qty, cost, cheap = 0, 0, 0
    for _, level in ipairs(book.levels) do
        local price, listed = level[1], level[2]
        if price >= limit then return qty, cost, price, cheap end
        local theirs = listed - (mine and mine[price] or 0)
        if theirs > 0 then
            cheap = cheap + theirs
            local take = math.min(theirs, cap - qty)
            if take > 0 then qty, cost = qty + take, cost + take * price end
        end
    end
    return qty, cost, nil, cheap
end

-- bought here, sold to a vendor
local function ToVendor(id, p, t, mine)
    local v = FT.SellPriceKnown(id)
    if not v or v <= p then return nil end
    local d = { id = id, kind = "VENDOR", unit = p, target = v, t = t, perUnit = v - p, worst = 0 }
    local book = FreshBook(id, t)
    if not book then
        if OursAt(mine, p) then return nil end
        d.qty, d.cost, d.profit, d.noBook = 1, p, v - p, true
        return d
    end
    local qty, cost = TakeLots(book, v, mine, math.huge)
    if qty <= 0 then return nil end
    d.qty, d.cost, d.profit = qty, cost, v * qty - cost
    return d
end

-- the days' closes reselling needs to see: 2, fewer while the market has been watched for fewer days (on its first,
-- none: the fair price of the hours seen decides, in the full stats)
local function NeedCloses()
    return math.min(2, math.max(0, FT.Hist.WatchedDays(14) - 1))
end

-- a quick look before the full stats: the price far under the middle close of the last days (today's, the last of
-- the spark, left out)
local function LooksCheap(id, p, below)
    local row = FT.Market.Row(id)
    local spark = row and row.spark
    local need = NeedCloses()
    if not spark or #spark < need + 1 then return false end
    if need == 0 and #spark < 2 then return true end
    local closes = { unpack(spark, 1, #spark - 1) }
    table.sort(closes)
    local middle = closes[math.ceil(#closes / 2)]
    return middle ~= nil and p <= middle * (1 - below * 0.6)
end

-- What the broker checks before a resale is shown (a new player may buy on its word):
--  * it really sells - seen a day or more, 2+ a day: a cheap price nobody pays is no deal;
--  * the price to sell at is its real one - the lower of its fair price and its last days' average (a spike doesn't
--    count) - and the cheap lots are well under it after the cut;
--  * the market isn't pushed up, dumped, flooded or crowded with new sellers;
--  * flipping it worked before, replayed on its price history (its own, else its kind's) - not shown when it mostly
--    didn't;
--  * no more than sells in RESELL_DAYS days; what you'd get back should it not sell (the worst case) is said.
local RESELL_DAYS = 2
local MIN_PER_DAY = 2
local OWN_FLIP_MIN, KIND_FLIP_MIN = 0.6, 0.5 -- the share of the replayed flips that must have worked

-- what's left should it not sell: what a vendor pays, or its 30-day low after the cut - the more of the two
local function Floor(id, s, cut)
    local lowNet = s and s.lo30 and s.lo30 * (1 - cut) or 0
    return math.max(FT.SellPriceKnown(id) or 0, lowNet)
end

-- the reasons a market isn't one to resell on (nil: none)
local function Unsteady(s)
    local liq = FT.An.Liquidity(s)
    if liq ~= "high" and liq ~= "medium" then return true end
    -- (Update 74, the rulebook) a dump on a market that sells is the flip; more supply for weeks is not
    if s.flood or s.crowd or s.slow or s.pumped or s.sinking then return true end
    local sales = s.sales
    if not sales or sales.hours < 24 or sales.perDay < MIN_PER_DAY then return true end
    -- (Update 74) what the item's page says to wait on (it keeps sliding, more supply, slow stock) isn't a deal here
    if FT.An.BuySignal(s) == "WATCH" then return true end
    return false, liq
end

-- bought cheap, listed again near the fair price
local function ToResell(id, p, t, mine, below)
    local s = FT.An.Stats(id)
    local fair = s.fair
    if fair and s.avg and s.avg > 0 and s.avg < fair then fair = s.avg end
    if not fair or fair <= 0 or p > fair * (1 - below) then return nil end
    local unsteady, liq = Unsteady(s)
    if unsteady then return nil end
    local ok, n, own = FT.An.FlipRecord(s.behavior)
    if ok and ok / n < (own and OWN_FLIP_MIN or KIND_FLIP_MIN) then return nil end
    local cut = FT.Cut()
    local cap = math.max(1, math.floor(s.sales.perDay * RESELL_DAYS + 0.5))
    local d = { id = id, kind = "RESELL", unit = p, t = t, fair = fair, liquidity = liq, sales = s.sales, cap = cap,
        record = ok and { ok, n, own } or nil }
    local book = FreshBook(id, t)
    if book then
        local qty, cost, above, cheap = TakeLots(book, math.floor(fair * (1 - below)) + 1, mine, cap)
        if qty <= 0 then return nil end
        -- most of what's listed is down there: the market itself is lower now, no bargain
        local listed = s.listed or book.qty
        if listed and listed > 0 and qty > listed * 0.5 then return nil end
        -- listed again at the fair price, or just under the next lot up when that's lower
        local resale = above and math.min(fair, above - 1) or fair
        d.target, d.qty, d.cost, d.cheap = resale, qty, cost, cheap
        d.profit = resale * (1 - cut) * qty - cost
    else
        if OursAt(mine, p) then return nil end
        d.target, d.qty, d.cost, d.noBook = fair, 1, p, true
        d.profit = fair * (1 - cut) - p
    end
    d.perUnit = d.target * (1 - cut) - p
    if d.profit <= 0 then return nil end
    d.worst = math.max(0, d.cost - Floor(id, s, cut) * d.qty)
    return d
end

-- an item's deal (to a vendor, or to resell); look: what it counts, for the totals
local function Judge(id, mine, below, look)
    local p, t, _, _, gone = FT.Price(id)
    if not (p and t) or gone then return nil end
    -- (Update 73) not what a vendor sells, unless it's cheaper here and really selling
    if FT.VendorSkip(id, p) then return nil end
    if look then
        look.items = look.items + 1
        if not look.newest or t > look.newest then look.newest = t end
        if not asked[id] and FT.SellPriceKnown(id) == nil and not FT.ItemCached(id) then
            look.unknown[#look.unknown + 1] = { id, p }
        end
        local row = FT.Market.Row(id)
        if row and row.spark and #row.spark >= NeedCloses() + 1 then look.history = look.history + 1 end
    end
    local vendor = ToVendor(id, p, t, mine[id])
    local resell = LooksCheap(id, p, below) and ToResell(id, p, t, mine[id], below) or nil
    -- both: the sure one, unless reselling brings far more
    if vendor and resell and resell.profit <= vendor.profit * 1.5 then return vendor end
    return resell or vendor
end

-- The vendor prices the last look didn't know: asked for, the cheapest items first. The deals follow now and then
-- while they come, and once more at the end (any item may have its vendor price by then: every item again).
local function LoadVendorPrices(list)
    if loader or #list == 0 then return end
    table.sort(list, function(a, b) return a[2] < b[2] end)
    loadQueue, loadAt = list, 1
    local followedAt = GetTime()
    loader = FT.Ticker(LOAD_EVERY, function()
        local to = math.min(loadAt + LOAD_BATCH - 1, #loadQueue)
        for k = loadAt, to do
            local id = loadQueue[k][1]
            asked[id] = true
            FT.RequestItem(id)
        end
        loadAt = to + 1
        local done = loadAt > #loadQueue
        if done then
            loader:Cancel()
            loader, loadQueue = nil, {}
        end
        if not done and GetTime() - followedAt < LOAD_REBUILD then return end
        followedAt = GetTime()
        fullNext = true
        D.Changed()
    end)
end

-- an item's code added to the totals (sign 1) or taken out of them (-1)
local function Tally(look, code, sign)
    look.items = look.items + sign * (code % 2)
    look.history = look.history + sign * (math.floor(code / 2) % 2)
    look.errors = look.errors + sign * (math.floor(code / 4) % 2)
    look.small = look.small + sign * math.floor(code / 8)
end

-- one item looked at: its deal into `out`, what it counts into `look`, the vendor prices to ask for into `unknown`
local scratch = {} -- what Judge counts for one item (one table, used again and again)
local function Look(id, mine, below, minProfit, look, out, unknown)
    scratch.items, scratch.history, scratch.newest, scratch.unknown = 0, 0, nil, unknown
    local fine, d = pcall(Judge, id, mine, below, scratch)
    local code
    if fine then
        code = scratch.items + 2 * scratch.history
        if scratch.newest and (not look.newest or scratch.newest > look.newest) then look.newest = scratch.newest end
        if d and d.profit >= minProfit then
            out[#out + 1] = d
        elseif d then
            code = code + 8
        end
    else
        code = 4
        look.firstError = look.firstError or tostring(d)
    end
    if counted[id] then Tally(look, counted[id], -1) end
    counted[id] = code ~= 0 and code or nil
    Tally(look, code, 1)
end

local function ByProfit(a, b) return a.profit > b.profit end

local function Finished(out, unknown)
    table.sort(out, ByProfit)
    deals, builtAt, building = out, time(), false
    LoadVendorPrices(unknown)
    FT.Fire("FT_DEALS_READY")
    if not again then return end
    again = false
    C_Timer.After(1, D.Build)
end

-- every item. (The list of ids is kept between looks: a fresh 7,000-item list every time is garbage for the game
-- to sweep up.)
local allIDs = {}
local function BuildAll()
    building, dirty = true, false
    FT.Hist.TakeChanged("deals") -- every item is looked at: what changed so far is in it
    -- an error here must not leave the page "looking" for ever
    local ok, ids, mine = pcall(function()
        local n = 0
        FT.Hist.EachItem(function(id) n = n + 1; allIDs[n] = id end)
        for k = #allIDs, n + 1, -1 do allIDs[k] = nil end
        return allIDs, OwnedMap()
    end)
    if not ok then
        building = false
        FT.Error(ids)
        return
    end
    local below, minProfit = Thresholds()
    local look = { items = 0, history = 0, small = 0, errors = 0 }
    local out, unknown = {}, {}
    local today = FT.Day()
    counted = {}
    -- half the usual share of a frame, unless the page is waiting for it
    local waiting = D.watching and D.watching() and not builtAt
    D.job = FT.Job("deals", #ids, function(k) Look(ids[k], mine, below, minProfit, look, out, unknown) end, function()
        info, fullAt, builtDay = look, time(), today
        D.job = nil
        Finished(out, unknown)
    end, (not waiting) and 2 or nil)
end

-- only the items whose prices changed (or your auctions of them): the rest stay as they were
local function BuildChanged(set)
    building, dirty = true, false
    local ids = {}
    for id in pairs(set) do ids[#ids + 1] = id end
    local mine = OwnedMap()
    local below, minProfit = Thresholds()
    local out, unknown = {}, {}
    for _, d in ipairs(deals) do
        if not set[d.id] then out[#out + 1] = d end
    end
    local look = info -- the totals go on from the last look
    FT.Job("deals+", #ids, function(k) Look(ids[k], mine, below, minProfit, look, out, unknown) end, function()
        Finished(out, unknown)
    end)
end

-- while looking through every item: how far, 0-1 (nil: not looking)
function D.Progress()
    if not (building and D.job and D.job.Progress) then return nil end
    local done, n = D.job.Progress()
    return n > 0 and done / n or nil
end

function D.Build()
    if building then
        again = true
        return
    end
    if not FT.db then return end
    local stale = not (builtAt and info) or builtDay ~= FT.Day() or time() - (fullAt or 0) > FULL_EVERY
    if fullNext or stale then
        fullNext = false
        return BuildAll()
    end
    local set, n, all = FT.Hist.TakeChanged("deals")
    if all then return BuildAll() end
    dirty = false
    if n > 0 then BuildChanged(set) end
end

-- the deals (best first), when they were looked for, still looking
function D.List() return deals, builtAt, building end

-- the last look: { items, newest, history, small, errors, firstError } (nil before the first)
function D.Info() return info end

-- how many vendor prices are still to be asked for
function D.Loading()
    if not loader then return 0 end
    return math.max(0, #loadQueue - loadAt + 1)
end

-- looked for again when the page wants them and something changed (or never yet)
function D.Ensure()
    if dirty or not builtAt then D.Build() end
end

-- the page showing the deals follows new prices
function D.Changed()
    dirty = true
    if D.watching and D.watching() then FT.Debounce("dealsBuild", 3, D.Build) end
end

-- one item again (a live price at the auction house): its deal changes in place, nothing else is looked at
function D.Update(id)
    if not (id and builtAt) or building then return end
    local below, minProfit = Thresholds()
    local ok, d = pcall(Judge, id, OwnedMap(), below)
    local had = false
    for i = #deals, 1, -1 do
        if deals[i].id == id then
            table.remove(deals, i)
            had = true
        end
    end
    local added = ok and d and d.profit >= minProfit
    if added then
        deals[#deals + 1] = d
        table.sort(deals, ByProfit)
    elseif not had then
        return
    end
    FT.Fire("FT_DEALS_READY")
end

-- Ready before the Money page is opened: looked for a minute after login (never in a fight), the disenchant deals
-- with them and Craft for profit a little later (each list on its own); after that, only what changed when the
-- page is open
FT.On("FT_READY", function()
    -- (the carry list of v0.27 and before: what's left of it goes from the saved data)
    FT.Side().carry = nil
    local function Fighting() return InCombatLockdown and InCombatLockdown() end
    local function Go()
        if Fighting() then return C_Timer.After(30, Go) end
        if not builtAt and not building then D.Build() end
        if FT.Enchant and FT.Enchant.Deals then FT.Enchant.Deals() end
        C_Timer.After(20, function()
            if not Fighting() and FT.Craft and FT.Craft.ProfitCrafts then FT.Craft.ProfitCrafts() end
        end)
    end
    C_Timer.After(60, Go)
end)

FT.On("FT_MARKET_READY", D.Changed)
FT.On("FT_SCAN_DONE", D.Changed)
-- your auctions changed: the items they're of (and were of) again
local ownedBefore = {}
FT.On("FT_OWNED_CHANGED", function()
    local now = OwnedMap()
    for id in pairs(now) do FT.Hist.MarkChanged("deals", id) end
    for id in pairs(ownedBefore) do FT.Hist.MarkChanged("deals", id) end
    ownedBefore = now
    D.Changed()
end)
FT.On("FT_SETTINGS_CHANGED", function()
    fullNext = true
    D.Changed()
end)
-- the other auction house: its own deals (vendor prices are the same everywhere)
FT.On("FT_HOUSE_CHANGED", function()
    deals, builtAt, info, counted = {}, nil, nil, {}
    D.Changed()
    FT.Fire("FT_DEALS_READY")
end)
FT.On("FT_LIVE_UPDATED", function(id) D.Update(id) end)
