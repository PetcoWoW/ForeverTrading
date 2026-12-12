-- Wolf: Market page - every item with its price and moves, the chart of one item, and three answers
-- under it: the market's health, the price's trend, the call. With no item chosen: the market overview.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.market = T

local state = { filter = "all", cls = "all", sub = "all", sort = "cap", desc = true, search = "", selected = nil, open = nil,
    home = true } -- home: the market overview on the right (v0.43: Market opens on it; "< Market" on an item goes back)

---------------------------------------------------------------------------
-- The auction house's own filters (the Filter popup): required level, usable, not collected, quality
---------------------------------------------------------------------------
local QUALITIES = { 0, 1, 2, 3, 4, 5 }
local filt = { min = nil, max = nil, usable = false, uncollected = false, quality = {} }
local function EveryQuality()
    for _, q in ipairs(QUALITIES) do filt.quality[q] = true end
end
EveryQuality()

-- anything narrowing the list: a level, usable, not collected, or a quality left out
local function FiltersOn()
    local narrowed = filt.min or filt.max or filt.usable or filt.uncollected
    for _, q in ipairs(QUALITIES) do narrowed = narrowed or filt.quality[q] == false end
    return narrowed and true or false
end

-- the list again for a new search or filters (now, or a moment after the last change: typing, ticking): when
-- something narrows it, the names it doesn't know yet are asked for; when nothing does, the open item in sight
local function Requery(delay)
    local function Run()
        T.RefreshList()
        if state.search ~= "" or FiltersOn() then
            T.LoadMissingNames()
        elseif T.ShowSelectedInList then
            T.ShowSelectedInList()
        end
    end
    if delay then FT.Debounce("marketList", delay, Run) else Run() end
end

