-- Wolf: the sniper (Update 128, Jay: "rework the entire wolf tab to a snipe tab where instead of Wolf showing what to
-- snipe the person can put the item they want... it just needs to scan fast enough on the item the player picks so
-- they can buy it"). The player picks the items and the most to pay for each; while Snipe is on at the auction
-- house, Wolf searches them one after the other as fast as the server takes searches (the loop every working
-- sniper runs - tools/study/flip.md: search, read, again; back off when the server drops one; step aside the moment
-- you search, buy or post yourself). A listing at or under the most to pay is a hit: it goes to the top of the Snipe
-- tab and one press of Buy (or the Next key) buys it. The game wants a key press or a click for every purchase: no
-- addon buys on its own.
local _, FT = ...
local L = FT.L

local SN = {}
FT.Snipe = SN

SN.GAP = 0.25          -- seconds between searches while the server takes them
SN.SLOW_GAP = 3        -- after the server dropped one: this slow, for SLOW_FOR
SN.SLOW_FOR = 60
SN.YIELD = 4           -- seconds after your own search, buy or post before the next of ours
SN.MAX_ITEMS = 12

-- the list: { [itemID] = { max = copper, t = when added } } (account-wide: a sniper's list goes with you)
function SN.List()
    if not FT.db then return {} end
    FT.db.snipe = type(FT.db.snipe) == "table" and FT.db.snipe or {}
    return FT.db.snipe
end
function SN.Count()
    local n = 0
    for _ in pairs(SN.List()) do n = n + 1 end
    return n
end
function SN.Ids()
    local ids = {}
    for id in pairs(SN.List()) do ids[#ids + 1] = id end
    table.sort(ids)
    return ids
end

-- the most to pay Wolf starts you at: its usual price on the snipers' curve (a cheap item needs a deep cut to be
-- worth the click; a dear one a small one), never more than a vendor-floor deal is worth. You change it.
local CURVE = { { 1000, 0.50 }, { 10000, 0.70 }, { 100000, 0.80 }, { 500000, 0.85 } }
local function Share(usual)
    if usual <= CURVE[1][1] then return CURVE[1][2] end
    for i = 2, #CURVE do
        local a, b = CURVE[i - 1], CURVE[i]
        if usual <= b[1] then return a[2] + (b[2] - a[2]) * (usual - a[1]) / (b[1] - a[1]) end
    end
    return CURVE[#CURVE][2]
end
function SN.Suggest(id)
    local s = FT.An and FT.An.Stats(id)
    local usual = (s and (s.avg or s.price)) or FT.Price(id)
    if not usual or usual <= 0 then return nil end
    return math.max(1, math.floor(usual * Share(usual)))
end

function SN.Add(id, max)
    id = tonumber(id)
    if not id then return false end
    local list = SN.List()
    if not list[id] and SN.Count() >= SN.MAX_ITEMS then return false end
    max = tonumber(max) or (list[id] and list[id].max) or SN.Suggest(id) or 0
    list[id] = { max = math.max(0, math.floor(max)), t = (list[id] and list[id].t) or time() }
    SN.hits[id] = nil
    FT.Fire("FT_SNIPE_CHANGED")
    return true
end
-- (Update 128, Jay: "they go in, put in item, and then hit snipe and it pulls up the listings and does fast refreshes")
-- the one item being sniped: picking another replaces it
function SN.Target()
    local ids = SN.Ids()
    return ids[1], ids[1] and SN.List()[ids[1]]
end
function SN.Snipe(id, max)
    for x in pairs(SN.List()) do if x ~= id then SN.Remove(x) end end
    if not SN.Add(id, max) then return false end
    if not SN.Running() then SN.Start() end
    return true
end
function SN.Remove(id)
    SN.List()[id] = nil
    SN.hits[id] = nil
    SN.seen[id] = nil
    SN.rows[id] = nil
    FT.Fire("FT_SNIPE_CHANGED")
end

-- what a search found: { [id] = { price (cheapest at or under the most), qty (how many at or under), max, t } }
SN.hits, SN.seen, SN.rows = {}, {}, {} -- seen: { [id] = { low (cheapest listed), n (listings), t } }; rows: listings
function SN.OnResult(id, rows, n)
    local x = SN.List()[id]
    SN.rounds = (SN.rounds or 0) + 1
    if not x then return end
    local low, under, qty = nil, nil, 0
    for _, r in ipairs(rows or {}) do
        if r.p and (not low or r.p < low) then low = r.p end
        if r.p and r.p <= x.max then
            qty = qty + (r.q or 1)
            if not under or r.p < under then under = r.p end
        end
    end
    SN.seen[id] = { low = low, n = n or #(rows or {}), t = GetTime() }
    -- every listing, cheapest first (the tab shows them)
    local sorted = {}
    for _, r in ipairs(rows or {}) do if r.p then sorted[#sorted + 1] = { p = r.p, q = r.q or 1 } end end
    table.sort(sorted, function(a, b) return a.p < b.p end)
    SN.rows[id] = sorted
    local was = SN.hits[id]
    if under then
        SN.hits[id] = { id = id, price = under, qty = qty, max = x.max, t = GetTime() }
    else
        SN.hits[id] = nil
    end
    if (was == nil) ~= (SN.hits[id] == nil) or (was and SN.hits[id] and was.price ~= SN.hits[id].price) then
        FT.Fire("FT_SNIPE_HITS")
    else
        FT.Fire("FT_SNIPE_SEEN", id)
    end
end
-- a purchase took some: what's left under the most is searched again at once
function SN.Bought(id)
    if SN.hits[id] then SN.hits[id] = nil; FT.Fire("FT_SNIPE_HITS") end
    SN.nextId = id
end

---------------------------------------------------------------------------
-- The loop
---------------------------------------------------------------------------
local ticker, turn, lastAt, slowUntil = nil, 0, 0, 0
function SN.Running() return ticker ~= nil end
function SN.Dropped() slowUntil = GetTime() + SN.SLOW_FOR end

local function YourTurn()
    local S = FT.Scanner
    if S and S.otherAt and GetTime() - S.otherAt < SN.YIELD then return true end
    if S and S.AHBusy and S.AHBusy() then return true end -- (the game's own buy or sell window is up)
    if FT.Buy and FT.Buy.Busy and FT.Buy.Busy() then return true end
    if FT.Sell and FT.Sell.Busy and FT.Sell.Busy() then return true end
    return false
end

local function Tick()
    if not FT.ahOpen then return SN.Stop() end
    local S = FT.Scanner
    if not S or S.mode or YourTurn() then return end
    local gap = GetTime() < slowUntil and SN.SLOW_GAP or SN.GAP
    if GetTime() - lastAt < gap or (S.SnipeBusy and S.SnipeBusy()) then return end
    local ids = SN.Ids()
    if #ids == 0 then return SN.Stop() end
    local id = SN.nextId
    if id and SN.List()[id] then SN.nextId = nil else
        turn = turn % #ids + 1
        id = ids[turn]
    end
    if S.SnipeAsk(id) then lastAt = GetTime() end
end

function SN.Start()
    if ticker or not FT.ahOpen or SN.Count() == 0 then return false end
    SN.rounds, SN.startedAt = 0, GetTime()
    ticker = FT.Ticker(0.1, Tick)
    FT.Fire("FT_SNIPE_STATE", true)
    return true
end
function SN.Stop()
    if not ticker then return end
    ticker:Cancel()
    ticker = nil
    FT.Fire("FT_SNIPE_STATE", false)
end
function SN.Toggle() if ticker then SN.Stop() else SN.Start() end end

-- searches a second while it runs (for the tab's line)
function SN.Pace()
    if not ticker or not SN.startedAt then return nil end
    local secs = GetTime() - SN.startedAt
    if secs < 2 then return nil end
    return (SN.rounds or 0) / secs
end

-- (leaving: nothing of this visit's listings shows on the next one)
FT.On("AUCTION_HOUSE_CLOSED", function() SN.Stop(); wipe(SN.hits); wipe(SN.rows); wipe(SN.seen) end)
FT.On("FT_AH_BOUGHT", function(id) if id then SN.Bought(id) end end)
