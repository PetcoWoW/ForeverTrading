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

function Lv.HasRoute(prof) return Lv.Route(prof) ~= nil end -- (Update 90, Jay: Wolf Beta has the routes too)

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
    -- (89.10) a vendor's (thread, dye, flux, vials): never "ah", even with only the auction house's price to go on
    if not u then u = FT.Price(id); via = u and (FT.VendorOnly(id) and "vendor~" or "ah") or nil end
    return u, via
end

-- (89.10, Jay: "you're not going to hit it every time on every recipe with the exact amount... there needs to be a
-- little extra") the guides' craft counts are averages: half the time they come up short as a recipe turns yellow and
-- green. Spare crafts, so the materials are enough about 9 times in 10: a step of P points in N crafts skills up
-- P/N of the time on average; the crafts it takes vary by sqrt(P(1-p))/p (a negative binomial), and 1.28 of those
-- covers 90%. An orange step (one point a craft) needs none.
Lv.SURE = 1.28
function Lv.Spare(st, frac)
    local crafts = (st.crafts or 0) * (frac or 1)
    if crafts <= 0 then return 1 end
    local points = math.max((st.to - st.from) * (frac or 1), 1)
    local p = math.min(1, points / crafts)
    if p >= 1 then return 1 end
    local extra = math.ceil(Lv.SURE * math.sqrt(points * (1 - p)) / p)
    return (crafts + extra) / crafts
end
local Spare = Lv.Spare

-- what `frac` of a step costs: copper, every material priced (false: one has no price yet); spare crafts included
local function Cost(st, frac)
    local total, complete = 0, true
    local g = Spare(st, frac)
    for _, m in ipairs(st.mats) do
        local qty = m.n * frac * g
        local u = Unit(m.id, math.ceil(qty))
        if u then total = total + u * qty else complete = false end
    end
    return total, complete
end
Lv.Cost = Cost

-- your skill in a profession (the character you're on; nil: not learned or not seen yet)
function Lv.Skill(prof)
    local p = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs()
    if p and p[prof] then return p[prof] end
    -- (Update 77) not on this character: the one of yours who's leveling it (highest under 300)
    local who = Lv.Who and Lv.Who(prof)
    return who and who[1] and who[1].skill or nil
end

-- The route from `skill` (default: yours) to 300: { steps = { {st, crafts, cost, complete, better = {st, cost,
-- saves}} }, total, best (with the cheaper steps), skill }; nil: no route for it
-- (89.7, Jay: "pick what level you want to go, in case they want a specific level to make an item") `to`: the skill
-- to stop at (300 by default); steps past it aren't on the route, and the one it falls in is cut there
function Lv.Plan(prof, skill, to)
    local r = Lv.Route(prof)
    if not r then return nil end
    skill = skill or Lv.Skill(prof) or 1
    to = math.min(300, math.max(skill + 1, tonumber(to) or 300))
    local alts = {}
    for _, s in ipairs(r.alt) do alts[#alts + 1] = Step(s) end
    local out, total, best = {}, 0, 0
    for _, s in ipairs(r.main) do
        local st = Step(s)
        if st.to > skill and st.from < to then
            local lo = math.max(st.from, skill)
            local hi = math.min(st.to, to)
            local span = math.max(st.to - st.from, 1)
            local frac = (hi - lo) / span
            if st.to - st.from <= 1 then frac = 1 end -- a one-point step (a rod, the stone): made whole
            local cost, complete = Cost(st, frac)
            local row = { st = st, crafts = math.max(1, math.ceil(st.crafts * frac * Spare(st, frac))), cost = cost, complete = complete, from = lo,
                to = hi < st.to and hi or nil }
            -- a deviation over this stretch, cheaper today
            for _, a in ipairs(alts) do
                local olo, ohi = math.max(lo, a.from), math.min(hi, a.to)
                if ohi - olo >= math.min(5, hi - lo) and a.to - a.from > 0 and hi > lo then
                    local share = (ohi - olo) / (hi - lo)
                    local ac, acomplete = Cost(a, (ohi - olo) / (a.to - a.from))
                    local mine = cost * share
                    local saves = mine - ac
                    if acomplete and complete and saves >= math.max(CHEAPER_MIN, mine * CHEAPER_BY)
                        and (not row.better or saves > row.better.saves) then
                        row.better = { st = a, cost = ac, saves = saves, from = olo, to = ohi,
                            crafts = math.max(1, math.ceil(a.crafts * (ohi - olo) / (a.to - a.from)
                                * Spare(a, (ohi - olo) / (a.to - a.from)))) }
                    end
                end
            end
            out[#out + 1] = row
            total = total + cost
            best = best + cost - (row.better and row.better.saves or 0)
        end
    end
    return { steps = out, total = total, best = best, skill = skill, to = to, notes = r.notes, prof = prof }
end

---------------------------------------------------------------------------
-- (Update 72) Smart routes: whoever's looking, the ways from their skill to 300. Built from every step the guides
-- know (the main path and the alternatives), each stretch of skill taken by the step that's best for the way asked:
--   guide   - the main path, with today's cheaper steps offered (Lv.Plan as before)
--   cheap   - the cheapest point by point at today's prices (a step whose recipe has to be found says so)
--   trainer - only what a trainer teaches (or you know already): no recipe to hunt for; where none covers a stretch,
--             the guide's step stays and says what recipe it needs
--   back    - the least gold out of pocket: what a stretch's crafts sell for comes off its cost
---------------------------------------------------------------------------
Lv.WAYS = { "guide", "cheap", "trainer", "back" }

-- your characters with this profession: { {key, name, skill} }, the highest skill under 300 first
function Lv.Who(prof)
    local out = {}
    for key, c in pairs(FT.db and FT.db.chars or {}) do
        local n = FT.SameSide(c.side) and type(c.profs) == "table" and tonumber(c.profs[prof])
        if n then out[#out + 1] = { key = key, name = c.name or "?", skill = n, me = key == FT.charKey } end
    end
    table.sort(out, function(a, b)
        if (a.skill >= 300) ~= (b.skill >= 300) then return b.skill >= 300 end
        if a.me ~= b.me then return a.me end
        return a.skill > b.skill
    end)
    return out
end

-- the recipes a character knows in a profession: { [recipe id] = true, [name] = true } (nil: never read)
function Lv.Known(key, prof)
    local mine = key and FT.db and FT.db.recipes and FT.db.recipes[key]
    if type(mine) ~= "table" then return nil end
    local out, any = {}, false
    for pname, data in pairs(mine) do
        if FT.ProfKey(pname) == prof and type(data) == "table" then
            for _, x in ipairs(data.list or {}) do
                any = true
                local id = x.id or x.recipeID or x.spellID
                if id then out[id] = true end
                if x.name then out[x.name] = true end
            end
        end
    end
    return any and out or nil
end

-- how a step's recipe is had: "known", "trainer", "vendor", "hard" (limited supply, a drop, a pattern to buy)
local function Access(st, known)
    if st.how == "known" then return "known" end
    if known and ((st.recipe and known[st.recipe]) or known[st.name]) then return "known" end
    if st.how == "trainer" then return "trainer" end
    local h = (st.how or ""):lower()
    if h:find("^vendor") and not h:find("limited") then return "vendor" end
    return "hard"
end
Lv.Access = Access

-- what a whole step brings back when what it makes is sold (after the cut; nothing for an enchant)
local function Back(st)
    if not (st.output and st.output > 0) then return 0 end
    local s = FT.An.Stats(st.output)
    local u = s and (s.sale or s.price)
    local rate = FT.Sales and FT.Sales.Rate(st.output)
    if not (u and rate and (rate.perDay or 0) >= 1) then return 0 end -- (a market that doesn't buy them: nothing back)
    local vendor = FT.VendorSell and FT.VendorSell(st.output) or 0
    return math.max(u * (1 - FT.Cut()), vendor or 0) * st.crafts
end

-- The route a way asks for, from `skill` to 300. key: whose recipes count as known (nil: the character you're on)
function Lv.PlanWay(prof, way, skill, key, to)
    if way == nil or way == "guide" then
        -- (Update 100) whose route it is: their bags count (Lv.Checklist)
        local p = Lv.Plan(prof, skill, to)
        if p then p.key = key end
        return p
    end
    local r = Lv.Route(prof)
    if not r then return nil end
    key = key or FT.charKey
    skill = skill or Lv.Skill(prof) or 1
    to = math.min(300, math.max(skill + 1, tonumber(to) or 300))
    local known = Lv.Known(key, prof)
    local pool, mains = {}, {}
    for _, s in ipairs(r.main) do local st = Step(s); st.main = true; pool[#pool + 1] = st; mains[#mains + 1] = st end
    for _, s in ipairs(r.alt) do pool[#pool + 1] = Step(s) end
    -- each step's whole cost, what it brings back, and how it's had - once
    for _, st in ipairs(pool) do
        st.cost, st.complete = Cost(st, 1)
        st.back = way == "back" and Back(st) or 0
        st.access = Access(st, known)
        local span = math.max(st.to - st.from, 1)
        st.perPoint = st.complete and (st.cost - st.back) / span or nil
    end
    -- the trainer way: a trainer's recipes or yours only; the others take any step (one whose recipe has to be
    -- found says what it needs)
    local function Allowed(st)
        if st.access == "known" or st.access == "trainer" then return true end
        return way ~= "trainer"
    end
    -- point by point: the best allowed step there (none: the guide's own, flagged)
    local pick = {}
    for p = math.max(1, skill), to - 1 do
        local best
        for _, st in ipairs(pool) do
            if st.from <= p and p < st.to and st.perPoint and Allowed(st) and (not best or st.perPoint < best.perPoint) then best = st end
        end
        if not best then
            for _, st in ipairs(mains) do if st.from <= p and p < st.to then best = st end end
        end
        pick[p] = best
    end
    -- runs of the same step: the rows
    local out, total, back = {}, 0, 0
    local p = math.max(1, skill)
    while p <= to - 1 do
        local st = pick[p]
        local q = p
        while q + 1 <= to - 1 and pick[q + 1] == st do q = q + 1 end
        if st then
            local span = math.max(st.to - st.from, 1)
            local frac = st.to - st.from <= 1 and 1 or (q + 1 - p) / span
            local cost, complete = Cost(st, frac)
            local row = { st = st, from = p, to = q + 1, crafts = math.max(1, math.ceil(st.crafts * frac * Spare(st, frac))), cost = cost,
                complete = complete, back = st.back * frac, access = st.access,
                needs = (st.access == "hard" or (way == "trainer" and st.access == "vendor")) and st.how or nil }
            out[#out + 1] = row
            total = total + cost
            back = back + row.back
        end
        p = q + 1
    end
    return { steps = out, total = total, best = total, back = back, skill = skill, to = to, notes = r.notes, way = way, prof = prof, key = key }
end

-- the shopping list of a plan: { {id, qty, max, unit} } - what the checklist still has to get from the auction house
-- (89.10: from the checklist itself, so the two never disagree - the materials for crafts still to make included;
-- vendor materials: from the vendor, not on the list)
function Lv.Shopping(plan)
    local check = Lv.Checklist(plan)
    if not check then return {} end
    local by, out = {}, {}
    for _, x in ipairs(Lv.Everything(check)) do
        if x.buy > 0 and x.via ~= "vendor" and x.via ~= "vendor~" and not FT.VendorOnly(x.id) and not by[x.id] then
            by[x.id] = true
            out[#out + 1] = { id = x.id, qty = x.buy, max = x.unit and math.floor(x.unit * MAX_OVER) or nil, unit = x.unit }
        end
    end
    table.sort(out, function(a, b) return (a.unit or 0) * a.qty > (b.unit or 0) * b.qty end)
    return out
end

-- (Update 84) Level it up as one checklist, top to bottom: each step with what it needs (counted against what you
-- hold, step by step: the first steps take your stock first), and before a step whose recipe has to be bought or found,
-- a line to learn it - where, and its auction house price when one is listed. Trainer recipes (and the ones a quest
-- like Triage opens at the trainer) need no line.
-- { rows = { {kind = "learn", name, how, src, icon, output} | {kind = "step", row, mats = { {id, need, have, buy, unit,
--   via, cost} }, cost (to get), all (at today's prices)} }, total (to get), all, made (made on the way) }
local function TrainerHow(how, access)
    if access == "known" or how == "known" or how == "trainer" then return true end
    return type(how) == "string" and (how:find("^after ") ~= nil or how:find("^trainer") ~= nil)
end
Lv.TrainerHow = TrainerHow

-- (89.10, Jay: "it says 'you'll get these mats along the way' but you never have them") walked in order, counting:
-- what you hold, what the steps before have made (their crafts, spare included), and when that runs short, the
-- crafts of it still to make (on the recipe the route makes it with, even a step you're past) and their materials to
-- get. Before, anything any step made was "made on the way" in full - a later step's, a step you're past, 55 bolts
-- of silk against 200 needed.
-- each material: { id, need, have (from your bags and bank), got (made on the way), make (crafts still to make, with
--   parts: their materials, each like a material), buy, unit, via, cost, made (all of it made on the way) }
local function OutQty(id)
    local rs = FT.Craft and FT.Craft.ByOutput and FT.Craft.ByOutput(id)
    local q = rs and rs[1] and rs[1].outputQty
    return (q and q > 0) and q or 1
end
function Lv.Checklist(plan)
    if not plan then return nil end
    -- who makes what: the route's own steps (yours first, then the whole route's, steps you're past included)
    local maker, made = {}, {}
    for _, row in ipairs(plan.steps) do
        local st = row.st
        if st.output and st.output > 0 then
            made[st.output] = true
            maker[st.output] = maker[st.output] or st
        end
    end
    local route = plan.prof and Lv.Route(plan.prof)
    for _, s in ipairs(route and route.main or {}) do
        local st = Step(s)
        if st.output and st.output > 0 and not maker[st.output] then maker[st.output] = st end
    end
    local held, got = {}, {}
    -- (Update 100, Jay: "the mats they get early don't count for later") the route is the picked character's (the
    -- Craft tab's who): theirs are the bags that count. Before, the one you're on's always did - your alt's route,
    -- looked at from your main, asked for everything your alt already holds
    local inv = plan.key and plan.key ~= FT.charKey and FT.db and FT.db.inv and FT.db.inv[plan.key]
    local function Held(id)
        -- (89.13) this character's bags and bank (C_Item: the old call is gone). (91.1, Jay) only this character's:
        -- what your others hold was counted as yours, and the route said "have them" for what wasn't in your bags
        if held[id] == nil then
            if inv then
                held[id] = (inv.bags and inv.bags[id] or 0) + (inv.bank and inv.bank[id] or 0) + ((inv.mailT and inv.mail and inv.mail[id]) or 0)
            else
                held[id] = FT.Port and FT.Port.Here and FT.Port.Here(id) or FT.ItemCount(id, true)
            end
        end
        return held[id]
    end
    Lv.lastHeld = Held -- (tests)
    -- (Update 100) a step made for later - beside another over the same skill, what it makes used by a step after
    -- (Engineering's Heavy Blasting Powder at 135, for the Explosive Sheep at 160): only what the later steps still
    -- need after what you hold of it. Before, re-planned at 140 it was made again from fresh Heavy Stone
    local forLater = {}
    for i, row in ipairs(plan.steps) do
        local st = row.st
        local o = st.output
        local beside = false
        for j, r2 in ipairs(plan.steps) do
            if j ~= i and r2.st.from == st.from and r2.st.to == st.to then beside = true end
        end
        if beside and o and o > 0 then
            local need = 0
            for k = i + 1, #plan.steps do
                local r3 = plan.steps[k]
                local s3 = r3.st
                local span3 = math.max(s3.to - s3.from, 1)
                local frac3 = s3.to - s3.from <= 1 and 1 or ((r3.to or s3.to) - r3.from) / span3
                local g3 = Spare(s3, frac3)
                for _, m in ipairs(s3.mats) do if m.id == o then need = need + math.ceil(m.n * frac3 * g3) end end
            end
            if need == 0 then
                -- (a tool made once beside another step - the Gyromatic Micro-Adjustor: held, it's made)
                local h = Held(o)
                if h > 0 then forLater[row] = math.max(0, (row.crafts or 0) - math.floor(h / OutQty(o))) end
            else
                -- its crafts give skill too: the guide's (spare included), less one for each you hold - never fewer
                -- than the later steps still need
                local q = OutQty(o)
                local h = Held(o)
                forLater[row] = math.max(0, math.ceil((need - h) / q), (row.crafts or 0) - math.floor(h / q))
            end
        end
    end
    local function Take(pool, id, n)
        local h = pool == held and Held(id) or (got[id] or 0)
        local t = math.min(h, n)
        pool[id] = h - t
        return t
    end
    -- what you still get of one material: { id, need, have, buy, unit, via, cost }
    local function Get(id, need)
        local h = Take(held, id, need)
        local buy = need - h
        local u, via = Unit(id, math.max(buy, 1))
        return { id = id, need = need, have = h, got = 0, buy = buy, unit = u, via = via, cost = u and u * buy or nil,
            away = buy > 0 and FT.Port and FT.Port.Away and FT.Port.Away(id) or 0 }
    end
    local out, total, all = {}, 0, 0
    for _, row in ipairs(plan.steps) do
        local st = row.st
        if not TrainerHow(st.how, row.access) then
            local src = FT.Craft and FT.Craft.RecipeSource and FT.Craft.RecipeSource({ name = st.name })
            local ids = src and src.items
            out[#out + 1] = { kind = "learn", name = st.name, how = st.how, src = src, output = st.output,
                icon = (ids and ids[1]) or (st.output and st.output > 0 and st.output) or nil, from = row.from }
        end
        local span = math.max(st.to - st.from, 1)
        local frac = st.to - st.from <= 1 and 1 or ((row.to or st.to) - row.from) / span
        local g = Spare(st, frac)
        local makeN = forLater[row]
        if makeN then
            -- made for later: its crafts are what's still short (no spare: it isn't the skill this step is for)
            frac, g = makeN / math.max(st.crafts, 1), 1
        end
        local mats, cost, stepAll = {}, 0, 0
        local function Count(m)
            if m.cost then cost = cost + m.cost end
            if m.unit then stepAll = stepAll + m.unit * m.need end
        end
        for _, mm in ipairs(st.mats) do
            local need = math.ceil(mm.n * frac * g)
            local mk = maker[mm.id]
            if mk and mk ~= st then
                -- made by the route: your bags first, then what's been made, then make the rest
                local h = Take(held, mm.id, need)
                local from = Take(got, mm.id, need - h)
                local m = { id = mm.id, need = need, have = h, got = from, buy = 0, make = 0 }
                local short = need - h - from
                if short > 0 then
                    local q = OutQty(mm.id)
                    local k = math.ceil(short / q)
                    m.make, m.parts = k, {}
                    got[mm.id] = (got[mm.id] or 0) + (k * q - short)
                    for _, r in ipairs(mk.mats) do
                        local part = Get(r.id, math.ceil(r.n / math.max(mk.crafts, 1) * k))
                        part.forMake = mm.id
                        m.parts[#m.parts + 1] = part
                        Count(part)
                    end
                end
                m.made = short <= 0 and from > 0
                mats[#mats + 1] = m
            else
                local m = Get(mm.id, need)
                mats[#mats + 1] = m
                Count(m)
            end
        end
        -- what this step makes, for the steps after it: its crafts, spare included (if you skill up sooner, what the
        -- spare would have used makes them later - its materials are bought either way, so never counted twice)
        if st.output and st.output > 0 then
            got[st.output] = (got[st.output] or 0) + (makeN or row.crafts or 0) * OutQty(st.output)
        end
        out[#out + 1] = { kind = "step", row = row, mats = mats, cost = cost, all = stepAll, makeN = makeN }
        total, all = total + cost, all + stepAll
    end
    -- (89.14, Jay: "if something requires going to a special trainer it should be noted ahead of time") the guide's
    -- notes on where to go - rank training, the trainers only some of whom teach a step, recipe vendors and quests -
    -- right before the step it's reached in, with your side's names
    local go = Lv.Go(plan)
    if go[1] then
        -- a recipe to learn that a note already says where to get (and the auction house doesn't have): the note's
        local said = {}
        for _, g in ipairs(go) do said[#said + 1] = g.what:lower() end
        local function Said(name)
            name = name and name:lower()
            for _, w in ipairs(said) do if name and w:find(name, 1, true) then return true end end
            return false
        end
        local merged, gi = {}, 1
        for _, x in ipairs(out) do
            if not (x.kind == "learn" and Said(x.name) and not (x.src and x.src.ah and (x.src.ah.listed or 0) > 0)) then
                -- (a note goes before the step it's reached in - and before that step's recipe to learn)
                local function Due(g)
                    if x.kind == "step" then return (x.row.to or x.row.st.to) > g.skill end
                    return x.kind == "learn" and (x.from or 0) >= g.skill
                end
                while go[gi] and Due(go[gi]) do
                    merged[#merged + 1] = go[gi]
                    gi = gi + 1
                end
                merged[#merged + 1] = x
            end
        end
        for i = gi, #go do merged[#merged + 1] = go[i] end
        out = merged
    end
    return { rows = out, total = total, all = all, made = made }
end

-- (Update 90, Jay: "recreating wow-professions into our own system with our own skin") the checklist in the guide's
-- shape: its rank sections (Apprentice from 1, then each rank's training note), each with the training still ahead
-- (train), the vendor materials it takes (buy: { id, need, have, buy, unit, cost }), its rows (steps, recipes to
-- learn, notes) and what's left to get in it (cost)
function Lv.Sections(plan, check)
    local route = plan and plan.prof and Lv.Route(plan.prof)
    if not (route and check) then return {} end
    local cuts = { { rank = "Apprentice", at = 1 } }
    for _, g in ipairs(route.go or {}) do
        if g[6] and g[6] ~= "" then cuts[#cuts + 1] = { rank = g[6], at = g[1] } end
    end
    table.sort(cuts, function(a, b) return a.at < b.at end)
    local secs = {}
    for i, c in ipairs(cuts) do
        secs[i] = { rank = c.rank, from = c.at, to = cuts[i + 1] and cuts[i + 1].at or 300, rows = {}, buy = {}, by = {}, cost = 0 }
    end
    local function SecOf(at)
        for i = #secs, 1, -1 do if at >= secs[i].from then return secs[i] end end
        return secs[1]
    end
    local function Buy(sec, m)
        if not (m.via == "vendor" or m.via == "vendor~") then return end
        local b = sec.by[m.id]
        if not b then
            b = { id = m.id, need = 0, have = 0, buy = 0, cost = 0, unit = m.unit }
            sec.by[m.id] = b
            sec.buy[#sec.buy + 1] = b
        end
        b.need, b.have, b.buy = b.need + (m.need or 0), b.have + (m.have or 0), b.buy + (m.buy or 0)
        b.cost = b.cost + (m.cost or 0)
    end
    for _, x in ipairs(check.rows or {}) do
        if x.kind == "go" and x.rank then
            SecOf(x.skill).train = x
        else
            local at = (x.kind == "step" and x.row.from) or (x.kind == "learn" and x.from) or x.skill or 1
            local sec = SecOf(at)
            sec.rows[#sec.rows + 1] = x
            if x.kind == "step" then
                sec.cost = sec.cost + (x.cost or 0)
                for _, m in ipairs(x.mats) do
                    if m.make == nil then Buy(sec, m) end
                    for _, pt in ipairs(m.parts or {}) do Buy(sec, pt) end
                end
            end
        end
    end
    local out = {}
    for _, sec in ipairs(secs) do
        if sec.rows[1] or sec.train then
            table.sort(sec.buy, function(a, b) return a.buy > b.buy end)
            out[#out + 1] = sec
        end
    end
    return out
end

-- the guide's tip for a step (by where the step starts in the guide), and its own alternatives that cover it
function Lv.Tip(prof, st)
    local route = Lv.Route(prof)
    for _, t in ipairs(route and route.tips or {}) do
        if t[1] == st.from then return t[2] end
    end
    return nil
end
function Lv.Instead(prof, st)
    local route = Lv.Route(prof)
    local out = {}
    for _, s in ipairs(route and route.alt or {}) do
        local a = Step(s)
        if s[8] == "wp" and a.from < st.to and a.to > st.from and a.name ~= st.name then out[#out + 1] = a end
    end
    return out
end

-- the guide's "go" notes still ahead on a plan (from your skill up to where it stops): { kind = "go", skill, what, where }
function Lv.Go(plan)
    local out = {}
    local route = plan and plan.prof and Lv.Route(plan.prof)
    if not route then return out end
    local side = UnitFactionGroup and UnitFactionGroup("player")
    for _, g in ipairs(route.go or {}) do
        local at = g[1]
        if at >= (plan.skill or 1) and at < (plan.to or 300) then
            local where = {}
            if g[3] ~= "" then where[#where + 1] = g[3] end
            local mine = side == "Horde" and g[4] or side == "Alliance" and g[5] or nil
            if mine and mine ~= "" then where[#where + 1] = mine end
            if not side then
                if g[4] ~= "" then where[#where + 1] = L["Horde"] .. ": " .. g[4] end
                if g[5] ~= "" then where[#where + 1] = L["Alliance"] .. ": " .. g[5] end
            end
            out[#out + 1] = { kind = "go", skill = at, what = g[2], where = table.concat(where, "; "), rank = g[6] ~= "" and g[6] or nil }
        end
    end
    table.sort(out, function(a, b) return a.skill < b.skill end)
    return out
end

-- (Update 85, Jay) Everything: the checklist's materials once each - the whole route's need, what you hold of it, what's
-- left to get and what that costs - the biggest buys first, then what you have all of. Made on the way: not on it
function Lv.Everything(check)
    if not check then return {} end
    local by, out = {}, {}
    for _, x in ipairs(check.rows or {}) do
        if x.kind == "step" then
            -- (89.10) what the route makes isn't bought: the materials for the crafts of it still to make are
            local list = {}
            for _, m in ipairs(x.mats) do
                if m.make == nil then list[#list + 1] = m end
                for _, pt in ipairs(m.parts or {}) do list[#list + 1] = pt end
            end
            for _, m in ipairs(list) do
                do
                    local e = by[m.id]
                    if not e then
                        e = { kind = "mat", id = m.id, need = 0, have = 0, buy = 0, cost = 0, steps = 0, via = m.via, unit = m.unit }
                        by[m.id] = e
                        out[#out + 1] = e
                    end
                    e.need, e.have, e.buy = e.need + m.need, e.have + m.have, e.buy + m.buy
                    e.cost = e.cost + (m.cost or 0)
                    e.steps = e.steps + 1
                    if m.unit and not e.unit then e.unit, e.via = m.unit, m.via end
                    if not m.cost and m.buy > 0 then e.unpriced = true end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if (a.buy > 0) ~= (b.buy > 0) then return a.buy > 0 end
        if a.cost ~= b.cost then return a.cost > b.cost end
        return a.need > b.need
    end)
    return out
end

-- (Update 84) Search on AH: what the route still needs to buy (not a vendor's), and the recipes it has to learn that
-- the auction house has
function Lv.ShoppingAll(plan)
    local list = Lv.Shopping(plan)
    local c = Lv.Checklist(plan)
    for _, x in ipairs(c and c.rows or {}) do
        if x.kind == "learn" and x.src and x.src.ah and x.src.ah.listed and x.src.ah.listed > 0 then
            list[#list + 1] = { id = x.src.ah.id, qty = 1, max = math.floor(x.src.ah.price * 1.3), unit = x.src.ah.price }
        end
    end
    return list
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
                if not x then x = { id = m.id, steps = {}, n = 0, profs = {} }; by[m.id] = x end
                x.steps[#x.steps + 1] = string.format("%s %d-%d", L[prof] or prof, st.from, st.to)
                x.n = x.n + m.n
                x.profs[prof] = true
            end
        end
    end
    local out = {}
    -- (Update 73.1) why each is in or out, counted: two players see different lists (their own auction house, scans
    -- and feed), and the page says why
    local why = { total = 0, noPrice = 0, slow = 0, vendor = 0 }
    for id, x in pairs(by) do
        local p = FT.Price(id)
        local st = FT.An and FT.An.Stats(id)
        local usual = st and (st.avg or st.fair) or FT.Hist.Typical(id, 30)
        local rate = FT.Sales.Rate(id)
        why.total = why.total + 1
        if not (p and usual and usual > 0) then why.noPrice = why.noPrice + 1
        elseif not (rate and (rate.sold or 0) >= 3 and (rate.perDay or 0) >= 3) then why.slow = why.slow + 1
        -- (Update 76) a vendor sells it: never a resell to levelers (they buy it there; the vendor caps the price)
        elseif FT.VendorItem(id) then why.vendor = why.vendor + 1 end
        -- (Update 73) sales over listings (3 a day and more), and not what a vendor sells for less
        if p and usual and usual > 0 and rate and (rate.sold or 0) >= 3 and (rate.perDay or 0) >= 3 and not FT.VendorItem(id) then
            local dev = p / usual - 1
            -- demand climbing: this week's sales speed against the month's (the robot's days)
            local climbing
            climbing = FT.An.Climbing(id)
            -- (Update 74) the one call (FT.An.BuySignal, the item page's too): the list and the page never disagree.
            -- Its buy rules: a dip, a dump on a mat that sells, dips that come back, cheap lots that resold before,
            -- demand climbing ahead of the price, its cheapest day of the week; never more supply or slow stock
            local call, why
            local sig = FT.An.BuySignal(st)
            local WHY = { buydump = "dump", buyback = "comeback", buyflip = "flips", buyclimb = "climb", buyday = "weekday", buysupply = "slide" }
            if sig == "BUY" then
                call, why = "BUY", WHY[st.rule] or "dip"
            elseif st.rule == "buysupply" or st.rule == "bagspace" or st.sinking or sig == "WATCH" then
                call = "WAIT"
            elseif dev >= 0.25 then call = "SELL"
            elseif dev >= 0.08 then call = "WAIT"
            else call = "FAIR" end
            x.why = why
            x.price, x.usual, x.dev, x.call, x.climbing, x.perDay = p, usual, dev, call, climbing or nil, rate.perDay
            x.routes = 0
            for _ in pairs(x.profs) do x.routes = x.routes + 1 end
            -- (Update 73) how good a dip it is: how deep, times how much demand stands behind it (gold a day that
            -- trades, more when it's climbing and when more routes use it)
            -- (a small dip on its cheapest day or a climb counts as at least 5% under: the timing is the edge)
            -- (the methods study) demand beyond the levelers: Waylaid Crates, reputation turn-ins
            x.demand = (FT.CratesFor and FT.CratesFor(id) and "crates") or (FT.TURNINS and FT.TURNINS[id] and "turnin") or nil
            x.score = call == "BUY" and math.max(-dev, 0.05) * (rate.perDay * usual) * (climbing and 1.5 or 1)
                * (1 + 0.15 * (x.routes - 1)) * (why == "dump" and 1.2 or 1) * (x.demand and 1.2 or 1) or 0
            out[#out + 1] = x
        end
    end
    local RANK = { BUY = 0, SELL = 1, WAIT = 2, FAIR = 3 }
    table.sort(out, function(a, b)
        if RANK[a.call] ~= RANK[b.call] then return RANK[a.call] < RANK[b.call] end
        return math.abs(a.dev) > math.abs(b.dev)
    end)
    for _, x in ipairs(out) do
        -- (cheap, but the call says wait: it keeps sliding, or more supply - said apart from "near normal")
        local k = (x.call == "WAIT" and x.dev <= -0.05) and "sliding" or x.call
        why[k] = (why[k] or 0) + 1
    end
    Lv.matsWhy = why
    matsCache, matsFor = out, rows
    return out
end

-- (Update 73.1) the line under Leveling mats: of every material the routes use, how many are a dip, and why the
-- rest aren't
function Lv.MatsWhy()
    Lv.Mats()
    local w = Lv.matsWhy
    if not w or w.total == 0 then return nil end
    local side = UnitFactionGroup and UnitFactionGroup("player")
    local where = FT.house == "neutral" and L["the neutral auction house"] or (side and string.format(L["your %s auction house"], L[side] or side)) or L["your auction house"]
    local bits = { string.format(L["%d leveling mats at %s"], w.total, where) .. ": "
        .. FT.C("up", (w.BUY or 0) > 15 and string.format(L["%d on a dip, the best 15 below"], w.BUY) or string.format(L["%d on a dip"], w.BUY or 0)) }
    local priced = (w.FAIR or 0) + (w.WAIT or 0) + (w.SELL or 0)
    if priced > 0 then bits[#bits + 1] = string.format(L["%d near or over their usual"], priced) end
    if (w.sliding or 0) > 0 then bits[#bits + 1] = string.format(L["%d cheap but still sliding"], w.sliding) end
    if w.slow > 0 then bits[#bits + 1] = string.format(L["%d selling under 3 a day"], w.slow) end
    if w.vendor > 0 then bits[#bits + 1] = string.format(L["%d cheaper at a vendor"], w.vendor) end
    if w.noPrice > 0 then bits[#bits + 1] = string.format(L["%d no price history yet"], w.noPrice) end
    return table.concat(bits, FT.C("dim", "  ·  ")), w
end

Lv.CALL_LABEL = { BUY = "BUY THE DIP", FAIR = "FAIR", WAIT = "WAIT", SELL = "SELL INTO THE RUSH" }
Lv.CREDIT = "Routes: wow-professions.com (the main path) and Wowhead (the cheaper steps some days)."

---------------------------------------------------------------------------
-- (Update 104, Jay: "it would be nice for the addon to learn the right recipe off the vendor without the user
-- clicking. Don't include any of this in the beta") The full Wolf only; Settings > General > Learn the route's
-- recipes (on). What your routes still need ahead - each profession of the character you're on under 300, the
-- guide's way, the recipes it doesn't know yet:
--   at a trainer, learned as its window opens, one after another, each said in chat with what it cost;
--   at a vendor, a recipe it sells bought (one, if you hold none); learning from the item takes your click (the
--   game's rule): Level it up's Learn line has a Learn it button, or right-click it in your bags.
---------------------------------------------------------------------------
if not FT.LITE then
    local function On() return FT.S and FT.S.autoLearn ~= false and not (InCombatLockdown and InCombatLockdown()) end
    Lv.AutoLearnOn = On
    -- { [recipe name] = prof }, { [recipe item id] = recipe name }
    function Lv.Needed()
        local names, items = {}, {}
        local mine = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs() or {}
        for prof, skill in pairs(mine) do
            if skill < 300 and Lv.HasRoute(prof) then
                local plan = Lv.Plan(prof, skill)
                local known = Lv.Known(FT.charKey, prof) or {}
                for _, row in ipairs(plan and plan.steps or {}) do
                    local st = row.st
                    if not (known[st.name] or (st.recipe and known[st.recipe])) then
                        names[st.name] = prof
                        local src = FT.Craft and FT.Craft.RecipeSource and FT.Craft.RecipeSource({ name = st.name })
                        for _, id in ipairs(src and src.items or {}) do items[id] = st.name end
                    end
                end
            end
        end
        return names, items
    end

    -- the trainer: the first route recipe it can teach now, learned; again a moment later (the list changes)
    local tried = {}
    local function TrainNext()
        if not On() or not (GetNumTrainerServices and GetTrainerServiceInfo and BuyTrainerService) then return end
        local names = Lv.Needed()
        for i = 1, GetNumTrainerServices() do
            local name, _, kind = GetTrainerServiceInfo(i)
            if kind == "available" and name and names[name] and not tried[name] then
                tried[name] = true
                local cost = GetTrainerServiceCost and GetTrainerServiceCost(i) or 0
                if cost <= (GetMoney and GetMoney() or 0) and pcall(BuyTrainerService, i) then
                    FT.Print(string.format(L["Learned %s at the trainer for %s: your %s route needs it."], L[name] or name,
                        FT.Money(cost, "short"), L[names[name]] or names[name]))
                    C_Timer.After(0.6, TrainNext)
                    return
                end
            end
        end
    end
    Lv.TrainNext = TrainNext
    FT.On("TRAINER_SHOW", function()
        tried = {}
        if not On() then return end
        if SetTrainerServiceTypeFilter then pcall(SetTrainerServiceTypeFilter, "available", 1) end
        C_Timer.After(0.4, TrainNext)
    end)

    -- the vendor: the route's recipes it sells, bought (one each, none held already)
    local function BuyRecipes()
        if not On() or not (GetMerchantNumItems and GetMerchantItemLink and BuyMerchantItem) then return end
        local _, items = Lv.Needed()
        for i = 1, GetMerchantNumItems() do
            local link = GetMerchantItemLink(i)
            local id = link and tonumber(link:match("item:(%d+)"))
            if id and items[id] and (FT.ItemCount(id, true) or 0) == 0 then
                local _, _, price, _, avail, _, _, ext = GetMerchantItemInfo(i)
                price = price or 0
                if avail ~= 0 and not ext and price <= (GetMoney and GetMoney() or 0) and pcall(BuyMerchantItem, i, 1) then
                    FT.Print(string.format(L["Bought %s for %s: your route needs it. Learn it with one click - Level it up's Learn it, or right-click it in your bags."],
                        FT.ItemText(id), FT.Money(price, "short")))
                end
            end
        end
    end
    Lv.BuyRecipes = BuyRecipes
    FT.On("MERCHANT_SHOW", function() C_Timer.After(0.4, BuyRecipes) end)
end

---------------------------------------------------------------------------
-- (Update 109, the Automation update) the errands of leveling a profession, each one click:
--   at a vendor: the vendor goods your next rank takes, bought (to your gold floor), and your grey junk sold;
--   at the bank: the materials your next rank takes, moved to your bags;
--   anywhere: Wolf's key "Make the next leveling step" crafts it (the profession's window opens if it's closed).
-- Settings > General "Errand helpers at vendors and the bank".
---------------------------------------------------------------------------
local AU = {}
FT.Errands = AU
local function ErrandsOn() return not (FT.S and FT.S.errands == false) end
AU.On = ErrandsOn
-- the next trainer rank above a skill (the route to it, not all the way to 300)
local function NextRank(skill)
    for _, r in ipairs({ 75, 150, 225, 300 }) do if skill < r then return r end end
    return 300
end
AU.NextRank = NextRank

-- what the next rank of each of your professions under 300 takes: { [id] = { need, vendor = true/nil } }
function AU.Needs()
    local out = {}
    local mine = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs() or {}
    for prof, skill in pairs(mine) do
        if skill < 300 and Lv.HasRoute(prof) then
            local plan = Lv.Plan(prof, skill, NextRank(skill))
            local check = plan and Lv.Checklist(plan)
            if check then
                for _, x in ipairs(Lv.Everything(check)) do
                    local y = out[x.id] or { need = 0 }
                    y.need = y.need + (x.need or 0)
                    y.buy = (y.buy or 0) + (x.buy or 0)
                    if x.via == "vendor" or x.via == "vendor~" or (FT.VendorOnly and FT.VendorOnly(x.id)) then y.vendor = true end
                    out[x.id] = y
                end
            end
        end
    end
    return out
end

-- the vendor in front of you: what it sells that your next rank takes { {i, id, n, cost} }, and the total
function AU.VendorList()
    local out, total = {}, 0
    if not (GetMerchantNumItems and GetMerchantItemLink and GetMerchantItemInfo) then return out, 0 end
    local needs = AU.Needs()
    for i = 1, GetMerchantNumItems() or 0 do
        local link = GetMerchantItemLink(i)
        local id = link and tonumber(link:match("item:(%d+)"))
        local x = id and needs[id]
        if x and x.vendor then
            local have = FT.ItemCount(id, true)
            local n = math.max(0, x.need - have)
            local _, _, price, batch, avail, _, _, ext = GetMerchantItemInfo(i)
            batch = math.max(1, tonumber(batch) or 1)
            if n > 0 and price and price > 0 and avail ~= 0 and not ext then
                if avail and avail > 0 then n = math.min(n, avail * batch) end
                local cost = math.ceil(n / batch) * price
                out[#out + 1] = { i = i, id = id, n = n, cost = cost, batch = batch, unit = price / batch }
                total = total + cost
            end
        end
    end
    return out, total
end

-- your grey junk: { {bag, slot, value} }, the total a vendor pays
function AU.Junk()
    local out, total = {}, 0
    local C = C_Container
    for bag = 0, 4 do
        local slots = (C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)) or 0
        for slot = 1, slots do
            local info = C and C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
            if type(info) == "table" and info.quality == 0 and not info.hasNoValue and info.itemID then
                local each = FT.VendorSell and FT.VendorSell(info.itemID) or 0
                if each > 0 then
                    local v = each * (info.stackCount or 1)
                    out[#out + 1] = { bag = bag, slot = slot, value = v }
                    total = total + v
                end
            end
        end
    end
    return out, total
end

-- buy the list: no more than the gold above your floor, a purchase a moment apart
function AU.BuyAll()
    if not (MerchantFrame and MerchantFrame:IsShown() and BuyMerchantItem) then return 0 end
    local list = AU.VendorList()
    local spend, spent, bought = FT.Spendable(), 0, {}
    for _, x in ipairs(list) do
        local each = x.unit * x.batch
        local fits = math.floor((spend - spent) / math.max(1, each)) * x.batch
        local n = math.min(x.n, fits)
        if n > 0 then
            local stack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(x.i)) or 20
            stack = math.max(x.batch, stack)
            local left = n
            while left > 0 do
                local k = math.min(left, stack)
                pcall(BuyMerchantItem, x.i, k)
                left = left - k
            end
            spent = spent + math.ceil(n / x.batch) * each
            bought[#bought + 1] = FT.Num(n) .. " " .. FT.ItemText(x.id, 24)
        end
    end
    if #bought > 0 then
        FT.Print(string.format(L["Bought for your next rank: %s (%s)."], table.concat(bought, ", "), FT.Money(math.floor(spent), "short")))
    end
    if spent < (select(2, AU.VendorList()) or 0) and FT.Floor() > 0 then
        FT.Print(string.format(L["The rest would take you under your %s gold floor: not bought."], FT.Money(FT.Floor(), "short")))
    end
    return spent
end

function AU.SellJunk()
    if not (MerchantFrame and MerchantFrame:IsShown()) then return 0 end
    local list, total = AU.Junk()
    local C = C_Container
    local k = 0
    local function Next()
        k = k + 1
        local x = list[k]
        if not x or not (MerchantFrame and MerchantFrame:IsShown()) then return end
        if C and C.UseContainerItem then pcall(C.UseContainerItem, x.bag, x.slot) end
        C_Timer.After(0.15, Next)
    end
    Next()
    if #list > 0 then FT.Print(string.format(L["Sold %d junk items for %s."], #list, FT.Money(total, "short"))) end
    return total
end

-- the bank: what your next rank takes that's in the bank and not in your bags, a stack at a time
local function BankBags()
    local out = { BANK_CONTAINER or -1 }
    local first = (NUM_BAG_SLOTS or 4) + 1
    for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do out[#out + 1] = b end
    return out
end
function AU.BankList()
    local out = {}
    local needs = AU.Needs()
    for id, x in pairs(needs) do
        local bags = FT.ItemCount(id, false)
        local all = FT.ItemCount(id, true)
        if x.need > bags and all > bags then out[#out + 1] = { id = id, n = math.min(x.need - bags, all - bags) } end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end
function AU.TakeFromBank()
    if not (BankFrame and BankFrame:IsShown()) then return 0 end
    local want = {}
    for _, x in ipairs(AU.BankList()) do want[x.id] = x.n end
    local C = C_Container
    local moved = 0
    for _, bag in ipairs(BankBags()) do
        local slots = (C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)) or 0
        for slot = 1, slots do
            local info = C and C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
            local id = type(info) == "table" and info.itemID
            if id and (want[id] or 0) > 0 then
                pcall(C.UseContainerItem, bag, slot)
                want[id] = want[id] - (info.stackCount or 1)
                moved = moved + 1
            end
        end
    end
    if moved > 0 then FT.Print(string.format(L["Took %d stacks from the bank: what your next rank takes."], moved)) end
    return moved
end

-- a slim bar under the vendor's or the bank's window: what Wolf would do, and the button that does it
local function Bar(host, name)
    local UI = FT.UI -- (loaded after this file)
    local b = CreateFrame("Frame", name, host)
    b:SetHeight(UI.RowH(56))
    b:SetPoint("TOPLEFT", host, "BOTTOMLEFT", 0, -2)
    b:SetPoint("TOPRIGHT", host, "BOTTOMRIGHT", 0, -2)
    UI.Skin(b, "window", "bg1")
    b.text = UI.Text(b, 11, "text")
    b.text:SetPoint("TOPLEFT", 10, -8)
    b.text:SetPoint("RIGHT", -10, 0)
    if b.text.SetWordWrap then b.text:SetWordWrap(true) end
    b:Hide()
    return b
end
function AU.DrawVendor()
    local UI = FT.UI -- (loaded after this file)
    local host = MerchantFrame
    if not (host and ErrandsOn()) then return end
    local bar = AU.vendorBar
    if not bar then
        bar = Bar(host, "WolfOfBootyBayVendorBar")
        bar.buy = UI.Button(bar, L["Buy them"], 10, 20, "primary", function() AU.BuyAll(); C_Timer.After(0.6, AU.DrawVendor) end)
        bar.buy:SetPoint("BOTTOMLEFT", 10, 6)
        bar.junk = UI.Button(bar, L["Sell junk"], 10, 20, "default", function() AU.SellJunk(); C_Timer.After(1.5, AU.DrawVendor) end)
        bar.junk:SetPoint("BOTTOMRIGHT", -10, 6)
        AU.vendorBar = bar
    end
    local list, total = AU.VendorList()
    local junk, junkGold = AU.Junk()
    local bits = {}
    if #list > 0 then
        local names = {}
        for i = 1, math.min(3, #list) do names[i] = FT.Num(list[i].n) .. " " .. FT.ItemText(list[i].id, 20) end
        bits[#bits + 1] = string.format(L["Your next rank takes %s%s: %s."], table.concat(names, ", "), #list > 3 and string.format(L[" and %d more"], #list - 3) or "", FT.Money(math.floor(total), "short"))
    end
    bar.buy:SetShown(#list > 0)
    bar.junk:SetShown(#junk > 0)
    if #junk > 0 then bar.junk:SetLabel(string.format(L["Sell junk (%s)"], FT.Money(junkGold, "short"))); bar.junk:FitText(20) end
    if #list == 0 and #junk == 0 then bar:Hide() return end
    bar.text:SetText(#bits > 0 and table.concat(bits, " ") or FT.C("muted", L["Nothing here for your professions."]))
    bar:Show()
end
function AU.DrawBank()
    local UI = FT.UI -- (loaded after this file)
    local host = BankFrame
    if not (host and ErrandsOn()) then return end
    local bar = AU.bankBar
    if not bar then
        bar = Bar(host, "WolfOfBootyBayBankBar")
        bar.take = UI.Button(bar, L["Take them"], 10, 20, "primary", function() AU.TakeFromBank(); C_Timer.After(0.8, AU.DrawBank) end)
        bar.take:SetPoint("BOTTOMLEFT", 10, 6)
        AU.bankBar = bar
    end
    local list = AU.BankList()
    if #list == 0 then bar:Hide() return end
    local names = {}
    for i = 1, math.min(3, #list) do names[i] = FT.Num(list[i].n) .. " " .. FT.ItemText(list[i].id, 20) end
    bar.text:SetText(string.format(L["In your bank, for your next rank: %s%s."], table.concat(names, ", "), #list > 3 and string.format(L[" and %d more"], #list - 3) or ""))
    bar:Show()
end
FT.On("MERCHANT_SHOW", function() C_Timer.After(0.6, function() pcall(AU.DrawVendor) end) end)
FT.On("MERCHANT_CLOSED", function() if AU.vendorBar then AU.vendorBar:Hide() end end)
FT.On("BANKFRAME_OPENED", function() C_Timer.After(0.4, function() pcall(AU.DrawBank) end) end)
FT.On("BANKFRAME_CLOSED", function() if AU.bankBar then AU.bankBar:Hide() end end)

-- Wolf's key: make the next leveling step - of the profession whose window is open, else your lowest under 300
function AU.NextStep()
    local mine = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs() or {}
    local open = (GetTradeSkillLine and select(1, GetTradeSkillLine())) or (GetCraftDisplaySkillLine and GetCraftDisplaySkillLine())
    local prof = open and FT.ProfKey(open)
    if not (prof and mine[prof] and mine[prof] < 300 and Lv.HasRoute(prof)) then
        prof = nil
        local low
        for p, s in pairs(mine) do if s < 300 and Lv.HasRoute(p) and (not low or s < low) then prof, low = p, s end end
    end
    if not prof then FT.Print(L["No profession of yours has a leveling step left."]) return nil end
    local plan = Lv.Plan(prof, mine[prof])
    local row = plan and plan.steps and plan.steps[1]
    if not row then return nil end
    local st = (row.better and row.better.st) or row.st
    local n = (row.better and row.better.crafts) or row.crafts
    local r = { name = st.name, prof = prof }
    if FT.MakeInGame and FT.MakeInGame(r, n) == "closed" and FT.OpenRecipeInGame then FT.OpenRecipeInGame(r) end
    return r, n
end
