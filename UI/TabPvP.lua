-- Wolf: Make gold > PvP (v0.51) - what battlegrounds burn through and how you make gold from it, studied like the
-- raids (the PvP study: Forever's own sources first, Classic guides after; each item says how sure). Forever's
-- battleground holiday weeks on top: stock up the week before, sell into the week. The materials beside it.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.pvp = T

local list, matList, sub, box, matBox, built, seg, bracketDD
local CONF = { confirmed = "confirmed", likely = "likely" }
-- (Update 73) a tab of its own: the kit (by level bracket), twinks, the holiday weeks in our own sales, engineering
local state = { section = "kit", bracket = 6, twink = 19 }

-- (for the tests) the two lists
function T.Lists() return list, matList end

function T.Build(p)
    local R = FT.Tabs.radar
    -- (Update 75) Raid & PvP's PvP: Consumables (the kit and the engineering goods, one list) and Twinks. The holiday
    -- weeks went to Today's calendar.
    T.group = UI.GroupBar(p, "raidpvp")
    T.group:SetPoint("TOPLEFT", 12, -8)
    seg = UI.Segmented(p, { { "kit", L["Consumables"] }, { "twinks", L["Twinks"] } }, function(v) state.section = v; T.Layout(); T.Refresh() end, 22)
    seg:SetPoint("LEFT", T.group, "RIGHT", 16, 0)
    seg:SetValue(state.section)
    local opts = {}
    for i, b in ipairs(FT.PVP_BRACKETS or {}) do opts[#opts + 1] = { i, b[1] == b[2] and string.format(L["Level %d"], b[1]) or string.format(L["Levels %d-%d"], b[1], b[2]) } end
    bracketDD = UI.Dropdown(p, 150, opts, function(v)
        if state.section == "twinks" then state.twink = FT.PVP_BRACKETS[v][2] else state.bracket = v end
        T.Refresh()
    end)
    bracketDD:SetPoint("TOPRIGHT", -8, -8)
    bracketDD:SetValue(state.bracket)
    sub = UI.Text(p, 11, "dim")
    sub.allBits = true -- (a page's strip)
    sub:SetPoint("TOPLEFT", 14, -38)
    sub:SetPoint("RIGHT", p, "RIGHT", -12, 0)
    if sub.SetWordWrap then sub:SetWordWrap(false) end

    matBox = UI.Panel(p, "bg1", "line")
    matBox:SetPoint("TOPRIGHT", -8, -60)
    matBox:SetPoint("BOTTOMRIGHT", -8, 8)
    matBox:SetWidth(360)
    local matTitle = UI.Text(matBox, 12, "accent")
    matTitle:SetPoint("TOPLEFT", 10, -8)
    matTitle:SetText(L["Key materials"])
    local matSub = UI.Text(matBox, 10, "dim")
    matSub:SetPoint("TOPLEFT", matTitle, "BOTTOMLEFT", 0, -2)
    matSub:SetPoint("RIGHT", matBox, "RIGHT", -10, 0)
    matSub:SetText(L["What most of the PvP kit is made of"])

    box = UI.Panel(p, "bg1", "line")
    box:SetPoint("TOPLEFT", 8, -60)
    box:SetPoint("BOTTOMLEFT", 8, 8)
    box:SetPoint("RIGHT", matBox, "LEFT", -8, 0)
    list = UI.List(box, {
        rowHeight = UI.RowH(48), setup = R.RowSetup,
        update = function(row, x)
            if x.notListed then
                -- (Update 75) the kit nobody has listed: one line, not a row each
                row.icon:SetItem(nil)
                row.rank:SetText("")
                UI.FitBits(row.name, FT.C("muted", L["Not on the auction house right now"]))
                UI.FitBits(row.line, x.names)
                UI.SetTextColor(row.line, "dim")
                row.price:SetText("")
                row.ch:SetText("")
                row.chip:SetMove("NONE")
                return
            end
            row.icon:SetItem(x.id)
            if x.twink then
                row.rank:SetText(tostring(x.level))
                UI.FitBits(row.name, FT.ItemText(x.id, 40))
                UI.FitBits(row.line, string.format(L["level %d"], x.level) .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(x.perDay * 10 + 0.5) / 10))
                    .. FT.C("dim", "  ·  ") .. string.format(L["%s a day trades"], FT.Money(math.floor(x.gold), "short")))
                UI.SetTextColor(row.line, "muted")
                row.price:SetText(FT.Money(x.price, "short"))
                row.ch:SetText("")
                row.chip:SetMove("BUY") -- (85.4) a twink's piece, listed: buy it (every row has a call)
                return
            elseif x.eng then
                row.rank:SetText("")
                UI.FitBits(row.name, FT.ItemText(x.id, 40) .. FT.C("dim", "  ·  " .. (x.known and L["you know it"] or L["engineers only"])))
                UI.FitBits(row.line, string.format(L["costs %s to make"], FT.Money(math.floor(x.cost), "short")) .. FT.C("dim", "  ·  ")
                    .. string.format(L["sells %s a day"], FT.Num(math.floor(x.perDay + 0.5))) .. FT.C("dim", "  ·  ")
                    .. FT.C((x.profit or 0) > 0 and "up" or "down", string.format(L["%s a craft"], FT.Money(math.floor(x.profit or 0), "short"))))
                UI.SetTextColor(row.line, "muted")
                row.price:SetText(FT.Price(x.id) and FT.Money(FT.Price(x.id), "short") or "—")
                row.ch:SetText("")
                row.chip:SetMove((x.profit or 0) > 0 and "CRAFT" or "LATE") -- (85.4) it pays: CRAFT (engineers only, says the name)
                return
            end
            row.rank:SetText(x.rank and ("#" .. x.rank) or "")
            UI.FitBits(row.name, FT.ItemText(x.id, 34) .. FT.C("dim", "  ·  " .. x.roles))
            local c = FT.Ahead and FT.Ahead.Call(x.id)
            local call = (c and c.sure >= 40) and (FT.C("dim", "  ·  ") .. FT.C(c.move >= 0 and "up" or "down", FT.An.Pc(c.move))
                .. FT.C("dim", " " .. L["next week"] .. ", " .. c.sure .. "% " .. L["sure"])) or ""
            -- (Update 69) the crafts of the kit: yours to make, and what one leaves
            local mark = FT.Craft and FT.Craft.Mark(x.id)
            UI.FitBits(row.line, (x.moveText or "") .. call .. (mark and (FT.C("dim", "  ·  ") .. mark) or ""))
            UI.SetTextColor(row.line, (R.MOVES[x.move] or R.MOVES.STEADY)[2])
            local m = x.market
            row.price:SetText(m.price and FT.Money(m.price, "short") or FT.C("dim", L["none listed"]))
            row.ch:SetText(R.Change(m.ch7))
            row.chip:SetMove(x.move)
        end,
        onClick = function(x) if x.id and not UI.ItemClick(x.id) then T.ShowCard(x.id) end end,
        clickHint = L["its details on the right"],
        onEnter = function(row, x)
            if x.notListed then return end
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            if x.twink then
                GameTooltip:AddLine(L["Twinks gear a character at the top of a battleground bracket and pay well for the best of that level. From our sales: what sells for that bracket here."], 0.85, 0.87, 0.9, true)
                GameTooltip:Show()
                return
            elseif x.eng then
                GameTooltip:AddLine(L["Engineers make these for battlegrounds: what one costs to make against what it sells for, after the cut."], 0.85, 0.87, 0.9, true)
                GameTooltip:Show()
                return
            end
            GameTooltip:AddLine(string.format(L["#%d for battlegrounds: %s"], x.rank, x.roles), 1, 0.82, 0)
            GameTooltip:AddLine(x.note, 0.85, 0.87, 0.9, true)
            GameTooltip:AddDoubleLine(L["How sure"], L[CONF[x.conf] or "?"], 0.6, 0.64, 0.7, 1, 1, 1)
            local m = x.market
            GameTooltip:AddDoubleLine(L["Listed / sold a day"], FT.Num(m.listed or 0) .. " / " .. FT.Num(math.floor((m.perDay or 0) + 0.5)), 0.6, 0.64, 0.7, 1, 1, 1)
            local c = FT.Ahead and FT.Ahead.Call(x.id)
            if c and c.sure >= 40 then
                GameTooltip:AddLine(string.format(L["How sure: %d%% (right %d of %d weeks on its last 30 days)"], c.sure, c.hits, c.weeks), 0.85, 0.87, 0.9, true)
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(x.moveText or "", 0.4, 0.9, 0.4, true)
            GameTooltip:Show()
        end,
    })
    list:SetTaste(3) -- (v0.64) Wolf Lite: a taste
    list:SetPoint("TOPLEFT", 1, -1)
    list:SetPoint("BOTTOMRIGHT", -1, 4)
    list:SetEmptyText(L["The study's list is empty."])

    matList = UI.List(matBox, {
        rowHeight = UI.RowH(46), setup = R.MatSetup,
        update = function(row, x)
            row.icon:SetItem(x.id)
            row.name:SetText(FT.ItemText(x.id, 26))
            local bits = { string.format(L["in %d of the kit"], #x.into) }
            if x.held > 0 then bits[#bits + 1] = string.format(L["you hold %s"], FT.Num(x.held)) end
            UI.FitBits(row.line, table.concat(bits, "  ·  "))
            row.price:SetText(x.market.price and FT.Money(x.market.price, "short") or FT.C("dim", "—"))
            row.ch:SetText(R.Change(x.market.ch7))
            row.chip:SetMove(x.move)
        end,
        onClick = function(x) if not UI.ItemClick(x.id) then FT.PeekItem(x.id) end end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(x.moveText or "", 0.4, 0.9, 0.4, true)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Goes into"], 1, 0.82, 0)
            for i, id in ipairs(x.into) do
                if i > 8 then break end
                GameTooltip:AddLine(FT.ItemText(id, 34), 0.85, 0.87, 0.9)
            end
            GameTooltip:Show()
        end,
    })
    matList:SetTaste(3)
    matList:SetPoint("TOPLEFT", 1, -40)
    matList:SetPoint("BOTTOMRIGHT", -1, 4)
    matList:SetEmptyText(L["Working out the materials..."])
    -- (Update 75) the craft card, where the key materials are
    T.card = UI.CraftCard(p)
    T.card:SetPoint("TOPRIGHT", -8, -60)
    T.card:SetPoint("BOTTOMRIGHT", -8, 8)
    T.card:SetWidth(360)
    T.card.onClose = function() T.Layout() end
    built = true
    T.Layout()
end

function T.ShowCard(id)
    if not T.card then return FT.PeekItem(id) end
    T.card:ShowItem(id)
    T.Layout()
end

function T.Layout()
    if not box then return end
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 8, -60)
    box:SetPoint("BOTTOMLEFT", 8, 8)
    if T.card and T.card:IsShown() then
        matBox:Hide()
        box:SetPoint("RIGHT", T.card, "LEFT", -8, 0)
    elseif state.section == "kit" then
        matBox:Show()
        box:SetPoint("RIGHT", matBox, "LEFT", -8, 0)
    else
        matBox:Hide()
        box:SetPoint("RIGHT", -8, 0)
    end
    bracketDD:SetShown(state.section == "kit" or state.section == "twinks")
    if state.section == "twinks" then
        for i, b in ipairs(FT.PVP_BRACKETS or {}) do if b[2] == state.twink then bracketDD:SetValue(i) end end
    else
        bracketDD:SetValue(state.bracket)
    end
end

-- the line under the sections: the battleground weeks, the kit's basket, the season
local function Strip()
    local F = FT.Futures
    local bits = {}
    local cal = F.PvPCalendar()
    if cal ~= "" then bits[#bits + 1] = cal end
    local b = F.PvPBasket()
    if b then
        bits[#bits + 1] = string.format(L["PvP basket %s"], FT.Money(math.floor(b.total), "short")) .. (b.ch7 and (" " .. FT.Pct(b.ch7) .. FT.C("dim", " " .. L["this week"])) or "")
    end
    bits[#bits + 1] = FT.C("dim", L["Field of Honor: weeks 4, 7 and 10 of the season pay extra"])
    return table.concat(bits, FT.C("dim", "  ·  "))
end

function T.Refresh()
    if not built then return end
    local F = FT.Futures
    UI.FitBits(sub, Strip())
    if state.section == "twinks" then
        local rows, asked = F.Twinks(state.twink)
        for _, x in ipairs(rows) do x.twink = true end
        list:SetEmptyText(asked > 0 and L["Reading the gear of that level from the game: the list fills in a minute or two."]
            or L["Nothing of that level sells here yet."])
        list:SetItems(rows, true)
        return
    end
    local bracket = FT.PVP_BRACKETS and FT.PVP_BRACKETS[state.bracket] or nil
    if bracket and bracket[2] >= 60 then bracket = nil end
    -- (Update 75) one list: the kit (ranked, priced first, no vendor goods), then the engineering goods that pay;
    -- what nobody has listed is one line at the end
    local rows, seen, missing = {}, {}, {}
    for _, x in ipairs(FT.Tabs.radar.Ranked(F.PvP(bracket))) do
        seen[x.id] = true
        if x.unpriced then missing[#missing + 1] = FT.Name(x.id) or tostring(x.id) else rows[#rows + 1] = x end
    end
    if not bracket then
        for _, x in ipairs(F.Engineering()) do
            if not seen[x.id] and (x.profit or 0) > 0 then x.eng = true; rows[#rows + 1] = x end
        end
    end
    if #missing > 0 then rows[#rows + 1] = { notListed = true, names = table.concat(missing, ", ") } end
    list:SetEmptyText(L["The study's list is empty."])
    list:SetItems(rows, true)
    matList:SetItems(FT.Tabs.radar.MoveOrder(F.PvPMaterials(10)), true) -- (85.4) every row a call
end
T.OnShow = T.Refresh
function T.SetSection(v)
    if v == "eng" or v == "holiday" then v = "kit" end -- (Update 75) folded into Consumables / the calendar
    state.section = v
    if seg then seg:SetValue(v) end
    T.Layout()
    T.Refresh()
end
function T.SetBracket(i) state.bracket = i; if state.section == "twinks" and FT.PVP_BRACKETS[i] then state.twink = FT.PVP_BRACKETS[i][2] end; T.Layout(); T.Refresh() end
T.state = state
FT.On("FT_ITEMS_LOADED", function() if list and list:IsVisible() and state.section == "twinks" then FT.Debounce("pvpPage", 2, T.Refresh) end end)
FT.On("FT_INVENTORY_CHANGED", function() if list and list:IsVisible() then FT.Debounce("pvpPage", 1, T.Refresh) end end)
FT.On("FT_MARKET_READY", function() if list and list:IsVisible() then FT.Debounce("pvpPage", 1, T.Refresh) end end)
