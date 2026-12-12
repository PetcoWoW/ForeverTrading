-- Wolf: code removed in Update 128, kept safe (Jay: "When you delete anything, just build an archive of it").
-- Not loaded by the game: tools/ never ships.

-- Extra/UI17.lua: the "How X works" intro boxes (Jay: "remove How x works from every single section")
-- what each page is, said once on top (hidden after a click; "How it works" brings it back)
local INTROS = {
    farm = { "How Farm works.", "I rank what's worth gathering or farming at today's prices, by gold an hour, for your level and professions. Open one for where to go and what drops." },
    levelmats = { "How Invest works.", "Each pick is a case I can back with numbers: crafting what sells for more than its materials, and selling raid stock at the right point of the raids. Hover a pick: why it pays, how to get in, how to get out, and what if it goes wrong." },
    crates = { "How Crates works.", "Each Waylaid Crate asks for goods. I find the cheapest way to fill it and what its Favor is worth." },
    de = { "How Enchanting works.", "What's worth disenchanting, what enchanting materials go for, and when buying gear to disenchant beats buying the materials." },
    mass = { "How Mass craft works.", "One recipe, made many times: what to buy, how many to make, and what you'll sell them for." },
}

local function IntroSeen(key)
    local ui = FT.db and FT.db.ui
    return ui and ui.introSeen and ui.introSeen[key] or false
end
local function SetIntroSeen(key, seen)
    if not FT.db then return end
    FT.db.ui = FT.db.ui or {}
    FT.db.ui.introSeen = FT.db.ui.introSeen or {}
    FT.db.ui.introSeen[key] = seen or nil
end
UI.IntroSeen, UI.SetIntroSeen = IntroSeen, SetIntroSeen

-- and where Guide() put them, before the rows:
--        local intro = INTROS[opts.key or ""]
--        if intro then
--            if not IntroSeen(opts.key) then
--                blocks[#blocks + 1] = { kind = "box", title = L[intro[1]], lines = { L[intro[2]], FT.C("dim", L["Got it: click to hide"]) },
--                    onClick = function() SetIntroSeen(opts.key, true); if opts.redraw then opts.redraw() end end }
--            else
--                blocks[#blocks + 1] = { kind = "note", left = "", title = FT.C("dim", (L[intro[1]]:gsub("%.$", "")) .. "  ›"),
--                    onClick = function() SetIntroSeen(opts.key, false); if opts.redraw then opts.redraw() end end }
--            end
--        end

