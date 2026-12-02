-- Wolf: the item card (Update 84; this file was the last of 80.1's spares).
local _, FT = ...
local UI = FT.UI
local L = FT.L

---------------------------------------------------------------------------
-- (Update 84, Jay's pick: the web) A click on an item anywhere but Market opens its card, docked to the right of
-- Wolf's window instead of throwing you onto the Market page. At the top, the item's web: the item in the middle and
-- what it crafts into around it, joined by lines that thicken with the gold each craft earns per unit over selling it
-- raw (for something crafted: what it's made from). A node is a click: the card walks to that item, with a back arrow.
-- Under the web, the mini market: price, today, the week's range, the call, who buys it, what you hold and paid.
-- Open in Market for the full page. Esc, the X or another tab closes it.
---------------------------------------------------------------------------
local C = {}
FT.ItemCard = C

local W, WEB_H, NODE_W = 360, 250, 92
local MAX_NODES = 6
local card, history = nil, {}

local function Money(v) return v and FT.Money(math.floor(v + 0.5), "short") or FT.C("dim", "—") end

-- who buys it, in a few plain words (nil: nothing Wolf knows of)
function C.Who(id)
    local who = {}
    local B = FT.Brain
    local imp = B and B.Importance and B.Importance(id, nil)
    local seen = {}
    local WORD = { raid = L["raiders"], input = L["raid potions"], tier = L["raid crafts"], turnin = L["reputation grinders"],
        crate = L["crate fillers"] }
    for _, t in ipairs(imp and imp.tags or {}) do
        local w = WORD[t]
        if w and not seen[w] then seen[w] = true; who[#who + 1] = w end
    end
    local em = FT.RAID_ENCHANT_MATS and FT.RAID_ENCHANT_MATS[id]
    if em or (FT.RAID_ENCHANT_FORMULAS and FT.RAID_ENCHANT_FORMULAS[id]) then who[#who + 1] = L["raid enchants"] end
    local profs = B and B.Profs and B.Profs(id) or {}
    local names = {}
    for p in pairs(profs) do names[#names + 1] = L[p] or p end
    table.sort(names)
    if #names > 0 then who[#who + 1] = string.format(L["levelers (%s)"], table.concat(names, ", ", 1, math.min(2, #names))) end
    local teaches = FT.Web and FT.Web.Teaches and FT.Web.Teaches(id)
    if teaches then who[#who + 1] = string.format(L["crafters of %s"], FT.Name(teaches) or "?") end
    if #who == 0 then return nil end
    return table.concat(who, "  ·  ")
end

-- the web around it: { center, nodes = { {id, top (name), sub (the gain or the amount), w (line weight 1-4)} }, title }
function C.Web(id)
    local nodes = {}
    local uses, raw = FT.Craft.BestUse(id)
    if uses and #uses > 0 then
        local list = {}
        for _, x in ipairs(uses) do
            if x.each and x.recipe and x.recipe.output then
                list[#list + 1] = { id = x.recipe.output, gain = raw and (x.each - raw) or nil, each = x.each }
            end
        end
        table.sort(list, function(a, b) return (a.each or 0) > (b.each or 0) end)
        for i = 1, math.min(MAX_NODES, #list) do
            local x = list[i]
            nodes[#nodes + 1] = { id = x.id, gain = x.gain,
                sub = x.gain and FT.C(x.gain >= 0 and "up" or "down", (x.gain >= 0 and "+" or "-") .. FT.Money(math.floor(math.abs(x.gain) + 0.5), "short"))
                    or Money(x.each), w = i == 1 and 4 or i <= 3 and 3 or i <= 5 and 2 or 1 }
        end
        return { nodes = nodes, raw = raw, makes = true, more = #list - #nodes }
    end
    -- crafted: what it's made from
    local r = UI.RecipeOf and UI.RecipeOf(id)
    local e = r and FT.Craft.Eval(r)
    if r and r.reagents then
        for i, rg in ipairs(r.reagents) do
            if i > MAX_NODES then break end
            if rg.itemID then
                local p = FT.Price(rg.itemID)
                nodes[#nodes + 1] = { id = rg.itemID, sub = (rg.qty or 1) .. " x " .. Money(p), w = 2 }
            end
        end
        return { nodes = nodes, eval = e, makes = false }
    end
    return { nodes = nodes }
end

local function NodeButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(NODE_W, 44)
    UI.Fill(b, "bg2")
    if UI.Border then UI.Border(b, "line") end
    b.icon = UI.Icon(b, 18)
    b.icon:SetPoint("TOP", 0, -4)
    b.name = UI.Text(b, 10, "text", "CENTER")
    b.name:SetPoint("TOPLEFT", 2, -24)
    b.name:SetPoint("TOPRIGHT", -2, -24)
    b.sub = UI.Text(b, 10, "muted", "CENTER")
    b.sub:SetPoint("TOP", b.name, "BOTTOM", 0, -1)
    b:SetScript("OnClick", function(self)
        if not self.itemID then return end
        if (IsShiftKeyDown() or (IsControlKeyDown and IsControlKeyDown())) and UI.ItemClick(self.itemID) then return end
        C.Show(self.itemID, true)
    end)
    b:SetScript("OnEnter", function(self) if self.itemID then UI.TipItem(self, self.itemID) end end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end

local function Build()
    local win = _G.WolfOfBootyBayFrame
    if not win then return nil end
    local f = CreateFrame("Frame", "WolfOfBootyBayItemCard", win)
    f:SetFrameStrata("HIGH")
    f:SetWidth(W)
    f:SetPoint("TOPRIGHT", win, "TOPRIGHT", -8, -56)
    f:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -8, 28)
    f:EnableMouse(true)
    UI.Fill(f, "bg1")
    if not UI.ClassicEdge(f, "line") then UI.Border(f, "line") end
    f:Hide()
    tinsert(UISpecialFrames, "WolfOfBootyBayItemCard")

    f.back = UI.Button(f, "", 10, 22, "default", function() C.Back() end)
    f.back:SetPoint("TOPLEFT", 10, -8)
    f.close = UI.Button(f, "X", 10, 22, "default", function() f:Hide() end)
    f.close:SetWidth(26)
    f.close:SetPoint("TOPRIGHT", -8, -8)

    f.icon = UI.Icon(f, 34)
    f.icon:SetPoint("TOPLEFT", 12, -38)
    f.icon:EnableMouse(true)
    f.icon:SetScript("OnEnter", function(self) if f.itemID then UI.TipItem(self, f.itemID) end end)
    f.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.name = UI.Text(f, 15, "text")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 10, -1)
    f.name:SetPoint("RIGHT", -70, 0)
    f.line = UI.Text(f, 11, "muted")
    f.line:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -4)
    f.line:SetPoint("RIGHT", -70, 0)
    f.badge = UI.Badge(f, 64, 20)
    f.badge:SetPoint("TOPRIGHT", -10, -44)

    -- the web
    f.web = CreateFrame("Frame", nil, f)
    f.web:SetPoint("TOPLEFT", 8, -82)
    f.web:SetPoint("TOPRIGHT", -8, -82)
    f.web:SetHeight(WEB_H)
    UI.Fill(f.web, "bg0")
    f.lines, f.nodes = {}, {}
    for i = 1, MAX_NODES do
        f.lines[i] = UI.NewLine(f.web, "BACKGROUND")
        f.nodes[i] = NodeButton(f.web)
    end
    f.center = CreateFrame("Frame", nil, f.web)
    f.center:SetSize(NODE_W, 46)
    f.center:SetPoint("CENTER", 0, 0)
    UI.Fill(f.center, "bg3")
    if UI.Border then UI.Border(f.center, "accent") end
    f.center.icon = UI.Icon(f.center, 20)
    f.center.icon:SetPoint("TOP", 0, -4)
    f.center.sub = UI.Text(f.center, 10, "accent", "CENTER")
    f.center.sub:SetPoint("TOPLEFT", 2, -27)
    f.center.sub:SetPoint("TOPRIGHT", -2, -27)
    f.webNote = UI.Text(f, 10, "dim")
    f.webNote:SetPoint("TOPLEFT", f.web, "BOTTOMLEFT", 2, -4)
    f.webNote:SetPoint("RIGHT", -10, 0)

    -- the mini market
    f.market = UI.Text(f, 12, "text")
    f.market:SetPoint("TOPLEFT", f.webNote, "BOTTOMLEFT", 2, -10)
    f.market:SetPoint("RIGHT", -12, 0)
    f.market:SetJustifyV("TOP")
    if f.market.SetWordWrap then f.market:SetWordWrap(true) end
    if f.market.SetSpacing then f.market:SetSpacing(4) end

    f.open = UI.Button(f, L["Open in Market"], 10, 26, "primary", function()
        if f.itemID then f:Hide(); C.OpenMarket(f.itemID) end
    end)
    f.open:SetPoint("BOTTOMLEFT", 10, 10)
    f.open:SetPoint("BOTTOMRIGHT", -96, 10)
    f.watch = UI.Button(f, L["Watch"], 10, 26, "default", function()
        if f.itemID then FT.Market.ToggleWatch(f.itemID); C.Fill(f.itemID) end
    end)
    f.watch:SetWidth(78)
    f.watch:SetPoint("BOTTOMRIGHT", -10, 10)
    return f
end

-- the web laid out: nodes on an ellipse around the middle, the first (the best) at the top
local function Layout(f, web)
    local wW, wH = f.web:GetWidth(), f.web:GetHeight()
    if not wW or wW < 50 then wW = W - 16 end
    local cx, cy = wW / 2, wH / 2
    local rx, ry = wW / 2 - NODE_W / 2 - 6, wH / 2 - 28
    local n = #web.nodes
    for i = 1, MAX_NODES do
        local b, l = f.nodes[i], f.lines[i]
        local x = web.nodes[i]
        if x then
            local a = math.pi / 2 - (i - 1) * 2 * math.pi / math.max(n, 1)
            if n == 2 then a = math.pi / 2 - (i - 1) * math.pi end
            local nx, ny = cx + rx * math.cos(a), cy + ry * math.sin(a)
            b:ClearAllPoints()
            b:SetPoint("CENTER", f.web, "BOTTOMLEFT", nx, ny)
            b.itemID = x.id
            b.icon:SetItem(x.id)
            b.name:SetText(FT.ItemText(x.id, 14))
            b.sub:SetText(x.sub or "")
            b:Show()
            UI.PlaceLine(l, cx, cy, nx, ny, x.w or 1, (x.gain and x.gain < 0) and "down" or "accent", 0.25 + 0.15 * (x.w or 1))
        else
            b:Hide()
            UI.HideLine(l)
        end
    end
end

function C.Fill(id)
    local f = card
    if not (f and id) then return end
    f.itemID = id
    local s = FT.An.Stats(id)
    local call = FT.Call(id)
    f.icon:SetItem(id)
    f.name:SetText(FT.ItemText(id, 30))
    local bits = { s.price and FT.Money(s.price, "short") or FT.C("dim", L["no price yet"]) }
    if s.ch1 then bits[#bits + 1] = FT.Pct(s.ch1) .. FT.C("dim", " " .. L["today"]) end
    local perDay = s.sales and s.sales.perDay
    if perDay and perDay > 0 then bits[#bits + 1] = string.format(L["sells %s a day"], FT.Num(math.floor(perDay + 0.5))) end
    UI.FitBits(f.line, table.concat(bits, FT.C("dim", "  ·  ")))
    f.badge:Set(call and call.kind or "WAIT", nil, call and call.strength, id)

    local web = C.Web(id)
    f.center.icon:SetItem(id)
    if web.makes then
        f.center.sub:SetText(web.raw and (Money(web.raw) .. " " .. L["raw"]) or "")
        f.webNote:SetText(#web.nodes > 0 and (L["What it crafts into: what one earns that way over selling it raw."]
            .. ((web.more or 0) > 0 and ("  " .. string.format(L["%d more on its Market page."], web.more)) or "")) or "")
    elseif web.eval then
        local e = web.eval
        f.center.sub:SetText(e.profit and FT.C(e.profit >= 0 and "up" or "down", (e.profit >= 0 and "+" or "") .. Money(e.profit)) or "")
        f.webNote:SetText(L["What it's made from. The middle: the profit of one craft, after the cut."])
    else
        f.center.sub:SetText("")
        f.webNote:SetText(L["Nothing crafts it or is crafted from it."])
    end
    Layout(f, web)

    -- the mini market
    local lines = {}
    local ol = FT.Outlook and FT.Outlook.For(id)
    if ol then lines[#lines + 1] = FT.C("muted", L["This week"] .. ": ") .. string.format(L["%s to %s"], FT.Outlook.P(ol.low), FT.Outlook.P(ol.high)) end
    if call and call.text then lines[#lines + 1] = call.text end
    local who = C.Who(id)
    if who then lines[#lines + 1] = FT.C("muted", L["Who buys it"] .. ": ") .. who end
    local own = FT.Port.Count(id)
    if own > 0 then
        local paid = FT.PaidText and FT.PaidText(id)
        lines[#lines + 1] = FT.C("muted", string.format(L["You hold %s"], FT.Num(own))) .. (paid and ("  ·  " .. paid) or "")
    end
    local s2 = s.sales and s.sales.perDay and s.listed and string.format(L["%s listed now"], FT.Num(s.listed))
    if s2 then lines[#lines + 1] = FT.C("dim", s2) end
    f.market:SetText(table.concat(lines, "\n"))
    f.watch:SetLabel(FT.Market.IsWatched(id) and L["Watched"] or L["Watch"])

    -- back
    local prev = history[#history]
    f.back:SetShown(prev ~= nil)
    if prev then
        f.back:SetLabel("< " .. (FT.Name(prev) or "?"))
        if f.back.FitText then f.back:FitText(16) end
    end
end

-- show an item's card (walk: a node of the card itself - the item before goes on the back stack)
function C.Show(id, walk)
    if not id then return end
    card = card or Build()
    if not card then return C.OpenMarket(id) end
    if walk and card:IsShown() and card.itemID and card.itemID ~= id then
        history[#history + 1] = card.itemID
        if #history > 12 then table.remove(history, 1) end
    elseif not walk then
        wipe(history)
    end
    card:Show()
    card:Raise()
    C.Fill(id)
end

function C.Back()
    local id = table.remove(history)
    if id then C.Fill(id) end
end

function C.Hide() if card then card:Hide() end end
function C.Shown() return card ~= nil and card:IsShown() end
function C.Frame() return card end

-- the Market page itself
function C.OpenMarket(id) return FT.OpenItem(id) end

-- (Update 84) a click on an item in a list: its card, except on Market (the full page is right there), in Wolf Beta
-- and while the window is closed
function FT.PeekItem(itemID)
    if FT.LITE or FT.currentTab == "market" or not (FT.IsShown and FT.IsShown()) then return FT.OpenItem(itemID) end
    C.Show(itemID)
end

-- another tab, or the window closed: the card goes
hooksecurefunc(FT, "SelectTab", function() C.Hide() end)
