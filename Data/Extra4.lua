-- Wolf: the season book (95.15, Jay: "there's certain seasons where certain fish can spawn only during that season...
-- events like the Darkmoon Faire... during Christmas Veil maybe there's some cooking stuff that becomes high priced").
-- (Was a spare file, Update 76.1: in the file list already, so this update needs only a /reload.)
--
-- What each event on Forever's calendar (Wolf Data's Sources.lua: FT.SRC_EVENTS) moves on the auction house, and the fish
-- that bite only in one half of the year. Forever's server is a month old: no past Winter Veil to learn from, so the
-- book is knowledge, not history - and it's graded like any new idea: every call it makes is written down and checked
-- later (the price when the event opens against the price when its buying began; after it, a week on). The calls
-- show from the start (the calendar's day list, the reminder, an item's why), labelled untested; they move the
-- forecast's numbers only once their record says so (20+ graded, 60%+ right). Settings > Signals > "Outlook: floor,
-- craft cost, supply, chart" turns them off with the rest. Full Wolf only.
local _, FT = ...
local L = FT.L

-- kind (Forever's calendar) -> { ramp = days before it opens that buying picks up, buy = { { item, why } },
--   src = where it was checked }
FT.SEASON_BOOK = {
    veil = {
        ramp = 10,
        src = "Forever's game files (tbc-rep-calculator.com, endgametools.com, guided.news, Dec 2026)",
        buy = {
            { 6889, "five a character: Greatfather Winter's cookies (and Egg Nog)" },
            { 17197, "five a character for Greatfather Winter's quest" },
            { 17198, "a Winter Veil treat (Cooking 35)" },
            { 14048, "Forever's new Green and Red Winter Clothes (Tailoring 250)" },
            { 2997, "Forever's new Winter Clothes and Winter Boots" },
            { 8170, "Forever's new Winter Boots (Leatherworking 285)" },
        },
    },
}

-- the fish of one half of the year: item -> { from = { month, day }, to = { month, day }, name of the season,
-- what it's for } (Classic's season edges, as players measured them: about Sep 23 and Mar 23)
FT.SEASON_FISH = {
    [13755] = { from = { 9, 23 }, to = { 3, 23 }, season = "winter", what = "Grilled Squid (+10 Agility)" },
    [13756] = { from = { 3, 23 }, to = { 9, 23 }, season = "summer", what = "Raw Summer Bass" },
}

if FT.LITE then FT.SEASON_BOOK, FT.SEASON_FISH = {}, {} return end

local S = {}
FT.Season = S
local DAY = 86400
S.PULL = 0.08 -- what a live record adds to a week's call while an event's buying is on