-- UI/TabSignals.lua: Invest > Hold's vendor-floor rows as they were (Jay: "repeating redundant information and doesn't provide anything accurate")
local HOLD_MAX = 60
local function HoldRows()
    local out = {}
    local match = FT.NameMatcher(T.search)
    local B = FT.Brain
    for _, r in ipairs(FT.Market.Rows() or {}) do
        local id, p = r.id, r.price
        local v = p and FT.VendorSell and FT.VendorSell(id)
        if v and v > 0 and p >= v * 0.95 and p <= v * 1.5 and (not match or match(id))
            and not FT.VendorSkip(id, p) and (not FT.Tradeable or FT.Tradeable(id)) then
            local rate = FT.Sales.Rate(id)
            local perDay = rate and rate.perDay or 0
            local press, pday = FT.Sales.Pressure(id)
            if perDay >= 1 and press ~= "down" then
                local score, why = 0, {}
                if press == "up" then score = score + 2; why[#why + 1] = string.format(L["selling out %s"], FT.Sales.PressureWhen(pday)) end
                local o = FT.Outlook and FT.Outlook.For(id)
                if o and o.lean == "up" then score = score + 2; why[#why + 1] = (o.why and o.why[1]) or L["the Outlook leans up"] end
                local profs = B and B.Profs and B.Profs(id)
                if profs and next(profs) then score = score + 1; why[#why + 1] = L["levelers use it"] end
                if perDay >= 5 and perDay < 50 then score = score + 1 end
                -- how much the market takes: about a week of its sales
                local week = math.max(1, math.floor(perDay * 7 + 0.5))
                out[#out + 1] = { id = id, fit = true,
                    reason = FT.C("teal", string.format(L["near its vendor floor (%s): little room to fall"], FT.Money(v, "short")))
                        .. (why[1] and (FT.C("dim", "  ·  ") .. why[1]) or "")
                        .. FT.C("dim", "  ·  " .. string.format(L["a week's sales: %s (%s)"], FT.Num(week), FT.Money(math.floor(week * p), "short"))),
                    value = FT.Money(p, "short"),
                    signal = score >= 2 and "STOCK" or "WAIT", strength = score >= 2 and 2 or 1,
                    rank = score >= 2 and 0 or 1, score = score * 1e6 + math.min(perDay, 999) }
            end
        end
    end
    table.sort(out, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.score > b.score end)
    while #out > HOLD_MAX do table.remove(out) end
    return out
end

-- UI/TabSignals.lua: Invest > Hold for later (Futures) (Jay: "Hold for later tab useless")
-- (Update 84) Futures: what's worth holding for later - materials waiting on a recipe nobody has found yet, and
-- what Intel says is coming - each with what it's waiting for, its price against its floor, and the call
local function FutureRows()
    local out, seen = {}, {}
    local match = FT.NameMatcher(T.search)
    local function Row(id, why, buy, under, score)
        if seen[id] or (match and not match(id)) then return end
        local s = FT.An.Stats(id)
        if not (s and s.price) or (FT.Tradeable and not FT.Tradeable(id)) then return end
        seen[id] = true
        local perDay = s.sales and s.sales.perDay or 0
        out[#out + 1] = { id = id, fit = true,
            reason = (buy and (FT.C("up", L["Buy a few"]) .. "  ·  ") or "") .. why
                .. FT.C("dim", "  ·  " .. string.format(L["sells %s a day"], FT.Num(math.floor(perDay + 0.5)))),
            value = FT.C(buy and "up" or "text", FT.Money(s.price, "short")),
            -- (85.4) not a buy: OVERPRICED when it's over its usual (with the price to buy under), else no call (off)
            signal = buy and "BUY" or ((s.avg and s.price > s.avg * 1.05) and "EXPENSIVE" or "WAIT"), strength = buy and 2 or 1,
            rank = buy and 0 or 1, score = score or 0 }
    end
    for _, id in ipairs(FT.Bets and FT.Bets.Mats() or {}) do
        local bet = FT.Bets.For(id)
        if bet and bet.score >= 0.04 then Row(id, bet.why or L["waiting on a recipe nobody has found"], bet.buy, bet.act or bet.floor, bet.score * 1e5) end
    end
    if FT.Intel and FT.Intel.On("intel") then
        for _, e in ipairs(FT.Intel.Entries()) do
            if e.lean == "up" then
                -- (Intel stays the brain's: the row says what it means, not the news itself)
                for _, id in ipairs(e.items or {}) do Row(id, L["a change coming lifts it"], false, nil, (tonumber(e.strength) or 1) * 1e4) end
            end
        end
    end
    table.sort(out, function(a, b) if a.rank ~= b.rank then return a.rank < b.rank end return a.score > b.score end)
    return out
end
T.FutureRows = FutureRows

-- Extra/Logic8.lua: the Crates row as it was (Jay: "Crate information needs to be presented better")
        update = function(row, r)
            local c = r.cheapest
            row.icon:SetItem(c and c.id or r.crate)
            UI.FitBits(row.name, (c and (FT.Num(c.qty) .. " x " .. FT.ItemText(c.id, 26)) or L["no fill priced yet"])
                .. FT.C("dim", "  ·  " .. L[r.name] .. " (" .. string.format(L["%d Favor"], r.favor) .. ")"))
            local bits = {}
            if r.gap then
                bits[#bits + 1] = FT.C(r.gap >= 0.5 and "up" or "text", string.format(L["room to rise %s"], "+" .. Pct(r.gap)))
                    .. FT.C("dim", " " .. string.format(L["to %s (then %s is cheaper)"], FT.Money(math.floor(r.cap), "short"), FT.ItemText(r.next.id, 18)))
            end
            if r.held and r.held > 0 then bits[#bits + 1] = FT.C("accent", string.format(L["you hold %s"], FT.Num(r.held))) end
            if r.signal then bits[#bits + 1] = FT.C("up", L["crates filling up"]) end
            UI.FitBits(row.line, table.concat(bits, FT.C("dim", "  ·  ")))
            row.price:SetText(c and c.cost and FT.Money(math.floor(c.cost), "short") or FT.C("dim", "—"))
            row.sub:SetText(r.perFavor and string.format(L["%s a Favor"], FT.Money(math.floor(r.perFavor), "short")) or "")
            -- the call on the fill: the brain's, which now weighs the crates too
            local b = FT.Brain and c and FT.Brain.Call(c.id, FT.An.Stats(c.id))
            -- (85.4, Jay: every row a call) the fill pricier than it should be: OVERPRICED; otherwise FILL - buy the
            -- cheapest fill and turn the crate in (what this page is for)
            local kind, label = "BUY", L["FILL"]
            if b and b.verdict == "BUY" then label = nil
            elseif b and b.verdict == "SELL" then kind, label = "EXPENSIVE", nil end
            if not c then kind, label = "WATCH", nil end
            row.badge:Set(kind, label, b and b.size == "full" and 3 or 1, c and c.id)
        end,

-- UI/Snipe.lua: the Wolf tab's Buy list rows (Jay: "rework the entire wolf tab to a snipe tab")
    List("buy", function(row, x)
        row.name:SetText(FT.ItemText(x.id, 40))
        if x.kind == "FLIP" and x.post then
            -- (89.5) the whole trade: buy at, post at (the next seller), what it makes
            -- (95.12, from Goonberg) how many of what's listed under the most to pay: only what sells in a few days
            local of = (x.listed and x.listed > (x.buyQty or x.qty)) and FT.C("dim", " " .. string.format(L["of %s listed"], FT.Num(x.listed))) or ""
            UI.FitBits(row.line, string.format(L["buy %s at %s"], FT.Num(x.buyQty or x.qty), FT.Money(x.price or x.max, "short")) .. of
                .. FT.C("dim", "  ->  ") .. string.format(L["post at %s"], FT.Money(x.post, "short"))
                .. (x.none and FT.C("down", "  ·  " .. L["gone"]) or ""))
            -- its first risk flag, in orange (all of them on hover)
            local flag = x.risks and x.risks[1] and (FT.C("orange", "!  " .. x.risks[1].text) .. FT.C("dim", "  ·  ")) or ""
            UI.FitBits(row.note, flag .. FT.C("up", "+" .. FT.Money(math.floor(x.gain or 0), "short")) .. FT.C("dim", "  ·  ")
                .. string.format(L["sells %s a day"], FT.Num(math.floor((x.perDay or 0) + 0.5))))
            local c = FT.Book and FT.Book.CONF[x.conf or 2]
            if c then row.chip:Paint(c[2], L[c[1]]) else row.chip:Paint("blue", L["BUY"]) end
            return
        end
        UI.FitBits(row.line, string.format(L["buy %s, up to %s each"], FT.Num(x.buyQty or x.qty), FT.Money(math.floor(x.max), "short"))
            .. (x.price and FT.C("dim", "  ·  " .. L["now"] .. " " .. FT.Money(x.price, "short")) or "")
            .. (x.bought and FT.C("up", "  ·  " .. L["bought"]) or x.moved and FT.C("down", "  ·  " .. L["its price moved over the most to pay"])
                or x.none and FT.C("down", "  ·  " .. L["none listed under it now"]) or ""))
        local kind = KIND_TEXT[x.kind] and FT.C(KIND_COLOR[x.kind] or "blue", L[KIND_TEXT[x.kind]]) .. FT.C("dim", ":  ") or ""
        UI.FitBits(row.note, (x.thin and FT.C("accent", string.format(L["only %s at this price, the rest from %s"], FT.Num(x.thin.qty), FT.Money(x.thin.real, "short")) .. "  ·  ")
                or x.hot and FT.C("accent", string.format(L["listed at %s right now"], FT.Money(x.low, "short")) .. "  ·  ") or "")
            .. kind .. (x.why or "") .. (x.mats and FT.C("accent", "  ·  " .. x.mats) or ""))
        row.hot:SetShown(x.hot and true or false)
        -- (85.5, Jay) a STOCK pick says so: building a position, bought under its pickup price
        if x.kind == "STOCK" then row.chip:Paint("teal", L["STOCK"]) else row.chip:Paint("blue", L["BUY"]) end
    end, function(x)
        UI.TipWords(x.tip or x.why, true)
        if x.mats then GameTooltip:AddLine(x.matsTip or x.mats, 0.95, 0.8, 0.4, true) end
        GameTooltip:AddLine(string.format(L["Up to %s each: past that, it stops paying for itself. Only what's listed under it is bought."], FT.Money(math.floor(x.max))), 0.6, 0.64, 0.7, true)
    end, L["Nothing to buy right now: no demand climbing for what you hold, nothing you watch on a dip, no leveling or raid material under its usual."])


-- UI/Snipe.lua: P.BuyRows, the old Buy list
function P.BuyRows()
    local out = {}
    for _, x in ipairs(P.BuyNext()) do
        local y = {}
        for k, v in pairs(x) do y[k] = v end
        y.buyQty = x.qty
        if Fresh(x.id) then
            local n = FT.AHVisit.Under(x.id, math.floor(x.max) + 1)
            if n == 0 then y.none = true else y.buyQty = math.min(x.qty, n) end
            -- (Update 85.6) a few cheap ones under a cliff: worth taking, but there's no more at that price
            local book = Fresh(x.id)
            local real, bait = FT.Scanner.RealLevel(book.levels, FT.Owned and FT.Owned.MineOf and FT.Owned.MineOf(x.id), (Usual(x.id)))
            if bait and n > 0 and real and real > x.max then y.thin = { qty = n, real = real } end
        end
        -- (Update 79) the size you picked: a share of what Wolf would buy, or your own number for this one
        y.fullQty = y.buyQty
        y.buyQty = P.SizedQty(x.id, y.buyQty)
        if P.done.buy[x.id] then y.none, y.bought = true, true end
        -- (Update 79) listed well under its price right now (the last search): to the top, with a gold edge
        local book = Fresh(x.id)
        local low = book and book.levels and book.levels[1] and book.levels[1][1]
        if low and not y.none and low <= x.max * 0.85 then y.hot, y.low = true, low end
        out[#out + 1] = y
    end
    -- (Update 79.1) the list holds still for the visit: each row keeps the place it first had, and one whose price
    -- moved over its most stays in the list, greyed at the bottom, instead of vanishing while you read it
    local here = {}
    for _, y in ipairs(out) do
        here[y.id] = true
        local s = P.seenBuy[y.id]
        if not s then
            P.seenN = P.seenN + 1
            s = { seq = P.seenN }
            P.seenBuy[y.id] = s
        end
        s.row = y
        y.seq = s.seq
    end
    for id, s in pairs(P.seenBuy) do
        if not here[id] and s.row then
            local y = {}
            for k, v in pairs(s.row) do y[k] = v end
            y.none, y.hot, y.seq = true, nil, s.seq
            if P.done.buy[id] then y.bought = true else y.moved = true end
            out[#out + 1] = y
        end
    end
    -- (hot first, then the rest in their places; what you can't buy now below)
    local function Rank(y) return y.none and 2 or y.hot and 0 or 1 end
    table.sort(out, function(a, b)
        local ra, rb = Rank(a), Rank(b)
        if ra ~= rb then return ra < rb end
        return a.seq < b.seq
    end)
    -- (Update 82, the audit) the tags every list shares
    return out
end


-- UI/Snipe.lua: the Buy list's reason words
-- (Update 83) one verb on every row (BUY); why it's on the list starts its reason, in plain words
local KIND_TEXT = { RAID = "for raids", PVP = "for PvP", DIP = "on a dip", MORE = "running low", WATCH = "you watch it", LEVEL = "levelers use it",
    AHEAD = "demand ahead", ROUTE = "your leveling route", KIT = "raid night", MAKE = "for Mass craft", CRATE = "crate fillers", TIER = "raid crafts",
    BET = "waiting on a recipe", VENDOR = "vendor flip", SHOP = "your shopping list", STOCK = "stock up", RARE = "rare find" }
local KIND_COLOR = { RARE = "purple", STOCK = "teal", SHOP = "accent", VENDOR = "orange", DIP = "up", WATCH = "accent", LEVEL = "purple", AHEAD = "orange", ROUTE = "purple", KIT = "orange", MAKE = "accent", CRATE = "up", TIER = "orange", BET = "accent" }

-- UI/Snipe.lua P.DrawBar: the old Buy job waited on a full scan (the Snipe tab reads its own item)
--[[
    if view == "buy" and Scanning() and not Busy() and not (FT.Snipe and FT.Snipe.Count() > 0) then
        bar.icon:SetIcon(EMPTY_ICON)
        UI.FitBits(bar.title, L["Checking prices first..."])
        UI.FitBits(bar.detail, L["The list comes from today's prices in a moment. Not now: use the prices Wolf has."])
        bar.next:SetUsable(false)
        bar.skip:SetLabel(L["Not now"])
        bar.skip:SetUsable(true)
        return
    end
]]
