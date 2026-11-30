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

function T.Build(p)
    local R = FT.Tabs.radar
    seg = UI.Segmented(p, { { "kit", L["The kit"] }, { "twinks", L["Twinks"] }, { "holiday", L["Holiday weeks"] },
        { "eng", L["Engineering"] } }, function(v) state.section = v; T.Layout(); T.Refresh() end, 22)
    seg:SetPoint("TOPLEFT", 12, -8)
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
            row.icon:SetItem(x.id)
            if x.twink then
                row.rank:SetText(tostring(x.level))
                UI.FitBits(row.name, FT.ItemText(x.id, 40))
                UI.FitBits(row.line, string.format(L["level %d"], x.level) .. FT.C("dim", "  ·  ") .. string.format(L["sells %s a day"], FT.Num(math.floor(x.perDay * 10 + 0.5) / 10))
                    .. FT.C("dim", "  ·  ") .. string.format(L["%s a day trades"], FT.Money(math.floor(x.gold), "short")))
                UI.SetTextColor(row.line, "muted")
                row.price:SetText(FT.Money(x.price, "short"))
                row.ch:SetText("")
                row.chip:SetMove("STEADY")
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
                row.chip:SetMove((x.profit or 0) > 0 and (x.known and "CRAFT" or "STEADY") or "LATE")
                return
            end
            row.rank:SetText("#" .. x.rank)
            UI.FitBits(row.name, FT.ItemText(x.id, 34) .. FT.C("dim", "  ·  " .. x.roles))
            local c = FT.Ahead and FT.Ahead.Call(x.id)
            local call = (c and c.sure >= 40) and (FT.C("dim", "  ·  ") .. FT.C(c.move >= 0 and "up" or "down", FT.An.Pc(c.move))
                .. FT.C("dim", " " .. L["next week"] .. ", " .. c.sure .. "% " .. L["sure"])) or ""
            -- (Update 69) the crafts of the kit: yours to make, and what one leaves
            local mark = FT.Craft and FT.Craft.Mark(x.id)
            if state.section == "holiday" then
                local h = FT.Futures.Holiday(x.id)
                local bits = {}
                for i, e in ipairs(h or {}) do
                    if i > 3 then break end
                    bits[#bits + 1] = FT.C(e.change >= 0 and "up" or "down", string.format("%s %s", e.name, FT.An.Pc(e.change)))
                end
                call, mark = "", nil
                x.holidayText = h and table.concat(bits, FT.C("dim", "  ·  ")) or FT.C("dim", L["not enough holiday weeks seen yet"])
                UI.FitBits(row.line, x.holidayText)
            else
                UI.FitBits(row.line, (x.moveText or "") .. call .. (mark and (FT.C("dim", "  ·  ") .. mark) or ""))
            end
            UI.SetTextColor(row.line, (R.MOVES[x.move] or R.MOVES.STEADY)[2])
            local m = x.market
            row.price:SetText(m.price and FT.Money(m.price, "short") or FT.C("dim", L["none listed"]))
            row.ch:SetText(R.Change(m.ch7))
            row.chip:SetMove(x.move)
        end,
        onClick = function(x) if not UI.ItemClick(x.id) then FT.OpenItem(x.id) end end,
        onEnter = function(row, x)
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
            if state.section == "holiday" then
                GameTooltip:AddLine(L["How this item sold in each battleground's holiday week against the other weeks, from our own sales of the last 60 days."], 0.85, 0.87, 0.9, true)
                GameTooltip:AddLine(" ")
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
        onClick = function(x) if not UI.ItemClick(x.id) then FT.OpenItem(x.id) end end,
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
    built = true
    T.Layout()
end

function T.Layout()
    if not box then return end
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 8, -60)
    box:SetPoint("BOTTOMLEFT", 8, 8)
    if state.section == "kit" then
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
    elseif state.section == "eng" then
        local rows = F.Engineering()
        for _, x in ipairs(rows) do x.eng = true end
        list:SetEmptyText(L["No engineering goods with sales yet."])
        list:SetItems(rows, true)
        return
    end
    local bracket = state.section == "kit" and FT.PVP_BRACKETS and FT.PVP_BRACKETS[state.bracket] or nil
    if bracket and bracket[2] >= 60 then bracket = nil end
    list:SetEmptyText(L["The study's list is empty."])
    list:SetItems(F.PvP(bracket), true)
    if state.section == "kit" then matList:SetItems(F.PvPMaterials(10), true) end
end
T.OnShow = T.Refresh
function T.SetSection(v)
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
