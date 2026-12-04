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
local record -- forward

-- The Outlook of an item: { lean = "up"/"down"/"flat", move (the likely week, a fraction), low, high (its range),
-- conf ("likely"/"guess"), why (short reasons, the strongest first), until (an event's name when it's about one) }
function O.For(id)
    if not id or FT.LITE then return nil end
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
    local lean = move >= LEAN and "up" or move <= -LEAN and "down" or "flat"
    -- its record: a lean that keeps being wrong says "guess"; one right 65%+ over 20+ calls may say "likely"
    local r, n = record(lean)
    if n >= 20 then conf = (r / n >= 0.65) and "likely" or (r / n < 0.5) and "guess" or conf end
    c = { at = GetTime(), id = id, lean = lean, move = move, low = math.min(low, move), high = math.max(high, move),
        conf = conf, why = why, until_ = until_, tide = t, mv = mv, price = price, hold = hold }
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
    C_Timer.After(30, function() O.Grade() end)
end)
