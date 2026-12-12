-- Wolf: the price feed. Every release carries Data/Feed.lua, built hourly outside the game from
-- Blizzard's own auction data for every WoW Forever auction house (tools/feed/build.mjs): the lowest price of each
-- item, how many are listed and in how many auctions, what sold over the last 7 days and the daily lows of the
-- last 30 days (FT.FEED.days). So prices are there before your first scan, and for the house you aren't standing at.
--
-- How it is used:
--  * at login (and when the house you look at changes) the feed's prices go into the history as a scan of the
--    whole market - unless a scan of your own (or one received from another player) is newer;
--  * the days you didn't scan get the feed's daily lows on the charts (History.lua, like Auctionator's days);
--  * "sells ~N a day" uses the feed's 7 days of sales when they cover more hours than what you watched yourself
--    (Sales.lua).
-- Settings > Sources turns it off.
local ADDON, FT = ...
local L = FT.L

local F = {}
FT.Feed = F

-- Blizzard's auction houses by ruleset and side (the same ids in every region)
local HOUSE_IDS = {
    pvp = { Alliance = 110, Horde = 113, Neutral = 116 },
    normal = { Alliance = 111, Horde = 114, Neutral = 117 },
    roleplay = { Alliance = 119, Horde = 120, Neutral = 121 },
    ["roleplay-pvp"] = { Alliance = 123, Horde = 124, Neutral = 125 },
}
-- The realm's ruleset when its name doesn't tell it: by realm id (the id the game gives, modulo 16384)
local REALM_RULESET = {
    -- US and TW
    [366] = "pvp", [369] = "pvp", [372] = "pvp", [623] = "normal", [626] = "normal", [629] = "normal",
    [887] = "roleplay", [888] = "roleplay", [889] = "roleplay",
    [3963] = "roleplay-pvp", [3964] = "roleplay-pvp", [3965] = "roleplay-pvp",
    -- EU and KR
    [8558] = "pvp", [8561] = "pvp", [8564] = "pvp", [8815] = "normal", [8818] = "normal", [8821] = "normal",
    [9079] = "roleplay", [9080] = "roleplay", [9081] = "roleplay",
    [12155] = "roleplay-pvp", [12156] = "roleplay-pvp", [12157] = "roleplay-pvp",
}

local parsed = {} -- house id -> { t, items = { [itemID] = entry } }
local reading = {} -- house id -> a read under way in the background (F.Warm)
local region     -- the feed's data of this client's region

local function Dec(s)
    if s == nil or s == "" then return nil end
    return tonumber(s, 36)
end
-- (Update 119, the lag) the base-36 number at s[i..j] without making a string of it (nil: empty or not a number):
-- reading an item's 30 daily lows made 30 little strings for the game to sweep up
local byte = string.byte
local function DecAt(s, i, j)
    if j < i then return nil end
    local v = 0
    for k = i, j do
        local b = byte(s, k)
        if b >= 48 and b <= 57 then v = v * 36 + b - 48
        elseif b >= 97 and b <= 122 then v = v * 36 + b - 87
        elseif b >= 65 and b <= 90 then v = v * 36 + b - 55
        else return nil end
    end
    return v
end
F.DecAt = DecAt

function F.Loaded()
    return type(FT.FEED) == "table" and type(FT.FEED.regions) == "table"
end

-- loaded and allowed in Settings
function F.On()
    return F.Loaded() and not (FT.S and FT.S.useFeed == false)
end

local function Region()
    if region ~= nil then return region or nil end
    region = false
    if not F.Loaded() then return nil end
    local id = GetCurrentRegion and GetCurrentRegion()
    region = (id and FT.FEED.regions[id]) or false
    if not region then
        -- the game's region id isn't one the feed knows (WoW Forever may give its own): the only region in the
        -- feed, when it carries one
        local only, count = nil, 0
        for _, r in pairs(FT.FEED.regions) do only, count = r, count + 1 end
        if count == 1 then region = only end
    end
    return region or nil
end

-- "PvP", "us-pvp", "RP-PvP Alliance"... -> a ruleset (nil: no clue in it)
local function KindIn(text)
    if type(text) ~= "string" then return nil end
    local t = text:lower()
    if t:find("rp%-?pvp") or t:find("roleplay%-?pvp") then return "roleplay-pvp" end
    if t:find("pvp") then return "pvp" end
    if t:find("%f[%a]rp%f[%A]") or t:find("roleplay") then return "roleplay" end
    if t:find("normal") or t:find("pve") then return "normal" end
    return nil
end

-- this realm's ruleset: "pvp", "normal", "roleplay" or "roleplay-pvp" (nil: not told), and how it was told.
-- In order: your choice (Settings > Basics > Realm type), the realm's name, its id, Auctionator's name for its
-- price list ("PvP Alliance"), and last: the one ruleset the feed carries a house of your side for.
-- (Update 119, the lag) asked ~90,000 times in the first minute (every feed read asks which house): worked out once,
-- again when the settings change or a new character loads
local rulesetMemo, rulesetHow
local Ruleset
function F.Ruleset()
    if rulesetMemo then return rulesetMemo, rulesetHow end
    local rs, how = Ruleset()
    if rs then rulesetMemo, rulesetHow = rs, how end
    return rs, how
end
FT.On("FT_SETTINGS_CHANGED", function() rulesetMemo = nil end)
FT.On("PLAYER_ENTERING_WORLD", function() rulesetMemo = nil end)
Ruleset = function()
    local pick = FT.S and FT.S.realmType
    if pick and pick ~= "auto" and HOUSE_IDS[pick] then return pick, "setting" end
    local name = FT.RealmName and FT.RealmName() or (GetRealmName and GetRealmName()) or ""
    local server = FT.ServerOf(name)
    local kind = server and server:match("^%a%a%-(.+)$")
    if kind and HOUSE_IDS[kind] then return kind, "name" end
    local id = GetRealmID and GetRealmID()
    if not id then
        local guid = UnitGUID and UnitGUID("player")
        id = guid and tonumber(guid:match("^Player%-(%d+)"))
    end
    if id and REALM_RULESET[id % 16384] then return REALM_RULESET[id % 16384], "id" end
    kind = KindIn(name)
    if kind then return kind, "name" end
    if type(AUCTIONATOR_PRICE_DATABASE) == "table" then
        local side = UnitFactionGroup and UnitFactionGroup("player") or ""
        for key in pairs(AUCTIONATOR_PRICE_DATABASE) do
            if type(key) == "string" and key:find(side, 1, true) then
                kind = KindIn(key)
                if kind then return kind, "auctionator" end
            end
        end
    end
    -- the feed carries one house of your side: that one
    local r = Region()
    if r and r.houses then
        local side = UnitFactionGroup and UnitFactionGroup("player") or ""
        local found
        for rs, ids in pairs(HOUSE_IDS) do
            if r.houses[ids[side]] then
                if found then found = nil; break end
                found = rs
            end
        end
        if found then return found, "only" end
    end
    return nil, nil
end
F.HOUSE_IDS = HOUSE_IDS

-- why the feed isn't on, in a sentence (nil: it is)
function F.WhyOff()
    if not F.Loaded() then return L["This copy has no Blizzard prices in it: update the addon, or get the prices companion (Settings > About)."] end
    if FT.S and FT.S.useFeed == false then return L["Turned off: Settings > Show all settings > Sources."] end
    if not Region() then return L["The prices in this copy are for another region."] end
    if F.Pruned(F.HouseID(FT.house)) then return L["Realm type changed: /reload to load its prices."] end
    if not F.Ruleset() then
        return string.format(L["Couldn't tell your realm type (realm \"%s\", id %s). Pick it: Settings > Basics > Realm type."],
            GetRealmName and GetRealmName() or "?", tostring(GetRealmID and GetRealmID() or "?"))
    end
    if not F.House() then return L["No Blizzard prices for your auction house in this copy."] end
    return nil
end

-- Blizzard's id of one of our two auction houses ("faction" or "neutral")
function F.HouseID(house)
    local rs = F.Ruleset()
    local ids = rs and HOUSE_IDS[rs]
    if not ids then return nil end
    if house == "neutral" then return ids.Neutral end
    return ids[UnitFactionGroup and UnitFactionGroup("player") or ""]
end

-- "7911=p,q,n,sold,value,hours,expired,low0,...,low29;" - read lazily: one quick pass keeps each item's text
-- (h.raw), an item is decoded the first time it's asked for (h.items[id]) and forgotten again when nothing holds
-- it; its daily lows only when they're asked for (F.Daily). Decoding all 7,000+ items at once took ~100 ms in one
-- frame (a stutter at login) and ~4 MB.
local function Decode(rest)
    local p, q, n, sold, value, hours, expired, lows = rest:match("^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),([^,]*),?(.*)$")
    if not p then return nil end
    return {
        p = Dec(p), q = Dec(q), n = Dec(n), sold = Dec(sold) or 0, value = Dec(value) or 0, hours = Dec(hours) or 0,
        expired = Dec(expired) or 0, lowsRaw = lows or "",
    }
end
F.Decode = Decode

-- Reading a house's feed: one pass over its text keeps each item's part (h.raw). That pass is ~15 ms for 7,000+
-- items - done in the background a little each frame right after login (Warm), so nothing waits for it in one
-- frame; whatever asks before it's done finishes the rest at once.
local FIELDS = { "data", "sold", "hourly", "month", "press", "at", "rd" }
-- (95.14, Jay: "on login Wolf takes up too much memory") each item's part is kept as where it starts in the feed's
-- own text, not as a copy of it: the copies were ~5 MB a house on top of the text (the hourly lines alone ~3 MB).
-- An item's part: F.Piece(text, where) (a string there - put in by hand, the tests - is the part itself)
local function Piece(text, at)
    if type(at) ~= "number" then return at end
    return text and text:match("^([^;]*)", at) or nil
end
F.Piece = Piece
local function NewRead(h)
    return { h = h, field = 1, pos = 1, n = 0, raw = {}, sold = {}, hourly = {}, month = {}, press = {}, at = {}, rd = {} }
end

-- read on until done (true) or the clock passes stopAt (false)
local function ReadOn(st, stopAt)
    local clock = FT.Clock
    while st.field <= #FIELDS do
        local key = FIELDS[st.field]
        local text = st.h[key]
        local into = key == "data" and st.raw or st[key]
        if type(text) == "string" then
            local pos, k = st.pos, 0
            local keep = key == "press" -- (one letter: kept as it is)
            while true do
                local _, b, id, at = text:find("(%d+)=()[^;]*;", pos)
                if not b then break end
                into[tonumber(id)] = keep and text:sub(at, b - 1) or at
                if key == "data" then st.n = st.n + 1 end
                pos = b + 1
                k = k + 1
                if stopAt and k % 250 == 0 and clock() >= stopAt then
                    st.pos = pos
                    return false
                end
            end
        end
        st.field, st.pos = st.field + 1, 1
    end
    return true
end

local function Finish(st)
    local h, raw = st.h, st.raw
    local items = setmetatable({}, {
        __mode = "v",
        __index = function(t, id)
            local rest = Piece(h.data, raw[id])
            if not rest then return nil end
            local e = Decode(rest)
            rawset(t, id, e)
            return e
        end,
    })
    -- the UTC days the house was really downloaded on (older feeds don't say: none counted)
    local seen = {}
    for d in (type(h.seen) == "string" and h.seen or ""):gmatch("(%d+)") do seen[#seen + 1] = tonumber(d) end
    -- what sold each day (the Radar) and hour by hour (the item page's timeline): kept as text, an item read
    -- when asked for (F.SoldDays, F.Hourly)
    -- text: the feed's own texts the parts are read from (raw: id -> where its part starts in text.data)
    return { t = h.t, firstDay = h.firstDay, items = items, raw = raw, count = st.n, seen = seen, est = h.est, own = h.own,
        text = { data = h.data, sold = h.sold, hourly = h.hourly, month = h.month, at = h.at, rd = h.rd },
        soldRaw = st.sold, soldFirst = h.soldFirst, hourRaw = st.hourly, hourFirst = h.hourFirst, monthRaw = st.month, pressRaw = st.press, atRaw = st.at, rdRaw = st.rd }
end

local function Parse(h, st)
    st = st or NewRead(h)
    ReadOn(st)
    return Finish(st)
end
F.Parse = Parse

-- your clock against UTC, in whole hours (Pacific: -8)
function F.UTCOffsetHours()
    local now = time()
    return math.floor((now - time(date("!*t", now))) / 3600 + 0.5)
end

-- An item's sales hour by hour: { hours = { { t = start of the hour (unix), n = sold or nil when not watched,
-- p = its lowest price that hour or nil } x48, oldest first }, tod = { [0..23] = sold an hour at that hour of YOUR
-- day, nil: not watched enough }, todPrice = { [0..23] = its price then against its usual (0.95: 5% under), nil:
-- not known yet } (todPrice nil: a feed from before the robot kept prices by the hour) }; nil when the feed has
-- none (older feeds, too few sales)
function F.Hourly(itemID, house)
    local h = F.House(house)
    local rest = h and h.hourRaw and Piece(h.text.hourly, h.hourRaw[itemID])
    if not (rest and h.hourFirst) then return nil end
    local last, tod, lastP, todP = rest:match("^([^/]*)/([^/]*)/?([^/]*)/?([^/]*)$")
    if not last then return nil end
    local out = { hours = {}, tod = {} }
    local k = 0
    for v in (last .. ","):gmatch("([^,]*),") do
        out.hours[#out.hours + 1] = { t = (h.hourFirst + k) * 3600, n = Dec(v) }
        k = k + 1
    end
    local off = F.UTCOffsetHours()
    local u = 0
    for v in (tod .. ","):gmatch("([^,]*),") do
        local x = Dec(v)
        if u <= 23 then out.tod[(u + off) % 24] = x and x / 10 or nil end
        u = u + 1
    end
    if lastP and lastP ~= "" then
        local i = 0
        for v in (lastP .. ","):gmatch("([^,]*),") do
            i = i + 1
            if out.hours[i] then out.hours[i].p = Dec(v) end
        end
    end
    if todP and todP ~= "" then
        out.todPrice = {}
        local any = false
        u = 0
        for v in (todP .. ","):gmatch("([^,]*),") do
            local x = Dec(v)
            if u <= 23 and x then
                out.todPrice[(u + off) % 24] = x / 1000
                any = true
            end
            u = u + 1
        end
        if not any then out.todPrice = nil end
    end
    return out
end

-- (Update 119, the lag) an item's hourly lows alone, no tables: the last 24 hours' into `a`, the hours before into `b`
-- (both emptied first). The brain wants only these two medians; F.Hourly built 48 tables an item for them (~16 KB).
-- false: no hourly lows for it
function F.HourLowsInto(itemID, a, b, house)
    for k = #a, 1, -1 do a[k] = nil end
    for k = #b, 1, -1 do b[k] = nil end
    local h = F.House(house)
    local text, at = h and h.text and h.text.hourly, h and h.hourRaw and h.hourRaw[itemID]
    if not (at and h.hourFirst) then return false end
    if type(at) ~= "number" then text, at = at, 1 end -- (a part put in by hand: the tests)
    if type(text) ~= "string" then return false end
    local stop = text:find(";", at, true)
    stop = (stop or #text + 1) - 1
    local s1 = text:find("/", at, true)
    if not s1 or s1 > stop then return false end
    local s2 = text:find("/", s1 + 1, true)
    if not s2 or s2 > stop then return false end
    local s3 = text:find("/", s2 + 1, true)
    local pEnd = (s3 and s3 <= stop) and s3 - 1 or stop
    if s2 + 1 > pEnd then return false end
    local n = 1
    for k = at, s1 - 1 do if byte(text, k) == 44 then n = n + 1 end end
    local pos, i = s2 + 1, 0
    while true do
        i = i + 1
        local c = text:find(",", pos, true)
        if not c or c > pEnd then c = pEnd + 1 end
        local p = DecAt(text, pos, c - 1)
        if p then
            if i > n - 24 then a[#a + 1] = p else b[#b + 1] = p end
        end
        if c > pEnd then break end
        pos = c + 1
    end
    return true
end

-- (Dec 6) supply pressure on the robot's last whole day: "down" (5x or more expired unsold than sold: the price fell
-- over the next 3 days 65% of the time), "up" (under half as much expired as sold: rose 58%), nil (neither, or a
-- feed from before)
function F.Pressure(itemID, house)
    local h = F.House(house)
    local v = h and h.pressRaw and h.pressRaw[itemID]
    if v == "d" then return "down" elseif v == "u" then return "up" end
    return nil
end

-- (Update 131) the robot's read of an item (tools/feed/build.mjs readHouse; the price study of Dec 11): { usual, swing,
-- vwap, thru, salesx, p24, l24, p6, fell } - usual and vwap in copper, the rest as fractions (1 = its usual); a field
-- the robot couldn't fill is nil. nil for an item it doesn't read (sells under 10 a day) or a feed from before.
local READ_KEYS = { "usual", "swing", "vwap", "thru", "salesx", "p24", "l24", "p6", "fell" }
function F.Read(itemID, house)
    local h = F.House(house)
    local at = h and h.rdRaw and h.rdRaw[itemID]
    if not at then return nil end
    local part = Piece(h.text.rd, at)
    if not part then return nil end
    local out, i = {}, 0
    for v in (part .. ","):gmatch("([^,]*),") do
        i = i + 1
        local k = READ_KEYS[i]
        if not k then break end
        local n = v ~= "" and tonumber(v, 36) or nil
        if n and i > 1 and k ~= "vwap" then n = n / 1000 end
        out[k] = n
    end
    if not out.usual or out.usual <= 0 then return nil end
    return out
end
-- every item the robot read, for walking a group (id -> true while iterating: pairs over the house's index)
function F.ReadIDs(house)
    local h = F.House(house)
    return h and h.rdRaw or {}
end

-- (Update 109, "does it sell at that price?") the week's sales by price band (5% wide: a band's price is 1.05 ^ band),
-- from the robot: { { price, n }, ... } cheapest first, and the week's total; nil when the feed has none (an item
-- with under 3 sales in the week, or a feed from before)
local BAND = math.log(1.05)
function F.SoldBands(itemID, house)
    local h = F.House(house)
    local v = h and h.atRaw and Piece(h.text and h.text.at, h.atRaw[itemID])
    if not v or v == "" then return nil end
    local out, total = {}, 0
    for b, q in v:gmatch("([%w]+):([%w]+)") do
        local band, n = tonumber(b, 36), tonumber(q, 36)
        if band and n then
            out[#out + 1] = { price = math.floor(math.exp(band * BAND) + 0.5), band = band, n = n }
            total = total + n
        end
    end
    if total == 0 then return nil end
    return out, total
end

-- how many of the week's sales went at this price or more: n, of total (nil: not known). Same band counts: a sale
-- 2% under your price is your price, as far as a buyer is concerned
function F.SoldAtOrAbove(itemID, price, house)
    local bands, total = F.SoldBands(itemID, house)
    if not bands or not price or price <= 0 then return nil end
    local mine = math.floor(math.log(price) / BAND + 0.5)
    local n = 0
    for _, x in ipairs(bands) do if x.band >= mine then n = n + x.n end end
    return n, total
end

-- An item's sales day by day, as a day's worth each (the robot's watched hours scaled to 24): { [utcDay] = n }
-- for the last two weeks, days watched too little left out; nil when the feed has none (older feeds, no sales)
function F.SoldDays(itemID, house)
    local h = F.House(house)
    local rest = h and h.soldRaw and Piece(h.text.sold, h.soldRaw[itemID])
    if not (rest and h.soldFirst) then return nil end
    local out, k = {}, 0
    for v in (rest .. ","):gmatch("([^,]*),") do
        local x = Dec(v)
        if x then out[h.soldFirst + k] = x / 10 end
        k = k + 1
    end
    return out
end

-- the feed's data of one of our auction houses (default: the one you look at)
function F.House(house)
    if not F.On() then return nil end
    local r = Region()
    local hid = F.HouseID(house or FT.house)
    if not (r and hid) then return nil end
    local p = parsed[hid]
    if p == nil then
        local h = r.houses and r.houses[hid]
        local st = reading[hid]
        if st and st.h ~= h then st = nil end
        reading[hid] = nil
        p = (type(h) == "table" and type(h.data) == "string") and Parse(h, st) or false
        parsed[hid] = p
    end
    return p or nil
end

-- the houses you'll look at, read in the background (a few ms a frame) before anything asks
-- (v0.68) the feed carries more than one ruleset's and faction's houses (PvP Alliance, Normal Horde...): the ones
-- this character can't use are let go once its own are known, so they cost no memory
local pruned = {}
local function Prune(r)
    if next(pruned) or not (r and r.houses) then return end
    local mine, neutral = F.HouseID("faction"), F.HouseID("neutral")
    if not mine then return end
    for hid in pairs(r.houses) do
        if hid ~= mine and hid ~= neutral then pruned[hid] = true; r.houses[hid] = nil end
    end
end
function F.Pruned(hid) return hid ~= nil and pruned[hid] == true end

function F.Warm()
    if not F.On() then return end
    local r = Region()
    if not r then return end
    Prune(r)
    for _, side in ipairs({ FT.house, "neutral" }) do
        local hid = F.HouseID(side)
        local h = hid and r.houses and r.houses[hid]
        if hid and parsed[hid] == nil and not reading[hid] and type(h) == "table" and type(h.data) == "string" then
            local st = NewRead(h)
            reading[hid] = st
            local ticker
            local spent, frames, worst, began = 0, 0, 0, GetTime()
            ticker = FT.Ticker(0, function()
                -- asked for meanwhile (F.House finished it), or the sources changed: nothing left to do
                if reading[hid] ~= st then ticker:Cancel() return end
                local t0 = FT.Clock()
                local done = ReadOn(st, t0 + 3)
                if done then
                    ticker:Cancel()
                    reading[hid] = nil
                    if parsed[hid] == nil then parsed[hid] = Finish(st) end
                end
                local d = FT.Clock() - t0
                spent, frames, worst = spent + d, frames + 1, math.max(worst, d)
                if done then FT.PerfNote("feed:warm", st.n, spent, frames, worst, GetTime() - began) end
            end)
        end
    end
end

-- when the feed's prices of a house were taken (nil: no feed for it)
function F.Time(house)
    local h = F.House(house)
    return h and h.t or nil
end

-- the feed's daily lows of an item from `fromDay` on (our days, FT.Day): day -> { low }
-- (Update 88.1) the same item's days asked for again and again at login: one copy while anything holds it
-- (95.14) kept by house, then item (then the start day): the text keys made two strings at every ask
local feedMemo = setmetatable({}, { __mode = "k" })
local WEAK_V = { __mode = "v" }
function F.Daily(itemID, fromDay, house)
    local h = F.House(house)
    local e = h and h.items[itemID]
    if not e then return nil end
    -- (89) the item's whole run of days, read once while anything holds it; a later start: only those days (a small
    -- table of the same rows, no text read again)
    local memo = feedMemo[h]
    if not memo then memo = { all = setmetatable({}, WEAK_V), from = {} }; feedMemo[h] = memo end
    local all = memo.all[itemID]
    if not all then
        all = F.DailyBuild(e, h, nil)
        if not all then return nil end
        memo.all[itemID] = all
    end
    if not fromDay then return all end
    local byDay = memo.from[fromDay]
    if not byDay then
        -- (Update 120, the memory) a few start days kept at once: each kept map holds a slot for every item it ever
        -- held (thousands), long after the items themselves are let go
        memo.fromN = (memo.fromN or 0) + 1
        if memo.fromN > 4 then memo.from, memo.fromN = {}, 1 end
        byDay = setmetatable({}, WEAK_V)
        memo.from[fromDay] = byDay
    end
    local m = byDay[itemID]
    if m then return m end
    local out, any = {}, false
    for d, row in pairs(all) do if d >= fromDay then out[d] = row; any = true end end
    if not any then return nil end
    byDay[itemID] = out
    return out
end
-- (Update 97, Jay: "the game stutters at login") the feed's lows from `fromDay` on into the caller's map (day -> low),
-- the days it already has kept: for the market's build, which reads every item once - no table made, no text joined
function F.LowsInto(itemID, fromDay, map, house)
    local h = F.House(house)
    local e = h and h.items[itemID]
    local s = e and e.lowsRaw
    if not (s and s ~= "") then return false end
    local pos, k, any = 1, 0, false
    local day0 = FT.Day0()
    while true do
        k = k + 1
        local c = s:find(",", pos, true)
        local d = math.floor(((h.firstDay + k - 1) * 86400 + 43200 - day0) / 86400)
        if d >= fromDay and not map[d] then
            local low = DecAt(s, pos, (c or #s + 1) - 1)
            if low then map[d], any = low, true end
        end
        if not c then break end
        pos = c + 1
    end
    return any
end
-- (Update 119, the lag) no joined copy of the text, no day worked out through FT.Day, and one { low = x } row per price
-- shared by every item and day that has it (rows are only read): ~9 KB of garbage an item before, at every read
local lowRow = setmetatable({}, WEAK_V)
function F.DailyBuild(e, h, fromDay)
    local s = e.lowsRaw
    if not (s and s ~= "") then return nil end
    local out, any, k, pos = {}, false, 0, 1
    local day0 = FT.Day0()
    while true do
        k = k + 1
        local c = s:find(",", pos, true)
        local low = DecAt(s, pos, (c or #s + 1) - 1)
        if low then
            -- the feed's days are UTC days: each counts for the day its middle falls on here
            local d = math.floor(((h.firstDay + k - 1) * 86400 + 43200 - day0) / 86400)
            if not fromDay or d >= fromDay then
                local row = lowRow[low]
                if not row then row = { low = low }; lowRow[low] = row end
                out[d] = row
                any = true
            end
        end
        if not c then break end
        pos = c + 1
    end
    return any and out or nil
end

-- the days the feed really saw the whole market (our days), for "how long it has been watched"
function F.Days(house)
    local h = F.House(house)
    if not h then return nil end
    local out = {}
    for _, d in ipairs(h.seen) do out[#out + 1] = FT.Day(d * 86400 + 43200) end
    return out
end

-- What sold over the feed's 7 days, in the shape FT.Sales.Rate gives (nil: watched under an hour)
-- (Update 119, the lag) one table per item while anything holds it: the brain asked ~20,000 times in its first pass,
-- a new table each time (callers only read it)
local rateMemo = setmetatable({}, { __mode = "k" })
function F.Rate(itemID, house)
    local h = F.House(house)
    local e = h and h.items[itemID]
    if not e or (e.hours or 0) < 1 then return nil end
    local memo = rateMemo[h]
    if not memo then memo = setmetatable({}, WEAK_V); rateMemo[h] = memo end
    local kept = memo[itemID]
    if kept then return kept end
    -- (Update 69) under a day watched: what sold, not stretched to a day. A house new to the feed has its first
    -- days started from a similar house's sales (h.est hours of them): marked, so the pages say "est."
    local r = {
        perDay = e.sold / (math.max(e.hours, 24) / 24), sold = e.sold, avgPrice = e.sold > 0 and e.value / e.sold or nil,
        hours = e.hours, relisted = 0, expired = e.expired, added = 0, feed = true,
        short = e.hours < 24, est = (h.est or 0) > 0 or nil,
    }
    memo[itemID] = r
    return r
end

-- (Update 69) an item with no sale this week but some this month (gear, patterns): what they sold for on
-- average, and how many. nil: none this month either (or an older feed)
function F.Month(itemID, house)
    local h = F.House(house)
    local rest = h and h.monthRaw and Piece(h.text.month, h.monthRaw[itemID])
    if not rest then return nil end
    local a, n = rest:match("^([^,]*),([^,]*)$")
    a, n = Dec(a), Dec(n)
    if not (a and n and n > 0) then return nil end
    return a, n
end

---------------------------------------------------------------------------
-- Into the history: the feed as a scan of the whole market
---------------------------------------------------------------------------
local taking = false

function F.Take()
    if taking or not F.On() then return end
    if FT.Scanner and FT.Scanner.mode then return end -- a scan of our own is running: it wins anyway
    local h = F.House()
    if not (h and h.t and h.count > 0) then return end
    local own = FT.Hist.MarketTime()
    if own and own >= h.t then return end           -- our own (or a received) scan is newer
    if FT.Hist.HasScan(h.t) then return end         -- taken before
    taking = true
    local sum = FT.Scanner.NewSummary()
    local ids = {}
    for id in pairs(h.raw) do ids[#ids + 1] = id end
    -- a little each frame (only the price and how many are listed are read)
    FT.Job("feed:read", #ids, function(k)
        local id = ids[k]
        local p, q = (Piece(h.text.data, h.raw[id]) or ""):match("^([^,]*),([^,]*),")
        p, q = Dec(p), Dec(q)
        if p and p > 0 and q and q > 0 then
            sum.items[id] = { p = p, q = q }
            sum.count = sum.count + 1
        end
    end, function()
        FT.Scanner.SaveSummary(sum, h.t, "feed", function(items)
            taking = false
            FT.Debug("feed: taken", items, "items of", FT.Ago(h.t))
            FT.Fire("FT_SCAN_DONE", "feed")
        end)
    end)
end

FT.On("FT_READY", function() C_Timer.After(2, F.Take) end)
FT.On("FT_HOUSE_CHANGED", function() C_Timer.After(0.5, F.Take) end)
FT.On("FT_SOURCES_CHANGED", function() wipe(parsed); wipe(reading); region = nil end)
FT.On("FT_SETTINGS_CHANGED", function() wipe(parsed); wipe(reading); region = nil end)
FT.On("FT_READY", function() F.Warm() end)
-- not on: said once a login, with what to do
FT.On("FT_READY", function()
    C_Timer.After(6, function()
        local why = F.WhyOff()
        if why and F.Loaded() and not (FT.S and FT.S.useFeed == false) then
            FT.Print(FT.C("accent", L["Blizzard's prices aren't loading"]) .. ": " .. why)
        end
    end)
end)

---------------------------------------------------------------------------
-- What the login or /reload brought: new prices, or the same ones
---------------------------------------------------------------------------
-- The game reads the price file only at login or /reload, and the addon can't see the disk in between: it can't
-- know when newer prices have been downloaded (by the companion app or an addon update), so it doesn't guess. It says, once
-- after loading, whether these are newer than the ones it had last time - and remembers them (the saved data is
-- written at every reload: the companion app reads it to tell what the game has).
local OLD = 2 * 3600
local OLD_DAILY = 36 * 3600 -- (Wolf's Den) daily prices: old after a day and a half

-- the prices are over two hours old (Blizzard's own time; daily ones, a day and a half): shown in yellow
function F.Stale()
    local t = F.On() and F.Time()
    return t ~= nil and time() - t > (FT.FEED.daily and OLD_DAILY or OLD)
end

local function Report()
    if not F.On() or not FT.db then return end
    local h = F.House()
    if not h or not h.t then return end
    local key = tostring(F.HouseID(FT.house) or "?")
    local seen = FT.db.feedLoaded
    if type(seen) ~= "table" then seen = {}; FT.db.feedLoaded = seen end
    local last = tonumber(seen[key])
    seen[key] = h.t
    FT.db.feedBuilt = FT.FEED.built
    -- (Update 71) no line of its own: the login's portfolio line says the prices' age when they're old
    F.loadedNew = last and h.t > last or nil
end

FT.On("FT_READY", function() C_Timer.After(4, Report) end)

-- for the status bar and /wolf debug
function F.Describe()
    if not F.Loaded() then return L["no price feed in this version"] end
    local r = Region()
    if not r then return L["the price feed has no prices for your region"] end
    local hid = F.HouseID(FT.house)
    if not hid then return L["the price feed doesn't know your realm's auction house"] end
    local h = F.House()
    if not h then return L["the price feed has no prices for this auction house"] end
    return string.format(L["price feed: %s items, %s"], FT.Num(h.count), FT.Ago(h.t))
end
