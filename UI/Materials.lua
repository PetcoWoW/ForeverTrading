-- Wolf: the craft breakdown of an item. Its recipe (one of your characters' if one knows it, else the game's), each
-- material at its cheapest (auction house, vendor or your own craft) with what it adds to one craft and its move
-- this week; then the sum: what one craft costs, what it sells for after the auction house's cut, the profit, how
-- many you could make from what you hold - and what to do: craft it or not, which materials to hold, sell or buy.
-- Beside the chart on the Market page and in the item window.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local ROW_H = 22
local MAX_ROWS = 6
local TOP = 46
local LINE_H = 17
local RISING, FALLING = 0.10, -0.10

-- the recipe of an item: the best of your characters' (most profit), else the game's
local function RecipeOf(id)
    local r = FT.Craft.Best(id)
    if r then return r, true end
    r = FT.Futures and FT.Futures.Recipe and FT.Futures.Recipe(id)
    return r, r ~= nil and next(r.knownBy or {}) ~= nil
end
UI.RecipeOf = RecipeOf

local function Ch7(id)
    local s = FT.An.Stats(id)
    return s and s.ch7
end

-- what to do, a few short lines: craft it or not, then the materials worth holding, selling or buying
local function Advice(id, r, e, known)
    local out = {}
    local parts = e.parts or {}
    -- how many crafts the materials you hold make
    local canMake
    for _, part in ipairs(parts) do
        if part.itemID and part.source ~= "vendor" then
            local n = math.floor(FT.Port.Here(part.itemID) / math.max(1, part.qty or 1)) -- (91.1: what this character can craft)
            canMake = canMake and math.min(canMake, n) or n
        end
    end
    local who = known and FT.Craft.KnownByText(r) or nil
    if e.profit and e.complete then
        local pct = math.floor((e.margin or 0) * 100 + 0.5)
        if (e.margin or 0) >= 0.02 then
            local s = FT.C("up", L["Worth crafting"]) .. ": " .. string.format(L["+%s a craft (%d%%)"], FT.Money(math.floor(e.profit), "short"), pct)
            if not known then s = s .. FT.C("dim", " - " .. L["none of your characters knows it"]) end
            out[#out + 1] = s
        elseif e.profit >= 0 then
            out[#out + 1] = FT.C("muted", L["Break-even"]) .. ": " .. L["it sells for about what its materials cost"]
        else
            out[#out + 1] = FT.C("down", L["Not worth crafting now"]) .. ": " .. string.format(L["the materials cost %s more than it sells for"],
                FT.Money(math.floor(-e.profit), "short"))
        end
    elseif not e.sellUnit then
        out[#out + 1] = FT.C("muted", L["No price yet"]) .. ": " .. L["no one sells it, so there's nothing to compare the materials with"]
    else
        out[#out + 1] = FT.C("muted", L["Some materials have no price"]) .. ": " .. L["the sum isn't complete"]
    end

    -- the materials: what you hold that's moving, then dips worth buying when crafting pays
    local notes = {}
    for _, part in ipairs(parts) do
        local mid = part.itemID
        local ch = mid and part.source ~= "vendor" and Ch7(mid)
        if ch then
            local held = FT.Port.Count(mid)
            local value = held * (part.unit or 0)
            if held > 0 and ch >= RISING then
                notes[#notes + 1] = { w = value * ch, text = FT.C("accent", L["Keep"]) .. " " .. string.format(L["your %s %s: %s this week"],
                    FT.Num(held), FT.ItemText(mid), FT.Pct(ch)) }
            elseif held > 0 and ch <= FALLING then
                notes[#notes + 1] = { w = value * -ch, text = FT.C("down", L["Sell"]) .. " " .. string.format(L["your %s %s if you won't craft: %s this week"],
                    FT.Num(held), FT.ItemText(mid), FT.Pct(ch)) }
            elseif held == 0 and ch <= FALLING and (e.margin or 0) >= 0.02 then
                notes[#notes + 1] = { w = (part.total or 0) * -ch, text = FT.C("up", L["Buy the dip"]) .. " " .. string.format(L["on %s: %s this week"],
                    FT.ItemText(mid), FT.Pct(ch)) }
            end
        end
    end
    table.sort(notes, function(a, b) return a.w > b.w end)
    for i = 1, math.min(2, #notes) do out[#out + 1] = notes[i].text end

    if canMake and canMake > 0 then
        out[#out + 1] = FT.C("dim", string.format(L["Your materials make %s"], FT.Num(canMake)))
    end
    -- a raid consumable: the timing
    local days = FT.Futures and FT.Futures.Days and FT.Futures.Days()
    if days then
        for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do
            if c.id == id then
                out[#out + 1] = FT.C("dim", string.format(L["Raids open in %d days: it usually climbs toward raid night"], days))
                break
            end
        end
    end
    return out
end

-- where a price comes from, in a word: AH, vendor, vendor~ (a guess), craft ("" when it isn't said)
local function SourceWord(source)
    if not source then return "" end
    return L[source == "ah" and "AH" or source]
end
UI.SourceWord = SourceWord

-- a small button in the panel's head
local function HeadButton(f, label, tip, onClick)
    local b = UI.Button(f, label, 10, 18, "default", onClick)
    b.label:SetFont(UI.FONT, UI.Size(11), "")
    b:FitText(16)
    b:SetTip(label, tip)
    return b
end

-- a material's watch star: lit when it's on your watchlist; a click puts it on or takes it off
local function WatchStar(parent)
    local star = CreateFrame("Button", nil, parent)
    star:SetSize(14, ROW_H)
    star:SetPoint("LEFT")
    star.text = UI.Text(star, 13, "dim", "CENTER")
    star.text:SetPoint("CENTER", 0, -2)
    star.text:SetText("*")
    star:SetScript("OnClick", function(self)
        if self.itemID then FT.Market.ToggleWatch(self.itemID) end
    end)
    UI.Hover(star, function(self)
        local on = FT.Market.IsWatched(self.itemID)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(on and L["On your watchlist: click to remove it"] or L["Click: watch this material"], 1, 1, 1)
        GameTooltip:Show()
    end)
    function star:Set(itemID)
        self.itemID = itemID
        UI.SetTextColor(self.text, FT.Market.IsWatched(itemID) and "accent" or "dim")
    end
    return star
end

-- the material's cell: its star, its icon past it, its name
local function NameCell(row)
    local c = UI.IconCell(row, ROW_H, 16, 11, 16)
    c.star = WatchStar(c)
    return c
end

local function PartTotal(part)
    return part.total or (part.unit and part.unit * part.qty)
end

local function ShowPart(row, part)
    local c = row.cells.name
    c.star:Set(part.itemID)
    c.icon:SetItem(part.itemID)
    -- how many first: the name may be cut short in the narrow column
    UI.Ellipsis(c.text, FT.C("dim", part.qty .. "x ") .. FT.ItemText(part.itemID), 12)
    local total = PartTotal(part)
    row.cells.total:SetText(total and FT.Money(math.floor(total), "short") or FT.C("down", L["no price"]))
    row.cells.ch:SetText(part.source == "vendor" and FT.C("dim", L["vendor"]) or FT.Pct(Ch7(part.itemID)))
end

-- a material's tooltip: the item, then its price, its week, what you hold of it and a cheaper craft
local function PartTip(row, part)
    UI.TipItem(row, part.itemID)
    local function Add(text, color)
        if not color then return UI.TipWords(text) end
        local r, g, b = UI.RGBA(color)
        GameTooltip:AddLine(text, r, g, b)
    end
    Add(" ")
    if part.unit then
        Add(string.format("%s %s  %s   x%d  =  %s", FT.Money(part.unit), L["each"], FT.C("dim", SourceWord(part.source)),
            part.qty, FT.Money(math.floor(PartTotal(part)))))
    else
        Add(L["no price"], "down")
    end
    local ch = Ch7(part.itemID)
    if ch then Add(L["This week"] .. ": " .. FT.Pct(ch)) end
    local held = FT.Port.Count(part.itemID)
    if held > 0 then Add(string.format(L["You hold %s"], FT.Num(held))) end
    if part.via then Add(string.format(L["Cheaper to craft yourself (%s)"], part.via.name or ""), "up") end
    GameTooltip:Show()
end

-- the sum's three lines: what the materials cost, what it sells for, the profit
local function SumTexts(r, e)
    local cost = e.complete and FT.Money(math.floor(e.cost), "short") or FT.C("dim", L["incomplete"])
    local sells = FT.C("dim", "—")
    if e.revenue then
        sells = FT.Money(math.floor(e.revenue), "short")
        if e.via == "vendor" then sells = sells .. FT.C("dim", " (" .. L["vendor"] .. ")") end
        local qty = math.max(1, r.outputQty or 1)
        if qty > 1 then sells = FT.C("dim", qty .. "x  ") .. sells end
    end
    local profit = FT.C("dim", "—")
    if e.profit and e.complete then
        local pct = math.floor((e.margin or 0) * 100 + 0.5)
        profit = FT.C(e.profit >= 0 and "up" or "down", FT.SignedMoney(math.floor(e.profit))) .. FT.C("dim", "  " .. pct .. "%")
    end
    return cost, sells, profit
end

-- how tall wrapped text stands: the game's measure, or (no measure yet) a count of its lines at the width
local function TextHeight(fs, text, w, size)
    local lines = 0
    for line in (text .. "\n"):gmatch("(.-)\n") do
        local plain = line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        lines = lines + math.max(1, math.ceil(#plain * size * 0.52 / math.max(60, w)))
    end
    local measured = fs.GetStringHeight and fs:GetStringHeight() or 0
    return math.max(measured, lines * (size + 4))
end

-- onPick(itemID): a material clicked
function UI.Materials(parent, onPick)
    local f = UI.Panel(parent, "bg1", "line")
    f.title = UI.Text(f, 13, "text")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetText(L["Craft breakdown"])
    f.who = UI.Text(f, 10, "dim")
    f.who:SetPoint("TOPLEFT", 12, -28)
    f.who:SetPoint("RIGHT", -10, 0)
    f.recipe = HeadButton(f, L["Recipe"], L["Open it on the Craft page"], function()
        if f.r then FT.OpenRecipe(f.r.key) end
    end)
    f.recipe:SetPoint("TOPRIGHT", -6, -7)
    f.watchAll = HeadButton(f, L["Watch all"], L["This item and its materials on your watchlist, together in a group named after it"],
        function()
            if f.itemID then FT.Market.WatchFamily(f.itemID, true) end -- (Update 72) with its recipe too
        end)

    local grow = tonumber(FT.S.textSize) or 0
    f.list = UI.List(f, {
        rowHeight = ROW_H,
        cols = {
            { key = "name", title = "", width = "fill", make = NameCell, cellHeight = ROW_H },
            { key = "total", title = "", width = 56 + 4 * grow, justify = "RIGHT", size = 11 },
            { key = "ch", title = "", width = 46 + 2 * grow, justify = "RIGHT", size = 11 },
        },
        liveID = function(part) return part.itemID end,
        update = ShowPart,
        onClick = function(part)
            if not UI.ItemClick(part.itemID) and onPick then onPick(part.itemID) end
        end,
        onEnter = PartTip,
    })

    -- the sum of one craft: a label on the left, its value on the right
    f.sep = UI.HLine(f, "line")
    f.sum = {}
    for i, label in ipairs({ L["Materials"], L["Sells for"], L["Profit a craft"] }) do
        local left = UI.Text(f, 11, "muted")
        left:SetText(label)
        f.sum[i] = { label = left, value = UI.Text(f, 12, "text", "RIGHT") }
    end
    f.advice = UI.WordWrap(UI.Text(f, 11, "text"), true)
    f.advice:SetJustifyV("TOP")
    if f.advice.SetSpacing then f.advice:SetSpacing(3) end

    -- lays it out from the top: the list's rows, the sum, the advice; returns the height
    local function Place(n, adviceText)
        local w = f:GetWidth()
        if not w or w <= 0 then w = 280 end
        local y = TOP
        f.list:ClearAllPoints()
        f.list:SetPoint("TOPLEFT", 1, -y)
        f.list:SetPoint("RIGHT", -1, 0)
        f.list:SetHeight(n * ROW_H)
        y = y + n * ROW_H + 6
        f.sep:ClearAllPoints()
        f.sep:SetPoint("TOPLEFT", 1, -y)
        f.sep:SetPoint("TOPRIGHT", -1, -y)
        y = y + 6
        for _, s in ipairs(f.sum) do
            s.label:ClearAllPoints()
            s.label:SetPoint("TOPLEFT", 12, -y)
            s.value:ClearAllPoints()
            s.value:SetPoint("TOPRIGHT", -12, -y)
            y = y + LINE_H
        end
        y = y + 6
        f.advice:ClearAllPoints()
        f.advice:SetPoint("TOPLEFT", 12, -y)
        f.advice:SetWidth(w - 24)
        f.advice:SetText(adviceText)
        local h = TextHeight(f.advice, adviceText, w - 24, UI.Size(11))
        f.advice:SetHeight(h)
        return y + h + 10
    end

    -- the item's recipe: true and the height the panel wants when there is one (false, 0: nothing to show)
    function f:SetItem(id, maxH)
        local r, known = nil, false
        if id then r, known = RecipeOf(id) end
        self.r, self.parts = r, {}
        if not r then
            self.e, self.itemID = nil, nil
            self.list:SetItems({})
            return false, 0
        end
        local e = FT.Craft.Eval(r)
        local parts = e.parts or {}
        self.e = e
        for _, part in ipairs(parts) do
            if part.itemID then self.parts[part.itemID] = true end
        end
        self.list:SetItems(parts, self.itemID == id) -- the same item: the list keeps its scroll
        self.itemID = id
        -- the Recipe button: only a recipe one of yours knows opens on the Craft page
        self.recipe:SetShown(known and FT.Craft.Best(id) ~= nil)
        self.watchAll:ClearAllPoints()
        if self.recipe:IsShown() then self.watchAll:SetPoint("RIGHT", self.recipe, "LEFT", -4, 0)
        else self.watchAll:SetPoint("TOPRIGHT", -6, -7) end
        self.who:SetText(known and string.format(L["%s knows it"], FT.Craft.KnownByText(r))
            or L["No character of yours knows it"])
        local texts = { SumTexts(r, e) }
        for i, s in ipairs(self.sum) do s.value:SetText(texts[i]) end

        local n = math.max(1, math.min(MAX_ROWS, #parts))
        local advice = Advice(id, r, e, known)
        local function Fit() return Place(n, table.concat(advice, "\n")) end
        local h = Fit()
        -- too tall for the room: the last advice lines go (the verdict stays), then fewer rows (the list scrolls)
        while maxH and h > maxH and #advice > 1 do
            advice[#advice] = nil
            h = Fit()
        end
        while maxH and h > maxH and n > 2 do
            n = n - 1
            h = Fit()
        end
        return true, h
    end
    -- the house its prices are of: an item window's own (nil: the one on)
    local setItem = f.SetItem
    function f:SetItem(id, maxH) return FT.House.With(self.house, setItem, self, id, maxH) end

    FT.On("FT_WATCH_CHANGED", function() if f:IsShown() and f.list.Refresh then f.list:Refresh() end end)

    -- one of its materials
    function f:Has(id) return (self.parts or {})[id] == true end

    return f
end
