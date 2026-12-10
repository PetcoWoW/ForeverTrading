-- Wolf: waiting-on-a-recipe bets (Update 82; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- (Update 82) A material that goes into a recipe nobody can learn yet (Intel, Extra\Logic13.lua) has a buyer coming
-- that its price can't show: the day the recipe's source is found, crafters want it. Until then its price falls
-- like a falling knife and Wolf would call it one. A bet is worth it when:
--   it's cheap against its floor and done falling (the downside is small)
--   the demand repeats: a flask or potion every raid week beats a trinket everyone makes once
--   the supply is thin: what the waiting recipes would take a day against what sells now
-- Sized small: a few days of the demand expected once the recipe is out, less as the recipe stays unfound (Intel's
-- fade). Graded like everything else: the brain's scorecard keeps the calls (rule b_recipebet).
---------------------------------------------------------------------------
local BT = {}
FT.Bets = BT

-- crafts a day one recipe's product might take once it can be made, on one server (a guess until the first is
-- found and Wolf can measure it): a flask or potion keeps selling, a piece of gear is a rush that fades
local CRAFTS_A_DAY = { repeats = 25, once = 10 }
local CAP_DAYS = 3          -- hold at most this many days of the expected demand
local FLOOR_ROOM = 1.25     -- at most this far over its lowest day: cheap against its floor
local STILL_FALLING = -0.10 -- down more than this on its week: not done falling
local MIN_SCORE = 0.08
local GOLD_SHARE = 0.05     -- most of your gold one bet may take

local REPEAT_PROFS = { Alchemy = true, Cooking = true, ["First Aid"] = true }
local function Repeats(itemID, r)
    if r and REPEAT_PROFS[r.prof] and not (type(r.name) == "string" and r.name:find("^Transmute")) then return true end
    local class = FT.ItemClass and FT.ItemClass(itemID)
    if class == 0 then return true end -- consumables
    local n = FT.Name and FT.Name(itemID) or ""
    return n:find("Flask") or n:find("Potion") or n:find("Elixir") or n:find("Oil") or n:find("Scroll") or false
end

-- its lowest day over the feed's history (or Wolf's own)
local function Floor(id)
    local d = FT.Feed and FT.Feed.On and FT.Feed.On() and FT.Feed.Daily(id)
    local low
    if d then
        for _, v in pairs(d) do if v.low and v.low > 0 and (not low or v.low < low) then low = v.low end end
    end
    if not low then
        for _, c in ipairs(FT.An and FT.An.Daily and FT.An.Daily(id) or {}) do
            local v = c.l or c.c
            if v and v > 0 and (not low or v < low) then low = v end
        end
    end
    return low
end

local cache, cacheAt = {}, 0

