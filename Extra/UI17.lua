-- Wolf: a spare file (Update 86). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
-- Holds (Update 90, Jay: "I really love what you did with this... run with this similar style for other tabs"): the
-- guide view - a page laid out like a leveling guide, top to bottom, blocks of their own height:
--   { kind = "section", title, range, right }                     a rank or a part: gold title, its range, a total
--   { kind = "box", title, lines = { text, ... }, icon }           "before you start": where to go, what to buy
--   { kind = "card", left, title, right, lines = { text }, tip,    a step: its range or tag, what to do, what it takes
--     item, icon, onEnter(frame), onClick(button), dim,            (lines wrap; nothing is cut)
--     act = { label, fn } }                                        a button under the right column (Today's "Go")
--   { kind = "note", left, title, sub, icon, onEnter }             a one-line note between cards ("at 230: Qia")
-- Used by Level it up, Raid & PvP prep, Where to farm, Dungeons, Mass craft and Today's plan.
local _, FT = ...
local UI = FT.UI

local PAD, LEFT_W, RIGHT_W, GAP = 10, 70, 86, 8

local function Wrap(fs)
    if fs.SetWordWrap then fs:SetWordWrap(true) end
    if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(false) end
    fs:SetJustifyH("LEFT")
end

local function MakeSection(content)
    local f = CreateFrame("Frame", nil, content)
    f.title = UI.Text(f, 14, "accent")
    f.title:SetPoint("BOTTOMLEFT", PAD, 6)
    f.range = UI.Text(f, 12, "muted")
    f.range:SetPoint("LEFT", f.title, "RIGHT", 10, 0)
    f.right = UI.Text(f, 12, "muted", "RIGHT")
    f.right:SetPoint("BOTTOMRIGHT", -PAD, 6)
    f.right:SetPoint("LEFT", f.range, "RIGHT", 10, 0)
    f.rule = UI.HLine(f, "accent", 0.6)
    f.rule:SetPoint("BOTTOMLEFT", PAD, 0)
    f.rule:SetPoint("BOTTOMRIGHT", -PAD, 0)
    return f
end

local function MakeBox(content)
    local f = CreateFrame("Frame", nil, content)
    UI.Fill(f, "bg2", 1)
    UI.Border(f, "line", 1)
    f:EnableMouse(true)
    f.icon = UI.Icon(f, 18)
    f.icon:SetPoint("TOPLEFT", 8, -7)
    f.title = UI.Text(f, 12, "text")
    Wrap(f.title)
    f.lines = {}
    return f
end

local function MakeCard(content)
    local f = CreateFrame("Button", nil, content)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f.hover = UI.Tex(f, "BACKGROUND", "accent", 0.06)
    f.hover:SetAllPoints()
    f.hover:Hide()
    f.left = UI.Text(f, 12, "muted")
    f.left:SetPoint("TOPLEFT", PAD, -9)
    f.left:SetWidth(LEFT_W - 4)
    f.icon = UI.Icon(f, 20)
    f.icon:SetPoint("TOPLEFT", PAD + LEFT_W, -6)
    f.title = UI.Text(f, 13, "text")
    Wrap(f.title)
    f.right = UI.Text(f, 12, "text", "RIGHT")
    f.right:SetPoint("TOPRIGHT", -PAD, -9)
    f.right:SetWidth(RIGHT_W)
    f.lines = {}
    f.act = UI.Button(f, "", 64, 20, "ghost", function(self) local b = f.block; if b and b.act then b.act[2](b) end end)
    f.act:SetPoint("TOPRIGHT", f.right, "BOTTOMRIGHT", 0, -5)
    f.act:Hide()
    f.tip = UI.Text(f, 11, "muted")
    Wrap(f.tip)
    f.rule = UI.HLine(f, "line", 0.8)
    f.rule:SetPoint("BOTTOMLEFT", PAD, 0)
    f.rule:SetPoint("BOTTOMRIGHT", -PAD, 0)
    f:SetScript("OnEnter", function(self)
        self.hover:Show()
        local b = self.block
        if b and b.onEnter then b.onEnter(self)
        elseif b and b.item then UI.TipItem(self, b.item) end
    end)
    f:SetScript("OnLeave", function(self) self.hover:Hide(); GameTooltip:Hide() end)
    f:SetScript("OnClick", function(self, button)
        local b = self.block
        if not b then return end
        if b.item and UI.ItemClick(b.item) then return end
        if b.onClick then b.onClick(button, self)
        elseif b.item and FT.Link then FT.Link.ItemClick(b.item, button, self) end
    end)
    return f
end

local function MakeNote(content)
    local f = CreateFrame("Button", nil, content)
    f.left = UI.Text(f, 12, "accent")
    f.left:SetPoint("TOPLEFT", PAD, -6)
    f.left:SetWidth(LEFT_W - 4)
    f.icon = UI.Icon(f, 16)
    f.icon:SetPoint("TOPLEFT", PAD + LEFT_W, -4)
    f.title = UI.Text(f, 12, "text")
    Wrap(f.title)
    f:SetScript("OnEnter", function(self)
        local b = self.block
        if b and b.onEnter then b.onEnter(self) end
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return f
end

-- a pooled wrapping line under a box or card
local function Line(f, i, size, color)
    local l = f.lines[i]
    if not l then
        l = UI.Text(f, size or 12, color or "text")
        Wrap(l)
        f.lines[i] = l
    end
    return l
end

function UI.Guide(parent)
    local scroll, content = UI.ScrollArea(parent)
    local g = scroll
    g.content = content
    g.pools = {
        section = UI.Pool(content, MakeSection), box = UI.Pool(content, MakeBox),
        card = UI.Pool(content, MakeCard), note = UI.Pool(content, MakeNote),
    }
    g.blocks = {}
    -- the text's height at a width (the game wraps it; at least one line)
    local function H(fs, w)
        fs:SetWidth(math.max(20, w))
        local h = fs:GetStringHeight() or 12
        return math.max(h, 12)
    end
    function g:Layout()
        local w = self:GetWidth() or 0
        if w <= 40 then return end
        content:SetWidth(w)
        for _, p in pairs(self.pools) do p:Reset() end
        local y = 0
        for _, b in ipairs(self.blocks) do
            local f
            if b.kind == "section" then
                f = self.pools.section:Get()
                f:SetHeight(30)
                f.title:SetText(b.title or "")
                f.range:SetText(b.range or "")
                UI.FitBits(f.right, b.right or "")
                y = y + 8
            elseif b.kind == "box" then
                f = self.pools.box:Get()
                local inner = w - PAD * 2 - 16
                local x = 8
                if b.icon then f.icon:SetIcon(b.icon); f.icon:Show(); x = 32 else f.icon:Hide() end
                f.title:ClearAllPoints()
                f.title:SetPoint("TOPLEFT", x, -8)
                f.title:SetText(b.title or "")
                local hy = 8 + H(f.title, inner - (x - 8))
                for i, text in ipairs(b.lines or {}) do
                    local l = Line(f, i, 12, "muted")
                    l:ClearAllPoints()
                    l:SetPoint("TOPLEFT", x, -(hy + 4))
                    l:SetText(text)
                    l:Show()
                    hy = hy + 4 + H(l, inner - (x - 8))
                end
                for i = #(b.lines or {}) + 1, #f.lines do f.lines[i]:Hide() end
                f:SetHeight(hy + 9)
                y = y + 4
            elseif b.kind == "card" then
                f = self.pools.card:Get()
                local x = PAD + LEFT_W
                if b.icon or b.item then
                    f.icon:SetItem(b.item)
                    if b.icon then f.icon:SetIcon(b.icon) end
                    f.icon:Show()
                    x = x + 26
                else
                    f.icon:Hide()
                end
                local tw = w - x - RIGHT_W - PAD - GAP
                f.left:SetText(b.left or "")
                UI.FitBits(f.right, b.right or "")
                f.title:ClearAllPoints()
                f.title:SetPoint("TOPLEFT", x, -9)
                f.title:SetText(b.title or "")
                UI.SetTextColor(f.title, b.dim and "muted" or "text")
                local hy = 9 + H(f.title, tw)
                for i, text in ipairs(b.lines or {}) do
                    local l = Line(f, i, 12, "text")
                    l:ClearAllPoints()
                    l:SetPoint("TOPLEFT", x, -(hy + 3))
                    l:SetText(text)
                    l:Show()
                    hy = hy + 3 + H(l, tw)
                end
                for i = #(b.lines or {}) + 1, #f.lines do f.lines[i]:Hide() end
                if b.tip and b.tip ~= "" then
                    f.tip:ClearAllPoints()
                    f.tip:SetPoint("TOPLEFT", x, -(hy + 3))
                    f.tip:SetText(b.tip)
                    f.tip:Show()
                    hy = hy + 3 + H(f.tip, tw)
                else
                    f.tip:Hide()
                end
                if b.act then
                    f.act.label:SetText(b.act[1] or "")
                    f.act:Show()
                else
                    f.act:Hide()
                end
                f:SetHeight(math.max(hy + 9, b.act and 58 or 34))
            else -- note
                f = self.pools.note:Get()
                f.left:SetText(b.left or "")
                local x = PAD + LEFT_W
                if b.icon then f.icon:SetIcon(b.icon); f.icon:Show(); x = x + 22 else f.icon:Hide() end
                f.title:ClearAllPoints()
                f.title:SetPoint("TOPLEFT", x, -6)
                f.title:SetText(b.title or "")
                f:SetHeight(H(f.title, w - x - PAD) + 12)
            end
            f.block = b
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", content, "TOPLEFT", b.kind == "box" and PAD or 0, -y)
            f:SetPoint("RIGHT", content, "RIGHT", b.kind == "box" and -PAD or 0, 0)
            f:Show()
            y = y + f:GetHeight() + (b.kind == "box" and 6 or 0)
        end
        for _, p in pairs(self.pools) do p:HideRest() end
        content:SetHeight(math.max(y + 10, 10))
        local maxS = math.max(0, content:GetHeight() - (self:GetHeight() or 0))
        if (self:GetVerticalScroll() or 0) > maxS then self:SetVerticalScroll(maxS) end
    end
    -- blocks: as above; keep: stay where you were scrolled (a refresh of the same page)
    function g:SetBlocks(blocks, keep)
        self.blocks = blocks or {}
        if not keep then self:SetVerticalScroll(0) end
        self:Layout()
    end
    -- the first card whose block passes test (tests and "show me" jumps): its frame
    function g:Find(test)
        for _, p in pairs(self.pools) do
            for i = 1, p.used do
                local f = p.items[i]
                if f.block and test(f.block) then return f end
            end
        end
        return nil
    end
    local key = "guideLayout" .. tostring(g):sub(-8)
    UI.OnSize(g, function() FT.Debounce(key, 0.05, function() g:Layout() end) end)
    return g
end
