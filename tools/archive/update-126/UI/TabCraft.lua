-- Wolf: Craft page - every recipe your characters know: what it costs, what it brings in,
-- the profit and a signal; one recipe in detail with its margin over time and its materials.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.craft = T

local state = { prof = "all", char = "all", profitable = false, search = "", sort = "profit", desc = true, selected = nil,
    view = "recipes" } -- (Update 83) the Craft tab opens on Profit crafts
local queueView -- the craft queue (FT.Queue): what is queued, and what to buy for it
-- (Update 85) Mass craft's page line (the page is Make gold's now; T.Mass)
local function MassLine() return T.Mass and T.Mass.sub end
local page, list, summary, detail, profChips, charDD
local DETAIL_W = 350

-- (Update 80) a line that doesn't fit its box says the short version instead of running past it
local function FitOr(fs, text, short)
    fs:SetText(text)
    local tooLong = short and fs:GetWidth() > 0 and fs:GetStringWidth() > fs:GetWidth()
    if tooLong then fs:SetText(short) end
end

local function ProfName(key)
    return L[key] or key
end

---------------------------------------------------------------------------
-- Rows
---------------------------------------------------------------------------
-- (Update 80) the professions your characters know (their recipes read); a chip for one you don't know shows the
-- game's recipes for it, so you can see what a partner or a new profession would make
local function Known()
    local known = {}
    for _, prof in ipairs(FT.Craft.Professions()) do known[prof] = true end
    return known
end

-- the recipes to look through: yours, or every recipe of a profession you don't know
local function Source()
    if state.prof == "all" or Known()[state.prof] then return FT.Craft.List() end
    local all = {}
    for _, r in ipairs(FT.Craft.AllRecipes()) do
        if r.prof == state.prof then all[#all + 1] = r end
    end
    return all
end

-- a recipe's name or what it makes holds the search (folded: case and accents don't count)
local function NameHas(r, search)
    local made = FT.Fold(FT.Name(r.output) or r.name or "")
    return made:find(search, 1, true) ~= nil or FT.Fold(r.name or ""):find(search, 1, true) ~= nil
end

-- each sort's value of a row (evaluated recipe x = { r, e }); the default: its profit
local RECIPE_SORTS = {
    cost = function(e) return e.complete and e.cost or nil end,
    revenue = function(e) return e.revenue end,
    margin = function(e) return e.margin end,
    ch7 = function(e) return e.stats.ch7 end,
    sells = function(e) return e.stats.sales and e.stats.sales.perDay or nil end,
    profit = function(e) return e.profit end,
}

