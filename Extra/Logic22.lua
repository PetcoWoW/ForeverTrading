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

SN.GAP = 0.25          -- seconds between searches while the minute's budget has plenty of room
-- (Update 129) the server takes 100 searches a minute (FT.Scanner.BUDGET keeps Wolf at 90): once a third of the minute's
-- budget is used, searches go one per STEADY seconds - spread out, every one counts, none dropped
SN.STEADY = 60 / 90
SN.SLOW_GAP = 3        -- after the server dropped one: this slow, for SLOW_FOR
SN.SLOW_FOR = 60
SN.YIELD = 4           -- seconds after your own search, buy or post before the next of ours
SN.HOLD = 3            -- (Update 129, from AHSentinel) after a new hit: no search for this long, the server's for your Buy
SN.HOLD_AGAIN = 1.5    -- the same hit found again: this long
SN.NO_ANSWER = 3       -- this many searches of the timer's in a row unanswered: they need a press (Forever may want one)
SN.RETRY_TIMER = 20    -- while they do: the timer tries one again this often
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
    if SN.area then SN.OneItem() end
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
-- the most to pay for an item the sniper searches: the one item's (yours), else the area's (Wolf's)
function SN.MaxFor(id)
    local x = SN.List()[id]
    if x then return x end
    local m = SN.area and SN.areaMax[id]
    return m and { max = m } or nil
end
function SN.OnResult(id, rows, n)
    local x = SN.MaxFor(id)
    SN.rounds = (SN.rounds or 0) + 1
    SN.Answered()
    if SN.area then SN.dips[id] = nil end -- (its listings are in: the dip is checked)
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
        SN.hits[id] = { id = id, price = under, qty = qty, max = x.max, t = GetTime(), low = low }
        -- (Update 129) the server's next moment is for your Buy, not our next search
        local same = was and was.price == under and was.qty == qty
        SN.holdUntil = GetTime() + (same and SN.HOLD_AGAIN or SN.HOLD)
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
-- (Update 129) An area: Wolf watches a whole kind of item at once (Jay: "scan parts of the market... once I spot an
-- active item, switch to focused sniping"). One search asks the cheapest price of up to 100 items (the game's
-- SearchForItemKeys, the way Point Blank Sniper's keys mode does it); an item listed under Wolf's price for it is a
-- dip, and its listings are searched next (focused) - a listing at or under the price is a hit, bought with Buy.
---------------------------------------------------------------------------
SN.AREAS = {
    { "cloth", L["Cloth"], 7, 5 }, { "herbs", L["Herbs"], 7, 9 }, { "metal", L["Metal and stone"], 7, 7 },
    { "leather", L["Leather"], 7, 6 }, { "enchanting", L["Enchanting"], 7, 12 }, { "elemental", L["Elemental"], 7, 10 },
    { "cooking", L["Meat and fish"], 7, 8 }, { "consumables", L["Potions, elixirs and food"], 0 },
    { "goods", L["All trade goods"], 7 },
}
SN.AREA_MAX = 300      -- the items an area watches: its busiest (300 is three searches a sweep)
SN.PER_SEARCH = 100
SN.areaMax, SN.dips = {}, {}
local areaIds, sweepAt = {}, 1
function SN.AreaOf(key)
    for _, a in ipairs(SN.AREAS) do if a[1] == key then return a end end
    return nil
end
-- the price an area's item is worth buying under: its normal price on the snipers' curve - and the normal price is
-- one Wolf trusts (ProfitProphet's guard against one seller faking a market): three days of prices or more, and the
-- lower of this week's and the longer average
function SN.AreaPrice(id)
    local st = FT.An and FT.An.Stats(id)
    if not (st and st.avg and (st.avgN or 0) >= 3 and not st.avgFair) then return nil end
    local usual = math.min(st.avg, st.avgLong or st.avg)
    if usual <= 0 then return nil end
    return math.max(1, math.floor(usual * Share(usual))), usual
end
-- the area's items: market rows of its kind with a price Wolf trusts, the busiest first
function SN.AreaItems(key)
    local a = SN.AreaOf(key)
    local out = {}
    if not (a and FT.Market and FT.Market.Rows) then return out end
    local cand = {}
    for _, r in ipairs(FT.Market.Rows() or {}) do
        if r.cls == a[3] and (not a[4] or r.sub == a[4]) and (not FT.Tradeable or FT.Tradeable(r.id)) then
            local max, usual = SN.AreaPrice(r.id)
            if max then
                local rate = FT.Sales and FT.Sales.Rate(r.id)
                cand[#cand + 1] = { id = r.id, max = max, usual = usual, w = (rate and rate.perDay or 0) * usual }
            end
        end
    end
    table.sort(cand, function(x, y) if x.w ~= y.w then return x.w > y.w end return x.id < y.id end)
    for i = 1, math.min(#cand, SN.AREA_MAX) do out[i] = cand[i] end
    return out
end
function SN.Area(key)
    if not key then return nil end
    wipe(SN.areaMax); wipe(SN.dips); wipe(areaIds)
    for x in pairs(SN.List()) do SN.Remove(x) end
    local items = SN.AreaItems(key)
    if #items == 0 then SN.area = nil; return false end
    SN.area, SN.usual = key, {}
    for i, x in ipairs(items) do areaIds[i], SN.areaMax[x.id], SN.usual[x.id] = x.id, x.max, x.usual end
    sweepAt = 1
    if FT.db then FT.db.snipeArea = key end
    FT.Fire("FT_SNIPE_CHANGED")
    if not SN.Running() then SN.Start() end
    return true
end
function SN.AreaCount() return #areaIds end
-- one sweep's answer: each item's cheapest listing (browse rows: itemKey, minPrice)
function SN.OnSweep(rows)
    if not SN.area then return end
    SN.rounds = (SN.rounds or 0) + 1
    SN.sweeps = (SN.sweeps or 0) + 1
    SN.Answered()
    for _, r in ipairs(rows or {}) do
        local id = r.itemKey and r.itemKey.itemID
        local max = id and SN.areaMax[id]
        if max and r.minPrice and r.minPrice > 0 then
            SN.seen[id] = { low = r.minPrice, n = r.totalQuantity, t = GetTime() }
            if r.minPrice <= max then
                if not SN.dips[id] and not SN.hits[id] then SN.dips[id] = { low = r.minPrice, t = GetTime() } end
            else
                SN.dips[id] = nil
                if SN.hits[id] then SN.hits[id] = nil; SN.rows[id] = nil; FT.Fire("FT_SNIPE_HITS") end
            end
        end
    end
    FT.Fire("FT_SNIPE_SEEN")
end
-- the next dip to look at: the deepest under its price
-- (one asked and not answered in 6 seconds waits; asked twice without an answer, it's dropped till the next sweep)
local function NextDip()
    local best, bestCut
    local now = GetTime()
    for id, d in pairs(SN.dips) do
        if (d.tries or 0) >= 2 and now - (d.asked or 0) >= 6 then
            SN.dips[id] = nil
        elseif not (d.asked and now - d.asked < 6) then
            local cut = d.low / math.max(SN.areaMax[id] or 1, 1)
            if not best or cut < bestCut then best, bestCut = id, cut end
        end
    end
    return best
end
local function NextKeys()
    local keys = {}
    local n = #areaIds
    if n == 0 then return keys end
    if sweepAt > n then sweepAt = 1 end
    local last = math.min(n, sweepAt + SN.PER_SEARCH - 1)
    for i = sweepAt, last do
        local id = areaIds[i]
        keys[#keys + 1] = FT.Scanner.KeyFor and FT.Scanner.KeyFor(id) or { itemID = id }
    end
    sweepAt = last + 1
    return keys
end

---------------------------------------------------------------------------
-- The loop
---------------------------------------------------------------------------
local ticker, turn, lastAt, slowUntil = nil, 0, 0, 0
local unanswered, needsAt = 0, 0
SN.holdUntil = 0
function SN.Running() return ticker ~= nil end
function SN.Dropped() slowUntil = GetTime() + SN.SLOW_FOR end
-- (Update 129) searches of the timer's the server never answered (AHSentinel saw Forever answer some only after a
-- key press): past NO_ANSWER in a row, a press sends them (Buy, or the mouse wheel over it)
function SN.Answered() unanswered = 0; SN.needsPress = false end
function SN.Unanswered(pressed)
    if pressed then return end
    unanswered = unanswered + 1
    if unanswered >= SN.NO_ANSWER and not SN.needsPress then
        SN.needsPress, needsAt = true, GetTime()
        FT.Fire("FT_SNIPE_SEEN")
    end
end

local function YourTurn()
    local S = FT.Scanner
    if S and S.otherAt and GetTime() - S.otherAt < SN.YIELD then return true end
    if S and S.AHBusy and S.AHBusy() then return true end -- (the game's own buy or sell window is up)
    if FT.Buy and FT.Buy.Busy and FT.Buy.Busy() then return true end
    if FT.Sell and FT.Sell.Busy and FT.Sell.Busy() then return true end
    return false
end

-- the gap before the next search: fast while the minute's budget has room, spread out once it's being used
function SN.Gap()
    if GetTime() < slowUntil then return SN.SLOW_GAP end
    local S = FT.Scanner
    local used = S and S.Spent and S.Spent() or 0
    return used < (S and S.BUDGET or 90) / 3 and SN.GAP or SN.STEADY
end

-- (Update 132, Jay okayed: "one group sweep added to the player's own press in Wolf's windows") a group on the move
-- (falling or listings piling up) is read whole, one search for up to 100 of its items, on one of your own presses
-- here - never on the timer, at most once a minute. Its prices go into Wolf's and out to every Wolf on the server,
-- so the crash line and Today's chart are minutes fresh where it matters. Wolf never searches on its own for it.
local GROUP_EVERY = 60
local groupAt = 0
local function GroupSweep(pressed)
    if not pressed or GetTime() - groupAt < GROUP_EVERY then return false end
    local E, S, F = FT.Engine, FT.Scanner, FT.Feed
    if not (E and E.Movers and S and S.KeyFor and F and F.ReadIDs) then return false end
    local m = E.Movers(1)[1]
    if not (m and (m.state == "falling" or m.state == "watching")) then return false end
    local keys = {}
    for id in pairs(F.ReadIDs()) do
        if E.Group(id) == m.key then
            local k = S.KeyFor(id)
            if k then keys[#keys + 1] = k end
            if #keys >= 100 then break end
        end
    end
    if #keys < 5 then return false end
    if S.SweepAsk(keys, pressed, "group") then
        groupAt = GetTime()
        return true
    end
    return false
end
SN.GroupSweep = GroupSweep

-- the next search: a dip's listings first, then the area's next hundred; or the one item
local function Send(pressed)
    local S = FT.Scanner
    if GroupSweep(pressed) then return true end
    if SN.area then
        local dip = NextDip()
        if dip then
            if S.SnipeAsk(dip, pressed) then
                local d = SN.dips[dip]
                d.asked, d.tries = GetTime(), (d.tries or 0) + 1
                return true
            end
            return false
        end
        local keys = NextKeys()
        return #keys > 0 and S.SweepAsk(keys, pressed) or false
    end
    local ids = SN.Ids()
    if #ids == 0 then return false end
    local id = SN.nextId
    if id and SN.List()[id] then SN.nextId = nil else
        turn = turn % #ids + 1
        id = ids[turn]
    end
    return S.SnipeAsk(id, pressed)
end

local function Tick()
    if not FT.ahOpen then return SN.Stop() end
    local S = FT.Scanner
    if not S or S.mode or YourTurn() then return end
    if not SN.area and SN.Count() == 0 then return SN.Stop() end
    local now = GetTime()
    if now < SN.holdUntil then return end
    if SN.needsPress and now - needsAt < SN.RETRY_TIMER then return end -- (a press sends them; the timer tries now and then)
    if now - lastAt < SN.Gap() or S.SnipeBusy() then return end
    if SN.needsPress then needsAt = now end
    if Send(false) then lastAt = now end
end

-- (Update 129, from AHSentinel's wheel) a press with nothing to buy: the next search goes now - the server's
-- budget and readiness still decide, the timer's gap doesn't
function SN.PressSearch()
    if not (ticker and FT.ahOpen) then return false end
    local S = FT.Scanner
    if not S or S.mode or S.SnipeBusy() then return false end
    if Send(true) then lastAt = GetTime(); return true end
    return false
end

function SN.Start()
    if ticker or not FT.ahOpen or (SN.Count() == 0 and not SN.area) then return false end
    SN.rounds, SN.sweeps, SN.startedAt = 0, 0, GetTime()
    unanswered, SN.needsPress = 0, false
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
-- back to one item: the area's watch ends
function SN.OneItem()
    SN.area = nil
    wipe(SN.areaMax); wipe(SN.dips); wipe(areaIds)
    if FT.db then FT.db.snipeArea = nil end
end

-- searches a second while it runs (for the tab's line)
function SN.Pace()
    if not ticker or not SN.startedAt then return nil end
    local secs = GetTime() - SN.startedAt
    if secs < 2 then return nil end
    return (SN.rounds or 0) / secs
end

-- (leaving: nothing of this visit's listings shows on the next one)
FT.On("AUCTION_HOUSE_CLOSED", function() SN.Stop(); wipe(SN.hits); wipe(SN.rows); wipe(SN.seen); wipe(SN.dips) end)
FT.On("FT_AH_BOUGHT", function(id) if id then SN.Bought(id) end end)
