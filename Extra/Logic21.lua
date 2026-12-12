-- Wolf: the engine (Update 131; this file was a spare: it held Wolf Flip and its sniper, Updates 89-122). Replaces the brain, the Outlook and the Eye's guesses with five plain layers that
-- write one record per item, the last one deciding (Jay: "each layer is incredibly simple and they all speak the same
-- language"). The rules are the price study's (Dec 11, 2026: 87,196 item-days on twelve US houses, every rule kept
-- only if it held on both halves of the houses; the skill wolf-market-read has them):
--   1 Facts    what the item is: its group (the game's class and subclass), a vendor's goods
--   2 Prices   the robot's read (usual trading price, normal swing, the day's trading price, sell-through, sales against
--              usual, and the hour's book moves) and the price you see now (your scans, the network, the feed)
--   3 Read     where the day's trading price sits against usual; the trap flags (unsold, calm item, shock, volume
--              off, group down); a lone cheap listing
--   4 Events   the item's group: quiet, watching (listings piling up while the price holds), falling, settling
--   5 Call     the rule table, first match wins:
--                group watching or falling     no buys on it
--                lone cheap listing            BUY (a snipe: 94% made money)
--                dip, 2+ flags                 TRAP (36% stay down)
--                dip, 1 flag                   a risky dip: no call
--                dip, no flags                 BUY (71% bounced 10%+ within 3 days)
--                anything else                 nothing to do
-- No price targets and no sell-by dates (Jay's invest rule). Every call that changes is logged with its time (the
-- replay grades them). The game only compares: the history is the robot's work.
local _, FT = ...
local L = FT.L

local E = {}
FT.Engine = E

local DIP = 0.85          -- a market dip: the day's trading price 15%+ under its usual
local CHEAP = 0.80        -- a lone cheap listing: 20%+ under its usual low...
local NORMAL = 0.95       -- ...while the trading price is normal
local UNSOLD, CALM, SHOCK = 0.30, 0.10, 3
local VOL_LOW, VOL_HIGH = 0.5, 2
local GROUP_DOWN = 0.85   -- the group's day: down 15%+
local G_FALL, G_FLAT, G_FLOOD, G_EASED, G_STILL = 0.92, 0.97, 1.30, 1.15, 0.03
local G_MIN = 5           -- a group's hour needs 5 of its items in the book
local LIVE_AGE = 6 * 3600 -- a price older than this isn't "now" for a snipe
local LOG_MAX = 400

---------------------------------------------------------------------------
-- 1 Facts
---------------------------------------------------------------------------
local groupOf = {}
local function Group(id)
    local g = groupOf[id]
    if g ~= nil then return g or nil, g and groupOf[g] end
    local info = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
    if not info then return nil end
    local _, _, subName, _, _, cls, sub = info(id)
    g = cls and sub and (cls * 100 + sub) or false
    groupOf[id] = g
    if g and subName and not groupOf[g] then groupOf[g] = subName end
    return g or nil, g and groupOf[g]
end
E.Group = Group

---------------------------------------------------------------------------
-- 2 Prices
---------------------------------------------------------------------------
local function Med(t)
    local n = #t
    if n == 0 then return nil end
    table.sort(t)
    local m = math.floor(n / 2)
    return n % 2 == 1 and t[m + 1] or (t[m] + t[m + 1]) / 2
end
E.Med = Med

