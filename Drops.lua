local _, FT = ...
local L = FT.L

-- Drops, Dungeons and the farm logic (v0.55, the rules from the farm study in v0.56), for Make gold > Farm it
-- and the Where to farm window.
-- What a kill is worth: a mob's coin and vendor loot (its floor) plus what it drops that trades, at today's prices.
-- Steady: the floor and anything that comes 5%+ of kills or is worth under 2g; jackpot: the rarer valuable drops,
-- always shown apart, never inside the steady number. A pace: ~90 kills an hour (30 for elites), capped by the
-- spawns and their respawn.
-- Drops lists targeted farms only: no world drops (a pool any mob of the level rolls), no summoned or event mobs,
-- nothing above level 60 (61 for elites); rare spawns say so.
local D = {}
FT.Drops = D

local MIN_PRICE = 10000                       -- worth farming for: a gold or more
local MAX_ROWS = 120
local GROUP = 5
local RUNS_AN_HOUR = 5                        -- a dungeon resets five times an hour
local JACKPOT, JACKPOT_P = 20000, 0.05        -- 2g+ and under 5% of kills: a jackpot
-- kills an hour of ONE kind of mob, at your level. (Update 128, a player: "it always assumes perfect conditions...
-- Dark Casters share a spawn with like 4 other enemies... I probably am able to kill 2-3 every 5 mins") one kind of
-- mob, not every mob in the area: about one every two minutes (30 an hour), an elite one every five (12), and never
-- more than half its spawns come back for you (other players tag the rest)
local PACE, PACE_ELITE = 30, 12
local SPAWN_SHARE = 0.5
-- the raids and battlegrounds: not a farm
local NOT_A_FARM = {
    ["Molten Core"] = true, ["Blackwing Lair"] = true, ["Onyxia's Lair"] = true, ["Zul'Gurub"] = true,
    ["Ruins of Ahn'Qiraj"] = true, ["Temple of Ahn'Qiraj"] = true, ["Naxxramas"] = true,
    ["Alterac Valley"] = true, ["Warsong Gulch"] = true, ["Arathi Basin"] = true,
}
-- the gathered staples (cloth, leather, ore and stone, herbs): Materials has them
local STAPLE = { [5] = true, [6] = true, [7] = true, [9] = true }

local dungeonNames, dungeonMobs
local function Dungeons()
    if not dungeonNames then
        dungeonNames, dungeonMobs = {}, {}
        for _, d in ipairs(FT.DNG or {}) do
            dungeonNames[d.b or d.n] = true
            local set = {}
            for n in (d.m or ""):gmatch("%d+") do set[tonumber(n)] = true end
            dungeonMobs[d.n] = set
        end
    end
    return dungeonNames, dungeonMobs
end
local function DungeonOf(zones)
    local names = Dungeons()
    for z in (zones or ""):gmatch("[^,]+") do
        if names[z] then return z end
    end
    return nil
end
D.DungeonOf = DungeonOf

local function LowLevel(lv) return tonumber((lv or ""):match("^(%d+)")) end
local function HighLevel(lv) return tonumber((lv or ""):match("(%d+)$")) end
D.LowLevel = LowLevel

-- a mob you can go and kill: not a world boss, not summoned or event-only, not in a raid or a battleground, not
-- above level 60 (61 for elites)
local function Elite(who) return who ~= nil and (who.rank == "1" or who.rank == "2") end
D.Elite = Elite
local function Killable(who)
    if not who or not who.name then return false end
    if who.rank == "3" or who.spawns == 0 then return false end
    local hi = HighLevel(who.lv)
    if hi and hi > (Elite(who) and 61 or 60) then return false end
    for z in (who.zones or ""):gmatch("[^,]+") do
        if NOT_A_FARM[z] then return false end
    end
    return true
end
D.Killable = Killable
local function Rare(who) return who ~= nil and (who.rank == "2" or who.rank == "4") end
D.Rare = Rare

-- what one is worth to you: on the auction house after its cut, or what a vendor pays
local function Worth(id)
    local p, via = FT.Session.UnitValue(id)
    if not p then return 0 end
    return via == "ah" and p * (1 - FT.Cut()) or p
end
D.Worth = Worth

-- kills an hour at a mob: the pace, or what its spawns give (a rare spawn: its few)
D.PACE = PACE
function D.KillsAnHour(who)
    local pace = Elite(who) and PACE_ELITE or PACE
    if who and who.spawns and who.spawns > 0 and who.respawn and who.respawn > 0 then
        return math.min(pace, who.spawns * SPAWN_SHARE * 3600 / math.max(who.respawn, 60))
    end
    return pace
end

-- a kill: steady copper, jackpot copper (nil: no farm facts for this mob)
local killCache, killFor = {}, nil
function D.KillValue(who)
    if not (who and who.floor) then return nil end
    local rows = FT.Market.Rows()
    if killFor ~= rows then killCache, killFor = {}, rows end
    local c = killCache[who.id]
    if c then return c[1], c[2] end
    local steady, jackpot = who.floor, 0
    for id, e in (who.trades or ""):gmatch("(%d+)%*(%d+)") do
        local p = tonumber(e) / 10000
        local w = Worth(tonumber(id))
        if p < JACKPOT_P and w >= JACKPOT then jackpot = jackpot + w * p else steady = steady + w * p end
    end
    killCache[who.id] = { steady, jackpot }
    return steady, jackpot
end

-- an hour at a mob: steady, jackpot, kills
function D.MobHour(who)
    local s, j = D.KillValue(who)
    if not s then return nil end
    local k = D.KillsAnHour(who)
    return s * k, j * k, k
end

-- your level's best open-world farm: { who, steady, jackpot } (solo: no elites, rares or dungeons), cached
local bestCache, bestFor, bestLevel
-- one mob weighed against the best so far
local function BestOf(n, level, best)
    local who = FT.Where.Npc(n)
    if who and who.floor and who.spawns and who.spawns >= 6 and not Elite(who) and not Rare(who) and Killable(who)
        and not DungeonOf(who.zones) then
        local lo, hi = LowLevel(who.lv), HighLevel(who.lv)
        if lo and lo <= level + 2 and (hi or lo) >= level - 8 then
            local s, j = D.MobHour(who)
            if s and (not best or s > best.steady) then best = { who = who, steady = s, jackpot = j } end
        end
    end
    return best
end
function D.BestSpot(level)
    level = level or (FT.Me and FT.Me.MainLevel()) or 60
    local rows = FT.Market.Rows()
    if bestFor == rows and bestLevel == level then return bestCache end
    local best
    for n in pairs(FT.SRC_N or {}) do best = BestOf(n, level, best) end
    bestCache, bestFor, bestLevel = best, rows, level
    return best
end
-- (95.14, Jay: "smooth it all") the same, for a caller that can do without it for now (the Outlook's farm anchor, in
-- the brain's background calls): what's known (nil before the first), and every mob weighed a few ms a frame - all
-- 4,000 at once was ~50 ms in one frame 12 s after login
local bestJob
function D.BestSpotSoon(level)
    level = level or (FT.Me and FT.Me.MainLevel()) or 60
    local rows = FT.Market.Rows()
    if bestFor == rows and bestLevel == level then return bestCache end
    if bestJob or not rows then return nil end
    local ids = {}
    for n in pairs(FT.SRC_N or {}) do ids[#ids + 1] = n end
    local best
    bestJob = FT.Job("farm:best", #ids, function(k)
        if FT.Market.Rows() ~= rows then bestJob = nil return false end
        best = BestOf(ids[k], level, best)
    end, function()
        bestJob = nil
        if FT.Market.Rows() == rows then bestCache, bestFor, bestLevel = best, rows, level end
    end, 2)
    return nil
end

-- a world drop: lowest level, about 1 in how many kills (nil: not one)
function D.World(id)
    local s = FT.SRC_WORLD and FT.SRC_WORLD[id]
    if not s then return nil end
    local lv, one = s:match("^(%d+):(%d+)$")
    return tonumber(lv), tonumber(one)
end

-- (Update 69) what one player can sell: a fifth of a day's sales (more crashes the price), farming a spot ~2 hours
-- a day; the rest of what drops goes to a vendor. Sales not watched yet: half a day's sale, said so.
local SELL_SHARE, FARM_HOURS, UNSEEN_DAY = 0.2, 2, 0.5
local SLOW_KILLS = 3
-- a creature new in Forever with few kills recorded (Wolf Data's Sources.lua, FT.SRC_FEW): its drop rates are a guess
local function FewKills(who) return who and FT.SRC_FEW and FT.SRC_FEW[who.id] ~= nil end
D.FewKills = FewKills

-- one item's Drops entry (nil: not a targeted drop worth listing)
local function Entry(r)
    if not (r.id and r.price and r.price >= MIN_PRICE) or r.gone then return nil end
    if r.cls == 7 and STAPLE[r.sub] then return nil end
    local g = FT.Where.Get(r.id)
    if not g or #g.drops == 0 then return nil end
    -- (Update 69) the best mob by a rate from many kills first; a rate from a handful of kills only when that's all
    local best, guess
    for _, x in ipairs(g.drops) do
        if Killable(x.who) then
            local few = FewKills(x.who)
            if not best or (guess and not few) or (few == guess and x.chance > best.chance) then best, guess = x, few end
        end
    end
    if not best then return nil end
    -- a world drop is no farm, unless one mob gives it far more often (2%+)
    if D.World(r.id) and best.chance < 200 then return nil end
    -- (v0.63) a gray is vendor trash, whatever someone lists it at (a Dull Kodo Tooth "listed at 250g"): not a drop
    -- to farm - gray-vendor farms are Spots, where the vendor's gold is the point
    if FT.IsGray(r.id) then return nil end
    -- (v0.62) what it really sells for, not its listing; (Update 69) one trust ladder (FT.Worth): an odd listing
    -- can't make a drop worth farming
    local worth = FT.Worth(r.id)
    if not worth or worth < MIN_PRICE then return nil end
    local who = best.who
    local dng = DungeonOf(who.zones)
    local net = worth * (1 - FT.Cut())
    local kills = D.KillsAnHour(who)
    local chance = (best.chance > 0 and not guess) and best.chance or nil
    local e = {
        id = r.id, price = worth, listed = r.price, note = FT.WorthNote(r.id), ch7 = r.ch7, who = who, chance = best.chance,
        guess = guess or nil, kills = kills, dungeon = dng, rare = Rare(who), group = dng ~= nil or who.rank == "1", lv = LowLevel(who.lv),
        others = #g.drops - 1,
    }
    if chance then
        -- steady (5%+ of kills, or under 2g) apart from the jackpot (rarer and valuable): never one number
        e.jackpot = chance < JACKPOT_P * 10000 and net >= JACKPOT or nil
        e.perKill = net * chance / 10000
        local dropsHour = chance / 10000 * kills
        -- (Update 69) capped by what the market takes: past that, what drops goes to a vendor
        local rate = FT.Sales.Rate(r.id)
        local perDay = rate and rate.perDay
        local unseen = not rate
        local sellDay = math.max(0.2, (perDay or UNSEEN_DAY) * (unseen and 1 or SELL_SHARE))
        local sellHour = math.min(dropsHour, sellDay / FARM_HOURS)
        local vendor = FT.VendorSell(r.id) or 0
        e.perHour = sellHour * net + (dropsHour - sellHour) * vendor
        e.dropsHour, e.sellHour, e.capped = dropsHour, sellHour, sellHour < dropsHour * 0.95 or nil
        -- the row's why, in a few words
        local why = { kills >= 1.5 and string.format(L["%s kills an hour"], FT.Num(math.floor(kills + 0.5)))
            or L["one spawn: a kill now and then"] }
        if e.capped then
            why[#why + 1] = string.format(L["drops %s, the market takes %s"], D.Count(dropsHour), D.Count(sellHour))
        elseif unseen then
            why[#why + 1] = L["sales not seen yet"]
        end
        if e.jackpot then why[#why + 1] = L["a jackpot: most hours none drops"] end
        e.why = table.concat(why, ", ")
    else
        e.why = guess and L["rate unknown: few kills seen in Forever"] or nil
    end
    return e
end

-- how many an hour, said simply: "~3 an hour", "~0.4 an hour", "1 every ~5 hours"
function D.Count(n)
    local x
    if n >= 10 then x = FT.Num(math.floor(n + 0.5))
    elseif n >= 0.95 then x = string.format("%.0f", n)
    elseif n >= 0.2 then x = string.format("%.1f", n)
    else return string.format(L["1 every %s hours"], FT.Num(math.floor(1 / math.max(n, 0.001) + 0.5))) end
    return string.format(L["%s an hour"], x)
end

-- the list, worked out in the background a few ms a frame; nil while it's being made (onReady when it's done)
local cache, cacheFor, job
local waiting = {}
function D.List(onReady)
    local rows = FT.Market.Rows()
    if cache and cacheFor == rows then return cache end
    if onReady then waiting[#waiting + 1] = onReady end
    if job then return cache end                  -- the last list while the new one is made
    if not rows then return nil end
    local out = {}
    job = FT.Job("drops", #rows, function(k)
        if FT.Market.Rows() ~= rows then job = nil return false end   -- new prices: the next ask starts again
        local e = Entry(rows[k])
        if e then out[#out + 1] = e end
    end, function()
        job = nil
        if FT.Market.Rows() ~= rows then return end
        table.sort(out, function(a, b) return a.price > b.price end)
        while #out > MAX_ROWS * 3 do table.remove(out) end
        cache, cacheFor = out, rows
        local w = waiting
        waiting = {}
        for _, f in ipairs(w) do pcall(f) end
        FT.Fire("FT_DROPS_READY")
    end, 3)
    return cache
end

-- the list as shown: sort "price" (priciest) or "hour" (this drop's gold an hour; unknown rates after), one
-- dungeon run only (its mobs), mobs far above you sink
function D.Shown(list, sort, dungeon, matches)
    -- (v0.63) for all your characters (nil): nothing sinks; for one: what's far over it does
    local me = FT.Me and FT.Me.FarmLevel()
    local _, mobsOf = Dungeons()
    local only = dungeon and mobsOf[dungeon]
    local out = {}
    for _, e in ipairs(list or {}) do
        if (not dungeon or (only and only[e.who.id]) or e.dungeon == dungeon) and (not matches or matches(e.id)) then out[#out + 1] = e end
    end
    local function key(e)
        -- (Update 69) by the hour: the steady drops first, the jackpots after them, unknown rates last
        local v = (sort == "hour" or sort == "kill")
            and (e.perHour and ((e.jackpot and 1e8 or 1e9) + e.perHour) or e.price / 1e6) or e.price
        if me and e.lv and e.lv > me + 3 then v = v / 1e3 end
        -- (Update 69) a mob that gives under 3 kills an hour (one spawn) isn't a farm: below the real ones, unless
        -- its drop is a jackpot
        if not e.jackpot and (e.kills or 99) < SLOW_KILLS then v = v / 1e3 end
        return v
    end
    table.sort(out, function(a, b) return key(a) > key(b) end)
    while #out > MAX_ROWS do table.remove(out) end
    return out
end

-- a drop chance as people say it: "1 in 60", "35%"
function D.Odds(chance)
    if not chance or chance <= 0 then return nil end
    if chance >= 1000 then return string.format("%d%%", math.floor(chance / 100 + 0.5)) end
    return string.format(L["1 in %s"], FT.Num(math.floor(10000 / chance + 0.5)))
end

---------------------------------------------------------------------------
-- Dungeons
---------------------------------------------------------------------------
local function Parse(s)
    local out = {}
    for id, e, j in (s or ""):gmatch("(%d+):(%d+)(:?j?)") do out[#out + 1] = { tonumber(id), tonumber(e) / 1000, j == ":j" } end
    return out
end
local parsed = {}

-- { name, base, door, lv, min, mobs, bosses, coin, steady (a run), jackpot (a run), each (steady, a person), hour
-- (steady each, guessed), jackpotEach, measured (your own gold an hour there), top = { {id, n, worth, jackpot} } }
-- best first
-- (v0.57) solo: the whole run's loot is yours, but pulls are smaller: slower, and only well under your level - 8+
-- levels under is a solo farm for a geared class that holds big pulls; 3 to 7 under is hard (shown, below the
-- rest); closer than that isn't listed. Modes: "full", "trash" (or true), "solo".
local SOLO_EASY, SOLO_HARD = 8, 3
local SOLO_SLOW = { easy = 1.4, hard = 2.2 }
D.SOLO_CLASSES = { WARRIOR = true, PALADIN = true, DRUID = true, WARLOCK = true, MAGE = true }
local function HighLevel(lv) local a, b = tostring(lv or ""):match("^(%d+)%-?(%d*)") return tonumber(b ~= "" and b or a) end

local dngCache, dngFor = {}, nil
function D.Dungeons(mode)
    if mode == true then mode = "trash" end
    mode = mode or "full"
    -- (v0.61) worked out once per market build, your level and the mode (every item's price and sales a run is
    -- ~30 ms: not on every refresh)
    local rows = FT.Market.Rows()
    if dngFor ~= rows then dngCache, dngFor = {}, rows end
    local ck = mode .. "|" .. tostring(FT.Me and FT.Me.FarmLevel() or "all")
    if dngCache[ck] then return dngCache[ck] end
    local result = D.DungeonsNow(mode)
    dngCache[ck] = result
    return result
end

-- one dungeon worked out (out: the list it goes into)
local function OneDungeon(d, mode, me, out)
    local trashOnly, solo = mode == "trash", mode == "solo"
      local hi = HighLevel(d.lv)
      -- (v0.63) me nil: for all your characters - every dungeon, solo from 8 levels over its highest mobs
      local gap = (me and hi) and (me - hi) or SOLO_EASY
      if not solo or gap >= SOLO_HARD then
        local key = d.n .. (trashOnly and "|t" or "")
        parsed[key] = parsed[key] or Parse(trashOnly and d.trash or d.items)
        local coin = trashOnly and d.coinT or d.coin
        local steady, jackpot, top = coin, 0, {}
        local vendorPart, tradePart = 0, 0
        -- (v0.61) what one player can sell: past what the auction house takes in a few days of runs (a fifth of a
        -- day's sales a run), the rest of a stack goes to a vendor - 50 of an item that sells 3 a day isn't 50 sold
        local runsADay = 3
        for _, x in ipairs(parsed[key]) do
            local p, via = FT.Session.UnitValue(x[1])
            local n = x[2]
            local ah, toVendor = 0, 0
            if p and via == "ah" then
                local rate = FT.Sales.Rate(x[1])
                local sellable = n
                if rate and rate.perDay then sellable = math.min(n, math.max(0.2, rate.perDay * 0.2 * 5 / runsADay)) end
                ah = sellable * p * (1 - FT.Cut())
                toVendor = (n - sellable) * (FT.VendorSell(x[1]) or 0)
            elseif p then
                toVendor = n * p
            end
            local w = ah + toVendor
            if w > 0 then
                local jp = x[3] and w / n >= JACKPOT
                if jp then
                    jackpot = jackpot + w
                else
                    steady = steady + w
                    tradePart, vendorPart = tradePart + ah, vendorPart + toVendor
                end
                top[#top + 1] = { id = x[1], n = n, worth = w, jackpot = jp }
            end
        end
        table.sort(top, function(a, b)
            if a.jackpot ~= b.jackpot then return not a.jackpot end
            return a.worth > b.worth
        end)
        while #top > 8 do table.remove(top) end
        local split = solo and 1 or GROUP
        local hard = solo and gap < SOLO_EASY
        local min = solo and math.floor((d.min or 60) * (hard and SOLO_SLOW.hard or SOLO_SLOW.easy) + 0.5) or d.min
        local each = steady / split
        local runs = math.min(60 / math.max(min or 60, 1), RUNS_AN_HOUR)
        local measured = FT.Farm and FT.Farm.ZoneGoldHour and FT.Farm.ZoneGoldHour(d.b or d.n)
        local low = LowLevel(d.lv)
        out[#out + 1] = {
            name = d.n, base = d.b or d.n, door = d.door, lv = d.lv, min = min, mobs = d.mobs, bosses = d.bosses,
            coin = coin, vendor = vendorPart, trade = tradePart, steady = steady, jackpot = jackpot, value = steady, each = each, hour = each * runs,
            jackpotEach = jackpot / split, measured = measured, top = top, solo = solo, hardSolo = hard,
            unknown = d.u ~= "" and d.u or nil, high = (me and low and low > me + 3) or hard,
            soloFrom = hi and (hi + SOLO_EASY) or nil,
        }
      end
end

local function SortDungeons(out)
    table.sort(out, function(a, b)
        if a.high ~= b.high then return not a.high end
        return a.each > b.each
    end)
    return out
end

function D.DungeonsNow(mode)
    local me = FT.Me and FT.Me.FarmLevel()
    local out = {}
    for _, d in ipairs(FT.DNG or {}) do OneDungeon(d, mode, me, out) end
    return SortDungeons(out)
end

-- (v0.61) after new prices, the usual list (a full clear) is worked out in the background, a dungeon a frame: opening
-- Dungeons doesn't wait for it
function D.WarmDungeons()
    local rows = FT.Market.Rows()
    local me = FT.Me and FT.Me.FarmLevel()
    local out, list = {}, FT.DNG or {}
    FT.Job("dungeons", #list, function(k) OneDungeon(list[k], "full", me, out) end, function()
        if dngFor ~= rows then dngCache, dngFor = {}, rows end
        dngCache["full|" .. tostring(me or "all")] = SortDungeons(out)
    end)
end
FT.On("FT_MARKET_READY", function() FT.Debounce("warmDungeons", 6, D.WarmDungeons) end)

---------------------------------------------------------------------------
-- (Update 71) Hot right now: farms the market made, this hour. Once per new prices, in the background: what rose
-- (its real sales, 25% or more over its usual two weeks, and still up on the price read after - one odd hour isn't
-- a trend), then where it comes from (the mobs that drop it, the herb and ore loops it's on), each priced whole at
-- today's prices and against the same at the usual ones, the riser capped by what its market takes. A farm shows
-- only when the rise lifted it clearly (40%+ over its usual hour, and worth the trip) - so it's never the Spots or
-- Drops list again, only what moved. FT.db.hot = { feed = the price time it was made of, seen = { [item] = since } }
---------------------------------------------------------------------------
local Hot = {}
FT.Hot = Hot
local RISE, LIFT, HOT_MIN, HOT_MAX = 0.25, 1.4, 150000, 3
-- (Update 128, Jay: "showing old cards and not alternating") hot means now: the rise is on today's price (not the
-- week's average sale), it's confirmed on a second price read half an hour or more after the first (a scan, a shared
-- scan, a live check - no /reload needed), the price under it is under 6 hours old, and a rise that has lasted a day
-- is the item's new price, not news: it drops off
local CONFIRM_AFTER, PRICE_FRESH, HOT_FOR = 1800, 6 * 3600, 24 * 3600
local hotList, hotFor, hotJob

local function HotDB()
    FT.db.hot = type(FT.db.hot) == "table" and FT.db.hot or { seen = {} }
    FT.db.hot.seen = FT.db.hot.seen or {}
    return FT.db.hot
end

-- an item's rise now: { now, usual, rise, since } or nil
local function Rising(id, _, seen)
    local rate = FT.Sales.Rate(id)
    if not (rate and (rate.sold or 0) >= 3) then seen[id] = nil return nil end
    local now, at = FT.Price(id)
    if not (now and at) or time() - at > PRICE_FRESH then return nil end
    local usual = FT.Hist.Typical(id, 14)
    if not (usual and usual > 0) then return nil end
    local rise = now / usual - 1
    if rise < RISE then seen[id] = nil return nil end
    local s = seen[id]
    if type(s) ~= "table" or not s.at then seen[id] = { t = at, at = time() } return nil end -- (first read: wait for the next)
    if at < (s.t or 0) + CONFIRM_AFTER then return nil end
    if time() - s.at > HOT_FOR then return nil end
    return { id = id, now = now, usual = usual, rise = rise, since = s.at, perDay = rate.perDay }
end

-- a mob's hour now and at usual prices, the risers capped by what their market takes
local function MobLift(who, risers)
    local kills = D.KillsAnHour(who)
    local nowH, usualH = (who.floor or 0) * kills, (who.floor or 0) * kills
    local what = {}
    for id, e in (who.trades or ""):gmatch("(%d+)%*(%d+)") do
        id = tonumber(id)
        local per = tonumber(e) / 10000 * kills
        local r = risers[id]
        local w = D.Worth(id)
        if r then
            local cut = 1 - FT.Cut()
            local sell = math.min(per, math.max(0.2, (r.perDay or 0) * SELL_SHARE) / FARM_HOURS)
            nowH = nowH + sell * r.now * cut + (per - sell) * (FT.VendorSell(id) or 0)
            usualH = usualH + per * r.usual * cut
            what[#what + 1] = r
        else
            nowH, usualH = nowH + per * w, usualH + per * w
        end
    end
    return nowH, usualH, what, kills
end

function Hot.Build()
    if hotJob or not FT.db then return end
    local feedT = FT.Feed and FT.Feed.Time and FT.Feed.Time() or 0
    local db = HotDB()
    local rows = FT.Market.Rows()
    if not rows then return end
    -- the items any farm gives (the mobs' trade loot), once
    local ids, idList = {}, {}
    for n, s in pairs(FT.SRC_N or {}) do
        local t = s:match("|([^|]*)$")
        for id in (t or ""):gmatch("(%d+)%*") do
            id = tonumber(id)
            if not ids[id] then ids[id] = {}; idList[#idList + 1] = id end
            ids[id][#ids[id] + 1] = n
        end
    end
    local risers = {}
    hotJob = FT.Job("hot", #idList, function(k)
        local r = Rising(idList[k], feedT, db.seen)
        if r then risers[r.id] = r end
    end, function()
        hotJob = nil
        db.feed = feedT
        -- the mobs the risers come from, each once
        local mobs, out = {}, {}
        local me = FT.Me and FT.Me.MainLevel() or 60
        for id in pairs(risers) do
            for _, n in ipairs(ids[id]) do mobs[n] = true end
        end
        for n in pairs(mobs) do
            local who = FT.Where.Npc(n)
            local lo = who and LowLevel(who.lv)
            if who and Killable(who) and not Rare(who) and not FewKills(who) and lo and lo <= me + 3 then
                local nowH, usualH, what, kills = MobLift(who, risers)
                if nowH >= HOT_MIN and nowH >= usualH * LIFT then
                    table.sort(what, function(a, b) return a.rise > b.rise end)
                    out[#out + 1] = { who = who, now = nowH, usual = usualH, what = what, kills = kills,
                        dungeon = DungeonOf(who.zones), group = Elite(who) }
                end
            end
        end
        table.sort(out, function(a, b) return a.now - a.usual > b.now - b.usual end)
        -- one row a riser: the best mob for it
        local seenItem, kept = {}, {}
        for _, x in ipairs(out) do
            local key = x.what[1] and x.what[1].id
            if key and not seenItem[key] then seenItem[key] = true; kept[#kept + 1] = x end
            if #kept >= HOT_MAX then break end
        end
        hotList, hotFor = kept, rows
        FT.Fire("FT_HOT_READY")
    end, 3)
end

function Hot.Busy() return hotJob ~= nil end
-- (Update 71.1) how many items it's watching rise (seen up once, waiting on the next prices)
function Hot.Watching()
    if not (FT.db and type(FT.db.hot) == "table" and type(FT.db.hot.seen) == "table") then return 0 end
    local n = 0
    for _ in pairs(FT.db.hot.seen) do n = n + 1 end
    return n
end

-- the list ({} while it's being made, or none hot)
function Hot.List()
    if hotFor ~= FT.Market.Rows() then
        if not hotJob then C_Timer.After(1, Hot.Build) end
        return hotList or {}
    end
    return hotList or {}
end
FT.On("FT_MARKET_READY", function() C_Timer.After(15, Hot.Build) end)
