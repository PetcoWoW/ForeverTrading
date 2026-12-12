-- Wolf: a spare file (Update 76.1). Holds (Update 77): the brain. Two reads of every item, joined at the call:
--   the market read     - Forever's own prices and sales: where the price sits against normal, which way it moves,
--                         whether buyers come or go;
--   the importance read - why it matters: raid prep, leveling burn, turn-ins, its web of uses, stronger and weaker
--                         versions, what crafters make on it, new Forever recipes nobody makes yet;
--   the reconcile       - the study's table: both in, one call out (verdict, price, size, a two- or three-word reason),
--                         said one way to who has it and another to who doesn't.
-- Tested on Forever's own history before it went in (the brain test run, 30 Nov 2026): raid prep bought on a dip was
-- right 75% of the time over 10 days, a spike with real buyers 67%, any dip with no knowledge 50%.
local _, FT = ...
local L = FT.L

local B = {}
FT.Brain = B

local floor, abs, max, min = math.floor, math.abs, math.max, math.min

local function Med(t)
    local n = #t
    if n == 0 then return nil end
    local c = {}
    for i = 1, n do c[i] = t[i] end
    table.sort(c)
    if n % 2 == 1 then return c[(n + 1) / 2] end
    return (c[n / 2] + c[n / 2 + 1]) / 2
end
B.Med = Med

---------------------------------------------------------------------------
-- The cards' groundwork: built once (recipes, raid lists, leveling routes), the first time a call is asked for
---------------------------------------------------------------------------
local raid, gear, pressure, feeds, burn, burnProf, byproduct, raidish
local CONF_WORD = { confirmed = 1, likely = 0.6, unknown = 0.3 }

local function Listed(id)
    local h = FT.Feed and FT.Feed.House and FT.Feed.House()
    return h and h.raw and h.raw[id] ~= nil
end

-- (Update 122, the memory) what an item is made of and what it goes into: Craft's one recipe index (the brain kept
-- its own copy, about 3.5 MB). The recipe that makes it (one of yours if known: prof, outputQty, reagents
-- { itemID, qty }), and the recipes it goes into (a list, maybe empty)
local NONE = {}
local function MadeFrom(id) return FT.Craft and FT.Craft.RecipeFor(id) end
local function UsedIn(id) return FT.Craft and FT.Craft.UsedIn(id) or NONE end
-- how many of it one of the recipe's product eats
local function PerOne(r, id) return FT.Craft.QtyIn(r, id) / max(r.outputQty or 1, 1) end

local function Build()
    raid, gear, pressure, feeds, raidish = {}, {}, {}, {}, {}
    burn, burnProf, byproduct = {}, {}, {}
    local VR = FT.VENDOR_REAGENTS or {}
    local FUT = FT.FUTURES or {}
    for _, c in ipairs(FUT.consumables or {}) do
        raid[c.id] = { w = (35 - c.rank) / 34 * c.uses / 2, conf = CONF_WORD[c.conf] or 0.3, rank = c.rank, raids = c.raids }
        raidish[c.id] = true
    end
    for id, c in pairs((FT.BRAIN_KB or {}).extra or {}) do
        if not raid[id] then raid[id] = { w = (35 - c.rank) / 34 * c.uses / 2, conf = c.conf, rank = c.rank } end
    end
    for _, g in ipairs(FUT.gear or {}) do gear[g.id] = g end
    -- raid pressure: a consumable's weight shared out over what it's made of, one and two steps down; a consumable
    -- nobody can make yet (none on the market) puts little demand on its parts
    local function Push(item, w, via, depth)
        local rec = MadeFrom(item)
        if not rec then return end
        for _, m in ipairs(rec.reagents) do
            local id, n = m.itemID, m.qty or 1
            if id and not VR[id] then
                pressure[id] = (pressure[id] or 0) + w * min(n, 4) / max(rec.outputQty or 1, 1) * (depth > 0 and 0.6 or 1)
                local f = feeds[id] or {}
                feeds[id] = f
                f[via] = true
                if depth == 0 then Push(id, w * 0.5, via, 1) end
            end
        end
    end
    for id, r in pairs(raid) do Push(id, r.w * r.conf * (Listed(id) and 1 or 0.15), id, 0) end
    for id, g in pairs(gear) do Push(id, (g.specs or 1) / 8 * 0.4, id, 0) end
    local top = 0
    for _, v in pairs(pressure) do top = max(top, v) end
    if top > 0 then for k, v in pairs(pressure) do pressure[k] = math.sqrt(v / top) end end
    for prof, rt in pairs(FT.LEVEL_ROUTES or {}) do
        for kind, k in pairs({ main = 1, alt = 0.3 }) do
            for _, st in ipairs(rt[kind] or {}) do
                local mats = st[9] or {}
                for j = 1, #mats - 1, 2 do
                    burn[mats[j]] = (burn[mats[j]] or 0) + mats[j + 1] * k
                    local bp = burnProf[mats[j]] or {}
                    burnProf[mats[j]] = bp
                    bp[prof] = true
                end
                if kind == "main" and st[5] and st[5] > 0 then byproduct[st[5]] = prof .. " " .. st[1] .. "-" .. st[2] end
            end
        end
    end
end

