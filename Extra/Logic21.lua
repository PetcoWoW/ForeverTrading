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
-- The sniper: while Flip is open at the auction house, Wolf reads the browse list (the cheapest of every item) about
-- once a minute (89.7: it was every 30 seconds), backs off when the server throttles, waits a minute after any
-- search or click of yours, and saves what it read to the price history at most once an hour (Sources/Scanner.lua:
-- S.StartSnipe).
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
-- (89.7, Jay: "back at 250 MB, lagging the game") once a minute: each read is the whole house again
F.EVERY, F.EVERY_MAX = 60, 240
F.QUIET = 60             -- a minute after a search or click of yours
F.FRESH = 15 * 60        -- a browse read this old still makes deals

function F.Share() return tonumber(FT.S and FT.S.flipShare) or 50 end
function F.SetShare(v)
    FT.S.flipShare = tonumber(v) or 50
    -- (the deals sized again for it; the old ones show until then)
    F.Build()
    FT.Fire("FT_FLIP_CHANGED")
end

-- the gold flipping may use: a share of the gold on you
function F.Budget()
    local gold = (GetMoney and GetMoney()) or 0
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
-- (89.5, Jay: "strip it down to the very basics and make sure the functions actually work") A deal is the classic
-- snipe: a few listed far under the next seller, on something that sells. The relist price is right there in the
-- listing - the next seller's - so it needs no price history. The sniper's read of the browse list (the cheapest of
-- every item) finds candidates: the cheapest far under the item's real price (FT.Price looks past a few cheap
-- ones). Each is then searched exactly (the live searches, a few seconds apart): only what that search confirms -
-- the cheap ones still there, a cliff up to the next seller - is a deal. Sure or Likely only: no bets.
---------------------------------------------------------------------------
F.GAP = 0.8              -- the cheapest at 80% of the real price or less: a candidate
F.MIN_SELLS = 5          -- it sells at least five a day (no bets)
-- (Update 91, the lab) "Sure" was "sells twenty a day", and those deals did no better than the rest (Dec 1-3, 12
-- houses: 61% in profit against 64%). Every deal is Likely until Wolf's record says otherwise
F.SURE_SELLS = math.huge
F.MAX_CANDIDATES = 6
F.CONFIRM_FOR = 180      -- an exact search this recent confirms a deal

local function PerDay(id) local r = FT.Sales.Rate(id) return r and r.perDay or 0 end
local function Ok(id, p)
    if FT.Tradeable and not FT.Tradeable(id) then return false end
    if FT.VendorSkip and FT.VendorSkip(id, p) then return false end
    return true
end