-- The bet on an item: nil, or { waits (Intel.Waiting), expect (of it a day once found), perDay (sells now), ratio,
-- repeats, price, floor, atFloor, falling, fade, score, cap (most to hold), act (most to pay), name (the first
-- recipe's product), why }
function BT.For(id)
    if not (id and FT.Intel and FT.Intel.On("bets")) then return nil end
    if GetTime() - cacheAt > 600 then wipe(cache); cacheAt = GetTime() end
    local c = cache[id]
    if c ~= nil then return c or nil end
    c = false
    local waits = FT.Intel.Waiting(id)
    local price = #waits > 0 and FT.Price(id)
    if price then
        -- each waiting recipe's demand, the biggest first, each next one counting less (recipes of one kind share
        -- their buyers: twenty gear recipes don't make twenty rushes)
        local each, repeats, fade = {}, false, 0
        for _, w in ipairs(waits) do
            local rep = Repeats(w.r.output, w.r)
            repeats = repeats or rep
            local per = (rep and CRAFTS_A_DAY.repeats or CRAFTS_A_DAY.once) / math.max(1, w.r.outputQty or 1)
            each[#each + 1] = w.need * per * w.u.fade
            fade = math.max(fade, w.u.fade)
        end
        table.sort(each, function(a, b) return a > b end)
        local expect = 0
        for k, v in ipairs(each) do expect = expect + v / k end
        local r = FT.Sales and FT.Sales.Rate(id)
        local perDay = r and r.perDay or 0
        local ratio = expect / math.max(1, perDay)
        local floor = Floor(id)
        local mv = FT.Outlook and FT.Outlook.Move and FT.Outlook.Move(id)
        local falling = mv and mv < STILL_FALLING or false
        local atFloor = floor and price <= floor * FLOOR_ROOM and not falling or false
        local trust = waits[1].u.entry and FT.Intel.Trust(waits[1].u.entry.src) or 0.6
        local score = math.min(1, ratio) * (repeats and 1 or 0.6) * (atFloor and 1 or 0.4) * trust * fade
        local name = FT.Name(waits[1].r.output) or waits[1].r.name or "?"
        local why = string.format(L["goes into %s: nobody has found its recipe yet"], name)
        -- (Update 120, the memory) the waiting recipes themselves aren't kept: nothing reads them after this
        c = { expect = expect, perDay = perDay, ratio = ratio, repeats = repeats, price = price, floor = floor,
            atFloor = atFloor, falling = falling, fade = fade, score = score, name = name, why = why,
            cap = math.floor(math.min(expect, math.max(perDay, 1)) * CAP_DAYS), act = floor and math.floor(floor * FLOOR_ROOM) or price,
            buy = atFloor and score >= MIN_SCORE }
    end
    cache[id] = c
    return c or nil
end

-- how many of it you hold (every character, bank, mail)
local function Held(id)
    return FT.Port and FT.Port.Count and FT.Port.Count(id) or 0
end
BT.Held = Held

-- what a holder keeps for the bet (the rest is free to sell): the cap, while the bet stands
function BT.Keep(id)
    local b = BT.For(id)
    if not b then return 0 end
    return b.cap
end

-- every material of a recipe nobody has found yet (the brain's candidates take these too)
local mats, matsDay
function BT.Mats()
    if not (FT.Intel and FT.Intel.On("bets") and FT.Craft and FT.Craft.AllRecipes) then return {} end
    if matsDay == FT.Day() and mats then return mats end
    mats, matsDay = {}, FT.Day()
    local seen = {}
    for _, r in ipairs(FT.Craft.AllRecipes()) do
        if FT.Intel.Unfound(r) then
            for _, rg in ipairs(r.reagents or {}) do
                if rg.itemID and not seen[rg.itemID] and not (FT.VendorItem and FT.VendorItem(rg.itemID)) then
                    seen[rg.itemID] = true
                    mats[#mats + 1] = rg.itemID
                end
            end
        end
    end
    return mats
end

-- the buys: bets at their floor, up to the cap less what you hold - the Buy list's and the Snipe tab's
function BT.Buys(n)
    local out = {}
    for _, id in ipairs(BT.Mats()) do
        local b = BT.For(id)
        if b and b.buy then
            -- small and spread out: at most a twentieth of your gold on any one bet
            -- (the cleanup: the gold floor, which every other buy keeps since Update 109)
            local gold = math.max(0, (FT.Port and FT.Port.Gold and FT.Port.Gold() or 0) - FT.Floor())
            local want = math.min(b.cap - Held(id), math.floor(gold * GOLD_SHARE / math.max(1, b.act)))
            if want > 0 then out[#out + 1] = { id = id, bet = b, want = want } end
        end
    end
    table.sort(out, function(a, b) return a.bet.score > b.bet.score end)
    while n and #out > n do table.remove(out) end
    return out
end

FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end wipe(cache) end)
FT.On("FT_RECIPE_FOUND", function() wipe(cache); mats = nil; if FT.Brain and FT.Brain.Invalidate then FT.Brain.Invalidate() end end)
FT.On("FT_INTEL_CHANGED", function() wipe(cache) end)
