-- Wolf: the Desk card (Update 86.1; this file was one of 86's spares). A line of The Desk's money list, clicked:
-- what to do, in plain numbered steps with room to read them, what it pays, and one button that takes you there.
-- Its own small window in the middle of the screen (like the item card), dragged where you like it; Esc closes it.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local K = {}
FT.DeskCard = K

local W = 460
local BG, BAR = { 0.105, 0.106, 0.114 }, { 0.135, 0.137, 0.147 }
local card, dim

local function Build()
    local win = _G.WolfOfBootyBayFrame
    if not win then return nil end
    dim = CreateFrame("Button", nil, win)
    dim:SetAllPoints(win)
    dim:SetFrameStrata("DIALOG")
    dim:SetFrameLevel(1)
    dim.tex = dim:CreateTexture(nil, "BACKGROUND")
    dim.tex:SetAllPoints()
    dim.tex:SetColorTexture(0.016, 0.012, 0.008, 0.62)
    dim:SetScript("OnClick", function() K.Hide() end)
    dim:Hide()
    win:HookScript("OnHide", function() K.Hide() end)

    local f = CreateFrame("Frame", "WolfOfBootyBayDeskCard", UIParent)
    f:SetSize(W, 300)
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(20)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f.fill = f:CreateTexture(nil, "BACKGROUND")
    f.fill:SetColorTexture(BG[1], BG[2], BG[3], 1)
    f.fill:SetAllPoints()
    UI.Border(f, "line")
    f:SetScript("OnHide", function() if dim then dim:Hide() end end)
    f:Hide()
    tinsert(UISpecialFrames, "WolfOfBootyBayDeskCard")
    if FT.EscFirst then FT.EscFirst(f) end

    -- the bar: icon, the group and kind, the title; dragged to move
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(58)
    bar.fill = bar:CreateTexture(nil, "BACKGROUND")
    bar.fill:SetColorTexture(BAR[1], BAR[2], BAR[3], 1)
    bar.fill:SetAllPoints()
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function() f:StopMovingOrSizing() end)
    f.icon = UI.Icon(bar, 36)
    f.icon:SetPoint("LEFT", 14, 0)
    -- (Update 86.2) an item's own tooltip
    f.icon:EnableMouse(true)
    f.icon:SetScript("OnEnter", function(self) if K.step and K.step.id then UI.TipItem(self, K.step.id, "ANCHOR_BOTTOMRIGHT") end end)
    f.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.tag = UI.Text(bar, 11, "accent")
    f.tag:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 12, 0)
    f.title = UI.Text(bar, 14, "text")
    f.title:SetPoint("TOPLEFT", f.tag, "BOTTOMLEFT", 0, -5)
    f.title:SetPoint("RIGHT", bar, "RIGHT", -40, 0)
    if f.title.SetWordWrap then f.title:SetWordWrap(false) end
    f.close = UI.CloseButton(bar, function() K.Hide() end)
    f.close:SetPoint("TOPRIGHT", -6, -6)

    -- what it pays, and why
    f.gold = UI.Text(f, 18, "up")
    f.gold:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 16, -14)
    f.goldSub = UI.Text(f, 11, "dim")
    f.goldSub:SetPoint("LEFT", f.gold, "RIGHT", 8, 0)
    f.why = UI.Text(f, 12, "muted")
    f.why:SetPoint("TOPLEFT", f.gold, "BOTTOMLEFT", 0, -10)
    f.why:SetWidth(W - 32)
    if f.why.SetWordWrap then f.why:SetWordWrap(true) end
    -- the steps, one to a line
    f.howTitle = UI.Text(f, 12, "accent")
    f.howTitle:SetText(L["How to do it"])
    f.steps = {}
    -- the button
    f.go = UI.Button(f, L["Take me there"], 200, 28, "primary", function()
        local st = K.step
        K.Hide()
        if st and FT.Tabs.desk and FT.Tabs.desk.Go then FT.Tabs.desk.Go(st) end
    end)
    f.go:SetPoint("BOTTOM", 0, 16)
    -- (Update 87) the names in it are clicks: where the game lets text be clicked, in the text; else as small tags
    f.hyper = FT.Link and FT.Link.Hyper(f)
    f.tags = {}
    for i = 1, 3 do
        local t = CreateFrame("Button", nil, f)
        t:SetHeight(20)
        t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        t.bg = t:CreateTexture(nil, "BACKGROUND")
        t.bg:SetAllPoints()
        t.bg:SetColorTexture(BAR[1], BAR[2], BAR[3], 1)
        UI.Border(t, "line")
        t.text = UI.Text(t, 11, "accent")
        t.text:SetPoint("LEFT", 8, 0)
        t:SetScript("OnClick", function(self, button)
            if not self.ref then return end
            K.Hide()
            FT.Link.HyperClick(self, FT.Link.Wrap(self.ref[1], self.ref[2], ""):match("^|H(.-)|h"), button)
        end)
        t:SetScript("OnEnter", function(self) if self.ref then FT.Link.Tip(self, self.ref[1], self.ref[2]) end end)
        t:SetScript("OnLeave", function() GameTooltip:Hide() end)
        t:Hide()
        f.tags[i] = t
    end
    card = f
    return f
