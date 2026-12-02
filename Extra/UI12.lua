-- Wolf: the item card (Update 84; this file was the last of 80.1's spares). (Update 85) rebuilt to the mock-up Jay
-- picked (D, the web): the 84 card was docked into the page, squeezed the web into labelled boxes and kept text the
-- mock-up never had.
local _, FT = ...
local UI = FT.UI
local L = FT.L

---------------------------------------------------------------------------
-- (Update 85, Jay) A click on an item anywhere but Market opens its card: its own window, solid and gold-edged, in
-- the middle of the screen over a dimmed Wolf. Drag it by its title bar (it remembers where you leave it); the X, Esc,
-- a click on the dimmed window or another tab closes it.
--  * The title: the item, its price, today's move, how much sells a day, and its tag.
--  * The web: the item in a gold ring in the middle, up to six things it crafts into in rings around it on faint
--    dotted rings and spokes. A strand thickens and brightens with the gold one craft earns per unit over selling it
--    raw; faint threads past each node hint at the next step out. Something crafted: what it's made from instead.
--    A node is a click: the card walks to that item, with a back arrow.
--  * Under it, three short lines - how to read it, what you hold and paid with the week's range, who buys it - and
--    Open in Market and Watch. Nothing else: the history, the long lists and the listing count are Market's.
-- Sizes and places are the mock-up's (Wolf 85 mock-ups, ItemCard): 400 x 628; the web 380 x 340.
---------------------------------------------------------------------------
local C = {}
FT.ItemCard = C

local W, H = 400, 628
local WEB_W, WEB_H = 380, 340
local CX, CY = 190, 170 -- the middle, from the web's top left (y down)
local NODE, CENTER = 46, 64
local MAX_NODES = 6
-- the six places, best first (x, y from the web's top left, y down), by how many there are
local SLOTS = {
    [1] = { { 190, 58 } },
    [2] = { { 85, 58 }, { 295, 58 } },
    [3] = { { 85, 58 }, { 295, 58 }, { 190, 268 } },
    [4] = { { 85, 58 }, { 295, 58 }, { 85, 268 }, { 295, 268 } },
    [5] = { { 85, 58 }, { 295, 58 }, { 38, 170 }, { 342, 170 }, { 190, 268 } },
    [6] = { { 85, 58 }, { 295, 58 }, { 38, 170 }, { 342, 170 }, { 85, 268 }, { 295, 268 } },
}
-- a strand's weight by the node's rank (the mock-up's 4.5 / 4 / 3 / 3 / 2 / 1.5)
local WEIGHT = { 4.5, 4, 3, 3, 2, 1.5 }
-- a round mask from the minimap's own files (TempPortraitAlphaMask isn't in Forever's: the minimap glow showed square)
local MASK = "Interface\\Minimap\\UI-Minimap-Background"
local SEGS = 8 -- a strand's curve, in straight pieces
C.W, C.H, C.WEB_W, C.WEB_H, C.NODE, C.CENTER, C.SLOTS, C.WEIGHT = W, H, WEB_W, WEB_H, NODE, CENTER, SLOTS, WEIGHT

local card, dim, history = nil, nil, {}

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

-- the web around it: { nodes = { {id, gain, sub (the gain or the amount), w (strand weight)} }, raw, makes, eval }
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
            nodes[#nodes + 1] = { id = x.id, gain = x.gain, w = WEIGHT[i],
                sub = x.gain and FT.C(x.gain >= 0 and "up" or "down", (x.gain >= 0 and "+" or "-") .. FT.Money(math.floor(math.abs(x.gain) + 0.5), "short"))
                    or Money(x.each) }
        end
        return { nodes = nodes, raw = raw, makes = true, more = #list - #nodes }
    end
    -- crafted: what it's made from (every strand the same: it takes all of them)
    local r = UI.RecipeOf and UI.RecipeOf(id)
    local e = r and FT.Craft.Eval(r)
    if r and r.reagents then
        for i, rg in ipairs(r.reagents) do
            if i > MAX_NODES then break end
            if rg.itemID then
                nodes[#nodes + 1] = { id = rg.itemID, sub = FT.C("muted", (rg.qty or 1) .. " x " .. Money(FT.Price(rg.itemID))), w = 2 }
            end
        end
        return { nodes = nodes, eval = e, makes = false }
    end
    return { nodes = nodes }
end

-- a round icon in a ring: a masked circle of the ring's colour, the icon masked over it
local function Round(parent, size, ring)
    local f = CreateFrame("Button", nil, parent)
    f:SetSize(size, size)
    f.ring = f:CreateTexture(nil, "BORDER")
    f.ring:SetAllPoints()
    f.ring:SetColorTexture(1, 1, 1, 1)
    if f.ring.SetMask then f.ring:SetMask(MASK) end
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", ring, -ring)
    f.icon:SetPoint("BOTTOMRIGHT", -ring, ring)
    if f.icon.SetMask then f.icon:SetMask(MASK) end
    function f:SetItem(itemID)
        local _, _, icon = FT.Item(itemID)
        self.icon:SetTexture(icon or 134400)
        self.itemID = itemID
        if itemID and not icon then UI.WaitIcon(self) end
        -- the ring: the item's quality (a white or grey item: Wolf's gold line)
        local q = itemID and FT.GetItemInfo and select(3, FT.GetItemInfo(itemID))
        local qc = q and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if qc then self.ring:SetVertexColor(qc.r, qc.g, qc.b, 1) else UI.SetTexColor(self.ring, "line", 1) end
    end
    -- UI.WaitIcon draws an icon again with SetItem when it arrives
    f.tex = f.icon
    return f
end

local function Dot(parent, x, y, size, color, alpha)
    local t = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    t:SetSize(size, size)
    UI.SetTexColor(t, color, alpha)
    t:SetPoint("CENTER", parent, "TOPLEFT", x, -y)
    return t
end

-- (for the strands: the web's lines take bottom-left coordinates)
local function Up(y) return WEB_H - y end

local function Build()
    local win = _G.WolfOfBootyBayFrame
    if not win then return nil end
    -- the dimmed Wolf behind it: a click on it closes the card
    dim = CreateFrame("Button", nil, win)
    dim:SetAllPoints(win)
    dim:SetFrameStrata("DIALOG")
    dim:SetFrameLevel(1)
    dim.tex = dim:CreateTexture(nil, "BACKGROUND")
    dim.tex:SetAllPoints()
    dim.tex:SetColorTexture(0.016, 0.012, 0.008, 0.62)
    dim:SetScript("OnClick", function() C.Hide() end)
    dim:Hide()
    -- the window closed: the card goes with it
    win:HookScript("OnHide", function() C.Hide() end)

    local f = CreateFrame("Frame", "WolfOfBootyBayItemCard", UIParent)
    f:SetSize(W, H)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(20)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    -- solid, whatever the look: the classic look's page fill lets the stone show through (it was the 84 card's
    -- "phased into the background")
    f.fill = UI.Tex(f, "BACKGROUND", "bg0", 1)
    f.fill:SetAllPoints()
    UI.Border(f, "accent")
    f:SetScript("OnHide", function() if dim then dim:Hide() end end)
    f:Hide()
    tinsert(UISpecialFrames, "WolfOfBootyBayItemCard")

    -- the title bar: grip, back, icon, name over price · today · a day, the tag, the X. Dragged to move the card
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(50)
    UI.Fill(bar, "bg2")
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint(1)
        if FT.db then FT.db.ui = FT.db.ui or {}; FT.db.ui.cardPos = { p, rp, math.floor(x + 0.5), math.floor(y + 0.5) } end
    end)
    f.bar = bar
    local edge = UI.Tex(bar, "BORDER", "line", 1)
    edge:SetHeight(1)
    edge:SetPoint("BOTTOMLEFT")
    edge:SetPoint("BOTTOMRIGHT")
    -- the grip: six dots, two by three
    f.grip = CreateFrame("Frame", nil, bar)
    f.grip:SetSize(10, 16)
    f.grip:SetPoint("LEFT", 12, 0)
    for i = 0, 5 do
        local t = f.grip:CreateTexture(nil, "ARTWORK")
        t:SetSize(3, 3)
        UI.SetTexColor(t, "line", 1)
        t:SetPoint("TOPLEFT", (i % 2) * 5 + 1, -(math.floor(i / 2) * 5 + 1))
    end
    f.back = UI.Button(bar, "<", 10, 24, "default", function() C.Back() end)
    f.back:SetWidth(24)
    f.back:SetPoint("LEFT", f.grip, "RIGHT", 8, 0)
    f.back:SetTip(L["Back"], L["The item before."])
    f.icon = UI.Icon(bar, 30)
    f.icon:SetPoint("LEFT", f.back, "RIGHT", 8, 0)
    f.icon:EnableMouse(true)
    f.icon:SetScript("OnEnter", function(self) if f.itemID then UI.TipItem(self, f.itemID) end end)
    f.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.close = UI.Button(bar, "X", 10, 24, "default", function() C.Hide() end)
    f.close:SetWidth(24)
    f.close:SetPoint("RIGHT", -10, 0)
    f.badge = UI.Badge(bar, 52, 18)
    f.badge:SetPoint("RIGHT", f.close, "LEFT", -8, 0)
    f.name = UI.Text(bar, 16, "text")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 1)
    f.name:SetPoint("RIGHT", f.badge, "LEFT", -8, 0)
    if f.name.SetWordWrap then f.name:SetWordWrap(false) end
    f.line = UI.Text(bar, 11, "dim")
    f.line:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
    f.line:SetPoint("RIGHT", f.badge, "LEFT", -8, 0)
    if f.line.SetWordWrap then f.line:SetWordWrap(false) end

    -- the web
    local web = CreateFrame("Frame", nil, f)
    web:SetSize(WEB_W, WEB_H)
    web:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 9, -10)
    web.bg = UI.Tex(web, "BACKGROUND", "black", 0.35)
    web.bg:SetAllPoints()
    UI.Border(web, "line")
    f.web = web
    -- faint dotted rings, and spokes every 30 degrees (drawn once)
    for _, r in ipairs({ { 70, 62, 0.35 }, { 125, 112, 0.28 }, { 175, 160, 0.18 } }) do
        local rx, ry, a = r[1], r[2], r[3]
        local n = math.floor(2 * math.pi * math.sqrt((rx * rx + ry * ry) / 2) / 7)
        for i = 1, n do
            local t = 2 * math.pi * i / n
            Dot(web, CX + rx * math.cos(t), CY + ry * math.sin(t), 2, "line", a)
        end
    end
    f.spokes = {}
    for a = 0, 330, 30 do
        local l = UI.NewLine(web, "BACKGROUND")
        local t = math.rad(a)
        local ex, ey = CX + 190 * math.cos(t), CY + 170 * math.sin(t)
        ex, ey = math.max(1, math.min(WEB_W - 1, ex)), math.max(1, math.min(WEB_H - 1, ey))
        UI.PlaceLine(l, CX, Up(CY), ex, Up(ey), 1, "line", 0.12)
        f.spokes[#f.spokes + 1] = l
    end
    -- the strands (each a curve of SEGS pieces) and two outer threads with a dot for each node
    f.strands, f.threads, f.nodes, f.labels = {}, {}, {}, {}
    for i = 1, MAX_NODES do
        local s = {}
        for k = 1, SEGS do s[k] = UI.NewLine(web, "ARTWORK") end
        f.strands[i] = s
        f.threads[i] = { UI.NewLine(web, "BORDER"), UI.NewLine(web, "BORDER"), Dot(web, 0, 0, 6, "line", 0.8), Dot(web, 0, 0, 6, "line", 0.8) }
        local b = Round(web, NODE, 2)
        b:SetFrameLevel(web:GetFrameLevel() + 3)
        b:SetScript("OnClick", function(self)
            if not self.itemID then return end
            if (IsShiftKeyDown() or (IsControlKeyDown and IsControlKeyDown())) and UI.ItemClick(self.itemID) then return end
            C.Show(self.itemID, true)
        end)
        b:SetScript("OnEnter", function(self) if self.itemID then UI.TipItem(self, self.itemID) end end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.nodes[i] = b
        local lab = UI.Text(web, 11, "text", "CENTER")
        lab:SetWidth(96)
        if lab.SetWordWrap then lab:SetWordWrap(true) end
        if lab.SetMaxLines then lab:SetMaxLines(3) end
        lab:SetJustifyV("TOP")
        f.labels[i] = lab
    end
    -- the middle: a faint glow, the gold ring, the item; under it its raw price (or a craft's profit)
    f.glow = Dot(web, CX, CY, CENTER + 8, "accent", 0.12)
    if f.glow.SetMask then f.glow:SetMask(MASK) end
    f.center = Round(web, CENTER, 3)
    f.center:SetPoint("CENTER", web, "TOPLEFT", CX, -CY)
    f.center:SetFrameLevel(web:GetFrameLevel() + 4)
    f.center:SetScript("OnEnter", function(self) if f.itemID then UI.TipItem(self, f.itemID) end end)
    f.center:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.centerSub = UI.Text(web, 11, "accent", "CENTER")
    f.centerSub:SetWidth(120)
    f.centerSub:SetPoint("TOP", web, "TOPLEFT", CX, -(CY + CENTER / 2 + 4))

    -- the three lines
    f.note = UI.Text(f, 12, "dim")
    f.note:SetPoint("TOPLEFT", web, "BOTTOMLEFT", 5, -12)
    f.note:SetPoint("RIGHT", -14, 0)
    f.hold = UI.Text(f, 12, "muted")
    f.hold:SetPoint("TOPLEFT", f.note, "BOTTOMLEFT", 0, -7)
    f.hold:SetPoint("RIGHT", -14, 0)
    f.who = UI.Text(f, 12, "text")
    f.who:SetPoint("TOPLEFT", f.hold, "BOTTOMLEFT", 0, -7)
    f.who:SetPoint("RIGHT", -14, 0)
    for _, t in ipairs({ f.note, f.hold, f.who }) do if t.SetWordWrap then t:SetWordWrap(false) end end
    -- (84's name for the lines under the web, kept for the tests)
    f.market = f.who

    f.open = UI.Button(f, L["Open in Market"], 10, 34, "primary", function()
        if f.itemID then local id = f.itemID; C.Hide(); C.OpenMarket(id) end
    end)
    f.open:SetPoint("BOTTOMLEFT", 14, 12)
    f.open:SetPoint("BOTTOMRIGHT", -132, 12)
    f.watch = UI.Button(f, L["Watch"], 10, 34, "default", function()
        if f.itemID then FT.Market.ToggleWatch(f.itemID); C.Fill(f.itemID) end
    end)
    f.watch:SetWidth(110)
    f.watch:SetPoint("BOTTOMRIGHT", -14, 12)
    return f
end

-- where the card opens: where you left it, else the middle of the screen
local function Place(f)
    f:ClearAllPoints()
    local p = FT.db and FT.db.ui and FT.db.ui.cardPos
    if type(p) == "table" and p[1] then
        f:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

-- a point on a strand's curve: a quadratic bend a little off the straight line (as in the mock-up)
local function Bend(x, y)
    local mx = (CX + x) / 2 + (y - CY) * 0.12
    local my = (CY + y) / 2 - (x - CX) * 0.12
    return mx, my
end

local function Layout(f, web)
    local n = math.min(#web.nodes, MAX_NODES)
    local slots = SLOTS[n] or {}
    for i = 1, MAX_NODES do
        local b, lab, strand, th = f.nodes[i], f.labels[i], f.strands[i], f.threads[i]
        local x = web.nodes[i]
        local slot = slots[i]
        if x and slot then
            local nx, ny = slot[1], slot[2]
            b:ClearAllPoints()
            b:SetPoint("CENTER", f.web, "TOPLEFT", nx, -ny)
            b:SetItem(x.id)
            b:Show()
            lab:ClearAllPoints()
            lab:SetPoint("TOP", f.web, "TOPLEFT", nx, -(ny + NODE / 2 + 3))
            lab:SetText(FT.Name(x.id) and FT.ItemText(x.id, 26) or "?")
            lab.sub = lab.sub or UI.Text(f.web, 11, "up", "CENTER")
            lab.sub:ClearAllPoints()
            lab.sub:SetPoint("TOP", lab, "BOTTOM", 0, -1)
            lab.sub:SetText(x.sub or "")
            lab:Show(); lab.sub:Show()
            -- the strand: thicker and brighter with the gold
            local w = x.w or 1
            local color = (x.gain and x.gain < 0) and "down" or "accent"
            local mx, my = Bend(nx, ny)
            local px, py = CX, CY
            for k = 1, SEGS do
                local t = k / SEGS
                local qx = (1 - t) * (1 - t) * CX + 2 * (1 - t) * t * mx + t * t * nx
                local qy = (1 - t) * (1 - t) * CY + 2 * (1 - t) * t * my + t * t * ny
                UI.PlaceLine(strand[k], px, Up(py), qx, Up(qy), w, color, 0.45 + w / 10)
                px, py = qx, qy
            end
            -- two faint threads past it, each to a dot
            local dx, dy = nx - CX, ny - CY
            local len = math.sqrt(dx * dx + dy * dy)
            if len < 1 then len = 1 end
            local ux, uy = dx / len, dy / len
            for k, turn in ipairs({ -0.45, 0.45 }) do
                local ca, sa = math.cos(turn), math.sin(turn)
                local vx, vy = ux * ca - uy * sa, ux * sa + uy * ca
                local ex = math.max(6, math.min(WEB_W - 6, nx + vx * 48))
                local ey = math.max(6, math.min(WEB_H - 6, ny + vy * 44))
                UI.PlaceLine(th[k], nx, Up(ny), ex, Up(ey), 1, "line", 0.35)
                local d = th[k + 2]
                d:ClearAllPoints()
                d:SetPoint("CENTER", f.web, "TOPLEFT", ex, -ey)
                d:Show()
            end
        else
            b:Hide()
            b.itemID = nil
            lab:Hide()
            if lab.sub then lab.sub:Hide() end
            for k = 1, SEGS do UI.HideLine(strand[k]) end
            UI.HideLine(th[1]); UI.HideLine(th[2]); th[3]:Hide(); th[4]:Hide()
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
    if perDay and perDay > 0 then bits[#bits + 1] = string.format(L["%s a day"], FT.Num(math.floor(perDay + 0.5))) end
    UI.FitBits(f.line, table.concat(bits, FT.C("dim", "  ·  ")))
    f.badge:Set(call and call.kind or "NONE", nil, call and call.strength, id)

    local web = C.Web(id)
    f.center:SetItem(id)
    UI.SetTexColor(f.center.ring, "accent", 1)
    local name = FT.Name(id) or "?"
    if web.makes then
        f.centerSub:SetText(web.raw and (Money(web.raw) .. " " .. L["raw"]) or "")
        UI.FitBits(f.note, #web.nodes > 0 and string.format(L["Thicker strand: more gold per %s than selling it raw. Click any node to walk to it."], name) or "")
    elseif web.eval then
        local e = web.eval
        f.centerSub:SetText(e.profit and FT.C(e.profit >= 0 and "up" or "down", (e.profit >= 0 and "+" or "") .. Money(e.profit)) or "")
        UI.FitBits(f.note, L["What it's made from. The middle: one craft's profit, after the cut."])
    else
        f.centerSub:SetText("")
        UI.FitBits(f.note, L["Nothing crafts it or is crafted from it."])
    end
    Layout(f, web)

    -- what you hold and paid, and the week's range
    local hold = {}
    local own = FT.Port.Count(id)
    if own > 0 then
        hold[#hold + 1] = string.format(L["You hold %s"], FT.Num(own))
        local paid = FT.Paid and FT.Paid(id)
        local avg = type(paid) == "table" and paid.unit or nil
        if avg and avg > 0 then
            local up = s.price and (s.price - avg) / avg
            hold[#hold + 1] = string.format(L["paid %s"], Money(avg)) .. (up and FT.C(up >= 0 and "up" or "down", " (" .. FT.Pct(up) .. ")") or "")
        end
    end
    local ol = FT.Outlook and FT.Outlook.For(id)
    if ol and ol.low and ol.high then hold[#hold + 1] = string.format(L["this week %s to %s"], FT.Outlook.P(ol.low), FT.Outlook.P(ol.high)) end
    -- nothing held and no week yet: the call's own words in its place, so the three lines are always three
    local said = call and call.text
    UI.FitBits(f.hold, #hold > 0 and table.concat(hold, "  ·  ") or (said or ""))
    if #hold == 0 then said = nil end
    local who = C.Who(id)
    UI.FitBits(f.who, who and (FT.C("muted", L["Who buys it"] .. ": ") .. who) or said or FT.C("dim", L["Who buys it: nothing Wolf knows of yet"]))
    f.watch:SetLabel(FT.Market.IsWatched(id) and L["Watched"] or L["Watch"])

    f.back:SetShown(history[#history] ~= nil)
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
    if not card:IsShown() then Place(card) end
    if dim then dim:Show() end
    card:Show()
    card:Raise()
    C.Fill(id)
end

function C.Back()
    local id = table.remove(history)
    if id then C.Fill(id) end
end

function C.Hide() if card then card:Hide() end; if dim then dim:Hide() end end
function C.Shown() return card ~= nil and card:IsShown() end
function C.Frame() return card end
function C.Dim() return dim end

-- the Market page itself
function C.OpenMarket(id) return FT.OpenItem(id) end

-- (Update 84) a click on an item in a list: its card, except on Market (the full page is right there) and while the
-- window is closed. (Update 85: Wolf Beta tests the card too)
function FT.PeekItem(itemID)
    if FT.currentTab == "market" or not (FT.IsShown and FT.IsShown()) then return FT.OpenItem(itemID) end
    C.Show(itemID)
end

-- another tab, or the window closed: the card goes
hooksecurefunc(FT, "SelectTab", function() C.Hide() end)
