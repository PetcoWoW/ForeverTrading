-- Wolf: Futures - what raiders will need, and how you make gold from it. The pre-raid study's list
-- (Data/Futures.lua: what each class is expected to use, ranked) meets the live market (price, its trend, how fast
-- it sells) and the recipe data (what it's made of), and then you: through the Eye it knows if you gather, craft or
-- trade, and gives each item and each key material the move that's yours - craft it (a character of yours knows
-- it), hold your herbs (you gather them, the raids are ahead), sell into raid week, stock up while it's cheap.
local ADDON, FT = ...
local L = FT.L

local F = {}
FT.Futures = F

local CONF = { confirmed = 1.5, likely = 1, unknown = 0.7 }
local RAID_WEEK = 3 -- days before the raids open: sell what you held
local DIP = -0.1    -- down this much this week, with raid demand ahead: a dip worth buying

-- the recipe that makes an item: one of yours if a character knows it, else the game's
local byOutput
FT.On("FT_RECIPES_CHANGED", function() byOutput = nil end)
local function Recipe(id)
    if not byOutput then
        byOutput = {}
        for _, r in ipairs(FT.Craft.AllRecipes() or {}) do
            local cur = byOutput[r.output]
            if not cur or (next(r.knownBy or {}) and not next(cur.knownBy or {})) then byOutput[r.output] = r end
        end
    end
    return byOutput[id]
end
F.Recipe = Recipe

local function Known(r) return r and next(r.knownBy or {}) ~= nil end

-- What the raids will pull on: the study's consumables and crafted gear, what they're made of, and what that is made
-- of (two steps: Arcane Crystal -> Arcanite Bar -> Lionheart Helm). id -> { into = the list item it ends up in,
-- n = how many of the list need it }. Made once per recipe change.
local demand
FT.On("FT_RECIPES_CHANGED", function() demand = nil end)
local function Demand()
    if demand then return demand end
    demand = {}
    local function Mark(id, into, depth, seen)
        if not id or seen[id] or FT.VendorSkip(id) then return end
        seen[id] = true
        local d = demand[id]
        if not d then
            d = { into = into, n = 0 }
            demand[id] = d
        end
        d.n = d.n + 1
        if depth >= 2 then return end
        local r = Recipe(id)
        for _, rg in ipairs(r and r.reagents or {}) do Mark(rg.itemID, into, depth + 1, seen) end
    end
    for _, list in ipairs({ FT.FUTURES and FT.FUTURES.consumables or {}, FT.FUTURES and FT.FUTURES.gear or {} }) do
        for _, c in ipairs(list) do Mark(c.id, c.id, 0, {}) end
    end
    return demand
end

-- An item the raids ahead will pull on: { into (a list item it goes into, or itself), n, days, t (the opening),
-- name }; nil when it isn't, or nothing is coming in the next four weeks
function F.DemandAhead(id)
    local days, ev = F.Days()
    if not days or not id then return nil end
    local d = Demand()[id]
    local pull = FT.Radar and FT.Radar.Pull and FT.Radar.Pull(id, ev)
    if not d and not pull then return nil end
    return { into = d and d.into or id, n = d and d.n or 1, days = days, t = ev.t, name = ev.name, pull = pull }
end

-- days until the raids open (nil: open already, or nothing announced)
function F.Days()
    local ev = FT.Radar and FT.Radar.Next and FT.Radar.Next()
    return ev and ev.days or nil, ev
end

-- an item's market: price, listed, sold a day, 7- and 30-day change
local function Market(id)
    local s = FT.An.Stats(id)
    local rate = FT.Sales.Rate(id)
    return { price = s.price, listed = s.listed, perDay = rate and rate.perDay or nil, ch7 = s.ch7, ch30 = s.ch30, stats = s }
end
F.Market = Market

-- what an item's demand weighs: how many use it, how much of it they go through, how sure the study is
local function Weight(c)
    return (c.uses or 1) * (CONF[c.conf] or 1) * math.max(0.2, 1 - ((c.rank or 1) - 1) / 40)
end

---------------------------------------------------------------------------
-- Your move on one item, from what the wolf sees of you
---------------------------------------------------------------------------
local function ItemMove(c, m, r, days)
    local held = FT.Port.Count(c.id)
    local e = r and FT.Craft.Eval(r)
    local raidWeek = days and days <= RAID_WEEK
    -- no one has listed or sold it: the recipe isn't found yet
    if not m.price and (m.perDay or 0) == 0 then
        if Known(r) then
            return "CRAFT", string.format(L["You know it and no one sells it: the market is yours (materials %s)"],
                FT.Money(math.floor(e and e.cost or 0), "short"))
        end
        return "NORECIPE", L["No one knows its recipe yet: its materials are the play."]
    end
    if Known(r) and e and e.cost and e.revenue then
        local margin = e.revenue > 0 and (e.revenue - e.cost) / e.revenue or 0
        local who = FT.Craft.KnownByText(r)
        if margin > 0.02 then
            return "CRAFT", string.format(L["%s can craft it: %s in materials, sells %s (+%d%%)"], who,
                FT.Money(math.floor(e.cost), "short"), FT.Money(math.floor(e.revenue), "short"), math.floor(margin * 100 + 0.5))
        end
        return "CRAFT", string.format(L["%s can craft it, but it sells at its materials' cost now: craft it closer to the raids"], who)
    end
    if held > 0 then
        if raidWeek then
            return "SELL", string.format(L["You hold %s: raid week, sell them now"], FT.Num(held))
        end
        return "HOLD", string.format(L["You hold %s: keep them for raid week"], FT.Num(held))
    end
    if m.ch7 and m.ch7 >= 0.3 then
        return "LATE", string.format(L["Already climbing: %s this week, late to buy"], FT.Pct(m.ch7))
    end
    -- a dip with raid demand ahead: on the list, sure enough, and the raids not here yet
    if m.ch7 and m.ch7 <= DIP and not raidWeek and (c.conf ~= "unknown") and (c.rank or 99) <= 24 then
        return "DIP", string.format(L["Down %d%% this week with the raids ahead: buy the dip"], math.floor(-m.ch7 * 100 + 0.5))
    end
    if m.ch30 and m.ch30 <= -0.3 and not raidWeek then
        return "BUY", string.format(L["%d%% cheaper than in its first weeks: buy before the raids"], math.floor(-m.ch30 * 100 + 0.5))
    end
    return "STEADY", L["About its usual price"]
