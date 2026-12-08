-- Wolf: the sell-down plan (Update 81; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- A pile - more of something than you can sell in three days at a seller's share - sold down instead of dumped:
-- every outlet it has (sold as it is, and each recipe you or your crew know that turns it into something that
-- sells), each paying what it pays and taking what its market takes a day; filled best-paying first, a day at a
-- time. It holds what the Outlook expects to rise (a share of it, until the reason comes), never sells under its
-- usual price (the floor), and sells first while a spike lasts.
---------------------------------------------------------------------------
local SD = {}
FT.SellDown = SD

local SHARE = 0.2        -- one seller's share of what sells a day (the Buy list's, Production's)
local PILE_DAYS = 3      -- more than this many days of your share: a pile
local MIN_WORTH = 200000 -- 20g: smaller lots aren't worth a plan
local MAX_DAYS = 30

local function Rate(id)
    local r = FT.Sales and FT.Sales.Rate(id)
    return r and r.perDay or 0
end

-- what an item brings sold now, each (after the cut and the listing), and its usual price
local function Unit(id, qty)
    local sale = FT.Calc and FT.Calc.Sell and FT.Calc.Sell(id, math.max(1, qty), nil, 24)
    local net = sale and sale.take and ((sale.take - (sale.deposit or 0)) / math.max(1, qty)) or nil
    local st = FT.An and FT.An.Stats(id)
    local usual = st and (st.normal or st.fair or st.avg) or nil
    return net, usual, sale and sale.unit
end

-- the recipes that turn it into something that sells: { r, need (of it a craft), perItem (gold each of it brings
-- that way, after the other materials), cap (of it a day: a seller's share of the product's sales) }
local function Crafts(id)
    local out = {}
    for _, r in ipairs((FT.Craft.UsedIn(id)) or {}) do
        local known = next(r.knownBy or {}) ~= nil
        local need
        for _, rg in ipairs(r.reagents or {}) do if rg.itemID == id then need = rg.qty or 1 end end
        local perDay = Rate(r.output)
        if need and perDay >= 1 then
            local e = FT.Craft.Eval(r)
            local outNet = Unit(r.output, math.max(1, math.floor(perDay * SHARE)))
            if e and e.complete and outNet then
                local others = 0
                for _, part in ipairs(e.parts or {}) do
                    if part.itemID ~= id then others = others + (part.unit or 0) * (part.qty or 1) end
                end
                local perCraft = outNet * (r.outputQty or 1) - others
                local perItem = perCraft / need
                local cap = math.floor(perDay * SHARE / math.max(1, r.outputQty or 1)) * need
                if perItem > 0 and cap >= need then
                    out[#out + 1] = { r = r, need = need, perItem = perItem, cap = cap, known = known, crew = false }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.perItem > b.perItem end)
    return out
end

-- is it a pile: { days (at your share, sold as it is), perDay } or nil
function SD.Pile(id, qty, price)
    if FT.LITE or not (id and qty and qty > 0) then return nil end
    price = price or FT.Price(id)
    if not price or price * qty < MIN_WORTH then return nil end
    local perDay = Rate(id)
    if perDay <= 0 then return nil end
    -- (Update 82, the audit) one call per item: what the brain says to hold for a reason (the raids, the raid crafts,
    -- rising demand) isn't sold down - every page then says the same thing about it
    local b = FT.Brain and FT.Brain.Call and FT.Brain.Call(id, FT.An.Stats(id))
    if b and (b.verdict == "BUY" or (b.imp and b.imp.dir == "up")) then return nil end
    -- (Update 82) what a recipe bet keeps isn't part of the pile
    local bet = FT.Bets and FT.Bets.For(id)
    if bet and bet.score >= 0.04 then qty = qty - bet.cap end
    if qty <= 0 or price * qty < MIN_WORTH then return nil end
    local days = qty / (perDay * SHARE)
    if days <= PILE_DAYS then return nil end
    return { days = days, perDay = perDay }
end

-- The plan for qty of an item: { days (to clear it all), today = { { kind = "raw"/"craft", qty, each, r, crafts } },
-- hold (how many held for the Outlook's reason), holdWhy, total (gold from the plan), dump (from selling it all
-- as it is now), more (total - dump), floor, under (true: the price is under its usual today - raw waits) }
local planCache = {}
function SD.Plan(id, qty)
    if FT.LITE or not (id and qty and qty > 0) then return nil end
    local key = id .. ":" .. qty
    local c = planCache[key]
    if c and GetTime() - c.at < 60 then return c.plan end
    local plan = SD.Make(id, qty)
    planCache[key] = { at = GetTime(), plan = plan }
    return plan
end

function SD.Make(id, qty)
    local perDay = Rate(id)
    local rawEach, usual = Unit(id, math.max(1, math.floor(perDay * SHARE)))
    if not rawEach then return nil end
    local plan = { id = id, qty = qty, today = {}, floor = usual, total = 0 }
    -- what selling it all at once would bring (the Calculator walks it down the listings)
    local dumpEach = Unit(id, qty)
    plan.dump = (dumpEach or rawEach) * qty
    -- the Outlook: hold a share when it leans up for a reason; sell first while a spike lasts
    local ol = FT.Outlook and FT.Outlook.For(id)
    local sell = qty
    if ol and ol.lean == "up" then
        local share = math.min(0.5, math.max(0.1, ol.move * 2))
        plan.hold = math.floor(qty * share)
        plan.holdWhy = ol.why[1] or L["the Outlook leans up"]
        sell = qty - plan.hold
    end
    -- (Update 82) waiting on a recipe nobody has found: keep a few days of the demand to come (Extra\Logic14.lua)
    local bet = FT.Bets and FT.Bets.For(id)
    if bet and bet.score >= 0.04 then
        plan.hold = math.min(qty, math.max(plan.hold or 0, bet.cap))
        plan.holdWhy = bet.why
        sell = qty - plan.hold
    end
    plan.spike = ol and ol.mv and ol.mv >= 0.10 and ol.lean == "down" or false
    local price = FT.Price(id)
    plan.under = usual and price and price < usual * 0.97 and not plan.spike or false
    -- the outlets: raw (a seller's share a day, not under the floor) and each recipe that pays more each
    local outlets = {}
    local rawCap = math.max(1, math.floor(perDay * SHARE))
    outlets[#outlets + 1] = { kind = "raw", perItem = rawEach, cap = plan.under and 0 or rawCap, each = rawEach }
    for _, c in ipairs(Crafts(id)) do
        if c.perItem > rawEach * 1.05 then
            outlets[#outlets + 1] = { kind = "craft", perItem = c.perItem, cap = c.cap, r = c.r, need = c.need, known = c.known }
        end
    end
    -- while a spike lasts, raw goes first (it pays now); otherwise the best-paying first
    table.sort(outlets, function(a, b)
        if plan.spike and (a.kind == "raw") ~= (b.kind == "raw") then return a.kind == "raw" end
        return a.perItem > b.perItem
    end)
    -- day by day: each outlet takes up to its cap
    local left, day = sell, 0
    while left > 0 and day < MAX_DAYS do
        day = day + 1
        local moved = 0
        for _, o in ipairs(outlets) do
            if left <= 0 then break end
            local take = math.min(left, o.cap)
            if o.kind == "craft" then take = take - take % o.need end
            if take > 0 then
                left = left - take
                moved = moved + take
                plan.total = plan.total + take * o.perItem
                if day == 1 then
                    plan.today[#plan.today + 1] = { kind = o.kind, qty = take, each = o.perItem, r = o.r,
                        crafts = o.need and math.floor(take / o.need) or nil, known = o.known }
                end
            end
        end
        if moved == 0 then break end
    end
    plan.days = left > 0 and nil or day
    plan.left = left
    plan.more = plan.total - plan.dump * (sell / qty)
    return plan
end

-- the plan in one line: "Sell down over 4 days: today 470 into Flask of Supreme Power, 2,000 as it is · 640g more
-- than dumping it"
function SD.Line(p)
    if not p then return nil end
    local sep = FT.C("dim", "  ·  ")
    -- (bits apart: a narrow row drops the last ones, never cuts one)
    local bits = { (p.days == 1 and L["Sell it all today"]) or (p.days and string.format(L["Sell a few a day for %d days"], p.days))
        or string.format(L["Sell a few a day: more than %d days"], MAX_DAYS) }
    if p.more and p.more >= 10000 then
        bits[#bits + 1] = FT.C("up", string.format(L["%s more than selling it all at once"], FT.Money(math.floor(p.more), "short")))
    end
    if p.under then bits[#bits + 1] = FT.C("accent", L["under its usual price: not as it is today"]) end
    if p.hold and p.hold > 0 then bits[#bits + 1] = string.format(L["hold %s"], FT.Num(p.hold)) end
    for k, t in ipairs(p.today) do
        local what = t.kind == "raw" and string.format(L["%s as it is"], FT.Num(t.qty))
            or string.format(L["%s into %s"], FT.Num(t.qty), FT.ItemText(t.r.output, 22))
        bits[#bits + 1] = (k == 1 and (L["today"] .. " ") or "") .. what
    end
    if #p.today == 0 then bits[#bits + 1] = L["nothing today"] end
    return table.concat(bits, sep)
end

-- the plan in a few lines (a hover)
function SD.Lines(p)
    if not p then return {} end
    local out = {}
    out[#out + 1] = string.format(L["%s of it: a seller's share of what sells a day goes each day, best-paying first."], FT.Num(p.qty))
    for _, t in ipairs(p.today) do
        if t.kind == "raw" then
            out[#out + 1] = string.format(L["Today: %s as it is, about %s each"], FT.Num(t.qty), FT.Money(math.floor(t.each), "short"))
        else
            out[#out + 1] = string.format(L["Today: %s into %d %s (%s), about %s each of it"], FT.Num(t.qty), t.crafts or 0,
                FT.ItemText(t.r.output, 30), t.known and L["yours"] or L["no one of yours knows it"], FT.Money(math.floor(t.each), "short"))
        end
    end
    if p.floor then out[#out + 1] = string.format(L["Never under its usual price, %s."], FT.Money(math.floor(p.floor), "short")) end
    if p.spike then out[#out + 1] = L["Its price is up on its week: what goes as it is goes first, while it lasts."] end
    if p.hold and p.hold > 0 then out[#out + 1] = string.format(L["Held: %s (%s)."], FT.Num(p.hold), p.holdWhy or "") end
    out[#out + 1] = string.format(L["The plan brings about %s; selling it all as it is now, about %s."],
        FT.Money(math.floor(p.total), "short"), FT.Money(math.floor(p.dump), "short"))
    return out
end

-- today's crafts of a plan into Production (the ones a character of yours knows)
function SD.ToProduction(p)
    local n = 0
    for _, t in ipairs(p and p.today or {}) do
        if t.kind == "craft" and t.known and (t.crafts or 0) > 0 then
            FT.Queue.Set(t.r.key, (FT.Queue.Count(t.r.key) or 0) + t.crafts)
            n = n + 1
        end
    end
    return n
end
