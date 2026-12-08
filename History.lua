-- Wolf: the price history - written for Wolf (Dec 2026, the standalone rewrite).
-- What it keeps, per auction house (FT.R(): your faction's, or Blackwater's):
--   today[id] - the item's current day candle          "day,open,high,low,close,listed,auctions,minute[,f]"
--   days[id]  - its finished day candles, oldest first  "day,open,high,low,close,listed,auctions[,f];" each
--   snaps[id] - every look at it, for the items you care about  "minute,price,listed,auctions[,sellers];" each
--   books[id] - its last order book, for the same items  "minute,auctions,listed,sellers,source;" then
--               "price,listed,auctions;" per level
-- All numbers in base 36, times in minutes since 2024-01-01; ",f" marks a day only Blizzard's feed saw (those go
-- after 28 days: Blizzard's API terms). These formats are what every Wolf ever saved: they don't change.
-- In memory, each auction house has one bundle of caches (a "state"); switching houses swaps the bundle.
local ADDON, FT = ...

local H = {}
FT.Hist = H

local EPOCH = 1704067200       -- 2024-01-01 00:00 UTC
local SAME_LOOK = 600          -- looks at an item inside one 10-minute slot of the clock are one record
local BEFORE_GAP = 1800        -- "before": the newest earlier look at least half an hour back
local FEED_DAYS = 28           -- Blizzard's data is kept no longer than this
local MAX_SCANS = 300          -- scans in the log
local MAX_BOOK = 30            -- order-book levels saved
local BOOK_FLOOR = 0.05        -- a buy cost skips the cheapest 5% of what's listed (stray cheap stacks)
local GUARD_Q, GUARD_LO, GUARD_HI = 10, 0.3, 3.3 -- a thin listing this far off the usual price isn't the price
local SAYS_ITSELF = { live = true, peer = true } -- sources that say "prices changed" themselves when done
local CHANGED_MAX = 2000       -- more items changed than this: a page redoes everything
local DAILY_SPAN = 120         -- one candle build covers this many days; shorter asks are slices of it
local ATR_STALE = 12 * 3600    -- our price this old: Auctionator's is checked too

---------------------------------------------------------------------------
-- Numbers and records
---------------------------------------------------------------------------
local B36 = {}
do
    local digits = "0123456789abcdefghijklmnopqrstuvwxyz"
    for i = 0, 35 do B36[i] = digits:sub(i + 1, i + 1) end
end
local PAIR = {} -- 0..1295 as two digits, so a number is built two digits a step
for i = 0, 1295 do PAIR[i] = B36[(i - i % 36) / 36] .. B36[i % 36] end

local function Enc(v)
    local n = math.floor((v or 0) + 0.5)
    if n <= 0 then return "0" end
    if n < 36 then return B36[n] end
    local out = ""
    while n >= 1296 do
        local r = n % 1296
        out = PAIR[r] .. out
        n = (n - r) / 1296
    end
    if n == 0 then return out end
    return (n < 36 and B36[n] or PAIR[n]) .. out
end
local function Dec(s)
    if s == nil or s == "" then return nil end
    return tonumber(s, 36)
end
local function EncOrEmpty(v) return v and Enc(v) or "" end
local function MinuteOf(t) return math.floor((t - EPOCH) / 60) end
local function TimeOf(minute) return minute * 60 + EPOCH end
H.Enc, H.Dec = Enc, Dec

-- Where the last `n` records of a ";"-ended text start: walks back over exactly n records (1 when there are fewer)
local SEMI = 59
local function TailFrom(str, n)
    local seen, i = 0, #str
    while i > 0 do
        if str:byte(i) == SEMI then
            seen = seen + 1
            if seen > n then return i + 1 end
        end
        i = i - 1
    end
    return 1
end

-- a day candle record (finished days): { day, o, h, l, c, q, n, f }
local DAY_PAT = "^(%w+),(%w+),(%w+),(%w+),(%w+),(%w*),(%w*),?(%w*)$"
local function ReadDay(rec)
    local d, o, h, l, c, q, n, f = rec:match(DAY_PAT)
    if not d then return nil end
    return { day = Dec(d), o = Dec(o), h = Dec(h), l = Dec(l), c = Dec(c), q = Dec(q), n = Dec(n), f = (f == "f") or nil }
