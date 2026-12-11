-- Wolf: how much really sells. The game tells no one's sales, so they're told from the listings: two looks at the
-- same item (a few seconds to a few hours apart), seller by seller and price by price:
--  * fewer at the same price by the same seller: bought (an auction is cancelled whole, a stack is bought in part);
--  * a seller's listing gone and the same seller listing anew (another price): cancelled and listed again - no sale;
--  * gone with less time left than went by: expired - no sale;
--  * gone otherwise: bought (or cancelled for good: the estimate counts that as a sale);
--  * what was listed anew: more supply.
-- Kept day by day per item: sold, what they sold for, how long the item was watched; the rate per day is what was
-- seen sold over the hours watched. The looks come from the searches of an item (live prices, My items, what you open
-- or search) and, for the items that matter to you, the deep full scan.
local ADDON, FT = ...

local Sa = {}
FT.Sales = Sa

local MAX_GAP = 6 * 3600 -- looks further apart than this aren't compared (too much can happen between them)
local KEEP_DAYS = 14
local MIN_WATCH = 3600   -- a rate needs an hour watched at least
-- what a day keeps, in the order it's saved
local FIELDS = { "sold", "value", "watched", "relisted", "expired", "added" }

local last = {}  -- itemID -> the previous look this session: { t, kind, groups, partial, maxP }
local cache = {} -- itemID -> its days: { [day] = { sold, value, watched, relisted, expired, added } }

local Enc, Dec = FT.Hist.Enc, FT.Hist.Dec

