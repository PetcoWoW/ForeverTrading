-- one of tonight's moves, as a card: its tag and what it takes, the item and the price, why, the gold and a word
-- that says what a click does
local function NightCard(parent)
    local m = CreateFrame("Button", nil, parent)
    m.bg = UI.Fill(m, "bg1")
    m.edge = UI.Border(m, "line")
    m.badge = UI.Badge(m, 70, 18)
    m.badge:SetPoint("TOPLEFT", 12, -10)
    m.meta = UI.Text(m, 11, "dim", "RIGHT")
    m.meta:SetPoint("TOPRIGHT", -10, -12)
    m.meta:SetPoint("LEFT", m.badge, "RIGHT", 6, 0)
    m.icon = UI.Icon(m, 32)
    m.icon:SetPoint("TOPLEFT", m.badge, "BOTTOMLEFT", 0, -9)
    m.name = UI.Text(m, 13, "text")
    m.name:SetPoint("TOPLEFT", m.icon, "TOPRIGHT", 9, 0)
    m.name:SetPoint("RIGHT", -10, 0)
    if m.name.SetWordWrap then m.name:SetWordWrap(false) end
    m.price = UI.Text(m, 12, "accent")
    m.price:SetPoint("TOPLEFT", m.name, "BOTTOMLEFT", 0, -4)
    m.price:SetPoint("RIGHT", -10, 0)
    if m.price.SetWordWrap then m.price:SetWordWrap(false) end
    m.why = UI.Text(m, 11, "muted")
    m.why:SetPoint("TOPLEFT", m.icon, "BOTTOMLEFT", 0, -8)
    m.why:SetPoint("RIGHT", -10, 0)
    m.why:SetJustifyV("TOP")
    if m.why.SetWordWrap then m.why:SetWordWrap(true) end
    if m.why.SetMaxLines then m.why:SetMaxLines(2) end
    m.gold = UI.Text(m, 17, "up")
    m.gold:SetPoint("BOTTOMLEFT", 12, 10)
    m.go = UI.Text(m, 12, "accent", "RIGHT")
    m.go:SetPoint("BOTTOMRIGHT", -10, 12)
    m:SetScript("OnEnter", function(self)
        UI.SetTexColor(self.bg, "bg2", 1)
        local x = self.move
        if not x then return end
        if FT.Trust and FT.Trust.CallTip and not x.case then return FT.Trust.CallTip(self, x) end
        if x.id then UI.TipItem(self, x.id) else GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
        if x.case then
            GameTooltip:AddLine(" ")
            for _, line in ipairs({ { "Why it pays", x.case.why }, { "Get in", x.case.getIn }, { "Get out", x.case.getOut }, { "If it goes wrong", x.case.ifWrong } }) do
                UI.TipWords(FT.C("accent", L[line[1]]) .. "  " .. line[2], true)
            end
        elseif x.tip then
            GameTooltip:AddLine(" ")
            UI.TipWords(x.tip, true)
        end
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function(self) UI.SetTexColor(self.bg, "bg1", 1); GameTooltip:Hide() end)
    m:SetScript("OnClick", function(self)
        local x = self.move
        if not x then return end
        if FT.Trust and FT.Trust.Took then FT.Trust.Took(x) end
        if x.click then return x.click() end
        if x.id and not UI.ItemClick(x.id) then
            if FT.Trust and FT.Trust.ShowCall and not x.case then FT.Trust.ShowCall(x) else FT.PeekItem(x.id) end
        end
    end)
    function m:Fill(x)
        self.move = x
        local kind = x.kind
        if kind and not FT.Verdict(kind) and x.id then
            local call = FT.Call(x.id)
            kind = call and call.kind
        end
        self.badge:SetShown(kind ~= nil)
        if kind then self.badge:Set(kind, x.tag or x.label, x.strength, x.id) end
        local bits = {}
        local mins = T.Minutes(x)
        if mins then bits[#bits + 1] = mins end
        if x.sure then bits[#bits + 1] = x.sure end
        UI.FitBits(self.meta, table.concat(bits, "  ·  "))
        if x.id then self.icon:SetItem(x.id) elseif x.icon then self.icon:SetIcon(x.icon) end
        self.icon:SetShown(x.id ~= nil or x.icon ~= nil)
        UI.FitBits(self.name, x.name or (x.id and FT.ItemText(x.id, 30)) or "")
        UI.FitBits(self.price, x.price or "")
        local why = (x.case and x.case.why) or x.what or x.tip or ""
        self.why:SetText((why:gsub("%s*Click:.*$", "")))
        UI.FitBits(self.gold, x.gold or "")
        self.go:SetText(x.go and (x.go .. " >") or "")
    end
    return m
end
