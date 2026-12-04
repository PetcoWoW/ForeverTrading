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
-- every 30 seconds, backs off when the server throttles, waits a minute after any search or click of yours, and
-- saves what it read to the price history at most every 15 minutes (Sources/Scanner.lua: S.StartSnipe).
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
F.EVERY, F.EVERY_MAX = 30, 120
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

local CONF = { safe = 3, good = 2, gamble = 1 }

-- a quick look before the item's whole stats: under the middle of its last days by at least the shallowest cut the
-- curve takes (most of the house isn't a deal; the stats are worked out only for what might be)
local function LooksCheap(id, p)
    local r = FT.Market and FT.Market.Row and FT.Market.Row(id)
    local spark = r and r.spark
    if not (spark and #spark >= 3) then return false end
    local days = {}
    for i = 1, #spark do days[#days + 1] = spark[i] end
    table.sort(days)
    local mid = days[math.ceil(#days / 2)]
    return mid and mid > 0 and p <= mid * 0.9
end
F.LooksCheap = LooksCheap

-- one item as a deal, or nil: { id, kind = "FLIP", qty, max, price, gain, usual, perDay, conf, why }
function F.Deal(id, p, listed, budget, quick)
    if not (id and p and p > 0) then return nil end
    if quick and not LooksCheap(id, p) then return nil end
    if FT.Tradeable and not FT.Tradeable(id) then return nil end
    if FT.VendorSkip and FT.VendorSkip(id, p) then return nil end
    local s = FT.An.Stats(id)
    if not s or s.pumped or s.dumping or s.sinking then return nil end
    local usual = s.avg or s.fair
    if not (usual and usual > 0) then return nil end
    local max = math.floor(usual * F.Under(usual))
    if p > max then return nil end
    local rate = FT.Sales.Rate(id)
    local perDay = rate and rate.perDay or 0
    if perDay < 1 then return nil end
    local keep = 1 - FT.Cut()
    if usual * keep < p * (1 + F.MIN_EDGE) then return nil end
    local qty = math.max(1, math.floor(perDay * F.SELLER_SHARE * F.DAYS))
    if listed and listed > 0 then qty = math.min(qty, listed) end
    qty = math.min(qty, math.floor((budget or F.Budget()) * F.ITEM_SHARE / p))
    if qty < 1 then return nil end
    local gain = (usual * keep - p) * qty
    if gain < F.MIN_GAIN then return nil end
    local conf = "good"
    if FT.Snipe and FT.Snipe.Confidence then conf = FT.Snipe.Confidence(id, s, p) or "good" end
    return { id = id, kind = "FLIP", qty = qty, max = max, price = p, gain = gain, usual = usual, perDay = perDay,
        conf = CONF[conf] or 2,
        why = string.format(L["%d%% under its usual %s"], math.floor((1 - p / usual) * 100 + 0.5), FT.Money(math.floor(usual), "short"))
            .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(perDay + 0.5))) }
end

-- the deals: from the sniper's last read of the browse list (else the latest prices Wolf has), worked out a little
-- each frame; the best (gold, weighed by how sure) first
local building
function F.Deals()
    return F.deals or {}, F.dealsAt
end

function F.Build()
    if building then F.again = true return end
    local S = FT.Scanner
    local read = S and S.lastBrowse
    local items = {}
    if read and time() - (read.t or 0) <= F.FRESH then
        for id, e in pairs(read.items or {}) do items[#items + 1] = { id, e.p, e.q } end
    else
        for _, r in ipairs(FT.Market and FT.Market.Rows() or {}) do
            if r.price and not r.gone then items[#items + 1] = { r.id, r.price, r.qty } end
        end
    end
    building = true
    local out, budget = {}, F.Budget()
    local W = { [3] = 1, [2] = 0.8, [1] = 0.5 }
    FT.Job("flip", #items, function(k)
        local x = items[k]
        local d = F.Deal(x[1], x[2], x[3], budget, true)
        if d then out[#out + 1] = d end
    end, function()
        table.sort(out, function(a, b) return a.gain * W[a.conf] > b.gain * W[b.conf] end)
        for i = #out, F.MAX_DEALS + 1, -1 do out[i] = nil end
        F.deals, F.dealsAt, building = out, time(), false
        if F.again then F.again = false C_Timer.After(0, F.Build) end
        F.seenToday = F.seenToday or {}
        local day = FT.Day()
        if F.seenDay ~= day then F.seenDay, F.seenToday = day, {} end
        for _, d in ipairs(out) do F.seenToday[d.id] = true end
        FT.Fire("FT_FLIP_CHANGED")
    end)
end
-- the deals seen today, for the status line
function F.SeenToday()
    if F.seenDay ~= FT.Day() then return 0 end
    local n = 0
    for _ in pairs(F.seenToday or {}) do n = n + 1 end
    return n
end
-- (worked out only at the auction house: nothing of it at login)
FT.On("FT_SNIPE_READ", function() F.Build() end)
FT.On("FT_SCAN_DONE", function() if FT.ahOpen then FT.Debounce("flipBuild", 2, F.Build) end end)
FT.On("FT_MARKET_READY", function() if FT.ahOpen then FT.Debounce("flipBuild", 5, F.Build) end end)
FT.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(1, function() if FT.ahOpen then F.Build() end end) end)

-- today at the auction house, from the journal: spent, sold (after the cut), and what the sales made over what was
-- paid for them (where Wolf knows it)
function F.Today()
    local from = FT.DayStart and FT.DayStart(FT.Day()) or (time() - 86400)
    local spent, sold, made = 0, 0, 0
    for _, e in ipairs(FT.Journal and FT.Journal.Events() or {}) do
        if e.t >= from then
            if e.k == "B" then spent = spent + (e.v or 0)
            elseif e.k == "S" then
                local net = (e.v or 0) - (e.f or 0)
                sold = sold + net
                local paid = FT.Paid and FT.Paid(e.id)
                if paid and paid.unit then made = made + net - paid.unit * (e.q or 1) end
            end
        end
    end
    return spent, sold, made
end

---------------------------------------------------------------------------
-- The sniper: a read of the browse list every 30 seconds while Flip is open at the auction house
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
    if not F.Shown() then return end
    if F.Waiting() then return end
    if GetTime() - lastStart < F.every then return end
    lastStart = GetTime()
    FT.Scanner.StartSnipe()
end
-- (ticking only while the auction house is open)
FT.On("AUCTION_HOUSE_SHOW", function()
    if not F.ticker then F.ticker = FT.Ticker(1, function() local ok, err = pcall(F.Step) if not ok then FT.Debug("flip:", err) end end) end
end)
FT.On("AUCTION_HOUSE_CLOSED", function()
    if F.ticker then F.ticker:Cancel() F.ticker = nil end
    F.every = F.EVERY
end)
-- the server asked us to slow down: half the pace (back to 30 seconds after a read that worked)
FT.On("FT_SNIPE_READ", function() F.every = F.EVERY end)
FT.On("FT_SCAN_FAILED", function(mode) if mode == "full" and FT.Scanner and FT.Scanner.wasSnipe then F.every = math.min(F.EVERY_MAX, F.every * 2) end end)
function F.SinceRead()
    local read = FT.Scanner and FT.Scanner.lastBrowse
    return read and (time() - read.t) or nil
end
