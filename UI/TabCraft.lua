-- Wolf: Craft (Update 133, Jay's C1-C3). Two questions in order: which profession (the chips on top, your skill on
-- the ones you have), then what job - Make (every recipe of it, profit as a column, what you don't know yet dimmed
-- with Learn) or Grow (the route to 300 on the left, the recipes to unlock on the right: trainer, vendor, drops,
-- Merchant's Favor and Waylaid Crates). Mass craft is a cart, not a page: its button in the corner opens a drawer over
-- whatever you're on, every profession's batches in it. (The old page - Profit crafts / Level it up, the recipes I
-- know / all recipes, the detail's charts, Mass craft's own page: tools/archive/update-133/UI/TabCraft.lua.)
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.craft = T

local state = { prof = nil, view = "make", pays = true, canMake = false, newOnly = false, search = "", selected = nil,
    way = "cheap" }
local page, makeBox, growBox, cratesBox, cart
local profChips, filterChips = {}, {}
local PICK_W, UNLOCK_W = 250, 430
local BATCH_MAX = 20
local NEW_ID = 200000 -- Forever's own items: ids from here up
-- (Update 76) crafting professions only: gathering levels by gathering (Make gold > Farm)
local GATHERING = { Herbalism = true, Skinning = true, Mining = true, Fishing = true }
local SECONDARY = { Cooking = true, ["First Aid"] = true }

local function ProfName(key) return L[key] or key end
local function Money(v) return FT.Money(math.floor((v or 0) + 0.5), "short") end
local function Gold(v) return FT.Money(math.floor(((v or 0) + 5000) / 10000) * 10000, "short") end

-- your skill in a profession: this character's, else your best other character's on this side
local function SkillOf(prof)
    local mine = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs() or {}
    if mine[prof] then return mine[prof], true end
    local any = FT.Me and FT.Me.Profs and FT.Me.Profs() or {}
    return any[prof], false
end

-- every crafting profession there are recipes for: the main ones A to Z, then Cooking and First Aid
local function Professions()
    local seen, out = {}, {}
    for _, r in ipairs(FT.Craft.AllRecipes() or {}) do
        local p = r.prof
        if p and p ~= "?" and not seen[p] and not GATHERING[p] then
            seen[p] = true
            out[#out + 1] = p
        end
    end
    table.sort(out, function(a, b)
        if (SECONDARY[a] or false) ~= (SECONDARY[b] or false) then return not SECONDARY[a] end
        return ProfName(a) < ProfName(b)
    end)
    return out
end

-- the profession Craft opens on: this character's best crafting one, else your others', else the first
local function DefaultProf(profs)
    local best
    for _, set in ipairs({ FT.Me and FT.Me.MyProfs and FT.Me.MyProfs() or {}, FT.Me and FT.Me.Profs and FT.Me.Profs() or {} }) do
        for p, n in pairs(set) do
            if not GATHERING[p] and not SECONDARY[p] and (not best or n > best[2]) then best = { p, n } end
        end
        if best then return best[1] end
    end
    return profs[1]
end

-- a recipe's name or what it makes holds the search (folded: case and accents don't count)
local function NameHas(r, search)
    local made = FT.Fold(FT.Name(r.output) or r.name or "")
    return made:find(search, 1, true) ~= nil or FT.Fold(r.name or ""):find(search, 1, true) ~= nil
end

local function Known(r) return next(r.knownBy or {}) ~= nil end
local function IsNew(r) return (r.output or 0) >= NEW_ID end

---------------------------------------------------------------------------
-- Make: the rows
---------------------------------------------------------------------------
-- Craft for profit's numbers (FT.Craft.ProfitCrafts, worked out in the background): by recipe
local function ProfitIndex()
    local m = {}
    for _, c in ipairs(FT.Craft.ProfitCrafts() or {}) do if c.recipe then m[c.recipe.key] = c end end
    return m
end

-- each recipe of the profession: { r, e, known, new, profit (a craft), perDay (sells a day), daily (gold a day), ready }
function T.MakeRows()
    local prof = state.prof
    local search = state.search ~= "" and FT.Fold(state.search) or nil
    local pc = ProfitIndex()
    local ready = {}
    for _, c in ipairs(FT.Craft.ReadyCooldowns and FT.Craft.ReadyCooldowns() or {}) do
        local id = c.recipe and c.recipe.output
        if id then ready[id] = c.who or true end
    end
    local out, total = {}, 0
    for _, r in ipairs(FT.Craft.AllRecipes() or {}) do
        if r.prof == prof then
            total = total + 1
            local e = FT.Craft.Eval(r)
            local c = pc[r.key]
            local rate = e.stats and e.stats.sales
            local perDay = c and c.perDay or (rate and (rate.sold or 0) >= 3 and rate.perDay) or nil
            local profit = c and c.profit or e.profit
            local daily = c and c.daily or ((profit and profit > 0 and perDay) and profit * math.min(perDay / (r.outputQty or 1), BATCH_MAX)) or nil
            local x = { r = r, e = e, known = Known(r), new = IsNew(r), profit = profit, perDay = perDay, daily = daily,
                ready = ready[r.output] }
            local keep = (not state.pays or (profit and profit > 0)) and (not state.newOnly or x.new)
                and (not search or NameHas(r, search))
            if keep and state.canMake then
                local card = { r = r, e = e, crafts = 1 }
                pcall(FT.Queue.Card, card)
                x.can = card.canMake or 0
                keep = x.known and x.can >= 1
            end
            if keep then out[#out + 1] = x end
        end
    end
    table.sort(out, function(a, b)
        if (a.ready ~= nil) ~= (b.ready ~= nil) then return a.ready ~= nil end
        local da, db = a.daily or -1, b.daily or -1
        if da ~= db then return da > db end
        local pa, pb = a.profit or -math.huge, b.profit or -math.huge
        if pa ~= pb then return pa > pb end
        return (a.r.key or "") < (b.r.key or "")
    end)
    return out, total
end

-- the batch Make offers for a recipe: what sells in a day, 1 to 20
local function BatchOf(x)
    local per = x and x.perDay
    if not per then return 5 end
    return math.max(1, math.min(BATCH_MAX, math.floor(per / math.max(x.r.outputQty or 1, 1) + 0.5)))
end
T.BatchOf = BatchOf

---------------------------------------------------------------------------
-- The top: the professions' chips and the Mass craft cart; under them Make | Grow, the view's filters and the search;
-- then one line on what the view shows
---------------------------------------------------------------------------
local function Row(p, y, h)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 8, y)
    f:SetPoint("TOPRIGHT", -8, y)
    f:SetHeight(h or 26)
    return f
end

-- a small tag (NEW, READY): its word on a soft square of its colour
local function Tag(parent, word, color)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(40, 16)
    f.bg = UI.RoundTex(f, "BACKGROUND", color, 0.18)
    f.bg:SetAllPoints()
    f.text = UI.Text(f, 9, color, "CENTER")
    f.text:SetPoint("CENTER")
    function f:Set(w, c)
        self.text:SetText(w)
        UI.SetTextColor(self.text, c)
        UI.SetTexColor(self.bg, c, 0.18)
        self:SetWidth(math.ceil(self.text:GetStringWidth()) + 12)
    end
    f:Set(word, color)
    return f
end

local function UpdateCartButton()
    local b = T.cartBtn
    if not b then return end
    local n = 0
    for _ in pairs(FT.Queue.Plan and select(1, FT.Queue.Plan()) or {}) do n = n + 1 end
    b.count:SetText(tostring(n))
    b.badge:SetShown(n > 0)
    b.count:SetShown(n > 0)
    b:SetActive(cart and cart:IsShown() or false)
end
T.UpdateCartButton = UpdateCartButton

local function BuildTop(p)
    T.bar = Row(p, -8, 26)
    T.cartBtn = UI.Button(T.bar, L["Mass craft"], 120, 26, "default", function() T.ToggleCart() end)
    T.cartBtn:SetPoint("TOPRIGHT", 0, 0)
    T.cartBtn.label:ClearAllPoints()
    T.cartBtn.label:SetPoint("CENTER", -10, 0)
    T.cartBtn.badge = UI.RoundTex(T.cartBtn, "ARTWORK", "accent", 1)
    T.cartBtn.badge:SetSize(18, 18)
    T.cartBtn.badge:SetPoint("RIGHT", -8, 0)
    T.cartBtn.count = UI.Text(T.cartBtn, 10, "bg1", "CENTER")
    T.cartBtn.count:SetPoint("CENTER", T.cartBtn.badge, "CENTER", 0, 0)
    T.cartBtn:SetTip(L["Mass craft"], L["What you're making a lot of, every profession's: what's missing, what it brings, and one shopping list. Add to it from Make."])

    T.bar2 = Row(p, -40, 24)
    T.viewSeg = UI.Segmented(T.bar2, { { "make", L["Make"] }, { "grow", L["Grow"] } }, function(v) T.SetView(v) end, 24)
    T.viewSeg:SetPoint("LEFT")
    T.viewSeg:SetValue(state.view)
    T.search = UI.Input(T.bar2, 200, 24, L["Search"], function(t)
        state.search = t or ""
        FT.Debounce("craftSearch", 0.25, function() T.Refresh() end)
    end)
    T.search:SetPoint("RIGHT")
    T.summary = UI.Text(p, 11, "dim")
    T.summary:SetPoint("TOPLEFT", 10, -72)
    T.summary:SetPoint("RIGHT", p, "RIGHT", -10, 0)
end

-- the profession chips: "Engineering 265" on the ones you have, the rest quiet
local function FillChips()
    local profs = Professions()
    local has = false
    for _, p in ipairs(profs) do if p == state.prof then has = true end end
    if not has then state.prof = DefaultProf(profs) end
    local shown = {}
    for i, prof in ipairs(profs) do
        local chip = profChips[i]
        if not chip then
            chip = UI.Chip(T.bar, "", function(self)
                state.prof, state.selected = self.key, nil
                T.Refresh()
            end)
            chip:SetHeight(26)
            profChips[i] = chip
        end
        chip.key = prof
        local skill = SkillOf(prof)
        chip:SetLabel(ProfName(prof) .. (skill and ("  " .. FT.C(prof == state.prof and "accent" or "muted", tostring(skill))) or ""))
        chip:SetOn(prof == state.prof)
        if not skill and prof ~= state.prof then UI.SetTextColor(chip.label, "dim") end
        chip.has = skill ~= nil
        chip:Show()
        shown[#shown + 1] = chip
    end
    UI.HideFrom(profChips, #profs + 1)
    UI.RowLayout(T.bar, shown, 0, 0, 5)
end
function T.ProfChips() return profChips end
function T.growChips() return filterChips end
function T.SetProf(key) state.prof = key; state.selected = nil end

-- the view's filters: Make's Pays / Can make now / New in Forever; Grow's Cheapest route / Fastest route
local FILTERS = {
    make = { { "pays", "Pays" }, { "canMake", "Can make now" }, { "newOnly", "New in Forever" } },
    grow = { { "cheap", "Cheapest route" }, { "guide", "Fastest route" } },
}
local function FillFilters()
    local defs = FILTERS[state.view] or {}
    local shown = {}
    for i, d in ipairs(defs) do
        local chip = filterChips[i]
        if not chip then
            chip = UI.Chip(T.bar2, "", function(self)
                if state.view == "grow" then state.way = self.key
                else state[self.key] = not state[self.key] end
                T.Refresh()
            end)
            chip:SetHeight(22)
            filterChips[i] = chip
        end
        chip.key = d[1]
        chip:SetLabel(L[d[2]])
        chip:SetOn(state.view == "grow" and state.way == d[1] or (state.view ~= "grow" and state[d[1]]))
        chip:Show()
        shown[#shown + 1] = chip
    end
    UI.HideFrom(filterChips, #defs + 1)
    local x = T.viewSeg:GetWidth() + 14
    for _, chip in ipairs(shown) do
        chip:ClearAllPoints()
        chip:SetPoint("LEFT", T.bar2, "LEFT", x, 0)
        x = x + chip:GetWidth() + 6
    end
    local placeholder = string.format(L["Search %s..."], ProfName(state.prof or ""):lower())
    T.search.ph:SetText(placeholder)
end

---------------------------------------------------------------------------
-- Make: every recipe of the profession, by gold a day; the one picked on the right
---------------------------------------------------------------------------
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
    c.btn = UI.Button(c, L["+ Mass craft"], 92, 22, "default", function(self)
        local x = self.x
        if not x then return end
        if x.known then
            FT.Queue.Add(x.r.key, BatchOf(x))
            FT.Print(string.format(L["In Mass craft: %d x %s."], BatchOf(x), FT.ItemText(x.r.output, 40)))
        else
            state.selected = x.r.key
            T.SetView("grow")
            T.FocusUnlock(x.r.key)
        end
    end)
    c.btn:SetPoint("RIGHT", 0, 0)
    return c
end

local function DrawMake(row, x)
    local c = row.cells
    c.name.icon:SetItem(x.r.output)
    local name = FT.ItemText(x.r.output, 34)
    if not x.known then name = FT.C("dim", FT.Name(x.r.output) or x.r.name or "?") end
    UI.FitBits(c.name.text, (x.ready and FT.C("purple", L["READY"] .. "  ") or "") .. name
        .. ((x.r.outputQty or 1) > 1 and FT.C("dim", (" x%g"):format(x.r.outputQty)) or ""))
    c.name.tag:SetShown(x.new)
    if x.new then
        local w = math.min(c.name.text:GetStringWidth(), math.max(c.name.text:GetWidth(), 1))
        c.name.tag:ClearAllPoints()
        c.name.tag:SetPoint("LEFT", c.name.text, "LEFT", w + 8, 0)
    end
    c.profit:SetText(x.profit and (x.profit >= 0 and FT.C("up", "+" .. Money(x.profit)) or FT.C("down", "-" .. Money(-x.profit))) or FT.C("dim", "—"))
    c.sells:SetText(x.perDay and (x.perDay >= 10 and FT.Num(math.floor(x.perDay + 0.5)) or string.format("%.1f", x.perDay)) or FT.C("dim", "—"))
    c.daily:SetText(x.daily and x.daily > 0 and FT.C("accent", Gold(x.daily)) or FT.C("dim", "—"))
    local b = c.act.btn
    b.x = x
    b:SetLabel(x.known and L["+ Mass craft"] or L["Learn ›"])
    b:SetActive(not x.known)
end

local function PickLine(parent, y)
    local l = UI.Text(parent, 11, "text")
    l:SetPoint("TOPLEFT", 0, y)
    l:SetPoint("RIGHT", parent, "RIGHT", -110, 0)
    local r = UI.Text(parent, 11, "muted", "RIGHT")
    r:SetPoint("TOPRIGHT", 0, y)
    r:SetWidth(108)
    return { l = l, r = r }
end

local function BuildPick(box)
    local d = CreateFrame("Frame", nil, box)
    d:SetPoint("TOPRIGHT", -14, -12)
    d:SetPoint("BOTTOMRIGHT", -14, 12)
    d:SetWidth(PICK_W - 28)
    T.pick = d
    local rule = UI.Tex(box, "ARTWORK", "line", 1)
    rule:SetWidth(1)
    rule:SetPoint("TOPRIGHT", -PICK_W, -12)
    rule:SetPoint("BOTTOMRIGHT", -PICK_W, 12)
    d.title = UI.Text(d, 11, "accent")
    d.title:SetPoint("TOPLEFT", 0, 0)
    d.title:SetText(L["PICKED"])
    d.icon = UI.Icon(d, 34)
    d.icon:SetPoint("TOPLEFT", 0, -22)
    d.icon:EnableMouse(true)
    d.icon:SetScript("OnMouseUp", function(self, button)
        if d.x and FT.Link then FT.Link.ItemClick(d.x.r.output, button, self) elseif d.x then FT.PeekItem(d.x.r.output) end
    end)
    UI.Hover(d.icon, function(self) if d.x then UI.TipItem(self, d.x.r.output) end end)
    d.name = UI.Text(d, 14, "text")
    d.name:SetPoint("LEFT", d.icon, "RIGHT", 10, 0)
    d.name:SetPoint("RIGHT", 0, 0)
    d.sub = UI.Text(d, 11, "dim")
    d.sub:SetPoint("TOPLEFT", 0, -62)
    d.sub:SetPoint("RIGHT", 0, 0)
    local half = (PICK_W - 28) / 2
    d.l1 = UI.Text(d, 10, "dim"); d.l1:SetPoint("TOPLEFT", 0, -84); d.l1:SetText(L["A CRAFT"])
    d.v1 = UI.Text(d, 15, "up"); d.v1:SetPoint("TOPLEFT", d.l1, "BOTTOMLEFT", 0, -3)
    d.l2 = UI.Text(d, 10, "dim"); d.l2:SetPoint("TOPLEFT", half, -84); d.l2:SetText(L["GOLD A DAY"])
    d.v2 = UI.Text(d, 15, "accent"); d.v2:SetPoint("TOPLEFT", d.l2, "BOTTOMLEFT", 0, -3)
    d.rule = UI.HLine(d, "line", 1)
    d.rule:SetPoint("TOPLEFT", 0, -124)
    d.rule:SetPoint("TOPRIGHT", 0, -124)
    d.for1 = UI.Text(d, 10, "dim")
    d.for1:SetPoint("TOPLEFT", 0, -134)
    d.lines = {}
    for i = 1, 8 do d.lines[i] = PickLine(d, -152 - (i - 1) * 19) end
    d.make = UI.Button(d, L["Make 1 now"], PICK_W - 28, 24, "default", function()
        if not d.x then return end
        if not (FT.MakeInGame and FT.MakeInGame(d.x.r, 1) ~= "closed") then FT.OpenRecipeInGame(d.x.r) end
    end)
    d.make:SetPoint("BOTTOMLEFT", 0, 0)
    d.add = UI.Button(d, L["Add to Mass craft"], PICK_W - 28, 24, "primary", function()
        local x = d.x
        if not x then return end
        if x.known then
            FT.Queue.Add(x.r.key, BatchOf(x))
        else
            T.SetView("grow")
            T.FocusUnlock(x.r.key)
        end
    end)
    d.add:SetPoint("BOTTOMLEFT", d.make, "TOPLEFT", 0, 6)
    d.empty = UI.EmptyState(box, L["Pick a recipe"], L["What it makes, what it takes, and how many to make."])
    d.empty:SetPoint("CENTER", d, "CENTER")
end

function T.ShowPick()
    local d = T.pick
    if not d then return end
    local x
    for _, it in ipairs(T.makeList and T.makeList.items or {}) do if it.r.key == state.selected then x = it end end
    d.x = x
    for _, region in ipairs({ d.title, d.icon, d.name, d.sub, d.l1, d.v1, d.l2, d.v2, d.rule, d.for1, d.make, d.add }) do region:SetShown(x ~= nil) end
    d.empty:SetShown(x == nil)
    for _, l in ipairs(d.lines) do l.l:SetShown(x ~= nil); l.r:SetShown(x ~= nil) end
    if not x then return end
    local r, e = x.r, x.e
    d.icon:SetItem(r.output)
    UI.FitBits(d.name, FT.ItemText(r.output, 30))
    local mine = r.knownBy and r.knownBy[UnitName("player")] == true
    UI.FitBits(d.sub, ProfName(r.prof) .. FT.C("dim", "  ·  ") .. (x.known and FT.Craft.KnownByText(r) or FT.C("orange", L["you don't know it yet"])))
    d.v1:SetText(x.profit and (x.profit >= 0 and FT.C("up", "+" .. Money(x.profit)) or FT.C("down", "-" .. Money(-x.profit))) or FT.C("dim", "—"))
    d.v2:SetText(x.daily and x.daily > 0 and Gold(x.daily) or FT.C("dim", "—"))
    local n = BatchOf(x)
    d.for1:SetText(string.format(L["FOR %d CRAFTS · PRICE EACH"], n))
    local mats = FT.Queue.MatsFor({ r = r, e = e, crafts = n }) or {}
    for i, l in ipairs(d.lines) do
        local m = mats[i]
        l.l:SetShown(m ~= nil); l.r:SetShown(m ~= nil)
        if m then
            UI.FitBits(l.l, FT.Num(m.need) .. " " .. FT.ItemText(m.id, 22))
            if (m.buy or 0) <= 0 then
                l.r:SetText(FT.C("up", L["have it"]))
            else
                l.r:SetText(FT.C("orange", string.format(L["short %s"], FT.Num(m.buy)) .. (m.unit and (" · " .. Money(m.unit)) or "")))
            end
        end
    end
    d.add:SetLabel(x.known and string.format(L["Add %d to Mass craft"], n) or L["Where to learn it"])
    d.make:SetShown(x.known and mine)
end

local function BuildMake(p)
    local box = UI.Panel(p, "bg1", "line")
    box:SetPoint("TOPLEFT", 8, -92)
    box:SetPoint("BOTTOMRIGHT", -8, 8)
    makeBox = box
    local cols = {
        { key = "name", title = L["RECIPE"], width = "fill", make = NameCell, cellHeight = 28 },
        { key = "profit", title = L["A CRAFT"], width = 84, justify = "RIGHT" },
        { key = "sells", title = L["SELLS A DAY"], width = 84, justify = "RIGHT" },
        { key = "daily", title = L["GOLD A DAY"], width = 80, justify = "RIGHT" },
        { key = "act", title = "", width = 100, make = ActCell, cellHeight = 28 },
    }
    local head = UI.Header(box, cols)
    head:SetPoint("TOPLEFT", 12, -8)
    head:SetPoint("TOPRIGHT", -(PICK_W + 12), -8)
    T.makeHead = head
    local list = UI.List(box, {
        rowHeight = 34, cols = cols, update = DrawMake,
        liveID = function(x) return x.r.output end,
        isSelected = function(x) return x.r.key == state.selected end,
        rightClick = true,
        onClick = function(x, button, row)
            if UI.ItemClick(x.r.output) then return end
            if button == "RightButton" and FT.Link then return FT.Link.Menu(x.r.output, row, { { L["Its price chart"], function() FT.OpenItem(x.r.output) end } }) end
            T.Select(x.r.key)
        end,
        onEnter = function(row, x)
            UI.TipItem(row, x.r.output)
            if x.e and x.e.reason and x.e.reason ~= "" then GameTooltip:AddLine(" "); UI.TipWords(x.e.reason, true) end
            GameTooltip:AddLine(L["Click: what it takes, on the right  ·  Right-click: more"], 0.52, 0.56, 0.61)
            GameTooltip:Show()
        end,
    })
    list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    list:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -(PICK_W + 12), 30)
    T.makeList = list
    T.allLink = UI.Button(box, "", 10, 20, "ghost", function()
        state.pays = false
        T.Refresh()
    end)
    T.allLink.label:SetJustifyH("LEFT")
    T.allLink:SetPoint("BOTTOMLEFT", 12, 6)
    BuildPick(box)
end

function T.RefreshMake(keep)
    if not T.makeList then return end
    local rows, total = T.MakeRows()
    local none = #(FT.Craft.AllRecipes() or {}) == 0
    local empty = state.pays and L["Nothing of it pays today. Show all its recipes: the link under the list."] or L["Nothing matches"]
    if none then
        empty = FT.RECIPE_DB == nil and FT.PUBLIC
            and L["Wolf's recipe list comes with Wolf's Den: install it from CurseForge (the CurseForge app adds it with Wolf), then restart the game."]
            or L["No recipes yet. Open each profession window once and they show up here."]
    end
    T.makeList:SetEmptyText(empty)
    T.makeList:SetItems(rows, keep)
    local found
    for _, x in ipairs(rows) do if x.r.key == state.selected then found = true end end
    if not found then state.selected = rows[1] and rows[1].r.key or nil; T.makeList:Refresh() end
    T.allLink:SetShown(state.pays and total > #rows)
    T.allLink:SetLabel(FT.C("accent", string.format(L["Show all %d %s recipes ›"], total, ProfName(state.prof or ""):lower())))
    T.allLink:FitText(4)
    UI.FitBits(T.summary, string.format(L["%d recipes · by gold a day · profit after the auction house cut"], total))
    T.ShowPick()
end

function T.Select(key)
    state.selected = key
    if state.view ~= "make" then T.SetView("make") end
    if T.makeList then
        T.makeList:Refresh()
        for i, x in ipairs(T.makeList.items or {}) do if x.r.key == key then T.makeList:ScrollTo(i) break end end
    end
    T.ShowPick()
    local x = T.pick and T.pick.x
    if x then FT.Scanner.LiveNow(x.r.output) end
end

---------------------------------------------------------------------------
-- Grow: the route to 300 on the left (the last steps you did, the one you're on, the rest with what they still cost);
-- the recipes to unlock on the right, by where they come from, Merchant's Favor and Waylaid Crates first
---------------------------------------------------------------------------
local function DotCell(row)
    local c = CreateFrame("Frame", nil, row)
    c:SetHeight(30)
    c.dot = UI.RoundTex(c, "ARTWORK", "line", 1)
    c.dot:SetSize(10, 10)
    c.dot:SetPoint("LEFT", 2, 0)
    c.range = UI.Text(c, 11, "muted")
    c.range:SetPoint("LEFT", 22, 0)
    return c
end

local function DrawStep(row, x)
    local c = row.cells
    local color = x.done and "up" or (x.now and "accent" or "line")
    UI.SetTexColor(c.dot.dot, color, x.done and 1 or (x.now and 1 or 0.9))
    c.dot.range:SetText(FT.C(x.done and "up" or (x.now and "accent" or "muted"), x.range))
    UI.FitBits(c.what, x.done and FT.C("dim", x.what) or x.what)
    c.cost:SetText(x.right or "")
end

local function StepsOf(prof, plan, check)
    local out = {}
    local skill = plan and plan.skill or 1
    -- the two steps before where you are, done (the guide's)
    local whole = FT.Level.Plan(prof, 1, 300)
    local done = {}
    for _, r in ipairs(whole and whole.steps or {}) do
        if (r.to or r.st.to) <= skill then done[#done + 1] = r end
    end
    for i = math.max(1, #done - 1), #done do
        local r = done[i]
        out[#out + 1] = { kind = "step", done = true, range = string.format("%d–%d", r.from, r.to or r.st.to),
            what = FT.Num(r.crafts) .. " × " .. (L[r.st.name] or r.st.name), id = r.st.output, st = r.st }
    end
    local learnNext
    local first = true
    for _, x in ipairs(check and check.rows or {}) do
        if x.kind == "learn" then
            learnNext = x
        elseif x.kind == "step" then
            local r, st = x.row, x.row.st
            out[#out + 1] = { kind = "step", now = first, range = string.format("%d–%d", r.from, r.to or st.to),
                what = FT.Num(x.makeN or r.crafts) .. " × " .. (L[st.name] or st.name),
                right = learnNext and FT.C("orange", L["learn the recipe first"])
                    or (x.cost > 0 and Gold(x.cost) or FT.C("up", L["have it all"])),
                id = st.output and st.output > 0 and st.output or (st.mats[1] and st.mats[1].id), st = st, learn = learnNext }
            first, learnNext = false, nil
        end
    end
    return out
end

-- recipes of the profession this character doesn't know, that pay: grouped by where they come from
local SOURCE_ORDER = { "favor", "vendor", "drop", "quest", "trainer", "other" }
local SOURCE_TITLE = { favor = "MERCHANT'S FAVOR AND CRATES", vendor = "VENDOR", drop = "DROPS", quest = "QUESTS", trainer = "TRAINER", other = "ELSEWHERE" }
function T.UnlockRows(prof)
    local known = FT.Level and FT.Level.Known(FT.charKey, prof) or {}
    local pc = ProfitIndex()
    local groups = {}
    for _, r in ipairs(FT.Craft.AllRecipes() or {}) do
        if r.prof == prof and not known[r.name] and not (r.knownBy and r.knownBy[UnitName("player")]) then
            local c = pc[r.key]
            local e = c and c.eval or FT.Craft.Eval(r)
            local profit = c and c.profit or e.profit
            if profit and profit > 0 then
                local src = FT.Craft.RecipeSource(r) or {}
                local how = src.trainer and "trainer" or (src.how == "favor" and "favor") or (src.vendor and "vendor")
                    or (src.how == "vendor" and "vendor") or (src.how == "drop" and "drop") or (src.how == "quest" and "quest") or "other"
                local where = src.trainer and L["a trainer"] or src.line
                    or (src.vendor and string.format(L["%s (vendor)  ·  %s"], src.vendor.n or "?", src.vendor.z or "?")) or L["not in Wolf's sources yet"]
                local state2
                if src.ah and (src.ah.listed or 0) > 0 then state2 = FT.C("up", string.format(L["on the auction house: %s"], Money(src.ah.price)))
                elseif how == "trainer" then state2 = FT.C("up", L["learn it at a trainer"])
                elseif how == "vendor" then state2 = FT.C("up", L["you can buy it"]) end
                groups[how] = groups[how] or {}
                table.insert(groups[how], { kind = "recipe", r = r, e = e, profit = profit, daily = c and c.daily, where = where, state = state2, new = IsNew(r) })
            end
        end
    end
    local out = {}
    for _, how in ipairs(SOURCE_ORDER) do
        local g = groups[how]
        if g then
            table.sort(g, function(a, b)
                local da, db = a.daily or 0, b.daily or 0
                if da ~= db then return da > db end
                return a.profit > b.profit
            end)
            out[#out + 1] = { kind = "head", title = L[SOURCE_TITLE[how]], how = how }
            for i = 1, math.min(#g, 30) do out[#out + 1] = g[i] end
        end
    end
    return out
end

local function UnlockCell(row)
    local c = CreateFrame("Frame", nil, row)
    c:SetHeight(36)
    c.icon = UI.Icon(c, 22)
    c.icon:SetPoint("LEFT", 0, 0)
    c.name = UI.Text(c, 12, "text")
    c.name:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 8, 4)
    c.name:SetPoint("RIGHT", -150, 0)
    c.tag = Tag(c, L["NEW"], "blue")
    c.where = UI.Text(c, 10, "dim")
    c.where:SetPoint("TOPLEFT", c.name, "BOTTOMLEFT", 0, -3)
    c.where:SetPoint("RIGHT", -150, 0)
    c.pays = UI.Text(c, 12, "accent", "RIGHT")
    c.pays:SetPoint("TOPRIGHT", 0, -2)
    c.state = UI.Text(c, 10, "dim", "RIGHT")
    c.state:SetPoint("TOPRIGHT", c.pays, "BOTTOMRIGHT", 0, -3)
    c.state:SetWidth(148)
    c.head = UI.Text(c, 10, "dim")
    c.head:SetPoint("BOTTOMLEFT", 0, 4)
    c.headRule = UI.HLine(c, "line", 1)
    c.headRule:SetPoint("BOTTOMLEFT", 0, 0)
    c.headRule:SetPoint("BOTTOMRIGHT", 0, 0)
    return c
end

local function DrawUnlock(row, x)
    local c = row.cells.name
    local head = x.kind == "head"
    c.head:SetShown(head); c.headRule:SetShown(head)
    for _, region in ipairs({ c.icon, c.name, c.where, c.pays, c.state }) do region:SetShown(not head) end
    c.tag:SetShown(not head and x.new)
    if head then c.head:SetText(x.title) return end
    c.icon:SetItem(x.r.output)
    UI.FitBits(c.name, FT.ItemText(x.r.output, 30))
    if x.new then
        local w = math.min(c.name:GetStringWidth(), math.max(c.name:GetWidth(), 1))
        c.tag:ClearAllPoints()
        c.tag:SetPoint("LEFT", c.name, "LEFT", w + 8, 0)
    end
    UI.FitBits(c.where, x.where or "")
    c.pays:SetText(x.daily and x.daily > 0 and (Gold(x.daily) .. FT.C("dim", " " .. L["a day"])) or (FT.C("up", "+" .. Money(x.profit)) .. FT.C("dim", " " .. L["a craft"])))
    c.state:SetText(x.state or "")
end

-- (Update 133) Merchant's Favor: the reputation the crates give, read from your reputations when the game lists it
local FAVOR_WORDS = { "favor", "supply", "commerce" }
function T.FavorStanding()
    if not (GetNumFactions and GetFactionInfo) then return nil end
    for i = 1, GetNumFactions() do
        local name, _, standing, lo, hi, value, _, _, isHeader = GetFactionInfo(i)
        local low = type(name) == "string" and name:lower() or ""
        if not isHeader then
            for _, w in ipairs(FAVOR_WORDS) do
                if low:find(w, 1, true) then
                    local label = _G["FACTION_STANDING_LABEL" .. tostring(standing)] or ""
                    local frac = (hi and lo and hi > lo) and (value - lo) / (hi - lo) or nil
                    return { name = name, standing = label, frac = frac }
                end
            end
        end
    end
    return nil
end

local function BuildCrateCard(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(58)
    f.bg = UI.RoundTex(f, "BACKGROUND", "accent", 0.07)
    f.bg:SetAllPoints()
    UI.Border(f, "accent", 0.5)
    f.title = UI.Text(f, 12, "text")
    f.title:SetPoint("TOPLEFT", 10, -9)
    f.title:SetPoint("RIGHT", -110, 0)
    f.barBg = UI.RoundTex(f, "ARTWORK", "line", 1)
    f.barBg:SetHeight(6)
    f.barBg:SetPoint("TOPLEFT", 10, -27)
    f.barBg:SetPoint("RIGHT", -110, 0)
    f.bar = UI.RoundTex(f, "OVERLAY", "up", 1)
    f.bar:SetHeight(6)
    f.bar:SetPoint("LEFT", f.barBg, "LEFT")
    f.line = UI.Text(f, 10, "muted")
    f.line:SetPoint("BOTTOMLEFT", 10, 8)
    f.line:SetPoint("RIGHT", -110, 0)
    f.btn = UI.Button(f, L["Crate route"], 96, 24, "default", function() T.ShowCrates(true) end)
    f.btn:SetPoint("RIGHT", -10, 0)
    f.btn:SetTip(L["Crate route"], L["Every Waylaid Crate, its cheapest fill and what a Merchant's Favor costs that way: the Favor buys the recipes above."])
    return f
end

local function FillCrateCard(f)
    local held, favor = 0, 0
    -- the sealed crates in your bags (a crate row's "held" is its fill's, not the crate's)
    for _, r in ipairs(FT.Crates and FT.Crates.Rows and FT.Crates.Rows() or {}) do
        local n = r.crate and FT.ItemCount(r.crate) or 0
        if n > 0 then held = held + n; favor = favor + n * (r.favor or 0) end
    end
    local rep = T.FavorStanding()
    f.title:SetText(rep and (rep.name .. FT.C("dim", "  ·  ") .. rep.standing) or L["Merchant's Favor"])
    local w = f.barBg:GetWidth()
    f.barBg:SetShown(rep and rep.frac ~= nil)
    f.bar:SetShown(rep and rep.frac ~= nil and w > 0)
    if rep and rep.frac and w > 0 then f.bar:SetWidth(math.max(1, w * math.min(1, math.max(0, rep.frac)))) end
    UI.FitBits(f.line, held > 0 and string.format(L["you hold %d Waylaid Crates: %d Favor once filled"], held, favor)
        or L["Waylaid Crates drop in the world: filled, they bring Merchant's Favor"])
end

local function BuildGrow(p)
    local box = UI.Panel(p, "bg1", "line")
    box:SetPoint("TOPLEFT", 8, -92)
    box:SetPoint("BOTTOMRIGHT", -8, 8)
    box:Hide()
    growBox = box
    -- the route
    local left = CreateFrame("Frame", nil, box)
    left:SetPoint("TOPLEFT", 14, -12)
    left:SetPoint("BOTTOMRIGHT", -(UNLOCK_W + 14), 12)
    T.growLeft = left
    left.title = UI.Text(left, 11, "accent")
    left.title:SetPoint("TOPLEFT", 0, 0)
    left.title:SetText(L["LEVEL IT UP"])
    left.sub = UI.Text(left, 11, "dim")
    left.sub:SetPoint("LEFT", left.title, "RIGHT", 10, 0)
    left.sub:SetPoint("RIGHT", 0, 0)
    left.trackBg = UI.RoundTex(left, "ARTWORK", "line", 1)
    left.trackBg:SetHeight(8)
    left.trackBg:SetPoint("TOPLEFT", 0, -22)
    left.trackBg:SetPoint("TOPRIGHT", 0, -22)
    left.track = UI.RoundTex(left, "OVERLAY", "accent", 0.9)
    left.track:SetHeight(8)
    left.track:SetPoint("LEFT", left.trackBg, "LEFT")
    local cols = {
        { key = "dot", title = "", width = 96, make = DotCell, cellHeight = 30 },
        { key = "what", title = "", width = "fill" },
        { key = "cost", title = "", width = 150, justify = "RIGHT" },
    }
    left.list = UI.List(left, {
        rowHeight = 32, cols = cols, update = DrawStep,
        onClick = function(x)
            if not x.id then return end
            if UI.ItemClick(x.id) then return end
            if x.st and not x.done then FT.OpenRecipeInGame({ name = x.st.name, prof = state.prof }) else FT.PeekItem(x.id) end
        end,
        onEnter = function(row, x)
            if x.id then UI.TipItem(row, x.id) else GameTooltip:SetOwner(row, "ANCHOR_RIGHT") end
            GameTooltip:AddLine(" ")
            if x.learn then UI.TipWords(string.format(L["Learn %s first"], L[x.learn.name] or x.learn.name), true) end
            if x.st and FT.Level.Tip then
                local tip = FT.Level.Tip(state.prof, x.st)
                if tip then UI.TipWords(tip, true) end
            end
            GameTooltip:AddLine(L["Click: the recipe in your profession window"], 0.52, 0.56, 0.61)
            GameTooltip:Show()
        end,
    })
    left.list:SetPoint("TOPLEFT", 0, -40)
    left.list:SetPoint("BOTTOMRIGHT", 0, 34)
    left.list:SetEmptyText(L["No route for this profession."])
    left.matsLeft = UI.Text(left, 12, "text")
    left.matsLeft:SetPoint("BOTTOMLEFT", 0, 6)
    left.shop = UI.Button(left, L["Shopping list"], 110, 24, "primary", function()
        FT.Shop.Click(left.shop, L["Wolf: Level it up"], FT.Level and FT.Level.ShoppingAll(T.routePlan) or {})
    end)
    left.shop:SetPoint("BOTTOMRIGHT", 0, 0)
    left.shop:SetTip(L["Shopping list"], L["What the route still needs that you don't hold (bags and bank) and doesn't make on the way, and the recipes it needs that the auction house has: on the auction house tab's Buy list, first, each with how many and the most to pay, counting down as you buy. With Auctionator installed, it's an Auctionator shopping list too."])
    local rule = UI.Tex(box, "ARTWORK", "line", 1)
    rule:SetWidth(1)
    rule:SetPoint("TOPRIGHT", -UNLOCK_W, -12)
    rule:SetPoint("BOTTOMRIGHT", -UNLOCK_W, 12)
    -- the recipes to unlock
    local right = CreateFrame("Frame", nil, box)
    right:SetPoint("TOPRIGHT", -14, -12)
    right:SetPoint("BOTTOMRIGHT", -14, 12)
    right:SetWidth(UNLOCK_W - 32)
    T.growRight = right
    right.title = UI.Text(right, 11, "accent")
    right.title:SetPoint("TOPLEFT", 0, 0)
    right.title:SetText(L["RECIPES TO UNLOCK"])
    right.sub = UI.Text(right, 11, "dim")
    right.sub:SetPoint("LEFT", right.title, "RIGHT", 10, 0)
    right.sub:SetText(L["by what they'd pay"])
    right.crate = BuildCrateCard(right)
    right.crate:SetPoint("TOPLEFT", 0, -22)
    right.crate:SetPoint("TOPRIGHT", 0, -22)
    right.list = UI.List(right, {
        rowHeight = 40,
        cols = { { key = "name", title = "", width = "fill", make = UnlockCell, cellHeight = 38 } },
        update = DrawUnlock,
        isSelected = function(x) return x.r and x.r.key == state.selected end,
        onClick = function(x)
            if not x.r then return end
            if UI.ItemClick(x.r.output) then return end
            local id = x.r and FT.Craft.RecipeSource(x.r)
            id = id and id.items and id.items[1]
            if id then FT.PeekItem(id) else FT.PeekItem(x.r.output) end
        end,
        onEnter = function(row, x)
            if not x.r then return end
            UI.TipItem(row, x.r.output)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format(L["Learn %s"], FT.Name(x.r.output) or x.r.name or "?"), 1, 1, 1)
            UI.TipWords(x.where or "", true)
            GameTooltip:AddLine(L["Click: where the recipe comes from"], 0.52, 0.56, 0.61)
            GameTooltip:Show()
        end,
    })
    right.list:SetPoint("TOPLEFT", 0, -90)
    right.list:SetPoint("BOTTOMRIGHT", 0, 0)
    right.list:SetEmptyText(L["Every recipe of it that pays, you know already."])
    -- Waylaid Crates, every one (Extra/Logic8.lua), in Grow's place while open
    if FT.CratesView then
        cratesBox = CreateFrame("Frame", nil, p)
        cratesBox:SetPoint("TOPLEFT", 8, -92)
        cratesBox:SetPoint("BOTTOMRIGHT", -8, 8)
        cratesBox:Hide()
        cratesBox.back = UI.Button(cratesBox, L["‹ Back to Grow"], 120, 22, "default", function() T.ShowCrates(false) end)
        cratesBox.back:SetPoint("TOPRIGHT", 0, 0)
        cratesBox.view = FT.CratesView.Build(cratesBox)
        cratesBox.view:ClearAllPoints()
        cratesBox.view:SetPoint("TOPLEFT", 0, 0)
        cratesBox.view:SetPoint("BOTTOMRIGHT", 0, 0)
        cratesBox.view.hint:SetPoint("RIGHT", cratesBox.back, "LEFT", -8, 0)
        T.cratesBox = cratesBox
    end
end

function T.ShowCrates(on)
    if not cratesBox then return end
    state.crates = on and true or false
    if on and state.view ~= "grow" then T.SetView("grow") end
    cratesBox:SetShown(state.crates and state.view == "grow")
    growBox:SetShown(not state.crates and state.view == "grow")
    if state.crates then FT.CratesView.Show(true) end
end

-- the route for the profession: this character's if it has it, else your best other's, else from 1
function T.RefreshGrow()
    if not growBox then return end
    local prof = state.prof
    local left, right = T.growLeft, T.growRight
    local plan, check
    if prof and FT.Level and FT.Level.HasRoute(prof) then
        local who = FT.Level.Who(prof)
        local pick
        for _, c in ipairs(who) do if c.me then pick = c end end
        pick = pick or who[1]
        plan = FT.Level.PlanWay(prof, state.way, pick and pick.skill or 1, pick and pick.key or nil, nil)
        check = plan and FT.Level.Checklist(plan)
    end
    T.routePlan, T.routeProf = plan, prof
    local skill = plan and plan.skill or (SkillOf(prof or "") or 1)
    left.sub:SetText(plan and string.format(L["%d → %d, %s"], skill, plan.to or 300,
        state.way == "cheap" and L["cheapest mats first"] or L["the guide's path"]) or "")
    local w = left.trackBg:GetWidth()
    left.track:SetShown(plan ~= nil and w > 0)
    if plan and w > 0 then left.track:SetWidth(math.max(1, w * math.min(1, skill / 300))) end
    left.list:SetItems(plan and StepsOf(prof, plan, check) or {}, true)
    left.matsLeft:SetText(plan and (L["Mats left:"] .. " " .. FT.C("accent", Gold(check and check.total or 0))) or "")
    left.shop:SetShown(plan ~= nil)
    FillCrateCard(right.crate)
    local rows = T.UnlockRows(prof)
    right.list:SetItems(rows, true)
    local recipes = 0
    for _, x in ipairs(rows) do if x.kind == "recipe" then recipes = recipes + 1 end end
    UI.FitBits(T.summary, plan and string.format(L["%d of 300 · what's next for your %s"], skill, ProfName(prof):lower())
        or string.format(L["%d recipes of it to unlock that pay"], recipes))
end

-- a recipe you don't know, from Make's Learn: its row in Grow's list
function T.FocusUnlock(key)
    local list = T.growRight and T.growRight.list
    if not list then return end
    state.selected = key
    for i, x in ipairs(list.items or {}) do
        if x.r and x.r.key == key then list:ScrollTo(i) end
    end
    list:Refresh()
end

---------------------------------------------------------------------------
-- Mass craft, the cart: a drawer over the page. Each batch (its profession, who makes it when it's another of your
-- characters, how many, what it leaves, what's short), then what to buy and the profit, one shopping list for all of
-- it and the next craft to make
---------------------------------------------------------------------------
local function BatchCell(row)
    local c = CreateFrame("Frame", nil, row)
    c:SetHeight(70)
    c.bg = UI.RoundTex(c, "BACKGROUND", "bg2", 1)
    c.bg:SetAllPoints()
    UI.Border(c, "line")
    c.prof = UI.Text(c, 10, "dim")
    c.prof:SetPoint("TOPLEFT", 12, -9)
    c.remove = UI.Button(c, L["remove"], 54, 16, "ghost", function(self) if self.x then FT.Queue.Set(self.x.r.key, 0) end end)
    c.remove:SetPoint("TOPRIGHT", -6, -6)
    c.name = UI.Text(c, 12, "text")
    c.name:SetPoint("TOPLEFT", 12, -26)
    c.name:SetPoint("RIGHT", -80, 0)
    c.profit = UI.Text(c, 12, "up", "RIGHT")
    c.profit:SetPoint("TOPRIGHT", -12, -26)
    c.line = UI.Text(c, 11, "muted")
    c.line:SetPoint("BOTTOMLEFT", 12, 9)
    c.line:SetPoint("RIGHT", -12, 0)
    return c
end

local function DrawBatch(row, x)
    local c = row.cells.card
    c.remove.x = x
    local r = x.r
    local mine = r.knownBy and r.knownBy[UnitName("player")]
    c.prof:SetText((ProfName(r.prof or "")):upper() .. ((not mine and Known(r)) and ("  ·  " .. FT.Craft.KnownByText(r)) or ""))
    UI.FitBits(c.name, FT.Num(x.crafts) .. " × " .. FT.ItemText(r.output, 30))
    c.profit:SetText(x.profit and (x.profit >= 0 and FT.C("up", "+" .. Gold(x.profit)) or FT.C("down", "-" .. Gold(-x.profit))) or "")
    local short = {}
    for _, m in ipairs(FT.Queue.MatsFor(x) or {}) do
        if (m.buy or 0) > 0 then short[#short + 1] = FT.Num(m.buy) .. " " .. (FT.Name(m.id) or "?") end
    end
    local where = (not mine and Known(r)) and (L["on your other character:"] .. " ") or ""
    UI.FitBits(c.line, #short == 0 and FT.C("up", where .. L["all in your bags"])
        or FT.C("orange", where .. L["short"] .. " " .. table.concat(short, ", ")))
end

local function BuildCart(p)
    -- (C3) over the view, under the chips and Make | Grow
    local shade = CreateFrame("Button", nil, p)
    shade:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -88)
    shade:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 0)
    shade:SetFrameLevel(p:GetFrameLevel() + 40)
    shade.tex = UI.Tex(shade, "BACKGROUND", "bg1", 0.6)
    shade.tex:SetAllPoints()
    shade:SetScript("OnClick", function() T.ToggleCart(false) end)
    shade:Hide()
    local d = UI.Panel(shade, "bg1", "accent")
    d:SetPoint("TOPRIGHT", shade, "TOPRIGHT", 0, 0)
    d:SetPoint("BOTTOMRIGHT", shade, "BOTTOMRIGHT", 0, 0)
    d:SetWidth(380)
    d:EnableMouse(true)
    d:SetFrameLevel(shade:GetFrameLevel() + 2)
    cart = shade
    T.cart = d
    d.title = UI.Text(d, 15, "text")
    d.title:SetPoint("TOPLEFT", 18, -16)
    d.title:SetText(L["Mass craft"])
    d.sub = UI.Text(d, 11, "dim")
    d.sub:SetPoint("LEFT", d.title, "RIGHT", 10, -1)
    d.close = UI.CloseButton(d, function() T.ToggleCart(false) end, 24)
    d.close:SetPoint("TOPRIGHT", -8, -10)
    d.list = UI.List(d, {
        rowHeight = 78,
        cols = { { key = "card", title = "", width = "fill", make = BatchCell, cellHeight = 70 } },
        update = DrawBatch,
        onClick = function(x, button, row)
            if UI.ItemClick(x.r.output) then return end
            if button == "RightButton" and FT.Link then return FT.Link.ItemClick(x.r.output, button, row) end
            FT.OpenRecipeInGame(x.r)
        end,
        onEnter = function(row, x)
            UI.TipItem(row, x.r.output)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Click: the recipe in your profession window. More of it: Add on Make."], 0.52, 0.56, 0.61, true)
            GameTooltip:Show()
        end,
    })
    d.list:SetPoint("TOPLEFT", 14, -44)
    d.list:SetPoint("BOTTOMRIGHT", -14, 150)
    d.list:SetEmptyText(L["Nothing in Mass craft yet: add a recipe from Make (+ Mass craft)."])
    d.rule = UI.HLine(d, "line", 1)
    d.rule:SetPoint("BOTTOMLEFT", 18, 140)
    d.rule:SetPoint("BOTTOMRIGHT", -18, 140)
    d.l1 = UI.Text(d, 10, "dim"); d.l1:SetPoint("BOTTOMLEFT", 18, 116); d.l1:SetText(L["MATS TO BUY"])
    d.v1 = UI.Text(d, 15, "text"); d.v1:SetPoint("TOPLEFT", d.l1, "BOTTOMLEFT", 0, -3)
    d.l2 = UI.Text(d, 10, "dim"); d.l2:SetPoint("BOTTOMLEFT", 190, 116); d.l2:SetText(L["PROFIT"])
    d.v2 = UI.Text(d, 15, "up"); d.v2:SetPoint("TOPLEFT", d.l2, "BOTTOMLEFT", 0, -3)
    d.next = UI.Button(d, "", 344, 26, "default", function()
        local x = d.nextX
        if not x then return end
        -- (the old page's Make button, kept: the profession opened at it when the game won't craft from here)
        if not (FT.MakeInGame and FT.MakeInGame(x.r, x.crafts) ~= "closed") then FT.OpenRecipeInGame(x.r) end
    end)
    d.next:SetPoint("BOTTOMLEFT", 18, 14)
    d.shop = UI.Button(d, "", 344, 26, "primary", function()
        local _, mats = FT.Queue.Plan()
        local list = {}
        for _, m in ipairs(mats) do
            if (m.buy or 0) > 0 and m.source == "ah" then list[#list + 1] = { id = m.id, qty = m.buy, max = m.unit and m.unit * 1.1 } end
        end
        FT.Shop.Click(d.shop, L["Wolf: Mass craft"], list)
    end)
    d.shop:SetPoint("BOTTOMLEFT", d.next, "TOPLEFT", 0, 8)
    d.shop:SetTip(L["Shopping list"], L["What's left to buy goes on the auction house tab's Buy list, first: how many of each, at most a tenth over today's price, counting down as you buy. With Auctionator installed, it's an Auctionator shopping list too."])
end

function T.RefreshCart()
    local d = T.cart
    if not (d and cart and cart:IsShown()) then UpdateCartButton() return end
    local rows, _, tot = FT.Queue.Plan()
    local profs = {}
    local np = 0
    for _, x in ipairs(rows) do if not profs[x.r.prof or "?"] then profs[x.r.prof or "?"] = true; np = np + 1 end end
    local batches = #rows == 1 and L["1 batch"] or string.format(L["%d batches"], #rows)
    d.sub:SetText(#rows > 0 and (batches .. ", " .. (np == 1 and L["1 profession"] or string.format(L["%d professions"], np))) or "")
    d.list:SetItems(rows, true)
    d.v1:SetText(Gold(tot.buy) .. (tot.missing > 0 and FT.C("down", "  " .. string.format(L["(%d without a price)"], tot.missing)) or ""))
    local whole = math.floor((tot.profit + 5000) / 10000) * 10000
    d.v2:SetText(whole >= 0 and ("+" .. Gold(tot.profit)) or FT.C("down", "-" .. Gold(-tot.profit)))
    d.shop:SetLabel(string.format(L["Shopping list for all %d"], #rows))
    d.shop:SetShown(#rows > 0)
    -- the next craft: the first one this character can make (its profession learned), else the first
    local nextX
    local mine = FT.Me and FT.Me.MyProfs and FT.Me.MyProfs() or {}
    for _, x in ipairs(rows) do if not nextX and mine[x.r.prof] and x.r.knownBy and x.r.knownBy[UnitName("player")] then nextX = x end end
    d.nextX = nextX
    d.next:SetShown(nextX ~= nil)
    if nextX then UI.FitBits(d.next.label, string.format(L["Craft next: %s"], FT.Name(nextX.r.output) or nextX.r.name or "?")) end
    UpdateCartButton()
end

function T.ToggleCart(on)
    if not cart then return end
    if on == nil then on = not cart:IsShown() end
    cart:SetShown(on)
    T.RefreshCart()
    UpdateCartButton()
end

---------------------------------------------------------------------------
-- Kept from the old page: the recipe finder, Make it / Learn it on guide cards, Mass craft's and Level it up's
-- guide blocks (the Desk, Today's moves and the tests use them)
---------------------------------------------------------------------------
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

local function MatText(m)
    local name = FT.Num(m.need) .. " " .. FT.ItemText(m.id, 24)
    if m.make and m.make > 0 then
        local had = (m.have or 0) + (m.got or 0)
        local bits = { name .. (had > 0 and FT.C("dim", " " .. string.format(L["have %s,"], FT.Num(had))) or "")
            .. FT.C("accent", " " .. string.format(L["make %s"], FT.Num(m.make))) }
        for _, pt in ipairs(m.parts or {}) do
            bits[#bits + 1] = FT.C("dim", "(" .. L["for them"] .. ") ") .. MatText(pt)
        end
        return table.concat(bits, FT.C("dim", "  ·  "))
    end
    if m.made then return name .. FT.C("dim", " " .. L["made earlier in the route"]) end
    if (m.buy or 0) == 0 then return name .. FT.C("up", " " .. L["have them"]) end
    return name .. ((m.have or 0) > 0 and FT.C("dim", " " .. string.format(L["have %s,"], FT.Num(m.have))) or "")
        .. FT.C("down", " " .. string.format(L["missing %s"], FT.Num(m.buy)))
        .. ((m.via == "vendor" or m.via == "vendor~") and FT.C("dim", " " .. L["vendor"]) or "")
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
                bits[#bits + 1] = FT.ItemText(b.id, 22) .. " " .. (b.buy > 0 and FT.C("down", string.format(L["missing %s"], FT.Num(b.buy)))
                    or FT.C("up", string.format(L["have %s"], FT.Num(b.need))))
            end
            lines[#lines + 1] = FT.C("muted", L["Buy at a vendor for this part:"] .. " ") .. table.concat(bits, FT.C("dim", "  ·  "))
        end
        if sec.train or lines[1] then
            blocks[#blocks + 1] = { kind = "box", icon = MAP,
                title = sec.train and (FT.C("accent", L["Before you start"]) .. "  " .. (L[sec.train.what] or sec.train.what))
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


---------------------------------------------------------------------------
-- Views, the page, and the ways in from the rest of Wolf
---------------------------------------------------------------------------
-- (Update 133) the old views' names still open: "recipes" and "learn" are Make, "level" is Grow, "queue" is the cart
local VIEW = { recipes = "make", learn = "make", make = "make", level = "grow", grow = "grow" }
function T.View() return state.view == "grow" and "level" or "recipes" end

function T.SetView(view)
    if view == "queue" then
        if FT.currentTab ~= "craft" then FT.SelectTab("craft") end
        return T.ToggleCart(true)
    end
    state.view = VIEW[view] or "make"
    if state.view ~= "grow" then state.crates = false end
    if cart and cart:IsShown() then cart:Hide() end
    if T.viewSeg then T.viewSeg:SetValue(state.view) end
    if makeBox then makeBox:SetShown(state.view == "make") end
    if growBox then growBox:SetShown(state.view == "grow" and not state.crates) end
    if cratesBox then cratesBox:SetShown(state.view == "grow" and state.crates and true or false) end
    T.Refresh()
end
function T.RefreshPlan() if state.view == "grow" then T.RefreshGrow() end end

function T.Refresh()
    if not page then return end
    FillChips()
    FillFilters()
    if state.view == "grow" then
        if state.crates then FT.CratesView.Refresh() else T.RefreshGrow() end
    else
        T.RefreshMake(true)
    end
    T.RefreshCart()
end
T.OnShow = T.Refresh

function T.Build(p)
    page = p
    BuildTop(p)
    BuildMake(p)
    BuildGrow(p)
    BuildCart(p)
    T.SetView(state.view)
end

-- (the old Mass craft page's way in) the cart, open
function T.SetMassView() T.ToggleCart(true) end

-- (Update 74) the header's search, on this page: the recipes' filter
function T.HeaderFilter(text)
    state.search = text or ""
    if T.search then T.search:SetValue(state.search) end
    FT.Debounce("craftSearch", 0.25, function() T.Refresh() end)
end

-- nothing picked (the tests: the empty panel)
function T.ClearPick()
    state.selected = nil
    T.ShowPick()
end

-- a recipe from anywhere (a card, a move): its profession, Make, it picked - shown even when it doesn't pay today
function T.Open(key)
    local r = FT.Craft.Find(key)
    if not r then
        for _, x in ipairs(FT.Craft.AllRecipes() or {}) do if x.key == key then r = x end end
    end
    if not r then return end
    state.prof = r.prof
    state.view = "make"
    if T.viewSeg then T.viewSeg:SetValue("make") end
    if makeBox then makeBox:Show() end
    if growBox then growBox:Hide() end
    state.selected = key
    T.Refresh()
    local seen
    for _, x in ipairs(T.makeList and T.makeList.items or {}) do if x.r.key == key then seen = true end end
    if not seen and state.pays then state.pays = false; state.selected = key; T.Refresh() end
    T.Select(key)
end

-- kept live at the auction house: what the picked recipe makes, then its materials
function T.LiveItems()
    local x = T.pick and T.pick:IsVisible() and T.pick.x
    if not x then return nil end
    local list = { x.r.output }
    for _, id in ipairs(FT.Craft.MarketMaterials(x.r)) do list[#list + 1] = id end
    return list
end

-- a live price came in (id), or the auction house opened or closed (nil)
function T.OnLive(_, id)
    local x = T.pick and T.pick.x
    if not x then return end
    local mine = id == nil or id == x.r.output
    for _, rg in ipairs(x.r.reagents or {}) do if rg.itemID == id then mine = true end end
    if mine and T.makeList then
        x.e = FT.Craft.Eval(x.r)
        T.makeList:Refresh()
        T.ShowPick()
    end
end

-- item names and colours arrived
function T.OnItems()
    if T.makeList then T.makeList:Refresh() end
    if T.pick and T.pick.x then T.ShowPick() end
end

FT.On("FT_QUEUE_CHANGED", function() T.RefreshCart(); if T.pick and T.pick.x then T.ShowPick() end end)
FT.On("FT_CRAFTS_READY", function() if page and page:IsVisible() then T.Refresh() end end)
-- the bags changed (bought, crafted): what's short follows, and the route's held mats
FT.On("BAG_UPDATE_DELAYED", function()
    FT.Debounce("craftBags", 1, function()
        if not (page and page:IsVisible()) then return end
        T.RefreshCart()
        if state.view == "grow" and not state.crates then T.RefreshGrow() elseif T.pick and T.pick.x then T.ShowPick() end
    end)
end)
