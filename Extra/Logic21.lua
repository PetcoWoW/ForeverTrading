-- (89.5: stripped to the loop that has to work - buy, collect from the mail, post, repost, sold - with deals from
-- the gap to the next seller; the older notes below describe 89's first take, kept where they still hold)
-- Wolf: Flip (Update 89, Jay: "a Wolf meets TSM collaboration where we simplify the hell out of just that singular
-- setting... someone wants to sit there, they can pull the Wolf tab out: a TSM terminal, but the Wolf version").
-- The auction house tab is one thing now: a flipping terminal. Its one setting is how much of your gold flipping may
-- tie up (25, 50 or 100%); everything else is baked in from the TSM study (tools/study/flip.md):
--   * buy under a sliding share of the usual price: half its usual up to 10s, 70% at 1g, 80% at 10g, 85% from 50g,
--     a straight line between, never past what leaves a tenth after the house's cut (the sniper strings' shape)
--   * demand decides how many: only what one seller moves in about three days, at least one sale a day; and only
--     items with price history (never one that's sinking or pushed up)
--   * no single item over a fifth of the gold flipping may use; at least 15% over the price after the cut
--   * posting and reposting are the Sell and Your auctions engines Wolf has: match the lowest, never under what you
--     paid after the cut, repost only when the fee pays for itself (UI/Snipe.lua)
-- The sniper (95.5): rebuilt on the loop the working snipers run - Snipe on, the house read again and again, a hit
-- the moment a row is at or under its most to pay (below: F.Cap, F.Row, the loop).
local _, FT = ...
if FT.LITE then return end
local L = FT.L

local F = {}
FT.Flip = F

F.SHARES = { 25, 50, 100 }
F.ITEM_SHARE = 0.2       -- one item: a fifth of the gold flipping may use at most
F.MIN_GAIN = 2000        -- 20s after the cut: under it, not worth the click and the bag slot
F.MIN_EDGE = 0.15        -- at least 15% over the price after the cut
F.DAYS = 3               -- what one seller moves in about three days
F.SELLER_SHARE = 0.3     -- (one seller's share of a day's sales)
F.MAX_DEALS = 12

function F.Share() return tonumber(FT.S and FT.S.flipShare) or 50 end
function F.SetShare(v)
    FT.S.flipShare = tonumber(v) or 50
    -- (the deals sized again for it; the old ones show until then)
    F.Build()
    FT.Fire("FT_FLIP_CHANGED")
end

-- the gold flipping may use: a share of the gold on you (Update 109: above your floor)
function F.Budget()
    local gold = FT.Spendable()
    return math.floor(gold * F.Share() / 100)
end

-- the buy-under curve (the 85.6 TSM study): a cheap item needs a deep cut, a dear one a small one
local CURVE = { { 1000, 0.50 }, { 10000, 0.70 }, { 100000, 0.80 }, { 500000, 0.85 } }
function F.Under(usual)
    local share = CURVE[#CURVE][2]
    if usual <= CURVE[1][1] then
        share = CURVE[1][2]
    else
        for i = 2, #CURVE do
            local a, b = CURVE[i - 1], CURVE[i]
            if usual <= b[1] then
                share = a[2] + (b[2] - a[2]) * (usual - a[1]) / (b[1] - a[1])
                break
            end
        end
    end
    return math.min(share, (1 - FT.Cut()) * 0.9)
end

---------------------------------------------------------------------------
-- (95.5, Jay: "we're not really approaching this from a perspective of something that's already been built and we're
-- making a better version. We're trying to recreate the wheel, and the wheel already works fine") The sniper, rebuilt
-- on the loop every working sniper runs - read in their code: Point Blank Sniper (TSM's retail sniper works like it
-- now), ForeverFlip, ForeverSniper, MarketWall, AnS. Dumb and fast at the snipe; the thinking is done beforehand:
--   1. the most to pay for each item, worked out once (F.Cap): the best of reselling it (the robot's price on the
--      buy-under curve, when it sells at least once a day), a vendor's price, or disenchanting it (when one of your
--      characters can)
--   2. a row of the house's read at or under it is a hit, at once: no other gates (89.5's took the top 6 only, then
--      needed an exact search and five rules each - sells 5 a day, a cliff to the next seller, 15% edge, 20s gain,
--      a share of the budget - and found nothing). What it makes sorts them.
--   3. the top few searched exactly (the live searches): one gone over its most to pay is dropped, and Next buys
--      only at or under it (FT.Buy checks the price once more at the purchase)
---------------------------------------------------------------------------
F.MIN_SELL_DAY = 1       -- reselling: it sells at least once a day
F.HIT_GAIN = 500         -- 5s: under it, not worth the click
F.MAX_HITS = 40
F.CHECK = 3              -- the top hits searched exactly
F.CONFIRM_FOR = 180      -- an exact search this recent says what's there
F.DE_SHARE = 0.9         -- disenchanting: up to 90% of the low price of what comes out (after the cut)

local function PerDay(id) local r = FT.Sales.Rate(id) return r and r.perDay or 0 end
local function Ok(id, p)
    if FT.Tradeable and not FT.Tradeable(id) then return false end
    if FT.VendorSkip and FT.VendorSkip(id, p) then return false end
    return true
end

-- (89.7, Jay: "back at 250 MB") the price and sales of every item in the house looked up once, kept until a price
-- moves (an item's own live answer: that one)
local realMemo, rateMemo, capMemo, memoDay = {}, {}, {}, nil
local function Fresh()
    local day = FT.Day()
    if memoDay ~= day then realMemo, rateMemo, capMemo, memoDay = {}, {}, {}, day end
end
local function Real(id)
    Fresh()
    local v = realMemo[id]
    if v == nil then
        v = FT.Price(id) or false
        realMemo[id] = v
    end
    return v or nil
end
for _, ev in ipairs({ "FT_PRICES_CHANGED", "FT_SCAN_DONE", "FT_SETTINGS_CHANGED", "FT_HOUSE_CHANGED" }) do
    FT.On(ev, function(mode) if mode ~= "mine" then realMemo, rateMemo, capMemo = {}, {}, {} end end)
end
FT.On("FT_LIVE_UPDATED", function(id) if id then realMemo[id], rateMemo[id], capMemo[id] = nil, nil, nil end end)
F.Real = Real
local function Rate(id)
    Fresh()
    local v = rateMemo[id]
    if v == nil then
        v = PerDay(id)
        rateMemo[id] = v
    end
    return v
end

-- the most to pay for one of it, how it pays (resale, vendor, de) and what it comes to each (the price to post at,
-- the vendor's, the materials'); nil: no price at which it pays
function F.Cap(id)
    Fresh()
    local c = capMemo[id]
    if c == nil then
        c = false
        local best, how, post
        local real = Real(id)
        if real and Rate(id) >= F.MIN_SELL_DAY then
            local keep = 1 - FT.Cut()
            local cap = math.floor(math.min(real * F.Under(real), real * keep / (1 + F.MIN_EDGE)))
            if cap > 0 then best, how, post = cap, "resale", math.floor(real) end
        end
        local v = FT.SellPriceKnown and FT.SellPriceKnown(id)
        if v and v - 1 > (best or 0) then best, how, post = v - 1, "vendor", v end
        local E = FT.Enchant
        if E and E.Value and E.Skill then
            local _, skill, lo = E.Value(id)
            local have = lo and E.Skill()
            if have and (skill or 0) <= have then
                local cap = math.floor(lo * F.DE_SHARE)
                if cap > (best or 0) then best, how, post = cap, "de", math.floor(lo) end
            end
        end
        if best then c = { best, how, post } end
        capMemo[id] = c
    end
    if not c then return nil end
    return c[1], c[2], c[3]
end

-- the hits: item -> { id, p (the cheapest), q (how many listed), cap, how, post, key, r (the round that saw it) }
F.hits = {}
F.round = 0
-- one row of a read (a browse or key answer): a hit, kept up to date, or dropped. true when the hits changed
function F.Row(r, keys)
    local k = r.itemKey
    local id = k and k.itemID
    local p, q = r.minPrice, r.totalQuantity
    if not (id and p and p > 0 and q and q > 0) or r.containsOwnerItem then return false end
    local h = F.hits[id]
    -- (gear: one row for each of its versions - the cheapest of this round counts)
    if h and h.r == F.round and h.p <= p and not keys then return false end
    local cap, how, post = F.Cap(id)
    -- (95.12) a suffixed piece: its own suffix's price, or no resale flip at all
    local sfx = k.itemSuffix and k.itemSuffix ~= 0 and k.itemSuffix or nil
    if sfx then
        F.NoteSuffix(k, p)
        if cap and how == "resale" then
            local usual = F.SuffixUsual(id, sfx)
            if usual then
                local under = cap / math.max(post or cap, 1) -- (the item's own room under its post price)
                post = math.min(post or usual, usual)
                cap = math.min(cap, math.floor(post * under))
            else
                cap = nil
            end
        end
    end
    if cap and p <= cap and Ok(id, p) then
        if not h then
            h = { id = id }
            F.hits[id] = h
        end
        local was = h.p
        h.p, h.q, h.cap, h.how, h.post, h.key, h.r = p, q, cap, how, post, k, F.round
        if not h.at or was ~= p then h.at = time() end
        return was ~= p
    elseif h and (h.r ~= F.round or keys) then
        F.hits[id] = nil
        return true
    end
    return false
end
---------------------------------------------------------------------------
-- (95.12, from Goonberg Terminal) Gear with random suffixes ("of the Owl", "of the Bear") priced suffix by suffix.
-- The auction house shows one row per version; until now every version was judged against the item's one price,
-- so a cheap "of the Monkey" looked like a deal on an "of the Owl" price. Each version's lowest price is kept per day
-- (your own reads of the house: FT.R().sfx[id][suffix] = { [day] = low }, SFX_DAYS days); its usual price is the
-- middle of its days once it has 3. A resale flip on a suffixed piece is judged against its own suffix only, and a
-- suffix seen on under 3 days gets no resale flip (a vendor or a disenchant pays the same whatever the suffix).
---------------------------------------------------------------------------
local SFX_DAYS, SFX_MIN = 14, 3
local function SfxBook(create)
    local r = FT.R and FT.R()
    if not r then return nil end
    if not r.sfx and create then r.sfx = {} end
    return r.sfx
end
function F.NoteSuffix(k, p)
    if not (k and k.itemID and k.itemSuffix and k.itemSuffix ~= 0 and p and p > 0) then return end
    local book = SfxBook(true)
    if not book then return end
    local item = book[k.itemID]
    if not item then item = {}; book[k.itemID] = item end
    local days = item[k.itemSuffix]
    if not days then days = {}; item[k.itemSuffix] = days end
    local d = FT.Day()
    if not days[d] or p < days[d] then days[d] = p end
    for day in pairs(days) do if day <= d - SFX_DAYS then days[day] = nil end end
end
-- a suffix's usual price (the middle of its daily lows, today's left out) and on how many days; nil under SFX_MIN
function F.SuffixUsual(id, suffix)
    local book = SfxBook(false)
    local days = book and book[id] and book[id][suffix]
    if not days then return nil, 0 end
    local today, lows = FT.Day(), {}
    for d, p in pairs(days) do if d < today then lows[#lows + 1] = p end end
    if #lows < SFX_MIN then return nil, #lows end
    table.sort(lows)
    return lows[math.ceil(#lows / 2)], #lows
end

-- a round read to its end: what it didn't see is gone
function F.RoundDone()
    for id, h in pairs(F.hits) do
        if h.r ~= F.round then F.hits[id] = nil end
    end
end

local WHY = {
    resale = function(d) return string.format(L["post at %s (the next seller)"], FT.Money(d.post, "short"))
        .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(d.perDay + 0.5))) end,
    vendor = function(d) return string.format(L["a vendor pays %s each"], FT.Money(d.post, "short")) end,
    de = function(d)
        -- (95.12) how much of the odds are yours: learned from your own disenchants of gear like it
        local n = FT.Enchant and FT.Enchant.LearnedCount and FT.Enchant.LearnedCount(d.id) or 0
        return string.format(L["disenchant it: %s in materials"], FT.Money(d.post, "short"))
            .. (n > 0 and FT.C("dim", "  ·  " .. string.format(L["odds from %d of your disenchants"], n)) or "")
    end,
}

-- (95.12, from Goonberg Terminal) Risk flags on a resale deal: a reason to look closer, each with its numbers - never
-- proof of anything. Read from the item's own days (Hist.Recent: your scans, Auctionator's and the price feed's):
--   falling   down 15%+ over its week (a falling price, not a bargain)
--   swings    moves 25%+ from one day to the next, on average over two weeks
--   thin      under 6 days of prices in the last 60
--   slow      under 1 sold a day
--   odd       today's price far off its days: a buyout or a lone listing set it
-- Settings > Flip: hide flagged deals (flipHideFlagged).
local riskMemo, riskAt = {}, 0
function F.Risks(id)
    if time() - riskAt > 600 then riskMemo, riskAt = {}, time() end
    local r = riskMemo[id]
    if r then return r end
    r = {}
    local days = FT.Hist.Recent(id, 60) or {}
    local closes = {}
    for _, d in ipairs(days) do if d.c and d.c > 0 then closes[#closes + 1] = { day = d.day, c = d.c } end end
    local n = #closes
    if n < 6 then r[#r + 1] = { k = "thin", text = string.format(L["thin: %d days of prices"], n) } end
    if n >= 2 then
        local last = closes[n]
        local week
        for i = n - 1, 1, -1 do if closes[i].day <= last.day - 7 then week = closes[i] break end end
        if week and last.c <= week.c * 0.85 then
            r[#r + 1] = { k = "falling", text = string.format(L["falling: %s this week"], FT.Pct(last.c / week.c - 1)) }
        end
        local sum, m = 0, 0
        for i = math.max(2, n - 13), n do
            if closes[i].day == closes[i - 1].day + 1 then sum, m = sum + math.abs(math.log(closes[i].c / closes[i - 1].c)), m + 1 end
        end
        if m >= 4 and sum / m >= math.log(1.25) then r[#r + 1] = { k = "swings", text = L["swings 25%+ a day"] } end
        local mid = {}
        for i = 1, n do mid[i] = closes[i].c end
        table.sort(mid)
        local med = mid[math.ceil(n / 2)]
        local p = FT.Price(id)
        if n >= 4 and p and med and (p > med * 4 or p * 4 < med) then r[#r + 1] = { k = "odd", text = L["an odd price: check its chart"] } end
    end
    local per = Rate(id)
    if per < 1 then r[#r + 1] = { k = "slow", text = L["slow: under 1 sold a day"] } end
    riskMemo[id] = r
    return r
end

-- one hit as a deal (nil: not one): its exact search, when fresh, says how many are there at or under its most to pay
-- { id, kind = "FLIP", how, qty, max (the most to pay each), price (the cheapest), post, gain, perDay, conf, why }
function F.Deal(h, budget)
    local price, n, post = h.p, h.q, h.post
    local book = FT.Hist.Book(h.id)
    if book and book.levels and book.levels[1] and (book.t or 0) >= math.max(time() - F.CONFIRM_FOR, h.at or 0) then
        price = book.levels[1][1]
        if price > h.cap then return nil, true end -- (gone: bought by someone else, or a version over it)
        n = 0
        for _, lv in ipairs(book.levels) do
            if lv[1] <= h.cap then n = n + (lv[2] or 0)
            else
                -- resold: at the next seller, when under the robot's price
                if h.how == "resale" then post = math.min(post, lv[1]) end
                break
            end
        end
    end
    local per = Rate(h.id)
    local qty = n
    if h.how == "resale" then qty = math.min(qty, math.max(1, math.floor(per * F.SELLER_SHARE * F.DAYS))) end
    qty = math.min(qty, math.floor((budget or F.Budget()) * F.ITEM_SHARE / math.max(price, 1)))
    if qty < 1 then return nil end
    local each = h.how == "resale" and post * (1 - FT.Cut()) or post
    local gain = math.floor((each - price) * qty)
    if gain < F.HIT_GAIN then return nil end
    -- (95.12, from Goonberg) the risk flags (resale only: a vendor or a disenchant pays at once), and how many are
    -- listed under the most to pay against how many Wolf buys (what sells in F.DAYS days)
    local risks = h.how == "resale" and F.Risks(h.id) or nil
    -- (Update 96) a Steady mandate leaves them out too
    if risks and risks[1] and FT.S and (FT.S.flipHideFlagged or (FT.Fund and FT.Fund.HideFlagged and FT.Fund.HideFlagged())) then return nil end
    local d = { id = h.id, kind = "FLIP", how = h.how, qty = qty, max = h.cap, price = price, post = post, gain = gain,
        perDay = per, conf = h.how == "vendor" and 3 or 2, listed = n, risks = risks }
    d.why = WHY[h.how](d)
    return d
end

-- the deals: the hits that pay, the most gold first
function F.Deals() return F.deals or {}, F.dealsAt end
function F.Build()
    local budget = F.Budget()
    local out = {}
    for id, h in pairs(F.hits) do
        local d, gone = F.Deal(h, budget)
        if d then out[#out + 1] = d elseif gone then F.hits[id] = nil end
    end
    table.sort(out, function(a, b) return a.gain > b.gain end)
    for i = #out, F.MAX_HITS + 1, -1 do out[i] = nil end
    F.deals, F.dealsAt = out, time()
    local day = FT.Day()
    if F.seenDay ~= day then F.seenDay, F.seenToday = day, {} end
    for _, d in ipairs(out) do F.seenToday[d.id] = true end
    FT.Fire("FT_FLIP_CHANGED")
end
-- the items to search exactly: the top hits (fresh: only those not searched since they were seen at this price)
function F.ToConfirm(fresh)
    local ids = {}
    for _, d in ipairs(F.deals or {}) do
        if #ids >= F.CHECK then break end
        local h = F.hits[d.id]
        local book = FT.Hist.Book(d.id)
        local seen = book and (book.t or 0) >= ((h and h.at) or 0) and (book.t or 0) >= time() - F.CONFIRM_FOR
        if not (fresh and seen) then ids[#ids + 1] = d.id end
    end
    return ids
end
FT.On("FT_LIVE_UPDATED", function(id) if id and F.hits[id] and FT.ahOpen then FT.Debounce("flipBuild", 0.3, F.Build) end end)
function F.SeenToday()
    if F.seenDay ~= FT.Day() then return 0 end
    local n = 0
    for _ in pairs(F.seenToday or {}) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- (89.5) What Wolf bought to flip: the price to post it at, kept until it sells. Purchases come by mail on Forever:
-- until it's in your bags, the row says to collect it and what it posts at.
---------------------------------------------------------------------------
function F.Flips()
    FT.db.flips = FT.db.flips or {}
    local key = FT.charKey or "?"
    FT.db.flips[key] = FT.db.flips[key] or {}
    return FT.db.flips[key]
end
function F.Bought(id, qty)
    local d
    for _, x in ipairs(F.deals or {}) do if x.id == id then d = x end end
    if not d then return end
    F.hits[id] = nil
    -- (95.5) one bought for a vendor or to disenchant isn't posted: off the deals, nothing kept
    if d.how and d.how ~= "resale" then
        for i = #F.deals, 1, -1 do if F.deals[i].id == id then table.remove(F.deals, i) end end
        FT.Fire("FT_FLIP_CHANGED")
        return
    end
    local list = F.Flips()
    local r = list[id] or { qty = 0 }
    r.qty, r.post, r.paid, r.t, r.posted = (r.qty or 0) + (qty or d.qty), d.post, d.price, time(), nil
    list[id] = r
    -- (bought: off the deals)
    for i = #F.deals, 1, -1 do if F.deals[i].id == id then table.remove(F.deals, i) end end
    FT.Fire("FT_FLIP_CHANGED")
end
FT.On("FT_AH_BOUGHT", function(id, qty) if id then F.Bought(id, qty) end end)
FT.On("FT_AH_POSTED", function(id)
    local r = id and F.Flips()[id]
    if r then r.posted = true end
end)
-- a flip's price to post at, or nil
function F.PostFor(id)
    local r = F.Flips()[id]
    return r and r.post or nil
end
-- in the mail: bought, not in your bags yet, not posted
function F.InMail()
    local out = {}
    local inv = FT.charKey and FT.db.inv and FT.db.inv[FT.charKey]
    local bags = inv and inv.bags or {}
    for id, r in pairs(F.Flips()) do
        if not r.posted and (bags[id] or 0) == 0 and time() - (r.t or 0) < 7 * 86400 then
            out[#out + 1] = { id = id, qty = r.qty, post = r.post, paid = r.paid, job = "mail" }
        end
    end
    table.sort(out, function(a, b) return (a.post or 0) * (a.qty or 1) > (b.post or 0) * (b.qty or 1) end)
    return out
end
-- sold, or a week old: forgotten
FT.On("FT_JOURNAL_CHANGED", function()
    local list = F.Flips()
    for id, r in pairs(list) do
        if time() - (r.t or 0) > 7 * 86400 then list[id] = nil end
    end
    for _, e in ipairs(FT.Journal and FT.Journal.Events() or {}) do
        local r = e.k == "S" and list[e.id]
        -- (each sale counted once: the last one counted is kept)
        if r and e.t >= (r.t or 0) and e.t > (r.seen or 0) then
            r.qty, r.seen = (r.qty or 0) - (e.q or 0), e.t
            if r.qty <= 0 then list[e.id] = nil end
        end
    end
end)

-- today at the auction house, from the journal: spent, sold (after the cut), and what the sales made over what was
-- paid for them (where Wolf knows it)
function F.Today()
    -- (89.7) the journal's own sums: what sold made over what those units cost you, first in first out
    local from = FT.DayStart and FT.DayStart(FT.Day()) or (time() - 86400)
    local tot = FT.Journal and FT.Journal.Summary and FT.Journal.Summary(from)
    if not tot then return 0, 0, 0 end
    return tot.spent or 0, tot.income or 0, (tot.income or 0) - (tot.cost or 0)
end

---------------------------------------------------------------------------
-- (95.5) The sniper's loop, while Snipe is on at the auction house (the way Point Blank Sniper and ForeverFlip run):
-- the whole house read - one browse, every item's cheapest, ~8.5 s on Forever - then a short pause, then again;
-- in the pauses your watched items and the hits again, 100 a request. It gives way: to a search of yours in the
-- auction house (half a minute; a row of the shelf clicked is one), to a purchase or a post, to a scan; and to the server (a dropped request
-- doubles the pause). Light: a round saves nothing and rebuilds nothing (its read goes into the price history once
-- an hour), and its rows are read a few milliseconds a frame.
---------------------------------------------------------------------------
F.PAUSE, F.PAUSE_MAX = 3, 30 -- seconds between rounds (doubled when the server drops a request)
F.KEYS = 100                 -- items in one key request
F.TIMEOUT = 12               -- seconds without an answer: given up
F.BUDGET = 3                 -- milliseconds of rows read a frame (300 rows where there's no clock that fine)
F.QUIET = 30                 -- half a minute after a search of yours in the auction house
F.SAVE_EVERY = 3600          -- a round's read into the price history at most once an hour
local loop = { on = false, state = "idle", next = 0, pause = F.PAUSE, backlog = {}, at = 1 }
F.loop = loop

function F.Sniping() return loop.on end
-- the shelf (or Flip's panel) on screen
function F.Shown()
    local P = FT.SnipePanel
    local shelf = P and P.Shelf and P.Shelf.Frame and P.Shelf.Frame()
    if shelf and shelf:IsVisible() then return true end
    local panel = P and P.Panel and P.Panel()
    return panel ~= nil and panel:IsVisible() and P.view == "flip"
end
-- why the sniper waits, or nil when it may read
function F.Waiting()
    local S = FT.Scanner
    if not (FT.ahOpen and S) then return L["at the auction house"] end
    if S.mode then return L["a scan is running"] end
    if GetTime() - (S.searchAt or 0) < F.QUIET then return L["paused while you search"] end
    if FT.Buy and FT.Buy.Busy() or FT.Sell and FT.Sell.Busy() or FT.Owned and FT.Owned.Busy() then return L["paused while you buy or post"] end
    return nil
end

local function Ready()
    local AH = C_AuctionHouse
    return not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady()
end
local function Send(fn, ...)
    local S = FT.Scanner
    S.dirty = true -- (the game's list is ours now: put back when the sniper stops)
    S.sending = true
    local ok = pcall(fn, ...)
    S.sending = false
    return ok
end
-- the items read again between rounds: your watchlist and shopping list, then the hits
local function KeyIds()
    local ids, seen = {}, {}
    local function Add(id) if id and not seen[id] and #ids < F.KEYS then seen[id] = true ids[#ids + 1] = id end end
    for _, d in ipairs(F.deals or {}) do Add(d.id) end
    if FT.Shop and FT.Shop.Items then for _, m in ipairs((FT.Shop.Items())) do Add(m.id) end end
    for id in pairs(FT.db.watch or {}) do Add(id) end
    return ids
end

-- the save once an hour: the round's read kept whole (only that round)
local function Saving() return time() - math.max(loop.savedAt or 0, (FT.Hist.LastScan and FT.Hist.LastScan("full")) or 0) >= F.SAVE_EVERY end

local function StartRound()
    F.round = F.round + 1
    loop.sum = Saving() and FT.Scanner.NewSummary() or nil
    if not Send(C_AuctionHouse.SendBrowseQuery, { searchString = "", sorts = {}, filters = {}, itemClassFilters = {} }) then
        loop.state, loop.next = "idle", GetTime() + loop.pause
        return
    end
    loop.state, loop.sent, loop.kind, loop.started = "browse", GetTime(), "browse", GetTime()
    loop.rows = 0
end
local function SendKeys()
    local ids = KeyIds()
    loop.lastKeys = GetTime()
    if #ids == 0 then return false end
    local S = FT.Scanner
    local keys = {}
    for i, id in ipairs(ids) do keys[i] = (S.KeyFor and S.KeyFor(id)) or C_AuctionHouse.MakeItemKey(id) end
    if not Send(C_AuctionHouse.SearchForItemKeys, keys, {}) then return false end
    loop.state, loop.sent, loop.kind = "keys", GetTime(), "keys"
    return true
end

local function Changed() FT.Debounce("flipBuild", 0.5, F.Build) end
-- the rows waiting, read a few milliseconds a frame
local clock = type(debugprofilestop) == "function" and debugprofilestop or nil
local function ReadBacklog()
    local b = loop.backlog
    if #b == 0 then return true end
    local t0 = clock and clock()
    local changed, n = false, 0
    while #b > 0 do
        local page = b[1]
        local r = page.rows[loop.at]
        if not r then
            table.remove(b, 1)
            loop.at = 1
        else
            loop.at = loop.at + 1
            n = n + 1
            if F.Row(r, page.keys) then changed = true end
            if page.sum then FT.Scanner.AddBrowse(page.sum, { r }) end
            if clock then
                if n % 25 == 0 and clock() - t0 > F.BUDGET then break end
            elseif n >= 300 then break end
        end
    end
    loop.rows = (loop.rows or 0) + n
    if changed then Changed() end
    return #b == 0
end

-- the round is read: what it didn't see is gone; once an hour into the price history
local function RoundEnd()
    F.RoundDone()
    loop.last = { t = time(), took = GetTime() - (loop.started or GetTime()), rows = loop.rows or 0 }
    loop.rounds = (loop.rounds or 0) + 1
    loop.pause = F.PAUSE
    local sum = loop.sum
    loop.sum = nil
    if sum and sum.count > 0 then
        loop.savedAt = time()
        FT.Scanner.SaveSummary(sum, time(), "full", function() end)
    end
    Changed()
    loop.state, loop.next = "idle", GetTime() + loop.pause
end

-- the game's browse answers are the sniper's while a request of its own is out or being read (Sources/Scanner.lua
-- leaves them alone then)
function F.Owns()
    return loop.on and (loop.state == "browse" or loop.state == "more" or loop.state == "keys" or loop.state == "reading")
end
-- an answer from the game: true when it was ours
function F.Take(added)
    if not loop.on or (loop.state ~= "browse" and loop.state ~= "more" and loop.state ~= "keys") then return false end
    local AH = C_AuctionHouse
    local rows = added or (AH.GetBrowseResults and AH.GetBrowseResults()) or {}
    if added == nil then
        -- the whole list (again): read from its top, in place of what was waiting
        loop.backlog, loop.at = {}, 1
        if loop.kind == "browse" then
            loop.rows = 0
            if loop.sum then loop.sum = FT.Scanner.NewSummary() end
        end
    end
    loop.backlog[#loop.backlog + 1] = { rows = rows, keys = loop.kind == "keys", sum = loop.kind == "browse" and loop.sum or nil }
    loop.sent = GetTime()
    if loop.kind == "keys" then
        loop.state, loop.next = "reading", GetTime() + 1
    elseif AH.HasFullBrowseResults and not AH.HasFullBrowseResults() then
        loop.state = "more"
    else
        loop.state = "reading"
    end
    return true
end
-- the server dropped a request: the next round waits twice as long
function F.Dropped()
    if not loop.on then return end
    loop.pause = math.min(F.PAUSE_MAX, loop.pause * 2)
    loop.state, loop.next = "idle", GetTime() + loop.pause
end

function F.Step()
    if not loop.on then return end
    if not FT.ahOpen then return F.Stop() end
    local now = GetTime()
    local done = ReadBacklog()
    if loop.state == "reading" then
        if not done then return end
        if loop.kind == "browse" then RoundEnd() else loop.state = "idle"; Changed() end
        return
    end
    if loop.state ~= "idle" and now - (loop.sent or now) > F.TIMEOUT then
        -- no answer: given up, the next round after a pause
        loop.state, loop.next = "idle", now + loop.pause
        if loop.kind == "browse" and (loop.rows or 0) > 0 then RoundEnd() end
        return
    end
    if F.Waiting() then
        if loop.state == "more" then loop.state, loop.next = "idle", now + loop.pause end
        return
    end
    local S = FT.Scanner
    -- an exact search of a hit just sent: its answer first
    if S.LiveBusy and S.LiveBusy() then return end
    if not Ready() then return end
    if loop.state == "more" then
        loop.state, loop.sent = "browse", now
        Send(C_AuctionHouse.RequestMoreBrowseResults)
        return
    end
    if loop.state ~= "idle" then return end
    if now >= loop.next then return StartRound() end
    -- in the pause: your watched items and the hits again, once
    if (loop.lastKeys or 0) < (loop.started or 0) and now - (loop.sent or 0) >= 1 then SendKeys() end
end

-- its own ears: the answers come to it whether or not Wolf's scanner listens (the scanner only listens at the
-- auction house whose prices are on)
local ears = CreateFrame("Frame")
ears:SetScript("OnEvent", function(_, event, ...)
    if event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then F.Take(nil)
    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then F.Take(...)
    elseif event == "AUCTION_HOUSE_BROWSE_FAILURE" then if F.Owns() then loop.state, loop.next = "idle", GetTime() + loop.pause end
    elseif event == "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" then F.Dropped() end
end)
local EARS = { "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_ADDED", "AUCTION_HOUSE_BROWSE_FAILURE",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED" }

function F.Start()
    if loop.on then return true end
    if not FT.ahOpen or not (FT.Scanner and C_AuctionHouse.SendBrowseQuery) then return false end
    -- (Snipe takes over from the "my items" check, as a full scan does: what it read is kept)
    if FT.Scanner.mode == "mine" then FT.Scanner.Stop("user", true) end
    loop.on, loop.state, loop.next, loop.pause, loop.rounds = true, "idle", 0, F.PAUSE, 0
    FT.Scanner.searchAt = 0 -- (pressing Snipe is yours: no waiting out the game's own first list)
    loop.backlog, loop.at, loop.last, loop.lastKeys, loop.started = {}, 1, nil, nil, nil
    for _, e in ipairs(EARS) do pcall(ears.RegisterEvent, ears, e) end
    if not loop.ticker then loop.ticker = FT.Ticker(0.05, function() local ok, err = pcall(F.Step) if not ok then FT.Debug("snipe:", err) end end) end
    FT.Fire("FT_SNIPE_STATE", true)
    return true
end
function F.Stop()
    if not loop.on then return end
    loop.on, loop.state, loop.backlog, loop.sum = false, "idle", {}, nil
    if loop.ticker then loop.ticker:Cancel() loop.ticker = nil end
    ears:UnregisterAllEvents()
    FT.Fire("FT_SNIPE_STATE", false)
    -- what the game's window showed comes back
    local S = FT.Scanner
    if S and S.Restore then C_Timer.After(0.3, S.Restore) end
end
function F.Toggle() if loop.on then F.Stop() return true end return F.Start() end
-- the Scan button (Sources/Scanner.lua: S.ScanNow): Snipe on or off
function F.ScanNow() return F.Toggle() end

-- where the sniper is, for the shelf: fraction of the round read (nil: none), words
function F.Status()
    if not loop.on then return nil end
    local why = F.Waiting()
    local n = #(F.deals or {})
    local found = n > 0 and FT.C("up", string.format(L["%d deals"], n)) or FT.C("muted", L["no deals yet"])
    if why then return nil, FT.C("orange", string.format(L["Sniping waits: %s"], why)) .. FT.C("dim", "  ·  ") .. found end
    local last = loop.last
    local lastText = last and FT.C("dim", "  ·  " .. string.format(L["round %d took %.1fs"], loop.rounds, last.took)) or ""
    if loop.state == "browse" or loop.state == "more" or (loop.state == "reading" and loop.kind == "browse") then
        local total = last and last.rows > 0 and last.rows or 8000
        local f = math.min(0.99, (loop.rows or 0) / total)
        return f, FT.C("accent", string.format(L["Sniping: reading the house %d%%"], math.floor(f * 100))) .. FT.C("dim", "  ·  ") .. found .. lastText
    end
    return nil, FT.C("accent", L["Sniping"]) .. FT.C("dim", "  ·  ") .. found .. lastText
end

FT.On("AUCTION_HOUSE_SHOW", function()
    -- (89.9) Snipe starts with the shelf only when you chose that in Settings ("Scan by itself")
    if FT.S.autoScan then C_Timer.After(1, function() if FT.ahOpen and F.Shown() then F.Start() end end) end
end)
FT.On("AUCTION_HOUSE_CLOSED", function()
    F.Stop()
    F.hits, F.deals = {}, nil
end)
function F.SinceRead()
    return loop.last and (time() - loop.last.t) or nil
end
