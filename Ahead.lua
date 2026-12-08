local _, FT = ...
local L = FT.L

-- Coming up (v0.50): a calendar of gold chances and next week's calls, each with how sure Wolf is.
--   Events: Forever's own calendar (Wolf Data's Sources.lua: the Darkmoon Faire, battleground holiday weeks, Winter Veil
--   and the other holidays) and the raids (Data/Futures.lua).
--   Calls: where an item's price should be in a week. One plain rule - a price far off its two-week average comes
--   back part way, a week's trend carries on a little - and an event ahead adds its pull. The rule is checked
--   against every week of the item's own last 30 days: how sure Wolf is = how often it was right there (pulled
--   toward a coin flip when there are few weeks). Calls under 40% sure aren't shown.
local A = {}
FT.Ahead = A

local DAY = 86400
local HIDE_UNDER = 40

---------------------------------------------------------------------------
-- The calendar
---------------------------------------------------------------------------
local SHORT = { faire = "Faire", bg = "BG week", veil = "Winter Veil", lunar = "Lunar", love = "Love", noble = "Noblegarden",
    midsummer = "Midsummer", hallow = "Hallow's End", harvest = "Harvest", children = "Children's Week", raid = "Raids" }

-- events that touch the next `days` days: { t, ends, kind, name, where, short }, soonest first; the raids' opening
-- (Raid prep's study) is one of them. (Update 83: Intel feeds the brain only, never the calendar)
function A.Events(days, now)
    now = now or time()
    local upto = now + (days or 7) * DAY
    local out = {}
    for _, e in ipairs(FT.SRC_EVENTS or {}) do
        local t, hours, kind, name, where = e[1], e[2], e[3], e[4], e[5]
        local ends = t + hours * 3600
        if ends > now and t < upto then
            local short = SHORT[kind] or name
            if kind == "bg" then short = (name:match(": (.+)$") or name):gsub("Darkspear Islands", "Darkspear"):gsub("Arathi Basin", "AB"):gsub("Warsong Gulch", "WSG") .. " week" end
            out[#out + 1] = { t = t, ends = ends, kind = kind, name = name, where = where ~= "" and where or nil, short = short }
        end
    end
    local ev -- (85.1 fix: "a and b()" kept only b's first value: the raids' opening never reached here)
    if FT.Futures and FT.Futures.Days then ev = select(2, FT.Futures.Days()) end
    if ev and ev.t and ev.t < upto and ev.t + DAY > now then
        out[#out + 1] = { t = ev.t, ends = ev.t + DAY, kind = "raid", name = ev.name or L["The raids open"], short = L["Raids"] }
    end
    table.sort(out, function(a, b) return a.t < b.t end)
    return out
end

-- Forever's content phases (v0.50, partial): what's known of them. Only the raids' opening has a date so far;
-- the later phases come in when Forever posts them (a line here, and the calendar shows them).
A.PHASES = {
    { name = "The raids open", t = nil, from = "radar" },
    { name = "The next phase", t = nil, note = "No date yet: Wolf adds it when Forever posts one." },
}
function A.Phases()
    local out = {}
    local ev -- (85.1 fix: "a and b()" kept only b's first value: the raids' opening never reached here)
    if FT.Futures and FT.Futures.Days then ev = select(2, FT.Futures.Days()) end
    for _, ph in ipairs(A.PHASES) do
        local t = ph.t
        if ph.from == "radar" then t = ev and ev.t end
        out[#out + 1] = { name = L[ph.name], t = t, note = ph.note and L[ph.note] or nil }
    end
    return out
end

-- the items an event pulls on: the Faire's turn-ins, the PvP kit in a battleground's holiday week, the raids' list
function A.EventItems(kind)
    -- (95.15) the season book's (Data/Extra4.lua): Winter Veil and the other holidays
    local book = FT.Season and FT.Season.Items(kind)
    if book then return book end
    if kind == "faire" then return FT.SRC_LIST_FAIRE or {} end
    if kind == "bg" then return FT.SRC_LIST_PVP or {} end
    if kind == "raid" then
        local out = {}
        for _, x in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do out[#out + 1] = x.id end
        return out
    end
    return {}
end

-- the PvP tag (v0.50): what battlegrounds burn through (the PvP study: the Classic PvP kit, stun bombs, their
-- materials) - sells most in a battleground's holiday week
local pvpSet
function FT.PvPTag(id)
    if not pvpSet then
        pvpSet = {}
        for _, x in ipairs(FT.SRC_LIST_PVP or {}) do pvpSet[x] = "kit" end
        for _, x in ipairs(FT.SRC_LIST_PVPMATS or {}) do pvpSet[x] = pvpSet[x] or "mat" end
    end
    local k = id and pvpSet[id]
    if not k then return nil end
    local bg
    for _, e in ipairs(A.Events(10)) do if e.kind == "bg" then bg = e; break end end
    local when = bg and (bg.t <= time() and string.format(L["%s now"], bg.short) or string.format(L["next: %s, %s"], bg.short, date("%b %d", bg.t))) or nil
    return (k == "kit" and L["PvP: battlegrounds burn through it"] or L["PvP: goes into the battleground kit"])
        .. (when and ("  ·  " .. when) or "")
end

local pullOf -- item -> { kind, ev } of the soonest event pulling on it in the next 10 days
local function Pulls()
    if pullOf then return pullOf end
    pullOf = {}
    for _, ev in ipairs(A.Events(10)) do
        for _, id in ipairs(A.EventItems(ev.kind)) do
            if not pullOf[id] then pullOf[id] = ev end
        end
    end
    return pullOf
end

---------------------------------------------------------------------------
-- The calls
---------------------------------------------------------------------------
local PULL = { faire = 0.06, bg = 0.04, raid = 0.08 } -- what an event ahead adds (a week before it)
-- (95.15) a holiday of the season book: its pull once its graded record says so (0 before: the call says why, the
-- numbers don't move), and the why - with "untested" until then
local function PullOf(kind)
    if PULL[kind] then return PULL[kind] end
    local p = FT.Season and FT.Season.Pull(kind) or 0
    return p > 0 and p or nil
end
local function SeasonWhy(ev, id)
    local why = FT.Season and FT.Season.Why(ev.kind, id)
    if not why then return nil end
    local line = string.format("%s %s: %s", ev.short or ev.name, date("%b %d", ev.t), why)
    if not FT.Season.Live() then line = line .. FT.C("dim", " (" .. L["untested"] .. ")") end
    return line
end
A.SeasonWhy = SeasonWhy

local function Rule(c, k)
    -- the rule at day k of closes c: back part way to the two-week average, plus a little of the week's trend
    local from = math.max(1, k - 13)
    local sum, n = 0, 0
    for i = from, k do sum, n = sum + c[i], n + 1 end
    local avg = sum / n
    local dev = c[k] / avg - 1
    local trend = k > 7 and (c[k] / c[k - 7] - 1) or 0
    return -0.5 * dev + 0.25 * trend
end

-- { move = expected change in a week (0.08: +8%), sure = 0-100, hits, weeks, why } or nil (too little data)
-- (v0.51) a call is worked out once and kept half an hour (its daily closes hardly move within one): rows that
-- draw it again and again (Raids, PvP, Today, Farm it) cost nothing
local calls, callsAt = {}, 0
local CALL_KEEP = 1800
local NONE = {}
function A.Call(id)
    if time() - callsAt > CALL_KEEP then calls, callsAt = {}, time() end
    local c = calls[id]
    if c == nil then
        c = A.CallNow(id) or NONE
        calls[id] = c
    end
    return c ~= NONE and c or nil
end

-- (95.9) with Settings > Outlook: floor, craft cost, supply, chart on (outlookAnchors), a call is the Outlook's: its
-- lean over the week with the measured signals, how sure from its own graded record (a coin flip's 50 until 20 of its
-- calls are graded), and the calendar's pull (the raids are in the Outlook already). Off, or no Outlook (Wolf Beta):
-- the rule below
local function FromOutlook(id)
    if FT.LITE or not (FT.S and FT.S.outlookAnchors ~= false) then return nil end
    local O = FT.Outlook
    local o = O and O.For and O.For(id)
    if not o then return nil end
    local r, n = O.Record(o.lean)
    local sure = n >= 20 and math.floor(r / n * 100 + 0.5) or (o.conf == "likely" and 55 or 45)
    local move, why = o.move, o.why and o.why[1]
    local ev = Pulls()[id]
    local seasonWhy = ev and SeasonWhy(ev, id)
    if ev and ev.kind ~= "raid" and PullOf(ev.kind) then
        move = move + PullOf(ev.kind)
        why = seasonWhy or ev.kind == "faire" and string.format(L["Darkmoon Faire %s: a turn-in"], date("%b %d", ev.t))
            or string.format(L["%s: more battlegrounds"], ev.name)
        sure = math.min(95, sure + 10)
    elseif seasonWhy then
        why = seasonWhy
    end
    return { move = move, sure = sure, why = why, event = ev, outlook = o, graded = n >= 20 and n or nil, right = n >= 20 and r or nil }
end

function A.CallNow(id)
    local fromO = FromOutlook(id)
    if fromO then return fromO end
    local daily = FT.Hist and FT.Hist.Daily and FT.Hist.Daily(id, 30)
    if not daily or #daily < 10 then return nil end
    local c = {}
    for _, d in ipairs(daily) do if d.c and d.c > 0 then c[#c + 1] = d.c end end
    if #c < 10 then return nil end
    -- the rule against every past week of this item
    local hits, weeks = 0, 0
    for k = 8, #c - 7 do
        local p = Rule(c, k)
        local a = c[k + 7] / c[k] - 1
        local right
        if math.abs(p) < 0.03 then right = math.abs(a) < 0.07 else right = (p > 0) == (a > 0) end
        weeks = weeks + 1
        if right then hits = hits + 1 end
    end
    local move = Rule(c, #c)
    local why
    local ev = Pulls()[id]
    local seasonWhy = ev and SeasonWhy(ev, id)
    if ev and PullOf(ev.kind) then
        move = move + PullOf(ev.kind)
        why = seasonWhy or ev.kind == "raid" and string.format(L["the raids open %s"], date("%b %d", ev.t))
            or ev.kind == "faire" and string.format(L["Darkmoon Faire %s: a turn-in"], date("%b %d", ev.t))
            or string.format(L["%s: more battlegrounds"], ev.name)
    elseif seasonWhy then
        why = seasonWhy
    end
    if not why then
        local dev = c[#c] / ((c[math.max(1, #c - 13)] + c[#c]) / 2) - 1
        why = move > 0.03 and (dev < -0.05 and L["back up from a dip"] or L["climbing"]) or move < -0.03 and L["coming down from a high"] or L["steady"]
    end
    -- how sure: its record, pulled toward a coin flip by few weeks (4 weeks' worth of 50%)
    local sure = math.floor((hits + 2) / (weeks + 4) * 100 + 0.5)
    if ev and PullOf(ev.kind) then sure = math.min(95, sure + 10) end -- an event on the calendar is a known pull
    return { move = move, sure = sure, hits = hits, weeks = weeks, why = why, event = ev }
end

-- (95.9) how sure a call is, in words for a tooltip, whichever made it (the Outlook or the rule)
function A.SureLine(c)
    if not c then return "" end
    if c.outlook then
        return c.graded and string.format(L["How sure: %d%% (the Outlook was right %d of %d times it leaned this way)"], c.sure, c.right, c.graded)
            or string.format(L["How sure: %d%% (too few of its calls graded yet)"], c.sure)
    end
    return string.format(L["How sure: %d%% (right %d of %d weeks on its last 30 days)"], c.sure, c.hits or 0, c.weeks or 0)
end

-- the colour of how sure: bright from 75, the accent from 55, dimmer under (calls under 40 never show)
function A.SureColor(sure)
    if sure >= 75 then return "up" end
    if sure >= 55 then return "accent" end
    return "muted"
end
function A.SureText(sure)
    return FT.C(A.SureColor(sure), sure .. "%") .. FT.C("dim", " " .. (sure >= 75 and L["High"] or sure >= 55 and L["Medium"] or L["Low"]))
end

---------------------------------------------------------------------------
-- Coming up's lists: the best farms next week, the raids, the PvP kit in a holiday week. Worked out in the
-- background, kept until new prices come.
---------------------------------------------------------------------------
local list, busy, waiting = nil, false, {}
-- (v0.51) new prices: the lists again at most every half hour (a live price at the auction house came every few
-- seconds, and each made the whole list again); a new day or your own scan, at once
local listAt, listDay = 0, nil
local function Stale(force)
    if force or time() - listAt > CALL_KEEP or listDay ~= date("%Y%m%d") then
        list, pullOf = nil, nil
        calls, callsAt = {}, 0
    end
end
FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end Stale(true) end)
FT.On("FT_MARKET_READY", function() Stale(false) end)

local function Row(id, kind, c, extra)
    local s = FT.An.Stats(id)
    if not (s and s.price) then return nil end
    local rate = FT.Sales.Rate(id)
    local r = { id = id, kind = kind, call = c, price = s.price, ahead = s.price * (1 + c.move), perDay = rate and rate.perDay or 0 }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

-- { farms = { rows }, raids = { rows }, pvp = { rows } } (nil while it's worked out; done(list) after)
function A.Lists(done)
    if list then return list end
    if done then waiting[#waiting + 1] = done end
    if busy then return nil end
    busy = true
    local rows = FT.Market.Rows() or {}
    local farms = {}
    FT.Job("comingUp", #rows, function(k)
        local r = rows[k]
        if not (r and r.price and (r.cls == 7 or r.cls == 5 or r.cls == 15) and FT.Where and FT.Where.Farmable(r.id)) then return end
        local id = r.id
        local c = A.Call(id)
        if not (c and c.sure >= HIDE_UNDER and c.move > -0.02) then return end
        -- (Wolf knows you: a farm you can't do - no skinner for a skinning farm, mobs far over your level - isn't one)
        if FT.Me and not FT.Me.CanFarm(id) then return end
        local row = Row(id, "FARM", c)
        if not row or row.perDay < 10 then return end
        -- what you'd make: your own rate an hour when you've farmed it, else a farmer's share of a day's sales
        local yours = FT.Farm.YourZones(id, 1)[1]
        if yours then
            row.hour = yours.perHour * row.ahead
            row.where = yours.zone
        end
        row.score = (row.hour or row.ahead * math.min(row.perDay * 0.2, 40)) * (c.sure / 100)
        farms[#farms + 1] = row
    end, function()
        table.sort(farms, function(a, b) return a.score > b.score end)
        while #farms > 12 do table.remove(farms) end
        local raids, pvp = {}, {}
        for _, id in ipairs(A.EventItems("raid")) do
            local c = A.Call(id)
            if c and c.sure >= HIDE_UNDER then
                local row = Row(id, c.move >= 0.03 and "HOLD" or (c.move <= -0.03 and "SELL" or "HOLD"), c)
                if row then raids[#raids + 1] = row end
            end
        end
        table.sort(raids, function(a, b) return a.call.sure * math.abs(a.call.move) > b.call.sure * math.abs(b.call.move) end)
        while #raids > 6 do table.remove(raids) end
        for _, id in ipairs(FT.SRC_LIST_PVP or {}) do
            local c = A.Call(id)
            if c and c.sure >= HIDE_UNDER then
                local row = Row(id, c.move >= 0.03 and "BUY" or "HOLD", c)
                if row and row.perDay >= 1 then pvp[#pvp + 1] = row end
            end
        end
        table.sort(pvp, function(a, b) return a.perDay * a.price > b.perDay * b.price end)
        while #pvp > 6 do table.remove(pvp) end
        list = { farms = farms, raids = raids, pvp = pvp }
        listAt, listDay = time(), date("%Y%m%d")
        busy = false
        local w = waiting
        waiting = {}
        for _, fn in ipairs(w) do pcall(fn, list) end
        FT.Fire("FT_COMING_UP")
    end)
    return nil
end

---------------------------------------------------------------------------
-- The reminder: one chat line the day before an event (once per event)
---------------------------------------------------------------------------
function A.Remind(now)
    now = now or time()
    if not (FT.db and FT.S) or FT.S.comingRemind == false then return end
    FT.db.reminded = FT.db.reminded or {}
    for _, ev in ipairs(A.Events(2, now)) do
        local key = ev.kind .. ":" .. ev.t
        local soon = ev.t - now
        if soon > 0 and soon <= DAY + 6 * 3600 and not FT.db.reminded[key] then
            local items = A.EventItems(ev.kind)
            local names = {}
            for i = 1, math.min(3, #items) do names[#names + 1] = FT.ItemText(items[i], 22) end
            -- (95.15) a holiday of the season book: what it's wanted for, until its record says they climb
            local book = FT.Season and FT.Season.Items(ev.kind) and not FT.Season.Live()
            local what = #names > 0 and string.format(book and L[" - it calls for %s."] or L[" - %s climb, stock up today."], table.concat(names, ", ")) or ""
            FT.Say(5, string.format(L["Coming up tomorrow: %s%s"], ev.name .. (ev.where and (" (" .. ev.where .. ")") or ""), what),
                function() FT.db.reminded[key] = now end)
        end
    end
    -- (95.15) a holiday of the season book: once more the day its buying begins (Winter Veil: ten days before)
    for _, ev in ipairs(A.Events(14, now)) do
        local ramp = FT.Season and FT.Season.Ramp(ev.kind)
        local key = "ramp:" .. ev.kind .. ":" .. ev.t
        if ramp and now >= ev.t - ramp * DAY and ev.t - now > 2 * DAY and not FT.db.reminded[key] then
            local items = A.EventItems(ev.kind)
            local names = {}
            for i = 1, math.min(3, #items) do names[#names + 1] = FT.ItemText(items[i], 22) end
            if #names > 0 then
                FT.Say(5, string.format(L["%s opens %s (in %d days): it calls for %s. Its buying starts about now."], ev.name,
                    date("%b %d", ev.t), math.floor((ev.t - now) / DAY + 0.5), table.concat(names, ", ")),
                    function() FT.db.reminded[key] = now end)
            end
        end
    end
    -- (95.15) its last day, and you hold what it called for: sell while it's still wanted
    for _, ev in ipairs(A.Events(2, now)) do
        local key = "end:" .. ev.kind .. ":" .. ev.t
        if FT.Season and FT.Season.Items(ev.kind) and ev.t < now and ev.ends - now <= DAY + 6 * 3600 and ev.ends > now
            and not FT.db.reminded[key] then
            local held = {}
            for _, id in ipairs(A.EventItems(ev.kind)) do
                local n = FT.Port and FT.Port.Count(id) or 0
                if n > 0 then held[#held + 1] = FT.Num(n) .. " " .. FT.ItemText(id, 22) end
            end
            if #held > 0 then
                FT.Say(4, string.format(L["%s ends tomorrow and you hold %s: wanted until then, sell before it's over."], ev.name,
                    table.concat(held, ", ", 1, math.min(3, #held))), function() FT.db.reminded[key] = now end)
            end
        end
    end
    -- forget reminders older than a month
    for k, t in pairs(FT.db.reminded) do if now - t > 30 * DAY then FT.db.reminded[k] = nil end end
end
FT.LoginOffer(function() A.Remind() end)
