-- Wolf: a spare file (v0.59). Holds (v0.61): getting around like a browser, and the search box that doesn't jump.
-- Back and Forward: every page, section, Farm it mode and item you open is a step (FT.Place, UI\Main.lua); the
-- buttons sit left of the search box, their hover says where they go, and the mouse's side buttons work on the
-- window. The search box: what you type shows the items it finds right under it - icon, price, verdict - and
-- only picking one (a click, or Enter for the first) opens it; Back returns you to where you were.
local _, FT = ...
local L = FT.L
local UI = FT.UI

---------------------------------------------------------------------------
-- History
---------------------------------------------------------------------------
local MAX = 40
local steps, at = {}, 0
local restoring = false
local back, fwd

local function Key(p)
    if not p then return "" end
    return table.concat({ p.tab or "", p.group or "", p.sub or "", p.farm or "", tostring(p.item or "") }, "|")
end

local function Paint()
    if not back then return end
    back:SetUsable(at > 1)
    fwd:SetUsable(at < #steps)
    -- (Update 75) an arrow with nowhere to go is greyed, like a browser's
    if back.arrow then back.arrow:SetDesaturated(at <= 1); back.arrow:SetAlpha(at > 1 and 1 or 0.4) end
    if fwd.arrow then fwd.arrow:SetDesaturated(at >= #steps); fwd.arrow:SetAlpha(at < #steps and 1 or 0.4) end
end

-- where you are now, after any move: a new step (the forward ones are dropped, like a browser)
local pending = false
local function Record()
    pending = false
    if restoring then return end
    local p = FT.Place()
    if not p then return end
    if steps[at] and Key(steps[at]) == Key(p) then return end
    for i = #steps, at + 1, -1 do steps[i] = nil end
    steps[#steps + 1] = p
    while #steps > MAX do table.remove(steps, 1) end
    at = #steps
    Paint()
end
function FT.NavNote()
    if pending then return end
    pending = true
    C_Timer.After(0, Record)
end

local function Go(p)
    if not p then return end
    restoring = true
    local ok, err = pcall(function()
        if p.item then
            FT.OpenItem(p.item)
        elseif p.group then
            FT.ShowSub(p.group, p.sub)
            if p.sub == "make" then
                local want = p.farm == "mats" and "mats" or "deals"
                if FT.Tabs.signals.flipMode ~= want then FT.Tabs.signals.SetFlipMode(want) end
            elseif p.farm and FT.Tabs.signals.SetFarmMode and FT.Tabs.signals.FarmMode() ~= p.farm then FT.Tabs.signals.SetFarmMode(p.farm) end
        else
            FT.SelectTab(p.tab)
            if p.tab == "market" and FT.Tabs.market.Home then FT.Tabs.market.Home() end
        end
        -- (Update 69) the page's own view
        if p.view and p.tab == "craft" and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView(p.view) end
        if p.view == "chars" and p.tab == "portfolio" and FT.Tabs.portfolio.SetView then FT.Tabs.portfolio.SetView("chars") end
    end)
    restoring = false
    if not ok then FT.Error(err) end
    Paint()
end

FT.NavGo = Go

function FT.NavBack()
    if at <= 1 then return end
    at = at - 1
    Go(steps[at])
end
function FT.NavForward()
    if at >= #steps then return end
    at = at + 1
    Go(steps[at])
end
function FT.NavSteps() return steps, at end

-- every way of moving notes the place it lands on
local function After(tbl, name)
    local fn = tbl and tbl[name]
    if type(fn) ~= "function" then return end
    tbl[name] = function(...)
        local a, b, c = fn(...)
        FT.NavNote()
        return a, b, c
    end
end
After(FT, "SelectTab")
After(FT, "OpenItem")
After(FT.Tabs.market, "Select")
After(FT.Tabs.market, "Home")

local function Tip(self, label, p)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(label, 1, 1, 1)
    if p then GameTooltip:AddLine(FT.PlaceName(p), 0.87, 0.75, 0.42) end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- The search box's results
---------------------------------------------------------------------------
local drop
local ROWS = 8

local function Pick(id)
    if drop then drop:Hide() end
    local box = FT.MainRefs and FT.MainRefs.search
    if box then box:SetValue(""); box:ClearFocus() end
    if FT.ClearPageFilter then FT.ClearPageFilter() end
    if id then FT.OpenItem(id) end
end

local function BuildDrop(box)
    local d = CreateFrame("Frame", nil, box)
    d:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", 0, -2)
    d:SetWidth(330 + 20 * (tonumber(FT.S and FT.S.textSize) or 0))
    d:SetFrameStrata("DIALOG")
    UI.Skin(d, "popup", "bg2")
    d:EnableMouse(true)
    d.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, d)
        r:SetHeight(UI.RowH(26))
        r:SetPoint("TOPLEFT", 3, -3 - (i - 1) * UI.RowH(26))
        r:SetPoint("RIGHT", d, "RIGHT", -3, 0)
        r.hl = UI.Tex(r, "BACKGROUND", "hl", 1)
        r.hl:SetAllPoints()
        r.hl:Hide()
        r.icon = UI.Icon(r, 20)
        r.icon:SetPoint("LEFT", 5, 0)
        r.verdict = UI.Text(r, 10, "muted", "RIGHT")
        r.verdict:SetPoint("RIGHT", -6, 0)
        r.verdict:SetWidth(56)
        r.price = UI.Text(r, 12, "text", "RIGHT")
        r.price:SetPoint("RIGHT", r.verdict, "LEFT", -8, 0)
        r.name = UI.Text(r, 12, "text")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", r.price, "LEFT", -8, 0)
        r:SetScript("OnEnter", function(self) self.hl:Show() end)
        r:SetScript("OnLeave", function(self) self.hl:Hide() end)
        r:SetScript("OnClick", function(self)
            if self.recipe then
                if drop then drop:Hide() end
                local box = FT.MainRefs and FT.MainRefs.search
                if box then box:SetValue(""); box:ClearFocus() end
                return FT.ShowRecipe(self.recipe)
            end
            Pick(self.id)
        end)
        d.rows[i] = r
    end
    d.none = UI.Text(d, 11, "dim")
    d.none:SetPoint("TOPLEFT", 10, -10)
    d:Hide()
    drop = d
    return d
end

local function Verdict(id)
    local ok, call = pcall(FT.Call, id)
    if not ok or not call or not call.kind then return "" end
    local kind = call.kind
    return FT.C(FT.SIGNAL_COLORS[kind] or "muted", FT.SignalText(kind))
end

-- (Update 74) one search: on a page with a list (Make gold, Craft) it filters that list too
-- (Update 75) the text the page on screen is filtered by ("" none): what its empty lists say, and what's cleared
-- when the box is (a pick from the drop-down cleared the box but left the page filtered, invisibly)
local pageFilter = { tab = nil, text = "" }
function FT.ActiveFilter()
    return (pageFilter.tab == FT.currentTab and pageFilter.text) or ""
end
function FT.PageFilter(text)
    text = text or ""
    local t = FT.currentTab and FT.Tabs[FT.currentTab]
    if pageFilter.tab and pageFilter.tab ~= FT.currentTab and pageFilter.text ~= "" then
        local was = FT.Tabs[pageFilter.tab]
        if was and was.HeaderFilter then was.HeaderFilter("") end
    end
    if t and t.HeaderFilter then
        t.HeaderFilter(text)
        pageFilter.tab, pageFilter.text = FT.currentTab, text
    else
        pageFilter.tab, pageFilter.text = nil, ""
    end
end
-- (Update 77) a page that filters itself (Market opening one item) says so, so the header's x clears it
function FT.PageFilterSet(tab, text)
    pageFilter.tab, pageFilter.text = tab, text or ""
end
function FT.ClearPageFilter()
    if pageFilter.text == "" then return end
    local was = pageFilter.tab and FT.Tabs[pageFilter.tab]
    if was and was.HeaderFilter then was.HeaderFilter("") end
    pageFilter.tab, pageFilter.text = nil, ""
end

function FT.QuickSearchTyped(box, text)
    FT.PageFilter((text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
    FT.Debounce("quickSearch", 0.15, function()
        local d = drop or BuildDrop(box)
        local q = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
        if #q < 2 or not box:HasFocus() then d:Hide() return end
        local ids = FT.Tabs.calc and FT.Tabs.calc.Suggest and FT.Tabs.calc.Suggest(q) or {}
        -- (Update 109) a letter off still finds it; recipes and enchants under the items
        if #ids < 3 and FT.SuggestFuzzy then
            for _, id in ipairs(FT.SuggestFuzzy(q, ids, 8 - #ids)) do ids[#ids + 1] = id end
        end
        local recipes = FT.RecipeSearch and FT.RecipeSearch(q, 3) or {}
        local entries = {}
        for i = 1, math.min(#ids, ROWS - math.min(#recipes, 3)) do entries[#entries + 1] = { id = ids[i] } end
        for _, x in ipairs(recipes) do if #entries < ROWS then entries[#entries + 1] = { recipe = x } end end
        d.ids, d.entries = ids, entries
        for i, r in ipairs(d.rows) do
            local e = entries[i]
            r.id, r.recipe = e and e.id, e and e.recipe
            r:SetShown(e ~= nil)
            if e and e.id then
                local id = e.id
                r.icon:SetItem(id)
                UI.FitBits(r.name, FT.ItemText(id, 40))
                local price = FT.Price(id)
                r.price:SetText(price and FT.Money(price, "short") or FT.C("dim", "—"))
                r.verdict:SetText(Verdict(id))
            elseif e then
                local x = e.recipe
                if x.output then r.icon:SetItem(x.output) else r.icon:SetIcon("Interface\\Icons\\Trade_Engraving") end
                UI.FitBits(r.name, x.name)
                local _, total = FT.RecipeMats(x)
                r.price:SetText(total > 0 and FT.Money(math.floor(total), "short") or "")
                r.verdict:SetText(FT.C("muted", x.enchant and L["ENCHANT"] or L["RECIPE"]))
            end
        end
        local ids2 = entries
        d.none:SetShown(#ids2 == 0)
        d.none:SetText(L["No item by that name on the market yet."])
        d:SetHeight(#entries > 0 and (#entries * UI.RowH(26) + 6) or (UI.Size(11) + 20))
        d:Show()
        d:Raise()
    end)
end

function FT.QuickSearchDrop() return drop end

function FT.QuickSearchEnter(box)
    -- (Update 109) Enter: the top match, an item or a recipe
    local first = drop and drop:IsShown() and drop.entries and drop.entries[1]
    if first and first.recipe then
        drop:Hide(); box:SetValue(""); box:ClearFocus()
        return FT.ShowRecipe(first.recipe)
    end
    if first then Pick(first.id) else box:ClearFocus() end
end

---------------------------------------------------------------------------
-- The buttons, once the window is made (UI\Main.lua calls this)
---------------------------------------------------------------------------
function FT.BuildNav(header, search, win)
    -- (Update 75) Back and Forward: the game's page arrows, browser-size, on the right beside the search box (74 put
    -- them at the start of the tab row; Jay: right-hand side, bigger, real arrows)
    back = UI.Button(header, "", 40, 32, "default", FT.NavBack)
    fwd = UI.Button(header, "", 40, 32, "default", FT.NavForward)
    for b, tex in pairs({ [back] = "PrevPage", [fwd] = "NextPage" }) do
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. tex .. "-Up")
        t:SetSize(30, 30)
        t:SetPoint("CENTER", 0, 0)
        b.arrow = t
    end
    fwd:SetPoint("RIGHT", search, "LEFT", -12, 0)
    back:SetPoint("RIGHT", fwd, "LEFT", -4, 0)
    FT.NavBackButton = back -- (86.1) the top tabs fit up to it
    back:HookScript("OnEnter", function(self) Tip(self, L["Back"], steps[at - 1]) end)
    fwd:HookScript("OnEnter", function(self) Tip(self, L["Forward"], steps[at + 1]) end)
    back:HookScript("OnLeave", function() GameTooltip:Hide() end)
    fwd:HookScript("OnLeave", function() GameTooltip:Hide() end)
    -- the mouse's side buttons, on the window
    win:HookScript("OnMouseUp", function(_, button)
        if button == "Button4" then FT.NavBack() elseif button == "Button5" then FT.NavForward() end
    end)
    -- the results close when the box lets go (a moment later, so a click on one still lands)
    search:HookScript("OnEditFocusLost", function() C_Timer.After(0.2, function() if drop and not search:HasFocus() then drop:Hide() end end) end)
    search:HookScript("OnHide", function() if drop then drop:Hide() end end)
    Paint()
end

---------------------------------------------------------------------------
-- (Update 109, Jay: "when their brain fires off, like, yo, I want to look up an item, they should be able to...
-- instantly get in there") Search, forgiving: a word with one letter off still matches ("blak lotus", "thorim"), and
-- recipes and enchants come up beside the items - a click opens the recipe's card: what it does, where to learn it,
-- its materials at today's prices, what you have, and the cheapest way to get them.
---------------------------------------------------------------------------
-- a and b one edit apart (or the same): one letter changed, added or dropped
local function OneEdit(a, b)
    local la, lb = #a, #b
    if math.abs(la - lb) > 1 then return false end
    if la > lb then a, b, la, lb = b, a, lb, la end
    local i, j, edits = 1, 1, 0
    while i <= la and j <= lb do
        if a:byte(i) == b:byte(j) then
            i, j = i + 1, j + 1
        else
            edits = edits + 1
            if edits > 1 then return false end
            if la == lb then i = i + 1 end
            j = j + 1
        end
    end
    return edits + (lb - j + 1) + (la - i + 1) <= 1
end
FT.OneEdit = OneEdit

-- every word of the query in the name: as part of a word, or (four letters and more) a word with one letter off,
-- whole or as its start. folded: the name already folded; words: the query's words
function FT.Fuzzy(words, folded)
    for _, w in ipairs(words) do
        if not folded:find(w, 1, true) then
            if #w < 4 then return false end
            local hit = false
            for nw in folded:gmatch("[^%s%-%(%)%:,']+") do
                if OneEdit(w, nw) or (#nw > #w and OneEdit(w, nw:sub(1, #w))) or (#nw > #w + 1 and OneEdit(w, nw:sub(1, #w + 1))) then
                    hit = true
                    break
                end
            end
            if not hit then return false end
        end
    end
    return true
end

local function Words(q)
    local words = {}
    for w in FT.SearchText(q):gsub('"', ""):gmatch("%S+") do words[#words + 1] = w end
    return words
end

-- items, when the plain search found too few: the busiest market items whose names match with a letter off
function FT.SuggestFuzzy(q, have, max)
    local words = Words(q)
    if #words == 0 then return {} end
    local seen = {}
    for _, id in ipairs(have or {}) do seen[id] = true end
    local found = {}
    for _, r in ipairs(FT.Market.Rows() or {}) do
        if r.id and not seen[r.id] then
            local n = FT.Name(r.id)
            if n and FT.Fuzzy(words, FT.Fold(n)) then found[#found + 1] = { id = r.id, v = r.qty or 0 } end
        end
    end
    table.sort(found, function(a, b) return a.v > b.v end)
    local out = {}
    for i = 1, math.min(max or 8, #found) do out[i] = found[i].id end
    return out
end

-- recipes and enchants by name (every one in the game: WoW Forever's recipe list), the closest first
local recipeNames
local function RecipeNames()
    if recipeNames then return recipeNames end
    recipeNames = {}
    for rid, d in pairs(FT.ENCHANT_DB or {}) do
        recipeNames[#recipeNames + 1] = { rid = rid, name = d[1], folded = FT.Fold(d[1]), enchant = true }
    end
    for rid, d in pairs(FT.RECIPE_DB or {}) do
        if type(d[4]) == "string" then
            recipeNames[#recipeNames + 1] = { rid = rid, name = d[4], folded = FT.Fold(d[4]), prof = d[1], output = d[2] }
        end
    end
    return recipeNames
end
function FT.RecipeSearch(q, max)
    local words = Words(q)
    if #words == 0 or #FT.SearchText(q) < 3 then return {} end
    local exact, fuzzy = {}, {}
    local fq = FT.SearchText(q)
    for _, x in ipairs(RecipeNames()) do
        local plain = true
        for _, w in ipairs(words) do if not x.folded:find(w, 1, true) then plain = false break end end
        if plain then exact[#exact + 1] = x
        elseif FT.Fuzzy(words, x.folded) then fuzzy[#fuzzy + 1] = x end
    end
    -- enchants first (an item that makes something comes up as the item itself), then names starting with it
    local function Order(a, b)
        if (a.enchant or false) ~= (b.enchant or false) then return a.enchant or false end
        local sa, sb = a.folded:find(fq, 1, true) == 1, b.folded:find(fq, 1, true) == 1
        if sa ~= sb then return sa end
        return a.name < b.name
    end
    table.sort(exact, Order)
    table.sort(fuzzy, Order)
    local out = {}
    for _, list in ipairs({ exact, fuzzy }) do
        for _, x in ipairs(list) do
            if #out >= (max or 3) then return out end
            out[#out + 1] = x
        end
    end
    return out
end

-- a recipe's materials: { id, n, have, unit, cost } each, and the total to buy (what you have counts)
function FT.RecipeMats(x)
    local d = x.enchant and FT.ENCHANT_DB and FT.ENCHANT_DB[x.rid] or (FT.RECIPE_DB and FT.RECIPE_DB[x.rid])
    if not d then return {}, 0, true end
    local first = x.enchant and 2 or 5
    local out, total, complete = {}, 0, true
    for k = first, #d - 1, 2 do
        local id, n = d[k], d[k + 1]
        if id and n then
            local have = FT.Port and FT.Port.Count and FT.Port.Count(id) or 0
            local need = math.max(0, n - have)
            local unit = FT.Craft and FT.Craft.UnitCost and FT.Craft.UnitCost(id, math.max(1, n))
            unit = unit or FT.Price(id)
            if not unit then complete = false end
            local cost = (unit or 0) * need
            total = total + cost
            out[#out + 1] = { id = id, n = n, have = have, unit = unit, cost = cost }
        end
    end
    return out, total, complete
end

-- what it does, from the game (it may need a moment to load: then calls back)
local function Effect(rid, again)
    local desc
    if C_Spell and C_Spell.GetSpellDescription then desc = C_Spell.GetSpellDescription(rid)
    elseif GetSpellDescription then desc = GetSpellDescription(rid) end
    if (not desc or desc == "") and again and Spell and Spell.CreateFromSpellID then
        local ok, s = pcall(Spell.CreateFromSpellID, Spell, rid)
        if ok and s and s.ContinueOnSpellLoad then pcall(s.ContinueOnSpellLoad, s, again) end
    end
    return desc ~= "" and desc or nil
end

local card
local function BuildRecipeCard()
    local d = UI.Dialog("WolfOfBootyBayRecipe", 460, 440, { bar = true })
    d.close = UI.CloseButton(d, function() d:Hide() end)
    d.close:SetPoint("TOPRIGHT", -8, -8)
    d.icon = UI.Icon(d, 36)
    d.icon:SetPoint("TOPLEFT", 18, -18)
    d.title = UI.Text(d, 15, "text")
    d.title:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 12, -1)
    d.title:SetPoint("RIGHT", -40, 0)
    d.sub = UI.Text(d, 11, "muted")
    d.sub:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -4)
    d.sub:SetPoint("RIGHT", -40, 0)
    d.effect = UI.Text(d, 12, "text")
    d.effect:SetPoint("TOPLEFT", d.icon, "BOTTOMLEFT", 0, -14)
    d.effect:SetPoint("RIGHT", -18, 0)
    if d.effect.SetWordWrap then d.effect:SetWordWrap(true) end
    d.learn = UI.Text(d, 12, "muted")
    d.learn:SetPoint("TOPLEFT", d.effect, "BOTTOMLEFT", 0, -10)
    d.learn:SetPoint("RIGHT", -18, 0)
    if d.learn.SetWordWrap then d.learn:SetWordWrap(true) end
    d.matsTitle = UI.Text(d, 12, "accent")
    d.matsTitle:SetPoint("TOPLEFT", d.learn, "BOTTOMLEFT", 0, -14)
    d.matsTitle:SetText(L["Materials"])
    d.rows = {}
    for i = 1, 8 do
        local r = CreateFrame("Button", nil, d)
        r:SetHeight(UI.RowH(24))
        r.icon = UI.Icon(r, 18)
        r.icon:SetPoint("LEFT", 0, 0)
        r.name = UI.Text(r, 12, "text")
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", -170, 0)
        if r.name.SetWordWrap then r.name:SetWordWrap(false) end
        r.have = UI.Text(r, 11, "dim", "RIGHT")
        r.have:SetPoint("RIGHT", -86, 0)
        r.have:SetWidth(80)
        r.cost = UI.Text(r, 12, "text", "RIGHT")
        r.cost:SetPoint("RIGHT", 0, 0)
        r.cost:SetWidth(84)
        r:SetScript("OnEnter", function(self) if self.id then UI.TipItem(self, self.id); GameTooltip:Show() end end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self) if self.id and not UI.ItemClick(self.id) then FT.PeekItem(self.id) end end)
        d.rows[i] = r
    end
    d.total = UI.Text(d, 13, "text", "RIGHT")
    d.total:SetPoint("RIGHT", -18, 0)
    d.cheap = UI.Text(d, 11, "muted")
    d.cheap:SetPoint("RIGHT", -18, 0)
    if d.cheap.SetWordWrap then d.cheap:SetWordWrap(true) end
    d.makes = UI.Text(d, 12, "muted")
    d.makes:SetPoint("RIGHT", -18, 0)
    if d.makes.SetWordWrap then d.makes:SetWordWrap(true) end
    return d
end

function FT.ShowRecipe(x)
    if not x then return end
    card = card or BuildRecipeCard()
    local d = card
    d.entry = x
    local prof = x.prof and FT.Craft and FT.Craft.PROF_NAMES and FT.Craft.PROF_NAMES[x.prof]
    if x.output then d.icon:SetItem(x.output) else d.icon:SetIcon("Interface\\Icons\\Trade_Engraving") end
    d.title:SetText(x.name or "?")
    d.sub:SetText(x.enchant and L["Enchanting"] or (prof and L[prof]) or L["Recipe"])
    local eff = Effect(x.rid, function() if card and card:IsShown() and card.entry == x then FT.ShowRecipe(x) end end)
    d.effect:SetText(eff or (x.output and string.format(L["Makes %s."], FT.ItemText(x.output, 40))) or "")
    local r = (FT.Craft and FT.Craft.Find and FT.Craft.Find("db:" .. x.rid)) or { name = x.name }
    local src = FT.Craft and FT.Craft.RecipeSource and FT.Craft.RecipeSource(r)
    local learn
    if src and src.line then learn = string.format(L["Learn it: %s"], src.line)
    elseif src and src.trainer then learn = L["Learn it: from a trainer"]
    elseif src and src.ah then learn = string.format(L["Learn it: its recipe is on the auction house for %s"], FT.Money(src.ah.price, "short")) end
    if src and src.ah and src.line then learn = learn .. FT.C("dim", "  ·  " .. string.format(L["or %s on the auction house"], FT.Money(src.ah.price, "short"))) end
    d.learn:SetText(learn or "")
    local mats, total, complete = FT.RecipeMats(x)
    local y = 0
    for i, row in ipairs(d.rows) do
        local m = mats[i]
        row.id = m and m.id
        if m then
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", d.matsTitle, "BOTTOMLEFT", 0, -6 - y)
            row:SetPoint("RIGHT", d, "RIGHT", -18, 0)
            y = y + UI.RowH(24)
            row.icon:SetItem(m.id)
            UI.FitBits(row.name, FT.Num(m.n) .. " " .. FT.ItemText(m.id, 30))
            row.have:SetText(m.have > 0 and (m.have >= m.n and FT.C("up", L["you have them"]) or string.format(L["you have %s"], FT.Num(m.have))) or "")
            row.cost:SetText(m.unit and (m.cost > 0 and FT.Money(math.floor(m.cost), "short") or FT.C("up", L["covered"])) or FT.C("dim", L["no price"]))
            row:Show()
        else
            row:Hide()
        end
    end
    d.total:ClearAllPoints()
    d.total:SetPoint("TOPLEFT", d.matsTitle, "BOTTOMLEFT", 0, -10 - y)
    d.total:SetPoint("RIGHT", d, "RIGHT", -18, 0)
    d.total:SetText((complete and "" or FT.C("dim", L["some without a price"] .. "  ·  ")) .. L["To buy"] .. "  " .. FT.Money(math.floor(total), "gold"))
    -- the cheapest way: an enchanting material cheaper through disenchanting something listed now
    local tips = {}
    local srcs = FT.Enchant and FT.Enchant.Sources and FT.Enchant.Sources() or {}
    for _, m in ipairs(mats) do
        local best = srcs[m.id] and srcs[m.id][1]
        if best and m.unit and best.net < m.unit * 0.9 then
            tips[#tips + 1] = string.format(L["%s: cheaper by disenchanting %s (%s each)"], FT.ItemText(m.id, 20), FT.ItemText(best.id, 22), FT.Money(math.floor(best.net), "short"))
        end
    end
    d.cheap:ClearAllPoints()
    d.cheap:SetPoint("TOPLEFT", d.matsTitle, "BOTTOMLEFT", 0, -34 - y)
    d.cheap:SetText(table.concat(tips, "\n"))
    -- what it makes and leaves after the cut (a recipe with something to sell)
    local makes = ""
    if x.output and FT.Craft and FT.Craft.Eval and r and r.output then
        local ok, e = pcall(FT.Craft.Eval, r)
        if ok and e and e.profit then
            makes = string.format(L["Sells for %s after the cut: %s a craft"], FT.Money(math.floor(e.revenue or 0), "short"),
                (e.profit >= 0 and FT.C("up", "+" .. FT.Money(math.floor(e.profit), "short")) or FT.C("orange", "-" .. FT.Money(math.floor(-e.profit), "short"))))
        end
    end
    d.makes:ClearAllPoints()
    d.makes:SetPoint("TOPLEFT", d.cheap, "BOTTOMLEFT", 0, -8)
    d.makes:SetText(makes)
    d:SetHeight(math.max(260, 210 + y + 18 * #tips + (makes ~= "" and 20 or 0) + (eff and 20 or 0)))
    d:Show()
    d:Raise()
end
