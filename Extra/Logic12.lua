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
-- (Update 117, Jay: "the whole add-on should feel like it's alive") every page, and on your own changes too (what you
-- made, your bags, your auctions, a cooldown), not only on prices
local LIVE = { today = true, signals = true, radar = true, portfolio = true, market = true, craft = true, pvp = true, sessions = true }
local function Breathe(delay)
    if FT.Live.due then return end
    FT.Live.due = true
    C_Timer.After(delay, function()
        FT.Live.due = nil
        if not (FT.IsShown and FT.IsShown()) then return end
        local T = FT.Tabs and FT.Tabs[FT.currentTab]
        if LIVE[FT.currentTab] and T and T.Refresh then pcall(T.Refresh) end
    end)
end
FT.Live.Breathe = Breathe
FT.On("FT_PRICES_CHANGED", function(src)
    if src == "vendor" or src == "clear" then return end
    FT.Live.at = time()
    Breathe(15)
end)
-- (looting fills your bags all evening: a bag change waits a little longer, so farming never lags the window)
for ev, wait in pairs({ FT_COOLDOWNS_CHANGED = 3, FT_RECIPES_CHANGED = 5, FT_INTEL_CHANGED = 5, FT_OWNED_CHANGED = 10, FT_INVENTORY_CHANGED = 20 }) do
    FT.On(ev, function() Breathe(wait) end)
end
function FT.Live.Line()
    local t = math.max(FT.Live.at or 0, (FT.FEED and FT.FEED.built) or 0)
    if t <= 0 then return nil end
    return string.format(L["prices updated %s"], FT.Ago(t))
end

