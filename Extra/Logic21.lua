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
function E.GroupState(id)
    local g = Group(id)
    return g and GroupStates()[g] or nil
end
-- every group not quiet: { { key, name, state, p24, l24 }, ... } worst first (Today's alert)
function E.Alerts()
    local out = {}
    local rank = { falling = 1, watching = 2, settling = 3 }
    for g, s in pairs(GroupStates()) do
        if s.state ~= "quiet" then out[#out + 1] = { key = g, name = s.name, state = s.state, p24 = s.p24, l24 = s.l24, sample = s.sample } end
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
