-- Wolf: the auction house tab (Update 71). Three views:
--  * Yours: on the left what you hold, the auction house's way - how many, its price now against what you got it at,
--    and the move (SELL INTO IT, UNDERCUT, HOLD); click searches it. On the right Buy next: at most five buys tied
--    to what you hold - what your stock goes into when its demand climbs (raids, battlegrounds), the same family
--    on a dip, a Dip on something of yours - each with how many and the most to pay, and a Shopping list.
--    Nothing on it that isn't about your holdings: the market-wide finds stay on Wolf's own tabs.
--  * This visit: what you bought, posted and took off since you opened the auction house (FT.AHVisit).
--  * Watchlist: your watched items as the live searches see them.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local P = {}
FT.SnipePanel = P

local panel
local MAX_RECHECK = 30

local function Chip(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(80, 16)
    c.bg = UI.RoundTex(c, "BACKGROUND", "muted", 0.2)
    c.bg:SetAllPoints()
    c.text = UI.Text(c, 10, "muted", "CENTER")
    c.text:SetPoint("CENTER")
    function c:Set(conf)
        local col = FT.Snipe.CONF_COLORS[conf] or "muted"
        UI.SetTexColor(self.bg, col, 0.22)
        UI.SetTextColor(self.text, col)
        self.text:SetText(L[FT.Snipe.CONF_TEXT[conf] or "?"])
    end
    return c
end

-- a row: icon, name over a line of numbers, on the right a chip and a button
local function RowSetup(row)
    row.icon = UI.Icon(row, 26)
    row.icon:SetPoint("LEFT", 8, 0)
    row.name = UI.Text(row, 12, "text")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 42, -6)
    row.name:SetPoint("RIGHT", row, "RIGHT", -150, 0)
    row.line = UI.Text(row, 11, "dim")
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 42, 6)
    row.line:SetPoint("RIGHT", row, "RIGHT", -150, 0)
    row.chip = Chip(row)
    row.chip:SetPoint("RIGHT", row, "RIGHT", -64, 0)
    row.buy = UI.Button(row, L["Buy"], 50, 20, "primary", function() end)
    row.buy:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.sep = UI.HLine(row, "line", 0.5)
    row.sep:SetPoint("BOTTOMLEFT", 8, 0)
    row.sep:SetPoint("BOTTOMRIGHT", -8, 0)
end

local function Box(parent, title)
    local b = UI.Panel(parent, "bg1", "line")
    b.title = UI.Text(b, 13, "text")
    b.title:SetPoint("TOPLEFT", 10, -8)
    b.title:SetText(title)
    b.count = UI.Text(b, 11, "dim", "RIGHT")
    b.count:SetPoint("TOPRIGHT", -10, -9)
    return b
end

-- (Update 73) two tabs: Yours (what you hold | your watchlist, live) and Buy next (the whole width)
local VIEWS = { { "mine", L["Yours"] }, { "next", L["Buy next"] } }
local MOVE_COLOR = { SELL = "up", UNDERCUT = "accent", HOLD = "muted" }
local MOVE_TEXT = { SELL = "SELL INTO IT", UNDERCUT = "UNDERCUT", HOLD = "HOLD" }
local KIND_TEXT = { RAID = "FOR RAIDS", PVP = "FOR PVP", DIP = "ON A DIP", MORE = "RESTOCK", WATCH = "WATCHED", LEVEL = "LEVELING",
    AHEAD = "DEMAND AHEAD" }