-- the sellers of a listing as one key: names sorted, and "+N" for those the game didn't name
function Sa.OwnersKey(owners, total)
    local names = {}
    if type(owners) == "string" then owners = { owners } end
    for _, name in ipairs(type(owners) == "table" and owners or {}) do
        if type(name) == "string" and name ~= "" then names[#names + 1] = name end
    end
    table.sort(names)
    local key = table.concat(names, ",")
    local unnamed = type(total) == "number" and total - #names or 0
    if unnamed > 0 then key = key .. "+" .. unnamed end
    return key
end

-- the most time a listing has left (its seconds, or the most of its band; nil: unknown)
function Sa.TimeLeft(info)
    if type(info) ~= "table" then return nil end
    if type(info.timeLeftSeconds) == "number" then return info.timeLeftSeconds end
    if info.timeLeft == nil then return nil end
    return FT.AHAct.BAND_MOST[info.timeLeft]
end

---------------------------------------------------------------------------
-- Day by day: r.sales[id] = "day,sold,value,watched,relisted,expired,added;..." (base 36)
---------------------------------------------------------------------------
local function Store()
    local r = FT.R()
    r.sales = r.sales or {}
    return r.sales
end

local function NewDay()
    local x = {}
    for _, field in ipairs(FIELDS) do x[field] = 0 end
    return x
end

local DAY_PATTERN = "^(%w+)" .. ("(,%w*)"):rep(#FIELDS) .. "$"
local function Parse(text)
    local days = {}
    if type(text) ~= "string" then return days end
    for record in text:gmatch("([^;]+);") do
        local found = { record:match(DAY_PATTERN) }
        if found[1] then
            local x = {}
            for i, field in ipairs(FIELDS) do x[field] = Dec(found[i + 1]:sub(2)) or 0 end
            days[Dec(found[1])] = x
        end
    end
    return days
end

local function Days(itemID)
    local days = cache[itemID]
    if not days then
        days = Parse(Store()[itemID])
        cache[itemID] = days
    end
    return days
end

-- the item's days written back, those older than KEEP_DAYS let go
local function Save(itemID, days)
    local from = FT.Day() - KEEP_DAYS + 1
    local kept = {}
    for day in pairs(days) do
        if day < from then days[day] = nil else kept[#kept + 1] = day end
    end
    table.sort(kept)
    local out = {}
    for _, day in ipairs(kept) do
        local values = { Enc(day) }
        for _, field in ipairs(FIELDS) do values[#values + 1] = Enc(days[day][field]) end
        out[#out + 1] = table.concat(values, ",") .. ";"
    end
    Store()[itemID] = out[1] and table.concat(out) or nil
end

---------------------------------------------------------------------------
-- Comparing two looks
---------------------------------------------------------------------------
-- the names in a sellers key into a set (the "+N" the game didn't name left out)
local function Names(key, into)
    if type(key) ~= "string" or key == "" then return into end
    for name in key:gsub("%+%d+$", ""):gmatch("[^,]+") do into[name] = true end
    return into
end

-- rows ({ p, q, o, tl }) -> price -> { q, names (a set), tl (the longest time left there; nil: unknown) }. By price,
-- not by seller: goods that stack come a row per price, several sellers in it.
local function Groups(rows)
    local byPrice = {}
    for _, row in ipairs(rows) do
        if row.p and row.q and row.q > 0 then
            local g = byPrice[row.p]
            if not g then
                g = { q = 0, names = {}, tl = row.tl }
                byPrice[row.p] = g
            else
                g.tl = (g.tl and row.tl) and math.max(g.tl, row.tl) or nil
            end
            g.q = g.q + row.q
            Names(row.o, g.names)
        end
    end
    return byPrice
end

-- what was listed anew in look b (up to the price `cut`), put to its sellers - those new at that price, else all of
-- it: seller -> how many; and how many in all
local function ListedAnew(a, b, cut)
    local bySeller, total = {}, 0
    for p, g in pairs(b.groups) do
        local before = a.groups[p]
        local more = p <= cut and g.q - (before and before.q or 0) or 0
        if more > 0 then
            total = total + more
            local who = {}
            for name in pairs(g.names) do
                if not (before and before.names[name]) then who[#who + 1] = name end
            end
            if not who[1] then
                for name in pairs(g.names) do who[#who + 1] = name end
            end
            for _, name in ipairs(who) do bySeller[name] = (bySeller[name] or 0) + more / #who end
        end
    end
    return bySeller, total
end

-- What happened between look a and look b, `gap` seconds apart: sold, their value, relisted, expired, added. Price
-- by price: what was listed anew is put to its sellers; fewer at a price - expired when its time ran out, moved as
-- far as its sellers listed anew elsewhere, the rest bought. (Checked against the usual cases: a stack bought in
-- part, an undercut, a seller joining or leaving a price, part moved cheaper, all bought.)
local function Compare(a, b, gap)
    -- a look cut short (more listings than its pages) counts only up to its dearest price
    local cut = math.min(a.partial and a.maxP or math.huge, b.partial and b.maxP or math.huge)
    local fresh, newQ = ListedAnew(a, b, cut)
    local sold, value, relisted, expired = 0, 0, 0, 0
    for p, g in pairs(a.groups) do
        local now = b.groups[p]
        local less = p <= cut and g.q - (now and now.q or 0) or 0
        if less > 0 then
            if not now and g.tl and g.tl <= gap + 60 then
                expired = expired + less
            elseif next(g.names) then
                -- what its sellers listed anew elsewhere was moved, not bought
                local moved = 0
                for name in pairs(g.names) do
                    local f = fresh[name]
                    if f and f > 0 and moved < less then
                        local take = math.min(f, less - moved)
                        fresh[name], moved = f - take, moved + take
                    end
                end
                local bought = less - moved
                relisted, sold, value = relisted + moved, sold + bought, value + bought * p
            end
            -- (no seller named: nobody to tell by - left out)
        end
    end
    local function Whole(x) return math.floor(x + 0.5) end
    return Whole(sold), value, Whole(relisted), expired, Whole(math.max(0, newQ - relisted))
end

-- One look at an item's listings: rows = { { p = unit price, q = how many, o = OwnersKey, tl = time left }, ... }
-- (empty: none listed). kind: "search" or "full" - only looks of one kind are compared (a full scan lists auction by
-- auction, a search of goods that stack by price). partial: more listings than were read.
function Sa.Observe(itemID, rows, t, partial, kind)
    if not itemID or type(rows) ~= "table" or not FT.db then return end
    t = t or time()
    local before = last[itemID]
    if before and t <= before.t then return end -- older than what we have
    local maxP = 0
    for _, row in ipairs(rows) do maxP = math.max(maxP, row.p or 0) end
    local look = { t = t, kind = kind or "search", groups = Groups(rows), partial = partial and true or false, maxP = maxP }
    last[itemID] = look
    if not before or before.kind ~= look.kind then return end
    local gap = t - before.t
    if gap > MAX_GAP then return end
    local sold, value, relisted, expired, added = Compare(before, look, gap)
    local days = Days(itemID)
    local day = FT.Day(t)
    local x = days[day] or NewDay()
    days[day] = x
    x.sold, x.value, x.watched = x.sold + sold, x.value + math.floor(value + 0.5), x.watched + gap
    x.relisted, x.expired, x.added = x.relisted + relisted, x.expired + expired, x.added + added
    Save(itemID, days)
    if sold > 0 or relisted > 0 then
        FT.Debug("sales:", FT.Name(itemID) or itemID, "sold", sold, "relisted", relisted, "expired", expired, "new", added,
            "in", gap, "s")
    end
end

---------------------------------------------------------------------------
-- What sells
---------------------------------------------------------------------------
-- Over the last `days` (7): { perDay, sold, avgPrice (what they sold for), hours (watched), relisted, expired, added,
-- short (under a day watched) }; nil while the item was watched under an hour
local function RateOf(days, n)
    local from = FT.Day() - (n or 7) + 1
    local sum = NewDay()
    for day, x in pairs(days) do
        if day >= from then
            for _, field in ipairs(FIELDS) do sum[field] = sum[field] + (x[field] or 0) end
        end
    end
    if sum.watched < MIN_WATCH then return nil end
    -- (Update 69) under a day watched, no stretching it to a day: 5 sold in 2 hours is "5 a day", not 60
    local daysWatched = math.max(sum.watched, 86400) / 86400
    return {
        perDay = sum.sold / daysWatched, sold = sum.sold, short = sum.watched < 86400,
        avgPrice = sum.sold > 0 and sum.value / sum.sold or nil, hours = sum.watched / 3600,
        relisted = sum.relisted, expired = sum.expired, added = sum.added,
    }
end

-- the feed's sales (Sources/Feed.lua) when they cover more hours than ours
local function Better(own, feed)
    if feed and (not own or (feed.hours or 0) > (own.hours or 0)) then return feed end
    return own
end

-- (Update 128, calls that follow the price) supply pressure, dated: "up" (selling out: under half as much expired as
-- sold), "down" (5x or more expired unsold than sold), or nil; and the day it's from. Today's from what Wolf saw sell
-- and expire (6 hours watched at least, 5 sold or expired), else the price robot's last whole day while that day is
-- yesterday; an older one has lapsed: a flag says what happened, not what happened once.
local PRESS_WATCH, PRESS_MIN = 6 * 3600, 5
function Sa.Pressure(itemID)
    if not itemID then return nil end
    local today = FT.Day()
    local x = FT.db and Days(itemID)[today]
    if x and (x.watched or 0) >= PRESS_WATCH and (x.sold or 0) + (x.expired or 0) >= PRESS_MIN then
        if x.expired >= math.max(1, x.sold) * 5 then return "down", today end
        if x.sold > 0 and x.expired < x.sold / 2 then return "up", today end
        return nil, today
    end
    local F = FT.Feed
    local press = F and F.Pressure and F.Pressure(itemID)
    local ft = F and F.Time and F.Time()
    if not (press and ft) then return nil end
    local day = FT.Day(ft) - 1 -- (the robot's last whole day: the one before its snapshot)
    if day < today - 1 then return nil end
    return press, day
end
-- the day as a word: "today", "yesterday"
function Sa.PressureWhen(day)
    local d = FT.Day() - (day or 0)
    return d <= 0 and FT.L["today"] or FT.L["yesterday"]
end

function Sa.Rate(itemID, days)
    if not itemID or not FT.db then return nil end
    return Better(RateOf(Days(itemID), days), FT.Feed and FT.Feed.Rate(itemID))
end

-- what sells at either auction house (House.lua): the other one's as it was saved
function Sa.RateIn(house, itemID, days)
    if house == FT.house then return Sa.Rate(itemID, days) end
    if not itemID or not FT.db then return nil end
    local feed = FT.Feed and FT.Feed.Rate(itemID, house)
    local there = FT.db.realms[FT.HouseKey(house)]
    local saved = there and there.sales and there.sales[itemID]
    if not saved then return feed end
    return Better(RateOf(Parse(saved), days), feed)
end

-- a rate's number: whole from 10 up, one decimal under
local function PerDayNumber(v)
    if v >= 10 then return FT.Num(math.floor(v + 0.5)) end
    return ("%.1f"):format(v)
end

-- "12 a day" (a decimal under 10), for the pages; watched under a day: "sold 5 in the last 7h"
function Sa.PerDayText(rate)
    if not rate then return nil end
    if rate.short then
        return FT.L["sold %s in the last %dh"]:format(FT.Num(math.floor(rate.sold + 0.5)), math.max(1, math.floor((rate.hours or 1) + 0.5)))
    end
    return FT.L["%s a day"]:format(PerDayNumber(rate.perDay))
end

-- the same in a sentence: "sells 12 a day", "sold 5 in the last 7h"
function Sa.SellsText(rate)
    if not rate then return nil end
    if rate.short then return Sa.PerDayText(rate) end
    return FT.L["sells %s a day"]:format(PerDayNumber(rate.perDay))
end

FT.On("FT_DATA_CLEARED", function()
    wipe(last)
    wipe(cache)
end)
-- items long gone from the auction house left the history (FT.Hist.DropUnseen)
FT.On("FT_ITEMS_DROPPED", function(ids)
    for id in pairs(ids or {}) do last[id], cache[id] = nil, nil end
end)
-- one set per auction house (an item window may look at the other one for a moment)
local byHouse, houseNow = {}, nil
local function UseHouse()
    local key = FT.houseKey or "?"
    if key == houseNow then return end
    if houseNow then byHouse[houseNow] = { last = last, cache = cache } end
    local kept = byHouse[key] or {}
    last, cache, houseNow = kept.last or {}, kept.cache or {}, key
end
FT.On("FT_HOUSE_CHANGED", UseHouse)
FT.On("FT_HOUSE_USE", UseHouse)
