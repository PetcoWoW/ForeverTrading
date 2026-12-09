-- Wolf: the Wolf Pack's page (Update 82; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L
local UI = FT.UI

---------------------------------------------------------------------------
-- (Update 82) The Pack button in the window's header (a dot when an invite waits) and the page it opens: your
-- pack and where each stands, invites with Accept / Not now, the Wolfs you know with Invite, and add by name.
-- A panel over the window, opened by you: no pop-ups.
---------------------------------------------------------------------------
local PP = {}
FT.PackPanel = PP
local panel, button
local W, ROW = 340, 22
local MAX_ROWS = 6
-- the intro's room: three lines, taller with the larger text sizes (the cleanup: at the largest it ran into
-- "Your pack" below it)
local function SubH() return 44 + 12 * (tonumber(FT.S and FT.S.textSize) or 0) end

local function Ago(t) return t and FT.Ago and FT.Ago(t) or "" end

local function Row(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW)
    r.name = UI.Text(r, 12, "text")
    r.name:SetPoint("LEFT", 2, 0)
    r.b2 = UI.Button(r, "", 10, 20, "default")
    r.b2:SetPoint("RIGHT", 0, 0)
    r.b1 = UI.Button(r, "", 10, 20, "default")
    r.b1:SetPoint("RIGHT", r.b2, "LEFT", -6, 0)
    r.note = UI.Text(r, 10, "dim", "RIGHT")
    r.note:SetPoint("RIGHT", r.b1, "LEFT", -8, 0)
    r.name:SetPoint("RIGHT", r.note, "LEFT", -8, 0)
    if r.name.SetWordWrap then r.name:SetWordWrap(false) end
    return r
end

local function SetBtn(b, label, fn)
    if not label then b:Hide() return end
    b:SetLabel(label)
    b:FitText(14)
    b.onClick = function() fn() end
    b:Show()
end

local function Section(p, title)
    local s = CreateFrame("Frame", nil, p)
    s.title = UI.Text(s, 12, "accent")
    s.title:SetPoint("TOPLEFT", 0, 0)
    s.title:SetText(title)
    s.empty = UI.Text(s, 11, "dim")
    s.empty:SetPoint("TOPLEFT", 0, -20)
    s.empty:SetPoint("RIGHT", 0, 0)
    if s.empty.SetWordWrap then s.empty:SetWordWrap(true) end
    s.rows = {}
    for i = 1, MAX_ROWS do
        local r = Row(s)
        r:SetPoint("TOPLEFT", 0, -18 - (i - 1) * (ROW + 2))
        r:SetPoint("RIGHT", 0, 0)
        r:Hide()
        s.rows[i] = r
    end
    return s
end

