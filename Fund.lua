-- Wolf: Invest as a fund (Update 124, Jay: "the invest tab could also be diversified... we can add a lot of different
-- investment opportunities in there"). Every idea is a position-to-be with a reason, a size, a way out and a worst
-- case; every position you take keeps its reason, and Wolf watches the reason, not only the price. The ideas are the
-- brain's own BUY calls (Extra/Logic5.lua: each carries the rule that made it), grouped by why, plus what sells near
-- its vendor floor; "calls like this" is the brain's own record for those rules (Analytics.lua: An.RuleRecord).
local _, FT = ...
local L = FT.L

local F = {}
FT.Invest = F

-- why: the brain's rules, as one reason each (a label, the way out, and the rules whose record it is)
F.REASONS = {
    raid = { label = "RAID WEEK", out = "Sell as the raids start: crafters and raiders buy then.",
        rules = { "raidprep", "raiddip", "tier", "tierdip" } },
    level = { label = "LEVELING WAVE", out = "Sell over two weeks as levelers buy it.", rules = { "input", "inputdip" } },
    enchant = { label = "ENCHANT DEMAND", out = "Sell when raids and new gear bring enchanters in.", rules = {} },
    bet = { label = "RECIPE BET", out = "Sell when the recipe turns up. Small on purpose.", rules = { "recipebet", "cheapbet" } },
    demand = { label = "RISING DEMAND", out = "Sell into the climb; keep a few while it holds.", rules = { "growing", "realbuyers" } },
    cost = { label = "UNDER ITS COST", out = "Sell when it's back over what it costs to make.", rules = { "undercost", "stapledip" } },
    floor = { label = "NEAR THE VENDOR FLOOR", out = "Sell when it's back to its usual price; the vendor is the floor.", rules = {} },
    event = { label = "EVENT", out = "Sell while the event runs.", rules = {} },
}
F.ORDER = { "raid", "level", "enchant", "demand", "cost", "bet", "floor", "event" }
local TAG_REASON = {}
for k, r in pairs(F.REASONS) do for _, t in ipairs(r.rules) do TAG_REASON[t] = k end end
-- enchanting's materials: dust, essences, shards (Craft.lua's own list)
local function EnchantMat(id) return FT.Enchant and FT.Enchant.IsMat(id) end
local SIZE_SHARE = { full = 0.10, half = 0.06, small = 0.03 }

local function Price(id)
    local s = FT.An and FT.An.Stats(id)
    return s and s.price or nil, s
end