local function ProfList(id)
    local out = {}
    for p in pairs(burnProf[id] or {}) do out[#out + 1] = p end
    table.sort(out)
    return out
end

---------------------------------------------------------------------------
-- The market read
---------------------------------------------------------------------------
local hourCache = {}
-- the middle of a list sorted where it is (the lists here are used again and again)
local function MedSorted(t)
    local n = #t
    if n == 0 then return nil end
    table.sort(t)
    if n % 2 == 1 then return t[(n + 1) / 2] end
    return (t[n / 2] + t[n / 2 + 1]) / 2
end
local hourA, hourB = {}, {}
-- (Update 128) the hours after the hourly file's snapshot (and in the last day) that Wolf saw the item's price in:
-- each hour's lowest look appended to `into`, oldest first; how many
local seenHours = {}
-- every item's lowest price each hour this session (the last day), as scans and checks bring them in: the items
-- Wolf keeps look by look have their looks; this is for the rest
local sessionHours = {}
function B.NoteHour(id, t, p)
    if not (id and t and p and p > 0) then return end
    local h = floor(t / 3600)
    local sh = sessionHours[id]
    if not sh then sh = {}; sessionHours[id] = sh end
    if not sh[h] or p < sh[h] then sh[h] = p end
    local old = floor(time() / 3600) - 24
    for k in pairs(sh) do if k < old then sh[k] = nil end end
end
function B.HoursSince(id, into)
    local F, H = FT.Feed, FT.Hist
    local ft = F and F.Time and F.Time() or 0
    local from = math.max(ft, time() - 86400)
    for k in pairs(seenHours) do seenHours[k] = nil end
    local function Add(t, p)
        if t and p and p > 0 and t > from then
            local h = floor(t / 3600)
            if not seenHours[h] or p < seenHours[h] then seenHours[h] = p end
        end
    end
    local looks = H and H.Snaps and H.Snaps(id)
    if looks then
        for i = #looks.t, 1, -1 do
            if looks.t[i] <= from then break end
            Add(looks.t[i], looks.p[i])
        end
    end
    local l = H and H.Latest and H.Latest(id)
    if l and not l.gone then Add(l.t, l.p) end
    for h, p in pairs(sessionHours[id] or {}) do Add(h * 3600 + 1800, p) end
    local hours = {}
    for h in pairs(seenHours) do hours[#hours + 1] = h end
    table.sort(hours)
    for _, h in ipairs(hours) do into[#into + 1] = seenHours[h] end
    return #hours
end
-- the lowest listing's median over the last 24 hours, and over the 24 before (nil: no hourly prices)
local function Typical(id)
    local c = hourCache[id]
    if c == nil then
        c = false
        -- (Update 119, the lag) the hourly lows read straight into two lists used again and again
        if FT.Feed and FT.Feed.HourLowsInto and FT.Feed.HourLowsInto(id, hourA, hourB) then
            -- (Update 128, scans feed the picture) the hours since the file's snapshot, from your scans, scans other
            -- Wolf users sent and live checks: each hour's lowest look joins the newest end, and the 24-hour window
            -- slides by as many (no /reload needed for "typical over a day" to move)
            local added = B.HoursSince(id, hourA)
            for _ = 1, added do
                if #hourA > 24 then hourB[#hourB + 1] = table.remove(hourA, 1) end
                if #hourB > 24 then table.remove(hourB, 1) end
            end
            c = { MedSorted(hourA), MedSorted(hourB) }
        end
        hourCache[id] = c
    end
    if not c then return nil end
    return c[1], c[2]
end
B.Typical = Typical

-- (Update 120, the memory) an item's last three weeks of lows, kept as a list from its first day ({ first = day,
-- low, low, false, ... }), not a table of day tables: the brain keeps ~2,600 of them
local lowCache = {}
local scratch = {}
local EMPTY_LOWS = { first = 0 }
local function Lows(id)
    local c = lowCache[id]
    if c == nil then
        c = false
        for k in pairs(scratch) do scratch[k] = nil end
        local from = FT.Day() - 21
        if FT.Feed and FT.Feed.LowsInto and FT.Feed.LowsInto(id, from, scratch) then
            local lo, hi
            for d in pairs(scratch) do
                if not lo or d < lo then lo = d end
                if not hi or d > hi then hi = d end
            end
            c = { first = lo }
            for d = lo, hi do c[d - lo + 1] = scratch[d] or false end
        end
        lowCache[id] = c
    end
    return c or nil
end
-- an item's low on a day (nil: none that day)
local function LowAt(lows, d)
    local v = lows and lows[d - lows.first + 1]
    return v or nil
end

local function LowsIn(lows, from, to)
    local t = {}
    for d = from, to do
        local v = LowAt(lows, d)
        if v then t[#t + 1] = v end
    end
    return t
end

-- price trend of the last days against the days before: +0.10 = 10% up
local function Trend(id)
    local lows = Lows(id)
    if not lows then return 0 end
    local today = FT.Day()
    local recent, before = Med(LowsIn(lows, today - 2, today)), Med(LowsIn(lows, today - 7, today - 4))
    return (recent and before) and recent / before - 1 or 0
end

-- (Update 128, scans feed the picture) what sells: Wolf's blended rate (what it saw sell, or the file's 7 days when
-- those cover more hours), the same the pages show
local function Rate(id)
    if FT.Sales and FT.Sales.Rate then return FT.Sales.Rate(id) end
    return FT.Feed and FT.Feed.Rate and FT.Feed.Rate(id)
end

-- (Update 128, calls that follow the price) where the price sits against normal, with a band so a call doesn't flip
-- on small moves: a dip is 10% under normal and stays a dip until the price is back within 5%; a spike is 15% over and
-- stays one until it's under 8% over. Remembered per item for the session.
local lastState = {}
function B.StateOf(id, dev)
    local st = dev <= -0.10 and "dip" or dev >= 0.15 and "spike" or "normal"
    local was = id and lastState[id]
    if was == "dip" and st == "normal" and dev <= -0.05 then st = "dip"
    elseif was == "spike" and st == "normal" and dev >= 0.08 then st = "spike" end
    if id then lastState[id] = st end
    return st
end

function B.Market(id, s)
    local now = s and s.price or FT.Price(id)
    local rate = Rate(id)
    local normal = rate and rate.sold >= 7 and rate.avgPrice or (s and s.avg)
    if not (now and normal and normal > 0) then return nil end
    local today = FT.Day()
    local lows = Lows(id) or EMPTY_LOWS
    local trend = Trend(id)
    -- buyers: the last three days' sales against the four before
    local vol
    local sd = FT.Feed and FT.Feed.SoldDays and FT.Feed.SoldDays(id)
    if sd then
        local days = {}
        for d in pairs(sd) do days[#days + 1] = d end
        table.sort(days)
        local a, b, na, nb = 0, 0, 0, 0
        for i = #days, 1, -1 do
            local k = #days - i
            if k < 3 then a, na = a + sd[days[i]], na + 1 elseif k < 7 then b, nb = b + sd[days[i]], nb + 1 end
        end
        if na > 0 and nb > 0 and b > 0 then vol = (a / na) / (b / nb) - 1 end
    end
    -- a normal day's swing, so a dip is a dip for this item
    local rets = {}
    for d = today - 10, today do
        local x, y = LowAt(lows, d), LowAt(lows, d - 1)
        if x and y and x > 0 and y > 0 then rets[#rets + 1] = abs(math.log(x / y)) end
    end
    local noise = #rets >= 4 and min(0.6, Med(rets) * 1.4) or 0.15
    local t24, t48 = Typical(id)
    local step = (t24 and t48 and min(t24, t48) >= normal * 1.06) and (t24 + t48) / 2 or nil
    local dev = now / normal - 1
    local m = { now = now, normal = normal, dev = dev, trend = trend, vol = vol, noise = noise, typical = t24 or now,
        perDay = rate and rate.perDay, step = step }
    -- (Update 128, calls that follow the price) when the price under the call was seen
    m.t = s and s.t or select(2, FT.Price(id))
    m.state = B.StateOf(id, dev)
    m.move = trend <= -0.07 and "falling" or trend >= 0.07 and "rising" or "flat"
    m.growing = trend >= 0.07 and (vol or 0) >= 0.10 and dev >= 0
    return m
end

---------------------------------------------------------------------------
-- What crafters pay and make
---------------------------------------------------------------------------
local function BuyPrice(m)
    local v = FT.VendorBuy and FT.VendorBuy(m)
    if v then return v end
    return Typical(m) or FT.Price(m)
end

local econCache = {}
function B.Econ(id)
    local c = econCache[id]
    if c ~= nil then return c or nil end
    c = false
    local rec = MadeFrom(id)
    if rec and rec.prof ~= "Mining" and rec.prof ~= "Enchanting" then
        local parts, tot, ok = {}, 0, true
        local on = max(rec.outputQty or 1, 1)
        for _, m in ipairs(rec.reagents) do
            local p = m.itemID and BuyPrice(m.itemID)
            if not p then ok = false break end
            local cost = p * (m.qty or 1) / on
            parts[#parts + 1] = { m.itemID, m.qty or 1, cost }
            tot = tot + cost
        end
        local sell = Typical(id) or FT.Price(id)
        if ok and tot > 0 and sell then
            local big = parts[1]
            for _, p in ipairs(parts) do if p[3] > big[3] then big = p end end
            -- last week's cost (its parts at last week's average sale)
            local wk, wok = 0, true
            for _, m in ipairs(rec.reagents) do
                local v = FT.VendorBuy and FT.VendorBuy(m.itemID)
                local r = Rate(m.itemID)
                local p = v or (r and r.avgPrice)
                if not p then wok = false break end
                wk = wk + p * (m.qty or 1) / on
            end
            c = { cost = tot, sell = sell, margin = sell - tot, pct = sell / tot - 1, parts = parts, big = big,
                week = wok and wk or nil }
        end
    end
    econCache[id] = c
    return c or nil
end

-- a drop that mostly comes from mobs (Elemental Fire): its recipe doesn't set its price
local function MostlyDropped(id)
    local src = FT.SRC and FT.SRC[id]
    if type(src) ~= "string" then return false end
    local d = src:match("d=([^;]*)")
    if not d then return false end
    for ch in d:gmatch(":(%d+)") do if tonumber(ch) >= 2000 then return true end end
    return false
end

---------------------------------------------------------------------------
-- The web: everything it's used for, how much each use eats and which way it's moving
---------------------------------------------------------------------------
local webCache = {}
function B.Web(id)
    local c = webCache[id]
    if c then return c end
    local out, seen = {}, {}
    for _, g in ipairs(UsedIn(id)) do
        local pid = g.output
        if not seen[pid] and pid ~= id then
            seen[pid] = true
            local r = Rate(pid)
            if r and r.sold >= 7 then
                local t = Trend(pid)
                out[#out + 1] = { id = pid, prof = g.prof, perDay = r.perDay * PerOne(g, id), trend = t,
                    dir = t >= 0.07 and "up" or t <= -0.07 and "down" or "flat" }
            elseif not Listed(pid) and pid >= 200000 then
                local nm = FT.Name(pid) or ""
                -- (77 hotfix) never GetItemInfo here: for an item the game hasn't loaded it asks the server, and the
                -- background warm-up asking about hundreds made the game say "You're doing that too much"
                local _, req = FT.ItemFacts(pid)
                if gear[pid] or raidish[pid] or nm:find("Flask") or (tonumber(req) or 0) >= 55
                    or (FT.Futures and FT.Futures.IsTier and FT.Futures.IsTier(pid)) then
                    out[#out + 1] = { id = pid, prof = g.prof, perDay = 0, trend = 0, dir = "future" }
                end
            end
        end
    end
    for _, p in ipairs(ProfList(id)) do out[#out + 1] = { prof = p, kind = "leveling", perDay = 0, dir = "flat", trend = 0 } end
    table.sort(out, function(a, b) return (a.perDay or 0) > (b.perDay or 0) end)
    c = out
    webCache[id] = c
    return c
end

---------------------------------------------------------------------------
-- The importance read
---------------------------------------------------------------------------
local function M(c) return FT.Money(c, "short") end

local Importance
-- (95.5) the read without a market (Invest asks it of every candidate at each redraw - over half a second with the
-- guide drawing every row): kept until the brain is worked out again or the day turns
local impCache, impDay = {}, nil
function B.Importance(id, mk)
    if mk ~= nil then return Importance(id, mk) end
    local day = FT.Day()
    if impDay ~= day then impCache, impDay = {}, day end
    local c = impCache[id]
    if not c then
        c = Importance(id, nil)
        impCache[id] = c
    end
    return c
end
function B.ForgetImportance() impCache = {} end
Importance = function(id, mk)
    if not raid then Build() end -- (asked before any call: Wolf Beta has no calls)
    local KB = FT.BRAIN_KB or {}
    local why, tags = {}, {}
    local score, steady, conf = 0, 0, 0
    local today = FT.Day()
    local opens = FT.FUTURES and FT.FUTURES.opens
    local toEvent = opens and (FT.Day(opens) - today) or 99
    local function Ramp()
        if toEvent > 28 then return 0.3 end
        if toEvent > 14 then return 0.5 + 0.5 * (28 - toEvent) / 14 end
        if toEvent >= 0 then return 1 end
        if toEvent >= -14 then return 0.6 end
        return -0.5
    end
    local r = raid[id]
    local rep = KB.replaced and KB.replaced[id]
    if r then
        local s = min(1, 0.35 + r.w * 0.7) * Ramp()
        why[#why + 1] = toEvent >= 0 and string.format(L["raiders use it, raids in %d days"], toEvent) or L["raiders use it"]
        if rep then
            s = s * rep.share
            why[#why + 1] = L["new flasks share its job in the new raids"]
            tags[#tags + 1] = "split"
        end
        score = score + s
        conf = max(conf, r.conf)
        tags[#tags + 1] = "raid"
    end
    local pr = pressure[id] or 0
    if pr >= 0.12 and not r then
        score = score + min(1, pr * 1.2) * 0.7 * Ramp()
        why[#why + 1] = L["goes into raid potions and flasks"]
        conf = max(conf, 0.6)
        tags[#tags + 1] = "input"
    end
    local b = burn[id] or 0
    if b >= 40 then
        steady = steady + min(0.6, 0.2 + b / 600)
        why[#why + 1] = string.format(L["levelers use it (%s)"], table.concat(ProfList(id), ", "))
        conf = max(conf, 0.75)
        tags[#tags + 1] = "staple"
    end
    if FT.TURNINS and FT.TURNINS[id] then
        steady = steady + 0.1
        -- (Update 81) with who and how many, when the turn-ins study knows
        local ti = FT.TurnIns and FT.TurnIns.For(id)
        why[#why + 1] = ti and string.format(L["%s hands in %d at a time"], ti[1].who, ti[1].per) or L["reputation grinders hand it in"]
        conf = max(conf, 0.6)
        tags[#tags + 1] = "turnin"
    end
    -- (Update 81) Craftsman's Writs: orders for this item, sold on the auction house
    local writs, writDay
    if FT.TurnIns then writs, writDay = FT.TurnIns.Writs(id) end
    if writs then
        writDay = writDay or 0
        steady = steady + (writDay >= 1 and 0.15 or 0.05)
        why[#why + 1] = writDay >= 1 and string.format(L["Craftsman's Writs ask for it (%s sell a day)"], FT.Num(math.floor(writDay + 0.5)))
            or L["a Craftsman's Writ asks for it"]
        conf = max(conf, 0.5)
        tags[#tags + 1] = "writ"
    end
    -- (Update 80) the cheapest fill of a Waylaid Crate: crate fillers buy it, up to where the next fill is cheaper
    local crate = FT.Crates and FT.Crates.Fill and FT.Crates.Fill(id)
    if crate and crate.gap and crate.gap >= 0.25 then
        steady = steady + (crate.signal and 0.25 or 0.08)
        why[#why + 1] = string.format(L["the cheapest fill for %s crates"], L[crate.name])
        conf = max(conf, crate.signal and 0.6 or 0.45)
        tags[#tags + 1] = "crate"
    else
        crate = nil
    end
    -- (Update 80) the raid crafts (tier pieces, raid epics, relics): every one takes Malleable Essence from the raids, so
    -- their demand starts the day the raids open - stock before, sell into the first two weeks, normal after
    local tierUse = FT.Futures and FT.Futures.TierUse and FT.Futures.TierUse(id)
    local tierUp
    if tierUse and tierUse.n >= 3 then
        local w = min(1, tierUse.n / 20)
        if toEvent >= 0 then
            score = score + 0.08 + 0.14 * w
            why[#why + 1] = string.format(L["%d raid crafts take it, from the day the raids open"], tierUse.n)
            tierUp = tierUse.n >= 5
        elseif toEvent >= -14 then
            score = score + 0.2 * w
            why[#why + 1] = string.format(L["%d raid crafts take it, and the raids are open"], tierUse.n)
        end
        steady = steady + 0.1 * w
        if tierUse.capped then why[#why + 1] = L["a cooldown caps how much of it gets made"] end
        conf = max(conf, tierUse.capped and 0.6 or 0.5)
        tags[#tags + 1] = "tier"
    else
        tierUse = nil
    end
    if KB.skillSkip and KB.skillSkip[id] then
        steady = steady + 0.25
        why[#why + 1] = L["miners smelt it to skill up"]
        conf = max(conf, 0.6)
        tags[#tags + 1] = "skill"
    end
    local sub = KB.substitutes and KB.substitutes[id]
    local weaker = sub and sub.wins == "other"
    if weaker then
        score = score * 0.3
        why[#why + 1] = string.format(L["players buy %s instead"], FT.Name(sub.other) or "?")
        tags[#tags + 1] = "weaker"
    end
    if byproduct[id] and not r and pr < 0.12 then
        why[#why + 1] = L["levelers keep making it"]
        conf = max(conf, 0.7)
        tags[#tags + 1] = "byproduct"
    end
    -- its web, weighed by how much each use eats
    local web = B.Web(id)
    local tot, up, down, waiting = 0, 0, 0, {}
    for _, w in ipairs(web) do
        tot = tot + (w.perDay or 0)
        if w.dir == "up" then up = up + w.perDay elseif w.dir == "down" then down = down + w.perDay end
        if w.dir == "future" and not (feeds[id] and feeds[id][w.id]) then waiting[#waiting + 1] = w.id end
    end
    if tot > 0 and up / tot >= 0.35 then
        score = score + 0.15 * min(1, (up / tot) / 0.6)
        why[#why + 1] = string.format(L["%d%% of its recipe use is rising"], floor(up / tot * 100 + 0.5))
        tags[#tags + 1] = "pull"
    elseif tot > 0 and down / tot >= 0.5 then
        score = score - 0.1
        why[#why + 1] = string.format(L["%d%% of its recipe use is falling"], floor(down / tot * 100 + 0.5))
    end
    -- what crafters make on it
    local ec = not MostlyDropped(id) and B.Econ(id) or nil
    if ec then
        why[#why + 1] = string.format(ec.margin >= 0 and L["crafters make %s on one (cost %s)"] or L["crafters lose %s on one (cost %s)"],
            M(abs(ec.margin)), M(ec.cost))
        if ec.week and ec.cost > ec.week * 1.15 and ec.pct < 0.25 then
            score = score + 0.15
            why[#why + 1] = L["its parts got pricier: it needs a higher price"]
            tags[#tags + 1] = "squeeze"
        end
        if ec.pct < -0.05 and weaker then
            why[#why + 1] = L["cheap for a reason: few want the weaker one"]
        elseif ec.pct < -0.05 then
            local good = 0
            for _, g in ipairs(UsedIn(ec.big[1])) do
                if g.output ~= id then
                    local r2 = Rate(g.output)
                    local e2 = r2 and r2.sold >= 14 and B.Econ(g.output)
                    if e2 and e2.pct > 0 then good = good + 1 end
                end
            end
            if good > 0 then
                score = score + 0.4
                why[#why + 1] = string.format(L["sells under its cost, and %s pays elsewhere: not a real price"], FT.Name(ec.big[1]) or "?")
                tags[#tags + 1] = "undercost"
            else
                score = score + 0.1
            end
            conf = max(conf, 0.6)
        elseif ec.pct >= 0.6 and score < 0.3 then
            score = score - 0.3
            why[#why + 1] = L["crafters will undercut it"]
            conf = max(conf, 0.6)
            tags[#tags + 1] = "overcost"
        end
    end
    -- an upside nobody can price yet
    local upside
    local newmeta = {}
    for via in pairs(feeds[id] or {}) do if via >= 200000 and raidish[via] then newmeta[#newmeta + 1] = via end end
    if #newmeta > 0 or #waiting > 0 then
        upside = true
        why[#why + 1] = string.format(L["goes into new %s: could go higher"], FT.Name(newmeta[1] or waiting[1]) or "?")
    elseif id >= 200000 then
        upside = true
        why[#why + 1] = L["new in Forever: no history to lean on"]
        conf = conf * 0.6
    end
    -- (Update 80) crates filling again: an upside (sells wait, a cheap one is a small buy)
    if crate and crate.signal then upside = true end
    -- (Update 80) raid crafts ahead: not one to dump before the raids
    if tierUp then upside = true end
    if KB.cornerable and KB.cornerable[id] then conf = conf * 0.7 end
    local role = r or pr >= 0.12 or b >= 40 or (FT.TURNINS and FT.TURNINS[id]) or (KB.skillSkip and KB.skillSkip[id]) or crate or tierUse
    if not role then
        return { dir = "none", score = 0, conf = 0, why = why, tags = tags, upside = upside }
    end
    if (rep or weaker) and score >= 0.3 then score = 0.29 end
    local d = score >= 0.3 and "up" or (score + steady * 0.5 <= -0.25) and "down" or "steady"
    return { dir = d, score = score + steady * 0.5, conf = min(conf, 1), why = why, tags = tags, upside = upside,
        cornerable = KB.cornerable and KB.cornerable[id], toEvent = toEvent }
end

local function Has(t, k) for _, v in ipairs(t) do if v == k then return true end end return false end

---------------------------------------------------------------------------
-- Reconcile: the study's table
---------------------------------------------------------------------------
-- tags (rule names for the scorecard) and their plain words (what the player reads)
local PLAIN = {
    raidprep = "raids soon", raiddip = "raids soon, cheap now", input = "goes into raid potions", inputdip = "raid potions need it",
    undercost = "cheaper than it costs to make", stapledip = "levelers need it, cheap now", staple = "levelers need it",
    split = "new flasks share its job", pricedin = "already up a lot", upside = "could go higher", pushed = "pricier than usual",
    growing = "buyers keep coming", realbuyers = "up, and people are buying", fair = "fair price", noedge = "nothing to do",
    swing = "normal ups and downs", byproduct = "levelers keep making it", overcost = "crafters will undercut",
    cheapbet = "cheap, could go higher", fading = "demand is fading",
    tier = "raid crafts need it", tierdip = "raid crafts need it, cheap now",
    recipebet = "waiting on a recipe nobody has found, cheap now", recipewait = "waiting on a recipe nobody has found",
    dip = "under its usual, and dips like this come back",
    highsell = "over its usual, and highs like this fall back",
    webup = "what it's made from or into is rising: it usually follows", webdown = "what it's made from is falling: it usually follows",
}
B.PLAIN = PLAIN

function B.Reconcile(imp, mk)
    local d, s, dev = imp.dir, mk.state, mk.dev
    local small = imp.cornerable or imp.conf < 0.5
    local o = { verdict = "HOLD", size = "", tag = "fair" }
    local first = imp.tags[1]
    local main = (first == "raid" or first == "split") and "raidprep" or Has(imp.tags, "tier") and "tier" or "input"
    if d == "up" then
        if s == "spike" and dev >= 0.30 then
            o.verdict, o.tag = "WAIT", "pricedin"
        elseif s == "spike" then
            o.verdict, o.size, o.tag = "BUY", "small", main
        elseif s == "dip" or mk.move == "falling" then
            o.verdict, o.size, o.tag = "BUY", small and "half" or "full", s == "dip" and (main == "raidprep" and "raiddip" or main == "tier" and "tierdip" or "inputdip") or main
        else
            o.verdict, o.size, o.tag = "BUY", small and "half" or "small", main
        end
    elseif d == "steady" then
        if Has(imp.tags, "undercost") and imp.score >= 0.3 and s ~= "spike" then
            o.verdict, o.size, o.tag = "BUY", "half", "undercost"
        elseif s == "dip" and Has(imp.tags, "staple") then
            o.verdict, o.size, o.tag = "BUY", "half", "stapledip"
        elseif s == "dip" then
            o.verdict, o.tag = "HOLD", "noedge"
        elseif s == "spike" and imp.upside then
            o.verdict, o.tag = "HOLD", "upside"
        elseif s == "spike" and Has(imp.tags, "split") then
            o.verdict, o.tag = "SELL", "split"
        elseif s == "spike" then
            -- real buyers behind a spike: buy a few and hold until it proves itself (kept climbing, 67% in 10 days)
            o.verdict, o.size, o.tag = "BUY", "small", mk.growing and "growing" or "realbuyers"
        end
    elseif d == "down" then
        if s == "dip" then o.verdict, o.tag = "HOLD", "fading"
        else o.verdict, o.tag = "SELL", Has(imp.tags, "overcost") and "overcost" or "fading" end
    else
        -- no known buyer: the market alone (spikes like that fell back 74% of the time; a dip alone is a coin flip)
        if s == "spike" then o.verdict, o.tag = "SELL", "pushed" else o.verdict, o.tag = "HOLD", "noedge" end
    end
    if o.verdict == "BUY" and (o.tag == "input" or o.tag == "inputdip" or o.tag == "tier" or o.tag == "tierdip") and not mk.growing then o.size = "small" end
    if o.verdict == "BUY" and mk.growing then
        o.growing = true
        if o.size == "small" or o.size == "" then o.size = "half" end
    end
    if o.verdict == "SELL" and imp.upside then o.verdict, o.tag = "HOLD", "upside" end
    if Has(imp.tags, "byproduct") and (o.verdict == "BUY" or o.verdict == "SELL") then o.verdict, o.size, o.tag = "HOLD", "", "byproduct" end
    -- a move inside its normal daily swing isn't a dip or a spike
    if (o.verdict == "BUY" or o.verdict == "SELL") and d ~= "up" and s ~= "normal" and abs(dev) < mk.noise * 0.8 then
        o.verdict, o.size, o.tag = "HOLD", "", "swing"
    end
    return o
end

---------------------------------------------------------------------------
-- Why is it up? There's almost always a reason for a spike
---------------------------------------------------------------------------
function B.SpikeReason(id, imp, mk)
    local r = {}
    if Has(imp.tags, "raid") and (imp.toEvent or 99) <= 21 then r[#r + 1] = L["raids are close"] end
    if Has(imp.tags, "input") and (imp.toEvent or 99) <= 21 then r[#r + 1] = L["raid potions need it"] end
    if Has(imp.tags, "pull") then r[#r + 1] = L["a recipe it goes into is rising"] end
    if Has(imp.tags, "squeeze") then r[#r + 1] = L["its parts got pricier"] end
    if Has(imp.tags, "turnin") then r[#r + 1] = L["reputation grinders"] end
    if Has(imp.tags, "crate") then r[#r + 1] = L["crate fillers"] end
    if Has(imp.tags, "tier") then r[#r + 1] = L["stocking for raid crafts"] end
    if imp.upside then r[#r + 1] = L["stocking for new recipes"] end
    if (mk.vol or 0) >= 0.3 then r[#r + 1] = string.format(L["buyers up %d%% this week"], floor(mk.vol * 100 + 0.5)) end
    if #r == 0 then return L["no reason found: spikes like this usually fall back"] end
    return table.concat(r, ", ")
end

---------------------------------------------------------------------------
-- The call
---------------------------------------------------------------------------
local callCache, callDay = {}, nil
local function Invalidate()
    wipe(callCache); wipe(hourCache); wipe(lowCache); wipe(econCache); wipe(webCache)
    B.ForgetImportance()
end
B.Invalidate = Invalidate

-- (Update 128, calls that follow the price) a call is the fast part: where today's price sits against the item's
-- picture (its normal, trend, sales, who buys it - the slow part, read from the hourly file and kept). A new price for
-- an item forgets that item's call, and the calls of what it goes into (their cost moved), so the next ask works them
-- out again on the new price. The slow part is redone only when its own inputs change: a new hourly file, a new day.
local function ForgetItem(id)
    if not id then return end
    local l = FT.Hist and FT.Hist.Latest and FT.Hist.Latest(id)
    if l and not l.gone then B.NoteHour(id, l.t, l.p) end
    callCache[id] = nil
    econCache[id] = nil
    hourCache[id] = nil -- (its hours since the file moved too)
    for _, g in ipairs(UsedIn(id)) do
        if g.output then callCache[g.output] = nil; econCache[g.output] = nil end
    end
end
B.ForgetItem = ForgetItem
local function CallsChanged() FT.Debounce("brainChanged", 2, function() FT.Fire("FT_BRAIN_READY") end) end

-- worked out ahead, a little each frame, so the lists that ask hundreds of calls open at once
local warming
local function Warm()
    if warming or not (FT.An and FT.An.Stats) then return end
    warming = true
    local function Calls()
        local ids = B.Candidates()
        FT.Job("brain", #ids, function(k) local id = ids[k]; B.Call(id, FT.An.Stats(id)) end,
            function() warming = false; FT.Fire("FT_BRAIN_READY") end, 2)
    end
    -- (Update 119, the lag) one call reads dozens of other items (what it goes into, what it's made of): read
    -- each of those first, one a step, so no call does that reading in a single frame (calls of 30-100 ms)
    local function Prime()
        -- (a new day's first call would wipe what's read here: the day is set now)
        local today = FT.Day()
        if callDay ~= today then Invalidate(); callDay = today end
        local ids, seen = {}, {}
        local function Add(x) if x and not seen[x] then seen[x] = true; ids[#ids + 1] = x end end
        local function AddMats(x)
            local rec = MadeFrom(x)
            if rec then for _, m in ipairs(rec.reagents) do Add(m.itemID) end end
        end
        for _, id in ipairs(B.Candidates()) do
            Add(id)
            AddMats(id)
            for _, g in ipairs(UsedIn(id)) do Add(g.output); AddMats(g.output) end
        end
        FT.Job("brain:read", #ids, function(k) local x = ids[k]; Lows(x); Typical(x); Rate(x) end,
            function() C_Timer.After(0, Calls) end, 2)
    end
    -- (95.14, Jay: "smooth it all") what the candidates are made from, ahead of them a little each frame: which
    -- recipes nobody has found yet (every recipe asked once, ~60 ms in one frame 12 s after login), then the
    -- recipe tables in a frame of their own
    local recipes = FT.Intel and FT.Intel.On and FT.Intel.On("bets") and FT.Craft and FT.Craft.AllRecipes and FT.Craft.AllRecipes() or {}
    FT.Job("brain:prep", #recipes, function(k) FT.Intel.Unfound(recipes[k]) end, function()
        C_Timer.After(0, function()
            if not raid then Build() end
            C_Timer.After(0, Prime)
        end)
    end, 2)
end
B.Warm = Warm
FT.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(12, Warm) end)
-- a new hourly file (read at login or /reload): the slow part too. Any other scan: only what its prices changed
FT.On("FT_SCAN_DONE", function(mode)
    if mode == "feed" then Invalidate(); FT.Debounce("brainWarm", 3, Warm) end
end)
FT.On("FT_LOGIN", function() if FT.Hist and FT.Hist.TakeChanged then FT.Hist.TakeChanged("brain") end end)
FT.On("FT_PRICES_CHANGED", function(src)
    if src == "vendor" or src == "clear" then Invalidate(); CallsChanged() return end
    if not (FT.Hist and FT.Hist.TakeChanged) then return end
    local changed, n, all = FT.Hist.TakeChanged("brain")
    if all then
        -- (a whole market came in: every call again, worked out ahead a little each frame as at login; each item's
        -- hour noted first)
        if FT.Hist.EachSince then FT.Hist.EachSince(time() - 3600, function(x, p, _, t) B.NoteHour(x, t, p) end) end
        wipe(callCache); wipe(econCache); wipe(hourCache)
        FT.Debounce("brainWarm", 3, Warm)
        return
    else
        if n == 0 then return end
        for id in pairs(changed) do ForgetItem(id) end
    end
    CallsChanged()
end)
-- (the auction house checked one item: its call, at once)
FT.On("FT_LIVE_UPDATED", function(id) if id then ForgetItem(id); CallsChanged() end end)

local SIZE_STR = { full = 3, half = 2, small = 1 }
-- (Update 85.1) the brain's reasons that didn't pay on their own (the backtest: a recipe nobody has found +0% three
-- days on, 26% up; raid crafts need it +1%, 47% - the market around them +6-8%): a BUY only when it's also a dip
local WEAK_BUY = { recipebet = true, tier = true, realbuyers = true }

-- { verdict BUY/SELL/HOLD/WAIT, size, tag (scorecard rule), act (price to act at), entry (a buy-in price when holding),
--   have / none (the call said to who has it and who doesn't), say (the plain line), why { short reasons } }
function B.Call(id, s)
    if not id then return nil end
    local today = FT.Day()
    if callDay ~= today then Invalidate(); callDay = today end
    local c = callCache[id]
    if c ~= nil then return c or nil end
    if not raid then Build() end
    c = false
    if FT.VendorItem and FT.VendorItem(id) then
        c = { verdict = "SKIP", tag = "vendor", say = L["Sold by vendors"], why = {}, have = L["Sell"], none = L["Skip"] }
        callCache[id] = c
        return c
    end
    local mk = B.Market(id, s)
    if mk then
        local imp = B.Importance(id, mk)
        local stepped
        if imp.dir == "up" and mk.step and mk.step > mk.normal * 1.08 then
            -- a raid item that stepped up and held: last week's price won't come back this close to raids
            stepped = mk.normal
            mk.normal = mk.step
            mk.dev = mk.now / mk.normal - 1
            mk.state = B.StateOf(id, mk.dev)
        end
        local o = B.Reconcile(imp, mk)
        -- the floor check: an upside nobody can price, sitting near what it costs to make (or its three-week low)
        local entry
        if imp.upside and o.verdict ~= "BUY" then
            local ec = B.Econ(id)
            local fl = ec and ec.cost
            if not fl then
                local lows = Lows(id)
                local t = lows and LowsIn(lows, today - 21, today - 1)
                if t and #t > 0 then
                    table.sort(t)
                    local wk = Med(LowsIn(lows, today - 7, today - 1))
                    fl = wk and wk > 0 and t[1] * (mk.normal / wk) or nil
                end
            end
            if fl and fl > 0 then
                if mk.typical / fl - 1 <= 0.12 then
                    o.verdict, o.size, o.tag = "BUY", "small", "cheapbet"
                    o.act = fl * 1.08
                else
                    entry = fl * 1.08
                end
            end
        end
        -- (Update 82) waiting on a recipe nobody has found yet (Extra\Logic14.lua): a small bet at its floor, and never a
        -- sell at the bottom of a fall that has a buyer coming
        local bet = FT.Bets and FT.Bets.For(id)
        if bet and bet.score >= 0.04 then
            if bet.buy and o.verdict ~= "BUY" then
                o.verdict, o.size, o.tag = "BUY", "small", "recipebet"
                o.act = bet.act
            elseif o.verdict == "SELL" or o.verdict == "WAIT" or (o.verdict == "HOLD" and (o.tag == "fading" or o.tag == "noedge" or o.tag == "fair")) then
                o.verdict, o.size, o.tag = "HOLD", "", "recipewait"
            end
            table.insert(imp.why, 1, bet.why)
        else
            bet = nil
        end
        -- (Update 83) the living web (Extra\UI8.lua): a strong pull through the routes that have earned it - don't sell
        -- into a rise its makers are carrying, don't buy ahead of a fall its materials started
        local web = FT.Web and FT.Web.Signal(id)
        if web and not bet then
            if web.score >= 0.3 and o.verdict == "SELL" and mk.state ~= "spike" then
                o.verdict, o.size, o.tag = "HOLD", "", "webup"
            elseif web.score <= -0.2 and o.verdict == "BUY" and o.size ~= "full" then
                o.verdict, o.size, o.tag = "WAIT", "", "webdown"
                o.act = nil
            end
            if web.why[1] and math.abs(web.score) >= 0.1 then table.insert(imp.why, 1, web.why[1]) end
        end
        -- (Update 85.1) the brain buys at a price, not on a reason alone. Every release was scored on the days with
        -- full sales data (Nov 25-30): 77's brain did best; 82's recipe bets were where it slipped (0% three days on,
        -- 26% up), with raid crafts need it (+1%) and up, and people are buying - the market around them was +6-8%.
        -- So those reasons buy only on a dip; a dip the rulebook would buy (Update 76) is a BUY too, bigger with the
        -- brain's reasons behind it; a reason without a price waits for one.
        local st = s or (FT.An and FT.An.Stats and FT.An.Stats(id))
        local dipRule, dipWhy, dipStr
        if FT.An and FT.An.DipBuy and FT.S.dipFirst ~= false then dipRule, dipWhy, dipStr = FT.An.DipBuy(st) end
        local wantTag -- (the reason it was wanted, kept on the call)
        if o.verdict == "BUY" and WEAK_BUY[o.tag] and not dipRule and FT.S.dipFirst ~= false then
            wantTag = o.tag
            local at = o.act or (mk.normal * ((mk.state == "spike") and 0.95 or 0.92))
            o.verdict, o.size, o.act, o.growing = "HOLD", "", nil, nil
            if not entry or at < entry then entry = at end
            -- (85.5) a buyer ahead but no dip: STOCK - pick it up when it dips (recipe bets don't: they didn't pay)
            if wantTag ~= "recipebet" then o.stock = true end
        elseif dipRule and o.verdict ~= "BUY" and imp.dir ~= "down" then
            o.verdict, o.size, o.tag, o.dip = "BUY", ((dipStr or 1) >= 3) and "half" or "small", "dip", dipWhy
            o.act = mk.now
            entry = nil
        elseif dipRule and o.verdict == "BUY" then
            -- a dip with a reason behind it: the best buy there is
            o.dip = dipWhy
            if o.size == "small" or o.size == "" then o.size = "half" end
        end
        if o.dip then table.insert(imp.why, 1, o.dip) end
        -- (Update 85.1) and the rulebook's sells: a high the rulebook would sell, with no buyer ahead to hold it for,
        -- is a sell (scored: -7% three days on while the market rose)
        if (o.verdict == "HOLD" or o.verdict == "WAIT") and imp.dir ~= "up" and not imp.upside and not bet
            and FT.S.dipFirst ~= false and FT.An and FT.An.RulebookSell then
            local sk, swhy = FT.An.RulebookSell(st)
            if sk then
                o.verdict, o.size, o.tag = "SELL", "", "highsell"
                table.insert(imp.why, 1, swhy)
            end
        end
        -- (Update 85.5, Jay) STOCK: worth building a position in over time - a steady buyer (a fair price with
        -- demand, raid crafts, raid potions ahead) but no dip today. The call is a pickup price where its dips come
        -- back (10% under its normal); at that price it's a BUY. For who holds it, it's the "buy more" a holder
        -- wants instead of HOLD. (Scored: these items at today's price went nowhere - the edge is the pickup price)
        if o.verdict == "HOLD" and (o.tag == "fair" or o.stock) then
            o.verdict, o.size, o.stock = "STOCK", "", true
            o.act = math.floor(mk.normal * 0.90)
            entry = o.act
        end
        -- (Update 91, the lab: tools/study/lab) a small BUY was a coin flip - right 49% of 33,679 calls over 12 houses,
        -- -0.7% after the cut, Dec 1-3. It's a watch now: why it's interesting stays, no buy and no button
        if o.verdict == "BUY" and o.size == "small" and FT.S.smallBuys ~= true then
            o.verdict, o.size, o.watch = "WAIT", "", true
            o.act = nil
            table.insert(imp.why, 1, L["worth watching, not a buy yet: calls this weak were right about half the time"])
        end
        if o.verdict == "BUY" and not o.act then
            local target = mk.normal * ((imp.dir == "up") and ((imp.toEvent or 99) <= 14 and 1.05 or 0.97) or 0.90)
            o.act = mk.state == "dip" and mk.now or min(mk.now, target)
        elseif o.verdict == "SELL" then
            o.act = max(mk.now, mk.normal)
        end
        local why = {}
        for i = 1, min(3, #imp.why) do why[i] = imp.why[i] end
        if mk.state == "spike" or (mk.move == "rising" and mk.dev > 0.05) then
            why[#why + 1] = L["why it's up: "] .. B.SpikeReason(id, imp, mk)
        end
        if stepped then why[#why + 1] = string.format(L["stepped up from %s and held: %s is normal now"], M(stepped), M(mk.normal)) end
        local verb = ({ BUY = o.size == "small" and L["Buy a few"] or L["Buy"], SELL = L["Sell"], WAIT = L["Not now"], HOLD = L["Keep"],
            STOCK = L["Stock up"] })[o.verdict]
        -- (Update 128, Jay: "Buy under shows same info as the normal price and price on the right") a price goes in the
        -- words only when it's a target away from today's (a pickup price under it, a sell price over it). Buying or
        -- selling at today's price says where that price sits against normal instead: the row prints both numbers
        local price, where = "", nil
        if (o.verdict == "BUY" or o.verdict == "STOCK") and o.act and o.act < mk.now * 0.995 then
            price = " " .. L["under"] .. " " .. M(o.act)
        elseif o.verdict == "SELL" and o.act and o.act > mk.now * 1.005 then
            price = " " .. L["at"] .. " " .. M(o.act) .. " " .. L["or more"]
        elseif o.verdict == "BUY" or o.verdict == "SELL" or o.verdict == "STOCK" then
            local pc = floor(abs(mk.dev) * 100 + 0.5)
            where = mk.dev <= -0.03 and string.format(L["%d%% under normal"], pc)
                or mk.dev >= 0.03 and string.format(L["%d%% over normal"], pc) or L["at its normal price"]
        end
        local plain = L[PLAIN[o.tag] or o.tag]
        -- (the reason no longer repeats which side of normal it is: the line just said)
        if where and o.tag == "dip" then plain = L["dips like this come back"]
        elseif where and o.tag == "highsell" then plain = L["highs like this fall back"]
        elseif where then plain = plain:gsub(", " .. L["cheap now"] .. "$", "") end
        if o.tag == "dip" and imp.tags[1] and imp.dir == "up" then plain = plain .. ", " .. L["and it has buyers ahead"] end
        -- (Update 128) how old the price under the call is, once it's over an hour: the call is as good as that price
        local ageBit = ""
        if mk.t and time() - mk.t >= 3600 then ageBit = "  ·  " .. string.format(L["price seen %s"], FT.Ago(mk.t)) end
        -- (85.4, Jay) HOLD says when to sell: at the price its spikes reach (15% over its normal)
        local sellAt = math.floor(mk.normal * 1.15)
        local holdWord = string.format(L["Hold, sell at %s or more"], M(sellAt))
        local have = ({ BUY = L["Add more"], SELL = L["Sell"], WAIT = holdWord, HOLD = holdWord,
            STOCK = string.format(L["Stock: pick up more under %s"], M(o.act or mk.normal)) })[o.verdict]
        local none = ({ BUY = o.size == "small" and L["Buy a few"] or L["Buy"], SELL = L["Don't buy"], WAIT = L["Not now"],
            HOLD = L["Not now"], STOCK = string.format(L["Stock up under %s"], M(o.act or mk.normal)) })[o.verdict]
        -- (Update 85.3, Jay) the price to get in at, said as one: "Buy under X" (no tag over it now, so it can't read
        -- as a contradiction; 85.1-85.2's "Wait for X or less" lost the entry price feel)
        if entry and o.verdict ~= "BUY" and o.verdict ~= "STOCK" then none = string.format(L["Buy under %s"], M(entry)) end
        -- (Update 81) the Outlook rides along (the item page shows it); a holder of something likely to come back
        -- down - no reason ahead to hold it for - is told to sell some
        local ol = FT.Outlook and FT.Outlook.For(id)
        if ol then
            if (o.verdict == "HOLD" or o.verdict == "WAIT") and ol.lean == "down" and ol.conf == "likely" and ol.move <= -0.2
                and not imp.upside and not (imp.dir == "up") and not bet then
                have = L["Sell some"]
            end
        end
        c = { verdict = o.verdict, size = o.size, tag = o.tag, act = o.act, entry = entry, have = have, none = none,
            say = verb .. price .. "  ·  " .. (where and (where .. "  ·  ") or "") .. plain .. ageBit, plain = plain,
            t = mk.t, where = where, why = why, imp = imp, market = mk,
            strength = SIZE_STR[o.size] or 1, rule = "b_" .. o.tag, outlook = ol, paths = web and web.paths or nil, want = wantTag, dip = o.dip,
            -- (85.4) the price to get in at, for an OVERPRICED call: its entry, else its normal price
            under = math.floor(entry or mk.normal), sellAt = sellAt }
    end
    callCache[id] = c
    -- (Update 83) a BUY is remembered: a buy that follows it is Wolf's, and Wolf tells you when to get out
    if c and c.verdict == "BUY" and FT.Trust then FT.Trust.Said(id) end
    return c or nil
end

-- (Update 77) what's worth a look for an investor: every material the leveling routes burn, what raid potions and
-- flasks are made of, turn-ins and smelting skill-ups (ids)
function B.Candidates()
    if not raid then Build() end
    local out, seen = {}, {}
    local function Add(id) if id and not seen[id] then seen[id] = true; out[#out + 1] = id end end
    for id, n in pairs(burn) do if n >= 10 then Add(id) end end
    for id, v in pairs(pressure) do if v >= 0.12 then Add(id) end end
    for id in pairs(FT.TURNINS or {}) do Add(id) end
    for id in pairs((FT.BRAIN_KB or {}).skillSkip or {}) do Add(id) end
    -- (Update 82) what recipes nobody has found yet are made of
    if FT.Bets then for _, id in ipairs(FT.Bets.Mats()) do Add(id) end end
    return out
end

-- the professions whose leveling routes use it ({ name = true })
function B.Profs(id)
    if not raid then Build() end
    return burnProf[id] or {}
end

-- the brain's call as the engine's signal kinds: for who doesn't have it (buying side) and who does (selling side)
local NOT_HELD = { BUY = "BUY", SELL = "EXPENSIVE", WAIT = "WATCH", HOLD = "FAIR", SKIP = "NONE", STOCK = "STOCK" }
-- (Update 85.1, Jay) a BUY is a BUY to a holder too: "keep" never stopped anyone adding more
-- (85.5, Jay) holding with nothing to do isn't a call: OWN (no word - the position shows instead); STOCK: buy more
local HELD = { BUY = "BUY", SELL = "SELL", WAIT = "OWN", HOLD = "OWN", SKIP = "NONE", STOCK = "STOCK" }
function B.Kinds(c)
    return NOT_HELD[c.verdict] or "FAIR", HELD[c.verdict] or "HOLD"
end

-- the scorecard: a brain rule's call was right when... (p: the price called at, later: 5-9 days on)
local BRAIN_BUY = { raidprep = true, raiddip = true, input = true, inputdip = true, tier = true, tierdip = true, undercost = true, stapledip = true, recipebet = true,
    growing = true, realbuyers = true, cheapbet = true, dip = true }
local BRAIN_SELL = { split = true, pushed = true, overcost = true, fading = true, highsell = true }
function B.Right(rule, p, later)
    local t = rule:match("^b_(.+)")
    if not t then return nil end
    if BRAIN_BUY[t] then return later >= p * 1.03 end
    if BRAIN_SELL[t] then return later <= p end
    if t == "pricedin" then return later < p * 1.03 end
    if t == "webup" then return later >= p end
    if t == "webdown" then return later <= p end
    return nil
end