---------------------------------------------------------------------------
-- (Update 113, Jay: "new WoWHead update could shake up the market") Blizzard's crafting cost cuts of 9 December 2026
-- (Wowhead: "Massive Crafting Cost Nerfs in WoW Forever"), live before Blizzard's recipe API carries them: each
-- recipe Wowhead's list pins down (84 of them, by their old amounts), as { reagent, old, new } (old 0: added, new 0:
-- removed). A recipe is changed only while it still reads the old amounts - once Blizzard's API (the weekly recipe
-- job) or your own profession window has the new ones, this does nothing. Your saved recipes too: until you open the
-- profession window again, they're the amounts from before.
---------------------------------------------------------------------------
local HOTFIX_DEC9 = {
    { "R", 54416, 249442, { {11178,3,2} } }, -- Libram of Invocation
    { "R", 54424, 249453, { {11178,6,4}, {249430,4,2} } }, -- Radiant Staff
    { "R", 54425, 249454, { {11177,4,2}, {249430,4,2} } }, -- Dreamstaff
    { "R", 54426, 249455, { {11177,1,2} } }, -- Truesilver Conduit
    { "R", 54775, 250563, { {7971,6,3}, {12359,20,12} } }, -- Warder's Sabatons
    { "R", 54776, 250564, { {12359,20,12}, {13926,6,1} } }, -- Prefect's Sabatons
    { "R", 54777, 250565, { {7079,6,3}, {12359,20,12} } }, -- Justicar's Sabatons
    { "R", 54785, 250573, { {7971,10,5}, {12359,24,16} } }, -- Warder's Waistguard
    { "R", 54786, 250574, { {12359,24,16}, {13926,10,1} } }, -- Prefect's Waistguard
    { "R", 54787, 250575, { {7079,10,5}, {12359,24,16} } }, -- Justicar's Waistguard
    { "R", 54790, 250578, { {3860,20,12}, {7971,8,4} } }, -- Warder's Pauldrons
    { "R", 54791, 250579, { {3860,20,12}, {13926,8,1} } }, -- Prefect's Pauldrons
    { "R", 54792, 250580, { {3860,20,12}, {7079,8,4} } }, -- Justicar's Pauldrons
    { "R", 54795, 250583, { {7971,6,3}, {12359,16,10} } }, -- Warder's Wristguards
    { "R", 54796, 250584, { {12359,16,10}, {13926,6,1} } }, -- Prefect's Wristguards
    { "R", 54797, 250585, { {7079,6,3}, {12359,16,10} } }, -- Justicar's Wristguards
    { "R", 54807, 250595, { {251291,24,16} } }, -- Enriched Thorium Breastplate
    { "R", 54826, 250614, { {12359,20,12}, {251291,8,6} } }, -- Thorium Cestus
    { "R", 55045, 252589, { {7070,8,3} } }, -- Skycaller's Mail Belt
    { "R", 55046, 252588, { {7069,8,3} } }, -- Stalker's Mail Belt
    { "R", 55057, 252577, { {7070,6,2} } }, -- Skycaller's Mail Sabatons
    { "R", 55058, 252576, { {7069,6,2} } }, -- Stalker's Mail Sabatons
    { "R", 55067, 252567, { {7070,3,1} } }, -- Skycaller's Mail Shoulders
    { "R", 55068, 252566, { {7069,3,1} } }, -- Stalker's Mail Shoulders
    { "R", 55093, 252476, { {7070,8,3} } }, -- Skycaller's Leather Waistguard
    { "R", 55094, 252475, { {7067,8,3} } }, -- Warden's Leather Waistguard
    { "R", 55105, 252471, { {7070,6,2} } }, -- Skycaller's Leather Boots
    { "R", 55106, 252470, { {7067,6,2} } }, -- Warden's Leather Boots
    { "R", 55117, 252537, { {7070,3,1} } }, -- Skycaller's Leather Shoulders
    { "R", 55118, 252536, { {7067,3,1} } }, -- Warden's Leather Shoulders
    { "R", 55145, 252458, { {249410,8,4} } }, -- Totemic Leather Leggings
    { "R", 55424, 253887, { {2996,12,8} } }, -- Novice Ardent's Sash
    { "R", 55481, 254001, { {3577,2,1}, {249409,2,1}, {249430,2,1} } }, -- Gilded Slippers
    { "R", 55482, 254003, { {7079,2,1}, {249409,2,1}, {249430,2,1} } }, -- Frothing Slippers
    { "R", 55485, 254009, { {13926,2,1}, {249409,2,1}, {249430,2,1} } }, -- Golden Slippers
    { "R", 55486, 254011, { {11178,2,1}, {249409,2,1}, {249430,2,1} } }, -- Radiant Slippers
    { "R", 55491, 254021, { {4339,12,6} } }, -- Gilded Handwraps
    { "R", 55492, 254023, { {4339,12,6}, {7079,4,2} } }, -- Frothing Handwraps
    { "R", 55493, 254025, { {4339,12,6}, {7077,4,2} } }, -- Fiery Handwraps
    { "R", 55494, 254027, { {4339,12,6}, {7971,4,2} } }, -- Black Handwraps
    { "R", 55495, 254029, { {4339,12,6}, {13926,4,1} } }, -- Golden Handwraps
    { "R", 55496, 254031, { {4339,12,6}, {11178,4,2} } }, -- Radiant Handwraps
    { "R", 55499, 254037, { {3577,12,6}, {4339,28,8}, {249409,4,2}, {249430,6,3} } }, -- Gilded Cord
    { "R", 55500, 254039, { {4339,28,8}, {7079,12,6}, {249409,4,2}, {249430,6,3} } }, -- Frothing Cord
    { "R", 55501, 254041, { {4339,28,8}, {7077,12,6}, {249409,4,2}, {249430,6,3} } }, -- Fiery Cord
    { "R", 55502, 254043, { {4339,28,8}, {7971,12,6}, {249409,4,2}, {249430,6,3} } }, -- Black Cord
    { "R", 55503, 254045, { {4339,28,8}, {13926,12,1}, {249409,4,2}, {249430,6,3} } }, -- Golden Cord
    { "R", 55504, 254047, { {4339,28,8}, {11178,12,2}, {249409,4,2}, {249430,6,3} } }, -- Radiant Cord
    { "R", 55505, 254049, { {3577,8,4}, {4339,16,8}, {11175,2,0}, {249409,3,2}, {249430,4,2} } }, -- Nethergeld Shoulders
    { "R", 55506, 254051, { {4339,16,8}, {7079,8,4}, {11175,2,0}, {249409,3,2}, {249430,4,2} } }, -- Netherfroth Shoulders
    { "R", 55507, 254053, { {4339,16,8}, {7077,8,4}, {11175,2,0}, {249409,3,2}, {249430,4,2} } }, -- Netherflame Shoulders
    { "R", 55508, 254055, { {4339,16,8}, {7971,8,4}, {11175,2,0}, {249409,3,2}, {249430,4,2} } }, -- Netherpearl Shoulders
    { "R", 55509, 254057, { {4339,16,8}, {11175,2,0}, {13926,8,1}, {249409,3,2}, {249430,4,2} } }, -- Nethershine Shoulders
    { "R", 55510, 254059, { {4339,16,8}, {11175,2,0}, {11178,8,2}, {249409,3,2}, {249430,4,2} } }, -- Netherlight Shoulders
    { "R", 55511, 254061, { {3577,10,6}, {4339,18,10}, {11175,4,0}, {249409,4,2}, {249430,6,4} } }, -- Nethergeld Cuffs
    { "R", 55512, 254063, { {4339,18,10}, {7079,10,6}, {11175,4,0}, {249409,4,2}, {249430,6,4} } }, -- Netherfroth Cuffs
    { "R", 55513, 254065, { {4339,18,10}, {7077,10,6}, {11175,4,0}, {249409,4,2}, {249430,6,4} } }, -- Netherflame Cuffs
    { "R", 55514, 254067, { {4339,18,10}, {7971,10,6}, {11175,4,0}, {249409,4,2}, {249430,6,4} } }, -- Netherpearl Cuffs
    { "R", 55515, 254069, { {4339,18,10}, {11175,4,0}, {13926,10,1}, {249409,4,2}, {249430,6,4} } }, -- Nethershine Cuffs
    { "R", 55516, 254071, { {4339,18,10}, {11175,4,0}, {11178,10,2}, {249409,4,2}, {249430,6,4} } }, -- Netherlight Cuffs
    { "R", 55521, 254081, { {3577,12,6}, {14048,8,4}, {249409,5,4}, {249430,8,4} } }, -- Gilded Waistcord
    { "R", 55522, 254083, { {7079,12,6}, {14048,8,4}, {249409,5,4}, {249430,8,4} } }, -- Frothing Waistcord
    { "R", 55523, 254085, { {7077,12,6}, {14048,8,4}, {249409,5,4}, {249430,8,4} } }, -- Fiery Waistcord
    { "R", 55524, 254087, { {7971,12,6}, {14048,8,4}, {249409,5,4}, {249430,8,4} } }, -- Black Waistcord
    { "R", 55525, 254089, { {13926,12,2}, {14048,8,4}, {249409,5,4}, {249430,8,4} } }, -- Golden Waistcord
    { "R", 55526, 254091, { {11178,12,2}, {14048,8,4}, {249409,5,4}, {249430,8,4} } }, -- Radiant Waistcord
    { "R", 55528, 254095, { {3577,4,2}, {249409,4,2}, {249430,4,2} } }, -- Gilded Gloves
    { "R", 55529, 254097, { {7079,4,2}, {249409,4,2}, {249430,4,2} } }, -- Frothing Gloves
    { "R", 55532, 254103, { {13926,4,1}, {249409,4,2}, {249430,4,2} } }, -- Golden Gloves
    { "R", 55533, 254105, { {11178,4,1}, {249409,4,2}, {249430,4,2} } }, -- Radiant Gloves
    { "R", 55534, 254107, { {3577,14,6}, {14048,10,6}, {249409,6,4}, {249430,10,6} } }, -- Gilded Sandals
    { "R", 55535, 254109, { {7079,14,6}, {14048,10,6}, {249409,6,4}, {249430,10,6} } }, -- Frothing Sandals
    { "R", 55536, 254111, { {7077,14,6}, {14048,10,6}, {249409,6,4}, {249430,10,6} } }, -- Fiery Sandals
    { "R", 55537, 254113, { {7971,14,6}, {14048,10,6}, {249409,6,4}, {249430,10,6} } }, -- Black Sandals
    { "R", 55538, 254115, { {13926,14,2}, {14048,10,6}, {249409,6,4}, {249430,10,6} } }, -- Golden Sandals
    { "R", 55539, 254117, { {11178,14,2}, {14048,10,6}, {249409,6,4}, {249430,10,6} } }, -- Radiant Sandals
    { "R", 56792, 260827, { {7082,6,0}, {16204,6,2}, {248820,2,0}, {248823,4,0}, {251290,2,0}, {15992,0,2}, {15994,0,2} } }, -- Stealthman 52
    { "E", 51696, 0, { {12735,2,1}, {13180,5,2} } }, -- Enchant Gloves - Holy Power
    { "E", 51697, 0, { {12753,2,1} } }, -- Enchant Gloves - Arcane Power
    { "E", 54408, 0, { {249409,4,2} } }, -- Enchant Weapon - Revelation
    { "E", 54419, 0, { {11178,3,2}, {249409,4,2}, {249430,4,2} } }, -- Enchant Necklace - Spell Power
    { "E", 54420, 0, { {11178,5,2} } }, -- Enchant Necklace - Healing Power
    { "E", 54422, 0, { {11178,8,2}, {249430,4,2} } }, -- Enchant Necklace - Agility
    { "E", 54452, 0, { {7076,4,2} } }, -- Enchant Gloves - Superior Strength
}
FT.HOTFIX_DEC9 = HOTFIX_DEC9