-- an event's items (ids)
function S.Items(kind)
    local b = FT.SEASON_BOOK[kind]
    if not b then return nil end
    local out = {}
    for _, x in ipairs(b.buy) do out[#out + 1] = x[1] end
    return out
end
-- why an event pulls on an item (nil: not in its book)
function S.Why(kind, id)
    local b = FT.SEASON_BOOK[kind]
    for _, x in ipairs(b and b.buy or {}) do if x[1] == id then return L[x[2]] end end
    return nil
end
function S.Ramp(kind)
    local b = FT.SEASON_BOOK[kind]
    return b and b.ramp or nil
end

---------------------------------------------------------------------------
-- The seasonal fish
---------------------------------------------------------------------------
local function Edge(md, year)
    return time({ year = year, month = md[1], day = md[2], hour = 12 })
end
-- in season now? and the next turn of its season (unix): { on, turns }
function S.Fish(id, now)
    local f = FT.SEASON_FISH[id]
    if not f then return nil end
    now = now or time()
    local y = tonumber(date("%Y", now))
    local on, turns
    -- the season's last start and end around now
    local function Next(md) local t = Edge(md, y) if t <= now then t = Edge(md, y + 1) end return t end
    local nextFrom, nextTo = Next(f.from), Next(f.to)
    on = nextTo < nextFrom -- it ends before it next starts: it's on
    turns = on and nextTo or nextFrom
    return { on = on, turns = turns, season = f.season, what = f.what }
end
-- the line for an item's page or tooltip (nil: not a seasonal fish)
function S.FishLine(id, now)
    local f = S.Fish(id, now)
    if not f then return nil end
    if f.on then
        return string.format(L["Caught only in the %s months: until %s, then not again for half a year"], L[f.season], date("%b %d", f.turns))
    end
    return string.format(L["Caught only in the %s months: none caught until %s"], L[f.season], date("%b %d", f.turns))
end

---------------------------------------------------------------------------
-- The record: every call written down, graded later (the house it was made on)
---------------------------------------------------------------------------
-- FT.db.season = { calls = { [key] = { id, k (event kind or "fish"), way "up"/"down", p, at, grade (unix), house } },
--   r, n (right of graded) }
local function DB()
    FT.db.season = FT.db.season or { calls = {}, r = 0, n = 0 }
    local d = FT.db.season
    d.calls = d.calls or {}
    return d
end
function S.Record()
    local d = DB()
    return d.r or 0, d.n or 0
end
function S.Live()
    if not (FT.S and FT.S.outlookAnchors ~= false) then return false end
    local r, n = S.Record()
    return n >= 20 and r / n >= 0.6
end

local function PriceNow(id)
    local s = FT.An and FT.An.Stats and FT.An.Stats(id)
    return s and s.price or (FT.Price and FT.Price(id)) or nil
end

local function Write(key, id, kind, way, gradeAt)
    local d = DB()
    if d.calls[key] then return end
    local p = PriceNow(id)
    if not (p and p > 0) then return end
    d.calls[key] = { id = id, k = kind, way = way, p = p, at = time(), grade = gradeAt, house = FT.houseKey }
end

-- the calls due now, and the grading of those whose day came (this house's only: the prices are its own)
function S.Sweep(now)
    if not FT.db then return end
    now = now or time()
    local d = DB()
    -- an event's buying: an "up" call from the day its buying begins, graded the day after it opens; when it's over
    -- (the last day), a "down" call graded a week on
    for _, ev in ipairs(FT.Ahead and FT.Ahead.Events(14, now) or {}) do
        local ramp = S.Ramp(ev.kind)
        if ramp then
            for _, id in ipairs(S.Items(ev.kind)) do
                local base = ev.kind .. ":" .. ev.t .. ":" .. id .. ":" .. tostring(FT.houseKey)
                if now >= ev.t - ramp * DAY and now < ev.t then Write(base .. ":up", id, ev.kind, "up", ev.t + DAY) end
                if now >= ev.ends - DAY and now < ev.ends + DAY then Write(base .. ":down", id, ev.kind, "down", ev.ends + 7 * DAY) end
            end
        end
    end
    -- a fish whose season ends within two weeks: "up" (no more caught), graded three weeks after it ends
    for id in pairs(FT.SEASON_FISH) do
        local f = S.Fish(id, now)
        if f and f.on and f.turns - now <= 14 * DAY then
            Write("fish:" .. id .. ":" .. f.turns .. ":" .. tostring(FT.houseKey), id, "fish", "up", f.turns + 21 * DAY)
        end
    end
    -- grade
    for key, c in pairs(d.calls) do
        if now >= c.grade and c.house == FT.houseKey and not c.done then
            local p = PriceNow(c.id)
            if p and p > 0 then
                c.done, c.to = true, p
                local right = (c.way == "up" and p >= c.p) or (c.way == "down" and p <= c.p)
                d.n = (d.n or 0) + 1
                if right then d.r = (d.r or 0) + 1 end
                c.right = right or nil
            end
        end
        -- a call a season old goes (its grade is in the totals)
        if now - (c.at or 0) > 200 * DAY then d.calls[key] = nil end
    end
end
FT.On("FT_MARKET_READY", function() FT.Debounce("seasonSweep", 20, function() pcall(S.Sweep) end) end)

-- the pull of an event on an item's week ahead, once the record has earned it (0 before)
function S.Pull(kind)
    if not (FT.SEASON_BOOK[kind] and S.Live()) then return 0 end
    return S.PULL
end