local lowsBuf = {}
local function UsualLow(id)
    if not (FT.Hist and FT.Hist.Daily) then return nil end
    local today = FT.Day()
    wipe(lowsBuf)
    for _, d in ipairs(FT.Hist.Daily(id, 8) or {}) do
        if d.day < today and d.l and d.l > 0 then lowsBuf[#lowsBuf + 1] = d.l end
    end
    return #lowsBuf >= 4 and Med(lowsBuf) or nil
end

---------------------------------------------------------------------------
-- 4 Events: the group's state, from every item the robot read in it (cached until the feed changes)
---------------------------------------------------------------------------
local groups, groupsAt = {}, nil
local function GroupStates()
    local F = FT.Feed
    local h = F and F.House and F.House()
    local at = h and h.t or 0
    if groupsAt == at then return groups end
    groupsAt = at
    wipe(groups)
    if not h then return groups end
    local acc = {}
    for id in pairs(F.ReadIDs()) do
        local g = Group(id)
        local r = g and F.Read(id)
        if r then
            local a = acc[g]
            if not a then a = { day = {}, p24 = {}, l24 = {}, p6 = {}, fell = {}, sample = id }; acc[g] = a end
            if r.vwap then a.day[#a.day + 1] = r.vwap / r.usual end
            if r.p24 and r.l24 then
                a.p24[#a.p24 + 1], a.l24[#a.l24 + 1] = r.p24, r.l24
                if r.p6 then a.p6[#a.p6 + 1] = r.p6 end
                if r.fell then a.fell[#a.fell + 1] = r.fell end
            end
        end
    end
    for g, a in pairs(acc) do
        local s = { name = groupOf[g], state = "quiet", sample = a.sample }
        if #a.day >= 3 then s.day = Med(a.day) end
        if #a.p24 >= G_MIN then
            s.p24, s.l24 = Med(a.p24), Med(a.l24)
            s.p6 = #a.p6 >= G_MIN and Med(a.p6) or nil
            s.fell = #a.fell >= G_MIN and Med(a.fell) or nil
            if s.p24 <= G_FALL then s.state = "falling"
            elseif s.l24 >= G_FLOOD and s.p24 >= G_FLAT then s.state = "watching"
            elseif s.fell and s.fell <= G_FALL and s.p6 and math.abs(s.p6 - 1) <= G_STILL and s.l24 <= G_EASED then s.state = "settling" end
        end
        groups[g] = s
    end
    return groups
end
---------------------------------------------------------------------------
-- 4b (Update 132) Live: the group, from the prices Wolfs see right now
---------------------------------------------------------------------------
-- The robot reads the market once an hour. Between its reads, every price a Wolf on the server sees at the auction
-- house (their searches, scans, the channel) is held against that item's last 24 hours of lows; when five or more
-- of a group's items seen in the last 90 minutes sit 8%+ under theirs (the median), the group is falling now - the
-- same line the robot's read uses, an hour sooner. Crashes grind (the study: 5% bounce within 12 hours), so a live
-- price back up doesn't end the robot's "falling": the next read does.
local LIVE_FRESH, LIVE_EVERY = 90 * 60, 60
local live, liveAt, liveSig = {}, 0, ""
local lowsA, lowsB, liveBuf = {}, {}, {}
local function LiveStates(force)
    local now = time()
    if not force and now - liveAt < LIVE_EVERY then return live end
    liveAt = now
    wipe(live)
    local F = FT.Feed
    local h = F and F.House and F.House()
    if not (h and F.ReadIDs and FT.Hist and FT.Hist.Latest) then return live end
    local feedT = h.t or 0
    local acc = {}
    for id in pairs(F.ReadIDs()) do
        local x = FT.Hist.Latest(id)
        if x and not x.gone and x.p and x.source ~= "feed" and x.t > feedT and now - x.t <= LIVE_FRESH then
            local g = Group(id)
            -- (Update 132.1, Jay's chat: "Book", "Staves" falling) materials and consumables only: gear and recipes
            -- list a few odd pieces each and their lows jump around
            local cls = g and math.floor(g / 100)
            if g and (cls == 0 or cls == 7) and F.HourLowsInto(id, lowsA, lowsB) and #lowsA >= 12 then
                local lastHour = lowsA[#lowsA]
                wipe(liveBuf)
                for i = 1, #lowsA do liveBuf[i] = lowsA[i] end
                local base = Med(liveBuf)
                -- and under the robot's own last hour too: a price that's only night-time cheap (its last hour was
                -- low as well) isn't a fall that started now
                if base and base > 0 and lastHour and x.p <= lastHour * 0.97 then
                    local a = acc[g]
                    if not a then a = { r = {}, t = 0 }; acc[g] = a end
                    a.r[#a.r + 1] = x.p / base
                    if x.t > a.t then a.t = x.t end
                end
            end
        end
    end
    for g, a in pairs(acc) do
        if #a.r >= G_MIN then live[g] = { p = Med(a.r), n = #a.r, t = a.t } end
    end
    return live
end
E.LiveStates = LiveStates

local merged, mergedAt, mergedLive = {}, nil, nil
local function Merged()
    local robot = GroupStates()
    local lv = LiveStates()
    if mergedAt == groupsAt and mergedLive == liveAt then return merged end
    mergedAt, mergedLive = groupsAt, liveAt
    wipe(merged)
    for g, s in pairs(robot) do merged[g] = s end
    for g, l in pairs(lv) do
        local s = merged[g]
        local m = {}
        if s then for k, v in pairs(s) do m[k] = v end else m.name, m.state, m.sample = groupOf[g], "quiet", nil end
        m.live = l
        if l.p <= G_FALL and m.state ~= "falling" then m.state, m.p24, m.liveFall = "falling", l.p, true end
        merged[g] = m
    end
    return merged
end

function E.GroupState(id)
    local g = Group(id)
    return g and Merged()[g] or nil
end
function E.GroupOf(g) return Merged()[g] end
-- every group not quiet: { { key, name, state, p24, l24 }, ... } worst first (Today's alert)
function E.Alerts()
    local out = {}
    local rank = { falling = 1, watching = 2, settling = 3 }
    for g, s in pairs(Merged()) do
        if s.state ~= "quiet" then out[#out + 1] = { key = g, name = s.name, state = s.state, p24 = s.p24, l24 = s.l24, sample = s.sample, live = s.live } end
    end
    table.sort(out, function(a, b)
        if rank[a.state] ~= rank[b.state] then return rank[a.state] < rank[b.state] end
        return (a.p24 or 1) < (b.p24 or 1)
    end)
    return out
end

---------------------------------------------------------------------------
-- 3 Read
---------------------------------------------------------------------------
local FLAG_WORDS = {
    unsold = "most listings aren't selling", calm = "it rarely moves this much", shock = "a far bigger drop than its usual swings",
    quiet = "buyers have gone quiet", dumped = "it's being dumped", group = "its whole group is down",
}
E.FLAG_WORDS = FLAG_WORDS

function E.Read(id)
    local F = FT.Feed
    local r = F and F.Read and F.Read(id)
    local x = { id = id }
    local now, t = FT.Price(id)
    x.now, x.t = now, t
    if not r then return x end
    x.usual, x.swing, x.vwap = r.usual, r.swing, r.vwap
    x.dev = r.vwap and (r.vwap / r.usual - 1) or nil
    local flags = {}
    if r.vwap and r.vwap <= r.usual * DIP then
        x.dip = true
        if r.thru and r.thru < UNSOLD then flags[#flags + 1] = "unsold" end
        if r.swing and r.swing < CALM then flags[#flags + 1] = "calm" end
        if r.swing and r.swing > 0 and math.log(r.vwap / r.usual) / r.swing <= -SHOCK then flags[#flags + 1] = "shock" end
        if r.salesx and r.salesx < VOL_LOW then flags[#flags + 1] = "quiet" elseif r.salesx and r.salesx > VOL_HIGH then flags[#flags + 1] = "dumped" end
        local gs = E.GroupState(id)
        if gs and gs.day and gs.day <= GROUP_DOWN then flags[#flags + 1] = "group" end
    end
    x.flags = flags
    -- a lone cheap listing: the price you see now far under its usual low, while it trades normally
    if now and t and time() - t <= LIVE_AGE and (not r.vwap or r.vwap >= r.usual * NORMAL) then
        local low = UsualLow(id)
        if low and now <= low * CHEAP then x.cheap, x.usualLow = true, low end
    end
    return x
end

---------------------------------------------------------------------------
-- 5 Call
---------------------------------------------------------------------------
local GROUP_SAY = { falling = "%s are falling: no buys until they settle", watching = "%s: listings are piling up, prices may follow" }

local cache, cacheAt = {}, nil
local function Log(id, c)
    local db = FT.db
    if not db then return end
    db.callLog = db.callLog or {}
    local log = db.callLog
    local last = db.callLast or {}
    db.callLast = last
    local key = c.verdict .. ":" .. c.tag
    if last[id] == key then return end
    last[id] = key
    log[#log + 1] = { time(), id, c.verdict, c.tag, math.floor((c.market and (c.market.vwap or c.market.now)) or 0) }
    while #log > LOG_MAX do table.remove(log, 1) end
end

-- the call, in the shape the pages already read (verdict BUY / WAIT / HOLD / SKIP, have / none / say / plain / why,
-- market, strength, rule), plus trap, flags, group
function E.Call(id)
    if not id then return nil end
    local F = FT.Feed
    local h = F and F.House and F.House()
    local at = h and h.t or 0
    if cacheAt ~= at then wipe(cache); cacheAt = at end
    local c = cache[id]
    if c then return c end
    if FT.VendorItem and FT.VendorItem(id) then
        c = { verdict = "SKIP", tag = "vendor", say = L["Sold by vendors"], plain = L["Sold by vendors"], why = {}, have = L["Sell"], none = L["Skip"], strength = 0, rule = "e_vendor" }
        cache[id] = c
        return c
    end
    local x = E.Read(id)
    local gs = E.GroupState(id)
    -- (an item the robot doesn't read - it sells under 10 a day - has no market here: the pages skip it)
    local rate = FT.Sales and FT.Sales.Rate and FT.Sales.Rate(id)
    local mk = x.usual and { now = x.now or x.vwap, normal = x.usual, typical = x.usual, vwap = x.vwap, dev = x.dev or 0, t = x.t,
        noise = x.swing or 0, state = x.dip and "dip" or "normal", perDay = rate and rate.perDay or nil } or nil
    local verdict, tag, plain, why = "HOLD", "fair", L["nothing to do"], {}
    if not x.usual then
        tag, plain = "thin", L["too few sales to judge"]
    elseif gs and (gs.state == "falling" or gs.state == "watching") then
        verdict, tag = "WAIT", "group_" .. gs.state
        plain = string.format(L[GROUP_SAY[gs.state]], gs.name or L["its group"])
    elseif x.cheap then
        verdict, tag = "BUY", "snipe"
        plain = string.format(L["a cheap listing, %d%% under its usual low"], math.floor((1 - x.now / x.usualLow) * 100 + 0.5))
    elseif x.dip and #x.flags >= 2 then
        verdict, tag = "WAIT", "trap"
        local w = {}
        for i, f in ipairs(x.flags) do w[i] = L[FLAG_WORDS[f]] end
        plain = L["falling for a reason"] .. ": " .. table.concat(w, ", ")
    elseif x.dip and #x.flags == 1 then
        verdict, tag = "WAIT", "risky"
        plain = L["risky dip"] .. ": " .. L[FLAG_WORDS[x.flags[1]]]
    elseif x.dip then
        verdict, tag = "BUY", "dip"
        plain = L["selling normally: dips like this usually bounce"]
    end
    if gs and gs.state == "settling" then why[#why + 1] = string.format(L["%s settled: this is its new usual"], gs.name or L["its group"]) end
    local where
    if x.dev and x.usual then
        local pc = math.floor(math.abs(x.dev) * 100 + 0.5)
        where = x.dev <= -0.03 and string.format(L["%d%% under its usual"], pc) or x.dev >= 0.03 and string.format(L["%d%% over its usual"], pc) or L["at its usual price"]
    end
    local HAVE = { BUY = L["Add more"], WAIT = tag == "risky" and L["Keep"] or L["Falling: watch it"], HOLD = L["Keep"] }
    local NONE = { BUY = L["Buy"], WAIT = tag == "risky" and L["Not now"] or L["Don't buy"], HOLD = L["Not now"] }
    local verb = NONE[verdict]
    c = { verdict = verdict, tag = tag, size = verdict == "BUY" and "half" or "", act = verdict == "BUY" and mk and mk.now or nil,
        have = HAVE[verdict], none = NONE[verdict], plain = plain, where = where, why = why, market = mk, t = x.t,
        say = verb .. "  ·  " .. (where and (where .. "  ·  ") or "") .. plain,
        strength = verdict == "BUY" and 2 or (tag == "trap" or tag:sub(1, 6) == "group_") and 2 or 1,
        rule = "e_" .. tag, trap = tag == "trap" or nil, flags = x.flags, group = gs, dip = x.dip and plain or nil }
    cache[id] = c
    if verdict ~= "HOLD" then Log(id, c) end
    -- a buy that follows a BUY is Wolf's (Extra\UI9.lua keeps their score)
    if verdict == "BUY" and FT.Trust and FT.Trust.Said then FT.Trust.Said(id) end
    return c
end

-- a scan or a live price: that item's call is worked out again (the group's waits for the next price file)
function E.Forget(id) if id then cache[id] = nil else wipe(cache) end end
FT.On("FT_LIVE_UPDATED", function(id) if type(id) == "number" then cache[id] = nil else wipe(cache) end end)
FT.On("FT_SCAN_DONE", function() wipe(cache) end)

---------------------------------------------------------------------------
-- (Update 132) What Today's "Right now" draws: the groups that move, and a group's line
---------------------------------------------------------------------------
-- every group with a read (5+ of its items), the moving ones first, then by how far it is off its last 24 hours:
-- { { key, name, state, change, live, sample }, ... }
function E.Movers(n)
    local out = {}
    local rank = { falling = 1, watching = 2, settling = 3, quiet = 4 }
    for g, s in pairs(Merged()) do
        local ch = s.live and s.live.p or s.p24
        if ch and s.name then
            out[#out + 1] = { key = g, name = s.name, state = s.state, change = ch - 1, live = s.live, sample = s.sample, l24 = s.l24 }
        end
    end
    table.sort(out, function(a, b)
        if rank[a.state] ~= rank[b.state] then return rank[a.state] < rank[b.state] end
        return math.abs(a.change) > math.abs(b.change)
    end)
    if n then for i = #out, n + 1, -1 do out[i] = nil end end
    return out
end

-- A group's line: its items' prices against their usual (1 = usual), the median of its items at each point, and how
-- many sold. range "1D": the last 48 hours, hour by hour (the robot's hourly lows), then now (the live median);
-- "1W" and "1M": day by day (the feed's daily lows). A point too few items saw is nil: a gap, drawn as one.
-- { values = { [i] = v|nil }, sold = { [i] = n }, times = { [i] = t }, n = points, turn = i (where it started to fall) }
local series = setmetatable({}, { __mode = "v" })
local SERIES_ITEMS = 40
local function ItemsOf(g)
    local F = FT.Feed
    local ids = {}
    for id in pairs(F.ReadIDs()) do if Group(id) == g then ids[#ids + 1] = id end end
    if #ids > SERIES_ITEMS then
        local rate = {}
        for _, id in ipairs(ids) do local r = F.Read(id); rate[id] = r and r.usual or 0 end
        table.sort(ids, function(a, b) return rate[a] > rate[b] end)
        for i = #ids, SERIES_ITEMS + 1, -1 do ids[i] = nil end
    end
    return ids
end
local function BaseOf(id)
    local low = UsualLow(id)
    if low then return low end
    local F = FT.Feed
    if F.HourLowsInto(id, lowsA, lowsB) and #lowsA >= 6 then
        wipe(liveBuf)
        for i = 1, #lowsA do liveBuf[i] = lowsA[i] end
        return Med(liveBuf)
    end
    return nil
end
function E.Series(g, range)
    local F = FT.Feed
    local h = F and F.House and F.House()
    if not (g and h and F.ReadIDs) then return nil end
    range = range or "1D"
    local key = g .. ":" .. range .. ":" .. (h.t or 0) .. ":" .. liveAt
    local c = series[key]
    if c then return c end
    local cols, sold, times = {}, {}, {}
    local n = 0
    if range == "1D" then
        for _, id in ipairs(ItemsOf(g)) do
            local base = BaseOf(id)
            local hr = base and base > 0 and F.Hourly(id)
            if hr and hr.hours then
                for i, x in ipairs(hr.hours) do
                    times[i] = x.t
                    if i > n then n = i end
                    if x.p and x.p > 0 then
                        cols[i] = cols[i] or {}
                        local col = cols[i]
                        col[#col + 1] = x.p / base
                    end
                    if x.n then sold[i] = (sold[i] or 0) + x.n end
                end
            end
        end
    else
        local days = range == "1W" and 7 or 30
        local today = FT.Day()
        local from = today - days + 1
        local lows = {}
        n = days
        for i = 1, days do times[i] = (FT.Day0() or 0) + (from + i - 1) * 86400 + 43200 end
        for _, id in ipairs(ItemsOf(g)) do
            local base = BaseOf(id)
            if base and base > 0 then
                wipe(lows)
                if F.LowsInto(id, from, lows) then
                    for d, low in pairs(lows) do
                        local i = d - from + 1
                        if i >= 1 and i <= days then
                            cols[i] = cols[i] or {}
                            local col = cols[i]
                            col[#col + 1] = low / base
                        end
                    end
                end
                local sd = F.SoldDays(id)
                if sd then
                    for rd, v in pairs(sd) do
                        local d = math.floor((rd * 86400 + 43200 - (FT.Day0() or 0)) / 86400)
                        local i = d - from + 1
                        if i >= 1 and i <= days then sold[i] = (sold[i] or 0) + v end
                    end
                end
            end
        end
    end
    local values = {}
    for i = 1, n do
        local col = cols[i]
        if col and #col >= 3 then values[i] = Med(col) end
    end
    -- now: the live median, when Wolfs saw the group since the robot's read
    local lv = LiveStates()[g]
    if range == "1D" and lv then
        n = n + 1
        values[n], times[n], sold[n] = lv.p, lv.t, nil
    end
    -- where it turned: the last point at its level before the fall (a falling group only)
    -- (Update 132.1: the highest point marked a spike, not the fall) the last point still at the group's level -
    -- the median of the line's first half - after which it stays under it
    local s = Merged()[g]
    local turn
    if s and s.state == "falling" then
        local half = {}
        for i = 1, math.floor(n / 2) do if values[i] then half[#half + 1] = values[i] end end
        local level = #half >= 3 and Med(half) or nil
        if level then
            for i = n - 1, 1, -1 do
                if values[i] and values[i] >= level - 0.01 then turn = i break end
            end
        end
        if turn and turn >= n - 1 then turn = nil end
    end
    -- the change over the range's last day (1D: 24 hours back; 1W / 1M: the day before)
    local back = range == "1D" and 24 or 1
    local last, prev
    for i = n, 1, -1 do if values[i] then last = last or { i = i, v = values[i] } end end
    if last then for i = last.i - back, 1, -1 do if values[i] then prev = values[i] break end end end
    c = { values = values, sold = sold, times = times, n = n, turn = turn, range = range, state = s and s.state, name = s and s.name or groupOf[g],
        day = (last and prev and prev > 0) and (last.v / prev - 1) or nil, level = last and (last.v - 1) or nil }
    series[key] = c
    return c
end

-- a price came in: the live states again (at most once a minute), and every call is worked out again
local function LiveCheck()
    local before = liveSig
    LiveStates(true)
    local parts = {}
    for g, l in pairs(live) do parts[#parts + 1] = g .. (l.p <= G_FALL and "f" or "q") end
    table.sort(parts)
    liveSig = table.concat(parts, ",")
    if liveSig == before then return end
    wipe(cache)
    -- (Jay, Dec 12: "I don't really want chat spam at all") no chat line: Today's Right now shows it
    FT.Fire("FT_GROUPS_CHANGED")
end
local liveDirty = false
E.LiveCheck = LiveCheck
FT.On("FT_PRICES_CHANGED", function(source) if source ~= "feed" then liveDirty = true end end)
FT.On("FT_READY", function()
    FT.Ticker(LIVE_EVERY, function()
        if liveDirty then liveDirty = false; LiveCheck() end
    end)
end)
