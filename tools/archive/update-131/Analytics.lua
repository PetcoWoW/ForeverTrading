-- Wolf: indicators and signals.
local ADDON, FT = ...
local L = FT.L

local An = {}
FT.An = An

---------------------------------------------------------------------------
-- Indicators over a list of numbers (oldest first)
---------------------------------------------------------------------------
-- the average of the last n values, at each value from the nth on; partial: the first ones (fewer than n so far)
-- the average of those there are
function An.SMA(values, n, partial)
    local out, window = {}, 0
    for i, v in ipairs(values) do
        window = window + v
        local leaving = values[i - n]
        if leaving then window = window - leaving end
        if i >= n or partial then out[i] = window / math.min(i, n) end
    end
    return out
end

-- the exponential average (weight 2 / (n + 1)), from the nth value on (the last, when there are fewer)
function An.EMA(values, n)
    local out, k = {}, 2 / (n + 1)
    local from = math.min(n, #values)
    local ema
    for i, v in ipairs(values) do
        ema = ema and (v * k + ema * (1 - k)) or v
        if i >= from then out[i] = ema end
    end
    return out
end

-- Wilder's RSI of the last value (nil: too few values): the average gain over the average loss, smoothed
function An.RSI(values, n)
    if #values < 3 then return nil end
    n = math.min(n or 14, #values - 1)
    local up, down = 0, 0
    for i = 2, n + 1 do
        local move = values[i] - values[i - 1]
        up, down = up + math.max(move, 0), down + math.max(-move, 0)
    end
    up, down = up / n, down / n
    for i = n + 2, #values do
        local move = values[i] - values[i - 1]
        up = (up * (n - 1) + math.max(move, 0)) / n
        down = (down * (n - 1) + math.max(-move, 0)) / n
    end
    if down == 0 then return up == 0 and 50 or 100 end
    return 100 - 100 / (1 + up / down)
end

-- the average of values[from .. to] (nil: none)
function An.Mean(values, from, to)
    local first, last = math.max(1, from or 1), math.min(#values, to or #values)
    if last < first then return nil end
    local sum = 0
    for i = first, last do sum = sum + values[i] end
    return sum / (last - first + 1)
end

-- how much it moves: the standard deviation of the day-to-day changes
function An.Volatility(values)
    if #values < 3 then return nil end
    local moves = {}
    for i = 2, #values do
        local before = values[i - 1]
        if before > 0 then moves[#moves + 1] = values[i] / before - 1 end
    end
    local mean = An.Mean(moves)
    if not mean then return nil end
    local spread = 0
    for _, m in ipairs(moves) do spread = spread + (m - mean) ^ 2 end
    return math.sqrt(spread / #moves)
end

---------------------------------------------------------------------------
-- Everything about one item, cached until prices change
---------------------------------------------------------------------------
local cache = {}
-- per auction house (an item window may look at the other one for a moment)
local caches, cacheKey = {}, nil
local function UseCache()
    local key = FT.houseKey or "?"
    if key == cacheKey then return end
    if cacheKey then caches[cacheKey] = cache end
    cache, cacheKey = caches[key] or {}, key
end
-- new prices: the items they're of are counted again (all of them after a whole market came in)
local function Forget()
    local changed, _, all = FT.Hist.TakeChanged("stats")
    if all then return wipe(cache) end
    for id in pairs(changed) do cache[id] = nil end
end
local STATS_FRESH = 600 -- seconds: counted again after this anyway (the fair price weighs prices by their age)
FT.On("FT_PRICES_CHANGED", Forget)
FT.On("FT_SCAN_DONE", Forget)
FT.On("FT_HOUSE_CHANGED", function()
    UseCache()
    wipe(cache)
end)
FT.On("FT_HOUSE_USE", UseCache)
FT.On("FT_LIVE_UPDATED", function(itemID) if itemID then cache[itemID] = nil end end)
FT.On("FT_SETTINGS_CHANGED", function() wipe(cache) end)

-- the close of the last day up to `day`
local function CloseAtOrBefore(daily, day)
    for i = #daily, 1, -1 do
        local candle = daily[i]
        if candle.day <= day then return candle.c end
    end
    return nil
end

-- the change from `before` to `now`, as a fraction (nil: no sensible before)
local function Change(now, before)
    if now and before and before > 0 then return now / before - 1 end
    return nil
end

-- the first close from day `from` to day `to`
local function FirstCloseIn(daily, from, to)
    for _, candle in ipairs(daily) do
        local day = candle.day
        if day >= from and day <= to then return candle.c end
    end
    return nil
end

-- How long the market of this auction house has been watched (days with a whole-market scan, of the last `window`):
-- while it is little (a new auction house, Auctionator off: our own scans only) fewer days of prices are asked for.
local function Watched(window)
    return FT.Hist.WatchedDays(window)
end

---------------------------------------------------------------------------
-- The fair price right now: what the market stood at lately, so a sudden jump (someone bought out the cheap
-- lots and listed them three times higher) or a sudden fall (other crafters undercutting) shows against it.
-- The median of the prices of the last days up to an hour ago, each weighted by how many were listed at it,
-- how long it stood (not how often it was looked at) and how recent it is (half the weight a day): the hour
-- that just went by doesn't move it, a new level the market keeps for hours does.
---------------------------------------------------------------------------
local HALF_LIFE = 24 * 3600
local LOOK_BACK = 4 * 86400
local SETTLED = 3600
local MAX_SPAN = 3 * 3600
local DROP = 0.10      -- a price this much lower than at the last check: risky
local FLOOD_MIN = 3    -- flooded: at least this many more listed than usual too (2 instead of 1 is no flood)
local CROWD_MIN = 2    -- more sellers: at least this many more than usual too
local SLOW_HOURS = 12  -- "hardly bought" needs at least this many hours watched

-- The prices to weigh: { p, q (listed), t, span (how long it stood), n (auctions), sl (sellers) }, each from before
-- the last hour and of the last days
local function Observations(itemID, now, cutoff)
    local obs = {}
    local function Add(p, q, t, span, n, sl)
        if not (p and p > 0 and t) or t > cutoff or now - t > LOOK_BACK then return end
        obs[#obs + 1] = { p = p, q = q, t = t, span = span, n = n, sl = sl }
    end
    local snaps = FT.Hist.Snaps(itemID)
    local firstSnap = snaps and snaps.t[1]
    local today = FT.Day()
    -- the days before today: their close stood about half a day (where the hours' prices don't cover it)
    for _, day in ipairs(FT.Hist.Daily(itemID, 5)) do
        local stood = day.t + 43200
        if day.day < today and (not firstSnap or stood < firstSnap) then Add(day.c, day.v, stood, 12 * 3600, day.n, nil) end
    end
    if snaps then
        for i, t in ipairs(snaps.t) do Add(snaps.p[i], snaps.q[i], t, nil, snaps.n[i], snaps.sl and snaps.sl[i]) end
        return obs
    end
    -- not every price of it is kept (it doesn't matter to you): today's count too - its newest price and the one
    -- before, once they're an hour old (not only the closes of the days before)
    local p, t, _, q, gone = FT.Price(itemID)
    if p and t and not gone and FT.Day(t) == today then Add(p, q, t, nil, nil, nil) end
    local before = FT.Hist.Previous(itemID)
    if before and before.t ~= t and FT.Day(before.t) == today then
        Add(before.p, before.q, before.t, nil, before.n, before.sl)
    end
    return obs
end

-- fair price, and what's usual by the same weights: how many listed, in how many auctions, by how many sellers
-- (nil: no prices from before the last hour; the usual auctions and sellers: nil while none were counted)
function An.FairNow(itemID)
    local now = time()
    local cutoff = now - SETTLED
    local obs = Observations(itemID, now, cutoff)
    if #obs == 0 then return nil end
    table.sort(obs, function(a, b) return a.t < b.t end)
    -- an hour's price stood until the next one (3 hours at most: a long silence says nothing)
    local listed = {}
    for i, o in ipairs(obs) do
        if not o.span then
            local until_ = obs[i + 1] and obs[i + 1].t or cutoff
            o.span = math.max(600, math.min(until_ - o.t, MAX_SPAN))
        end
        -- (a count kept as text by an old save or a peer: read as a number, or left out)
        local q = tonumber(o.q)
        o.q = q
        if q and q > 0 then listed[#listed + 1] = q end
    end
    table.sort(listed)
    -- a price without a count of what was listed weighs as the middle count
    local middleQ = listed[math.ceil(#listed / 2)] or 1
    local total, sumQ, sumR = 0, 0, 0
    local sumN, weightN, sumS, weightS = 0, 0, 0, 0
    for _, o in ipairs(obs) do
        local r = 0.5 ^ ((now - o.t) / HALF_LIFE) * o.span
        local q = (o.q and o.q > 0) and o.q or middleQ
        o.w = q * r
        total = total + o.w
        sumQ, sumR = sumQ + q * r, sumR + r
        if (o.n or 0) > 0 then sumN, weightN = sumN + o.n * r, weightN + r end
        if (o.sl or 0) > 0 then sumS, weightS = sumS + o.sl * r, weightS + r end
    end
    -- the weighted median price
    table.sort(obs, function(a, b) return a.p < b.p end)
    local fair, acc = obs[#obs].p, 0
    for _, o in ipairs(obs) do
        acc = acc + o.w
        if acc >= total / 2 then
            fair = o.p
            break
        end
    end
    local function Usual(sum, weight) return weight > 0 and sum / weight or nil end
    return fair, Usual(sumQ, sumR), Usual(sumN, weightN), Usual(sumS, weightS)
end

-- far above the fair price: a buyout (or a shortage) - not to be counted on for long (Settings: by how much)
local function Spike(s)
    local price, fair = s.price, s.fair
    if FT.S.spikeGuard == false or not price or not fair then return false end
    return price > fair * (1 + (FT.S.spikeAbove or 50) / 100)
end

-- far below the fair price: falling fast - others undercut (Settings: by how much)
local function Falling(s)
    local price, fair = s.price, s.fair
    if not price or not fair then return false end
    return price < fair * (1 - (FT.S.fallBelow or 20) / 100)
end

---------------------------------------------------------------------------
-- How this item behaves, learned from its own daily closes (up to 60 days: the price feed, Auctionator's history,
-- your scans). Each answer counts real past cases, and stays quiet until there are enough of them.
--   highs, held: days 10%+ over the average of the 14 before, and how many still held 95% of it 5-9 days later
--   lows, back:  days 10%+ under it, and how many were back to 97% of that average 5-9 days later
--   stick, rebound: those rates, pulled toward a cautious guess while there are few cases (see PRIOR)
--   bestDay, bestUp, cheapDay, cheapDown: the weekday (0 Sunday) it usually closes highest / lowest, and by how much
-- One case per move: days right after a counted day (within 4) don't count again.
---------------------------------------------------------------------------
local PRIOR = { stick = 0.35, rebound = 0.5, weight = 2 }
local MIN_CASES = 3
local FLIP_BACK = 0.9   -- a flip worked when the price came back to 90% of its average (listed there: it sells)
local KIND_FLIPS = 20   -- a kind's flip record counts from this many cases
An.MIN_CASES = MIN_CASES

local function Weekday(day)
    return tonumber(date("%w", FT.DayStart(day) + 43200))
end
An.Weekday = Weekday

-- its kind (item class:subclass: herbs, ore, cloth, potions...): GetItemInfoInstant needs no server answer
local function KindOf(itemID)
    if not itemID then return nil end
    local _, _, subType, _, _, classID, subID = FT.GetItemInfoInstant(itemID)
    if not classID then return nil end
    return classID .. ":" .. (subID or 0), subType
end
An.KindOf = KindOf

-- what its kind did (An.LearnKinds), for this auction house: { highs, held, lows, back, name } or nil
local KIND_MIN = 30 -- a kind's record counts from this many cases
local function KindRecord(itemID)
    local l = FT.db.learned and FT.db.learned[FT.houseKey or "?"]
    local k = l and l.kinds and KindOf(itemID)
    return k and l.kinds[k] or nil
end

function An.Behavior(daily, itemID)
    local b = { highs = 0, held = 0, lows = 0, back = 0, flips = 0, flipped = 0 }
    local close = {}
    for _, c in ipairs(daily or {}) do close[c.day] = c.c end
    local lastHigh, lastLow, lastFlip = -99, -99, -99
    -- a flip, replayed: a day its cheapest was a deal (FLIP_BELOW under the average of the 14 days before) - did
    -- the price come back to FLIP_BACK of that average within 3 days, so the cheap ones bought could be sold again?
    local flipBelow = (FT.S and FT.S.dealBelow or 30) / 100
    local wkSum, wkN = {}, {}
    for _, c in ipairs(daily or {}) do
        local d = c.day
        local sum, n = 0, 0
        for k = 1, 14 do
            local v = close[d - k]
            if v then sum, n = sum + v, n + 1 end
        end
        if n >= 5 then
            local avg = sum / n
            local low = c.l or c.c
            if low <= avg * (1 - flipBelow) and d - lastFlip > 4 then
                local known, back = false, false
                for k = 1, 3 do
                    local v = close[d + k]
                    if v then known = true; if v >= avg * FLIP_BACK then back = true end end
                end
                if known then
                    lastFlip = d
                    b.flips = b.flips + 1
                    if back then b.flipped = b.flipped + 1 end
                end
            end
            local later
            for k = 5, 9 do
                if close[d + k] then later = close[d + k]; break end
            end
            if later then
                if c.c >= avg * 1.10 and d - lastHigh > 4 then
                    lastHigh = d
                    b.highs = b.highs + 1
                    if later >= c.c * 0.95 then b.held = b.held + 1 end
                elseif c.c <= avg * 0.90 and d - lastLow > 4 then
                    lastLow = d
                    b.lows = b.lows + 1
                    if later >= avg * 0.97 then b.back = b.back + 1 end
                end
            end
        end
        -- the weekday pattern: the close against the week around it (3 days each side, 5 of them known)
        local wSum, wN = 0, 0
        for k = -3, 3 do
            local v = close[d + k]
            if v then wSum, wN = wSum + v, wN + 1 end
        end
        if wN >= 5 and wSum > 0 then
            local wd = Weekday(d)
            wkSum[wd] = (wkSum[wd] or 0) + c.c / (wSum / wN)
            wkN[wd] = (wkN[wd] or 0) + 1
        end
    end
    -- few cases of its own: lean on what its kind did (all herbs, all ore...) instead of a fixed guess
    local kind = itemID and KindRecord(itemID)
    local pStick, pRebound, wStick, wRebound = PRIOR.stick, PRIOR.rebound, PRIOR.weight, PRIOR.weight
    if kind and kind.highs >= KIND_MIN then pStick, wStick, b.kindHighs, b.kindHeld = kind.held / kind.highs, 3, kind.highs, kind.held end
    if kind and kind.lows >= KIND_MIN then pRebound, wRebound, b.kindLows, b.kindBack = kind.back / kind.lows, 3, kind.lows, kind.back end
    if kind and (kind.flips or 0) >= KIND_FLIPS then b.kindFlips, b.kindFlipped = kind.flips, kind.flipped end
    b.kindName = kind and kind.name
    b.stick = (b.held + pStick * wStick) / (b.highs + wStick)
    b.rebound = (b.back + pRebound * wRebound) / (b.lows + wRebound)
    -- enough to act on: its own cases, or its kind's (then said so)
    b.knowsHighs = b.highs >= MIN_CASES or b.kindHighs ~= nil
    b.knowsLows = b.lows >= MIN_CASES or b.kindLows ~= nil
    local days = 0
    for wd, n in pairs(wkN) do
        if n >= 2 then
            days = days + 1
            local r = wkSum[wd] / n
            if not b.bestUp or r - 1 > b.bestUp then b.bestDay, b.bestUp = wd, r - 1 end
            if not b.cheapDown or r - 1 < b.cheapDown then b.cheapDay, b.cheapDown = wd, r - 1 end
        end
    end
    if days < 5 then b.bestDay, b.bestUp, b.cheapDay, b.cheapDown = nil, nil, nil, nil end
    return b
end

-- "its jumps held a week 4 of 5 times" / "Herb jumps held a week 210 of 340 times"
function An.HighRecord(b)
    if b.highs >= MIN_CASES then return string.format(L["its jumps held a week %d of %d times"], b.held, b.highs) end
    if b.kindHighs then
        return string.format(L["%s jumps held a week %d%% of the time"], b.kindName or L["its kind's"],
            math.floor(b.kindHeld / b.kindHighs * 100 + 0.5))
    end
end
function An.LowRecord(b)
    if b.lows >= MIN_CASES then return string.format(L["its dips came back %d of %d times"], b.back, b.lows) end
    if b.kindLows then
        return string.format(L["%s dips came back %d%% of the time"], b.kindName or L["its kind's"],
            math.floor(b.kindBack / b.kindLows * 100 + 0.5))
    end
end

-- How flipping it went before, replayed on its history: worked, cases, its own (true) or its kind's; nil: no cases
function An.FlipRecord(b)
    if not b then return nil end
    if (b.flips or 0) >= MIN_CASES then return b.flipped, b.flips, true end
    if b.kindFlips then return b.kindFlipped, b.kindFlips, false end
    return nil
end

-- Once a day, in the background: every item's cases added up by kind, for this auction house (again at once when
-- what is learned changes: LEARN_V)
local LEARN_V = 3 -- 2: flips, 3: snipe targets
function An.LearnKinds(force)
    local key = FT.houseKey or "?"
    FT.db.learned = FT.db.learned or {}
    local l = FT.db.learned[key]
    if l and l.day == FT.Day() and l.v == LEARN_V and not force then return end
    local ids, seen = {}, {}
    local function Add(id)
        id = tonumber(id)
        if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end
    end
    FT.Hist.EachItem(Add)
    local fh = FT.Feed and FT.Feed.House and FT.Feed.House()
    if fh then for id in pairs(fh.raw or fh.items) do Add(id) end end
    local kinds = {}
    local often = {} -- snipe targets: deep dips that came back most times, on a market that sells (FT.Snipe)
    FT.Job("learn", #ids, function(k)
        local id = ids[k]
        local kind, name = KindOf(id)
        if not kind then return end
        local b = An.Behavior(FT.Hist.Daily(id, 60))
        if b.highs + b.lows + b.flips == 0 then return end
        local r = kinds[kind]
        if not r then
            r = { highs = 0, held = 0, lows = 0, back = 0, flips = 0, flipped = 0, name = name }
            kinds[kind] = r
        end
        r.highs, r.held, r.lows, r.back = r.highs + b.highs, r.held + b.held, r.lows + b.lows, r.back + b.back
        r.flips, r.flipped = r.flips + b.flips, r.flipped + b.flipped
        if b.flips >= 3 and b.flipped / b.flips >= 0.6 then
            local rate = FT.Feed and FT.Feed.Rate and FT.Feed.Rate(id)
            if rate and rate.perDay >= 1 then often[#often + 1] = { id = id, ok = b.flipped, n = b.flips } end
        end
        -- the week: the day this item usually sells highest, for the kind's calendar - real markets only (3+ sold
        -- a day), and no one item's odd week counted as more than +30%
        local rate = b.bestDay and FT.Sales.Rate(id)
        if b.bestDay and (b.bestUp or 0) >= 0.03 and rate and (rate.sold or 0) >= 5 and (rate.perDay or 0) >= 3 then
            r.wd = r.wd or {}
            local d = r.wd[b.bestDay] or { n = 0, up = 0 }
            r.wd[b.bestDay] = d
            d.n, d.up = d.n + 1, d.up + math.min(b.bestUp, 0.3)
        end
    end, function()
        -- this week's calendar: kinds whose items mostly peak on the same day (5+ items), the clearest first
        local week = {}
        for _, k in pairs(kinds) do
            local best
            for wd, d in pairs(k.wd or {}) do
                if d.n >= 8 and (not best or d.n > best.n) then best = { wd = wd, n = d.n, up = d.up / d.n } end
            end
            if best and best.up >= 0.05 then week[#week + 1] = { name = k.name, wd = best.wd, up = best.up, n = best.n } end
            k.wd = nil
        end
        table.sort(week, function(a, b) return a.n * a.up > b.n * b.up end)
        for i = #week, 4, -1 do week[i] = nil end
        table.sort(often, function(a, b)
            if a.ok ~= b.ok then return a.ok > b.ok end
            return a.ok / a.n > b.ok / b.n
        end)
        for i = #often, 40 + 1, -1 do often[i] = nil end
        FT.db.learned[key] = { day = FT.Day(), v = LEARN_V, kinds = kinds, week = week, often = often }
        pcall(An.SeedScore, kinds)
        wipe(cache)
        FT.Fire("FT_LEARNED")
    end)
end
FT.On("FT_READY", function()
    local function Go()
        if InCombatLockdown and InCombatLockdown() then C_Timer.After(30, Go) return end
        An.LearnKinds()
    end
    -- (89, the performance pass) once a day, after the login's own work has settled: its garbage on top of theirs
    -- made the 200 MB after login
    C_Timer.After(240, Go)
end)

local WEEKDAYS = { [0] = "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
function An.DayName(wd) return wd and L[WEEKDAYS[wd]] or "" end

-- { price, t, source, listed, ch1, ch7, ch30, avg, dev, rsi, hi7, lo7, hi30, lo30, vol, days, auctions,
--   sellers, closes, daily, fair, typicalQ, spike, sale (the price to count on when selling),
--   auctionsNow, sellersNow (of the newest measurement), typicalN, typicalS (usual auctions, sellers),
--   prev (the check half an hour or more before: t, p, q, n, sl), sinceP (price change since, a fraction),
--   sinceQ, sinceN, sinceS (listed, auctions, sellers: more (+) or fewer (-) since), flood, crowd, dropped }
-- The line its price has been climbing (or falling) along: a straight line through the logs of its daily closes
-- (today left out), up to 60 days. { perWeek (its change a week), r2 (how well the days sit on it: 1 = exactly),
-- n (days), expect (where the line is today), above (today against the line), band (how far days usually stray
-- from it: twice their spread, 8% at least) }; nil under 7 days. A climber's new high on schedule is ON its line -
-- against its plain average it would always look "higher than usual".
function An.TrendLine(daily, today, price)
    local xs, ys = {}, {}
    for _, c in ipairs(daily or {}) do
        if c.day < today and c.c and c.c > 0 then xs[#xs + 1], ys[#ys + 1] = c.day - today, math.log(c.c) end
    end
    local n = #xs
    if n < 7 then return nil end
    local mx, my = 0, 0
    for i = 1, n do mx, my = mx + xs[i], my + ys[i] end
    mx, my = mx / n, my / n
    local sxx, sxy, syy = 0, 0, 0
    for i = 1, n do
        local dx, dy = xs[i] - mx, ys[i] - my
        sxx, sxy, syy = sxx + dx * dx, sxy + dx * dy, syy + dy * dy
    end
    if sxx <= 0 then return nil end
    local slope = sxy / sxx
    local icpt = my - slope * mx
    local res = 0
    for i = 1, n do
        local e = ys[i] - (icpt + slope * xs[i])
        res = res + e * e
    end
    local r2 = syy > 0 and (1 - res / syy) or 0
    local sd = math.sqrt(res / math.max(1, n - 2))
    local expect = math.exp(icpt) -- x = 0: today
    local t = { perWeek = math.exp(slope * 7) - 1, r2 = r2, n = n, expect = expect, band = math.max(0.08, 2 * (math.exp(sd) - 1)) }
    t.above = price and price > 0 and (price / expect - 1) or nil
    -- climbing: up 3%+ a week, the days close to the line, over a week and a half or more
    t.climbing = t.perWeek >= 0.03 and r2 >= 0.5 and n >= 10
    return t
end

-- Where an item stands in a new economy (Classic's pattern): "endgame" - gathered or made for level 50+ (more
-- players reach 60 and raid every week: these climb for months), "leveling" - for the levels on the way (they fall
-- as everyone levels past them), or nil. From where it's farmed (Data/FarmSpots.lua) and what it goes into.
local lifecycle = {}
FT.On("FT_RECIPES_CHANGED", function() lifecycle = {} end)
function An.Lifecycle(id)
    if not id then return nil end
    local v = lifecycle[id]
    if v ~= nil then return v or nil end
    local spots = FT.FarmSpots and FT.FarmSpots[id]
    if spots and spots.spots and #spots.spots > 0 then
        local lo, hi = 99, 0
        for _, sp in ipairs(spots.spots) do lo, hi = math.min(lo, sp[2]), math.max(hi, sp[3]) end
        if lo >= 43 or (spots.skill or 0) >= 230 then v = "endgame" elseif hi <= 45 then v = "leveling" end
    end
    if not v and FT.Craft and FT.Craft.UsedIn then
        -- what it goes into: most of it for level 50+ (the level the game says each product needs)
        local high, all = 0, 0
        for _, r in ipairs(FT.Craft.UsedIn(id) or {}) do
            local _, lvl = FT.ItemFacts(r.output)
            if lvl and lvl > 0 then
                all = all + 1
                if lvl >= 50 then high = high + 1 end
            end
        end
        if all >= 3 then v = (high / all >= 0.5) and "endgame" or ((high / all <= 0.15) and "leveling" or nil) end
    end
    lifecycle[id] = v or false
    return v
end

-- an item's daily candles (up to 60 days), read when asked for - not kept in its stats
function An.Daily(itemID) return FT.Hist.Daily(itemID, 60) end

-- The moves over a day, a week and 30 days. With no day as old as that known (a new auction house or item, Auctionator
-- off): the move since the first day of that span known - or since today's first price, when it moved today at all.
local function Moves(s, daily, today)
    local last = daily[#daily]
    local openToday = last and last.day == today and last.h ~= last.l and last.o or nil
    local function Since(days)
        local before = CloseAtOrBefore(daily, today - days)
        if not before and days > 1 then before = FirstCloseIn(daily, today - days + 1, today - 1) end
        return Change(s.price, before or openToday)
    end
    s.ch1, s.ch7, s.ch30 = Since(1), Since(7), Since(30)
end

-- The market right now, from the order book (and the newest measurement): how many auctions and sellers it had,
-- and has now (an older order book doesn't count for now)
local function MarketNow(s, itemID, book)
    if book then
        s.auctions, s.sellers, s.bookT = book.auctions, book.sellers, book.t
        s.listed = s.listed or book.qty
    end
    local latest = FT.Hist.Latest(itemID)
    if latest and s.t and latest.t == s.t and not latest.gone then s.auctionsNow, s.sellersNow = latest.n, latest.sl end
    if not (book and s.t and book.t) or book.t < s.t - 600 or book.source == "mastercraft" then return end
    local function Some(n) return (n or 0) > 0 and n or nil end
    s.auctionsNow = s.auctionsNow or Some(book.auctions)
    s.sellersNow = s.sellersNow or Some(book.sellers)
end

-- what changed since the last check (the scan, or the live update, of half an hour or more ago)
local function SinceLastCheck(s, before)
    if not (before and s.price and before.p and before.p > 0) then return end
    local function Diff(now, was) return (now and was) and (now - was) or nil end
    s.prev = before
    s.sinceP = s.price / before.p - 1
    s.sinceQ = Diff(s.listed, before.q)
    s.sinceN = Diff(s.auctionsNow, before.n)
    s.sinceS = Diff(s.sellersNow, before.sl)
end

-- far over what's usual: `more` times it, and at least `atLeast` more (two listed where one is usual is no flood)
local function Over(now, usual, more, atLeast)
    now, usual = tonumber(now), tonumber(usual)
    if not (now and usual and usual > 0) then return false end
    return now >= usual * more and now - usual >= atLeast
end

function An.Stats(itemID)
    local kept = cache[itemID]
    if kept and GetTime() - kept.countedAt < STATS_FRESH then return kept end
    local s = { countedAt = GetTime(), id = itemID }
    s.price, s.t, s.source, s.listed = FT.Price(itemID)
    local daily = FT.Hist.Daily(itemID, 60)
    local today = FT.Day()
    local closes = {}
    for i, day in ipairs(daily) do closes[i] = day.c end
    s.daily, s.closes = daily, closes
    Moves(s, daily, today)

    -- the average of the last N days, today left out (that's what we compare today with)
    local avgDays = FT.S.avgDays
    local sum, n, days14 = 0, 0, 0
    local hi7, lo7, hi30, lo30
    local wSum, wN, pSum, pN, loOld = 0, 0, 0, 0, nil -- this week, the two weeks before it, the low before this week
    for _, c in ipairs(daily) do
        local age = today - c.day
        if age >= 1 and age <= avgDays then
            sum, n = sum + c.c, n + 1
        end
        if age >= 1 and age <= 7 then wSum, wN = wSum + c.c, wN + 1 end
        if age >= 8 and age <= 21 then pSum, pN = pSum + c.c, pN + 1 end
        if age >= 8 and age <= 29 then loOld = math.min(loOld or c.l, c.l) end
        if age <= 13 then days14 = days14 + 1 end
        if age <= 6 then
            hi7 = math.max(hi7 or c.h, c.h)
            lo7 = math.min(lo7 or c.l, c.l)
        end
        if age <= 29 then
            hi30 = math.max(hi30 or c.h, c.h)
            lo30 = math.min(lo30 or c.l, c.l)
        end
    end
    s.avgN = n
    s.avg = n > 0 and sum / n or nil
    -- (Update 76) normal is last week's typical price (the median of the last seven days), not the 14-day mean: on a
    -- young server everything slides off its launch prices, so the long average called 72% of the market "cheap"
    -- and that call was a coin flip. Tested on three weeks of Forever's prices: 15% under last week's typical was up
    -- a median 11% five days later (56% of the time up 5%+), 15% under the long average 0%.
    do
        local week = {}
        for _, c in ipairs(daily) do
            local age = today - c.day
            if age >= 1 and age <= 7 and c.c then week[#week + 1] = c.c end
        end
        if #week >= 3 then
            table.sort(week)
            local m = #week % 2 == 1 and week[(#week + 1) / 2] or (week[#week / 2] + week[#week / 2 + 1]) / 2
            s.avgLong, s.avg, s.avgN = s.avg, m, #week
        end
    end
    -- Climbing for weeks, not a jump: this week's average 5%+ over the two weeks before, up 15%+ in 30 days,
    -- and this week's low above the lows before it (higher lows: buyers keep paying more). Needs 3 weeks.
    s.avgWeek = wN > 0 and wSum / wN or nil
    s.avgBefore = pN > 0 and pSum / pN or nil
    s.rising = (wN >= 4 and pN >= 7 and s.avgWeek >= s.avgBefore * 1.05 and (s.ch30 or 0) >= 0.15
        and lo7 ~= nil and loOld ~= nil and lo7 > loOld) and true or false
    -- (Update 74) the opposite, for weeks: more supply now, not a dip - this week's average 5%+ under the two weeks
    -- before, down 15%+ in 30 days, and lower lows than before (rulebook 4: the drop is the new price)
    s.sinking = (wN >= 4 and pN >= 7 and s.avgWeek <= s.avgBefore * 0.95 and (s.ch30 or 0) <= -0.15
        and lo7 ~= nil and loOld ~= nil and lo7 < loOld) and true or false
    s.hi7, s.lo7, s.hi30, s.lo30 = hi7, lo7, hi30, lo30
    s.trend = An.TrendLine(daily, today, s.price)
    s.behavior = An.Behavior(daily, itemID)
    s.days = days14
    -- how many days this item has history at all (liquidity can't be judged on a day or two)
    s.span = daily[1] and (today - daily[1].day + 1) or 0
    -- the last 30 closes, and today's price when today has no close yet: its hype (RSI) and how much it moves
    local recent = { unpack(closes, math.max(1, #closes - 29)) }
    if s.price and recent[1] and daily[#daily].day ~= today then recent[#recent + 1] = s.price end
    s.rsi = An.RSI(recent, 14)
    s.vol = An.Volatility(recent)

    local book = FT.Hist.Book(itemID)
    MarketNow(s, itemID, book)
    s.fair, s.typicalQ, s.typicalN, s.typicalS = An.FairNow(itemID)
    -- the first day the market is watched (no day before today): the fair price of the hours seen is the average
    if not s.avg and s.fair and Watched(avgDays) <= 1 then s.avg, s.avgN, s.avgFair = s.fair, 0, true end
    s.dev = Change(s.price, s.avg)
    s.spike = Spike(s)
    s.falling = Falling(s)
    s.sale = s.spike and s.fair or s.price
    SinceLastCheck(s, FT.Hist.Previous(itemID))
    local more = 1 + (FT.S.floodAbove or 50) / 100
    -- far more listed than usual: the market is flooded - a price that holds now may not hold long
    s.flood = Over(s.listed, s.typicalQ, more, FLOOD_MIN)
    -- (Update 81.1) ...and the extra is more than a day of its sales: a pile that sells by tomorrow isn't a flood
    -- (a player's report: Essence of Water, "flooded but still selling")
    if s.flood then
        local r = FT.Sales and FT.Sales.Rate(itemID)
        if r and r.perDay and (r.hours or 24) >= 12 and s.listed - s.typicalQ <= r.perDay then s.flood = false end
    end
    -- far more sellers than usual: competitors have come
    s.crowd = Over(s.sellersNow, s.typicalS, more, CROWD_MIN)
    -- what really sells (FT.Sales: told from the listings seen go): slow when a day sells under 5% of what is
    -- usually listed (and under one) - the listed take weeks to clear
    s.sales = FT.Sales.Rate(itemID)
    local usual = s.typicalQ or s.listed or 0
    s.slow = (s.sales and s.sales.hours >= SLOW_HOURS and s.sales.perDay < math.max(1, usual * 0.05)) and true or false
    -- the price fell since the last check (one of the last day)
    s.dropped = (s.sinceP and s.sinceP <= -DROP and time() - s.prev.t <= 86400) and true or false
    -- Pushed up: a jump (or a price far over its usual) while what's listed thinned out - someone bought the
    -- cheap ones to sell them again higher (a reset). The price may not hold; don't buy into it.
    local thinned = s.listed and s.typicalQ and s.typicalQ > 0 and s.listed <= s.typicalQ * 0.6
    s.pumped = (s.spike or ((s.dev or 0) >= 0.3 and ((s.ch1 or 0) >= 0.2 or thinned))) and true or false
    -- Dumped: far more listed than usual (or a lot more since the last check) and the price going down with it -
    -- a falling knife: wait for it to settle
    local piled = s.flood or (s.sinceQ and s.typicalQ and s.typicalQ > 0 and s.sinceQ >= s.typicalQ * 0.5)
    s.dumping = (piled and (s.falling or s.dropped or (s.ch1 or 0) <= -0.08)) and true or false
    -- The price to list yours at: the real wall of supply, not bait. A lone lot or two far under the next price
    -- up (with a fresh order book) is someone fishing for undercuts - list a copper under the next one instead.
    s.listAt = s.sale
    if book and book.levels and #book.levels >= 2 and s.t and (book.t or 0) >= s.t - 600 and book.source ~= "mastercraft" then
        local first, second = book.levels[1], book.levels[2]
        local few = math.max(2, (s.listed or book.qty or 0) * 0.05)
        if first[2] <= few and second[1] >= first[1] * 1.15 then
            s.bait = true
            s.listAt = math.max(s.listAt or 0, second[1] - 1)
            if s.fair then s.listAt = math.min(s.listAt, math.max(s.fair, first[1])) end
        end
    end
    -- (Update 88.1, Jay: "Wolf loads at 200 MB") the 60 days of candles it was worked out from aren't kept: thousands
    -- of items each held 60 little tables (the biggest part of Wolf's memory). An.Daily(id) reads them when needed
    s.daily, s.closes = nil, nil
    -- (Update 120, the memory) kept as a fresh table with only what's true or set: the flags that are false (most of
    -- them, for most items) are left out, so ~40 fields become ~30 and the table half the size (thousands are kept)
    local kept = {}
    for k, v in pairs(s) do if v ~= false then kept[k] = v end end
    cache[itemID] = kept
    return kept
end

local function Usually(x) return FT.Num(math.floor(x + 0.5)) end

-- "-15.8% since the check 3h ago"
local function SinceCheck(s) return L["%s since the check %s"]:format(FT.Pct(s.sinceP, true), FT.Ago(s.prev.t)) end

-- Why selling it (or crafting it to sell) is risky right now: reasons, the strongest first.
-- liquidity: An.Liquidity of the same stats (given when known)
function An.Risks(s, liquidity)
    local out = {}
    local function Say(text, ...) out[#out + 1] = L[text]:format(...) end
    if not s or not s.price then return out end
    if s.falling and s.fair then Say("Price falling fast: %s vs its fair price", FT.Pct(s.price / s.fair - 1, true)) end
    if s.dropped then out[#out + 1] = SinceCheck(s) end
    if s.flood then Say("Flooded: %s listed, usually %s", FT.Num(s.listed), Usually(s.typicalQ)) end
    if s.crowd then Say("More sellers: %d, usually %d", s.sellersNow, math.floor(s.typicalS + 0.5)) end
    if s.slow then
        Say("Hardly bought: %s with %s usually listed", FT.Sales.PerDayText(s.sales), Usually(s.typicalQ or s.listed or 0))
    end
    if liquidity == "low" then Say("Rarely listed: it may not sell") end
    if s.ch7 and s.ch7 <= -0.10 then Say("Price falling: %s in 7 days", FT.Pct(s.ch7, true)) end
    return out
end

-- the same, short, for the line under an item's name (falling fast and a jump are said there already)
function An.RiskNotes(s)
    local out = {}
    if not s or not s.price then return out end
    if s.dropped then out[#out + 1] = SinceCheck(s) end
    if s.flood then out[#out + 1] = L["flooded: %s listed (usually %s)"]:format(FT.Num(s.listed), Usually(s.typicalQ)) end
    if s.crowd then out[#out + 1] = L["%d sellers (usually %d)"]:format(s.sellersNow, math.floor(s.typicalS + 0.5)) end
    return out
end

-- day by day: how far the price stood above (+) or below (-) its average of the days before it
-- (Settings: average over N days), as a fraction - the "is it a good moment to sell" line
function An.DevSeries(itemID, days)
    days = days or 30
    local window = FT.S.avgDays
    local daily = FT.Hist.Daily(itemID, days + window)
    -- days in an average: 3, fewer while the market has been watched fewer days
    local need = math.max(1, math.min(3, Watched(window) - 1))
    local from = FT.Day() - days + 1
    local out = {}
    for i, c in ipairs(daily) do
        if c.day >= from then
            -- the closes of the days before it, within the window
            local sum, n = 0, 0
            for k = i - 1, 1, -1 do
                local before = daily[k]
                if c.day - before.day > window then break end
                sum, n = sum + before.c, n + 1
            end
            if n >= need and sum > 0 then
                -- in money: what selling one then brought above (or below) the average
                local avg = sum / n
                out[#out + 1] = { t = c.t, value = c.c - avg, pct = c.c / avg - 1 }
            end
        end
    end
    return out
end

-- how easy it is to sell: "high" / "medium" / "low" (by how many of the last 14 days it was listed)
-- "unknown" while the item has less than 5 days of history (fewer while the market itself has been watched fewer
-- days, at least 2): too early to tell. On the market's first day: "medium" when many auctions of it are up now.
function An.Liquidity(s)
    if not s or not s.days or not s.span then return "unknown" end
    local watched = Watched(14)
    if s.span >= math.max(2, math.min(5, watched)) then
        -- the share of the days known on which it was listed
        local listedOn = s.days / math.min(14, s.span)
        if listedOn >= 0.6 and (s.auctions == nil or s.auctions >= 4) then return "high" end
        return listedOn >= 0.3 and "medium" or "low"
    end
    -- the market's first day: many auctions of it up now (or many listed) is enough to call it sellable
    if watched <= 1 then
        local auctions = s.auctionsNow or s.auctions
        if auctions and auctions >= 4 then return "medium" end
        if not auctions and (s.listed or 0) >= 10 then return "medium" end
    end
    return "unknown"
end

---------------------------------------------------------------------------
-- The item page in three answers: is the market healthy, where is the price going, and what to do
---------------------------------------------------------------------------
-- The market's health: key, label, colour, and a line of why
--   new (too little history), pumped, dumping, flooded, stagnant (hardly sells), thin (little trade), healthy
function An.Health(s)
    if not (s and s.price) then return "new", L["No price yet"], "dim", "" end
    local sales = s.sales
    local perDay = sales and sales.hours >= 12 and sales.perDay or nil
    local listed = s.listed
    local clear = (perDay and perDay > 0 and listed) and listed / perDay or nil
    local why = {}
    if perDay then why[#why + 1] = FT.Sales.SellsText(sales) end
    if listed then why[#why + 1] = string.format(L["%s listed"], FT.Num(listed)) end
    if clear then why[#why + 1] = clear < 1 and L["gone in a day"] or string.format(L["%s days to sell out"], FT.Num(math.floor(clear + 0.5))) end
    local line = table.concat(why, ", ")
    if s.pumped then return "pumped", L["Being pushed up"], "down", L["Someone bought the cheap ones to sell them higher: the price may not hold."] end
    -- (Update 74) a dump says what it is; whether it's a buy is the call's (cheap enough, and it sells)
    if s.dumping then return "dumping", L["Being dumped"], "accent", L["A lot more listed and the price dropping: cheap, if it sells."] end
    if (s.span or 0) < 3 and not perDay then return "new", L["Too new to tell"], "dim", line end
    if s.flood then return "flooded", L["Flooded"], "accent", line end
    if s.slow or (perDay and perDay < 1) then return "stagnant", L["Stagnant"], "accent", line end
    local liq = An.Liquidity(s)
    if liq == "low" or (perDay and perDay < 3) or (clear and clear > 14) then return "thin", L["Thin market"], "accent", line end
    if not perDay and liq == "unknown" then return "new", L["Too new to tell"], "dim", line end
    return "healthy", L["Healthy"], "up", line
end

-- Propped up (v0.50): a few listings, by one or two sellers, hold the price far over its usual - it resets the
-- moment someone lists more. The line that says so, nil when it isn't.
function An.Propped(s)
    if not (s and s.price and s.avg and s.avg > 0) then return nil end
    local over = s.price / s.avg - 1
    if over < 0.35 then return nil end
    local listed = s.listed
    if not listed then return nil end
    local few = listed <= math.max(3, (s.typicalQ or 0) * 0.4)
    local sellers = s.sellersNow or s.sellers
    if not few or (sellers and sellers > 2) then return nil end
    return string.format(L["Propped up: %s listed%s hold it %s over its usual %s. It resets when more are listed: don't buy into it."],
        FT.Num(listed), sellers and string.format(L[" by %d seller(s)"], sellers) or "", FT.Pct(over), FT.Money(s.avg, "short"))
end

-- where the price is going: a word and its colour
function An.TrendWord(s)
    if not (s and s.price) then return L["No price yet"], "dim" end
    if s.pumped or (s.ch1 or 0) >= 0.2 then return L["Spiking"], "accent" end
    if (s.ch1 or 0) <= -0.2 or s.falling then return L["Crashing"], "down" end
    if s.rising then return L["Climbing for weeks"], "up" end
    if (s.ch7 or 0) >= 0.05 then return L["Rising"], "up" end
    if (s.ch7 or 0) <= -0.05 then return L["Falling"], "down" end
    if not s.ch7 then return L["Too new to tell"], "dim" end
    return L["Steady"], "muted"
end

-- The engine's call, for this item and you: what to do (a signal kind and strength), the reason, and a second line
-- (the other side: if you have it, buying more; if not, nothing). Health comes first: a market being pushed up,
-- dumped or that hardly sells is no place to buy, whatever the price says.
-- (Update 77) the brain's call (Extra/Logic5), said to you: who has it gets the selling side, who doesn't the buying
-- side; the other side rides in the hover. Health still guards a buy: a market pushed up by a few listings or one
-- that hardly sells is no place to buy, whatever the brain's reasons.
local RuleConfFor
local function SureWord(c)
    return (c >= 0.8 and "sure") or (c >= 0.5 and "likely") or "guess"
end
local BRAIN_SIZE = { small = 3, half = 2, full = 1 }
local function BrainCall(s, own, b, health)
    local notHeld, held = FT.Brain.Kinds(b)
    local call = { rule = b.rule, brain = b }
    local rconf = RuleConfFor and RuleConfFor(b.rule)
    call.conf = rconf or (b.imp and SureWord(b.imp.conf or 0)) or "guess"
    call.detail = (#(b.why or {}) > 0) and table.concat(b.why, "\n") or nil
    if own and own > 0 then
        call.kind, call.strength = held, b.strength or 1
        if b.verdict == "SELL" then call.text = b.say
        elseif held == "OWN" then call.text = b.plain or ""
        else call.text = b.have .. "  ·  " .. (b.plain or "") end
        -- (85.5, Jay) what you hold, said first: how many, what you paid, how it's done, how long
        local pos = FT.PositionText and s and s.id and FT.PositionText(s.id)
        if pos then call.position = pos; call.text = pos .. "  ·  " .. call.text end
        call.other = L["Don't have it?"] .. " " .. (b.verdict == "BUY" and b.act and (b.none .. " " .. L["under"] .. " " .. FT.Money(b.act, "short")) or b.none)
    else
        call.kind, call.strength = notHeld, b.strength or 1
        -- (85.4) OVERPRICED says the price to get in at
        -- (Update 128) said against normal, not as a copy of a price the row already prints
        if b.verdict == "SELL" then call.text = L["Don't buy"] .. "  ·  " .. (b.where or (b.plain or ""))
            .. ((b.where and b.plain) and ("  ·  " .. b.plain) or "")
        elseif b.entry or b.verdict == "HOLD" then call.text = b.none .. "  ·  " .. (b.plain or "")
        else call.text = b.say end
        call.other = L["Have some?"] .. " " .. b.have
        if call.kind == "BUY" and (health == "pumped" or health == "stagnant") then
            -- (85.4) pushed up: OVERPRICED; hardly sells: no call (it isn't overpriced, there's just nothing to do)
            call.kind, call.strength, call.conf = health == "pumped" and "AVOID" or "WATCH", 2, "likely"
            call.text = health == "pumped" and (L["Don't buy"] .. "  ·  " .. L["the price is being pushed up and may not hold"])
                or L["Don't buy to resell: it hardly sells."]
        end
    end
    call.record = An.RecordText(b.rule)
    -- (Update 83) a rule whose calls here have mostly been wrong stays quiet: no BUY or SELL on its word
    local right, n = An.RuleRecord(b.rule)
    if n and n >= 10 and right / n < 0.45 and (call.kind == "BUY" or call.kind == "SELL") then
        call.kind, call.strength = (own and own > 0) and "OWN" or "WAIT", 1
        call.text = ((own and own > 0) and L["Keep"] or L["Not now"]) .. "  ·  " .. string.format(L["this kind of call has been wrong here more than right (%s)"], call.record or "")
        call.quiet = true
    end
    -- (Update 85.1) a holder's BUY ("add more") is guarded the same: not into a price being pushed up
    if own and own > 0 and call.kind == "BUY" and (health == "pumped" or health == "stagnant") then
        call.kind, call.strength = "OWN", 1 -- (85.5: nothing to do is no call - the position line says it)
        call.text = (call.position and (call.position .. "  ·  ") or "")
            .. (health == "pumped" and L["don't add: the price is being pushed up"] or L["don't add: it hardly sells"])
    end
    if call.kind == "BUY" or call.kind == "STOCK" then
        local qty, days, capped = An.BuySize(s)
        if qty then
            local k = BRAIN_SIZE[b.size] or 1
            qty = math.max(1, math.floor(qty / k))
            call.size, call.sizeDays, call.afford = qty, days and days / k, capped or nil
        end
    end
    call.entry = b.entry or b.act or An.Entry(s)
    call.when = An.WhenText(s)
    return call
end

function An.Call(s, own)
    local health = An.Health(s)
    local b = FT.Brain and FT.S.brain ~= false and s and s.id and FT.Brain.Call(s.id, s)
    if b and b.verdict ~= "SKIP" then return BrainCall(s, own, b, health) end
    -- (Update 85.1) a vendor's goods: no call either way (it was the rulebook's, with a pump warning on vendor water)
    if b and b.verdict == "SKIP" then return { kind = "NONE", strength = 0, text = b.say, rule = b.rule, brain = b } end
    local sell, sStr, sWhy, sDetail = An.SellSignal(s)
    local sConf, sRule = s.conf, s.rule
    local buy, bStr, bWhy, bDetail = An.BuySignal(s)
    local bConf, bRule = s.conf, s.rule
    local guard
    -- (Update 74) one call everywhere: a dump the buy rules call a buy (cheap enough, it sells, not more supply)
    -- is the buy - the lists and this page say the same; dumped but not cheap yet: wait
    if health == "pumped" then guard = L["Don't buy: the price is being pushed up and may not hold."]
    elseif health == "dumping" and buy ~= "BUY" then guard = L["Being dumped, but not cheap yet: wait for it to settle."]
    elseif health == "stagnant" then guard = L["Don't buy to resell: it hardly sells."] end
    local call = {}
    if own and own > 0 then
        call.kind, call.strength, call.text, call.detail, call.conf, call.rule = sell, sStr, sWhy, sDetail, sConf, sRule
        call.other = guard or ((buy == "BUY") and (L["Buying more"] .. ": " .. bWhy) or nil)
    elseif guard then
        call.kind, call.strength, call.text, call.conf = "AVOID", 2, guard, "likely"
    else
        call.kind, call.strength, call.text, call.detail, call.conf, call.rule = buy, bStr, bWhy, bDetail, bConf, bRule
    end
    call.record = call.rule and An.RecordText(call.rule) or nil
    -- (Update 74) a buy says how many and when
    if call.kind == "BUY" then
        local capped
        call.size, call.sizeDays, capped = An.BuySize(s)
        call.afford = capped or nil
    end
    call.entry = An.Entry(s)
    call.when = An.WhenText(s)
    return call
end

-- (Update 74, the rulebook 6) a buy's size: a share of what sells a day for a few days, and no more than a slice of
-- your gold. qty, days of sales (nil: no sales seen)
local SIZE_SHARE, SIZE_DAYS, SIZE_GOLD = 0.2, 3, 0.15
-- (Update 85) market: the market's size alone, not your gold (whether a buy is worth the trip is the market's
-- question; the gold on the character you're on only says how much of it you can take). The third return: your
-- gold is what cut it
function An.BuySize(s, market)
    local perDay = s and s.sales and s.sales.perDay
    if not (perDay and perDay > 0 and s.price and s.price > 0) then return nil end
    local qty = math.max(1, math.floor(perDay * SIZE_SHARE * SIZE_DAYS))
    -- never more than half of what's up now: past that you're buying the expensive ones
    if s.listed and s.listed > 0 then qty = math.min(qty, math.max(1, math.floor(s.listed / 2))) end
    -- (Update 76) sliding for weeks: half as many
    if s.sinking then qty = math.max(1, math.floor(qty / 2)) end
    local capped = false
    if not market then
        local gold = GetMoney and GetMoney() or 0
        if gold > 0 then
            local can = math.max(1, math.floor(gold * SIZE_GOLD / s.price))
            if can < qty then qty, capped = can, true end
        end
    end
    return qty, qty / perDay, capped
end

-- (Update 74, the rulebook 8) when: its cheapest and best weekday, when they differ enough to act on ("cheapest
-- Sundays, best Tuesdays"; nil: no clear week)
function An.WhenText(s)
    local b = s and s.behavior
    if not (b and b.cheapDay and b.bestDay and b.cheapDay ~= b.bestDay) then return nil end
    if (b.bestUp or 0) < 0.05 and -(b.cheapDown or 0) < 0.05 then return nil end
    return string.format(L["cheapest %ss, best %ss"], An.DayName(b.cheapDay), An.DayName(b.bestDay))
end

---------------------------------------------------------------------------
-- Signals: kind, strength (1-3), reason
---------------------------------------------------------------------------
-- an average of 3 days or more (fewer while the market has been watched fewer days; its first day: the fair price
-- of the hours seen)
local function Enough(s)
    if not (s and s.price and s.avg) then return false end
    return (s.avgN or 0) >= math.min(3, math.max(0, Watched(FT.S.avgDays) - 1))
end

-- what the average is of, in the reasons: "the 14-day average" (as many days as the setting while there are 3 or
-- more of them, otherwise as many as there are), or the price of the last hours
-- "+20%" (whole percents: a reason is read at a glance)
local function Pc(v) return string.format("%+d%%", math.floor(v * 100 + 0.5)) end
An.Pc = Pc
local function AboveText(s, dev) return string.format(L["Higher than usual (%s)"], Pc(dev)) end
local function BelowText(s, dev) return string.format(L["Cheaper than usual (%s)"], Pc(dev)) end

---------------------------------------------------------------------------
-- The scorecard: the engine grading its own calls. Every day it writes down what it said about the items that
-- matter (yours, your watchlist, the busiest markets) and at what price; 5-9 days later it looks at what the price
-- did and marks each call right or wrong. A rule's record (all items together) then decides how sure its calls
-- are, and a rule that keeps being wrong (under 35% over 10+ calls) is switched off until it does better. Before
-- there are graded calls, the market's own history stands in (what jumps and dips did, all items together).
---------------------------------------------------------------------------
local Allowed, RuleConf
local OPTIONAL = { stick = true, rising = true, week = true, comeback = true, nowait = true, buyback = true,
    trend = true, demand = true, endgame = true, buydump = true, panic = true, buyflip = true, buyclimb = true, buyday = true,
    buysupply = true }

local RUNUP = 4        -- days before an event: sell into its run-up
local YOUNG_DAYS = 45  -- an item's prices younger than this: a young economy

local function Score()
    FT.db.score = FT.db.score or { rules = {}, pending = {} }
    return FT.db.score
end

-- right, out of: what the rule's calls did (seeded from history until real calls come in)
function An.RuleRecord(rule)
    local sc = FT.db and FT.db.score
    local r = rule and sc and sc.rules[rule]
    if not r then return 0, 0 end
    return (r.r or 0) + (r.sr or 0), (r.n or 0) + (r.sn or 0), r.r or 0, r.n or 0
end

RuleConfFor = function(rule) return RuleConf and RuleConf(rule) end
-- a rule that keeps being wrong is left out (its branch isn't taken)
Allowed = function(rule)
    if not OPTIONAL[rule] then return true end
    local right, n = An.RuleRecord(rule)
    return not (n >= 10 and right / n < 0.35)
end

-- how sure, from the rule's own record (nil: too few calls graded)
RuleConf = function(rule)
    local right, n = An.RuleRecord(rule)
    -- (Update 77) (RuleConfFor: the brain's calls use the same record)
    if n < 10 then return nil end
    local rate = right / n
    return (rate >= 0.65 and "sure") or (rate >= 0.45 and "likely") or "guess"
end

-- "right 7 of 10" (its real calls; nil while there are fewer than 5)
function An.RecordText(rule)
    local _, _, r, n = An.RuleRecord(rule)
    if not n or n < 5 then return nil end
    return string.format(L["right %d of %d"], r, n)
end

-- was a call right? p: the price called at, later: the close 5-9 days on
local SELL_RULES = { spike = true, crack = true, fade = true, high = true, hype = true }
local HOLD_UP = { rising = true, stick = true, week = true, trend = true, demand = true }
local function Right(rule, p, later)
    local br = FT.Brain and FT.Brain.Right(rule, p, later)
    if br ~= nil then return br end
    if SELL_RULES[rule] then return later <= p end
    if rule == "trim" then return later <= p * 1.05 end
    -- sell a third, hold the rest (an endgame material, a young economy): right when holding the rest didn't lose
    if rule == "endgame" then return later >= p * 0.97 end
    if HOLD_UP[rule] then return later >= p end
    if rule == "comeback" or rule == "waitdip" then return later >= p * 1.05 end
    if rule == "nowait" then return later <= p * 1.02 end
    if rule == "buy" or rule == "buyback" or rule == "buydump" or rule == "buyflip" or rule == "buyclimb" or rule == "buyday"
        or rule == "buysupply" then return later >= p * 1.03 end -- (Update 76: buysupply is a small buy now)
    -- (Update 74) holding through a panic: right when it came back; the new price of more supply: when it didn't
    if rule == "panic" then return later >= p * 1.03 end
    if rule == "supply" then return later <= p * 1.02 end
    -- waiting was right when buying then wouldn't have paid (it didn't come back 3%)
    if rule == "buyfalls" or rule == "buyslide" or rule == "bagspace" then return later < p * 1.03 end
    return nil
end
An.Right = Right

local function Tally(rule, ok)
    local sc = Score()
    local r = sc.rules[rule] or {}
    sc.rules[rule] = r
    r.n = (r.n or 0) + 1
    if ok then r.r = (r.r or 0) + 1 end
end

local MAX_LOGGED = 400
-- once a day: today's calls written down, the calls 5+ days old graded
function An.ScoreDay()
    local key = FT.houseKey
    if not key then return end
    local sc = Score()
    local pend = sc.pending[key] or {}
    sc.pending[key] = pend
    local today = FT.Day()
    -- grade
    local graded = 0
    for k, v in pairs(pend) do
        local id, day = k:match("^(%d+):(%d+)b?$")
        id, day = tonumber(id), tonumber(day)
        local rule, p = v:match("^(%a+),(%d+)$")
        p = tonumber(p)
        if not (id and day and rule and p) then
            pend[k] = nil
        elseif today - day >= 5 then
            local later
            for _, c in ipairs(FT.Hist.Daily(id, 20) or {}) do
                if c.day >= day + 5 and c.day <= day + 9 then later = c.c; break end
            end
            if later then
                local ok = Right(rule, p, later)
                if ok ~= nil then Tally(rule, ok); graded = graded + 1 end
                pend[k] = nil
            elseif today - day > 12 then
                pend[k] = nil
            end
        end
    end
    -- write down today's (once a day)
    if sc.loggedDay and sc.loggedDay[key] == today then return graded end
    sc.loggedDay = sc.loggedDay or {}
    sc.loggedDay[key] = today
    local ids, seen = {}, {}
    local function Add(id) if id and not seen[id] and #ids < MAX_LOGGED then seen[id] = true; ids[#ids + 1] = id end end
    for _, h in ipairs((FT.Port.Rows())) do Add(h.id) end
    for id in pairs(FT.db.watch or {}) do Add(id) end
    -- the busiest markets: the most gold listed (cheap to sort; no sales lookups for 7,000 items)
    local busy = {}
    for _, r in ipairs(FT.Market.Rows() or {}) do
        if r.price and (r.qty or 0) >= 5 and not FT.Market.Junk(r) then busy[#busy + 1] = r end
    end
    table.sort(busy, function(a, b) return a.price * a.qty > b.price * b.qty end)
    for _, r in ipairs(busy) do
        if #ids >= MAX_LOGGED then break end
        Add(r.id)
    end
    -- the calls themselves, a little each frame
    FT.Job("score", #ids, function(k)
        local id = ids[k]
        local st = An.Stats(id)
        if st.price and st.price > 0 then
            An.SellSignal(st)
            if st.rule then pend[id .. ":" .. today] = st.rule .. "," .. math.floor(st.price) end
            An.BuySignal(st)
            if st.rule and st.rule:find("^buy") then pend[id .. ":" .. today .. "b"] = st.rule .. "," .. math.floor(st.price) end
        end
    end)
    return graded
end
FT.On("FT_MARKET_READY", function() FT.Debounce("scoreDay", 20, function() pcall(An.ScoreDay) end) end)

-- the market's own history as a starting record (all items' jumps and dips, from An.LearnKinds), weighed as up
-- to 10 calls: real graded calls soon outweigh it
function An.SeedScore(kinds)
    local H, Hd, Lo, Bk = 0, 0, 0, 0
    for _, k in pairs(kinds or {}) do H, Hd, Lo, Bk = H + k.highs, Hd + k.held, Lo + k.lows, Bk + k.back end
    local sc = Score()
    local function Seed(rule, rate, n)
        if n < 30 then return end
        local r = sc.rules[rule] or {}
        sc.rules[rule] = r
        r.sn, r.sr = 10, rate * 10
    end
    if H > 0 then Seed("high", (H - Hd) / H, H) end
    if Lo > 0 then
        Seed("waitdip", Bk / Lo, Lo)
        Seed("buy", Bk / Lo, Lo)
        Seed("nowait", (Lo - Bk) / Lo, Lo)
    end
end

-- "Herb peaks Tuesday (+8%) · Potion peaks Monday (+11%)" (nil: no clear pattern yet)
function An.WeekText()
    local l = FT.db.learned and FT.db.learned[FT.houseKey or "?"]
    local week = l and l.week
    if not (week and week[1]) then return nil end
    local parts = {}
    for _, w in ipairs(week) do
        parts[#parts + 1] = string.format(L["%s peaks %s (%s)"], w.name or "?", An.DayName(w.wd), Pc(w.up))
    end
    return table.concat(parts, "  ·  ")
end

-- all graded calls together: right, out of
function An.Scorecard()
    local right, n = 0, 0
    for _, r in pairs((FT.db.score or { rules = {} }).rules) do right, n = right + (r.r or 0), n + (r.n or 0) end
    return right, n
end

-- How sure a signal is: Sure (this item's own past cases), Likely (its kind's, or a long history), Guess (little to go by)
local function Conf(s, own, kind)
    if own then return "sure" end
    if kind or (s.days or 0) >= 10 then return "likely" end
    return "guess"
end
local CONF_TEXT = { sure = "Sure", likely = "Likely", guess = "Guess" }
function An.ConfText(c) return c and L[CONF_TEXT[c]] or "" end

-- For something you have or make: sell now? Returns kind, strength (1-3), a short reason anyone gets, and the
-- numbers behind it (for a hover). How sure it is goes in s.conf.
function An.SellSignal(s, rulebook)
    -- (Update 77) the selling side from the brain too: a sell needs a reason, not only a three-week chart
    -- (Update 85.1: rulebook - the rulebook's own read, for the brain to weigh)
    local b = not rulebook and FT.Brain and FT.S.brain ~= false and s and s.id and FT.Brain.Call(s.id, s)
    if b then
        local _, held = FT.Brain.Kinds(b)
        s.rule = b.rule
        s.conf = (b.imp and ((b.imp.conf or 0) >= 0.8 and "sure" or (b.imp.conf or 0) >= 0.5 and "likely")) or "guess"
        local text = (b.verdict == "SELL") and b.say or (b.have .. "  ·  " .. (b.plain or ""))
        return held, b.strength or 1, text, (#(b.why or {}) > 0) and table.concat(b.why, "\n") or nil
    end
    s.conf, s.rule = nil, nil
    -- a buyout: worth selling a little under it now - it won't last
    if s.spike then
        s.conf, s.rule = "likely", "spike"
        return "SELL", 2, string.format(L["Someone bought out the cheap ones: sell a little under %s now, it won't last"], FT.Money(s.fair, "short")),
            string.format(L["%s over its fair price"], Pc(s.price / s.fair - 1))
    end
    if not Enough(s) then return "NODATA", 0, L["Not enough price history yet"] end
    local th = FT.S.sellAbove / 100
    local dev = s.dev or 0
    local hot = s.rsi and s.rsi >= 70
    local b = s.behavior or {}
    local learn = FT.S.holdTrends ~= false
    local sticky = learn and b.knowsHighs and b.stick >= 0.6
    local fades = learn and b.knowsHighs and b.stick <= 0.3
    local record = b.knowsHighs and An.HighRecord(b) or nil
    local ownHighs, kindHighs = (b.highs or 0) >= MIN_CASES, b.kindHighs ~= nil
    local ownLows, kindLows = (b.lows or 0) >= MIN_CASES, b.kindLows ~= nil
    -- yours to hold: you marked it (a raid or phase coming that the numbers can't see)
    if FT.db.longHold and s.id and FT.db.longHold[s.id] then
        s.conf = "sure"
        return "HOLD", 3, L["Your long hold: HODL until you unmark it"], (dev >= th) and AboveText(s, dev) or nil
    end
    -- the climb, cracking: fell since the last check, under its fair price, more listed or sellers than usual, or
    -- not selling - take the gains while they're there (before any reason to hold)
    local function Crack()
        if s.dropped then return L["it just fell"] end
        if s.falling then return L["it's under its price of the last hours"] end
        if s.flood then return L["far more listed than usual"] end
        if s.crowd then return L["more sellers than usual"] end
        if s.slow then return L["it's hardly selling"] end
        return nil
    end
    local tr = s.trend
    -- the raids ahead pull on it (Futures: the study's list and what it's made of): hold for the run-up, then sell
    -- into it. Way over even its climb: a third now.
    local dem = learn and FT.Futures and FT.Futures.DemandAhead and FT.Futures.DemandAhead(s.id)
    s.demand = dem
    if dem and (dev >= th or hot) and Allowed("demand") then
        local why = Crack()
        local into = dem.into ~= s.id and FT.ItemText(dem.into, 24) or nil
        local a, b = dem.t - RUNUP * 86400, dem.t - 86400
        local runup = date("%b", a) == date("%b", b)
            and string.format("%s %d-%d", date("%b", a), tonumber(date("%d", a)), tonumber(date("%d", b)))
            or string.format("%s %d - %s %d", date("%b", a), tonumber(date("%d", a)), date("%b", b), tonumber(date("%d", b)))
        local detail = into and string.format(L["the raids need it: %s"], into) or L["the raids need it"]
        if dem.days <= RUNUP then
            s.conf, s.rule = "likely", "high"
            return "SELL", 3, string.format(L["Raid week: sell into the demand (the raids open in %d days)"], dem.days), detail
        end
        if not why then
            if tr and tr.above and tr.above > tr.band * 2 then
                s.conf, s.rule = "likely", "trim"
                return "TRIM", 2, string.format(L["Way over even its climb: sell a third now, hold the rest for the raid run-up (%s)"], runup), detail
            end
            s.conf, s.rule = RuleConf("demand") or "likely", "demand"
            return "HOLD", 3, string.format(L["Raid demand ahead: hold, sell into the run-up (%s)"], runup), detail
        end
    end
    -- climbing along a steady line: a new high on schedule is no reason to sell; above even its climb, sell a third
    if (dev >= th or hot) and learn and tr and tr.climbing and Allowed("trend") then
        local why = Crack()
        local climb = string.format(L["%s a week for %d days"], Pc(tr.perWeek), tr.n)
        if why then
            s.conf, s.rule = Conf(s, true, false), "crack"
            return "SELL", 3, string.format(L["Was climbing, now slipping (%s): sell"], why), climb
        end
        if tr.above and tr.above > tr.band then
            s.conf, s.rule = Conf(s, true, false), "trim"
            return "TRIM", 2, string.format(L["Above even its climb (%s over its line): sell a third, keep the rest"], Pc(tr.above)), climb
        end
        s.conf, s.rule = RuleConf("trend") or Conf(s, true, false), "trend"
        return "HOLD", 3, string.format(L["On its climb (%s): where its trend says, let it ride"], climb), record
    end
    if (dev >= th or hot) and learn and ((s.rising and Allowed("rising")) or (sticky and Allowed("stick"))) then
        local up = s.rising and string.format(L["%s this month"], Pc(s.ch30 or 0)) or nil
        s.conf = Conf(s, ownHighs or s.rising, kindHighs)
        -- the climb cracking: fell since the last check, under its fair price, more listed or sellers than usual,
        -- or not selling - take the gains while they're there
        local why
        if s.dropped then why = L["it just fell"]
        elseif s.falling then why = L["it's under its price of the last hours"]
        elseif s.flood then why = L["far more listed than usual"]
        elseif s.crowd then why = L["more sellers than usual"]
        elseif s.slow then why = L["it's hardly selling"] end
        if why then
            s.rule = "crack"
            return "SELL", 3, string.format(L["Was climbing, now slipping (%s): sell"], why), up or record
        end
        -- climbing, but stretched far above its average: bank half, let the rest ride
        if dev >= th * 3 or (s.rsi and s.rsi >= 80) then
            s.rule = "trim"
            return "TRIM", 2, string.format(L["Way up (%s): sell half, keep half"], up or Pc(dev)), record
        end
        if s.rising and Allowed("rising") then
            s.rule = "rising"
            s.conf = RuleConf("rising") or s.conf
            return "HOLD", 3, string.format(L["Climbing for weeks (%s): let it ride"], up), record
        end
        s.rule = "stick"
        s.conf = RuleConf("stick") or s.conf
        return "HOLD", 3, L["Higher than usual, and jumps like this tend to stick: let it ride"], record
    end
    if dev >= th or hot then
        local strength = (dev >= th and hot) and 3 or ((dev >= th * 2) and 3 or 2)
        local detail = dev >= th and AboveText(s, dev) or string.format(L["Hype %d"], math.floor(s.rsi + 0.5))
        -- the week's rhythm: its best day is close and pays clearly more - list it then
        if learn and b.bestDay and (b.bestUp or 0) >= 0.05 and not s.dropped and not s.flood and Allowed("week") then
            local today = Weekday(FT.Day())
            local wait = (b.bestDay - today) % 7
            if wait >= 1 and wait <= 3 then
                s.conf, s.rule = RuleConf("week") or "likely", "week"
                local day = An.DayName(b.bestDay)
                return "HOLD", 2, string.format(L["Higher than usual, and %ss pay %s more: list it %s"], day, Pc(b.bestUp), day), detail
            end
        end
        if fades then
            s.conf, s.rule = RuleConf("fade") or Conf(s, ownHighs, kindHighs), "fade"
            return "SELL", 3, L["Higher than usual, and jumps like this fade fast: sell now"], detail .. "; " .. record
        end
        -- a young economy (under 45 days of prices): endgame materials keep climbing as more players reach 60 -
        -- bank a third, hold the rest; leveling materials fall as everyone levels past them - sell
        local life = learn and (s.span or 0) < YOUNG_DAYS and An.Lifecycle(s.id)
        if life == "endgame" and not s.dropped and not s.flood and Allowed("endgame") then
            s.conf, s.rule = RuleConf("endgame") or "guess", "endgame"
            return "TRIM", 2, L["Endgame material in a young economy: these climb as more players reach 60 - sell a third, hold the rest"], detail
        end
        if life == "leveling" and dev >= th then
            s.conf, s.rule = RuleConf("high") or Conf(s, false, false), "high"
            return "SELL", strength, string.format(L["Higher than usual (%s), and leveling materials fall as players level past them: sell"], Pc(dev)), nil
        end
        if dev >= th then
            s.conf, s.rule = RuleConf("high") or Conf(s, false, false), "high"
            return "SELL", strength, string.format(L["Higher than usual (%s): good time to sell"], Pc(dev)), nil
        end
        s.conf, s.rule = RuleConf("hype") or Conf(s, false, false), "hype"
        return "SELL", strength, L["Hyped up right now: good time to sell"], detail
    end
    if dev <= -th then
        -- (Update 74, the rulebook 4 and 10) cheaper for weeks with lower lows: more supply, the new price - waiting
        -- won't bring it back; a sudden dump on a market that sells: panic, not supply - hold, don't sell into it
        if s.sinking then
            s.conf, s.rule = Conf(s, false, false), "supply"
            return "FAIR", 1, L["Cheaper for weeks with lower lows: more supply now, waiting won't bring it back"], BelowText(s, dev)
        end
        if (s.dumping or s.dropped) and s.sales and (s.sales.perDay or 0) >= 3 and Allowed("panic") then
            s.conf, s.rule = Conf(s, false, false), "panic"
            return "HOLD", 2, L["A panic dump, not more supply: hold, don't sell into it"], BelowText(s, dev)
        end
        if learn and b.knowsLows and b.rebound <= 0.3 and Allowed("nowait") then
            s.conf, s.rule = RuleConf("nowait") or Conf(s, ownLows, kindLows), "nowait"
            return "FAIR", 1, L["Cheaper than usual, and dips here don't come back: no point waiting"], BelowText(s, dev) .. "; " .. An.LowRecord(b)
        end
        if learn and b.knowsLows and b.rebound >= 0.6 and Allowed("comeback") then
            s.conf, s.rule = RuleConf("comeback") or Conf(s, ownLows, kindLows), "comeback"
            return "HOLD", 3, L["Cheaper than usual, but dips like this come back: wait"], BelowText(s, dev) .. "; " .. An.LowRecord(b)
        end
        s.conf, s.rule = RuleConf("waitdip") or Conf(s, false, false), "waitdip"
        return "HOLD", 2, string.format(L["Cheaper than usual (%s): wait for it to come back"], Pc(dev)), nil
    end
    s.conf = Conf(s, false, false)
    return "FAIR", 1, L["About its usual price"]
end

-- for a material you need: buy now?
-- (Update 74) demand climbing: this week's sales a day 25%+ over the month's (the price feed's days); nil: too new
function An.Climbing(id)
    local days = id and FT.Feed and FT.Feed.SoldDays and FT.Feed.SoldDays(id)
    if not days then return nil end
    local today = math.floor(time() / 86400) -- (the robot's days are UTC days)
    local wk, mo, nw, nm = 0, 0, 0, 0
    for d, v in pairs(days) do
        if d > today - 7 then wk, nw = wk + v, nw + 1 end
        if d > today - 30 then mo, nm = mo + v, nm + 1 end
    end
    if nw >= 3 and nm >= 10 and mo > 0 then return (wk / nw) > (mo / nm) * 1.25 end
    return nil
end

local BuySignalCore
-- (Update 76) every buy is worth the trip: the suggested amount must make a gold or more back at last week's typical
-- price, after the cut (a 5c item "normally" 7c isn't a buy). Below that it's FAIR.
local MIN_GAIN = 10000
function An.BuySignal(s)
    -- (Update 77) the brain decides the buying side; a buy of a few copper's worth still isn't worth the trip
    local b = FT.Brain and FT.S.brain ~= false and s and s.id and FT.Brain.Call(s.id, s)
    if b then
        local kind = FT.Brain.Kinds(b)
        s.rule = b.rule
        s.conf = (b.imp and ((b.imp.conf or 0) >= 0.8 and "sure" or (b.imp.conf or 0) >= 0.5 and "likely")) or "guess"
        if kind == "BUY" and s.price then
            local qty = An.BuySize(s, true) or 1
            if qty * s.price < 2 * MIN_GAIN then
                s.rule = "small"
                return "FAIR", 1, L["Too small to be worth the trip"], nil
            end
        end
        local text = (kind == "EXPENSIVE") and (L["Don't buy"] .. "  ·  " .. (b.plain or ""))
            or ((b.entry or b.verdict == "HOLD") and (b.none .. "  ·  " .. (b.plain or ""))) or b.say
        return kind, b.strength or 1, text, (#(b.why or {}) > 0) and table.concat(b.why, "\n") or nil
    end
    local kind, str, why, detail = BuySignalCore(s)
    if kind == "BUY" and s.price and s.avg and s.avg > s.price then
        local qty = An.BuySize(s, true) or 1
        local gain = qty * (s.avg - s.price) * (1 - FT.Cut())
        if gain < MIN_GAIN then
            s.rule = "small"
            return "FAIR", 1, L["Cheaper than usual, but too small to be worth it: under a gold back"], nil
        end
    end
    return kind, str, why, detail
end

-- (Update 85.1) the rulebook's dip buys (Update 76: dumped under its usual, sliding for weeks, its cheapest day of
-- the week, nobody buying), for the brain to weigh: a dip is a BUY, and a reason alone buys only on one. rule,
-- reason, strength (nil: no dip buy). s is left as it was
function An.DipBuy(s)
    if not (s and s.id) then return nil end
    local conf, rule = s.conf, s.rule
    local kind, str, why = BuySignalCore(s)
    local r = s.rule
    s.conf, s.rule = conf, rule
    if kind == "BUY" then return r, why, str end
    return nil
end
-- the rulebook's selling side: "SELL"/"TRIM" and its reason when it says sell (nil: it doesn't); s left as it was
function An.RulebookSell(s)
    if not (s and s.id) then return nil end
    local conf, rule = s.conf, s.rule
    local kind, _, why = An.SellSignal(s, true)
    local r = s.rule
    s.conf, s.rule = conf, rule
    if kind == "SELL" or kind == "TRIM" then return kind, why, r end
    return nil
end

-- (Update 76) the price to get in at: 15% (your buy-below setting) under last week's typical price. Every item has
-- one, so a wait still says when to buy (nil: no typical price yet)
function An.Entry(s)
    if not (s and s.avg and s.avg > 0) then return nil end
    return math.floor(s.avg * (1 - FT.S.buyBelow / 100))
end

BuySignalCore = function(s)
    s.conf, s.rule = nil, nil
    if not Enough(s) then return "NODATA", 0, L["Not enough price history yet"] end
    local th = FT.S.buyBelow / 100
    local dev = s.dev or 0
    -- (Update 76) "nobody's buying" only counts under last week's price: quiet buying over it isn't cheap
    local cold = s.rsi and s.rsi <= 30 and dev <= -0.05
    local b = s.behavior or {}
    -- (Update 73) sales over listings: anyone can list anything at any price; a buy needs it to actually sell
    local sold = s.sales
    if (dev <= -th or cold) and not (sold and (sold.hours or 0) >= 24 and (sold.perDay or 0) >= 1) then
        s.conf, s.rule = Conf(s, false, false), "nosales"
        return "WATCH", 1, sold and (sold.hours or 0) >= 24 and L["Listed cheap, but it isn't selling: no proof it's worth more"]
            or L["Listed cheap, but no sales seen yet: wait for proof it sells"], nil
    end
    if dev <= -th or cold then
        local strength = (dev <= -th and cold) and 3 or 2
        local detail = dev <= -th and BelowText(s, dev) or string.format(L["Hype %d"], math.floor(s.rsi + 0.5))
        if FT.S.holdTrends ~= false and b.knowsLows then
            s.conf = Conf(s, (b.lows or 0) >= MIN_CASES, b.kindLows ~= nil)
            if b.rebound >= 0.6 and Allowed("buyback") then
                s.conf, s.rule = RuleConf("buyback") or s.conf, "buyback"
                return "BUY", 3, string.format(L["Cheaper than usual (%s), and dips like this come back: good buy"], Pc(dev)), An.LowRecord(b)
            end
            -- (Update 76) "dips like this kept falling: wait" went: on a young server every dip "kept falling" against
            -- its launch price, so this waited on half the market; the days it waited on were up a median 7% five
            -- days later
        end
        -- (Update 76) cheaper for weeks with lower lows: still a buy (tested: +6% a median five days on), but a
        -- smaller one - the slide can go on
        if s.sinking and dev <= -th and Allowed("buysupply") then
            s.conf, s.rule = RuleConf("buysupply") or Conf(s, false, false), "buysupply"
            return "BUY", 1, string.format(L["%s under last week, but it's been sliding for weeks: buy small"], Pc(dev)), nil
        end
        -- a week of stock listed on something that sells slowly: buying it ties up gold and bags for weeks
        local perDay = sold.perDay or 0
        local clear = (perDay > 0 and s.listed) and s.listed / perDay or nil
        if perDay < 3 and clear and clear > 7 then
            s.conf, s.rule = Conf(s, false, false), "bagspace"
            return "WATCH", 1, string.format(L["Cheap, but %s days of stock is listed and it sells slowly: it would sit in your bags"], FT.Num(math.floor(clear + 0.5))), nil
        end
        -- dumped or still sliding, on an item that really sells: someone wanted out fast - that's the buy (in pieces)
        if dev <= -th and ((s.ch7 or 0) <= -0.10 or s.dumping) and perDay >= 3 and Allowed("buydump") then
            s.conf, s.rule = RuleConf("buydump") or Conf(s, false, false), "buydump"
            return "BUY", 2, string.format(L["Dumped %s under its usual and it sells %s a day: buy in pieces, it comes back"], Pc(dev), FT.Num(math.floor(perDay + 0.5))), nil
        end
        -- (Update 76: "still falling this week: wait" went too - the test says those days bounce)
        -- (Update 74) the dips kept sliding, but cheap lots of it resold before (above): that's the buy
        local fok, fn = An.FlipRecord(b)
        if b.knowsLows and b.rebound <= 0.3 and dev <= -th and fok and fn > 0 and fok / fn >= 0.5 then
            local ok, n = fok, fn
            s.conf, s.rule = RuleConf("buyflip") or Conf(s, false, false), "buyflip"
            return "BUY", 2, string.format(L["Cheaper than usual (%s), and cheap ones of it resold before (%d of %d): buy"], Pc(dev), ok or 0, n or 0), nil
        end
        s.conf, s.rule = RuleConf("buy") or Conf(s, false, false), "buy"
        if dev <= -th then
            return "BUY", strength, string.format(L["Cheaper than usual (%s): good time to buy"], Pc(dev)), nil
        end
        return "BUY", strength, L["Nobody's buying right now: cheap"], detail
    end
    if dev >= th then
        s.conf = Conf(s, false, false)
        return "EXPENSIVE", 2, string.format(L["Pricier than usual (%s): wait"], Pc(dev)), nil
    end
    -- (Update 74, the rulebook 8) under its usual on a market that sells: demand climbing ahead of the price, or
    -- its cheapest day of the week - small dips where the timing is the edge
    local fast = sold and (sold.hours or 0) >= 24 and (sold.perDay or 0) >= 3
    if fast and not s.sinking then
        if dev <= -0.05 and An.Climbing(s.id) and Allowed("buyclimb") then
            s.conf, s.rule = RuleConf("buyclimb") or Conf(s, false, false), "buyclimb"
            return "BUY", 1, string.format(L["Demand is climbing and the price hasn't yet (%s): buy before it does"], Pc(dev)), nil
        end
        if dev <= -0.03 and b.cheapDay and b.cheapDay == Weekday(FT.Day()) and -(b.cheapDown or 0) >= 0.05 and Allowed("buyday") then
            s.conf, s.rule = RuleConf("buyday") or Conf(s, false, false), "buyday"
            return "BUY", 1, string.format(L["Today is its cheapest day of the week (%s): buy, it sells higher later"], Pc(dev)), nil
        end
    end
    s.conf = Conf(s, false, false)
    return "FAIR", 1, L["About its usual price"]
end

-- trend over a week
function An.Trend(s)
    if not s or not s.ch7 then return "flat" end
    if s.ch7 >= 0.05 then return "up" end
    if s.ch7 <= -0.05 then return "down" end
    return "flat"
end

-- The six verdicts (v0.42): every signal, move and card says one of BUY, SELL, HOLD, WAIT, CRAFT, FARM, with one
-- colour each everywhere; the reason goes on the line under it. With Settings > Meme mode on, the old words
-- (CASH OUT, HODL, APE IN...) come back.
local VERDICT = {
    SELL = "SELL", TRIM = "SELL", VENDOR = "SELL",
    BUY = "BUY", RESELL = "BUY", HOUSES = "BUY",
    HOLD = "HOLD", FAIR = "HOLD",
    PASS = "PASS", -- (Update 73) not worth buying (said only of what you don't hold)
    -- (85.4) pricier than it should be, pushed up, a loss: OVERPRICED (PASS), a call of its own
    WATCH = "WAIT", EXPENSIVE = "PASS", RISKY = "WAIT", AVOID = "PASS", LOSS = "PASS", UNDERCUT = "WAIT", WAIT = "WAIT",
    CRAFT = "CRAFT", DE = "CRAFT", RAIDCRAFT = "CRAFT",
    FARM = "FARM",
    STOCK = "STOCK", -- (Update 85.5) worth building a position in: pick it up under a price
    GATHER = "GATHER", -- (Update 85.5) yours to gather (FT.Farm.Way)
    OWN = "WAIT", -- (Update 85.5) yours, nothing to do: no word (the position shows instead)
    NONE = "NONE", -- (Update 85) no word: not something for the auction house
    MAIL = "MAIL", -- (Update 85) on a leveling alt: your main crafts with it
    -- the Eye's moves and the cards' labels
    SLIDING = "SELL", FLIP = "BUY",
    ["SELL NOW"] = "SELL", ["DROPPING"] = "SELL", ["VENDOR IT"] = "SELL", ["CASH OUT"] = "SELL", ["SELL HALF"] = "SELL",
    ["BUY WINDOW"] = "BUY", ["BUY DIP"] = "BUY", ["BUY THE DIP"] = "BUY", ["BUY NOW"] = "BUY", ["FLIP IT"] = "BUY", ["AH TO AH"] = "BUY", ["APE IN"] = "BUY",
    ["CRAFT IT"] = "CRAFT", ["CRAFT FOR RAID"] = "CRAFT", ["CRAFT + DE"] = "CRAFT", ["DE IT"] = "CRAFT",
    ["GATHER"] = "FARM", ["FARM IT"] = "FARM", ["FILL IT"] = "FARM",
    ["HOLD FOR RAID"] = "HOLD", ["HODL"] = "HOLD", ["DIAMOND HANDS"] = "HOLD",
    ["SELL DOWN"] = "SELL", ["KEEP"] = "HOLD",
}
FT.VERDICTS = { "BUY", "SELL", "HOLD", "WAIT", "CRAFT", "FARM", "PASS" }
FT.VERDICT_COLOR = { MAIL = "orange", BUY = "blue", SELL = "up", HOLD = "accent", WAIT = "dim", CRAFT = "purple", FARM = "orange", PASS = "down", NODATA = "dim",
    STOCK = "teal", GATHER = "orange" }

-- (Update 73) a signal, said to you: about investing when you don't hold it (BUY, WAIT, PASS), about selling when
-- you do (SELL, HOLD). HOLD on something you don't have means "not yet": WAIT; SELL on it means it's high: PASS;
-- too dear, risky or a loss: PASS. id: the item (nil: as it is)
local NOT_HELD = { EXPENSIVE = "PASS", AVOID = "PASS", LOSS = "PASS", RISKY = "WAIT" }
function FT.Held(id)
    return id and FT.Port and FT.Port.Count and (FT.Port.Count(id) or 0) > 0 or false
end
function FT.ForYou(kind, id)
    if not (kind and id) or FT.Held(id) then return kind end
    if NOT_HELD[kind] then return NOT_HELD[kind] end
    local v = VERDICT[kind]
    if v == "HOLD" then return "WAIT" end
    if v == "SELL" then return "PASS" end
    return kind
end

-- (Update 74) THE call for an item, said to you: the same everywhere (item page, tooltip, search, lists' badges).
-- { kind (BUY/SELL/HOLD/WAIT/PASS...), text, size, when, ... }, and the stats it came from
function FT.Call(id)
    if not id then return nil end
    local s = An.Stats(id)
    local own = FT.Port and FT.Port.Count and FT.Port.Count(id) or 0
    local c = An.Call(s, own)
    c.kind = FT.ForYou(c.kind, id)
    -- (Update 84) the auction house is the wrong place for it: no word
    if FT.Tradeable and not FT.Tradeable(id) then c.kind, c.strength, c.size = "NONE", 0, nil end
    -- (Update 85.5, Jay) the cheapest way for you to get it: overpriced, or worth stocking, and you can gather it,
    -- farm it or craft it for less - that's the call. (A buy at a good price stays a buy, unless you craft it cheaper)
    local v = FT.Verdict(c.kind)
    if (v == "PASS" or v == "STOCK" or v == "BUY") and FT.Farm and FT.Farm.Way then
        local w = FT.Farm.Way(id)
        if w and (v ~= "BUY" or w.kind == "CRAFT") then
            c.was, c.via = c.kind, w
            c.kind, c.strength = w.kind, 2
            c.text = w.text .. ((c.text and c.text ~= "") and ("  ·  " .. c.text) or "")
        end
    end
    return c, s
end

-- a signal kind or a card's label -> one of the six (nil: none, e.g. no data)
function FT.Verdict(kind)
    if not kind then return nil end
    return VERDICT[kind] or VERDICT[(tostring(kind)):upper()]
end

-- the colour of a kind's verdict
FT.SIGNAL_COLORS = setmetatable({}, { __index = function(t, kind)
    if kind == nil then return "muted" end
    local v = FT.Verdict(kind)
    local c = v and FT.VERDICT_COLOR[v] or (kind == "NODATA" and "dim") or "muted"
    rawset(t, kind, c) -- once per kind: every row of every list asks
    return c
end })

-- the word a badge shows: the six, or with meme mode on the old ones
local MEME = { SELL = "CASH OUT", TRIM = "SELL HALF", BUY = "BUY DIP", HOLD = "HODL", RESELL = "FLIP IT", WATCH = "WAIT",
    EXPENSIVE = "OVERPRICED", AVOID = "STAY AWAY", LOSS = "LOSES GOLD", FAIR = "NORMAL", VENDOR = "TO VENDOR" }
function FT.SignalText(kind)
    if kind == "NODATA" then return L["NO DATA"] end
    if FT.S and FT.S.meme and MEME[kind] then return L[MEME[kind]] end
    if FT.S and FT.S.meme and VERDICT[kind] == nil and type(kind) == "string" then return kind end
    local v = FT.Verdict(kind) or kind
    return FT.VerbWord(v)
end

-- (Update 83) four verbs, the same for everyone: BUY, SELL, CRAFT, KEEP. Holding is KEEP.
-- (Update 85, Jay) and WAIT for "not yet" (the old WAIT and NOT NOW): a row on a list always says something. WAIT
-- is quiet - grey words, no chip - so the four that want doing still stand out. NONE: no word (the auction house is
-- the wrong place for it)
-- (Update 85.1, Jay) a tag is something to do: BUY, SELL, CRAFT, GATHER, MAIL.
-- (Update 85.4, Jay: "there should be no item that doesn't have a call") every row on a list gets one: BUY, SELL,
-- HOLD (what you own: the line says the price to sell at), OVERPRICED (the line says the price to buy under), CRAFT,
-- GATHER, MAIL. What's at its usual price with nothing behind it isn't a call - it comes off the lists (FT.TagOrder)
function FT.VerbWord(v)
    if v == "HOLD" then return L["HOLD"] end
    if v == "PASS" then return L["OVERPRICED"] end
    if v == "WAIT" then return "" end
    if v == "NONE" then return "" end
    return L[v]
end

-- (Update 85, Jay) every list in the same order, so the eye finds the doing first: BUY, SELL, CRAFT, HOLD, then
-- OVERPRICED; (85.4) what has no call (WAIT) comes off the list
local TAG_RANK = { BUY = 1, SELL = 2, STOCK = 3, CRAFT = 3, FARM = 3, GATHER = 3, MAIL = 3, HOLD = 4, PASS = 5, WAIT = 9 }
-- the verdict a badge shows for a row (as UI.Badge works it out: said to you, a card's label by what it means)
function FT.TagOf(kind, label, id)
    if id then
        local was = kind
        kind = FT.ForYou(kind, id)
        if kind ~= was or (label and FT.ForYou(label, id) ~= label) then label = nil end
    end
    local v = label and FT.Verdict(label) or FT.Verdict(kind)
    if not v then return kind == "NODATA" and "NODATA" or (kind == "NONE" and "NONE") or "WAIT" end
    return v
end
function FT.TagRank(kind, label, id)
    return TAG_RANK[FT.TagOf(kind, label, id)] or 6
end

-- (Update 85) a list's rows in tag order (each tag keeps the list's own order inside it). (85.4, Jay) no "Not yet"
-- section: a row with no call (WAIT, no data) is left off - every row on a list says what to do.
-- get(row) -> kind, label, id (default: row.signal, row.label, row.id)
FT.WAIT_MAX = 0
function FT.TagOrder(rows, get, waitMax)
    get = get or function(x) return x.signal, x.label, x.id end
    local keyed = {}
    for i, x in ipairs(rows or {}) do
        if not x.divider then
            local k, lb, id = get(x)
            keyed[#keyed + 1] = { x = x, r = FT.TagRank(k, lb, id), i = i }
        end
    end
    table.sort(keyed, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.i < b.i end)
    local out = {}
    for _, e in ipairs(keyed) do
        if e.r <= 5 then out[#out + 1] = e.x end
    end
    return out
end

-- (Update 128, calls that follow the price) a list that changes while it's open re-sorts at most once a minute; in
-- between its rows hold their places, except a row whose call changed (it goes where its new call puts it) and new
-- rows (after the ones held). key: the list's own name; rows already sorted the way the list wants them.
local steady = {}
FT.STEADY_EVERY = 60
function FT.Steady(key, rows, get)
    get = get or function(x) return x.id, x.signal end
    local now = GetTime()
    local s = steady[key]
    local fresh = not s or now - s.at >= FT.STEADY_EVERY
    local pos, sig = {}, {}
    if not fresh then
        local keyed = {}
        for i, x in ipairs(rows) do
            local id, call = get(x)
            local p = s.pos[id]
            if p == nil or s.sig[id] ~= call then p = i - 0.5 end -- (moved by its new call, or new: its sorted place)
            keyed[#keyed + 1] = { x = x, p = p, i = i }
        end
        table.sort(keyed, function(a, b) if a.p ~= b.p then return a.p < b.p end return a.i < b.i end)
        for i, e in ipairs(keyed) do rows[i] = e.x end
    end
    for i, x in ipairs(rows) do
        local id, call = get(x)
        if id ~= nil then pos[id], sig[id] = i, call end
    end
    steady[key] = { at = fresh and now or s.at, pos = pos, sig = sig }
    return rows
end

-- how many rows of a list show BUY (the "N to buy now" counts)
function FT.BuyCount(rows, get)
    get = get or function(x) return x.signal, x.label, x.id end
    local n = 0
    for _, x in ipairs(rows or {}) do
        if not x.divider then
            local k, lb, id = get(x)
            if FT.TagOf(k, lb, id) == "BUY" then n = n + 1 end
        end
    end
    return n
end

-- a card's own label ("SELL NOW", "HOLD FOR RAID"): the verdict it means, or itself with meme mode on
function FT.VerdictLabel(label)
    if FT.S and FT.S.meme then return label end
    local v = FT.Verdict(label)
    return v and FT.VerbWord(v) or label
end