local KIND_COLOR = { DIP = "up", WATCH = "accent", LEVEL = "purple", AHEAD = "orange" }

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
    f.sub = UI.Text(f, 11, "dim")
    f.sub:SetPoint("TOPLEFT", 12, -38)
    f.open = UI.Button(f, L["Open Wolf"], 10, 22, "default", function() FT.Show("market") end)
    f.open:FitText(20)
    f.open:SetPoint("TOPRIGHT", -10, -32)
    f.toAtr = UI.Button(f, L["Shopping list"], 10, 22, "default", function()
        if P.view == "mine" then
            local ids = {}
            for id in pairs(FT.db.watch or {}) do ids[#ids + 1] = id end
            FT.ToAuctionator(L["Wolf: Watchlist"], ids)
            return
        end
        local list = {}
        for _, x in ipairs(P.BuyNext()) do list[#list + 1] = { id = x.id, qty = x.qty, max = x.max } end
        FT.ToAuctionator(L["Wolf: Buy next"], list)
    end)
    f.toAtr:FitText(20)
    f.toAtr:SetPoint("RIGHT", f.open, "LEFT", -6, 0)
    f.toAtr:SetTip(L["Shopping list"], L["The list on screen as an Auctionator shopping list: each stops at its most to pay and counts down to how many."])
    f.sub:SetPoint("RIGHT", f.toAtr, "LEFT", -12, 0)
    f.views = {}

    -- Yours: holdings | your watchlist. Buy next: its own tab, the whole width
    local mine = CreateFrame("Frame", nil, f)
    f.views.mine = mine
    f.held = Box(mine, L["What you hold"])
    f.watchBox = Box(mine, L["Your watchlist"])
    local nextView = CreateFrame("Frame", nil, f)
    f.views.next = nextView
    f.next = Box(nextView, L["Buy next"])
    f.next:SetAllPoints()
    f.held.list = UI.List(f.held, {
        rowHeight = UI.RowH(44), setup = RowSetup,
        update = function(row, x)
            row.icon:SetItem(x.id)
            row.name:SetText(FT.ItemText(x.id, 34) .. FT.C("dim", "  x" .. FT.Num(x.qty)))
            local bits = { FT.Money(x.price, "short") }
            if x.pos and x.pos.unit then
                bits[#bits + 1] = FT.C("dim", L["you got it at"] .. " ") .. FT.Money(math.floor(x.pos.unit), "short")
                if x.pos.pct then bits[#bits + 1] = FT.C(x.pos.pct >= 0 and "up" or "down", FT.Pct(x.pos.pct, true)) end
            end
            if x.how then bits[#bits + 1] = FT.C("dim", x.how) end
            UI.FitBits(row.line, table.concat(bits, FT.C("dim", "  ·  ")))
            UI.SetTexColor(row.chip.bg, MOVE_COLOR[x.move], 0.22)
            UI.SetTextColor(row.chip.text, MOVE_COLOR[x.move])
            row.chip.text:SetText(L[MOVE_TEXT[x.move]])
            row.buy:Hide()
        end,
        onClick = function(x, button)
            if button == "RightButton" then FT.OpenItem(x.id) return end
            if not UI.ItemClick(x.id) then FT.SearchItems({ x.id }) end
        end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L[MOVE_TEXT[x.move]] .. ": " .. (x.why or ""), 0.85, 0.87, 0.9, true)
            for _, l in ipairs(FT.PositionLines(x.pos)) do GameTooltip:AddDoubleLine(l[1], l[2], 0.6, 0.64, 0.7, 0.85, 0.87, 0.9) end
            GameTooltip:AddLine(L["Click: search it here || Right-click: its page"], 0.6, 0.64, 0.7)
            GameTooltip:Show()
        end,
    })
    f.next.list = UI.List(f.next, {
        rowHeight = UI.RowH(58) + 2 * (FT.S and tonumber(FT.S.textSize) or 0), setup = function(row)
            RowSetup(row)
            row.note = UI.Text(row, 10, "dim")
            row.note:SetPoint("TOPLEFT", row.line, "BOTTOMLEFT", 0, -2)
            row.note:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            row.line:ClearAllPoints()
            row.line:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
            row.line:SetPoint("RIGHT", row, "RIGHT", -150, 0)
        end,
        update = function(row, x)
            row.icon:SetItem(x.id)
            row.name:SetText(FT.ItemText(x.id, 40))
            UI.FitBits(row.line, string.format(L["buy %s, up to %s each"], FT.Num(x.qty), FT.Money(math.floor(x.max), "short"))
                .. (x.price and FT.C("dim", "  ·  " .. L["now"] .. " " .. FT.Money(x.price, "short")) or ""))
            UI.FitBits(row.note, x.why .. (x.mats and FT.C("accent", "  ·  " .. x.mats) or ""))
            UI.SetTexColor(row.chip.bg, KIND_COLOR[x.kind] or "blue", 0.22)
            UI.SetTextColor(row.chip.text, KIND_COLOR[x.kind] or "blue")
            row.chip.text:SetText(L[KIND_TEXT[x.kind]])
            row.buy:Show()
            row.buy:SetLabel(L["Search"])
            row.buy:FitText(14)
            row.buy.onClick = function() FT.SearchItems({ x.id }) end
        end,
        onClick = function(x) if not UI.ItemClick(x.id) then FT.OpenItem(x.id) end end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(x.tip or x.why, 0.85, 0.87, 0.9, true)
            if x.mats then GameTooltip:AddLine(x.matsTip or x.mats, 0.95, 0.8, 0.4, true) end
            GameTooltip:AddLine(string.format(L["Up to %s each: past that, it stops paying for itself."], FT.Money(math.floor(x.max))), 0.6, 0.64, 0.7, true)
            GameTooltip:AddLine(L["Search: it here, at today's listings. Shopping list: all of them, each stopping at its price."], 0.6, 0.64, 0.7, true)
            GameTooltip:Show()
        end,
    })
    f.next.list:SetTaste(2) -- (Wolf Lite: a taste)
    f.held.list:SetEmptyText(L["Nothing priced in your bags, bank or mail yet."])
    f.next.list:SetEmptyText(L["Nothing to buy right now: no demand climbing for what you hold, nothing you watch on a dip, no leveling or raid material under its usual."])
    UI.OnSize(mine, function(self, w, h)
        local lw = math.floor((w - 10) * 0.5)
        f.held:ClearAllPoints()
        f.held:SetPoint("TOPLEFT", 0, 0)
        f.held:SetPoint("BOTTOMLEFT", 0, 0)
        f.held:SetWidth(lw)
        f.watchBox:ClearAllPoints()
        f.watchBox:SetPoint("TOPLEFT", f.held, "TOPRIGHT", 10, 0)
        f.watchBox:SetPoint("BOTTOMRIGHT", 0, 0)
    end)

    P.BuildWatch(f, f.watchBox)
    for _, v in pairs(f.views) do
        v:SetPoint("TOPLEFT", 10, -62)
        v:SetPoint("BOTTOMRIGHT", -10, 10)
        v:Hide()
    end
    for _, b in ipairs({ f.held, f.next, f.watchBox }) do
        b.list:SetPoint("TOPLEFT", 1, -30)
        b.list:SetPoint("BOTTOMRIGHT", -1, 4)
    end
    f:SetScript("OnShow", function() P.Refresh() end)
    return f
end

---------------------------------------------------------------------------
-- (Update 73) This visit's totals: one line over the lists while you're here (the log itself went)
---------------------------------------------------------------------------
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

---------------------------------------------------------------------------
-- Watchlist, live
---------------------------------------------------------------------------
function P.BuildWatch(f, box)
    local v = box
    f.watchView = v
    v.list = UI.List(v, {
        rowHeight = UI.RowH(44), setup = RowSetup,
        update = function(row, x)
            row.icon:SetItem(x.id)
            row.name:SetText(FT.ItemText(x.id, 40) .. FT.C("dim", "  " .. x.group))
            local bits = {}
            bits[#bits + 1] = x.price and (L["now"] .. " " .. FT.Money(x.price, "short")) or FT.C("dim", L["no price yet"])
            if x.usual then bits[#bits + 1] = L["usual"] .. " " .. FT.Money(math.floor(x.usual), "short") end
            if x.deal then bits[#bits + 1] = FT.C("up", string.format(L["%s under %s"], FT.Num(x.deal.n), FT.Money(x.deal.under, "short"))) end
            if FT.Scanner.LiveOn(x.id) then bits[#bits + 1] = FT.C("up", L["live"]) end
            UI.FitBits(row.line, table.concat(bits, FT.C("dim", "  ·  ")))
            if x.deal then
                row.chip:Set("safe")
                row.chip.text:SetText(L["DEAL"])
            else
                row.chip:Set("good")
                row.chip.text:SetText(x.vs and (x.vs >= 0 and "+" or "") .. math.floor(x.vs * 100 + 0.5) .. "%" or "—")
            end
            row.buy:SetShown(x.deal ~= nil)
            row.buy:SetLabel(x.deal and FT.Buy.IsCommodity(x.id) and string.format(L["Buy %s"], FT.Num(x.deal.n)) or L["Buy"])
            row.buy:FitText(14)
            row.buy.onClick = function() FT.AHVisit.BuyDeal(x.id) end
        end,
        onClick = function(x) if not UI.ItemClick(x.id) then FT.OpenItem(x.id) end end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["At the auction house your watched items take turns in the live searches: one listed 15% or more under its usual price is a deal (and said in chat)."], 0.85, 0.87, 0.9, true)
            GameTooltip:Show()
        end,
    })
    v.list:SetEmptyText(L["Nothing on your watchlist: Watch on any item's page puts it here, with its materials and recipe."])
end

function P.WatchRows()
    local out = {}
    for id in pairs(FT.db.watch or {}) do
        local s = FT.An.Stats(id)
        local usual = s and ((s.avg and s.fair and math.min(s.avg, s.fair)) or s.fair or s.avg)
        out[#out + 1] = { id = id, price = s and s.price, usual = usual, deal = FT.AHVisit.WatchDeal(id),
            vs = (s and s.price and usual and usual > 0) and (s.price / usual - 1) or nil, group = (FT.Market.GroupOf(id)) }
    end
    table.sort(out, function(a, b)
        if (a.deal ~= nil) ~= (b.deal ~= nil) then return a.deal ~= nil end
        if a.group ~= b.group then return a.group < b.group end
        return a.id < b.id
    end)
    return out
end

---------------------------------------------------------------------------
-- (Update 71) Yours: your holdings, each with its move at the counter
---------------------------------------------------------------------------
-- SELL INTO IT: its signal says sell and it's above its usual - post at the going price, it's paying more now.
-- UNDERCUT: sell, at about usual - post just under the cheapest. HOLD: everything else (a raid ahead, a climb, under
-- what you paid, no signal).
local function Move(x, pos)
    local s = x.stats or {}
    if pos and pos.raid and pos.raid.days and pos.raid.days > 7 then
        return "HOLD", string.format(L["the raids open in %d days: sell into the run-up"], pos.raid.days)
    end
    if FT.Verdict(x.signal) ~= "SELL" then
        if pos and pos.unit and x.price < pos.unit * 0.9 then return "HOLD", L["under what you got it at"], nil end
        return "HOLD", x.reason or L["nothing says sell"]
    end
    local fair = s.fair or s.avg
    local post = pos and pos.postToday and math.min(x.qty, pos.postToday)
    if fair and x.price >= fair * 1.08 then
        return "SELL", x.reason or L["above its usual"], post and string.format(L["post %s today"], FT.Num(post))
    end
    -- (Update 74, the rulebook 11) never post under what you paid (after the cut): wait for the cheap ones to sell
    local at = math.max(1, x.price - 1)
    if pos and pos.unit and at * (1 - FT.Cut()) < pos.unit then
        return "HOLD", string.format(L["posting now loses against the %s you paid: wait"], FT.Money(math.floor(pos.unit), "short"))
    end
    return "UNDERCUT", x.reason or L["about its usual"], string.format(L["post at %s"], FT.Money(at, "short"))
end

-- { { id, qty, price, value, pos, move, why, how }, ... } the most valuable first; the total
function P.HoldRows()
    if P.cache and P.cache.held then return P.cache.held, P.cache.total end
    local rows, total = FT.Port.Rows()
    local out = {}
    for _, x in ipairs(rows) do
        local pos = FT.Position(x.id, x.qty)
        local move, why, how = Move(x, pos)
        out[#out + 1] = { id = x.id, qty = x.qty, price = x.price, value = x.value, pos = pos, move = move, why = why, how = how }
    end
    P.cache = P.cache or {}
    P.cache.held, P.cache.total = out, total or 0
    return out, total or 0
end

---------------------------------------------------------------------------
-- (Update 71) Buy next: at most five, each tied to what you hold
---------------------------------------------------------------------------
local BUY_NEXT, DIP_UNDER, CLIMB = 12, 0.85, 0.08 -- (Update 73: its own tab, twelve)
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
        if rg.itemID and not (FT.VENDOR_REAGENTS and FT.VENDOR_REAGENTS[rg.itemID]) then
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
    local gold = FT.Port.Gold() or 0
    -- how many one seller can move in the days there are (a week at most)
    local function Sellable(perDay, days) return math.floor((perDay or 0) * SHARE * math.min(days or DAYS_MAX, DAYS_MAX)) end
    local function Add(x)
        if x.qty and x.max and x.max > 0 then x.qty = math.min(x.qty, math.floor(gold * BUDGET / x.max)) end
        if not (x.qty and x.qty > 0 and x.max and x.max > 0) then return end
        if x.price and x.price > x.max then return end -- (not at a price that pays today)
        if FT.VendorSkip(x.id, x.price) then return end -- (Update 73) a vendor's: buy it there
        local cur = by[x.id]
        if cur and cur.gain >= x.gain then return end
        if cur then for i, y in ipairs(out) do if y == cur then table.remove(out, i) break end end end
        by[x.id] = x
        out[#out + 1] = x
    end
    local wanted = Wanted()
    local cut = 1 - FT.Cut()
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
                        if m ~= id and not (FT.VENDOR_REAGENTS and FT.VENDOR_REAGENTS[m]) then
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
            if tie and usual and d.unit <= usual * DIP_UNDER then
                Add({ id = d.id, kind = "DIP", qty = d.qty or 1, max = math.floor(usual * DIP_UNDER), price = d.unit,
                    gain = d.profit or 0, tip = tip, why = tie .. FT.C("dim", "  ·  ") .. string.format(L["%d%% under usual"], math.floor((1 - d.unit / usual) * 100 + 0.5)) })
            end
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
    -- 5. (Update 77) the brain's best three buys among what levelers and raiders burn
    if FT.Brain and not FT.LITE then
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
        for i = 1, math.min(3, #picks) do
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
    table.sort(out, function(a, b) return a.gain > b.gain end)
    for i = #out, (max or BUY_NEXT) + 1, -1 do out[i] = nil end
    if not max then
        P.cache = P.cache or {}
        P.cache.next = out
    end
    return out
end

-- the panel inside the auction house (parent: the tab's frame), or beside it
function P.Get(parent)
    if not panel then panel = Build(parent or UIParent) end
    return panel
end

function P.SetView(view)
    -- (the old names: This visit and Watchlist are Yours now)
    if view ~= "mine" and view ~= "next" then view = "mine" end
    P.view = view
    if not panel then return end
    panel.seg:SetValue(view)
    for k, v in pairs(panel.views) do v:SetShown(k == view) end
    panel.toAtr:SetTip(L["Shopping list"], view == "mine" and L["Your watchlist as an Auctionator shopping list."]
        or L["The list on screen as an Auctionator shopping list: each stops at its most to pay and counts down to how many."])
    P.Refresh()
end

-- the line over the lists: this visit's totals while there are any, else what the tab shows
local function SubLine(fallback)
    local v = FT.AHVisit.Current()
    local sum = v and #v.events > 0 and SumText(FT.AHVisit.Sum(v), v)
    UI.FitBits(panel.sub, sum and (L["This visit"] .. FT.C("dim", ":  ") .. sum) or fallback)
end

function P.Refresh()
    if not (panel and panel:IsShown()) then return end
    if not P.view then return P.SetView("mine") end
    if P.view == "next" then
        local buys = P.BuyNext()
        panel.next.list:SetItems(buys, true)
        panel.next.count:SetText(#buys > 0 and tostring(#buys) or "")
        SubLine(L["Buys tied to what you hold and watch, leveling and raid demand: each with how many and the most to pay."])
        return
    end
    local held, total = P.HoldRows()
    panel.held.list:SetItems(held, true)
    local sell = 0
    for _, x in ipairs(held) do if x.move ~= "HOLD" then sell = sell + 1 end end
    panel.held.count:SetText(sell > 0 and FT.C("up", string.format(L["%d to sell"], sell)) or "")
    local rows = P.WatchRows()
    panel.watchView.list:SetItems(rows, true)
    local deals = 0
    for _, x in ipairs(rows) do if x.deal then deals = deals + 1 end end
    panel.watchBox.count:SetText(deals > 0 and FT.C("up", string.format(L["%d deals"], deals)) or (#rows > 0 and tostring(#rows) or ""))
    SubLine(string.format(L["%s in %d items"], FT.Money(math.floor(total), "short"), #held)
        .. FT.C("dim", "  ·  " .. (FT.ahOpen and L["watched items searched live"] or L["click one to search it"])))
end

-- the panel if it was made (nil: never opened)
function P.Panel() return panel end


FT.On("FT_AH_VISIT", function() P.Refresh() end)
FT.On("FT_WATCH_CHANGED", function() P.Refresh() end)
FT.On("FT_LIVE_UPDATED", function(id)
    if panel and panel:IsShown() then P.cache = nil; FT.Debounce("ahMine", FT.db.watch[id] and 0.5 or 1, P.Refresh) end
end)
FT.On("FT_MARKET_READY", function() P.cache = nil end)
for _, e in ipairs({ "FT_INVENTORY_CHANGED", "FT_DEALS_READY", "FT_PRICES_CHANGED", "FT_PAID_CHANGED" }) do
    FT.On(e, function()
        P.cache = nil
        if panel and panel:IsShown() then FT.Debounce("ahMine", 1, P.Refresh) end
    end)
end