-- the recipes the choices keep, each with its evaluation, sorted
local function Rows()
    local search = state.search ~= "" and FT.Fold(state.search) or nil
    local out = {}
    for _, r in ipairs(Source()) do
        local mine = state.char == "all" or r.knownBy[state.char] or not next(r.knownBy)
        if (state.prof == "all" or r.prof == state.prof) and mine then
            local e = FT.Craft.Eval(r)
            local pays = not state.profitable or (e.profit and e.profit > 0)
            if pays and (not search or NameHas(r, search)) then out[#out + 1] = { r = r, e = e } end
        end
    end
    local valueOf
    if state.sort == "name" then
        valueOf = function(x) return FT.Fold(FT.Name(x.r.output) or x.r.name or "") end
    else
        local get = RECIPE_SORTS[state.sort] or RECIPE_SORTS.profit
        valueOf = function(x) return get(x.e) end
    end
    UI.SortRows(out, valueOf, state.desc, function(x) return x.r.key end)
    return out
end

-- the line over the list: how many recipes, how many pay, and the best of them
local function UpdateSummary(rows)
    local paying, best = 0, nil
    for _, x in ipairs(rows) do
        local profit = x.e.profit
        if profit and profit > 0 then
            paying = paying + 1
            if not best or profit > best.e.profit then best = x end
        end
    end
    local parts = { L["Recipes: %d"]:format(#rows), L["Profitable: %s"]:format(FT.C("up", paying)) }
    if best then
        parts[3] = L["Best"] .. ": " .. FT.ItemText(best.r.output, 32) .. " " .. FT.C("up", "+" .. FT.Money(best.e.profit, "short"))
    end
    UI.FitBits(summary, table.concat(parts, FT.C("dim", "   ||   ")))
end

---------------------------------------------------------------------------
-- Toolbar: the professions' chips on the first row; on the second, the views (Profit crafts / Level it up; the
-- recipes I know / all recipes), the summary, and the recipes' filters (character, profitable only). (Update 74:
-- the header's search box filters the recipes.)
---------------------------------------------------------------------------
-- a row across the page under the last
local function Bar(p, y)
    local bar = CreateFrame("Frame", nil, p)
    bar:SetPoint("TOPLEFT", 8, y)
    bar:SetPoint("TOPRIGHT", -8, y)
    bar:SetHeight(24)
    return bar
end

local function BuildToolbar(p)
    T.bar = Bar(p, -8)
    profChips = {}
    local bar2 = Bar(p, -38)
    -- (Update 126) Craft and Level are Make's sections: its bar where the Profit crafts / Level it up switch was
    T.makeBar = UI.GroupBar(bar2, "make")
    T.makeBar:SetPoint("LEFT")

    T.profitable = UI.Check(bar2, L["Profitable only"], function(on)
        state.profitable = on
        T.RefreshList()
    end)
    T.profitable:SetPoint("RIGHT")
    charDD = UI.Dropdown(bar2, 150, { { "all", L["All characters"] } }, function(who)
        state.char = who
        T.RefreshList()
    end)
    charDD:SetPoint("RIGHT", T.profitable, "LEFT", -16, 0)
    charDD:SetValue("all")
    T.bar2Filters = { charDD, T.profitable }

    -- (Update 72) leveling first; (Update 83) what pays (the recipes you know, or every recipe) and leveling;
    -- (Update 85, Jay) Mass craft moved to Make gold (it's a way to make gold, and sat in the middle here)
    T.viewSeg = UI.Segmented(bar2, { { "recipes", L["Profit crafts"] }, { "level", L["Level it up"] } },
        function(v) T.SetView(v == "recipes" and state.knowView == "all" and "learn" or v) end, 22)
    T.viewSeg:SetPoint("LEFT")
    T.viewSeg:SetValue(state.view == "learn" and "recipes" or state.view)
    -- (Update 126) Make's bar picks Craft or Level: this one stays for the code that reads it, out of sight
    T.viewSeg:Hide()
    T.knowSeg = UI.Segmented(bar2, { { "known", L["Recipes I know"] }, { "all", L["All recipes"] } }, function(v)
        state.knowView = v
        T.SetView(v == "all" and "learn" or "recipes")
    end, 22)
    T.knowSeg:SetPoint("LEFT", T.makeBar, "RIGHT", 12, 0)
    T.knowSeg:SetValue("known")

    summary = UI.Text(bar2, 11, "muted")
    summary:SetPoint("LEFT", T.knowSeg, "RIGHT", 14, 0)
    summary:SetPoint("RIGHT", charDD, "LEFT", -16, 0)
end

-- (Update 76) crafting professions only: Herbalism, Skinning and Mining level by gathering (Make gold > Farm), and
-- their few crafts (a camp chair, smelting) aren't worth a chip each
local GATHERING = { Herbalism = true, Skinning = true, Mining = true, Fishing = true }

-- (Update 80) every crafting profession, the ones you know first (switching from Level it up no longer leaves only
-- the professions whose recipes were read - Jay saw Blacksmithing alone). (Update 72) Level it up: every profession
-- with a route - one you haven't started too - yours first.
local function ChipProfessions()
    local profs, mine = {}, {}
    if state.view == "level" and FT.Level and FT.LEVEL_ROUTES then
        mine = FT.Me and FT.Me.Profs() or {}
        for prof in pairs(FT.LEVEL_ROUTES) do profs[#profs + 1] = prof end
    else
        local seen = {}
        for prof in pairs(Known()) do mine[prof] = true end
        for _, r in ipairs(FT.Craft.AllRecipes()) do
            if not seen[r.prof] and not GATHERING[r.prof] and r.prof ~= "?" then
                seen[r.prof] = true
                profs[#profs + 1] = r.prof
            end
        end
    end
    table.sort(profs, function(a, b)
        local ya, yb = mine[a] ~= nil, mine[b] ~= nil
        if ya ~= yb then return ya end
        return ProfName(a) < ProfName(b)
    end)
    return profs
end

-- (Update 77) Level it up opens on the profession you're leveling (the lowest of yours under 300 with a route; this
-- character's first, then any of yours)
local function LevelingNow(profs)
    for _, set in ipairs({ FT.Me and FT.Me.MyProfs() or {}, FT.Me and FT.Me.Profs() or {} }) do
        local best
        for prof, skill in pairs(set) do
            if skill < 300 and FT.Level and FT.Level.HasRoute(prof) and (not best or skill < best[2]) then best = { prof, skill } end
        end
        if best then return best[1] end
    end
    return profs[1] or "all"
end

-- the characters whose recipes are read, for the list's dropdown
local function CharacterOptions()
    local names, seen = {}, {}
    for _, r in ipairs(FT.Craft.List()) do
        for name in pairs(r.knownBy) do
            if not seen[name] then
                seen[name] = true
                names[#names + 1] = name
            end
        end
    end
    table.sort(names)
    local opts = { { "all", L["All characters"] } }
    for _, name in ipairs(names) do opts[#opts + 1] = { name, name } end
    return opts, seen
end

-- profession chips and the character list follow the recipes we know
function T.ProfChips() return profChips end
function T.SetProf(key) state.prof = key or "all" end
local function UpdateFilters()
    local function Pick(self)
        state.prof = self.key
        for _, c in ipairs(profChips) do c:SetOn(c.key == state.prof) end
        if state.view == "level" or state.view == "learn" then T.RefreshPlan() else T.RefreshList() end
    end
    local leveling = state.view == "level"
    local profs = ChipProfessions()
    -- (Update 77) Level it up has no "Next to level" chip: its page always says which route it shows
    local keys = leveling and {} or { "all" }
    for _, prof in ipairs(profs) do keys[#keys + 1] = prof end
    local shown, has = {}, {}
    for i, key in ipairs(keys) do
        local chip = profChips[i] or UI.Chip(T.bar, "", Pick)
        profChips[i] = chip
        chip.key = key
        chip:SetLabel(key == "all" and L["All"] or ProfName(key))
        chip:Show()
        shown[i], has[key] = chip, true
    end
    UI.HideFrom(profChips, #keys + 1)
    if not has[state.prof] then state.prof = "all" end
    if leveling and state.prof == "all" then state.prof = LevelingNow(profs) end
    for _, chip in ipairs(shown) do chip:SetOn(chip.key == state.prof) end
    UI.RowLayout(T.bar, shown, 0, -2, 6)

    local opts, known = CharacterOptions()
    charDD:SetOptions(opts)
    if state.char ~= "all" and not known[state.char] then state.char = "all" end
    charDD:SetValue(state.char)
end

---------------------------------------------------------------------------
-- Table
---------------------------------------------------------------------------
local function NameCell(row) return UI.IconCell(row, 26, 20, 12) end

-- the table's columns: name, cost, sells for, profit, margin, the week's move, how fast it sells ((Update 83) no
-- trading words in Craft), each with what its title's hover says
local RECIPE_COLS = {
    { "name", "Recipe", "fill" },
    { "cost", "Cost", 80, "What one craft costs: each material at the cheapest of auction house, vendor or crafting it yourself." },
    { "revenue", "Sells for", 80, "What one craft brings in at the auction house after its cut (or at a vendor, when that pays more)." },
    { "profit", "Profit", 80 },
    { "margin", "Margin", 56 },
    { "ch7", "7d", 56, "How the crafted item's price moved in 7 days." },
    { "sells", "Sells", 70, "How many of what it makes sell a day." },
}

local function Columns()
    local cols = {}
    for i, c in ipairs(RECIPE_COLS) do
        local key = c[1]
        cols[i] = { key = key, title = L[c[2]], width = c[3], sort = key, tip = c[4] and L[c[4]] or nil,
            justify = key ~= "name" and "RIGHT" or nil }
    end
    cols[1].make, cols[1].cellHeight = NameCell, 26
    return cols
end

-- "3.5/d", "12/d"; a dash when it isn't known
local function PerDay(n)
    if not n then return FT.C("dim", "—") end
    return L["%s/d"]:format(n >= 10 and FT.Num(math.floor(n + 0.5)) or ("%.1f"):format(n))
end

local function DrawRecipe(row, x)
    local r, e, cells = x.r, x.e, row.cells
    cells.name.icon:SetItem(r.output)
    local qty = r.outputQty > 1 and FT.C("dim", (" x%g"):format(r.outputQty)) or ""
    cells.name.text:SetText(FT.ItemText(r.output, 34) .. qty)
    local unknown = FT.C("dim", "?")
    cells.cost:SetText(e.complete and FT.Money(e.cost, "short") or unknown)
    if e.revenue then
        local tags = (e.via == "vendor" and FT.C("dim", " v") or "") .. (e.spike and FT.C("accent", " !") or "")
        cells.revenue:SetText(FT.Money(e.revenue, "short") .. tags)
    else
        cells.revenue:SetText(unknown)
    end
    local side = (e.profit or 0) >= 0 and "up" or "down"
    cells.profit:SetText(e.profit and FT.C(side, FT.Money(e.profit, "short")) or FT.C("dim", "—"))
    cells.margin:SetText(e.profit and FT.C(side, ("%d%%"):format(math.floor((e.margin or 0) * 100 + 0.5))) or FT.C("dim", "—"))
    cells.ch7:SetText(FT.Pct(e.stats.ch7))
    cells.sells:SetText(PerDay(e.stats.sales and e.stats.sales.perDay))
end

local function BuildTable(p)
    local panel = UI.Panel(p)
    T.tablePanel = panel
    panel:SetPoint("TOPLEFT", 8, -70)
    panel:SetPoint("BOTTOMRIGHT", -(DETAIL_W + 16), 8)
    local cols = Columns()
    T.header = UI.SortHeader(panel, cols, state, function() T.RefreshList(true) end)

    list = UI.List(panel, {
        rowHeight = 28,
        cols = cols,
        liveID = function(x) return x.r.output end,
        update = DrawRecipe,
        isSelected = function(x) return x.r.key == state.selected end,
        rightClick = true,
        -- a click: its details, and (Update 87, Jay: "it doesn't pull up a card") the card of what it makes on top;
        -- right-click: the item menu, its price chart first
        onClick = function(x, button, row)
            local made = x.r.output
            if UI.ItemClick(made) then return end
            if button ~= "RightButton" then
                T.Select(x.r.key)
                if FT.Link then FT.ItemCard.Show(made) end
            elseif FT.Link then
                FT.Link.Menu(made, row, { { L["Its price chart"], function() FT.OpenItem(made) end } })
            else
                FT.OpenItem(made)
            end
        end,
        -- (Update 86.2) the game's own tooltip for what it makes; Wolf's reason under it
        onEnter = function(row, x)
            UI.TipItem(row, x.r.output)
            GameTooltip:AddLine(" ")
            UI.TipWords(x.e.reason or "", true)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(FT.Link and L["Click: its card (and its details) || Right-click: more"]
                or L["Click: details || Right-click: more (its price chart, its card)"], 0.52, 0.56, 0.61)
            GameTooltip:Show()
        end,
    })
    list:SetPoint("TOPLEFT", T.header, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", -1, 4)
end

function T.RefreshList(keepOffset)
    if not list then return end
    local rows = Rows()
    local none = #FT.Craft.List() == 0
    local text = none and L["No recipes yet. Open each profession window once and they show up here."] or L["Nothing matches"]
    -- (Wolf's Den) Wolf Beta's recipe list comes with Wolf's Den: without it, say so
    if none and FT.RECIPE_DB == nil and FT.PUBLIC then
        text = L["Wolf's recipe list comes with Wolf's Den: install it from CurseForge (the CurseForge app adds it with Wolf), then restart the game."]
    end
    list:SetEmptyText(text)
    list:SetItems(rows, keepOffset)
    UpdateSummary(rows)
    if not state.selected and rows[1] then
        state.selected = rows[1].r.key
        list:Refresh()
    end
    T.ShowDetail()
end

---------------------------------------------------------------------------
-- Detail
---------------------------------------------------------------------------

-- what a recipe makes, with how many when it's more than one
local function MadeName(r)
    return FT.ItemText(r.output, 36) .. (r.outputQty > 1 and FT.C("dim", (" x%g"):format(r.outputQty)) or "")
end

-- the numbers, two a row: each a small label with its value under it
local STATS = {
    { "cost", "Cost per craft" }, { "revenue", "Brings in" }, { "profit", "Profit" }, { "margin", "Margin / ROI" },
    { "price", "Item price" }, { "sell", "Sell now?" },
}

-- (Update 80) bigger text, more room between the rows (a value ran into the label under it at text size 2); where
-- the charts start under them
local function StatSpacing()
    local ts = FT.S and tonumber(FT.S.textSize) or 0
    return 34 + 4 * ts, 192 + 12 * ts
end

-- the head: the icon (a click: its card, Update 87), what it makes, the profession and who knows it; Make it on the
-- right; under them its badge and why, and Open recipe when it's worth crafting
local function DetailHead(d)
    d.icon = UI.Icon(d, 34)
    d.icon:SetPoint("TOPLEFT", 12, -12)
    d.icon:EnableMouse(true)
    UI.Hover(d.icon, function(self)
        if not d.r then return end
        UI.TipItem(self, d.r.output)
        if FT.Link then FT.Link.Footer(self, "item") end
    end)
    d.icon:SetScript("OnMouseUp", function(self, button) if d.r and FT.Link then FT.Link.ItemClick(d.r.output, button, self) end end)
    -- into the craft queue (click: one craft more, Shift: five)
    d.btnQueue = UI.Button(d, L["Make it"], 10, 22, "default", function()
        if d.r then FT.Queue.Add(d.r.key, IsShiftKeyDown() and 5 or 1) end
    end)
    d.btnQueue:FitText(18)
    d.btnQueue:SetPoint("TOPRIGHT", -12, -12)
    d.btnQueue:SetTip(L["Make it"], L["Click: one craft more in Mass craft, Shift-click: five. Mass craft (Make gold > Mass craft) says how many you can make, what it costs and brings, and puts what's missing on the auction house tab's Buy list."])
    d.name = UI.Text(d, 14, "text")
    d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 10, -1)
    d.name:SetPoint("RIGHT", d.btnQueue, "LEFT", -8, 0)
    d.sub = UI.Text(d, 11, "dim")
    d.sub:SetPoint("TOPLEFT", d.name, "BOTTOMLEFT", 0, -5)
    d.sub:SetPoint("RIGHT", -12, 0)
    d.badge = UI.Badge(d, 84, 20)
    d.badge:SetPoint("TOPLEFT", 12, -58)
    d.reason = UI.Text(d, 12, "text")
    d.btnOpen = UI.Button(d, L["Open recipe"], 10, 22, "default", function()
        if d.r then FT.OpenRecipeInGame(d.r) end
    end)
    d.btnOpen:FitText(20)
    d.btnOpen:SetPoint("TOPRIGHT", -12, -57)
    d.btnOpen:Hide()
end

local function DetailStats(d)
    local step = StatSpacing()
    d.cells, d.labels = {}, {}
    for i, def in ipairs(STATS) do
        local key, col, row = def[1], (i - 1) % 2, math.floor((i - 1) / 2)
        local label = UI.Text(d, 10, "dim")
        label:SetPoint("TOPLEFT", 12 + col * (DETAIL_W / 2), -88 - row * step)
        label:SetText(L[def[2]])
        local value = UI.Text(d, 13, "text")
        value:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
        value:SetWidth(DETAIL_W / 2 - 20)
        d.labels[key], d.cells[key] = label, value
    end
end

-- Two charts: the item's price and the profit of one craft (zero in the middle). (Update 82, the audit) the
-- profit chart alone unless you ask for the price one too - the card was the densest page in Wolf, and the item's
-- price chart is a click away (More, the Market). They share the room left over the materials (the compact
-- window shows no materials: the charts take it, and More and the Market show them).
local function DetailCharts(d)
    local _, top = StatSpacing()
    d.chart = UI.Chart(d)
    d.pchart = UI.Chart(d)
    d.chart:SetHeight(120)
    d.pchart:SetHeight(120)
    d.more = UI.MoreButton(d.pchart, function() return d.r and d.r.output end)
    local function Both() return FT.S and FT.S.craftPriceChart and true or false end
    local function Charts()
        local both = Both()
        d.chart:SetShown(both)
        d.pchart:ClearAllPoints()
        local over = both and d.chart or nil
        if over then
            d.pchart:SetPoint("TOPLEFT", over, "BOTTOMLEFT", 0, -4)
            d.pchart:SetPoint("TOPRIGHT", over, "BOTTOMRIGHT", 0, -4)
        else
            d.pchart:SetPoint("TOPLEFT", 1, -top)
            d.pchart:SetPoint("TOPRIGHT", -1, -top)
        end
        if d.priceBtn then d.priceBtn:SetActive(both) end
    end
    d.chart:SetPoint("TOPLEFT", 1, -top)
    d.chart:SetPoint("TOPRIGHT", -1, -top)
    d.priceBtn = UI.Button(d, L["Price chart"], 10, 18, "default", function()
        FT.S.craftPriceChart = not FT.S.craftPriceChart
        Charts()
        local resize = d:GetScript("OnSizeChanged")
        if resize then resize(d, d:GetWidth(), d:GetHeight()) end
    end)
    d.priceBtn:FitText(14)
    -- (the cleanup) inside the profit chart, beside its Wowhead button: above the chart it sat on the last row of the
    -- numbers in the smallest window ("CRAFT · sells 2.7 a day" under it)
    d.priceBtn:SetPoint("TOPRIGHT", d.more, "TOPLEFT", -4, 0)
    d.priceBtn:SetFrameLevel(d.pchart:GetFrameLevel() + 14)
    d.priceBtn:SetTip(L["Price chart"], L["Show the item's price chart above the profit chart."])
    Charts()
    d.matsArea = CreateFrame("Frame", nil, d)
    d.matsArea:SetAllPoints(d)
    UI.OnSize(d, function(self, w, h)
        local compact = FT.Compact()
        self.matsArea:SetShown(not compact)
        -- each chart 80 to 150 high (300 in the compact window), so at least four materials stay in sight
        local free = h - top - 4 - 44 - (compact and 8 or (22 + 4 * 22))
        local each = math.max(80, math.min(compact and 300 or 150, math.floor(free / (Both() and 2 or 1))))
        self.chart:SetHeight(each)
        self.pchart:SetHeight(each)
    end)
end

local function MatCell(row) return UI.IconCell(row, 22, 16, 11) end

-- a material: its name and how many (a "dip" when the auction house has it cheap now), what one costs and where,
-- the craft's total of it
local function DrawMaterial(row, part)
    local cell = row.cells.name
    cell.icon:SetItem(part.itemID)
    local dip = part.source == "ah" and FT.An.BuySignal(FT.An.Stats(part.itemID)) == "BUY"
    cell.text:SetText(FT.ItemText(part.itemID, 24) .. FT.C("dim", " x" .. part.qty) .. (dip and " " .. FT.C("up", L["dip"]) or ""))
    local where = part.source and FT.C("dim", " " .. UI.SourceWord(part.source)) or ""
    row.cells.unit:SetText(part.unit and (FT.Money(part.unit, "short") .. where) or FT.C("down", L["no price"]))
    row.cells.total:SetText(part.total and FT.Money(part.total, "short") or "")
end

-- the materials under the charts, with the live search's ring for what the recipe makes
local function DetailMaterials(d)
    d.matsTitle = UI.Text(d.matsArea, 11, "muted")
    d.matsTitle:SetPoint("TOPLEFT", d.pchart, "BOTTOMLEFT", 11, -8)
    d.matsTitle:SetText(L["Materials"])
    d.liveText = UI.Text(d.matsArea, 11, "dim", "RIGHT")
    d.liveText:SetPoint("TOPRIGHT", d.pchart, "BOTTOMRIGHT", -11, -8)
    d.ring = UI.LiveRingFor(d.matsArea, 9, function() return d.r and d:IsVisible() and d.r.output or nil end)
    d.ring:SetPoint("RIGHT", d.liveText, "LEFT", -5, 0)
    d.mats = UI.List(d.matsArea, {
        rowHeight = 22,
        cols = {
            { key = "name", title = "", width = "fill", make = MatCell, cellHeight = 22 },
            { key = "unit", title = "", width = 92, justify = "RIGHT", size = 11 },
            { key = "total", title = "", width = 66, justify = "RIGHT", size = 11 },
        },
        liveID = function(part) return part.itemID end,
        update = DrawMaterial,
        onClick = function(part)
            if not UI.ItemClick(part.itemID) then FT.PeekItem(part.itemID) end
        end,
        onEnter = function(row, part)
            UI.TipItem(row, part.itemID)
            if not part.via then return end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Cheaper to craft yourself (%s)"]:format(part.via.name or ""), 0.05, 0.8, 0.5)
            GameTooltip:Show()
        end,
    })
    d.mats:SetPoint("TOPLEFT", d.pchart, "BOTTOMLEFT", 0, -24)
    d.mats:SetPoint("BOTTOMRIGHT", -1, 44)
end

-- at the foot: Watch, and (Update 73) beside it Search on AH - the item and all its materials
local function DetailButtons(d)
    d.btnWatch = UI.Button(d, L["Watch"], 10, 24, "default", function()
        if not d.r then return end
        FT.Market.ToggleWatch(d.r.output)
        T.ShowDetail()
    end)
    d.btnWatch:SetPoint("BOTTOMLEFT", 12, 10)
    d.btnSearch = UI.Button(d, L["Search on AH"], 10, 24, "primary", function()
        if not d.r then return end
        local ids = { d.r.output }
        for _, rg in ipairs(d.r.reagents) do ids[#ids + 1] = rg.itemID end
        FT.SearchItems(ids)
    end)
    d.btnSearch:FitText(24)
    d.btnSearch:SetPoint("LEFT", d.btnWatch, "RIGHT", 8, 0)
    d.btnSearch:SetTip(L["Search on AH"], L["Searches the item and all its materials: in Auctionator's Shopping tab when it is installed, otherwise with Wolf's scanner. The auction house must be open; fresh prices and order books follow."])
end

local function BuildDetail(p)
    local d = UI.Panel(p)
    d:SetPoint("TOPRIGHT", -8, -70)
    d:SetPoint("BOTTOMRIGHT", -8, 8)
    d:SetWidth(DETAIL_W)
    detail = d
    DetailHead(d)
    DetailStats(d)
    DetailCharts(d)
    DetailMaterials(d)
    DetailButtons(d)
    d.empty = UI.EmptyState(d, L["Pick a recipe"], L["Its costs, profit and materials show here."])
    d.empty:SetPoint("CENTER")
    T.ShowDetail() -- (Update 74) drawn once as it stands: nothing picked yet is the empty state, not an empty form
end

-- item names and colours arrived: the rows on screen show them
function T.OnItems()
    if list then list:Refresh() end
    if detail and detail.mats then detail.mats:Refresh() end
    if detail and detail.r then detail.name:SetText(MadeName(detail.r)) end
end

-- (Update 74) with nothing picked: "Pick a recipe" alone, nothing under it (Jay's screenshot) - the labels and the
-- item's buttons too; (Update 82) the price chart only when asked for
local function ShowParts(d, show)
    for _, region in ipairs({ d.icon, d.name, d.sub, d.badge, d.reason, d.pchart, d.matsTitle, d.liveText, d.mats,
        d.btnSearch, d.btnWatch, d.btnQueue, d.more, d.priceBtn }) do
        region:SetShown(show)
    end
    for key in pairs(d.cells) do
        d.cells[key]:SetShown(show)
        d.labels[key]:SetShown(show)
    end
    d.chart:SetShown(show and FT.S.craftPriceChart and true or false)
    d.empty:SetShown(not show)
    if not show then d.btnOpen:Hide() end
end

-- worth crafting: Open recipe beside the reason (usable when this character knows it; its tip says who does)
local function ShowOpen(d, r, e)
    local craft = e.signal == "CRAFT"
    d.btnOpen:SetShown(craft)
    d.reason:ClearAllPoints()
    d.reason:SetPoint("LEFT", d.badge, "RIGHT", 10, 0)
    d.reason:SetPoint("RIGHT", craft and d.btnOpen or d, craft and "LEFT" or "RIGHT", craft and -8 or -12, 0)
    if not craft then return end
    local mine = r.knownBy[UnitName("player")] == true
    d.btnOpen:SetUsable(mine)
    d.btnOpen:SetTip(L["Open recipe"], mine and L["Opens this recipe in the game's profession window."]
        or L["Known by %s: log in with them to craft it."]:format(FT.Craft.KnownByText(r)))
end

local LIQUIDITY = { high = "liq:high", medium = "liq:medium", low = "liq:low", unknown = "no data" }

local function ShowStats(d, e)
    local cells, none = d.cells, FT.C("dim", "—")
    cells.cost:SetText(e.complete and FT.Money(e.cost) or FT.C("dim", L["incomplete"]))
    -- what it brings in, and how: at a vendor, or (v0.66) after the auction house's cut - a sum too big for its box
    -- leaves the note out (Update 80)
    local brings = e.revenue and FT.Money(e.revenue) or none
    local note = ""
    if e.via == "vendor" then
        note = FT.C("dim", " (" .. L["vendor"] .. ")")
    elseif e.via == "ah" and e.revenue then
        local cut = e.revenue / (1 - FT.Cut()) - e.revenue
        note = FT.C("dim", " (" .. L["after the AH's %s"]:format(FT.Money(math.floor(cut), "short")) .. ")")
    end
    FitOr(cells.revenue, brings .. note, e.revenue and FT.Money(e.revenue, "short") or none)
    if e.profit then
        cells.profit:SetText(FT.C(e.profit >= 0 and "up" or "down", FT.Money(e.profit)))
        cells.margin:SetText(("%d%%  /  %d%%"):format(math.floor((e.margin or 0) * 100 + 0.5), math.floor((e.roi or 0) * 100 + 0.5)))
    else
        cells.profit:SetText(none)
        cells.margin:SetText(none)
    end
    cells.price:SetText((e.sellUnit and FT.Money(e.sellUnit, "short") or "—") .. "  " .. FT.Pct(e.stats.ch7) .. FT.C("dim", " 7d")
        .. (e.spike and FT.C("accent", " !") or ""))
    -- (Update 73, 83) whether to craft it now (Craft speaks crafting only: CRAFT, or nothing), and how much sells
    -- (seen from the listings) - else how often it's listed
    d.labels.sell:SetText(L["Craft now?"])
    local word = e.signal == "CRAFT" and FT.C(FT.SIGNAL_COLORS.CRAFT or "muted", FT.SignalText("CRAFT")) or FT.C("dim", FT.SignalText("WAIT"))
    local sales = e.stats.sales and FT.Sales.PerDayText(e.stats.sales)
    local sells = sales and FT.C(e.stats.slow and "down" or "text", L["sells"] .. " " .. sales)
        or FT.C("dim", L["sells"] .. " " .. L[LIQUIDITY[e.liquidity] or "no data"])
    FitOr(cells.sell, word .. FT.C("dim", "  ||  ") .. sells, word)
end

local function ShowCharts(d, r, keepView)
    d.chart:SetData({
        candles = FT.Hist.Daily(r.output, 30), mode = "line", lineColor = "accent", tagColor = "accent", title = L["Price"],
        fmt = function(c) return FT.Money(c, "short") end, defaultCount = 30,
        emptyTitle = L["No price history"], emptyBody = L["No prices for it yet: scan My items or run a full scan at the auction house."],
    }, keepView)
    d.pchart:SetData({
        candles = UI.LineCandles(FT.Craft.History(r, 30), "profit"), mode = "line", centerZero = true,
        title = L["Profit per craft"], fmt = FT.SignedMoney, defaultCount = 30,
        emptyTitle = L["No history yet"], emptyBody = L["Needs a few days of prices for the item and its materials."],
    }, keepView)
end

-- keepView: the charts keep their zoom (a live price came in)
function T.ShowDetail(keepView)
    local d = detail
    if not d then return end
    local r = state.selected and FT.Craft.Find(state.selected)
    d.r = r
    ShowParts(d, r ~= nil)
    if not r then return end
    local e = FT.Craft.Eval(r)
    d.icon:SetItem(r.output)
    d.name:SetText(MadeName(r))
    d.sub:SetText(ProfName(r.prof) .. FT.C("dim", "  ||  ") .. FT.Craft.KnownByText(r))
    d.badge:Set(e.signal, nil, e.strength)
    ShowOpen(d, r, e)
    FitOr(d.reason, e.reason or "", e.profit and (L["Profit"] .. " " .. FT.Money(math.floor(e.profit), "short")) or nil)
    ShowStats(d, e)
    -- live: the item and its materials searched in turn at the open auction house
    local live = FT.Scanner.LiveOn(r.output)
    for _, id in ipairs(FT.Craft.MarketMaterials(r)) do live = live or FT.Scanner.LiveOn(id) end
    d.liveText:SetText(live and (FT.C("up", L["live"]) .. FT.C("dim", " || " .. L["the item and its materials"])) or "")
    ShowCharts(d, r, keepView)
    d.mats:SetItems(e.parts)
    local watched = FT.Market.IsWatched(r.output)
    d.btnWatch:SetLabel(watched and L["In watchlist"] or L["Watch"])
    d.btnWatch:SetActive(watched)
    d.btnWatch:FitText(20)
    T.UpdateQueueButton()
end

---------------------------------------------------------------------------
-- The craft queue
---------------------------------------------------------------------------
function T.UpdateQueueButton()
    local d = detail
    if not (d and d.r) then return end
    local n = FT.Queue.Count(d.r.key)
    d.btnQueue:SetLabel(n > 0 and string.format(L["Making: %d"], n) or L["Make it"])
    d.btnQueue:SetActive(n > 0)
    d.btnQueue:FitText(18)
end

local SOURCE_NAMES = { ah = "auction house", vendor = "vendor", ["vendor~"] = "vendor~", craft = "craft it" }

-- how many crafts: - n +  (Shift: five); (Update 80.2) or type how many (Enter, or click away; Esc: as it was)
local function CraftsCell(row)
    local f = CreateFrame("Frame", nil, row)
    f:SetSize(104, 22)
    local function Step(by) return function() if f.x then FT.Queue.Add(f.x.r.key, IsShiftKeyDown() and 5 * by or by) end end end
    local function Apply(box)
        local n = tonumber((box:GetText() or ""):match("%d+"))
        if f.x and n then FT.Queue.Set(f.x.r.key, n) end
    end
    f.minus = UI.Button(f, "-", 22, 20, "default", Step(-1))
    f.minus:SetPoint("LEFT")
    f.text = UI.Input(f, 52, 20, "", nil, function() Apply(f.text) end)
    f.text:SetPoint("LEFT", f.minus, "RIGHT", 2, 0)
    for method, arg in pairs({ SetJustifyH = "CENTER", SetNumeric = true, SetMaxLetters = 4 }) do
        if f.text[method] then f.text[method](f.text, arg) end
    end
    f.text:SetTextInsets(2, 2, 0, 0)
    f.text:HookScript("OnEditFocusLost", Apply)
    f.text:SetScript("OnEscapePressed", function(box)
        if f.x then box:SetText(tostring(f.x.crafts)) end
        box:ClearFocus()
    end)
    f.plus = UI.Button(f, "+", 22, 20, "default", Step(1))
    f.plus:SetPoint("LEFT", f.text, "RIGHT", 2, 0)
    return f
end

-- a gain green with "+", a loss red with "-"
local function Signed(v)
    return FT.C(v >= 0 and "up" or "down", (v >= 0 and "+" or "-") .. FT.Money(math.abs(math.floor(v)), "short"))
end

-- (Update 80.2) under a day in hours: a batch that sells in two hours isn't "0.0 d"
local function DaysShort(days)
    if days < 1 / 24 then return L["<1 h"] end
    if days < 1 then return L["%d h"]:format(math.floor(days * 24 + 0.5)) end
    return L["%s d"]:format(FT.Num(math.floor(days + 0.5)))
end
-- green within a day, yellow within three, red after
local function DaysText(days)
    if not days then return FT.C("dim", "—") end
    return FT.C((days > 3 and "down") or (days > 1 and "accent") or "up", DaysShort(days))
end
local function DaysWords(days)
    if days < 1 / 24 then return L["under an hour"] end
    if days < 1 then return L["about %d hours"]:format(math.max(1, math.floor(days * 24 + 0.5))) end
    return L["about %s days"]:format(FT.Num(math.floor(days + 0.5)))
end

-- Mass craft's left list: the recipes in it (how many crafts, how many you can make, profit, how long to sell),
-- then (Update 87, Jay: "it isn't showing the recipes the person has already") your recipes that pay today, a
-- click putting one in
local QUEUE_COLS = {
    { "name", "Recipe", "fill" },
    { "crafts", "Crafts", 104 },
    { "can", "Can make", 70, "How many crafts what you hold makes: all your characters (bags, bank, mail) and your Wolf Pack's share." },
    { "profit", "Profit", 86 },
    { "days", "To sell", 64, "How long what the crafts make takes to sell at what really sells a day (seen from the listings)." },
}
local BUY_COLS = { { "name", "Material", "fill" }, { "need", "Need", 50 }, { "have", "Have", 50 }, { "buy", "Buy", 50 }, { "cost", "Costs", 90 } }

-- a list's columns from { key, title, width, tip }: the names first (NameCell), the numbers right-aligned
local function ColumnsOf(defs, cells)
    local cols = {}
    for i, c in ipairs(defs) do
        cols[i] = { key = c[1], title = L[c[2]], width = c[3], tip = c[4] and L[c[4]] or nil, justify = i > 1 and "RIGHT" or nil }
    end
    cols[1].make, cols[1].cellHeight = NameCell, 26
    for key, cell in pairs(cells or {}) do
        for _, col in ipairs(cols) do
            if col.key == key then col.make, col.cellHeight, col.justify = cell, 22, "CENTER" end
        end
    end
    return cols
end

local function DrawToAdd(row, x)
    local c = row.cells.name
    c.icon:SetItem(x.r.output)
    c.text:SetText(FT.C("accent", "+ ") .. FT.ItemText(x.r.output, x.pack and 22 or 30) .. (x.pack and FT.C("dim", "  " .. x.pack[1]) or ""))
    row.cells.can:SetText(x.canMake and x.canMake > 0 and FT.Num(x.canMake) or FT.C("dim", "—"))
    if row.mark then row.mark:Hide() end
    row.cells.profit:SetText(FT.C("up", "+" .. FT.Money(math.floor(x.each), "short")))
    row.cells.days:SetText(x.perDay and FT.C("dim", L["%s/day"]:format(FT.Num(math.floor(x.perDay + 0.5)))) or "")
end

local function DrawQueued(row, x)
    local c, crafts = row.cells.name, row.cells.crafts
    c.icon:SetItem(x.r.output)
    c.text:SetText(FT.ItemText(x.r.output, 32))
    crafts.x = x
    if not crafts.text:HasFocus() then crafts.text:SetText(tostring(x.crafts)) end -- (not while you type in it)
    local can = x.canMake or 0
    row.cells.can:SetText(can > 0 and FT.C(can >= x.crafts and "up" or "text", FT.Num(can)) or FT.C("dim", "0"))
    -- the one whose card shows: a thin gold mark on its left
    if not row.mark then
        row.mark = UI.RoundTex(row, "ARTWORK", "accent", 1)
        row.mark:SetWidth(3)
        row.mark:SetPoint("TOPLEFT", 1, -4)
        row.mark:SetPoint("BOTTOMLEFT", 1, 4)
    end
    row.mark:SetShown(x.r.key == T.prodSel)
    row.cells.profit:SetText(x.profit and Signed(x.profit) or FT.C("dim", "—"))
    row.cells.days:SetText(DaysText(x.days))
end

local GREEN, BODY, HINT = { 0.4, 0.9, 0.4 }, { 0.85, 0.87, 0.9 }, { 0.6, 0.62, 0.66 }
local function Tip(text, color) GameTooltip:AddLine(text, color[1], color[2], color[3], true) end

local function QueueTip(row, x)
    UI.TipItem(row, x.r.output)
    GameTooltip:AddLine(" ")
    if x.add then
        local each = FT.Money(math.floor(x.each), "short")
        Tip(x.pack and L["%s can make it (Wolf Pack): +%s a craft after the cut. Gather the materials, then mail them or trade."]:format(table.concat(x.pack, ", "), each)
            or L["Yours (%s): +%s a craft after the cut, at what sells today."]:format(FT.Craft.KnownByText(x.r), each), GREEN)
        Tip(L["Click: put it in Mass craft"], HINT)
    else
        Tip(x.e.reason or "", BODY)
        local sales = x.e.stats and x.e.stats.sales
        if sales then
            Tip(L["Sells %s: the %s it makes take about %s."]:format(FT.Sales.PerDayText(sales), FT.Num(x.makes), x.days and DaysText(x.days) or "—"), BODY)
        end
        Tip(L["Click: its card. Type how many crafts, or -/+ : one (Shift: five)."], HINT)
    end
    GameTooltip:Show()
end

local function QueueList(f)
    f.left = UI.Panel(f)
    local cols = ColumnsOf(QUEUE_COLS, { crafts = CraftsCell })
    f.lhead = UI.Header(f.left, cols)
    f.lhead:SetPoint("TOPLEFT", 1, -1)
    f.lhead:SetPoint("TOPRIGHT", -1, -1)
    f.list = UI.List(f.left, {
        rowHeight = 28, cols = cols,
        update = function(row, x)
            row.cells.crafts:SetShown(not x.add)
            if x.add then DrawToAdd(row, x) else DrawQueued(row, x) end
        end,
        isSelected = function(x) return x ~= nil and not x.add and x.r ~= nil and x.r.key == T.prodSel end,
        -- (88.1) one of yours (or your pack's): into Mass craft, and there to see it; (Update 80) one in it: its card
        onClick = function(x)
            if UI.ItemClick(x.r.output) then return end
            if x.add then
                T.AddRecipe(x.r)
                return T.SetMassView("queue")
            end
            T.prodSel = x.r.key
            T.RefreshQueue()
        end,
        onEnter = QueueTip,
    })
    -- (Update 91) the guide look: In Mass craft and My recipes as cards (The plan is a guide already)
    UI.ListGuide(f.list, "mass", function(sw) sw:SetPoint("LEFT", f.views, "RIGHT", 12, 0) end, {
        group = function(x) return x.add and "mine" or "queue", x.add and L["My recipes that pay today"] or L["In Mass craft"] end,
        left = function(x) return x.add and L["Add it"] or L["Craft"] end, priceKey = "profit",
    })
    f.list:SetPoint("TOPLEFT", f.lhead, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", -1, 4)
    f.list:SetEmptyText(L["Nothing in Mass craft yet: add any recipe with the box above, or press Make it on a recipe in Craft."])
end

-- (Update 80) the production card: one recipe, the numbers a crafter decides on. (88.1, Jay: "not a number salad")
-- one bar for the batch - what it sells for, split into the materials you hold, what you'd buy and what crafting
-- adds; (88.2, "think like a mass crafter") three numbers under it and one line of what's short. The rest (selling
-- raw, the verdict, how fast it sells) is the bar's hover.
local BAR_PARTS = { { "blue", 0.55 }, { "orange", 0.65 }, { "up", 0.95 } }

local function ProductionCard(f)
    local card = UI.Panel(f)
    f.card = card
    card.icon = UI.Icon(card, 30)
    card.icon:SetPoint("TOPLEFT", 10, -10)
    card.icon:EnableMouse(true)
    UI.Hover(card.icon, function(self)
        if not card.x then return end
        UI.TipItem(self, card.x.r.output)
        if FT.Link then FT.Link.Footer(self, "item") end
    end)
    card.icon:SetScript("OnMouseUp", function() if card.x then T.SetView("recipes"); T.Select(card.x.r.key) end end)
    card.name = UI.Text(card, 13, "text")
    card.name:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 8, -1)
    card.name:SetPoint("RIGHT", -110, 0)
    card.sub = UI.Text(card, 10, "dim")
    card.sub:SetPoint("TOPLEFT", card.name, "BOTTOMLEFT", 0, -3)
    card.sub:SetPoint("RIGHT", -110, 0)
    card.batch = UI.Button(card, L["Make that many"], 10, 22, "default", function()
        if card.x and card.x.suggest then FT.Queue.Set(card.x.r.key, card.x.suggest) end
    end)
    card.batch:FitText(18)
    card.batch:SetPoint("TOPRIGHT", -10, -10)
    card.batch:SetTip(L["Make that many"], L["The batch the market takes in about three days, or what you can make if that's less: past it you'd be pushing your own price down."])

    card.bar = CreateFrame("Frame", nil, card)
    card.bar:SetPoint("TOPLEFT", 12, -48)
    card.bar:SetPoint("RIGHT", -12, 0)
    card.bar:SetHeight(12)
    card.bar.bg = UI.Tex(card.bar, "BACKGROUND", "line", 0.25)
    card.bar.bg:SetAllPoints()
    card.bar.segs = {}
    for i, part in ipairs(BAR_PARTS) do card.bar.segs[i] = UI.Tex(card.bar, "ARTWORK", part[1], part[2]) end
    card.bar:EnableMouse(true)
    UI.Hover(card.bar, function(self) if card.tip then UI.TipText(self, card.tip[1], card.tip[2]) end end)

    -- the three numbers: a small label, the value big, a small line under it
    card.cols = {}
    for i = 1, 3 do
        local c = CreateFrame("Frame", nil, card)
        c:SetHeight(46)
        c.k, c.v, c.s = UI.Text(c, 10, "dim"), UI.Text(c, 16, "up"), UI.Text(c, 10, "dim")
        local above = nil
        for _, t in ipairs({ c.k, c.v, c.s }) do
            if above then t:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -3) else t:SetPoint("TOPLEFT") end
            t:SetPoint("RIGHT", -4, 0)
            UI.WordWrap(t, false)
            above = t
        end
        card.cols[i] = c
    end
    UI.OnSize(card, function(self, w)
        local cw = math.floor(((w or 300) - 24) / 3)
        for i, c in ipairs(self.cols) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", 12 + (i - 1) * cw, -70)
            c:SetWidth(cw)
        end
    end)
    card.lines, card.vals = { UI.Text(card, 11, "text") }, {}
    card.lines[1]:SetPoint("TOPLEFT", 12, -124)
    card.lines[1]:SetPoint("RIGHT", -12, 0)
    card.empty = UI.Wrap(UI.Text(card, 11, "dim", "CENTER")) -- (two lines at the biggest text)
    card.empty:SetPoint("LEFT", 16, 0)
    card.empty:SetPoint("RIGHT", -16, 0)
    card.empty:SetText(L["Pick a recipe on the left: how many you can make, what it costs and what it brings."])
end

-- a material to buy: what it is (its source drops off first when the column is narrow, Update 80), need, have, buy,
-- what that costs
local function DrawToBuy(row, m)
    local c = row.cells.name
    c.icon:SetItem(m.id)
    local src = m.source and FT.C("dim", "  ·  " .. L[SOURCE_NAMES[m.source] or m.source]) or ""
    UI.FitBits(c.text, FT.ItemText(m.id, 26) .. src)
    row.cells.need:SetText(FT.Num(m.need))
    row.cells.have:SetText(m.have > 0 and FT.C(m.have >= m.need and "up" or "text", FT.Num(m.have)) or FT.C("dim", "0"))
    row.cells.buy:SetText(m.buy > 0 and FT.C("accent", FT.Num(m.buy)) or FT.C("up", L["enough"]))
    local cost = (m.buy == 0 and FT.C("dim", "—")) or (m.cost and FT.Money(m.cost, "short")) or FT.C("down", L["no price"])
    row.cells.cost:SetText(cost)
end

local function BuyTip(row, m)
    UI.TipItem(row, m.id)
    GameTooltip:AddLine(" ")
    Tip(L["Need %s, have %s (bags and bank of this character): buy %s."]:format(FT.Num(m.need), FT.Num(m.have), FT.Num(m.buy)), BODY)
    -- (Update 87) short: where you'd farm it instead
    local farm = m.buy > 0 and FT.Link and FT.Link.SpotsWith(m.id)[1]
    if farm then
        local spot = farm.x.spot
        Tip(L["Or farm it: %s, %s (about %s an hour)"]:format(L[spot.n] or spot.n, L[spot.zone] or spot.zone, FT.Num(math.floor(farm.n + 0.5))), GREEN)
    end
    if m.unit then Tip(L["At %s each: %s"]:format(FT.Money(m.unit, "short"), L[SOURCE_NAMES[m.source] or m.source or ""] or ""), BODY) end
    if m.via then Tip(L["Cheaper to craft yourself (%s)"]:format(m.via.name or ""), { 0.05, 0.8, 0.5 }) end
    Tip(L["Click: its page, with the order book."], HINT)
    GameTooltip:Show()
end

-- what to buy for the recipe picked
local function BuyList(f)
    f.right = UI.Panel(f)
    local cols = ColumnsOf(BUY_COLS)
    f.rhead = UI.Header(f.right, cols)
    f.rhead:SetPoint("TOPLEFT", 1, -1)
    f.rhead:SetPoint("TOPRIGHT", -1, -1)
    f.mats = UI.List(f.right, {
        rowHeight = 28, cols = cols,
        update = DrawToBuy,
        -- (Update 87) its card: where it comes from is on it
        onClick = function(m, button, row)
            if FT.Link then return FT.Link.ItemClick(m.id, button, row) end
            if not UI.ItemClick(m.id) then FT.ShowDetail(m.id) end
        end,
        onEnter = BuyTip,
    })
    f.mats:SetPoint("TOPLEFT", f.rhead, "BOTTOMLEFT", 0, -2)
    f.mats:SetPoint("BOTTOMRIGHT", -1, 4)
    f.mats:SetEmptyText(L["Nothing to buy."])
end

-- the footer: the totals; (v0.68, Update 85) the shopping list - Wolf's Buy list, and Auctionator's when it's
-- there; Clear; (Update 80) your crew, in the totals' place while open
local function QueueFooter(f)
    f.total = UI.Text(f, 12, "text")
    f.shop = UI.Button(f, L["Shopping list"], 10, 24, "default", function()
        local _, mats = FT.Queue.Plan()
        local list = {}
        for _, m in ipairs(mats) do
            if m.buy > 0 and m.source == "ah" then list[#list + 1] = { id = m.id, qty = m.buy, max = m.unit and m.unit * 1.1 } end
        end
        FT.Shop.Click(f.shop, L["Wolf: Mass craft"], list)
    end)
    f.shop:FitText(24)
    f.shop:SetTip(L["Shopping list"], L["What's left to buy goes on the auction house tab's Buy list, first: how many of each, at most a tenth over today's price, counting down as you buy. With Auctionator installed, it's an Auctionator shopping list too."])
    f.clear = UI.Button(f, L["Clear"], 10, 24, "default", function()
        UI.Confirm({ owner = "queueClear", title = L["Clear Mass craft"], text = L["Take every recipe out of Mass craft?"],
            ok = L["Clear"], cancel = L["Cancel"], onOK = function() FT.Queue.Clear() end })
    end)
    f.clear:FitText(24)
    f.crewBar = CreateFrame("Frame", nil, f)
    f.crewBar:SetHeight(24)
    f.crewBar:Hide()
    f.crewList = UI.Text(f.crewBar, 11, "muted")
    f.crewList:SetPoint("LEFT", 4, 0)
    f.crewAdd = UI.Input(f.crewBar, 120, 22, L["add a name"], nil, function(name)
        if name and name ~= "" then FT.Crew.Add(name) end
        f.crewAdd:SetValue("")
    end)
    f.crewAdd:SetPoint("RIGHT")
    f.crewList:SetPoint("RIGHT", f.crewAdd, "LEFT", -10, 0)
end

-- the page: its views over it, the list on the left (55%), the card and the buy list on the right, the footer
local function LayoutQueue(f, w)
    f.left:ClearAllPoints()
    f.left:SetPoint("TOPLEFT")
    f.left:SetPoint("BOTTOMLEFT", 0, 40)
    f.left:SetWidth(math.floor((w - 8) * 0.55))
    f.card:ClearAllPoints()
    f.card:SetPoint("TOPLEFT", f.left, "TOPRIGHT", 8, 0)
    f.card:SetPoint("TOPRIGHT")
    f.card:SetHeight(UI.RowH(150) + 6 * (FT.S and tonumber(FT.S.textSize) or 0))
    f.right:ClearAllPoints()
    f.right:SetPoint("TOPLEFT", f.card, "BOTTOMLEFT", 0, -8)
    f.right:SetPoint("BOTTOMRIGHT", 0, 40)
    f.clear:ClearAllPoints()
    f.clear:SetPoint("BOTTOMRIGHT", 0, 6)
    f.shop:ClearAllPoints()
    f.shop:SetPoint("RIGHT", f.clear, "LEFT", -8, 0)
    for _, line in ipairs({ f.crewBar, f.total }) do
        line:ClearAllPoints()
        line:SetPoint("LEFT", f, "BOTTOMLEFT", 4, 18)
        line:SetPoint("RIGHT", f.shop, "LEFT", -12, 0)
    end
end

-- (Update 124) This week's order book: what to make, only as far as it sells, and where each material comes from; the
-- cooldowns of all your characters beside it. "Make it all" puts the book in Mass craft and what's to buy on the
-- Wolf tab's Buy list.
function T.BuildBook(f)
    local b = CreateFrame("Frame", nil, f)
    b:SetAllPoints()
    b:Hide()
    f.book = b
    local function Line(parent, size, color, justify)
        local fs = UI.Text(parent, size or 12, color or "text", justify)
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        return fs
    end
    -- the strip: if it all sells, materials to buy, cooldowns ready
    b.top = UI.Panel(b, "bg1", "line")
    b.top:SetPoint("TOPLEFT")
    b.top:SetPoint("TOPRIGHT")
    b.top:SetHeight(44)
    b.stats = {}
    for i, k in ipairs({ "If it all sells", "Materials to buy", "Cooldowns ready" }) do
        local t = Line(b.top, 10, "dim")
        t:SetPoint("TOPLEFT", 14 + (i - 1) * 150, -7)
        t:SetText(L[k])
        local v = Line(b.top, 14, "text")
        v:SetPoint("TOPLEFT", 14 + (i - 1) * 150, -21)
        b.stats[i] = v
    end
    b.take = UI.Button(b.top, L["Make it all"], 10, 24, "primary", function()
        local n, buy = FT.Queue.TakeBook(b.data)
        if n > 0 then
            b.take:SetLabel(buy > 0 and L["In Mass craft, mats on the Buy list"] or L["In Mass craft"])
            b.take:FitText(20)
        end
    end)
    b.take:FitText(20)
    b.take:SetPoint("RIGHT", -12, 0)
    b.take:SetTip(L["Make it all"], L["Puts this week's book in Mass craft and what's to buy on the auction house tab's Buy list. Nothing is bought for you."])
    -- the cooldowns
    b.cd = UI.Panel(b, "bg1", "line")
    b.cd:SetPoint("TOPRIGHT", b.top, "BOTTOMRIGHT", 0, -8)
    b.cd:SetPoint("BOTTOMRIGHT", 0, 28)
    b.cd:SetWidth(260)
    b.cd.head = Line(b.cd, 13, "muted")
    b.cd.head:SetPoint("TOPLEFT", 12, -10)
    b.cd.head:SetText(L["Cooldowns, all your characters"])
    b.cd.rows = {}
    for i = 1, 8 do
        local n = Line(b.cd, 12, "text")
        n:SetPoint("TOPLEFT", 12, -14 - i * 22)
        n:SetPoint("RIGHT", -96, 0)
        local w = Line(b.cd, 11, "dim", "RIGHT")
        w:SetPoint("TOPRIGHT", -12, -14 - i * 22)
        b.cd.rows[i] = { n = n, w = w }
    end
    b.cd.none = UI.Wrap(UI.Text(b.cd, 11, "dim"))
    b.cd.none:SetPoint("TOPLEFT", 12, -36)
    b.cd.none:SetPoint("RIGHT", -12, 0)
    b.cd.none:SetText(L["Open each character's profession window once and Wolf keeps their cooldowns (Mooncloth, transmutes, salt)."])
    -- the book
    b.left = UI.Panel(b, "bg1", "line")
    b.left:SetPoint("TOPLEFT", b.top, "BOTTOMLEFT", 0, -8)
    b.left:SetPoint("BOTTOMRIGHT", b.cd, "BOTTOMLEFT", -8, 0)
    b.head = {}
    local COLS = { { "Total", 70 }, { "Profit each", 76 }, { "Make", 54 }, { "Sells a day", 70 } }
    local x = -12
    for i, c in ipairs(COLS) do
        local h = Line(b.left, 10, "dim", "RIGHT")
        h:SetPoint("TOPRIGHT", x, -10)
        h:SetWidth(c[2])
        h:SetText(L[c[1]])
        b.head[i] = h
        x = x - c[2] - 6
    end
    local nameHead = Line(b.left, 13, "muted")
    nameHead:SetPoint("TOPLEFT", 12, -8)
    nameHead:SetText(L["Make only what sells"])
    b.list = UI.List(b.left, {
        rowHeight = 42,
        setup = function(row)
            row.cols = {}
            local cx = -12
            for i, c in ipairs(COLS) do
                local v = Line(row, 12, i == 1 and "up" or "text", "RIGHT")
                v:SetPoint("TOPRIGHT", cx, -6)
                v:SetWidth(c[2])
                row.cols[i] = v
                cx = cx - c[2] - 6
            end
            row.name = Line(row, 12, "text")
            row.name:SetPoint("TOPLEFT", 10, -6)
            row.name:SetPoint("RIGHT", row.cols[4], "LEFT", -8, 0)
            row.from = Line(row, 11, "dim")
            row.from:SetPoint("TOPLEFT", 10, -24)
            row.from:SetPoint("RIGHT", -12, 0)
        end,
        update = function(row, x)
            row.name:SetText(FT.ItemText(x.r.output, 30) .. (x.cooldown and FT.C("dim", "  " .. L["cooldown"]) or ""))
            row.cols[1]:SetText(FT.Money(math.floor(x.total), "short"))
            row.cols[2]:SetText(FT.Money(math.floor(x.each), "short"))
            row.cols[3]:SetText(FT.Num(x.make))
            row.cols[4]:SetText(FT.Num(math.floor(x.perDay)))
            UI.FitBits(row.from, FT.C("dim", L["from"] .. " ") .. table.concat(x.from, FT.C("dim", ", ")))
        end,
        onEnter = function(row, x)
            UI.TipItem(row, x.r.output)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format(L["%s sell a day: %s is under half of that, so your batch doesn't push the price down."],
                FT.Num(math.floor(x.perDay)), FT.Num(x.make)), 0.8, 0.8, 0.8, true)
            if x.buy > 0 then GameTooltip:AddLine(string.format(L["To buy for it: %s"], FT.Money(math.floor(x.buy), "short")), 0.87, 0.75, 0.42, true) end
            GameTooltip:Show()
        end,
        onClick = function(x) T.prodSel = x.r.key; FT.Queue.Set(x.r.key, x.crafts); T.SetMassView("queue") end,
    })
    b.list:SetPoint("TOPLEFT", 1, -30)
    b.list:SetPoint("BOTTOMRIGHT", -1, 1)
    b.note = Line(b, 11, "dim")
    b.note:SetPoint("BOTTOMLEFT", 4, 8)
    b.note:SetPoint("RIGHT", 0, 0)
    b.note:SetText(L["Only as many as sell. Your own materials count at their auction price. A click adds one to the Queue."])
end

function T.FillBook(b)
    local data = FT.Queue.Book()
    b.data = data
    if not data then
        b.list:SetEmptyText(L["Working out what pays..."])
        b.list:SetItems({}, true)
        for _, v in ipairs(b.stats) do v:SetText(FT.C("dim", "-")) end
        return
    end
    -- (Update 125, the finish check) the two empty cases apart; nothing to make: no button or numbers over nothing
    local knows = false
    for _, c in ipairs(FT.Craft.ProfitCrafts() or {}) do if c.known then knows = true break end end
    b.list:SetEmptyText(knows and L["Nothing you can make pays and sells today."]
        or L["Open your profession windows once so Wolf knows your recipes."])
    b.list:SetItems(data.rows, true)
    b.top:SetShown(#data.rows > 0)
    for _, h in ipairs(b.head) do h:SetShown(#data.rows > 0) end
    b.stats[1]:SetText(data.total > 0 and FT.C("up", "+" .. FT.Money(math.floor(data.total), "short")) or FT.C("dim", "-"))
    b.stats[2]:SetText(FT.Money(math.floor(data.buy), "short"))
    local ready = 0
    for _, c in ipairs(data.cooldowns) do if c.ready then ready = ready + 1 end end
    b.stats[3]:SetText(ready > 0 and FT.C("up", string.format(L["%d now"], ready)) or (#data.cooldowns > 0 and L["none now"] or FT.C("dim", "-")))
    b.take:SetUsable(#data.rows > 0)
    b.take:SetLabel(L["Make it all"])
    b.take:FitText(20)
    local now = time()
    for i, r in ipairs(b.cd.rows) do
        local c = data.cooldowns[i]
        if c then
            r.n:SetText(c.name .. FT.C("dim", " · " .. c.who))
            r.w:SetText(c.ready and FT.C("up", L["ready now"]) or FT.C("dim", FT.Duration and FT.Duration(c.at - now) or string.format(L["in %d h"], math.ceil((c.at - now) / 3600))))
        else
            r.n:SetText("")
            r.w:SetText("")
        end
    end
    b.cd.none:SetShown(#data.cooldowns == 0)
end
FT.On("FT_CRAFTS_READY", function()
    if queueView and queueView.book and queueView.book:IsVisible() then T.FillBook(queueView.book) end
end)

local function BuildQueue(p, top)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 8, top or -70)
    f:SetPoint("BOTTOMRIGHT", -8, 8)
    f:Hide()
    queueView = f
    -- (88.1, Jay: "a small sub tab for my own recipes") what's in Mass craft, your recipes that pay, your Wolf Pack's
    -- (not in Wolf Beta); (Update 90, Jay) the plan: what's in Mass craft as a guide - buy, craft, sell
    -- (Update 124) This week's order book first: the production line
    -- (Update 125, Jay) The plan (the guide) is gone; My recipes is back (124 put This week first and Wolf Pack's
    -- landed on its slot)
    local views = { { "book", L["This week"] }, { "queue", L["Queue"] }, { "mine", L["My recipes"] },
        { "pack", L["Wolf Pack"], tip = L["Recipes your Wolf Pack friends know that pay today: ask them to craft."] } }
    f.views = UI.Segmented(f, views, T.SetMassView, 22)
    f.views:SetPoint("BOTTOMLEFT", f, "TOPLEFT", 0, 8)
    QueueList(f)
    ProductionCard(f)
    BuyList(f)
    QueueFooter(f)
    -- (Update 80.1) any recipe of any profession, by its name: type, pick, it's in production
    T.BuildRecipeFind(f)
    T.BuildBook(f)
    f.guide = UI.Guide(f)
    f.guide:SetPoint("TOPLEFT")
    f.guide:SetPoint("BOTTOMRIGHT", 0, 40)
    f.guide:Hide()
    UI.OnSize(f, function(self, w) LayoutQueue(self, w) end)
end

-- (Update 80.1) the recipe finder over Production: a box, and up to eight matches under it
local FIND_ROWS = 8
function T.FindRecipes(text)
    text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then return {} end
    local out = {}
    for _, r in ipairs(FT.Craft.AllRecipes() or {}) do
        local name = type(r.name) == "string" and r.name:lower()
        local at = name and name:find(text, 1, true)
        if at then
            out[#out + 1] = { r = r, known = next(r.knownBy or {}) ~= nil, starts = at == 1, name = name }
        end
    end
    -- yours first, then names that start with it, then the shorter (closer) name
    table.sort(out, function(a, b)
        if a.known ~= b.known then return a.known end
        if a.starts ~= b.starts then return a.starts end
        if #a.name ~= #b.name then return #a.name < #b.name end
        return a.name < b.name
    end)
    for i = #out, FIND_ROWS + 1, -1 do out[i] = nil end
    return out
end

function T.AddRecipe(r)
    if not (r and r.key) then return end
    FT.Queue.Add(r.key, 1)
    T.prodSel = r.key
    FT.Print(string.format(L["In Mass craft: %s. Set how many with - and +."], FT.ItemText(r.output, 40)))
end

function T.BuildRecipeFind(f)
    local box = UI.Input(f, 250, 22, L["Add any recipe: type its name"], nil, nil)
    f.find = box
    box:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", 0, 8)
    local pop = CreateFrame("Frame", nil, box)
    f.findPop = pop
    pop:SetFrameStrata("DIALOG")
    pop:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
    pop:SetWidth(330)
    UI.Fill(pop, "bg1")
    UI.Border(pop, "accent")
    pop:EnableMouse(true)
    pop:Hide()
    pop.rows = {}
    local RH = UI.RowH(26)
    for i = 1, FIND_ROWS do
        local b = CreateFrame("Button", nil, pop)
        b:SetHeight(RH)
        b:SetPoint("TOPLEFT", 1, -1 - (i - 1) * RH)
        b:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * RH)
        b.hl = b:CreateTexture(nil, "BACKGROUND")
        b.hl:SetAllPoints()
        b.hl:SetColorTexture(1, 1, 1, 0.06)
        b.hl:Hide()
        b.icon = UI.Icon(b, 20)
        b.icon:SetPoint("LEFT", 6, 0)
        b.text = UI.Text(b, 11, "text")
        b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0)
        b.text:SetPoint("RIGHT", -6, 0)
        b:SetScript("OnEnter", function(self) self.hl:Show() end)
        b:SetScript("OnLeave", function(self) self.hl:Hide() end)
        b:SetScript("OnClick", function(self)
            T.AddRecipe(self.r)
            box:SetValue("")
            box:ClearFocus()
            pop:Hide()
        end)
        pop.rows[i] = b
    end
    pop.none = UI.Text(pop, 11, "dim")
    pop.none:SetPoint("TOPLEFT", 8, -7)
    pop.none:SetPoint("RIGHT", -8, 0)
    local function Show(text)
        local found = T.FindRecipes(text)
        pop.found = found
        if #(text or "") < 2 then pop:Hide() return end
        for i, b in ipairs(pop.rows) do
            local x = found[i]
            b:SetShown(x ~= nil)
            if x then
                b.r = x.r
                b.icon:SetItem(x.r.output)
                UI.FitBits(b.text, FT.ItemText(x.r.output, 30) .. FT.C("dim", "  ·  " .. (L[x.r.prof] or x.r.prof or ""))
                    .. (x.known and FT.C("up", "  ·  " .. L["yours"]) or ""))
            end
        end
        pop.none:SetShown(#found == 0)
        pop.none:SetText(#found == 0 and L["No recipe by that name."] or "")
        pop:SetHeight(math.max(1, #found) * RH + 2 + (#found == 0 and 8 or 0))
        pop:Show()
    end
    box:SetScript("OnTextChanged", function(self, user)
        self.ph:SetShown(self:GetText() == "" and not self:HasFocus())
        if user then FT.Debounce("recipeFind", 0.15, function() Show(self:GetText()) end) end
    end)
    box:SetScript("OnEnterPressed", function(self)
        local x = pop.found and pop.found[1]
        if x and pop:IsShown() then T.AddRecipe(x.r) end
        self:SetValue("")
        self:ClearFocus()
        pop:Hide()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetValue("")
        self:ClearFocus()
        pop:Hide()
    end)
    box:HookScript("OnEditFocusLost", function()
        -- (a click on a match lands first)
        C_Timer.After(0.2, function() if not box:HasFocus() then pop:Hide() end end)
    end)
    T.findShow = Show
end

-- (Update 90) Mass craft as a guide: before you start (the batch in a line), then 1 Buy (what's missing, each with
-- what you hold), 2 Craft (each recipe, how many, what what you hold already makes), 3 Sell (what it makes, at what,
-- how long it takes to sell, what it leaves)
-- (Update 101, Jay: "clicking it would make their character start crafting it") a card's Make: { label, fn, make }
-- for a recipe the character you're on can make (its profession learned), n of it (nil: no button)
function T.MakeAct(r, n)
    n = math.floor(tonumber(n) or 0)
    -- (Update 106, Jay: "keep all the automation stuff out" of Wolf Beta: it's the full Wolf's)
    if not (r and r.name and n > 0 and FT.MakeInGame) then return nil end
    local mine = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs() or {}
    if r.prof and not mine[r.prof] then return nil end
    local act = { string.format(L["Make %s"], FT.Num(n)), function()
        -- (the card's own button: in a fight, or where the game's button couldn't be laid over it)
        if FT.MakeInGame(r, n) == "closed" then FT.OpenRecipeInGame(r) end
    end }
    act.make = { r = r, n = n }
    return act
end


-- (Update 104, full Wolf) Learn it: a route recipe the character you're on doesn't know, its recipe item in the bags
function T.LearnAct(prof, name)
    if not (FT.Level and FT.Level.AutoLearnOn and FT.Craft.RecipeSource) then return nil end
    local known = FT.Level.Known(FT.charKey, prof) or {}
    if known[name] then return nil end
    local src = FT.Craft.RecipeSource({ name = name })
    for _, id in ipairs(src and src.items or {}) do
        if (FT.ItemCount(id) or 0) > 0 then
            local act = { L["Learn it"], function() FT.Print(L["Right-click the recipe in your bags to learn it."]) end }
            act.use = id
            return act
        end
    end
    return nil
end

function T.MassBlocks(rows, mats, tot)
    local blocks = {}
    local money = function(v) return FT.Money(math.floor((v or 0) + 0.5), "short") end
    if not rows[1] then
        blocks[#blocks + 1] = { kind = "box", title = FT.C("accent", L["Nothing in Mass craft yet"]),
            lines = { L["Pick a recipe from My recipes, or type one in the box: the plan to buy, craft and sell it shows here."] } }
        return blocks
    end
    blocks[#blocks + 1] = { kind = "box", icon = "Interface\\Icons\\INV_Misc_Note_01",
        title = FT.C("accent", L["Before you start"]) .. "  " .. string.format(L["%d crafts: %s to buy, %s back when it sells"],
            tot.crafts, money(tot.buy), money(tot.revenue)),
        lines = { (tot.profit and tot.profit ~= 0 and (string.format(L["What it leaves: %s"], (tot.profit >= 0 and FT.C("up", money(tot.profit)) or FT.C("down", "-" .. money(-tot.profit)))) .. "  ")
            or "") .. L["The shopping list puts what's missing on your Buy list."] } }
    -- 1. Buy
    local buy, held = {}, {}
    for _, m in ipairs(mats) do
        if (m.buy or 0) > 0 then buy[#buy + 1] = m else held[#held + 1] = m end
    end
    blocks[#blocks + 1] = { kind = "section", title = L["1. Buy"], range = string.format(L["%d materials"], #buy),
        right = tot.buy > 0 and (FT.C("dim", L["to get"] .. " ") .. money(tot.buy)) or FT.C("up", L["you have everything for it"]) }
    for _, m in ipairs(buy) do
        local vendor = m.source == "vendor" or m.source == "vendor~"
        blocks[#blocks + 1] = { kind = "card", left = "x" .. FT.Num(m.need), item = m.id, title = FT.ItemText(m.id, 40)
            .. (vendor and FT.C("dim", "  ·  " .. L["vendor"]) or ""),
            lines = { (m.have > 0 and (string.format(L["have %s,"], FT.Num(m.have)) .. " ") or "") .. FT.C("down", string.format(L["missing %s"], FT.Num(m.buy))) },
            right = m.cost and money(m.cost) or FT.C("dim", L["no price yet"]) }
    end
    if held[1] then
        local names = {}
        for _, m in ipairs(held) do names[#names + 1] = FT.Num(m.need) .. " " .. FT.ItemText(m.id, 22) end
        blocks[#blocks + 1] = { kind = "note", left = FT.C("up", L["have them"]), title = table.concat(names, FT.C("dim", "  ·  ")) }
    end
    -- 2. Craft
    blocks[#blocks + 1] = { kind = "section", title = L["2. Craft"], range = string.format(L["%d crafts"], tot.crafts), right = "" }
    for _, x in ipairs(rows) do
        local can = x.canMake and (x.canMake >= x.crafts and FT.C("up", L["what you hold makes them all"])
            or string.format(L["what you hold makes %s of them"], FT.Num(x.canMake))) or nil
        blocks[#blocks + 1] = { kind = "card", left = "x" .. FT.Num(x.crafts), item = x.r.output,
            title = (L[x.r.name] or x.r.name) .. FT.C("dim", "  ·  " .. (L[x.r.prof] or x.r.prof or "")),
            lines = { string.format(L["makes %s"], FT.Num(x.makes)) .. (can and (FT.C("dim", "  ·  ") .. can) or "") },
            tip = x.r.knownBy and FT.Craft.KnownByText and (L["Who makes it"] .. ": " .. FT.Craft.KnownByText(x.r)) or nil,
            right = "", act = T.MakeAct(x.r, x.crafts), actNote = FT.CraftNeedsText and FT.CraftNeedsText(x.r.name, x.r.prof),
            -- (Update 105) the card itself: the profession opened at it
            onClick = function(button, f)
                if button == "RightButton" and FT.Link then return FT.Link.ItemClick(x.r.output, button, f) end
                FT.OpenRecipeInGame(x.r)
            end or nil }
    end
    -- 3. Sell
    blocks[#blocks + 1] = { kind = "section", title = L["3. Sell"], range = "",
        right = tot.revenue > 0 and (FT.C("dim", L["brings"] .. " ") .. money(tot.revenue)) or "" }
    for _, x in ipairs(rows) do
        local each = x.net or (x.e and x.e.revenue)
        local bits = { each and string.format(L["%s each after the cut"], money(each / math.max(x.r.outputQty or 1, 1))) or L["no price yet"] }
        if x.perDay and x.perDay > 0 then
            bits[#bits + 1] = string.format(L["about %s sell a day"], FT.Num(math.floor(x.perDay + 0.5)))
            local days = math.ceil(x.makes / x.perDay)
            bits[#bits + 1] = days <= 1 and L["sells within a day"] or string.format(L["about %d days to sell"], days)
        end
        if x.batch and x.batch < x.crafts then
            bits[#bits + 1] = FT.C("down", string.format(L["the market takes about %d crafts in three days"], x.batch))
        end
        blocks[#blocks + 1] = { kind = "card", left = "x" .. FT.Num(x.makes), item = x.r.output, title = FT.ItemText(x.r.output, 40),
            lines = { table.concat(bits, FT.C("dim", "  ·  ")) },
            right = x.profit and (x.profit >= 0 and FT.C("up", "+" .. money(x.profit)) or FT.C("down", "-" .. money(-x.profit))) or "" }
    end
    return blocks
end

function T.QueueView() return queueView end
function T.SetMassView(v) T.massView = v; if FT.db then FT.db.ui = FT.db.ui or {}; FT.db.ui.massView = v end; T.RefreshQueue() end

function T.RefreshQueue()
    local f = queueView
    if not (f and f:IsShown()) then return end
    local rows, mats, tot = FT.Queue.Plan()
    local sel
    for _, x in ipairs(rows) do if x.r.key == T.prodSel then sel = x end end
    sel = sel or rows[1]
    T.prodSel = sel and sel.r.key or nil
    -- (88.1) the list shown: what's in Mass craft, your recipes that pay today, or your Wolf Pack's (a click on one of
    -- those puts it in)
    local queued = {}
    for _, x in ipairs(rows) do queued[x.r.output] = true end
    local yours, packs = {}, {}
    for _, c in ipairs(FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts() or {}) do
        local pack = not c.known and FT.Crew and FT.Crew.Knows and FT.Crew.Knows(c.id)
        if c.recipe and not queued[c.id] and (c.profit or 0) > 0 then
            if c.known then yours[#yours + 1] = c
            elseif pack then c.pack = pack; packs[#packs + 1] = c end
        end
    end
    local function Daily(a, b) return (a.daily or 0) > (b.daily or 0) end
    table.sort(yours, Daily)
    table.sort(packs, Daily)
    local function Adds(list)
        local out = {}
        for i = 1, math.min(#list, 60) do
            local c = list[i]
            local x = { add = true, r = c.recipe, e = c.eval or {}, each = c.profit, perDay = c.perDay, crafts = 1, pack = c.pack }
            pcall(FT.Queue.Card, x) -- (what you hold makes: canMake)
            out[#out + 1] = x
        end
        return out
    end
    local view = T.massView or (FT.db.ui and FT.db.ui.massView) or "book"
    if view == "plan" then view = "book" end
    T.massView = view
    if f.views then f.views:SetValue(view) end
    -- (Update 90) The plan: the guide in the lists' place; (Update 124) the order book: its own page
    local plan = view == "plan"
    local book = view == "book"
    f.guide:SetShown(plan)
    f.book:SetShown(book)
    f.left:SetShown(not plan and not book)
    f.right:SetShown(not plan and not book)
    if f.list.guideSwitch then f.list.guideSwitch:SetShown(not plan and not book) end
    f.card:SetShown(not plan and not book)
    for _, x in ipairs({ f.total, f.shop, f.clear }) do x:SetShown(not book) end
    if book then T.FillBook(f.book) end
    if plan then f.guide:SetBlocks(T.MassBlocks(rows, mats, tot), T.massWas == "plan") end
    T.massWas = view
    local shown = view == "mine" and Adds(yours) or (view == "pack" and Adds(packs)) or rows
    f.list:SetEmptyText((view == "mine" and L["None of your recipes pays today. Wolf learns them when you open your profession windows."])
        or (view == "pack" and ((FT.Crew and #FT.Crew.Members() > 0) and L["Nothing from your Wolf Pack pays today (or they haven't shared yet: both of you need Wolf 88)."]
            or L["No Wolf Pack yet: add a friend on the Pack, and what they can make shows here."]))
        or L["Nothing in Mass craft yet: pick one from My recipes, or type a recipe in the box."])
    f.list:SetItems(shown, true)
    -- (89.6, Jay: "the materials aren't resetting when changing recipes") the materials of the recipe picked; the
    -- whole of Mass craft's shopping stays in the line under the list (to buy ...)
    f.mats:SetItems(sel and FT.Queue.MatsFor(sel) or mats, true)
    T.FillCard(f.card, sel)
    if view == "plan" or view == "book" then f.card:Hide() end
    local parts = {}
    if #rows > 0 then
        parts[#parts + 1] = string.format(L["%d crafts"], tot.crafts)
        parts[#parts + 1] = L["to buy"] .. " " .. FT.C("accent", FT.Money(tot.buy, "short"))
            .. (tot.missing > 0 and FT.C("down", " " .. string.format(L["(%d without a price)"], tot.missing)) or "")
        parts[#parts + 1] = L["sells for"] .. " " .. FT.Money(math.floor(tot.revenue), "short")
        -- (Update 80.2) the profit both ways, as on the card
        parts[#parts + 1] = L["buying all"] .. " " .. Signed(tot.profit)
        if tot.withYours then parts[#parts + 1] = L["with yours"] .. " " .. Signed(tot.withYours) end
        if tot.buy > 0 then parts[#parts + 1] = FT.C("dim", L["what's missing is on the auction house tab's Buy list"]) end
    end
    f.total.allBits = true
    UI.FitBits(f.total, table.concat(parts, FT.C("dim", "   ||   ")))
    if MassLine() then
        local text = (#rows > 0 and string.format(L["%d in Mass craft"], #rows) or L["Make a lot of one thing"])
            .. (#yours > 0 and FT.C("dim", "   ·   ") .. string.format(L["%d of your recipes pay today"], #yours) or "")
        -- (Update 88) the Pack, in sight: who shared and when (nothing shows until both of you added each other)
        local pk = {}
        for _, n in ipairs(FT.Crew and FT.Crew.Members() or {}) do
            local st = FT.Crew.Stock(n)
            pk[#pk + 1] = FT.Crew.Display(n) .. (st and FT.C("dim", " " .. FT.Ago(st.t)) or FT.C("dim", " " .. L["(waiting for them)"]))
        end
        if #pk > 0 then text = text .. FT.C("dim", "   ·   " .. L["Wolf Pack"] .. ": ") .. table.concat(pk, FT.C("dim", ", ")) end
        UI.FitBits(MassLine(), text) -- (the cleanup: a long Pack list ends in "..." in the small window)
    end
end

-- (Update 80) the crew line: who, and when each last shared
function T.FillCrew()
    local f = queueView
    if not (f and f.crewOpen) then return end
    local bits = {}
    for _, n in ipairs(FT.Crew.Members()) do
        local s = FT.Crew.Stock(n)
        -- (nothing comes until they add you too)
        bits[#bits + 1] = FT.Crew.Display(n) .. FT.C("dim", s and (" " .. FT.Ago(s.t)) or (" " .. L["waiting for them to add you"]))
    end
    UI.FitBits(f.crewList, #bits > 0 and (L["Wolf Pack"] .. ": " .. table.concat(bits, FT.C("dim", "  ·  ")))
        or FT.C("dim", L["No crew yet: add your partner's name, and they add yours."]))
end
FT.On("FT_CREW_CHANGED", function() T.FillCrew(); T.RefreshQueue() end)

-- (Update 80) the production card's words
function T.FillCard(card, x)
    card.x = x
    local show = x ~= nil
    card.icon:SetShown(show)
    card.batch:SetShown(show)
    card.empty:SetShown(not show)
    -- (Update 85) and wordless while a recipe shows: nothing can bring it back over the card's lines
    card.empty:SetText(show and "" or L["Pick a recipe on the left: how many you can make, what it costs and what it brings."])
    -- (FitBits keeps a text to fit again on a resize: cleared the same way, or the last recipe's lines come back)
    for _, t in ipairs(card.lines) do UI.FitBits(t, "") end
    for _, v in pairs(card.vals or {}) do v:SetText("") end
    if card.bar then card.bar:SetShown(false) end
    for _, c in ipairs(card.cols or {}) do c:Hide() end
    card.tip = nil
    if not x then
        card.name:SetText("")
        card.sub:SetText("")
        return
    end
    local r, e = x.r, x.e
    card.icon:SetItem(r.output)
    card.name:SetText(FT.ItemText(r.output, 34))
    -- (Update 88) none of yours: your Wolf Pack's, when one of them shared it
    local pack = not next(r.knownBy) and FT.Crew and FT.Crew.Knows and FT.Crew.Knows(r.output)
    local who = next(r.knownBy) and FT.Craft.KnownByText(r)
        or (pack and string.format(L["%s knows it (Wolf Pack)"], table.concat(pack, ", "))) or L["none of yours knows it"]
    UI.FitBits(card.sub, string.format(L["%s · batch of %s crafts"], who, FT.Num(x.crafts)))
    local can = x.canMake or 0
    x.suggest = x.batch and math.max(1, math.min(x.batch, can > 0 and can or x.batch)) or (can > 0 and can or nil)
    card.batch:SetUsable(x.suggest ~= nil)
    -- (88.1, Jay: "not a number salad") what the batch is made of: the materials you hold (at what they sell for),
    -- what you'd buy, and what crafting adds on top - one bar, three lines, a verdict
    local keep = 1 - FT.Cut()
    local held, heldRaw = 0, 0
    for _, part in ipairs(e.parts or {}) do
        local need = (part.qty or 1) * x.crafts
        local used = math.min(need, FT.Queue.Have(part.itemID))
        if used > 0 then
            local price = FT.Price(part.itemID) or part.unit or 0
            held = held + used * price
            if part.source == "vendor" then heldRaw = heldRaw + used * (FT.VendorSell and FT.VendorSell(part.itemID) or 0)
            else heldRaw = heldRaw + used * price * keep end
        end
    end
    local revenue, buy, adds = x.revenue, x.buyBatch, x.profit
    -- the bar: held, to buy, what crafting adds (a craft that loses: no green, the bar is what it costs)
    local w = card.bar:GetWidth() or 0
    local total = revenue and buy and math.max(revenue, held + buy) or nil
    local parts = { held, buy or 0, (adds and adds > 0) and adds or 0 }
    local xx = 0
    for i, t in ipairs(card.bar.segs) do
        local sw = (total and total > 0 and w > 0) and math.floor(w * parts[i] / total + 0.5) or 0
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", card.bar, "TOPLEFT", xx, 0)
        t:SetPoint("BOTTOMLEFT", card.bar, "BOTTOMLEFT", xx, 0)
        t:SetWidth(math.max(0.01, sw))
        t:SetShown(sw >= 1)
        xx = xx + sw
    end
    card.bar:SetShown(total ~= nil)
    local each = x.net and r.outputQty > 0 and x.net / r.outputQty
    -- (88.2 / 89, Jay: "think like a mass crafter") three numbers: the profit buying everything, the cash with what
    -- you hold (and what's left to buy), and everything it brings if you held it all
    local function Col(i, k, v, sub)
        local c = card.cols[i]
        c.k:SetText(k)
        c.v:SetText(v or FT.C("dim", "—"))
        UI.FitBits(c.s, sub or "")
        c:Show()
    end
    Col(1, L["Buy everything"], adds and Signed(adds), adds and FT.C("dim", L["profit"]) or FT.C("dim", L["no price yet"]))
    Col(2, L["With what you hold"], x.withYours and Signed(x.withYours),
        (buy and buy > 0) and string.format(L["buy %s more"], FT.Money(math.floor(buy), "short")) or (buy and L["you hold it all"]) or nil)
    Col(3, L["If you held it all"], revenue and Signed(revenue), L["all cash"])
    -- what's short: the materials to get, and how many
    local short = {}
    for _, part in ipairs(e.parts or {}) do
        local need = (part.qty or 1) * x.crafts
        local miss = need - FT.Queue.Have(part.itemID)
        if miss > 0 then short[#short + 1] = FT.Num(miss) .. " " .. (FT.Name(part.itemID) or "?") end
    end
    UI.FitBits(card.lines[1], #short > 0 and (FT.C("dim", L["Short"] .. ": ") .. table.concat(short, FT.C("dim", ", ")))
        or FT.C("up", L["You hold everything for it."]))
    -- the hover on the bar: the detail - selling your materials raw, the verdict, how fast it sells, the pack's split
    local tip = {}
    if held > 0 then tip[#tip + 1] = string.format(L["Your materials, sold raw instead: %s."], FT.Money(math.floor(heldRaw), "short")) end
    if adds then
        tip[#tip + 1] = adds <= 0 and string.format(L["Crafting loses %s against its materials."], FT.Money(math.floor(-adds), "short"))
            or string.format(L["Crafting adds %s over its materials."], FT.Money(math.floor(adds), "short"))
    end
    if x.days then tip[#tip + 1] = string.format(L["The batch sells in %s."], DaysWords(x.days)) end
    if x.crafts > (x.batch or math.huge) then tip[#tip + 1] = L["More than the market takes in a few days."] end
    local crew = (x.canMine or can) < can and FT.Crew and FT.Crew.Members()[1]
    if crew and x.crewMats and x.crewMats > 0 and x.profitEach then
        local share = (FT.db.crew and FT.db.crew.split or 50) / 100
        local profit = x.profitEach * math.min(x.crafts, can)
        tip[#tip + 1] = string.format(L["Split with your pack: them %s, you %s."],
            FT.Money(math.floor(x.crewMats + math.max(0, profit) * (1 - share)), "short"), FT.Money(math.floor(math.max(0, profit) * share), "short"))
    end
    card.tip = { L["The batch"], FT.C("blue", L["blue: what you hold"]) .. "  " .. FT.C("orange", L["orange: to buy"]) .. "  "
        .. FT.C("up", L["green: what crafting adds"]) .. "\n\n" .. table.concat(tip, "\n") }
end


---------------------------------------------------------------------------
-- Level it up and Worth learning (v0.50): two lists in the recipes' place; the profession chips filter them
---------------------------------------------------------------------------
local planViews = {}
local DIFF_COLOR = { optimal = { "ff8040", "Orange" }, medium = { "ffff00", "Yellow" }, easy = { "40c040", "Green" } }

local function PlanView(p, key, cols, update, onEnter, empty, rowHeight)
    local f = UI.Panel(p, "bg1", "line")
    f:SetPoint("TOPLEFT", 8, -70)
    f:SetPoint("BOTTOMRIGHT", -8, 34)
    f:Hide()
    f.head = UI.Header(f, cols)
    f.head:SetPoint("TOPLEFT", 1, -1)
    f.head:SetPoint("TOPRIGHT", -1, -1)
    f.list = UI.List(f, {
        rowHeight = rowHeight or 28, cols = cols, update = update,
        onClick = function(x, button)
            if key == "route" then
                -- (Update 84) a step or a recipe to learn: its item (Shift: a chat link)
                local id = ((x.kind == "mat" or x.kind == "need") and x.id) or x.kind == "learn" and x.icon or (x.row and x.row.st.output and x.row.st.output > 0 and x.row.st.output)
                    or (x.row and x.row.st.mats[1] and x.row.st.mats[1].id)
                if id and not UI.ItemClick(id) then FT.PeekItem(id) end
                return
            end
            if UI.ItemClick(x.r.output) then return end
            if key == "level" then
                T.SetView("recipes")
                T.Select(x.r.key)
                if FT.Link then FT.ItemCard.Show(x.r.output) end
            elseif key == "learn" then
                -- (Update 83) its materials and total on the right, like a recipe you know. (87) and its card
                T.Select(x.r.key)
                if FT.Link then FT.ItemCard.Show(x.r.output) end
            else
                FT.PeekItem(x.r.output)
            end
        end,
        onEnter = onEnter,
        isSelected = key == "learn" and function(x) return x.r and x.r.key == state.selected end or nil,
    })
    f.onEnter = onEnter -- (Update 90: the guide view's cards show the same tooltips)
    f.list:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", 0, -2)
    f.list:SetPoint("BOTTOMRIGHT", -1, 4)
    f.list:SetEmptyText(empty)
    f.foot = UI.Text(p, 11, "dim")
    f.foot:SetPoint("BOTTOMLEFT", 12, 12)
    f.foot:SetPoint("BOTTOMRIGHT", -12, 12)
    if f.foot.SetWordWrap then f.foot:SetWordWrap(false) end
    f.foot:Hide()
    planViews[key] = f
    return f
end

local function Net(c)
    if not c then return FT.C("dim", "—") end
    -- a craft that pays for itself: a gain
    if c <= 0 then return FT.C("up", "+" .. FT.Money(-c, "short")) end
    return FT.C("down", "-" .. FT.Money(c, "short"))
end

-- (Update 90) Level it up's Steps as guide blocks (Extra/UI17.lua): a section a rank, its "before you start" box (the
-- trainer still ahead, your side's; the vendor materials it takes), a card a step (what it takes - have, missing,
-- make - the guide's tip and its alternative), the recipes to learn and the notes between
local function MatText(m)
    -- (the finish check) "84 X: make them, they take 336 Y to buy and 42 Z at a vendor", not "84 X make 84 · (for them)
    -- 336 Y missing 336 · 42 Z missing 42 vendor" - the count once, and plain words for what to do
    local name = FT.Num(m.need) .. " " .. FT.ItemText(m.id, 24)
    local vendor = (m.via == "vendor" or m.via == "vendor~")
    if m.make and m.make > 0 then
        local had = (m.have or 0) + (m.got or 0)
        local head = name .. FT.C("accent", " " .. (had > 0 and string.format(L["(have %s, make %s)"], FT.Num(had), FT.Num(m.make))
            or L["to make"]))
        local parts = {}
        for _, pt in ipairs(m.parts or {}) do parts[#parts + 1] = MatText(pt) end
        if parts[1] then head = head .. FT.C("dim", ": " .. L["they take"] .. " ") .. table.concat(parts, FT.C("dim", ", ")) end
        return head
    end
    if m.made then return name .. FT.C("dim", " " .. L["made earlier in the route"]) end
    if (m.buy or 0) == 0 then return name .. FT.C("up", " " .. L["(you have them)"]) end
    local where = vendor and L["at a vendor"] or L["to buy"]
    return name .. " " .. FT.C("down", (m.have or 0) > 0 and string.format(L["(have %s, %s more %s)"], FT.Num(m.have), FT.Num(m.buy), where) or where)
        .. ((m.away or 0) > 0 and FT.C("dim", " " .. string.format(L["(%s on your other characters)"], FT.Num(m.away))) or "")
end
local RANK = { Apprentice = L["Apprentice"], Journeyman = L["Journeyman"], Expert = L["Expert"], Artisan = L["Artisan"] }
local MAP = "Interface\\Icons\\INV_Misc_Map_01"
function T.GuideBlocks(plan, check, route)
    local blocks = {}
    local money = function(v) return FT.Money(math.floor((v or 0) + 0.5), "short") end
    local tipFn = route and route.onEnter
    for _, sec in ipairs(FT.Level.Sections(plan, check)) do
        blocks[#blocks + 1] = { kind = "section", title = RANK[sec.rank] or sec.rank,
            range = string.format("%d-%d", sec.from, sec.to),
            right = sec.cost > 0 and (FT.C("dim", L["to get"] .. " ") .. money(sec.cost)) or FT.C("up", L["you have everything for it"]) }
        local lines = {}
        if sec.train and sec.train.where ~= "" then lines[#lines + 1] = sec.train.where end
        if sec.buy[1] then
            local bits = {}
            for _, b in ipairs(sec.buy) do
                -- (the finish check) "117 Mountain Black Lotus", not "Mountain Black Lotus missing 117"
                bits[#bits + 1] = b.buy > 0 and (FT.C("down", FT.Num(b.buy)) .. " " .. FT.ItemText(b.id, 22))
                    or (FT.ItemText(b.id, 22) .. " " .. FT.C("up", L["(you have them)"]))
            end
            lines[#lines + 1] = FT.C("muted", L["Buy at a vendor for this part:"] .. " ") .. table.concat(bits, FT.C("dim", "  ·  "))
        end
        if sec.train or lines[1] then
            blocks[#blocks + 1] = { kind = "box", icon = MAP,
                title = sec.train and (FT.C("accent", L["Before you start"]) .. "  " .. ((L[sec.train.what] or sec.train.what):gsub(" only from these", " only from the trainer below")))
                    or FT.C("accent", L["Before you start"]),
                lines = lines }
        end
        for _, x in ipairs(sec.rows) do
            if x.kind == "go" then
                blocks[#blocks + 1] = { kind = "note", left = string.format(L["at %d"], x.skill), icon = MAP,
                    title = (L[x.what] or x.what) .. (x.where ~= "" and (FT.C("dim", "  ·  ") .. x.where) or ""),
                    onEnter = tipFn and function(f) tipFn(f, x) end }
            elseif x.kind == "learn" then
                local where = x.src and FT.Craft.LearnText({ src = x.src }) or nil
                if not where or where:find(L["not in Wolf's sources yet"], 1, true) then where = x.how and (L[x.how] or x.how) or "" end
                -- (Update 104, full Wolf) the recipe in your bags: Learn it, one click
                local act = (not plan.key or plan.key == FT.charKey) and T.LearnAct(plan.prof, x.name) or nil
                blocks[#blocks + 1] = { kind = "card", left = "", item = x.icon,
                    title = FT.C("accent", L["Learn"]) .. "  " .. (L[x.name] or x.name), lines = { where },
                    right = x.src and x.src.ah and money(x.src.ah.price) or "", act = act,
                    onEnter = tipFn and function(f) tipFn(f, x) end }
            elseif x.kind == "step" then
                local r, st = x.row, x.row.st
                local mats = {}
                for _, m in ipairs(x.mats) do mats[#mats + 1] = MatText(m) end
                local tip = FT.Level.Tip(plan.prof, st)
                local alt = FT.Level.Instead(plan.prof, st)[1]
                if alt then
                    tip = (tip and (tip .. "  ") or "") .. string.format(L["Instead: %s x%d (%d-%d)."], L[alt.name] or alt.name, alt.crafts, alt.from, alt.to)
                end
                if r.better then
                    tip = (tip and (tip .. "  ") or "") .. FT.C("up", string.format(L["Cheaper today: %s saves %s."],
                        L[r.better.st.name] or r.better.st.name, money(r.better.saves)))
                end
                blocks[#blocks + 1] = { kind = "card", left = string.format("%d-%d", r.from, r.to or st.to),
                    item = st.output and st.output > 0 and st.output or (st.mats[1] and st.mats[1].id),
                    -- (Update 100) a step made for later: only what's still short (none: you hold enough)
                    title = (L[st.name] or st.name) .. (x.makeN == 0 and FT.C("up", "  " .. L["you hold enough for later"])
                        or FT.C("dim", "  x" .. FT.Num(x.makeN or r.crafts) .. (x.makeN and ("  " .. L["for later steps"]) or ""))),
                    lines = { table.concat(mats, FT.C("dim", "  ·  ")) }, tip = tip,
                    right = x.cost > 0 and money(x.cost) or FT.C("up", L["have it all"]),
                    -- (Update 101) Make: the route of the character you're on (or from 1, on it). (Update 104, full Wolf)
                    -- its recipe in your bags, not learned yet: Learn it first
                    act = (not plan.key or plan.key == FT.charKey)
                        and (T.LearnAct(plan.prof, st.name) or T.MakeAct({ name = st.name, prof = plan.prof, output = st.output }, x.makeN or r.crafts)) or nil,
                    -- (Update 105) what it's made at, by the button; the card itself opens the profession at it
                    actNote = FT.CraftNeedsText and FT.CraftNeedsText(st.name, plan.prof, st.how),
                    onClick = (not plan.key or plan.key == FT.charKey) and function(button, f)
                        if button == "RightButton" and FT.Link and st.output and st.output > 0 then
                            return FT.Link.ItemClick(st.output, button, f)
                        end
                        FT.OpenRecipeInGame({ name = st.name, prof = plan.prof })
                    end or nil,
                    onEnter = tipFn and function(f) tipFn(f, x) end }
            end
        end
    end
    return blocks
end

local function BuildPlans(p)
    PlanView(p, "level", {
        { key = "name", title = L["Recipe"], width = "fill", make = NameCell, cellHeight = 26 },
        { key = "color", title = L["Colour"], width = 70 },
        { key = "rank", title = L["Skill"], width = 56, justify = "RIGHT" },
        { key = "net", title = L["A craft"], width = 90, justify = "RIGHT",
            tip = L["What one craft costs you once what it makes is sold (green: it pays for itself)."] },
        { key = "point", title = L["A point"], width = 90, justify = "RIGHT",
            tip = L["What a skill point costs: a craft over the chance it gives one (orange always, yellow 3 in 4, green 1 in 4)."] },
    }, function(row, x)
        local c = row.cells.name
        c.icon:SetItem(x.r.output)
        c.text:SetText(FT.ItemText(x.r.output, 32) .. FT.C("dim", "  " .. ProfName(x.prof)))
        local dc = DIFF_COLOR[x.diff]
        row.cells.color:SetText(dc and ("|cff" .. dc[1] .. L[dc[2]] .. "|r") or "")
        row.cells.rank:SetText(x.rank and FT.Num(x.rank) or FT.C("dim", "—"))
        row.cells.net:SetText(Net(x.net))
        row.cells.point:SetText(Net(x.perPoint))
    end, function(row, x)
        UI.TipItem(row, x.r.output)
        GameTooltip:AddLine(" ")
        UI.TipWords(string.format(L["Materials %s, what it makes sells for %s"], FT.Money(math.floor(x.e.cost), "short"),
            FT.Money(math.floor(x.e.revenue or 0), "short")), true)
        GameTooltip:AddLine(L["The colour is as of when you last opened the profession window: open it again as you level."], 0.6, 0.62, 0.66, true)
        GameTooltip:AddLine(L["Click: the recipe."], 0.6, 0.62, 0.66, true)
        GameTooltip:Show()
    end, L["Open your profession window once: Wolf reads there which recipes still give a point."])

    -- (Update 69) the route to 300 for one profession (FT.Level, Extra/Logic4.lua). (Update 84) one checklist, top to
    -- bottom: each step with its materials under it (what you hold counted in), and a line to learn a recipe right
    -- before the step that needs it
    local function TwoLines(row)
        local f = CreateFrame("Frame", nil, row)
        f:SetHeight(42)
        f.icon = UI.Icon(f, 22)
        f.icon:SetPoint("TOPLEFT", 0, -3)
        f.text = UI.Text(f, 12, "text")
        f.text:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 0)
        f.text:SetPoint("RIGHT", 0, 0)
        f.sub = UI.Text(f, 11, "dim")
        f.sub:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -4)
        f.sub:SetPoint("RIGHT", 0, 0)
        return f
    end
    -- (89.12) a step's line: how its materials stand (each has its own row below)
    local function StepSum(x)
        local missing, make = 0, 0
        for _, m in ipairs(x.mats) do
            if m.make and m.make > 0 then make = make + 1 end
            for _, pt in ipairs(m.parts or {}) do if (pt.buy or 0) > 0 then missing = missing + 1 end end
            if m.make == nil and (m.buy or 0) > 0 then missing = missing + 1 end
        end
        if missing == 0 and make == 0 then return FT.C("up", L["you have everything for it"]) end
        local bits = {}
        if missing > 0 then bits[#bits + 1] = FT.C("down", string.format(missing == 1 and L["%d material missing"] or L["%d materials missing"], missing)) end
        if make > 0 then bits[#bits + 1] = FT.C("accent", string.format(L["%d to make more of"], make)) end
        return table.concat(bits, FT.C("dim", "  ·  "))
    end
    local rf = PlanView(p, "route", {
        { key = "skill", title = L["Skill"], width = 74 },
        { key = "name", title = L["Step"], width = "fill", make = TwoLines, cellHeight = 42 },
        { key = "crafts", title = L["Crafts"], width = 56, justify = "RIGHT" },
        { key = "cost", title = L["To get"], width = 96, justify = "RIGHT",
            tip = L["What you still have to buy for this step at today's prices (the auction house, or a vendor), after what you hold."] },
    }, function(row, x)
        local c = row.cells.name
        if x.kind == "go" then
            -- (89.14, Jay) where to go before this: the guide's note, your side's trainers or vendors
            row.cells.skill:SetText(FT.C("accent", string.format(L["at %d"], x.skill)))
            c.icon:SetIcon("Interface\\Icons\\INV_Misc_Map_01")
            UI.FitBits(c.text, FT.C("accent", L[x.what] or x.what))
            UI.FitBits(c.sub, x.where ~= "" and x.where or "")
            row.cells.crafts:SetText("")
            row.cells.cost:SetText("")
            return
        end
        if x.kind == "need" then
            -- (89.12, Jay: "for some of the crafts it's not showing the other vendor reagent - Crimson Silk Vest shows
            -- only dye and silk cloth, not the thread") a step's materials crowded onto one line lost the last ones:
            -- each its own row under its step - what it takes, what you have, what's missing
            local m = x.m
            row.cells.skill:SetText("")
            c.icon:SetItem(m.id)
            local indent = x.depth > 0 and "      " or "   "
            UI.FitBits(c.text, indent .. FT.ItemText(m.id, 30) .. FT.C("dim", "  x" .. FT.Num(m.need))
                .. ((m.via == "vendor" or m.via == "vendor~") and FT.C("dim", "  ·  " .. L["vendor"]) or "")
                .. (x.depth > 0 and FT.C("dim", "  ·  " .. string.format(L["for the %s to make"], FT.ItemText(x.forId, 22))) or ""))
            local had = (m.have or 0) + (m.got or 0)
            local line
            if m.make and m.make > 0 then
                line = string.format(L["have %s"], FT.Num(had)) .. FT.C("dim", "  ·  ")
                    .. FT.C("accent", string.format(L["make %s more (below: what they take)"], FT.Num(m.make)))
            elseif m.made then
                line = FT.C("dim", L["made earlier in the route"])
            elseif (m.buy or 0) == 0 then
                line = FT.C("up", string.format(L["have %s: all of it"], FT.Num(m.have or 0)))
            else
                line = string.format(L["have %s"], FT.Num(m.have or 0)) .. FT.C("dim", "  ·  ")
                    .. FT.C("down", string.format(L["missing %s"], FT.Num(m.buy)))
            end
            UI.FitBits(c.sub, indent .. line)
            row.cells.crafts:SetText("")
            row.cells.cost:SetText((m.cost and m.cost > 0) and FT.C("dim", FT.Money(math.floor(m.cost + 0.5), "short")) or "")
            return
        end
        if x.kind == "mat" then
            -- (Update 85, Jay) Everything: one material, the whole route's worth
            row.cells.skill:SetText(FT.Num(x.need))
            c.icon:SetItem(x.id)
            UI.FitBits(c.text, FT.ItemText(x.id, 34) .. ((x.via == "vendor" or x.via == "vendor~") and FT.C("dim", "  ·  " .. L["vendor"]) or ""))
            local bits = {}
            if x.buy == 0 then bits[#bits + 1] = FT.C("up", L["you hold all of it"])
            else
                bits[#bits + 1] = string.format(L["you hold %s"], FT.Num(x.have))
                bits[#bits + 1] = FT.C("down", string.format(L["missing %s"], FT.Num(x.buy)))
                    .. (x.unit and FT.C("dim", " " .. string.format(L["at %s"], FT.Money(math.floor(x.unit + 0.5), "short"))) or "")
            end
            bits[#bits + 1] = FT.C("dim", string.format(x.steps == 1 and L["%d step"] or L["%d steps"], x.steps))
            UI.FitBits(c.sub, table.concat(bits, FT.C("dim", "  ·  ")))
            row.cells.crafts:SetText(x.have > 0 and FT.Num(x.have) or FT.C("dim", "0"))
            row.cells.cost:SetText(x.buy == 0 and FT.C("up", L["have it all"]) or (x.cost > 0 and FT.Money(math.floor(x.cost + 0.5), "short"))
                or FT.C("dim", L["no price yet"]))
            return
        end
        if x.kind == "learn" then
            row.cells.skill:SetText("")
            c.icon:SetItem(x.icon)
            UI.FitBits(c.text, FT.C("accent", L["Learn"]) .. "  " .. (L[x.name] or x.name))
            local where = x.src and FT.Craft.LearnText({ src = x.src }) or nil
            if not where or where:find(L["not in Wolf's sources yet"], 1, true) then where = x.how and (L[x.how] or x.how) or "" end
            UI.FitBits(c.sub, where)
            row.cells.crafts:SetText("")
            row.cells.cost:SetText(x.src and x.src.ah and FT.Money(x.src.ah.price, "short") or "")
            return
        end
        local r, st = x.row, x.row.st
        row.cells.skill:SetText(string.format("%d-%d", r.from, r.to or st.to))
        c.icon:SetItem(st.output and st.output > 0 and st.output or (st.mats[1] and st.mats[1].id))
        local tag
        if r.better then
            tag = FT.C("up", string.format(L["cheaper today: %s saves %s"], L[r.better.st.name] or r.better.st.name,
                FT.Money(math.floor(r.better.saves + 0.5), "short")))
        elseif r.back and r.back > 0 then
            tag = FT.C("up", string.format(L["sells back %s"], FT.Money(math.floor(r.back + 0.5), "short")))
        end
        UI.FitBits(c.text, (st.output and st.output > 0 and FT.ItemText(st.output, 32) or L[st.name] or st.name)
            .. (tag and (FT.C("dim", "  ·  ") .. tag) or ""))
        UI.FitBits(c.sub, StepSum(x))
        row.cells.crafts:SetText(FT.Num(x.makeN or r.crafts)) -- (Update 100: made for later, only what's short)
        row.cells.cost:SetText(x.cost > 0 and FT.Money(math.floor(x.cost + 0.5), "short") or FT.C("up", L["have it all"]))
    end, function(row, x)
        if x.kind == "go" then
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(string.format(L["At %d"], x.skill), 1, 0.82, 0.3)
            GameTooltip:AddLine(L[x.what] or x.what, 1, 1, 1, true)
            if x.where ~= "" then UI.TipWords(x.where, true) end
            GameTooltip:AddLine(L["From the leveling guide: do this before the step below."], 0.6, 0.62, 0.66, true)
            GameTooltip:Show()
            return
        end
        if x.kind == "need" then
            local m = x.m
            UI.TipItem(row, m.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["This step takes"], FT.Num(m.need), 0.6, 0.64, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine(L["You hold"], FT.Num(m.have or 0), 0.6, 0.64, 0.7, 1, 1, 1)
            if (m.got or 0) > 0 then GameTooltip:AddDoubleLine(L["Made by the steps before"], FT.Num(m.got), 0.6, 0.64, 0.7, 1, 1, 1) end
            if m.make and m.make > 0 then
                GameTooltip:AddDoubleLine(L["To make"], FT.Num(m.make), 0.6, 0.64, 0.7, 1, 0.82, 0.3)
                GameTooltip:AddLine(L["The steps before don't make enough of it for this one: make the rest with the recipe the route uses (it gives no points now) - what they take is listed under it."], 0.95, 0.8, 0.4, true)
            elseif (m.buy or 0) > 0 then
                GameTooltip:AddDoubleLine(L["Missing"], FT.Num(m.buy) .. (m.cost and ("  " .. FT.Money(math.floor(m.cost + 0.5), "short")) or ""), 0.6, 0.64, 0.7, 1, 0.4, 0.4)
            end
            GameTooltip:AddLine(L["What you hold counts from the top step down: an earlier step uses it first."], 0.6, 0.62, 0.66, true)
            GameTooltip:Show()
            return
        end
        if x.kind == "mat" then
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["The route takes"], FT.Num(x.need), 0.6, 0.64, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine(L["You hold"], FT.Num(x.have), 0.6, 0.64, 0.7, 1, 1, 1)
            GameTooltip:AddDoubleLine(L["Missing"], FT.Num(x.buy) .. (x.cost > 0 and ("  " .. FT.Money(math.floor(x.cost + 0.5), "short")) or ""), 0.6, 0.64, 0.7, 1, 1, 1)
            GameTooltip:Show()
            return
        end
        if x.kind == "learn" then
            if x.icon then UI.TipItem(row, x.icon) else GameTooltip:SetOwner(row, "ANCHOR_RIGHT") end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format(L["Learn %s"], L[x.name] or x.name), 1, 1, 1)
            if x.src then UI.TipWords(FT.Craft.LearnText({ src = x.src }), true) end
            if x.src and x.src.ah and (x.src.ah.listed or 0) > 0 then
                GameTooltip:AddLine(L["On the auction house now: buying it there can beat the trip to the vendor."], 0.4, 0.9, 0.4, true)
            end
            GameTooltip:Show()
            return
        end
        local r, st = x.row, x.row.st
        if st.output and st.output > 0 then UI.TipItem(row, st.output) else
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(L[st.name] or st.name, 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        UI.TipWords(string.format(L["%d-%d: %d crafts"], r.from, r.to or st.to, r.crafts), true)
        local function TipMat(m, indent)
            local had = (m.have or 0) + (m.got or 0)
            local right = (m.make and m.make > 0) and (string.format(L["have %s"], FT.Num(had)) .. "  " .. FT.C("accent", string.format(L["make %s"], FT.Num(m.make))))
                or m.made and FT.C("dim", L["made earlier in the route"]) or (m.buy or 0) == 0 and FT.C("up", L["have them"])
                or (string.format(L["have %s"], FT.Num(m.have or 0)) .. "  " .. FT.C("down", string.format(L["missing %s"], FT.Num(m.buy)))
                    .. (m.cost and ("  " .. FT.Money(math.floor(m.cost + 0.5), "short")) or ""))
            GameTooltip:AddDoubleLine((indent and "   " or "") .. FT.Num(m.need) .. " " .. FT.ItemText(m.id, 30), right, 0.85, 0.87, 0.9, 1, 1, 1)
            for _, pt in ipairs(m.parts or {}) do TipMat(pt, true) end
        end
        for _, m in ipairs(x.mats) do TipMat(m) end
        local short
        for _, m in ipairs(x.mats) do if m.make and m.make > 0 then short = true end end
        if short then
            GameTooltip:AddLine(L["The steps before don't make enough of it for this one: make the rest with the recipe the route uses (it gives no points now) - its materials are counted in."], 0.95, 0.8, 0.4, true)
        end
        if r.back and r.back > 0 then
            GameTooltip:AddLine(string.format(L["What it makes sells for about %s after the cut: that comes off its cost."], FT.Money(math.floor(r.back), "short")), 0.4, 0.9, 0.4, true)
        end
        local b = r.better
        if b then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format(L["Cheaper today, %d-%d: %s x%d - %s instead of %s. Learned from: %s"], b.from, b.to,
                L[b.st.name] or b.st.name, b.crafts, FT.Money(math.floor(b.cost), "short"), FT.Money(math.floor(b.cost + b.saves), "short"), b.st.how), 0.4, 0.9, 0.4, true)
        end
        GameTooltip:Show()
    end, L["No route for this profession."], 46)
    -- (Update 90, Jay: "recreating wow-professions into our own system with our own skin") Steps as the guide lays
    -- them out: rank sections, what to do before each, a card a step; Everything stays the list
    rf.guide = UI.Guide(rf)
    rf.guide:SetPoint("TOPLEFT", 1, -1)
    rf.guide:SetPoint("BOTTOMRIGHT", -1, 4)
    rf.guide:Hide()
    rf.shop = UI.Button(p, L["Shopping list"], 10, 22, "default", function()
        FT.Shop.Click(rf.shop, L["Wolf: Level it up"], FT.Level and FT.Level.ShoppingAll(T.routePlan) or {})
    end)
    rf.shop:FitText(22)
    rf.shop:SetPoint("BOTTOMRIGHT", -10, 8)
    rf.shop:SetTip(L["Shopping list"], L["What the route still needs that you don't hold (bags and bank) and doesn't make on the way - the materials for anything it doesn't make enough of included - and the recipes it needs that the auction house has: on the auction house tab's Buy list, first, each with how many and the most to pay (30% over today's price), counting down as you buy. With Auctionator installed, it's an Auctionator shopping list too. Vendor materials aren't on it: Everything shows them."])
    rf.shop:Hide()
    -- (Update 72) whose route, and which way: the guide, the cheapest today, a trainer's recipes only, the least gold
    -- out of pocket - above the route
    rf:ClearAllPoints()
    rf:SetPoint("TOPLEFT", 8, -100)
    rf:SetPoint("BOTTOMRIGHT", -8, 34)
    local ctrl = CreateFrame("Frame", nil, p)
    ctrl:SetPoint("TOPLEFT", 8, -70)
    ctrl:SetPoint("TOPRIGHT", -8, -70)
    ctrl:SetHeight(24)
    ctrl:Hide()
    rf.ctrl = ctrl
    ctrl.forLabel = UI.Text(ctrl, 12, "muted")
    ctrl.forLabel:SetPoint("LEFT", 2, 0)
    ctrl.forLabel:SetText(L["For"])
    ctrl.who = UI.Dropdown(ctrl, 170, {}, function(v) state.routeFor = v; T.RefreshPlan() end)
    ctrl.who:SetPoint("LEFT", ctrl.forLabel, "RIGHT", 8, 0)
    ctrl.way = UI.Segmented(ctrl, { { "guide", L["The guide"] }, { "cheap", L["Cheapest today"] }, { "trainer", L["Trainer recipes only"] },
        { "back", L["Least gold out"] } }, function(v) state.routeWay = v; T.RefreshPlan() end, 22)
    ctrl.way:SetPoint("LEFT", ctrl.who, "RIGHT", 16, 0)
    ctrl.way:SetValue(state.routeWay or "guide")
    -- (Update 85, Jay) the steps, or everything the route takes at once
    ctrl.show = UI.Segmented(ctrl, { { "steps", L["Steps"], tip = L["The route step by step: what to craft at each skill level."] },
        { "all", L["Everything"], tip = L["What the whole route takes at once: every material to buy."] } }, function(v) state.routeShow = v; T.RefreshPlan() end, 22)
    ctrl.show:SetPoint("RIGHT", 0, 0)
    ctrl.show:SetValue(state.routeShow or "steps")
    -- (89.7, Jay: "pick what level you want to go") the skill to stop at: 300 unless you type another
    -- (89.9, Jay: "changing the number doesn't seem to change the list or do anything") it only took on Enter: now
    -- the route follows as you type (a moment after the last key), and when you click away
    local function TakeTo(t)
        local n = tonumber(t)
        local was = state.routeTo
        state.routeTo = (n and n >= 2 and n < 300) and math.floor(n) or nil
        if state.routeTo ~= was then T.RefreshPlan() end
    end
    ctrl.to = UI.Input(ctrl, 48, 22, "300", function(t)
        FT.Debounce("levelTo", 0.6, function() TakeTo(t) end)
    end, function(t) TakeTo(t) end)
    ctrl.to:SetNumeric(true)
    ctrl.to:SetMaxLetters(3)
    ctrl.to:SetPoint("RIGHT", ctrl.show, "LEFT", -14, 0)
    ctrl.to:HookScript("OnEditFocusLost", function(self) TakeTo(self:GetText()) end)
    ctrl.toLabel = UI.Text(ctrl, 12, "muted", "RIGHT")
    ctrl.toLabel:SetPoint("RIGHT", ctrl.to, "LEFT", -6, 0)
    ctrl.toLabel:SetText(L["Up to"])
    rf.foot:ClearAllPoints()
    rf.foot:SetPoint("BOTTOMLEFT", 12, 12)
    rf.foot:SetPoint("RIGHT", rf.shop, "LEFT", -12, 0)

    local lf = PlanView(p, "learn", {
        { key = "name", title = L["Recipe"], width = "fill", make = NameCell, cellHeight = 26 },
        { key = "profit", title = L["Profit"], width = 86, justify = "RIGHT" },
        { key = "sells", title = L["Sells"], width = 70, justify = "RIGHT" },
        { key = "how", title = L["Where to get it"], width = 250 + 20 * (tonumber(FT.S and FT.S.textSize) or 0) },
        { key = "back", title = L["Pays back"], width = 76, justify = "RIGHT",
            tip = L["How many crafts pay for the recipe at its auction house price."] },
    }, function(row, x)
        local c = row.cells.name
        c.icon:SetItem(x.r.output)
        c.text:SetText(FT.ItemText(x.r.output, 30) .. FT.C("dim", "  " .. ProfName(x.r.prof)))
        row.cells.profit:SetText(FT.C("up", "+" .. FT.Money(math.floor(x.e.profit), "short")))
        row.cells.sells:SetText(string.format(L["%s/d"], x.perDay >= 10 and FT.Num(math.floor(x.perDay + 0.5)) or string.format("%.1f", x.perDay)))
        UI.FitBits(row.cells.how, FT.Craft.LearnText(x))
        row.cells.back:SetText(x.payback and string.format(L["%d crafts"], x.payback) or FT.C("dim", "—"))
    end, function(row, x)
        UI.TipItem(row, x.r.output)
        GameTooltip:AddLine(" ")
        UI.TipWords(string.format(L["Costs %s to make, sells for %s after the cut"], FT.Money(math.floor(x.e.cost), "short"),
            FT.Money(math.floor(x.e.revenue), "short")), true)
        UI.TipWords(FT.Craft.LearnText(x), true)
        GameTooltip:AddLine(L["Click: its materials and what it makes, on the right."], 0.6, 0.62, 0.66, true)
        GameTooltip:Show()
    end, L["Nothing worth learning for your professions right now (or Wolf hasn't seen them yet: open a profession window once)."])
    -- (Update 83) beside the recipe panel, like the recipes you know
    lf:ClearAllPoints()
    lf:SetPoint("TOPLEFT", 8, -70)
    lf:SetPoint("BOTTOMRIGHT", -(DETAIL_W + 16), 34)
end

function T.RefreshPlan()
    local v = state.view
    local f = planViews[v]
    local routeShown = v == "level" and planViews.route and planViews.route:IsShown()
    if not (f and (f:IsShown() or routeShown)) then return end
    if v == "level" then
        local prof = state.prof
        if prof == "all" and FT.Level then
            -- the next to level: the one you're on's lowest under 300, else any of your characters'
            local best
            for _, set in ipairs({ FT.Me and FT.Me.MyProfs() or {}, FT.Me and FT.Me.Profs() or {} }) do
                for k, n in pairs(set) do
                    if n < 300 and FT.Level.HasRoute(k) and (not best or n < best[2]) then best = { k, n } end
                end
                if best then break end
            end
            prof = best and best[1]
        end
        local route = planViews.route
        if prof and FT.Level and FT.Level.HasRoute(prof) then
            -- (Update 69) the route to 300 from your skill. (Update 72) for whichever of your characters you pick
            -- (the one you're on, or the next one to level), the way you pick
            f:Hide(); f.foot:Hide()
            route:Show(); route.foot:Show(); route.shop:Show(); route.ctrl:Show()
            local who = FT.Level.Who(prof)
            local opts, pickKey, pickSkill = {}, nil, nil
            for _, c in ipairs(who) do
                opts[#opts + 1] = { c.key, string.format("%s  %d", c.name, c.skill) }
                if c.key == state.routeFor then pickKey, pickSkill = c.key, c.skill end
            end
            if not pickKey and who[1] then pickKey, pickSkill = who[1].key, who[1].skill end
            opts[#opts + 1] = { "new", L["Starting from 1"] }
            if state.routeFor == "new" then pickKey, pickSkill = nil, 1 end
            route.ctrl.who:SetOptions(opts)
            route.ctrl.who:SetValue(pickKey or "new")
            local way = state.routeWay or "guide"
            route.ctrl.way:SetValue(way)
            local plan = FT.Level.PlanWay(prof, way, pickSkill or 1, pickKey, state.routeTo)
            if not route.ctrl.to:HasFocus() then route.ctrl.to:SetText(state.routeTo and tostring(state.routeTo) or "") end
            T.routePlan, T.routeProf, T.routeCtrl, T.routeView = plan, prof, route.ctrl, route
            -- (Update 84) one checklist and one total: what's left to buy, after what you hold
            local check = FT.Level.Checklist(plan)
            -- (Update 85) Steps, or Everything: each material once
            local all = state.routeShow == "all"
            route.ctrl.show:SetValue(all and "all" or "steps")
            local hc = route.head and route.head.cells
            if hc then
                hc.skill.text:SetText(all and L["Takes"] or L["Skill"])
                hc.name.text:SetText(all and L["Material"] or L["Step"])
                hc.crafts.text:SetText(all and L["You hold"] or L["Crafts"])
            end
            -- (89.12) Steps: each step, then a row for each of its materials (and what crafts still to make take)
            local rows = {}
            if not all then
                for _, x in ipairs(check and check.rows or {}) do
                    rows[#rows + 1] = x
                    if x.kind == "step" then
                        for _, m in ipairs(x.mats) do
                            rows[#rows + 1] = { kind = "need", m = m, id = m.id, depth = 0, step = x }
                            for _, pt in ipairs(m.parts or {}) do
                                rows[#rows + 1] = { kind = "need", m = pt, id = pt.id, depth = 1, forId = m.id, step = x }
                            end
                        end
                    end
                end
            end
            route.list:SetItems(all and FT.Level.Everything(check) or rows, T.routeShowWas == all)
            -- (Update 90) Steps: the guide view; Everything: the list
            route.head:SetShown(all)
            route.list:SetShown(all)
            route.guide:SetShown(not all)
            if not all then route.guide:SetBlocks(T.GuideBlocks(plan, check, route), T.routeGuideFor == prof) end
            T.routeGuideFor = prof
            T.routeShowWas = all
            local skill = plan and plan.skill or 1
            local money = function(v) return FT.Money(math.floor((v or 0) + 0.5), "gold") end
            local line = string.format(L["%d to %d: %s to buy"], skill, plan and plan.to or 300, money(check and check.total))
            if check and check.all > check.total + 1 then
                line = line .. FT.C("dim", "  ·  " .. string.format(L["you hold %s of it"], money(check.all - check.total)))
            end
            if plan and way == "guide" and plan.best < plan.total - 1 then
                line = line .. FT.C("up", "  ·  " .. string.format(L["%s less with today's cheaper steps"], money(plan.total - plan.best)))
            elseif plan and way == "back" and (plan.back or 0) > 0 then
                line = line .. FT.C("up", "  ·  " .. string.format(L["%s back selling what you make"], money(plan.back)))
            end
            local learn = 0
            for _, x in ipairs(check and check.rows or {}) do if x.kind == "learn" then learn = learn + 1 end end
            if learn > 0 then line = line .. FT.C("accent", "  ·  " .. string.format(learn == 1 and L["%d recipe to learn"] or L["%d recipes to learn"], learn)) end
            UI.FitBits(summary, line)
            local how = way == "cheap" and L["Each stretch on the cheapest recipe today (orange: its recipe has to be found)"]
                or way == "trainer" and L["Only recipes a trainer teaches or you already know"]
                or way == "back" and L["Each stretch on what costs least once what you make is sold"]
                or L["The guide's path, with today's cheaper steps"]
            -- (89.10) the counts carry spare crafts: said where the route is explained
            UI.FitBits(route.foot, ProfName(prof) .. FT.C("dim", "  ·  ") .. how .. FT.C("dim", "  ·  ")
                .. L["with spare crafts: enough 9 times in 10"] .. FT.C("dim", "  ·  ") .. L["Routes: wow-professions.com, Wowhead"])
            return
        end
        if route then route:Hide(); route.foot:Hide(); route.shop:Hide(); route.ctrl:Hide() end
        f = planViews.level
        f:Show()
        local rows = FT.Craft.LevelUp(state.prof)
        f.list:SetItems(rows or {}, true)
        local bits = {}
        for k, n in pairs(FT.Me and FT.Me.MyProfs() or {}) do bits[#bits + 1] = ProfName(k) .. " " .. n end
        table.sort(bits)
        UI.FitBits(summary, #bits > 0 and table.concat(bits, "  ·  ") or "")
        f.foot:SetText(L["The cheapest point first. Orange: always a point · yellow: 3 in 4 · green: 1 in 4."])
    else
        local rows = FT.Craft.WorthLearning(state.prof)
        f.list:SetItems(rows, true)
        UI.FitBits(summary, string.format(L["%d recipes worth learning"], #rows))
        f.foot:SetText(L["Recipes none of your characters know, for professions they have, that make a profit and sell a day or more."])
    end
    f.foot:Show()
end

function T.View() return state.view end

function T.SetView(view)
    -- (Update 85) Mass craft lives in Make gold now: the old way there still gets there
    if view == "queue" then return FT.ShowSub("make", "mass") end
    state.view = view
    if T.viewSeg then T.viewSeg:SetValue(view == "learn" and "recipes" or view) end
    -- (Update 126) Make's bar follows: Level, or Craft
    if FT.GroupShows then FT.GroupShows("make", view == "level" and "level" or "craft") end
    local profit = view == "recipes" or view == "learn"
    if T.knowSeg then
        T.knowSeg:SetShown(profit)
        T.knowSeg:SetValue(view == "learn" and "all" or "known")
        if summary then
            summary:ClearAllPoints()
            summary:SetPoint("LEFT", profit and T.knowSeg or T.makeBar, "RIGHT", 14, 0)
            summary:SetPoint("RIGHT", charDD, "LEFT", -16, 0)
        end
    end
    local q = view == "queue"
    local plan = view == "level" or view == "learn"
    if T.tablePanel then T.tablePanel:SetShown(view == "recipes") end
    -- (Update 83) the recipe's materials and total stay on the right for every recipe, known or not
    if detail then detail:SetShown(profit) end
    for k, f in pairs(planViews) do
        f:SetShown(k == view)
        f.foot:SetShown(k == view)
        if f.shop then f.shop:SetShown(false) end
        if f.ctrl then f.ctrl:SetShown(false) end
    end
    if T.bar then T.bar:SetShown(not q) end
    for _, x in ipairs(T.bar2Filters or {}) do x:SetShown(view == "recipes") end
    -- (Update 72) the summary takes the room the recipe filters leave
    if summary and charDD then
        summary:SetPoint("RIGHT", view == "recipes" and charDD or summary:GetParent(), view == "recipes" and "LEFT" or "RIGHT", view == "recipes" and -16 or 0, 0)
    end
    if q then T.RefreshQueue() elseif plan then UpdateFilters(); T.RefreshPlan() else T.Refresh() end
end

FT.On("FT_QUEUE_CHANGED", function()
    T.UpdateQueueButton()
    T.RefreshQueue()
end)
-- the bags changed (bought, crafted): what is left to buy follows
FT.On("BAG_UPDATE_DELAYED", function() FT.Debounce("queueBags", 1, T.RefreshQueue) end)
-- (89.13) Level it up follows your bags too: what you bought shows as held
FT.On("BAG_UPDATE_DELAYED", function()
    FT.Debounce("routeBags", 1, function() if T.routeView and T.routeView:IsShown() then T.RefreshPlan() end end)
end)

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
function T.Build(p)
    page = p
    BuildToolbar(p)
    BuildTable(p)
    BuildDetail(p)
    BuildPlans(p)
end

---------------------------------------------------------------------------
-- (Update 85, Jay) Mass craft: its own section of Make gold, after Invest
---------------------------------------------------------------------------
local M = {}
FT.Tabs.mass = M
T.Mass = M
function M.Build(p)
    M.page = p
    M.bar = UI.GroupBar(p, "make")
    M.bar:SetPoint("TOPLEFT", 12, -8)
    M.sub = UI.Text(p, 11, "dim")
    M.sub:SetPoint("LEFT", M.bar, "RIGHT", 14, 0)
    M.sub:SetPoint("RIGHT", p, "RIGHT", -280, 0)
    if M.sub.SetWordWrap then M.sub:SetWordWrap(false) end
    -- (once: a second build would leave the first one's card behind it)
    if not queueView then BuildQueue(p, -72) end
    queueView:Show()
end
function M.OnShow()
    if queueView then queueView:Show() end
    T.RefreshQueue()
end

function T.Select(key)
    state.selected = key
    if list then
        list:Refresh()
        for i, x in ipairs(list.items) do
            if x.r.key == key then
                list:ScrollTo(i)
                break
            end
        end
    end
    T.ShowDetail()
    -- with the auction house open what it makes is searched now
    if detail and detail.r then FT.Scanner.LiveNow(detail.r.output) end
end

function T.Refresh()
    if state.view == "queue" then return T.RefreshQueue() end
    if state.view == "level" or state.view == "learn" then UpdateFilters(); return T.RefreshPlan() end
    UpdateFilters()
    T.RefreshList(true)
end

-- kept live at the auction house: what the chosen recipe makes, then its materials in turn - its cost and
-- profit follow the market too
function T.LiveItems()
    local r = detail and detail:IsVisible() and detail.r
    if not r then return nil end
    local list = { r.output }
    for _, id in ipairs(FT.Craft.MarketMaterials(r)) do list[#list + 1] = id end
    return list
end

-- a live price came in (id), or the auction house opened or closed (nil)
function T.OnLive(_, id)
    local r = detail and detail.r
    if not r then return end
    local mine = id == nil or id == r.output
    if not mine then
        for _, rg in ipairs(r.reagents) do
            if rg.itemID == id then mine = true end
        end
    end
    if mine then
        T.ShowDetail(true)
        if list then
            -- its row in the table shows the new cost and profit too
            for _, x in ipairs(list.items) do
                if x.r == r then x.e = FT.Craft.Eval(r) end
            end
            list:Refresh()
        end
    end
end

T.OnShow = T.Refresh

-- (Update 74) the header's search, on this page: the recipes' filter
function T.HeaderFilter(text)
    if not list then return end
    state.search = text or ""
    FT.Debounce("craftSearch", 0.25, function() T.RefreshList() end)
end

-- nothing picked (the tests: the empty panel)
function T.ClearPick()
    state.selected = nil
    T.ShowDetail()
end