end

-- (Update 82, the audit) one call per item: a market call here (buy, buy the dip, steady) is the brain's call, the
-- one the item page and every list show; the calls about you (you hold it, you craft it, nobody knows its recipe,
-- climbing too late) stay this page's own
local MARKET_MOVES = { BUY = true, DIP = true, STEADY = true }
function F.OneCall(id, move, text)
    if not MARKET_MOVES[move] then return move, text end
    local b = FT.Brain and FT.S and FT.S.brain ~= false and FT.Brain.Call(id, FT.An.Stats(id))
    if not b or not b.say then return move, text end
    local say = b.say
    if b.verdict == "BUY" then
        return move == "STEADY" and "BUY" or move, (move == "STEADY") and say or (text .. "  ·  " .. b.plain)
    elseif b.verdict == "SELL" then
        -- (85.4) pricier than it should be: OVERPRICED, with the brain's line
        return "LATE", say
    end
    -- the brain holds off: no "buy" here either
    return "STEADY", say
end

-- (Update 85.4, Jay: every row has a call) on the lists of what you buy for yourself (the raid night's consumables,
-- pre-raid gear, PvP), an item at its usual price is a fine time to buy what you need: BUY, said as that. (The
-- investing lists - Stock ahead, Invest - leave such an item off instead.)
function F.ForUse(move, text)
    if move ~= "STEADY" then return move, text, false end
    return "BUY", (text and text ~= "" and (text .. "  ·  ") or "") .. L["about its usual price: fine to buy what you need"], true
end

-- the consumables, best first: { c, id, rank, market, recipe, move, moveText }
-- (Update 73) which raid a consumable is worth using in: "all", "hyjal" (Hyjal Summit, the Barrow Deeps: the Natural
-- flasks work there) or "onyxia" (the Classic flasks, and fire resistance)
function F.ForRaid(c, raid)
    if not raid or raid == "all" then return true end
    local where = (c.raids or ""):lower()
    if where == "" then return true end
    if raid == "hyjal" then return where:find("hyjal", 1, true) or where:find("barrow", 1, true) end
    return where:find("onyxia", 1, true) ~= nil
end

-- (Update 73) one page draws it up to three times (the list, the kit, the basket): worked out once a second
local consCache, consAt = {}, {}
FT.On("FT_MARKET_READY", function() consCache = {} end)
FT.On("FT_INVENTORY_CHANGED", function() consCache = {} end)
function F.Consumables(raid)
    local key = raid or "all"
    local now = GetTime()
    if consCache[key] and now - (consAt[key] or 0) < 1 then return consCache[key] end
    local out = F.ConsumablesNow(raid)
    consCache[key], consAt[key] = out, now
    return out
end