-- (89.7, Jay: "back at 250 MB") each read asked the price of every item in the house again - thousands of lookups,
-- each making tables, every read. Kept until a price moves (an item's own live answer: that one).
local realMemo, rateMemo, realDay = {}, {}, nil
local function Real(id)
    local day = FT.Day()
    if realDay ~= day then realMemo, rateMemo, realDay = {}, {}, day end
    local v = realMemo[id]
    if v == nil then
        v = FT.Price(id) or false
        realMemo[id] = v
    end
    return v or nil
end
for _, ev in ipairs({ "FT_PRICES_CHANGED", "FT_SCAN_DONE", "FT_SETTINGS_CHANGED", "FT_HOUSE_CHANGED" }) do
    FT.On(ev, function() realMemo, rateMemo = {}, {} end)
end
FT.On("FT_LIVE_UPDATED", function(id) if id then realMemo[id], rateMemo[id] = nil, nil end end)
F.Real = Real
-- how many sell a day, kept the same way (its sales are worked out from the history: tables each time)
local function Rate(id)
    if realDay ~= FT.Day() then Real(id) end
    local v = rateMemo[id]
    if v == nil then
        v = PerDay(id)
        rateMemo[id] = v
    end
    return v
end

-- candidates from the sniper's last read: { id, p (the cheapest), real (its price past the cheap ones), q }
function F.Candidates()
    local S = FT.Scanner
    local read = S and S.lastBrowse
    local out = {}
    if not (read and time() - (read.t or 0) <= F.FRESH) then return out end
    for id, e in pairs(read.items or {}) do
        local real = Real(id)
        if real and e.p and e.p <= real * F.GAP and Ok(id, e.p) then
            local per = Rate(id)
            if per >= F.MIN_SELLS then
                out[#out + 1] = { id = id, p = e.p, real = real, q = e.q, perDay = per,
                    worth = (real * (1 - FT.Cut()) - e.p) * math.min(e.q or 1, per) }
            end
        end
    end
    table.sort(out, function(a, b) return a.worth > b.worth end)
    for i = #out, F.MAX_CANDIDATES + 1, -1 do out[i] = nil end
    return out
end

-- one item, from its exact search (its order book): a deal, or nil. { id, kind = "FLIP", qty, max (the most to pay
-- each), price (the cheapest), post (the next seller's price), gain, perDay, conf, why }
function F.Confirm(id, budget)
    local book = FT.Hist.Book(id)
    if not (book and book.levels and book.levels[1] and (book.t or 0) >= time() - F.CONFIRM_FOR) then return nil end
    local mine = FT.Owned and FT.Owned.MineOf and FT.Owned.MineOf(id)
    local s = FT.An.Stats(id)
    local real, bait = FT.Scanner.RealLevel(book.levels, mine, s and (s.avg or s.fair))
    if not (real and bait and bait.qty and bait.qty > 0 and bait.low) then return nil end
    local low = bait.low
    if not Ok(id, low) then return nil end
    -- the most to pay: the top of the cheap ones (anything under the cliff), never past what leaves 15% at the
    -- next seller's price after the cut
    local keep = 1 - FT.Cut()
    local max = math.floor(math.min(real / 1.25, real * keep / (1 + F.MIN_EDGE)))
    if max < low then return nil end
    local per = PerDay(id)
    if per < F.MIN_SELLS then return nil end
    local qty = math.min(bait.qty, math.max(1, math.floor(per * F.SELLER_SHARE * F.DAYS)))
    qty = math.min(qty, math.floor((budget or F.Budget()) * F.ITEM_SHARE / math.max(low, 1)))
    if qty < 1 then return nil end
    local gain = (real * keep - max) * qty
    if gain < F.MIN_GAIN then return nil end
    return { id = id, kind = "FLIP", qty = qty, max = max, price = low, post = math.floor(real), gain = gain, perDay = per,
        conf = per >= F.SURE_SELLS and 3 or 2,
        why = string.format(L["post at %s (the next seller)"], FT.Money(math.floor(real), "short"))
            .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(per + 0.5))) }
end

-- the deals: the candidates an exact search has confirmed, the most gold first
function F.Deals() return F.deals or {}, F.dealsAt end
function F.Build()
    local budget = F.Budget()
    -- (89.7) the candidates once per read: every live answer rebuilt them from the whole house (thousands of prices
    -- looked up, every second) - the answers only change the confirming below
    local read = FT.Scanner and FT.Scanner.lastBrowse
    if not (read and F.candsFor == read and time() - (read.t or 0) <= F.FRESH) then
        F.cands, F.candsFor = F.Candidates(), read
    end
    local cands = F.cands
    local out = {}
    for _, c in ipairs(cands) do
        local d = F.Confirm(c.id, budget)
        if d then out[#out + 1] = d end
    end
    -- (a deal confirmed a little while ago stays while its search is fresh, though the next read missed it)
    for _, d in ipairs(F.deals or {}) do
        local seen = false
        for _, x in ipairs(out) do if x.id == d.id then seen = true end end
        if not seen then
            local again = F.Confirm(d.id, budget)
            if again then out[#out + 1] = again end
        end
    end
    table.sort(out, function(a, b) return a.gain > b.gain end)
    F.deals, F.dealsAt = out, time()
    local day = FT.Day()
    if F.seenDay ~= day then F.seenDay, F.seenToday = day, {} end
    for _, d in ipairs(out) do F.seenToday[d.id] = true end
    FT.Fire("FT_FLIP_CHANGED")
end
-- the items to search exactly, the candidates first (Flip's live searches)
-- fresh: only those not searched since the read (89.9: with Scan pressed by hand, each is searched once)
F.answered = {}
function F.ToConfirm(fresh)
    local ids = {}
    for _, c in ipairs(F.cands or {}) do
        if not (fresh and F.answered[c.id]) then ids[#ids + 1] = c.id end
    end
    return ids
end
FT.On("FT_LIVE_UPDATED", function(id) if id then F.answered[id] = true end end)
FT.On("FT_SNIPE_READ", function() F.answered = {} end)
function F.SeenToday()
    if F.seenDay ~= FT.Day() then return 0 end
    local n = 0
    for _ in pairs(F.seenToday or {}) do n = n + 1 end
    return n
end
-- (worked out only at the auction house: nothing of it at login)
FT.On("FT_SNIPE_READ", function() F.Build() end)
FT.On("FT_LIVE_UPDATED", function() if FT.ahOpen then FT.Debounce("flipBuild", 0.5, F.Build) end end)
FT.On("FT_SCAN_DONE", function() if FT.ahOpen then FT.Debounce("flipBuild", 1, F.Build) end end)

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
-- The sniper: a read of the browse list once a minute while Flip is open at the auction house
---------------------------------------------------------------------------
F.every = F.EVERY
local lastStart = 0
function F.Shown()
    local P = FT.SnipePanel
    local panel = P and P.Panel and P.Panel()
    return panel ~= nil and panel:IsVisible() and P.view == "flip"
end
-- why the sniper waits, or nil when it may read
function F.Waiting()
    local S = FT.Scanner
    if not (FT.ahOpen and S and S.StartSnipe) then return L["at the auction house"] end
    if FT.S.flipSnipe == false then return L["off"] end
    if S.mode then return S.mode == "full" and S.snipe and L["reading the house"] or L["a scan is running"] end
    if GetTime() - (S.otherAt or 0) < F.QUIET then return L["paused while you search"] end
    if FT.Buy and FT.Buy.Busy() or FT.Sell and FT.Sell.Busy() or FT.Owned and FT.Owned.Busy() then return L["paused while you buy or post"] end
    return nil
end
function F.Step()
    if not FT.S.autoScan then return end -- (89.9) only when you press Scan, unless you chose otherwise
    if not F.Shown() then return end
    if F.Waiting() then return end
    if GetTime() - lastStart < F.every then return end
    lastStart = GetTime()
    FT.Scanner.StartSnipe()
end
-- (89.9) the Scan button: one read now (not waiting out your own search - pressing Scan is yours)
function F.ScanNow()
    local S = FT.Scanner
    if not (FT.ahOpen and S and S.StartSnipe) or S.mode then return false end
    if FT.Buy and FT.Buy.Busy() or FT.Sell and FT.Sell.Busy() or FT.Owned and FT.Owned.Busy() then return false end
    lastStart = GetTime()
    return S.StartSnipe(true)
end
-- (ticking only while the auction house is open)
FT.On("AUCTION_HOUSE_SHOW", function()
    if not F.ticker then F.ticker = FT.Ticker(1, function() local ok, err = pcall(F.Step) if not ok then FT.Debug("flip:", err) end end) end
end)
FT.On("AUCTION_HOUSE_CLOSED", function()
    if F.ticker then F.ticker:Cancel() F.ticker = nil end
    F.every = F.EVERY
end)
-- the server asked us to slow down: half the pace (back to a minute after a read that worked)
FT.On("FT_SNIPE_READ", function() F.every = F.EVERY end)
FT.On("FT_SCAN_FAILED", function(mode) if mode == "full" and FT.Scanner and FT.Scanner.wasSnipe then F.every = math.min(F.EVERY_MAX, F.every * 2) end end)
function F.SinceRead()
    local read = FT.Scanner and FT.Scanner.lastBrowse
    return read and (time() - read.t) or nil
end
