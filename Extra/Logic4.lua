-- Wolf: a spare file (v0.59). Holds (Update 69): Level it up's route - from your skill to 300 on the path most
-- players follow (wow-professions.com), each step priced at this realm's prices today, a cheaper step offered on the
-- days one is (Wowhead's guides, the main guide's own alternatives), the total, and one shopping list. And Flip it >
-- Leveling mats: the materials those routes eat, BUY THE DIP / FAIR / WAIT / SELL INTO THE RUSH. Full Wolf only.
local _, FT = ...
local L = FT.L

local Lv = {}
FT.Level = Lv

local CHEAPER_BY, CHEAPER_MIN = 0.05, 2000 -- a deviation is offered when it saves 5% of the step and 20s or more
local MAX_OVER = 1.3                         -- the shopping list's most to pay: 30% over today's price

function Lv.Route(prof) return FT.LEVEL_ROUTES and FT.LEVEL_ROUTES[prof] end

function Lv.HasRoute(prof) return not FT.LITE and Lv.Route(prof) ~= nil end

-- a step as a table: { from, to, name, recipe, output, crafts, how, src, mats = { {id, n}, ... } }
local function Step(s)
    local mats = {}
    local m = s[9] or {}
    for i = 1, #m, 2 do mats[#mats + 1] = { id = m[i], n = m[i + 1] } end
    return { from = s[1], to = s[2], name = s[3], recipe = s[4], output = s[5], crafts = s[6], how = s[7], src = s[8],
        mats = mats }
end

-- one of an item: Craft it's own cheapest way (the auction house walked up its book for `qty`, a vendor, or made)
local function Unit(id, qty)
    local u, via
    if FT.Craft and FT.Craft.UnitCost then u, via = FT.Craft.UnitCost(id, qty) end
    if not u then u = FT.Price(id); via = u and "ah" or nil end
    return u, via
end

-- what `frac` of a step costs: copper, every material priced (false: one has no price yet)
local function Cost(st, frac)
    local total, complete = 0, true
    for _, m in ipairs(st.mats) do
        local qty = m.n * frac
        local u = Unit(m.id, math.ceil(qty))
        if u then total = total + u * qty else complete = false end
    end
    return total, complete
end
Lv.Cost = Cost

