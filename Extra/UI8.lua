-- Wolf: the living web (Update 83; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- (Update 83) The web is the brain's wiring. Items connect through recipes (what's made from what), Intel (a fact
-- that leans items), and the Classic phase playbook; a move or a fact at one item travels along those routes to the
-- items around it, and what reaches an item becomes part of its call. Each kind of route carries the weight it has
-- earned: the feed's learner (tools/web/learn.mjs) re-tests every kind on every day of prices kept and ships the
-- weights hourly (FT.FEED.web); until it does, the starting weights (Data\Extra8.lua). A kind whose record isn't
-- clearly better than a coin flip weighs nothing: silence.
--
-- The player never sees the web; it shows as the Outlook's range and a plain reason on the call ("its materials
-- climbed 18%"). Every lean it adds is written down with the routes that made it and checked a week later, so each
-- route's local record grows too (FT.db.web).
---------------------------------------------------------------------------
local W = {}
FT.Web = W

local MOVE = 0.10        -- a move worth passing on: 10% over three days
local CAP = 0.20         -- moves count up to 20% (a 60% spike says no more than a 20% one)
local GRADE_FROM, GRADE_TO, MAX_PENDING = 5, 9, 400

local function Types()
    local f = FT.FEED and FT.FEED.web
    local base = (FT.WEB_BASE or {}).types or {}
    if type(f) == "table" and type(f.types) == "table" then
        local out = {}
        for k, v in pairs(base) do out[k] = v end
        for k, v in pairs(f.types) do out[k] = v end
        return out
    end
    return base
end
W.Types = Types

-- a route's weight: the feed's (every auction house, every day kept), nudged by how it's done here - after 30
-- graded leans, right under half the time halves it, right 60%+ adds a fifth (a route the feed gave nothing stays off)
function W.Weight(kind)
    local t = Types()[kind]
    local w, e = t and tonumber(t.w) or 0, t and tonumber(t.ex) or 0
    local m = w > 0 and FT.db and FT.db.web and FT.db.web.rec and FT.db.web.rec[kind]
    if m and (m.n or 0) >= 30 then
        local hit = (m.r or 0) / m.n
        if hit < 0.5 then w = w * 0.5 elseif hit >= 0.6 then w = math.min(1, w * 1.2) end
    end
    return w, e
end