-- a flat { mat, count, mat, count } list from `first` on: changed in place when every old amount is there
local function PatchFlat(t, first, changes)
    local at = {}
    for i = first, #t - 1, 2 do at[t[i]] = i end
    for _, c in ipairs(changes) do
        local i = at[c[1]]
        if c[2] == 0 then if i then return false end
        elseif not (i and t[i + 1] == c[2]) then return false end
    end
    for _, c in ipairs(changes) do
        local i = at[c[1]]
        if c[2] == 0 then t[#t + 1] = c[1]; t[#t + 1] = c[3]
        elseif c[3] > 0 then t[i + 1] = c[3]
        else t[i + 1] = 0 end
    end
    -- removed reagents: take the pairs with 0 out
    local out = {}
    for i = 1, first - 1 do out[i] = t[i] end
    for i = first, #t - 1, 2 do if t[i + 1] ~= 0 then out[#out + 1] = t[i]; out[#out + 1] = t[i + 1] end end
    for i = #t, 1, -1 do t[i] = nil end
    for i, v in ipairs(out) do t[i] = v end
    return true
end

-- a recipe read from your profession window: { reagents = { { itemID, qty } } }
local function PatchSaved(r, changes)
    local at = {}
    for i, rg in ipairs(r.reagents or {}) do at[rg.itemID] = i end
    for _, c in ipairs(changes) do
        local i = at[c[1]]
        if c[2] == 0 then if i then return false end
        elseif not (i and r.reagents[i].qty == c[2]) then return false end
    end
    for _, c in ipairs(changes) do
        local i = at[c[1]]
        if c[2] == 0 then r.reagents[#r.reagents + 1] = { itemID = c[1], qty = c[3] }
        else r.reagents[i].qty = c[3] end
    end
    for i = #r.reagents, 1, -1 do if r.reagents[i].qty == 0 then table.remove(r.reagents, i) end end
    return true
end

function FT.HotfixRecipes()
    local n = 0
    for _, h in ipairs(HOTFIX_DEC9) do
        local db = h[1] == "E" and FT.ENCHANT_DB or FT.RECIPE_DB
        local t = db and db[h[2]]
        if type(t) == "table" and PatchFlat(t, h[1] == "E" and 2 or 5, h[4]) then n = n + 1 end
    end
    return n
end
FT.hotfixed = FT.HotfixRecipes()

function FT.HotfixSaved()
    local byItem, byName, n = {}, {}, 0
    for _, h in ipairs(HOTFIX_DEC9) do
        if h[3] and h[3] > 0 then byItem[h[3]] = h[4] end
        local e = h[1] == "E" and FT.ENCHANT_DB and FT.ENCHANT_DB[h[2]]
        if type(e) == "table" and type(e[1]) == "string" then byName[e[1]] = h[4] end
    end
    for _, profs in pairs(FT.db and FT.db.recipes or {}) do
        for _, p in pairs(type(profs) == "table" and profs or {}) do
            for _, r in ipairs(type(p) == "table" and type(p.list) == "table" and p.list or {}) do
                local ch = type(r) == "table" and (byItem[r.output or 0] or byName[r.name or ""])
                if ch and PatchSaved(r, ch) then n = n + 1 end
            end
        end
    end
    return n
end
FT.On("FT_READY", function()
    local n = FT.HotfixSaved()
    if n > 0 then FT.Fire("FT_RECIPES_CHANGED") end
end)

---------------------------------------------------------------------------
-- (Update 113, Jay: "if Stealthman gets a new reagent list, there might be a brand new item in there that was
-- undervalued before that's going to go up now") what a recipe change does to each material, as Intel the brain
-- reads (the Outlook takes each entry's lean): a material a recipe now takes (new, or more of it) leans up; one it
-- takes less of, or no longer, leans down. Sized by the crafted items' sales: units a day more or less of the
-- material (how many of each sell a day x the change), a new use counted as strongly as it can be.
---------------------------------------------------------------------------
FT.RecipeShift = {}
local SHIFTS = { { list = HOTFIX_DEC9, when = "Dec 9", seen = "2026-12-09", untilDay = "2026-12-30", src = "wowhead",
    url = "https://www.wowhead.com/forever/news/massive-crafting-cost-nerfs-in-wow-forever-384156" } }
local shiftCache, shiftAt
function FT.RecipeShift.Entries()
    if shiftCache and shiftAt and GetTime() - shiftAt < 600 then return shiftCache end
    local mats = {}
    for _, s in ipairs(SHIFTS) do
        for _, h in ipairs(s.list) do
            local out = h[3] and h[3] > 0 and h[3] or nil
            local rate = out and FT.Sales and FT.Sales.Rate(out)
            local perDay = rate and rate.perDay or 0.5
            local name = h[1] == "E" and (FT.ENCHANT_DB and FT.ENCHANT_DB[h[2]] and FT.ENCHANT_DB[h[2]][1]) or (out and FT.Name(out)) or "?"
            for _, c in ipairs(h[4]) do
                local m = mats[c[1]] or { id = c[1], units = 0, newUse = {}, more = {}, less = {}, s = s }
                mats[c[1]] = m
                m.units = m.units + (c[3] - c[2]) * perDay
                if c[2] == 0 then m.newUse[#m.newUse + 1] = name
                elseif c[3] > c[2] then m.more[#m.more + 1] = string.format("%s %d to %d", name, c[2], c[3])
                else m.less[#m.less + 1] = c[3] == 0 and string.format(L["%s: no longer"], name) or string.format("%s %d to %d", name, c[2], c[3]) end
            end
        end
    end
    local list = {}
    for id, m in pairs(mats) do
        -- the net change decides (a material gaining one use while losing ten leans down); a new use with nothing lost
        -- leans up however slow its recipe sells
        local up = m.units > 0 or (m.units == 0 and #m.newUse > 0)
        local down = m.units < 0
        if up or down then
            local size = math.abs(m.units)
            local strength = ((up and #m.newUse > 0) or size >= 20) and 3 or size >= 5 and 2 or 1
            local text
            if up and #m.newUse > 0 then
                text = string.format(L["Blizzard's %s hotfix added it to %s: crafters need it where they didn't before."], m.s.when, table.concat(m.newUse, ", "))
            elseif up and #m.more > 0 then
                text = string.format(L["Blizzard's %s hotfix raised it in %s: crafters need more of it."], m.s.when, table.concat(m.more, ", "))
            else
                local eg = {}
                for i = 1, math.min(2, #m.less) do eg[i] = m.less[i] end
                text = string.format(L["Blizzard's %s hotfix cut it from %d recipes (%s): crafters need less of it."], m.s.when, #m.less, table.concat(eg, "; "))
            end
            list[#list + 1] = { id = "mats-" .. id, kind = "rule", items = { id }, lean = up and "up" or "down", strength = strength,
                src = m.s.src, url = m.s.url, seen = m.s.seen, untilDay = m.s.untilDay, scope = "all", text = text, shift = true }
        end
    end
    shiftCache, shiftAt = list, GetTime()
    return list
end
FT.On("FT_PRICES_CHANGED", function() shiftAt = nil end)

---------------------------------------------------------------------------
-- (Update 115, Jay: "When they click make gold, they want to make gold... they instantly need suggestions on how to
-- make gold, what to purchase, what to hold on to, where they can go") Best right now: every way to make gold Wolf
-- can see this minute, in one list, ranked by the gold it should bring - each one doable now (a listing that's there,
-- a cooldown that's ready, a craft this character knows), never a price to wait for. How sure each is comes from the
-- brain's pathways together (Best.Score, Update 117): the user sees the call and why.
---------------------------------------------------------------------------
local Best = {}
FT.Best = Best
local Money = function(c) return FT.Money(math.floor(c or 0), "short") end

---------------------------------------------------------------------------
-- (Update 117, Jay: "It's a brain for a reason. It should have multiple neural pathways"; "paper trading is very
-- dangerous to input into the brain... It's just for us to learn things and maybe instruct the brain") How sure a move
-- is: every pathway the brain has, added up - none of them a switch that turns a kind of move off, and none of them the
-- paper lab (that's ours, to set these starting points and test changes before they ship; players' gold only ever
-- follows real evidence):
--   * the kind of move: where it starts (a ready cooldown or your bags: little to go wrong; a hold: a coin flip)
--   * the item's outlook (Extra\Logic9.lua: the market's week, the item's own week, its vendor floor, the calendar,
--     the web of what moves it - with the news - and the phase playbook): a buy wants it rising, a sale wants it not
--   * the item's own call (FT.Call): it agrees or it doesn't
--   * Wolf's record on your house: its buy and sell calls, graded against real prices days later (FT.Trust),
--     counted by how many there are (a handful barely moves it)
--   * the market's phase (the raid weeks): raid supplies sell into the opening, and holding them past it doesn't pay
-- Summed as odds: each adds or takes away, so one surprise can't flip everything, and every new thing Wolf learns is
-- one more pathway, not a new rule over the others.
---------------------------------------------------------------------------
local START = { READY = 0.95, BAGS = 0.9, SELL = 0.72, CRAFT = 0.7, FLIP = 0.6, FARM = 0.65, HOLD = 0.5, BUY = 0.5, KEEP = 0.55 }
local BUYING = { FLIP = true, HOLD = true, BUY = true }
local function Odds(p) p = math.min(0.97, math.max(0.03, p)) return math.log(p / (1 - p)) end
local function Clamp(v, a) return math.max(-a, math.min(a, v)) end
local RAID_SUPPLY
local function RaidSupply(id)
    if not RAID_SUPPLY then
        RAID_SUPPLY = {}
        for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do RAID_SUPPLY[c.id] = true end
    end
    return RAID_SUPPLY[id]
end

function Best.Score(x)
    local z = Odds(START[x.kind] or 0.5)
    local why = {}
    local function Push(dz, text)
        if dz and math.abs(dz) >= 0.05 then
            z = z + dz
            if text then why[#why + 1] = { dz = dz, text = text } end
        end
    end
    local id = x.id
    local buying = BUYING[x.kind]
    -- (a keep is judged like a buy - it should rise - but there's no new gold at risk)
    local rising = buying or x.kind == "KEEP"
    if id then
        -- the outlook: the brain's week ahead for this item
        local o = FT.Outlook and FT.Outlook.For(id)
        if o and o.move then
            local dir = (rising or x.kind == "CRAFT" or x.kind == "READY") and 1 or -1
            local dz = Clamp(dir * o.move * 6, 1.2)
            local reason = o.why and o.why[1]
            Push(dz, reason and ((dz > 0 and "" or (L["but"] .. " ")) .. reason) or nil)
        end
        -- its own call
        local c = FT.Call and FT.Call(id)
        local v = c and FT.Verdict(c.kind)
        if v then
            if rising then
                if v == "BUY" or v == "HOLD" then Push(0.35, v == "HOLD" and L["its call is HOLD"] or L["its call is BUY"])
                elseif v == "PASS" or v == "SELL" then Push(-0.6, x.kind == "KEEP" and L["but its call says sell"] or L["but its call says it's overpriced"]) end
            elseif x.kind == "SELL" then
                if v == "SELL" then Push(0.35, L["its call is SELL"]) elseif v == "HOLD" then Push(-0.35, L["but its call says hold"]) end
            end
        end
        -- the raid weeks
        local ph = Cal.Phase()
        if ph and RaidSupply(id) then
            if (ph.key == "launch" or ph.key == "burn") and (x.kind == "SELL" or x.kind == "CRAFT") then Push(0.4, L["raiders are buying it this week"])
            elseif (ph.key == "launch" or ph.key == "burn") and rising then Push(-0.4, L["but raid stock is coming out now"])
            elseif ph.key == "runup" and rising then Push(0.3, L["raiders stock it before the opening"]) end
        end
    end
    -- Wolf's own record on your house, by how many calls it has
    local rec = FT.Trust and FT.Trust.Record and FT.Trust.Record(14)
    local bk = rec and rec.byKind and rec.byKind[buying and "BUY" or (x.kind == "SELL" and "SELL") or ""]
    if bk and bk.n > 0 then
        local w = bk.n / (bk.n + 15)
        local dz = w * (Odds(bk.right / bk.n) - Odds(0.6))
        Push(dz, string.format(L["Wolf's %s calls here: %d of %d right"], buying and L["buy"] or L["sell"], bk.right, bk.n))
    end
    local p = 1 / (1 + math.exp(-z))
    table.sort(why, function(a, b) return math.abs(a.dz) > math.abs(b.dz) end)
    local reasons = {}
    for k = 1, math.min(2, #why) do reasons[k] = why[k].text end
    -- what it's worth: the gold if it works, less what a buy loses when it doesn't (about half its gain)
    local g = x.gold or 0
    local score = buying and g * (p - (1 - p) * 0.5) or g * p
    return p, score, reasons
end

function Best.Word(p)
    if p >= 0.85 then return "sure" elseif p >= 0.65 then return "likely" elseif p >= 0.45 then return "maybe" end
    return "risky"
end

-- what Wolf would hold: items with a reason to rise soon (the news, a recipe change, the raids), whose outlook beats
-- the cut, bought now at today's price and sold by a date
local ENCHANT_MATS = { 10940, 11083, 11137, 11176, 16204, 10938, 10939, 10998, 11082, 11134, 11135, 11174, 11175, 16202, 16203,
    10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344, 20725 }
local function HoldCandidates()
    local ids, why = {}, {}
    local function Add(id, reason, untilDay)
        if type(id) == "number" and not ids[id] then ids[id] = { reason = reason, untilDay = untilDay } end
    end
    if FT.Intel and FT.Intel.On("intel") then
        local DATED = { rule = true, coming = true, discovery = true, meta = true }
        for _, e in ipairs(FT.Intel.Entries()) do
            -- (a recipe nobody has found yet is a bet, not a dated reason: off Hold)
            if e.lean == "up" and DATED[e.kind or ""] then
                for _, id in ipairs(e.items or {}) do Add(id, e.title or (FT.Tabs.today and FT.Tabs.today.Headline and FT.Tabs.today.Headline(e)) or e.text, e.untilDay) end
            end
        end
    end
    for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do Add(c.id, nil) end
    for _, id in ipairs(ENCHANT_MATS) do Add(id, nil) end
    return ids, why
end

function Best.Holds(budget)
    local out = {}
    local cut = FT.Cut()
    -- (the market's own drift is no reason: in the lab, holding through a rising week still lost after the cut and the
    -- sellers' undercuts. What counts is how far the item's outlook beats the market's - 5% with news behind it, 8%
    -- without)
    local tide = FT.Outlook and FT.Outlook.Tide and FT.Outlook.Tide() or 0
    for id, c in pairs(HoldCandidates()) do
        local o = FT.Outlook and FT.Outlook.For(id)
        local price = FT.Price(id)
        local rate = FT.Sales.Rate(id)
        local perDay = rate and rate.perDay or 0
        local edge = o and (o.move or 0) - math.max(0, tide) or 0
        if o and price and price > 0 and perDay >= 2 and edge >= (c.reason and 0.05 or 0.08) and (not FT.Tradeable or FT.Tradeable(id)) then
            local net = (1 + edge) * (1 - cut) - 1
            local qty = math.min(math.floor(perDay * 2), math.floor(budget * GOLD_SHARE / price), MAX_MAKE)
            local gain = net * price * qty
            if net >= 0.03 and qty >= 1 and gain >= 5000 then
                local untilDay = c.untilDay and FT.Intel and FT.Intel.DayOf(c.untilDay)
                local sellBy = untilDay and math.min(untilDay, FT.Day() + 7) or FT.Day() + 5
                out[#out + 1] = { kind = "HOLD", id = id, qty = qty, each = price, gold = gain,
                    title = string.format(L["Buy up to %d %s at %s, sell by %s"], qty, FT.ItemText(id, 24), Money(price), date("%a", (sellBy - FT.Day()) * 86400 + time())),
                    why = (c.reason and (c.reason .. ". ") or "") .. ((o.why and o.why[1]) or ""),
                    mins = 5, days = sellBy - FT.Day() }
            end
        end
    end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    for i = #out, 6, -1 do out[i] = nil end
    return out
end

-- every way, ranked: { kind, id, title, why, gold (copper), sure, mins, click }
function Best.Rows(filter)
    local out = {}
    local budget = (FT.Spendable and FT.Spendable()) or (GetMoney and GetMoney()) or 0
    local me = FT.Tabs.today and FT.Tabs.today.MyName and FT.Tabs.today.MyName()
    local function Add(x)
        if filter and x.kind ~= filter and not (filter == "HOLD" and x.kind == "KEEP") then return end
        out[#out + 1] = x
    end
    -- cooldowns ready, on any character
    for _, x in ipairs(FT.Craft and FT.Craft.ReadyCooldowns and FT.Craft.ReadyCooldowns() or {}) do
        Add({ kind = "READY", id = x.recipe.output, gold = x.profit, mins = 2,
            title = string.format(L["%s on %s"], L[x.name] or x.name, x.who),
            why = string.format(L["Your cooldown is ready: make it and sell it for about %s more than its materials."], Money(x.profit)) })
    end
    -- crafts: this character's best two (Jay: "there's a lot of craft suggestions... why are we leaning towards
    -- craft"); the rest, and other characters', are one line pointing to the Craft tab
    local mineN, more, moreGold = 0, 0, 0
    for _, c in ipairs(Cases.Crafts() or {}) do
        local mine = not me or (c.recipe and c.recipe.knownBy and c.recipe.knownBy[me])
        if mine and mineN < 2 then
            mineN = mineN + 1
            Add({ kind = "CRAFT", id = c.id, gold = c.gold, mins = 2 + c.make / 10, case = c,
                title = string.format(L["Make %d %s"], c.make, FT.ItemText(c.id, 24)), why = c.why })
        else
            more, moreGold = more + 1, moreGold + c.gold
        end
    end
    if more > 0 and (not filter or filter == "CRAFT") then
        Add({ kind = "CRAFT", gold = moreGold * 0.3, shown = moreGold, mins = 10, pointer = true,
            title = string.format(more == 1 and L["%d more craft that pays, on your characters"] or L["%d more crafts that pay, on your characters"], more),
            why = L["The Craft tab has them all, by character."],
            click = function() FT.SelectTab("craft"); if FT.Tabs.craft and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("recipes") end end })
    end
    -- selling raid stock in its week
    for _, c in ipairs(Cases.Sells() or {}) do
        Add({ kind = "SELL", id = c.id, gold = c.gold, mins = 5, case = c,
            title = string.format(L["Sell %s of your %s %s at %s"], FT.Num(c.qty), FT.Num(c.held), FT.ItemText(c.id, 22), Money(c.each)),
            why = c.why })
    end
    -- what's in your bags that pays more at the auction house
    local bags, total = {}, 0
    if FT.Tabs.today and FT.Tabs.today.BagRows then bags, total = FT.Tabs.today.BagRows() end
    if #bags > 0 and total >= 5000 then
        Add({ kind = "SELL", start = "BAGS", gold = total * (1 - FT.Cut()), mins = 5,
            title = string.format(#bags == 1 and L["Sell %d item from your bags"] or L["Sell %d items from your bags"], #bags),
            why = L["Worth more at the auction house than a vendor. Post them at the lowest price."],
            click = function() FT.ShowSub("you", "portfolio"); local P = FT.Tabs.portfolio if P and P.SetView then P.SetView("sell") end end })
    end
    -- flips: the deals the auction house showed (fresh), else a pointer to finding them
    local F = FT.Flip
    local deals, at = {}, nil
    if F and F.Deals then deals, at = F.Deals() end
    if at and time() - at < 7200 and deals[1] then
        for i = 1, math.min(4, #deals) do
            local d = deals[i]
            Add({ kind = "FLIP", id = d.id, gold = d.gain, mins = 5,
                title = string.format(L["Buy %d %s listed at %s, sell at %s"], d.qty, FT.ItemText(d.id, 22), Money(d.price), Money(d.post)),
                why = d.why or L["Listed under what it sells for."] })
        end
    elseif not filter or filter == "FLIP" then
        Add({ kind = "FLIP", gold = 0, mins = 10, pointer = true, title = L["Flip at the auction house"],
            why = L["Open the auction house and press Snipe: Wolf finds listings under what they sell for, live."] })
    end
    -- (Update 117) the Eye's moves (Eye.lua: your holdings, your watchlist, your crafts and gathering, the deals, the
    -- raids ahead): the brain's personal ones, scored like the rest
    local have = {}
    for _, x in ipairs(out) do if x.id then have[x.id .. (x.kind or "")] = true end end
    local EYE = { SELL = "SELL", SLIDING = "SELL", WATCH = "BUY", FLIP = "FLIP", FARM = "FARM", CRAFT = "CRAFT", RAIDCRAFT = "CRAFT" }
    local okEye, moves = pcall(FT.Eye and FT.Eye.Moves or function() return {} end, 12)
    for _, m in ipairs(okEye and moves or {}) do
        local kind = EYE[m.kind or ""]
        if kind and m.id and not have[m.id .. kind] and (m.gold or 0) > 0 then
            local isCraft = kind == "CRAFT"
            local mine = not isCraft or not m.who or m.who == me
            if mine then
                have[m.id .. kind] = true
                Add({ kind = kind, id = m.id, gold = m.gold, mins = kind == "FARM" and 60 or 5, title = m.text, why = m.why })
            end
        end
    end
    -- holds
    for _, h in ipairs(Best.Holds(budget)) do Add(h) end
    -- (Update 117, Jay: "some people, they panic. They don't see the price going up. They'll just sell. So maybe you tell
    -- them to hold what they have") what you already own that's still climbing: keep it - with how far it's come
    if not filter or filter == "KEEP" or filter == "HOLD" then
        local cut = FT.Cut()
        for id, h in pairs(FT.Port and FT.Port.Holdings and FT.Port.Holdings() or {}) do
            local price = FT.Price(id)
            local o = price and FT.Outlook and FT.Outlook.For(id)
            if o and (o.move or 0) >= 0.05 and price * (h.total or 0) >= 10000 and (not FT.Tradeable or FT.Tradeable(id)) then
                local pos = FT.Position and FT.Position(id, h.total)
                local since = pos and pos.pct
                Add({ kind = "KEEP", id = id, gold = h.total * price * o.move * (1 - cut), mins = 0,
                    title = (since and since >= 0.2) and string.format(L["Keep your %s %s: %+d%% since you got it, still climbing"], FT.Num(h.total), FT.ItemText(id, 22), math.floor(since * 100 + 0.5))
                        or string.format(L["Keep your %s %s: still climbing"], FT.Num(h.total), FT.ItemText(id, 22)),
                    why = (o.why and o.why[1]) or nil })
            end
        end
    end
    -- every one scored by the brain's pathways; the long shots off the list; the most gold-for-the-risk first, the
    -- pointers (to the auction house, to the Craft tab) after the doable ones
    local kept = {}
    for _, x in ipairs(out) do
        local saveKind = x.kind
        if x.start then x.kind = x.start end
        local p, score, reasons = Best.Score(x)
        x.kind = saveKind
        x.p, x.score, x.reasons, x.sure = p, score, reasons, Best.Word(p)
        if x.pointer or (p >= 0.4 and score > 0) then kept[#kept + 1] = x end
    end
    -- one call per item you own: keep it or sell it, whichever the brain scores higher
    local bestFor = {}
    for _, x in ipairs(kept) do
        if x.id and (x.kind == "KEEP" or x.kind == "SELL") then
            local b = bestFor[x.id]
            if not b or x.score > b.score then bestFor[x.id] = x end
        end
    end
    for i = #kept, 1, -1 do
        local x = kept[i]
        if x.id and (x.kind == "KEEP" or x.kind == "SELL") and bestFor[x.id] ~= x then table.remove(kept, i) end
    end
    table.sort(kept, function(a, b)
        if (a.pointer or false) ~= (b.pointer or false) then return not a.pointer end
        return a.score > b.score
    end)
    return kept
end

-- (Update 116, Jay: "this week's market up top... completely cut off... too much text") one short line: the phase,
-- the market's week, what pays; the whole read on hover (Best.Mood)
function Best.MoodShort()
    local bits = {}
    local ph = Cal.Phase()
    if ph and ph.name then bits[#bits + 1] = ph.name end
    local t = FT.Outlook and FT.Outlook.Tide and FT.Outlook.Tide()
    if t then bits[#bits + 1] = math.abs(t) >= 0.03 and string.format(L["prices %+d%% this week"], math.floor(t * 100 + (t < 0 and -0.5 or 0.5))) or L["prices steady"] end
    -- what's paying: the kinds of move on the list now, by the gold they'd bring (the brain's, not the lab's)
    local by = {}
    for _, x in ipairs(Best.Rows()) do if not x.pointer then by[x.kind] = (by[x.kind] or 0) + (x.score or 0) end end
    local top, topG
    for k, g in pairs(by) do if not topG or g > topG then top, topG = k, g end end
    local WORD = { READY = L["your cooldowns"], CRAFT = L["crafting"], SELL = L["selling"], FLIP = L["flipping"], HOLD = L["holding"], BUY = L["buying"], FARM = L["farming"] }
    if top then bits[#bits + 1] = string.format(L["paying best: %s"], WORD[top] or top) end
    return table.concat(bits, "  ·  ")
end

-- the market this week, in plain English: where it is, what pays, what doesn't (the lab's record says which)
function Best.Mood()
    local bits = {}
    local ph = Cal.Phase()
    if ph and ph.text then bits[#bits + 1] = ph.text end
    local t = FT.Outlook and FT.Outlook.Tide and FT.Outlook.Tide()
    if t then
        bits[#bits + 1] = t <= -0.03 and string.format(L["Prices are falling across the market this week (%d%%)."], math.floor(t * 100 - 0.5))
            or t >= 0.03 and string.format(L["Prices are rising across the market this week (+%d%%)."], math.floor(t * 100 + 0.5))
            or L["The market is steady this week."]
    end
    -- Wolf's own calls on your house, graded against real prices (not the paper lab)
    local week = FT.Trust and FT.Trust.WeekLine and FT.Trust.WeekLine()
    if week then bits[#bits + 1] = string.format(L["Wolf's calls this week: %s."], week) end
    local short = Best.MoodShort()
    local paying = short:match("paying best: (.+)$")
    if paying then bits[#bits + 1] = string.format(L["What's paying best right now: %s."], paying) end
    return table.concat(bits, " ")
end

---------------------------------------------------------------------------
-- (Update 117, Jay: "If they are on a character and they use a Mooncloth cooldown, it's 4 days... it should just
-- have a snapshot internally") a cooldown starts the moment you craft it: "You create: Mooncloth" and Wolf knows this
-- character's next one is 4 days off, without the profession window being read again. The window, when it's open,
-- still has the last word (it reads the game's own timer).
---------------------------------------------------------------------------
FT.On("CHAT_MSG_LOOT", function(msg)
    local S, C = FT.Session, FT.Craft
    if not (S and S.ParseCreate and C and C.ByOutput and C.CooldownDays and C.NoteCooldown and FT.db) then return end
    local id = S.ParseCreate(msg)
    if not id then return end
    for _, r in ipairs(C.ByOutput(id) or {}) do
        local days = C.CooldownDays(r)
        -- (only a recipe this character knows: an alt's identical recipe has its own timer)
        local me = FT.db.chars and FT.charKey and FT.db.chars[FT.charKey]
        if days and (not r.knownBy or not me or r.knownBy[me.name]) then
            C.NoteCooldown(r, days * 86400)
            FT.Fire("FT_COOLDOWNS_CHANGED")
            return
        end
    end
end)