-- your skill in a profession (the character you're on; nil: not learned or not seen yet)
function Lv.Skill(prof)
    local p = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs()
    return p and p[prof]
end

-- The route from `skill` (default: yours) to 300: { steps = { {st, crafts, cost, complete, better = {st, cost,
-- saves}} }, total, best (with the cheaper steps), skill }; nil: no route for it
function Lv.Plan(prof, skill)
    local r = Lv.Route(prof)
    if not r then return nil end
    skill = skill or Lv.Skill(prof) or 1
    local alts = {}
    for _, s in ipairs(r.alt) do alts[#alts + 1] = Step(s) end
    local out, total, best = {}, 0, 0
    for _, s in ipairs(r.main) do
        local st = Step(s)
        if st.to > skill then
            local lo = math.max(st.from, skill)
            local span = math.max(st.to - st.from, 1)
            local frac = (st.to - lo) / span
            if st.to - st.from <= 1 then frac = 1 end -- a one-point step (a rod, the stone): made whole
            local cost, complete = Cost(st, frac)
            local row = { st = st, crafts = math.max(1, math.ceil(st.crafts * frac)), cost = cost, complete = complete, from = lo }
            -- a deviation over this stretch, cheaper today
            for _, a in ipairs(alts) do
                local olo, ohi = math.max(lo, a.from), math.min(st.to, a.to)
                if ohi - olo >= math.min(5, st.to - lo) and a.to - a.from > 0 then
                    local share = (ohi - olo) / (st.to - lo)
                    local ac, acomplete = Cost(a, (ohi - olo) / (a.to - a.from))
                    local mine = cost * share
                    local saves = mine - ac
                    if acomplete and complete and saves >= math.max(CHEAPER_MIN, mine * CHEAPER_BY)
                        and (not row.better or saves > row.better.saves) then
                        row.better = { st = a, cost = ac, saves = saves, from = olo, to = ohi,
                            crafts = math.max(1, math.ceil(a.crafts * (ohi - olo) / (a.to - a.from))) }
                    end
                end
            end
            out[#out + 1] = row
            total = total + cost
            best = best + cost - (row.better and row.better.saves or 0)
        end
    end
    return { steps = out, total = total, best = best, skill = skill, notes = r.notes }
end

-- the shopping list of a plan: { {id, qty, max} } - what the route needs that you don't hold (bags and bank) and
-- don't make on the way, from the auction house (vendor materials: from the vendor, not on the list)
function Lv.Shopping(plan)
    if not plan then return {} end
    local made, need = {}, {}
    for _, row in ipairs(plan.steps) do
        if row.st.output and row.st.output > 0 then made[row.st.output] = true end
    end
    for _, row in ipairs(plan.steps) do
        local span = math.max(row.st.to - row.st.from, 1)
        local frac = row.st.to - row.st.from <= 1 and 1 or (row.st.to - row.from) / span
        for _, m in ipairs(row.st.mats) do
            if not made[m.id] then need[m.id] = (need[m.id] or 0) + m.n * frac end
        end
    end
    local out = {}
    for id, n in pairs(need) do
        local have = (GetItemCount and GetItemCount(id, true)) or 0
        local qty = math.ceil(n) - have
        if qty > 0 then
            local u, via = Unit(id, qty)
            if via ~= "vendor" and via ~= "vendor~" then
                out[#out + 1] = { id = id, qty = qty, max = u and math.floor(u * MAX_OVER) or nil, unit = u }
            end
        end
    end
    table.sort(out, function(a, b) return (a.unit or 0) * a.qty > (b.unit or 0) * b.qty end)
    return out
end

---------------------------------------------------------------------------
-- Leveling mats (Flip it): what the routes eat - everyone follows the same guide, so its materials rise when
-- people level and dip when they don't
---------------------------------------------------------------------------
local matsCache, matsFor
-- { {id, steps = { "Tailoring 250-280", ... }, profs, call ("BUY"/"FAIR"/"WAIT"/"SELL"), dev, climbing} }
function Lv.Mats()
    local rows = FT.Market.Rows()
    if matsCache and matsFor == rows then return matsCache end
    local by = {}
    for prof, r in pairs(FT.LEVEL_ROUTES or {}) do
        for _, s in ipairs(r.main) do
            local st = Step(s)
            for _, m in ipairs(st.mats) do
                local x = by[m.id]
                if not x then x = { id = m.id, steps = {}, n = 0 }; by[m.id] = x end
                x.steps[#x.steps + 1] = string.format("%s %d-%d", L[prof] or prof, st.from, st.to)
                x.n = x.n + m.n
            end
        end
    end
    local out = {}
    for id, x in pairs(by) do
        local p = FT.Price(id)
        local st = FT.An and FT.An.Stats(id)
        local usual = st and (st.avg or st.fair) or FT.Hist.Typical(id, 30)
        local rate = FT.Sales.Rate(id)
        if p and usual and usual > 0 and rate and (rate.sold or 0) >= 3 then
            local dev = p / usual - 1
            -- demand climbing: this week's sales speed against the month's (the robot's days)
            local climbing
            local days = FT.Feed and FT.Feed.SoldDays and FT.Feed.SoldDays(id)
            if days then
                local today = math.floor(time() / 86400) -- (the robot's days are UTC days)
                local wk, mo, nw, nm = 0, 0, 0, 0
                for d, v in pairs(days) do
                    if d > today - 7 then wk, nw = wk + v, nw + 1 end
                    if d > today - 30 then mo, nm = mo + v, nm + 1 end
                end
                if nw >= 3 and nm >= 10 and mo > 0 then climbing = (wk / nw) > (mo / nm) * 1.25 end
            end
            local call
            if dev <= -0.15 then call = "BUY"
            elseif dev >= 0.25 then call = "SELL"
            elseif dev >= 0.08 then call = "WAIT"
            else call = "FAIR" end
            x.price, x.usual, x.dev, x.call, x.climbing, x.perDay = p, usual, dev, call, climbing or nil, rate.perDay
            out[#out + 1] = x
        end
    end
    local RANK = { BUY = 0, SELL = 1, WAIT = 2, FAIR = 3 }
    table.sort(out, function(a, b)
        if RANK[a.call] ~= RANK[b.call] then return RANK[a.call] < RANK[b.call] end
        return math.abs(a.dev) > math.abs(b.dev)
    end)
    matsCache, matsFor = out, rows
    return out
end

Lv.CALL_LABEL = { BUY = "BUY THE DIP", FAIR = "FAIR", WAIT = "WAIT", SELL = "SELL INTO THE RUSH" }
Lv.CREDIT = "Routes: wow-professions.com (the main path) and Wowhead (the cheaper steps some days)."
