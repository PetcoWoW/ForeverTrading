-- Wolf: Portfolio page - what your characters on this server own, valued at market prices.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.portfolio = T
local DONUT_W -- (below: the donut's width)

local state = { sort = "value", desc = true, view = "portfolio", period = 7 }
local list
local portfolioParts = {} -- what the Portfolio view shows (hidden in the other views)
local journal             -- the Journal view
local charsView           -- the Characters view
local sellView            -- the Sell yours view (what to do with each thing you own)
local fundView            -- (Update 96) the Book (FT.Fund)
local STALE_DAYS = 7      -- a character's bank or mailbox not seen for this long: its numbers are old

local function NameCell(row) return UI.IconCell(row, 26, 20, 12) end

-- the groups of the list, the most valuable first; a closed one shows its header only (remembered)
local GROUPS = { mat = "Materials", crafted = "Crafted", gear = "BoE gear", other = "Other" }
local function Closed()
    FT.db.portClosed = FT.db.portClosed or { other = true }
    return FT.db.portClosed
end

-- each column's sort: a holding's value for it (Paid: how far the price is from what you paid)
local SORT_GET = {
    value = function(x) return x.value end,
    qty = function(x) return x.qty end,
    price = function(x) return x.price end,
    ch7 = function(x) return x.ch7 end,
    -- (Update 112) what each cost you, and how far the price is from it
    cost = function(x)
        local p = FT.Position(x.id, x.qty)
        return p and p.unit or nil
    end,
    since = function(x)
        local p = FT.Position(x.id, x.qty)
        if not (p and p.unit and p.unit > 0 and x.price) then return nil end
        return x.price / p.unit - 1
    end,
}

-- the table's columns. (Update 112, Jay: "where it says paid, it still seems to be wrong for some people... a whole row
-- of I don't knows") how you got it and what each cost you, on every row: what you paid for what you bought, what
-- farmed and made things were worth the day you got them, what you had before Wolf its price the first day seen
-- (FT.Position, the Book's basis), and how far the price is from it
local HOLD_COLS = {
    { "name", "Item", "fill" }, { "qty", "Qty", 56 }, { "how", "How you got it", 136 }, { "cost", "Cost each", 82 },
    { "price", "Now", 82 }, { "since", "Since", 58 }, { "value", "Value", 90 },
}

local function HoldColumns()
    local cols = {}
    for i, c in ipairs(HOLD_COLS) do
        cols[i] = { key = c[1], title = L[c[2]], width = c[3], sort = (i > 1 and c[1] ~= "how") and c[1] or nil,
            justify = (i > 1 and c[1] ~= "how") and "RIGHT" or nil }
    end
    cols[1].make, cols[1].cellHeight = NameCell, 26
    cols[#cols + 1] = { key = "signal", title = L["Signal"], width = 84, justify = "CENTER", cellHeight = 18,
        make = function(row) return UI.Badge(row, 82, 18) end }
    return cols
end

-- a group's row: open or closed, how many, what they're worth, how many to sell
local function DrawGroup(row, x)
    local c = row.cells
    c.name.icon:SetPoint("LEFT")
    c.name.icon:SetIcon(x.closed and "Interface\\Buttons\\UI-PlusButton-Up" or "Interface\\Buttons\\UI-MinusButton-Up")
    UI.FitBits(c.name.text, x.name .. FT.C("dim", "  ·  " .. (x.n == 1 and L["%d item"] or L["%d items"]):format(x.n)))
    for _, key in ipairs({ "qty", "price", "how", "cost", "since" }) do c[key]:SetText("") end
    c.value:SetText(FT.Money(x.value, "gold"))
    c.signal:SetShown(x.toSell > 0)
    if x.toSell > 0 then c.signal:Set("SELL", L["%d to sell"]:format(x.toSell)) end
end

-- the name line: (Update 69) your listings of it - "40 listed · undercut by 2s"; (Update 74, the rulebook 14) an
-- item a quarter or more of what you're worth (one market's fall would hurt)
local function HoldingLine(id)
    local bits = { FT.ItemText(id, 40) }
    local mine = FT.Owned and FT.Owned.Mine and FT.Owned.Mine(id)
    if mine and mine.qty > 0 then
        bits[#bits + 1] = FT.C("dim", L["%s listed"]:format(FT.Num(mine.qty)))
        if mine.low and mine.unit then
            bits[#bits + 1] = FT.C("down", L["undercut by %s"]:format(FT.Money(math.max(1, math.ceil(mine.unit) - mine.low), "short")))
        end
    end
    local share = FT.Port.Share and FT.Port.Share(id)
    if share and share >= 0.25 then bits[#bits + 1] = FT.C("accent", L["%d%% of your worth"]:format(math.floor(share * 100 + 0.5))) end
    return table.concat(bits, FT.C("dim", "  ·  "))
end

-- (Update 112) how you got it, in a few words: "Bought", "Farmed", "Made", "Had it" and when - or the parts, when a
-- stack mixes them ("Bought 40 · farmed 200"); and what each cost you (nil: nothing known yet)
function T.HowGot(x)
    local p = FT.Position(x.id, x.qty)
    if not (p and p.unit) then return FT.C("dim", L["new to Wolf"]), nil, nil end
    local parts = {}
    if (p.bought or 0) > 0 then parts[#parts + 1] = { L["Bought"], p.bought, "accent" } end
    if (p.picked or 0) > 0 then parts[#parts + 1] = { L["Farmed"], p.picked, "up" } end
    if (p.made or 0) > 0 then parts[#parts + 1] = { L["Made"], p.made, "purple" } end
    if (p.seededQ or 0) > 0 then parts[#parts + 1] = { L["Had it"], p.seededQ, "muted" } end
    local how
    if #parts == 1 then
        local when = p.since and (time() - p.since < 7 * 86400 and date("%a", p.since) or date("%b %d", p.since)) or nil
        how = FT.C(parts[1][3], parts[1][1]) .. (when and FT.C("dim", "  " .. when) or "")
    else
        local bits = {}
        for i, x in ipairs(parts) do
            bits[#bits + 1] = FT.C(x[3], i == 1 and x[1] or x[1]:lower()) .. " " .. FT.Num(x[2])
        end
        how = table.concat(bits, FT.C("dim", " · "))
    end
    local since = (x.price and p.unit > 0) and (x.price / p.unit - 1) or nil
    return how, p.unit, since
end

local function DrawHolding(row, x)
    local c = row.cells
    c.signal:Show()
    c.name.icon:SetPoint("LEFT", 14, 0)
    c.name.icon:SetItem(x.id)
    UI.FitBits(c.name.text, HoldingLine(x.id))
    c.qty:SetText(FT.Num(x.qty))
    local how, cost, since = T.HowGot(x)
    UI.FitBits(c.how, how)
    c.cost:SetText(cost and FT.Money(math.floor(cost), "short") or FT.C("dim", "-"))
    c.price:SetText(x.price and FT.Money(x.price, "short") or "")
    c.since:SetText(since and FT.C(since >= 0 and "up" or "down", ("%+d%%"):format(math.floor(since * 100 + 0.5))) or "")
    c.value:SetText(FT.Money(x.value, "gold"))
    c.signal:Set(x.signal, x.label, x.strength)
end

-- where a holding is, character by character: "bags 20, bank 40, mail 5"
local function WhereText(c)
    local where = {}
    for _, place in ipairs({ { "bags", "bags" }, { "bank", "bank" }, { "mail", "mail" }, { "post", "mailed, on the way" } }) do
        local n = c[place[1]] or 0
        if n > 0 then where[#where + 1] = L[place[2]] .. " " .. n end
    end
    return table.concat(where, ", ")
end

local function HoldingTip(row, x)
    if x.header then
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:AddLine(x.name, 1, 1, 1)
        UI.TipWords(L["%s items worth %s"]:format(FT.Num(x.n), FT.Money(x.value)))
        GameTooltip:AddLine(x.closed and L["Click: open"] or L["Click: close"], 0.6, 0.64, 0.7)
        return GameTooltip:Show()
    end
    UI.TipItem(row, x.id)
    GameTooltip:AddLine(" ")
    -- (Update 81) what you paid, plainly
    local paidText = FT.PaidText and FT.PaidText(x.id)
    if paidText then GameTooltip:AddLine(paidText, 1, 0.82, 0, true) end
    local names = {}
    for name in pairs(x.chars) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do GameTooltip:AddDoubleLine(name, WhereText(x.chars[name]), 0.9, 0.9, 0.9, 0.6, 0.65, 0.7) end
    if x.reason then
        GameTooltip:AddLine(" ")
        UI.TipWords(x.reason, true)
    end
    -- (Update 69) the position: what it cost you, since then, days of demand, how to get out
    local lines = FT.PositionLines(FT.Position(x.id, x.qty))
    if #lines > 0 then GameTooltip:AddLine(" ") end
    for _, ln in ipairs(lines) do GameTooltip:AddDoubleLine(ln[1], ln[2], 0.6, 0.64, 0.7, 1, 1, 1) end
    GameTooltip:Show()
end

-- a group: open or closed; right-click an item: its menu ((Update 98) with "That wasn't a buy" when Wolf has buys
-- of it); a click: its page
local function HoldingClick(x, button, row)
    if x.header then
        local closed = Closed()
        closed[x.key] = (not closed[x.key]) or nil
        return T.RefreshList()
    end
    if button == "RightButton" and FT.Link then
        local p = FT.Paid(x.id)
        local forget = p and not p.manual and p.buys and p.buys[1] and { { L["That wasn't a buy: forget what Wolf says you paid"], function()
            FT.ForgetBuys(x.id)
            T.RefreshList()
        end } } or nil
        return FT.Link.Menu(x.id, row, forget)
    end
    if not UI.ItemClick(x.id) then FT.PeekItem(x.id) end
end

function T.Build(p)
    -- v0.50: the section bar top left, as on every Make gold and You page; the page's line beside it
    T.viewSeg = UI.GroupBar(p, "you")
    T.viewSeg:SetPoint("TOPLEFT", 12, -8)
    T.viewSeg:SetValue(state.view)
    -- (Update 69) Characters is a view of Holdings: what you hold by item, or by character
    T.byWho = UI.Segmented(p, { { "portfolio", L["By item"] }, { "chars", L["By character"] } }, function(v) T.SetView(v) end, 22)
    T.byWho:SetPoint("TOPRIGHT", -12, -8)
    T.sub = UI.WordWrap(UI.Text(p, 11, "dim"), false)
    T.sub:SetPoint("LEFT", T.viewSeg, "RIGHT", 14, 0)
    T.sub:SetPoint("RIGHT", T.byWho, "LEFT", -12, 0)
    T.sub:SetText(L["Bags, banks and mailboxes of your characters on this server, at auction house prices"])

    -- v0.42: where your gold sits (Today shows the worth and its moves), and beside it the table of what the chosen
    -- part holds
    local panel = UI.Panel(p)
    local cols = HoldColumns()
    T.header = UI.SortHeader(panel, cols, state, function() T.RefreshList() end)
    list = UI.List(panel, {
        rowHeight = 28, cols = cols,
        update = function(row, x)
            if not row.groupBg then
                row.groupBg = UI.Tex(row, "BACKGROUND", "bg2", 1)
                row.groupBg:SetAllPoints()
            end
            row.groupBg:SetShown(x.header == true)
            row.cells.name.icon:ClearAllPoints()
            if x.header then DrawGroup(row, x) else DrawHolding(row, x) end
        end,
        onClick = HoldingClick,
        onEnter = HoldingTip,
    })
    -- (95.5, Jay: "in the Holdings make List the default there, don't include Guide") Holdings is its table: no guide
    T.holdList = list
    list:SetPoint("TOPLEFT", T.header, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", -1, 4)
    list:SetEmptyText(L["Nothing priced yet. Open your bags and bank once per character."])
    T.BuildDonut(p)
    for _, x in ipairs({ T.donutBox, T.filter, T.showAll, panel }) do portfolioParts[#portfolioParts + 1] = x end
    T.BuildJournal(p)
    T.BuildChars(p)
    T.BuildSell(p)
    T.BuildFund(p)

    UI.OnSize(p, function()
        T.donutBox:ClearAllPoints()
        T.donutBox:SetPoint("TOPLEFT", 8, -38)
        T.donutBox:SetPoint("BOTTOMLEFT", 8, 8)
        T.donutBox:SetWidth(DONUT_W())
        if T.worth and T.rows then FT.Debounce("worthFit", 0.1, T.FillDonut) end
        T.showAll:ClearAllPoints()
        T.showAll:SetPoint("TOPRIGHT", -8, -38)
        T.filter:ClearAllPoints()
        T.filter:SetPoint("TOPLEFT", T.donutBox, "TOPRIGHT", 12, -6)
        T.filter:SetPoint("RIGHT", T.showAll, "LEFT", -10, 0)
        panel:ClearAllPoints()
        panel:SetPoint("TOPLEFT", T.donutBox, "TOPRIGHT", 10, -30)
        panel:SetPoint("BOTTOMRIGHT", -8, 8)
    end)
end

---------------------------------------------------------------------------
-- The deals journal (FT.Journal): what was bought and sold, and what it brought
---------------------------------------------------------------------------
local JSORT = {
    result = function(x) return x.result end, sold = function(x) return x.income end,
    bought = function(x) return x.spent end, expired = function(x) return x.expired + x.cancelled end,
}

---------------------------------------------------------------------------
-- Where your worth is (v0.57; a donut from v0.42 to v0.56): no ring to read - the total, then a row for each part,
-- biggest first: its gold and share, a bar of it behind the row, and its top items. What it is (herbs, ore, cloth,
-- leather, enchanting, consumables, gear, recipes), where it is (bags, bank, mail, on the AH) or how liquid it is
-- (sells today, this week, slow to sell - a fifth of a day's sales is what one seller can move - listed). A click
-- shows just that part in the table; again: everything.
---------------------------------------------------------------------------
DONUT_W = function() return (FT.Compact() and 320 or 360) + 16 * (tonumber(FT.S and FT.S.textSize) or 0) end
local WHAT = { { "herb", "Herbs", "up" }, { "ore", "Ore and stone", "orange" }, { "cloth", "Cloth", "purple" },
    { "leather", "Leather", "accent" }, { "enchant", "Enchanting", "blue" }, { "mats", "Other materials", "muted" },
    { "consum", "Consumables", "down" }, { "gear", "Gear", "text" }, { "recipe", "Recipes", "purple" }, { "other", "Other", "dim" } }
local WHERE = { { "bags", "Bags", "blue" }, { "bank", "Bank", "up" }, { "mail", "Mail", "purple" }, { "ah", "On the AH", "accent" } }
local LIQUID = { { "today", "Sells today", "up" }, { "week", "Sells this week", "blue" },
    { "slow", "Slow to sell", "orange" }, { "ah", "Listed on the AH", "accent" } }
local VIEWS = { what = WHAT, where = WHERE, liquid = LIQUID }
local MAX_PARTS = 7
local donutView, donutPick = "what", nil

local function Liquidity(id, qty)
    local rate = FT.Sales.Rate(id)
    local perDay = rate and rate.perDay or 0
    local days = qty / math.max(0.2, perDay * 0.2)
    if days <= 1 then return "today" elseif days <= 7 then return "week" end
    return "slow"
end

-- what an item is: by its class and subclass (the market's row, else the game's instant info)
local TRADE = { [9] = "herb", [7] = "ore", [5] = "cloth", [6] = "leather", [12] = "enchant" }
local kindCache = {}
local function WhatOf(id)
    if not id then return "other" end
    local k = kindCache[id]
    if k then return k end
    local r = FT.Market.Row(id)
    local cls, sub = r and r.cls, r and r.sub
    if not cls then
        local _, _, _, _, _, c, sc = FT.GetItemInfoInstant(id)
        cls, sub = c, sc
    end
    if cls == 7 then k = TRADE[sub] or "mats"
    elseif cls == 0 then k = "consum"
    elseif cls == 2 or cls == 4 then k = "gear"
    elseif cls == 9 then k = "recipe"
    elseif cls == 5 or cls == 3 then k = "mats"
    else k = "other" end
    if cls then kindCache[id] = k end
    return k
end

-- every row of the table split by where it is (a part of an item in each place), and your listed auctions
local function Pieces(rows)
    local out = {}
    for _, x in ipairs(rows) do
        local per = { bags = 0, bank = 0, mail = 0 }
        for _, c in pairs(x.chars or {}) do
            per.bags = per.bags + (c.bags or 0)
            per.bank = per.bank + (c.bank or 0)
            per.mail = per.mail + (c.mail or 0) + (c.post or 0)
        end
        for loc, n in pairs(per) do
            if n > 0 then out[#out + 1] = { row = x, loc = loc, qty = n, value = x.price * n } end
        end
    end
    for _, b in ipairs((FT.Owned.List())) do
        if b.itemID and not b.sold then
            local s = FT.An.Stats(b.itemID)
            if s.price then
                out[#out + 1] = { id = b.itemID, loc = "ah", qty = b.qty or 1, value = s.price * (b.qty or 1), stats = s }
            end
        end
    end
    return out
end

local function SliceOf(piece)
    if donutView == "where" then return piece.loc end
    if donutView == "what" then return WhatOf(piece.row and piece.row.id or piece.id) end
    if piece.loc == "ah" then return "ah" end
    return Liquidity(piece.row.id, piece.row.qty)
end

-- the parts as numbers: { key, label, color, value, share, top = { names } }, biggest first (the small ones in
-- "Other" when there are too many)
function T.WorthParts()
    local defs = VIEWS[donutView]
    local sums, items = {}, {}
    for _, piece in ipairs(Pieces(T.rows or {})) do
        local k = SliceOf(piece)
        sums[k] = (sums[k] or 0) + piece.value
        local id = piece.row and piece.row.id or piece.id
        items[k] = items[k] or {}
        items[k][id] = (items[k][id] or 0) + piece.value
    end
    local parts, total = {}, 0
    for _, d in ipairs(defs) do
        local v = sums[d[1]] or 0
        if v > 0 then
            local top = {}
            for id, iv in pairs(items[d[1]]) do top[#top + 1] = { id, iv } end
            table.sort(top, function(x, y) if x[2] ~= y[2] then return x[2] > y[2] end return x[1] < y[1] end)
            local names = {}
            for i = 1, math.min(3, #top) do names[i] = FT.Name(top[i][1]) or "?" end
            parts[#parts + 1] = { key = d[1], label = L[d[2]], color = d[3], value = v, top = names, n = #top }
            total = total + v
        end
    end
    table.sort(parts, function(x, y) return x.value > y.value end)
    for _, pt in ipairs(parts) do pt.share = total > 0 and pt.value / total or 0 end
    return parts, total
end

local function PartRow(box)
    local r = CreateFrame("Button", nil, box)
    r:SetHeight(UI.RowH(36))
    r.fill = UI.Tex(r, "BACKGROUND", "accent", 0.16)
    r.fill:SetPoint("TOPLEFT", 0, -1)
    r.fill:SetPoint("BOTTOMLEFT", 0, 1)
    r.hover = UI.Tex(r, "BORDER", "hl", 0.7)
    r.hover:SetAllPoints()
    r.hover:Hide()
    r.sw = UI.Tex(r, "ARTWORK", "accent", 1)
    r.sw:SetSize(4, UI.RowH(36) - 8)
    r.sw:SetPoint("LEFT", 2, 0)
    r.pct = UI.Text(r, 12, "muted", "RIGHT")
    r.pct:SetPoint("TOPRIGHT", -8, -5)
    r.pct:SetWidth(40)
    r.val = UI.Text(r, 13, "text", "RIGHT")
    r.val:SetPoint("RIGHT", r.pct, "LEFT", -6, 0)
    r.val:SetWidth(UI.RowH(78) + 8 * (tonumber(FT.S.textSize) or 0))
    r.label = UI.Text(r, 13, "text")
    r.label:SetPoint("TOPLEFT", 12, -5)
    r.label:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
    r.top = UI.Text(r, 10, "dim")
    r.top:SetPoint("BOTTOMLEFT", 12, 5)
    r.top:SetPoint("RIGHT", -8, 0)
    r:SetScript("OnEnter", function(self) self.hover:Show() end)
    r:SetScript("OnLeave", function(self) self.hover:Hide() end)
    r:SetScript("OnClick", function(self) if self.key then T.worth:Pick(self.key) end end)
    return r
end

function T.BuildDonut(p)
    local box = UI.Panel(p, "bg1", "line")
    T.donutBox = box
    box.seg = UI.Segmented(box, { { "what", L["What it is"] }, { "where", L["Where it is"] }, { "liquid", L["How liquid"], tip = L["Your things by how fast they turn into gold: sells today, sells this week, slow to sell, already listed."] } }, function(v)
        donutView, donutPick = v, nil
        T.FillDonut()
        T.RefreshList()
    end, 22)
    box.seg:SetPoint("TOPLEFT", 8, -8)
    box.seg:SetPoint("TOPRIGHT", -8, -8)
    box.seg:SetValue(donutView)
    box.total = UI.Text(box, 20, "text")
    box.total:SetPoint("TOPLEFT", 10, -40)
    box.sub = UI.Text(box, 11, "muted")
    box.sub:SetPoint("TOPLEFT", box.total, "BOTTOMLEFT", 1, -3)
    box.sub:SetPoint("RIGHT", box, "RIGHT", -10, 0)
    -- (v0.61) your listings someone undercut: a badge by the total, to Sell > My auctions
    box.undercut = UI.Button(box, "", 10, 20, "default", function() FT.Show("sell") end)
    box.undercut:SetPoint("TOPRIGHT", -10, -42)
    box.undercut:SetTip(L["Undercut"], L["Your listings someone listed cheaper since: My auctions has each one, and whether to wait or post it again."])
    box.parts = {}
    for i = 1, MAX_PARTS do
        local r = PartRow(box)
        r:SetPoint("TOPLEFT", 6, -40 - UI.Size(20) - UI.Size(11) - 16 - (i - 1) * (UI.RowH(36) + 3))
        r:SetPoint("RIGHT", box, "RIGHT", -6, 0)
        box.parts[i] = r
    end
    -- what the rows answer to (the old donut's Pick, for the table and the tests)
    T.worth = { picked = nil, byKey = {} }
    function T.worth:Pick(key)
        self.picked = (key and self.picked ~= key) and key or nil
        donutPick = self.picked
        T.FillDonut()
        T.RefreshList()
    end
    T.filter = UI.Text(p, 12, "text")
    T.showAll = UI.Button(p, L["Show everything"], 10, 22, "default", function() T.worth:Pick(nil) end)
    T.showAll:FitText(22)
end

function T.FillDonut()
    if not T.worth then return end
    local box = T.donutBox
    local gold = FT.Port.Gold() or 0
    local parts, total = T.WorthParts()
    -- the small ones together, past what fits in the box's height
    local top0 = 40 + UI.Size(20) + UI.Size(11) + 16
    local fit = MAX_PARTS
    local h = box:GetHeight()
    if h and h > top0 + 40 then fit = math.max(2, math.min(MAX_PARTS, math.floor((h - top0 - 4) / (UI.RowH(36) + 3)))) end
    if #parts > fit then
        local rest = { key = "rest", label = L["The rest"], color = "dim", value = 0, share = 0, top = {}, n = 0 }
        for i = fit, #parts do
            rest.value, rest.share = rest.value + parts[i].value, rest.share + parts[i].share
            rest.top[#rest.top + 1] = parts[i].label
            parts[i] = nil
        end
        parts[fit] = rest
    end
    T.worth.byKey, T.worth.parts = {}, parts
    for _, pt in ipairs(parts) do T.worth.byKey[pt.key] = pt end
    if donutPick and not T.worth.byKey[donutPick] then donutPick = nil end
    T.worth.picked = donutPick
    box.total:SetText(FT.Money(total + gold, "gold"))
    local under = 0
    if FT.Owned and FT.Owned.List then
        for _, a in ipairs((FT.Owned.List()) or {}) do if not a.sold and FT.Owned.Undercut(a) then under = under + 1 end end
    end
    -- (Update 69) undercuts are on the rows now: no badge
    box.undercut:SetShown(false)
    if false then
        box.undercut:SetLabel(FT.C("down", string.format(under == 1 and L["%d undercut"] or L["%d undercut"], under)))
        box.undercut:FitText(16)
    end
    UI.FitBits(box.sub, L["all you own"] .. FT.C("dim", "  ·  ") .. (gold > 0 and (FT.Money(gold, "gold") .. " " .. L["in coins"]) or L["no coins on you"]))
    for i, r in ipairs(box.parts) do
        local pt = parts[i]
        r:SetShown(pt ~= nil)
        if pt then
            r.key = pt.key ~= "rest" and pt.key or nil
            local c = UI.C[pt.color] or UI.C.text
            r.sw:SetColorTexture(c[1], c[2], c[3], 1)
            r.fill:SetColorTexture(c[1], c[2], c[3], donutPick == pt.key and 0.32 or 0.16)
            r.fill:SetWidth(math.max(2, (DONUT_W() - 28) * pt.share))
            r.label:SetText(pt.label)
            UI.SetTextColor(r.label, donutPick == pt.key and "accent" or "text")
            r.val:SetText(FT.Money(pt.value, "gold"))
            r.pct:SetText(string.format("%d%%", math.floor(pt.share * 100 + 0.5)))
            UI.FitBits(r.top, table.concat(pt.top, " · ") .. ((pt.n or 0) > 3 and (" · " .. string.format(L["+%d more"], pt.n - 3)) or ""))
        end
    end
    local sl = donutPick and T.worth.byKey[donutPick]
    T.showAll:SetShown(sl ~= nil)
    if sl then
        T.filter:SetText(FT.C("accent", sl.label) .. "  " .. FT.Money(sl.value, "gold") .. FT.C("dim", string.format("  ·  %d%%", math.floor(sl.share * 100 + 0.5))))
    else
        T.filter:SetText(L["Everything"] .. FT.C("dim", "  ·  " .. L["click a part to see just that"]))
    end
end

-- the table's rows for the chosen slice: the part of each item that's there (nil: every row whole)
function T.SliceRows(rows)
    if not donutPick then return rows end
    local out, byId = {}, {}
    for _, piece in ipairs(Pieces(rows)) do
        if SliceOf(piece) == donutPick then
            local base = piece.row
            if not base then
                local s = piece.stats
                local signal, strength, reason, label = FT.Port.HeldCall(piece.id, s)
                base = { id = piece.id, price = s.price, ch7 = s.ch7, stats = s, signal = signal, strength = strength, reason = reason, chars = {}, label = label }
            end
            local key = base.id
            local x = byId[key]
            if not x then
                x = {}
                for k, v in pairs(base) do x[k] = v end
                x.qty, x.value = 0, 0
                byId[key] = x
                out[#out + 1] = x
            end
            x.qty = x.qty + piece.qty
            x.value = x.value + piece.value
        end
    end
    return out
end

-- a gain green with "+", a loss red with "-" (0: grey)
local function Signed(c)
    if c == 0 then return FT.C("dim", "0") end
    return FT.C(c > 0 and "up" or "down", (c > 0 and "+" or "-") .. FT.Money(math.floor(math.abs(c)), "short"))
end

-- the period's start: today since midnight, or so many days back
local function PeriodStart()
    if state.period == 1 then return FT.DayStart(FT.Day()) end
    return time() - state.period * 86400
end

-- the trade that made the most (nil: none made anything)
local function BestTrade(rows)
    local best
    for _, r in ipairs(rows) do
        if r.id and r.result > 0 and (not best or r.result > best.result) then best = r end
    end
    return best
end

-- how many and for how much ("40 pcs  12g"; a dash for none)
local function QtyMoney(q, v)
    if q <= 0 and v <= 0 then return FT.C("dim", "—") end
    return FT.Num(q) .. FT.C("dim", " " .. L["pcs"] .. "  ") .. FT.Money(v, "short")
end

local JOURNAL_COLS = {
    { "name", "Item", "fill" }, { "bought", "Bought", 130, true }, { "sold", "Sold", 130, true }, { "avg", "Bought / sold at", 150 },
    { "result", "Result", 96, true }, { "expired", "Back unsold", 92, true },
}

local function DrawTrade(row, x)
    local c = row.cells
    c.name.icon:SetItem(x.id)
    c.name.text:SetText(x.id and FT.ItemText(x.id, 40) or FT.C("dim", L["an item not known by name"]))
    -- (Update 69) gathered in the period, not bought: how many were picked up
    local picked = x.bought == 0 and (x.picked or 0) > 0
    c.bought:SetText(picked and (FT.C("dim", L["picked up"] .. " ") .. FT.Num(x.picked)) or QtyMoney(x.bought, x.spent))
    c.sold:SetText(QtyMoney(x.sold, x.income))
    local function At(v) return v and FT.Money(v, "short") or "—" end
    c.avg:SetText((x.avgBuy or x.avgSell) and (At(x.avgBuy) .. FT.C("dim", " / ") .. At(x.avgSell)) or FT.C("dim", "—"))
    c.result:SetText(Signed(x.result))
    local back = x.expired + x.cancelled
    c.expired:SetText(back > 0 and FT.C("accent", FT.Num(back)) or FT.C("dim", "—"))
end

local function TradeTip(row, x)
    if x.id then UI.TipItem(row, x.id) else GameTooltip:SetOwner(row, "ANCHOR_RIGHT") end
    GameTooltip:AddLine(" ")
    if x.sold > 0 and x.bought == 0 then
        UI.TipWords(L["Sold, not bought at the auction house (crafted, farmed): its result is what it brought."], true)
    end
    if x.deposits > 0 then GameTooltip:AddLine(L["Deposits lost: %s"]:format(FT.Money(x.deposits)), 0.96, 0.6, 0.3, true) end
    if x.expired + x.cancelled > 0 then
        UI.TipWords(L["Came back unsold: %s expired, %s taken off"]:format(FT.Num(x.expired), FT.Num(x.cancelled)), true)
    end
    GameTooltip:Show()
end

function T.BuildJournal(p)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 0, -30)
    f:SetPoint("BOTTOMRIGHT")
    f:Hide()
    journal = f
    f.sort, f.desc = "result", true
    -- (Update 69) Trades' scoreboard: made from sales, on paper (what you hold, against what it cost you), the best
    -- trade, the result
    f.cards = {}
    for i, title in ipairs({ "Made from sales", "On paper", "Best trade", "Result" }) do
        f.cards[i] = UI.Stat(f, L[title])
        f.cards[i]:SetHeight(UI.RowH(64))
    end
    f.period = UI.Segmented(f, { { 1, L["Today"] }, { 7, L["7d"] }, { 30, L["30d"] }, { 90, L["90d"] } }, function(days)
        state.period = days
        T.RefreshJournal()
    end, 22)
    f.period:SetValue(state.period)
    -- (95.12, from Goonberg Terminal) your trades as one line in guild chat: only when you press it
    f.share = UI.Button(f, L["Share"], 10, 22, "default", function() T.ShareJournal() end)
    f.share:FitText(20)
    f.share:SetTip(L["Share"], L["Puts one line in guild chat: what your trades made over the period you picked, how many sold, and your best item. Nothing is sent unless you press it."])
    f.note = UI.WordWrap(UI.Text(f, 11, "dim"), false)
    f.note:SetText(L["From the auction house's letters, read when you open your mailbox; deposits of what you post here. The cut is taken off what sold."])
    f.panel = UI.Panel(f)
    local cols = {}
    for i, c in ipairs(JOURNAL_COLS) do
        cols[i] = { key = c[1], title = L[c[2]], width = c[3], sort = c[4] and c[1] or nil, justify = i > 1 and "RIGHT" or nil }
    end
    cols[1].make, cols[1].cellHeight = NameCell, 26
    f.header = UI.SortHeader(f.panel, cols, f, function() T.RefreshJournal() end)
    f.list = UI.List(f.panel, {
        rowHeight = 28, cols = cols,
        update = DrawTrade,
        onClick = function(x) if x.id and not UI.ItemClick(x.id) then FT.PeekItem(x.id) end end,
        onEnter = TradeTip,
    })
    f.list:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", -1, 4)
    UI.OnSize(f, function(self, w)
        local cw = (w - 16 - 3 * 8) / 4
        for i, c in ipairs(self.cards) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", 8 + (i - 1) * (cw + 8), -8)
            c:SetWidth(cw)
        end
        -- the period and Share on the right, the note on their line
        self.period:ClearAllPoints()
        self.period:SetPoint("TOPRIGHT", -8, -82)
        self.share:ClearAllPoints()
        self.share:SetPoint("RIGHT", self.period, "LEFT", -8, 0)
        self.note:ClearAllPoints()
        self.note:SetPoint("LEFT", self, "TOPLEFT", 12, -93)
        self.note:SetPoint("RIGHT", self.share, "LEFT", -12, 0)
        self.panel:ClearAllPoints()
        self.panel:SetPoint("TOPLEFT", 8, -110)
        self.panel:SetPoint("BOTTOMRIGHT", -8, 8)
    end)
end

-- (95.12) the line Share puts in guild chat: "Wolf - my trades, last 7 days: +1,234g on 56 sold - best: [item] +300g"
-- (under a gold: in silver)
local function ChatGold(c)
    c = math.abs(c)
    if c < 10000 then return math.floor(c / 100 + 0.5) .. "s" end
    return FT.Thousands(math.floor(c / 10000 + 0.5)) .. "g"
end

function T.JournalLine()
    local tot, rows = FT.Journal.Summary(PeriodStart())
    local best = BestTrade(rows)
    local span = state.period == 1 and L["today"] or L["last %d days"]:format(state.period)
    local line = L["Wolf - my trades, %s: %s%s on %s sold"]:format(span, tot.result >= 0 and "+" or "-", ChatGold(tot.result), FT.Num(tot.sold))
    if best then
        local link = select(2, FT.GetItemInfo(best.id)) or FT.Name(best.id) or ("item " .. best.id)
        line = line .. " - " .. L["best: %s +%s"]:format(link, ChatGold(best.result))
    end
    return line, tot
end

function T.ShareJournal()
    if not (IsInGuild and IsInGuild()) then return FT.Tell(L["You're not in a guild: nothing was sent."]) end
    local line, tot = T.JournalLine()
    if (tot.sold or 0) == 0 then return FT.Tell(L["Nothing sold in that period yet: nothing was sent."]) end
    SendChatMessage(line, "GUILD")
end

-- (Update 69) what you gathered in the period is a row too (two weeks of loot are kept): worth a gold or more
local function WithGathered(rows)
    local byID = {}
    for _, r in ipairs(rows) do if r.id then byID[r.id] = r end end
    local days = state.period == 1 and 1 or math.min(state.period, 14)
    for id, n in pairs(FT.Eye and FT.Eye.Looted and FT.Eye.Looted(days) or {}) do
        local r = byID[id]
        if not r and (FT.Worth(id) or 0) * n >= 10000 then
            r = { id = id, sold = 0, income = 0, bought = 0, spent = 0, expired = 0, cancelled = 0, deposits = 0, result = 0 }
            rows[#rows + 1] = r
            byID[id] = r
        end
        if r then r.picked = n end
    end
end

-- on paper: what you hold now against what it cost you (bought, or worth when picked up)
local function OnPaper()
    local paper = 0
    for id, h in pairs(FT.Port.Holdings()) do
        local pos = (h.total or 0) > 0 and FT.Position(id, h.total)
        if pos and pos.gain and not pos.seeded then paper = paper + pos.gain end
    end
    return paper
end

function T.RefreshJournal()
    local f = journal
    if not (f and f:IsShown()) then return end
    local tot, rows = FT.Journal.Summary(PeriodStart())
    WithGathered(rows)
    local best = BestTrade(rows)
    f.cards[1]:Set(FT.Money(tot.income, "short"), L["%s pcs, the cut %s"]:format(FT.Num(tot.sold), FT.Money(tot.cut, "short")))
    f.cards[2]:Set(Signed(OnPaper()), L["what you hold, since you got it"])
    f.cards[3]:Set(best and FT.C("up", "+" .. FT.Money(best.result, "short")) or FT.C("dim", "—"),
        best and FT.ItemText(best.id, 24) or L["no trade with a profit yet"])
    f.cards[4]:Set(Signed(tot.result), L["back unsold: %s expired, %s taken off"]:format(FT.Num(tot.expired), FT.Num(tot.cancelled)))
    UI.SortRows(rows, JSORT[f.sort] or JSORT.result, f.desc, function(x) return x.id or 0 end)
    f.list:SetEmptyText(FT.Journal.Empty() and L["The journal fills from the auction house's letters: open your mailbox. What you post here writes its deposit."]
        or L["Nothing in this period."])
    f.list:SetItems(rows, true)
end

function T.View() return state.view end

-- what each view is, in a line under the bar
local VIEW_LINES = {
    portfolio = "Bags, banks and mailboxes of your characters on this server, at auction house prices",
    fund = "Everything you hold as a fund sees it: what kind of position, what you paid, the plan to get out",
    journal = "What you bought and sold at the auction house, and what it brought",
    chars = "Every character on this server: gold, what it holds, when it was last seen",
    sell = "Everything you own and the best way to turn each into gold",
}

function T.SetView(view)
    state.view = view
    if T.viewSeg then T.viewSeg:SetValue(view) end
    if view == "sessions" then
        FT.ShowSub("you", "sessions")
        return
    end
    if FT.GroupShows and view ~= "sell" then FT.GroupShows("you", view == "chars" and "portfolio" or view) end
    if T.byWho then
        T.byWho:SetShown(view == "portfolio" or view == "chars")
        T.byWho:SetValue(view == "chars" and "chars" or "portfolio")
    end
    -- each view's frame shown alone (the Portfolio view: its parts), and its line under the bar
    local frames = { journal = journal, chars = charsView, sell = sellView, fund = fundView }
    for key, frame in pairs(frames) do frame:SetShown(key == view) end
    for _, x in ipairs(portfolioParts) do x:SetShown(frames[view] == nil) end
    UI.FitSize(T.sub, L[VIEW_LINES[view] or VIEW_LINES.portfolio], 11, 2)
    T.Refresh()
end

---------------------------------------------------------------------------
-- Characters (FT.Port.Characters): your bank alt and every other character, with how fresh its numbers are
---------------------------------------------------------------------------
local function AgeText(t)
    if not t then return FT.C("down", L["never"]) end
    local days = (time() - t) / 86400
    local text = FT.Ago(t)
    return days >= STALE_DAYS and FT.C("accent", text) or text
end

function T.BuildChars(p)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 0, -30)
    f:SetPoint("BOTTOMRIGHT", 0, 0)
    f:Hide()
    charsView = f
    f.note = UI.Text(f, 11, "dim")
    f.note:SetPoint("TOPLEFT", 12, -12)
    f.note:SetPoint("RIGHT", -12, 0)
    if f.note.SetWordWrap then f.note:SetWordWrap(false) end
    local panel = UI.Panel(f, "bg1", "line")
    panel:SetPoint("TOPLEFT", 8, -34)
    panel:SetPoint("BOTTOMRIGHT", -8, 8)
    local cols = {
        { key = "name", title = L["Character"], width = "fill" },
        { key = "gold", title = L["Gold"], width = 110, justify = "RIGHT" },
        { key = "worth", title = L["Items"], width = 110, justify = "RIGHT" },
        { key = "total", title = L["Total"], width = 110, justify = "RIGHT" },
        { key = "bank", title = L["Bank seen"], width = 110, justify = "RIGHT" },
        { key = "mail", title = L["Mail seen"], width = 110, justify = "RIGHT" },
    }
    f.header = UI.Header(panel, cols, function() end)
    f.header:SetPoint("TOPLEFT", 1, -1)
    f.header:SetPoint("TOPRIGHT", -1, -1)
    f.list = UI.List(panel, {
        rowHeight = 28, cols = cols,
        update = function(row, x)
            local color = x.classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[x.classFile]
            local name = color and ("|c" .. color.colorStr .. x.name .. "|r") or x.name
            row.cells.name:SetText(name .. (x.current and FT.C("dim", "  " .. L["(this one)"]) or ""))
            row.cells.gold:SetText(FT.Money(x.gold, "short"))
            row.cells.worth:SetText(FT.Money(math.floor(x.worth), "short"))
            row.cells.total:SetText(FT.Money(math.floor(x.total), "short"))
            row.cells.bank:SetText(AgeText(x.bankT))
            row.cells.mail:SetText(AgeText(x.mailT))
        end,
        -- (Update 87) a character leads to its professions: hover for them, click for their cards
        onEnter = function(row, x)
            local c = FT.db.chars[x.guid]
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(x.name, 1, 1, 1)
            local profs = c and type(c.profs) == "table" and c.profs or {}
            local any = false
            for p, n in pairs(profs) do
                if FT.Link and FT.Link.PROF_ICON[p] then
                    any = true
                    GameTooltip:AddDoubleLine(L[p] or p, tostring(n), 0.85, 0.87, 0.9, 1, 1, 1)
                end
            end
            if not any then GameTooltip:AddLine(L["Professions: read when it opens its profession windows."], 0.6, 0.64, 0.7, true)
            else GameTooltip:AddLine(L["Click: its professions' cards"], 0.6, 0.64, 0.7) end
            GameTooltip:Show()
        end,
        onClick = function(x, button, row)
            local c = FT.db.chars[x.guid]
            local items = { { x.name } }
            for p, n in pairs(c and type(c.profs) == "table" and c.profs or {}) do
                if FT.Link and FT.Link.PROF_ICON[p] then
                    items[#items + 1] = { string.format("%s  %s", L[p] or p, FT.C("dim", tostring(n))), function() FT.Link.Open("prof", p) end }
                end
            end
            if #items > 1 then FT.ShowMenu(row, items) end
        end,
    })
    f.list:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", -1, 4)
    f.list:SetEmptyText(L["No characters yet."])
end

function T.RefreshChars()
    if not charsView then return end
    local list = FT.Port.Characters()
    local old = {}
    for _, x in ipairs(list) do
        if not x.current and (not x.bankT or time() - x.bankT >= STALE_DAYS * 86400) then old[#old + 1] = x.name end
    end
    if #old > 0 then
        charsView.note:SetText(FT.C("accent", string.format(L["Out of date: %s. Log in and open the bank and mailbox to count what they hold."], table.concat(old, ", "))))
    else
        charsView.note:SetText(L["A character counts from its own logins: open its bank and mailbox now and then."])
    end
    charsView.list:SetItems(list, true)
end

FT.On("FT_JOURNAL_CHANGED", function() T.RefreshJournal() end)

-- the holdings under their groups (the most valuable group first; a closed one: its header alone), sorted
-- within them by the chosen column
function T.RefreshList()
    local rows = T.SliceRows and T.SliceRows(T.rows or {}) or (T.rows or {})
    UI.SortRows(rows, SORT_GET[state.sort] or SORT_GET.value, state.desc, function(x) return x.id end)
    local groups, heads = {}, {}
    for _, x in ipairs(rows) do
        local key = FT.Port.Group(x.id)
        local h = groups[key]
        if not h then
            h = { header = true, key = key, name = L[GROUPS[key]], n = 0, value = 0, toSell = 0, items = {} }
            groups[key] = h
            heads[#heads + 1] = h
        end
        h.n, h.value = h.n + 1, h.value + (x.value or 0)
        if x.signal == "SELL" or x.signal == "TRIM" then h.toSell = h.toSell + 1 end
        h.items[#h.items + 1] = x
    end
    table.sort(heads, function(a, b) return a.value > b.value end)
    local out, closed = {}, Closed()
    for _, h in ipairs(heads) do
        h.closed = closed[h.key] and true or false
        out[#out + 1] = h
        if not h.closed then
            for _, x in ipairs(h.items) do out[#out + 1] = x end
        end
    end
    list:SetItems(out, true)
end

---------------------------------------------------------------------------
-- Sell yours (FT.Tabs.signals.SellYours): each thing you own and what to do with it - vendor it, sell it here,
-- carry it to the other house or HODL; how many to list at once
---------------------------------------------------------------------------
function T.BuildSell(p)
    local M = FT.Tabs.signals
    local f = M.ListView(p, function(x, button, row)
        -- (Update 81) a pile's plan: right-click puts today's crafts into Production. (Update 87) it's the first line
        -- of the item menu
        if button == "RightButton" then
            local extras
            if x.plan and FT.SellDown then
                extras = { { L["Put today's crafts into Production"], function()
                    local n = FT.SellDown.ToProduction(x.plan)
                    -- (Update 85) Mass craft is Make gold's: it opens there, and that says it (no chat line)
                    if n > 0 then FT.ShowSub("make", "mass") end
                end } }
            end
            if FT.Link then FT.Link.Menu(x.id, row, extras) end
            return
        end
        if UI.ItemClick(x.id) then return end
        FT.PeekItem(x.id)
    end, function(row, x)
        UI.TipItem(row, x.id)
        if x.why then
            GameTooltip:AddLine(" ")
            UI.TipWords(x.why, true)
            GameTooltip:Show()
        end
    end, true)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", 8, -36)
    f:SetPoint("BOTTOMRIGHT", -8, 8)
    f.hint:SetText(L["Sell it in Auctionator: this tells you where, at what and how many. A character counts once it has logged in and opened its bank and mailbox."])
    f.list:SetEmptyText(L["Nothing priced yet. Log in each character once and open its bags, bank and mailbox."])
    sellView = f
end

---------------------------------------------------------------------------
-- (Update 96) The Book (FT.Fund, Portfolio.lua): every position as a fund sees it - its kind, what you paid, the plan to
-- get out, how long you've held it, what to watch - under your mandate, the drawdown guard and the monthly letter
---------------------------------------------------------------------------
function T.BuildFund(p)
    local M = FT.Tabs.signals
    local f = M.ListView(p, function(x, button, row)
        if button == "RightButton" then if FT.Link then FT.Link.Menu(x.id, row) end return end
        if UI.ItemClick(x.id) then return end
        FT.PeekItem(x.id)
    end, function(row, x)
        UI.TipItem(row, x.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(x.kindName, 1, 0.82, 0)
        if x.why then UI.TipWords(x.why, true) end
        if x.plan then UI.TipWords(L["Plan"] .. ": " .. x.plan, true) end
        for _, fl in ipairs(x.flags or {}) do GameTooltip:AddLine(fl, 1, 0.6, 0.2, true) end
        GameTooltip:Show()
    end, true)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", 8, -36)
    f:SetPoint("BOTTOMRIGHT", -8, 8)
    local opts = {}
    for _, k in ipairs({ "steady", "balanced", "aggressive" }) do
        opts[#opts + 1] = { k, L[FT.Fund.MANDATES[k].name], tip = L[FT.Fund.MANDATES[k].what] }
    end
    f.mandate = UI.Segmented(f, opts, function(v)
        FT.S.mandate = v
        FT.Fire("FT_INVENTORY_CHANGED")
        T.RefreshFund()
    end, 22)
    f.mandate:SetPoint("TOPLEFT", 0, -2)
    f.letter = UI.Button(f, L["The letter"], 10, 22, "default", function() FT.Fund.ShowLetter() end)
    f.letter:FitText(20)
    f.letter:SetPoint("LEFT", f.mandate, "RIGHT", 10, 0)
    f.letter:SetTip(L["The letter"], L["Your month in a few lines: how what you own did against the market, what worked and what didn't, Wolf's record, what's coming."])
    f.resume = UI.Button(f, L["Go on anyway"], 10, 22, "default", function() FT.Fund.Resume(); T.RefreshFund() end)
    f.resume:FitText(20)
    f.resume:SetPoint("LEFT", f.letter, "RIGHT", 10, 0)
    f.resume:SetTip(L["Go on anyway"], L["Wolf held back new buys because what you own fell far under its peak. This brings them back until your next peak."])
    f.resume:Hide()
    f.list:SetEmptyText(L["Nothing held yet. Log in each character once and open its bags, bank and mailbox."])
    fundView = f
end

-- (Update 97, Jay: "the paid is fake... I farmed all of it") what a position cost, said by how it was got: "paid"
-- only for auction buys; farmed stock is its worth when looted, stock from before Wolf its worth the first day seen
function T.GotText(x)
    if not (x and x.paid and x.pct) then return nil end
    local money = FT.Money(math.floor(x.paid), "short")
    local pct = " " .. FT.C(x.pct >= 0 and "up" or "down", FT.Pct(x.pct))
    local bought, other = x.bought or 0, (x.picked or 0) > 0 or x.seeded
    if bought > 0 and not other then return string.format(L["paid %s"], money) .. pct end
    if bought > 0 then
        return string.format(L["paid %s each for %s, the rest farmed"], FT.Money(math.floor(x.boughtEach or x.paid), "short"), FT.Num(bought))
            .. FT.C("dim", " · " .. string.format(L["%s each over all"], money)) .. pct
    end
    if (x.picked or 0) > 0 then return string.format(L["farmed: worth %s when you got it"], money) .. pct end
    return string.format(L["worth %s when Wolf first saw it"], money) .. pct
end

function T.RefreshFund()
    if not (fundView and fundView:IsShown()) then return end
    local F = FT.Fund
    local pos, worth = F.Positions()
    local rows = {}
    for _, x in ipairs(pos) do
        local bits = { FT.C("accent", x.kindName) }
        local got = T.GotText(x)
        if got then bits[#bits + 1] = got end
        if x.plan then bits[#bits + 1] = x.plan end
        if x.days and x.days >= 1 then bits[#bits + 1] = string.format(x.days == 1 and L["%d day"] or L["%d days"], x.days) end
        if x.flags[1] then bits[#bits + 1] = FT.C("orange", "! " .. x.flags[1]) end
        rows[#rows + 1] = { id = x.id, qty = x.qty, kindName = x.kindName, plan = x.plan, flags = x.flags, why = x.reason,
            reason = table.concat(bits, FT.C("dim", "  ·  ")), fit = true, value = FT.C("up", FT.Money(math.floor(x.value), "short")),
            signal = x.signal, label = x.label, sortV = x.value }
    end
    local m = F.Mandate()
    fundView.mandate:SetValue(m)
    local g, dd, peak = F.Guard()
    fundView.resume:SetShown(g == "stop")
    local head = string.format(L["%d positions, %s with your gold"], #rows, FT.Money(math.floor(worth), "short"))
    fundView.count:SetText(head)
    local hint
    if g == "stop" then
        hint = FT.C("down", string.format(L["%s under your peak of %s: Wolf holds back new buys until it recovers."], FT.Pct(dd):gsub("^%+", ""), FT.Money(math.floor(peak), "short")))
    elseif g == "warn" then
        hint = FT.C("orange", string.format(L["%s under your peak of %s: trim the positions marked Rethink first."], FT.Pct(dd):gsub("^%+", ""), FT.Money(math.floor(peak), "short")))
    else
        hint = (FT.Trust and FT.Trust.Line and FT.Trust.Line()) or L["Each position's plan comes from what you paid and your mandate; Wolf's own buys get Wolf's exit."]
    end
    UI.FitBits(fundView.hint, hint)
    fundView.list:SetItems(rows, true)
end

function T.RefreshSell()
    if not (sellView and sellView:IsShown()) then return end
    local list = FT.Tabs.signals.SellYours()
    local total = 0
    for _, x in ipairs(list) do total = total + x.sortV end
    sellView.count:SetText(#list > 0 and string.format(L["%d items, worth %s"], #list, FT.Money(math.floor(total), "short")) or "")
    sellView.list:SetItems(list, true)
end

function T.Refresh()
    if state.view == "fund" then return T.RefreshFund() end
    if state.view == "journal" then return T.RefreshJournal() end
    if state.view == "chars" then return T.RefreshChars() end
    if state.view == "sell" then return T.RefreshSell() end
    T.rows, T.total = FT.Port.Rows()
    T.FillDonut()
    T.RefreshList()
end

T.OnShow = T.Refresh

-- loot, mail, a buy, a listing, gold: Holdings follows while it's open (once things settle: crafting holds it off)
local function Follow()
    if list and list:IsVisible() and state.view == "portfolio" then FT.Debounce("youFollow", 1, T.Refresh) end
end
FT.On("FT_INVENTORY_CHANGED", Follow)
FT.On("FT_OWNED_CHANGED", Follow)
FT.On("PLAYER_MONEY", Follow)

-- item names and colours arrived: the rows on screen show them
function T.OnItems()
    if list then list:Refresh() end
    if journal and journal:IsShown() then journal.list:Refresh() end
end

---------------------------------------------------------------------------
-- The Sessions page (FT.Session): start and stop a session, your runs by gold an hour
---------------------------------------------------------------------------
local ST = {}
local openSess = {} -- the sessions opened, by their start time
FT.Tabs.sessions = ST
local sessView

function ST.Build(p)
    -- v0.50: the section bar top left, as on every Make gold and You page
    ST.bar = UI.GroupBar(p, "you") -- (Update 84) Your runs: back with what you own
    ST.bar:SetPoint("TOPLEFT", 12, -8)
    local sub = UI.Text(p, 11, "dim")
    sub:SetPoint("LEFT", ST.bar, "RIGHT", 14, 0)
    sub:SetPoint("RIGHT", p, "RIGHT", -12, 0)
    if sub.SetWordWrap then sub:SetWordWrap(false) end
    sub:SetText(L["Your farming runs: what you looted, what it's worth now, gold an hour"])
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 0, -30)
    f:SetPoint("BOTTOMRIGHT", 0, 0)
    sessView = f
    f.toggle = UI.Button(f, L["Start a session"], 10, 24, "primary", function()
        if FT.Session.Current() then FT.Session.Stop() else FT.Session.Start() end
    end)
    f.toggle:FitText(24)
    f.toggle:SetPoint("TOPLEFT", 10, -8)
    f.note = UI.Text(f, 11, "dim")
    f.note:SetPoint("LEFT", f.toggle, "RIGHT", 12, 0)
    f.note:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    if f.note.SetWordWrap then f.note:SetWordWrap(false) end
    -- (Update 72) your week of farming at a glance: two lines over the list
    f.stats = UI.Panel(f, "bg1", "line")
    f.stats:SetPoint("TOPLEFT", 8, -40)
    f.stats:SetPoint("TOPRIGHT", -8, -40)
    f.stats:SetHeight(UI.RowH(48))
    f.stats.line1 = UI.Text(f.stats, 12, "text")
    f.stats.line1:SetPoint("TOPLEFT", 10, -8)
    f.stats.line1:SetPoint("RIGHT", -10, 0)
    f.stats.line2 = UI.Text(f.stats, 11, "dim")
    f.stats.line2:SetPoint("TOPLEFT", f.stats.line1, "BOTTOMLEFT", 0, -6)
    f.stats.line2:SetPoint("RIGHT", -10, 0)
    local panel = UI.Panel(f, "bg1", "line")
    panel:SetPoint("TOPLEFT", f.stats, "BOTTOMLEFT", 0, -8)
    panel:SetPoint("BOTTOMRIGHT", -8, 8)
    local cols = {
        { key = "name", title = L["Session"], width = "fill" },
        { key = "when", title = L["When"], width = 100, justify = "RIGHT" },
        { key = "time", title = L["Time"], width = 90, justify = "RIGHT" },
        { key = "worth", title = L["Worth"], width = 100, justify = "RIGHT" },
        { key = "rate", title = L["Per hour"], width = 100, justify = "RIGHT" },
    }
    f.header = UI.Header(panel, cols, function() end)
    f.header:SetPoint("TOPLEFT", 1, -1)
    f.header:SetPoint("TOPRIGHT", -1, -1)
    f.list = UI.List(panel, {
        rowHeight = 24, cols = cols,
        update = function(row, x)
            local c = row.cells
            if not row.openBg then
                row.openBg = UI.Tex(row, "BACKGROUND", "bg2", 1)
                row.openBg:SetAllPoints()
            end
            row.openBg:SetShown(x.session ~= nil and openSess[x.session.start] == true)
            if x.session then
                local s = x.session
                local rate = (s.secs or 0) >= 600 and (s.worth or 0) / s.secs * 3600 or nil
                local mark = openSess[s.start] and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"
                c.name:SetText("|T" .. mark .. ":14|t  " .. (s.name or s.zone or "?"))
                c.when:SetText(FT.C("dim", FT.TimeOfDay(s.start or s.stop)))
                c.time:SetText(FT.Duration(s.secs))
                c.worth:SetText(FT.Money(s.worth or 0, "gold"))
                c.rate:SetText(rate and FT.C("up", FT.Money(math.floor(rate), "short")) or "")
            elseif x.head then
                -- the columns of what was found
                c.name:SetText(FT.C("dim", "      " .. L["Found"]))
                c.when:SetText(FT.C("dim", L["Qty"]))
                c.time:SetText(FT.C("dim", L["Then"]))
                c.worth:SetText(FT.C("dim", L["Now"]))
                c.rate:SetText(FT.C("dim", L["Change"]))
            elseif x.id then
                local _, _, icon = FT.Item(x.id)
                c.name:SetText("      |T" .. (icon or 134400) .. ":14|t " .. FT.ItemText(x.id, 30))
                c.when:SetText(FT.Num(x.qty))
                c.time:SetText(x.thenUnit and FT.Money(math.floor(x.thenUnit), "short") or FT.C("dim", "—"))
                local ch = (x.thenUnit and x.thenUnit > 0) and (x.nowUnit / x.thenUnit - 1) or nil
                c.worth:SetText(FT.Money(math.floor(x.nowUnit), "short") .. (ch and ("  " .. FT.Pct(ch)) or ""))
                -- what the stack gained or lost since it was found (no price then: nothing to compare)
                if x.thenTotal then
                    local diff = math.floor(x.nowUnit * x.qty - x.thenTotal)
                    c.rate:SetText(diff == 0 and FT.C("dim", "0") or FT.C(diff > 0 and "up" or "down", (diff > 0 and "+" or "-") .. FT.Money(math.abs(diff), "short")))
                else
                    c.rate:SetText(FT.C("dim", "—"))
                end
            else
                -- a line of text: gold looted, more items, its worth today
                c.name:SetText(FT.C("dim", "      " .. (x.text or "")))
                c.when:SetText("")
                c.time:SetText("")
                c.worth:SetText("")
                c.rate:SetText(x.value and FT.Money(x.value, "short") or "")
            end
        end,
        onClick = function(x, button)
            if x.session and button == "RightButton" then
                ST.Menu(x.session)
            elseif x.session then
                ST.Toggle(x.session)
            elseif x.id and not UI.ItemClick(x.id) then
                FT.PeekItem(x.id)
            end
        end,
        onEnter = function(row, x)
            if x.id then UI.TipItem(row, x.id) return end
            if not x.session then return end
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(x.session.name or x.session.zone or "?", 1, 1, 1)
            GameTooltip:AddLine((openSess[x.session.start] and L["Click: close"] or L["Click: what you found"]) .. "  ·  " .. L["Right-click: rename or delete"], 0.6, 0.64, 0.7)
            GameTooltip:Show()
        end,
    })
    f.list:SetPoint("TOPLEFT", f.header, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", -1, 4)
    f.list:SetEmptyText(L["No sessions yet. Start one before a farming run (here, or right-click the minimap button): everything you loot counts."])
end

-- right-click on a session: rename it, or delete it (asked first)
function ST.Menu(s)
    FT.ShowMenu(nil, {
        { s.name or s.zone or "?", nil, "dim" },
        { L["Rename"], function()
            UI.Confirm({ title = L["Rename the session"], text = L["Its new name (empty: its zone and length):"], input = s.name or "",
                ok = L["Rename"], onOK = function(name) FT.Session.Rename(s, name) end })
        end },
        { L["Delete"], function()
            UI.Confirm({ title = L["Delete this session?"], text = string.format(L["%s, %s. It can't be brought back."], s.name or s.zone or "?",
                FT.Money(s.worth or 0, "short")), ok = L["Delete"], okStyle = "down", onOK = function() FT.Session.Delete(s) end })
        end, "down" },
    })
end

-- a session opened or closed: what was found in it under its row
function ST.Toggle(s)
    openSess[s.start] = (not openSess[s.start]) or nil
    ST.Refresh()
end

function ST.Refresh()
    if not sessView then return end
    local cur = FT.Session.Current()
    sessView.toggle:SetLabel(cur and L["Stop the session"] or L["Start a session"])
    sessView.toggle:FitText(24)
    local usual = FT.Session.UsualPerHour()
    if cur then
        local sum = FT.Session.Summary(cur)
        sessView.note:SetText(string.format(L["Running: %s so far, %s an hour."], FT.Money(math.floor(sum.worth), "short"),
            sum.perHour and FT.Money(math.floor(sum.perHour), "short") or "..."))
    else
        sessView.note:SetText(usual and string.format(L["Your usual: %s an hour."], FT.Money(math.floor(usual), "short")) or "")
    end
    -- (Update 72) the week at a glance
    local st = FT.Session.Stats(7)
    if st then
        local dot = FT.C("dim", "  ·  ")
        UI.FitBits(sessView.stats.line1, FT.C("accent", L["Your week"]) .. dot .. string.format(L["%s farming"], FT.Duration(st.secs)) .. dot
            .. FT.Money(math.floor(st.worth), "gold") .. (st.perHour and (dot .. string.format(L["%s an hour"], FT.Money(math.floor(st.perHour), "gold"))) or "")
            .. dot .. string.format(L["%d sessions"], st.n))
        local bits = {}
        local all = st.dungeonSecs + st.worldSecs
        if all > 0 then
            local d = math.floor(st.dungeonSecs / all * 100 + 0.5)
            bits[#bits + 1] = d >= 99 and L["all in dungeons"] or d <= 1 and L["all out in the world"]
                or string.format(L["%d%% out in the world, %d%% in dungeons"], 100 - d, d)
        end
        local topKind, topSecs
        for k, secs in pairs(st.kinds) do if not topSecs or secs > topSecs then topKind, topSecs = k, secs end end
        if topKind and all > 0 then bits[#bits + 1] = string.format(L["mostly %s (%d%%)"], L[topKind], math.floor(topSecs / all * 100 + 0.5)) end
        if st.best then bits[#bits + 1] = string.format(L["best: %s, %s an hour"], st.best.name or st.best.zone or "?", FT.Money(math.floor(st.bestRate), "gold")) end
        if st.top and st.top.value > 0 then bits[#bits + 1] = string.format(L["top find: %s x%s"], FT.ItemText(st.top.id, 24), FT.Num(st.top.qty)) end
        UI.FitBits(sessView.stats.line2, table.concat(bits, FT.C("dim", "  ·  ")))
    else
        sessView.stats.line1:SetText(FT.C("accent", L["Your week"]) .. FT.C("dim", "  ·  " .. L["no sessions yet: go farm something, it tracks itself"]))
        sessView.stats.line2:SetText("")
    end
    local list = {}
    for _, s in ipairs(FT.Session.List()) do
        list[#list + 1] = { session = s }
        if openSess[s.start] then
            -- what was found: how many, worth each then (new sessions) and now, the most valuable first
            local found = {}
            for id, qty in pairs(s.items or {}) do
                local nowUnit = FT.Session.UnitValue(id) or 0
                local thenTotal = s.found and s.found[id]
                found[#found + 1] = { id = id, qty = qty, nowUnit = nowUnit, thenTotal = thenTotal,
                    thenUnit = thenTotal and qty > 0 and thenTotal / qty or nil, sortV = thenTotal or nowUnit * qty }
            end
            table.sort(found, function(a, b) return a.sortV > b.sortV end)
            if #found > 0 then list[#list + 1] = { head = true } end
            for i, it in ipairs(found) do
                if i > 15 then
                    list[#list + 1] = { text = string.format(L["%d more"], #found - 15) }
                    break
                end
                list[#list + 1] = it
            end
            if (s.money or 0) > 0 then list[#list + 1] = { text = L["Gold looted"], value = s.money } end
            local sum = FT.Session.Summary(s)
            list[#list + 1] = { text = string.format(L["Worth %s at today's prices"], FT.Money(math.floor(sum.worth), "short"))
                .. ((s.found == nil) and ("  ·  " .. L["prices when found are kept from this update on"]) or "") }
        end
    end
    sessView.list:SetItems(list, true)
end
FT.On("FT_SESSION_CHANGED", function() if sessView and sessView:IsVisible() then ST.Refresh() end end)
ST.OnShow = ST.Refresh

