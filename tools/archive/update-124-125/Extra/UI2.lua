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
    -- (Update 109, full Wolf) an enchant: what to charge someone for it
    if x.enchant and FT.Customers then
        local line = FT.Customers.ChargeLine(x.rid)
        if line then makes = L["What to charge"] .. ":  " .. line end
    end
    d.makes:ClearAllPoints()
    d.makes:SetPoint("TOPLEFT", d.cheap, "BOTTOMLEFT", 0, -8)
    d.makes:SetText(makes)
    d:SetHeight(math.max(260, 210 + y + 18 * #tips + (makes ~= "" and 20 or 0) + (eff and 20 or 0)))
    d:Show()
    d:Raise()
end

---------------------------------------------------------------------------
-- (Update 109, full Wolf) Enchanting customers: someone in trade, general, say or a whisper asks for an enchant you
-- know ("LF enchanter crusader", "anyone +7 agi boots?"): one line from Wolf with what to charge and [Whisper], which
-- opens a whisper with the offer written (you press Enter). Your own ads, sellers' ads and the same person again
-- within 5 minutes stay quiet. Settings > General "Tell me about enchanting customers"; /wolf customers: the last ones.
---------------------------------------------------------------------------
local CU = { list = {} }
FT.Customers = CU
local CU_AGAIN = 5 * 60
local CU_KEEP = 15
-- words a customer uses for an enchant's words
local ABBR = {
    agility = { "agi", "agil", "agility" }, intellect = { "int", "intel", "intellect" }, stamina = { "stam", "sta", "stamina" },
    strength = { "str", "strength" }, spirit = { "spi", "spirit" }, health = { "hp", "health" }, mana = { "mana", "mp" },
    defense = { "def", "defense" }, lifestealing = { "lifesteal", "lifestealing" }, weapon = { "weapon", "wep", "wpn" },
    bracer = { "bracer", "bracers", "wrist", "wrists" }, boots = { "boots", "boot", "feet" }, gloves = { "gloves", "glove", "hands" },
    cloak = { "cloak", "back", "cape" }, chest = { "chest" }, shield = { "shield" },
}
-- tier words: they pick between known enchants, they don't make one
local TIER = { minor = true, inferior = true, lesser = true, greater = true, superior = true, major = true, enchant = true, ["-"] = true }
local ASK = { "lf ", "lfm", "looking for", "wtb", "need", "anyone", "any1", "anybody", "who can", "can someone", "can any", "pst", "/w me", "w me", "plz", "please", "?" }
local SELLER = { "wts", "lfw", "selling", "my enchants", "offering", "free enchants", "can enchant", "i enchant", "enchanting services", "enchanter here" }

local function Has(text, w)
    -- a whole word (or a phrase), so "int" isn't found in "point"
    local s = 1
    while true do
        local a, b = text:find(w, s, true)
        if not a then return false end
        local before, after = text:sub(a - 1, a - 1), text:sub(b + 1, b + 1)
        if not before:match("[%a]") and not after:match("[%a]") then return true end
        s = a + 1
    end
end
local function AnyOf(text, list) for _, w in ipairs(list) do if text:find(w, 1, true) then return true end end end
CU.Has, CU.AnyOf, CU.ASK, CU.SELLER = Has, AnyOf, ASK, SELLER

-- the enchants this character knows, each with the words that name it: { name, rid, slot words, effect words }
local knownCache, knownAt
function CU.Known()
    local mine = FT.db and FT.db.recipes and FT.charKey and FT.db.recipes[FT.charKey]
    local e = mine and (mine[FT.ProfKey("Enchanting")] or mine.Enchanting)
    local list = e and e.list
    if not list then return {} end
    if knownCache and knownAt == e.scanned then return knownCache end
    local byName = {}
    for rid, d in pairs(FT.ENCHANT_DB or {}) do if type(d[1]) == "string" then byName[FT.Fold(d[1])] = rid end end
    local out = {}
    for _, r in ipairs(list) do
        local x = type(r) == "table" and CU.Shape(r.name, byName[FT.Fold(r.name or "")])
        if x then out[#out + 1] = x end
    end
    knownCache, knownAt = out, e.scanned
    return out
end

-- an enchant's name as the words that name it: { name, rid, slot words, effect words, tier words } (nil: not an enchant)
function CU.Shape(name, rid)
    local slot, effect = (type(name) == "string" and FT.Fold(name) or ""):match("^enchant%s+(.-)%s+%-%s+(.+)$")
    if not (slot and effect) then return nil end
    local x = { name = name, rid = rid, slot = {}, words = {}, tier = {} }
    for w in slot:gmatch("[%w]+") do x.slot[#x.slot + 1] = ABBR[w] or { w } end
    for w in effect:gmatch("[%w%+]+") do
        if TIER[w] then x.tier[#x.tier + 1] = w else x.words[#x.words + 1] = ABBR[w] or { w } end
    end
    if #x.words == 0 then return nil end
    return x
end

-- (Update 124) every enchant in the game, shaped the same way: Services counts what trade asks for, known or not
local allCache
function CU.All()
    if allCache then return allCache end
    allCache = {}
    for rid, d in pairs(FT.ENCHANT_DB or {}) do
        local x = CU.Shape(d[1], rid)
        if x then allCache[#allCache + 1] = x end
    end
    table.sort(allCache, function(a, b) return a.rid < b.rid end)
    return allCache
end

-- a message, read: nil (not a customer), or { enchant = the known one asked for (nil: "LF enchanter", any) }
-- (Update 124) list: the enchants to look for (CU.All() for every one; your own by default)
function CU.Read(msg, list)
    local t = " " .. FT.Fold(msg or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|h", " ") .. " "
    if AnyOf(t, SELLER) then return nil end
    local best, bestScore
    for _, x in ipairs(list or CU.Known()) do
        local all = true
        for _, ws in ipairs(x.words) do
            local one = false
            for _, w in ipairs(ws) do if Has(t, w) then one = true break end end
            if not one then all = false break end
        end
        if all then
            local score = #x.words
            for _, ws in ipairs(x.slot) do for _, w in ipairs(ws) do if Has(t, w) then score = score + 2 break end end end
            for _, w in ipairs(x.tier) do if Has(t, w) then score = score + 1 end end
            if not bestScore or score > bestScore then best, bestScore = x, score end
        end
    end
    local asking = AnyOf(t, ASK)
    -- an enchant's one word alone ("crusader") is enough with a question; "enchanter" with one too
    if best and (asking or t:find("ench", 1, true)) then return { enchant = best } end
    if asking and (t:find("enchanter", 1, true) or t:find(" ench ", 1, true) or t:find("enchant", 1, true)) then return {} end
    return nil
end

-- what to charge: the materials at today's prices, and a tip - about a tenth of them, 50s at least, 25g at most
-- (rounded to 50s under 10g, to the gold above)
function CU.Charge(rid)
    local d = rid and FT.ENCHANT_DB and FT.ENCHANT_DB[rid]
    if not d then return nil end
    local mats, known = 0, true
    for k = 2, #d - 1, 2 do
        local id, n = d[k], d[k + 1]
        local p = id and FT.Price(id)
        if p then mats = mats + p * n else known = false end
    end
    -- (Update 121, Jay) the player's own tip, or none, when Settings says so
    local mode = FT.S and FT.S.enchantTip or "auto"
    local tip
    if mode == "none" then
        tip = 0
    elseif mode == "fixed" then
        tip = math.max(0, math.floor(tonumber(FT.S.enchantTipAmount) or 0))
    else
        tip = math.max(5000, math.min(250000, mats * 0.1))
        tip = tip < 100000 and math.floor(tip / 5000 + 0.5) * 5000 or math.floor(tip / 10000 + 0.5) * 10000
    end
    return { mats = mats, tip = tip, whole = mats + tip, complete = known }
end
function CU.ChargeLine(rid)
    local c = CU.Charge(rid)
    if not c or c.mats <= 0 then return nil end
    if c.tip <= 0 then return string.format(L["Your mats: no tip  ·  mine: %s"], FT.Money(math.floor(c.whole), "short")), c end
    return string.format(L["Your mats: a %s tip  ·  mine: %s"], FT.Money(c.tip, "short"), FT.Money(math.floor(c.whole), "short")), c
end

-- (Update 121) money as a whisper says it: "28g 5s" to the silver (chat shows no coin icons: they were stripped, and
-- "a 3 tip" went out with no g)
local function ChatMoney(v)
    local sv = math.floor((v or 0) / 100 + 0.5)
    local g, si = math.floor(sv / 100), sv % 100
    if g > 0 then return g .. "g" .. (si > 0 and (" " .. si .. "s") or "") end
    return si .. "s"
end
CU.ChatMoney = ChatMoney

-- (Update 121, Jay) the player's own words, with {enchant} {tip} {price} filled in (nil: none set)
local function Own(template, short, c)
    if type(template) ~= "string" or not template:find("%S") then return nil end
    local money = ChatMoney
    local fill = { enchant = short or L["enchants"], tip = c and money(c.tip) or "?", price = c and money(c.whole) or "?" }
    return (template:gsub("{(%a+)}", function(k) return fill[k:lower()] end))
end
CU.Own = Own

local function Whisper(who, x)
    if not who then return end
    local text = ""
    if x and x.name then
        local c = CU.Charge(x.rid)
        local short = x.name:gsub("^Enchant%s+", "")
        text = Own(FT.S and FT.S.enchantMsg, short, c)
            or (c and c.tip <= 0 and string.format(L["I can do %s: bring the mats, or %s with my mats."], short, ChatMoney(c.whole)))
            or (c and string.format(L["I can do %s: bring the mats and a %s tip, or %s with my mats."], short, ChatMoney(c.tip), ChatMoney(c.whole)))
            or string.format(L["I can do %s."], short)
    else
        text = Own(FT.S and FT.S.enchantMsgAny, nil, nil) or L["I'm an enchanter: what do you need?"]
    end
    -- (chat money is plain text: no icons in a whisper)
    text = text:gsub("|T.-|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    if ChatFrame_OpenChat then ChatFrame_OpenChat("/w " .. who .. " " .. text) end
end
CU.Whisper = Whisper
if FT.ChatAction then FT.ChatAction("cust", function(arg) local c = CU.list[tonumber(arg or "")] ; if c then Whisper(c.who, c.enchant) end end) end

function CU.Heard(msg, sender)
    if (FT.S and FT.S.enchantCustomers == false) then return end
    if not (msg and sender) then return end
    local who = Ambiguate and Ambiguate(sender, "short") or sender:match("^[^-]+") or sender
    if who == (UnitName and UnitName("player")) then return end
    if #CU.Known() == 0 then return end
    local r = CU.Read(msg)
    if not r then return end
    local now = time()
    CU.seen = CU.seen or {}
    if CU.seen[who] and now - CU.seen[who] < CU_AGAIN then return end
    CU.seen[who] = now
    CU.n = (CU.n or 0) + 1
    local c = { who = who, msg = msg, t = now, enchant = r.enchant, n = CU.n }
    CU.list[CU.n] = c
    CU.list[CU.n - CU_KEEP] = nil
    local what = r.enchant and r.enchant.name:gsub("^Enchant%s+", "") or L["an enchanter"]
    local charge = r.enchant and CU.ChargeLine(r.enchant.rid)
    local link = FT.ChatLink and FT.ChatLink("cust", L["Whisper"], "", CU.n) or ""
    FT.Tell(string.format(L["Customer: %s wants %s"], who, what) .. (charge and FT.C("dim", "  ·  ") .. charge or "") .. "  " .. link)
    return c
end

-- the chat a customer asks in: channels (trade, general, looking for group), say, yell, a whisper to you
for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER" }) do
    FT.On(ev, function(msg, sender) CU.Heard(msg, sender) end)
end

-- /wolf customers: the last ones
function CU.Report()
    local any = false
    for i = (CU.n or 0), math.max(1, (CU.n or 0) - CU_KEEP + 1), -1 do
        local c = CU.list[i]
        if c then
            any = true
            local ago = math.floor((time() - c.t) / 60)
            FT.Tell(string.format("%s  %s  %s", FT.C("dim", ago < 1 and L["now"] or string.format(L["%d min ago"], ago)), c.who,
                c.enchant and c.enchant.name:gsub("^Enchant%s+", "") or L["an enchanter"]) .. "  " .. (FT.ChatLink and FT.ChatLink("cust", L["Whisper"], "", c.n) or ""))
        end
    end
    if not any then FT.Tell(#CU.Known() > 0 and L["No enchanting customers heard yet this session."] or L["Open your enchanting window once so Wolf knows your enchants."]) end
end
