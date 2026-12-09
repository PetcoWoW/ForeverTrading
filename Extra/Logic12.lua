-- Wolf: the market's calendar, the auction house's spread, and the cases (Update 112, the paper-trading study of
-- Dec 9). (This file held the closed beta's sign-ups, Updates 81-108, then waited as a spare.)
--
-- What the lab found, on twelve US houses, every buy at an honest price (tools/study/lab: invest.py, trades.py, the
-- daily paper ledger): making a raid consumable that sells 15%+ over its materials after the cut paid (+162g per
-- 1,000g, 87% won, on both halves of the houses); Flip's deals paid; holding materials for a week, "buy under X"
-- and parking near the vendor price lost once the price of a visit and the price you sell at were counted. And
-- timing decides selling: in the run-up, selling early was wrong (prices kept climbing); the stock held back comes
-- out after the raids open, and burns over the next two raid weeks (Classic's precedent).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- The calendar: the raids' opening, each region's weekly reset, the market's phase
---------------------------------------------------------------------------
local Cal = {}
FT.Cal = Cal

-- weekly reset by region (Blizzard, "Forever Raids Go Live December 9"), in UTC: weekday from Monday = 0
--   US and Latin America: Tuesdays 7:00 am PST (15:00 UTC) · Europe: Wednesdays 5:00 am CET (04:00 UTC)
--   Korea: Thursdays 8:00 am KST, Taiwan: Thursdays 7:00 am CST (both Wednesday 23:00 UTC)
local RESET = { [1] = { 1, 15 }, [3] = { 2, 4 }, [2] = { 2, 23 }, [4] = { 2, 23 } }
local DAY = 86400
local BURN_DAYS = 14 -- after the first reset: the stock held back gets burned (Classic: about two raid weeks)

local function Reset()
    local id = GetCurrentRegion and GetCurrentRegion()
    return RESET[id] or RESET[1]
end

-- the next weekly reset at or after t (unix time)
function Cal.NextReset(t)
    t = t or time()
    -- the game's own word first (its calendar's raid resets, read at login), when it has one this coming week
    local g = Cal.GameReset and Cal.GameReset(t)
    if g and g - t <= 7 * DAY then return g end
    local wd, hour = Reset()[1], Reset()[2]
    local base = math.floor(t / DAY)
    for k = 0, 7 do
        local d = base + k
        if (d + 3) % 7 == wd then -- 1 Jan 1970 was a Thursday (Monday = 0 makes it 3)
            local at = d * DAY + hour * 3600
            if at >= t then return at end
        end
    end
    return (base + 7) * DAY + hour * 3600
end

-- the market's phase: { key, name, text, ends } - "runup" before the raids open, "launch" until the first reset
-- after, "burn" the two raid weeks after it, then "settled"; nil when Wolf has no raid date
local NAMES = {
    runup = "The run-up", launch = "Launch week", burn = "Raid weeks 2-3", settled = "A settled market",
}
local TEXTS = {
    runup = "Raid stock is still climbing: hold what you stocked until the raids open.",
    launch = "The raids are open: what raiders stocked for sells now, and the stock held back is coming out.",
    burn = "Raiders burn through the stock: sell what's left before reset day, when they restock.",
    settled = "Weekly raid demand: buy the dips, sell before reset day.",
}
function Cal.Phase(now)
    now = now or time()
    local opens = FT.FUTURES and FT.FUTURES.opens
    if not opens then return nil end
    local key, ends
    if now < opens then
        key, ends = "runup", opens
    else
        local first = Cal.NextReset(opens + 60)
        if now < first then key, ends = "launch", first
        elseif now < first + BURN_DAYS * DAY then key, ends = "burn", first + BURN_DAYS * DAY
        else key = "settled" end
    end
    return { key = key, name = L[NAMES[key]], text = L[TEXTS[key]], ends = ends }
end

-- what's coming in the next `days`: the raids' opening and the weekly resets, { t, kind, text }
function Cal.Events(days, now)
    now = now or time()
    local stop = now + (days or 7) * DAY
    local out = {}
    local opens = FT.FUTURES and FT.FUTURES.opens
    if opens and opens >= now and opens < stop then
        out[#out + 1] = { t = opens, kind = "raid", text = L["Raids open"] }
    end
    local r = Cal.NextReset(now)
    while r < stop do
        if not opens or r > opens then out[#out + 1] = { t = r, kind = "reset", text = L["Raid reset"] } end
        r = Cal.NextReset(r + 60)
    end
    table.sort(out, function(a, b) return a.t < b.t end)
    return out
end

---------------------------------------------------------------------------
-- The spread: what a buy really costs and what a sale really brings
---------------------------------------------------------------------------
local Spread = {}
FT.Spread = Spread

-- what a sale brings, apiece, after the cut: the lowest listing (you sell at it, matching), never the average of
-- what sold (a few dear sales blow that up)
function Spread.Sell(id)
    local s = FT.An and FT.An.Stats(id)
    local p = s and s.price
    if not p then return nil end
    if s.sale and s.sale < p then p = s.sale end
    return p * (1 - FT.Cut())
end

-- what buying `qty` costs apiece: up the listings when the scan's are fresh (FT.Craft's cheapest way), else the
-- lowest price
function Spread.Buy(id, qty)
    if FT.Craft and FT.Craft.UnitCost then
        local unit = FT.Craft.UnitCost(id, qty or 1)
        if unit then return unit end
    end
    return FT.Price(id)
end

---------------------------------------------------------------------------
-- The cases: what Wolf would do with your gold now, each with why, how in, how out and what if it goes wrong
---------------------------------------------------------------------------
local Cases = {}
FT.Cases = Cases

local MIN_MARGIN = 0.15 -- the product after the cut over its materials (the lab's line)
local MIN_PER_DAY = 5   -- products sold a day
local MAX_MAKE = 40     -- crafts at once at most
local GOLD_SHARE = 0.1  -- of the gold you can spend (over your floor), one case at most (the lab's sizing)
local RAID_SELLS = 5    -- a raid item you hold that sells this many a day can be sold into the raid nights

local function Money(v) return FT.Money(math.floor((v or 0) + 0.5), "short") end

-- the raid items: what raiders burn (the pre-raid study's consumables) and what those are made of
local raidSet, raidAt
local function RaidItems()
    if raidSet and GetTime() - raidAt < 300 then return raidSet end
    raidSet, raidAt = {}, GetTime()
    for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do if c.id then raidSet[c.id] = "consumable" end end
    local F = FT.Futures
    local ok, mats = pcall(function() return F and F.Materials and F.Materials(40) end)
    for _, m in ipairs(ok and mats or {}) do if m.id and not raidSet[m.id] then raidSet[m.id] = "material" end end
    return raidSet
end
Cases.RaidItems = RaidItems

-- 1. craft the spread: a recipe one of yours knows, its product 15%+ over its materials after the cut, that sells 5+
-- a day, no cooldown craft (once a day can't be made in bulk). Make about half a day's sales: the margin closes as
-- more crafters join. From FT.Craft's profit list (worked out in the background; nil until it's ready)
function Cases.Crafts()
    local C = FT.Craft
    local list = C and C.ProfitCrafts and C.ProfitCrafts()
    if not list then return nil end
    local out = {}
    local budget = (FT.Spendable and FT.Spendable() or (GetMoney and GetMoney()) or 0) * GOLD_SHARE
    for _, x in ipairs(list) do
        local r, e = x.recipe, x.eval
        if x.mode == "sell" and x.known and not x.cooldown and (x.perDay or 0) >= MIN_PER_DAY and e and e.cost and e.cost > 0 then
            local qty = r.outputQty or 1
            local sell = Spread.Sell(r.output)
            local brings = sell and sell * qty
            -- half a day's sales, a tenth of what you can spend, forty at most: none when you can't afford one
            local make = brings and math.min(math.floor(x.perDay * 0.5 / qty), math.floor(budget / e.cost), MAX_MAKE) or 0
            if brings and brings >= e.cost * (1 + MIN_MARGIN) and make >= 1 then
                out[#out + 1] = {
                    kind = "CRAFT", id = r.output, recipe = r, make = make, cost = e.cost, brings = brings,
                    margin = brings / e.cost - 1, gold = (brings - e.cost) * make, perDay = x.perDay,
                    who = C.KnownByText(r),
                    why = string.format(L["Sells for %s after the cut; its materials cost %s at today's prices (+%d%%)."],
                        Money(brings), Money(e.cost), math.floor((brings / e.cost - 1) * 100 + 0.5)),
                    getIn = string.format(L["Make %d (%s)."], make, C.KnownByText(r)),
                    getOut = string.format(L["Post them at the lowest price, matching it: %s sell a day."], FT.Num(math.floor(x.perDay + 0.5))),
                    ifWrong = L["The margin closes as more crafters join: make one day's sales at a time, and check it again tomorrow."],
                }
            end
        end
    end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    return out
end

-- 2. sell into the raids: raid items you hold, by the market's phase. In the run-up, none (selling early was wrong:
-- prices kept climbing); launch week: half now, half kept for raid weeks 2-3; raid weeks 2-3: the rest, before reset
function Cases.Sells(now)
    local ph = Cal.Phase(now)
    if not ph or (ph.key ~= "launch" and ph.key ~= "burn") then return {}, ph end
    local out = {}
    local raid = RaidItems()
    for id in pairs(raid) do
        local held = FT.Port and FT.Port.Count(id) or 0
        local s = held > 0 and FT.An.Stats(id)
        local rate = s and s.sales
        local each = Spread.Sell(id)
        if s and each and rate and (rate.perDay or 0) >= RAID_SELLS then
            local n = ph.key == "launch" and math.max(1, math.ceil(held / 2)) or held
            out[#out + 1] = {
                kind = "SELL", id = id, qty = n, held = held, each = each, gold = each * n, perDay = rate.perDay,
                why = ph.key == "launch" and L["The raids are open: raiders buy what they stocked for, and the stock held back is coming out."]
                    or L["Raid weeks 2-3: raiders burn through the stock; sell before reset day, when they restock."],
                getIn = string.format(L["You have %s."], FT.Num(held)),
                getOut = string.format(L["Sell %s at the lowest price, a raid night's worth at a time."], FT.Num(n)),
                ifWrong = ph.key == "launch" and L["If it keeps climbing, the half you kept rides it into raid weeks 2-3."]
                    or L["Weekly demand stays: what doesn't sell this week sells next raid night."],
            }
        end
    end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    return out, ph
end

-- 3. watching: raid items that sell 5+ a day, and the price that would make them a buy - 15% under their usual. Not
-- a buy yet: buying the dump hasn't paid in the lab so far (the paper ledger decides). { id, trigger, price }
function Cases.Watching()
    local out = {}
    for id in pairs(RaidItems()) do
        local s = FT.An.Stats(id)
        local rate = s and s.sales
        -- within 15% of the price that would make it a buy: the ones worth watching
        if s and s.price and s.avg and rate and (rate.perDay or 0) >= MIN_PER_DAY and s.price <= s.avg * 0.85 * 1.15 then
            out[#out + 1] = { id = id, trigger = s.avg * 0.85, price = s.price, near = s.price / (s.avg * 0.85) }
        end
    end
    table.sort(out, function(a, b) return a.near < b.near end)
    return out
end

-- the lab's track record for a kind of case, from the price feed (the robot's paper ledger, no prices): nil when
-- the feed carries none yet. { picks, per1000, won }
function Cases.Record(rule)
    local lab = FT.FEED and FT.FEED.lab
    local r = type(lab) == "table" and lab[rule]
    if type(r) ~= "table" then return nil end
    return { picks = tonumber(r[1]) or 0, per1000 = tonumber(r[2]) or 0, won = tonumber(r[3]) or 0 }
end

-- everything, ranked by the gold it brings: the cases Invest and Today show
function Cases.All(now)
    local out = {}
    for _, c in ipairs(Cases.Sells(now)) do out[#out + 1] = c end
    for _, c in ipairs(Cases.Crafts() or {}) do out[#out + 1] = c end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    return out
end

---------------------------------------------------------------------------
-- (Update 112, Jay: "let it hook to the in-game calendar so it knows all the events ahead of time, including PvP
-- weekends... the Christmas one has people making cookies, which requires small eggs") The game's own calendar,
-- read at login: its holidays, battleground weekends and raid resets join Wolf's event list (FT.SRC_EVENTS, from
-- Forever's data), and win where both have one - the game's is the live one. Kept between logins (FT.db.gameCal), so
-- a character that hasn't opened the calendar yet still knows. What each event moves is the season book's
-- (Data/Extra4.lua: Winter Veil's Small Eggs, the battleground weeks' PvP kit, the Faire's turn-ins).
---------------------------------------------------------------------------
local TITLE_KINDS = {
    { "darkmoon", "faire" }, { "winter veil", "veil" }, { "call to arms", "bg" }, { "warsong", "bg" },
    { "arathi", "bg" }, { "alterac", "bg" }, { "darkspear", "bg" }, { "lunar festival", "lunar" },
    { "love is in the air", "love" }, { "noblegarden", "noble" }, { "midsummer", "midsummer" },
    { "hallow", "hallow" }, { "harvest festival", "harvest" }, { "children's week", "children" },
}
local function KindOf(title, calType)
    if calType == "RAID_RESET" or calType == "RAID_LOCKOUT" then return "reset" end
    local t = type(title) == "string" and title:lower() or ""
    for _, k in ipairs(TITLE_KINDS) do
        if t:find(k[1], 1, true) then return k[2] end
    end
    return nil
end

-- the calendar's times are the realm's: to unix time through the realm's clock now
local function Unix(ct, delta)
    if type(ct) ~= "table" or not ct.year then return nil end
    return time({ year = ct.year, month = ct.month, day = ct.monthDay, hour = ct.hour or 0, min = ct.minute or 0 }) + delta
end

-- every holiday, battleground weekend and raid reset of this month and the next: { t, hours, kind, name, "" }
function Cal.ReadGame()
    if not (C_Calendar and C_Calendar.GetNumDayEvents and C_Calendar.GetDayEvent) then return nil end
    local now = (GetServerTime and GetServerTime()) or time()
    local cur = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    local delta = cur and (now - Unix(cur, 0)) or 0
    local out, seen = {}, {}
    for offset = 0, 1 do
        local info = C_Calendar.GetMonthInfo and C_Calendar.GetMonthInfo(offset)
        for day = 1, (info and info.numDays) or 31 do
            local n = C_Calendar.GetNumDayEvents(offset, day) or 0
            for i = 1, n do
                local ok, e = pcall(C_Calendar.GetDayEvent, offset, day, i)
                if ok and type(e) == "table" and (e.sequenceType == "START" or e.sequenceType == "" or e.sequenceType == nil) then
                    local kind = KindOf(e.title, e.calendarType)
                    local t = kind and Unix(e.startTime, delta)
                    local ends = t and (Unix(e.endTime, delta) or (t + 3600))
                    local key = t and (kind .. ":" .. math.floor(t / 3600))
                    if t and not seen[key] and ends > now then
                        seen[key] = true
                        out[#out + 1] = { t, math.max(1, math.floor((ends - t) / 3600 + 0.5)), kind, e.title or kind, "" }
                    end
                end
            end
        end
    end
    return out
end

-- the game's events into Wolf's list: one of the same kind within a day and a half of a stored one replaces it
function Cal.Merge(game)
    if type(game) ~= "table" then return 0 end
    FT.SRC_EVENTS = FT.SRC_EVENTS or {}
    local list, added = FT.SRC_EVENTS, 0
    for _, g in ipairs(game) do
        if g[3] ~= "reset" then
            local same
            for _, e in ipairs(list) do
                if e[3] == g[3] and math.abs(e[1] - g[1]) < 36 * 3600 then same = e break end
            end
            if same then same[1], same[2], same[4] = g[1], g[2], g[4] else list[#list + 1] = { g[1], g[2], g[3], g[4], g[5] }; added = added + 1 end
        end
    end
    table.sort(list, function(a, b) return a[1] < b[1] end)
    return added
end

-- the raid resets the game says (nil: none read): the next at or after t
function Cal.GameReset(t)
    local best
    for _, g in ipairs(FT.db and FT.db.gameCal and FT.db.gameCal.events or {}) do
        if g[3] == "reset" and g[1] >= t and (not best or g[1] < best) then best = g[1] end
    end
    return best
end

local function Take()
    local game = Cal.ReadGame()
    if not (game and game[1]) then return end
    if FT.db then FT.db.gameCal = { at = time(), events = game } end
    if Cal.Merge(game) >= 0 then FT.Fire("FT_CALENDAR_CHANGED") end
end

FT.On("FT_READY", function()
    -- last login's reading first (the game's calendar answers only after it's asked)
    local kept = FT.db and FT.db.gameCal
    if kept and type(kept.events) == "table" then Cal.Merge(kept.events) end
    if not (C_Calendar and C_Calendar.OpenCalendar) then return end
    local f = CreateFrame("Frame")
    f:RegisterEvent("CALENDAR_UPDATE_EVENT_LIST")
    f:SetScript("OnEvent", function() FT.Debounce("gameCalendar", 2, Take) end)
    C_Timer.After(8, function() pcall(C_Calendar.OpenCalendar) end)
end)

---------------------------------------------------------------------------
-- (Update 112, Jay: "refresh on the hourly or instant market update... and it doesn't lag") the page you're on is
-- drawn again when new prices come in (a scan, the hourly file, a friend's prices): at most once every 15 seconds,
-- however many come in, and only while Wolf's window is open; "prices updated 4m ago" says how fresh they are
---------------------------------------------------------------------------
FT.Live = FT.Live or { at = 0 }
local LIVE = { today = true, signals = true, radar = true, portfolio = true }
FT.On("FT_PRICES_CHANGED", function(src)
    if src == "vendor" or src == "clear" then return end
    FT.Live.at = time()
    if FT.Live.due then return end
    FT.Live.due = true
    C_Timer.After(15, function()
        FT.Live.due = nil
        if not (FT.IsShown and FT.IsShown()) then return end
        local T = FT.Tabs and FT.Tabs[FT.currentTab]
        if LIVE[FT.currentTab] and T and T.Refresh then pcall(T.Refresh) end
    end)
end)
function FT.Live.Line()
    local t = math.max(FT.Live.at or 0, (FT.FEED and FT.FEED.built) or 0)
    if t <= 0 then return nil end
    return string.format(L["prices updated %s"], FT.Ago(t))
end