---------------------------------------------------------------------------
-- Prices: an item's last three days against the three before (medians: one odd day doesn't count)
---------------------------------------------------------------------------
local function Med(t)
    if #t == 0 then return nil end
    table.sort(t)
    return t[math.floor((#t + 1) / 2)]
end

local function Lows(id)
    local d = FT.Feed and FT.Feed.On and FT.Feed.On() and FT.Feed.Daily(id)
    if not d then return nil end
    return d
end

-- the median low of the last three days of prices kept, and of the three before (nil: too few)
local lowCache, moveAt = {}, 0
function W.Lows3(id)
    if GetTime() - moveAt > 600 then wipe(lowCache); moveAt = GetTime() end
    local c = lowCache[id]
    if c == nil then
        c = false
        local d = Lows(id)
        if d then
            local last
            for day in pairs(d) do if not last or day > last then last = day end end
            if last then
                local a, b = {}, {}
                for k = last - 2, last do if d[k] and d[k].low then a[#a + 1] = d[k].low end end
                for k = last - 5, last - 3 do if d[k] and d[k].low then b[#b + 1] = d[k].low end end
                if #a >= 2 and #b >= 2 then c = { now = Med(a), was = Med(b) } end
            end
        end
        lowCache[id] = c
    end
    if not c then return nil end
    return c.now, c.was
end

function W.Move3(id)
    local now, was = W.Lows3(id)
    return now and was and was > 0 and (now / was - 1) or nil
end

-- the routes were proven on items selling 20+ a day; elsewhere they say nothing
local BUSY = 20
local function Busy(id)
    local r = FT.Feed and FT.Feed.Rate and FT.Feed.Rate(id)
    return r and (r.perDay or 0) >= BUSY
end
W.Busy = Busy

local function Clip(m) return math.max(-1, math.min(1, m / CAP)) end

---------------------------------------------------------------------------
-- The recipes, both ways (all of WoW Forever's, once)
---------------------------------------------------------------------------
local madeBy
local function MadeBy(id)
    if not madeBy then
        madeBy = {}
        for _, r in ipairs(FT.Craft and FT.Craft.AllRecipes and FT.Craft.AllRecipes() or {}) do
            if r.output then
                madeBy[r.output] = madeBy[r.output] or {}
                table.insert(madeBy[r.output], r)
            end
        end
    end
    return madeBy[id]
end
FT.On("FT_RECIPES_CHANGED", function() madeBy = nil end)

local function Vendor(id) return FT.VendorItem and FT.VendorItem(id) end

-- a recipe's materials with a price: { {id, qty, price}, ... }, total; nil when one isn't priced (or is a vendor's)
local function Priced(r)
    local out, total = {}, 0
    for _, rg in ipairs(r.reagents or {}) do
        if rg.itemID then
            local p = FT.Price(rg.itemID)
            if not p then
                if Vendor(rg.itemID) then p = FT.VendorBuy and FT.VendorBuy(rg.itemID) or nil end
                if not p then return nil end
            end
            out[#out + 1] = { id = rg.itemID, qty = rg.qty or 1, price = p, vendor = Vendor(rg.itemID) }
            total = total + p * (rg.qty or 1)
        end
    end
    return out, total
end

---------------------------------------------------------------------------
-- What reaches an item: { score (-1..1: + up), move (the expected extra over a week), why (plain reasons),
-- paths ({ kind = contribution }) }; nil when nothing does
---------------------------------------------------------------------------
local sigCache, sigAt = {}, 0

-- (Update 84) a recipe item (a pattern, a formula, plans): the item it teaches to make, and whether it sells (recipe
-- items sell a few a day: 5 is busy for them)
local teaches
local function Teaches(id)
    if not teaches then
        teaches = {}
        local out = {}
        for _, r in ipairs(FT.Craft and FT.Craft.AllRecipes and FT.Craft.AllRecipes() or {}) do
            if type(r.name) == "string" and r.output then out[r.name:lower()] = r.output end
        end
        for name, ids in pairs(FT.RECIPE_ITEMS or {}) do
            local o = out[name]
            if o then for _, rid in ipairs(ids) do teaches[rid] = o end end
        end
    end
    return teaches[id]
end
W.Teaches = Teaches
FT.On("FT_RECIPES_CHANGED", function() teaches = nil end)
local function BusyRecipe(id)
    local r = FT.Feed and FT.Feed.Rate and FT.Feed.Rate(id)
    return r and (r.perDay or 0) >= 5
end

-- (Update 88) forget what was worked out (new weights, or a test)
function W.Forget() wipe(sigCache); wipe(lowCache) end
-- (Update 117) the web reads prices: new ones, worked out again
FT.On("FT_PRICES_CHANGED", function(src) if src ~= "vendor" then W.Forget() end end)
FT.On("FT_SCAN_DONE", function() W.Forget() end)

-- (Update 88) the groups an item is in: { kind = "farmrush" | "coloot" | "levelroute", name, items } - a farm
-- spot's top drops (and skins), a dungeon's top loot, the two steps before it on a leveling route. Once.
local groups
local function TopIds(str, n)
    local out = {}
    for a, e in (str or ""):gmatch("(%d+):(%d+)") do out[#out + 1] = { tonumber(a), tonumber(e) } end
    table.sort(out, function(x, y) return x[2] > y[2] end)
    local ids = {}
    for i = 1, math.min(n, #out) do ids[#ids + 1] = out[i][1] end
    return ids
end
function W.Groups(id)
    if not groups then
        groups = {}
        local function Put(kind, name, items)
            if #items < 2 then return end
            local g = { kind = kind, name = name, items = items }
            for _, x in ipairs(items) do groups[x] = groups[x] or {}; table.insert(groups[x], g) end
        end
        for _, sp in ipairs(FT.SPOTS or {}) do
            local items, seen = {}, {}
            for _, x in ipairs(TopIds(sp.items, 8)) do if not seen[x] then seen[x] = true; items[#items + 1] = x end end
            for _, x in ipairs(TopIds(sp.skin, 4)) do if not seen[x] then seen[x] = true; items[#items + 1] = x end end
            Put("farmrush", sp.n, items)
        end
        for _, d in ipairs(FT.DNG or {}) do Put("coloot", d.n, TopIds(d.items, 8)) end
        for prof, route in pairs(FT.LEVEL_ROUTES or {}) do
            local steps = {}
            for _, st in ipairs(route.main or {}) do
                local ids = {}
                local mats = st[9] or {}
                for k = 1, #mats - 1, 2 do ids[#ids + 1] = mats[k] end
                steps[#steps + 1] = ids
            end
            for i = 2, #steps do
                for _, b in ipairs(steps[i]) do
                    local before = {}
                    for k = math.max(1, i - 2), i - 1 do for _, a in ipairs(steps[k]) do if a ~= b then before[#before + 1] = a end end end
                    if #before > 0 then
                        local g = { kind = "levelroute", name = prof, items = before }
                        groups[b] = groups[b] or {}
                        table.insert(groups[b], g)
                    end
                end
            end
        end
    end
    return groups[id] or {}
end

function W.Signal(id)
    if not id or Vendor(id) then return nil end
    local product = Teaches(id)
    if not (Busy(id) or ((product or (FT.RAID_ENCHANT_FORMULAS and FT.RAID_ENCHANT_FORMULAS[id])) and BusyRecipe(id))) then return nil end
    if GetTime() - sigAt > 600 then wipe(sigCache); sigAt = GetTime() end
    local c = sigCache[id]
    if c ~= nil then return c or nil end
    local raw, why = {}, {}
    -- each kind of route counts once, at most its weight (three crafts turning profitable say no more than one)
    local function Add(kind, v, reason)
        local w = W.Weight(kind)
        if w <= 0 or v == 0 then return end
        raw[kind] = math.max(-1, math.min(1, (raw[kind] or 0) + v))
        if reason and #why < 3 then why[#why + 1] = reason end
    end

    -- cost: its materials moved, it follows (weighted by each material's share of the cost)
    local rs = MadeBy(id)
    if rs then
        local best
        for _, r in ipairs(rs) do
            local mats, total = Priced(r)
            if mats and total > 0 then best = { r = r, mats = mats, total = total } break end
        end
        if best then
            local v, top, topMv = 0, nil, 0
            for _, m in ipairs(best.mats) do
                if not m.vendor and Busy(m.id) then
                    local mv = W.Move3(m.id)
                    if mv and math.abs(mv) >= MOVE then
                        local share = m.price * m.qty / best.total
                        v = v + share * Clip(mv)
                        if share * math.abs(mv) > math.abs(topMv) then top, topMv = m.id, mv end
                    end
                end
            end
            if v ~= 0 and top then
                Add("cost", v, string.format(topMv > 0 and L["its materials climbed (%s %s)"] or L["its materials fell (%s %s)"],
                    FT.Name(top) or "?", FT.Outlook and FT.Outlook.P and FT.Outlook.P(topMv) or string.format("%+d%%", topMv * 100)))
            end
        end
    end

    -- (Update 84) a recipe item: it follows what it teaches to make (weighs nothing until the learner proves it)
    if product and Busy(product) then
        local mv = W.Move3(product)
        if mv and math.abs(mv) >= MOVE then
            Add("recipe", Clip(mv), string.format(mv > 0 and L["what it teaches climbed (%s %s)"] or L["what it teaches fell (%s %s)"],
                FT.Name(product) or "?", FT.Outlook and FT.Outlook.P and FT.Outlook.P(mv) or string.format("%+d%%", mv * 100)))
        end
    end

    -- margin and pullback: what it goes into (only the crafts that moved 10%+ are looked at closer)
    do
        for _, r in ipairs(FT.Craft and FT.Craft.UsedIn and FT.Craft.UsedIn(id) or {}) do
            local mv = r.output and Busy(r.output) and W.Move3(r.output)
            if mv and math.abs(mv) >= MOVE then
                -- pullback: a craft spiked, its materials fall back (weighs nothing until proven)
                Add("pullback", -Clip(mv) * 0.5, nil)
                -- margin opens: crafting it just turned profitable (its price and its materials', now and three days ago)
                if mv > 0 then
                    local sNow, sWas = W.Lows3(r.output)
                    local cNow, cWas = 0, 0
                    for _, rg in ipairs(r.reagents or {}) do
                        if not (cNow and rg.itemID) then cNow = nil break end
                        local q = rg.qty or 1
                        if Vendor(rg.itemID) then
                            local v = FT.VendorBuy and FT.VendorBuy(rg.itemID)
                            if not v then cNow = nil break end
                            cNow, cWas = cNow + v * q, cWas + v * q
                        else
                            local a, b = W.Lows3(rg.itemID)
                            if not (a and b) then cNow = nil break end
                            cNow, cWas = cNow + a * q, cWas + b * q
                        end
                    end
                    if sNow and sWas and cNow and cNow > 0 and cWas > 0
                        and (sWas * 0.95 - cWas) / cWas < 0.10 and (sNow * 0.95 - cNow) / cNow >= 0.25 then
                        Add("margin", 1, string.format(L["crafting %s just turned profitable: its materials usually rise"], FT.Name(r.output) or "?"))
                    end
                end
            end
        end
    end

    -- (Update 88, Jay: "the brain should read the connectivity update") where it comes from and who it's for: the
    -- items it shares farmers with (a spot's or a dungeon's other drops) and buyers with (the steps before it on a
    -- profession's leveling route). The strongest mover of each group pulls; each kind weighs nothing until the
    -- learner proves it (tools/web/learn.mjs)
    for _, g in ipairs(W.Groups(id)) do
        local best, bestMv
        for _, o in ipairs(g.items) do
            if o ~= id and Busy(o) then
                local mv = W.Move3(o)
                if mv and math.abs(mv) >= MOVE and (not bestMv or math.abs(mv) > math.abs(bestMv)) then best, bestMv = o, mv end
            end
        end
        if best then
            local pct = FT.Outlook and FT.Outlook.P and FT.Outlook.P(bestMv) or string.format("%+d%%", bestMv * 100)
            if g.kind == "levelroute" then
                Add("levelroute", Clip(bestMv), string.format(bestMv > 0 and L["levelers buying %s (%s) come for it next"]
                    or L["%s fell (%s): fewer levelers on that route"], FT.Name(best) or "?", pct))
            else
                Add(g.kind, -Clip(bestMv), string.format(bestMv > 0 and L["%s jumped at %s (%s): farmers head there, more of this comes up"]
                    or L["%s fell at %s (%s): fewer farm it"], FT.Name(best) or "?", L[g.name] or g.name, pct))
            end
        end
    end

    -- Intel: a fact's lean, times its source's trust
    if FT.Intel and FT.Intel.On("intel") then
        local lean, _, text = FT.Intel.Lean(id)
        if lean and lean ~= 0 then Add("intel", lean, nil) end
        if lean and math.abs(lean) >= 0.2 and text and #why < 3 then why[#why + 1] = L["news about it"] end
    end

    -- the Classic phase playbook (Data\Extra9.lua): what this moment did to items like it
    if FT.Playbook and FT.Playbook.For then
        local p, reason = FT.Playbook.For(id)
        if p and p ~= 0 then Add("phase", p, reason) end
    end

    -- the score: the routes' weighted pulls; the move: each route's typical extra over a week (its record's median
    -- beyond the market, three days stretched to seven), as strongly as it pulls
    local score, ex, paths = 0, 0, {}
    for kind, v in pairs(raw) do
        local w, e = W.Weight(kind)
        paths[kind] = w * v
        score = score + w * v
        ex = ex + e * (7 / 3) * v
    end
    score = math.max(-1, math.min(1, score))
    if score == 0 then sigCache[id] = false return nil end
    c = { id = id, score = score, move = math.max(-0.15, math.min(0.15, ex)), why = why, paths = paths }
    sigCache[id] = c
    return c
end

---------------------------------------------------------------------------
-- The local record: each lean the web adds is noted with its routes and checked 5-9 days later
---------------------------------------------------------------------------
local function Book()
    FT.db.web = FT.db.web or { pending = {}, rec = {}, n = 0 }
    local b = FT.db.web
    b.pending, b.rec = b.pending or {}, b.rec or {}
    return b
end

function W.Note(s, price)
    if not (FT.db and s and price and math.abs(s.score) >= 0.05) then return end
    local b = Book()
    if b.pending[s.id] or (b.n or 0) >= MAX_PENDING then return end
    local paths = {}
    for k, v in pairs(s.paths) do paths[k] = v > 0 and 1 or -1 end
    b.pending[s.id] = { d = FT.Day(), p = price, paths = paths }
    b.n = (b.n or 0) + 1
end

function W.Grade()
    if not FT.db then return end
    local b = Book()
    local today = FT.Day()
    for id, x in pairs(b.pending) do
        local age = today - (x.d or today)
        if age > GRADE_TO then
            b.pending[id] = nil
            b.n = math.max(0, (b.n or 1) - 1)
        elseif age >= GRADE_FROM then
            local now = FT.Price(id)
            if now and x.p and x.p > 0 then
                local ch = now / x.p - 1 - ((FT.Outlook and FT.Outlook.Tide and FT.Outlook.Tide()) or 0)
                for kind, dir in pairs(x.paths or {}) do
                    local r = b.rec[kind] or { r = 0, n = 0 }
                    r.n = r.n + 1
                    if ch * dir > 0 then r.r = r.r + 1 end
                    b.rec[kind] = r
                end
                b.pending[id] = nil
                b.n = math.max(0, (b.n or 1) - 1)
            end
        end
    end
end

-- each route's record, the feed's and this Wolf's own: { kind, w, hit, n (feed), r, mine (local) }
function W.Record()
    local out = {}
    local b = FT.db and FT.db.web
    for kind, t in pairs(Types()) do
        local m = b and b.rec and b.rec[kind]
        out[#out + 1] = { kind = kind, w = tonumber(t.w) or 0, hit = tonumber(t.hit) or 0, n = tonumber(t.n) or 0, r = m and m.r or 0, mine = m and m.n or 0 }
    end
    table.sort(out, function(a, b2) return a.w > b2.w end)
    return out
end

-- (Update 84) the dial (tools/web/learn.mjs): { pct, gold, items, blind = { {id, g, n, t} } }, nil before the feed has one
function W.Dial()
    local f = FT.FEED and FT.FEED.web
    return type(f) == "table" and type(f.dial) == "table" and f.dial or nil
end

function W.Print()
    local f = FT.FEED and FT.FEED.web
    FT.Print(string.format(L["The web: weights from %s"], f and string.format(L["%d days of prices"], f.days or 0) or L["Wolf's starting study"]))
    for _, x in ipairs(W.Record()) do
        FT.Print(string.format("  %s: weight %.2f, right %d%% of %d%s", x.kind, x.w, math.floor(x.hit * 100 + 0.5), x.n,
            x.mine > 0 and string.format(", here %d of %d", x.r, x.mine) or ""))
    end
    local d = W.Dial()
    if d then
        FT.Print(string.format("  dial: %.1f%% of %s gold a day (%d items); not understood yet:", (d.pct or 0) * 100, FT.Num(d.gold or 0), d.items or 0))
        for i, b in ipairs(d.blind or {}) do
            if i > 12 then break end
            FT.Print(string.format("    %s  %s g/day  %s", (b.n and b.n ~= "") and b.n or FT.Name(b.id) or tostring(b.id), FT.Num(b.g or 0), b.t or ""))
        end
    end
end

---------------------------------------------------------------------------
-- The phase playbook (Data\Extra9.lua): what a raid opening did to items like this one in Classic, at this distance
-- from it. Its roles: consumable (a raid consumable by the calendar, or what raid consumables are made of),
-- resistance, rare raid material. A capped item (the Black Market) near its cap can't climb: its lean goes to zero.
---------------------------------------------------------------------------
local PB = {}
FT.Playbook = PB

local function Roles(id)
    local book = FT.PLAYBOOK
    if not book then return nil end
    local roles = {}
    if book.rare and book.rare[id] then roles.rare = true end
    -- (Update 84) what raiders enchant with (Data\Extra6.lua): the bulk materials at full pull, the rest at half;
    -- an enchant's formula pulls with it
    local em = FT.RAID_ENCHANT_MATS and FT.RAID_ENCHANT_MATS[id]
    if em then roles.raidenchant = em.per >= 2 and 1 or 0.5 end
    if FT.RAID_ENCHANT_FORMULAS and FT.RAID_ENCHANT_FORMULAS[id] then roles.raidenchant = 1 end
    if book.resistance and book.resistance[id] then roles.resistance = true end
    local nm = FT.Name(id)
    if nm then
        for _, w in ipairs(book.resistWords or {}) do if nm:find(w, 1, true) then roles.resistance = true end end
    end
    local R = FT.Radar
    local ev = R and R.Next and R.Next()
    if ev and ev.ids and ev.ids[id] then roles.resistance = true end
    if ev and R.Pull(id, ev) then roles.consumable = 1 end
    if not roles.consumable then
        -- (what raid consumables are made of follows them at half the pull)
        local imp = FT.Brain and FT.Brain.Importance and FT.Brain.Importance(id, nil)
        for _, tag in ipairs(imp and imp.tags or {}) do
            if tag == "raid" then roles.consumable = 1 elseif tag == "input" then roles.consumable = roles.consumable or 0.5 end
        end
    end
    return next(roles) and roles or nil
end
PB.Roles = Roles

-- the days from the last event that's passed, or to the next one (negative: before it): days, event
local function Distance()
    local cal = FT.Radar and FT.Radar.CALENDAR
    if not cal then return nil end
    local now, best, bestE = time(), nil, nil
    for _, e in ipairs(cal) do
        local d = math.floor((now - e.t) / 86400)
        if d >= -28 and d <= 60 and (not best or math.abs(d) < math.abs(best)) then best, bestE = d, e end
    end
    return best, bestE
end
PB.Distance = Distance

-- lean (-1..1), reason; nil when the playbook says nothing about it now
function PB.For(id)
    local book = FT.PLAYBOOK
    local d = book and Distance()
    if not d then return nil end
    local roles = Roles(id)
    if not roles then return nil end
    local lean, why = 0, nil
    for _, w in ipairs(book.windows) do
        local r = roles[w.role]
        local v = r and w.lean * (type(r) == "number" and r or 1)
        if v and d >= w.from and d <= w.to and math.abs(v) > math.abs(lean) then
            lean, why = v, (w.role == "consumable" and r == 0.5 and w.lean > 0) and "raid potions are made of it, and they climb around an opening" or w.why
        end
    end
    if lean == 0 then return nil end
    local cap = FT.Futures and FT.Futures.Cap and FT.Futures.Cap(id)
    local price = FT.Price(id)
    if lean > 0 and cap and price and price >= cap * 0.9 then return nil end
    return lean, why and L[why]
end

FT.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(40, function() W.Grade() end) end)
-- (the web reads the feed's daily prices: a scan of yours doesn't change them, so the lists' redraw after a scan
-- reuses what's worked out - ten minutes at most)
