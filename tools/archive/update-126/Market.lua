-- Wolf: the whole market at a glance. Written for Wolf (Dec 2026, the standalone rewrite).
-- Every item seen at the auction house (by Wolf's scans and the price feed, and by Auctionator for what only it
-- saw): its price, how it moved in a day and in a week, the top movers, the market's mood, the watchlist.
local ADDON, FT = ...
local L = FT.L

local M = {}
FT.Market = M

local SPARK_DAYS = 14   -- the little chart's days
local FULL_EVERY = 600  -- every item read again at least this often (prices age, Auctionator's days move on)

-- A row: { id, price, ch1 (the day's change), ch7 (the week's), qty (listed), days (with a price, of the last two
-- weeks), lastDay, cls, sub, gone, sd (the day it was made for), atr (from Auctionator's data), spark (read when
-- asked) }
local rows, byID = nil, {}
local building, again = false, nil
local builtAt, builtDay = 0, nil
-- a mover needs prices on 3 days, fewer while the market itself was seen on fewer (a new market, or only Wolf's
-- scans); and the day the whole market was last seen (both set at each build)
local needDays, marketDay = 3, nil

---------------------------------------------------------------------------
-- The little chart of a row: worked out when read, let go when nothing holds it
-- (95.14, Jay: "on login Wolf takes up too much memory") every row carried its two weeks from login on (~5 MB of
-- the market's 11), though only the rows on screen and a deal's quick look read them
---------------------------------------------------------------------------
-- its price on a day: the day's lowest, else its highest
local NONE = {}
local function AuctionatorDay(e, dayKey)
    return (e.l or NONE)[dayKey] or (e.h or NONE)[dayKey]
end

local sparkDays, sparkCloses = {}, {}
function M.SparkOf(r)
    local today, spark = FT.Day(), {}
    local first = today - SPARK_DAYS
    if r.atr then
        local db = FT.Atr and FT.Atr.DB and FT.Atr.DB()
        local e = db and db[tostring(r.id)]
        if type(e) == "table" then
            for day = first, today do spark[#spark + 1] = AuctionatorDay(e, tostring(day)) end
        end
    else
        -- (Update 119, the lag) the closes into two arrays used again and again: H.Recent made a table a day (~21 KB an
        -- item), and the deal finder reads every item's spark at login
        local n = FT.Hist.Closes(r.id, SPARK_DAYS + 1, sparkDays, sparkCloses)
        for i = 1, n do
            if sparkDays[i] >= first then spark[#spark + 1] = sparkCloses[i] end
        end
    end
    -- (today's price is the newest point)
    if spark[1] and r.lastDay == today then spark[#spark] = r.price end
    return spark
end

local sparks = setmetatable({}, { __mode = "kv" })
-- (Update 120, the memory) a row keeps 7 fields (8 slots): its class and subclass (one number an item) and quality
-- live beside the rows, read through the row by name - a row of 11 took 16 slots, twice the memory, 7,000 times
local classOf, qualityOf = {}, {}
local Row = { __index = function(r, k)
    if k == "cls" or k == "sub" then
        local cs = classOf[rawget(r, "id")]
        if not cs then return nil end
        if k == "cls" then return math.floor(cs / 1000) end
        local sub = cs % 1000
        return sub ~= 999 and sub or nil
    end
    if k == "q" then return qualityOf[rawget(r, "id")] end
    if k == "sd" then return nil end
    if k ~= "spark" then return nil end
    local spark = sparks[r]
    if not spark then
        spark = M.SparkOf(r)
        sparks[r] = spark
    end
    return spark
end }

-- an item's class and subclass as one number (class x 1000 + subclass; 999: no subclass)
local function NoteClass(id)
    local cls, sub = FT.ItemClass(id)
    classOf[id] = cls and (cls * 1000 + (sub or 999)) or nil
end

local function Change(price, from) return from and (price / from - 1) or nil end

---------------------------------------------------------------------------
-- A row from Wolf's own days
---------------------------------------------------------------------------
local dayList, closeList = {}, {} -- (Update 97) reused item to item (FT.Hist.Closes fills them)

local function FromOurs(id, today)
    local n, open, high, low = FT.Hist.Closes(id, SPARK_DAYS + 1, dayList, closeList)
    if n == 0 then return nil end
    local price, _, _, listed, gone = FT.Price(id)
    if not price then return nil end
    local lastDay = dayList[n]
    -- The day the changes are counted to: today; before today's scan of the market, the market's last day (that
    -- day's moves, not its price against itself).
    local base = (lastDay < today and lastDay == marketDay) and lastDay or today
    local dayBefore, weekBefore, weekStart, days
    days = 0
    for i = 1, n do
        local day, close = dayList[i], closeList[i]
        if day >= today - SPARK_DAYS then days = days + 1 end
        if day < base then dayBefore = close end
        if day <= base - 7 then weekBefore = close end
        if not weekStart and day > base - 7 and day < base then weekStart = close end
    end
    -- With nothing before it (a new item, or a new market with only Wolf's scans): from that day's first price, if
    -- it moved that day (seen more than once). With no close a week old: from the week's first known.
    local opened = (lastDay == base and open and high ~= low) and open or nil
    dayBefore = dayBefore or opened
    weekBefore = weekBefore or weekStart or opened
    NoteClass(id)
    return setmetatable({ id = id, price = price, ch1 = Change(price, dayBefore), ch7 = Change(price, weekBefore),
        qty = listed, days = days, lastDay = lastDay, gone = gone }, Row)
end

---------------------------------------------------------------------------
-- A row of what only Auctionator saw (from before Wolf scanned)
---------------------------------------------------------------------------
local function FromAuctionator(id, e, today)
    local market = e.m
    if type(market) ~= "number" or market <= 0 then return nil end
    local lastDay, dayBefore, weekBefore, days = nil, nil, nil, 0
    for day = today - SPARK_DAYS, today do
        local seen = AuctionatorDay(e, tostring(day))
        if seen then
            lastDay, days = day, days + 1
            if day < today then dayBefore = seen end
            if day <= today - 7 then weekBefore = seen end
        end
    end
    lastDay = lastDay or FT.Atr.LastDay(e)
    -- a price of ours newer than Auctionator's day (taken as its noon) wins
    local price = market
    local ours = FT.Hist.Latest(id)
    local itsTime = lastDay and math.min(time(), FT.DayStart(lastDay) + 43200) or 0
    if ours and ours.p and (ours.t or 0) >= itsTime then price = ours.p end
    NoteClass(id)
    return setmetatable({ id = id, price = price, ch1 = Change(price, dayBefore), ch7 = Change(price, weekBefore),
        qty = e.a and lastDay and e.a[tostring(lastDay)] or nil, days = days, lastDay = lastDay, atr = true }, Row)
end

---------------------------------------------------------------------------
-- Building: every item in the background (a few each frame), or only the changed ones
---------------------------------------------------------------------------
local function ReadTheMarket()
    needDays = math.max(1, math.min(3, FT.Hist.WatchedDays(SPARK_DAYS)))
    local seenAt = FT.Hist.MarketTime()
    marketDay = (seenAt and seenAt > 0) and FT.Day(seenAt) or nil
end

-- one that fails is counted and skipped (it mustn't leave the market unbuilt)
local function Safely(make, ...)
    local ok, row = pcall(make, ...)
    if ok then return row end
    M.errors = (M.errors or 0) + 1
    M.firstError = M.firstError or tostring(row)
    return nil
end

-- asked for while building: once it's done ("all": every item, else the changed ones)
local function ThenAgain()
    local what = again
    if not what then return end
    again = nil
    C_Timer.After(1, what == "all" and M.Rebuild or M.Refresh)
end

-- a row made afresh, in place (the lists on screen keep it)
local function Renew(row, fresh)
    for k in pairs(row) do row[k] = nil end
    for k, v in pairs(fresh) do row[k] = v end
    sparks[row] = nil
end

function M.Rebuild()
    if building then
        again = "all"
        return
    end
    FT.Hist.TakeChanged("market") -- (every item is read: what changed so far is in it)
    -- each item once: from Wolf's own days first, else from Auctionator's
    local todo, has = {}, {}
    FT.Hist.EachItem(function(id)
        if not has[id] then has[id], todo[#todo + 1] = true, { id = id } end
    end)
    local db = FT.Atr.DB()
    for key, e in pairs(db or {}) do
        local id = tonumber(key)
        if id and not has[id] and type(e) == "table" then has[id], todo[#todo + 1] = true, { id = id, atr = e } end
    end
    building = true
    M.errors, M.firstError = 0, nil
    local today = FT.Day()
    ReadTheMarket()
    local made, madeByID = {}, {}
    FT.Job("market", #todo, function(k)
        local item = todo[k]
        local row
        if item.atr then
            row = Safely(FromAuctionator, item.id, item.atr, today)
        else
            row = Safely(FromOurs, item.id, today)
        end
        if row then made[#made + 1], madeByID[item.id] = row, row end
    end, function()
        rows, byID = made, madeByID
        building = false
        builtAt, builtDay = time(), today
        FT.Fire("FT_MARKET_READY")
        ThenAgain()
    end)
end

-- After new prices: the items whose prices came in. Every item when most did, on a new day, and now and then.
function M.Refresh()
    if building then
        again = again or "changed"
        return
    end
    if not rows or builtDay ~= FT.Day() or time() - builtAt > FULL_EVERY then return M.Rebuild() end
    local changed, n, all = FT.Hist.TakeChanged("market")
    if all or n > #rows / 2 then return M.Rebuild() end
    if n == 0 then return end
    local ids = {}
    for id in pairs(changed) do ids[#ids + 1] = id end
    building = true
    local today = FT.Day()
    ReadTheMarket()
    FT.Job("market+", #ids, function(k)
        local id = ids[k]
        local fresh = Safely(FromOurs, id, today)
        if not fresh then return end
        if byID[id] then
            Renew(byID[id], fresh)
        else
            rows[#rows + 1], byID[id] = fresh, fresh
        end
    end, function()
        building = false
        -- (rows changed in place: the movers again, and the most traded - their prices were the old ones)
        if M.ForgetMovers then M.ForgetMovers() end
        if M.ForgetTraded then M.ForgetTraded() end
        FT.Fire("FT_MARKET_READY")
        ThenAgain()
    end)
end

-- one item's row again (its live price), in its place
function M.Touch(id)
    if building then
        -- (after the rows being made)
        FT.Hist.MarkChanged("market", id)
        again = again or "changed"
        return
    end
    local row = byID[id]
    local fresh = row and FromOurs(id, FT.Day())
    if fresh then Renew(row, fresh) end
end

function M.Rows() return rows end
function M.Row(id) return byID[id] end
function M.Building() return building end

function M.EnsureFresh()
    if not rows or time() - builtAt > FULL_EVERY then M.Rebuild() end
end

FT.On("FT_READY", function() C_Timer.After(3, M.Rebuild) end)
-- (the changed items: everything after a whole market or at another auction house, as FT.Hist.TakeChanged says)
local function RefreshIn(wait) return function() FT.Debounce("marketRebuild", wait, M.Refresh) end end
FT.On("FT_SCAN_DONE", function(mode) if mode ~= "mine" then RefreshIn(1)() end end)
FT.On("FT_PRICES_CHANGED", RefreshIn(4))
FT.On("FT_SOURCES_CHANGED", RefreshIn(1))
FT.On("FT_HOUSE_CHANGED", RefreshIn(0.1))

-- worth showing as a mover: priced on enough days (as many as the market was seen on, up to 3), 1s or more, and
-- several listed when that's known
local function Liquid(r)
    return r.days >= needDays and r.price >= 100 and (r.qty == nil or r.qty >= 3)
end

-- What's not worth showing or following: grey (poor) items, and white (common) gear and odds and ends - white
-- trade goods, consumables, reagents, bags and the like are kept: plenty of them matter. The quality is the game's
-- (known once the item's name is loaded; until then the item counts).
local GetQuality = (C_Item and C_Item.GetItemQualityByID) or function(id) return select(3, GetItemInfo(id)) end
local WHITE_JUNK = { [2] = true, [4] = true, [15] = true } -- weapons, armor, miscellaneous
function M.Quality(r)
    -- (Update 71) not asked of the server for an item the game hasn't loaded (that's FT.RequestItem's, paced)
    if r.q == nil and FT.Cached(r.id) then
        local ok, q = pcall(GetQuality, r.id)
        if ok and type(q) == "number" then qualityOf[r.id] = q end
    end
    return r.q
end
function M.NoteQuality(id, q) if id and type(q) == "number" then qualityOf[id] = q end end
function M.Junk(r)
    local q = M.Quality(r)
    if q == 0 then return true end
    return q == 1 and WHITE_JUNK[r.cls] == true
end
local Junk = M.Junk
local function Gear(r) return r.cls == 2 or r.cls == 4 end

-- A real market, for the biggest moves and the banners: it sells 3+ a day, 1g+ a day changes hands and 5+ are
-- up. A 4-silver item with one sale a day "up 300%" (1c to 4c), or a 5g item "down 90%" after one 50g listing,
-- is noise. Known sales come from the price feed and your scans; with none known, a market isn't counted solid.
local function Solid(r)
    if Junk(r) or not Liquid(r) then return false end
    local gear = Gear(r)
    -- gear: 3+ listed and some sold (a few a week); goods: 5+ listed and 3+ sold a day
    if (r.qty or 0) < (gear and 3 or 5) then return false end
    if r.perDay == nil then
        local s = FT.Sales.Rate(r.id)
        r.perDay = (s and (s.sold or 0) >= (gear and 4 or 5)) and s.perDay or false
    end
    if not (r.perDay and r.perDay >= (gear and 0.5 or 3) and r.price * r.perDay >= 10000) then return false end
    -- gear's lowest price jumps when a few odd listings are all there is: a move that big isn't the market
    if gear and math.abs(r.ch1 or 0) > 1 then return false end
    -- yesterday's close must look like the days before it (within 50% of their median): a move "down 85%" from
    -- one overpriced day is no move
    if r.sane == nil then
        local s = FT.An.Stats(r.id)
        -- a jump with what's listed thinned out: the cheap ones bought to be relisted higher - tagged "propped up" (77 hotfix: said, not asked - Wolf has checked)
        r.pushed = (r.ch1 or 0) > 0 and s.pumped and s.listed and s.typicalQ and s.listed <= s.typicalQ * 0.6 or false
        local today, before, yest = FT.Day(), {}, nil
        for _, c in ipairs(FT.An.Daily(r.id) or {}) do
            if c.day == today - 1 then yest = c.c
            elseif c.day < today - 1 and c.day >= today - 8 then before[#before + 1] = c.c end
        end
        if yest and #before >= 3 then
            table.sort(before)
            local med = before[math.floor((#before + 1) / 2)]
            r.sane = med > 0 and yest >= med * 0.5 and yest <= med * 1.5
        else
            r.sane = yest ~= nil
        end
    end
    return r.sane
end
M.Solid = Solid

-- the first n of a list
local function First(list, n)
    local out = {}
    for i = 1, math.min(n, #list) do out[i] = list[i] end
    return out
end

-- the most gold up for sale (price x listed), for before there are any moves
function M.TopByValue(n)
    local list = {}
    for _, r in ipairs(rows or {}) do
        if r.qty and r.price >= 100 and not Junk(r) then list[#list + 1] = r end
    end
    local function Up(r) return r.price * r.qty end
    table.sort(list, function(a, b)
        if Up(a) == Up(b) then return a.id < b.id end
        return Up(a) > Up(b)
    end)
    return First(list, n)
end

-- a move this big is a listing mispriced (1c for 1g), not the market moving: -90% to +300% are real
local function Plausible(change)
    -- (Update 125) past +200% in a week is nearly always one odd listing: not shown as the market's move
    return change >= -0.9 and change <= 2
end

-- the biggest moves: up (descending) - only what rose - or down - only what fell
-- The biggest moves. The cheap tests first, the biggest first, and the costly one (Solid: sales, the week before)
-- only until n are found - not on all 7,000 items (that was a long frame every time the Terminal showed).
-- Worked out once per market build, in the background (M.PrepareMovers): the top 40 each way, each a real
-- market (Solid reads sales and the week before - too much for one frame across thousands of items). Until it's
-- ready, the cheap tests alone.
local moversCache = setmetatable({}, { __mode = "k" })
local MOVERS_KEPT = 40
-- the last movers worked out: shown until the new ones are ready (a few seconds), not worked out again in one go
local lastMovers
FT.On("FT_HOUSE_CHANGED", function() lastMovers = nil end)
function M.ForgetMovers() if rows then moversCache[rows] = nil end end

local function Candidates(field, descending)
    local list = {}
    for _, r in ipairs(rows or {}) do
        local v = r[field]
        if v and ((descending and v > 0) or (not descending and v < 0)) and Plausible(v) and Liquid(r) and (r.qty or 0) >= 5
            and not Junk(r) then
            list[#list + 1] = r
        end
    end
    table.sort(list, function(a, b)
        if descending then return a[field] > b[field] end
        return a[field] < b[field]
    end)
    return list
end

local preparing, again
local retries = 0
function M.PrepareMovers()
    if not rows then return end
    -- asked again while working (the market was rebuilt): once more when this one ends
    if preparing then again = true return end
    again = false
    local forRows = rows
    preparing = true
    -- (Update 119, the lag) the four lists picked in the background, one row a step and each row's checks once: four
    -- passes over every item in one frame (quality, liquidity, the sort) were a 40 ms hitch after each market build
    local sets = {}
    for _, spec in ipairs({ { "ch1", true }, { "ch1", false }, { "ch7", true }, { "ch7", false } }) do
        sets[#sets + 1] = { key = spec[1] .. (spec[2] and "+" or "-"), field = spec[1], up = spec[2], list = {}, top = {}, i = 1 }
    end
    FT.Job("movers:pick", #forRows, function(k)
        local r = forRows[k]
        if not (r and Liquid(r) and (r.qty or 0) >= 5) then return end
        local ok
        for _, set in ipairs(sets) do
            local v = r[set.field]
            if v and ((set.up and v > 0) or (not set.up and v < 0)) and Plausible(v) then
                if ok == nil then ok = not Junk(r) end
                if ok then set.list[#set.list + 1] = r end
            end
        end
    end, function()
        for _, set in ipairs(sets) do
            local f, up = set.field, set.up
            table.sort(set.list, function(a, b)
                if up then return a[f] > b[f] end
                return a[f] < b[f]
            end)
        end
        M.RunMovers(sets, forRows)
    end)
end

function M.RunMovers(sets, forRows)
    local total = 0
    for _, set in ipairs(sets) do total = total + #set.list end
    local si = 1
    FT.Job("movers", total, function()
        local tries = 0
        while tries < #sets do
            local set = sets[si]
            si = si % #sets + 1
            if #set.top < MOVERS_KEPT and set.i <= #set.list then
                local r = set.list[set.i]
                set.i = set.i + 1
                if Solid(r) then set.top[#set.top + 1] = r end
                return
            end
            tries = tries + 1
        end
        return false -- every list is full or done
    end, nil)
    -- the job stops itself with false: finish when it's done
    local function Finish()
        for _, set in ipairs(sets) do
            if #set.top < MOVERS_KEPT and set.i <= #set.list then return C_Timer.After(0.2, Finish) end
        end
        preparing = false
        if rows ~= forRows or again then return M.PrepareMovers() end
        -- none passed though some moved: most likely the sales weren't known yet (just after login), and a
        -- market with no known sales isn't counted - look again in a while (three times at most), the checks afresh
        local found, could = 0, 0
        for _, set in ipairs(sets) do found = found + #set.top; could = could + #set.list end
        if found == 0 and could > 0 and retries < 3 then
            retries = retries + 1
            for _, set in ipairs(sets) do for _, r in ipairs(set.list) do r.perDay, r.sane = nil, nil end end
            C_Timer.After(30, function() if rows == forRows then M.PrepareMovers() end end)
        elseif found > 0 then
            retries = 0
        end
        local byRows = {}
        for _, set in ipairs(sets) do byRows[set.key] = set.top end
        moversCache[forRows] = byRows
        lastMovers = byRows
        FT.Fire("FT_MOVERS_READY")
    end
    C_Timer.After(0.2, Finish)
end
FT.On("FT_MARKET_READY", function() M.ForgetMovers(); C_Timer.After(0.5, M.PrepareMovers) end)

function M.Movers(n, field, descending)
    local byRows = rows and (moversCache[rows] or lastMovers)
    local top = byRows and byRows[field .. (descending and "+" or "-")]
    local out = {}
    if top and #top > 0 then
        -- (the last ones, while new ones are worked out: only those still moving that way)
        for _, r in ipairs(top) do
            if #out >= n then break end
            local v = r[field]
            if v and ((descending and v > 0) or (not descending and v < 0)) then out[#out + 1] = r end
        end
        if #out > 0 then return out end
    end
    -- not worked out yet (a moment after login), or nothing passed the strict checks: the cheap tests, and only
    -- what's known to sell (a move with no sales behind it is someone's odd listing, not the market)
    local looked = 0
    for _, r in ipairs(Candidates(field, descending)) do
        if #out >= n or looked >= 4 * n then break end
        looked = looked + 1
        local s = FT.Sales.Rate(r.id)
        if s and (s.sold or 0) >= 5 and (s.perDay or 0) >= (Gear(r) and 0.5 or 2) then out[#out + 1] = r end
    end
    return out
end

-- (v0.52) most traded: where the most gold changes hands a day (price x sold a day), worked out in the background
-- once per new prices; nil while it's worked out (FT_TRADED_READY says when)
local traded, tradedFor, tradedJob
function M.ForgetTraded() tradedFor = nil end
function M.MostTraded(n)
    if not rows then return nil end
    -- (new prices: the last list while the new one is worked out)
    local function Last() return traded and First(traded, n or 20) end
    if (traded and tradedFor == rows) or tradedJob then return Last() end
    local list, forRows = {}, rows
    tradedJob = FT.Job("traded", #forRows, function(k)
        local r = forRows[k]
        if r and r.price and not r.gone and not Junk(r) then
            local s = FT.Sales.Rate(r.id)
            local per = s and (s.sold or 0) >= 5 and s.perDay or nil
            if per and per > 0 then
                list[#list + 1] = { id = r.id, price = r.price, perDay = per, gold = per * r.price, ch1 = r.ch1, ch7 = r.ch7, row = r }
            end
        end
    end, function()
        table.sort(list, function(a, b) return a.gold > b.gold end)
        for i = #list, 41, -1 do list[i] = nil end
        -- (95.14) the sparklines of the 40 kept only
        for _, x in ipairs(list) do x.spark, x.row = x.row.spark, nil end
        traded, tradedFor, tradedJob = list, forRows, nil
        FT.Fire("FT_TRADED_READY")
    end, 3)
    return Last()
end

-- how far back the prices go: the items, those priced on 3+ days of the last two weeks, those that can be movers
function M.Depth()
    if not rows then return 0, 0, 0 end
    local deep, canMove = 0, 0
    for _, r in ipairs(rows) do
        if r.days >= 3 then deep = deep + 1 end
        local ch = r.ch1
        if ch and ch ~= 0 and Liquid(r) and Plausible(ch) then canMove = canMove + 1 end
    end
    return #rows, deep, canMove
end

-- The market's mood: of the items that trade (ten at least), the share up this week, 0-100; and how many were
-- counted. Once per market build (the overview asks each time it draws).
function M.MoodNow()
    local counted, up = 0, 0
    for _, r in ipairs(rows or {}) do
        local week = r.ch7
        if week and Liquid(r) and not Junk(r) then
            counted = counted + 1
            if week > 0 then up = up + 1 end
        end
    end
    if counted < 10 then return nil, counted end
    return math.floor(100 * up / counted + 0.5), counted
end

local mood = {}
FT.On("FT_MARKET_READY", function() mood.of = nil end)
function M.Mood()
    if not (mood.of and mood.of == rows) then
        mood.of = rows
        mood.share, mood.counted = M.MoodNow()
    end
    return mood.share, mood.counted
end

-- its word and colour, from greed to fear: { from, word, colour, above (past it, not at it) }
local MOODS = {
    { 75, "Extreme greed", "up" }, { 55, "Greed", "up" }, { 45, "Neutral", "muted", true }, { 25, "Fear", "down", true },
}
function M.MoodText(share)
    if not share then return L["no data"], "muted" end
    for _, m in ipairs(MOODS) do
        if share > m[1] or (share == m[1] and not m[4]) then return L[m[2]], m[3] end
    end
    return L["Extreme fear"], "down"
end

---------------------------------------------------------------------------
-- Watchlist and price alerts
---------------------------------------------------------------------------
function M.IsWatched(id)
    return FT.db.watch[id] ~= nil
end

-- (Update 72) one click: watched, or off the list with what came with it
-- (Update 97, a fan: "I wanted to watch the price of Mana Potions, but it added all of the ingredients... useful
-- for a character with alchemy, but not for me") just the item; when one of your characters can craft it, its
-- materials too as Settings > Watching what you craft says - asked the first time, the answer kept
function M.ToggleWatch(id)
    if FT.db.watch[id] then M.UnwatchFamily(id) else M.WatchSmart(id) end
end

-- can one of your characters make it (a recipe known, or its profession)? and has it anything to bring along
local function YoursToCraft(id)
    -- ("a and f()" keeps only f's first return: call it on its own line so the second comes through)
    local r, known
    if FT.UI and FT.UI.RecipeOf then r, known = FT.UI.RecipeOf(id) end
    if not r then return false end
    local mats = false
    for _, rg in ipairs(r.reagents or {}) do
        if rg.itemID and rg.itemID ~= id and not FT.VendorSkip(rg.itemID) then mats = true break end
    end
    if not mats then return false end
    return known or (r.prof and FT.Me and FT.Me.Has(r.prof)) or false
end
M.YoursToCraft = YoursToCraft

function M.WatchSmart(id)
    if not id then return end
    local pref = FT.S.watchMaterials
    if pref == "always" and YoursToCraft(id) then return M.WatchFamily(id, true) end
    M.Watch(id)
    FT.Print(string.format(L["Watching %s."], FT.ItemText(id)))
    if pref == "never" or pref == "always" or not YoursToCraft(id) then return end
    if not (FT.UI and FT.UI.Confirm) then return end
    FT.UI.Confirm({
        title = L["Watch its materials too?"],
        text = string.format(L["You can craft %s. Watch what it's made of (and its recipe) too, together under its name?\n\nYour answer is kept for what you craft: Settings > Alerts > Watching what you craft."], FT.ItemText(id)),
        ok = L["With its materials"],
        cancel = L["Just the item"],
        onOK = function()
            FT.S.watchMaterials = "always"
            if FT.db.watch[id] then M.WatchFamily(id, true) end
        end,
        onCancel = function() FT.S.watchMaterials = "never" end,
    })
end

-- Groups: your own (named, in your order: FT.db.watchGroups), and for the rest one by what the item is (herbs,
-- ore, consumables...). An item is in one group.
local AUTO_KIND = { herb = "Herbs", ore = "Ore and stone", leather = "Leather", cloth = "Cloth", elemental = "Elementals", gem = "Gems" }
local AUTO_CLASS = { [0] = "Consumables", [2] = "Gear", [4] = "Gear", [9] = "Recipes", [7] = "Trade goods", [5] = "Reagents" }

function M.AutoGroup(id)
    local cls, sub = FT.ItemClass(id)
    local kind = FT.Eye and FT.Eye.KindOf and FT.Eye.KindOf(id, cls, sub)
    return L[(kind and AUTO_KIND[kind]) or AUTO_CLASS[cls or -1] or "Other"]
end

function M.WatchGroups()
    FT.db.watchGroups = FT.db.watchGroups or {}
    return FT.db.watchGroups
end

local function HasGroup(name)
    for _, g in ipairs(M.WatchGroups()) do if g == name then return true end end
    return false
end

-- the group of a watched item: its name, and true when it's one of yours
function M.GroupOf(id)
    local w = FT.db.watch[id]
    if w and w.group and HasGroup(w.group) then return w.group, true end
    return M.AutoGroup(id), false
end

function M.NewGroup(name)
    name = name and name:gsub("^%s+", ""):gsub("%s+$", "")
    if not name or name == "" then return nil end
    if not HasGroup(name) then table.insert(M.WatchGroups(), name) end
    FT.Fire("FT_WATCH_CHANGED")
    return name
end

function M.RenameGroup(old, new)
    new = new and new:gsub("^%s+", ""):gsub("%s+$", "")
    if not new or new == "" or HasGroup(new) then return end
    for i, g in ipairs(M.WatchGroups()) do if g == old then M.WatchGroups()[i] = new end end
    for _, w in pairs(FT.db.watch) do if w.group == old then w.group = new end end
    FT.Fire("FT_WATCH_CHANGED")
end

-- the group goes; its items stay watched, in their own kind's group
function M.DeleteGroup(name)
    local list = M.WatchGroups()
    for i = #list, 1, -1 do if list[i] == name then table.remove(list, i) end end
    for _, w in pairs(FT.db.watch) do if w.group == name then w.group = nil end end
    FT.Fire("FT_WATCH_CHANGED")
end

-- watch an item (group: one of yours, or nil for its kind's)
function M.Watch(id, group)
    local w = FT.db.watch[id]
    if not w then
        w = { added = time() }
        FT.db.watch[id] = w
    end
    if group ~= nil then w.group = group ~= false and group or nil end
    FT.Fire("FT_WATCH_CHANGED", id)
end

function M.Unwatch(id)
    FT.db.watch[id] = nil
    FT.Fire("FT_WATCH_CHANGED", id)
end

-- a crafted item and the materials of its recipe (not the vendor's), together in a group named after it
function M.WatchWithMaterials(id)
    local r = FT.UI and FT.UI.RecipeOf and FT.UI.RecipeOf(id)
    local name = M.NewGroup(FT.Name(id) or ("#" .. id))
    M.Watch(id, name)
    local n = 0
    if r then
        for _, rg in ipairs(r.reagents or {}) do
            local mid = rg.itemID
            if mid and not FT.VendorOnly(mid) then -- (89.10: any vendor's, not only the everyday ones)
                M.Watch(mid, name)
                n = n + 1
            end
        end
    end
    return name, n
end

-- (Update 72) Watch, one click: the item, what it's made of (not the vendor's) and its recipe or plan when one is
-- sold, together in a group named after it (folds in the watchlist). Watched items feed the AH tab's live searches,
-- the dip lines in chat and Wolf's picks, as before. say: one chat line of what came with it
function M.WatchFamily(id, say)
    if not id then return nil, 0 end
    local r = FT.UI and FT.UI.RecipeOf and FT.UI.RecipeOf(id)
    local members = {}
    if r then
        for _, rg in ipairs(r.reagents or {}) do
            local mid = rg.itemID
            if mid and mid ~= id and not FT.VendorSkip(mid) then members[#members + 1] = mid end
        end
        local src = FT.Craft.RecipeSource(r)
        local plan = src and ((src.ah and src.ah.id) or (src.items and src.items[1]))
        if plan and plan ~= id then members[#members + 1] = plan end
    end
    if #members == 0 then
        M.Watch(id)
        if say then FT.Print(string.format(L["Watching %s."], FT.ItemText(id))) end
        return nil, 0
    end
    local name = M.NewGroup(FT.Name(id) or ("#" .. id))
    M.Watch(id, name)
    FT.db.watch[id].family = id
    local n = 0
    for _, mid in ipairs(members) do
        if not FT.db.watch[mid] then
            M.Watch(mid, name)
            FT.db.watch[mid].family = id
            n = n + 1
        end
    end
    if say then
        FT.Print(string.format(L["Watching %s, with %d more that go with it (its materials and recipe), together under its name in your watchlist."],
            FT.ItemText(id), n))
    end
    FT.Fire("FT_WATCH_CHANGED", id)
    return name, n
end

-- off the watchlist: the item, and what came on with it (not what you watched on its own)
function M.UnwatchFamily(id)
    local w = FT.db.watch[id]
    if not w then return end
    local group = w.family == id and w.group or nil
    for mid, x in pairs(FT.db.watch) do
        if mid ~= id and x.family == id then FT.db.watch[mid] = nil end
    end
    FT.db.watch[id] = nil
    if group then
        local still = false
        for _, x in pairs(FT.db.watch) do if x.group == group then still = true end end
        if not still then M.DeleteGroup(group) end
    end
    FT.Fire("FT_WATCH_CHANGED", id)
end

---------------------------------------------------------------------------
-- Whales and Market Makers (the meme layer: its TO THE MOON / RUG PULL banners went in v0.25, the Eye speaks
-- about what's yours; its price alerts in v0.19)
---------------------------------------------------------------------------
local WHALE_SHARE = 0.5            -- one seller with this share of what's listed is a whale
local WHALE_MIN_VALUE = 500000     -- ... and at least 50g of it up
local MAX_BANNERS = 3              -- per market build

-- 0.42 -> "42%" (no sign: a size, not a move)
local function Whole(v) return string.format("%d%%", math.floor(math.abs(v) * 100 + 0.5)) end

-- what you own or watch: banners are about your stuff
local function Cares(id)
    return FT.db.watch[id] ~= nil or (FT.Port and FT.Port.Count(id) > 0)
end

-- Banners wait a moment and go out together: one chat line per kind (WHALE ALERT: a ..., b ...)
local pending = {}
local function Flush()
    local byTitle, order = {}, {}
    for _, b in ipairs(pending) do
        if not byTitle[b.title] then
            byTitle[b.title] = { color = b.color }
            order[#order + 1] = b.title
        end
        local _, _, _, _, link = FT.Item(b.id)
        table.insert(byTitle[b.title], (link or FT.ItemText(b.id)) .. " " .. b.text)
    end
    if FT.S.alertChat then
        for _, title in ipairs(order) do
            local g = byTitle[title]
            FT.Print(FT.C(g.color, title) .. "  " .. table.concat(g, FT.C("dim", "  ·  ")))
        end
    end
    wipe(pending)
end
local function Banner(id, text, title, color)
    pending[#pending + 1] = { id = id, text = text, title = title, color = color }
    FT.Debounce("memeFlush", 1, Flush)
end

-- Whales and Market Makers, from your own deep scans (Full scan): the Blizzard feed has no seller names.
-- R().whales = { t, items = { [itemID] = { n = seller, s = share, q = how many } } }
-- R().makers = { t, list = { { n, value, items, top = itemID } } }, the 20 with the most gold listed
local W = {}
FT.Whales = W
W.Whole = Whole

function W.FromScan(acc, t)
    local mine = {}
    for _, c in pairs(FT.db.chars) do if c.name then mine[c.name] = true end end
    local whales, byOwner = {}, {}
    for itemID, it in pairs(acc.items) do
        if it.byOwner and (it.qty or 0) > 0 then
            local price = FT.Price(itemID)
            if price and price > 0 then
                local topName, topQ = nil, 0
                for name, q in pairs(it.byOwner) do
                    if q > topQ then topName, topQ = name, q end
                    local o = byOwner[name]
                    if not o then
                        o = { n = name, value = 0, items = 0, topV = 0 }
                        byOwner[name] = o
                    end
                    local v = price * q
                    o.value, o.items = o.value + v, o.items + 1
                    if v > o.topV then o.top, o.topV = itemID, v end
                end
                local share = topQ / it.qty
                if topName and share >= WHALE_SHARE and price * topQ >= WHALE_MIN_VALUE and it.qty >= 5 then
                    whales[itemID] = { n = topName, s = math.floor(share * 100 + 0.5) / 100, q = topQ }
                end
            end
        end
    end
    local list = {}
    for _, o in pairs(byOwner) do
        list[#list + 1] = { n = o.n, value = math.floor(o.value), items = o.items, top = o.top, you = mine[o.n] or nil }
    end
    if #list == 0 then return end -- the scan gave no seller names: keep what we had
    table.sort(list, function(a, b) return a.value > b.value end)
    for i = #list, 21, -1 do list[i] = nil end
    local r = FT.R()
    local before = r.whales and r.whales.items or {}
    r.whales = { t = t, items = whales }
    r.makers = { t = t, list = list }
    -- WHALE ALERT: a new whale in something you own or watch
    if FT.S.meme ~= false then
        local shown = 0
        for itemID, w in pairs(whales) do
            local old = before[itemID]
            if shown < MAX_BANNERS and Cares(itemID) and not mine[w.n] and not (old and old.n == w.n) then
                Banner(itemID, string.format(L["%s holds %s of what's listed"], w.n, Whole(w.s)), L["WHALE ALERT"], "accent")
                shown = shown + 1
            end
        end
    end
    FT.Fire("FT_WHALES_READY")
end

-- the whale of one item from the last deep scan, or nil
function W.Of(itemID)
    local w = FT.R().whales
    return w and w.items and w.items[itemID], w and w.t
end

function W.Makers()
    local m = FT.R().makers
    return m and m.list or {}, m and m.t
end

---------------------------------------------------------------------------
-- Ticker symbols, for the scrolling tape only (names everywhere else): $THOR (Thorium Bar), $ACRY (Arcane Crystal), $RUGG (Rugged
-- Leather). Made from the name: the first word's first letters when the rest says only what kind of thing it is
-- (Bar, Cloth, Ore...), else its initials and the last word. Two items with the same: the second gets a number.
---------------------------------------------------------------------------
local KIND_WORDS = { bar = true, cloth = true, leather = true, ore = true, hide = true, scale = true, scales = true,
    dust = true, essence = true, shard = true, potion = true, elixir = true, flask = true, oil = true, stone = true,
    powder = true, thread = true, dye = true, bolt = true, meat = true, steak = true, fillet = true, leaf = true,
    bloom = true, root = true, gem = true, crystal = false }
local SKIP_WORDS = { ["of"] = true, ["the"] = true, ["a"] = true, ["an"] = true, ["and"] = true }
local symbolOf, idOf = {}, {}

local function MakeSymbol(name)
    local words = {}
    for w in name:gmatch("[%a']+") do
        w = w:gsub("'", "")
        if w ~= "" and not SKIP_WORDS[w:lower()] then words[#words + 1] = w end
    end
    if #words == 0 then return nil end
    local first = words[1]:upper()
    if #words == 1 then return first:sub(1, 4) end
    local last = words[#words]
    if KIND_WORDS[last:lower()] then return first:sub(1, 4) end
    local initials = ""
    for i = 1, math.min(#words - 1, 2) do initials = initials .. words[i]:sub(1, 1):upper() end
    return (initials .. last:upper()):sub(1, 4)
end

function FT.Symbol(itemID)
    if not itemID then return "" end
    local s = symbolOf[itemID]
    if s then return s end
    local name = FT.Item(itemID)
    if not name then return "" end -- not loaded yet: asked again later
    local base = MakeSymbol(name) or tostring(itemID)
    s = base
    -- taken (Thorium Bar has THOR): the last word's first letter instead (Thorium Ore: THOO), then a number
    local lastWord = name:match("([%a]+)%s*$")
    if idOf[s] and idOf[s] ~= itemID and lastWord then s = (base:sub(1, 3) .. lastWord:sub(1, 1)):upper() end
    local n = 1
    while idOf[s] and idOf[s] ~= itemID do
        n = n + 1
        s = base:sub(1, 3) .. n
    end
    symbolOf[itemID], idOf[s] = s, itemID
    return s
end

