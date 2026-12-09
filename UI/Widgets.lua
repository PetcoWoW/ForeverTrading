-- Wolf: widgets (buttons, inputs, lists, badges, sparklines...)
local ADDON, FT = ...
local UI = FT.UI
local C = UI.C
local L = FT.L

-- small helpers: text that wraps (on clients that can), a frame moved by dragging it
function UI.Wrap(fs) return UI.WordWrap(fs, true) end
function UI.Draggable(frame)
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
end

-- A window of its own (a dialog): over the game at its strata, in front when clicked, moved by dragging, kept on the
-- screen, in the window look; at `y` above the middle (x to the right). opts: strata ("DIALOG"), x, y, named (its
-- global name: Esc closes it), bar (the accent line along its top), color (its fill: bg1).
function UI.Dialog(name, w, h, opts)
    opts = opts or {}
    UI.ResolveFont()
    local d = CreateFrame("Frame", name, UIParent)
    d:SetSize(w, h)
    d:SetPoint("CENTER", opts.x or 0, opts.y or 40)
    d:SetFrameStrata(opts.strata or "DIALOG")
    d:SetToplevel(true)
    d:EnableMouse(true)
    d:SetMovable(true)
    d:SetClampedToScreen(true)
    d:RegisterForDrag("LeftButton")
    UI.Draggable(d)
    UI.Skin(d, "window", opts.color or "bg1")
    if opts.bar then
        local bar = UI.RoundTex(d, "ARTWORK", "accent", 1, nil, "top", UI.RADIUS - 1)
        bar:SetHeight(2)
        bar:SetPoint("TOPLEFT", 1, -1)
        bar:SetPoint("TOPRIGHT", -1, -1)
    end
    if name and opts.esc ~= false then
        tinsert(UISpecialFrames, name)
        -- (Update 109) Escape closes this first, Wolf's window on the next press
        if FT.EscFirst then FT.EscFirst(d) end
    end
    d:Hide()
    return d
end

-- a dialog's head: its icon (size) top left and its title beside it, room left on the right for buttons
function UI.DialogHead(d, size, x, y)
    d.icon = UI.Icon(d, size or 30)
    d.icon:SetPoint("TOPLEFT", x or 16, y or -14)
    d.title = UI.Text(d, 14, "text")
    d.title:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 10, -1)
    d.title:SetPoint("RIGHT", -110, 0)
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
-- (Update 76, Jay's pick: B's buttons) engraved - a dark face with a gold edge and a faint top light; the main one
-- red with gold, like the game's own
local STYLES = {
    default = { bg = "bg2", bgA = 1, hover = "bg3", hoverA = 1, text = { 0.88, 0.81, 0.61 }, hoverText = "text", border = "accent", borderA = 0.42, engraved = true },
    primary = { bg = { 0.46, 0.09, 0.07 }, bgA = 1, hover = { 0.60, 0.13, 0.10 }, hoverA = 1, text = { 1, 0.90, 0.60 }, border = "accent", borderA = 0.85, engraved = true },
    ghost = { bg = "bg2", hover = "bg2", text = "muted", hoverText = "text", bgA = 0, hoverA = 1 },
}
-- buy and sell: a tint of their colour, a stronger one under the mouse
for _, tone in ipairs({ "up", "down" }) do
    STYLES[tone] = { bg = tone, hover = tone, text = tone, border = tone, bgA = 0.14, hoverA = 0.26, borderA = 0.45 }
end

-- the classic look: the game's red button paints itself (normal, pushed, lit, disabled); only the label is ours:
-- gold, white under the mouse or when chosen, grey when off, green / red for the buy and sell styles
local function PaintGame(b, hover)
    local s = b.style
    if b.active then
        UI.SetTextColor(b.label, "text")
        if b.LockHighlight then b:LockHighlight() end
        return
    end
    if b.UnlockHighlight then b:UnlockHighlight() end
    if b.disabled then
        UI.SetTextColor(b.label, "dim")
    elseif s.text == "up" or s.text == "down" then
        UI.SetTextColor(b.label, s.text)
    else
        UI.SetTextColor(b.label, hover and "text" or "accent")
    end
end

-- (face colour, its alpha, label colour) for a button's state
local function Look(s, b, hover)
    if b.active then return s.activeBg or "bg3", 1, s.activeText or "accent" end
    if b.disabled then return "bg2", ((s.bgA or 1) > 0) and 0.7 or 0, "dim" end
    if hover then return s.hover, s.hoverA or 1, s.hoverText or s.text end
    return s.bg, s.bgA or 1, s.text
end
local function Paint(b, hover)
    if b.game then return PaintGame(b, hover) end
    local face, alpha, ink = Look(b.style, b, hover)
    UI.SetTexColor(b.bg, face, alpha)
    UI.SetTextColor(b.label, ink)
end

-- a button style by name (for a button that changes its look)
function UI.ButtonStyle(name)
    return STYLES[name] or STYLES.default
end

-- the game's red button (the classic look, every style but ghost); nil when the client hasn't the template
local function GameButton(parent, style)
    -- (Update 76) only the main button is the game's red one; the rest are the engraved ones (B), in every look
    if not UI.Classic() or style ~= "primary" then return nil end
    local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
    if not ok or not b then return nil end
    -- its own text stays empty: the label is ours (our font, our size)
    local fs = b.GetFontString and b:GetFontString()
    if fs then fs:SetText("") end
    b.game = true
    return b
end

function UI.Button(parent, text, w, h, style, onClick)
    local b = GameButton(parent, style or "default") or CreateFrame("Button", nil, parent)
    h = UI.ControlH(h)
    b:SetSize(w or 80, h)
    b.style = UI.ButtonStyle(style or "default")
    b.bg = UI.RoundTex(b, "BACKGROUND", "bg2", b.game and 0 or 1)
    b.bg:SetAllPoints()
    if b.game then b.bg:Hide() end
    if b.style.border and not b.game then UI.Border(b, b.style.border, b.style.borderA) end
    -- the engraving: a faint light on the top half
    if b.style.engraved and not b.game then
        b.shine = UI.Tex(b, "BORDER", "text", 0.05)
        b.shine:SetPoint("TOPLEFT", 1, -1)
        b.shine:SetPoint("TOPRIGHT", -1, -1)
        b.shine:SetHeight(math.floor(h / 2))
    end
    local label = UI.Text(b, 12, b.style.text, "CENTER")
    label:SetPoint("CENTER")
    label:SetText(text or "")
    b.label = label
    b:RegisterForClicks("RightButtonUp", "LeftButtonUp")
    b:SetScript("OnEnter", function(me)
        Paint(me, true)
        local tip = me.tip
        if tip then UI.TipText(me, tip[1], tip[2]) end
    end)
    b:SetScript("OnLeave", function(me)
        Paint(me, false)
        if me.tip then GameTooltip:Hide() end
    end)
    -- hooked, not set: the game's button swaps its pushed art in these
    local Script = b.game and b.HookScript or b.SetScript
    -- (Update 109, time to click: "it should feel good to click") a press pushes the label in and dims the button a
    -- touch, at once - the click is felt before its result lands
    Script(b, "OnMouseDown", function(self)
        if not self.disabled then
            self.label:SetPoint("CENTER", self.game and 1 or 0, self.game and -2 or -1)
            self:SetAlpha(0.82)
        end
    end)
    Script(b, "OnMouseUp", function(self) self.label:SetPoint("CENTER", 0, 0); self:SetAlpha(1) end)
    b:HookScript("OnHide", function(self) self:SetAlpha(1) end)
    b:SetScript("OnClick", function(me, which)
        local run = not me.disabled and me.onClick
        if run then run(me, which) end
    end)
    b.onClick = onClick
    function b:SetLabel(t) self.label:SetText(t) end
    function b:SetActive(on)
        self.active = on and true or false
        Paint(self, self:IsMouseOver())
    end
    function b:SetUsable(on)
        self.disabled = not on
        -- the game's button shows its greyed art when disabled (hovering still shows a tip)
        if self.game then
            if on then self:Enable() else self:Disable() end
        end
        Paint(self, false)
    end
    function b:SetTip(title, body) self.tip = title and { title, body } or nil end
    function b:FitText(pad)
        local words = self.label:GetStringWidth()
        self:SetWidth(math.ceil(words) + (pad or 20))
    end
    Paint(b, false)
    return b
end

-- a window's close button: the game's red X in the classic look, a plain × in the dark one
function UI.CloseButton(parent, onClick, size)
    if UI.Classic() then
        local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelCloseButton")
        if ok and b then
            b:SetSize(size or 30, size or 30)
            b:SetScript("OnClick", function() onClick() end)
            return b
        end
    end
    local b = UI.Button(parent, "×", size or 30, size or 30, "ghost", onClick)
    b.label:SetFont(UI.FONT, UI.Size(18), "")
    return b
end

