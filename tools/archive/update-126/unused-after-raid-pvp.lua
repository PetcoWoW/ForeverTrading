-- Wolf: code only the Raid & PvP tab used, removed in Update 126 (kept here, not loaded)

-- from Futures.lua
-- the PvP basket: the kit's top items at today's prices, and how that moved this week ({ total, ch7 }; nil: thin)
function F.PvPBasket()
    local total, was, n = 0, 0, 0
    for rank, x in ipairs(FT.SRC_PVP or {}) do
        if rank <= 8 then
            local m = Market(x[1])
            if m.price then
                total = total + m.price
                was = was + (m.ch7 and m.price / (1 + m.ch7) or m.price)
                n = n + 1
            end
        end
    end
    if n < 4 then return nil end
    return { total = total, ch7 = was > 0 and total / was - 1 or nil, n = n }
end

-- from UI/Theme.lua
-- construction tape: gold and black blocks across its width (redrawn when it changes size)
function UI.HazardTape(parent, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(h or 8)
    f.blocks = {}
    local function Draw(self)
        local w = math.max(0, self:GetWidth() or 0)
        local bw, n = 14, 0
        local x = 0
        while x < w do
            n = n + 1
            local t = self.blocks[n]
            if not t then
                t = self:CreateTexture(nil, "ARTWORK")
                self.blocks[n] = t
            end
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", x, 0)
            t:SetPoint("BOTTOMLEFT", x, 0)
            t:SetWidth(math.min(bw, w - x))
            if n % 2 == 1 then t:SetColorTexture(1, 0.78, 0.05, 1) else t:SetColorTexture(0.06, 0.05, 0.04, 1) end
            t:Show()
            x = x + bw
        end
        UI.HideFrom(self.blocks, n + 1)
    end
    f:SetScript("OnSizeChanged", Draw)
    f:SetScript("OnShow", Draw)
    return f
end

-- from UI/Widgets.lua
-- (Update 75) the craft card: how an item is made (each material at today's price, the recipe), or where it comes
-- from when it isn't crafted - shown in place on a list's page instead of opening Market. card:ShowItem(id);
-- card.onClose runs when its x is pressed.
function UI.CraftCard(parent)
    local card = UI.Panel(parent, "bg1", "line")
    card.icon = UI.Icon(card, 28)
    card.icon:SetPoint("TOPLEFT", 10, -10)
    card.name = UI.Text(card, 13, "text")
    card.name:SetPoint("LEFT", card.icon, "RIGHT", 8, 0)
    card.name:SetPoint("RIGHT", -34, 0)
    card.close = UI.Button(card, "×", 20, 20, "ghost", function() card:Hide(); if card.onClose then card.onClose() end end)
    card.close.label:SetFont(UI.FONT, UI.Size(15), "")
    card.close:SetPoint("TOPRIGHT", -6, -8)
    card.close:SetTip(FT.L["Close"])
    card.title = UI.Text(card, 12, "accent")
    card.title:SetPoint("TOPLEFT", card.icon, "BOTTOMLEFT", 0, -10)
    card.sum = UI.Text(card, 12, "text")
    card.sum:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -5)
    card.sum:SetPoint("RIGHT", -10, 0)
    card.lines = {}
    for k = 1, 10 do
        local t = UI.Text(card, 11, "muted")
        t:SetPoint("TOPLEFT", card.sum, "BOTTOMLEFT", 0, -6 - (k - 1) * UI.RowH(16))
        t:SetPoint("RIGHT", -10, 0)
        if t.SetWordWrap then t:SetWordWrap(false) end
        card.lines[k] = t
    end
    card.page = UI.Button(card, FT.L["Item page"], 10, 22, "default", function() if card.id then FT.OpenItem(card.id) end end)
    card.page:FitText(20)
    card.page:SetPoint("BOTTOMLEFT", 10, 10)
    function card:ShowItem(id)
        self.id = id
        local _, _, icon = FT.Item(id)
        self.icon:SetIcon(icon)
        UI.FitBits(self.name, FT.ItemText(id, 34))
        local M = FT.Tabs.market
        local crafted = FT.Craft.ByOutput(id) or (UI.RecipeOf and UI.RecipeOf(id))
        local key = crafted and "make" or "farm"
        self.title:SetText(crafted and FT.L["Crafted from"] or FT.L["Where to get it"])
        local sum, more = M.SectionText(key, id)
        UI.FitBits(self.sum, sum or FT.C("dim", FT.L["Not in Wolf's sources yet"]))
        for k, t in ipairs(self.lines) do
            local line = more[k]
            t:SetShown(line ~= nil)
            if line then UI.FitBits(t, line) end
        end
        self:Show()
    end
    card:Hide()
    return card
end

-- from Futures.lua
-- the line over the raid crafts: where they are, in one sentence
function F.TierHeadline()
    local phase, days = F.TierPhase()
    local n = #Tier().pieces
    if phase == "stock" then
        return string.format(L["%d raid crafts, each needing Malleable Essence from the raids: nobody can make them for %d more days. Their materials are priced as if they won't be made."], n, math.ceil(days))
    elseif phase == "sell" then
        return string.format(L["The raids are open: %d raid crafts can be made now, and their materials are being bought."], n)
    end
    return string.format(L["%d raid crafts, each needing Malleable Essence from the raids."], n)
end

-- from UI/Snipe.lua (the Buy list: the raid night kit)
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

