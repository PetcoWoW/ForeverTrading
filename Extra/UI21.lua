-- Wolf: Make gold > Crafts that pay (Update 133, Jay's G1; this file was a spare). Every recipe in WoW Forever, every
-- profession's, by the gold it should make a day: the four best as cards on top, then the list - its profession, the
-- profit a craft, how many sell a day, the gold a day. Craft is the workshop (one profession at a time, Make | Grow);
-- this is where the money is, across all of them: a click opens the recipe there, Learn it opens where to get it.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.cpay = T

local state = { prof = "all", known = false, newOnly = false, de = false }
local NEW_ID = 200000
local CARDS = 4

local function Money(v) return FT.Money(math.floor((v or 0) + 0.5), "short") end
local function Gold(v) return FT.Money(math.floor(((v or 0) + 5000) / 10000) * 10000, "short") end
local function PerDay(n)
    if not n then return FT.C("dim", "—") end
    return n >= 10 and FT.Num(math.floor(n + 0.5)) or string.format("%.1f", n)
end

-- what pays, every profession: Craft for profit's list (worked out in the background), with the page's filters
function T.Rows()
    local out = {}
    for _, c in ipairs(FT.Craft.ProfitCrafts() or {}) do
        local r = c.recipe
        if r and (c.profit or 0) > 0 and (state.prof == "all" or r.prof == state.prof) and (not state.known or c.known)
            and (not state.newOnly or (r.output or 0) >= NEW_ID) and (not state.de or c.mode == "de") then
            out[#out + 1] = c
        end
    end
    table.sort(out, function(a, b) return (a.daily or 0) > (b.daily or 0) end)
    return out
end

-- a recipe: open it in Craft (yours: Make; one you don't know: Grow, where to get it)
local function Open(c, learn)
    if not (c and c.recipe) then return end
    FT.OpenRecipe(c.recipe.key)
    local C = FT.Tabs.craft
    if learn and C and C.SetView then
        C.SetView("grow")
        if C.FocusUnlock then C.FocusUnlock(c.recipe.key) end
    end
end

local function Tag(parent, word, color)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(40, 16)
    f.bg = UI.RoundTex(f, "BACKGROUND", color, 0.18)
    f.bg:SetAllPoints()
    f.text = UI.Text(f, 9, color, "CENTER")
    f.text:SetPoint("CENTER")
    f.text:SetText(word)
    f:SetWidth(math.ceil(f.text:GetStringWidth()) + 12)
    return f
end

-- a card: CRAFT (and NEW), the icon and name, the profit a craft big, how fast it sells and the gold a day, its
-- profession and whether you know it, Show me
local function Card(parent)
    local f = CreateFrame("Button", nil, parent)
    f.bg = UI.RoundTex(f, "BACKGROUND", "bg2", 1)
    f.bg:SetAllPoints()
    UI.Border(f, "line")
    f.tag = Tag(f, L["CRAFT"], "purple")
    f.tag:SetPoint("TOPLEFT", 12, -12)
    f.new = Tag(f, L["NEW"], "blue")
    f.new:SetPoint("LEFT", f.tag, "RIGHT", 6, 0)
    f.icon = UI.Icon(f, 30)
    f.icon:SetPoint("TOPLEFT", 12, -36)
    f.name = UI.Text(f, 12, "text")
    f.name:SetPoint("LEFT", f.icon, "RIGHT", 8, 0)
    f.name:SetPoint("RIGHT", -10, 0)
    f.big = UI.Text(f, 17, "up")
    f.big:SetPoint("TOPLEFT", 12, -76)
    f.l1 = UI.Text(f, 11, "muted")
    f.l1:SetPoint("TOPLEFT", 12, -100)
    f.l1:SetPoint("RIGHT", -10, 0)
    f.l2 = UI.Text(f, 11, "dim")
    f.l2:SetPoint("TOPLEFT", 12, -116)
    f.l2:SetPoint("RIGHT", -10, 0)
    f.btn = UI.Button(f, L["Show me"], 100, 22, "default", function(self) Open(self:GetParent().c) end)
    f.btn:SetPoint("BOTTOMLEFT", 12, 10)
    f.btn:SetPoint("BOTTOMRIGHT", -12, 10)
    f:SetScript("OnClick", function(self) Open(self.c) end)
    UI.Hover(f, function(self) if self.c then UI.TipItem(self, self.c.id) end end)
    return f
end

local function FillCard(f, c, lead)
    f.c = c
    f:SetShown(c ~= nil)
    if not c then return end
    local r = c.recipe
    f.new:SetShown((r.output or 0) >= NEW_ID)
    f.icon:SetItem(c.id)
    UI.FitBits(f.name, FT.ItemText(c.id, 30))
    f.big:SetText("+" .. Money(c.profit) .. FT.C("dim", " " .. L["a craft"]))
    UI.FitBits(f.l1, string.format(L["sells %s a day: %s a day"], PerDay(c.perDay), Gold(c.daily)))
    UI.FitBits(f.l2, (L[r.prof] or r.prof or "") .. FT.C("dim", "  ·  ") .. (c.known and L["you know it"]
        or ((r.output or 0) >= NEW_ID and L["new in Forever"] or L["you don't know it yet"])))
    f:SetBorderColor(lead and "accent" or "line", lead and 0.8 or 1)
    f.btn:SetActive(lead)
end

local function NameCell(row)
    local c = CreateFrame("Frame", nil, row)
    c:SetHeight(28)
    c.icon = UI.Icon(c, 22)
    c.icon:SetPoint("LEFT", 0, 0)
    c.text = UI.Text(c, 12, "text")
    c.text:SetPoint("LEFT", c.icon, "RIGHT", 8, 0)
    c.text:SetPoint("RIGHT", -48, 0)
    c.tag = Tag(c, L["NEW"], "blue")
    return c
end

local function ActCell(row)
    local c = CreateFrame("Frame", nil, row)
    c:SetHeight(28)
    c.btn = UI.Button(c, L["Learn it"], 104, 22, "default", function(self)
        if self.c then Open(self.c, not self.c.known) end
    end)
    c.btn:SetPoint("RIGHT", 0, 0)
    return c
end

local function Draw(row, c)
    local cells, r = row.cells, c.recipe
    cells.name.icon:SetItem(c.id)
    UI.FitBits(cells.name.text, FT.ItemText(c.id, 34))
    local new = (r.output or 0) >= NEW_ID
    cells.name.tag:SetShown(new)
    if new then
        local w = math.min(cells.name.text:GetStringWidth(), math.max(cells.name.text:GetWidth(), 1))
        cells.name.tag:ClearAllPoints()
        cells.name.tag:SetPoint("LEFT", cells.name.text, "LEFT", w + 8, 0)
    end
    cells.prof:SetText(L[r.prof] or r.prof or "")
    cells.profit:SetText(FT.C("up", "+" .. Money(c.profit)))
    cells.sells:SetText(PerDay(c.perDay))
    cells.daily:SetText(FT.C("accent", Gold(c.daily)))
    local b = cells.act.btn
    b.c = c
    b:SetLabel(c.known and L["You know it"] or L["Learn it"])
end

function T.Build(p)
    T.page = p
    T.bar = UI.GroupBar(p, "make")
    T.bar:SetPoint("TOPLEFT", 12, -8)
    T.hint = UI.Text(p, 11, "dim", "RIGHT")
    T.hint:SetPoint("TOPRIGHT", -12, -12)
    T.hint:SetText(L["every way Wolf sees to make gold"])
    -- the best four, as cards
    local box = UI.Panel(p, "bg1", "line")
    box:SetPoint("TOPLEFT", 8, -40)
    box:SetPoint("TOPRIGHT", -8, -40)
    box:SetHeight(216)
    T.alcove = box
    box.title = UI.Text(box, 11, "accent")
    box.title:SetPoint("TOPLEFT", 16, -12)
    box.title:SetText(L["BEST CRAFTS RIGHT NOW"])
    box.sub = UI.Text(box, 11, "dim")
    box.sub:SetPoint("LEFT", box.title, "RIGHT", 10, 0)
    box.sub:SetText(L["every recipe in WoW Forever, by gold a day"])
    T.cards = {}
    for i = 1, CARDS do T.cards[i] = Card(box) end
    UI.OnSize(box, function(self, w)
        local gap = 12
        local cw = math.floor((w - 32 - gap * (CARDS - 1)) / CARDS)
        for i, f in ipairs(T.cards) do
            f:ClearAllPoints()
            f:SetSize(cw, 170)
            f:SetPoint("TOPLEFT", self, "TOPLEFT", 16 + (i - 1) * (cw + gap), -34)
        end
    end)
    -- the filters
    local bar = CreateFrame("Frame", nil, p)
    bar:SetPoint("TOPLEFT", 8, -266)
    bar:SetPoint("TOPRIGHT", -8, -266)
    bar:SetHeight(22)
    T.profDD = UI.Dropdown(bar, 160, { { "all", L["All professions"] } }, function(v) state.prof = v; T.Refresh() end)
    T.profDD:SetPoint("LEFT")
    T.profDD:SetValue("all")
    T.chips = {}
    local x = 170
    for _, d in ipairs({ { "known", "Ones you know" }, { "newOnly", "New in Forever" }, { "de", "Craft and disenchant" } }) do
        local chip = UI.Chip(bar, L[d[2]], function(self)
            state[self.key] = not state[self.key]
            self:SetOn(state[self.key])
            T.Refresh()
        end)
        chip.key = d[1]
        chip:SetHeight(22)
        chip:SetPoint("LEFT", bar, "LEFT", x, 0)
        x = x + chip:GetWidth() + 6
        T.chips[#T.chips + 1] = chip
    end
    T.note = UI.Text(bar, 11, "dim", "RIGHT")
    T.note:SetPoint("RIGHT")
    T.note:SetText(L["profit after the auction house cut"])
    -- the list
    local panel = UI.Panel(p, "bg1", "line")
    panel:SetPoint("TOPLEFT", 8, -296)
    panel:SetPoint("BOTTOMRIGHT", -8, 8)
    local cols = {
        { key = "name", title = L["CRAFT"], width = "fill", make = NameCell, cellHeight = 28 },
        { key = "prof", title = L["PROFESSION"], width = 120 },
        { key = "profit", title = L["A CRAFT"], width = 80, justify = "RIGHT" },
        { key = "sells", title = L["SELLS A DAY"], width = 90, justify = "RIGHT" },
        { key = "daily", title = L["GOLD A DAY"], width = 90, justify = "RIGHT" },
        { key = "act", title = "", width = 112, make = ActCell, cellHeight = 28 },
    }
    local head = UI.Header(panel, cols)
    head:SetPoint("TOPLEFT", 12, -8)
    head:SetPoint("TOPRIGHT", -12, -8)
    T.list = UI.List(panel, {
        rowHeight = 32, cols = cols, update = Draw,
        itemOf = function(c) return c.id end,
        rightClick = true,
        onClick = function(c, button, row)
            if UI.ItemClick(c.id) then return end
            if button == "RightButton" and FT.Link then return FT.Link.ItemClick(c.id, button, row) end
            Open(c)
        end,
        onEnter = function(row, c)
            UI.TipItem(row, c.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Click: the recipe in Craft"], 0.52, 0.56, 0.61)
            GameTooltip:Show()
        end,
    })
    T.list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    T.list:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -12, 6)
    T.list:SetEmptyText(L["Wolf is working out what pays: a moment."])
end

function T.Refresh()
    if not T.list then return end
    if T.bar then T.bar:SetValue("crafts") end
    local profs, seen = { { "all", L["All professions"] } }, {}
    for _, c in ipairs(FT.Craft.ProfitCrafts() or {}) do
        local p = c.recipe and c.recipe.prof
        if p and not seen[p] then seen[p] = true; profs[#profs + 1] = { p, L[p] or p } end
    end
    table.sort(profs, function(a, b) if a[1] == "all" then return true elseif b[1] == "all" then return false end return a[2] < b[2] end)
    T.profDD:SetOptions(profs)
    T.profDD:SetValue(state.prof)
    local rows = T.Rows()
    for i, f in ipairs(T.cards) do FillCard(f, rows[i], i == 1) end
    -- the list: the rest, after the cards
    local rest = {}
    for i = CARDS + 1, #rows do rest[#rest + 1] = rows[i] end
    T.list:SetItems(rest, true)
end
T.OnShow = T.Refresh

FT.On("FT_CRAFTS_READY", function() if T.page and T.page:IsVisible() then T.Refresh() end end)
