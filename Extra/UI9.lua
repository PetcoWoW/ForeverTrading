-- Wolf: blind trust (Update 83; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L
local UI = FT.UI

---------------------------------------------------------------------------
-- (Update 83) A call people can follow without checking it has to finish what it starts. When Wolf says BUY and you
-- buy (the auction house's mail tells the deals journal), Wolf remembers it as its buy and tells you when to get out:
--   * take the profit: up a fifth on what you paid, after the cut (and the brain no longer says buy more) - or
--     two fifths up, whatever it says
--   * cut it: a fifth under what you paid, and the reason it was bought for has passed (no buy, no hold for a
--     recipe, the web and the Outlook not leaning up)
--   * free the gold: three weeks and it hasn't moved
-- Otherwise KEEP, with how far it is from the target. And it keeps score honestly: "Wolf's buys this month: 7 in 10
-- sold for a profit" counts every one of its buys you closed, losers too.
---------------------------------------------------------------------------
local T = {}
FT.Trust = T

local DAY = 86400
local KEEP_SAID = 60       -- days a BUY call is remembered
local FOLLOW = 7           -- a buy within 7 days of a BUY call followed it
local TAKE, TAKE_ANYWAY, CUT, STALE_DAYS, STALE = 0.20, 0.40, -0.20, 21, 0.05

local function Cut() return 1 - FT.Cut() end

local function Said()
    FT.db.said = FT.db.said or {}
    return FT.db.said
end

-- the brain said BUY on it today (Extra\Logic5.lua): remembered, a day per run of BUY calls
function T.Said(id)
    if not (FT.db and id) then return end
    local s = Said()
    local today = FT.Day()
    local x = s[id]
    if type(x) ~= "table" then x = {} s[id] = x end
    if x[#x] ~= today then
        x[#x + 1] = today
        while #x > 12 do table.remove(x, 1) end
    end
end

local function Prune()
    if not FT.db then return end
    local s = Said()
    local floor = FT.Day() - KEEP_SAID
    for id, x in pairs(s) do
        if type(x) ~= "table" then s[id] = nil
        else
            while x[1] and x[1] < floor do table.remove(x, 1) end
            if not x[1] then s[id] = nil end
        end
    end
end

local function WasSaid(id, t)
    local x = FT.db and FT.db.said and FT.db.said[id]
    if not x then return false end
    local d = FT.Day(t)
    for _, day in ipairs(x) do
        if d >= day and d - day <= FOLLOW then return true end
    end
    return false
end

-- Wolf's buys still held, and those closed: { [id] = { unit, qty, t, sold = { unit, qty } } }
local ledger, ledgerN
local function Ledger()
    local ev = FT.Journal and FT.Journal.Events() or {}
    if ledger and ledgerN == #ev then return ledger end
    ledger, ledgerN = {}, #ev
    local since = time() - KEEP_SAID * DAY
    for _, e in ipairs(ev) do
        if e.id and e.t >= since then
            if e.k == "B" and (e.q or 0) > 0 and WasSaid(e.id, e.t) then
                local x = ledger[e.id] or { v = 0, q = 0, t = e.t, sv = 0, sq = 0 }
                x.v, x.q = x.v + e.v, x.q + e.q
                ledger[e.id] = x
            elseif e.k == "S" and ledger[e.id] and e.t > ledger[e.id].t then
                local x = ledger[e.id]
                x.sv, x.sq = x.sv + (e.v or 0) - (e.f or 0), x.sq + (e.q or 1)
                x.last = e.t
            end
        end
    end
    return ledger
end
FT.On("FT_JOURNAL_CHANGED", function() ledger = nil end)

-- Wolf's buy of it: { unit (paid each), qty, t, age (days) }; nil when it wasn't one
function T.Buy(id)
    local x = id and Ledger()[id]
    if not (x and x.q > 0) then return nil end
    return { unit = x.v / x.q, qty = x.q, t = x.t, age = (time() - x.t) / DAY, sold = x.sq }
end

---------------------------------------------------------------------------
-- The exit: on something you hold that Wolf told you to buy -> signal, strength, reason, label (nil: not one)
---------------------------------------------------------------------------
local function P(v) return string.format("%+d%%", math.floor(v * 100 + 0.5)) end

function T.Exit(id)
    if FT.LITE then return nil end
    local b = T.Buy(id)
    if not b or (b.sold or 0) >= b.qty then return nil end
    local now = FT.Price(id)
    if not (now and b.unit > 0) then return nil end
    local gain = now * Cut() / b.unit - 1
    local call = FT.Brain and FT.Brain.Call and FT.Brain.Call(id, FT.An.Stats(id))
    local buying = call and call.verdict == "BUY"
    if gain >= TAKE_ANYWAY or (gain >= TAKE and not buying) then
        return "SELL", 3, string.format(L["Take the profit: %s on what you paid, after the cut"], P(gain)), L["SELL"]
    end
    if gain <= CUT and not buying then
        local holdFor = call and (call.tag == "recipewait" or call.tag == "webup")
        local ol = FT.Outlook and FT.Outlook.For(id)
        local web = FT.Web and FT.Web.Signal(id)
        if not holdFor and not (ol and ol.lean == "up") and not (web and web.score >= 0.1) then
            return "SELL", 2, string.format(L["Cut it: %s on what you paid, and the reason to hold it has passed"], P(gain)), L["SELL"]
        end
    end
    if b.age >= STALE_DAYS and math.abs(gain) < STALE and not buying then
        return "SELL", 1, string.format(L["Free the gold: it hasn't moved in %d days"], math.floor(b.age)), L["SELL"]
    end
    local target = b.unit * (1 + TAKE) / Cut()
    return "HOLD", 2, string.format(L["Wolf's buy: %s so far, sell from %s"], P(gain), FT.Money(math.floor(target), "short")), nil
end

---------------------------------------------------------------------------
-- The score: Wolf's buys you closed these 30 days, and how many made money (after the cut)
---------------------------------------------------------------------------
function T.Results(days)
    days = days or 30
    local since = time() - days * DAY
    local won, closed, open = 0, 0, 0
    for _, x in pairs(Ledger()) do
        if x.sq > 0 and (x.last or 0) >= since then
            closed = closed + 1
            if x.sv / x.sq > x.v / x.q then won = won + 1 end
        elseif x.sq == 0 then
            open = open + 1
        end
    end
    return won, closed, open
end

-- "Wolf's buys this month: 7 in 10 sold for a profit" (nil: fewer than 3 closed - too few to say)
function T.Line()
    if FT.LITE then return nil end
    local won, closed, open = T.Results(30)
    if closed < 3 then
        return open > 0 and string.format(L["Wolf's buys: %d still held"], open) or nil
    end
    return string.format(L["Wolf's buys this month: %d in %d sold for a profit"], won, closed)
end

---------------------------------------------------------------------------
-- The proof: the same few lines under every call (the item page, the lists' hovers) - what it costs or brings, the
-- margin after the cut, how fast it sells, what your buying or selling does to the price, and the rule's record
---------------------------------------------------------------------------
function T.Proof(id, call)
    if not id then return {} end
    local s = FT.An and FT.An.Stats(id)
    local out = {}
    local price = FT.Price(id)
    if price then
        local line = string.format(L["Price %s"], FT.Money(price, "short"))
        local normal = s and (s.avg or s.price)
        if normal and normal > 0 and math.abs(price / normal - 1) >= 0.03 then
            line = line .. "  ·  " .. string.format(L["%s against its normal"], P(price / normal - 1))
        end
        out[#out + 1] = line
    end
    local b = T.Buy(id)
    if b and price then
        out[#out + 1] = string.format(L["You paid %s: %s after the cut"], FT.Money(math.floor(b.unit), "short"), P(price * Cut() / b.unit - 1))
    elseif call and call.kind == "BUY" and price then
        local normal = s and (s.avg or s.price)
        if normal and normal > price then
            out[#out + 1] = string.format(L["Margin back to normal, after the cut: %s"], P(normal * Cut() / price - 1))
        end
    end
    local perDay = s and s.sales and s.sales.perDay
    if perDay and perDay > 0 then
        local qty = call and call.size
        if qty then
            out[#out + 1] = string.format(L["Sells %s a day: %s would take about %s"], FT.Num(math.floor(perDay + 0.5)), FT.Num(qty),
                qty / perDay < 1 and L["a day"] or string.format(L["%d days"], math.ceil(qty / perDay)))
        else
            out[#out + 1] = string.format(L["Sells %s a day"], FT.Num(math.floor(perDay + 0.5)))
        end
        if qty and s.listed and s.listed > 0 then
            local share = qty / s.listed
            if share >= 0.15 then
                out[#out + 1] = string.format(L["Your %s would be %d%% of what's listed: it moves the price"], FT.Num(qty), math.floor(share * 100 + 0.5))
            end
        end
    end
    if call and call.record then out[#out + 1] = string.format(L["This call's record: %s"], call.record) end
    return out
end

FT.On("PLAYER_ENTERING_WORLD", function() C_Timer.After(20, Prune) end)

---------------------------------------------------------------------------
-- (Update 109, the Trust update) Wolf's track record, every call counted. Each move Today shows is remembered with
-- the price that day; three days on it's graded against the price then:
--   * a sell (SELL, POST, UNDERCUT, SELL SMART): right when the price didn't climb past it (+3%: selling then was
--     right), wrong when it climbed 10% or more (you'd have done better waiting), else even
--   * a buy (BUY, STOCK UP, a flip, a disenchant or vendor deal): right when it's up 5% or more, wrong when down 5%
--   * a craft: right while what it makes held its price (down 3% at most), wrong when it fell 10%
-- What you did with it comes from your auction mail (the journal): a sale or a buy of that item within a week.
-- Shown on Today ("My calls last week: 9 of 12 made money") and in full in "How my calls did".
---------------------------------------------------------------------------
local GRADE_AFTER = 3        -- days before a call is graded
local KEEP_CALLS = 35        -- days a call is kept
local SELLS = { SELL = true }
local BUYS = { BUY = true, STOCK = true }

local function Calls()
    FT.db.calls = FT.db.calls or {}
    return FT.db.calls
end

local function KindOf(x)
    local label = x.label and tostring(x.label):upper() or ""
    if label == "UNDERCUT" or label == "POST" or label == "SELL SMART" then return "SELL" end
    if x.kind == "RESELL" or x.kind == "DE" or x.kind == "VENDOR" then return "BUY" end
    if x.kind == "CRAFT" or label:find("CRAFT", 1, true) then return "CRAFT" end
    local v = FT.Verdict(x.kind)
    if SELLS[v or ""] then return "SELL" end
    if BUYS[v or ""] then return "BUY" end
    return nil
end
T.KindOf = KindOf

-- a move Today showed: remembered once a day per item (the first showing's price)
function T.Shown(x)
    if not (FT.db and x and x.id) then return end
    local kind = KindOf(x)
    local price = FT.Price and FT.Price(x.id)
    if not (kind and price and price > 0) then return end
    local day = FT.Day()
    local key = day .. ":" .. x.id
    local c = Calls()
    if c[key] then return end
    c[key] = { d = day, id = x.id, k = kind, p = price, l = x.label and tostring(x.label) or nil, w = x.what }
    -- the old ones go
    local floor = day - KEEP_CALLS
    for k, v in pairs(c) do
        if type(v) ~= "table" or (v.d or 0) < floor then c[k] = nil end
    end
end

-- (opened from Today: the card says the four answers; nothing is counted as taken until the mail says so)
function T.Took() end

-- a call's grade: "right", "even" or "wrong" (nil: too soon, or no price now)
local function Grade(v, now)
    if FT.Day() - v.d < GRADE_AFTER then return nil end
    now = now or (FT.Price and FT.Price(v.id))
    if not (now and v.p and v.p > 0) then return nil end
    local ch = now / v.p - 1
    if v.k == "SELL" then
        if ch <= 0.03 then return "right", ch end
        if ch >= 0.10 then return "wrong", ch end
    elseif v.k == "BUY" then
        if ch >= 0.05 then return "right", ch end
        if ch <= -0.05 then return "wrong", ch end
    elseif v.k == "CRAFT" then
        if ch >= -0.03 then return "right", ch end
        if ch <= -0.10 then return "wrong", ch end
    end
    return "even", ch
end
T.Grade = Grade

-- what you did with a call: your sales (a sell) or buys (a buy) of it within a week of the call, from the mail
local function Did(v)
    local ev = FT.Journal and FT.Journal.Events and FT.Journal.Events() or {}
    local from, to = v.d * DAY, (v.d + 8) * DAY
    local want = v.k == "BUY" and "B" or "S"
    local q, val = 0, 0
    for _, e in ipairs(ev) do
        if e.id == v.id and e.k == want and e.t >= from and e.t < to then q, val = q + (e.q or 0), val + (e.v or 0) end
    end
    return q, val
end

-- the record over the last `days` days: { rows (newest first), right, even, wrong, took, gold }
-- gold: what the calls you took did - a sell's sales, a buy's change since you bought
function T.Record(days)
    days = days or 7
    local out = { rows = {}, right = 0, even = 0, wrong = 0, took = 0, gold = 0, byKind = {} }
    if not FT.db then return out end
    local from = FT.Day() - days
    for _, v in pairs(Calls()) do
        if type(v) == "table" and v.d >= from then
            local now = FT.Price and FT.Price(v.id)
            local g, ch = Grade(v, now)
            local q, val = Did(v)
            local row = { v = v, grade = g, change = ch, now = now, qty = q, value = val }
            if g then
                out[g] = out[g] + 1
                local bk = out.byKind[v.k] or { right = 0, n = 0 }
                bk.n = bk.n + 1
                if g == "right" then bk.right = bk.right + 1 end
                out.byKind[v.k] = bk
            end
            if q > 0 then
                out.took = out.took + 1
                if v.k == "SELL" then out.gold = out.gold + val * Cut()
                elseif v.k == "BUY" and now then out.gold = out.gold + (now * Cut() * q - val) end
            end
            out.rows[#out.rows + 1] = row
        end
    end
    table.sort(out.rows, function(a, b) return a.v.d > b.v.d end)
    return out
end

-- "9 of 12 made money" for Today (nil: under 3 calls graded this week - too few to say)
function T.WeekLine()
    local r = T.Record(7)
    local n = r.right + r.even + r.wrong
    if n < 3 then return nil end
    return string.format(L["%d of %d made money"], r.right, n)
end

-- "My sell calls: 8 of 10 right in two weeks" (nil: under 3 graded)
function T.KindLine(kind)
    local r = T.Record(14)
    local bk = r.byKind[kind]
    if not bk or bk.n < 3 then return nil end
    local word = kind == "SELL" and L["My sell calls"] or kind == "BUY" and L["My buy calls"] or L["My craft calls"]
    return string.format(L["%s: %d of %d right in two weeks"], word, bk.right, bk.n)
end

-- (Update 109) the gold floor's line under Today's moves (Settings: keep at least this much gold)
function T.FloorLine()
    local floor = FT.S and tonumber(FT.S.goldFloor)
    if not (floor and floor > 0) then return nil end
    return string.format(L["I never suggest spending below your %s floor. Change it in Settings."], FT.Money(floor, "gold"))
end

-- a move's hover: the four answers - what, why, how sure (and the proof), the worst case - and the record on its kind
-- (Update 109, "does it sell at that price?") the proof under a sell price, from the robot's sales by price band:
-- "31 of 40 sold at 4g 80s or more this week". Few of them that high: said plainly ("only 2 of 40 sold that high").
-- nil: the feed doesn't know (under 3 sales in the week, or the robot's feed from before)
function FT.SellsAtLine(id, price)
    local F = FT.Feed
    if not (F and F.SoldAtOrAbove) then return nil end
    local n, total = F.SoldAtOrAbove(id, price)
    if not n then return nil end
    local p = FT.Money(math.floor(price), "short")
    if n == 0 then return string.format(L["none of the %d sold this week went that high"], total), "down" end
    if n * 4 < total then return string.format(L["only %d of %d sold at %s or more this week"], n, total, p), "down" end
    return string.format(L["%d of %d sold at %s or more this week"], n, total, p), "up"
end

-- a call's sell price (SELL and HOLD), when it has one
local function SellPrice(id)
    local c = id and FT.Call(id)
    local b = c and c.brain
    if not b then return nil end
    local v = FT.Verdict and FT.Verdict(c.kind) or c.kind
    if v == "SELL" then return b.act elseif v == "HOLD" then return b.sellAt end
end
T.SellPrice = SellPrice

function T.CallTip(owner, x)
    if x.id then UI.TipItem(owner, x.id) else GameTooltip:SetOwner(owner, "ANCHOR_RIGHT") end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["What I'd do"], 0.6, 0.64, 0.7)
    UI.TipWords((x.what or "") .. ((x.gold and x.gold ~= "") and ("  ·  " .. x.gold) or ""), true)
    local why = x.tip and x.tip:gsub("%s*Click:.*$", "")
    if why and why ~= "" then
        GameTooltip:AddLine(L["Why"], 0.6, 0.64, 0.7)
        UI.TipWords(why, true)
    end
    if x.sure or x.id then
        GameTooltip:AddLine(L["How sure"], 0.6, 0.64, 0.7)
        local proof = x.id and T.Proof(x.id, x.id and FT.Call(x.id)) or {}
        local line = (x.sure and x.sure ~= false) and x.sure or ""
        local sells = x.id and FT.Sales and FT.Sales.Rate and FT.Sales.Rate(x.id)
        local sp = x.id and SellPrice(x.id)
        local at = sp and FT.SellsAtLine(x.id, sp)
        if at then
            line = line .. (line ~= "" and ":  " or "") .. at
        elseif sells and sells.perDay and sells.perDay >= 1 then
            line = line .. (line ~= "" and ":  " or "") .. string.format(L["about %s sell a day"], FT.Num(math.floor(sells.perDay + 0.5)))
        elseif proof[1] then
            line = line .. (line ~= "" and ":  " or "") .. proof[1]
        end
        UI.TipWords(line, true)
    end
    GameTooltip:AddLine(L["Worst case"], 0.6, 0.64, 0.7)
    local kind = KindOf(x)
    if x.worst and x.worst > 0 then
        UI.TipWords(string.format(L["You lose %s"], FT.Money(math.floor(x.worst), "short")), true)
    elseif kind == "SELL" then
        UI.TipWords(L["If it doesn't sell, it comes back: you lose only the deposit."], true)
    elseif kind == "CRAFT" then
        UI.TipWords(L["The materials are worth about the same as what they make: little to lose."], true)
    else
        UI.TipWords(L["Small: it's sized to your gold, and never below your floor."], true)
    end
    local rec = kind and T.KindLine(kind)
    if rec then GameTooltip:AddLine(" "); GameTooltip:AddLine(rec, 0.85, 0.75, 0.45, true) end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Click: its card"], 0.58, 0.55, 0.5)
    GameTooltip:Show()
end

function T.ShowCall(x)
    if x and x.id then FT.PeekItem(x.id) end
end

-- "How my calls did": every call Today showed this week, graded, what you did with it, misses included
local recordWin
function T.ShowRecord()
    if not recordWin then
        local d = UI.Dialog("WolfOfBootyBayRecord", 620, 470, { bar = true })
        d.title = UI.Text(d, 15, "text")
        d.title:SetPoint("TOPLEFT", 18, -16)
        d.title:SetText(L["How my calls did"])
        d.close = UI.CloseButton(d, function() d:Hide() end)
        d.close:SetPoint("TOPRIGHT", -8, -8)
        d.head = UI.Text(d, 22, "text")
        d.head:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -14)
        d.sub = UI.Text(d, 12, "muted")
        d.sub:SetPoint("TOPLEFT", d.head, "BOTTOMLEFT", 0, -6)
        d.sub:SetPoint("RIGHT", -18, 0)
        d.gold = UI.Text(d, 13, "up", "RIGHT")
        d.gold:SetPoint("TOPRIGHT", -18, -50)
        d.list = UI.List(d, {
            rowHeight = UI.RowH(40),
            setup = function(row)
                row.badge = UI.Badge(row, 62, 18)
                row.badge:SetPoint("LEFT", 8, 0)
                row.what = UI.Text(row, 12, "text")
                row.what:SetPoint("LEFT", row.badge, "RIGHT", 10, 7)
                row.what:SetPoint("RIGHT", -190, 0)
                if row.what.SetWordWrap then row.what:SetWordWrap(false) end
                row.did = UI.Text(row, 11, "dim")
                row.did:SetPoint("LEFT", row.badge, "RIGHT", 10, -8)
                row.did:SetPoint("RIGHT", -190, 0)
                if row.did.SetWordWrap then row.did:SetWordWrap(false) end
                row.result = UI.Text(row, 12, "text", "RIGHT")
                row.result:SetPoint("RIGHT", -12, 0)
                row.result:SetWidth(170)
            end,
            update = function(row, it)
                local v = it.v
                row.badge:Set(v.k == "BUY" and "BUY" or v.k == "SELL" and "SELL" or "CRAFT", v.l, nil, v.id)
                UI.FitBits(row.what, (v.w and v.w ~= "") and v.w or FT.ItemText(v.id, 34))
                local did
                if it.qty > 0 then
                    did = string.format(v.k == "BUY" and L["You bought %s for %s"] or L["You sold %s for %s"], FT.Num(it.qty), FT.Money(math.floor(it.value), "gold"))
                else
                    did = L["You didn't take it"]
                end
                UI.FitBits(row.did, did .. "  ·  " .. date("%a %b %d", v.d * DAY + 43200))
                local word = it.grade == "right" and FT.C("up", L["Right"]) or it.grade == "wrong" and FT.C("orange", L["Missed"])
                    or it.grade == "even" and FT.C("muted", L["Even"]) or FT.C("dim", L["Too soon to say"])
                local ch = it.change and FT.C("dim", string.format("  %+d%%", math.floor(it.change * 100 + 0.5))) or ""
                row.result:SetText(word .. ch)
            end,
            onClick = function(it) if it and it.v then FT.PeekItem(it.v.id) end end,
        })
        d.list:SetPoint("TOPLEFT", 12, -120)
        d.list:SetPoint("BOTTOMRIGHT", -12, 40)
        d.list:SetEmptyText(L["No calls yet this week. They show here as Today suggests them."])
        d.note = UI.Text(d, 11, "dim")
        d.note:SetPoint("BOTTOMLEFT", 18, 14)
        d.note:SetPoint("RIGHT", -18, 0)
        d.note:SetText(L["Every call counts, misses too. A call is graded three days on, against its price that day."])
        recordWin = d
    end
    local r = T.Record(7)
    local n = r.right + r.even + r.wrong
    recordWin.head:SetText(n > 0 and string.format(L["%d of %d made money"], r.right, n) or L["Nothing graded yet"])
    recordWin.sub:SetText(n > 0 and string.format(L["%d came out even, %d missed. This week, every call counts."], r.even, r.wrong) or L["Calls are graded three days after Today shows them."])
    recordWin.gold:SetText(r.took > 0 and (string.format(L["The ones you took: %s"], (r.gold >= 0 and "+" or "-") .. FT.Money(math.floor(math.abs(r.gold)), "gold"))) or "")
    recordWin.list:SetItems(r.rows)
    recordWin:Show()
end