end

function K.Show(step)
    if not step then return end
    if not card and not Build() then return end
    local f = card
    K.step = step
    local T = FT.Tabs.desk
    if step.id then f.icon:SetItem(step.id) else f.icon:SetIcon(T.IconFor(step)) end
    local g = T.GROUP[step.group] or { "", "accent" }
    f.tag:SetText(FT.C(g[2], L[g[1]]) .. FT.C("dim", "  ·  ") .. FT.C(T.KIND_COLOR[step.kind] or "muted", L[T.KIND_WORD[step.kind] or step.kind]))
    f.title:SetText(step.title or "")
    local gold, sub = T.GoldText(step)
    f.gold:SetText(gold)
    f.goldSub:SetText(sub)
    local why = step.why or ""
    local refs = FT.Link and FT.Link.StepRefs(step) or {}
    if f.hyper then why = FT.Link.Linkify(why, refs) end
    if step.group == "pick" then why = FT.C("accent", "\"" .. FT.Desk.Voice(step) .. "\"") .. "\n" .. why end
    f.why:SetText(why)
    -- the steps, each its own wrapped line
    f.howTitle:ClearAllPoints()
    f.howTitle:SetPoint("TOPLEFT", f.why, "BOTTOMLEFT", 0, -16)
    local prev = f.howTitle
    local h = 58 + 14 + 22 + 10 + (f.why:GetStringHeight() or 30) + 16 + 16
    for i, line in ipairs(step.how or {}) do
        local s = f.steps[i]
        if not s then
            s = { num = UI.Text(f, 13, "accent", "RIGHT"), text = UI.Text(f, 13, "text") }
            s.num:SetWidth(18)
            s.text:SetWidth(W - 32 - 26)
            if s.text.SetWordWrap then s.text:SetWordWrap(true) end
            f.steps[i] = s
        end
        s.num:ClearAllPoints()
        s.num:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", prev == f.howTitle and 0 or -26, -10)
        s.text:ClearAllPoints()
        s.text:SetPoint("TOPLEFT", s.num, "TOPRIGHT", 8, 0)
        s.num:SetText(i .. ".")
        s.text:SetText(f.hyper and FT.Link.Linkify(line, refs) or line)
        s.num:Show(); s.text:Show()
        prev = s.text
        h = h + 10 + math.max(16, s.text:GetStringHeight() or 16)
    end
    for i = #(step.how or {}) + 1, #f.steps do f.steps[i].num:Hide(); f.steps[i].text:Hide() end
    -- no clickable text in this game: the names as tags under the steps
    local x = 0
    for i, t in ipairs(f.tags) do
        local r = not f.hyper and refs[i] or nil
        t.ref = r
        if r then
            t.text:SetText(FT.Trunc(r[3], 22))
            local w = math.ceil(t.text:GetStringWidth() or 40) + 18
            t:SetWidth(w)
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", (prev == f.howTitle and 0 or -26) + x, -12)
            t:Show()
            x = x + w + 6
        else
            t:Hide()
        end
    end
    if not f.hyper and refs[1] then h = h + 32 end
    f.howTitle:SetShown(step.how ~= nil and #step.how > 0)
    f.go:SetShown(step.go ~= nil)
    f.go.label:SetText(T.GoButton(step))
    f:SetHeight(math.floor(h + (step.go and 60 or 20)))
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
    if dim then dim:Show() end
    f:Show()
    f:Raise()
end

function K.Hide() if card then card:Hide() end; if dim then dim:Hide() end end
function K.Shown() return card ~= nil and card:IsShown() end
hooksecurefunc(FT, "SelectTab", function() K.Hide() end)
