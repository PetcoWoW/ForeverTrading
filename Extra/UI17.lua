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
    -- (Update 109) an intro box hides itself on a click ("Got it")
    f:SetScript("OnMouseUp", function(self) local b = self.block; if b and b.onClick then b.onClick(self) end end)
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
    -- (Update 109) the open row: a gold edge on its left
    f.openEdge = UI.Tex(f, "ARTWORK", "accent", 0.9)
    f.openEdge:SetWidth(2)
    f.openEdge:SetPoint("TOPLEFT", 0, 0)
    f.openEdge:SetPoint("BOTTOMLEFT", 0, 0)
    f.openEdge:Hide()
    f.left = UI.Text(f, 12, "muted")
    f.left:SetPoint("TOPLEFT", PAD, -9)
    f.left:SetWidth(LEFT_W - 4)
    -- (91.1, Jay: "all the tags are missing") the call's tag, as the list's rows have it: BUY, SELL, KEEP...
    f.badge = UI.Badge(f, LEFT_W - 8, 18)
    f.badge:SetPoint("TOPLEFT", PAD, -7)
    f.badge:Hide()
    f.icon = UI.Icon(f, 20)
    f.icon:SetPoint("TOPLEFT", PAD + LEFT_W, -6)
    f.title = UI.Text(f, 13, "text")
    Wrap(f.title)
    f.right = UI.Text(f, 12, "text", "RIGHT")
    f.right:SetPoint("TOPRIGHT", -PAD, -9)
    f.right:SetWidth(RIGHT_W)
    f.lines = {}
    f.act = UI.Button(f, "", 64, 20, "ghost", function(self) local b = f.block; if b and b.act then b.act[2](b) end end)
    -- (Update 101) a Make: the game's own kind of button laid over it under the mouse (FT.MakeOver), which can open
    -- the profession's window
    f.act:HookScript("OnEnter", function(self)
        local b = f.block
        if b and b.act and b.act.make and FT.MakeOver then FT.MakeOver(self, b.act.make.r, b.act.make.n) end
        if b and b.act and b.act.use and FT.UseOver then FT.UseOver(self, b.act.use) end
    end)
    f.act:SetPoint("TOPRIGHT", f.right, "BOTTOMRIGHT", 0, -5)
    f.act:Hide()
    -- (Update 105, Jay: "if a craft requires an anvil or forge... next to the Make button") what it's made at
    f.actNote = UI.Text(f, 11, "accent", "RIGHT")
    f.actNote:SetPoint("TOPRIGHT", f.act, "BOTTOMRIGHT", 0, -4)
    if f.actNote.SetWordWrap then f.actNote:SetWordWrap(true) end
    f.actNote:Hide()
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
    f:SetScript("OnMouseDown", function(self) self:SetAlpha(0.8) end)
    f:SetScript("OnMouseUp", function(self) self:SetAlpha(1) end)
    f:SetScript("OnClick", function(self, button)
        local b = self.block
        if not b then return end
        if b.item and UI.ItemClick(b.item) then return end
        -- (Update 109, the guide and the list in one) a closed row opens on a click, in place; an open one acts
        if b.compact and not b.open and button ~= "RightButton" and content.guide then return content.guide:Open(b) end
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
    f:SetScript("OnClick", function(self) local b = self.block; if b and b.onClick then b.onClick(self) end end)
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

-- what a set of blocks says, as one string (their words, numbers and tags; one level into their tables)
function UI.GuideSig(blocks)
    local parts = {}
    local function Put(t, k, v)
        local tv = type(v)
        if tv == "string" or tv == "number" or tv == "boolean" then t[#t + 1] = tostring(k) .. "=" .. tostring(v) end
    end
    for i, b in ipairs(blocks) do
        local t = {}
        for k, v in pairs(b) do
            if type(v) == "table" then
                for k2, v2 in pairs(v) do Put(t, tostring(k) .. "." .. tostring(k2), v2) end
            else
                Put(t, k, v)
            end
        end
        table.sort(t)
        parts[i] = table.concat(t, ";")
    end
    return table.concat(parts, "|")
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
    content.guide = g
    -- (Update 109) open one row (closing the one open before) and keep it open across refreshes of the page
    function g:Open(b)
        for _, x in ipairs(self.blocks) do if x.compact then x.open = (x == b) end end
        self.openKey = b.openKey
        self.sig = nil
        self:Layout()
    end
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
        self.frames = {}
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
                -- (Update 91) the right column as wide as its value needs ("1g 89s an hour" at the largest text), within reason
                f.right.fitText = nil
                f.right:SetWidth(400)
                f.right:SetText(b.right or "")
                local rw = math.min(math.max(RIGHT_W, math.ceil(f.right:GetStringWidth() or 0) + 4), 210)
                f.right:SetWidth(rw)
                local tw = w - x - rw - PAD - GAP
                if b.badge then
                    f.badge:Set(b.badge.kind, b.badge.label, b.badge.strength or 2)
                    f.badge:Show()
                    f.left:SetText("")
                else
                    f.badge:Hide()
                    if f.verdictEdge then f.verdictEdge:Hide() end
                end
                if not b.badge then f.left:SetText(b.left or "") end
                UI.FitBits(f.right, b.right or "")
                f.title:ClearAllPoints()
                f.title:SetPoint("TOPLEFT", x, -9)
                f.title:SetText(b.title or "")
                UI.SetTextColor(f.title, b.dim and "muted" or "text")
                if f.openEdge then f.openEdge:SetShown(b.compact and b.open or false) end
                if b.compact and not b.open then
                    -- (Update 109) a closed row: its name and one line, one line each - the list's speed
                    f.title:SetWidth(math.max(20, tw))
                    if f.title.SetWordWrap then f.title:SetWordWrap(false) end
                    UI.FitBits(f.title, b.title or "")
                    local l = Line(f, 1, 12, "muted")
                    l:ClearAllPoints()
                    l:SetPoint("TOPLEFT", x, -27)
                    l:SetWidth(math.max(20, tw))
                    if l.SetWordWrap then l:SetWordWrap(false) end
                    UI.FitBits(l, (b.lines and b.lines[1]) or "")
                    l:SetShown(b.lines and b.lines[1] ~= nil)
                    for i = 2, #f.lines do f.lines[i]:Hide() end
                    f.tip:Hide()
                    f.act:Hide()
                    f.actNote:Hide()
                    f:SetHeight(46)
                else
                if f.title.SetWordWrap then f.title:SetWordWrap(true) end
                for _, l in ipairs(f.lines) do if l.SetWordWrap then l:SetWordWrap(true) end end
                local hy = 9 + H(f.title, tw)
                -- (a long label wraps under itself: "Rare / spawn")
                if not f.left.wraps then Wrap(f.left); f.left.wraps = true end
                hy = math.max(hy, 9 + H(f.left, LEFT_W - 4) - 3)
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
                f.actNote:SetText(b.act and b.actNote or "")
                f.actNote:SetShown(b.act ~= nil and b.actNote ~= nil)
                local noteH = (b.act and b.actNote) and (4 + H(f.actNote, rw)) or 0
                f:SetHeight(math.max(hy + 9, b.act and (58 + noteH) or 34))
                end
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
            self.frames[#self.frames + 1] = f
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
    -- (95.5) a refresh of the same page with the same blocks draws nothing again: drawing every card was most of a
    -- page's refresh (Invest's 45 cards, each a few milliseconds), and most refreshes change nothing
    function g:SetBlocks(blocks, keep)
        self.blocks = blocks or {}
        local sig = UI.GuideSig(self.blocks)
        if keep and sig == self.sig and self.drawnW == self:GetWidth() and self.frames and #self.frames == #self.blocks then
            -- (the cards act on the new blocks: their buttons and hovers carry the rows of this refresh)
            for i, f in ipairs(self.frames) do f.block = self.blocks[i] end
            return
        end
        self.sig, self.drawnW = sig, self:GetWidth()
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

---------------------------------------------------------------------------
-- (Update 91, Jay: "a unified look across the whole add-on", with "the ability to swap") Any list, as a guide.
-- UI.ListGuide(list, key, place) puts a guide over a UI.List and a Guide | List switch where place(switch) puts it.
-- The guide is drawn from the list's own rows: each row is painted once on a hidden row (the list's own setup and
-- update), and its words are read back - its name, its lines, its price, its call - so the guide and the list can
-- never say different things. Rows go into sections by their call (buy, stock up, sell, keep, not yet), the first
-- one a "best move" box. The choice is kept per page (Guide unless you pick List).
---------------------------------------------------------------------------
local L = FT.L
local GUIDE_MAX = 60
local ORDER = { "BUY", "CRAFT", "STOCK", "SELL", "KEEP", "HOLD", "WAIT", "PASS" }
local TITLE = { BUY = "Buy now", CRAFT = "Craft it", STOCK = "Stock up", SELL = "Sell", KEEP = "Keep", HOLD = "Keep",
    WAIT = "Not yet", PASS = "Pass" }
local VERB = { BUY = "Buy", CRAFT = "Craft", STOCK = "Stock", SELL = "Sell", KEEP = "Keep", HOLD = "Keep", WAIT = "Watch",
    PASS = "Pass" }

local function TextOf(fs)
    if not fs then return nil end
    local t = fs.fitText or (fs.GetText and fs:GetText())
    if t == "" then return nil end
    return t
end

-- (Update 109, Jay: "I like the guide look... I also like the list look... mix that together") one view for every page:
-- the list's rows, each one line, opening in place into its guide card; the best one open to start; a short "how this
-- works" on top until you've read it. The Guide | List switch is gone.
function UI.GuideMode(key)
    return "hybrid"
end

-- what each page is, said once on top (hidden after a click; "How it works" brings it back)
local INTROS = {
    farm = { "How Farm works.", "I rank what's worth gathering or farming at today's prices, by gold an hour, for your level and professions. Open one for where to go and what drops." },
    levelmats = { "How Invest works.", "I look for things that are cheap now for a reason I can name, and that raids, events or leveling will push up. Buy small, and sell when I say." },
    crates = { "How Crates works.", "Each Waylaid Crate asks for goods. I find the cheapest way to fill it and what its Favor is worth." },
    de = { "How Enchanting works.", "What's worth disenchanting, what enchanting materials go for, and when buying gear to disenchant beats buying the materials." },
    mass = { "How Mass craft works.", "One recipe, made many times: what to buy, how many to make, and what you'll sell them for." },
}

local function IntroSeen(key)
    local ui = FT.db and FT.db.ui
    return ui and ui.introSeen and ui.introSeen[key] or false
end
local function SetIntroSeen(key, seen)
    if not FT.db then return end
    FT.db.ui = FT.db.ui or {}
    FT.db.ui.introSeen = FT.db.ui.introSeen or {}
    FT.db.ui.introSeen[key] = seen or nil
end
UI.IntroSeen, UI.SetIntroSeen = IntroSeen, SetIntroSeen

-- the words a list row says, read off a hidden row painted by the list itself
local function Probe(list)
    if list.probe then return list.probe end
    local holder = CreateFrame("Frame", nil, UIParent)
    holder:SetSize(2400, 200)
    holder:Hide()
    local row = CreateFrame("Button", nil, holder)
    row:SetSize(2400, 60)
    row:SetPoint("TOPLEFT")
    -- (a table's row: its cells, as the list makes them)
    row.cells = {}
    for _, c in ipairs(list.opts.cols or {}) do
        row.cells[c.key] = c.make and c.make(row) or UI.Text(row, c.size or 12, c.color or "text", c.justify or "LEFT")
    end
    if list.opts.setup then list.opts.setup(row) end
    list.probe = row
    return row
end

local function Read(list, x)
    local row = Probe(list)
    local ok = pcall(list.opts.update, row, x)
    if not ok then return nil end
    local kind = row.badge and row.badge:IsShown() ~= false and row.badge.kind or nil
    local chip = row.chip and row.chip.text and row.chip:IsShown() and TextOf(row.chip.text) or nil
    local v = kind and FT.Verdict(kind) or (chip and FT.Verdict(chip)) or nil
    local label = row.badge and row.badge.text and TextOf(row.badge.text) or nil
    local badge = row.badge and row.badge.kind and row.badge:IsShown() ~= false and { kind = row.badge.kind, label = label } or nil
    if not badge and chip then badge = { kind = FT.Verdict(chip) and chip or "WATCH", label = chip } end
    -- a table's row: the first column is the name, the price column the right side, the rest "Title value" lines
    local cols = list.opts.cols
    if cols and #cols > 0 and not row.name then
        local function CellText(c)
            if not c then return nil end
            if c.GetText and not c.text then return TextOf(c) end
            return TextOf(c.name) or TextOf(c.text) or TextOf(c.label) or (c.GetText and TextOf(c))
        end
        local name, price, bits, cv, cb = nil, nil, {}, nil, nil
        local pk = (list.guideOpts and list.guideOpts.priceKey) or nil
        for i, c in ipairs(cols) do
            local cell = row.cells[c.key]
            if cell and cell.kind and cell.Set then
                cv = FT.Verdict(cell.kind) or cv
                cb = { kind = cell.kind, label = cell.text and TextOf(cell.text) or nil }
            end
            local t = cell and cell:IsShown() ~= false and CellText(cell) or nil
            if i == 1 then name = t
            elseif t and (c.key == pk or (not pk and (c.key == "value" or c.key == "profit"))) then price = t
            elseif t and not (cell.kind and cell.Set) then bits[#bits + 1] = FT.C("dim", (c.title or "") .. " ") .. t end
        end
        return { name = name, line = table.concat(bits, FT.C("dim", "  ·  ")), price = price, verdict = cv or v, badge = cb }
    end
    return {
        name = TextOf(row.name), line = TextOf(row.line) or TextOf(row.reason), note = TextOf(row.note),
        sub = TextOf(row.sub), price = TextOf(row.price) or TextOf(row.value), verdict = v, chip = chip,
        label = label and (label:sub(1, 1) .. label:sub(2):lower()) or nil, badge = badge,
    }
end

-- a list's rows as guide blocks: opts.group(x, words) -> section key, title (else by the call)
function UI.ListBlocks(list, items, opts)
    opts = opts or {}
    local secs, keys = {}, {}
    local n = math.min(#items, GUIDE_MAX)
    for i = 1, n do
        local x = items[i]
        local w = Read(list, x)
        if w and w.name then
            local key, title
            if opts.group then key, title = opts.group(x, w) end
            key = key or w.verdict or "OTHER"
            title = title or (TITLE[key] and L[TITLE[key]]) or L["The rest"]
            local s = secs[key]
            if not s then
                s = { title = title, cards = {} }
                secs[key] = s
                keys[#keys + 1] = key
            end
            local lines = {}
            if w.line then lines[#lines + 1] = w.line end
            if w.note then lines[#lines + 1] = w.note end
            s.cards[#s.cards + 1] = {
                kind = "card", left = opts.left and opts.left(x, w) or (w.verdict and VERB[w.verdict] and L[VERB[w.verdict]]) or w.chip or w.label or "",
                title = w.name, right = w.price, lines = lines, tip = w.sub, item = x.id or x.itemID, badge = w.badge,
                dim = w.verdict == "WAIT" or w.verdict == "PASS",
                onEnter = list.opts.onEnter and function(f) list.opts.onEnter(f, x) end or nil,
                onClick = list.opts.onClick and function(button) if button ~= "RightButton" then list.opts.onClick(x) end end or nil,
            }
        end
    end
    local rank = {}
    for i, k in ipairs(ORDER) do rank[k] = i end
    if not opts.group then
        table.sort(keys, function(a, b) return (rank[a] or 99) < (rank[b] or 99) end)
    end
    local blocks = {}
    local first = keys[1] and secs[keys[1]].cards[1]
    -- (Update 109) one view: rows that open in place; the one open stays open across refreshes, else the best
    if opts.hybrid then
        local intro = INTROS[opts.key or ""]
        if intro then
            if not IntroSeen(opts.key) then
                blocks[#blocks + 1] = { kind = "box", title = L[intro[1]], lines = { L[intro[2]], FT.C("dim", L["Got it: click to hide"]) },
                    onClick = function() SetIntroSeen(opts.key, true); if opts.redraw then opts.redraw() end end }
            else
                blocks[#blocks + 1] = { kind = "note", left = "", title = FT.C("dim", (L[intro[1]]:gsub("%.$", "")) .. "  ›"),
                    onClick = function() SetIntroSeen(opts.key, false); if opts.redraw then opts.redraw() end end }
            end
        end
        local openKey = opts.openKey
        local found = false
        for _, k in ipairs(keys) do
            for _, c in ipairs(secs[k].cards) do
                c.compact = true
                c.openKey = (c.item or 0) .. ":" .. (c.title or "")
                if openKey and c.openKey == openKey then c.open, found = true, true end
            end
        end
        if not found and first then first.open = true end
        for _, k in ipairs(keys) do
            local sec = secs[k]
            blocks[#blocks + 1] = { kind = "section", title = sec.title, range = string.format(L["%d here"], #sec.cards) }
            for _, c in ipairs(sec.cards) do blocks[#blocks + 1] = c end
        end
        if #items > n then
            blocks[#blocks + 1] = { kind = "note", left = "", title = FT.C("dim", string.format(L["and %d more."], #items - n)) }
        end
        if list.tasteLine and list.tasteLine:IsShown() then
            blocks[#blocks + 1] = { kind = "note", left = "", title = FT.C("dim", TextOf(list.tasteLine) or "") }
        end
        if #keys == 0 then
            blocks[#blocks + 1] = { kind = "note", left = "", title = FT.C("dim", list.emptyText or L["Nothing here yet."]) }
        end
        return blocks
    end
    if first and not opts.noBox and (keys[1] == "BUY" or keys[1] == "SELL" or keys[1] == "CRAFT" or keys[1] == "STOCK" or opts.group) then
        local line = (first.left ~= "" and (first.left .. " ") or "") .. (first.title or "")
            .. (first.right and first.right ~= "" and (FT.C("dim", "  ·  ") .. first.right) or "")
        blocks[1] = { kind = "box", title = L["Best move right now"], lines = { line, first.lines[1] }, item = first.item }
    end
    for _, k in ipairs(keys) do
        local s = secs[k]
        blocks[#blocks + 1] = { kind = "section", title = s.title, range = string.format(L["%d here"], #s.cards) }
        for _, c in ipairs(s.cards) do blocks[#blocks + 1] = c end
    end
    if #items > n then
        blocks[#blocks + 1] = { kind = "note", left = "", title = FT.C("dim", string.format(L["%d more in the List view."], #items - n)) }
    end
    if list.tasteLine and list.tasteLine:IsShown() then
        blocks[#blocks + 1] = { kind = "note", left = "", title = FT.C("dim", TextOf(list.tasteLine) or "") }
    end
    if #blocks == 0 then
        blocks[1] = { kind = "note", left = "", title = FT.C("dim", list.emptyText or L["Nothing here yet."]) }
    end
    return blocks
end

function UI.ListGuide(list, key, place, opts)
    local g = UI.Guide(list:GetParent())
    g:SetAllPoints(list)
    g:Hide()
    list.guide, list.guideKey, list.guideOpts = g, key, opts
    local sw = UI.Segmented(list:GetParent():GetParent() or list:GetParent(), { { "guide", L["Guide"] }, { "list", L["List"] } }, function(v)
        FT.db.ui = FT.db.ui or {}
        FT.db.ui.guideView = FT.db.ui.guideView or {}
        FT.db.ui.guideView[key] = v
        list:SetItems(list.items, true)
    end, 20)
    list.guideSwitch = sw
    if place then place(sw) end
    -- (Update 109) one view: the switch stays where it was placed (others line up on it) but takes no room
    sw:Hide()
    sw:SetWidth(1)
    local setItems = list.SetItems
    local hopts = {}
    for k, v in pairs(opts or {}) do hopts[k] = v end
    hopts.hybrid, hopts.key = true, key
    hopts.redraw = function() list:SetItems(list.items, true) end
    function list:SetItems(items, keepOffset)
        setItems(self, items, keepOffset)
        hopts.openKey = g.openKey
        g:SetBlocks(UI.ListBlocks(self, self.items or {}, hopts), keepOffset)
        g:Show()
        self:Hide()
    end
    return g, sw
end
