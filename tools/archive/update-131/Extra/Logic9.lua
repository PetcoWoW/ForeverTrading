-- Wolf: the Outlook (Update 81; this file was one of 80.1's spares).
local _, FT = ...

---------------------------------------------------------------------------
-- (Update 81) The Outlook: which way an item leans over about a week, a likely range, how sure, and why - the
-- intelligence the rest of Wolf reads (the calls, the Buy list, the sell-down plan, the item page). Not a price
-- target: a young server has too little history for that. It joins:
--   the tide      what the whole market does in a week (on a young server most things slide)
--   the move      what the price just did against its last 7 days: a spike comes back (the bigger, the surer), a
--                 moderate dip does a little better than the market (the 81 study: Forever's feed, Nov 8-30,
--                 3,399 busy items, 30,370 calls checked 5-7 days on)
--   the web       demand at the end of its web carried back up to it: the raids' consumables before the raids, the
--                 raid crafts, the turn-ins, the crates (the brain's reasons) - a guess until its record says more
--   its record    each lean written down and checked 5-9 days later; how sure it may say it is comes from that
---------------------------------------------------------------------------
local L = FT.L
local O = {}
FT.Outlook = O

-- the study's measured weeks after a move: { above, typical move, fell share, p25, p75 }
local SPIKES = {
    { 1.00, -0.69, 0.96, -0.85, -0.45 },
    { 0.50, -0.41, 0.90, -0.60, -0.22 },
    { 0.20, -0.24, 0.83, -0.42, -0.08 },
    { 0.10, -0.14, 0.78, -0.30, -0.02 },
}
local DIP_EDGE = 0.045   -- a 10-50% dip: about this much better than the market's week (it beat it 54-60%)
local LEAN = 0.03        -- a move under this either way: flat
local GRADE_FROM, GRADE_TO = 5, 9
local MAX_PENDING = 400

local function Med(t)
    if #t == 0 then return nil end
    table.sort(t)
    return t[math.floor((#t + 1) / 2)]
end

-- the item's daily prices (our days -> price): the feed's daily lows, else Wolf's own closes
local function Days(id)
    local d = FT.Feed and FT.Feed.On and FT.Feed.On() and FT.Feed.Daily(id)
    if d then
        local out = {}
        for day, v in pairs(d) do out[day] = v.low end
        return out
    end
    local daily = FT.An and FT.An.Daily and FT.An.Daily(id)
    if not (daily and daily[1]) then return nil end
    local out = {}
    for _, c in ipairs(daily) do
        local v = c.c or c.l
        if c.day and v then out[c.day] = v end
    end
    return out
end

-- today's price against the median of the 7 days before (nil: too little known)
function O.Move(id)
    local days = Days(id)
    if not days then return nil end
    local today = FT.Day()
    local now = FT.Price(id) or days[today]
    if not now then
        for d = today, today - 2, -1 do if days[d] then now = days[d] break end end
    end
    local w = {}
    for d = today - 7, today - 1 do if days[d] then w[#w + 1] = days[d] end end
    if not now or #w < 3 then return nil end
    local m = Med(w)
    return m and m > 0 and (now / m - 1) or nil
end

-- the tide: the busiest markets' typical week, worked out once per price file (or an hour)
local tide, tideKey
function O.Tide()
    local key = (FT.Feed and FT.Feed.Time and FT.Feed.Time()) or math.floor(time() / 3600)
    if tide and tideKey == key then return tide end
    tideKey = key
    local moves, n = {}, 0
    local house = FT.Feed and FT.Feed.On and FT.Feed.On() and FT.Feed.House()
    if house and house.items then
        for id in pairs(house.items) do
            local r = FT.Feed.Rate(id)
            if r and r.perDay >= 50 then
                local d = FT.Feed.Daily(id)
                local today = FT.Day()
                if d and d[today] or (d and d[today - 1]) then
                    local now = (d[today] or d[today - 1]).low
                    local w = {}
                    for k = today - 8, today - 6 do if d[k] then w[#w + 1] = d[k].low end end
                    local m = Med(w)
                    if m and m > 0 then moves[#moves + 1] = now / m - 1 end
                end
                n = n + 1
                if n >= 600 then break end
            end
        end
    end
    -- (no feed: the study's month, about -6% a week)
    tide = (#moves >= 30) and math.max(-0.2, math.min(0.1, Med(moves))) or -0.06
    return tide
end

-- the web's pull: the share of what an item goes into that a coming event (or the raid crafts' start) wants, and
-- the event; plus the brain's own reasons that look ahead
local function Pull(id)
    local ev = FT.Radar and FT.Radar.Next and FT.Radar.Next()
    local pulls, total, wanted = {}, 0, 0
    local B = FT.Brain
    if ev and ev.days <= 14 and B and B.Web then
        for _, w in ipairs(B.Web(id)) do
            if w.id then
                local per = math.max(w.perDay or 0, 0.5)
                total = total + per
                if FT.Radar.Pull(w.id, ev) then wanted = wanted + per end
            end
        end
        if FT.Radar.Pull(id, ev) then
            pulls[#pulls + 1] = string.format(L["%s in %d days"], L["the raids"], ev.days)
            return 0.6, ev, pulls
        end
    end
    local share = total > 0 and wanted / total or 0
    if share >= 0.15 then
        pulls[#pulls + 1] = string.format(L["%d%% of what it goes into is raid consumables, raids in %d days"], math.floor(share * 100 + 0.5), ev.days)
    end
    return share, ev, pulls
end

-- a whole percent with its sign: "+12%", "-5%"
local function P(v) return string.format("%+d%%", math.floor(v * 100 + 0.5)) end
O.P = P

local cache, cacheDay = {}, nil
-- (Update 117, Jay: "it should feel like it's alive") new prices: every item's outlook worked out again
function O.Forget() wipe(cache) end
FT.On("FT_PRICES_CHANGED", function(src) if src ~= "vendor" then wipe(cache) end end)
FT.On("FT_SCAN_DONE", function() wipe(cache) end)
local record -- forward

---------------------------------------------------------------------------
-- (95.9, the forecast lab, Dec 6) Where it ends up, and the hours ahead. Four signals the lab measured on the robot's
-- record (tools/study/lab: anchors.py, compete.py, ta.py; graded on houses and days the fit never saw), each with
-- what it measured. Settings > "The Outlook reads the floor, the craft cost, supply and the chart" (outlookAnchors):
-- off, the Outlook is as it was.
--   the floor    what a vendor pays: listed under it, 91% rose within 3 days; within 1.5x of it, the bad case
--                (1 in 10) over 3 days was -15%, against -84% for items at 10x or more
--   the craft    far over what it costs to make, prices came down (2-4x: -9% on the mega houses, -17% elsewhere,
--                over 3 days); under it they rose. The pull, fitted: 0.04 of the distance on a mega house, 0.13 on
--                the others
--   supply       the robot's last whole day: 5x+ expired unsold than sold, 65% fell (median -5%) over 3 days; under
--                half as much expired as sold, 58% rose (+4%)
--   the chart    the last 12 hours, hour by hour: up 10%+, 75% faded within 6 hours (spikes fade; dips mostly don't
--                bounce, so a dip says nothing here)
---------------------------------------------------------------------------
local MEGA = { [110] = true, [111] = true, [113] = true, [114] = true } -- the US mega houses (2M+ listings)
local craftOf
FT.On("FT_RECIPES_CHANGED", function() craftOf = nil end)
-- what one costs to make at today's prices, the cheapest recipe whose materials all have a price (nil: none)
function O.CraftCost(id)
    local C = FT.Craft
    if not (C and C.AllRecipes and C.Eval) then return nil end
    if not craftOf then
        craftOf = {}
        for _, r in ipairs(C.AllRecipes() or {}) do
            local t = craftOf[r.output]
            if not t then t = {}; craftOf[r.output] = t end
            t[#t + 1] = r
        end
    end
    local best
    for _, r in ipairs(craftOf[id] or {}) do
        local ok, e = pcall(C.Eval, r)
        if ok and e and e.complete and e.cost and e.cost > 0 then
            local each = e.cost / math.max(1, r.outputQty or 1)
            if not best or each < best then best = each end
        end
    end
    return best
end

-- the last 12 hours' move, from the feed's hour-by-hour lows (nil: too few hours known)
function O.Hours12(id)
    local h = FT.Feed and FT.Feed.Hourly and FT.Feed.Hourly(id)
    if not (h and h.hours) then return nil end
    local last, lastAt
    for i = #h.hours, 1, -1 do
        if h.hours[i].p then last, lastAt = h.hours[i].p, i break end
    end
    if not last or lastAt < #h.hours - 3 then return nil end -- (the latest price is more than 3 hours old)
    local before = h.hours[lastAt - 12] and h.hours[lastAt - 12].p
    if not (before and before > 0) then return nil end
    return last / before - 1
end

---------------------------------------------------------------------------
-- (95.13, the forecast design: "where it ends up") The farm anchor: a raw material settles near what farming it
-- pays against the best farm you could do instead. If an hour on its best mob (Wolf's mob drops: its rate x kills an
-- hour) - or in a zone of your own loot log - pays more than your level's best farm, farmers come and its price
-- falls; less, and it's under-farmed and climbs. Its price where both pay the same:
--   farm price = today's + (best farm's hour - its hour) / how many drop an hour
-- Untested on the price robot's record (farming isn't in it), so it runs in the shadows: when the farm price is
-- 1.5x off today's, the call is written down and graded 5-9 days later like the Outlook's own. It joins the Outlook
-- only once its record says so (30+ calls a way, 60%+ right); until then nobody sees it.
---------------------------------------------------------------------------
local FARM_OFF, FARM_LIVE_N, FARM_LIVE_R, FARM_PULL = 1.5, 30, 0.6, 0.1
function O.FarmPrice(id, price)
    local D, W = FT.Drops, FT.Where
    if not (D and D.BestSpotSoon and W and W.Get and price and price > 0) then return nil end
    -- (95.14) not worked out yet: no farm price for now (it's in the shadows anyway)
    local best = D.BestSpotSoon()
    if not (best and best.steady and best.steady > 0) then return nil end
    local bestHour = best.steady
    local hour, perHour, how
    -- its best mob, by a rate from many kills (Wolf's mob data)
    local g = W.Get(id)
    for _, x in ipairs(g and g.drops or {}) do
        local who = x.who
        if who and x.chance and x.chance > 0 and not (D.FewKills and D.FewKills(who)) then
            local s = D.MobHour(who)
            local drops = x.chance / 10000 * D.KillsAnHour(who)
            if s and drops > 0 and (not perHour or drops > perHour) then hour, perHour, how = s, drops, "mob" end
        end
    end
    -- or a zone of your own loot log where it came at the best rate (herbs, ore: your nodes)
    local zones = FT.db and FT.db.farm and FT.db.farm.zones
    for zone in pairs(zones or {}) do
        local z = FT.Farm and FT.Farm.ZoneFor and FT.Farm.ZoneFor(zone, id)
        if z and z.goldHour and z.perHour > 0 and (not perHour or z.perHour > perHour) then hour, perHour, how = z.goldHour, z.perHour, "zone" end
    end
    if not perHour then return nil end
    local fp = price + (bestHour - hour) / perHour
    if fp <= 0 then fp = price / 4 end
    return fp, how, perHour
end

local function FarmBook()
    local b = FT.db.outlook
    b.farm = b.farm or { pending = {}, rec = {}, n = 0 }
    return b.farm
end
-- the farm anchor's record a way ("up"/"down"): right, of how many; and whether it's earned its place
function O.FarmRecord(way)
    local b = FT.db and FT.db.outlook and FT.db.outlook.farm
    local x = b and b.rec[way]
    local r, n = x and x.r or 0, x and x.n or 0
    return r, n, n >= FARM_LIVE_N and r / n >= FARM_LIVE_R
end
local function FarmNote(id, price, way)
    if not FT.db then return end
    if not FT.db.outlook then FT.db.outlook = { pending = {}, rec = {}, n = 0 } end
    local b = FarmBook()
    if b.pending[id] or (b.n or 0) >= MAX_PENDING then return end
    b.pending[id] = { d = FT.Day(), p = price, l = way }
    b.n = (b.n or 0) + 1
end
function O.FarmGrade()
    if not (FT.db and FT.db.outlook and FT.db.outlook.farm) then return end
    local b = FarmBook()
    local today = FT.Day()
    for id, x in pairs(b.pending) do
        local age = today - (x.d or today)
        if age > GRADE_TO then
            b.pending[id] = nil
            b.n = math.max(0, (b.n or 1) - 1)
        elseif age >= GRADE_FROM then
            local now = FT.Price(id)
            if now and x.p and x.p > 0 then
                local ch = now / x.p - 1
                local r = b.rec[x.l] or { r = 0, n = 0 }
                r.n = r.n + 1
                if (x.l == "up" and ch >= 0.03) or (x.l == "down" and ch <= -0.03) then r.r = r.r + 1 end
                b.rec[x.l] = r
                b.pending[id] = nil
                b.n = math.max(0, (b.n or 1) - 1)
            end
        end
    end
end

local function Anchors(id, price, c)
    if FT.S and FT.S.outlookAnchors == false then return end
    local why = c.why
    -- the chart: a jump in the last 12 hours
    local m = O.Hours12(id)
    if m and m >= 0.10 then
        c.spiking = m
        table.insert(why, 1, string.format(L["up %s in 12 hours: 75%% of jumps like it faded within 6 hours"], P(m)))
    end
    -- supply
    local press, pday = FT.Sales.Pressure(id)
    local when = pday and FT.Sales.PressureWhen(pday) or L["yesterday"]
    if press == "down" then
        c.move, c.low = c.move - 0.05, c.low - 0.05
        table.insert(why, 1, string.format(L["5x more expired unsold than sold %s: 65%% of those fell"], when))
        c.press = press
    elseif press == "up" then
        c.move, c.high = c.move + 0.04, c.high + 0.04
        why[#why + 1] = string.format(L["selling out: under half as much expired as sold %s"], when)
        c.press = press
    end
    -- the craft cost
    local cost = O.CraftCost(id)
    if cost and cost > 0 then
        local r = price / cost
        if r >= 1.25 or r <= 0.8 then
            local hid = FT.Feed and FT.Feed.HouseID and FT.Feed.HouseID()
            local b = MEGA[hid] and 0.04 or 0.13
            local pull = math.exp(b * math.log(cost / price)) - 1
            c.move = c.move + pull
            if pull > 0 then c.high = c.high + pull else c.low = c.low + pull end
            c.craft = cost
            why[#why + 1] = r >= 1.25 and string.format(L["%.1fx what it costs to make (%s): prices this far over came down"], r, FT.Money(math.floor(cost), "short"))
                or string.format(L["under what it costs to make (%s)"], FT.Money(math.floor(cost), "short"))
        end
    end
    -- the farm anchor: written down in the shadows, in the Outlook once its record has earned it
    local fp = FT.Farm and FT.Farm.IsRaw and FT.Farm.IsRaw(id) and O.FarmPrice(id, price) or nil
    if fp then
        local way = fp >= price * FARM_OFF and "up" or fp * FARM_OFF <= price and "down" or nil
        if way then
            FarmNote(id, price, way)
            local _, _, live = O.FarmRecord(way)
            if live then
                local pull = math.exp(FARM_PULL * math.log(fp / price)) - 1
                c.move = c.move + pull
                if pull > 0 then c.high = c.high + pull else c.low = c.low + pull end
                c.farm = fp
                why[#why + 1] = way == "down" and string.format(L["farming it pays more than your best farm: farmers come (about %s)"], FT.Money(math.floor(fp), "short"))
                    or string.format(L["farming it pays less than your best farm: under-farmed (about %s)"], FT.Money(math.floor(fp), "short"))
            end
        end
    end
    -- the floor (last: it caps whatever the rest said)
    local v = FT.VendorSell and FT.VendorSell(id)
    if v and v > 0 then
        c.floor = v
        if price < v * 0.95 then
            c.move = math.max(c.move, 0.09)
            c.low = math.max(c.low, 0)
            c.high = math.max(c.high, v / price - 1)
            table.insert(why, 1, string.format(L["under what a vendor pays (%s): 91%% of these rose within 3 days"], FT.Money(v, "short")))
        elseif price <= v * 1.5 then
            c.nearFloor = true
            c.low = math.max(c.low, -0.15)
            c.move = math.max(c.move, -0.03)
            why[#why + 1] = string.format(L["near its vendor floor (%s): little room to fall"], FT.Money(v, "short"))
        end
    end
    -- the range always holds the move
    c.low, c.high = math.min(c.low, c.move), math.max(c.high, c.move)
end
O.Anchors = Anchors

-- The Outlook of an item: { lean = "up"/"down"/"flat", move (the likely week, a fraction), low, high (its range),
-- conf ("likely"/"guess"), why (short reasons, the strongest first), until (an event's name when it's about one) }
function O.For(id)
    if not id then return nil end
    local today = FT.Day()
    if cacheDay ~= today then wipe(cache); cacheDay = today end
    local c = cache[id]
    if c and GetTime() - c.at < 600 then return c end
    if FT.VendorItem and FT.VendorItem(id) then return nil end
    local price = FT.Price(id)
    if not price then return nil end
    local t = O.Tide()
    local mv = O.Move(id)
    local move, low, high, conf = t, t - 0.2, t + 0.07, "likely"
    local why = {}
    local imp = FT.Brain and FT.Brain.Importance and FT.Brain.Importance(id, nil)
    if mv and mv >= 0.10 then
        for _, b in ipairs(SPIKES) do
            if mv >= b[1] then
                move, low, high = b[2], b[4], b[5]
                -- (real buyers behind it - the brain's reasons - hold part of it)
                if imp and imp.score and imp.score >= 0.3 then
                    move, low, high = move * 0.5, low * 0.5, math.max(high, 0)
                    why[#why + 1] = string.format(L["up %s on its week, with reasons behind it"], P(mv))
                else
                    why[#why + 1] = string.format(L["up %s on its week: %d%% of moves like it came back"], P(mv), math.floor(b[3] * 100 + 0.5))
                end
                break
            end
        end
    elseif mv and mv <= -0.10 and mv > -0.5 then
        move, low, high = t + DIP_EDGE, t - 0.12, t + 0.18
        conf = "guess"
        why[#why + 1] = string.format(L["down %s on its week: dips like it did a little better than the market"], P(mv))
    else
        why[#why + 1] = t < -0.02 and string.format(L["the market's week: %s"], P(t)) or L["the market's week: steady"]
    end
    -- the web and the calendar (a guess until its record says more)
    local share, ev, pulls = Pull(id)
    local until_
    if share >= 0.15 and ev then
        local carry = math.min(0.25, share * 0.25)
        move, high = move + carry, high + carry * 1.5
        for _, p in ipairs(pulls) do table.insert(why, 1, p) end
        until_ = ev.name
        conf = "guess"
    end
    -- (Update 83) the living web (Extra\UI8.lua): what reached it along the routes that have earned a weight
    local web = FT.Web and FT.Web.Signal(id)
    if web and math.abs(web.move) >= 0.01 then
        move = move + web.move
        if web.move > 0 then high = high + web.move else low = low + web.move end
        if web.why[1] then table.insert(why, 1, web.why[1]) end
        FT.Web.Note(web, price)
    end
    if imp and imp.tags then
        for _, tag in ipairs(imp.tags) do
            if tag == "tier" or tag == "turnin" or tag == "crate" then
                local phase = tag == "tier" and FT.Futures and FT.Futures.TierPhase and FT.Futures.TierPhase()
                if tag ~= "tier" or phase then
                    move = move + (tag == "tier" and 0.05 or 0.02)
                    why[#why + 1] = tag == "tier" and L["the raid crafts take it"] or tag == "turnin" and L["reputation grinders hand it in"] or L["crate fillers buy it"]
                    if tag == "tier" then conf = "guess" end
                end
            end
        end
    end
    -- (Update 82) waiting on a recipe nobody has found: not a falling knife but a hold until the recipe turns up
    local bet = FT.Bets and FT.Bets.For(id)
    local hold
    if bet and bet.score >= 0.04 then
        table.insert(why, 1, bet.why)
        if move < 0 then move, low = 0, math.max(low, -0.1) end
        high = math.max(high, 0.3)
        conf, hold = "guess", true
    end
    -- (95.9) the floor, the craft cost, supply and the chart
    local a = { move = move, low = low, high = high, why = why }
    Anchors(id, price, a)
    move, low, high = a.move, a.low, a.high
    local lean = move >= LEAN and "up" or move <= -LEAN and "down" or "flat"
    -- its record: a lean that keeps being wrong says "guess"; one right 65%+ over 20+ calls may say "likely"
    local r, n = record(lean)
    if n >= 20 then conf = (r / n >= 0.65) and "likely" or (r / n < 0.5) and "guess" or conf end
    c = { at = GetTime(), id = id, lean = lean, move = move, low = math.min(low, move), high = math.max(high, move),
        conf = conf, why = why, until_ = until_, tide = t, mv = mv, price = price, hold = hold,
        spiking = a.spiking, press = a.press, craft = a.craft, floor = a.floor, nearFloor = a.nearFloor }
    cache[id] = c
    if not hold then O.Note(c) end -- (a recipe bet is judged by the brain's scorecard, over longer than a week)
    return c
end

-- one line: "Leaning up (guess) · +5% to +25% this week · raid consumables, raids in 8 days"
function O.Line(c, noWhy)
    if not c then return nil end
    local lean = c.hold and FT.C("accent", L["Hold: waiting on a recipe"]) or c.lean == "up" and FT.C("up", L["Leaning up"])
        or c.lean == "down" and FT.C("down", L["Leaning down"]) or L["Steady"]
    local range = string.format(L["%s to %s"], P(c.low), P(c.high))
    return lean .. FT.C("dim", " (" .. FT.An.ConfText(c.conf):lower() .. ")") .. FT.C("dim", "  ·  ") .. range
        .. " " .. (c.until_ and L["by the raids"] or L["this week"]) .. ((c.why[1] and not noWhy) and (FT.C("dim", "  ·  ") .. c.why[1]) or "")
end

---------------------------------------------------------------------------
-- Its record: each day's lean on an item written down with its price, checked 5-9 days later (up 3%+ / down 3%+ /
-- within 3% for flat)
---------------------------------------------------------------------------
local function Book()
    FT.db.outlook = FT.db.outlook or { pending = {}, rec = {}, n = 0 }
    return FT.db.outlook
end

record = function(lean)
    local b = FT.db and FT.db.outlook
    local x = b and b.rec[lean]
    if not x then return 0, 0 end
    return x.r or 0, x.n or 0
end
function O.Record(lean) return record(lean) end

function O.Note(c)
    if not FT.db then return end
    local b = Book()
    local key = c.id
    if b.pending[key] then return end
    if (b.n or 0) >= MAX_PENDING then return end
    b.pending[key] = { d = FT.Day(), p = c.price, l = c.lean }
    b.n = (b.n or 0) + 1
end

function O.Grade()
    if not FT.db then return end
    local b = Book()
    local today = FT.Day()
    for id, x in pairs(b.pending) do
        local age = today - (x.d or today)
        if age > GRADE_TO then
            b.pending[id] = nil
            b.n = math.max(0, (b.n or 1) - 1)
        elseif age >= GRADE_FROM then
            local now = FT.Price(id)
            if now and x.p and x.p > 0 then
                local ch = now / x.p - 1
                local right = (x.l == "up" and ch >= 0.03) or (x.l == "down" and ch <= -0.03) or (x.l == "flat" and math.abs(ch) < 0.03)
                local r = b.rec[x.l] or { r = 0, n = 0 }
                r.n = r.n + 1
                if right then r.r = r.r + 1 end
                b.rec[x.l] = r
                b.pending[id] = nil
                b.n = math.max(0, (b.n or 1) - 1)
            end
        end
    end
end

FT.On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(30, function() O.Grade(); O.FarmGrade() end)
end)