-- calls like these: right, out of (the brain's real calls, then its seeded record)
function F.Record(reason)
    local r, n = 0, 0
    for _, t in ipairs(F.REASONS[reason] and F.REASONS[reason].rules or {}) do
        local a, b = FT.An.RuleRecord(t)
        r, n = r + (a or 0), n + (b or 0)
    end
    return r, n
end

-- how many: a share of the gold above your floor by the call's size, no more than about four days of what sells,
-- and no more than half of what's listed now (more than that and your own buying moves the price)
local function Size(id, price, size, perDay, listed)
    -- your mandate (The Book, Portfolio.lua: Steady, Balanced, Aggressive) scales it: Balanced is as above
    local mandate = FT.Fund and FT.Fund.BuyShare and FT.Fund.BuyShare() or 0.5
    local budget = FT.Spendable() * (SIZE_SHARE[size] or 0.03) * (mandate / 0.5)
    local n = math.floor(budget / math.max(price, 1))
    local cap = math.max(1, math.floor((perDay or 1) * 4))
    n = math.min(n, cap)
    if listed and listed > 0 then n = math.min(n, math.floor(listed / 2)) end
    if n < 1 then return nil end
    return n
end

function F.Idea(id, reason, call, s)
    s = s or select(2, Price(id))
    if not (s and s.price) then return nil end
    local price = s.price
    local perDay = s.sales and s.sales.perDay or 0
    local qty = Size(id, price, call and call.size or "small", perDay, s.listed)
    if not qty then return nil end
    local vend = FT.VendorSell and FT.VendorSell(id) or 0
    local r, n = F.Record(reason)
    return { id = id, reason = reason, label = F.REASONS[reason].label, qty = qty, cost = qty * price, price = price,
        -- (Update 125, Jay: "it should just be buy") the reason in plain words, never the brain's "Buy under X"
        -- (Update 125, the finish check: the way out said "levelers" under a raid reason) one way out that's always
        -- true: back to its usual price; an event's own
        why = call and (call.plain or call.say or (call.why and call.why[1])) or nil,
        out = reason == "event" and L[F.REASONS.event.out] or L["Sell when it's back to its usual price."],
        worst = qty * (vend or 0), right = r, of = n, perDay = perDay, tag = call and call.tag }
end

-- "What I'd add this week": the brain's BUY calls by reason, then what sells near its floor; what you hold already
-- and what you set aside are left out. Worked out when asked, kept until prices move.
local ideasCache, ideasAt
function F.Ideas()
    local key = FT.Hist and FT.Hist.MarketTime and FT.Hist.MarketTime() or 0
    if ideasCache and ideasAt == key then return ideasCache end
    -- the loss guard stopped new buys (The Book): none until you say go on
    if FT.Fund and FT.Fund.Paused and FT.Fund.Paused() then return {} end
    local out, seen = {}, {}
    local db = F.DB()
    local B = FT.Brain
    local function Add(x) if x and not seen[x.id] then seen[x.id] = true; out[#out + 1] = x end end
    for _, id in ipairs(B and B.Candidates and B.Candidates() or {}) do
        if not db.skip[id] and not db.pos[id] and (FT.Port and FT.Port.Count(id) or 0) == 0 then
            local c = B.Call(id)
            if c and c.verdict == "BUY" then
                local reason = EnchantMat(id) and "enchant" or TAG_REASON[c.tag] or "demand"
                local _, s = Price(id)
                if s and s.price then Add(F.Idea(id, reason, c, s)) end
            end
        end
    end
    -- near the vendor floor: little room to fall
    if FT.Tabs and FT.Tabs.signals and FT.Tabs.signals.HoldLaneRows then
        local ok, rows = pcall(FT.Tabs.signals.HoldLaneRows)
        for _, r in ipairs(ok and rows or {}) do
            if r.id and not seen[r.id] and not db.skip[r.id] and not db.pos[r.id] and (FT.Port.Count(r.id) or 0) == 0 then
                local _, s = Price(r.id)
                local vend = FT.VendorSell and FT.VendorSell(r.id)
                if s and s.price and vend and vend > 0 and s.price <= vend * 1.6 then Add(F.Idea(r.id, "floor", { size = "small" }, s)) end
            end
        end
    end
    -- the events ahead: what the season book says to stock (Events.lua)
    for _, e in ipairs(FT.Events and FT.Events.Stock and FT.Events.Stock() or {}) do
        if not seen[e.id] and not db.skip[e.id] and not db.pos[e.id] then
            local _, s = Price(e.id)
            if s and s.price then
                local x = F.Idea(e.id, "event", { size = "half", say = e.why }, s)
                if x then x.out = e.out or x.out; Add(x) end
            end
        end
    end
    local rank = {}
    for i, k in ipairs(F.ORDER) do rank[k] = i end
    table.sort(out, function(a, b)
        if rank[a.reason] ~= rank[b.reason] then return rank[a.reason] < rank[b.reason] end
        return a.cost > b.cost
    end)
    -- a few of each reason, so the list is varied: every reason's best first, then their seconds, then thirds (12 in
    -- all), kept in the reasons' order
    local byReason, varied = {}, {}
    for _, x in ipairs(out) do
        local r = byReason[x.reason] or {}
        byReason[x.reason] = r
        r[#r + 1] = x
    end
    for round = 1, 3 do
        for _, k in ipairs(F.ORDER) do
            local x = byReason[k] and byReason[k][round]
            if x and #varied < 12 then varied[#varied + 1] = x end
        end
    end
    table.sort(varied, function(a, b)
        if rank[a.reason] ~= rank[b.reason] then return rank[a.reason] < rank[b.reason] end
        return a.cost > b.cost
    end)
    ideasCache, ideasAt = varied, key
    return varied
end
-- (Update 125, the finish check) is it one of Invest's picks now: the pick, or nil (Gathering and the rest agree)
function F.PickOf(id)
    for _, x in ipairs(F.Ideas()) do if x.id == id then return x end end
    return nil
end
FT.On("FT_PRICES_CHANGED", function() ideasCache = nil end)
FT.On("FT_INVEST_CHANGED", function() ideasCache = nil end)

---------------------------------------------------------------------------
-- Positions: what you took (and what you already hold that the brain backs), each with its reason
---------------------------------------------------------------------------
function F.DB()
    FT.db.invest = FT.db.invest or {}
    local d = FT.db.invest
    d.pos = d.pos or {}
    d.skip = d.skip or {}
    return d
end

function F.Take(x)
    local d = F.DB()
    d.pos[x.id] = { reason = x.reason, at = time(), qty = x.qty, price = x.price, tag = x.tag }
    if FT.Shop and FT.Shop.Add then FT.Shop.Add(x.id, x.qty, math.floor(x.price * 1.1)) end
    FT.Fire("FT_INVEST_CHANGED")
end
function F.Skip(x)
    F.DB().skip[x.id] = time()
    FT.Fire("FT_INVEST_CHANGED")
end
function F.Close(id)
    F.DB().pos[id] = nil
    FT.Fire("FT_INVEST_CHANGED")
end

-- status from the brain's call now, for someone who holds it:
--   "look": the reason broke (the call turned to SELL on a fade, a cost it's over, a web turning down) or it's 15%
--            under what you paid; "sell": it reached its high (a spike, its high); "plan": on plan
local BROKE = { fading = true, overcost = true, webdown = true, supply = true }
local READY = { pushed = true, highsell = true, split = true, spike = true, high = true }
local function Status(id, paid)
    local c = FT.Brain and FT.Brain.Call and FT.Brain.Call(id)
    local price = Price(id)
    if price and paid and price < paid * 0.85 then return "look", L["15% or more under what you paid: the reason may be gone."], c end
    if c and c.verdict == "SELL" then
        if BROKE[c.tag] then return "look", c.plain or L["The reason changed."], c end
        return "sell", c.plain or L["It reached its high: sell some."], c
    end
    -- (Update 125) a holder's words: Hold, sell at X (the brain's "have" line), never its buying line
    local function Said(x) return x and ((x.have or "") .. (x.plain and ("  ·  " .. x.plain) or "")) or nil end
    if c and READY[c.tag] then return "sell", Said(c), c end
    return "plan", Said(c), c
end

-- { id, qty, paid (each), price, reason, label, status, line, since (days), call }
function F.Positions()
    local d = F.DB()
    local out = {}
    for id, p in pairs(d.pos) do
        local held = FT.Port.Count(id) or 0
        local price = Price(id)
        local paid = FT.PaidEach and FT.PaidEach(id) or p.price
        if held > 0 or (time() - (p.at or 0)) < 3 * 86400 then
            local st, line, c = Status(id, paid)
            out[#out + 1] = { id = id, qty = held > 0 and held or p.qty, paid = paid, price = price, reason = p.reason,
                label = F.REASONS[p.reason] and F.REASONS[p.reason].label or "", status = st, line = line, call = c,
                since = math.floor((time() - (p.at or time())) / 86400), waiting = held == 0 }
        end
    end
    -- what you already hold that the brain has a buying reason for: shown as positions too (yours, not taken here)
    for id in pairs(FT.Port.Holdings and FT.Port.Holdings() or {}) do
        if not d.pos[id] then
            local c = FT.Brain and FT.Brain.Call and FT.Brain.Call(id)
            local reason = c and (EnchantMat(id) and "enchant" or TAG_REASON[c.tag])
            local price = Price(id)
            local held = FT.Port.Count(id) or 0
            if reason and price and held > 0 and price * held >= 50000 then
                local paid = FT.PaidEach and FT.PaidEach(id)
                local st, line = Status(id, paid)
                out[#out + 1] = { id = id, qty = held, paid = paid, price = price, reason = reason,
                    label = F.REASONS[reason].label, status = st, line = line, call = c, held = true }
            end
        end
    end
    local RANK = { look = 0, sell = 1, plan = 2 }
    table.sort(out, function(a, b)
        if RANK[a.status] ~= RANK[b.status] then return RANK[a.status] < RANK[b.status] end
        return (a.price or 0) * a.qty > (b.price or 0) * b.qty
    end)
    return out
end
