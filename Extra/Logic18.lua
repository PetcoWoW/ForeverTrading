-- Wolf: rare finds, the market index and the Desk's scoreboard (Update 86, ideas from studying Goonberg Terminal's
-- code - Wolf's own versions, on Wolf's 30 days of price feed).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- Rare finds: an item that's seldom listed, worth something, and up now well under its usual price AND under the
-- cheapest it normally goes for. Usual: the median of its daily lows over the feed's days; its typical low: lower
-- than 90% of its days. Seldom: listed on half the days or fewer, or 3 or fewer up at a time. Worth 5g+, its usual
-- backed by 3 days or more, and sold at least once this month (a price nobody pays isn't a usual).
---------------------------------------------------------------------------
local R = {}
FT.Rare = R
R.UNDER, R.MIN_WORTH, R.MIN_DAYS = 0.80, 50000, 3

local list, listFor, job
local function Judge(r, watched)
    if not (r and r.price and r.price > 0 and not r.gone) then return nil end
    local daily = FT.Feed and FT.Feed.Daily and FT.Feed.Daily(r.id)
    if not daily then return nil end
    local lows = {}
    for _, d in pairs(daily) do lows[#lows + 1] = d.low end
    if #lows < R.MIN_DAYS then return nil end
    table.sort(lows)
    local usual = lows[math.ceil(#lows / 2)]
    local typical = lows[math.max(1, math.ceil(#lows * 0.1))]
    if not usual or usual < R.MIN_WORTH then return nil end
    local seldom = (watched > 0 and #lows / watched <= 0.5) or ((r.qty or 99) <= 3)
    if not seldom then return nil end
    if not (r.price <= usual * R.UNDER and r.price < typical) then return nil end
    local rate = FT.Feed.Rate and FT.Feed.Rate(r.id)
    local month = FT.Feed.Month and FT.Feed.Month(r.id)
    if not ((rate and (rate.sold or 0) > 0) or month) then return nil end
    local profit = usual * (1 - FT.Cut()) - r.price
    if profit <= 0 then return nil end
    return { id = r.id, price = r.price, usual = usual, typical = typical, days = #lows, profit = profit,
        under = 1 - r.price / usual }
end

-- the list, the most gold first ({} while it's worked out, a few hundred items a frame)
function R.List()
    local rows = FT.Market and FT.Market.Rows and FT.Market.Rows()
    if not rows then return {} end
    if list and listFor == rows then return list end
    if job then return list or {} end
    local watched = FT.Feed and FT.Feed.Days and #(FT.Feed.Days() or {}) or 0
    local out = {}
    job = FT.Job("rare", #rows, function(k)
        local x = Judge(rows[k], watched)
        if x then out[#out + 1] = x end
    end, function()
        table.sort(out, function(a, b) return a.profit > b.profit end)
        list, listFor, job = out, rows, nil
        FT.Fire("FT_RARE_READY")
    end, 2)
    return list or {}
end
FT.On("FT_MARKET_READY", function() listFor = nil end)

---------------------------------------------------------------------------
-- The market index: one number for the whole market, from 100 on the feed's first day. Each day moves it by the
-- weighted geometric average of the 25 busiest trade goods' moves (no gear; 20+ listed and 20+ sold a week; weight:
-- gold traded), each move held to -20%/+25% so one odd listing can't drag it. Geometric: +25% then -20% is back
-- where it was, and so is the index.
---------------------------------------------------------------------------
local I = {}
FT.MarketIndex = I
I.SIZE, I.MIN = 25, 20
local series, seriesFor

function I.Series()
    local rows = FT.Market and FT.Market.Rows and FT.Market.Rows()
    if not rows or not (FT.Feed and FT.Feed.Daily) then return nil end
    if series and seriesFor == rows then return series end
    local cands = {}
    for _, r in ipairs(rows) do
        if r.cls == 7 and r.price and (r.qty or 0) >= I.MIN then
            local rate = FT.Feed.Rate(r.id)
            local sold = rate and (rate.perDay or 0) * 7 or 0
            if sold >= I.MIN then cands[#cands + 1] = { id = r.id, w = r.price * sold } end
        end
    end
    table.sort(cands, function(a, b) return a.w > b.w end)
    local items = {}
    for i = 1, math.min(I.SIZE, #cands) do
        local daily = FT.Feed.Daily(cands[i].id)
        if daily then items[#items + 1] = { w = cands[i].w, daily = daily } end
    end
    if #items < 5 then series, seriesFor = nil, rows return nil end
    local first, last
    for _, it in ipairs(items) do
        for d in pairs(it.daily) do
            first = (not first or d < first) and d or first
            last = (not last or d > last) and d or last
        end
    end
    local out, level = {}, 100
    out[#out + 1] = { day = first, level = level }
    for d = first + 1, last do
        local sw, sr = 0, 0
        for _, it in ipairs(items) do
            local a, b = it.daily[d - 1], it.daily[d]
            if a and b and a.low > 0 and b.low > 0 then
                sw = sw + it.w
                sr = sr + it.w * math.log(math.max(0.8, math.min(1.25, b.low / a.low)))
            end
        end
        if sw > 0 then level = level * math.exp(sr / sw) end
        out[#out + 1] = { day = d, level = level }
    end
    series, seriesFor = { points = out, items = #items }, rows
    return series
end

-- today's level, its move since yesterday and over 7 days, and what it means for you
function I.Now()
    local s = I.Series()
    if not s or #s.points < 2 then return nil end
    local p = s.points
    local now, prev = p[#p].level, p[#p - 1].level
    local week = p[math.max(1, #p - 7)].level
    local ch1, ch7 = now / prev - 1, now / week - 1
    local mood = ch1 >= 0.02 and "sell" or (ch1 <= -0.02 and "buy" or "steady")
    return { level = now, ch1 = ch1, ch7 = ch7, items = s.items, mood = mood }
end

-- "+1.4% today  ·  -5.0% this week  ·  a selling day" (86.1, Jay: "not sure what 55.7 means" - the level stays
-- in the hover; the moves say it)
function I.Text()
    local x = I.Now()
    if not x then return nil end
    local mood = x.mood == "sell" and FT.C("up", L["a selling day"]) or (x.mood == "buy" and FT.C("down", L["a buying day"]) or FT.C("muted", L["a steady day"]))
    return string.format(L["%s today  ·  %s this week  ·  %s"], FT.C(x.ch1 >= 0 and "up" or "down", FT.Pct(x.ch1)),
        FT.C(x.ch7 >= 0 and "up" or "down", FT.Pct(x.ch7)), mood), x
end

-- what the line is, for its hover
function I.Tip(owner)
    local x = I.Now()
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["The market"], 1, 0.82, 0)
    GameTooltip:AddLine(L["How the 25 busiest trade goods moved (herbs, ore, cloth...), weighted by the gold that trades in them: the market as a whole, in one number."], 0.85, 0.87, 0.9, true)
    GameTooltip:AddLine(L["A selling day: prices are up, good for selling what you hold. A buying day: they're down, good for stocking up."], 0.85, 0.87, 0.9, true)
    if x then
        GameTooltip:AddLine(string.format(L["Index %s (100 = their prices on the first day of the price feed)."], string.format("%.1f", x.level)), 0.6, 0.64, 0.7, true)
    end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- The Desk's scoreboard: what it told you, and what came of it. Each step with an item is remembered when the Desk
-- shows it (a day per item at most); the trade journal says what you did: sold an advised item (at the price it
-- said or better: worked), bought an advised pick (worth more now than you paid: worked). Kept 30 days, on your
-- machine only.
---------------------------------------------------------------------------
local S = {}
FT.DeskScore = S
local KEEP = 30 * 86400

local function Log()
    FT.db.deskLog = FT.db.deskLog or {}
    return FT.db.deskLog
end

function S.Note(plan)
    if not (plan and plan.steps) then return end
    local log, now = Log(), time()
    for _, st in ipairs(plan.steps) do
        local side = (st.kind == "SELL") and "S" or ((st.kind == "BUY" or st.kind == "RARE" or st.kind == "FLIP" or st.kind == "WATCH") and "B") or nil
        for _, id in ipairs(side and (st.ids or { st.id }) or {}) do
            local key = side .. id
            local was = log[key]
            if not was or now - was.t > 86400 then
                local price = FT.Price(id)
                if price then log[key] = { t = now, id = id, side = side, price = price } end
            end
        end
    end
    for k, e in pairs(log) do if now - e.t > KEEP then log[k] = nil end end
end

-- { followed, worked, gold } over `days`
function S.Score(days)
    local since = time() - (days or 7) * 86400
    local log = Log()
    local followed, worked, gold = 0, 0, 0
    local done = {}
    for _, e in ipairs(FT.Journal and FT.Journal.Events() or {}) do
        local a = e.id and e.t >= since and log[(e.k == "S" and "S" or "B") .. e.id]
        if a and e.k == a.side and e.t >= a.t and e.t - a.t <= 2 * 86400 and not done[e.k .. e.id .. e.t] then
            done[e.k .. e.id .. e.t] = true
            followed = followed + 1
            local each = (e.v or 0) / math.max(e.q or 1, 1)
            if e.k == "S" then
                gold = gold + (e.v or 0)
                if each >= a.price * 0.95 then worked = worked + 1 end
            else
                local now = FT.Price(e.id)
                if now and now * (1 - FT.Cut()) > each then
                    worked = worked + 1
                    gold = gold + (now * (1 - FT.Cut()) - each) * (e.q or 1)
                end
            end
        end
    end
    return { followed = followed, worked = worked, gold = gold }
end

function S.Text(days)
    local s = S.Score(days or 7)
    if s.followed == 0 then return L["Wolf's record starts when you follow a call: sell or buy what the Desk says, and it keeps score here."] end
    return string.format(L["Wolf's calls, last 7 days: you followed %d, %d worked, %s made or gained."], s.followed, s.worked,
        FT.Money(math.floor(s.gold), "short"))
end