function F.ConsumablesNow(raid)
    local days = F.Days()
    local out = {}
    for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do
      if F.ForRaid(c, raid) then
        local m = Market(c.id)
        local r = Recipe(c.id)
        local move, text = ItemMove(c, m, r, days)
        move, text = F.OneCall(c.id, move, text)
        local forUse
        move, text, forUse = F.ForUse(move, text)
        out[#out + 1] = { c = c, id = c.id, rank = c.rank, market = m, recipe = r, move = move, moveText = text, forUse = forUse }
      end
    end
    table.sort(out, function(a, b) return a.rank < b.rank end)
    return out
end

-- the crafted pre-raid pieces, by how many specs want each
function F.Gear()
    local out = {}
    for _, g in ipairs(FT.FUTURES and FT.FUTURES.gear or {}) do
        local m = Market(g.id)
        local r = Recipe(g.id)
        local e = r and FT.Craft.Eval(r)
        local move, text
        if Known(r) and e and e.cost then
            move = "CRAFT"
            text = string.format(L["%s can make it: %s in materials%s"], FT.Craft.KnownByText(r), FT.Money(math.floor(e.cost), "short"),
                m.price and string.format(L[", sells %s"], FT.Money(m.price, "short")) or L[", none listed: name your price"])
        elseif not m.price then
            move, text = "NONE", e and e.complete and string.format(L["None listed. Materials %s"], FT.Money(math.floor(e.cost), "short"))
                or L["None listed, and some of its materials aren't on the market"]
        else
            move, text = F.ForUse("STEADY", string.format(L["%s listed, %s sold a day"], FT.Num(m.listed or 0), FT.Num(math.floor((m.perDay or 0) + 0.5))))
        end
        out[#out + 1] = { g = g, id = g.id, market = m, recipe = r, cost = e and e.cost, move = move, moveText = text,
            prof = r and r.prof }
    end
    table.sort(out, function(a, b)
        if a.g.specs ~= b.g.specs then return a.g.specs > b.g.specs end
        return a.id < b.id
    end)
    return out
end

---------------------------------------------------------------------------
-- The key materials: what most of the list is made of, and your move on each
---------------------------------------------------------------------------
function F.Materials(n)
    local p = FT.Eye and FT.Eye.Profile() or {}
    local days = F.Days()
    local raidWeek = days and days <= RAID_WEEK
    local mats = {}
    for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do
        local r = Recipe(c.id)
        if r then
            local w = Weight(c)
            local q = math.max(r.outputQty or 1, 1)
            for _, rg in ipairs(r.reagents or {}) do
                local id = rg.itemID
                if id and not FT.VendorSkip(id) then
                    local x = mats[id]
                    if not x then
                        x = { id = id, score = 0, into = {}, known = false }
                        mats[id] = x
                    end
                    x.score = x.score + w * (rg.qty or 1) / q
                    x.into[#x.into + 1] = c.id
                    if Known(r) then x.known = true end
                end
            end
        end
    end
    local list = {}
    for _, x in pairs(mats) do
        if #x.into >= 2 or x.score >= 6 then list[#list + 1] = x end
    end
    table.sort(list, function(a, b) return a.score > b.score end)
    local looted = FT.Eye and FT.Eye.Looted and FT.Eye.Looted(14) or {}
    local out = {}
    for i = 1, math.min(n or 10, #list) do
        local x = list[i]
        x.market = Market(x.id)
        x.held = FT.Port.Count(x.id)
        x.gathered = looted[x.id]
        local kind = FT.Eye and FT.Eye.KindOf and FT.Eye.KindOf(x.id)
        x.yours = kind and p.kinds and p.kinds[kind] or false -- one of your gathering professions picks it
        local ch7 = x.market.ch7 or 0
        x.note = F.MatNote(x.id)
        local cap = F.Cap(x.id)
        if cap and x.market.price and x.market.price >= cap * 0.9 then
            -- (Update 73) at the Black Market's ceiling: it can't climb further
            x.move, x.moveText = x.held > 0 and "SELL" or "LATE", string.format(L["At the Black Market's %s ceiling: it can't climb past it"], FT.Money(cap, "short"))
        elseif x.held > 0 and (x.yours or p.isGatherer or not x.known) then
            if raidWeek then
                x.move, x.moveText = "SELL", string.format(L["You hold %s: raid week, sell into it"], FT.Num(x.held))
            else
                x.move, x.moveText = "HOLD", string.format(L["You hold %s: hold it, the raids open in %s days"], FT.Num(x.held), days and tostring(days) or "?")
            end
        elseif x.known then
            if not raidWeek and ch7 <= DIP then
                x.move, x.moveText = "DIP", string.format(L["You craft with it and it's down %d%% this week: buy the dip"], math.floor(-ch7 * 100 + 0.5))
            elseif not raidWeek and ch7 < 0.5 then
                x.move, x.moveText = "STOCK", L["You craft with it: stock up while it's cheap"]
            else
                x.move, x.moveText = "BUY", L["You craft with it: buy what you need, it's moving"]
            end
        elseif x.yours then
            x.move, x.moveText = "GATHER", L["Your profession picks it: worth gathering now"]
        elseif not raidWeek and ch7 <= DIP and #x.into >= 2 then
            -- in several raid consumables and cheaper than last week, the raids still ahead: worth buying
            x.move, x.moveText = "DIP", string.format(L["Down %d%% this week, in %d raid consumables: buy the dip before raid week"],
                math.floor(-ch7 * 100 + 0.5), #x.into)
        elseif ch7 >= 0.2 then
            x.move, x.moveText = "LATE", string.format(L["Up %d%% this week: late to buy, good to sell"], math.floor(ch7 * 100 + 0.5))
        else
            x.move, x.moveText = "STEADY", L["About its usual price"]
        end
        out[#out + 1] = x
    end
    return out
end

---------------------------------------------------------------------------
-- (Update 73) The raids' calendar, the ceiling prices, the new materials, Onyxia's fire, a raid night's kit, the
-- basket (research of 29 November: Data/Futures.lua)
---------------------------------------------------------------------------
-- where we are: { key, text, color, days (to the opening), week (since it) }
function F.Phase(now)
    now = now or time()
    local opens = FT.FUTURES and FT.FUTURES.opens
    if not opens then return nil end
    if now < opens then
        local days = math.ceil((opens - now) / 86400)
        if days <= RAID_WEEK then
            return { key = "week", days = days, color = "up", text = string.format(L["Raids open in %d days: raid week, sell into it"], days) }
        end
        return { key = "runup", days = days, color = "accent", text = string.format(L["Raids open in %d days (%s): the run-up, stock now"], days, date("%b %d", opens)) }
    end
    -- (Update 112) raid weeks run from your region's weekly reset (FT.Cal), not seven days from the opening
    local week = math.floor((now - opens) / (7 * 86400)) + 1
    if FT.Cal and FT.Cal.NextReset then
        local first = FT.Cal.NextReset(opens + 60)
        week = now < first and 1 or (math.floor((now - first) / (7 * 86400)) + 2)
    end
    if week == 1 then return { key = "rush", week = 1, color = "up", text = L["Raid week 1: the rush, sell into it"] } end
    if week <= 3 then return { key = "settle", week = week, color = "accent", text = string.format(L["Raid week %d: settling into weekly demand"], week) } end
    return { key = "steady", week = week, color = "text", text = string.format(L["Raid week %d: steady weekly demand, buy the dips, sell before reset day"], week) }
end

-- the Black Market's fixed price for an item: a ceiling no price goes past (nil: none)
function F.Cap(id) return FT.FUTURES and FT.FUTURES.caps and FT.FUTURES.caps[id] or nil end
FT.PriceCap = F.Cap

-- the note on a new key material (nil: none)
function F.MatNote(id) return FT.FUTURES and FT.FUTURES.matNotes and FT.FUTURES.matNotes[id] or nil end

-- the raid-only material (Malleable Essence of Nature) once it's on the market: its id (by its name), else nil
local raidOnlyID
local raidOnlyLooked
-- (the look at the whole market by name runs on its own, a moment after: never in a page's refresh)
local function LookForRaidOnly(ro)
    local want = ro.name:lower()
    for _, r in ipairs(FT.Market.Rows() or {}) do
        local n = FT.Name(r.id)
        if n and n:lower() == want then raidOnlyID = r.id break end
    end
    if raidOnlyID then FT.Fire("FT_RAID_ONLY_FOUND", raidOnlyID) end
end
function F.RaidOnly()
    local ro = FT.FUTURES and FT.FUTURES.raidOnly
    if not ro then return nil, nil end
    if raidOnlyID then return raidOnlyID, ro end
    local now = GetTime()
    if not raidOnlyLooked or now - raidOnlyLooked >= 60 then
        raidOnlyLooked = now
        FT.Debounce("raidOnly", 2, function() LookForRaidOnly(ro) end)
    end
    return nil, ro
end

---------------------------------------------------------------------------
-- (Update 80) Raid crafts: the crafted tier pieces, the raid epics and enchanting's relics. Every one takes
-- Malleable Essence of Nature, which only the raids give (from 9 December), so nobody makes them before; the day the
-- raids open, their other materials are bought. Found from the recipes - any recipe that takes it - so new ones count
-- with no list kept by hand.
---------------------------------------------------------------------------
local TIER_SELL_DAYS = 14 -- after the opening: the rush to make them, then normal
local tier
FT.On("FT_RECIPES_CHANGED", function() tier = nil end)
local function Tier()
    if tier then return tier end
    tier = { pieces = {}, use = {} }
    local mall = FT.FUTURES and FT.FUTURES.malleable
    if not mall then return tier end
    local seen = {}
    for _, r in ipairs(FT.Craft.AllRecipes() or {}) do
        local need
        for _, rg in ipairs(r.reagents or {}) do if rg.itemID == mall then need = rg.qty or 1 end end
        if need and r.output and not seen[r.output] then
            seen[r.output] = true
            tier.pieces[#tier.pieces + 1] = { id = r.output, r = r, mall = need }
            for _, rg in ipairs(r.reagents) do
                local m = rg.itemID
                if m and m ~= mall and not FT.VendorOnly(m) then
                    local u = tier.use[m]
                    if not u then
                        u = { n = 0, total = 0, into = {} }
                        tier.use[m] = u
                    end
                    u.n, u.total = u.n + 1, u.total + (rg.qty or 1)
                    u.into[#u.into + 1] = r.output
                end
            end
        end
    end
    return tier
end

-- what the raid crafts take of an item: { n = recipes, total = all of them once, into, capped (why its supply
-- can't jump) }; nil when none do
function F.TierUse(id)
    local u = id and Tier().use[id]
    if not u then return nil end
    u.capped = FT.FUTURES.tierCapped and FT.FUTURES.tierCapped[id] or nil
    return u
end

-- true for a raid craft (it takes Malleable Essence)
local tierSet
FT.On("FT_RECIPES_CHANGED", function() tierSet = nil end)
function F.IsTier(id)
    if not tierSet then
        tierSet = {}
        for _, p in ipairs(Tier().pieces) do tierSet[p.id] = true end
    end
    return id and tierSet[id] or false
end

-- where the raid crafts are: "stock" before the raids open, "sell" in their first two weeks, nil after;
-- and the days to the opening (negative: since)
function F.TierPhase(now)
    local opens = FT.FUTURES and FT.FUTURES.opens
    if not opens then return nil end
    local days = (opens - (now or time())) / 86400
    if days > 0 then return "stock", days end
    if days > -TIER_SELL_DAYS then return "sell", days end
    return nil, days
end

-- the raid crafts: each with the cost of its materials today (the Malleable part priced once it's listed), what it
-- sells for when listed, and whether a character of yours knows it. Yours first, then the cheapest to make.
function F.TierPieces()
    local roID = F.RaidOnly()
    local roPrice = roID and FT.Price(roID)
    local out = {}
    for _, p in ipairs(Tier().pieces) do
        local cost, unpriced = 0, 0
        for _, rg in ipairs(p.r.reagents) do
            if rg.itemID ~= FT.FUTURES.malleable then
                local pr = FT.Price(rg.itemID) or (type(FT.VENDOR_REAGENTS[rg.itemID]) == "number" and FT.VENDOR_REAGENTS[rg.itemID]) or nil
                if pr then cost = cost + pr * (rg.qty or 1) else unpriced = unpriced + 1 end
            end
        end
        if roPrice then cost = cost + roPrice * p.mall end
        local m = Market(p.id)
        local known = Known(p.r)
        local bits = { string.format(L["materials %s"], FT.Money(math.floor(cost), "short"))
            .. (roPrice and "" or (" + " .. string.format(L["%d Malleable"], p.mall))) }
        if unpriced > 0 then bits[#bits + 1] = string.format(L["%d without a price"], unpriced) end
        if m.price and roPrice then
            local gain = m.price * (1 - FT.Cut()) - cost
            bits[#bits + 1] = string.format(gain >= 0 and L["makes %s"] or L["loses %s"], FT.Money(math.floor(math.abs(gain)), "short"))
        end
        out[#out + 1] = { id = p.id, tier = true, r = p.r, mall = p.mall, cost = cost, unpriced = unpriced, market = m,
            known = known, prof = p.r.prof, move = known and "CRAFT" or "NORECIPE", moveText = table.concat(bits, "  ·  ") }
    end
    table.sort(out, function(a, b)
        if a.known ~= b.known then return a.known end
        if (a.unpriced > 0) ~= (b.unpriced > 0) then return a.unpriced == 0 end
        return a.cost < b.cost
    end)
    return out
end

-- what the raid crafts are made of, most needed first (and the cheaper against its own past, the higher): with
-- the move for now - stock before the opening, hold what you have, sell into the first two weeks
function F.TierMats(n)
    local phase, days = F.TierPhase()
    local out = {}
    for id, u in pairs(Tier().use) do
        if u.n >= 2 and not (FT.VendorItem and FT.VendorItem(id)) then
            local m = Market(id)
            local held = FT.Port.Count(id)
            local cheap = math.max(0, -(m.ch30 or 0))
            local x = { id = id, tierMat = true, market = m, held = held, into = u.into, n = u.n, total = u.total,
                capped = FT.FUTURES.tierCapped and FT.FUTURES.tierCapped[id] or nil,
                score = u.n * (1 + cheap) * (m.price and 1 or 0.3) }
            if not m.price and held == 0 then
                x = nil -- (Update 84) never seen on the auction house and nobody of yours holds it: not gettable yet
            elseif not m.price then
                x.move, x.moveText = "HOLD", L["You hold some: none listed yet"]
            elseif phase == "stock" and held > 0 then
                x.move, x.moveText = "HOLD", string.format(L["Hold it for the raids (in %d days): %d raid crafts take it"], math.ceil(days), u.n)
            elseif phase == "stock" and (m.ch7 or 0) >= 0.15 then
                x.move, x.moveText = "LATE", string.format(L["Climbing already (%s this week): someone is stocking"], FT.Pct(m.ch7))
            elseif phase == "stock" then
                x.move, x.moveText = "STOCK", string.format(L["Stock before the raids (in %d days): %d raid crafts take it, %s across them"],
                    math.ceil(days), u.n, FT.Num(u.total))
            elseif phase == "sell" and held > 0 then
                x.move, x.moveText = "SELL", L["The raids are open and crafters are buying: sell into it"]
            else
                x.move, x.moveText = "STEADY", string.format(L["%d raid crafts take it"], u.n)
            end
            if x then out[#out + 1] = x end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    if n then for i = #out, n + 1, -1 do out[i] = nil end end
    return out
end

-- (Update 84) Stock ahead: the raid enchants' materials (Data\Extra6.lua) - every raider enchants once before an
-- opening, so they climb into it - in the same shape as the raid crafts' materials
function F.EnchantMats(n)
    local days = F.Days()
    local out = {}
    for id, e in pairs(FT.RAID_ENCHANT_MATS or {}) do
        local m = Market(id)
        local held = FT.Port.Count(id)
        if m.price or held > 0 then
            local names = {}
            for i = 1, math.min(2, #e.names) do names[i] = e.names[i] end
            local x = { id = id, market = m, held = held, into = {}, n = #e.names, per = e.per,
                note = L["raid enchants"] .. ": " .. table.concat(names, ", ") .. (#e.names > 2 and (" +" .. (#e.names - 2)) or ""),
                score = e.per * (m.price or 0) / 10000 }
            if days and days > 0 then
                if held > 0 then
                    x.move, x.moveText = "HOLD", string.format(L["Hold it: raiders enchant before the opening (in %d days)"], math.ceil(days))
                elseif (m.ch7 or 0) >= 0.15 then
                    x.move, x.moveText = "LATE", string.format(L["Climbing already (%s this week): raiders are buying"], FT.Pct(m.ch7))
                else
                    x.move, x.moveText = "STOCK", string.format(L["Stock before the opening (in %d days): %d raid enchants take it"], math.ceil(days), #e.names)
                end
            else
                x.move, x.moveText = held > 0 and "SELL" or "STEADY", held > 0 and L["Raiders are enchanting now: sell into it"] or string.format(L["%d raid enchants take it"], #e.names)
            end
            out[#out + 1] = x
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    if n then for i = #out, n + 1, -1 do out[i] = nil end end
    return out
end

-- the line over the raid crafts: where they are, in one sentence
function F.TierHeadline()
    local phase, days = F.TierPhase()
    local n = #Tier().pieces
    if phase == "stock" then
        return string.format(L["%d raid crafts, each needing Malleable Essence from the raids: nobody can make them for %d more days. Their materials are priced as if they won't be made."], n, math.ceil(days))
    elseif phase == "sell" then
        return string.format(L["The raids are open: %d raid crafts can be made now, and their materials are being bought."], n)
    end
    return string.format(L["%d raid crafts, each needing Malleable Essence from the raids."], n)
end

-- Onyxia's fire resistance: the basket, with the move around her first week
function F.Fire()
    local out = {}
    local ph = F.Phase()
    for _, x in ipairs(FT.FUTURES and FT.FUTURES.fire or {}) do
        local m = Market(x.id)
        local held = FT.Port.Count(x.id)
        local move, text
        if ph and ph.key == "rush" and held > 0 then
            move, text = "SELL", string.format(L["You hold %s: Onyxia's first week, sell into it"], FT.Num(held))
        elseif ph and (ph.key == "runup" or ph.key == "week") then
            local usual = m.stats and (m.stats.avg or m.stats.fair)
            if held > 0 then move, text = "HOLD", string.format(L["You hold %s: keep them for Onyxia's first week"], FT.Num(held))
            elseif usual and m.price and m.price <= usual then move, text = "STOCK", L["At or under its usual: stock before Onyxia opens"]
            else move, text = "LATE", L["Already above its usual: late to stock"] end
        elseif held > 0 then
            move, text = "SELL", L["Onyxia's rush is over: what's left sells to the weekly raids"]
        else
            move, text = "STEADY", L["Weekly Onyxia demand"]
        end
        out[#out + 1] = { id = x.id, note = x.note, market = m, move = move, moveText = text, recipe = Recipe(x.id), fire = true }
    end
    return out
end

-- a raid night's kit for a role: { {id, uses, price, total, craft (cheaper to make: its cost each) }, ... }, total
-- (Update 112) each role's kit is written out by hand in Data/Futures.lua (kits), from Wowhead's Forever pages,
-- with Forever's stacking rules (one flask, one food, one crit elixir, one potion cooldown); a night's count
-- from how long each lasts. Rows that are only for some of the role (`only`) are shown but not counted.
F.ROLES = { "tank", "melee", "rogue", "hunter", "caster", "healer" }
function F.KitUses(k, raid)
    local night = (FT.FUTURES.night or {})[raid or "all"] or { hours = 3, pulls = 8 }
    if k.min then return math.max(1, math.ceil(night.hours * 60 / k.min)) end
    if k.pull then return math.max(1, night.pulls * k.pull) end
    if k.flask or k.hyjal then return math.max(1, math.min(k.n or 1, math.ceil(night.hours / 2))) end
    return k.n or 1
end
function F.Kit(role, raid)
    if raid == "all" then raid = nil end
    -- (Update 115, Jay: "a section that isn't filtered by anyone, and it literally just shows you everything") Everyone:
    -- no kit, the whole list
    if role == "all" then return {}, 0 end
    local kits = FT.FUTURES and FT.FUTURES.kits or {}
    local want = kits[role] or kits.melee or {}
    local known = {}
    for _, x in ipairs(F.Consumables(nil)) do known[x.id] = x end
    local list = {}
    for _, k in ipairs(want) do
        -- the flask: the Natural one where it gives its bonus, the classic one everywhere else
        -- (Wowhead: the Natural flasks' recipes drop in the new raids) used once the auction house has one
        local natural
        for _, o in ipairs(want) do if o.hyjal and Market(o.id).price then natural = o end end
        local skip = (k.hyjal and (raid ~= "hyjal" or natural ~= k)) or (k.flask and natural and raid == "hyjal")
        if not skip then list[#list + 1] = k end
    end
    if raid == "onyxia" and FT.FUTURES.kitFire then list[#list + 1] = FT.FUTURES.kitFire end
    local out, total = {}, 0
    for _, k in ipairs(list) do
        local x = known[k.id] or { c = { note = k.why, conf = "confirmed" }, market = Market(k.id), recipe = Recipe(k.id) }
        local uses = F.KitUses(k, raid)
        local price = x.market and x.market.price
        local cap = F.Cap(k.id)
        if price and cap then price = math.min(price, cap) end
        local e = x.recipe and Known(x.recipe) and FT.Craft.Eval(x.recipe)
        local craft = e and e.complete and e.cost and price and e.cost / math.max(x.recipe.outputQty or 1, 1) < price * 0.95
            and e.cost / math.max(x.recipe.outputQty or 1, 1) or nil
        local each = craft or price
        local row = { id = k.id, uses = uses, price = price, craft = craft, total = each and each * uses or nil,
            c = setmetatable({ note = k.why, kitOnly = k.only }, { __index = x.c }), why = k.why, only = k.only,
            market = x.market or {}, recipe = x.recipe, move = x.move, moveText = x.moveText }
        if row.total and not k.only then total = total + row.total end
        out[#out + 1] = row
    end
    return out, total
end

-- the raid basket: a typical raid night's top consumables at today's prices, and how that moved this week
-- ({ total, ch7, n }; nil: not enough priced)
function F.Basket()
    local total, was, n = 0, 0, 0
    for _, x in ipairs(F.Consumables()) do
        if x.rank <= 15 and x.c.conf ~= "unknown" and x.market.price then
            local p = x.market.price
            local cap = F.Cap(x.id)
            if cap then p = math.min(p, cap) end
            local uses = x.c.uses or 1
            total = total + p * uses
            was = was + (x.market.ch7 and p / (1 + x.market.ch7) or p) * uses
            n = n + 1
        end
    end
    if n < 5 then return nil end
    return { total = total, ch7 = was > 0 and total / was - 1 or nil, n = n }
end

-- one line for the page: the raids, and what it sees of you
function F.Headline()
    local days, ev = F.Days()
    if days then
        return string.format(L["The raids open in %d days (%s): consumables usually climb toward raid night"], days, date("%m/%d", ev.t))
    end
    return L["The raids are open: consumables sell best before each raid night"]
end

---------------------------------------------------------------------------
-- PvP (v0.51): what battlegrounds burn through (the PvP study: Wolf Data's Sources.lua, FT.SRC_PVP, ranked), with the move
-- that's yours around Forever's battleground holiday weeks - stock up the week before, sell into the week - and
-- next week's call with how sure. The materials the list is made of beside it.
---------------------------------------------------------------------------
local function BGWeek()
    local now = time()
    for _, e in ipairs(FT.Ahead and FT.Ahead.Events(10, now) or {}) do
        if e.kind == "bg" then return e, e.t <= now end
    end
end
F.BGWeek = BGWeek

-- (Update 73) bracket: { lo, hi } levels (nil: the level-60 kit as before). The kit items that level can use, and
-- the lower potions of that range (Darkspear Islands from 30, Warsong Gulch from 10)
function F.PvP(bracket)
    local bg, on = BGWeek()
    local out = {}
    local list = {}
    for _, x in ipairs(FT.SRC_PVP or {}) do
        local need = FT.PVP_LEVELS and FT.PVP_LEVELS[x[1]]
        if not bracket or not need or need <= bracket[2] then list[#list + 1] = x end
    end
    if bracket and bracket[2] < 60 then
        for _, low in ipairs(FT.PVP_LOWER or {}) do
            if low[2] <= bracket[2] and low[2] >= bracket[1] - 15 then
                list[#list + 1] = { low[1], "everyone", "confirmed", string.format(L["%s: from level %d"], low[3], low[2]) }
            end
        end
    end
    for rank, x in ipairs(list) do
        local id = x[1]
        local m = Market(id)
        local r = Recipe(id)
        local held = FT.Port.Count(id)
        local e = Known(r) and FT.Craft.Eval(r)
        local move, text
        if on and held > 0 then
            move, text = "SELL", string.format(L["You hold %s: %s is on, they sell most now"], FT.Num(held), bg.short)
        elseif e and e.profit and e.profit > 0 then
            move, text = "CRAFT", string.format(L["%s can make it: +%s each"], FT.Craft.KnownByText(r), FT.Money(math.floor(e.profit), "short"))
        elseif bg and not on then
            move, text = "STOCK", string.format(L["Stock up before %s (%s)"], bg.short, date("%b %d", bg.t))
        elseif not m.price then
            move, text = "NONE", L["None listed"]
        else
            move, text = F.ForUse("STEADY", string.format(L["%s listed, %s sold a day"], FT.Num(m.listed or 0), FT.Num(math.floor((m.perDay or 0) + 0.5))))
        end
        out[#out + 1] = { id = id, rank = rank, roles = x[2], conf = x[3], note = x[4], market = m, recipe = r, move = move, moveText = text }
    end
    return out
end

function F.PvPMaterials(n)
    local mats = {}
    for rank, x in ipairs(FT.SRC_PVP or {}) do
        local r = Recipe(x[1])
        if r then
            local w = math.max(0.2, 1 - (rank - 1) / 30)
            local q = math.max(r.outputQty or 1, 1)
            for _, rg in ipairs(r.reagents or {}) do
                local id = rg.itemID
                if id and not FT.VendorSkip(id) then
                    local m = mats[id]
                    if not m then
                        m = { id = id, score = 0, into = {} }
                        mats[id] = m
                    end
                    m.score = m.score + w * (rg.qty or 1) / q
                    m.into[#m.into + 1] = x[1]
                end
            end
        end
    end
    local list = {}
    for _, m in pairs(mats) do list[#list + 1] = m end
    table.sort(list, function(a, b) return a.score > b.score end)
    local bg, on = BGWeek()
    local out = {}
    for i = 1, math.min(n or 10, #list) do
        local m = list[i]
        m.market = Market(m.id)
        m.held = FT.Port.Count(m.id)
        if m.held > 0 and on then
            m.move, m.moveText = "SELL", string.format(L["You hold %s: battleground week, sell into it"], FT.Num(m.held))
        elseif bg and not on then
            m.move, m.moveText = "STOCK", string.format(L["In %d of the kit: stock up before %s"], #m.into, bg.short)
        else
            m.move, m.moveText = "STEADY", L["About its usual price"]
        end
        out[#out + 1] = m
    end
    return out
end

function F.PvPHeadline()
    local bg, on = BGWeek()
    if bg and on then return string.format(L["%s is on: more players in battlegrounds, the kit sells most this week"], bg.short) end
    if bg then return string.format(L["Next battleground week: %s, from %s. Stock up the week before."], bg.short, date("%b %d", bg.t)) end
    return L["What battlegrounds burn through, ranked by how many use it"]
end

---------------------------------------------------------------------------
-- (Update 73) PvP: the calendar line, the kit basket, twinks, the holiday weeks in our own sales, engineering
---------------------------------------------------------------------------
-- one line: this week's battleground and the next
function F.PvPCalendar(now)
    now = now or time()
    local bits = {}
    local n = 0
    for _, e in ipairs(FT.Ahead and FT.Ahead.Events(30, now) or {}) do
        if e.kind == "bg" then
            n = n + 1
            if e.t <= now then
                bits[#bits + 1] = FT.C("up", string.format(L["%s now (to %s): sell the kit into it"], e.short, date("%b %d", e.ends)))
            else
                bits[#bits + 1] = string.format(L["%s from %s"], e.short, date("%b %d", e.t)) .. FT.C("dim", " (" .. L["stock the week before"] .. ")")
            end
            if n >= 2 then break end
        end
    end
    return table.concat(bits, FT.C("dim", "  ·  "))
end

-- the PvP basket: the kit's top items at today's prices, and how that moved this week ({ total, ch7 }; nil: thin)
function F.PvPBasket()
    local total, was, n = 0, 0, 0
    for rank, x in ipairs(FT.SRC_PVP or {}) do
        if rank <= 8 then
            local m = Market(x[1])
            if m.price then
                total = total + m.price
                was = was + (m.ch7 and m.price / (1 + m.ch7) or m.price)
                n = n + 1
            end
        end
    end
    if n < 4 then return nil end
    return { total = total, ch7 = was > 0 and total / was - 1 or nil, n = n }
end

-- Twinks: gear a twink of a bracket (19: levels 10-19, 29, 39, 49) wears, that sells here - from the market and the
-- game's item info (asked for slowly, so the list fills over a minute or two). { {id, level, price, perDay, gold} }
local TWINK_SALES = 0.2
function F.Twinks(hi)
    local out, asked = {}, 0
    for _, r in ipairs(FT.Market.Rows() or {}) do
        if (r.cls == 2 or r.cls == 4) and r.price then
            local rate = FT.Sales.Rate(r.id)
            if rate and (rate.perDay or 0) >= TWINK_SALES then
                local _, _, quality, _, minLevel = FT.GetItemInfo(r.id)
                if minLevel then
                    if minLevel <= hi and minLevel >= hi - 9 and minLevel > 1 and (quality or 0) >= 2 then
                        out[#out + 1] = { id = r.id, level = minLevel, price = r.price, perDay = rate.perDay, gold = r.price * rate.perDay }
                    end
                else
                    asked = asked + 1 -- (FT.GetItemInfo asked for it slowly)
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    for i = #out, 20, -1 do out[i] = nil end
    return out, asked
end

-- a kit item's sales in each battleground's holiday week against the other weeks (our own data):
-- { { name, change }, ... } best first; nil: not enough weeks seen yet
function F.Holiday(id, now)
    now = now or time()
    local days = FT.Feed and FT.Feed.SoldDays and FT.Feed.SoldDays(id)
    if not days then return nil end
    local DAY = 86400
    local inWeek = {}
    for _, e in ipairs(FT.SRC_EVENTS or {}) do
        if e[3] == "bg" and e[1] < now then
            local name = (e[4]:match(": (.+)$") or e[4])
            local d0 = math.floor(e[1] / DAY)
            for d = d0, d0 + math.floor((e[2] or 168) / 24) - 1 do inWeek[d] = name end
        end
    end
    local by, base, baseN = {}, 0, 0
    local today = math.floor(now / DAY)
    for d, v in pairs(days) do
        if d > today - 60 and d < today then
            local name = inWeek[d]
            if name then
                local x = by[name] or { sum = 0, n = 0 }
                x.sum, x.n = x.sum + v, x.n + 1
                by[name] = x
            else
                base, baseN = base + v, baseN + 1
            end
        end
    end
    if baseN < 7 then return nil end
    local avg = base / baseN
    if avg <= 0 then return nil end
    local out = {}
    for name, x in pairs(by) do
        if x.n >= 3 then out[#out + 1] = { name = name, change = (x.sum / x.n) / avg - 1 } end
    end
    if #out == 0 then return nil end
    table.sort(out, function(a, b) return a.change > b.change end)
    return out
end

-- Engineering's battleground goods: bombs, grenades, charges - what an engineer makes against what they sell for
local ENG_WORDS = { "bomb", "grenade", "charge", "dynamite", "sapper", "net", "rocket" }
function F.Engineering()
    local out = {}
    for _, r in ipairs(FT.Craft.AllRecipes() or {}) do
        if r.prof == "Engineering" and r.output then
            local name = (r.name or FT.Name(r.output) or ""):lower()
            local hit = false
            for _, w in ipairs(ENG_WORDS) do if name:find(w, 1, true) then hit = true break end end
            if hit then
                local rate = FT.Sales.Rate(r.output)
                local e = FT.Craft.Eval(r)
                if rate and (rate.perDay or 0) >= 0.5 and e and e.complete and e.revenue and e.cost then
                    out[#out + 1] = { id = r.output, recipe = r, cost = e.cost / math.max(r.outputQty or 1, 1), profit = e.profit,
                        perDay = rate.perDay, known = Known(r) }
                end
            end
        end
    end
    table.sort(out, function(a, b) return (a.profit or 0) > (b.profit or 0) end)
    for i = #out, 16, -1 do out[i] = nil end
    return out
end