end
-- every record of `str` from position `from`, read into `out` (appended)
local function IsText(v) return type(v) == "string" end
local function ReadDays(str, out, from)
    out = out or {}
    if not IsText(str) then return out end
    local at = from or 1
    while true do
        local semi = str:find(";", at, true)
        if not semi then break end
        if semi > at then
            local x = ReadDay(str:sub(at, semi - 1))
            if x then out[#out + 1] = x end
        end
        at = semi + 1
    end
    return out
end
local function CandleText(t)
    return Enc(t.d) .. "," .. Enc(t.o) .. "," .. Enc(t.h) .. "," .. Enc(t.l) .. "," .. Enc(t.c) .. ","
        .. EncOrEmpty(t.q) .. "," .. EncOrEmpty(t.n)
end
local function DayText(t) return CandleText(t) .. (t.f and ",f" or "") end
local function TodayText(t) return CandleText(t) .. "," .. Enc(t.m) .. (t.f and ",f" or "") end
local function ReadToday(str)
    if not IsText(str) then return nil end
    local d, o, h, l, c, q, n, m, f = str:match("^(%w+),(%w+),(%w+),(%w+),(%w+),(%w*),(%w*),(%w*),?(%w*)$")
    if not d then return nil end
    return { d = Dec(d), o = Dec(o), h = Dec(h), l = Dec(l), c = Dec(c), q = Dec(q), n = Dec(n), m = Dec(m) or 0,
        f = (f == "f") or nil }
end

-- intraday looks: parallel arrays { t, p, q, n, sl }
local LOOK_PAT = "^(%w+),(%w+),(%w*),?(%w*),?(%w*)$"            -- minute, price, listed, auctions, sellers
local BOOK_HEAD_PAT = "^(%w+),(%w+),(%w+),(%w+),(%w*)$"         -- minute, auctions, listed, sellers, source
local BOOK_LEVEL_PAT = "^(%w+),(%w+),(%w+)$"                    -- price, listed, auctions
local function NewLooks() return { t = {}, p = {}, q = {}, n = {}, sl = {} } end
local function LookText(t, p, q, n, sl)
    return Enc(MinuteOf(t)) .. "," .. Enc(p) .. "," .. EncOrEmpty(q) .. "," .. EncOrEmpty(n) .. (sl and ("," .. Enc(sl)) or "") .. ";"
end
local function ReadLooks(str)
    local s = NewLooks()
    if not IsText(str) then return s end
    for rec in str:gmatch("([^;]+);") do
        local minute, p, q, n, sl = rec:match(LOOK_PAT)
        if minute then
            local i = #s.t + 1
            s.t[i], s.p[i], s.q[i], s.n[i], s.sl[i] = TimeOf(Dec(minute)), Dec(p), Dec(q), Dec(n), Dec(sl)
        end
    end
    return s
end
local function LooksText(s, from)
    local parts = {}
    for i = from or 1, #s.t do parts[#parts + 1] = LookText(s.t[i], s.p[i], s.q[i], s.n[i], s.sl[i]) end
    return table.concat(parts)
end

-- order books: { t, auctions, qty, sellers, source, levels = { { price, qty, auctions }, ... } }
local function BookText(b)
    local parts = { Enc(MinuteOf(b.t)) .. "," .. Enc(b.auctions or 0) .. "," .. Enc(b.qty or 0) .. ","
        .. Enc(b.sellers or 0) .. "," .. (b.source or "") .. ";" }
    for i = 1, math.min(#b.levels, MAX_BOOK) do
        local price, listed, auctions = b.levels[i][1], b.levels[i][2], b.levels[i][3]
        parts[i + 1] = table.concat({ Enc(price), Enc(listed), Enc(auctions or 0) }, ",") .. ";"
    end
    return table.concat(parts)
end
local function ReadBook(str)
    local b
    for rec in str:gmatch("([^;]+);") do
        if not b then
            local minute, auctions, listed, sellers, src = rec:match(BOOK_HEAD_PAT)
            if not minute then return nil end
            b = { t = TimeOf(Dec(minute)), auctions = Dec(auctions), qty = Dec(listed), sellers = Dec(sellers), source = src, levels = {} }
        else
            local price, listed, auctions = rec:match(BOOK_LEVEL_PAT)
            if price then b.levels[#b.levels + 1] = { Dec(price), Dec(listed), Dec(auctions) } end
        end
    end
    return b
end

---------------------------------------------------------------------------
-- One state per auction house: everything read or changed this session, not yet in the saved text
---------------------------------------------------------------------------
local WEAK = { __mode = "v" }
local function NewState()
    return {
        today = {},                     -- id -> today's candle (read)
        days = setmetatable({}, WEAK),  -- id -> its finished days (read; let go when unused)
        looks = {},                     -- id -> its intraday looks (read)
        latest = {},                    -- id -> the newest look this session { p, q, n, sl, t, source, gone }
        before = {},                    -- id -> the look before that, half an hour or more older
        books = {},                     -- id -> its order book
        todayDirty = {},                -- id -> true: today's candle changed
        daysToAdd = {},                 -- id -> finished days to append to its text
        looksFrom = {},                 -- id -> its first look not in its text yet
        booksDirty = {},                -- id -> true: its book goes into the saved data
    }
end
local st, stKey = NewState(), nil -- the house on
local states = {}                 -- key -> state, the house on included once its key is known

local function UseHouse()
    local key = FT.houseKey or "?"
    if key == stKey then return end
    st = states[key] or NewState()
    states[key] = st
    stKey = key
end
FT.On("FT_LOGIN", function()
    stKey = FT.houseKey
    if stKey then states[stKey] = st end
end)
FT.On("FT_HOUSE_USE", UseHouse)

---------------------------------------------------------------------------
-- The items you care about (every look kept): recipes and their materials, watchlist, opened, owned
---------------------------------------------------------------------------
local mine

function H.RebuildUniverse()
    local set, n = {}, 0
    local function Add(id) if not set[id] then set[id] = true; n = n + 1 end end
    if FT.Craft and FT.Craft.EachItem then FT.Craft.EachItem(Add) end
    for id in pairs(FT.db.watch) do Add(id) end
    for _, id in ipairs(FT.db.viewed) do Add(id) end
    if FT.Port and FT.Port.EachHolding then FT.Port.EachHolding(Add) end
    mine = set
    H.universeSize = n
end
local function Mine()
    if not mine then H.RebuildUniverse() end
    return mine
end
function H.UniverseSize() Mine(); return H.universeSize or 0 end
function H.Tracked(id) return FT.S.trackAll or Mine()[id] == true end
function H.EachTracked(fn) for id in pairs(Mine()) do fn(id) end end

-- an item you opened: kept look by look from now on (the 40 last opened)
function H.Viewed(id)
    local list = FT.db.viewed
    for i = #list, 1, -1 do if list[i] == id then table.remove(list, i) end end
    table.insert(list, 1, id)
    for i = #list, 41, -1 do list[i] = nil end
    if mine then mine[id] = true end
end

for _, ev in ipairs({ "FT_RECIPES_CHANGED", "FT_INVENTORY_CHANGED", "FT_WATCH_CHANGED" }) do
    FT.On(ev, function() mine = nil end)
end
FT.On("FT_SOURCES_CHANGED", function()
    mine = nil
    H.MarkAll() -- Auctionator or another source on or off: prices change everywhere
end)

---------------------------------------------------------------------------
-- Day candles
---------------------------------------------------------------------------
local function Today(id)
    local t = st.today[id]
    if t then return t end
    t = ReadToday(FT.R().today[id])
    if t then st.today[id] = t end
    return t
end

-- finished days waiting in memory join the item's text (before anything reads the text)
local function SettleDays(id)
    local add = st.daysToAdd[id]
    if not add then return end
    local r = FT.R()
    r.days[id] = (r.days[id] or "") .. add
    st.daysToAdd[id] = nil
end

local function AllDays(id)
    local all = st.days[id]
    if all then return all end
    SettleDays(id)
    all = ReadDays(FT.R().days[id])
    st.days[id] = all
    return all
end

-- the last `n` finished days, oldest first (the end of the text only)
local function Tail(list, n)
    local out, first = {}, #list - n
    for i = math.max(0, first) + 1, #list do out[#out + 1] = list[i] end
    return out
end
local function LastDays(id, n)
    local all = st.days[id]
    if all then return Tail(all, n) end
    SettleDays(id)
    local str = FT.R().days[id]
    if not str then return {} end
    return ReadDays(str, nil, TailFrom(str, n))
end

-- (no tables: the closes over 0 of the last `n` finished days into `out`, reused; how many)
local function LastClosesInto(id, n, out)
    local cnt = 0
    local all = st.days[id]
    if all then
        for i = math.max(1, #all - n + 1), #all do
            local c = all[i].c
            if c and c > 0 then cnt = cnt + 1; out[cnt] = c end
        end
    else
        SettleDays(id)
        local str = FT.R().days[id]
        if IsText(str) then
            local at = TailFrom(str, n)
            while true do
                local semi = str:find(";", at, true)
                if not semi then break end
                local c = Dec(str:match("^%w+,%w+,%w+,%w+,(%w+),%w*,%w*", at))
                if c and c > 0 then cnt = cnt + 1; out[cnt] = c end
                at = semi + 1
            end
        end
    end
    for i = cnt + 1, #out do out[i] = nil end
    return cnt
end

-- days past Settings > Data's keeping go, and a feed-only day past 28 days (decided on the text: nothing parsed
-- unless something goes)
local function TrimDays(id)
    SettleDays(id)
    local r = FT.R()
    local str = r.days[id]
    if not str then return end
    local today = FT.Day()
    local keepFrom, feedFrom = today - (FT.S.keepDaily or 90), today - FEED_DAYS
    local first = Dec(str:match("^(%w+),"))
    if first and first >= keepFrom then
        if first >= feedFrom then return end
        -- days are in order: only the first ones can be feed days past 28
        local stale = false
        for rec in str:gmatch("[^;]+") do
            local d = Dec(rec:match("^(%w+)"))
            if not d or d >= feedFrom then break end
            if rec:sub(-2) == ",f" then stale = true break end
        end
        if not stale then return end
    end
    local keep = {}
    for rec in str:gmatch("[^;]+") do
        local d = Dec(rec:match("^(%w+),"))
        if d and d >= keepFrom and not (d < feedFrom and rec:sub(-2) == ",f") then keep[#keep + 1] = rec end
    end
    st.days[id] = nil
    r.days[id] = #keep > 0 and (table.concat(keep, ";") .. ";") or nil
end

function H.SavedDays(id) SettleDays(id); return ReadDays(FT.R().days[id]) end
function H.PruneItem(id) TrimDays(id) end

-- a price moves the item's day candle (a new day closes the old one into its history)
local function DayLook(id, p, q, n, t, feed)
    local r = FT.R()
    local day, minute = FT.Day(t), MinuteOf(t)
    local cur = Today(id)
    if cur and cur.d > day then return end -- a look at a day already closed
    if cur and cur.d == day then
        if minute >= cur.m then cur.c, cur.m = p, minute end
        if p > cur.h then cur.h = p end
        if p < cur.l then cur.l = p end
        if q and q > (cur.q or 0) then cur.q = q end
        if n and n > (cur.n or 0) then cur.n = n end
        if not feed then cur.f = nil end
    else
        if cur then
            local add = (st.daysToAdd[id] or "") .. DayText(cur) .. ";"
            st.daysToAdd[id] = add
            local all = st.days[id]
            if all then
                all[#all + 1] = { day = cur.d, o = cur.o, h = cur.h, l = cur.l, c = cur.c, q = cur.q, n = cur.n, f = cur.f }
            end
            if #(r.days[id] or "") + #add > ((FT.S.keepDaily or 90) + 10) * 30 then TrimDays(id) end
        end
        cur = { d = day, o = p, h = p, l = p, c = p, q = q, n = n, m = minute, f = feed or nil }
        st.today[id] = cur
    end
    if r.today[id] == nil then
        r.today[id] = TodayText(cur) -- a new item is in the saved lists at once
    else
        st.todayDirty[id] = true
    end
end

---------------------------------------------------------------------------
-- Looks (the items you care about)
---------------------------------------------------------------------------
function H.Snaps(id)
    local s = st.looks[id]
    if s then return s end
    local str = FT.R().snaps[id]
    if not str then return nil end
    s = ReadLooks(str)
    st.looks[id] = s
    return s
end

-- looks older than Settings > Data's days, or past its count, go (the whole text is written again)
local function TrimLooks(id, s)
    local keepFor, cap, now = FT.S.keepDays * 86400, FT.S.maxSnaps, time()
    local total, drop = #s.t, 0
    while drop < total and (now - s.t[drop + 1] > keepFor or total - drop > cap) do drop = drop + 1 end
    if drop == 0 then return s end
    local kept = NewLooks()
    for i = drop + 1, total do
        local k = i - drop
        kept.t[k], kept.p[k], kept.q[k], kept.n[k], kept.sl[k] = s.t[i], s.p[i], s.q[i], s.n[i], s.sl[i]
    end
    st.looks[id] = kept
    FT.R().snaps[id] = #kept.t > 0 and LooksText(kept) or nil
    st.looksFrom[id] = nil
    return kept
end

-- the looks from `from` on written after the first from-1 records of the item's text in `r`
local function WriteLooks(r, id, s, from)
    if not s then return end
    local str = r.snaps[id] or ""
    local cut, kept = 0, 0
    while kept < from - 1 do
        local semi = str:find(";", cut + 1, true)
        if not semi then break end
        cut, kept = semi, kept + 1
    end
    r.snaps[id] = #s.t > 0 and (str:sub(1, cut) .. LooksText(s, kept + 1)) or nil
end

local function SettleLooks(id)
    local from = st.looksFrom[id]
    if not from then return end
    WriteLooks(FT.R(), id, st.looks[id], from)
    st.looksFrom[id] = nil
end

local function Look(id, p, q, n, t, sl)
    local s = H.Snaps(id)
    if not s then
        s = NewLooks()
        st.looks[id] = s
    end
    local k = #s.t
    if k > 0 and t < s.t[k] then return end
    local from = st.looksFrom[id]
    if k > 0 and math.floor(t / SAME_LOOK) == math.floor(s.t[k] / SAME_LOOK) then
        -- the same slot of the clock: the newest look stands for it
        s.t[k], s.p[k] = t, p
        if q then s.q[k] = q end
        if n then s.n[k] = n end
        if sl then s.sl[k] = sl end
        if not from or from > k then st.looksFrom[id] = k end
    else
        k = k + 1
        s.t[k], s.p[k], s.q[k], s.n[k], s.sl[k] = t, p, q, n, sl
        if not from then st.looksFrom[id] = k end
        if k > FT.S.maxSnaps then TrimLooks(id, s) end
    end
end

---------------------------------------------------------------------------
-- What changed since a page last looked (each page asks by its name)
---------------------------------------------------------------------------
local pages = {} -- name -> { ids = {}, n, all }

function H.TakeChanged(name)
    local was = pages[name]
    pages[name] = { ids = {}, n = 0, all = false }
    if not was then return {}, 0, true end
    return was.ids, was.n, was.all
end
function H.MarkChanged(name, id)
    for key, pg in pairs(pages) do
        if (name == nil or key == name) and not pg.all and not pg.ids[id] then
            pg.n = pg.n + 1
            if pg.n > CHANGED_MAX then pg.all, pg.ids = true, {} else pg.ids[id] = true end
        end
    end
end
function H.MarkAll(name)
    for key, pg in pairs(pages) do
        if name == nil or key == name then pg.all, pg.ids = true, {} end
    end
end

---------------------------------------------------------------------------
-- Prices coming in
---------------------------------------------------------------------------
local lastSource
local function SayChanged() FT.Fire("FT_PRICES_CHANGED", lastSource) end

local scratch = {}
local function Median(arr, cnt)
    table.sort(arr)
    return arr[math.ceil(cnt / 2)]
end
-- the item's usual price: Blizzard's price now when the feed has it, else the middle of its last week's closes
local function Usual(id)
    local F = FT.Feed
    local house = F and F.On and F.On() and F.House and F.House()
    local e = house and house.items and house.items[id]
    if e and e.p and e.p > 0 then return e.p end
    local cnt = LastClosesInto(id, 7, scratch)
    if cnt < 3 then return nil end
    return Median(scratch, cnt)
end
-- the middle of the closes of the last `n` days (30), and how many there were (3 at least for an answer)
function H.Typical(id, n)
    local cnt = LastClosesInto(id, n or 30, scratch)
    if cnt < 3 then return nil, cnt end
    return Median(scratch, cnt), cnt
end
function H.TypicalFull(id, n)
    local c = {}
    for _, x in ipairs(LastDays(id, n or 30)) do if x.c and x.c > 0 then c[#c + 1] = x.c end end
    if #c < 3 then return nil, #c end
    return Median(c, #c), #c
end
-- a thin listing far off the usual price (a stray stack, a troll price): not taken as the price
function H.Odd(id, p, q, source)
    if source == "feed" or (q and q >= GUARD_Q) then return false end
    local u = Usual(id)
    return u ~= nil and (p < u * GUARD_LO or p > u * GUARD_HI), u
end

-- The one way a price comes in: item `id`'s lowest unit price `p`, `q` listed in `n` auctions by `sl` sellers (each
-- may be unknown), seen at `t` by `source` ("full", "mine", "live", "peer", "feed", "auctionator"...)
function H.Observe(id, p, q, n, t, source, sl)
    id = type(id) == "number" and id or tonumber(id)
    if not id or type(p) ~= "number" or p <= 0 then return end
    t = t or time()
    local odd, usual = H.Odd(id, p, q, source)
    if odd then
        FT.Debug("price guard:", FT.Name(id) or id, p, "x", q or "?", "from", source, "- usual", usual)
        return
    end
    local cur = st.latest[id]
    if not cur or t >= cur.t then
        if cur and not cur.gone and t - cur.t >= BEFORE_GAP then
            st.before[id] = cur
            cur = nil
        end
        cur = cur or {}
        cur.t, cur.p, cur.q, cur.n, cur.sl, cur.source, cur.gone = t, p, q, n, sl, source, nil
        st.latest[id] = cur
    end
    local feed = source == "feed"
    DayLook(id, p, q, n, t, feed)
    if not feed and H.Tracked(id) then Look(id, p, q, n, t, sl) end -- (Blizzard's prices aren't kept look by look)
    if source ~= "live" then H.MarkChanged(nil, id) end
    if not SAYS_ITSELF[source] then
        lastSource = source
        FT.Debounce("pricesChanged", 1.0, SayChanged)
    end
end

-- a full scan didn't find it: none listed now (its last price is kept)
function H.Gone(id, t, source)
    local cur = st.latest[id]
    local p = cur and cur.p
    if not p then
        local d = Today(id)
        p = d and d.c
    end
    st.latest[id] = { p = p, q = 0, n = 0, t = t or time(), source = source or "full", gone = true }
    H.MarkChanged(nil, id)
end

function H.Latest(id) return st.latest[id] end

-- the look before the newest, half an hour or more older: { t, p, q, n, sl } or nil
function H.Previous(id)
    local cur = st.latest[id]
    local s = H.Snaps(id)
    local newest = (cur and cur.t) or (s and s.t[#s.t])
    if not newest then return nil end
    if s then
        for i = #s.t, 1, -1 do
            local at = s.t[i]
            if at <= newest - BEFORE_GAP then return { t = at, p = s.p[i], q = s.q[i], n = s.n[i], sl = s.sl[i] } end
        end
    end
    local b = st.before[id]
    if b and b.t <= newest - BEFORE_GAP then return { t = b.t, p = b.p, q = b.q, n = b.n, sl = b.sl } end
    return nil
end

-- the newest price of each item seen since `since`: fn(id, price, listed, t)
function H.EachSince(since, fn)
    local fromMinute = MinuteOf(since)
    for id in pairs(FT.R().today) do
        local l = st.latest[id]
        if l and l.p and l.t >= since then
            if not l.gone then fn(id, l.p, l.q, l.t) end
        else
            local d = Today(id)
            if d and d.m >= fromMinute and not (l and l.gone and l.t >= TimeOf(d.m)) then
                fn(id, d.c, d.q, TimeOf(d.m))
            end
        end
    end
end

-- every item with a candle
function H.EachItem(fn)
    local r = FT.R()
    for id in pairs(r.today) do fn(id) end
    for id in pairs(r.days) do if r.today[id] == nil then fn(id) end end
end

---------------------------------------------------------------------------
-- Reading an item's days
---------------------------------------------------------------------------
-- days another source has and we don't, merged into `out` (sorted when any came in)
local function ByDay(a, b) return a.day < b.day end
local function MergeDays(out, extra, make)
    if not extra then return end
    local have, before = {}, #out
    for _, x in ipairs(out) do have[x.day] = true end
    for d, row in pairs(extra) do
        if not have[d] then out[#out + 1] = make(d, row) end
    end
    if #out > before then table.sort(out, ByDay) end
end

-- the last `n` finished days, today's, then the days only Auctionator or the feed have (each closes at its low)
function H.Recent(id, n)
    local out = LastDays(id, n)
    local d = Today(id)
    if d then out[#out + 1] = { day = d.d, o = d.o, h = d.h, l = d.l, c = d.c, q = d.q, n = d.n } end
    local from = FT.Day() - n + 1
    if FT.Atr.On() then
        MergeDays(out, FT.Atr.Daily(id, from), function(day, row)
            return { day = day, o = row.low, h = row.high, l = row.low, c = row.low, q = row.qty }
        end)
    end
    MergeDays(out, FT.Feed and FT.Feed.Daily(id, from), function(day, row)
        return { day = day, o = row.low, h = row.low, l = row.low, c = row.low }
    end)
    return out
end

-- The same days as H.Recent as day and close only, into the caller's arrays (wiped, reused: nothing kept).
-- Returns how many, then the newest day's open, high and low.
local closeOf, highOf, starts = {}, {}, {}
function H.Closes(id, n, days, closes)
    for k in pairs(closeOf) do closeOf[k] = nil end
    for k in pairs(highOf) do highOf[k] = nil end
    local lastStr, lastAt
    local all = st.days[id]
    if all then
        for i = math.max(1, #all - n + 1), #all do closeOf[all[i].day] = all[i].c end
    else
        SettleDays(id)
        local str = FT.R().days[id]
        if str then
            local at = TailFrom(str, n)
            while true do
                local semi = str:find(";", at, true)
                if not semi then break end
                local d, c = str:match("^(%w+),%w+,%w+,%w+,(%w+)", at)
                if d then
                    closeOf[Dec(d)] = Dec(c)
                    lastStr, lastAt = str, at
                end
                at = semi + 1
            end
        end
    end
    local tday = Today(id)
    if tday then closeOf[tday.d] = tday.c end
    local from = FT.Day() - n + 1
    if FT.Atr.On() then
        local atr = FT.Atr.Daily(id, from)
        if atr then
            for d, row in pairs(atr) do
                if not closeOf[d] then closeOf[d], highOf[d] = row.low, row.high end
            end
        end
    end
    if FT.Feed and FT.Feed.LowsInto then FT.Feed.LowsInto(id, from, closeOf) end
    local cnt = 0
    for d in pairs(closeOf) do cnt = cnt + 1; days[cnt] = d end
    for i = cnt + 1, #days do days[i] = nil end
    if cnt == 0 then return 0 end
    table.sort(days)
    for i = 1, cnt do closes[i] = closeOf[days[i]] end
    for i = cnt + 1, #closes do closes[i] = nil end
    local newest = days[cnt]
    if tday and tday.d == newest then return cnt, tday.o, tday.h, tday.l end
    if all and all[#all] and all[#all].day == newest then
        local x = all[#all]
        return cnt, x.o, x.h, x.l
    end
    if lastStr then
        local d, o, h, l = lastStr:match("^(%w+),(%w+),(%w+),(%w+)", lastAt)
        if d and Dec(d) == newest then return cnt, Dec(o), Dec(h), Dec(l) end
    end
    return cnt, closes[cnt], highOf[newest] or closes[cnt], closes[cnt]
end

-- once after login (and for a house the first time it's switched to): old days and looks trimmed, a little a frame
local trimmed = {}
local function TrimAll()
    local key = FT.houseKey
    if not key or trimmed[key] then return end
    trimmed[key] = true
    local r = FT.R()
    local work = {} -- -id: looks, id: days
    for id in pairs(r.snaps) do work[#work + 1] = -id end
    for id in pairs(r.days) do work[#work + 1] = id end
    FT.Job("prune", #work, function(i)
        if FT.houseKey ~= key then
            trimmed[key] = nil -- switched away: its turn again later
            return false
        end
        local id = work[i]
        if id < 0 then
            id = -id
            local s = H.Snaps(id)
            if s then TrimLooks(id, s) end
            SettleLooks(id)
            st.looks[id] = nil
        else
            TrimDays(id)
            st.days[id] = nil
        end
    end)
end
FT.On("FT_READY", TrimAll)
FT.On("FT_HOUSE_CHANGED", function()
    UseHouse()
    H.MarkAll()
    C_Timer.After(5, TrimAll)
end)

---------------------------------------------------------------------------
-- Order books
---------------------------------------------------------------------------
function H.SetBook(id, book)
    st.books[id] = book
    if H.Tracked(id) then st.booksDirty[id] = true end
end

function H.Book(id)
    local b = st.books[id]
    if b then return b end
    local str = FT.R().books[id]
    b = str and ReadBook(str)
    if b then st.books[id] = b end
    return b
end

-- what buying `qty` costs up the book: total, whether the book had enough, average. The cheapest 5% of what's
-- listed is stepped over (the same line the price draws: one cheap stray stack isn't what a hundred cost).
function H.CostToBuy(id, qty)
    local b = H.Book(id)
    if not b or #b.levels == 0 then return nil end
    local listed = 0
    for _, lv in ipairs(b.levels) do listed = listed + (lv[2] or 0) end
    local skip, run, floor = math.max(1, math.ceil(listed * BOOK_FLOOR)), 0, nil
    for _, lv in ipairs(b.levels) do
        run = run + (lv[2] or 0)
        if run >= skip then floor = lv[1] break end
    end
    local left, cost = qty, 0
    for _, lv in ipairs(b.levels) do
        local take = (floor and lv[1] < floor) and 0 or math.min(left, lv[2])
        cost, left = cost + take * lv[1], left - take
        if left <= 0 then break end
    end
    if left > 0 then
        cost = cost + left * b.levels[#b.levels][1]
        return cost, false, cost / qty
    end
    return cost, true, cost / qty
end

---------------------------------------------------------------------------
-- Writing into the saved data (at logout or /reload, the only times the game saves)
---------------------------------------------------------------------------
local function Settle(s, r)
    local n = 0
    for id in pairs(s.todayDirty) do
        local d = s.today[id]
        if d then r.today[id] = TodayText(d) end
        n = n + 1
    end
    wipe(s.todayDirty)
    for id, add in pairs(s.daysToAdd) do
        r.days[id] = (r.days[id] or "") .. add
        n = n + 1
    end
    wipe(s.daysToAdd)
    for id, from in pairs(s.looksFrom) do
        WriteLooks(r, id, s.looks[id], from)
        n = n + 1
    end
    wipe(s.looksFrom)
    for id in pairs(s.booksDirty) do
        local b = s.books[id]
        if b then r.books[id] = BookText(b) end
        n = n + 1
    end
    wipe(s.booksDirty)
    return n
end

-- everything unwritten of every house: how many, in how many ms
function H.FlushAll()
    local t0, n = FT.Clock(), 0
    for key, s in pairs(states) do
        local r = FT.db.realms[key]
        if r and r.today and r.days and r.snaps and r.books then
            local ok, k = pcall(Settle, s, r)
            if ok then n = n + k else FT.Error(k) end
        end
    end
    return n, FT.Clock() - t0
end

function H.Unwritten()
    local n = 0
    for _, s in pairs(states) do
        for _, t in ipairs({ s.todayDirty, s.daysToAdd, s.looksFrom, s.booksDirty }) do
            for _ in pairs(t) do n = n + 1 end
        end
    end
    if stKey == nil then
        for _, t in ipairs({ st.todayDirty, st.daysToAdd, st.looksFrom, st.booksDirty }) do
            for _ in pairs(t) do n = n + 1 end
        end
    end
    return n
end

FT.On("PLAYER_LOGOUT", function()
    if not FT.db then return end
    local n, ms = H.FlushAll()
    FT.db.perfLogout = { n = n, ms = ms }
end)

-- all history of the house on, gone
function H.ClearAll()
    local r = FT.R()
    for _, f in ipairs({ "today", "days", "snaps", "books", "scans" }) do r[f] = {} end
    r.listed, r.sales, r.meta.listedAt = nil, nil, nil
    for _, t in pairs(st) do wipe(t) end
    H.MarkAll()
    FT.Fire("FT_DATA_CLEARED")
    FT.Fire("FT_PRICES_CHANGED", "clear")
end

---------------------------------------------------------------------------
-- Items long gone from the auction house
---------------------------------------------------------------------------
local HOUSES = { "faction", "neutral" }
local function LastSeenDay(r, s, id)
    local d = (s and s.today[id]) or ReadToday(r.today[id])
    if d then return d.d end
    local all = (s and s.days[id]) or ReadDays(r.days[id])
    local last = all[#all]
    return last and last.day
end

-- Items seen on neither house for `days` days or more (none you care about): how many, and how many characters of
-- saved data they hold. remove: their history goes, both houses'.
function H.DropUnseen(days, remove)
    local cutoff = FT.Day() - days
    local items, chars, dropped = 0, 0, {}
    local mineNow = Mine()
    local function Size(r, id)
        local n = 0
        for _, f in ipairs({ "today", "days", "snaps", "books", "sales" }) do
            local str = r[f] and r[f][id]
            if str then n = n + #str end
        end
        return n
    end
    for _, which in ipairs(HOUSES) do
        local key = FT.HouseKey(which)
        local r = FT.db.realms[key]
        local s = states[key]
        if r and r.today and r.days then
            local ids = {}
            for id in pairs(r.today) do ids[#ids + 1] = id end
            for id in pairs(r.days) do if r.today[id] == nil then ids[#ids + 1] = id end end
            for _, id in ipairs(ids) do
                local last = LastSeenDay(r, s, id)
                if last and last < cutoff and not mineNow[id] then
                    items, chars = items + 1, chars + Size(r, id)
                    if remove then
                        r.today[id], r.days[id] = nil, nil
                        for _, f in ipairs({ "snaps", "books", "sales", "listed" }) do
                            if r[f] then r[f][id] = nil end
                        end
                        if s then for _, t in pairs(s) do t[id] = nil end end
                        if FT.houseKey == key then dropped[id] = true end
                    end
                end
            end
        end
    end
    if remove and items > 0 then
        H.MarkAll()
        FT.Fire("FT_ITEMS_DROPPED", dropped)
        FT.Fire("FT_PRICES_CHANGED", "clear")
    end
    return items, chars
end

-- items with history, and the characters it all takes
function H.Footprint()
    local r = FT.R()
    local items, size = 0, 0
    for _, str in pairs(r.today) do items = items + 1; size = size + #str end
    for id, str in pairs(r.days) do
        if r.today[id] == nil then items = items + 1 end
        size = size + #str
    end
    for _, f in ipairs({ "snaps", "books" }) do
        for _, str in pairs(r[f]) do size = size + #str end
    end
    return items, size
end

---------------------------------------------------------------------------
-- The scan log and the market's times
---------------------------------------------------------------------------
-- a whole-market scan logged in time order (one received may be older than ours)
function H.LogScan(entry)
    local log = FT.R().scans
    local at = #log + 1
    while at > 1 and (log[at - 1].t or 0) > (entry.t or 0) do at = at - 1 end
    table.insert(log, at, entry)
    while #log > MAX_SCANS do table.remove(log, 1) end
end
-- one already logged within a minute of `t`
function H.HasScan(t)
    for _, logged in ipairs(FT.R().scans) do
        local at = logged.t
        if at and at > t - 60 and at < t + 60 then return true end
    end
    return false
end

-- kind: "full" (ours), "mine" (your items), "peer" (a whole market received), "feed" (Blizzard's)
local META_OF = { full = "lastFull", mine = "lastMine", peer = "lastPeer", feed = "lastFeed" }
local KEEP_NEWEST = { peer = true, feed = true }
function H.MarkScan(kind, t)
    local meta = FT.R().meta
    t = t or time()
    if t > (meta.lastScan or 0) then meta.lastScan = t end
    local f = META_OF[kind]
    if f then meta[f] = KEEP_NEWEST[kind] and math.max(meta[f] or 0, t) or t end
end
function H.LastScan(kind)
    local meta = FT.R().meta
    return meta[META_OF[kind] or "lastScan"]
end

-- On how many of the last `window` days the whole market was seen (ours, received, the feed's, Auctionator's): the
-- most history any item can have. Remembered until a scan or a day changes it.
local watchedMemo = {}
function H.WatchedDays(window)
    local log = FT.R().scans or {}
    local today, count = FT.Day(), #log
    local newest = count > 0 and log[count].t or 0
    local m = watchedMemo[window]
    if m and m.house == FT.houseKey and m.day == today and m.count == count and m.newest == newest then return m.n end
    local seen, n = {}, 0
    local function Count(d)
        if d and d > today - window and d <= today and not seen[d] then seen[d] = true; n = n + 1 end
    end
    for _, s in ipairs(log) do Count(s.t and FT.Day(s.t)) end
    for _, d in ipairs(FT.Feed and FT.Feed.Days() or {}) do Count(d) end
    for _, d in ipairs(FT.Atr and FT.Atr.ScanDays() or {}) do Count(d) end
    watchedMemo[window] = { house = FT.houseKey, day = today, count = count, newest = newest, n = n }
    return n
end

-- the newest whole-market prices: ours, received, or the feed's
function H.MarketTime()
    local meta = FT.R().meta
    return math.max(meta.lastFull or 0, meta.lastPeer or 0, meta.lastFeed or 0)
end
-- without the feed: what Wolf may pass on to other players (Blizzard's prices never go out)
function H.OwnMarketTime()
    local meta = FT.R().meta
    local full, peer = meta.lastFull or 0, meta.lastPeer or 0
    return full > peer and full or peer
end

---------------------------------------------------------------------------
-- The price now
---------------------------------------------------------------------------
-- Auctionator's: price, time (its day's middle), listed
local function AtrPrice(id)
    if not (FT.S.useAuctionator and FT.Atr.Loaded()) then return nil end
    local e = FT.Atr.Entry(id)
    if not (e and type(e.m) == "number" and e.m > 0) then return nil end
    local day = FT.Atr.LastDay(e)
    local t = day and math.min(time(), FT.DayStart(day) + 43200) or nil
    return e.m, t, e.a and day and e.a[tostring(day)]
end

-- An item's price now: price, when, source, listed, gone. This session's newest look, else today's close, else the
-- last day's; Auctionator's instead when ours is half a day old and its day is newer.
function FT.Price(id)
    if not id then return nil end
    local p, t, source, q, gone
    local l = st.latest[id]
    if l and l.p then
        p, t, source, q, gone = l.p, l.t, l.source, l.q, l.gone
    else
        local d = Today(id)
        if d then
            p, t, source, q = d.c, TimeOf(d.m), "history", d.q
        else
            local last = LastDays(id, 1)[1]
            if last then p, t, source, q = last.c, FT.DayStart(last.day) + 43200, "history", last.q end
        end
    end
    if not (p and t) or time() - t >= ATR_STALE then
        local ap, at, aq = AtrPrice(id)
        if ap and (not p or (at and t and at > t + 3600)) then return ap, at, "auctionator", aq end
    end
    if not p then return nil end
    -- a saved price from the moment of Blizzard's snapshot is the feed's (read back after a /reload)
    if source == "history" and t and FT.Feed and FT.Feed.On and FT.Feed.On() then
        local ft = FT.Feed.Time()
        if ft and math.abs(ft - t) <= 120 then source = "feed" end
    end
    return p, t, source, q, gone
end

---------------------------------------------------------------------------
-- The other auction house (House.lua: deals between them): read from its saved data and its state, if any
---------------------------------------------------------------------------
local function Other(house)
    local key = FT.HouseKey(house)
    return FT.db.realms[key], states[key]
end

local function TodayIn(house, id)
    if house == FT.house then return Today(id) end
    local r, s = Other(house)
    local d = s and s.today[id]
    if d then return d end
    d = r and r.today and ReadToday(r.today[id])
    if d and s then s.today[id] = d end
    return d
end

local function DaysIn(house, id, n)
    if house == FT.house then return LastDays(id, n) end
    local r, s = Other(house)
    local saved = r and r.days -- (nil: never scanned there)
    if not saved then return {} end
    if s then
        if s.days[id] then return Tail(s.days[id], n) end
        local add = s.daysToAdd[id]
        if add then
            r.days[id] = (r.days[id] or "") .. add
            s.daysToAdd[id] = nil
        end
    end
    local str = r.days[id]
    if not IsText(str) then return {} end
    return ReadDays(str, nil, TailFrom(str, n))
end

-- its lowest price there, when, how many listed (nil: not seen there, or none left)
local function OwnPriceIn(house, id)
    if house == FT.house then
        local l = st.latest[id]
        if l and l.p then
            if l.gone then return nil end
            return l.p, l.t, l.q
        end
    end
    local d = TodayIn(house, id)
    if d then return d.c, TimeOf(d.m), d.q end
    local last = DaysIn(house, id, 1)[1]
    if not last then return nil end
    return last.c, FT.DayStart(last.day) + 43200, last.q
end

-- the price at either house; at the other one the feed's when it's newer than what we saw there
function H.PriceIn(house, id)
    local p, t, q = OwnPriceIn(house, id)
    if house ~= FT.house and FT.Feed then
        local fh = FT.Feed.House(house)
        local e = fh and fh.items[id]
        if e and e.p and e.q and e.q > 0 and (not t or fh.t > t) then return e.p, fh.t, e.q end
        if fh and not e and (not t or fh.t > t) then return nil end -- the feed's market there has none
    end
    return p, t, q
end

-- the closes of its last `n` days there, oldest first (at the other house the feed fills days we don't have)
function H.ClosesIn(house, id, n)
    local list = DaysIn(house, id, n)
    local d = TodayIn(house, id)
    local rows = {}
    for _, x in ipairs(list) do rows[#rows + 1] = { day = x.day, c = x.c } end
    local feed = (#rows + (d and 1 or 0) < n and house ~= FT.house and FT.Feed) and FT.Feed.Daily(id, FT.Day() - n + 1, house) or nil
    if feed then
        local have = {}
        for _, x in ipairs(list) do have[x.day] = true end
        for day, row in pairs(feed) do
            if not have[day] then rows[#rows + 1] = { day = day, c = row.low } end
        end
        table.sort(rows, ByDay)
    end
    if d then rows[#rows + 1] = d end
    local out, skip = {}, math.max(0, #rows - n)
    for i = skip + 1, #rows do out[#out + 1] = rows[i].c end
    return out
end

function H.BookIn(house, id)
    if house == FT.house then return H.Book(id) end
    local r, s = Other(house)
    local b = s and s.books[id]
    if b then return b end
    local str = r and r.books and r.books[id]
    return str and ReadBook(str) or nil
end

-- when the whole market there was last seen (nil: never)
function H.MarketTimeIn(house)
    local r = (house == FT.house) and FT.R() or Other(house)
    local meta = r and r.meta
    if not meta then return nil end
    local newest = math.max(meta.lastScan or 0, meta.lastFull or 0, meta.lastPeer or 0)
    if newest > 0 then return newest end
end

---------------------------------------------------------------------------
-- Candles for charts and everything that reads a run of days
---------------------------------------------------------------------------
-- Day candles of the last `days` days: { t, day, o, h, l, c, v, n, own }. Ours are whole; a day only Auctionator has
-- gives its low and high, a feed day its low; such a day closes at its low and opens at the close before it.
local byDay, order = {}, {}
local function BuildDaily(id, days)
    local today = FT.Day()
    local from = today - (days or 60) + 1
    for k in pairs(byDay) do byDay[k] = nil end
    local all = st.days[id]
    if all then
        for _, x in ipairs(all) do
            if x.day >= from then
                byDay[x.day] = { day = x.day, o = x.o, h = x.h, l = x.l, c = x.c, v = x.q, n = x.n, own = true, t = 0 }
            end
        end
    else
        SettleDays(id)
        local str = FT.R().days[id]
        if IsText(str) then
            local at = 1
            while true do
                local semi = str:find(";", at, true)
                if not semi then break end
                local d = Dec(str:match("^(%w+),", at)) -- (the day first: older records cost nothing more)
                if d and d >= from then
                    local _, o, h, l, c, q, n = str:match("^(%w+),(%w+),(%w+),(%w+),(%w+),(%w*),(%w*)", at)
                    if o then
                        byDay[d] = { day = d, o = Dec(o), h = Dec(h), l = Dec(l), c = Dec(c), v = Dec(q), n = Dec(n), own = true, t = 0 }
                    end
                end
                at = semi + 1
            end
        end
    end
    local tday = Today(id)
    if tday and tday.d >= from then
        byDay[tday.d] = { day = tday.d, o = tday.o, h = tday.h, l = tday.l, c = tday.c, v = tday.q, n = tday.n, own = true }
    end
    local atrOn = FT.S.useAuctionator and FT.Atr.Loaded()
    if atrOn then
        local atr = FT.Atr.Daily(id, from)
        if atr then
            for d, row in pairs(atr) do
                if not byDay[d] then byDay[d] = { day = d, h = row.high, l = row.low, v = row.qty } end
            end
        end
    end
    if FT.Feed and FT.Feed.LowsInto then
        FT.Feed.LowsInto(id, from, byDay) -- (lows land only where no candle is: made into candles next)
        for d, v in pairs(byDay) do
            if type(v) == "number" then byDay[d] = { day = d, o = false, h = v, l = v, c = false, t = 0 } end
        end
    end
    local k = 0
    for d in pairs(byDay) do k = k + 1; order[k] = d end
    for i = k + 1, #order do order[i] = nil end
    table.sort(order)
    local out, prevClose = {}, nil
    for i = 1, k do
        local c = byDay[order[i]]
        c.c = c.c or c.l
        c.o = c.o or prevClose or c.h
        c.h = math.max(c.h or c.c, c.o, c.c)
        c.l = math.min(c.l or c.c, c.o, c.c)
        c.t = FT.DayStart(c.day)
        prevClose = c.c
        out[i] = c
    end
    -- today's candle closes at the newest look
    local last, l = out[#out], st.latest[id]
    if last and l and l.p and not l.gone and last.day == today then
        last.c = l.p
        if l.p > last.h then last.h = l.p end
        if l.p < last.l then last.l = l.p end
    end
    return out
end

-- (tests) a build not shared; the days read; the read days let go
function H.DailyFresh(id, days) return BuildDaily(id, days) end
function H.ReadDays(id) return AllDays(id) end
function H.DropCaches() for k in pairs(st.days) do st.days[k] = nil end end

-- One build shared by everything that asks while anything holds it (weak: freed when nobody does); a new price, a
-- new day or new data makes the next ask build again. Callers read it, never change it.
local shared = setmetatable({}, WEAK)
local era = 0
for _, ev in ipairs({ "FT_PRICES_CHANGED", "FT_SCAN_DONE", "FT_LIVE_UPDATED", "FT_SETTINGS_CHANGED", "FT_HOUSE_CHANGED" }) do
    FT.On(ev, function() era = era + 1 end)
end
function H.Daily(id, days)
    days = days or 60
    local l = st.latest[id]
    local base = id .. ":" .. era .. ":" .. FT.Day() .. ":" .. tostring(l and l.p) .. ":" .. tostring(l and l.gone)
    if days > DAILY_SPAN then
        local key = base .. ":" .. days
        local m = shared[key]
        if not m then m = BuildDaily(id, days); shared[key] = m end
        return m
    end
    local whole = shared[base]
    if not whole then whole = BuildDaily(id, DAILY_SPAN); shared[base] = whole end
    if days == DAILY_SPAN then return whole end
    local key = base .. ":" .. days
    local m = shared[key]
    if m then return m end
    local from = FT.Day() - days + 1
    m = { __full = whole } -- (a slice holds its whole run, so neither is built again while one is in use)
    for _, c in ipairs(whole) do if c.day >= from then m[#m + 1] = c end end
    shared[key] = m
    return m
end

-- candles of `bucket` seconds from the item's looks (the last `maxCount`)
function H.Intraday(id, bucket, maxCount)
    local s = H.Snaps(id)
    local out = {}
    if not s then return out end
    local cur
    for i = 1, #s.t do
        local slot, p = s.t[i] - s.t[i] % bucket, s.p[i]
        if not cur or cur.t ~= slot then
            cur = { t = slot, o = p, h = p, l = p, c = p, v = s.q[i], n = s.n[i], own = true }
            out[#out + 1] = cur
        else
            cur.c = p
            if p > cur.h then cur.h = p end
            if p < cur.l then cur.l = p end
            local listed = s.q[i]
            if listed and listed > (cur.v or 0) then cur.v = listed end
            if s.n[i] then cur.n = s.n[i] end
        end
    end
    if maxCount and #out > maxCount then
        local cut = {}
        for i = #out - maxCount + 1, #out do cut[#cut + 1] = out[i] end
        out = cut
    end
    return out
end

-- week candles (Monday to Sunday) from day candles
local function Weekly(daily)
    local out, cur = {}, nil
    for _, d in ipairs(daily) do
        local wk = math.floor((d.day + 2) / 7) -- day 0 is a Wednesday
        if not cur or cur.week ~= wk then
            cur = { week = wk, t = d.t, o = d.o, h = d.h, l = d.l, c = d.c, v = d.v }
            out[#out + 1] = cur
        else
            cur.c = d.c
            if d.h > cur.h then cur.h = d.h end
            if d.l < cur.l then cur.l = d.l end
            if d.v and d.v > (cur.v or 0) then cur.v = d.v end
        end
    end
    return out
end

-- a chart's candles: tf "1H", "4H", "1D" or "1W"
function H.Series(id, tf)
    if tf == "1H" then return H.Intraday(id, 3600, 240) end
    if tf == "4H" then return H.Intraday(id, 14400, 240) end
    if tf == "1W" then return Weekly(H.Daily(id, 365)) end
    return H.Daily(id, 120)
end
