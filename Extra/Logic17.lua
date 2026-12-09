-- Wolf: The Desk's brain (Update 86, the Advisor update). Wolf as the fund manager holding your money: it looks at
-- the character you're on (level, gold, professions and their skill) and everything Wolf already works out (the
-- farm spots, your bags' Sell list, the Buy list, the Eye's moves, the crafts that pay, Level it up) and turns it
-- into one plan for the time you have: a big call that sends you somewhere, a few steps under it, and the upgrade
-- that would make you more (a profession to learn, or one to level until it pays). Nothing new is guessed here:
-- every number comes from the page that already shows it; this file only picks, for this character, and says it.
local _, FT = ...
local L = FT.L

local D = {}
FT.Desk = D

D.TIMES = { 30, 60, 180 }        -- the time chips: 30 minutes, an hour, an evening
D.DEFAULT_MINS = 60
local MAX_STEPS = 5
local MIN_STEP = 2000            -- 20s: smaller isn't worth a line
local CRAFTS_A_MIN = 6           -- a craft and its disenchant take about 10 seconds
local GATHER = { Herbalism = true, Mining = true, Skinning = true }
local CRAFT = { Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Leatherworking = true,
    Tailoring = true }

---------------------------------------------------------------------------
-- Who you are
---------------------------------------------------------------------------
function D.Me()
    local me = { level = (UnitLevel and UnitLevel("player")) or 60, gold = (GetMoney and GetMoney()) or 0 }
    -- (the cleanup) what a suggested buy may use: the gold above your floor (Update 109's rule; these plans missed it)
    me.spend = FT.Spendable()
    local _, classFile = UnitClass and UnitClass("player")
    me.class = UnitClass and (UnitClass("player")) or nil
    me.classFile = classFile
    me.race = UnitRace and (UnitRace("player")) or nil
    me.name = UnitName and (UnitName("player")) or nil
    local mine = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs()
    me.profs, me.known = mine or {}, mine ~= nil
    me.worth = FT.Port and FT.Port.Rows and (function()
        local w = 0
        for _, h in ipairs(FT.Port.Rows() or {}) do w = w + (h.value or 0) end
        return w
    end)() or 0
    me.gather, me.craft = {}, {}
    for prof, rank in pairs(me.profs) do
        if GATHER[prof] then me.gather[prof] = rank elseif CRAFT[prof] then me.craft[prof] = rank end
    end
    return me
end

-- "Level 38 Hunter · Skinning 210 · Leatherworking 175 · 42g on you"
function D.MeText(me)
    me = me or D.Me()
    local bits = { string.format(L["Level %d %s"], me.level, me.class or "") }
    local profs = {}
    for prof, rank in pairs(me.profs) do
        if GATHER[prof] or CRAFT[prof] then profs[#profs + 1] = { L[prof] .. " " .. rank, rank } end
    end
    table.sort(profs, function(a, b) return a[2] > b[2] end)
    for _, p in ipairs(profs) do bits[#bits + 1] = p[1] end
    if #profs == 0 then bits[#bits + 1] = FT.C("dim", me.known and L["no professions"] or L["professions not read yet"]) end
    bits[#bits + 1] = string.format(L["%s on you"], FT.Money(me.gold, "short"))
    if me.worth > 0 then bits[#bits + 1] = string.format(L["%s in goods"], FT.Money(math.floor(me.worth), "short")) end
    return table.concat(bits, FT.C("dim", "  ·  "))
end

---------------------------------------------------------------------------
-- The candidates: every step this character can take now, each { kind, title, why, gold (copper it should make),
-- mins (the time it takes; nil: it fills what's left), rate (copper an hour, for fill steps), place, go, id }
---------------------------------------------------------------------------

-- the farm spots this character can do, with what they pay it an hour (Farm > Spots' numbers, its professions)
local function SpotHour(x, me)
    local sp = x.spot
    local need = sp.needs and sp.needs:match("^(%a+)")
    local skill = tonumber(sp.needs and sp.needs:match("(%d+)$") or "") or 1
    local function Has(p) return (me.profs[p] or 0) >= (p == need and skill or 1) end
    if sp.kind == "nodes" then return x.steady, need and not Has(need), need end
    local h = x.steady + (Has("Skinning") and x.skin or 0)
    return h, need == "Skinning" and not Has("Skinning"), need
end

local function Spots(me)
    local open, blocked = {}, {}
    if not (FT.Spots and FT.Spots.List) then return open, blocked end
    for _, x in ipairs(FT.Spots.List() or {}) do
        local lo, hi = x.lo or 1, x.hi or 60
        -- your level: not over it (+2), and not so far under that it's a waste of you (-15)
        if lo <= me.level + 2 and hi >= me.level - 15 and not x.spot.elite then
            local h, missing, need = SpotHour(x, me)
            if h and h > 0 then
                local row = { x = x, h = h, need = need }
                if missing then blocked[#blocked + 1] = row else open[#open + 1] = row end
            end
        end
    end
    -- (Update 87, Jay: "it recommends farms near my level or the zone I'm in") where you are counts: when two pay
    -- about the same, the one you're standing in wins; across the sea costs a boat or a flight (a light nudge, not
    -- a route planner - the gold an hour shown stays the spot's own)
    local K = FT.Link
    for _, set in ipairs({ open, blocked }) do
        for _, row in ipairs(set) do
            row.where = K and K.Distance(row.x.spot.zone)
            -- (Update 88) and this week's prices: a spot whose drops the brain sees falling ranks lower, rising higher
            row.week = K and K.WeekOf and K.WeekOf(row.x.parts) or 0
            row.rank = row.h * ((row.where == "here" and D.HERE) or (row.where == "far" and D.FAR) or 1) * (1 + row.week)
        end
    end
    table.sort(open, function(a, b) return a.rank > b.rank end)
    table.sort(blocked, function(a, b) return a.rank > b.rank end)
    return open, blocked
end
D.Spots = Spots
D.HERE, D.FAR = 1.15, 0.9

local function FarmStep(row)
    local sp = row.x.spot
    local gather = sp.kind == "nodes"
    return { kind = gather and "GATHER" or "FARM", rate = row.h, place = sp.zone, spot = sp, here = row.where == "here",
        title = string.format(gather and L["Gather %s in %s"] or L["Farm %s in %s"], sp.n or "?", sp.zone or "?")
            .. (row.where == "here" and ("  " .. FT.C("up", L["(you're here)"])) or ""),
        why = (sp.note and sp.note ~= "" and (sp.note:gsub("^%l", string.upper) .. ". ") or "")
            .. string.format(L["About %s an hour at today's prices."], FT.Money(math.floor(row.h), "short"))
            .. (row.where == "far" and (" " .. L["Across the sea from you: count the trip."]) or "")
            .. ((row.week or 0) >= 0.04 and (" " .. string.format(L["Its drops lean up this week (%+d%%)."], math.floor(row.week * 100 + 0.5)))
                or (row.week or 0) <= -0.04 and (" " .. string.format(L["Its drops lean down this week (%+d%%): sell as you go."], math.floor(row.week * 100 + 0.5)))
                or ""),
        go = { page = "spots", spot = sp } }
end
D.FarmStep = FarmStep

-- what's in your bags that sells today: one step for the lot
local function SellStep()
    local P = FT.SnipePanel
    if not (P and P.SellRows) then return nil end
    local n, gold, ids = 0, 0, {}
    for _, x in ipairs(P.SellRows() or {}) do
        if x.call == "SELL" and x.unit and (x.days == nil or x.days <= 1.5) then
            n = n + 1
            gold = gold + x.unit * (x.qty or 1) * (1 - FT.Cut())
            ids[#ids + 1] = x.id
        end
    end
    if n == 0 or gold < MIN_STEP then return nil end
    return { kind = "SELL", mins = 5 + math.min(n, 20) / 4, gold = gold, id = ids[1], ids = ids, cash = true,
        title = string.format(n == 1 and L["Sell %d thing from your bags"] or L["Sell %d things from your bags"], n),
        why = string.format(L["%s after the cut, all selling within a day. The Sell list at the auction house has them, priced."],
            FT.Money(math.floor(gold), "short")),
        go = { page = "ah", view = "sell" } }
end

-- the Buy list's picks your gold covers: one step. They're positions (raid week ahead, levelers, a dip coming back):
-- what they make shows when they sell, so the step says what goes in, not a made-up gain
local INVEST = { DIP = true, WATCH = true, STOCK = true, LEVEL = true, AHEAD = true, TIER = true, BET = true, MORE = true }
local function BuyStep(me)
    local P = FT.SnipePanel
    -- (20g or more: under that, your gold is your working money, not a fund)
    if not (P and P.BuyNext) or me.spend < 200000 then return nil end
    local n, cost, ids = 0, 0, {}
    for _, x in ipairs(P.BuyNext() or {}) do
        if INVEST[x.kind] and x.qty and x.qty > 0 and x.price and x.price > 0 and n < 3 then
            local qty = math.min(x.qty, math.floor((me.spend * 0.5 - cost) / x.price))
            if qty >= 1 then
                n, cost = n + 1, cost + x.price * qty
                ids[#ids + 1] = x.id
            end
        end
    end
    if n == 0 or cost < MIN_STEP then return nil end
    return { kind = "BUY", mins = 5, gold = 0, cost = cost, id = ids[1], ids = ids, later = true,
        title = string.format(n == 1 and L["Buy %d pick from Wolf's Buy list"] or L["Buy %d picks from Wolf's Buy list"], n),
        why = string.format(L["About %s in, half your gold at most. Positions: they pay when raid week, the levelers or the dip's end comes."],
            FT.Money(math.floor(cost), "short")),
        go = { page = "ah", view = "buy" } }
end

-- rare finds your gold covers (Extra/Logic18.lua): seldom listed, and up now under even its usual low
local function RareSteps(out, me)
    local n = 0
    for _, x in ipairs(FT.Rare and FT.Rare.List() or {}) do
        if n >= 2 then break end
        if x.price <= me.spend * 0.5 and x.profit >= MIN_STEP * 5 then
            n = n + 1
            out[#out + 1] = { kind = "RARE", mins = 5, gold = x.profit, cost = x.price, id = x.id, later = true,
                title = string.format(L["Rare find: %s at %s"], FT.ItemText(x.id), FT.Money(x.price, "short")),
                why = string.format(L["Usually %s, and it hardly ever goes under %s. Seldom listed: buy it, list it at its usual, wait for the buyer."],
                    FT.Money(math.floor(x.usual), "short"), FT.Money(math.floor(x.typical), "short")),
                go = { page = "item", id = x.id } }
        end
    end
end

-- the Eye's moves (Eye.lua) that are things to do: a craft from what you hold, a flip, a buy window, raid moves
local EYE_KINDS = { CRAFT = 10, FLIP = 5, WATCH = 5, RAIDCRAFT = 15, RAIDSELL = 5 }
local function EyeSteps(out)
    if not (FT.Eye and FT.Eye.Moves) then return end
    for _, m in ipairs(FT.Eye.Moves(8) or {}) do
        local mins = EYE_KINDS[m.kind]
        if mins and type(m.gold) == "number" and m.gold >= MIN_STEP then
            out[#out + 1] = { kind = m.kind == "RAIDCRAFT" and "CRAFT" or (m.kind == "RAIDSELL" and "SELL" or m.kind), mins = mins,
                gold = m.gold, id = m.id, title = m.text, why = m.why, later = m.kind == "WATCH",
                go = { page = "item", id = m.id } }
        end
    end
end

-- crafts you know that pay, materials bought: disenchant loops (Make gold > Craft), and crafts sold as they are
local function CraftSteps(out, me)
    local list = FT.Craft and FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts()
    if not list then return end
    local de, sell
    for _, c in ipairs(list) do
        local skill = c.prof and me.profs[c.prof]
        if c.known and skill and c.eval and c.eval.cost then
            if c.mode == "de" and not de and (FT.Enchant and FT.Enchant.Skill() or 0) >= (c.deSkill or 1) then de = c end
            if c.mode == "sell" and not sell and (c.perDay or 0) >= 1 then sell = c end
        end
        if de and sell then break end
    end
    if de then
        local n = math.max(1, math.floor(math.min(de.perDayCrafts or 5, 120)))
        n = math.min(n, math.floor(me.spend * 0.5 / math.max(de.eval.cost, 1)))
        if n >= 5 then
            out[#out + 1] = { kind = "DE", mins = math.ceil(n / CRAFTS_A_MIN) + 5, gold = de.profit * n, id = de.id, recipe = de.recipe,
                title = string.format(L["Make %d %s and disenchant them"], n, FT.ItemText(de.id)),
                why = string.format(L["%s to make, %s in %s each: +%s a craft, and the market takes %d a day."],
                    FT.Money(math.floor(de.eval.cost), "short"), FT.Money(math.floor(de.deValue or 0), "short"),
                    FT.Name(de.deMat) or L["shards"], FT.Money(math.floor(de.profit), "short"), math.floor(de.perDayCrafts or 5)),
                go = { page = "craft", recipe = de.recipe } }
        end
    end
    if sell then
        local q = math.max(sell.recipe and sell.recipe.outputQty or 1, 1)
        local n = math.max(1, math.floor(math.min((sell.perDay or 1) * 0.3 / q, 20)))
        n = math.min(n, math.floor(me.spend * 0.5 / math.max(sell.eval.cost, 1)))
        if n >= 1 then
            out[#out + 1] = { kind = "CRAFT", mins = 10 + n, gold = sell.profit * n, id = sell.id, recipe = sell.recipe,
                title = string.format(L["Make %d %s and sell them"], n * q, FT.ItemText(sell.id)),
                why = string.format(L["+%s a craft after the cut; it sells about %s a day."], FT.Money(math.floor(sell.profit), "short"),
                    FT.Num(math.floor((sell.perDay or 0) + 0.5))),
                go = { page = "craft", recipe = sell.recipe } }
        end
    end
end

---------------------------------------------------------------------------
-- The upgrade: what would make this character more, and what it costs
---------------------------------------------------------------------------
local function Upgrade(me, open, blocked)
    -- 1. a gathering profession you don't have, whose spots pay a third more than your best now (with no
    -- profession at all, a little more is enough: a free one is there to take)
    local best = open[1]
    local primaries = 0
    for p in pairs(me.profs) do if GATHER[p] or CRAFT[p] then primaries = primaries + 1 end end
    local more = primaries == 0 and 1.1 or 1.33
    for _, b in ipairs(blocked) do
        if b.need and GATHER[b.need] and not me.profs[b.need] and b.h >= (best and best.h or 0) * more then
            return { kind = "LEARN", prof = b.need, gold = 0, offer = b.h, place = b.x.spot.zone,
                title = string.format(L["Learn %s"], L[b.need]),
                why = string.format(L["With it, %s in %s pays about %s an hour, against %s now. A trainer teaches it for a few silver."],
                    b.x.spot.n or "?", b.x.spot.zone or "?", FT.Money(math.floor(b.h), "short"),
                    best and FT.Money(math.floor(best.h), "short") or L["nothing"])
                    .. (primaries >= 2 and (" " .. L["You have two professions already: it means dropping one."]) or ""),
                go = { page = "spots", spot = b.x.spot } }
        end
    end
    -- 2. a gathering profession of yours a little too low for a spot that pays a third more: the skill it needs
    for _, b in ipairs(blocked) do
        local need = b.x.spot.needs and tonumber(b.x.spot.needs:match("(%d+)$") or "")
        local have = b.need and me.profs[b.need]
        if have and need and have < need and need - have <= 75 and b.h >= (best and best.h or 0) * 1.33 then
            return { kind = "LEARN", prof = b.need, gold = 0, offer = b.h, place = b.x.spot.zone, train = true,
                title = string.format(L["Train your %s: %d to %d"], L[b.need], have, need),
                why = string.format(L["At %d, %s in %s pays about %s an hour, against %s now. Gathering on the way gets you there."],
                    need, b.x.spot.n or "?", b.x.spot.zone or "?", FT.Money(math.floor(b.h), "short"),
                    best and FT.Money(math.floor(best.h), "short") or L["nothing"]),
                go = { page = "spots", spot = b.x.spot } }
        end
    end
    -- 3. a crafting profession of yours that makes nothing worth it today: what leveling it costs, and what pays
    local list = FT.Craft and FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts()
    if not (list and FT.Level and FT.Level.Plan) then return nil end
    -- (Update 86.2, Jay: it said "level Blacksmithing 3 to 300" with Blacksmithing paying badly) only a climb that
    -- pays: the best recipe up there you can get (by what the market takes a day, not the first one found) earns the
    -- climb back within LEVEL_PAYBACK days of selling, and the climb fits in LEVEL_SPEND of the gold you carry
    local LEVEL_PAYBACK, LEVEL_SPEND, LEVEL_MIN_DAY = 7, 0.6, 50000
    local bestLevel
    for prof, skill in pairs(me.craft) do
        if skill < 300 then
            local pays, top = false, nil
            for _, c in ipairs(list) do
                if c.prof == prof then
                    if c.known and (c.daily or 0) >= LEVEL_MIN_DAY then pays = true break end
                    if not c.known and (c.daily or 0) >= LEVEL_MIN_DAY and (not top or c.daily > top.daily) then
                        local src = FT.Craft.RecipeSource and FT.Craft.RecipeSource(c.recipe)
                        if src and (src.trainer or src.vendor or (src.ah and (src.ah.listed or 0) > 0)) then top = c; top.src = src end
                    end
                end
            end
            if not pays and top then
                local plan = FT.Level.Plan(prof, skill)
                local cost = plan and (plan.best or plan.total)
                local recipe = (top.src.ah and not top.src.trainer and not top.src.vendor and top.src.ah.price) or 0
                local all = cost and (cost + recipe)
                local days = all and all / top.daily
                if cost and cost > 0 and days <= LEVEL_PAYBACK and all <= me.spend * LEVEL_SPEND
                    and (not bestLevel or days < bestLevel.days) then
                    bestLevel = { kind = "LEVEL", prof = prof, gold = 0, cost = all, days = days,
                        title = string.format(L["Level your %s: %d to 300"], L[prof], skill),
                        why = string.format(L["Nothing you can make pays today. Getting to 300 costs about %s on today's prices (you carry %s); up there, %s makes +%s a craft (%s) and the market takes about %s of them a day: the climb is back in about %s."],
                            FT.Money(math.floor(all), "short"), FT.Money(me.gold, "short"), FT.ItemText(top.id),
                            FT.Money(math.floor(top.profit or 0), "short"),
                            top.src.trainer and L["a trainer teaches it"] or (top.src.vendor and L["a vendor sells the recipe"])
                                or string.format(L["the recipe is on the auction house for %s"], FT.Money(top.src.ah.price, "short")),
                            FT.Num(math.max(1, math.floor((top.perDayCrafts or (top.daily / math.max(top.profit or 1, 1))) + 0.5))),
                            days < 1 and L["a day"] or string.format(L["%d days"], math.ceil(days))),
                        go = { page = "level", prof = prof } }
                end
            end
        end
    end
    if bestLevel then return bestLevel end
    return nil
end

---------------------------------------------------------------------------
-- The plan for `mins` minutes: the steps that make the most in the time, best first; the best farm fills the rest
---------------------------------------------------------------------------
local cache, cacheAt, cacheFor = nil, 0, nil
for _, ev in ipairs({ "FT_MARKET_READY", "FT_INVENTORY_CHANGED", "FT_CRAFTS_READY", "FT_RECIPES_CHANGED", "FT_SCAN_DONE",
    "FT_DEALS_READY", "FT_WATCH_CHANGED", "FT_HOUSE_CHANGED", "FT_OWNED_CHANGED", "FT_RARE_READY" }) do
    FT.On(ev, function() cache = nil end)
end

function D.Plan(mins)
    mins = mins or D.DEFAULT_MINS
    if cache and cacheFor == mins and GetTime() - cacheAt < 30 then return cache end
    local me = D.Me()
    local cands = {}
    local open, blocked = {}, {}
    local function Try(fn, ...)
        local ok, err = pcall(fn, ...)
        if not ok then FT.Debug("desk:", err) end
        return ok and err or nil
    end
    -- (both lists: a pcall's results straight, not through Try - "x and f()" keeps only f's first)
    local okS, o, b = pcall(Spots, me)
    if okS then open, blocked = o or {}, b or {} else FT.Debug("desk:", o) end
    local s = Try(SellStep)
    if s then cands[#cands + 1] = s end
    s = Try(BuyStep, me)
    if s then cands[#cands + 1] = s end
    Try(EyeSteps, cands)
    Try(RareSteps, cands, me)
    Try(CraftSteps, cands, me)
    -- one step per item, the best kept
    table.sort(cands, function(a, b2) return (a.gold or 0) > (b2.gold or 0) end)
    local seen, steps = {}, {}
    for _, c in ipairs(cands) do
        local key = c.id and (c.kind .. ":" .. c.id) or c.kind
        if not seen[key] and not (c.id and seen["id:" .. c.id]) then
            seen[key] = true
            if c.id then seen["id:" .. c.id] = true end
            steps[#steps + 1] = c
        end
    end
    -- the farm's pace: a step that makes less a minute than farming does waits (cash and positions stay: they're
    -- quick, and money in your bags isn't money made)
    local farm = open[1] and FarmStep(open[1]) or nil
    local farmMin = farm and farm.rate / 60 or 0
    table.sort(steps, function(a, b2) return (a.gold / math.max(a.mins, 1)) > (b2.gold / math.max(b2.mins, 1)) end)
    local plan, used = {}, 0
    for _, st in ipairs(steps) do
        local perMin = st.gold / math.max(st.mins, 1)
        if #plan < MAX_STEPS - (farm and 1 or 0) and used + st.mins <= mins
            and (perMin >= farmMin or st.cash or st.later) then
            plan[#plan + 1] = st
            used = used + st.mins
        end
    end
    if farm and mins - used >= 15 then
        farm.mins = mins - used
        farm.gold = farm.rate * farm.mins / 60
        plan[#plan + 1] = farm
    end
    -- the big call: the one that makes the most; a place to go wins a near tie (the Desk sends you somewhere)
    local big
    for _, st in ipairs(plan) do
        if not st.later and (not big or st.gold > big.gold) then big = st end
    end
    big = big or plan[1]
    if big and farm and farm.gold and big ~= farm and farm.gold >= big.gold * 0.6 then big = farm end
    local ordered = {}
    if big then ordered[1] = big end
    for _, st in ipairs(plan) do if st ~= big then ordered[#ordered + 1] = st end end
    local total = 0
    for _, st in ipairs(ordered) do if not st.later then total = total + (st.gold or 0) end end
    local out = { me = me, mins = mins, big = big, steps = ordered, total = total,
        upgrade = Try(Upgrade, me, open, blocked), farmRate = farm and farm.rate }
    cache, cacheAt, cacheFor = out, GetTime(), mins
    return out
end

---------------------------------------------------------------------------
-- (Jay: "keep it varied - whatever they feel like doing that day") Flavors: the same character, a different kind
-- of session. Wolf's pick is the plan above; each other flavor is the best of its kind for you, a few to choose from:
--   farm     - mob spots for your level, gold an hour
--   gather   - herb and ore loops your skill can work, and skinning farms if you skin
--   craft    - what you can make that pays: disenchant loops, crafts to sell, cooldowns that are ready
--   flip     - the auction house: buy under its value and relist, vendor flips, rare finds
--   invest   - positions from the Buy list: raid week ahead, levelers, dips coming back
--   errands  - the small things that pay or keep Wolf sharp: sell your bags, repost what's beaten, a ready
--              cooldown, a profession window Wolf hasn't read, the raid-week holds
---------------------------------------------------------------------------
D.FLAVORS = { "pick", "farm", "gather", "craft", "flip", "invest", "errands" }
D.FLAVOR_LABEL = { pick = "Wolf's pick", farm = "Farm", gather = "Gather", craft = "Craft", flip = "Flip",
    invest = "Invest", errands = "Errands" }

local function Fill(row, mins)
    local st = FarmStep(row)
    st.mins = mins
    st.gold = row.h * mins / 60
    return st
end

local F = {}
function F.farm(me, mins)
    local out = {}
    for _, row in ipairs((Spots(me))) do
        if row.x.spot.kind ~= "nodes" and #out < 4 then out[#out + 1] = Fill(row, mins) end
    end
    return out
end

function F.gather(me, mins)
    local out = {}
    local open, blocked = Spots(me)
    -- a gathering profession you don't have yet: the best it would pay you, one line each
    local offered = {}
    for _, b in ipairs(blocked) do
        if b.need and GATHER[b.need] and not me.profs[b.need] and not offered[b.need] then
            offered[b.need] = true
            out[#out + 1] = { kind = "LEARN", prof = b.need, mins = 0, gold = 0, rate = nil, place = b.x.spot.zone, offer = b.h,
                title = string.format(L["Learn %s: %s in %s"], L[b.need], b.x.spot.n or "?", b.x.spot.zone or "?"),
                why = string.format(L["About %s an hour once you have it. A trainer teaches it for a few silver."], FT.Money(math.floor(b.h), "short")),
                go = { page = "spots", spot = b.x.spot } }
        end
    end
    local learn = out
    out = {}
    for _, row in ipairs(open) do
        local sp = row.x.spot
        if #out < 4 then
            if sp.kind == "nodes" then
                out[#out + 1] = Fill(row, mins)
            elseif me.profs.Skinning and (row.x.skin or 0) >= (row.x.steady or 0) * 0.5 then
                local st = Fill(row, mins)
                st.kind = "GATHER"
                st.title = string.format(L["Skin %s in %s"], sp.n or "?", sp.zone or "?")
                out[#out + 1] = st
            end
        end
    end
    -- what you can gather first, then what you could learn (the best pay first)
    table.sort(learn, function(a, b) return a.offer > b.offer end)
    for _, l in ipairs(learn) do if #out < 5 then out[#out + 1] = l end end
    return out
end

function F.craft(me, mins)
    local out = {}
    local list = FT.Craft and FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts() or {}
    local ench = FT.Enchant and FT.Enchant.Skill() or 0
    local de, sell = 0, 0
    for _, c in ipairs(list) do
        if c.known and c.prof and me.profs[c.prof] and c.eval and c.eval.cost and c.eval.cost > 0 then
            if c.mode == "de" and de < 3 and ench >= (c.deSkill or 1) then
                local n = math.min(math.floor(math.min(c.perDayCrafts or 5, mins * CRAFTS_A_MIN)), math.floor(me.spend * 0.5 / c.eval.cost))
                if n >= 5 then
                    de = de + 1
                    out[#out + 1] = { kind = "DE", mins = math.ceil(n / CRAFTS_A_MIN) + 5, gold = c.profit * n, id = c.id, recipe = c.recipe,
                        title = string.format(L["Make %d %s and disenchant them"], n, FT.ItemText(c.id)),
                        why = string.format(L["+%s a craft, in %s; the market takes %d a day."], FT.Money(math.floor(c.profit), "short"),
                            FT.Name(c.deMat) or L["shards"], math.floor(c.perDayCrafts or 5)),
                        go = { page = "craft", recipe = c.recipe } }
                end
            elseif c.mode == "sell" and sell < 3 and (c.perDay or 0) >= 1 then
                local q = math.max(c.recipe and c.recipe.outputQty or 1, 1)
                local n = math.min(math.max(1, math.floor(math.min(c.perDay * 0.3 / q, 20))), math.floor(me.spend * 0.5 / c.eval.cost))
                if n >= 1 then
                    sell = sell + 1
                    out[#out + 1] = { kind = "CRAFT", mins = 10 + n, gold = c.profit * n, id = c.id, recipe = c.recipe,
                        title = string.format(L["Make %d %s and sell them"], n * q, FT.ItemText(c.id)),
                        why = string.format(L["+%s a craft after the cut; it sells about %s a day."], FT.Money(math.floor(c.profit), "short"),
                            FT.Num(math.floor(c.perDay + 0.5))),
                        go = { page = "craft", recipe = c.recipe } }
                end
            end
        end
    end
    -- a cooldown that's ready (a transmute, Mooncloth, the Salt Shaker): free gold waiting
    for _, cd in ipairs(FT.Craft and FT.Craft.ReadyCooldowns and FT.Craft.ReadyCooldowns() or {}) do
        out[#out + 1] = { kind = "CRAFT", mins = 3, gold = cd.profit, recipe = cd.recipe, id = cd.recipe and cd.recipe.output,
            title = string.format(L["%s's %s is ready"], cd.who, cd.name),
            why = string.format(L["+%s a craft, once every %d days: don't leave it waiting."], FT.Money(math.floor(cd.profit), "short"), cd.days),
            go = { page = "craft", recipe = cd.recipe } }
    end
    EyeSteps(out)
    for i = #out, 1, -1 do if out[i].kind ~= "CRAFT" and out[i].kind ~= "DE" then table.remove(out, i) end end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    return out
end

function F.flip(me, mins)
    local out = {}
    local resell, vendor = {}, {}
    for _, d in ipairs(FT.Deals and FT.Deals.List() or {}) do
        if d.kind == "RESELL" and (d.profit or 0) >= MIN_STEP and (d.cost or 0) <= me.spend * 0.6 then resell[#resell + 1] = d end
        if d.kind == "VENDOR" and (d.profit or 0) >= MIN_STEP / 4 and (d.unit or 0) * (d.qty or 1) <= me.spend * 0.6 then vendor[#vendor + 1] = d end
    end
    table.sort(resell, function(a, b) return a.profit > b.profit end)
    table.sort(vendor, function(a, b) return a.profit > b.profit end)
    for i = 1, math.min(3, #resell) do
        local d = resell[i]
        out[#out + 1] = { kind = "FLIP", mins = 5, gold = d.profit, cost = d.cost, id = d.id, later = true,
            title = string.format(L["Buy %s %s for %s, relist at %s"], FT.Num(d.qty or 1), FT.ItemText(d.id),
                FT.Money(math.floor(d.cost or 0), "short"), FT.Money(math.floor(d.target or 0), "short")),
            why = string.format(L["+%s after the cut when they sell; about %s sell a day."], FT.Money(math.floor(d.profit), "short"),
                FT.Num(math.floor((d.sales and d.sales.perDay or 0) + 0.5))),
            go = { page = "item", id = d.id } }
    end
    for i = 1, math.min(2, #vendor) do
        local d = vendor[i]
        out[#out + 1] = { kind = "FLIP", mins = 5, gold = d.profit, id = d.id, cash = true,
            title = string.format(L["Vendor flip: %s"], FT.ItemText(d.id)),
            why = string.format(L["Listed under what a merchant pays: buy it, sell it to the next vendor. +%s."], FT.Money(math.floor(d.profit), "short")),
            go = { page = "ah", view = "buy" } }
    end
    RareSteps(out, me)
    table.sort(out, function(a, b) return a.gold > b.gold end)
    return out
end

function F.invest(me, mins)
    local out = {}
    local P = FT.SnipePanel
    if not (P and P.BuyNext) or me.spend < 200000 then return out end
    local spent = 0
    for _, x in ipairs(P.BuyNext() or {}) do
        if INVEST[x.kind] and x.qty and x.qty > 0 and x.price and x.price > 0 and #out < 5 then
            local qty = math.min(x.qty, math.floor((me.spend * 0.5 - spent) / x.price))
            if qty >= 1 then
                spent = spent + qty * x.price
                out[#out + 1] = { kind = "BUY", mins = 3, gold = 0, cost = qty * x.price, id = x.id, later = true,
                    title = string.format(L["Buy %s %s under %s"], FT.Num(qty), FT.ItemText(x.id), FT.Money(math.floor(x.max or x.price), "short")),
                    why = x.why, go = { page = "ah", view = "buy" } }
            end
        end
    end
    return out
end

function F.errands(me, mins)
    local out = {}
    local s = SellStep()
    if s then out[#out + 1] = s end
    -- your auctions beaten for long enough to take off and post again (the AH tab's Your auctions says which)
    local P = FT.SnipePanel
    if P and P.MineRows then
        local n = 0
        for _, x in ipairs(P.MineRows() or {}) do if x.act then n = n + 1 end end
        if n > 0 then
            out[#out + 1] = { kind = "ERRAND", mins = 3, gold = 0,
                title = string.format(n == 1 and L["Repost %d auction that's been beaten"] or L["Repost %d auctions that have been beaten"], n),
                why = L["They won't sell where they are. Your auctions, at the auction house, takes them off and posts them again."],
                go = { page = "ah", view = "mine" } }
        end
    end
    for _, cd in ipairs(FT.Craft and FT.Craft.ReadyCooldowns and FT.Craft.ReadyCooldowns() or {}) do
        out[#out + 1] = { kind = "ERRAND", mins = 3, gold = cd.profit, recipe = cd.recipe,
            title = string.format(L["%s's %s is ready"], cd.who, cd.name),
            why = string.format(L["+%s, once every %d days."], FT.Money(math.floor(cd.profit), "short"), cd.days),
            go = { page = "craft", recipe = cd.recipe } }
    end
    -- a profession whose recipes Wolf has never read: every craft call for it is a guess until you open it once
    local read = FT.charKey and FT.db.recipes and FT.db.recipes[FT.charKey] or {}
    for prof in pairs(me.craft) do
        local seen = false
        for pname in pairs(type(read) == "table" and read or {}) do if FT.ProfKey(pname) == prof then seen = true end end
        if not seen then
            out[#out + 1] = { kind = "ERRAND", mins = 1, gold = 0, prof = prof, setup = true,
                title = string.format(L["Open your %s window once"], L[prof]),
                why = L["Wolf hasn't read your recipes yet: until it does, it can't tell you what you can make."] }
        end
    end
    -- raid week: what you hold that the raids want (hold it, or sell into the run-up)
    if FT.Eye and FT.Eye.Moves then
        for _, m in ipairs(FT.Eye.Moves(8) or {}) do
            if m.kind == "RAIDHOLD" or m.kind == "RAIDSELL" then
                out[#out + 1] = { kind = m.kind == "RAIDSELL" and "SELL" or "ERRAND", mins = 2, gold = m.kind == "RAIDSELL" and m.gold or 0,
                    id = m.id, title = m.text, why = m.why, go = { page = "item", id = m.id } }
            end
        end
    end
    return out
end

-- one flavor's options, the best first: { steps, best (copper an hour, or the most gold), n }
local flavorCache = {}
FT.On("FT_MARKET_READY", function() flavorCache = {} end)
FT.On("FT_INVENTORY_CHANGED", function() flavorCache = {} end)
FT.On("FT_CRAFTS_READY", function() flavorCache = {} end)
FT.On("FT_RARE_READY", function() flavorCache = {} end)
function D.Flavor(key, mins)
    mins = mins or D.DEFAULT_MINS
    local ck = key .. ":" .. mins
    local c = flavorCache[ck]
    if c and GetTime() - c.at < 30 then return c.res end
    local fn = F[key]
    local res = { steps = {} }
    if fn then
        local ok, out = pcall(fn, D.Me(), mins)
        if ok then res.steps = out or {} else FT.Debug("desk flavor:", out) end
    end
    local top = res.steps[1]
    res.rate = top and top.rate or nil
    res.best = top and (top.gold or 0) or 0
    res.n = #res.steps
    flavorCache[ck] = { res = res, at = GetTime() }
    return res
end

---------------------------------------------------------------------------
-- (Jay: "a guide for a complete beginner") Today's money list: one plain list for the character you're on, varied
-- - a few sure, quick wins first, then the session that pays most (Wolf's pick) with the other kinds beside it,
-- a flip, positions only with gold to spare, and what would make you more. Every line says, step by step, what to
-- do and where Wolf has it. Only things that make gold: a market that buys (sales a day), your level and skill.
---------------------------------------------------------------------------
local FIND = { Herbalism = "Find Herbs", Mining = "Find Minerals" }
local function How(st)
    local k = st.kind
    local sp = st.spot
    if (k == "FARM" or k == "GATHER") and sp then
        if sp.kind == "nodes" then
            local prof = sp.needs and sp.needs:match("^(%a+)")
            return { string.format(L["Go to %s."], L[sp.zone] or sp.zone),
                string.format(L["Turn on %s (it's in your spellbook) so the nodes show on your minimap."], L[FIND[prof] or "Find Herbs"]),
                L["Ride from node to node and pick every one."],
                L["Back in town, sell at the auction house: Wolf's Sell list prices everything for you."] }
        end
        return { string.format(L["Go to %s (level %s)."], L[sp.zone] or sp.zone, sp.lv or "?"),
            string.format(L["Kill %s and loot every one."], L[sp.n] or sp.n),
            st.title:find(L["Skin"], 1, true) and L["Skin each one too."] or L["Keep going for the hour: Wolf counts what you loot."],
            L["Back in town, sell at the auction house: Wolf's Sell list prices everything for you."] }
    elseif k == "SELL" then
        return { L["Go to any auction house."], L["Open Wolf's tab beside it and pick Sell."], L["Press Next on each line: Wolf sets the price."] }
    elseif k == "DE" then
        return { L["Click this line: the recipe page lists what to buy."], L["Buy the materials at the auction house (Wolf's Buy list has them)."],
            L["Make them, then disenchant each one."], L["Sell the shards with Wolf's Sell list."] }
    elseif k == "CRAFT" then
        return { L["Click this line: the recipe page lists what to buy."], L["Buy the materials, or use your own."],
            L["Make them at your profession window."], L["Sell them with Wolf's Sell list."] }
    elseif k == "FLIP" and st.cash then
        return { L["Buy it at the auction house (Wolf's Buy list has it)."], L["Sell it to any merchant: they pay more than you paid."] }
    elseif k == "FLIP" or k == "RARE" then
        return { L["Buy it at the auction house at the price shown or less."], L["Post it again with Wolf's Sell list."],
            L["Wait: it sells in a day or two."] }
    elseif k == "BUY" then
        return { L["Only with gold you won't need this week."], L["At the auction house, open Wolf's Buy list and press Next."],
            L["Wolf says SELL on each when its time comes."] }
    elseif k == "LEARN" and st.train then
        return { L["Gather wherever you are: every node you can pick raises your skill."], L["Your trainer teaches the next rank when you reach it."],
            L["Come back here: your list changes when the skill is there."] }
    elseif k == "LEARN" then
        return { string.format(L["Find a %s trainer in any capital city (a guard can point you)."], L[st.prof or "?"]),
            L["Learn it: it costs a few silver."], L["Come back here: your list changes."] }
    elseif k == "LEVEL" then
        return { L["Click this line: Craft > Level it up shows the cheapest way."], L["Buy what it lists."], L["Make each step until 300."] }
    elseif k == "ERRAND" and st.prof then
        return { string.format(L["Open your %s window once (from your spellbook)."], L[st.prof]), L["Close it again. That's all."] }
    end
    return nil
end
D.How = How

function D.List()
    local me = D.Me()
    local out = {}
    local function Add(st, group)
        if st then
            st.group = group
            st.how = st.how or How(st)
            out[#out + 1] = st
        end
    end
    -- 0. setup: a profession window Wolf hasn't read (every other line is a guess until then)
    local errands = D.Flavor("errands", 60).steps
    for _, st in ipairs(errands) do
        if st.setup then Add(st, "setup") end
    end
    -- 1. quick wins: your bags, a ready cooldown, a vendor flip
    for _, st in ipairs(errands) do
        if st.kind == "SELL" or (st.kind == "ERRAND" and (st.gold or 0) > 0) then Add(st, "quick") end
    end
    local flip = D.Flavor("flip", 60).steps
    for _, st in ipairs(flip) do
        if st.cash then Add(st, "quick") break end
    end
    -- 2. the session: the best of farming, gathering and crafting is Wolf's pick; the other two beside it
    local session = {}
    for _, key in ipairs({ "gather", "farm", "craft" }) do
        local first
        for _, st in ipairs(D.Flavor(key, 60).steps) do
            if st.kind ~= "LEARN" then first = st break end
        end
        if first then session[#session + 1] = first end
    end
    table.sort(session, function(a, b) return (a.gold or 0) > (b.gold or 0) end)
    -- (an "or" that pays a quarter of the pick or less isn't a choice worth a line)
    for i, st in ipairs(session) do
        if i == 1 or (st.gold or 0) >= (session[1].gold or 0) * 0.25 then Add(st, i == 1 and "pick" or "or") end
    end
    -- 3. a flip at the auction house (the best one that relists)
    for _, st in ipairs(flip) do
        if not st.cash then Add(st, "flip") break end
    end
    -- 4. positions, only with gold to spare (50g+)
    if me.spend >= 500000 then
        local b = BuyStep(me)
        if b then Add(b, "invest") end
    end
    -- 5. what would make you more: the upgrade, or a gathering profession to learn
    local plan = D.Plan(60)
    if plan.upgrade then
        Add(plan.upgrade, "more")
    else
        for _, st in ipairs(D.Flavor("gather", 60).steps) do
            if st.kind == "LEARN" then Add(st, "more") break end
        end
    end
    return out, me
end

---------------------------------------------------------------------------
-- Wolf's voice: a fund manager's one-liners, one per kind, the same all day (it doesn't flicker as the page draws)
---------------------------------------------------------------------------
local VOICE = {
    FARM = { "I ran the numbers. %s. Don't overthink it.", "Boots on the ground in %s. That's where the money is today.",
        "%s is paying. Go collect.", "The %s desk is hot. Get in there." },
    GATHER = { "%s has nodes with your name on them.", "Pick %s clean. The market's buying.",
        "Herbs don't pick themselves, partner. %s.", "Your route today: %s. Go." },
    SELL = { "Your bags are a position. Close it.", "Take profit. Nobody ever went broke cashing out.",
        "Those are ripe. Sell them before somebody else does." },
    BUY = { "The market's on sale. We're buying.", "Cheap is a feeling. These are cheap on paper too. Buy.",
        "Positions, not purchases. Buy and wait." },
    CRAFT = { "Your hands print money. Use them.", "Make it, list it, bank it." },
    DE = { "Make it, break it, bank it.", "Leather in, shards out. Beautiful." },
    FLIP = { "Buy low, sell high. It isn't complicated, kid.", "Somebody listed that too cheap. Their loss." },
    WATCH = { "Your watchlist just blinked. That's a buy." },
    RARE = { "That one almost never shows up this cheap. Grab it.", "Somebody doesn't know what they've got. You do." },
    LEARN = { "You're leaving gold on the table. Go see a trainer." },
    LEVEL = { "Right now your profession is a hobby. Let's make it a business." },
    ERRAND = { "Small stuff. It adds up.", "Housekeeping. Every fund needs it." },
    NONE = { "Quiet market. Sit on your gold and let it work.", "Nothing worth your time right now. That's a call too." },
}
local function Pick(list, salt)
    local day = math.floor(time() / 86400)
    local h = 0
    for i = 1, #(salt or "") do h = (h * 31 + salt:byte(i)) % 997 end
    return list[(day + h) % #list + 1]
end
function D.Voice(step)
    if not step then return L[Pick(VOICE.NONE, "none")] end
    local list = VOICE[step.kind] or VOICE.NONE
    local line = L[Pick(list, step.kind .. (step.place or "") .. (step.id and tostring(step.id) or ""))]
    if line:find("%%s") then line = string.format(line, step.place or L["the market"]) end
    return line
end

-- the greeting over it all: the hour of the day, and the fund's size
function D.Greeting(me, list)
    local h = tonumber(date("%H")) or 12
    local when = h < 12 and L["Morning"] or (h < 18 and L["Afternoon"] or L["Evening"])
    local gold = (me and me.gold or 0) + (me and me.worth or 0)
    local who = gold >= 10000000 and L["boss"] or (gold >= 1000000 and L["partner"] or L["rookie"])
    return string.format(list and L["%s, %s. Here's how you make gold today."] or L["%s, %s. Here's the play."], when, who)
end
