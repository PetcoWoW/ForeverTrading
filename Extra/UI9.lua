-- Wolf: blind trust (Update 83; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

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
local function P(v) return string.format("%+d%%", math.floor(v * 100 + (v >= 0 and 0.5 or -0.5))) end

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
