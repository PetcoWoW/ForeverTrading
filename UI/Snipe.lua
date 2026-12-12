-- Wolf: the auction house tab (Update 78: the brain at the counter). Three jobs, each a list, and one Next button
-- that stays in the same spot under them: each press does one thing (buy this, post this, take this off) and the
-- next row moves up under it. A stackable buy takes two presses on that spot: the server's price, then the buy.
--  * Buy: what to buy now - the brain's buys, what your holdings go into, dips tied to yours, your watchlist on a
--    dip, your Level it up route - each with how many and the most to pay (only what's listed under it is bought).
--  * Sell: what's in your bags, with the brain's call for someone who has it. Posted at the lowest listing (on
--    Forever the newest at a price sells first: matching sells as fast as undercutting), never under its floor
--    (what you paid, what it costs to make, the vendor's). Hold rows stay, greyed, with the reason.
--  * Your auctions: what's matched or beaten and what taking it off costs; Next takes off what won't sell, and
--    Sell puts it up again first when it's back.
-- Forever lets an addon's click buy, post and cancel (tested in game, Nov 30); if the game ever stops one, the
-- game's own window takes over (Sources/Buy.lua, Sell.lua, Owned.lua).
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local P = {}
FT.SnipePanel = P

local panel

local function Chip(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(80, 16)
    c.bg = UI.RoundTex(c, "BACKGROUND", "muted", 0.2)
    c.bg:SetAllPoints()
    c.text = UI.Text(c, 10, "muted", "CENTER")
    c.text:SetPoint("CENTER")
    function c:Paint(color, text)
        UI.SetTexColor(self.bg, color, 0.22)
        UI.SetTextColor(self.text, color)
        self.text:SetText(text)
        -- (Update 85.1, Jay) no word, no box: a chip is for something to do
        self:SetShown(text ~= nil and text ~= "")
        -- (Update 79) the box fits its word, the same room each side ("DEMAND AHEAD" ran out of its box)
        self:SetWidth(math.max(40, math.ceil(self.text:GetStringWidth()) + 14))
    end
    return c
end

-- a row: the mark of the one Next acts on, icon, name over a line of numbers and a line of why, a chip
local function RowSetup(row)
    row.mark = UI.RoundTex(row, "ARTWORK", "accent", 1)
    row.mark:SetWidth(3)
    row.mark:SetPoint("TOPLEFT", 1, -4)
    row.mark:SetPoint("BOTTOMLEFT", 1, 4)
    row.icon = UI.Icon(row, 26)
    row.icon:SetPoint("LEFT", 10, 0)
    -- (Update 129) the chip first: the name ends at its left (made after it, the name ran to the row's left edge -
    -- no room at all)
    row.chip = Chip(row)
    row.chip:SetPoint("TOPRIGHT", row, "TOPRIGHT", -8, -8)
    row.name = UI.Text(row, 12, "text")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 44, -6)
    row.name:SetPoint("RIGHT", row.chip, "LEFT", -8, 0)
    row.line = UI.Text(row, 11, "dim")
    row.line:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.line:SetPoint("RIGHT", row, "RIGHT", -100, 0)
    row.note = UI.Text(row, 10, "dim")
    row.note:SetPoint("TOPLEFT", row.line, "BOTTOMLEFT", 0, -2)
    row.note:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    -- (Update 79) a gold edge: listed well under its price right now
    row.hot = CreateFrame("Frame", nil, row)
    row.hot:SetPoint("TOPLEFT", 2, -2)
    row.hot:SetPoint("BOTTOMRIGHT", -2, 2)
    UI.Border(row.hot, "accent", 0.9)
    row.hot:Hide()
    row.sep = UI.HLine(row, "line", 0.5)
    row.sep:SetPoint("BOTTOMLEFT", 8, 0)
    row.sep:SetPoint("BOTTOMRIGHT", -8, 0)
end

local function Box(parent)
    local b = UI.Panel(parent, "bg1", "line")
    return b
end

-- (Update 128, Jay: "rework the entire wolf tab to a snipe tab") Snipe takes Buy's place: your items, searched fast,
-- bought with Next. Its key stays "buy" (Next, the budget and the purchase are the same as they were)
local VIEWS = { { "buy", L["Snipe"] }, { "sell", L["Sell"] }, { "mine", L["Your auctions"] } }

---------------------------------------------------------------------------
-- (Update 71) Buy: what to buy now, each with how many and the most to pay
---------------------------------------------------------------------------
-- (Update 71) Buy next: at most five, each tied to what you hold
---------------------------------------------------------------------------
local BUY_NEXT, DIP_UNDER, CLIMB = 12, 0.85, 0.08 -- (Update 73: its own tab, twelve)

-- (Update 85.6, the TSM study) how far under its usual a dip on what you hold has to be: a cheap item needs a deep
-- cut to pay for the click, the bag slot and posting it again; a dear one pays at a small one (the sniper string
-- everyone copies, BilisOnyxia's, works this way). On Forever's prices, not Retail's: up to 10s half its usual,
-- 1g 70%, 10g 80%, 50g and over 85%, a straight line between - and never more than leaves a tenth after the
-- house's cut (Blackwater's 15%: 76%). The watchlist and what you need (leveling, kits, crates) keep 85%.
local DIP_CURVE = { { 1000, 0.50 }, { 10000, 0.70 }, { 100000, 0.80 }, { 500000, 0.85 } }
local function DipShare(usual)
    local share = DIP_CURVE[#DIP_CURVE][2]
    if usual <= DIP_CURVE[1][1] then
        share = DIP_CURVE[1][2]
    else
        for i = 2, #DIP_CURVE do
            local a, b = DIP_CURVE[i - 1], DIP_CURVE[i]
            if usual <= b[1] then
                share = a[2] + (b[2] - a[2]) * (usual - a[1]) / (b[1] - a[1])
                break
            end
        end
    end
    return math.min(share, (1 - FT.Cut()) * 0.9)
end
P.DipShare = DipShare
local SHARE, DAYS_MAX = 0.2, 7 -- one seller: a fifth of a day's sales, for at most a week
local BUDGET = 0.15 -- one buy: at most a sixth of your gold or so

-- the raid and battleground items (id -> "RAID"/"PVP")
local function Wanted()
    local w = {}
    for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do w[c.id] = "RAID" end
    for _, x in ipairs(FT.SRC_PVP or {}) do w[x[1]] = w[x[1]] or "PVP" end
    return w
end

-- an item's demand climbing: why (nil: it isn't)
local function Climbing(id, kind)
    local F = FT.Futures
    if kind == "RAID" and F and F.DemandAhead then
        local d = F.DemandAhead(id)
        if d and d.days then return string.format(L["the raids open in %d days"], d.days) end
    end
    local s = FT.An.Stats(id)
    local rate = FT.Sales.Rate(id)
    if s and s.ch7 and s.ch7 >= CLIMB and rate and (rate.perDay or 0) >= 1 then
        return string.format(L["demand %s this week"], FT.Pct(s.ch7))
    end
    if kind == "PVP" and FT.Ahead and FT.Ahead.Events then
        for _, e in ipairs(FT.Ahead.Events(10, time())) do
            if e.kind == "bg" and e.t > time() then return string.format(L["%s on %s"], e.short or e.name or L["battlegrounds"], date("%b %d", e.t)) end
        end
    end
    return nil
end

local function Known(r) return r and next(r.knownBy or {}) ~= nil end
-- an item's recipe: one of yours (the best), else any
local allBy, allFor
local function RecipeFor(id)
    local r = FT.Craft.Best(id)
    if r then return r end
    local all = FT.Craft.AllRecipes() or {}
    if allFor ~= all then
        allBy, allFor = {}, all
        for _, x in ipairs(all) do allBy[x.output] = allBy[x.output] or x end
    end
    return allBy[id]
end
local function Usual(id)
    local s = FT.An.Stats(id)
    return s and ((s.avg and s.fair and math.min(s.avg, s.fair)) or s.fair or s.avg), s
end

-- the mats against the finished item: a cheaper way in, or the mats worth holding too (nil: neither)
local function MatsCheck(id, r, price)
    if not r then return nil end
    local e = FT.Craft.Eval(r)
    local q = math.max(r.outputQty or 1, 1)
    if Known(r) and e and e.complete and e.cost and price and e.cost / q < price * 0.9 then
        local each = e.cost / q
        return string.format(L["cheaper as mats: %s each made"], FT.Money(math.floor(each), "short")),
            string.format(L["%s makes it: its mats come to %s each against %s for the finished one (%s less). Buy the mats instead."],
                FT.Craft.KnownByText(r), FT.Money(math.floor(each)), FT.Money(price), string.format("%d%%", math.floor((1 - each / price) * 100 + 0.5))), "mats"
    end
    -- its main material climbing too: a hold either way
    local best, bestV
    for _, rg in ipairs(r.reagents or {}) do
        if rg.itemID and not FT.VendorOnly(rg.itemID) then
            local s = FT.An.Stats(rg.itemID)
            local v = (s and s.price or 0) * (rg.qty or 1)
            if s and s.ch7 and s.ch7 >= CLIMB and (not bestV or v > bestV) then best, bestV = rg.itemID, v end
        end
    end
    if best then
        local s = FT.An.Stats(best)
        return string.format(L["its mats climb too: %s %s"], FT.Name(best) or "?", FT.Pct(s.ch7)),
            string.format(L["%s, what it's made of, is up %s this week: worth holding as well."], FT.Name(best) or "?", FT.Pct(s.ch7)), "hold"
    end
    return nil
end

function P.BuyNext(max)
    if P.cache and P.cache.next and not max then return P.cache.next end
    local out, by = {}, {}
    local holdings = FT.Port.Holdings()
    local function Has(id) local h = holdings[id] return h and h.total or 0 end
    -- (Update 109) above your gold floor only
    local gold = math.max(0, (FT.Port.Gold() or 0) - FT.Floor())
    -- how many one seller can move in the days there are (a week at most)
    local function Sellable(perDay, days) return math.floor((perDay or 0) * SHARE * math.min(days or DAYS_MAX, DAYS_MAX)) end
    local function Add(x)
        -- (Update 85) a shopping list you made is yours to fill: only your whole gold caps it, not a sixth of it
        if x.qty and x.max and x.max > 0 then x.qty = math.min(x.qty, math.floor(gold * (x.kind == "SHOP" and 1 or BUDGET) / x.max)) end
        if not (x.qty and x.qty > 0 and x.max and x.max > 0) then return end
        if x.price and x.price > x.max then return end -- (not at a price that pays today)
        if FT.VendorSkip(x.id, x.price) then return end -- (Update 73) a vendor's: buy it there
        -- (Update 81) not into a spike the Outlook expects back down (Production's own missing materials excepted:
        -- those are bought to make something)
        if x.kind ~= "MAKE" and x.kind ~= "SHOP" and FT.Outlook then
            local ol = FT.Outlook.For(x.id)
            if ol and ol.lean == "down" and ol.conf == "likely" and ol.mv and ol.mv >= 0.10 and ol.move <= -0.12 then return end
        end
        local cur = by[x.id]
        if cur and cur.gain >= x.gain then return end
        if cur then for i, y in ipairs(out) do if y == cur then table.remove(out, i) break end end end
        by[x.id] = x
        out[#out + 1] = x
    end
    local wanted = Wanted()
    local cut = 1 - FT.Cut()
    -- 0. (Update 85, Jay) your shopping list (Level it up, Mass craft, raid night...): first, each up to its most to
    -- pay, counting down as it comes into your bags
    if FT.Shop then
        local items, name = FT.Shop.Items()
        for _, m in ipairs(items) do
            local price = FT.Price(m.id)
            Add({ id = m.id, kind = "SHOP", qty = m.qty, max = m.max or (price and math.floor(price * 1.3)), price = price,
                gain = 1e9 + (m.max or 0) * m.qty,
                why = string.format(L["your shopping list needs %s more"], FT.Num(m.qty)),
                tip = string.format(L["On your shopping list (%s): up to its most to pay."], name or "") })
        end
    end
    -- 1. what your stock goes into, when its demand climbs: the other mats to make it all
    for id, h in pairs(holdings) do
        for _, r in ipairs((FT.Craft.UsedIn(id)) or {}) do
            local kind = wanted[r.output]
            local why = kind and Known(r) and Climbing(r.output, kind)
            if why then
                local e = FT.Craft.Eval(r)
                local need
                for _, rg in ipairs(r.reagents) do if rg.itemID == id then need = rg.qty or 1 end end
                local rate = FT.Sales.Rate(r.output)
                local q = math.max(r.outputQty or 1, 1)
                local crafts = math.floor((h.total or 0) / (need or 1))
                local ahead = FT.Futures.DemandAhead and FT.Futures.DemandAhead(r.output)
                if rate and (rate.perDay or 0) > 0 then crafts = math.min(crafts, math.max(1, math.floor(Sellable(rate.perDay, ahead and ahead.days) / q))) end
                if e and e.revenue and crafts > 0 then
                    for _, part in ipairs(e.parts or {}) do
                        local m = part.itemID
                        -- (89.10) only an auction house material: not a vendor's (only the everyday ones were left out)
                        if m ~= id and part.source == "ah" and not FT.VendorOnly(m) then
                            local want = crafts * part.qty - Has(m)
                            -- the most to pay: the craft still earns a fifth of what it sells for
                            local others = e.cost - (part.total or 0)
                            local max = (e.revenue * 0.8 - others) / part.qty
                            local usual = Usual(m)
                            if usual then max = math.min(max, usual * 1.15) end
                            local price = FT.Price(m)
                            if want > 0 and max > 0 then
                                Add({ id = m, kind = kind, qty = want, max = max, price = price,
                                    gain = (max - (price or max)) * want + (e.profit or 0) * crafts * 0.5,
                                    why = string.format(L["with your %s"], FT.Name(id) or "?") .. FT.C("dim", "  ·  ") .. string.format(L["into %s x%d"], FT.Name(r.output) or "?", crafts * q) .. FT.C("dim", "  ·  ") .. why,
                                    tip = string.format(L["You hold %s %s: with this, %s makes %d %s, and %s."], FT.Num(h.total or 0), FT.Name(id) or "?", FT.Craft.KnownByText(r), crafts * q, FT.Name(r.output) or "?", why) })
                            end
                        end
                    end
                end
            end
        end
        -- 2. a finished raid or battleground item you hold, its demand climbing: more of it, at or under usual
        local kind = wanted[id]
        local why = kind and Climbing(id, kind)
        if why then
            local usual = Usual(id)
            local price = FT.Price(id)
            local rate = FT.Sales.Rate(id)
            if usual and price and price <= usual and rate and (rate.perDay or 0) > 0 then
                local ahead = FT.Futures.DemandAhead and FT.Futures.DemandAhead(id)
                local want = Sellable(rate.perDay, ahead and ahead.days) - (h.total or 0)
                local r = RecipeFor(id)
                local mats, matsTip, how = MatsCheck(id, r, price)
                Add({ id = id, kind = "MORE", qty = want, max = usual, price = price, gain = (usual * 1.1 * cut - price) * math.max(want, 0),
                    why = string.format(L["you hold %s"], FT.Num(h.total or 0)) .. FT.C("dim", "  ·  ") .. why, mats = mats, matsTip = matsTip, matsHow = how,
                    tip = string.format(L["You hold %s, and %s: at or under its usual price, a restock you can sell into the demand."], FT.Num(h.total or 0), why) })
            end
        end
    end
    -- 3. Dips tied to yours: the item itself, what it goes into or comes from, its family
    local families = {}
    local top = 0
    for _, x in ipairs((FT.Port.Rows())) do
        top = top + 1
        if top > 20 then break end
        families[FT.Market.AutoGroup(x.id)] = families[FT.Market.AutoGroup(x.id)] or x.id
    end
    for _, d in ipairs((FT.Deals.List()) or {}) do
        if d.id and d.unit and d.kind == "RESELL" then
            local tie, tip
            if Has(d.id) > 0 then
                tie = string.format(L["you hold %s"], FT.Num(Has(d.id)))
                tip = string.format(L["You hold %s of it; it's on a dip, a good time to add."], FT.Num(Has(d.id)))
            else
                for _, r in ipairs((FT.Craft.UsedIn(d.id)) or {}) do
                    if Has(r.output) > 0 then
                        tie = string.format(L["into your %s"], FT.Name(r.output) or "?")
                        tip = string.format(L["It goes into %s, which you hold."], FT.Name(r.output) or "?")
                        break
                    end
                end
                if not tie then
                    local fam = families[FT.Market.AutoGroup(d.id)]
                    if fam then
                        tie = string.format(L["like your %s"], FT.Name(fam) or "?")
                        tip = string.format(L["The same family as your %s (%s), on a dip."], FT.Name(fam) or "?", FT.Market.AutoGroup(d.id))
                    end
                end
            end
            local usual = Usual(d.id)
            if tie and usual and d.unit <= usual * DipShare(usual) then
                Add({ id = d.id, kind = "DIP", qty = d.qty or 1, max = math.floor(usual * DipShare(usual)), price = d.unit,
                    gain = d.profit or 0, tip = tip, why = tie .. FT.C("dim", "  ·  ") .. string.format(L["%d%% under usual"], math.floor((1 - d.unit / usual) * 100 + 0.5)) })
            end
        end
    end
    -- (Update 84) vendor flips (were Make gold's Deals): listed under what a vendor pays for it, so buy it here and
    -- sell it to the next merchant - only where you are, at the auction house
    for _, d in ipairs((FT.Deals.List()) or {}) do
        if d.id and d.unit and d.kind == "VENDOR" and (d.profit or 0) > 0 then
            local vend = FT.VendorSell(d.id)
            Add({ id = d.id, kind = "VENDOR", qty = d.qty or 1, max = vend and math.floor(vend * 0.95) or d.unit, price = d.unit,
                gain = d.profit or 0, why = string.format(L["a vendor pays %s for it: +%s"], FT.Money(vend or 0, "short"),
                    FT.Money(math.floor(d.profit or 0), "short")) })
        end
    end
    -- 4. (Update 73) what you watch, on a dip and selling: buy it now
    for id in pairs(FT.db.watch or {}) do
        local usual = Usual(id)
        local price = FT.Price(id)
        local rate = FT.Sales.Rate(id)
        if usual and price and price <= usual * DIP_UNDER and rate and (rate.perDay or 0) >= 1 then
            local want = Sellable(rate.perDay) - Has(id)
            Add({ id = id, kind = "WATCH", qty = want, max = math.floor(usual * DIP_UNDER), price = price,
                gain = (usual * cut - price) * math.max(want, 0),
                why = L["on your watchlist"] .. FT.C("dim", "  ·  ") .. string.format(L["%d%% under usual"], math.floor((1 - price / usual) * 100 + 0.5))
                    .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(rate.perDay + 0.5))),
                tip = L["On your watchlist and under its usual price while it's selling: a good time to buy."] })
        end
    end
    -- 4b. (Update 86, from Goonberg's rare finds) seldom listed, and up now under even its usual low: one to buy
    -- and list again at its usual (Extra/Logic18.lua)
    if FT.Rare then
        local n = 0
        for _, x in ipairs(FT.Rare.List()) do
            if n >= 3 then break end
            n = n + 1
            Add({ id = x.id, kind = "RARE", qty = 1, max = math.floor(math.min(x.usual * FT.Rare.UNDER, x.typical - 1)), price = x.price,
                gain = x.profit,
                why = string.format(L["usually %s, seldom under %s"], FT.Money(math.floor(x.usual), "short"), FT.Money(math.floor(x.typical), "short"))
                    .. FT.C("dim", "  ·  ") .. string.format(L["%d%% under usual"], math.floor(x.under * 100 + 0.5)),
                tip = L["A rare find: an item seldom listed, up now well under its usual price and under the cheapest it normally goes for. Buy it and list it again at its usual; it waits for its buyer."] })
        end
    end
    -- 5. (Update 77, six in 78) the brain's best buys among what levelers and raiders burn
    if FT.Brain then
        local picks = {}
        for _, id in ipairs(FT.Brain.Candidates()) do
            local st = FT.An.Stats(id)
            local b = st and st.price and FT.Brain.Call(id, st)
            if b and b.verdict == "BUY" and b.market and FT.An.BuySignal(st) == "BUY" then
                local mk = b.market
                picks[#picks + 1] = { id = id, b = b, mk = mk, score = (b.strength or 1) * 1e6 + (mk.perDay or 0) * (mk.now or 0) / 1e4 }
            end
        end
        table.sort(picks, function(x, y) return x.score > y.score end)
        -- (Update 85.5, Jay) STOCK: what's worth building a position in, bought only from the listings under its
        -- pickup price (Add leaves it off while the cheapest is over it) - so it shows the moment there's one to get
        for _, id in ipairs(FT.Brain.Candidates()) do
            local st = FT.An.Stats(id)
            local b = st and st.price and FT.Brain.Call(id, st)
            if b and b.verdict == "STOCK" and b.act and b.market then
                local perDay = b.market.perDay or 0
                local qty = (FT.An.BuySize(st, true)) or 1
                Add({ id = id, kind = "STOCK", qty = qty, max = b.act, price = st.price,
                    gain = (b.market.normal - st.price) * qty,
                    why = string.format(L["under %s, its pickup price"], FT.Money(b.act, "short")) .. FT.C("dim", "  ·  ") .. (b.plain or "")
                        .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(perDay + 0.5))),
                    tip = L["Worth building a position in: Wolf picks it up only from the listings under its pickup price, where its dips come back."] })
            end
        end
        for i = 1, math.min(6, #picks) do
            local x = picks[i]
            local perDay = x.mk.perDay or 0
            Add({ id = x.id, kind = "LEVEL", qty = Sellable(perDay) - Has(x.id), max = math.floor(x.b.act or x.mk.now), price = x.mk.now,
                gain = (x.mk.normal * cut - x.mk.now) * Sellable(perDay) * 0.5,
                why = (x.b.plain or "") .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(perDay + 0.5))),
                tip = table.concat(x.b.why or {}, "\n") })
        end
    end
    -- 6. raid and battleground demand ahead: a consumable at or under its usual with its demand coming
    for id, kind in pairs(wanted) do
        local why = Climbing(id, kind)
        local usual = Usual(id)
        local price = FT.Price(id)
        local rate = FT.Sales.Rate(id)
        if why and usual and price and price <= usual and rate and (rate.perDay or 0) >= 1 and Has(id) == 0 then
            local ahead = kind == "RAID" and FT.Futures.DemandAhead and FT.Futures.DemandAhead(id)
            local r = RecipeFor(id)
            local mats, matsTip, how = MatsCheck(id, r, price)
            Add({ id = id, kind = "AHEAD", qty = Sellable(rate.perDay, ahead and ahead.days), max = usual, price = price,
                gain = (usual * 1.1 * cut - price) * Sellable(rate.perDay, ahead and ahead.days) * 0.6,
                why = (kind == "PVP" and L["battlegrounds"] or L["raids"]) .. FT.C("dim", "  ·  ") .. why, mats = mats, matsTip = matsTip, matsHow = how,
                tip = string.format(L["Demand is coming (%s) and it's at or under its usual price: buy before it climbs."], why) })
        end
    end
    -- 7. (Update 78) your Level it up route (the one last opened in Craft): what it still needs, at its most to pay
    local craft = FT.Tabs and FT.Tabs.craft
    local plan = craft and craft.routePlan
    if plan and FT.Level and FT.Level.Shopping then
        local prof = craft.routeProf
        for _, m in ipairs(FT.Level.Shopping(plan)) do
            local price = FT.Price(m.id)
            if m.max and m.qty > 0 then
                Add({ id = m.id, kind = "ROUTE", qty = m.qty, max = m.max, price = price,
                    -- after the brain's and your holdings' buys: the route is a list you'd buy anyway
                    gain = (m.max - (price or m.max)) * m.qty * 0.3 + 1,
                    why = (prof and string.format(L["your %s route"], L[prof] or prof) or L["your leveling route"])
                        .. FT.C("dim", "  ·  ") .. string.format(L["needs %s more"], FT.Num(m.qty)),
                    tip = L["Your Level it up route (the one last opened in Craft) still needs these: each up to its most to pay."] })
            end
        end
    end
    -- 8. (Update 78) the raid night kit you looked at last (Raids): one night of it, what you don't hold yet
    local radar = FT.Tabs and FT.Tabs.radar
    if radar and radar.kitRole and FT.Futures and FT.Futures.Kit then
        for _, k in ipairs((FT.Futures.Kit(radar.kitRole, radar.kitRaid))) do
            local want = (k.uses or 1) - Has(k.id)
            if k.price and want > 0 and not k.craft then
                Add({ id = k.id, kind = "KIT", qty = want, max = math.floor(k.price * 1.1), price = k.price,
                    gain = k.price * want * 0.05 + 1,
                    why = string.format(L["your raid night kit (%s)"], L[(radar.kitRole:gsub("^%l", string.upper))]) .. FT.C("dim", "  ·  ")
                        .. string.format(L["%d a night"], k.uses or 1),
                    tip = L["The raid night kit you looked at last (Raids): one night of it, up to a tenth over today's price."] })
            end
        end
    end
    -- 10. (Update 80) crates filling again: each crate's cheapest fill with room to rise, five crates' worth
    if FT.Crates and FT.Crates.SignalOn() then
        for _, c in ipairs(FT.Crates.Rows()) do
            local f = c.cheapest
            if c.signal and c.gap and c.gap >= 0.3 and f and f.unit then
                Add({ id = f.id, kind = "CRATE", qty = f.qty * 5, max = math.floor(math.min(f.unit * 1.1, c.cap * 0.9)), price = f.unit,
                    gain = (c.cap - f.unit) * f.qty,
                    why = string.format(L["%s's cheapest fill (empty crates up this week)"], L[c.name]),
                    tip = L["Crates are filling again, and fillers buy each crate's cheapest bundle: it can climb until the next bundle is cheaper."] })
            end
        end
    end
    -- 11. (Update 80) before the raids open: the raid crafts' materials, cheap against their own past, a week of what
    -- sells (the demand starts the day the raids open; Raid & PvP > Gear > Raid crafts)
    local tierPhase, tierDays
    if FT.Futures and FT.Futures.TierPhase then tierPhase, tierDays = FT.Futures.TierPhase() end
    if tierPhase == "stock" and tierDays then
        for _, m in ipairs(FT.Futures.TierMats(6)) do
            local usual = Usual(m.id)
            local price = m.market.price
            local rate = FT.Sales.Rate(m.id)
            if m.move == "STOCK" and usual and price and price <= usual and rate and (rate.perDay or 0) >= 1 then
                local want = Sellable(rate.perDay, 7) - Has(m.id)
                Add({ id = m.id, kind = "TIER", qty = want, max = math.floor(usual * 1.05), price = price,
                    gain = (usual * 1.2 * cut - price) * math.max(want, 0) * 0.4 + 1,
                    why = string.format(L["%d raid crafts take it"], m.n) .. FT.C("dim", "  ·  ")
                        .. string.format(L["raids in %d days"], math.ceil(tierDays)),
                    tip = L["Every raid craft needs Malleable Essence, which only the raids give: from the day they open, crafters buy these. At or under its usual price now."] })
            end
        end
    end
    -- 12. (Update 82) waiting on a recipe nobody has found (Extra\Logic14.lua): a small bet at its floor, up to a few
    -- days of the demand to come once the recipe turns up
    if FT.Bets then
        for _, x in ipairs(FT.Bets.Buys(4)) do
            local b = x.bet
            Add({ id = x.id, kind = "BET", qty = x.want, max = b.act, price = b.price,
                gain = (b.act * 1.3 * cut - b.price) * x.want * 0.3 + 1,
                why = string.format(L["for %s: nobody has its recipe yet"], b.name) .. FT.C("dim", "  ·  ")
                    .. (b.repeats and L["a consumable: it keeps selling"] or L["a one-time rush"]),
                tip = L["A recipe nobody has found yet takes this. It fell with no one able to make it; the day a source turns up, crafters want it. Bought small, at its floor, a few days of the demand to come."] })
        end
    end
    -- 9. (Update 80) what your Production is missing (Craft > Production): you've said you'll make it
    if FT.Queue and FT.Queue.Size() > 0 then
        local _, mats = FT.Queue.Plan()
        for _, m in ipairs(mats) do
            if m.buy > 0 and m.source == "ah" and m.unit then
                local price = FT.Price(m.id)
                Add({ id = m.id, kind = "MAKE", qty = m.buy, max = math.floor(m.unit * 1.1), price = price,
                    gain = (m.cost or m.unit * m.buy) + 1e6,
                    why = string.format(L["Mass craft needs %s more"], FT.Num(m.buy)),
                    tip = L["Make gold > Mass craft is short of this: up to a tenth over today's price."] })
            end
        end
    end
    table.sort(out, function(a, b) return a.gain > b.gain end)
    -- (Update 85) a shopping list shows whole, however long
    local keep = max or BUY_NEXT
    if not max then for _, x in ipairs(out) do if x.kind == "SHOP" then keep = keep + 1 end end end
    for i = #out, keep + 1, -1 do out[i] = nil end
    if not max then
        P.cache = P.cache or {}
        P.cache.next = out
    end
    return out
end

---------------------------------------------------------------------------
-- (Update 78) Buy: the list with what the last search found under each one's most to pay
---------------------------------------------------------------------------
local FRESH = 300 -- a live search this recent tells what's listed
P.seenBuy, P.seenN = {}, 0 -- (Update 79.1) the buy rows shown this visit: id -> { seq, row }
local function Fresh(id)
    local book = FT.Hist and FT.Hist.Book(id)
    return book and book.source == "live" and book.t and time() - book.t < FRESH and book or nil
end

-- (Update 79) how much of what Wolf would buy: 25/50/75/100% (Settings: 50% unless changed), or an exact number
-- you typed for the row Next is on (that one buy only)
P.custom = nil -- { id, qty }
function P.Size() return tonumber(FT.S.buySize) or 50 end
function P.SizedQty(id, qty)
    if P.custom and P.custom.id == id then return P.custom.qty end
    return math.max(1, math.floor(qty * P.Size() / 100 + 0.5))
end

-- one Buy row from a pick: what's listed under its most now, the size you picked
local function Shape(x, sized)
    local y = {}
    for k, v in pairs(x) do y[k] = v end
    y.buyQty = x.qty
    if Fresh(x.id) then
        local n = FT.AHVisit.Under(x.id, math.floor(x.max) + 1)
        if n == 0 then y.none = true else y.buyQty = math.min(x.qty, n) end
        local book = Fresh(x.id)
        local real, bait = FT.Scanner.RealLevel(book.levels, FT.Owned and FT.Owned.MineOf and FT.Owned.MineOf(x.id), (Usual(x.id)))
        if bait and n > 0 and real and real > x.max then y.thin = { qty = n, real = real } end
    end
    y.fullQty = y.buyQty
    if sized then y.buyQty = P.SizedQty(x.id, y.buyQty) end
    if P.done.buy[x.id] then y.none, y.bought = true, true end
    local book = Fresh(x.id)
    local low = book and book.levels and book.levels[1] and book.levels[1][1]
    if low and not y.none and low <= x.max * 0.85 then y.hot, y.low = true, low end
    return y
end
P.Shape = Shape

-- (Update 128, Jay: "put in item, and then hit snipe and it pulls up the listings and does fast refreshes to find a
-- very low price") Snipe's rows: the item's listings, cheapest first, read again and again. One at or under your price
-- is a buy: Next (Buy) takes every one at or under it, at the cheapest first
function P.SnipeRows()
    local SN = FT.Snipe
    if not SN then return {} end
    -- (Update 129) an area: one row an item - what's checked and at Wolf's price (a hit) first, then dips being
    -- looked at; the deepest under its normal price first
    if SN.area then
        local out = {}
        for hid, h in pairs(SN.hits) do
            local usual = SN.usual and SN.usual[hid]
            out[#out + 1] = { id = hid, max = h.max, kind = "SNIPE", price = h.price, qty = h.qty, hit = true, area = true,
                buyQty = h.qty, usual = usual, cut = usual and (1 - h.price / usual) or 0 }
        end
        for did, d in pairs(SN.dips) do
            if not SN.hits[did] then
                local usual = SN.usual and SN.usual[did]
                out[#out + 1] = { id = did, max = SN.areaMax[did] or 0, kind = "SNIPE", price = d.low, qty = 0, hit = false,
                    area = true, checking = true, none = true, usual = usual, cut = usual and (1 - d.low / usual) or 0 }
            end
        end
        table.sort(out, function(a, b)
            if a.hit ~= b.hit then return a.hit end
            if a.cut ~= b.cut then return a.cut > b.cut end
            return a.id < b.id
        end)
        for i = 41, #out do out[i] = nil end
        return out
    end
    local id, x = SN.Target()
    if not id then return {} end
    local out, under = {}, 0
    for _, r in ipairs(SN.rows[id] or {}) do if r.p <= x.max then under = under + r.q end end
    for i, r in ipairs(SN.rows[id] or {}) do
        local hit = r.p <= x.max
        out[#out + 1] = { id = id, max = x.max, kind = "SNIPE", price = r.p, qty = r.q, hit = hit, n = i,
            buyQty = (hit and i == 1) and under or r.q, none = not (hit and i == 1) }
        if #out >= 40 then break end
    end
    return out
end

---------------------------------------------------------------------------
-- (Update 78) Sell: your bags, each with the brain's call for someone who has it
---------------------------------------------------------------------------
local Container = C_Container

-- what's in your bags the auction house could take: id -> { qty, bag, slot }
local function Bags()
    local out = {}
    if not (Container and Container.GetContainerNumSlots) then return out end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, Container.GetContainerNumSlots(bag) or 0 do
            local info = Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID and not info.isBound then
                local o = out[info.itemID]
                if not o then
                    o = { qty = 0, bag = bag, slot = slot }
                    out[info.itemID] = o
                end
                o.qty = o.qty + (info.stackCount or 1)
            end
        end
    end
    return out
end
P.Bags = Bags

-- the least it's posted at, and why: what you paid (after the cut), what it costs to make, the vendor's price
local function Floor(id)
    local keep = 1 - FT.Cut()
    local floor, why = 0, nil
    local paid = FT.PaidEach(id) -- (Update 98: a mostly farmed stack has no price paid)
    if paid and paid / keep > floor then
        floor, why = paid / keep, string.format(L["what you paid, %s"], FT.Money(math.floor(paid), "short"))
    end
    local ec = FT.Brain and FT.Brain.Econ(id)
    if ec and ec.cost and ec.cost > floor then
        floor, why = ec.cost, string.format(L["what it costs to make, %s"], FT.Money(math.floor(ec.cost), "short"))
    end
    local vendor = FT.SellPriceKnown(id)
    if vendor and vendor > 0 and vendor / keep > floor then
        floor, why = vendor / keep, string.format(L["the vendor pays %s"], FT.Money(vendor, "short"))
    end
    return math.ceil(floor), why
end

-- the price to post at: the lowest listing (matched: the newest at a price sells first), or a copper under it.
-- (Update 85.6) Not a bait price: a few cheap ones under a cliff are skipped, and the row says so (bait).
local function PostPrice(id)
    local low = FT.Price(id)
    local book = Fresh(id)
    local bait
    if book and book.levels and book.levels[1] then
        low = book.levels[1][1]
        if not (FT.Buy and FT.Buy.IsCommodity(id) == false) then
            local real, b = FT.Scanner.RealLevel(book.levels, FT.Owned and FT.Owned.MineOf and FT.Owned.MineOf(id), (Usual(id)))
            if b then low, bait = real, b end
        end
    end
    if not low then return nil end
    if FT.S.undercut then low = math.max(1, low - 1) end
    return low, bait
end
P.PostPrice = PostPrice

-- (Update 85.6, Goldwright's time-to-sell) how long `qty` at `unit` takes to sell: what's listed under it sells
-- first (on Forever the newest at a price sells first: yours goes ahead of the rest at your price), then yours, at
-- the pace it sells. days (nil: no pace known), and the words
local function SellsIn(id, unit, qty)
    if not unit then return nil end
    local r = FT.Sales.Rate(id)
    local perDay = r and r.perDay or 0
    if perDay <= 0 then return nil, L["no sales seen lately"] end
    local ahead = 0
    local book = FT.Hist.Book(id)
    for _, lv in ipairs(book and book.levels or {}) do
        if lv[1] < unit then ahead = ahead + (lv[2] or 0) end
    end
    local days = (ahead + (qty or 1)) / perDay
    local words
    if days < 0.5 then words = L["sells in hours"]
    elseif days < 1.5 then words = L["sells in about a day"]
    elseif days < 6.5 then words = string.format(L["sells in about %d days"], math.floor(days + 0.5))
    elseif days < 13 then words = L["sells in about a week"]
    else words = L["slow: 2 weeks or more to sell"] end
    return days, words
end
P.SellsIn = SellsIn

-- "SELL" or "HOLD", and why (the brain's call for someone who has it; a raid run-up; under its floor)
local function SellCall(id, unit, floor, floorWhy)
    if not unit then return "HOLD", L["no price yet: it gets one at the next scan"] end
    if floor > 0 and unit < floor then
        return "HOLD", string.format(L["the lowest (%s) is under its floor: %s"], FT.Money(unit, "short"), floorWhy or "")
    end
    local raid = FT.Futures and FT.Futures.DemandAhead and FT.Futures.DemandAhead(id)
    local st = FT.An.Stats(id)
    local b = FT.Brain and FT.S.brain ~= false and st and st.price and FT.Brain.Call(id, st)
    if b then
        if b.verdict == "SELL" or b.verdict == "SKIP" then return "SELL", b.plain or b.say end
        -- (85.5, Jay) worth building a position in: don't sell it - stock more (the line says under what)
        if b.verdict == "STOCK" then return "STOCK", (b.have or "") .. "  ·  " .. (b.plain or ""), b.why end
        if raid and raid.days and raid.days > 7 then
            return "HOLD", string.format(L["the raids open in %d days: sell into the run-up"], raid.days)
        end
        return "HOLD", (b.have or L["Keep"]) .. "  ·  " .. (b.plain or ""), b.why
    end
    if raid and raid.days and raid.days > 7 then
        return "HOLD", string.format(L["the raids open in %d days: sell into the run-up"], raid.days)
    end
    return "SELL", L["nothing says hold"]
end

function P.SellRows()
    local out = {}
    local repost = FT.Owned and FT.Owned.repost or {}
    for id, b in pairs(Bags()) do
        if not (FT.Tradeable and not FT.Tradeable(id)) then -- (Update 84) not for the auction house: left out
        local unit, bait = PostPrice(id)
        local floor, floorWhy = Floor(id)
        local call, why, whyLines = SellCall(id, unit, floor, floorWhy)
        local back = repost[id]
        if back and call == "SELL" then why = L["taken off to post again"] end
        -- (Update 79) bought through Wolf and now worth selling: what you paid, a tenth over it after the cut
        local paid = FT.PaidEach(id)
        local ready = call == "SELL" and paid and unit and unit * (1 - FT.Cut()) >= paid * 1.1 or false
        if ready then why = string.format(L["ready: up %s on what you paid"], FT.Pct(unit * (1 - FT.Cut()) / paid - 1)) end
        -- (Update 81) a pile: today's slice of its sell-down plan, not the whole stack
        local qty = b.qty
        local held = FT.Port and FT.Port.Count(id) or b.qty
        local pile = call == "SELL" and FT.SellDown and FT.SellDown.Pile(id, held)
        if pile then
            local plan = FT.SellDown.Plan(id, held)
            local raw = 0
            for _, t in ipairs(plan and plan.today or {}) do if t.kind == "raw" then raw = raw + t.qty end end
            if plan and raw == 0 then
                call, why = "HOLD", plan.under and L["sell-down: under its usual price today"] or L["sell-down: its crafts pay more today"]
            elseif plan then
                qty = math.min(b.qty, raw)
                why = string.format(L["today's slice of your sell-down: %s of %s"], FT.Num(qty), FT.Num(held))
            end
        end
        -- (Update 85.6) how long it takes to sell at that price, and the bait price skipped
        local days, sellsIn = SellsIn(id, unit, qty)
        out[#out + 1] = { id = id, qty = qty, bag = b.bag, slot = b.slot, unit = unit, floor = floor, floorWhy = floorWhy,
            call = call, why = why, whyLines = whyLines, back = back and true or false, ready = ready,
            value = (unit or 0) * b.qty, bait = bait, days = days, sellsIn = sellsIn }
        end
    end
    table.sort(out, function(a, b)
        if (a.call == "SELL") ~= (b.call == "SELL") then return a.call == "SELL" end
        if a.ready ~= b.ready then return a.ready end
        if a.back ~= b.back then return a.back end
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    return out
end

-- (Update 79) the listing's length, as the bar says it
local function PerDay(id)
    local r = FT.Sales.Rate(id)
    return r and r.perDay or 0
end
P.PerDay = PerDay
function P.HoursText(id)
    local rate = PerDay(id)
    return rate >= 20 and L["12 hours: it sells fast"] or rate >= 3 and L["24 hours"] or L["48 hours: it sells slowly"]
end

-- the posting, as Sources/Sell.lua takes it
local function SellSpec(x)
    local S = FT.Sell
    local loc = S.Location(x.bag, x.slot)
    if not loc then return nil end
    local kind = S.Kind(loc)
    if not kind then return nil end
    -- (Update 79) how long it's listed, by how fast it sells: 12 hours for a fast seller, 48 for a slow one
    local rate = PerDay(x.id)
    local duration = rate >= 20 and 1 or rate >= 3 and 2 or 3
    local qty = kind == "commodity" and x.qty or 1
    local link = Container and Container.GetContainerItemLink and Container.GetContainerItemLink(x.bag, x.slot)
    local guid = C_Item and C_Item.GetItemGUID and C_Item.GetItemGUID(loc)
    return { kind = kind, itemID = x.id, loc = loc, guid = guid, qty = qty, unit = x.unit, duration = duration,
        deposit = S.Deposit(kind, x.id, loc, duration, qty), link = link, warnings = {} }
end

---------------------------------------------------------------------------
-- (Update 78) Your auctions: matched or beaten, and what taking one off costs
---------------------------------------------------------------------------
local function CancelCost(a)
    local AH = C_AuctionHouse
    if not (AH and AH.GetCancelCost and a.auctionID) then return nil end
    local ok, c = pcall(AH.GetCancelCost, a.auctionID)
    return ok and type(c) == "number" and c or nil
end

local function RepostDeposit(a)
    local AH = C_AuctionHouse
    if not (AH and AH.CalculateCommodityDeposit and a.itemID) then return 0 end
    local ok, d = pcall(AH.CalculateCommodityDeposit, a.itemID, 2, a.qty or 1)
    return ok and type(d) == "number" and d or 0
end

function P.MineRows()
    local O = FT.Owned
    local out = {}
    for _, a in ipairs((O.List()) or {}) do
        local x = { a = a, id = a.itemID, qty = a.qty }
        if a.sold then
            x.state, x.order = "SOLD", 4
        else
            local low, c = O.Undercut(a)
            local adv = O.Advice(a)
            x.adv, x.low = adv, low
            -- (Update 85.6) a bait price under yours: not counted as beating it, and the row says so
            local comp = c or O.Competition(a)
            if comp and comp.bait and a.unit and comp.bait.low < math.ceil(a.unit) then x.bait = comp.bait end
            x.act = adv and (adv.kind == "repost" or (adv.kind == "check" and c and c.sure)) or false
            x.cost = CancelCost(a)
            -- (Update 79) only when it pays: taking it off and posting again costs the fee and a new deposit; when
            -- that's more than a twentieth of what it sells for, it waits to come back by mail instead
            if x.act and adv.target then
                local fee = (x.cost or 0) + RepostDeposit(a)
                local worth = adv.target * (a.qty or 1) * (1 - FT.Cut())
                if fee > worth * 0.05 then
                    x.act, x.eats = false, true
                end
            end
            x.state = x.act and "TAKE OFF" or low and "BEATEN" or "OK"
            x.order = x.act and 1 or low and 2 or 3
        end
        out[#out + 1] = x
    end
    table.sort(out, function(p, q)
        if p.order ~= q.order then return p.order < q.order end
        return (p.a.auctionID or 0) < (q.a.auctionID or 0)
    end)
    return out
end

---------------------------------------------------------------------------
-- Next: one action per press, on the row marked
---------------------------------------------------------------------------
P.rows = { buy = {}, sell = {}, mine = {} }
P.skip = { buy = {}, sell = {}, mine = {} }
P.done = { buy = {}, sell = {}, mine = {} }
P.pick = {}
local ask      -- { spec, ready } the server's question, waiting for Next
local inPress  -- a question asked inside the press itself is answered by it (the press was the yes)

local function Key(view, x)
    return view == "mine" and x.a.auctionID or x.id
end
local function Actionable(view, x)
    if view == "buy" then return not x.none end
    if view == "sell" then return x.call == "SELL" and x.unit ~= nil end
    return x.act and true or false
end

-- (Update 79) Wolf's price check is running
local function Scanning() return FT.Scanner and FT.Scanner.mode == "full" end

local function Busy()
    return (FT.Buy and FT.Buy.Busy()) or (FT.Sell and FT.Sell.Busy()) or (FT.Owned and FT.Owned.Busy())
end

-- the row Next acts on: the one you clicked, else the first not skipped
function P.Current(view)
    view = view or P.view
    local rows = P.rows[view] or {}
    local pick = P.pick[view]
    if pick then
        for _, x in ipairs(rows) do if Key(view, x) == pick and Actionable(view, x) then return x end end
    end
    for _, x in ipairs(rows) do
        if Actionable(view, x) and not P.skip[view][Key(view, x)] then return x end
    end
    return nil
end

-- the engines' question, here instead of a window: inside the press it's answered at once
local function Ask(spec)
    if inPress then
        inPress = false
        spec.onOK()
        return
    end
    ask = { spec = spec, ready = GetTime() + (spec.okDelay or 0) }
    if P.DrawBar then P.DrawBar() end
end
local function Close(owner)
    if ask and ask.spec.owner == owner then
        ask = nil
        if P.DrawBar then P.DrawBar() end
    end
end
P.inline = { ask = Ask, close = Close }

-- while a purchase, posting or cancel waits for the server: the bar says so, and comes back after
local ticker
local function Watch()
    if ticker then return end
    ticker = FT.Ticker(0.5, function()
        if not Busy() and not ask and not Scanning() then
            ticker:Cancel()
            ticker = nil
        end
        if P.DrawBar then P.DrawBar() end
    end)
end

-- (Update 78) the most a visit spends: a share of the gold you came with (Settings: 25% unless changed). With it,
-- and never paying over a row's most, pressing Next over and over can't put you in a hole.
function P.Budget()
    local v = FT.AHVisit.Current()
    local gold0 = v and v.gold0 or GetMoney()
    local share = (tonumber(FT.S.ahBudget) or 25) / 100
    local spent = v and FT.AHVisit.Sum(v).spent or 0
    -- (Update 109) and never under your gold floor
    local left = math.min(math.floor(gold0 * share - spent), FT.Spendable())
    return math.max(0, left), math.floor(gold0 * share)
end

-- the purchase waiting for its yes is over the row's most or the budget left: Next won't buy it
local function TooDear(p)
    if type(p) ~= "table" or not p.itemID then return nil end
    local cur = P.Current("buy")
    local unit = p.unit or (p.kind == "item" and p.price)
    if cur and cur.id == p.itemID and cur.max and unit and unit > cur.max * 1.02 then
        return string.format(L["Over its most to pay (%s each): not bought."], FT.Money(math.floor(cur.max), "short"))
    end
    local left = P.Budget()
    local total = p.total or p.price
    if total and total > left then
        return string.format(L["Over this visit's budget (%s left): not bought."], FT.Money(left, "short"))
    end
    return nil
end

function P.Press()
    if ask then
        if GetTime() < ask.ready then return end
        local spec = ask.spec
        ask = nil
        -- too dear: the press lets it go instead
        if P.view == "buy" and TooDear(spec.owner) then
            if spec.onCancel then spec.onCancel() end
            local cur = P.Current(P.view)
            if cur then P.skip[P.view][Key(P.view, cur)] = true end
            P.Refresh()
            return
        end
        -- the engine's own call is the first thing it does
        spec.onOK()
        P.DrawBar()
        Watch()
        return
    end
    if Busy() then return end
    local view = P.view
    -- (Update 79) no buy on old prices while fresh ones are coming
    if view == "buy" and Scanning() then return end
    local x = P.Current(view)
    if not x then
        -- (Update 129) Snipe with nothing to buy: the press sends the next search now
        if view == "buy" and FT.Snipe and FT.Snipe.PressSearch() then P.DrawBar() end
        return
    end
    local job = view
    inPress = true
    if job == "buy" then
        -- no more than the budget left buys, at the row's most
        local left = P.Budget()
        local n = math.min(x.buyQty or x.qty, math.floor(left / math.max(x.max, 1)))
        if n < 1 then
            inPress = false
            FT.Tell(string.format(L["This visit's budget is spent (%s of your gold). Settings > Basics to change it."], (tonumber(FT.S.ahBudget) or 25) .. "%"))
            P.DrawBar()
            return
        end
        FT.Buy.Start(x.id, n, x.price, P.inline)
    elseif job == "sell" then
        local spec = SellSpec(x)
        if spec then
            spec.ask, spec.close = Ask, Close
            FT.Sell.Post(spec)
        else
            FT.Tell(L["The auction house won't take that one: skipped."])
            P.skip[view][Key(view, x)] = true
        end
    else
        FT.Owned.Cancel(x.a, P.inline)
    end
    inPress = false
    P.pick[view] = nil
    P.DrawBar()
    Watch()
end

function P.Skip()
    if ask then
        local spec = ask.spec
        ask = nil
        if spec.onCancel then spec.onCancel() end
        P.DrawBar()
        return
    end
    local view = P.view
    -- (Update 79.1) "Not now" while Wolf checks prices: stop the check, buy on the prices it has
    if view == "buy" and Scanning() then
        FT.Scanner.Stop("yield", true)
        P.Refresh()
        return
    end
    local x = P.Current(view)
    if x then P.skip[view][Key(view, x)] = true end
    P.pick[view] = nil
    P.custom = nil
    P.Refresh()
end

-- the bar's words for a row
local NEXT_LABEL = { buy = "Buy", sell = "Post", mine = "Take off" }
local function RowWords(view, x)
    if view == "buy" then
        -- (Update 79) what it comes to at today's price, and the gold you'd have after
        local n = x.buyQty or x.qty
        local cost = math.floor(n * math.min(x.price or x.max, x.max))
        return string.format(L["Buy %s x %s, about %s"], FT.Num(n), FT.ItemText(x.id, 30), FT.Money(cost, "short")),
            string.format(L["up to %s each"], FT.Money(math.floor(x.max), "short")) .. FT.C("dim", "  ·  ")
                .. string.format(L["you'd have %s left"], FT.Money(math.max(0, GetMoney() - cost), "short"))
    elseif view == "sell" then
        local kind = FT.Buy.IsCommodity(x.id)
        local n = kind == false and 1 or x.qty
        local keep = math.floor(x.unit * n * (1 - FT.Cut()))
        return string.format(L["Post %s x %s at %s each"], FT.Num(n), FT.ItemText(x.id, 30), FT.Money(x.unit, "short")),
            string.format(L["you get %s when it sells"], FT.Money(keep, "short")) .. FT.C("dim", "  ·  ") .. (FT.S.undercut and L["a copper under the lowest"] or L["matching the lowest"])
                .. FT.C("dim", "  ·  " .. P.HoursText(x.id))
    end
    local a = x.a
    return string.format(L["Take off %s x %s"], FT.Num(a.qty or 1), a.link or FT.ItemText(a.itemID, 30)),
        (x.cost and string.format(L["costs %s"], FT.Money(x.cost, "short")) .. FT.C("dim", "  ·  ") or "")
            .. (x.adv and x.adv.target and string.format(L["then post again at %s"], FT.Money(x.adv.target, "short")) or "")
end

-- (Update 123) the Scan button lives on the game's auction house window (UI/Extras.lua: the Scan bar); the panel
-- shows how fresh the prices are and, while a scan runs, how far along -> fraction (nil: none running), words
function P.ScanState()
    local S = FT.Scanner
    if not (S and S.mode == "full") then return nil end
    local f, txt = S.Progress()
    return f or 0, string.format(L["Scanning the auction house: %d%%"], math.floor((f or 0) * 100))
        .. (txt and FT.C("dim", "  ·  " .. txt) or "")
end
-- while a scan runs: the panel's line drawn twice a second, until it's done
local scanTicker
function P.WatchScan()
    if scanTicker then return end
    scanTicker = FT.Ticker(0.5, function()
        if panel and panel:IsShown() then UI.FitBits(panel.bar.hint, P.PriceAge()) end
        if not P.ScanState() then
            scanTicker:Cancel()
            scanTicker = nil
            if panel and panel:IsShown() then P.Refresh() end
        end
    end)
end


-- (Update 79) how fresh the prices are, over the bar; while Wolf scans: how far along
function P.PriceAge()
    local S = FT.Scanner
    if not S then return "" end
    local _, scanWords = P.ScanState()
    if scanWords then return FT.C("accent", "") .. scanWords end
    if Scanning() then
        local f = S.Progress()
        return FT.C("accent", string.format(L["Checking prices... %d%%"], math.floor((f or 0) * 100)))
    end
    local age = S.PriceAge()
    if age == math.huge then return FT.C("orange", L["No prices yet"]) end
    local text = string.format(L["Prices from %s"], FT.Ago(time() - age))
    return age > S.FRESH_FOR and FT.C("orange", text) or FT.C("dim", text)
end

local EMPTY_ICON = "Interface\\PaperDoll\\UI-Backpack-EmptySlot" -- (Update 79) nothing to do: an empty bag slot

function P.DrawBar()
    if not panel then return end
    local bar = panel.bar
    local view = P.view or "buy"
    -- (Update 128: Snipe buys what's at your price; no size to pick)
    bar.size:Hide()
    bar.custom:Hide()
    if panel.snipeAdd and P.snipeMode == "area" then
        -- (Update 129) the area being watched: how many items, how often, and what a press does when searches need one
        local SN, add = FT.Snipe, panel.snipeAdd
        local on = SN.Running() and SN.area ~= nil
        add.go:SetLabel(on and L["Stop"] or L["Snipe"])
        add.icon:Hide()
        local a = SN.area and SN.AreaOf(SN.area)
        local pace = on and SN.Pace()
        local bits = a and (a[2] .. FT.C("dim", "  ·  " .. string.format(L["%s items"], FT.Num(SN.AreaCount()))
            .. "  ·  " .. (on and (pace and string.format(L["%.1f searches a second"], pace) or L["reading..."]) or L["stopped"])
            .. (on and (SN.sweeps or 0) > 0 and ("  ·  " .. string.format(L["swept %s times"], FT.Num(SN.sweeps))) or ""))) or ""
        if on and SN.needsPress then bits = FT.C("accent", L["The server wants a press for each search: press Buy, or turn the mouse wheel over it."]) end
        UI.FitBits(add.status, bits)
    elseif panel.snipeAdd then
        local SN, add = FT.Snipe, panel.snipeAdd
        local on = SN and SN.Running()
        local id, x = SN.Target()
        add.go:SetLabel(on and L["Stop"] or L["Snipe"])
        add.icon:SetShown(id ~= nil)
        if id then add.icon:SetItem(id) end
        local seen = id and SN.seen[id]
        local pace = on and SN.Pace()
        UI.FitBits(add.status, id and (FT.ItemText(id, 30) .. FT.C("dim", "  ·  " .. string.format(L["at or under %s"], FT.Money(x.max, "short"))
            .. (on and ("  ·  " .. (pace and string.format(L["read %.1f times a second"], pace) or L["reading..."])) or ("  ·  " .. L["stopped"]))
            .. (seen and ("  ·  " .. string.format(L["%s listings"], FT.Num(seen.n))) or ""))) or "")
        if on and SN.needsPress then
            UI.FitBits(add.status, FT.C("accent", L["The server wants a press for each search: press Buy, or turn the mouse wheel over it."]))
        end
    end
    bar.size:SetValue(P.custom and "custom" or P.Size())
    -- (Update 128) the Snipe view reads its own item live: the house's price age means nothing there
    UI.FitBits(bar.hint, view ~= "buy" and P.PriceAge and P.PriceAge() or "")
    if ask then
        local lines = {}
        for l in tostring(ask.spec.text or ""):gmatch("[^\n]+") do lines[#lines + 1] = l end
        local first = table.remove(lines, 1) or ""
        local detail = table.concat(lines, "  ")
        -- over the row's most or the budget: Next lets it go
        local p = ask.spec.owner
        local dear = view == "buy" and TooDear(p)
        if dear then detail = FT.C("down", dear) end
        bar.icon:SetItem(type(p) == "table" and p.itemID or nil)
        UI.FitBits(bar.title, first)
        UI.FitBits(bar.detail, detail)
        bar.next:SetLabel(dear and L["Let it go"] or ask.spec.ok or L["Next"])
        bar.next:SetUsable(GetTime() >= ask.ready)
        if GetTime() < ask.ready then C_Timer.After(ask.ready - GetTime() + 0.05, P.DrawBar) end
        bar.skip:SetLabel(L["Stop"])
        bar.skip:SetUsable(true)
        bar.skip:Show()
        return
    end
    bar.skip:SetLabel(L["Skip"])
    -- (Update 128) Snipe: just Buy; Skip only shows to stop a purchase in flight (above)
    bar.skip:SetShown(view ~= "buy")
    if Busy() then
        UI.FitBits(bar.title, L["Waiting for the auction house..."])
        UI.FitBits(bar.detail, "")
        bar.next:SetUsable(false)
        bar.skip:SetUsable(false)
        return
    end
    local x = P.Current(view)
    if not x then
        bar.icon:SetIcon(EMPTY_ICON)
        UI.FitBits(bar.title, ({ buy = (FT.Snipe and FT.Snipe.Running()) and L["Sniping: nothing at your price yet."]
                or (P.snipeMode == "area" and L["Pick an area, then Snipe: Wolf watches all of it for dips."])
                or L["Type an item, set the most you'll pay, then Snipe."], sell = L["Nothing to post right now."],
            mine = L["Nothing to take off: your auctions are fine."] })[view])
        UI.FitBits(bar.detail, FT.ahOpen and "" or L["Talk to an auctioneer: Next works at the auction house."])
        bar.next:SetLabel(L[NEXT_LABEL[view]])
        -- (Update 129) while sniping, Buy with nothing to buy searches now (the server may want a press for each)
        local sniping = view == "buy" and FT.Snipe and FT.Snipe.Running()
        bar.next:SetUsable(sniping and FT.ahOpen and true or false)
        if sniping then UI.FitBits(bar.detail, L["Press Buy (or turn the mouse wheel over it) to search again now."]) end
        bar.skip:SetUsable(false)
        return
    end
    local title, detail = RowWords(view, x)
    local job = view
    if job == "buy" then
        -- (Update 78.1) what kind of listing it is, known before the press
        FT.Buy.IsCommodity(x.id)
        local left = P.Budget()
        detail = (detail or "") .. FT.C("dim", "  ·  " .. string.format(L["budget left %s"], FT.Money(left, "short")))
    end
    bar.icon:SetItem(x.id)
    UI.FitBits(bar.title, title)
    UI.FitBits(bar.detail, detail or "")
    bar.next:SetLabel(L[NEXT_LABEL[job]])
    bar.next:SetUsable(FT.ahOpen and true or false)
    bar.skip:SetUsable(true)
end

---------------------------------------------------------------------------
-- The panel
---------------------------------------------------------------------------
local STATE_COLOR = { ["TAKE OFF"] = "down", BEATEN = "accent", OK = "up", SOLD = "muted" }

local function Build(parent)
    local f = CreateFrame("Frame", "WolfOfBootyBaySnipe", parent)
    UI.ResolveFont()
    -- over the auction house's own page: dark and solid (the classic look: with the tooltip's gold edge)
    if UI.Classic() then UI.Skin(f, "popup", "bg0", 0.97) else UI.Fill(f, "bg0", 0.97) end
    f.head = UI.Text(f, 15, "accent")
    f.head:SetPoint("TOPLEFT", 12, -10)
    f.head:SetText(L["Wolf"])
    f.seg = UI.Segmented(f, VIEWS, function(v) P.SetView(v) end, 22)
    f.seg:SetPoint("LEFT", f.head, "RIGHT", 14, 0)
    -- (Update 128, Jay: "keep the snipe tab super simple, it's just designed for snipes") one view: no Sell or Your
    -- auctions choice here (Holdings sells), and the head says what it is
    f.seg:Hide()
    f.head:SetText(L["Snipe"])
    -- (Update 129) one item you pick, or a whole area Wolf watches for dips
    f.mode = UI.Segmented(f, { { "one", L["One item"] }, { "area", L["An area"] } }, function(v) P.SnipeMode(v) end, 22)
    f.mode:SetPoint("LEFT", f.head, "RIGHT", 14, 0)
    -- (Update 79) how many of your buys are ready to sell, on the Sell choice
    local sellBtn = f.seg.buttons[2]
    f.badge = CreateFrame("Frame", nil, sellBtn)
    f.badge:SetSize(16, 14)
    f.badge:SetPoint("TOPRIGHT", 4, 5)
    f.badge.bg = UI.RoundTex(f.badge, "ARTWORK", "accent", 1)
    f.badge.bg:SetAllPoints()
    f.badge.text = UI.Text(f.badge, 9, "bg0", "CENTER")
    f.badge.text:SetPoint("CENTER", 0, 0)
    f.badge:Hide()
    f.sub = UI.Text(f, 11, "dim")
    f.sub:SetPoint("TOPLEFT", 12, -38)
    f.open = UI.Button(f, L["Open Wolf"], 10, 22, "default", function() FT.Show("market") end)
    f.open:FitText(20)
    f.open:SetPoint("TOPRIGHT", -10, -32)
    -- (Update 123) match the lowest or a copper under: Settings > Scanning, "Undercut by a copper"; Scan: on the game's
    -- auction house window
    f.sub:SetPoint("RIGHT", f.open, "LEFT", -12, 0)

    -- the Next bar: always in the same place, under the lists
    local bar = Box(f)
    f.bar = bar
    bar:SetPoint("BOTTOMLEFT", 10, 10)
    bar:SetPoint("BOTTOMRIGHT", -10, 10)
    bar:SetHeight(UI.RowH(48) + 26 + 4 * (FT.S and tonumber(FT.S.textSize) or 0))
    bar.icon = UI.Icon(bar, 28)
    bar.icon:SetPoint("BOTTOMLEFT", 10, 10 + 2 * (FT.S and tonumber(FT.S.textSize) or 0))
    bar.next = UI.Button(bar, L["Next"], 130, 30, "primary", function() P.Press() end)
    -- (Update 129, from AHSentinel) the mouse wheel over Buy presses it: each turn buys a hit, or sends the next search
    bar.next:EnableMouseWheel(true)
    bar.next:SetScript("OnMouseWheel", function() P.Press() end)
    bar.next:SetPoint("BOTTOMRIGHT", -10, 9)
    -- (Update 79) the size of each buy, right above Next
    bar.size = UI.Segmented(bar, { { label = L["Buy"] }, { 25, "25%" }, { 50, "50%" }, { 75, "75%" }, { 100, "100%" }, { "custom", L["Custom"] } },
        function(v)
            if v == "custom" then
                bar.custom:Show()
                bar.custom:SetFocus()
                return
            end
            FT.S.buySize = v
            P.custom = nil
            bar.custom:Hide()
            P.Refresh()
        end, 20)
    bar.size:SetPoint("TOPRIGHT", -10, -6)
    bar.custom = UI.Input(bar, 70, 20, L["how many"], nil, function(t)
        local n = tonumber(t)
        local cur = P.Current("buy")
        if n and n >= 1 and cur then P.custom = { id = cur.id, qty = math.floor(n) } else P.custom = nil end
        P.Refresh()
    end)
    bar.custom:SetPoint("RIGHT", bar.size, "LEFT", -6, 0)
    bar.custom:Hide()
    bar.skip = UI.Button(bar, L["Skip"], 70, 22, "default", function() P.Skip() end)
    bar.skip:SetPoint("RIGHT", bar.next, "LEFT", -8, 0)
    bar.skip:SetTip(L["Skip"], L["Leave this one for this visit and go to the next. While a price waits: stop the purchase or posting."])
    bar.title = UI.Text(bar, 12, "text")
    bar.title:SetPoint("TOPLEFT", bar.icon, "TOPRIGHT", 10, 1)
    bar.hint = UI.Text(bar, 10, "dim")
    bar.hint:SetPoint("TOPLEFT", 12, -10)
    bar.hint:SetPoint("RIGHT", bar.size, "LEFT", -84, 0)
    bar.title:SetPoint("RIGHT", bar.skip, "LEFT", -10, 0)
    bar.detail = UI.Text(bar, 10, "dim")
    bar.detail:SetPoint("TOPLEFT", bar.title, "BOTTOMLEFT", 0, -3)
    bar.detail:SetPoint("RIGHT", bar.skip, "LEFT", -10, 0)

    f.views, f.lists, f.upd, f.tips = {}, {}, {}, {}
    local function List(view, update, tip, empty, actView)
        local own = view
        view = actView or view
        local box = Box(f)
        f.views[own] = box
        f.upd[own], f.tips[own] = update, tip
        box:SetPoint("TOPLEFT", 10, -62)
        box:SetPoint("BOTTOMRIGHT", bar, "TOPRIGHT", 0, 8)
        box:Hide()
        local list = UI.List(box, {
            rowHeight = UI.RowH(56) + 2 * (FT.S and tonumber(FT.S.textSize) or 0), setup = RowSetup,
            update = function(row, x)
                row.icon:SetItem(x.id)
                row.mark:SetShown(x == P.cur)
                row:SetAlpha(Actionable(view, x) and 1 or 0.55)
                row.hot:Hide()
                update(row, x)
            end,
            rightClick = true,
            onClick = function(x, button, row)
                if button == "RightButton" then if FT.Link then FT.Link.Menu(x.id, row) else FT.OpenItem(x.id) end return end
                if UI.ItemClick(x.id) then return end
                -- this one next (its listings searched again: what's there now)
                if Actionable(view, x) then
                    P.pick[view] = Key(view, x)
                    if FT.ahOpen and view == "sell" then FT.Scanner.LiveNow(x.id) end
                    P.Refresh()
                end
            end,
            onEnter = function(row, x)
                UI.TipItem(row, x.id)
                GameTooltip:AddLine(" ")
                tip(x)
                GameTooltip:AddLine(L["Click: this one next || Right-click: its page"], 0.6, 0.64, 0.7)
                GameTooltip:Show()
            end,
        })
        list:SetPoint("TOPLEFT", 1, -4)
        list:SetPoint("BOTTOMRIGHT", -1, 4)
        list:SetEmptyText(empty)
        f.lists[own] = list
        return list
    end

    -- (Update 128, Jay: "keep the snipe tab super simple, it's just designed for snipes") a row: one listing, its price
    -- each and how many; at or under your price it's green and Buy takes it
    local snipeList = List("buy", function(row, x)
        if x.area then
            -- (Update 129) an area's row: the item, its cheapest, how far under normal
            row.name:SetText(FT.ItemText(x.id, 30) .. "  " .. FT.C(x.hit and "up" or "text", FT.Money(x.price, "short")))
            UI.FitBits(row.line, (x.usual and string.format(L["%d%% under normal (%s)"], math.floor(x.cut * 100 + 0.5), FT.Money(math.floor(x.usual), "short")) or "")
                .. FT.C("dim", "  ·  " .. string.format(L["Wolf's price %s"], FT.Money(x.max, "short"))))
            UI.FitBits(row.note, x.hit and FT.C("up", string.format(L["%s at or under it"], FT.Num(x.qty))) or FT.C("dim", L["checking its listings..."]))
            row.chip:Paint(x.hit and "up" or "muted", x.hit and L["BUY"] or "")
            row.hot:SetShown(x.hit and x.cut >= 0.4 or false)
            row:SetAlpha(x.hit and 1 or 0.6)
            return
        end
        row.name:SetText(FT.C(x.hit and "up" or "text", FT.Money(x.price, "short")) .. FT.C("dim", "  " .. L["each"]))
        UI.FitBits(row.line, string.format(L["%s listed"], FT.Num(x.qty)))
        UI.FitBits(row.note, x.hit and FT.C("up", L["at or under your price"]) or "")
        row.chip:Paint(x.hit and "up" or "muted", x.hit and L["BUY"] or "")
        row.hot:SetShown(x.hit and x.n == 1 or false)
        row:SetAlpha(x.hit and 1 or 0.6)
    end, function(x)
        if x.area then
            GameTooltip:AddLine(string.format(L["Wolf's price: %s each or less - a deep cut under its normal %s. Buy takes every listing at or under it, the cheapest first."],
                FT.Money(x.max), FT.Money(math.floor(x.usual or 0))), 0.6, 0.64, 0.7, true)
            return
        end
        GameTooltip:AddLine(string.format(L["Your price: %s each or less. Buy takes every listing at or under it, the cheapest first."], FT.Money(x.max)), 0.6, 0.64, 0.7, true)
    end, L["Type an item, set the most you'll pay, then Snipe. Its listings show here and refresh fast."])
    -- the top: the item (Wolf's forgiving search: a letter off still finds it), your price, Snipe
    local box = f.views.buy
    snipeList:SetPoint("TOPLEFT", 1, -72)
    local add = CreateFrame("Frame", nil, box)
    add:SetPoint("TOPLEFT", 8, -8)
    add:SetPoint("RIGHT", -8, 0)
    add:SetHeight(56)
    f.snipeAdd = add
    add.item = UI.Input(add, 220, 26, L["Item to snipe"], function(text) P.SnipeTyped(text) end, function() P.SnipePressed() end)
    add.item:SetPoint("TOPLEFT", 0, 0)
    add.maxLabel = UI.Text(add, 11, "muted")
    add.maxLabel:SetPoint("LEFT", add.item, "RIGHT", 12, 0)
    add.maxLabel:SetText(L["Buy at or under"])
    add.max = UI.MoneyInput(add, function(v)
        -- (typed by you: it counts for the item in the box; changed while sniping that item: applied at once)
        P.maxFor = P.snipePick or true
        local SN = FT.Snipe
        local id = SN.Target()
        if v and v > 0 and SN.Running() and id and (P.snipePick == nil or P.snipePick == id) then
            SN.Add(id, v)
        end
    end, true)
    add.max:SetPoint("LEFT", add.maxLabel, "RIGHT", 8, 0)
    add.go = UI.Button(add, L["Snipe"], 96, 26, "primary", function() P.SnipePressed() end)
    add.go:SetPoint("TOPRIGHT", 0, 0)
    -- (Update 129) an area: which kind of item Wolf watches all of
    local areas = {}
    for i, a in ipairs(FT.Snipe.AREAS) do areas[i] = { a[1], a[2] } end
    add.area = UI.Dropdown(add, 220, areas, function(v) P.areaPick = v end)
    add.area:SetPoint("TOPLEFT", 0, -1)
    add.area:SetValue(P.areaPick)
    add.area:Hide()
    add.areaNote = UI.Text(add, 11, "muted")
    add.areaNote:SetPoint("LEFT", add.area, "RIGHT", 12, 0)
    add.areaNote:SetPoint("RIGHT", add.go, "LEFT", -12, 0)
    add.areaNote:SetText(L["Wolf's price for each: a deep cut under normal"])
    if add.areaNote.SetWordWrap then add.areaNote:SetWordWrap(false) end
    add.areaNote:Hide()
    -- the item being sniped, and how fast it's read
    add.icon = UI.Icon(add, 20)
    add.icon:SetPoint("BOTTOMLEFT", 0, 2)
    add.status = UI.Text(add, 11, "dim")
    add.status:SetPoint("LEFT", add.icon, "RIGHT", 8, 0)
    add.status:SetPoint("RIGHT", 0, 0)
    if add.status.SetWordWrap then add.status:SetWordWrap(false) end
    -- the matches under the box: a click picks one
    add.drop = Box(f)
    add.drop:SetFrameStrata("DIALOG")
    add.drop:SetPoint("TOPLEFT", add.item, "BOTTOMLEFT", 0, -2)
    add.drop:SetWidth(320)
    add.drop.rows = {}
    for i = 1, 6 do
        local r = CreateFrame("Button", nil, add.drop)
        r:SetHeight(22)
        r:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
        r:SetPoint("RIGHT", -4, 0)
        r.hl = UI.Tex(r, "BACKGROUND", "hl", 1)
        r.hl:SetAllPoints()
        r.hl:Hide()
        r.icon = UI.Icon(r, 18)
        r.icon:SetPoint("LEFT", 2, 0)
        r.name = UI.Text(r, 12, "text")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.name:SetPoint("RIGHT", -4, 0)
        r:SetScript("OnEnter", function(self) self.hl:Show() end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        r:SetScript("OnClick", function(self) P.SnipePick(self.id) end)
        add.drop.rows[i] = r
    end
    add.drop:Hide()
    add.item:HookScript("OnEditFocusLost", function() C_Timer.After(0.2, function() add.drop:Hide() end) end)
    f.snipeList = snipeList
    List("sell", function(row, x)
        row.name:SetText(FT.ItemText(x.id, 34) .. FT.C("dim", "  x" .. FT.Num(x.qty)))
        local bits = { x.unit and (L["at"] .. " " .. FT.Money(x.unit, "short")) or FT.C("dim", L["no price yet"]) }
        -- (Update 85.6) how long at that price (slow in red), then the bait price it didn't match
        if x.sellsIn and x.call ~= "HOLD" then bits[#bits + 1] = FT.C((x.days or 99) >= 13 and "down" or "dim", x.sellsIn) end
        if x.bait then
            bits[#bits + 1] = FT.C("accent", string.format(L["skipped %s at %s"], FT.Num(x.bait.qty), FT.Money(x.bait.low, "short")))
        end
        if x.floor and x.floor > 0 then bits[#bits + 1] = FT.C("dim", L["floor"] .. " " .. FT.Money(x.floor, "short")) end
        UI.FitBits(row.line, table.concat(bits, FT.C("dim", "  ·  ")))
        UI.FitBits(row.note, x.why or "")
        if x.ready then row.chip:Paint("accent", L["READY"])
        elseif x.call == "SELL" then row.chip:Paint("up", L["SELL"])
        elseif x.call == "STOCK" then row.chip:Paint("teal", L["STOCK"]) -- (85.5)
        else row.chip:Paint("accent", L["HOLD"]) end -- (85.4) HOLD again
    end, function(x)
        UI.TipWords((x.call == "SELL" and L["SELL"] or x.call == "STOCK" and L["STOCK"] or L["HOLD"]) .. ": " .. (x.why or ""), true)
        for _, l in ipairs(x.whyLines or {}) do GameTooltip:AddLine(l, 0.7, 0.72, 0.76, true) end
        if x.bait and x.unit then
            GameTooltip:AddLine(string.format(L["%s listed at %s, then the rest from %s: a bait price. Matching it would sell yours at a loss to whoever is watching for it, so yours goes up at %s."],
                FT.Num(x.bait.qty), FT.Money(x.bait.low), FT.Money(x.unit), FT.Money(x.unit)), 0.95, 0.8, 0.4, true)
        end
        if x.sellsIn then GameTooltip:AddLine(x.sellsIn .. ": " .. L["what's listed under it sells first, then yours, at the pace it sells now."], 0.6, 0.64, 0.7, true) end
        if x.floor and x.floor > 0 then
            GameTooltip:AddLine(string.format(L["Never posted under %s: %s."], FT.Money(x.floor), x.floorWhy or ""), 0.6, 0.64, 0.7, true)
        end
    end, L["Nothing in your bags the auction house takes."])

    List("mine", function(row, x)
        local a = x.a
        row.name:SetText((a.link or FT.ItemText(a.itemID, 34)) .. FT.C("dim", "  x" .. FT.Num(a.qty or 1)))
        local bits = { a.unit and (L["yours"] .. " " .. FT.Money(math.floor(a.unit), "short")) or "" }
        if x.low then bits[#bits + 1] = FT.C("down", L["lowest"] .. " " .. FT.Money(x.low, "short")) end
        if x.bait then bits[#bits + 1] = FT.C("accent", string.format(L["%s bait at %s ignored"], FT.Num(x.bait.qty), FT.Money(x.bait.low, "short"))) end
        if x.cost then bits[#bits + 1] = FT.C("dim", string.format(L["taking it off costs %s"], FT.Money(x.cost, "short"))) end
        UI.FitBits(row.line, table.concat(bits, FT.C("dim", "  ·  ")))
        UI.FitBits(row.note, x.state == "SOLD" and L["sold: the gold comes by mail"]
            or x.eats and L["leave it: the fee eats the gain - it comes back by mail when it runs out"]
            -- (Update 81: its sentences apart, so a narrow row drops the second, never cuts one)
            or (x.adv and (x.adv.text:gsub("%. ", "." .. FT.C("dim", "  ·  ")))) or L["the lowest, or matched: nothing to do"])
        row.chip:Paint(STATE_COLOR[x.state] or "muted", L[x.state] or x.state)
    end, function(x)
        if x.adv then UI.TipWords(x.adv.text, true) end
        if x.bait then
            GameTooltip:AddLine(string.format(L["%s listed under yours at %s, far under the rest: a bait price. It doesn't count as beating yours; taking yours off to match it would sell at a loss."],
                FT.Num(x.bait.qty), FT.Money(x.bait.low)), 0.95, 0.8, 0.4, true)
        end
        if x.cost then GameTooltip:AddLine(string.format(L["Taking it off costs %s; the item comes back by mail."], FT.Money(x.cost)), 0.6, 0.64, 0.7, true) end
    end, L["No auctions of yours up."])

    f:SetScript("OnHide", function()
        -- your own search comes back to the game's window
        local S = FT.Scanner
        if S and S.Restore then C_Timer.After(0.3, S.Restore) end
    end)
    f:SetScript("OnShow", function()
        -- your auctions read fresh at each visit
        if FT.ahOpen and FT.Owned and not select(3, FT.Owned.List()) then FT.Owned.Query() end
        P.Refresh()
    end)
    return f
end

-- (Update 128, Jay: "make the search bar same the one on wolf where it can catch fuzzy words/misspelled") the items
-- a typed name may mean: Wolf's search (the Market's names, then a letter off), a link, or an item number
function P.SnipeMatches(text)
    text = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then return {} end
    local id = FT.ItemIDFromLink and FT.ItemIDFromLink(text)
    if id then return { id } end
    if text:match("^%d+$") then return { tonumber(text) } end
    local ids = FT.Tabs and FT.Tabs.calc and FT.Tabs.calc.Suggest and FT.Tabs.calc.Suggest(text) or {}
    if #ids < 3 and FT.SuggestFuzzy then
        for _, x in ipairs(FT.SuggestFuzzy(text, ids, 6 - #ids)) do ids[#ids + 1] = x end
    end
    local out = {}
    for i = 1, math.min(6, #ids) do out[i] = ids[i] end
    return out
end
function P.SnipeTyped(text)
    local add = panel and panel.snipeAdd
    if not add then return end
    P.snipePick, P.maxFor = nil, nil -- (a new item: the most typed for the last one isn't its)
    local ids = add.item:HasFocus() and P.SnipeMatches(text) or {}
    for i, r in ipairs(add.drop.rows) do
        r.id = ids[i]
        r:SetShown(ids[i] ~= nil)
        if ids[i] then r.icon:SetItem(ids[i]); UI.FitBits(r.name, FT.ItemText(ids[i], 36)) end
    end
    add.drop:SetHeight(#ids * 22 + 8)
    add.drop:SetShown(#ids > 0)
    if #ids > 0 then add.drop:Raise() end
end
function P.SnipePick(id)
    local add = panel and panel.snipeAdd
    if not (add and id) then return end
    P.snipePick = id
    add.item:SetText(FT.Name(id) or tostring(id))
    add.drop:Hide()
    add.max:SetValue(FT.Snipe.Suggest(id))
    P.maxFor = id
    add.item:ClearFocus()
end
-- Snipe: the picked item (else the top match), at your price, read again and again; pressed while it runs: Stop
function P.SnipePressed()
    local add = panel and panel.snipeAdd
    if not add then return end
    local SN = FT.Snipe
    if P.snipeMode == "area" then return P.AreaPressed() end
    local id = P.snipePick or P.SnipeMatches(add.item:GetText())[1]
    local target = SN.Target()
    if SN.Running() and (not id or id == target) then SN.Stop(); P.Refresh() return end
    if not id then
        FT.Tell(L["Type an item first: a letter off still finds it."])
        return
    end
    -- the box's most counts for the item it was set for (picked, or typed after the item); else Wolf's suggestion
    local max = (P.maxFor == id or P.maxFor == true) and add.max:GetValue() or SN.Suggest(id)
    if not max or max <= 0 then
        FT.Tell(L["Set the most you'll pay for it first."])
        return
    end
    if not FT.ahOpen then
        FT.Tell(L["Talk to an auctioneer: sniping works at the auction house."])
        return
    end
    P.snipePick, P.maxFor = id, id
    add.item:SetText(FT.Name(id) or tostring(id))
    add.max:SetValue(max)
    add.drop:Hide()
    add.item:ClearFocus()
    SN.Snipe(id, max)
    P.Refresh()
end
-- (Update 129) one item or an area: the top shows the item box and your price, or the area to watch
P.snipeMode, P.areaPick = "one", "cloth"
function P.SnipeMode(v)
    v = v == "area" and "area" or "one"
    local SN = FT.Snipe
    if v ~= P.snipeMode and SN.Running() then SN.Stop() end
    P.snipeMode = v
    if FT.db then FT.db.snipeMode = v end
    local add = panel and panel.snipeAdd
    if add then
        local area = v == "area"
        add.item:SetShown(not area); add.maxLabel:SetShown(not area); add.max:SetShown(not area)
        add.area:SetShown(area); add.areaNote:SetShown(area)
        add.drop:Hide()
        add.area:SetValue(P.areaPick)
    end
    if panel and panel.mode then panel.mode:SetValue(v) end
    P.Refresh()
end
function P.AreaPressed()
    local SN = FT.Snipe
    if SN.Running() and SN.area == P.areaPick then SN.Stop(); P.Refresh() return end
    if not FT.ahOpen then
        FT.Tell(L["Talk to an auctioneer: sniping works at the auction house."])
        return
    end
    if not SN.Area(P.areaPick) then
        FT.Tell(L["Wolf has no prices it trusts for that area yet: a few days of prices bring them."])
        return
    end
    P.Refresh()
end
-- a shift-click while the box has the focus puts the item in it
if hooksecurefunc and ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        local add = panel and panel.snipeAdd
        if add and add.item:HasFocus() and link then
            local id = FT.ItemIDFromLink(link)
            if id then P.SnipePick(id) end
        end
    end)
end

-- the panel inside the auction house (parent: the tab's frame), or beside it
function P.Get(parent)
    if not panel then
        panel = Build(parent or UIParent)
        -- (Update 129) the last way you sniped: one item or an area, and which
        if FT.db then P.areaPick = FT.db.snipeArea or P.areaPick end
        P.SnipeMode(FT.db and FT.db.snipeMode or "one")
    end
    return panel
end

function P.SetView(view)
    -- (the old names: Yours and Buy next are Sell and Buy now)
    -- (Update 123: Flip's view is gone with it - "flip" opens Buy)
    -- (Update 128) the tab is Snipe; posting from your bags and your auctions open only from Today's "Sell it"
    -- (no choice of them on the tab: "keep the snipe tab super simple, it's just designed for snipes")
    if view == "next" or view == "flip" then view = "buy" elseif view ~= "buy" and view ~= "sell" and view ~= "mine" then view = "buy" end
    P.view = view
    -- (Update 79.1) posting or taking off: the price check Wolf started by itself steps aside
    if view ~= "buy" and FT.Scanner and FT.Scanner.auto then FT.Scanner.Stop("yield", true) end
    if not panel then return end
    panel.seg:SetValue(view)
    panel.head:SetText(({ buy = L["Snipe"], sell = L["Sell"], mine = L["Your auctions"] })[view])
    panel.mode:SetShown(view == "buy")
    for k, v in pairs(panel.views) do v:SetShown(k == view) end
    P.Refresh()
end

-- This visit's totals: one line over the lists while you're here
local function SumText(s, v)
    local bits = {}
    bits[#bits + 1] = s.bought > 0 and (string.format(L["bought %d (%s)"], s.bought, FT.Money(math.floor(s.spent), "short"))
        .. (s.vsUsual and (" " .. FT.C(s.vsUsual <= 0 and "up" or "down", FT.Pct(s.vsUsual, true)) .. FT.C("dim", " " .. L["vs usual"])) or "")) or FT.C("dim", L["nothing bought"])
    bits[#bits + 1] = s.postedQty > 0 and string.format(L["posted %s (%s)"], FT.Num(s.postedQty), FT.Money(math.floor(s.posted), "short"))
        or FT.C("dim", L["nothing posted"])
    if s.cancelled > 0 then bits[#bits + 1] = string.format(L["took off %d"], s.cancelled) end
    if v and v.gold0 then
        local net = (v.gold1 or GetMoney()) - v.gold0
        bits[#bits + 1] = L["gold"] .. " " .. FT.C(net >= 0 and "up" or "down", FT.SignedMoney(net))
    end
    return table.concat(bits, FT.C("dim", "  ·  "))
end
P.SumText = SumText

local SUB = {
    buy = "One item at your price, or a whole area at Wolf's. When something's there, press Buy.",
    sell = "Your bags: posted at the lowest listing, never under its floor.",
    mine = "Your auctions: what's beaten, and what taking one off costs.",
}
function P.Refresh()
    if not (panel and panel:IsShown()) then return end
    if not P.view then return P.SetView("buy") end
    local view = P.view
    local rows = view == "buy" and P.SnipeRows() or view == "sell" and P.SellRows() or P.MineRows()
    P.rows[view] = rows
    -- (Update 79) the ready-to-sell count, whichever job is open (Update 128: not on Snipe - its tabs are hidden, and
    -- it refreshes several times a second)
    local ready = 0
    if view ~= "buy" then
        for _, x in ipairs(view == "sell" and rows or P.SellRows()) do if x.ready then ready = ready + 1 end end
    end
    panel.badge.text:SetText(ready)
    panel.badge:SetWidth(math.max(14, math.ceil(panel.badge.text:GetStringWidth()) + 8))
    panel.badge:SetShown(ready > 0)
    P.cur = P.Current(view)
    panel.lists[view]:SetItems(rows, true)
    UI.FitBits(panel.sub, L[SUB[view]])
    P.DrawBar()
end

-- the panel if it was made (nil: never opened)
function P.Panel() return panel end

-- (Update 78) Next from a key: a macro "/click WolfOfBootyBayNext" on a key presses it (the game still wants one
-- press per buy, post or take-off - a key is a press)
local proxy = CreateFrame("Button", "WolfOfBootyBayNext", UIParent)
proxy:Hide()
proxy:SetScript("OnClick", function()
    if panel and panel:IsVisible() then P.Press() end
end)

-- the items for the live searches: the one Next acts on, then the next few (what's listed now)
function P.LiveItems()
    if not (panel and panel:IsVisible()) or P.view == "mine" then return nil end
    local out = {}
    local cur = P.Current()
    if cur then out[1] = cur.id end
    for _, x in ipairs(P.rows[P.view] or {}) do
        if #out >= 4 then break end
        if x ~= cur and Actionable(P.view, x) then out[#out + 1] = x.id end
    end
    return out
end

-- done or skipped this visit: forgotten when you walk away
FT.On("AUCTION_HOUSE_CLOSED", function()
    for _, t in pairs(P.skip) do wipe(t) end
    for _, t in pairs(P.done) do wipe(t) end
    wipe(P.pick)
    wipe(P.seenBuy)
    P.seenN = 0
    if ask then
        local spec = ask.spec
        ask = nil
        if spec.onCancel then pcall(spec.onCancel) end
    end
end)
FT.On("FT_AH_BOUGHT", function(id)
    if id then P.done.buy[id] = true end
    -- (Update 79) your own number was for that one buy
    if P.custom and P.custom.id == id then P.custom = nil end
    P.cache = nil
    P.Refresh()
end)
FT.On("FT_AH_POSTED", function() P.Refresh() end)
FT.On("FT_SCAN_START", function() P.WatchScan(); if panel and panel:IsShown() then Watch(); P.DrawBar() end end)
FT.On("FT_SCAN_DONE", function() P.cache = nil; if panel and panel:IsShown() then P.Refresh() end end)
FT.On("FT_AH_CANCELLED", function() P.Refresh() end)
FT.On("FT_OWNED_CHANGED", function() if P.view == "mine" then FT.Debounce("ahMine", 0.3, P.Refresh) end end)
FT.On("FT_BLOCKED", function()
    ask = nil
    if panel then P.DrawBar() end
end)
FT.On("FT_AH_VISIT", function() FT.Debounce("ahMine", 0.3, P.Refresh) end)
FT.On("FT_LIVE_UPDATED", function()
    if panel and panel:IsShown() then FT.Debounce("ahMine", 0.5, P.Refresh) end
end)
FT.On("BAG_UPDATE_DELAYED", function()
    if panel and panel:IsShown() and P.view == "sell" then FT.Debounce("ahMine", 0.3, P.Refresh) end
end)
FT.On("FT_MARKET_READY", function() P.cache = nil end)
for _, e in ipairs({ "FT_INVENTORY_CHANGED", "FT_DEALS_READY", "FT_PRICES_CHANGED", "FT_PAID_CHANGED" }) do
    FT.On(e, function()
        P.cache = nil
        if panel and panel:IsShown() then FT.Debounce("ahMine", 1, P.Refresh) end
    end)
end

-- (Update 128) the sniper read the listings again, found one at your price, started or stopped: the tab follows
-- A listing let go (too dear when the server quoted it) is skipped only until the listings change: a new item, a new
-- most, Snipe again, or a different cheapest price or count at your price
local lastHit = {}
local function HitChanged()
    local SN = FT.Snipe
    local id = SN and SN.Target()
    local h = id and SN.hits[id]
    local key = h and (id .. ":" .. tostring(h.price) .. ":" .. tostring(h.qty)) or nil
    if key ~= lastHit.key then lastHit.key = key; return true end
    return false
end
for _, e in ipairs({ "FT_SNIPE_SEEN", "FT_SNIPE_HITS", "FT_SNIPE_STATE", "FT_SNIPE_CHANGED" }) do
    FT.On(e, function()
        if e ~= "FT_SNIPE_SEEN" and (e ~= "FT_SNIPE_HITS" or HitChanged()) then wipe(P.skip.buy) end
        if panel and panel:IsShown() then FT.Debounce("ahSnipe", 0.15, P.Refresh) end
    end)
end

-- (Update 85) the shopping list changed, or what you bought came into your bags: the Buy list follows
FT.On("FT_SHOP_CHANGED", function() P.cache = nil; if panel and panel:IsShown() then P.Refresh() end end)
FT.On("BAG_UPDATE_DELAYED", function()
    if FT.db and FT.db.shop then
        P.cache = nil
        if panel and panel:IsShown() then FT.Debounce("ahShopBags", 0.5, P.Refresh) end
    end
end)