-- the game's own answers: can this character use it (armor and weapon skills, class); has it the appearance, the
-- toy (each nil where the client doesn't have it)
local CanUse = C_PlayerInfo and C_PlayerInfo.CanUseItem
local HasLook = C_TransmogCollection and C_TransmogCollection.PlayerHasTransmog
local IsToy = C_ToyBox and C_ToyBox.GetToyInfo
local SlotOf = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
-- slots with no appearance to collect
local NO_LOOK = { [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true }

-- collected: true / false; nil when it isn't something to collect (an appearance, a toy)
local function Collected(id)
    if PlayerHasToy and IsToy and IsToy(id) then return PlayerHasToy(id) end
    local slot = HasLook and SlotOf and select(4, SlotOf(id))
    if not slot or NO_LOOK[slot] then return nil end
    local ok, has = pcall(HasLook, id)
    if not ok then return nil end
    return has and true or false
end

-- the "not collected" filter only where the game keeps collections
local function CanCollect()
    return HasLook ~= nil or PlayerHasToy ~= nil
end

-- usable here: not over your level, and not refused by the game (asked only once it has loaded the item)
local function Usable(id, lvl)
    if lvl and lvl > (UnitLevel("player") or 0) then return false end
    if not (CanUse and FT.ItemCached(id)) then return true end
    local ok, usable = pcall(CanUse, id)
    return not (ok and usable == false)
end

-- an item passes the filters (what the game hasn't loaded yet passes the level and usable ones)
local function PassFilters(id)
    local q, lvl = FT.ItemFacts(id)
    if q and filt.quality[q] == false then return false end
    if lvl and ((filt.min and lvl < filt.min) or (filt.max and lvl > filt.max)) then return false end
    if filt.usable and not Usable(id, lvl) then return false end
    return not filt.uncollected or Collected(id) == false
end
local page, list, countText, overview, itemView, center, mats
-- (Update 128, Jay: "Market list item name cut off") wider, so names fit
local LEFT_W = 436

-- the list's categories in the auction house's order, each with a name for a client that doesn't give one;
-- anything else is "Other"
local GetClassInfo = (C_Item and C_Item.GetItemClassInfo) or GetItemClassInfo
local GetSubClassInfo = (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo
local CATEGORIES = {
    { 7, "Trade goods" }, { 0, "Consumables" }, { 9, "Recipes" }, { 5, "Reagents" }, { 4, "Armor" },
    { 2, "Weapons" }, { 15, "Miscellaneous" }, { 1, "Containers" },
}
local CLASSES, CLASS_WORD = {}, {}
for i, c in ipairs(CATEGORIES) do CLASSES[i], CLASS_WORD[c[1]] = c[1], c[2] end

local function ClassName(id)
    local name = GetClassInfo and GetClassInfo(id)
    if name and name ~= "" then return name end
    return L[CLASS_WORD[id] or "Other"]
end

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
-- what your recipes make (their materials show under an item when you open it)
local function RecipeOutputs()
    local made = {}
    for _, recipe in ipairs(FT.Craft.List()) do made[recipe.output] = true end
    return made
end

-- the materials of one craft of the item, as rows under it: each at its cheapest (auction house, vendor,
-- your own craft), with the market's moves when it has them
local function MaterialRows(id)
    local recipe = FT.Craft.Best(id)
    local rows = {}
    for _, part in ipairs(recipe and FT.Craft.Eval(recipe).parts or {}) do
        if part.itemID then
            local m = FT.Market.Row(part.itemID) or {}
            rows[#rows + 1] = { id = part.itemID, child = true, parent = id, qty = part.qty, unit = part.unit,
                source = part.source, price = part.unit or m.price, ch1 = m.ch1, ch7 = m.ch7, spark = m.spark or {} }
        end
    end
    return rows
end

-- the sorts: a row's value for each (missing values go last either way)
local SORTS = {
    cap = function(r) return r.price * (r.qty or 0) end,
    price = function(r) return r.price end,
    ch1 = function(r) return r.ch1 end,
    ch7 = function(r) return r.ch7 end,
    qty = function(r) return r.qty end,
}

-- The sorted list kept for the next draw, until the market, your items, names or the list's choices change
local baseKey, baseRows
local listVersion = 0
local function ListChanged() listVersion = listVersion + 1 end
for _, ev in ipairs({ "FT_MARKET_READY", "FT_LIVE_UPDATED", "FT_WATCH_CHANGED", "FT_OWNED_CHANGED", "FT_INVENTORY_CHANGED",
    "FT_ITEMS_LOADED", "FT_RECIPES_CHANGED", "FT_SETTINGS_CHANGED", "FT_HOUSE_CHANGED", "FT_SCAN_DONE", "FT_PRICES_CHANGED",
    "FT_ITEMS_DROPPED", "FT_DATA_CLEARED" }) do
    FT.On(ev, ListChanged)
end
T.ListChanged = ListChanged
local function BaseKey(rows)
    local q = {}
    for _, k in ipairs(QUALITIES) do q[#q + 1] = filt.quality[k] == false and "0" or "1" end
    return table.concat({ tostring(rows), listVersion, state.filter, tostring(state.cls), tostring(state.sub), state.search or "",
        tostring(state.sort), tostring(state.desc), tostring(filt.min), tostring(filt.max), tostring(filt.usable),
        tostring(filt.uncollected), table.concat(q), tostring(UnitLevel and UnitLevel("player")) }, "|")
end

-- the list's choice above it: which rows it keeps (ctx: what the choice needs, looked up once a list)
local KEEP = {
    fav = function(r) return FT.db.watch[r.id] ~= nil end,
    mine = function(r, ctx) return ctx.mine[r.id] == true end,
    bags = function(r, ctx) return ctx.holdings[r.id] ~= nil end,
    up = function(r) return r.ch1 ~= nil and r.ch1 > 0.001 end,
    down = function(r) return r.ch1 ~= nil and r.ch1 < -0.001 end,
}
-- the lists of everything (all, rising, falling) leave out grey items and white gear unless searched by name
local BROAD = { all = true, up = true, down = true }

-- the category and subcategory chosen in the Filter popup ("other": none of the list's categories)
local function InCategory(r)
    if state.cls == "other" then return not CLASS_WORD[r.cls] end
    if state.cls ~= "all" and r.cls ~= state.cls then return false end
    return state.sub == "all" or r.sub == state.sub
end

-- sorted by the chosen key, ties by id; by name, folded so accents and case don't count
local function SortRows(rows, key, desc)
    local valueOf
    if key == "name" then
        valueOf = function(r) return FT.Fold(FT.Name(r.id) or "~") end
    else
        valueOf = SORTS[key] or SORTS.cap
    end
    UI.SortRows(rows, valueOf, desc, function(r) return r.id end)
end

-- the watchlist by group (yours first, in your order; then by kind), each under a header that folds it
local function ByWatchGroup(rows)
    local groups, order = {}, {}
    for _, r in ipairs(rows) do
        local g, own = FT.Market.GroupOf(r.id)
        local x = groups[g]
        if not x then
            x = { rows = {}, own = own, value = 0 }
            groups[g] = x
            order[#order + 1] = g
        end
        x.rows[#x.rows + 1] = r
        x.value = x.value + (r.price or 0) * FT.Port.Count(r.id)
    end
    local rank = {}
    for i, g in ipairs(FT.Market.WatchGroups()) do rank[g] = i end
    table.sort(order, function(a, b)
        local ra, rb = rank[a] or 1000, rank[b] or 1000
        if ra ~= rb then return ra < rb end
        return a < b
    end)
    state.closed = state.closed or {}
    local out = {}
    for _, g in ipairs(order) do
        local x = groups[g]
        out[#out + 1] = { header = true, id = "group:" .. g, group = g, own = x.own, n = #x.rows, value = x.value }
        if not state.closed[g] then
            for _, r in ipairs(x.rows) do out[#out + 1] = r end
        end
    end
    return out
end

-- every row the list's choices keep, sorted (kept for the next draw while nothing changes)
local function Matching(rows)
    local key = BaseKey(rows)
    if baseKey ~= key or not baseRows then
        local ctx = {
            mine = state.filter == "mine" and RecipeOutputs() or nil,
            holdings = state.filter == "bags" and FT.Port.Holdings() or nil,
        }
        local keep = KEEP[state.filter]
        -- "name" in quotes: that name exactly (not the recipes for it and such); otherwise a part of the name
        local matches = FT.NameMatcher(state.search)
        local filtersOn = FiltersOn()
        local anyKind = state.cls == "all" and state.sub == "all"
        local junkOut = not matches and BROAD[state.filter]
        local kept = {}
        for _, r in ipairs(rows) do
            if (not keep or keep(r, ctx)) and (anyKind or InCategory(r)) and (not filtersOn or PassFilters(r.id))
                and (not matches or matches(r.id)) and not (junkOut and FT.Market.Junk(r)) then
                kept[#kept + 1] = r
            end
        end
        SortRows(kept, state.sort, state.desc)
        baseKey, baseRows = key, kept
    end
    local out = {}
    for i, r in ipairs(baseRows) do out[i] = r end
    return out
end

-- The list to draw and how many items it holds: one opened item alone (its name in the search box, nothing else
-- changed: no look through them all), the watchlist by group, or the rows with My recipes' open item's materials
-- under it
local function Filtered()
    local rows = FT.Market.Rows()
    if not rows then return nil end
    local plain = state.filter == "all" and state.cls == "all" and state.sub == "all" and not FiltersOn()
    if state.only and state.search == state.onlySearch and plain then
        local r = FT.Market.Row(state.only)
        if r then return { r }, 1 end
    end
    state.only = nil
    local out = Matching(rows)
    local count = #out
    if state.filter == "fav" then return ByWatchGroup(out), count end
    if state.filter == "mine" and state.open then
        for i, r in ipairs(out) do
            if r.id == state.open then
                for k, kid in ipairs(MaterialRows(r.id)) do table.insert(out, i + k, kid) end
                break
            end
        end
    end
    return out, count
end

-- Names the game hasn't loaded yet: a search can only find a name it knows. While you search, 80 every quarter
-- second; in the background after login (background), 20 a second until every item on the market has its name -
-- they're kept between sessions, so a search finds "thor" the first time after that.
local loader, loaderQuiet, collecting
function T.LoadMissingNames(background)
    if loader then
        -- a search while the quiet one runs: faster from now on
        if not background and loaderQuiet then loader:Cancel(); loader = nil else return end
    end
    if not background then FT.LoudItems() end
    -- (Update 119, the lag) in the background the items without a name are found a few a frame: 7,000 name lookups
    -- in one frame, 90 seconds after login, were an 80 ms hitch
    if background then
        if collecting then return end
        collecting = true
        local all, missing = FT.Market.Rows() or {}, {}
        FT.Job("names:missing", #all, function(k)
            local r = all[k]
            if r and not FT.Name(r.id) then missing[#missing + 1] = r.id end
        end, function()
            collecting = false
            if not loader then T.AskNames(missing, true) end
        end)
        return
    end
    local missing = {}
    for _, r in ipairs(FT.Market.Rows() or {}) do
        if not FT.Name(r.id) then missing[#missing + 1] = r.id end
    end
    T.AskNames(missing, false)
end
function T.AskNames(missing, background)
    if #missing == 0 then return end
    local i = 1
    local per, every = background and 10 or 80, background and 0.5 or 0.25
    loaderQuiet = background
    loader = FT.Ticker(every, function()
        local stop = i > #missing or (not background and state.search == "" and not FiltersOn())
        if stop then
            loader:Cancel()
            loader = nil
            -- a search stopped early: the rest quietly
            if i <= #missing and not background then C_Timer.After(5, function() T.LoadMissingNames(true) end) end
            return
        end
        if background and InCombatLockdown and InCombatLockdown() then return end
        for k = i, math.min(i + per - 1, #missing) do FT.RequestItem(missing[k], background) end
        i = i + per
    end)
end
-- once the market is known after login, the names it lacks, quietly
local namesAsked = false
FT.On("FT_MARKET_READY", function()
    if namesAsked then return end
    namesAsked = true
    C_Timer.After(90, function() T.LoadMissingNames(true) end)
end)

-- names arrived: the rows on screen show them; a search takes the new matches in now and then
function T.OnItems()
    ListChanged() -- names came in: a search or the name sort can differ
    -- an item opened from elsewhere before the game had its name: now it goes in the search box
    local waiting = state.focusFor
    local name = waiting and state.search == "" and FT.Name(waiting)
    if name then
        state.focusFor = nil
        state.search = '"' .. name .. '"'
        if T.searchBox then T.searchBox:SetValue(state.search) end
        return T.RefreshList()
    end
    if list then list:Refresh() end
    local narrowed = state.search ~= "" or FiltersOn()
    if narrowed then FT.Debounce("marketSearchMore", 1.5, function() T.RefreshList(true) end) end
end

-- a subcategory's name (when the game doesn't say: the fallback, else "#12")
local function SubName(cls, sub, fallback)
    local name = GetSubClassInfo and GetSubClassInfo(cls, sub)
    if name and name ~= "" then return name end
    return fallback or ("#" .. sub)
end

-- the subcategories of the chosen category that are on the market, by name, with how many items each (the
-- choice back to all of them when the one chosen isn't there)
local function UpdateSubs()
    local dd = T.subDD
    if not dd then return end
    local opts = { { "all", L["All subcategories"] } }
    local named = state.cls ~= "all" and state.cls ~= "other"
    local has = { all = true }
    if named then
        local counts = {}
        for _, r in ipairs(FT.Market.Rows() or {}) do
            if r.cls == state.cls and r.sub then counts[r.sub] = (counts[r.sub] or 0) + 1 end
        end
        local subs = {}
        for sub, n in pairs(counts) do subs[#subs + 1] = { sub = sub, name = SubName(state.cls, sub), n = n } end
        table.sort(subs, function(a, b) return a.name < b.name end)
        for _, x in ipairs(subs) do
            opts[#opts + 1] = { x.sub, x.name .. FT.C("dim", "  " .. FT.Num(x.n)) }
            has[x.sub] = true
        end
    end
    dd:SetOptions(opts)
    if not has[state.sub] then state.sub = "all" end
    dd:SetValue(state.sub)
    UI.SetTextColor(dd.label, named and "text" or "dim")
end

-- the chips of what the Filter popup has set: the category (or its subcategory) and "Filters" (level, usable,
-- quality); each × clears its part. The Filter button counts them.
local activeChips = {}
local function ActiveParts()
    local parts = {}
    if state.cls ~= "all" then
        local name = state.cls == "other" and L["Other"] or ClassName(state.cls)
        if state.sub ~= "all" and state.cls ~= "other" then name = SubName(state.cls, state.sub, name) end
        parts[#parts + 1] = { name, function()
            state.cls, state.sub = "all", "all"
            if T.clsDD then T.clsDD:SetValue("all") end
            T.RefreshList()
        end }
    end
    if FiltersOn() then
        parts[#parts + 1] = { L["Filters"], function()
            T.ResetFilters()
            T.SyncFilters()
        end }
    end
    return parts
end

local function UpdateActive()
    local row = T.activeRow
    if not row then return end
    local parts = ActiveParts()
    local x = 0
    for i, part in ipairs(parts) do
        local chip = activeChips[i]
        if not chip then
            chip = UI.Button(row, "", 10, row:GetHeight(), "ghost", function(self) if self.clear then self.clear() end end)
            chip:SetTip(L["Clear"], L["Shows everything of this kind again."])
            activeChips[i] = chip
        end
        chip.clear = part[2]
        chip:SetLabel(FT.C("accent", part[1]) .. FT.C("dim", "  ×"))
        chip:FitText(14)
        chip:ClearAllPoints()
        chip:SetPoint("LEFT", x, 0)
        chip:Show()
        x = x + chip:GetWidth() + 4
    end
    UI.HideFrom(activeChips, #parts + 1)
    if T.filterBtn then
        T.filterBtn:SetLabel(#parts > 0 and (L["Filter"] .. " (" .. #parts .. ")") or L["Filter"])
    end
end

function T.RefreshList(keepOffset)
    if not list then return end
    UpdateSubs()
    UpdateActive()
    local items, count = Filtered()
    if items then
        list:SetEmptyText(L["Nothing matches"])
        countText:SetText(L["%s items"]:format(FT.Num(count)))
    else
        local reading = FT.Market.Building()
        list:SetEmptyText(reading and L["Reading the market..."] or L["No market data yet: open the auction house and press Full scan."])
        countText:SetText("")
    end
    list:SetItems(items or {}, keepOffset)
end

-- My recipes: open an item's materials under it (again: close them), scrolled so the item and all of its
-- materials are in sight
local function ToggleOpen(id)
    state.open = (state.open ~= id) and id or nil
    T.RefreshList(true)
    if not (state.open and list) then return end
    local rows = list.items
    for i, x in ipairs(rows) do
        if x.id == id and not x.child then
            local lastKid = i
            while rows[lastKid + 1] and rows[lastKid + 1].child do lastKid = lastKid + 1 end
            list:ScrollTo(lastKid)
            list:ScrollTo(i)
            return
        end
    end
end

-- the list's name cell: the icon, the name, a star when you watch it, what you hold and craft on the right, and an
-- arrow that folds (a watchlist group, My recipes' materials)
local function NameCell(row)
    local f = CreateFrame("Frame", nil, row)
    f:SetHeight(24)
    f.chev = UI.Chevron(f, 8, "muted")
    f.chev:SetPoint("LEFT", 2, 0)
    f.chev:Hide()
    f.icon = UI.Icon(f, 18)
    f.icon:SetPoint("LEFT")
    f.star = UI.Text(f, 11, "accent")
    f.text = UI.Text(f, 12, "text")
    f.mark = UI.Text(f, 10, "dim", "RIGHT")
    f.mark:SetPoint("RIGHT")
    -- the name between the icon (past the star when there is one) and the marks (or the cell's edge)
    function f:Fit(after, gap, before)
        self.text:ClearAllPoints()
        self.text:SetPoint("LEFT", after, "RIGHT", gap, 0)
        if before then
            self.text:SetPoint("RIGHT", before, "LEFT", -6, 0)
        else
            self.text:SetPoint("RIGHT")
        end
    end
    f.star:SetPoint("LEFT", f.icon, "RIGHT", 5, 0)
    f:Fit(f.icon, 6)
    -- (Update 128, a player: "clicking the icon opens the card, clicking anywhere else just focuses the graph") the
    -- icon is its own button: the card. The rest of the row shows the item on the chart
    f.iconHit = CreateFrame("Button", nil, f)
    f.iconHit:SetAllPoints(f.icon)
    f.iconHit:RegisterForClicks("LeftButtonUp")
    f.iconHit:SetScript("OnClick", function(self)
        local id = self:GetParent().id
        if not id or UI.ItemClick(id) then return end
        if T.Select then T.Select(id) end
        if FT.Link and FT.ItemCard then FT.ItemCard.Show(id) end
    end)
    f.iconHit:SetScript("OnEnter", function(self)
        local id = self:GetParent().id
        if not id then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(FT.ItemText(id), 1, 1, 1)
        GameTooltip:AddLine(L["Click: its card"], 0.6, 0.64, 0.7)
        GameTooltip:Show()
    end)
    f.iconHit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return f
end

local function SparkCell(row)
    return UI.Sparkline(row, 40, 16)
end

-- (Update 69) "x40 · craft": what you hold (every character), and that a recipe of yours makes it
local function HoldMarks(id)
    local marks = {}
    local held = FT.Port and FT.Port.Holdings()[id]
    if held and (held.total or 0) > 0 then marks[#marks + 1] = FT.C("accent", "x" .. FT.Num(held.total)) end
    for _, recipe in ipairs(FT.Craft.ByOutput(id) or {}) do
        if next(recipe.knownBy or {}) then
            marks[#marks + 1] = FT.C("up", L["craft"])
            break
        end
    end
    return table.concat(marks, FT.C("dim", " · "))
end

-- a watchlist group's row: its name, how many, what you hold of it; folds on a click
local function DrawGroup(row, r)
    local cell = row.cells.name
    local closed = state.closed and state.closed[r.group]
    cell.chev:Show()
    cell.chev:SetDir(closed and "right" or "down", "accent")
    cell.icon:Hide()
    cell.star:SetText("")
    cell.mark:SetText("")
    cell.text:ClearAllPoints()
    cell.text:SetPoint("LEFT", 16, 0)
    cell.text:SetPoint("RIGHT")
    cell.text:SetText(FT.C(r.own and "accent" or "text", r.group) .. FT.C("dim", "  " .. r.n))
    row.cells.price:SetText(r.value > 0 and FT.C("dim", FT.Money(math.floor(r.value), "short")) or "")
    row.cells.ch1:SetText("")
    row.cells.spark:SetValues({}, "muted")
end

-- an item's row. My recipes: the items with an arrow, their materials indented under them
local function DrawItem(row, r)
    local cell = row.cells.name
    local mine = state.filter == "mine"
    local indent = (mine and (r.child and 30 or 14)) or 0
    local open = state.open == r.id
    cell.chev:SetShown(mine and not r.child)
    if mine and not r.child then cell.chev:SetDir(open and "down" or "right", open and "accent" or "muted") end
    cell.icon:Show()
    cell.icon:ClearAllPoints()
    cell.icon:SetPoint("LEFT", indent, 0)
    cell.icon:SetItem(r.id)
    cell.id = r.id
    local watched = FT.db.watch[r.id] ~= nil
    cell.star:SetText(watched and "*" or "")
    local marks = r.child and "" or HoldMarks(r.id)
    cell.mark:SetText(marks)
    cell:Fit(cell.icon, watched and 14 or 6, marks ~= "" and cell.mark or nil)
    if r.child then
        cell.text:SetText(FT.ItemText(r.id) .. FT.C("dim", " x" .. r.qty))
    else
        UI.Ellipsis(cell.text, FT.ItemText(r.id), 12)
    end
    row.cells.price:SetText(FT.Money(r.price, "short"))
    row.cells.ch1:SetText(FT.Pct(r.ch1))
    local week = r.ch7 or 0
    row.cells.spark:SetValues(r.spark, (week < 0 and "down") or (week > 0 and "up") or "muted")
end

-- tooltip colours: a hint (what the clicks do), body text, a quieter line
local HINT = { 0.52, 0.56, 0.61 }
local TEXT = { 0.85, 0.87, 0.9 }
local QUIET = { 0.6, 0.64, 0.7 }
local function TipLine(text, color, wrap) GameTooltip:AddLine(text, color[1], color[2], color[3], wrap) end

-- a row's hover: a group's name and what a click does; an item's own tooltip, then (a material) how many one craft
-- takes and where it is cheapest, then what the clicks do
local function RowTip(row, r)
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if r.header then
        GameTooltip:AddLine(r.group, 1, 0.82, 0)
        TipLine(r.own and L["Your group. Click: fold it || Right-click: rename or remove it"] or L["Grouped by kind. Click: fold it"], HINT, true)
        return GameTooltip:Show()
    end
    if GameTooltip.SetItemByID then GameTooltip:SetItemByID(r.id) end
    GameTooltip:AddLine(" ")
    local clicks = L["Click: chart || Right-click: more (watch it, its card...) || Shift-click: link"]
    if r.child then
        TipLine(L["%s per craft of %s"]:format("x" .. r.qty, FT.ItemText(r.parent)), TEXT)
        if r.unit then
            local where = UI.SourceWord(r.source)
            TipLine(FT.Money(r.unit) .. "  " .. FT.C("dim", where) .. "  =  " .. FT.Money(r.unit * r.qty), TEXT)
        end
        GameTooltip:AddLine(" ")
    elseif state.filter == "mine" then
        clicks = L["Click: chart and materials || Right-click: more (watch it, its card...) || Shift-click: link"]
    end
    TipLine(clicks, HINT)
    GameTooltip:Show()
end

-- a click on a row: a group folds (right-click: your group's menu); an item opens on the chart (My recipes: its
-- materials too) and its card comes on top (Update 87); right-click: the item's menu
local function RowClick(r, button, row)
    if r.header then
        if button == "RightButton" and r.own then return UI.WatchGroupMenu(r.group) end
        state.closed = state.closed or {}
        state.closed[r.group] = not state.closed[r.group] or nil
        return T.RefreshList(true)
    end
    if UI.ItemClick(r.id) then return end
    if button == "RightButton" then
        if FT.Link then FT.Link.Menu(r.id, row) else FT.Market.ToggleWatch(r.id) end
        return
    end
    T.Select(r.id)
    if state.filter == "mine" and not r.child then ToggleOpen(r.id) end
    -- (Update 128) the row shows it on the chart; its icon opens the card (NameCell)
end

local LIST_COLS = {
    { key = "name", title = "Item", width = "fill", sort = "name", make = NameCell, cellHeight = 24 },
    { key = "price", title = "Price", width = 82, justify = "RIGHT", sort = "price" },
    { key = "ch1", title = "24h", width = 60, justify = "RIGHT", sort = "ch1" },
    { key = "spark", title = "7d", width = 40, justify = "RIGHT", sort = "ch7", make = SparkCell, cellHeight = 16 },
}

local function BuildList(parent)
    local panel = UI.Panel(parent, "bg1")
    T.listPanel = panel
    panel:SetPoint("TOPLEFT", 8, -8)
    panel:SetPoint("BOTTOMLEFT", 8, 8)
    panel:SetWidth(LEFT_W)

    -- the controls on a grid of four columns, rows of one height, one gap between them all:
    -- [All] [Watchlist] [  Filter  ] / [ search .......... ] / [chips of what's filtered]
    local GAP, RH = 6, 20
    local colW = math.floor((LEFT_W - 20 - 3 * GAP) / 4)
    local function Place(frame, col, span, y, h)
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", 10 + (col - 1) * (colW + GAP), y)
        frame:SetSize(span * colW + (span - 1) * GAP, h or RH)
    end
    local Y1, Y2 = -10, -10 - RH - GAP
    local Y3 = Y2 - RH - GAP - 2

    -- the chips: All and Watchlist ((Update 69) what you own and what you craft are marked on every row instead, and
    -- what's rising or falling is Market mood's movers)
    local chips = {}
    T.chips = chips
    local function Choose(key)
        state.filter = key
        for _, c in ipairs(chips) do c:SetOn(c.key == key) end
        T.RefreshList()
    end
    for i, x in ipairs({ { "all", L["All"] }, { "fav", L["Watchlist"] } }) do
        local c = UI.Chip(panel, x[2], function() Choose(x[1]) end)
        c.key = x[1]
        chips[i] = c
        Place(c, i, 1, Y1)
    end
    -- another page asks for a list: the Watchlist, say
    function T.SetFilter(key)
        Choose(key == "fav" and "fav" or "all")
    end
    if state.filter ~= "fav" then state.filter = "all" end
    for _, c in ipairs(chips) do c:SetOn(c.key == state.filter) end

    -- (Update 77) the Filter button on the chips' row
    T.filterBtn = UI.Button(panel, L["Filter"], 78, 24, "default", function(self) T.ToggleFilters(self) end)
    T.filterBtn:SetTip(L["Filter"], L["Required level, usable, not collected, quality - as on the auction house."])
    Place(T.filterBtn, 3, 2, Y1)
    panel:HookScript("OnHide", function() if T.filterPanel then T.filterPanel:Hide() end end)

    -- (Update 87, Jay: "the search bar for Market isn't there") Market's own search box, on its own row the width
    -- of the list (the header's hides on Market: one box on the screen)
    local search = UI.Input(panel, 100, 24, L["Search item..."], function(text)
        state.search, state.focusFor = text or "", nil
        Requery(0.25)
    end)
    Place(search, 1, 4, Y2, RH + 2)
    T.searchBox = search
    -- × : the whole list again, the item you have open still in sight
    UI.ClearButton(search, function()
        state.search, state.focusFor = "", nil
        T.RefreshList()
        T.ShowSelectedInList()
    end)

    -- what's chosen in the Filter popup (category, subcategory, a filter on): chips, each × clears it
    T.activeRow = CreateFrame("Frame", nil, panel)
    Place(T.activeRow, 1, 4, Y3)
    countText = UI.Text(panel, 11, "dim", "RIGHT")
    countText:SetPoint("BOTTOMRIGHT", -12, 6)

    -- the columns, their titles in the player's language
    local cols = {}
    for i, c in ipairs(LIST_COLS) do
        local col = {}
        for k, v in pairs(c) do col[k] = v end
        col.title = L[c.title]
        cols[i] = col
    end
    T.header = UI.SortHeader(panel, cols, state, function()
        if T.sortDD then T.sortDD:SetValue(state.sort) end
        T.RefreshList()
    end, -(Y3 - RH - 8))

    list = UI.List(panel, {
        rowHeight = 26,
        cols = cols,
        liveID = function(r) return not r.header and r.id or nil end,
        update = function(row, r)
            if r.header then DrawGroup(row, r) else DrawItem(row, r) end
        end,
        isSelected = function(r) return r.id == state.selected end,
        rightClick = true,
        onClick = RowClick,
        onEnter = RowTip,
    })
    list:SetPoint("TOPLEFT", T.header, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", -1, 22)
    return panel
end

---------------------------------------------------------------------------
-- Overview (no item chosen)
---------------------------------------------------------------------------
-- one unit only: "12g", "35s", "80c" (a narrow column)
function T.ShortMoney(c)
    if not c then return "" end
    local G, S, C = FT.COIN and FT.COIN.gold or "g", FT.COIN and FT.COIN.silver or "s", FT.COIN and FT.COIN.copper or "c"
    if c >= 10000 then return FT.Thousands(math.floor(c / 10000 + 0.5)) .. G end
    if c >= 100 then return math.floor(c / 100 + 0.5) .. S end
    return math.floor(c) .. C
end

-- a panel with a title over a list (the overview's movers, Market Makers); `extra`: a narrow column a size wider
-- with the larger text sizes
local function TitledList(parent, title, cols, opts)
    local box = UI.Panel(parent, "bg1")
    box.title = UI.Text(box, 12, "text")
    box.title:SetPoint("TOPLEFT", 12, -10)
    box.title:SetText(title)
    opts.rowHeight, opts.cols = 24, cols
    box.list = UI.List(box, opts)
    box.list:SetPoint("TOPLEFT", 1, -32)
    box.list:SetPoint("BOTTOMRIGHT", -1, 4)
    return box
end
-- a narrow number column's width: wider with the larger text sizes
local function NumW(w) return w + (UI.Size(12) - 12) * 5 end

-- (v0.52) the name and the one number that matters (the day's move, or gold a day for Most traded): side by side
-- in the compact window too; the price is in the hover
local function MoverList(parent, title)
    return TitledList(parent, title, {
        { key = "name", title = "", width = "fill", make = NameCell, cellHeight = 24 },
        { key = "ch", title = "", width = NumW(60), justify = "RIGHT" },
    }, {
        update = function(row, r)
            local cell = row.cells.name
            cell.icon:SetItem(r.id)
            cell.star:SetText("")
            UI.Ellipsis(cell.text, (r.pushed and FT.C("accent", L["propped up"] .. "  ") or "") .. FT.ItemText(r.id), 12)
            local move = r.ch1 or 0
            row.cells.ch:SetText(r.gold and FT.C("text", T.ShortMoney(r.gold)) or FT.C(move >= 0 and "up" or "down", FT.An.Pc(move)))
        end,
        onClick = function(r) if not UI.ItemClick(r.id) then T.Select(r.id) end end,
        onEnter = function(row, r)
            UI.TipItem(row, r.id)
            GameTooltip:AddDoubleLine(L["Price"], FT.Money(r.price, "short"), 0.6, 0.64, 0.7, 1, 1, 1)
            if r.gold then
                local perDay = r.perDay >= 10 and FT.Num(math.floor(r.perDay + 0.5)) or ("%.1f"):format(r.perDay)
                GameTooltip:AddLine(" ")
                TipLine(L["%s sold a day at %s: %s a day changes hands"]:format(perDay, FT.Money(r.price, "short"),
                    FT.Money(math.floor(r.gold), "short")), TEXT, true)
            end
            GameTooltip:Show()
        end,
    })
end

-- Market Makers: the sellers with the most gold listed, from your last Full scan
function T.MakersList(parent)
    local box = TitledList(parent, L["Market Makers"], {
        { key = "name", title = "", width = "fill" },
        { key = "value", title = "", width = NumW(52), justify = "RIGHT" },
        { key = "items", title = "", width = NumW(54), justify = "RIGHT" },
    }, {
        update = function(row, x)
            row.cells.name:SetText(x.n .. (x.you and FT.C("dim", " " .. L["(you)"]) or ""))
            row.cells.value:SetText(T.ShortMoney(x.value))
            row.cells.items:SetText(FT.C("dim", L["%d items"]:format(x.items)))
        end,
        onClick = function(x) if x.top then T.Select(x.top) end end,
        onEnter = function(row, x)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(x.n, 1, 1, 1)
            GameTooltip:AddLine(L["%s listed across %d items"]:format(FT.Money(x.value), x.items), nil, nil, nil, true)
            if x.top then
                GameTooltip:AddLine(L["Biggest: "] .. FT.ItemText(x.top) .. "  " .. FT.C("dim", L["(click to open)"]), nil, nil, nil, true)
            end
            GameTooltip:Show()
        end,
    })
    box.when = UI.Text(box, 10, "dim", "RIGHT")
    box.when:SetPoint("TOPRIGHT", -12, -11)
    box.list:SetEmptyText(L["Do a Full Scan in Auctionator: it names the sellers."])
    return box
end

-- The market's home, with no item chosen: four cards (items on the market, listed value, its mood or the market
-- index, your portfolio), the listed value by scan on a chart, and under it two lists, each with its switch: the
-- day's gainers / losers, and Most traded / Market Makers.
-- (v0.43: Today's moves are Today's; the home's own row of them went, the chart has the room)
local CARD_TITLES = { "Items on the market", "Listed value", "Market mood", "Your portfolio" }

local function BuildOverview(parent)
    local v = CreateFrame("Frame", nil, parent)
    v:SetAllPoints()
    v.title = UI.Text(v, 18, "text")
    v.title:SetPoint("TOPLEFT", 4, -6)
    v.title:SetText(L["Market overview"])
    v.hint = UI.Text(v, 11, "dim")
    v.hint:SetPoint("LEFT", v.title, "RIGHT", 12, -1)
    v.hint:SetPoint("RIGHT", -4, 0)
    v.hint:SetText(L["Pick an item on the left to see its chart"])

    v.cards = {}
    for i, title in ipairs(CARD_TITLES) do
        v.cards[i] = UI.Stat(v, L[title])
        v.cards[i]:SetHeight(UI.RowH(70))
    end
    -- the mood card's bar: the share of items up this week
    v.moodBar = UI.SplitBar(v.cards[3], 10, 3)
    v.moodBar:SetPoint("BOTTOMLEFT", 10, 6)
    v.moodBar:SetPoint("BOTTOMRIGHT", -10, 6)

    v.chartTitle = UI.Text(v, 12, "text")
    v.chartTitle:SetText(L["Value listed on the auction house, by scan"])
    v.chart = UI.Chart(v)
    local meme = FT.S.meme ~= false
    v.gainers = MoverList(v, meme and L["TO THE MOON (24h)"] or L["Top gainers 24h"])
    v.losers = MoverList(v, meme and L["RUG PULLS (24h)"] or L["Top losers 24h"])
    -- (v0.52) the market's own lists: where the most gold changes hands, and who sells the most
    v.traded = MoverList(v, L["Most traded"])
    v.traded.mode = "traded"
    v.makers = T.MakersList(v)
    -- two lists in one place, the switch's buttons their titles (the one shown is remembered)
    local function Switch(a, b, keys, labels, saved, tips)
        local function Show(k)
            a:SetShown(k == keys[1])
            b:SetShown(k == keys[2])
        end
        local seg = UI.Segmented(v, { { keys[1], labels[1], tip = tips and tips[1] }, { keys[2], labels[2], tip = tips and tips[2] } },
            function(k)
                FT.db.ui = FT.db.ui or {}
                FT.db.ui[saved] = k
                Show(k)
            end, 22)
        a.title:Hide()
        b.title:Hide()
        local k = FT.db.ui and FT.db.ui[saved] or keys[1]
        seg:SetValue(k)
        Show(k)
        return seg
    end
    v.moveSeg = Switch(v.gainers, v.losers, { "up", "down" },
        { meme and L["TO THE MOON"] or L["Top gainers"], meme and L["RUG PULLS"] or L["Top losers"] }, "marketMoves")
    v.whoSeg = Switch(v.traded, v.makers, { "traded", "makers" }, { L["Most traded"], L["Market Makers"] }, "marketWho",
        { L["The items with the most gold changing hands."], L["The sellers with the most gold listed, from your last Full scan."] })

    UI.OnSize(v, function(self, w, h)
        -- the cards in a row of four
        local cw = (w - 3 * 8) / 4
        local cardsBottom = 34 + UI.RowH(70)
        for i, c in ipairs(self.cards) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", (i - 1) * (cw + 8), -34)
            c:SetWidth(cw)
        end
        -- the chart under them; the two lists under it, side by side, a third of the height at least 180 high
        local chartTop = cardsBottom + 10
        self.chartTitle:ClearAllPoints()
        self.chartTitle:SetPoint("TOPLEFT", 4, -chartTop)
        local listsH = math.max(180, math.floor(h * 0.38))
        self.chart:ClearAllPoints()
        self.chart:SetPoint("TOPLEFT", 0, -chartTop - 18)
        self.chart:SetPoint("BOTTOMRIGHT", 0, listsH + 8)
        local half = math.floor((w - 8) / 2)
        for i, pair in ipairs({ { self.gainers, self.losers, self.moveSeg }, { self.traded, self.makers, self.whoSeg } }) do
            for k = 1, 2 do
                pair[k]:ClearAllPoints()
                pair[k]:SetPoint("BOTTOMLEFT", (i - 1) * (half + 8), 0)
                pair[k]:SetSize(half, listsH)
            end
            pair[3]:ClearAllPoints()
            pair[3]:SetPoint("TOPLEFT", pair[1], "TOPLEFT", 8, -5)
        end
    end)
    return v
end

-- the listed value's card: the newest full scan's, its count of auctions and the move from the scan before
local function ListedCard(card, scans)
    local newest, before = scans[#scans], scans[#scans - 1]
    if not newest then return card:Set("—", L["after a full scan"]) end
    local move = before and (before.value or 0) > 0 and (newest.value / before.value - 1) or nil
    card:Set(FT.Money(newest.value, "short"), L["%s auctions"]:format(FT.Num(newest.auctions)) .. "  " .. FT.Pct(move))
end

-- (Update 86) the market index when the feed has its days (one number for the whole market, and its week); else the
-- mood: the share of liquid items up this week, with its bar
local function MoodCard(card, bar)
    local mood, counted = FT.Market.Mood()
    local moodText, moodColor = FT.Market.MoodText(mood)
    local idx = FT.MarketIndex and FT.MarketIndex.Now()
    if idx then
        card:Set(("%.1f"):format(idx.level) .. "  " .. FT.C(idx.ch1 >= 0 and "up" or "down", FT.Pct(idx.ch1)),
            L["index  ·  %s 7d"]:format(FT.Pct(idx.ch7)))
    elseif mood then
        card:Set(FT.C(moodColor, mood .. "  " .. moodText), L["%d%% of %s liquid items up (7d)"]:format(mood, FT.Num(counted)))
    else
        card:Set("—", L["needs a few days of prices"])
    end
    bar:SetShown(mood ~= nil)
    if mood then bar:Set({ { mood, moodColor }, { 100 - mood, "bg3" } }) end
end

-- your portfolio: items and gold, and its move today (each holding back at yesterday's price)
local function PortfolioCard(card)
    local rows, total = FT.Port.Rows()
    local yesterday = 0
    for _, h in ipairs(rows or {}) do
        local r = FT.Market.Row(h.id)
        local move = r and r.ch1
        yesterday = yesterday + ((move and move > -1) and h.value / (1 + move) or h.value)
    end
    local today = yesterday > 0 and (total / yesterday - 1) or nil
    card:Set(FT.Money(math.floor((total or 0) + FT.Port.Gold()), "short"),
        today and (FT.Pct(today) .. FT.C("dim", " " .. L["today"])) or L["items and gold"])
end

function T.ShowOverview()
    if not overview then return end
    itemView:Hide()
    overview:Show()
    T.LayoutRight()
    local rows = FT.Market.Rows()
    local scans = FT.R().scans
    local cards = overview.cards
    cards[1]:Set(rows and FT.Num(#rows) or "—", rows and L["seen in scans"] or L["no data"])
    ListedCard(cards[2], scans)
    MoodCard(cards[3], overview.moodBar)
    PortfolioCard(cards[4])
    local week = FT.An.WeekText and FT.An.WeekText()
    UI.FitBits(overview.hint, week and (FT.C("accent", L["This week"]) .. ":  " .. week) or L["Pick an item on the left to see its chart"])

    -- the listed value of each full scan, in gold
    local points = {}
    for _, scan in ipairs(scans) do
        if (scan.value or 0) > 0 then points[#points + 1] = { t = scan.t, value = scan.value } end
    end
    overview.chart:SetData({
        candles = UI.LineCandles(points), mode = "line", hourly = true, lineColor = "accent", tagColor = "accent",
        fmt = function(c) return FT.Thousands(c / 10000) .. FT.COIN.gold end,
        emptyTitle = L["No full scans yet"],
        emptyBody = L["Each full scan (yours or Auctionator's) adds a point: the total buyout of everything listed."],
    })
    for _, x in ipairs({ { overview.gainers, true }, { overview.losers, false } }) do
        x[1].list:SetItems(FT.Market.Movers(20, "ch1", x[2]))
    end
    -- (v0.52) Most traded and Market Makers
    local traded = FT.Market.MostTraded(20)
    overview.traded.list:SetEmptyText(traded and L["No sales seen yet: the price feed fills this over a few hours."] or L["Working it out..."])
    overview.traded.list:SetItems(traded or {})
    local makers, t = FT.Whales.Makers()
    overview.makers.list:SetItems(makers or {})
    overview.makers.when:SetText(t and FT.Ago(t) or "")
end
FT.On("FT_TRADED_READY", function() if overview and overview:IsVisible() then T.ShowOverview() end end)

---------------------------------------------------------------------------
-- The item page (v0.42): it reads top to bottom. The head (icon, name, price, its move), the verdict with its
-- reason (the call), Watch / Wowhead / Share; then the one clean chart (7D / 30D / 90D) and beside it the sections
-- that fit the item, sharing the column's height: When it sells, Market, Price history, then Best crafts (it's made
-- into things), Craft it (it's made) and Where to farm (it's gathered). One text size per section.
---------------------------------------------------------------------------
local function SEC_W() return (FT.Compact() and 270 or 310) + 14 * (tonumber(FT.S and FT.S.textSize) or 0) end
-- (Update 75) the price section has no title (the page is about the item already); When it sells, Market and
-- Price history folded into it
local SEC_TITLE = { price = "", crafts = L["Makes"], make = L["Crafted from"], farm = L["Where to get it"], compare = L["Compare with"] }
-- the sections that are lists: every line one size
local LIST_SECTION = { crafts = true, make = true, farm = true, compare = true }

-- (Update 75) the Details fold went: every section shows. (Kept for old callers.)
function T.SetDetails() if T.ShowItem and state and state.selected then T.ShowItem(state.selected) end end
local function SectionKeys(id)
    -- (Update 75) one page, no Details fold: the price, how it's made, what it goes into, where to get it
    local keys = { "price" }
    if FT.Craft.UsedIn(id) then keys[#keys + 1] = "crafts" end
    -- a recipe of yours, else the game's (v0.43: the materials show for anything craftable, known or not)
    if UI.RecipeOf and UI.RecipeOf(id) then keys[#keys + 1] = "make" end
    -- where it comes from: anything farmed, and anything not crafted that has a source (a vendor, a drop, a quest)
    if FT.Farm.IsRaw(id) or (keys[#keys] ~= "make" and FT.Where and #FT.Where.Lines(id, 1) > 0) then keys[#keys + 1] = "farm" end
    -- (Update 80) the same thing in other strengths, its stronger or weaker twin, the other flasks: which is the buy
    if FT.Compare and #FT.Compare.Similar(id) > 0 then keys[#keys + 1] = "compare" end
    return keys
end

-- the recipe line of the Craft it section (v0.51): "Recipe: known by Jay", "Recipe: Engineering trainer",
-- "Recipe: Gearcutter Cogspinner (vendor) · Ironforge · AH 2g"
function T.RecipeText(r, known)
    local head = FT.C("accent", L["Recipe"] .. ": ")
    if known and r and r.knownBy and next(r.knownBy) then
        return head .. FT.C("up", string.format(L["known by %s"], FT.Craft.KnownByText(r)))
    end
    local src = r and FT.Craft.RecipeSource(r)
    if not src then return head .. FT.C("dim", L["not in Wolf's sources yet"]) end
    local bits = {}
    if src.trainer then
        bits[#bits + 1] = string.format(L["%s trainer"], L[r.prof] or r.prof or "?")
    elseif src.line then
        bits[#bits + 1] = src.line
    elseif src.vendor then
        bits[#bits + 1] = string.format(L["%s (vendor)  ·  %s"], src.vendor.n or "?", src.vendor.z or "?")
    else
        bits[#bits + 1] = FT.C("dim", L["not in Wolf's sources yet"])
    end
    if src.ah then bits[#bits + 1] = string.format(L["AH %s"], FT.Money(src.ah.price, "short")) end
    return head .. FT.C("text", table.concat(bits, "  ·  "))
end

local function Signed(c)
    if not c then return FT.C("dim", "—") end
    return c >= 0 and FT.C("up", "+" .. FT.Money(c, "short")) or FT.C("down", FT.Money(c, "short"))
end

-- a section's answer, its extra lines, and a button { label, fn }
local function SectionTexts(key, id, s)
    if key == "price" then
        state.priceBar = nil
        -- (Update 75) How many? typed: what buying that many and selling that many come to
        local n = state.howMany
        if n then
            local C = FT.Calc
            local b, x = C.Buy(id, n), C.Sell(id, n)
            local lines = {}
            if b then
                lines[#lines + 1] = FT.C("accent", string.format(L["Buying %s"], FT.Num(n))) .. ": " .. FT.Money(math.floor(b.total), "short")
                    .. FT.C("dim", "  ·  " .. string.format(L["%s each on average"], FT.Money(math.floor(b.avg or 0), "short")))
                if b.enough == false then lines[#lines + 1] = FT.C("down", string.format(L["Only %s listed: you'd buy them all"], FT.Num(b.got))) end
            end
            if x then
                lines[#lines + 1] = FT.C("accent", string.format(L["Selling %s"], FT.Num(n))) .. ": " .. FT.C("up", FT.Money(math.floor(x.take), "short"))
                    .. FT.C("dim", "  " .. L["after the cut"])
                if x.days then
                    lines[#lines + 1] = x.days < 1 and L["The market takes them within a day"]
                        or string.format(L["About %s days of sales to clear them"], FT.Num(math.floor(x.days + 0.5)))
                end
                if x.slip and x.slip >= 0.03 then
                    lines[#lines + 1] = FT.C("accent", string.format(L["That many holds the price down: expect about %d%% less while they sit"], math.floor(x.slip * 100 + 0.5)))
                end
            end
            if #lines == 0 then return FT.C("dim", L["No price for it yet."]), {} end
            return table.remove(lines, 1), lines
        end
        local usual = s.avg or s.fair
        local lines = {}
        if s.price and usual and usual > 0 then
            local d = s.price / usual - 1
            local pct = math.floor(math.abs(d) * 100 + 0.5)
            lines[#lines + 1] = (math.abs(d) < 0.05 and L["About its normal price"])
                or FT.C(d < 0 and "up" or "accent", string.format(d < 0 and L["%d%% under normal"] or L["%d%% over normal"], pct))
        end
        -- normal, and its range this month: the bar's words (the bar draws them)
        local lo, hi = s.lo30, s.hi30
        if usual and lo and hi and hi > lo and s.price then
            state.priceBar = { lo = math.min(lo, s.price), hi = math.max(hi, s.price), normal = usual, now = s.price }
            lines[#lines + 1] = FT.C("dim", string.format(L["low %s"], FT.Money(lo, "short")) .. "   ·   ")
                .. string.format(L["normal %s"], FT.Money(math.floor(usual), "short")) .. FT.C("dim", "   ·   " .. string.format(L["high %s"], FT.Money(hi, "short")))
        elseif usual then
            lines[#lines + 1] = string.format(L["Normal %s"], FT.Money(math.floor(usual), "short"))
        end
        -- how fast it sells, and its week
        local rate = s.sales
        local sells = rate and rate.perDay and FT.Sales.SellsText(rate) or FT.C("dim", L["No sales seen yet"])
        local when = FT.An.WhenText and FT.An.WhenText(s)
        lines[#lines + 1] = sells .. (when and FT.C("dim", "  ·  ") .. when or "")
        if s.listed then
            local perDay = rate and (rate.hours or 0) >= 12 and rate.perDay
            local line = string.format(L["%s listed now"], FT.Num(s.listed))
            if perDay and perDay > 0 then
                local clear = s.listed / perDay
                line = line .. FT.C("dim", "  ·  " .. (clear < 1 and L["gone in a day"] or string.format(L["%s days to sell out"], FT.Num(math.floor(clear + 0.5)))))
            end
            lines[#lines + 1] = line
        end
        -- the warnings: a vendor sells it for less, the price looks propped up, the cheapest is bait
        local floor = FT.VendorFloor(id, s.price)
        if floor then lines[#lines + 1] = FT.C("accent", string.format(L["A vendor sells it for %s: never pay over that"], FT.Money(floor, "short"))) end
        local propped = FT.An.Propped and FT.An.Propped(s)
        if propped then lines[#lines + 1] = FT.C("down", propped) end
        if s.bait then lines[#lines + 1] = L["The cheapest one looks like bait: don't price off it."] end
        -- who else buys it: reputation grinders, Waylaid Crates, a limited recipe
        for _, line in ipairs(FT.DemandLines and FT.DemandLines(id) or {}) do lines[#lines + 1] = FT.C("accent", line) end
        local sum = table.remove(lines, 1) or FT.C("dim", L["No price yet"])
        return sum, lines, { L["Hour by hour"], function() FT.ShowWhenSells(id) end }
    end
    if key == "compare" then
        local out = {}
        for _, x in ipairs(FT.Compare.Similar(id)) do
            local line = FT.Compare.Line(x)
            if line then out[#out + 1] = line end
            if #out >= 3 then break end
        end
        if #out == 0 then return FT.C("dim", L["Nothing like it has a price yet"]), {} end
        local first = table.remove(out, 1)
        return first, out
    elseif key == "crafts" then
        -- (Update 83) the encyclopedia: what one of it brings sold as it is, then crafted into each thing it makes -
        -- the best first, each against selling it raw
        local uses, raw, via = FT.Craft.BestUse(id)
        local out, made = {}, 0
        for _, x in ipairs(uses or {}) do
            if x.each then
                made = made + 1
                if #out < 5 then
                    local gain = raw and (x.each - raw) or nil
                    out[#out + 1] = FT.ItemText(x.recipe.output, 24) .. ": " .. FT.Money(math.floor(x.each), "short") .. FT.C("dim", " " .. L["each"])
                        .. (gain and ("  " .. Signed(math.floor(gain)) .. FT.C("dim", " " .. L["vs raw"])) or "")
                end
            end
        end
        local head = raw and (L["Sold as it is"] .. ": " .. FT.Money(math.floor(raw), "short") .. FT.C("dim", " " .. L["each"]
            .. (via == "vendor" and (" (" .. L["vendor"] .. ")") or ""))) or FT.C("dim", L["No price for it as it is yet"])
        if made == 0 then
            return head, { FT.C("dim", L["Nothing made from it has a price yet"]) }, { L["All"], function() FT.ShowBestUse(id) end }
        end
        if made > #out then out[#out + 1] = FT.C("dim", string.format(L["%d more: All"], made - #out)) end
        return head, out, { L["All"], function() FT.ShowBestUse(id) end }
    elseif key == "make" then
        local rs = FT.Craft.ByOutput(id)
        local r = FT.Craft.Best and FT.Craft.Best(id) or (rs and rs[1])
        if r and r.recipe then r = r.recipe end
        r = r or (rs and rs[1])
        local known = r ~= nil
        if not r and UI.RecipeOf then r = UI.RecipeOf(id); known = r ~= nil and next(r.knownBy or {}) ~= nil end
        local e = r and FT.Craft.Eval(r)
        if not e then return FT.C("dim", L["No price for its materials yet"]), {} end
        local sum
        if e.complete and e.revenue then
            sum = string.format(L["Costs %s, sells %s"], FT.Money(math.floor(e.cost), "short"), FT.Money(math.floor(e.revenue), "short")) .. "  " .. Signed(math.floor(e.profit or 0))
        else
            sum = FT.C("dim", e.reason or L["No price for its materials yet"])
        end
        local more = {}
        -- (v0.51) how to learn it, first: who knows it, else where the recipe is (a trainer, a vendor, a drop) and its
        -- price on the auction house
        more[#more + 1] = T.RecipeText(r, known)
        -- a timer bites where it is: on the craft itself, or on a material it needs (Cured Rugged Hide: the salt)
        local days, how = FT.Craft.TimerOf(id)
        local function Every(n) return n == 1 and L["once a day"] or string.format(L["every %d days"], n) end
        if days then more[#more + 1] = FT.C("accent", L["Timer"] .. ": " .. Every(days)) .. FT.C("dim", how and ("  ·  " .. L[how]) or "") end
        for _, part in ipairs(e.parts or {}) do
            local pd, ph = FT.Craft.TimerOf(part.itemID)
            if pd and #more < 4 then
                more[#more + 1] = FT.C("accent", string.format(L["needs %s"], FT.ItemText(part.itemID, 22)) .. ": " .. Every(pd)) .. FT.C("dim", ph and ("  ·  " .. L[ph]) or "")
            end
        end
        -- (Update 75) the breakdown is here, every material at today's price (the Breakdown window went)
        for _, part in ipairs(e.parts or {}) do
            local where = (part.source == "vendor" and FT.C("dim", "  " .. L["vendor"])) or ""
            more[#more + 1] = part.qty .. " " .. FT.ItemText(part.itemID, 24) .. "  "
                .. (part.total and FT.Money(math.floor(part.total), "short") or FT.C("dim", L["no price"])) .. where
        end
        return sum, more
    else -- farm: where it comes from
        local spots = FT.Farm.Spots(id)
        local out = {}
        for _, sp in ipairs(spots or {}) do
            -- (parts apart with " · ": a line too long for the section drops its last part, never cut mid-word)
            out[#out + 1] = FT.C("text", sp.zone) .. FT.C("dim", string.format("  ·  %d-%d", sp.lo, sp.hi) .. (sp.what and ("  ·  " .. sp.what) or ""))
            if #out >= 2 then break end
        end
        -- your loot, Wolf users' loot, Wolf's note, then ForeverDB: nodes, skinning, drops, vendors, quests
        for _, line in ipairs(FT.Where and FT.Where.Lines(id, 6) or {}) do
            if #out >= 6 then break end
            out[#out + 1] = line
        end
        local button = FT.Farm.IsRaw(id) and { L["Open"], function() FT.ShowFarm(id) end } or nil
        -- (v0.51) a world drop: Wowhead has where it drops most
        local g = FT.Where and FT.Where.Get(id)
        if not button and g and g.world then button = { L["Wowhead"], function() FT.Farm.Wowhead(id) end } end
        if #out == 0 then return FT.C("dim", L["Not in Wolf's sources yet: the loot log fills it in when a Wolf user loots one."]), {}, button end
        local first = table.remove(out, 1)
        return first, out, button
    end
end

-- (Update 75) How many? from code (the tests): what buying and selling n of the open item come to
function T.SetHowMany(n)
    state.howMany, state.howManyFor = n, state.selected
    if itemView and itemView.howMany then itemView.howMany:SetValue(n and tostring(n) or "") end
    if state.selected and T.ShowItem then T.ShowItem(state.selected) end
end

-- (Update 75) a section's words for other pages (Raid & PvP's craft card): sum, more lines
function T.SectionText(key, id)
    local ok, sum, more = pcall(SectionTexts, key, id, FT.An.Stats(id) or {})
    if not ok then return nil, {} end
    return sum, more or {}
end

local function BuildSections(parent)
    local box = UI.Panel(parent)
    box.secs = {}
    for i = 1, 6 do
        local f = CreateFrame("Frame", nil, box)
        f.title = UI.Text(f, 12, "muted")
        f.title:SetPoint("TOPLEFT", 12, -9)
        f.sum = UI.Text(f, 13, "text")
        f.sum:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5)
        f.sum:SetPoint("RIGHT", -12, 0)
        -- (Update 75, Jay's pick "B") the price section's bar: this month's low to high, where normal sits (a tick) and
        -- where the price is now (a marker); its words under it
        f.bar = CreateFrame("Frame", nil, f)
        f.bar:SetHeight(14)
        f.bar:SetPoint("TOPLEFT", f.sum, "BOTTOMLEFT", 0, -7)
        f.bar:SetPoint("RIGHT", -12, 0)
        f.bar.track = UI.Tex(f.bar, "BACKGROUND", "line", 0.9)
        f.bar.track:SetPoint("LEFT", 0, 0)
        f.bar.track:SetPoint("RIGHT", 0, 0)
        f.bar.track:SetHeight(6)
        f.bar.normal = UI.Tex(f.bar, "ARTWORK", "muted", 1)
        f.bar.normal:SetSize(2, 14)
        f.bar.now = UI.Tex(f.bar, "OVERLAY", "accent", 1)
        f.bar.now:SetSize(5, 14)
        f.bar:Hide()
        f.more = {}
        for k = 1, 7 do -- (Update 75: the price and a craft's whole breakdown want more lines)
            local t = UI.Text(f, 11, "muted")
            t:SetPoint("TOPLEFT", f.sum, "BOTTOMLEFT", 0, -5 - (k - 1) * UI.RowH(16))
            t:SetPoint("RIGHT", -12, 0)
            f.more[k] = t
        end
        f.btn = UI.Button(f, "", 10, 18, "default", function(self) if self.fn then self.fn() end end)
        f.btn:SetPoint("TOPRIGHT", -8, -5)
        f.title:SetPoint("RIGHT", f.btn, "LEFT", -8, 0)
        -- (v0.51) the hover: every line of a list section in full
        f:EnableMouse(true)
        f:SetScript("OnEnter", function(self)
            if not self.full then return end
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(self.title:GetText() or "", 1, 0.82, 0)
            for _, line in ipairs(self.full) do if line then UI.TipWords(line, true) end end
            GameTooltip:Show()
        end)
        f:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.line = UI.HLine(f, "line", 0.5)
        f.line:SetPoint("BOTTOMLEFT", 8, 0)
        f.line:SetPoint("BOTTOMRIGHT", -8, 0)
        box.secs[i] = f
    end
    function box:Lay(id, s)
        if not id then return end
        local keys = SectionKeys(id)
        local H = (self:GetHeight() or 400) - 8
        -- (Update 75) the price and the breakdown get twice a list's share of the height
        local WEIGHT = { price = 2, make = 2 }
        local shares = 0
        for _, k in ipairs(keys) do shares = shares + (WEIGHT[k] or 1) end
        local top = 0
        for i, f in ipairs(self.secs) do
            local key = keys[i]
            local each = key and math.floor(H * (WEIGHT[key] or 1) / math.max(1, shares)) or 0
            f:SetShown(key ~= nil)
            f.full = nil
            if key then
                f:ClearAllPoints()
                f:SetPoint("TOPLEFT", 4, -4 - top)
                f:SetPoint("RIGHT", -4, 0)
                f:SetHeight(each)
                top = top + each
                -- no title (the price): the answer starts at the top
                f.sum:ClearAllPoints()
                local untitled = (SEC_TITLE[key] or "") == ""
                if untitled then f.sum:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -9)
                else f.sum:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -5) end
                local ok, sum, more, btn = pcall(SectionTexts, key, id, s)
                if not ok then sum, more, btn = FT.C("dim", "—"), {}, nil end
                -- (Update 75) the price bar: under the answer, the lines after it move down
                local pb = key == "price" and state.priceBar or nil
                f.bar:SetShown(pb ~= nil)
                local barGap = pb and 22 or 0
                for k, t in ipairs(f.more) do
                    t:ClearAllPoints()
                    t:SetPoint("TOPLEFT", f.sum, "BOTTOMLEFT", 0, -5 - barGap - (k - 1) * UI.RowH(16))
                    t:SetPoint("RIGHT", -12, 0)
                end
                if pb then
                    local w = math.max(1, (f:GetWidth() or 200) - 24)
                    local span = math.max(1, pb.hi - pb.lo)
                    local function X(v) return math.floor(math.max(0, math.min(1, (v - pb.lo) / span)) * (w - 5) + 0.5) end
                    f.bar.normal:ClearAllPoints()
                    f.bar.normal:SetPoint("LEFT", f.bar, "LEFT", X(pb.normal), 0)
                    f.bar.now:ClearAllPoints()
                    f.bar.now:SetPoint("LEFT", f.bar, "LEFT", X(pb.now), 0)
                    UI.SetTexColor(f.bar.now, pb.now < pb.normal * 0.95 and "up" or (pb.now > pb.normal * 1.05 and "down" or "accent"), 1)
                end
                -- (no title: the answer shares the top line with the button, so it stops short of it)
                if untitled and btn then f.sum:SetPoint("RIGHT", f.btn, "LEFT", -8, 0) else f.sum:SetPoint("RIGHT", -12, 0) end
                f.title:SetText(SEC_TITLE[key])
                f.btn:SetShown(btn ~= nil)
                if btn then f.btn:SetLabel(btn[1]); f.btn.fn = btn[2]; f.btn:FitText(16) end
                -- as many extra lines as its share of the height holds
                local room = math.max(0, math.floor((each - UI.RowH(44) - barGap) / UI.RowH(16)))
                -- (v0.51) a list's long line takes two lines rather than ending in "...", room allowing
                do
                    -- (v0.52: every section's long lines wrap, not only the lists')
                    more = more or {}
                    f.full = { sum, unpack(more) }
                    local lines = {}
                    if LIST_SECTION[key] then
                        f.sum:SetFont(UI.FONT, UI.Size(12), "")
                        local a, b = UI.SplitLine(f.sum, sum or "")
                        if b then sum = a; lines[1] = "   " .. b end
                    end
                    for _, line in ipairs(more) do lines[#lines + 1] = line end
                    local probe = f.more[1]
                    probe:SetFont(UI.FONT, UI.Size(LIST_SECTION[key] and 12 or 11), "")
                    local wrapped = {}
                    for i, line in ipairs(lines) do
                        local x, y = UI.SplitLine(probe, line)
                        wrapped[#wrapped + 1] = x
                        -- (a second line only while the lines after it still fit)
                        if y and #wrapped + 1 + (#lines - i) <= room then wrapped[#wrapped + 1] = "   " .. y end
                    end
                    more = wrapped
                end
                local shown = {}
                -- (a line fitted before remembers its text and fits it again on a resize: not an old item's)
                f.sum.fitText = nil
                for k, t in ipairs(f.more) do
                    t.fitText = nil
                    local line = (k <= room) and more and more[k] or nil
                    t:SetShown(line ~= nil)
                    if line then t:SetText(line); shown[#shown + 1] = t end
                end
                f.sum:SetText(sum or "")
                -- one size per section: a list has every line the same size; whatever must shrink to fit shrinks
                -- the whole section by the same step
                local list = LIST_SECTION[key]
                local sumSize, moreSize = list and 12 or 13, list and 12 or 11
                local fits
                for k = 0, 3 do
                    f.sum:SetFont(UI.FONT, UI.Size(sumSize) - k, "")
                    fits = (f.sum:GetStringWidth() or 0) <= (f.sum:GetWidth() or 0) + 0.5
                    for _, t in ipairs(shown) do
                        t:SetFont(UI.FONT, UI.Size(moreSize) - k, "")
                        if (t:GetStringWidth() or 0) > (t:GetWidth() or 0) + 0.5 then fits = false end
                    end
                    if fits then break end
                end
                -- still too long at the smallest step: the long lines drop their last parts (after " · ")
                if not fits then
                    UI.FitBits(f.sum, f.sum:GetText() or "")
                    for _, t in ipairs(shown) do UI.FitBits(t, t:GetText() or "") end
                end
                f.line:SetShown(i < #keys)
            end
        end
    end
    box:HookScript("OnSizeChanged", function(self) if state.selected then self:Lay(state.selected, FT.An.Stats(state.selected)) end end)
    return box
end

local function BuildItemView(parent)
    local v = CreateFrame("Frame", nil, parent)
    v:SetAllPoints()

    -- head: back to the market's home, icon, name, the line under it; price, its move, how old
    v.back = UI.Button(v, "< " .. L["Market"], 10, 22, "default", function() T.Home() end)
    v.back:FitText(18)
    v.back:SetPoint("TOPLEFT", 0, -12)
    v.back:SetTip(L["Market"], L["Back to the market's home: its mood, the value listed, the week, what's moving."])
    v.icon = UI.Icon(v, 38)
    v.icon:SetPoint("TOPLEFT", v.back, "TOPRIGHT", 10, 8)
    v.icon:EnableMouse(true)
    UI.Hover(v.icon, function(self) UI.TipItem(self, state.selected) end)
    v.name = UI.Text(v, 16, "text")
    v.name:SetPoint("TOPLEFT", v.icon, "TOPRIGHT", 10, -1)
    -- (95.6, a CurseForge request: "the ability to copy an item name that we are looking at in the market for easy
    -- copy paste into the auction house") a click on the name: the name in a box, selected - Ctrl+C copies it (the
    -- game lets no addon write the clipboard itself); Esc, Enter or a click away puts the name back. Shift-click: in
    -- the chat you're typing in, or at the auction house its search
    v.nameHit = CreateFrame("Button", nil, v)
    v.nameHit:SetPoint("TOPLEFT", v.name, "TOPLEFT", -2, 2)
    v.nameHit:SetPoint("BOTTOMRIGHT", v.name, "BOTTOMRIGHT", 2, -2)
    v.copy = CreateFrame("EditBox", nil, v)
    v.copy:SetAutoFocus(false)
    v.copy:SetFont(UI.FONT, UI.Size(14), "")
    v.copy:SetTextColor(UI.RGB("text"))
    v.copy:SetTextInsets(6, 6, 0, 0)
    UI.Fill(v.copy, "bg2")
    UI.Border(v.copy, "accent", 0.9)
    v.copy:SetPoint("LEFT", v.name, "LEFT", -6, 0)
    v.copy:SetSize(260, UI.ControlH(24))
    v.copy:Hide()
    local function CopyDone(self)
        self:Hide()
        v.name:Show()
    end
    v.copy:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    v.copy:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    v.copy:SetScript("OnEditFocusLost", CopyDone)
    -- (it stays the name: what's typed into it is put back, selected)
    v.copy:SetScript("OnTextChanged", function(self, user)
        if user and self.name and self:GetText() ~= self.name then self:SetText(self.name); self:HighlightText() end
    end)
    function T.CopyName()
        local name = state.selected and FT.Name(state.selected)
        if not name then return false end
        v.copy.name = name
        v.copy:SetText(name)
        v.copy:SetWidth(math.min(math.max(140, v.name:GetStringWidth() + 24), math.max(140, v.name:GetWidth() + 12)))
        v.name:Hide()
        v.copy:Show()
        v.copy:SetFocus()
        v.copy:HighlightText()
        return true
    end
    v.nameHit:SetScript("OnClick", function(self, button)
        if not state.selected then return end
        if IsModifiedClick and IsModifiedClick("CHATLINK") and UI.LinkInChat(state.selected) then return end
        T.CopyName()
    end)
    UI.Hover(v.nameHit, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Copy the name"], 1, 1, 1)
        TipLine(L["Click: the name, selected - press Ctrl+C to copy it, then paste it anywhere (Ctrl+V)."], TEXT, true)
        TipLine(FT.ahOpen and L["Shift-click: search it at the auction house."] or L["Shift-click: link it in chat."], QUIET, true)
        GameTooltip:Show()
    end)
    v.sub = UI.Text(v, 11, "dim")
    v.sub:SetPoint("TOPLEFT", v.name, "BOTTOMLEFT", 0, -5)
    -- (Update 82.2, a CurseForge request) what you paid: a click on the line sets it (shown when you hold some)
    v.subHit = CreateFrame("Button", nil, v)
    v.subHit:SetAllPoints(v.sub)
    v.subHit:SetScript("OnClick", function() if state.selected and FT.EditPaid then FT.EditPaid(state.selected) end end)
    UI.Hover(v.subHit, function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["What you paid"], 1, 1, 1)
        TipLine(L["Click to type what you paid each. Otherwise Wolf averages your auction house buys over everything you hold: what you farmed or looted counts as free."], TEXT, true)
        GameTooltip:Show()
    end)
    v.subHit:Hide()
    v.change = UI.Text(v, 14, "text", "RIGHT")
    v.change:SetPoint("TOPRIGHT", -2, -6)
    v.price = UI.Text(v, 22, "text", "RIGHT")
    v.price:SetPoint("RIGHT", v.change, "LEFT", -12, -1)
    v.priceAge = UI.Text(v, 10, "dim", "RIGHT")
    v.priceAge:SetPoint("TOPRIGHT", -2, -32)
    v.ring = UI.LiveRingFor(v, 9, function() return state.selected end)
    v.ring:SetPoint("RIGHT", v.priceAge, "LEFT", -5, 0)

    -- the verdict first, then Watch / Wowhead / Share
    v.share = UI.Button(v, L["Share"], 10, 24, "default", function() if state.selected then FT.ShareTip(state.selected) end end)
    v.share:FitText(22)
    v.share:SetPoint("TOPRIGHT", 0, -52)
    v.share:SetTip(L["Share"], L["A line about this item for guild chat: its price today against usual. You send it yourself (Enter)."])
    v.wowhead = UI.Button(v, L["Wowhead"], 10, 24, "default", function() if state.selected then FT.Farm.Wowhead(state.selected) end end)
    v.wowhead:FitText(22)
    v.wowhead:SetPoint("RIGHT", v.share, "LEFT", -6, 0)
    v.wowhead:SetTip(L["Wowhead"], L["Its page on Wowhead (WoW Forever): a link to copy into your browser."])
    -- (Update 72) one click: watched with its materials and recipe (or off the list); right-click: the menu
    v.watch = UI.Button(v, L["Watch"], 10, 24, "default", function(self, button)
        if not state.selected then return end
        if button == "RightButton" then UI.WatchMenu(state.selected, self) return end
        FT.Market.ToggleWatch(state.selected)
    end)
    v.watch:SetPoint("RIGHT", v.wowhead, "LEFT", -6, 0)
    -- (95.6) at the auction house: this item in its search, one click (no copying at all)
    v.ahSearch = UI.Button(v, L["Search the AH"], 10, 24, "primary", function()
        if state.selected and not FT.AHSearchName(state.selected) then FT.Tell(L["Open the auction house first."]) end
    end)
    v.ahSearch:FitText(22)
    v.ahSearch:SetPoint("RIGHT", v.watch, "LEFT", -6, 0)
    v.ahSearch:SetTip(L["Search the AH"], L["Puts this item's name in the auction house's search and searches it, as if you typed it."])
    v.ahSearch:Hide()
    -- (Update 75) Sell math (the calculator page) and Paid went: what buying or selling an amount comes to is a
    -- box here - type 5000 and the price section says what 5,000 cost and what selling them brings
    v.howMany = UI.Input(v, 118, 24, L["How many?"], function(text)
        local n = tonumber((text or ""):gsub("[,%s]", ""), 10)
        state.howMany = (n and n >= 1) and math.floor(n) or nil
        FT.Debounce("howMany", 0.2, function() if state.selected and T.ShowItem then T.ShowItem(state.selected) end end)
    end)
    v.howMany:SetPoint("RIGHT", v.watch, "LEFT", -6, 0)
    -- (95.6) Search the AH shows at the auction house only; How many? sits beside whichever is there
    function T.DrawAHSearch()
        if not v.ahSearch then return end
        v.ahSearch:SetShown(FT.ahOpen and true or false)
        v.howMany:ClearAllPoints()
        v.howMany:SetPoint("RIGHT", FT.ahOpen and v.ahSearch or v.watch, "LEFT", -6, 0)
    end
    -- (a moment after: Wolf marks the auction house open in its own handler)
    FT.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0, T.DrawAHSearch) end)
    FT.On("AUCTION_HOUSE_CLOSED", function() C_Timer.After(0, T.DrawAHSearch) end)
    UI.ClearButton(v.howMany, function()
        state.howMany = nil
        if state.selected and T.ShowItem then T.ShowItem(state.selected) end
    end)

    v.call = UI.Panel(v, "bg2", "accent")
    v.call:SetPoint("TOPLEFT", 0, -48)
    v.call:SetPoint("RIGHT", v.howMany, "LEFT", -10, 0)
    v.call:SetHeight(UI.RowH(34))
    v.call:EnableMouse(true)
    v.callBadge = UI.Badge(v.call, 84, 22)
    v.callBadge:SetPoint("LEFT", 10, 0)
    v.callSure = UI.Text(v.call, 11, "dim", "RIGHT")
    v.callSure:SetPoint("RIGHT", -10, 0)
    v.callText = UI.Text(v.call, 13, "text")
    v.callText:SetPoint("LEFT", v.callBadge, "RIGHT", 12, 0)
    v.callText:SetPoint("RIGHT", v.callSure, "LEFT", -10, 0)
    if v.callText.SetWordWrap then v.callText:SetWordWrap(true) end
    if v.callText.SetMaxLines then v.callText:SetMaxLines(4) end
    v.call:SetScript("OnEnter", function(self)
        if not (v.callWhy or v.callExtra or v.callProof or v.callOutlook) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["The call"], 1, 1, 1)
        UI.TipWords(v.callWhy, true)
        if v.callOther then GameTooltip:AddLine(v.callOther, 0.6, 0.64, 0.7, true) end
        if v.callExtra then GameTooltip:AddLine(v.callExtra, 0.4, 0.75, 1, true) end
        if v.callOutlook then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Outlook"], 1, 0.82, 0)
            UI.TipWords(v.callOutlook, true)
        end
        -- (Update 83) the proof: the same lines under every call
        if v.callProof and #v.callProof > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["The numbers"], 1, 0.82, 0)
            for _, line in ipairs(v.callProof) do UI.TipWords(line, true) end
        end
        GameTooltip:AddLine(L["Sure: this item did it before. Likely: items like it did. Guess: little to go by yet."], 0.6, 0.64, 0.7, true)
        GameTooltip:Show()
    end)
    v.call:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- the sections on the right, the chart on the left
    v.secs = BuildSections(v)
    -- below the verdict (it can take two lines), level with the chart's range buttons
    v.secs:SetPoint("TOPRIGHT", v, "TOPRIGHT", 0, -(48 + UI.RowH(34) + 10))
    v.secs:SetPoint("BOTTOMRIGHT", 0, 0)
    v.secs:SetWidth(SEC_W())
    v.range = UI.Segmented(v, UI.RANGES, function(r)
        FT.S.chartRange = r
        T.DrawChart()
    end, 20)
    v.range:SetPoint("TOPLEFT", v.call, "BOTTOMLEFT", 0, -10)
    v.chart = UI.Chart(v)
    v.chart:SetPoint("TOPLEFT", v.range, "BOTTOMLEFT", 0, -6)
    v.chart:SetPoint("BOTTOMRIGHT", v.secs, "BOTTOMLEFT", -10, 0)
    UI.Border(v.chart, "line")
    -- (Update 80) Price or Web: the chart's place shows the item's web instead (what it goes into, what it's made
    -- from, what's like it), Jay's idea from the brain's web
    v.web = UI.Web(v)
    v.web:SetAllPoints(v.chart)
    UI.Border(v.web, "line")
    v.web:Hide()
    v.view = UI.Segmented(v, { { "price", L["Price"] }, { "web", L["Web"] } }, function(m)
        FT.S.itemView = m
        T.DrawChart()
    end, 20)
    v.view:SetPoint("BOTTOMRIGHT", v.chart, "TOPRIGHT", 0, 6)
    -- (kept for the code that asks after them: there is no second chart, no Pro chart, no stats strip any more)
    v.pchart = CreateFrame("Frame", nil, v)
    v.pchart:Hide()
    return v
end

-- the name and the line under it stop before the price, its change and its age (cut with "...")
function T.FitHeader()
    local v = itemView
    local w = v and v:GetWidth()
    if not w or w <= 0 then return end
    local left = (v.back:GetWidth() or 0) + 10 + 38 + 10
    local top = 2 + v.change:GetStringWidth() + 12 + v.price:GetStringWidth() + 14
    local bottom = 2 + v.priceAge:GetStringWidth() + 5 + 9 + 14
    v.name:SetWidth(math.max(60, w - left - top))
    v.sub:SetWidth(math.max(60, w - left - bottom))
end

function T.UpdateWatchButton()
    local v = itemView
    if not (v and state.selected) then return end
    local on = FT.Market.IsWatched(state.selected)
    local hold = FT.db.longHold and FT.db.longHold[state.selected]
    v.watch:SetLabel((on and L["In watchlist"] or L["Watch"]) .. (hold and FT.C("accent", " *") or ""))
    v.watch:SetActive(on)
    v.watch:FitText(20)
end

function T.ApplyChartStyle()
    local v = itemView
    if not v then return end
    v.range:SetValue(FT.S.chartRange or "30D")
end

function T.DrawChart(keepView)
    local v = itemView
    local id = state.selected
    if not (v and id) then return end
    local web = FT.S.itemView == "web" and v.web ~= nil
    if v.view then v.view:SetValue(web and "web" or "price") end
    if v.web then
        v.web:SetShown(web)
        v.chart:SetShown(not web)
        v.range:SetShown(not web)
        if web then v.web:Set(id) return end
    end
    v.range:SetValue(FT.S.chartRange or "30D")
    v.chart:SetData(UI.PriceChartData(id, FT.S.chartTF, false), keepView)
end

-- (v0.61) your listing of an item: undercut (by how much, since when) or the cheapest
local function ListingBit(mine)
    local bit = string.format(L["your %s listed at %s"], FT.Num(mine.qty), FT.Money(math.ceil(mine.unit), "short"))
    if not mine.low then return FT.C("up", bit .. ", " .. L["the cheapest"]) end
    bit = bit .. ", " .. string.format(L["undercut by %s"], FT.Money(math.ceil(mine.unit) - mine.low, "short"))
    if mine.since then bit = bit .. " " .. string.format(L["since %s"], FT.TimeOfDay(mine.since)) end
    return FT.C("down", bit)
end

-- the line under an item's name, in this order: how risky it is, your listing of it, (v0.62) what you paid and how
-- it stands now, its category and subcategory, how many you have
local function ItemSubLine(id, s, own)
    local parts = {}
    local function Add(bit) if bit and bit ~= "" then parts[#parts + 1] = bit end end
    for _, bit in ipairs(UI.RiskHead(s)) do Add(bit) end
    local mine = FT.Owned and FT.Owned.Mine and FT.Owned.Mine(id)
    Add(mine and ListingBit(mine))
    Add(FT.PaidText and FT.PaidText(id))
    local cls, sub = FT.ItemClass(id)
    if cls then
        local clsName = ClassName(cls)
        Add(clsName)
        local subName = sub and SubName(cls, sub, "")
        if subName ~= clsName then Add(subName) end
    end
    if own > 0 then Add(FT.C("text", string.format(L["you have %s"], FT.Num(own)))) end
    return parts
end

function T.ShowItem(id, keepView)
    if not itemView then return end
    overview:Hide()
    itemView:Show()
    local v = itemView
    -- (Update 75) a new item starts with the How many? box empty
    if state.howManyFor ~= id then
        state.howManyFor, state.howMany = id, nil
        if v.howMany and (v.howMany:GetText() or "") ~= "" then v.howMany:SetValue("") end
    end
    local _, _, icon = FT.Item(id)
    v.icon:SetIcon(icon)
    v.name:SetText(FT.ItemText(id, 40))
    if v.copy and v.copy:IsShown() then v.copy:ClearFocus() end
    if T.DrawAHSearch then T.DrawAHSearch() end
    local own = FT.Port.Count(id)
    v.subHit:SetShown(own > 0)
    local s = FT.An.Stats(id)
    UI.FitBits(v.sub, table.concat(ItemSubLine(id, s, own), FT.C("dim", "  ||  ")))
    v.price:SetText(s.price and FT.Money(s.price, "short") or "—")
    v.change:SetText(FT.Pct(s.ch1) .. FT.C("dim", " " .. L["24h"]))
    v.priceAge:SetText(UI.PriceAgeText(id, s))

    -- the call: for you - selling if you have it, else buying - with how sure it is and its record
    local call = FT.Call(id) -- (Update 74) the one call
    v.callBadge:Set(call.kind, nil, call.strength, id)
    -- (Update 74) how sure, on the line; its record in the hover (the reason keeps the room)
    v.callSure:SetText(call.conf and FT.An.ConfText(call.conf) or "")
    -- (Update 74) a buy says how many (days of sales) and the week's cheapest and best day
    local extra = {}
    -- (Update 85) your gold is what cuts it: say so instead of a smaller number that reads like the market's
    if call.size and call.afford then extra[#extra + 1] = L["buy what you can afford"]
    elseif call.size then extra[#extra + 1] = string.format(L["buy about %s (%s of sales)"], FT.Num(call.size),
        call.sizeDays and call.sizeDays >= 1 and string.format(L["%d days"], math.floor(call.sizeDays + 0.5)) or L["under a day"]) end
    if call.when then extra[#extra + 1] = call.when end
    -- (Update 81) the Outlook's week, short, on the line when it fits; the whole of it in the hover
    local ol = FT.Outlook and FT.Outlook.For(id)
    -- (Update 82, the audit) said once each: the week's range on the line, the Outlook in the hover without a reason
    -- the call's own reasons already give
    local dup = ol and ol.why[1] and call.detail and tostring(call.detail):find(ol.why[1], 1, true)
    v.callOutlook = ol and FT.Outlook.Line(ol, dup) or nil
    local extraHover = #extra > 0 and table.concat(extra, "  ·  ") or nil
    if ol and (ol.lean ~= "flat" or ol.hold) then
        extra[#extra + 1] = string.format(L["week: %s to %s"], FT.Outlook.P(ol.low), FT.Outlook.P(ol.high))
    end
    -- (Update 83) Intel feeds the brain only (the call's reasons carry it); the hover shows the numbers behind the call
    v.callProof = FT.Trust and FT.Trust.Proof(id, call) or nil
    -- (on the line when it fits beside a short reason; the rest in the call's hover)
    local extraText = #extra > 0 and table.concat(extra, "  ·  ") or nil
    local short = extraText and #(call.text or "") + #extraText <= 80
    v.callText:SetText((call.text or "") .. (short and FT.C("dim", "  ·  " .. extraText) or ""))
    v.callExtra = short and extraHover or extraText
    -- a long reason takes a second line: the panel grows, the chart and the sections move down
    -- (v0.52: up to four in the compact window at the largest text, never cut)
    -- (three lines at most: past that the text steps down a size or two rather than squeezing the chart)
    local lines, size
    for k = 0, 2 do
        size = UI.Size(13) - k
        v.callText:SetFont(UI.FONT, size, "")
        lines = math.max(1, math.ceil((v.callText:GetStringWidth() or 0) / math.max(1, (v.callText:GetWidth() or 400) - 4)))
        if lines <= 3 then break end
    end
    lines = math.min(lines, 4)
    local ch = math.max(UI.RowH(34), lines * (size + 5) + 18)
    v.call:SetHeight(ch)
    v.secs:SetPoint("TOPRIGHT", v, "TOPRIGHT", 0, -(48 + ch + 10))
    v.callWhy = call.detail
    v.callOther = call.other

    T.ApplyChartStyle()
    T.DrawChart(keepView)
    v.secs:SetWidth(SEC_W())
    v.secs:Lay(id, s)
    T.UpdateWatchButton()
    T.LayoutRight()
    T.FitHeader()
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
function T.Build(p)
    page = p
    BuildList(p)
    center = CreateFrame("Frame", nil, p)
    overview = BuildOverview(center)
    overview:Hide()
    itemView = BuildItemView(center)
    itemView:Hide()
    -- (the craft breakdown is the Craft it section now; the old panel stays built, out of sight)
    mats = UI.Materials(p, function(id) T.Select(id) end)
    mats:Hide()
    T.OnLayout()
end

function T.LayoutRight()
    if not center then return end
    center:ClearAllPoints()
    center:SetPoint("TOPLEFT", LEFT_W + 18, -8)
    center:SetPoint("BOTTOMRIGHT", -8, 8)
    if mats then mats:Hide() end
end

function T.OnLayout()
    if not page then return end
    itemView.compact = FT.Compact()
    if itemView.secs then itemView.secs:SetWidth(SEC_W()) end
    T.LayoutRight()
end

-- the list scrolled to the item you have open
function T.ShowSelectedInList()
    if not (list and state.selected) then return end
    for i, x in ipairs(list.items) do
        if x.id == state.selected and not x.child then
            list:ScrollTo(i)
            return
        end
    end
end

---------------------------------------------------------------------------
-- The filters panel (the button next to the search box)
---------------------------------------------------------------------------
local function FiltersChanged()
    if T.filterBtn then T.filterBtn:SetActive(FiltersOn()) end
    Requery(0.2)
end

-- a quality's name in its colour ("Rare" in blue)
local function QualityName(q)
    return "|c" .. FT.QualityHex(q) .. (_G["ITEM_QUALITY" .. q .. "_DESC"] or tostring(q)) .. "|r"
end

-- a popup closed by a click anywhere else on the screen (a see-through layer under it while it shows)
local function ClickAway(p)
    local away = CreateFrame("Button", nil, UIParent)
    away:SetAllPoints(UIParent)
    away:SetFrameStrata(p:GetFrameStrata())
    away:SetFrameLevel(p:GetFrameLevel() - 10)
    away:SetScript("OnClick", function() p:Hide() end)
    away:Hide()
    p:HookScript("OnShow", function() away:Show() end)
    p:HookScript("OnHide", function() away:Hide() end)
end

-- a panel filled top to bottom: each piece at the left edge, the next under it
local function Stack(p)
    local s = { y = -12 }
    function s:Add(piece, height)
        piece:SetPoint("TOPLEFT", 14, self.y)
        self.y = self.y - height
        return piece
    end
    function s:Gap(h) self.y = self.y - h end
    function s:Title(text)
        local t = UI.Text(p, 12, "accent")
        t:SetText(text)
        return self:Add(t, 22)
    end
    -- a dropdown the panel's width, set to `value`
    function s:Choice(options, value, onPick)
        local dd = UI.Dropdown(p, 192, options, onPick)
        dd:SetHeight(22)
        dd:SetValue(value)
        return self:Add(dd, 28)
    end
    -- a check box that sets a filter
    function s:Check(label, onSet, height)
        return self:Add(UI.Check(p, label, function(on)
            onSet(on)
            FiltersChanged()
        end), height or 24)
    end
    return s
end

-- the list's orders (clicking a column title in the list sorts too)
local SORT_CHOICES = { { "cap", "Market value" }, { "ch1", "24h change" }, { "ch7", "7d change" }, { "price", "Price" },
    { "qty", "Listed" }, { "name", "Name" } }

local function BuildFilters()
    local p = CreateFrame("Frame", nil, UIParent)
    p.__wolf = true -- (89.10: its items link in chat on a shift-click)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetFrameLevel(60)
    p:SetClampedToScreen(true)
    p:EnableMouse(true)
    p:SetWidth(220)
    UI.Skin(p, "popup", "bg1")
    ClickAway(p)
    local s = Stack(p)

    -- the required level, from - to
    s:Title(L["Levels"])
    local function LevelBox(onSet)
        local e = UI.Input(p, 48, 22, "", function(text)
            onSet(tonumber(text))
            FiltersChanged()
        end)
        e:SetNumeric(true)
        e:SetMaxLetters(3)
        e:SetJustifyH("CENTER")
        return e
    end
    p.min = s:Add(LevelBox(function(lvl) filt.min = lvl end), 34)
    local dash = UI.Text(p, 12, "muted")
    dash:SetText("-")
    dash:SetPoint("LEFT", p.min, "RIGHT", 6, 0)
    p.max = LevelBox(function(lvl) filt.max = lvl end)
    p.max:SetPoint("LEFT", dash, "RIGHT", 6, 0)

    p.usable = s:Check(L["Usable only"], function(on) filt.usable = on end)
    if CanCollect() then p.uncollected = s:Check(L["Not collected only"], function(on) filt.uncollected = on end) end
    s:Gap(6)

    s:Title(L["Quality"])
    p.quality = {}
    for _, q in ipairs(QUALITIES) do p.quality[q] = s:Check(QualityName(q), function(on) filt.quality[q] = on end, 22) end
    s:Gap(8)

    -- what kind: the category, then its subcategory (armor: cloth, leather...; trade goods: cloth, metal...)
    s:Title(L["Category"])
    local categories = { { "all", L["All categories"] } }
    for _, c in ipairs(CLASSES) do categories[#categories + 1] = { c, ClassName(c) } end
    categories[#categories + 1] = { "other", L["Other"] }
    T.clsDD = s:Choice(categories, state.cls, function(cls)
        state.cls, state.sub = cls, "all"
        T.RefreshList()
    end)
    T.subDD = s:Choice({ { "all", L["All subcategories"] } }, state.sub, function(sub)
        state.sub = sub
        T.RefreshList()
    end)
    s:Gap(6)

    s:Title(L["Sort"])
    local sorts = {}
    for i, x in ipairs(SORT_CHOICES) do sorts[i] = { x[1], L[x[2]] } end
    T.sortDD = s:Choice(sorts, state.sort, function(key) T.header:SortBy(key) end)
    s:Gap(6)

    -- everything back: the filters, the category, the tag (Update 82)
    p.reset = s:Add(UI.Button(p, L["Reset"], 10, 22, "default", function()
        T.ResetFilters()
        if FT.S.tagPick then FT.S.tagPick.market = "all" end
        if T.tagDD then T.tagDD:SetValue("all") end
        state.cls, state.sub = "all", "all"
        T.clsDD:SetValue("all")
        T.SyncFilters()
        T.RefreshList()
    end), 34)
    p.reset:FitText(24)
    p:SetHeight(-s.y)
    p:Hide()
    T.filterPanel = p
    return p
end

-- the panel shows what is set
function T.SyncFilters()
    local p = T.filterPanel
    if not p then return end
    p.min:SetValue(filt.min and tostring(filt.min) or "")
    p.max:SetValue(filt.max and tostring(filt.max) or "")
    p.usable:SetChecked(filt.usable)
    if p.uncollected then p.uncollected:SetChecked(filt.uncollected) end
    for q, box in pairs(p.quality) do box:SetChecked(filt.quality[q]) end
    if T.clsDD then T.clsDD:SetValue(state.cls) end
    if T.sortDD then T.sortDD:SetValue(state.sort) end
end

function T.ResetFilters()
    filt.min, filt.max, filt.usable, filt.uncollected = nil, nil, false, false
    EveryQuality()
    FiltersChanged()
end

-- the panel under the button (at the window's scale), or away again
function T.ToggleFilters(button)
    local p = T.filterPanel or BuildFilters()
    if p:IsShown() then return p:Hide() end
    p:SetScale(button:GetEffectiveScale() / UIParent:GetEffectiveScale())
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", button, "BOTTOMLEFT", 0, -2)
    T.SyncFilters()
    p:Show()
end

-- every item again before a search: All, no category, no filters
local function FromEverything()
    state.filter, state.cls, state.sub = "all", "all", "all"
    if FiltersOn() then
        T.ResetFilters()
        T.SyncFilters()
    end
    for _, c in ipairs(T.chips or {}) do c:SetOn(c.key == "all") end
    if T.clsDD then T.clsDD:SetValue("all") end
end

-- An item opened from elsewhere (Craft, Signals, Portfolio, the ticker, the item window): the list shows just
-- it - its exact name in quotes in the search box, the filters back to all. × brings the whole list back.
-- (Picking an item in the list itself leaves the list as it is.) No name yet: the box gets it when it comes.
function T.Focus(id)
    if not id then return end
    if not page then FT.Show("market") end
    FromEverything()
    local name = FT.Name(id) or FT.Item(id)
    state.focusFor = not name and id or nil
    state.search = name and ('"' .. name .. '"') or ""
    state.only, state.onlySearch = name and id or nil, state.search
    if T.searchBox then T.searchBox:SetValue(state.search) end
    T.MirrorHeader()
    T.RefreshList()
    T.Select(id)
end

-- (Update 77) the header's box shows what the list is filtered by (its x clears it), and typing there filters it
function T.MirrorHeader()
    local box = FT.MainRefs and FT.MainRefs.search
    if not box or box:HasFocus() then return end
    T.mirroring = true
    box:SetValue(state.search or "")
    T.mirroring = nil
    if FT.PageFilterSet then FT.PageFilterSet("market", state.search or "") end
end

function T.HeaderFilter(text)
    if T.mirroring then return end
    text = text or ""
    if text ~= state.onlySearch then state.only = nil end
    state.search, state.focusFor = text, nil
    if T.searchBox then T.searchBox:SetValue(text) end
    Requery(0.25)
end

function T.Select(id)
    if not id then return end
    if not page then FT.Show("market") end
    state.selected, state.home = id, false
    FT.db.ui = FT.db.ui or {}
    FT.db.ui.lastItem = id
    FT.Hist.Viewed(id)
    if list then list:Refresh() end
    T.ShowItem(id)
    FT.Scanner.LiveNow(id)
end

-- the item kept live at the auction house: the one open here
function T.LiveItem()
    return itemView and itemView:IsVisible() and state.selected or nil
end

-- and the materials of one craft of it (when they show): its cost and profit follow the market too
function T.LiveItems()
    local id = T.LiveItem()
    if not id then return nil end
    local out = { id }
    if mats and mats:IsVisible() and mats.r then
        for _, m in ipairs(FT.Craft.MarketMaterials(mats.r)) do out[#out + 1] = m end
    end
    return out
end

-- a live price came in (id), or the auction house opened or closed (nil)
function T.OnLive(_, id)
    if list then list:Refresh() end
    local ours = id == nil or id == state.selected or (mats and mats:IsShown() and mats:Has(id))
    if state.selected and itemView and itemView:IsShown() and ours then
        T.ShowItem(state.selected, true)
    end
end

function T.OnShow()
    FT.Market.EnsureFresh()
    -- an item about to open: it draws the list once itself (not twice)
    if T.opening then return end
    T.Refresh()
end

function T.Refresh()
    T.RefreshList(true)
    T.RefreshRight()
end

function T.RefreshRight()
    if state.home and not state.selected then return T.ShowOverview() end
    if not state.selected then
        -- v0.42: no overview (Today has it): the item you opened last, else the first in the list
        local last = FT.db.ui and FT.db.ui.lastItem
        local first = list and list.items and list.items[1]
        state.selected = (last and FT.Market.Row and FT.Market.Row(last) and last) or (first and first.id) or last
        if list then list:Refresh() end
    end
    if state.selected then
        T.ShowItem(state.selected, true)
    else
        T.ShowOverview()
    end
end

-- new data while you look (not a click): the list this frame, the overview or the item the next - two short
-- frames, not one long one
function T.RefreshSoft()
    T.RefreshList(true)
    C_Timer.After(0, function() if page and page:IsVisible() then T.RefreshRight() end end)
end

-- Escape-like: back to the overview
-- the item open (nil: the overview)
function T.Selected()
    return state.selected
end

-- (for the tests) the market's home and the item page
function T.Views() return overview, itemView end

function T.ClearSelection()
    T.Home()
end

-- back to the market's home: the overview (mood, listed value, the week, what's moving)
-- (v0.61) the item page's chart (for the tests)
function T.ItemChart() return itemView and itemView.chart end

-- (v0.61) the item open (nil: the market's home), for Back and Forward
function T.CurrentItem() return (not state.home) and state.selected or nil end

function T.Home()
    state.selected, state.home = nil, true
    if list then list:Refresh() end
    if page and page:IsVisible() then T.ShowOverview() end
end

-- the watchlist changed (a menu, another page): the Watch button and the list follow
FT.On("FT_WATCH_CHANGED", function()
    if not FT.IsShown() then return end
    T.UpdateWatchButton()
    T.RefreshList(true)
end)