-- fill a section: items { name, note, b1 = { label, fn }, b2 = { label, fn } }; its height back
local function Fill(s, items, emptyText)
    for i, r in ipairs(s.rows) do
        local x = items[i]
        r:SetShown(x ~= nil)
        if x then
            r.name:SetText(x.name)
            r.note:SetText(x.note or "")
            SetBtn(r.b2, x.b2 and x.b2[1], x.b2 and x.b2[2])
            SetBtn(r.b1, x.b1 and x.b1[1], x.b1 and x.b1[2])
            r.note:ClearAllPoints()
            r.note:SetPoint("RIGHT", (x.b1 and r.b1) or (x.b2 and r.b2) or r, x.b1 and "LEFT" or x.b2 and "LEFT" or "RIGHT", -8, 0)
        end
    end
    local n = math.min(#items, MAX_ROWS)
    s.empty:SetShown(n == 0 and emptyText ~= nil)
    s.empty:SetText(emptyText or "")
    local h = 18 + (n > 0 and n * (ROW + 2) or (emptyText and 30 or 0)) + 10
    s:SetHeight(h)
    return h
end

local function Build()
    local p = CreateFrame("Frame", nil, UIParent)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetFrameLevel(60)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p:SetWidth(W)
    UI.Skin(p, "popup", "bg1")
    local blocker = CreateFrame("Button", nil, UIParent)
    blocker:SetAllPoints(UIParent)
    blocker:SetFrameStrata("FULLSCREEN_DIALOG")
    blocker:SetFrameLevel(50)
    blocker:SetScript("OnClick", function() p:Hide() end)
    blocker:Hide()
    p:SetScript("OnShow", function() blocker:Show(); PP.Refresh() end)
    p:SetScript("OnHide", function() blocker:Hide() end)

    p.head = UI.Text(p, 14, "text")
    p.head:SetPoint("TOPLEFT", 14, -12)
    p.head:SetText(L["Wolf Pack"])
    p.close = UI.CloseButton(p, function() p:Hide() end)
    p.close:SetPoint("TOPRIGHT", -8, -8)
    p.sub = UI.Text(p, 11, "dim")
    p.sub:SetPoint("TOPLEFT", p.head, "BOTTOMLEFT", 0, -6)
    p.sub:SetPoint("RIGHT", -14, 0)
    p.sub:SetHeight(SubH())
    p.sub:SetJustifyV("TOP")
    if p.sub.SetWordWrap then p.sub:SetWordWrap(true) end
    p.sub:SetText(L["Friends who craft together: your Wolfs share how many crafting materials each of you holds (counts only), and Mass craft counts them. Same realm and faction."])

    p.invites = Section(p, L["Invites"])
    p.members = Section(p, L["Your pack"])
    p.known = Section(p, L["Wolfs you know"])
    p.check = UI.Button(p, L["Check again"], 10, 20, "default", function()
        if FT.Pack.Check(true) then p.checkNote:SetText(L["Asked your guild, group and online friends..."]) end
        C_Timer.After(4, PP.Refresh)
    end)
    p.check:FitText(14)
    p.check:SetPoint("TOPRIGHT", p.known, "TOPRIGHT", 0, 2)
    p.check:SetTip(L["Check again"], L["Asks your guild, your group and your online friends whose Wolf is there. Nobody else is asked."])
    p.checkNote = UI.Text(p, 10, "dim", "RIGHT")
    p.checkNote:SetPoint("RIGHT", p.check, "LEFT", -8, 0)

    local function AddTyped()
        local t = (p.add:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if t ~= "" then FT.Pack.Invite(t); p.add:SetValue(""); PP.Refresh() end
    end
    p.add = UI.Input(p, 180, 22, L["or a full name: Petco Forever"], nil, AddTyped)
    p.addBtn = UI.Button(p, L["Invite"], 10, 22, "default", AddTyped)
    p.addBtn:FitText(16)
    p.addBtn:SetPoint("BOTTOMRIGHT", -14, 12)
    p.add:SetPoint("BOTTOMLEFT", 14, 12)
    p.add:SetPoint("RIGHT", p.addBtn, "LEFT", -6, 0)
    p:Hide()
    return p
end

function PP.Refresh()
    if not (panel and panel:IsShown()) then PP.Dot() return end
    local PK = FT.Pack
    local y = -12 - 20 - SubH() - 14
    -- invites (only when there are some)
    local inv = {}
    for _, x in ipairs(PK.Invites()) do
        inv[#inv + 1] = { name = x.display, note = Ago(x.t), b1 = { L["Accept"], function() PK.Accept(x.name); PP.Refresh() end },
            b2 = { L["Not now"], function() PK.NotNow(x.name); PP.Refresh() end } }
    end
    panel.invites:SetShown(#inv > 0)
    local function Place(s, h)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", 14, y)
        s:SetPoint("RIGHT", -14, 0)
        y = y - h
    end
    if #inv > 0 then Place(panel.invites, Fill(panel.invites, inv)) end
    -- your pack
    local mem = {}
    for _, m in ipairs(PK.Members()) do
        mem[#mem + 1] = { name = m.display,
            note = m.sharing and FT.C("up", string.format(L["sharing, %s"], Ago(m.t))) or L["waiting for them to add you"],
            b2 = { L["Remove"], function() PK.Leave(m.name); PP.Refresh() end } }
    end
    Place(panel.members, Fill(panel.members, mem, L["Nobody yet: invite a Wolf you know below, or type a name."]))
    -- Wolfs you know
    local kn = {}
    for _, k in ipairs(PK.Known()) do
        kn[#kn + 1] = { name = k.display, b2 = { L["Invite"], function() PK.Invite(k.name); PP.Refresh() end } }
    end
    Place(panel.known, Fill(panel.known, kn, L["No Wolfs among your guild, group or online friends yet. They show here when their Wolf answers."]))
    panel:SetHeight(-y + 12 + 22 + 12)
    PP.Dot()
end

function PP.Frame() return panel end

-- the dot on the header button: an invite waits
function PP.Dot()
    if not button then return end
    local n = FT.Pack and FT.Pack.On() and #FT.Pack.Invites() or 0
    button.dot:SetShown(n > 0)
end

function PP.Toggle(on)
    if not FT.Pack or not FT.Pack.On() then
        FT.Print(L["The Wolf Pack comes with Wolf's closed beta."])
        return
    end
    panel = panel or Build()
    if on == nil then on = not panel:IsShown() end
    if not on then panel:Hide() return end
    panel:ClearAllPoints()
    local anchor = button or WolfOfBootyBayFrame or UIParent
    if button then panel:SetPoint("TOPRIGHT", button, "BOTTOMRIGHT", 0, -6) else panel:SetPoint("CENTER", anchor, "CENTER") end
    panel:Show()
    FT.Pack.Check()
    C_Timer.After(4, PP.Refresh)
end

-- the header's Pack button (UI\Main.lua puts it beside the gear)
function PP.Button(header)
    local b = UI.Button(header, L["Pack"], 10, 24, "default", function() PP.Toggle() end)
    b:FitText(16)
    b:SetTip(L["Wolf Pack"], L["Friends who craft together: your Wolfs share material counts, and Mass craft counts theirs. Invites, and the Wolfs you know."])
    b.dot = UI.Dot(b, 7, "accent", 1, "OVERLAY")
    b.dot:SetPoint("TOPRIGHT", -2, -2)
    b.dot:Hide()
    button = b
    PP.Dot()
    return b
end

FT.On("FT_CREW_CHANGED", function() FT.Debounce("packPanel", 0.3, PP.Refresh) end)