-- a row of buttons where one is chosen: options = { { value, label }, ... }
function UI.Segmented(parent, options, onChange, h)
    h = h or 22
    local f = CreateFrame("Frame", nil, parent)
    -- (Update 76, Jay's pick: A's tabs) every look: one flat bar, a thin gold edge, a hairline between the choices,
    -- the chosen one in gold with a gold line under it (the classic look's row of red buttons went)
    local classic = false
    UI.Fill(f, "bg1")
    UI.Border(f, "accent", 0.35)
    f.buttons = {}
    local x = 0
    for _, opt in ipairs(options) do
      if opt.label then
        -- (Update 72) a quiet word before a run of buttons ("Flip", "Farm"), with room on its left
        local t = UI.Text(f, 11, "dim")
        x = x + (x > 4 and 10 or 2)
        t:SetPoint("LEFT", x, 0)
        t:SetText(opt.label)
        x = x + math.ceil(t:GetStringWidth()) + 6
      else
        local i = #f.buttons + 1
        if #f.buttons > 0 then
            local sep = UI.Tex(f, "ARTWORK", "accent", 0.18)
            sep:SetWidth(1)
            sep:SetPoint("TOP", f, "TOPLEFT", x, -4)
            sep:SetPoint("BOTTOM", f, "BOTTOMLEFT", x, 4)
            x = x + 1
        end
        local b = UI.Button(f, opt[2], 10, h, "ghost")
        b.style = { bg = "bg3", hover = "bg3", activeBg = "bg3", bgA = 0, hoverA = 0.5,
            text = "muted", hoverText = "text", activeText = "accent" }
        b.under = UI.Tex(b, "OVERLAY", "accent", 1)
        b.under:SetHeight(2)
        b.under:SetPoint("BOTTOMLEFT", 1, 1)
        b.under:SetPoint("BOTTOMRIGHT", -1, 1)
        b.under:Hide()
        b:FitText(22)
        b:SetPoint("LEFT", x, 0)
        x = x + b:GetWidth()
        b.value = opt[1]
        -- (95.5) a choice that isn't plain says what it is on hover: { value, text, tip = "..." }
        if opt.tip then b:SetTip(opt[2], opt.tip) end
        b.onClick = function()
            f:SetValue(opt[1])
            if onChange then onChange(opt[1]) end
        end
        f.buttons[i] = b
      end
    end
    f:SetSize(x, h)
    function f:SetValue(v)
        self.value = v
        for _, b in ipairs(self.buttons) do
            b:SetActive(b.value == v)
            if b.under then b.under:SetShown(b.value == v) end
        end
    end
    return f
end

-- the classic look: the game's own tabs (TabButtonTemplate), standing on the header's bottom line; nil when the
-- client hasn't them (then: the text tabs below)
local navN = 0
local function GameTabs(parent, items, onSelect)
    if not (UI.Classic() and PanelTemplates_SelectTab and PanelTemplates_DeselectTab and PanelTemplates_TabResize) then return nil end
    local f = CreateFrame("Frame", nil, parent)
    local ok = pcall(function()
        f.tabs = {}
        local x = 0
        for _, it in ipairs(items) do
            navN = navN + 1
            local b = CreateFrame("Button", "WolfOfBootyBayNavTab" .. navN, f, "TabButtonTemplate")
            b:SetText(it[2])
            PanelTemplates_TabResize(b, 0)
            local fs = b:GetFontString()
            local w = math.max(b:GetWidth() or 0, math.ceil(fs and fs:GetStringWidth() or 0) + 24)
            b:SetWidth(w)
            b.textW = w - 24 -- (86.1) the name's width, for Fit
            b:SetPoint("BOTTOMLEFT", x, -2)
            x = x + w - 2
            b.key = it[1]
            b:SetScript("OnClick", function(me) return onSelect(me.key) end)
            f.tabs[#f.tabs + 1] = b
        end
        f:SetSize(x + 2, 44)
        -- (Update 86.1) into `maxW`: less room around each name (24 down to 6), the game's tab drawn to the width
        function f:Fit(maxW)
            if not maxW or maxW <= 0 then return end
            local xx
            for pad = 24, 6, -3 do
                xx = 0
                for _, b in ipairs(self.tabs) do
                    local fs = b:GetFontString()
                    local tw = fs and fs:GetStringWidth() or 0
                    if tw <= 0 then tw = b.textW or 40 end
                    local w = math.ceil(tw) + pad
                    pcall(PanelTemplates_TabResize, b, 0, w)
                    b:SetWidth(w)
                    b:ClearAllPoints()
                    b:SetPoint("BOTTOMLEFT", xx, -2)
                    xx = xx + w - 2
                end
                if xx + 2 <= maxW then break end
            end
            self:SetWidth(xx + 2)
            return xx + 2
        end
        function f:SetValue(key)
            self.value = key
            for _, b in ipairs(self.tabs) do
                if b.key == key then PanelTemplates_SelectTab(b) else PanelTemplates_DeselectTab(b) end
            end
        end
        f:SetValue(items[1] and items[1][1])
    end)
    if ok then return f end
    -- half built: out of sight
    f:Hide()
    return nil
end

-- top navigation: text tabs with an accent line under the chosen one
function UI.NavTabs(parent, items, onSelect)
    local game = GameTabs(parent, items, onSelect)
    if game then return game end
    local f = CreateFrame("Frame", nil, parent)
    f.tabs = {}
    local x = 0
    -- a tab's words brighten under the mouse, unless it's the one you're on (that one is bright already)
    local function Lit(me, on)
        if f.value == me.key then return end
        UI.SetTextColor(me.text, on and "text" or "muted")
    end
    for _, it in ipairs(items) do
        local b = CreateFrame("Button", nil, f)
        local words = UI.Text(b, 13, "muted", "CENTER")
        words:SetPoint("CENTER", 0, 1)
        words:SetText(it[2])
        b.text = words
        local w = 18 + math.ceil(words:GetStringWidth())
        b:SetSize(w, 44)
        b:SetPoint("LEFT", x, 0)
        x = x + w
        -- (89.5, Jay: "the underline can go, the tab already glows white") no line under the tab you're on
        local under = UI.Tex(b, "OVERLAY", "accent", 1)
        under:SetHeight(2)
        under:SetPoint("BOTTOMLEFT", 7, 0)
        under:SetPoint("BOTTOMRIGHT", -7, 0)
        under:Hide()
        b.line, b.key = under, it[1]
        b:SetScript("OnEnter", function(me) Lit(me, true) end)
        b:SetScript("OnLeave", function(me) Lit(me, false) end)
        b:SetScript("OnClick", function(me) return onSelect(me.key) end)
        f.tabs[#f.tabs + 1] = b
    end
    f:SetSize(x, 44)
    function f:SetValue(key)
        self.value = key
        for _, b in ipairs(self.tabs) do
            b.line:Hide()
            local on = b.key == key
            UI.SetTextColor(b.text, on and "text" or "muted")
        end
    end
    -- (Update 86.1, Jay: Holdings ran into the arrows) into `maxW`: less room around each name first (18 down to
    -- 8), then a size smaller
    function f:Fit(maxW)
        if not maxW or maxW <= 0 then return end
        local function Lay(pad)
            local xx = 0
            for _, b in ipairs(self.tabs) do
                local w = math.ceil(b.text:GetStringWidth()) + pad
                b:SetWidth(w)
                b:ClearAllPoints()
                b:SetPoint("LEFT", xx, 0)
                xx = xx + w
            end
            self:SetWidth(xx)
            return xx
        end
        for _, b in ipairs(self.tabs) do b.text:SetFont(UI.FONT, UI.Size(13), "") end
        for pad = 18, 8, -2 do local w = Lay(pad); if w <= maxW then return w end end
        for _, b in ipairs(self.tabs) do b.text:SetFont(UI.FONT, UI.Size(12), "") end
        return Lay(8)
    end
    return f
end

-- a filter pill
function UI.Chip(parent, text, onClick)
    local b = CreateFrame("Button", nil, parent)
    local face = UI.RoundTex(b, "BACKGROUND", "bg2", 1)
    face:SetAllPoints()
    UI.Border(b, "line")
    local words = UI.Text(b, 11, "muted", "CENTER")
    words:SetPoint("CENTER")
    b.bg, b.label = face, words
    local function Fit(me) me:SetWidth(18 + math.ceil(me.label:GetStringWidth())) end
    -- on: gold; off: quiet, lighter under the mouse
    local function Dress(me, hover)
        if me.on then
            UI.SetTexColor(me.bg, "accent", 0.12)
            me:SetBorderColor("accent", 0.8)
            UI.SetTextColor(me.label, "accent")
            return
        end
        UI.SetTexColor(me.bg, hover and "bg3" or "bg2", 1)
        me:SetBorderColor("line", 1)
        UI.SetTextColor(me.label, hover and "text" or "muted")
    end
    words:SetText(text)
    b:SetHeight(20)
    Fit(b)
    b:SetScript("OnEnter", function(me) Dress(me, true) end)
    b:SetScript("OnLeave", function(me) Dress(me, false) end)
    b:SetScript("OnClick", function(me) if onClick then return onClick(me) end end)
    function b:SetOn(on)
        self.on = on and true or false
        Dress(self, false)
    end
    function b:SetLabel(t)
        self.label:SetText(t)
        Fit(self)
    end
    Dress(b, false)
    return b
end

-- lay chips out left to right, wrapping is not needed: returns the width used
function UI.RowLayout(parent, items, x, y, gap)
    local step = gap or 6
    for _, piece in ipairs(items) do
        piece:ClearAllPoints()
        piece:SetPoint("TOPLEFT", parent, x, y)
        x = x + piece:GetWidth() + step
    end
    return x
end

---------------------------------------------------------------------------
-- Text input
---------------------------------------------------------------------------
function UI.Input(parent, w, h, placeholder, onChange, onEnter)
    local e = CreateFrame("EditBox", nil, parent)
    e:SetSize(w or 160, UI.ControlH(h))
    e:SetAutoFocus(false)
    e:SetFont(UI.FONT, UI.Size(12), "")
    e:SetTextColor(UI.RGB("text"))
    e:SetTextInsets(8, 8, 0, 0)
    if not UI.InputEdge(e) then
        UI.Fill(e, "bg2")
        UI.Border(e, "line")
    end
    e.ph = UI.Text(e, 12, "dim")
    e.ph:SetPoint("LEFT", 8, 0)
    e.ph:SetPoint("RIGHT", -8, 0)
    e.ph:SetText(placeholder or "")
    -- the grey hint shows only in an empty box you're not typing in
    local function Hint(me) me.ph:SetShown(not me:HasFocus() and me:GetText() == "") end
    local function Focus(me, on)
        me:SetBorderColor(on and "accent" or "line", on and 0.9 or 1)
        Hint(me)
    end
    e:SetScript("OnEditFocusGained", function(me) Focus(me, true) end)
    e:SetScript("OnEditFocusLost", function(me) Focus(me, false) end)
    e:SetScript("OnTextChanged", function(me, typed)
        Hint(me)
        if typed and onChange then return onChange(me:GetText()) end
    end)
    e:SetScript("OnEscapePressed", function(me) me:ClearFocus() end)
    e:SetScript("OnEnterPressed", function(me)
        me:ClearFocus()
        if onEnter then return onEnter(me:GetText()) end
    end)
    function e:SetValue(t)
        self:SetText(t or "")
        Hint(self)
    end
    return e
end

-- A question in the addon's style (dark, light or classic):
-- opts = { title, text, ok, cancel, okStyle, onOK, onCancel (Cancel, Esc or closed any other way), input (a box
--          to type in, with this text: onOK(typed)),
--          owner (the same owner may change its question in place; another one's open question is cancelled
--          first), okDelay (seconds the OK button waits: a price that just changed) }.
-- The game's own popups look like the game and can't show our language on their buttons.
local confirm
local WIDE = 420
function UI.Confirm(opts)
    local d = confirm
    if not d then
        UI.ResolveFont()
        d = CreateFrame("Frame", "WolfOfBootyBayConfirm", UIParent, UI.EdgeTemplate())
        -- above every window (the full-screen Wolf included)
        d:SetFrameStrata("FULLSCREEN_DIALOG")
        d:SetFrameLevel(100)
        d:SetToplevel(true)
        d:SetClampedToScreen(true)
        d:EnableMouse(true)
        d:SetMovable(true)
        d:RegisterForDrag("LeftButton")
        UI.Draggable(d)
        d:SetWidth(WIDE)
        if UI.Skin(d, "window", "bg1") == 1 then -- (the dark look: a gold line along the top)
            local band = UI.RoundTex(d, "ARTWORK", "accent", 1, nil, "top", UI.RADIUS - 1)
            band:SetHeight(2)
            band:SetPoint("TOPLEFT", 1, -1)
            band:SetPoint("TOPRIGHT", -1, -1)
            d.accent = band
        end
        d.logo = UI.Icon(d, 22)
        d.logo:SetIcon(FT.LOGO)
        d.logo:SetPoint("TOPLEFT", 18, -18)
        local head = UI.Text(d, 14, "text")
        head:SetPoint("LEFT", d.logo, "RIGHT", 10, 0)
        head:SetPoint("RIGHT", -18, 0)
        local body = UI.Text(d, 12, "muted")
        body:SetPoint("TOPLEFT", 18, -54)
        body:SetWidth(WIDE - 36) -- (a fixed width: its height is known at once)
        UI.Wrap(body)
        body:SetJustifyV("TOP")
        d.title, d.text = head, body
        local no = UI.Button(d, "", 10, 26, "default", function() d:Hide() end)
        no:SetPoint("BOTTOMRIGHT", -18, 16)
        d.cancel = no
        local function Yes()
            local ok = d.onOK
            d.accepted = true
            -- the action first, while the button you clicked is still on the screen (the game lets an addon buy,
            -- post or cancel only right in your click), then the window goes - unless the action asked again
            if ok then ok() end
            if d.accepted then d:Hide() end
        end
        d.ok = UI.Button(d, "", 10, 26, "primary", Yes)
        d:SetScript("OnHide", function()
            local cancel
            if not d.accepted then cancel = d.onCancel end
            d.onCancel, d.onOK = nil, nil
            -- hidden with the whole interface (Alt+Z): it doesn't come back without its question
            d:Hide()
            if cancel then cancel() end
        end)
        d.ok:SetPoint("RIGHT", no, "LEFT", -8, 0)
        table.insert(UISpecialFrames, "WolfOfBootyBayConfirm")
        d:Hide()
        confirm = d
    end
    local owner = opts.owner or opts
    -- another owner's question still open: it's cancelled first (its Cancel runs)
    local pending = d:IsShown() and d.owner ~= owner and d.onCancel
    if pending then
        d.onCancel = nil
        pending()
    end
    d.owner = owner
    d.accepted = false
    d.onOK, d.onCancel = opts.onOK, opts.onCancel
    d:SetScale(FT.S.scale or 1)
    d.title:SetText(opts.title or "Wolf")
    d.text:SetText(opts.text or "")
    local yes, no = d.ok, d.cancel
    yes.style = UI.ButtonStyle(opts.okStyle or "primary")
    d.ok:SetLabel(opts.ok or L["Continue"])
    d.ok:FitText(32)
    d.ok:SetActive(false)
    d.ok:SetUsable(not opts.okDelay)
    if opts.okDelay then
        C_Timer.After(opts.okDelay, function()
            local same = d:IsShown() and d.owner == owner -- (the same question still up)
            if same then d.ok:SetUsable(true) end
        end)
    end
    no:SetLabel(opts.cancel or L["Cancel"])
    no:FitText(32)
    -- a text to type (opts.input = its starting text): Enter is OK, and onOK gets what was typed
    local extra = 0
    if opts.input then
        if not d.input then
            d.input = UI.Input(d, WIDE - 36, 26, "", nil, function() d.ok:Click() end)
        end
        d.input:ClearAllPoints()
        d.input:SetPoint("TOPLEFT", d.text, "BOTTOMLEFT", 0, -12)
        d.input:SetValue(opts.input)
        d.input:Show()
        d.input:SetFocus()
        d.input:HighlightText()
        local onOK = opts.onOK
        d.onOK = function() if onOK then onOK(d.input:GetText()) end end
        extra = 38
    elseif d.input then
        d.input:Hide()
    end
    -- top, the words, the box if any, room, the buttons, the bottom
    local tall = 54 + math.ceil(d.text:GetStringHeight()) + extra + 20 + 26 + 16
    d:SetHeight(tall)
    d:ClearAllPoints()
    d:SetPoint("CENTER", 0, 120)
    d:Show()
    d:Raise()
end

-- the question closed from outside (as Cancel); owner: only that one's question
function UI.CloseConfirm(owner)
    local d = confirm
    if not (d and d:IsShown()) then return end
    if owner ~= nil and d.owner ~= owner then return end
    d:Hide()
end

-- a "×" at the end of an input that empties it (shown while there is text); onClear() after
function UI.ClearButton(e, onClear)
    local function Empty()
        e:SetValue("")
        e:ClearFocus()
        if onClear then onClear() end
    end
    local b = UI.Button(e, "×", 20, 20, "ghost", Empty)
    b.label:SetFont(UI.FONT, UI.Size(15), "")
    b:SetPoint("RIGHT", -2, 0)
    b:SetFrameLevel(e:GetFrameLevel() + 3)
    b:SetTip(L["Clear"])
    e:SetTextInsets(8, 24, 0, 0)
    e.ph:SetPoint("RIGHT", -24, 0)
    b:Hide()
    e:HookScript("OnTextChanged", function(box) b:SetShown(#box:GetText() > 0) end)
    return b
end

-- "12.5" (gold), "12g 50s", "75s", "3g20s15c" -> copper; nil when empty or unreadable
local COPPER_PER = { g = 10000, s = 100, c = 1 }
local RU_UNITS = { ["з"] = "g", ["З"] = "g", ["с"] = "s", ["С"] = "s", ["м"] = "c", ["М"] = "c" } -- (two bytes each)
function FT.ParseMoney(str)
    local text = type(str) == "string" and str:lower()
    if not text then return nil end
    for ru, unit in pairs(RU_UNITS) do text = text:gsub(ru, unit) end
    text = text:gsub("%s+", ""):gsub(",", ".")
    if text == "" then return nil end
    local gold = tonumber(text) -- a bare number is gold
    if gold then return math.floor(gold * 10000 + 0.5) end
    local copper, found = 0, false
    for amount, unit in text:gmatch("([%d%.]+)([gsc])") do
        local n = tonumber(amount)
        if n == nil then return nil end
        copper, found = copper + n * COPPER_PER[unit], true
    end
    if not found then return nil end
    return math.floor(copper + 0.5)
end

---------------------------------------------------------------------------
-- Money input: three number boxes - gold, silver, copper - each with its coin
-- onCommit(copper or nil when all are empty) runs on Enter and when a box loses focus
---------------------------------------------------------------------------
-- small: the narrow one for cards (gold up to 99,999); noCopper: gold and silver only (auction prices)
function UI.MoneyInput(parent, onCommit, small, noCopper)
    local f = CreateFrame("Frame", nil, parent)
    f.boxes = {}
    -- each box: its coin, its width, how many digits (narrow on cards: gold up to 99,999)
    local coins = {
        { coin = "Gold", w = small and 42 or 56, digits = small and 5 or 7, per = 10000 },
        { coin = "Silver", w = small and 22 or 34, digits = 2, per = 100 },
        { coin = "Copper", w = small and 22 or 34, digits = 2, per = 1 },
    }
    if noCopper then coins[3] = nil end
    local h = small and 22 or 24
    local coinSize = small and 11 or 13
    local coinGap = small and 2 or 3
    local gap = small and 4 or 8
    local x = 0
    for i, def in ipairs(coins) do
        local box = UI.Input(f, def.w, h, "", nil, function() f:Commit() end)
        box:SetNumeric(true)
        box:SetMaxLetters(def.digits)
        box:SetJustifyH("RIGHT")
        box:SetTextInsets(small and 2 or 4, small and 4 or 6, 0, 0)
        box:SetPoint("LEFT", x, 0)
        box:HookScript("OnEditFocusLost", function() if not f.committing then f:Commit() end end)
        box:SetScript("OnTabPressed", function() -- Tab: the next box, its digits selected
            local nextOne = f.boxes[i % #coins + 1]
            nextOne:SetFocus()
            nextOne:HighlightText()
        end)
        local icon = f:CreateTexture(nil, "ARTWORK")
        icon:SetTexture(("Interface\\MoneyFrame\\UI-%sIcon"):format(def.coin))
        icon:SetSize(coinSize, coinSize)
        icon:SetPoint("LEFT", box, "RIGHT", coinGap, 0)
        f.boxes[i] = box
        x = x + def.w + coinGap + coinSize + gap
    end
    f:SetSize(x - gap, h)

    function f:GetValue()
        local copper, any = 0, false
        for i, box in ipairs(self.boxes) do
            local n = tonumber(box:GetText())
            if n then copper, any = copper + n * coins[i].per, true end
        end
        if any then return copper end
        return nil
    end

    -- copper -> the boxes (nil: all empty)
    function f:SetValue(copper)
        local left = copper and math.max(0, math.floor(copper + 0.5))
        for i, box in ipairs(self.boxes) do
            if not left then
                box:SetValue("")
            else
                local per = coins[i].per
                local n = i == 1 and math.floor(left / per) or math.floor((left % coins[i - 1].per) / per)
                box:SetValue(tostring(n))
            end
        end
    end

    function f:HasFocus()
        for _, e in ipairs(self.boxes) do
            if e:HasFocus() then return true end
        end
        return false
    end

    function f:Commit()
        self.committing = true
        local value = self:GetValue()
        if onCommit then onCommit(value) end
        self.committing = false
    end
    return f
end

---------------------------------------------------------------------------
-- Checkbox
---------------------------------------------------------------------------
function UI.Check(parent, label, onChange)
    local b = CreateFrame("Button", nil, parent)
    b.box = CreateFrame("Frame", nil, b)
    b.box:SetSize(14, 14)
    b.box:SetPoint("LEFT")
    if UI.CheckArt(b.box) then
        b.mark = b.box.tick
    else
        UI.Fill(b.box, "bg2")
        UI.Border(b.box, "line")
        local tick = UI.RoundTex(b.box, "OVERLAY", "accent", 1, nil, nil, 2)
        tick:SetPoint("TOPLEFT", 3, -3)
        tick:SetPoint("BOTTOMRIGHT", -3, 3)
        b.mark = tick
    end
    local words = UI.Text(b, 12, "text")
    words:SetPoint("LEFT", b.box, "RIGHT", 8, 0)
    words:SetText(label or "")
    b.text = words
    b:SetSize(math.ceil(words:GetStringWidth()) + 22, 18)
    function b:SetChecked(v)
        local on = v and true or false
        self.checked = on
        self.mark:SetShown(on)
        if on then self.box:SetBorderColor("accent", 0.9) else self.box:SetBorderColor("line", 1) end
    end
    b:SetScript("OnClick", function(me)
        me:SetChecked(not me.checked)
        if onChange then return onChange(me.checked) end
    end)
    b:SetScript("OnEnter", function(me)
        if not me.checked then me.box:SetBorderColor("muted", 1) end
        local tip = me.tip
        if tip then UI.TipText(me, tip[1], tip[2]) end
    end)
    b:SetScript("OnLeave", function(self)
        self:SetChecked(self.checked)
        if self.tip then GameTooltip:Hide() end
    end)
    function b:SetTip(title, body) self.tip = { title, body } end
    b:SetChecked(false)
    return b
end

---------------------------------------------------------------------------
-- Dropdown: options = { { value, text }, ... }
---------------------------------------------------------------------------
local openMenu
local blocker
local ON_TOP = "FULLSCREEN_DIALOG" -- (menus over every window, Wolf's own popups included)

local function CloseMenu()
    if openMenu then openMenu:Hide() end
    openMenu = nil
    if blocker then blocker:Hide() end
end
UI.CloseMenu = CloseMenu

function UI.Dropdown(parent, w, options, onSelect)
    local width = w or 140
    local b = UI.Button(parent, "", width, 24, "default")
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", 8, 0)
    b.label:SetPoint("RIGHT", -20, 0)
    b.label:SetJustifyH("LEFT")
    b.chev = UI.Chevron(b, 8, "muted")
    b.chev:SetPoint("RIGHT", -8, 0)
    b.options = options or {}
    function b:SetOptions(opts) self.options = opts end
    function b:SetValue(v)
        self.value = v
        for _, choice in ipairs(self.options) do
            local value, words = choice[1], choice[2]
            if value == v then self.label:SetText(words) end
        end
    end
    b.onClick = function(self)
        local mine = openMenu ~= nil and openMenu.owner == self -- (its own menu open: the click closes it)
        CloseMenu()
        if mine then return end
        if not blocker then -- a click anywhere else closes the menu
            blocker = CreateFrame("Button", nil, UIParent)
            blocker:SetFrameStrata(ON_TOP)
            blocker:SetAllPoints(UIParent)
            blocker:SetScript("OnClick", CloseMenu)
        end
        -- over every popup of ours (the Filter popup holds dropdowns)
        blocker:SetFrameLevel(120)
        blocker:Show()
        local m = self.menu
        if not m then
            m = CreateFrame("Frame", nil, UIParent)
            m:SetClampedToScreen(true)
            m:SetFrameStrata(ON_TOP)
            m:SetFrameLevel(125)
            UI.Skin(m, "popup", "bg2")
            m.items = {}
            self.menu = m
        end
        m.owner = self
        local ratio = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
        m:SetScale(ratio) -- (as big as the button it opens from)
        local ROW = 22
        local function Line(i)
            local line = m.items[i]
            if line then return line end
            line = CreateFrame("Button", nil, m)
            line:SetHeight(ROW)
            local glow = UI.RoundTex(line, "BACKGROUND", "hl", 1)
            glow:SetAllPoints()
            glow:Hide()
            line.hl = glow
            line.text = UI.Text(line, 12, "text")
            line.text:SetPoint("LEFT", 10, 0)
            line.text:SetPoint("RIGHT", -10, 0)
            line:SetScript("OnEnter", function() glow:Show() end)
            line:SetScript("OnLeave", function() glow:Hide() end)
            m.items[i] = line
            return line
        end
        local count = #self.options
        for i, choice in ipairs(self.options) do
            local line, value = Line(i), choice[1]
            local top = -4 - (i - 1) * ROW
            line:ClearAllPoints()
            line:SetPoint("TOPLEFT", 1, top)
            line:SetPoint("TOPRIGHT", -1, top)
            line.text:SetText(choice[2])
            UI.SetTextColor(line.text, (value == self.value) and "accent" or "text")
            line:SetScript("OnClick", function()
                CloseMenu()
                self:SetValue(value)
                if onSelect then onSelect(value) end
            end)
            line:Show()
        end
        for i = count + 1, #m.items do m.items[i]:Hide() end
        m:SetSize(self:GetWidth(), count * ROW + 8)
        m:ClearAllPoints()
        m:SetPoint("TOP", self, "BOTTOM", 0, -2) -- (right under the button)
        m:SetPoint("LEFT", self, "LEFT")
        m:Show()
        openMenu = m
    end
    return b
end

---------------------------------------------------------------------------
-- Tooltips
---------------------------------------------------------------------------
local TIP_BODY = { 0.75, 0.78, 0.82 } -- (a tip's title white, its words a soft grey, wrapped)
-- a line of a hover's own words, in their usual near-white (wrap: it wraps)
local TIP_WORDS = { 0.85, 0.87, 0.9 }
function UI.TipWords(text, wrap) GameTooltip:AddLine(text, TIP_WORDS[1], TIP_WORDS[2], TIP_WORDS[3], wrap) end
-- Rows sorted by a value each (worked out once a row, not on every comparison: a sort of 7,000 rows compares ~13
-- times each), most first when desc; a row without a value last either way; ties by tie(row), smallest first
function UI.SortRows(rows, valueOf, desc, tie)
    local val, order = {}, {}
    local missing = desc and -math.huge or math.huge
    for _, r in ipairs(rows) do val[r], order[r] = valueOf(r) or missing, tie(r) end
    local function Up(a, b)
        local va, vb = val[a], val[b]
        if va == vb then return order[a] < order[b] end
        return va < vb
    end
    local function Down(a, b)
        local va, vb = val[a], val[b]
        if va == vb then return order[a] < order[b] end
        return va > vb
    end
    table.sort(rows, desc and Down or Up)
end

-- the tooltip away (a frame's OnLeave); UI.Hover: a frame's tooltip on hover, gone on leave
function UI.HideTip() GameTooltip:Hide() end
function UI.Hover(frame, onEnter)
    frame:SetScript("OnEnter", onEnter)
    frame:SetScript("OnLeave", UI.HideTip)
end

function UI.TipText(owner, title, body)
    local tt = GameTooltip
    tt:SetOwner(owner, "ANCHOR_RIGHT")
    tt:AddLine(title or "", 1, 1, 1)
    if body then tt:AddLine(body, TIP_BODY[1], TIP_BODY[2], TIP_BODY[3], true) end
    tt:Show()
end

function UI.TipItem(owner, itemID, anchor)
    if not itemID then return end
    local tt = GameTooltip
    tt:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if tt.SetItemByID then tt:SetItemByID(itemID) else tt:SetHyperlink(("item:%d"):format(itemID)) end
    tt:Show()
end

-- (95.6, a CurseForge request: "copy an item name that we are looking at in the market for easy copy paste into the
-- auction house") the item's name in the auction house's own search box, searched as if you typed it; false when the
-- auction house isn't open (Wolf Beta and Wolf alike: the shelf searches through this too)
function FT.AHSearchName(itemID)
    local ah = AuctionHouseFrame
    local name = itemID and FT.Name(itemID)
    if not (FT.ahOpen and ah and name and type(ah.SearchBar) == "table") then return false end
    local ok = pcall(function()
        if ah.SetDisplayMode and AuctionHouseFrameDisplayMode then ah:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy) end
        local box = ah.SearchBar.SearchBox
        if box and box.SetText then box:SetText(name) end
        if ah.SearchBar.StartSearch then ah.SearchBar:StartSearch() end
    end)
    if ok and FT.Scanner then FT.Scanner.otherAt = GetTime() end
    return ok
end

-- (89.10, Jay: "every item should be something I can shift-click and link into any chat - the tooltip shows, but I
-- can't link the thing") whatever Wolf frame shows an item's tooltip, a shift-click on it links the item in the chat
-- you're typing in, before the frame's own click (which only some lists passed on)
function UI.LinkInChat(itemID)
    if not itemID then return false end
    -- (95.6) at the auction house, not typing in a chat: the name goes in its search box, searched (as a shift-click
    -- on an item in your bags does)
    local typing = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if not typing and FT.ahOpen and FT.AHSearchName(itemID) then return true end
    local link = select(5, FT.Item(itemID))
    if not link and GetItemInfo then link = select(2, GetItemInfo(itemID)) end
    if not link then
        if FT.RequestItem then FT.RequestItem(itemID) end
        return false
    end
    return ChatEdit_InsertLink and ChatEdit_InsertLink(link) and true or false
end
local function WolfFrame(f)
    for _ = 1, 30 do
        if not f then return false end
        if f.__wolf then return true end
        local name = f.GetName and f:GetName()
        if name and name:find("^WolfOfBootyBay") then return true end
        f = f.GetParent and f:GetParent()
    end
    return false
end
local function Shifted(button)
    return (button == nil or button == "LeftButton") and IsModifiedClick and IsModifiedClick("CHATLINK")
end
function UI.Linkable(owner, itemID)
    if not (owner and itemID and owner.HasScript) then return end
    if owner.IsProtected and owner:IsProtected() then return end
    if not WolfFrame(owner) then return end
    owner.__wolfItem = itemID
    if not owner.__wolfLeave and owner:HasScript("OnLeave") then
        owner.__wolfLeave = true
        owner:HookScript("OnLeave", function(self) self.__wolfItem = nil end)
    end
    if owner:HasScript("OnClick") then
        local cur = owner:GetScript("OnClick")
        if cur and cur == owner.__wolfWrap then return end
        local wrap = function(self, button, ...)
            if self.__wolfItem and Shifted(button) and UI.LinkInChat(self.__wolfItem) then return end
            if cur then return cur(self, button, ...) end
        end
        owner.__wolfWrap = wrap
        owner:SetScript("OnClick", wrap)
    elseif not owner.__wolfUp and owner:HasScript("OnMouseUp") then
        owner.__wolfUp = true
        owner:HookScript("OnMouseUp", function(self, button)
            if self.__wolfItem and Shifted(button) then UI.LinkInChat(self.__wolfItem) end
        end)
    end
end
if hooksecurefunc and GameTooltip then
    hooksecurefunc(GameTooltip, "SetItemByID", function(tt, id) UI.Linkable(tt:GetOwner(), id) end)
    hooksecurefunc(GameTooltip, "SetHyperlink", function(tt, link)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then UI.Linkable(tt:GetOwner(), id) end
    end)
end

-- shift-click links the item in chat, ctrl-click previews it
function UI.ItemClick(itemID)
    if not itemID then return false end
    if Shifted() and UI.LinkInChat(itemID) then return true end
    local link = select(5, FT.Item(itemID)) -- (ctrl-click: the game's own preview of it)
    if not (link and HandleModifiedItemClick) then return false end
    return HandleModifiedItemClick(link)
end

---------------------------------------------------------------------------
-- Columns (shared by a header and the rows of a list)
---------------------------------------------------------------------------
-- cols = { { key, title, width = number | "fill", justify, sort } }
-- each column's x and width (c._x, c._w): fixed ones as given, the "fill" ones share what's left (40 at least)
function UI.LayoutColumns(cols, total, pad, gap)
    pad, gap = pad or 10, gap or 8
    local taken, stretchy = pad * 2 + gap * (#cols - 1), 0
    for _, c in ipairs(cols) do
        if c.width == "fill" then stretchy = stretchy + 1 else taken = taken + c.width end
    end
    local share = (total - taken) / (stretchy > 0 and stretchy or 1)
    if share < 40 then share = 40 end
    local x = pad
    for _, c in ipairs(cols) do
        local w = c.width
        if w == "fill" then w = share end
        c._x, c._w = x, w
        x = x + w + gap
    end
end

function UI.Header(parent, cols, onSort)
    local h = CreateFrame("Frame", nil, parent)
    h:SetHeight(24)
    local corner = UI.RADIUS - 1 -- (at a panel's top: rounded like the panel)
    UI.Fill(h, "bg1", nil, "top", corner)
    local line = UI.HLine(h, "line")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    h.cols, h.cells = cols, {}
    for _, col in ipairs(cols) do
        local cell = CreateFrame("Button", nil, h)
        cell:SetHeight(24)
        local title = UI.Text(cell, 11, "muted", col.justify or "LEFT")
        title:SetAllPoints()
        title:SetText(col.title or "")
        cell.text = title
        cell.chev = UI.Chevron(cell, 6, "accent")
        cell.chev:Hide()
        local sortBy = onSort and col.sort
        if sortBy then
            local function Lit(on) if h.sortKey ~= sortBy then UI.SetTextColor(title, on and "text" or "muted") end end
            cell:SetScript("OnClick", function() return onSort(sortBy) end)
            cell:SetScript("OnEnter", function() Lit(true) end)
            cell:SetScript("OnLeave", function() Lit(false) end)
        end
        if col.tip then -- (hooked: a sortable column keeps its own hover too)
            cell:HookScript("OnEnter", function(me) UI.TipText(me, col.title, col.tip) end)
            cell:HookScript("OnLeave", function() GameTooltip:Hide() end)
        end
        h.cells[col.key] = cell
    end
    function h:Layout()
        local w = self:GetWidth() - 10 -- (as wide as the rows under it: they leave 10 for the scroll bar)
        UI.LayoutColumns(self.cols, w)
        for _, col in ipairs(self.cols) do
            local cell = self.cells[col.key]
            cell:ClearAllPoints()
            cell:SetPoint("LEFT", col._x, 0)
            cell:SetWidth(col._w)
        end
        return self:SetSort(self.sortKey, self.sortDesc)
    end
    -- the sorted column in gold with an arrow beside its title (down: biggest first)
    function h:SetSort(key, desc)
        self.sortKey, self.sortDesc = key, desc
        for _, col in ipairs(self.cols) do
            local cell = self.cells[col.key]
            local on = col.sort ~= nil and col.sort == key
            UI.SetTextColor(cell.text, on and "accent" or "muted")
            local arrow = cell.chev
            arrow:SetShown(on)
            if on then
                arrow:SetDir(desc and "down" or "up", "accent")
                arrow:ClearAllPoints()
                local titleW = math.min(cell.text:GetStringWidth(), col._w or 0)
                local right = col.justify == "RIGHT"
                arrow:SetPoint(right and "RIGHT" or "LEFT", right and -(titleW + 4) or (titleW + 4), 0)
            end
        end
    end
    h:HookScript("OnSizeChanged", function(me) me:Layout() end)
    return h
end

-- a list cell of an item: its icon at the left (past `left`), its name after it, to the cell's right edge
function UI.IconCell(row, height, iconSize, textSize, left)
    local c = CreateFrame("Frame", nil, row)
    c:SetHeight(height)
    c.icon = UI.Icon(c, iconSize)
    c.icon:SetPoint("LEFT", left or 0, 0)
    c.text = UI.Text(c, textSize, "text")
    c.text:SetPoint("LEFT", c.icon, "RIGHT", iconSize >= 20 and 8 or 6, 0)
    c.text:SetPoint("RIGHT")
    return c
end

-- a header whose column titles sort the list under it, docked to its panel's top (y below it, default 1): the sort
-- is kept as state.sort, state.desc. The column it sorts by again: the other way; a new one: most first (names,
-- A to Z). Then onChange(key)
function UI.SortHeader(parent, cols, state, onChange, y)
    local h
    local function Pick(key)
        if state.sort == key then
            state.desc = not state.desc
        else
            state.sort, state.desc = key, key ~= "name"
        end
        h:SetSort(state.sort, state.desc)
        onChange(key)
    end
    h = UI.Header(parent, cols, Pick)
    -- another control picks the sort (a dropdown): as a click on a new column would
    function h:SortBy(key)
        state.sort = nil
        Pick(key)
    end
    y = -(y or 1)
    h:SetPoint("TOPLEFT", 1, y)
    h:SetPoint("TOPRIGHT", -1, y)
    h:SetSort(state.sort, state.desc)
    return h
end

---------------------------------------------------------------------------
-- Virtual list: only the visible rows exist
-- opts = { rowHeight, cols, setup(row), update(row, item, index), onClick(item, button, row), onEnter(row, item),
--          onLeave(row, item), isSelected(item) }
---------------------------------------------------------------------------
-- A small round countdown: it fills green until the item's next live search, then starts again.
local ROUND_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
-- call `method` on `obj` with the arguments when this client has it
local function Try(obj, method, ...)
    local fn = obj[method]
    if fn then return fn(obj, ...) end
end
function UI.LiveRing(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    local r, g, b = UI.RGB("up")
    local disc = f:CreateTexture(nil, "BACKGROUND")
    disc:SetTexture(ROUND_MASK)
    disc:SetAllPoints()
    disc:SetVertexColor(r, g, b, 0.3)
    f.bg = disc
    -- the game's cooldown swipe, made round and green: it fills up as the round goes by
    local made, swipe = pcall(CreateFrame, "Cooldown", nil, f, "CooldownFrameTemplate")
    if made and swipe then
        swipe:SetAllPoints()
        swipe.noCooldownCount = true -- (cooldown-count addons: no numbers on it)
        Try(swipe, "SetHideCountdownNumbers", true)
        Try(swipe, "SetDrawEdge", false)
        Try(swipe, "SetDrawBling", false)
        Try(swipe, "SetSwipeTexture", ROUND_MASK)
        Try(swipe, "SetSwipeColor", r, g, b, 1)
        Try(swipe, "SetReverse", true)
        f.cd = swipe
    end
    -- start, duration from FT.Scanner.LiveTick; 0: pale, waiting for its first search; nil hides it
    function f:Set(start, duration)
        if not start then
            self.start = nil
            self:Hide()
            return
        end
        self:Show()
        local swipe = self.cd
        if start == 0 then -- waiting: an empty pale ring
            if self.start == 0 then return end
            self.start, self.dur = 0, 0
            if swipe and swipe.Clear then swipe:Clear() elseif swipe then swipe:SetCooldown(0, 0) end
            return
        end
        local same = self.start and self.start ~= 0 and math.abs(self.start - start) <= 0.05
            and math.abs(self.dur - duration) <= 0.05
        if same then return end -- (a new round only when it really moved: no flicker)
        self.start, self.dur = start, duration
        if swipe then swipe:SetCooldown(start, duration) end
    end
    f:Hide()
    return f
end

-- every `every` seconds fn() while `parent` is shown (an error stops it instead of repeating every frame: FT.Safe)
function UI.Every(parent, every, fn)
    local clock = CreateFrame("Frame", nil, parent)
    local waited = 0
    clock:SetScript("OnUpdate", FT.Safe(function(_, dt)
        waited = waited + dt
        if waited >= every then
            waited = 0
            fn()
        end
    end))
    return clock
end

-- a circle that follows one item by itself: getID() -> the item shown there (by the "live" label)
function UI.LiveRingFor(parent, size, getID)
    local ring = UI.LiveRing(parent, size)
    UI.Every(parent, 0.3, function() ring:Set(FT.Scanner.LiveTick(getID())) end)
    return ring
end

-- opts.liveID(item) -> itemID: the rows of items kept live show their countdown between the selection bar
-- and the icon
-- (Update 87) the item a list row is about (nil: none): opts.itemOf, else its id / itemID / recipe's output
function UI.ItemOf(it, opts)
    if not it or (opts and opts.noItem) then return nil end
    if opts and opts.itemOf then return opts.itemOf(it) end
    if type(it.id) == "number" and it.id > 0 then return it.id end
    if type(it.itemID) == "number" and it.itemID > 0 then return it.itemID end
    if type(it.r) == "table" and type(it.r.output) == "number" then return it.r.output end
    return nil
end

function UI.List(parent, opts)
    local f = CreateFrame("Frame", nil, parent)
    f.opts = opts
    f.rows, f.items, f.offset = {}, {}, 0
    local rh = opts.rowHeight or 26
    f:EnableMouseWheel(true)

    -- the scroll bar: a slim track on the right, its thumb lighter under the mouse
    local track = CreateFrame("Frame", nil, f)
    track:SetWidth(6)
    track:SetPoint("TOPRIGHT", -2, -2)
    track:SetPoint("BOTTOMRIGHT", -2, 2)
    local thumb = CreateFrame("Button", nil, track)
    thumb:SetWidth(6)
    thumb.tex = UI.RoundTex(thumb, "OVERLAY", "line", 1)
    thumb.tex:SetAllPoints()
    thumb:SetScript("OnEnter", function(me) UI.SetTexColor(me.tex, "muted", 1) end)
    thumb:SetScript("OnLeave", function(me)
        if me.drag then return end
        UI.SetTexColor(me.tex, "line", 1)
    end)
    f.track, f.thumb = track, thumb

    -- (v0.64) Wolf Lite: a gold tool's list shows its first few, then one line for the rest
    f.tasteLine = UI.Text(f, 12, "dim", "LEFT")
    f.tasteLine:Hide()
    function f:SetTaste(n) self.taste = n end

    local empty = UI.Wrap(UI.Text(f, 12, "dim", "CENTER"))
    empty:SetPoint("CENTER")
    empty:SetWidth(260)
    f.empty = empty
    -- a page may ask for a wider one (SetWidth); a narrow list keeps it inside, wrapped
    local setW = f.empty.SetWidth
    f.empty.want = 260
    function f.empty:SetWidth(w) self.want = w; setW(self, math.max(60, math.min(w, (f:GetWidth() or w) - 24))) end
    f:HookScript("OnSizeChanged", function(self) self.empty:SetWidth(self.empty.want) end)

    -- how many rows fit (one at least), and how far the list can scroll
    local function Visible()
        local fit = math.floor((f:GetHeight() or rh) / rh)
        return fit > 1 and fit or 1
    end
    local function MaxOffset()
        local over = #f.items - Visible()
        return over > 0 and over or 0
    end
    local function Clamp(o)
        local top = MaxOffset()
        if o > top then o = top end
        return o < 0 and 0 or o
    end

    local function Layer(row, layer, color, alpha, corner, side)
        local t = UI.RoundTex(row, layer, color, alpha, corner, side)
        t:SetAllPoints()
        t:Hide()
        return t
    end
    local function MakeRow(i)
        local row = CreateFrame("Button", nil, f)
        row:SetHeight(rh)
        row:RegisterForClicks("RightButtonUp", "LeftButtonUp")
        row.hover = Layer(row, "BACKGROUND", "hl", 1)
        row.sel = Layer(row, "BACKGROUND", "sel", UI.SEL_A, 1)
        -- (Update 109) a press shows at once: the row dims a touch until the button comes up
        row:SetScript("OnMouseDown", function(self) self:SetAlpha(0.8) end)
        row:SetScript("OnMouseUp", function(self) self:SetAlpha(1) end)
        row:HookScript("OnHide", function(self) self:SetAlpha(1) end)
        local bar = Layer(row, "ARTWORK", "accent", 1, nil, "left") -- (the chosen row's gold edge)
        bar:ClearAllPoints()
        bar:SetWidth(2)
        bar:SetPoint("TOPLEFT")
        bar:SetPoint("BOTTOMLEFT")
        row.selBar = bar
        row.cells = {}
        for _, col in ipairs(opts.cols or {}) do
            row.cells[col.key] = col.make and col.make(row) or UI.Text(row, col.size or 12, col.color or "text", col.justify or "LEFT")
        end
        if opts.setup then opts.setup(row) end
        if opts.liveID then
            local ring = UI.LiveRing(row, 8)
            ring:SetPoint("LEFT", 2, 0)
            row.live = ring
        end
        row:SetScript("OnEnter", function(self)
            self.hover:Show()
            local it = self.item
            if not it or it.divider then return end
            if opts.onEnter then opts.onEnter(self, it)
            elseif UI.ItemOf(it, opts) then UI.TipItem(self, UI.ItemOf(it, opts)) end
            -- (Update 87) every hover ends with where a click goes
            local id = UI.ItemOf(it, opts)
            if id and FT.Link then FT.Link.Footer(self, opts.clickKind or "item", true, opts.clickHint) end
        end)
        row:SetScript("OnLeave", function(self)
            self.hover:Hide()
            if opts.onLeave and self.item and not self.item.divider then opts.onLeave(self, self.item) end
            GameTooltip:Hide()
        end)
        row:SetScript("OnClick", function(me, button)
            local it = me.item
            if not it or it.divider then return end
            -- (Update 87) one click rule: right-click on an item is its menu (a list with its own right-click says
            -- so: opts.rightClick); a list with no click of its own opens the item's home
            local id = UI.ItemOf(it, opts)
            if button == "RightButton" and id and not opts.rightClick and FT.Link then FT.Link.Menu(id, me) return end
            if opts.onClick then opts.onClick(it, button, me)
            elseif id and FT.Link then FT.Link.ItemClick(id, button, me) end
        end)
        f.rows[i] = row
        return row
    end

    function f:LayoutRows()
        local w = self:GetWidth() - 10 -- (10 for the scroll bar)
        local cols = opts.cols or {}
        if opts.cols then UI.LayoutColumns(cols, w) end
        for i, row in ipairs(self.rows) do
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, (1 - i) * rh)
            row:SetWidth(w)
            for _, col in ipairs(cols) do
                local cell = row.cells[col.key]
                cell:ClearAllPoints()
                cell:SetPoint("LEFT", col._x, 0)
                cell:SetWidth(col._w)
                if col.cellHeight then cell:SetHeight(col.cellHeight) end
            end
        end
    end

    function f:Refresh()
        local n = Visible()
        local created = false
        for i = #self.rows + 1, n do
            MakeRow(i)
            created = true
        end
        if created or self.dirtyLayout then
            self.dirtyLayout = false
            self:LayoutRows()
        end
        self.offset = Clamp(self.offset)
        for i, row in ipairs(self.rows) do
            local idx = self.offset + i
            local item = self.items[idx]
            if i <= n and item and item.divider then
                -- (Update 85) a thin line with a word in the row's place ("Not yet: ..."): the row itself is hidden
                -- and a line of the list's own stands where it was
                self.divs = self.divs or {}
                local d = self.divs[i]
                if not d then
                    d = CreateFrame("Frame", nil, self)
                    d:SetAllPoints(row)
                    d.text = UI.Text(d, 11, "dim", "LEFT")
                    d.text:SetPoint("BOTTOMLEFT", 12, 6)
                    d.line = UI.HLine(d, "line", 0.9)
                    d.line:SetPoint("BOTTOMLEFT", 10, 2)
                    d.line:SetPoint("BOTTOMRIGHT", -10, 2)
                    self.divs[i] = d
                end
                d.text:SetText(item.text or "")
                d:Show()
                row.item, row.index = nil, idx
                row:Hide()
            elseif i <= n and item then
                if self.divs and self.divs[i] then self.divs[i]:Hide() end
                row.item, row.index = item, idx
                local chosen = (opts.isSelected and opts.isSelected(item)) and true or false
                row.sel:SetShown(chosen)
                row.selBar:SetShown(chosen)
                opts.update(row, item, idx)
                local ring = row.live
                if ring then ring:Set(FT.Scanner.LiveTick(opts.liveID(item))) end
                row:Show()
            else
                if self.divs and self.divs[i] then self.divs[i]:Hide() end
                row.item = nil
                row:Hide()
            end
        end
        -- scroll bar
        local total = #self.items
        if total > n then
            self.track:Show()
            local th = self.track:GetHeight()
            local h = math.max(20, th * n / total)
            self.thumb:SetHeight(h)
            local top = MaxOffset()
            local down = top > 0 and (th - h) * self.offset / top or 0
            self.thumb:ClearAllPoints()
            self.thumb:SetPoint("TOP", 0, -down)
        else
            self.track:Hide()
        end
        local nothing = total == 0
        self.empty:SetShown(nothing and self.emptyText ~= nil)
        if self.emptyText then
            -- (Update 75) a page filtered by the search box says so, never an invented reason ("No dungeon found")
            local q = total == 0 and FT.ActiveFilter and FT.ActiveFilter() or ""
            self.empty:SetText(q ~= "" and string.format(L["Nothing matches \"%s\". Clear the search box to see everything."], q) or self.emptyText)
        end
    end

    -- the countdowns follow the searches (the circles animate by themselves; a new round restarts them)
    if opts.liveID then
        UI.Every(f, 0.3, function()
            for _, row in ipairs(f.rows) do
                local ring, item = row.live, row.item
                if ring and item and row:IsShown() then ring:Set(FT.Scanner.LiveTick(opts.liveID(item))) end
            end
        end)
    end

    function f:SetItems(items, keepOffset)
        items = items or {}
        -- (the line takes a row's place when the list is short: it never leaves the box)
        local keep = self.taste and math.max(1, math.min(self.taste, Visible() - 1))
        local more = FT.LITE and keep and #items - keep or 0
        if more > 0 then
            local few = {}
            for i = 1, keep do few[i] = items[i] end
            items = few
            self.tasteLine:ClearAllPoints()
            self.tasteLine:SetPoint("TOPLEFT", 10, -keep * rh - 6)
            self.tasteLine:SetPoint("RIGHT", -12, 0)
            UI.Ellipsis(self.tasteLine, string.format(L["Wolf's closed beta has %d more here."], more), 12)
        end
        self.tasteLine:SetShown(more > 0)
        self.items = items
        self.offset = keepOffset and self.offset or 0
        self:Refresh()
    end

    function f:SetEmptyText(t) self.emptyText = t end

    function f:ScrollTo(index)
        local n = Visible()
        if index <= self.offset then
            self.offset = index - 1
        elseif index > self.offset + n then
            self.offset = index - n
        end
        self:Refresh()
    end

    f:SetScript("OnMouseWheel", function(me, delta) -- three rows a notch
        me.offset = Clamp(me.offset - 3 * delta)
        me:Refresh()
    end)
    f:SetScript("OnSizeChanged", function(me)
        me.dirtyLayout = true
        me:Refresh()
    end)

    -- dragging the thumb: the list follows the mouse, the whole track's travel the whole list's
    local function CursorY(me) return select(2, GetCursorPosition()) / me:GetEffectiveScale() end
    thumb:SetScript("OnMouseDown", function(me)
        me.drag, me.fromY, me.fromOffset = true, CursorY(me), f.offset
        me:SetScript("OnUpdate", FT.Safe(function()
            local travel = track:GetHeight() - me:GetHeight()
            if travel <= 0 then return end
            local moved = (me.fromY - CursorY(me)) / travel * MaxOffset()
            local o = Clamp(math.floor(me.fromOffset + moved + 0.5))
            if o == f.offset then return end
            f.offset = o
            f:Refresh()
        end))
    end)
    thumb:SetScript("OnMouseUp", function(me)
        me.drag = false
        me:SetScript("OnUpdate", nil)
        UI.SetTexColor(me.tex, "line", 1)
    end)
    return f
end

---------------------------------------------------------------------------
-- Small pieces
---------------------------------------------------------------------------
function UI.Badge(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w or 64, h or 18)
    f.baseW = w or 64
    local chip = UI.RoundTex(f, "BACKGROUND", "muted", 0.15)
    chip:SetAllPoints()
    f.bg = chip
    local word = UI.Text(f, 10, "muted", "CENTER")
    f.text = word
    f.text:SetPoint("CENTER", 0, 0)
    function f:Set(kind, label, strength, id)
        -- (Update 73) said to you: investing words for what you don't hold (id: the item)
        if id then
            local was = kind
            kind = FT.ForYou(kind, id)
            if kind ~= was or (label and FT.ForYou(label, id) ~= label) then label = nil end
        end
        self.kind = kind
        -- one of the six verdicts and its colour (a label of a card counts by what it means)
        local color = FT.SIGNAL_COLORS[label and FT.Verdict(label) and label or kind] or "muted"
        local strong = strength ~= nil and strength >= 3 -- (a strong call: a deeper chip)
        UI.SetTexColor(self.bg, color, strong and 0.30 or 0.15)
        UI.SetTextColor(self.text, color)
        -- (Update 76, Jay's pick: A's rows) the row it sits on carries the verdict as an edge on its left: green for a
        -- buy, red for a sell, nothing for the quiet ones
        local row = self:GetParent()
        if row and row.SetHeight then
            if not row.verdictEdge then
                row.verdictEdge = UI.Tex(row, "OVERLAY", "up", 1)
                row.verdictEdge:SetWidth(3)
                row.verdictEdge:SetPoint("TOPLEFT", 0, -3)
                row.verdictEdge:SetPoint("BOTTOMLEFT", 0, 3)
            end
            local v = FT.Verdict(kind) or kind
            local edge = (v == "BUY" and "up") or (v == "SELL" and "down") or nil
            row.verdictEdge:SetShown(edge ~= nil)
            if edge then UI.SetTexColor(row.verdictEdge, edge, 0.9) end
        end
        if not label and strength and strength >= 3 and FT.S.meme then
            if kind == "BUY" then label = L["APE IN"] elseif kind == "HOLD" then label = L["DIAMOND HANDS"] end
        end
        local word = label and FT.VerdictLabel(label) or FT.SignalText(kind)
        -- (Update 83) no word, no chip. (Update 85, Jay) WAIT is the quiet one: grey words, no chip
        local v = FT.Verdict(label and FT.Verdict(label) and label or kind)
        -- (85.4) HOLD and OVERPRICED are calls again, with their chips
        self.quiet = (v == "WAIT" or kind == "NODATA")
        -- (Update 85.1, Jay) nothing to do on something you hold: how many you hold, where the tag would be
        local have = (word == nil or word == "") and id and FT.Port and FT.Port.Count and FT.Port.Count(id) or 0
        if have > 0 then
            word = "x" .. FT.Num(have)
            UI.SetTextColor(self.text, "muted")
        end
        self.text:SetText(word)
        self.bg:SetShown(word ~= nil and word ~= "" and not self.quiet)
        -- a longer word (DIAMOND HANDS, Plain English) gets smaller type to fit, never a wider badge: a wider
        -- one spilled out of its column and past the window's edge
        self:SetWidth(self.baseW)
        local room = (self.baseW or 64) - 8
        local base = UI.Size(self.fontSize or 10) -- (Update 85.1: the item card's tag is bigger)
        local size = base
        self.text:SetFont(UI.FONT, size, "")
        while size > base - 3 and (self.text:GetStringWidth() or 0) > room do
            size = size - 1
            self.text:SetFont(UI.FONT, size, "")
        end
        self.text:SetWidth(room) -- still too long: the end is cut with "..."
    end
    return f
end

function UI.Sparkline(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    local function NewStroke(owner) return UI.NewLine(owner, "ARTWORK") end
    f.pool = UI.Pool(f, NewStroke)
    -- a line through the values, lowest at the bottom, highest at the top (flat in the middle)
    function f:SetValues(values, color)
        local pool = self.pool
        pool:Reset()
        local n = values and #values or 0
        if n >= 2 then
            local lo = math.min(unpack(values, 1, n))
            local hi = math.max(unpack(values, 1, n))
            local width, height = self:GetWidth(), self:GetHeight()
            local function Height(v)
                if hi <= lo then return height / 2 end
                return 1 + (height - 2) * (v - lo) / (hi - lo)
            end
            local fromX, fromY = 0, Height(values[1])
            for i = 2, n do
                local toX, toY = width * (i - 1) / (n - 1), Height(values[i])
                UI.PlaceLine(pool:Get(), fromX, fromY, toX, toY, 1.2, color or "muted", 0.9)
                fromX, fromY = toX, toY
            end
        end
        pool:HideRest()
    end
    return f
end

-- (v0.63) one bar split in parts, each as long as its share: { { amount, color }, ... }
function UI.SplitBar(parent, w, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w, h)
    f.bg = UI.Tex(f, "BACKGROUND", "line", 0.6)
    f.bg:SetAllPoints()
    f.parts = {}
    function f:Set(parts)
        local total = 0
        for _, p in ipairs(parts) do total = total + math.max(0, p[1] or 0) end
        local x, W = 0, self:GetWidth()
        for i, p in ipairs(parts) do
            local t = self.parts[i] or UI.Tex(self, "ARTWORK", "text", 1)
            self.parts[i] = t
            local pw = total > 0 and math.floor(W * math.max(0, p[1] or 0) / total + 0.5) or 0
            if i == #parts then pw = math.max(0, W - x) end
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", x, 0)
            t:SetSize(math.max(pw, 0.01), self:GetHeight())
            UI.SetTexColor(t, p[2], 0.9)
            t:SetShown(pw >= 1)
            x = x + pw
        end
        UI.HideFrom(self.parts, #parts + 1)
    end
    return f
end

-- a metric card: small title, big value, small line under it
function UI.Stat(parent, title)
    local card = UI.Panel(parent, "bg1", "line")
    card.title = UI.Text(card, 11, "muted")
    card.title:SetPoint("TOPLEFT", 10, -8)
    card.title:SetText(title or "")
    card.value = UI.Text(card, 16, "text")
    card.value:SetPoint("TOPLEFT", 10, -24)
    card.value:SetPoint("RIGHT", -10, 0)
    card.sub = UI.Text(card, 11, "muted")
    card.sub:SetPoint("TOPLEFT", card.value, "BOTTOMLEFT", 0, -3)
    card.sub:SetPoint("RIGHT", -10, 0)
    function card:Set(value, sub)
        self.value:SetText(value or "—")
        self.sub:SetText(sub or "")
    end
    card:EnableMouse(true)
    -- words cut short ("...") show whole in a tip
    local function Cut(fs) return fs.IsTruncated ~= nil and fs:IsTruncated() end
    card:SetScript("OnEnter", function(me)
        if not (Cut(me.value) or Cut(me.sub)) then return end
        local whole = ("%s\n%s"):format(me.value:GetText() or "", me.sub:GetText() or "")
        UI.TipText(me, me.title:GetText(), whole)
    end)
    card:SetScript("OnLeave", GameTooltip_Hide or function() GameTooltip:Hide() end)
    return card
end

-- section title with a thin line to the right
function UI.SectionTitle(parent, text)
    local fs = UI.Text(parent, 11, "muted")
    fs:SetText(string.upper(text or ""))
    return fs
end

-- scrolling area for long pages (settings): returns scrollFrame, content
function UI.ScrollArea(parent)
    local s = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, s)
    content:SetSize(10, 10)
    s:SetScrollChild(content)
    s:EnableMouseWheel(true)
    s:SetScript("OnMouseWheel", function(me, delta) -- 40 a notch, never past either end
        local room = content:GetHeight() - me:GetHeight()
        local to = me:GetVerticalScroll() - 40 * delta
        if to > room then to = room end
        me:SetVerticalScroll(to > 0 and to or 0)
    end)
    s:SetScript("OnSizeChanged", function(_, width) content:SetWidth(width) end)
    return s, content
end

-- run fn(frame, w, h) whenever the frame's size changes, and once now if it already has one (hooked: the rounded
-- corners of its fill and border follow its size too)
function UI.OnSize(frame, fn)
    frame:HookScript("OnSizeChanged", fn)
    local width, height = frame:GetWidth() or 0, frame:GetHeight() or 0
    if width > 0 and height > 0 then fn(frame, width, height) end
end

-- empty-state message in the middle of a panel
function UI.EmptyState(parent, title, body)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(380, 80)
    local head = UI.Text(f, 14, "text", "CENTER")
    head:SetPoint("TOP")
    head:SetWidth(380)
    local words = UI.Wrap(UI.Text(f, 12, "muted", "CENTER"))
    words:SetPoint("TOP", head, "BOTTOM", 0, -8)
    words:SetWidth(380)
    f.title, f.body = head, words
    function f:Set(t, b)
        self.title:SetText(t or "")
        self.body:SetText(b or "")
    end
    f:Set(title, body)
    return f
end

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
