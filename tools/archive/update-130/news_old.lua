-- (Update 116, Jay: "These 2 tabs need to be reworked") a story is two lines: its headline (and where it's from, how
-- long ago) over the items it moved most since, full names, each with its move
local function StoryRow(t, i)
    t.stories = t.stories or {}
    local r = t.stories[i]
    if r then return r end
    r = CreateFrame("Button", nil, t)
    r:SetHeight(UI.RowH(40))
    r.icon = UI.Icon(r, 26)
    r.icon:SetPoint("TOPLEFT", 0, -2)
    r.when = UI.Text(r, 11, "dim", "RIGHT")
    r.when:SetPoint("TOPRIGHT", 0, -2)
    r.head = UI.Text(r, 13, "text")
    r.head:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 0)
    r.head:SetPoint("RIGHT", r.when, "LEFT", -10, 0)
    if r.head.SetWordWrap then r.head:SetWordWrap(false) end
    r.moves = UI.Text(r, 11, "muted")
    r.moves:SetPoint("TOPLEFT", r.head, "BOTTOMLEFT", 0, -4)
    r.moves:SetPoint("RIGHT", 0, 0)
    if r.moves.SetWordWrap then r.moves:SetWordWrap(false) end
    r:SetScript("OnEnter", function(self)
        local e = self.e
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(T.Headline(e), 1, 0.82, 0)
        UI.TipWords(e.text or "", true)
        if e.url then GameTooltip:AddLine(" "); GameTooltip:AddLine(e.url .. "  (" .. L["click: copy it"] .. ")", 0.6, 0.6, 0.6, true) end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self)
        local e = self.e
        if e and e.url and FT.ShowLink then FT.ShowLink(T.Headline(e), e.text or "", e.url) end
    end)
    t.stories[i] = r
    return r
end

local function FillNews()
    local t = T.newsTile
    local rows = T.NewsRows(7)
    local I = FT.Intel
    t.moves:SetText("")
    FillRows(t, {}, 3)
    for _, r in ipairs(t.stories or {}) do r:Hide() end
    if not rows[1] then
        t.big:SetText(FT.C("dim", L["A quiet week"]))
        t.note:SetText(L["No hotfix, datamine or discovery this week that moves prices. When there is one, it's here first."])
        t.note:Show()
        t.go:SetText("")
        t.tip, t.click = nil, nil
        return
    end
    t.note:Hide()
    t.big:SetText("")
    t.sub:SetText("")
    -- (Update 128, Jay: "expand on news") the whole week's stories that fit the tile (it has the bottom row's height
    -- now), each with up to four of the items it moved
    local per = UI.RowH(40) + 6
    local fit = math.max(3, math.min(7, math.floor(((T.newsRoom or 0) - 44) / per)))
    local shown = math.min(fit, #rows)
    for n = 1, shown do
        local x = rows[n]
        local e = x.e
        local src = I.Source(e.src)
        local ago = FT.Day() - x.seen
        local when = ago == 0 and L["today"] or ago == 1 and L["yesterday"] or string.format(L["%d days ago"], ago)
        -- what it moved most since (with the same day's recipe-change materials when it's a rule change)
        local ids, seen, moved = {}, {}, {}
        for _, id in ipairs(e.items or {}) do ids[#ids + 1] = id end
        if e.kind == "rule" then
            for _, f in ipairs(I.Entries()) do
                if f.shift and I.DayOf(f.seen) == x.seen then for _, id in ipairs(f.items or {}) do ids[#ids + 1] = id end end
            end
        end
        for _, id in ipairs(ids) do
            if not seen[id] then
                seen[id] = true
                local ch = T.SinceDay(id, x.seen)
                if ch and math.abs(ch) >= 0.01 then moved[#moved + 1] = { id = id, ch = ch } end
            end
        end
        table.sort(moved, function(a, b) return math.abs(a.ch) > math.abs(b.ch) end)
        local bits = {}
        for k = 1, math.min(4, #moved) do
            local m = moved[k]
            bits[#bits + 1] = (FT.Name(m.id) or ("#" .. m.id)) .. " " .. FT.C(m.ch < 0 and "down" or "up",
                string.format("%+d%%", math.floor(m.ch * 100 + (m.ch < 0 and -0.5 or 0.5))))
        end
        local r = StoryRow(t, n)
        r.e = e
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", t.ticon, "BOTTOMLEFT", 0, -8 - (n - 1) * (UI.RowH(40) + 6))
        r:SetPoint("RIGHT", t, "RIGHT", -12, 0)
        local icon = (moved[1] and moved[1].id) or (e.items and e.items[1])
        if icon then r.icon:SetItem(icon) end
        r.icon:SetShown(icon ~= nil)
        UI.FitBits(r.head, T.Headline(e))
        r.when:SetText(((src and src.name) or "") .. ", " .. when)
        UI.FitBits(r.moves, #bits > 0 and (L["Since:"] .. " " .. table.concat(bits, FT.C("dim", "   ·   ")))
            or FT.C("dim", (e.items and #e.items > 0) and string.format(L["Touches %d items: no moves yet"], #e.items) or L["Nothing on the market to show yet"]))
        r:Show()
    end
    t.tip = nil
    t.go:SetText(#rows > shown and string.format(L["%d more this week: hover a story for all of it"], #rows - shown) or "")
    t.click = nil
end
T.FillNews = FillNews
