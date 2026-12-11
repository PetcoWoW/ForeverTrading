-- Wolf: Today, the first page (v0.42). What everything you own is worth and what the last price update did to it;
-- then the calendar and your best moves, and under them In your bags, Your movers and While you were away (each
-- scrolls). Tried first in Wolf Lab.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.today = T

local PAD, GAP = 12, 10
local built

---------------------------------------------------------------------------
-- Your top 3: the wolf's moves for you (FT.Eye); short of three, today's market fills in (a flip, the best thing to
-- farm, a craft, a disenchant, a vendor deal). Also what the Market page's old overview showed.
---------------------------------------------------------------------------
function FT.TopMoves(n)
    n = n or 3
    local cards, shown = {}, {}
    local okEye, moves = pcall(FT.Eye.Moves, n)
    if okEye then
        for _, m in ipairs(moves or {}) do
            cards[#cards + 1] = { id = m.id, kind = m.kind, label = m.label, gold = m.value or "", what = m.text, tip = m.why,
                amount = type(m.gold) == "number" and m.gold or nil }
            shown[m.id] = true
        end
    end
    local personal = #cards
    local best = {}
    -- (Update 109) a buy past your gold floor isn't a move
    local spend = FT.Spendable()
    for _, d in ipairs(FT.Deals.List() or {}) do
        if (d.cost or 0) <= spend and (not best[d.kind] or d.profit > best[d.kind].profit) then best[d.kind] = d end
    end
    local flip = best.RESELL
    if #cards < n and flip and not shown[flip.id] then
        cards[#cards + 1] = { id = flip.id, kind = "RESELL", label = "FLIP IT", gold = "+" .. FT.Money(math.floor(flip.profit), "gold"), amount = flip.profit,
            what = string.format(L["%s: under its usual price, sells every day"], FT.ItemText(flip.id, 24)), worst = flip.worst }
        shown[flip.id] = true
    end
    local farm = FT.Tabs.signals and FT.Tabs.signals.FarmRows and FT.Tabs.signals.FarmRows(true)
    local f1 = farm and farm[1]
    if #cards < n and f1 and not shown[f1.id] then
        cards[#cards + 1] = { id = f1.id, kind = "FARM", label = "FARM IT", gold = FT.Money(f1.price or 0, "short") .. FT.C("dim", " " .. L["each"]),
            what = string.format(L["%s: sells %s a day"], FT.ItemText(f1.id, 24), FT.Num(math.floor((f1.perDay or 0) + 0.5))),
            tip = string.format(L["One farmer selling a share of each day's sales makes about %s a day from it."], FT.Money(math.floor(f1.yours or 0), "gold")) }
        shown[f1.id] = true
    end
    if #cards < n then
        local crafts = FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts()
        local c = crafts and crafts[1]
        if c and not shown[c.id] then
            cards[#cards + 1] = { id = c.id, kind = "CRAFT", label = c.mode == "de" and "CRAFT + DE" or "CRAFT IT",
                gold = "+" .. FT.Money(math.floor(c.profit), "gold"), amount = c.profit, what = string.format(L["%s: %s"], FT.ItemText(c.id, 24), L[c.recipe.prof or "?"]) }
            shown[c.id] = true
        end
    end
    if #cards < n then
        local de = FT.Enchant and FT.Enchant.Deals()
        local d
        for _, x in ipairs(de or {}) do if (x.cost or x.price or 0) <= spend then d = x break end end
        if d and not shown[d.id] then
            cards[#cards + 1] = { id = d.id, kind = "DE", label = "DE IT", gold = "+" .. FT.Money(math.floor(d.profit), "gold"),
                what = string.format(L["%s: buy it, disenchant it"], FT.ItemText(d.id, 24)) }
            shown[d.id] = true
        end
    end
    if #cards < n and best.VENDOR and not shown[best.VENDOR.id] then
        cards[#cards + 1] = { id = best.VENDOR.id, kind = "VENDOR", label = "VENDOR IT", gold = "+" .. FT.Money(math.floor(best.VENDOR.profit), "gold"),
            what = string.format(L["%s: a vendor pays more than it costs"], FT.ItemText(best.VENDOR.id, 24)) }
    end
    return cards, personal > 0, personal
end

-- (Update 85, the art pass) each panel's title with one small game icon beside it, and a thin gold rule under it
local ICONS = { bags = "Interface\\Icons\\INV_Misc_Bag_08", purse = "Interface\\Icons\\INV_Misc_Coin_02",
    moves = "Interface\\Icons\\INV_Misc_Map_01", mail = "Interface\\Icons\\INV_Letter_15", loot = "Interface\\Icons\\INV_Misc_Gem_Pearl_04",
    cal = "Interface\\Icons\\INV_Misc_Note_01", road = "Interface\\Icons\\Ability_Hunter_Pathfinding" }
T.ICONS = ICONS
local function TitleIcon(b, icon)
    b.ticon = b:CreateTexture(nil, "ARTWORK")
    b.ticon:SetSize(14, 14)
    b.ticon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    b.ticon:SetPoint("TOPLEFT", 12, -10)
    b.ticon:SetTexture(icon or ICONS.bags)
    b.title:ClearAllPoints()
    b.title:SetPoint("LEFT", b.ticon, "RIGHT", 7, 0)
    b.rule = UI.Tex(b, "BORDER", "line", 0.5)
    b.rule:SetHeight(1)
    b.rule:SetPoint("TOPLEFT", 8, -31)
    b.rule:SetPoint("TOPRIGHT", -8, -31)
    function b:SetIcon(i) self.ticon:SetTexture(i) end
end
T.TitleIcon = TitleIcon
local function Box(parent, title, icon)
    local b = UI.Panel(parent, "bg1", "line")
    b.title = UI.Text(b, 13, "muted")
    b.title:SetPoint("TOPLEFT", 12, -10)
    b.title:SetText(title)
    TitleIcon(b, icon)
    return b
end

-- a scrolling list of items: name, price, today's move (or, for your bags, the verdict and worth)
-- (Update 85, the mock-up's rows) the item's icon in its quality's frame, its name over one line of why, its worth on
-- the right and, for your bags, its tag at the far right
local function ItemList(box, bags, wide)
    local list = UI.List(box, {
        rowHeight = UI.RowH(bags and 44 or 40),
        setup = function(row)
            row.icon = UI.Icon(row, 28)
            row.icon:SetPoint("LEFT", 6, 0)
            if bags then
                row.badge = UI.Badge(row, 60, 18)
                row.badge:SetPoint("RIGHT", -6, 0)
            end
            row.right = UI.Text(row, 13, "text", "RIGHT")
            row.right:SetPoint("RIGHT", bags and row.badge or row, bags and "LEFT" or "RIGHT", bags and -10 or -6, 0)
            row.right:SetWidth(UI.RowH((bags or wide) and 80 or 60) + 4 * (tonumber(FT.S.textSize) or 0))
            -- (v0.63) your movers: a bar behind the row, as long as its gold move is next to the biggest
            row.heat = UI.Tex(row, "BACKGROUND", "up", 0.10)
            row.heat:SetPoint("TOPLEFT", 0, -1)
            row.heat:SetPoint("BOTTOMLEFT", 0, 1)
            row.heat:Hide()
            row.name = UI.Text(row, 13, "text")
            row.name:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, 1)
            row.name:SetPoint("RIGHT", row.right, "LEFT", -8, 0)
            row.sub = UI.Text(row, 11, "dim")
            row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
            row.sub:SetPoint("RIGHT", row.right, "LEFT", -8, 0)
            if row.sub.SetWordWrap then row.sub:SetWordWrap(false) end
            row.mid = row.sub -- (the old middle column: now the line under the name)
            row.line = UI.HLine(row, "line", 0.35)
            row.line:SetPoint("BOTTOMLEFT", 8, 0)
            row.line:SetPoint("BOTTOMRIGHT", -8, 0)
        end,
        update = function(row, x)
            row.icon:SetItem(x.id)
            -- (v0.63) every name the same size: a long one ends in "..." (the count first, so it stays)
            local name = (x.qty and FT.C("dim", FT.Num(x.qty) .. "× ") or "") .. FT.ItemText(x.id)
            row.heat:SetShown(x.heat ~= nil)
            if x.heat then
                UI.SetTexColor(row.heat, x.gold >= 0 and "up" or "down", 0.10)
                row.heat:SetWidth(math.max(2, (row:GetWidth() or 200) * x.heat))
            end
            UI.Ellipsis(row.name, name, 13)
            if bags then
                row.badge:Set(x.signal or "NODATA", x.label, x.strength, x.id)
                UI.FitBits(row.sub, x.reason or "")
                row.right:SetText(FT.Money(x.value, "gold"))
            elseif x.gold then
                -- (v0.52) your movers: today's move, and what it did to what you hold
                UI.FitBits(row.sub, FT.C(x.ch1 >= 0 and "up" or "down", FT.An.Pc(x.ch1)))
                row.right:SetText(FT.C(x.gold >= 0 and "up" or "down", (x.gold >= 0 and "+" or "-") .. FT.Money(math.abs(math.floor(x.gold)), "gold")))
            elseif x.what then
                -- (v0.52) while you were away: sold, came back, bought; (v0.63) your auctions, what you picked up
                UI.FitBits(row.sub, x.what)
                row.right:SetText(x.value or "")
            else
                UI.FitBits(row.sub, FT.Money(x.price, "short"))
                row.right:SetText(FT.C((x.ch1 or 0) >= 0 and "up" or "down", FT.An.Pc(x.ch1 or 0)))
            end
        end,
        onClick = function(x) if not UI.ItemClick(x.id) then FT.PeekItem(x.id) end end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            if x.reason then
                GameTooltip:AddLine(" ")
                UI.TipWords(x.reason, true)
                GameTooltip:Show()
            end
        end,
    })
    list:SetPoint("TOPLEFT", 6, -36)
    list:SetPoint("BOTTOMRIGHT", -4, 6)
    return list
end

---------------------------------------------------------------------------
-- Coming up (v0.50): the next seven days, each with its events (the Darkmoon Faire, a battleground's holiday week,
-- the raids, a holiday); click a day for what it pulls on. Under the days: next week's calls, how sure Wolf is.
---------------------------------------------------------------------------
local DAY = 86400
local function DayStart(t)
    local d = date("*t", t)
    d.hour, d.min, d.sec = 0, 0, 0
    return time(d)
end

-- (v0.51) where an event's tag leads: a battleground week to PvP, the raids to Raids; the Faire and the holidays
-- open their day here (what they pull on)
local function Jump(c, d)
    local e = d.events and d.events[1]
    if not e then return end
    -- (Update 126: Raid & PvP is gone) the raids: Invest's raid picks
    if e.kind == "raid" then return FT.ShowSub("invest", "raidpicks") end
    c.weeks = 1
    c.from = d.t
    c.picked = d.t
    T.FillComing()
end

local function DayCell(c, parent)
    local d = CreateFrame("Button", nil, parent)
    d.bg = d:CreateTexture(nil, "BACKGROUND")
    d.bg:SetAllPoints()
    d.bg:SetColorTexture(1, 1, 1, 0.04)
    d.day = UI.Text(d, 11, "dim")
    d.day:SetPoint("TOPLEFT", 6, -4)
    d.num = UI.Text(d, 13, "text")
    d.num:SetPoint("TOPRIGHT", -6, -3)
    d.ev = UI.Text(d, 10, "accent")
    d.ev:SetPoint("TOPLEFT", 6, -22)
    d.ev:SetPoint("BOTTOMRIGHT", -4, 2)
    d.ev:SetJustifyV("TOP")
    if d.ev.SetWordWrap then d.ev:SetWordWrap(true) end
    if d.ev.SetMaxLines then d.ev:SetMaxLines(2) end
    -- the tag: a link to its section
    d.evBtn = CreateFrame("Button", nil, d)
    d.evBtn:SetAllPoints(d.ev)
    d.evBtn:SetScript("OnClick", function() Jump(c, d) end)
    d.evBtn:SetScript("OnEnter", function() d:GetScript("OnEnter")(d) end)
    d.evBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    d:SetScript("OnClick", function(self)
        if c.weeks > 1 then return Jump(c, self) end
        if c.picked == self.t then c.picked = nil else c.picked = self.t end
        T.FillComing()
    end)
    d:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(date("%A %b %d", self.t), 1, 0.82, 0)
        for _, e in ipairs(self.events or {}) do UI.TipWords(e.name .. (e.where and (" (" .. e.where .. ")") or ""), true) end
        if not self.events or #self.events == 0 then GameTooltip:AddLine(L["Nothing on the calendar"], 0.6, 0.6, 0.6) end
        local e = self.events and self.events[1]
        if e and (e.kind == "bg" or e.kind == "raid") then
            GameTooltip:AddLine(e.kind == "bg" and L["Click the event: PvP"] or L["Click the event: Raids"], 0.58, 0.55, 0.5)
        end
        if c.weeks == 1 then GameTooltip:AddLine(L["Click the day: what it pulls on"], 0.58, 0.55, 0.5) end
        GameTooltip:Show()
    end)
    d:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return d
end

local function BuildComing(parent)
    local c = UI.Panel(parent, "bg1", "line")
    c.weeks = 1
    c.title = UI.Text(c, 13, "muted")
    c.title:SetPoint("TOPLEFT", 12, -10)
    c.title:SetText(L["Coming up"])
    TitleIcon(c, ICONS.cal)
    -- (v0.51) "All of it": four weeks right here; again, back to this week
    c.all = UI.Button(c, L["All of it"], 10, 18, "default", function()
        c.weeks = (c.weeks == 1) and 4 or 1
        c.from, c.picked = nil, nil
        T.FillComing()
    end)
    c.all:FitText(16)
    c.all:SetPoint("TOPRIGHT", -8, -6)
    c.hint = UI.Text(c, 11, "dim")
    c.hint:SetPoint("LEFT", c.title, "RIGHT", 10, 0)
    c.hint:SetPoint("RIGHT", c.all, "LEFT", -8, 0)
    if c.hint.SetWordWrap then c.hint:SetWordWrap(false) end
    c.days = {}
    local strip = CreateFrame("Frame", nil, c)
    strip:SetPoint("TOPLEFT", 8, -32)
    strip:SetPoint("RIGHT", -8, 0)
    strip:SetHeight(UI.RowH(58))
    c.strip = strip
    for i = 1, 28 do c.days[i] = DayCell(c, strip) end
    function c:LayDays()
        local w, h = strip:GetWidth() or 0, strip:GetHeight() or 0
        local rows = self.weeks
        local cw = (w - 6 * 4) / 7
        local ch = (h - (rows - 1) * 4) / rows
        for i, d in ipairs(self.days) do
            local on = i <= rows * 7
            d:SetShown(on)
            if on then
                local r, k = math.floor((i - 1) / 7), (i - 1) % 7
                d:ClearAllPoints()
                d:SetPoint("TOPLEFT", strip, "TOPLEFT", k * (cw + 4), -r * (ch + 4))
                d:SetSize(cw, ch)
                -- small cells: the day and one tag
                if d.ev.SetMaxLines then d.ev:SetMaxLines(rows > 1 and 1 or 2) end
                d.ev:ClearAllPoints()
                d.ev:SetPoint("TOPLEFT", 6, rows > 1 and -18 or -22)
                d.ev:SetPoint("BOTTOMRIGHT", -4, 2)
            end
        end
    end
    UI.OnSize(strip, function() c:LayDays() end)
    c.list = UI.List(c, {
        rowHeight = UI.RowH(24),
        setup = function(row)
            row.right = UI.Text(row, 12, "text", "RIGHT")
            row.right:SetPoint("RIGHT", -4, 0)
            row.right:SetWidth(UI.RowH(96) + 4 * (tonumber(FT.S.textSize) or 0))
            row.name = UI.Text(row, 12, "text")
            row.name:SetPoint("LEFT", 6, 0)
            row.name:SetPoint("RIGHT", row.right, "LEFT", -6, 0)
            if row.name.SetWordWrap then row.name:SetWordWrap(false) end
        end,
        update = function(row, x)
            local c2 = x.call
            if not c2 then
                UI.FitBits(row.name, FT.ItemText(x.id))
                row.right:SetText(FT.C("dim", L["no call yet"]))
                return
            end
            local mv = (c2.move >= 0 and FT.C("up", FT.An.Pc(c2.move)) or FT.C("down", FT.An.Pc(c2.move)))
            UI.FitBits(row.name, FT.ItemText(x.id) .. FT.C("dim", "  ·  ") .. mv .. FT.C("dim", "  ·  " .. (c2.why or "")))
            row.right:SetText(FT.Ahead.SureText(c2.sure))
        end,
        onClick = function(x) if not UI.ItemClick(x.id) then FT.PeekItem(x.id) end end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            if x.call then
                GameTooltip:AddLine(" ")
                if x.call.outlook then
                    -- (95.9) the Outlook's call: its reasons, and how sure from its own graded record
                    for k, w in ipairs(x.call.outlook.why or {}) do
                        if k <= 3 then UI.TipWords(w, true) end
                    end
                end
                UI.TipWords(FT.Ahead.SureLine(x.call), true)
            end
            GameTooltip:Show()
        end,
    })
    c.list:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", -2, -6)
    c.list:SetPoint("BOTTOMRIGHT", -4, 6)
    c.list:SetEmptyText(L["Working out next week's calls..."])
    return c
end

function T.FillComing()
    local c = T.coming
    if not c then return end
    local now = time()
    local four = c.weeks > 1
    -- four weeks: the days fill the card; this week: seven days and their list under them
    c.strip:SetHeight(four and math.max(UI.RowH(58), (c:GetHeight() or 196) - 40) or UI.RowH(58))
    c.list:SetShown(not four)
    c:LayDays()
    c.all:SetLabel(four and L["This week"] or L["All of it"])
    c.all:FitText(16)
    local first = DayStart(c.from or now)
    local events = FT.Ahead.Events(c.weeks * 7 + 1, first)
    for i, d in ipairs(c.days) do
        if i > c.weeks * 7 then break end
        local t = DayStart(first + (i - 1) * DAY + 3600) -- (an hour in: a clock change doesn't slip a day)
        d.t = t
        d.day:SetText((t == DayStart(now)) and L["Today"] or date(four and "%b" or "%a", t))
        d.num:SetText(date("%d", t))
        d.events = {}
        local tags = {}
        for _, e in ipairs(events) do
            if e.t < t + DAY and e.ends > t then
                d.events[#d.events + 1] = e
                if #tags < 2 then tags[#tags + 1] = e.short end
            end
        end
        -- (four weeks: one short tag a day, and how many more)
        if four then
            local e = d.events[1]
            local tag = e and (e.kind == "bg" and L["PvP"] or e.short) or ""
            d.ev:SetText(tag .. (#d.events > 1 and (" +" .. (#d.events - 1)) or ""))
        else
            d.ev:SetText(table.concat(tags, "\n"))
        end
        d.evBtn:SetShown(#d.events > 0)
        d.bg:SetColorTexture(1, 1, 1, (c.picked == t) and 0.14 or (#d.events > 0 and 0.07 or 0.03))
    end
    if four then
        c.hint:SetText(L["four weeks · click an event for its page"])
        return
    end
    -- the list: the picked day's event items, else next week's best farms
    local rows = {}
    if c.picked then
        local seen = {}
        for _, d in ipairs(c.days) do
            if d.t == c.picked then
                for _, e in ipairs(d.events) do
                    for _, id in ipairs(FT.Ahead.EventItems(e.kind)) do
                        if not seen[id] then
                            seen[id] = true
                            local call = FT.Ahead.Call(id)
                            if not call or call.sure >= 40 then rows[#rows + 1] = { id = id, call = call } end
                        end
                    end
                end
            end
        end
        c.hint:SetText(date("%a %b %d", c.picked) .. FT.C("dim", "  ·  " .. L["what it pulls on"]))
        c.list:SetEmptyText(L["Nothing on the calendar that day."])
    else
        local l = FT.Ahead.Lists(function() if T.coming and T.coming:IsVisible() then T.FillComing() end end)
        -- (v0.52) the top three (v0.63: Next week left Farm it; Coming up keeps the calls)
        for i, r in ipairs(l and l.farms or {}) do if i <= 3 then rows[#rows + 1] = r end end
        c.hint:SetText(L["top farms next week · click a day for its events"])
        c.list:SetEmptyText(l and L["No call sure enough yet: new prices come every hour."] or L["Working out next week's calls..."])
    end
    c.list:SetItems(rows)
end

---------------------------------------------------------------------------
-- Your best moves (v0.50): one card, it scrolls - your best asset first, then the wolf's moves for you and today's
-- market (a flip, a farm, a craft, a disenchant, a vendor deal)
---------------------------------------------------------------------------
-- (Update 85, the mock-up) Your next moves as three cards side by side: what kind of move (POST, UNDERCUT, CRAFT
-- IT...), the item, the gold, the one line of why, and its tag. The first one is lit: do it first. On a leveling alt
-- the same three cards say what helps on the road (Extra\UI6.lua: CG.Farm, CG.Gather, the mailbox).
local function MoveCard(parent)
    local m = CreateFrame("Button", nil, parent)
    UI.Fill(m, "bg0")
    m.edge = UI.Border(m, "line")
    m.head = UI.Text(m, 10, "dim")
    m.head:SetPoint("TOPLEFT", 10, -9)
    m.head:SetPoint("RIGHT", -8, 0)
    if m.head.SetWordWrap then m.head:SetWordWrap(false) end
    m.icon = UI.Icon(m, 28)
    m.icon:SetPoint("TOPLEFT", m.head, "BOTTOMLEFT", 0, -7)
    m.name = UI.Text(m, 13, "text")
    m.name:SetPoint("LEFT", m.icon, "RIGHT", 8, 0)
    m.name:SetPoint("RIGHT", -8, 0)
    if m.name.SetWordWrap then m.name:SetWordWrap(false) end
    m.gold = UI.Text(m, 12, "accent")
    m.gold:SetPoint("TOPLEFT", m.icon, "BOTTOMLEFT", 0, -7)
    m.gold:SetPoint("RIGHT", -8, 0)
    if m.gold.SetWordWrap then m.gold:SetWordWrap(false) end
    m.what = UI.Text(m, 11, "dim")
    m.what:SetPoint("TOPLEFT", m.gold, "BOTTOMLEFT", 0, -5)
    m.what:SetPoint("RIGHT", -8, 0)
    m.what:SetJustifyV("TOP")
    if m.what.SetWordWrap then m.what:SetWordWrap(true) end
    if m.what.SetMaxLines then m.what:SetMaxLines(3) end
    m.badge = UI.Badge(m, 64, 18)
    m.badge:SetPoint("BOTTOMLEFT", 10, 9)
    m:SetScript("OnClick", function(self)
        local x = self.move
        if x and x.click then return x.click() end
        if x and x.id and not UI.ItemClick(x.id) then FT.PeekItem(x.id) end
    end)
    m:SetScript("OnEnter", function(self)
        local x = self.move
        if not (x and x.id) then return end
        UI.TipItem(self, x.id)
        if x.tip then
            GameTooltip:AddLine(" ")
            UI.TipWords(x.tip, true)
        end
        GameTooltip:AddLine(L["Click: its card"], 0.58, 0.55, 0.5)
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function() GameTooltip:Hide() end)
    function m:Fill(x, first)
        self.move = x
        -- (Update 96, Jay: "they're just getting out of the game... I don't want to scare them off") what it takes and the
        -- worst it can do: "10 MIN", and on a buy "worst case -1s" (what it costs less what a vendor pays for it)
        local mins = T.Minutes(x)
        UI.FitBits(self.head, ((x.head or x.label or "") .. (mins and ("  ·  " .. mins) or "")):upper())
        if x.id then self.icon:SetItem(x.id) elseif x.icon then self.icon:SetIcon(x.icon) end
        self.icon:SetShown(x.id ~= nil or x.icon ~= nil)
        UI.FitBits(self.name, x.name or (x.id and FT.ItemText(x.id, 28)) or "")
        UI.FitBits(self.gold, (x.gold or "") .. ((x.worst and x.worst > 0) and FT.C("dim", "  ·  " .. string.format(L["worst case -%s"], FT.Money(math.floor(x.worst), "short"))) or ""))
        self.what:SetText(x.what or "")
        -- the tag: one of the verbs (a move's own kind, else the item's call: a mover "UP TODAY" says SELL or KEEP)
        local kind = x.kind
        if kind and not FT.Verdict(kind) and x.id then
            local call = FT.Call(x.id)
            kind = call and call.kind
        end
        self.badge:SetShown(kind ~= nil)
        if kind then self.badge:Set(kind, x.tag, x.strength, x.id) end
        if self.verdictEdge then self.verdictEdge:Hide() end -- (a card has its gold edge, not a row's)
        if self.SetBorderColor then self:SetBorderColor(first and "accent" or "line") end
    end
    return m
end

local function BuildMoves(parent)
    local c = UI.Panel(parent, "bg1", "line")
    c:EnableMouse(true)
    c.title = UI.Text(c, 13, "muted")
    c.title:SetPoint("TOPLEFT", 12, -10)
    c.title:SetText(L["Your next moves"])
    TitleIcon(c, ICONS.moves)
    -- (Update 87) more on The Desk: the whole money list for this character
    c.desk = CreateFrame("Button", nil, c)
    c.desk:SetHeight(16)
    c.desk:SetPoint("TOPRIGHT", -12, -10)
    c.desk.text = UI.Text(c.desk, 11, "accent", "RIGHT")
    c.desk.text:SetPoint("RIGHT", 0, 0)
    c.desk.text:SetText(L["More on The Desk"] .. " >")
    c.desk:SetWidth(math.ceil(c.desk.text:GetStringWidth() or 100) + 4)
    c.desk:SetScript("OnClick", function() FT.SelectTab("desk") end)
    c.desk:SetScript("OnEnter", function(self)
        self.text:SetAlpha(0.75)
        UI.TipText(self, L["The Desk"], L["Today's money list for the character you're on: farms, crafts, flips and what to level, with the steps."])
    end)
    c.desk:SetScript("OnLeave", function(self) self.text:SetAlpha(1); GameTooltip:Hide() end)
    -- (Update 96) a guided start: the step you're on, in the Desk link's place (the Desk waits for the later steps)
    c.step = CreateFrame("Button", nil, c)
    c.step:SetHeight(16)
    c.step:SetPoint("TOPRIGHT", -12, -10)
    c.step.text = UI.Text(c.step, 11, "accent", "RIGHT")
    c.step.text:SetPoint("RIGHT", 0, 0)
    c.step:SetScript("OnEnter", function(self) if FT.Ladder then FT.Ladder.Tip(self) end end)
    c.step:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c.step:Hide()
    function c:FillStep()
        local line = FT.Ladder and FT.Ladder.Line()
        self.step:SetShown(line ~= nil)
        if self.desk then self.desk:SetShown(line == nil) end
        if line then
            self.step.text:SetText(line)
            self.step:SetWidth(math.ceil(self.step.text:GetStringWidth() or 120) + 4)
        end
    end
    c.cards = {}
    for i = 1, 3 do c.cards[i] = MoveCard(c) end
    c.empty = UI.Text(c, 12, "dim", "CENTER")
    c.empty:SetPoint("CENTER", 0, -12)
    c.empty:SetText(L["Nothing right now: new prices come every hour."])
    UI.OnSize(c, function(self, w, h)
        local cw = math.floor((w - 20 - 16) / 3)
        for i, m in ipairs(self.cards) do
            m:ClearAllPoints()
            m:SetPoint("TOPLEFT", self, "TOPLEFT", 10 + (i - 1) * (cw + 8), -40)
            m:SetSize(cw, math.max(60, h - 50))
        end
    end)
    -- (the list it was, for whoever reads it: its items and a redraw)
    c.list = { items = {} }
    function c.list.SetItems(_, items)
        c.list.items = items or {}
        for i, m in ipairs(c.cards) do
            local x = c.list.items[i]
            if x then m:Fill(x, i == 1); m:Show() else m:Hide() end
        end
        c.empty:SetShown(#c.list.items == 0)
    end
    function c.list.Refresh() c.list:SetItems(c.list.items) end
    function c.list.SetEmptyText(_, t) c.empty:SetText(t or "") end
    return c
end

-- (v0.51) the undercut check: your listings someone listed under, from your auctions (kept away from the auction
-- house) and the newest prices - one row, the biggest gap first
local function Undercuts()
    local O = FT.Owned
    if not (O and O.List and O.Undercut) then return nil end
    local n, worst, gap = 0, nil, 0
    for _, a in ipairs((O.List()) or {}) do
        if a.itemID and not a.sold then
            local low = O.Undercut(a)
            if low then
                n = n + 1
                local g = (a.unit - low) * (a.qty or 1)
                if g > gap then worst, gap = a, a.unit - low end
            end
        end
    end
    if n == 0 then return nil end
    return { id = worst.itemID, kind = "SELL", label = L["UNDERCUT"], gold = "-" .. FT.Money(math.floor(gap), "short"), amount = 1e9,
        what = (n == 1 and string.format(L["%s: someone listed under yours"], FT.ItemText(worst.itemID, 24))
            or string.format(L["%d of your listings undercut: %s the most"], n, FT.ItemText(worst.itemID, 22))),
        tip = L["Your auctions against the newest prices. At the auction house, Wolf says which to repost."] }
end

-- (Update 74, the methods study) a cooldown of yours that's ready and pays: the closest thing to free gold
local function Cooldown()
    local list = FT.Craft and FT.Craft.ReadyCooldowns and FT.Craft.ReadyCooldowns() or {}
    local x = list[1]
    if not x then return nil end
    local r = x.recipe
    return { id = r.output, kind = "CRAFT", label = L["CRAFT IT"], gold = "+" .. FT.Money(math.floor(x.profit), "short"), amount = 1e8, from = "cooldown",
        what = string.format(L["%s's %s is ready: about +%s"], x.who, L[x.name] or x.name, FT.Money(math.floor(x.profit), "short")),
        tip = string.format(L["A cooldown craft: once every %s, so each one counts. What it makes sells for more than its materials at today's prices."],
            x.days >= 1.5 and string.format(L["%d days"], math.floor(x.days + 0.5)) or L["day"]) }
end
T.Cooldown = Cooldown

-- (Update 74) a Waylaid Crate in your bags (WoW Forever): what fills it, what that costs now, the Favor it brings
local function Crate()
    if not FT.CrateNamed then return nil end
    for id, h in pairs(FT.Port and FT.Port.Holdings and FT.Port.Holdings() or {}) do
        local c = FT.CrateNamed(FT.Name(id))
        if c then
            local have = FT.Port.Count(c[3]) or 0
            local price = FT.Price(c[3])
            local need = math.max(0, c[4] - have)
            local cost = price and need * price or nil
            return { id = c[3], kind = "FARM", label = L["FILL IT"], gold = string.format(L["%d Favor"], c[5]), amount = 5e7,
                what = need == 0 and string.format(L["Your Waylaid Crate (%s): you have the %d %s, hand it in for %d Merchant's Favor"], L[c[1]], c[4], FT.ItemText(c[3], 20), c[5])
                    or string.format(L["Your Waylaid Crate (%s): %d %s fills it%s, for %d Merchant's Favor"], L[c[1]], c[4], FT.ItemText(c[3], 20),
                        cost and string.format(L[", about %s to buy"], FT.Money(math.floor(cost), "short")) or "", c[5]),
                tip = L["Waylaid Crates drop in the world: fill one with its bundle and hand it in at your faction's supply depot for Merchant's Favor and reputation."] }
        end
    end
    return nil
end
T.Crate = Crate

-- (v0.51) what to post tonight: what you hold that sells best in the next few hours (its price by the hour)
local function PostTonight()
    local now = tonumber(date("%H")) or 0
    local best
    for _, r in ipairs(FT.Port and FT.Port.Rows and (FT.Port.Rows()) or {}) do
        if r.value and r.value >= 10000 and r.signal ~= "HOLD" then
            local w = FT.WhenSummary and FT.WhenSummary(r.id)
            local at = w and (w.timed and w.sellAt or w.busyAt)
            if at then
                local wait = (at - now) % 24
                if wait >= 1 and wait <= 6 and (not best or r.value > best.r.value) then best = { r = r, w = w, at = at } end
            end
        end
    end
    if not best then return nil end
    local w = best.w
    return { id = best.r.id, kind = "SELL", label = L["POST"], gold = FT.Money(math.floor(best.r.value), "gold"), amount = best.r.value,
        what = string.format(L["%s: post before %s, it sells best %s"], FT.ItemText(best.r.id, 22), date("%I%p", time() + ((best.at - now) % 24) * 3600):gsub("^0", ""):lower(),
            w.timed and w.sell or w.busy),
        tip = L["From its price by the hour: post a little before its best hours."] }
end

T.Undercuts, T.PostTonight = Undercuts, PostTonight

-- (Update 80) crates filling again (their empty crates up a quarter this week): the cheapest fill with the most room
local function CrateBuzz()
    local CR = FT.Crates
    if not (CR and CR.SignalOn()) then return nil end
    for _, r in ipairs(CR.Rows()) do
        if r.signal and r.gap and r.gap >= 0.3 and r.cheapest then
            return { id = r.cheapest.id, kind = "BUY", label = L["CRATES"], gold = r.gap >= 2 and string.format(L["%dx cheaper than the next fill"], math.floor(r.gap + 1.5)) or ("+" .. math.floor(r.gap * 100 + 0.5) .. "%"), amount = 4e7,
                what = string.format(L["Waylaid Crates are filling again. Cheapest fill for %s: %s."], L[r.name], FT.ItemText(r.cheapest.id, 24)),
                tip = L["Empty Waylaid Crates are up this week: players are filling them, and they buy each crate's cheapest bundle. Make gold > Crates has every crate."] }
        end
    end
    return nil
end
T.CrateBuzz = CrateBuzz

-- (Update 82) a recipe nobody could learn has been found: its materials just got a buyer (Intel, Extra\Logic13.lua)
local function RecipeFound()
    local I = FT.Intel
    if not (I and I.On("bets")) then return nil end
    for _, f in ipairs(I.NewlyFound()) do
        local r = f.r
        local mat, held = nil, 0
        for _, rg in ipairs(r.reagents or {}) do
            local n = FT.Port and FT.Port.Count(rg.itemID) or 0
            if rg.itemID and not (FT.VendorItem and FT.VendorItem(rg.itemID)) and (not mat or n > held) then mat, held = rg.itemID, n end
        end
        if mat then
            return { id = mat, kind = "BUY", label = L["RECIPE FOUND"], gold = "", amount = 5e7,
                what = string.format(held > 0 and L["%s can be made now: your %s just got a buyer"] or L["%s can be made now: %s just got a buyer"],
                    FT.ItemText(r.output, 22), FT.ItemText(mat, 20)),
                tip = f.how == "learned" and L["One of your characters learned it."] or f.how == "feed" and L["It turned up on the auction house (the price feed)."]
                    or L["It turned up in your auction house scan."] }
        end
    end
    return nil
end
T.RecipeFound = RecipeFound

-- (Update 96) about how long a move takes at the auction house or out in the world, said on its card: busy players weigh
-- gold against their evening. A move's own estimate (mins), else its kind's
local MINUTES = { SELL = 5, POST = 5, UNDERCUT = 3, RESELL = 5, BUY = 5, VENDOR = 5, DE = 10, CRAFT = 10, FARM = 60 }
function T.Minutes(x)
    if not x then return nil end
    local m = x.mins
    if not m then
        local label = x.label and tostring(x.label):upper() or ""
        m = (label == "UNDERCUT" and MINUTES.UNDERCUT) or (label == "POST" and MINUTES.POST) or MINUTES[x.kind or ""]
    end
    if not m then return nil end
    if m >= 60 then return L["an hour"] end
    return string.format(L["%d min"], m)
end

-- (Update 96, Jay: "your average WoW player... they're used to buying gold, not earning it") the first step, and the
-- safest: what's in your bags, sold where it pays. What the auction house pays clearly more for than a vendor (half
-- again, after its cut), at the pace it sells (two days of sales at most), and not something Wolf says to keep. No
-- risk: it's gold from what you already have
local function SellSmart()
    local inv = FT.charKey and FT.db and FT.db.inv and FT.db.inv[FT.charKey]
    local bags = inv and inv.bags
    if type(bags) ~= "table" then return nil end
    local cut = FT.Cut()
    local ah, vendor, rows = 0, 0, {}
    for id, n in pairs(bags) do
        if type(id) == "number" and type(n) == "number" and n > 0 and (not FT.Tradeable or FT.Tradeable(id)) then
            local s = FT.An.Stats(id)
            local p = s and (s.listAt or s.price)
            local rate = FT.Sales.Rate(id)
            local perDay = rate and rate.perDay or 0
            local v = FT.SellPriceKnown(id) or 0
            local call = FT.Call(id)
            local keep = call and FT.Verdict(call.kind) == "HOLD"
            if p and perDay >= 1 and not keep and p * (1 - cut) >= math.max(v * 1.5, v + 100) then
                local q = math.min(n, math.max(1, math.floor(perDay * 2 + 0.5)))
                local net = p * (1 - cut) * q
                ah, vendor = ah + net, vendor + v * q
                rows[#rows + 1] = { id = id, net = net }
            end
        end
    end
    if #rows == 0 or ah - vendor < 10000 then return nil end -- (under a gold more than a vendor: not worth the trip)
    table.sort(rows, function(a, b) return a.net > b.net end)
    local names = {}
    for i = 1, math.min(3, #rows) do names[#names + 1] = FT.ItemText(rows[i].id, 16) end
    return { id = rows[1].id, kind = "SELL", label = L["SELL SMART"], mins = 3 + 2 * math.min(#rows, 10), amount = 3e9,
        gold = string.format(L["%s at the auction house"], FT.Money(math.floor(ah), "gold")),
        what = string.format(L["A vendor pays %s. Post these first: %s"], FT.Money(math.floor(vendor), "gold"), table.concat(names, ", ")),
        tip = L["What's in your bags that the auction house pays clearly more for than a vendor, at the pace it sells. No risk: it's gold from what you already have. Click: what to sell and at what price."],
        click = function() FT.Show("sell") end, sellSmart = { ah = ah, vendor = vendor, n = #rows } }
end
T.SellSmart = SellSmart

local function MoveCards()
    local cards = FT.TopMoves(8)
    -- (Update 74, the UI study) at most three: your listings undercut and what to post tonight first, then the
    -- wolf's moves (your best asset is Holdings')
    local extras = {}
    -- (Update 96) what's in your bags, sold right: first on a guided start (the first step), else after your undercut listings
    local sell = SellSmart() or false
    local guided = FT.Ladder and FT.Ladder.On() and FT.Ladder.Step() <= 2
    for _, x in ipairs({ guided and sell or false, RecipeFound() or false, Cooldown() or false, Crate() or false, CrateBuzz() or false,
        Undercuts() or false, (not guided) and sell or false, PostTonight() or false }) do
        if x then extras[#extras + 1] = x end
    end
    for _, x in ipairs(extras) do
        for i = #cards, 1, -1 do if cards[i].id == x.id then table.remove(cards, i) end end
    end
    for i = #extras, 1, -1 do table.insert(cards, 1, extras[i]) end
    -- (Update 96) the drawdown guard: while what you own is far under its peak, no new buys among your moves
    if FT.Fund and FT.Fund.Paused and FT.Fund.Paused() then
        local BUYS = { BUY = true, RESELL = true, DE = true, VENDOR = true }
        for i = #cards, 1, -1 do if BUYS[cards[i].kind or ""] then table.remove(cards, i) end end
    end
    for i = #cards, 4, -1 do cards[i] = nil end
    return cards
end

-- (Update 85, Jay) Today on a leveling alt (Extra\UI6.lua: FT.CharGold): nil on your main, a bank alt or an alt at
-- the level cap - those keep the usual Today
function T.Alt()
    -- (89.5, Jay: "the main should just be the default... for everybody") with the book, one Today for all
    if FT.Book and FT.Book.Mode then return FT.Book.Mode() == "level" end
    local CG = FT.CharGold
    return CG and CG.Leveling and CG.Leveling() or false
end

-- On your way: a farm near you, what's worth gathering on your route, what to mail your main
function T.RoadCards()
    local CG = FT.CharGold
    local out = {}
    local f = CG.Farm()
    if f then
        local each = FT.Money(f.price, "short")
        out[#out + 1] = { head = L["Farm near you"], id = f.id, gold = f.what and (L[f.what] or f.what) or (L[f.zone] or f.zone),
            what = (f.here and L["Here, at your level"] or string.format(L["%s, at your level"], L[f.zone] or f.zone)) .. "  ·  " .. string.format(L["%s each"], each),
            tip = L["From mobs your level: what drops it and sells best, the zone you're in first."] }
    end
    local g = CG.Gather()
    if g then
        out[#out + 1] = { head = L["Gather on the route"], id = g.id,
            gold = string.format(L["%s each  ·  sells %s a day"], FT.Money(g.price, "short"), FT.Num(math.floor(g.perDay + 0.5))),
            what = g.here and L["It grows (or veins run) in this zone"] or string.format(L["In %s, at your level"], L[g.zone] or g.zone),
            tip = L["What your gathering skill picks in the zones of your level, by the gold it moves."] }
    end
    local trip = CG.Trip()
    local mail = {}
    for _, x in ipairs(trip) do if x.signal == "MAIL" then mail[#mail + 1] = x end end
    if #mail > 0 then
        local names = {}
        for i = 1, math.min(3, #mail) do names[#names + 1] = FT.Name(mail[i].id) or "?" end
        local _, main = CG.Main()
        out[#out + 1] = { head = L["At the mailbox"], icon = ICONS.mail,
            name = string.format(#mail == 1 and L["%d thing for %s"] or L["%d things for %s"], #mail, main and main.name or L["your main"]),
            gold = table.concat(names, ", ") .. (#mail > 3 and FT.C("dim", " +" .. (#mail - 3)) or ""),
            what = L["Your main crafts with them"] }
    end
    return out
end

function T.FillMoves()
    if not T.moves then return end
    if T.Alt() then
        T.moves.title:SetText(L["On your way"])
        T.moves:SetIcon(ICONS.road)
        T.moves.list:SetEmptyText(L["Nothing for the road yet: Wolf learns your professions when you open their windows."])
        T.moves.list:SetItems(T.RoadCards())
        return
    end
    T.moves.title:SetText(L["Your next moves"])
    T.moves:SetIcon(ICONS.moves)
    T.moves.list:SetEmptyText(L["Nothing right now: new prices come every hour."])
    T.moves.list:SetItems(MoveCards())
    if T.moves.FillStep then T.moves:FillStep() end
end

-- (v0.68) today's best move, once a day in chat (a while after login, when the prices are in): the first of Your
-- best moves, so it's there without opening Wolf
local function SayTodaysMove()
    if not FT.db or FT.db.moveSaid == FT.Day() then return end
    -- the first one to do (your best asset is a fact, not a move), worth a gold or more
    local ok, cards = pcall(MoveCards)
    local m
    for _, c in ipairs(ok and cards or {}) do
        if c.amount and c.amount >= 10000 then m = c break end
    end
    if not m then return end
    if FT.ChatAction then FT.ChatAction("today", function() FT.Show("today") end) end
    local what = (m.what or FT.ItemText(m.id) or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    local day = FT.Day()
    FT.Say(4, string.format(L["Today's best move: %s%s"], (m.label and (FT.C("accent", m.label) .. " ") or "") .. what,
        m.gold and m.gold ~= "" and (" (" .. m.gold .. ")") or "")
        .. "  " .. (FT.ChatLink and FT.ChatLink("today", L["See all"], "") or ""), function() FT.db.moveSaid = day end)
end
T.SayTodaysMove = SayTodaysMove
FT.LoginOffer(function() SayTodaysMove() end)

local function Signed(v)
    local m = FT.Money(math.abs(v), "gold")
    return v >= 0 and FT.C("up", "+" .. m) or FT.C("down", "-" .. m)
end

-- (Update 74) Your first flip: for someone who has never sold through Wolf - one small, safe flip on a fast seller,
-- four steps (the first already done), and gone for good after the first sale. Picked once, kept.
local FLIP_QTY = 5
local function EverSold()
    for _, e in ipairs(FT.Journal and FT.Journal.Events() or {}) do if e.k == "S" then return true end end
    return false
end
function T.FirstFlipPick()
    local best, bestV
    local cut = FT.Cut()
    for _, r in ipairs(FT.Market.Rows() or {}) do
        local p = r.price
        if p and p >= 2000 and p <= 50000 then
            local rate = FT.Sales.Rate(r.id)
            if rate and (rate.perDay or 0) >= 20 and not FT.VendorSkip(r.id, p) then
                local st = FT.An.Stats(r.id)
                local usual = st.avg or st.fair
                if usual and usual > 0 and p <= usual and not st.sinking and not st.pumped then
                    local post = math.floor(usual)
                    local gain = post * (1 - cut) - p
                    if gain > 0 then
                        local v = gain * math.min(rate.perDay, 200)
                        if not bestV or v > bestV then best, bestV = { id = r.id, buyAt = p, postAt = post, gain = gain }, v end
                    end
                end
            end
        end
    end
    return best
end
function T.FirstFlip()
    if not FT.db then return nil end
    local ff = FT.db.firstFlip
    if ff and ff.done then return nil end
    if not ff and EverSold() then FT.db.firstFlip = { done = true } return nil end
    if not ff or not ff.id then
        local pick = T.FirstFlipPick()
        if not pick then return nil end
        ff = { id = pick.id, qty = FLIP_QTY, buyAt = pick.buyAt, postAt = pick.postAt, t = time() }
        FT.db.firstFlip = ff
    end
    -- where it stands: bought, posted, sold
    local bought, sold, income = (FT.Port.Count(ff.id) or 0) > 0, false, 0
    for _, e in ipairs(FT.Journal and FT.Journal.Events() or {}) do
        if e.t >= ff.t and e.id == ff.id then
            if e.k == "B" then bought = true end
            if e.k == "S" then sold, income = true, income + (e.v or 0) end
        end
    end
    local mine = FT.Owned and FT.Owned.Mine and FT.Owned.Mine(ff.id)
    local posted = sold or (mine and (mine.qty or 0) > 0) or false
    if sold then ff.done, ff.income = true, income end
    return ff, bought or posted, posted, sold
end

local function BuildFirstFlip(parent)
    local c = UI.Panel(parent, "bg1", "line")
    c.title = UI.Text(c, 14, "accent")
    c.title:SetPoint("TOPLEFT", 14, -12)
    c.title:SetText(L["Your first flip"])
    c.sub = UI.Text(c, 11, "muted")
    c.sub:SetPoint("TOPLEFT", c.title, "BOTTOMLEFT", 0, -4)
    c.sub:SetPoint("RIGHT", -14, 0)
    c.sub:SetText(L["Buy a few of something cheap that sells fast, post them at its normal price, get the gold. Small and safe."])
    if c.sub.SetWordWrap then c.sub:SetWordWrap(true) end
    c.steps = {}
    for i = 1, 4 do
        local st = CreateFrame("Frame", nil, c)
        st:SetHeight(UI.RowH(24))
        st:SetPoint("TOPLEFT", 14, -60 - (i - 1) * UI.RowH(26))
        st:SetPoint("RIGHT", -14, 0)
        st.icon = UI.Icon(st, 16)
        st.icon:SetPoint("LEFT", 0, 0)
        st.text = UI.Text(st, 12, "text")
        st.text:SetPoint("LEFT", st.icon, "RIGHT", 8, 0)
        st.text:SetPoint("RIGHT", 0, 0)
        if st.text.SetWordWrap then st.text:SetWordWrap(false) end
        c.steps[i] = st
    end
    c.button = UI.Button(c, L["Shopping list"], 10, 24, "primary", function() if c.onButton then c.onButton() end end)
    c.button:FitText(24)
    c.button:SetPoint("BOTTOMLEFT", 14, 12)
    return c
end

function T.FillFirstFlip(ff, bought, posted, sold)
    local c = T.first
    if not (c and ff) then return end
    local name = FT.ItemText(ff.id, 30)
    local lines = {
        { true, L["Wolf is set up"] },
        { bought, string.format(L["Buy %d %s at %s or less"], ff.qty, name, FT.Money(ff.buyAt, "short")) },
        { posted, string.format(L["Post them at about %s each"], FT.Money(ff.postAt, "short")) },
        { sold, string.format(L["First sale: about %s back for the %d"], FT.Money(math.floor(ff.postAt * (1 - FT.Cut()) * ff.qty), "short"), ff.qty) },
    }
    local nextStep
    for i, x in ipairs(lines) do
        local st = c.steps[i]
        st.icon:SetIcon(x[1] and "Interface\\RaidFrame\\ReadyCheck-Ready" or "Interface\\RaidFrame\\ReadyCheck-Waiting")
        UI.FitBits(st.text, x[1] and FT.C("dim", x[2]) or x[2])
        if not x[1] and not nextStep then nextStep = i end
    end
    if nextStep == 2 then
        c.button:SetLabel(L["Shopping list"])
        c.onButton = function() FT.Shop.Click(c.button, L["Wolf: first flip"], { { id = ff.id, qty = ff.qty, max = ff.buyAt } }) end
        c.button:SetTip(L["Shopping list"], L["On the auction house tab's Buy list, stopping at the price above (and an Auctionator shopping list too when it's installed)."])
    else
        c.button:SetLabel(L["Its page"])
        c.onButton = function() FT.PeekItem(ff.id) end
        c.button:SetTip(L["Its page"], L["What it sells for, when it sells best, and how to post it."])
    end
    c.button:FitText(24)
end

---------------------------------------------------------------------------
-- (Update 109, the Trust update. Jay: "I really don't like the full list of stuff... keep it simple") Today in three
-- parts: your money (the strip at the top), what happened while you were away, and what I'd do tonight - only what's
-- worth your time, and some days that's nothing (no filler). The old middle (the book, the calendar, your first flip)
-- and In your bags stay built for whoever calls them, hidden.
---------------------------------------------------------------------------
local TONIGHT = 4          -- moves at most
local WORTH_IT = 100000    -- a market move that isn't yours (a flip, a farm, a craft...) only from 10g
local SURE_WORD = { sure = "Sure", likely = "Likely", guess = "Long shot" }

-- how sure Wolf is of its call on an item, in plain words (nil: no call)
function T.Sure(id)
    local ok, c = pcall(FT.Call, id)
    return ok and c and c.conf and L[SURE_WORD[c.conf] or "Likely"] or nil
end

-- what I'd do tonight: your own moves (the wolf's for you, a cooldown, a crate, what's in your bags, what to post
-- tonight), then the market's only where it pays 10g or more; under the drawdown guard no new buys
function T.Tonight()
    local okTop, cards, _, personal = pcall(FT.TopMoves, 8)
    if not okTop then cards, personal = {}, 0 end
    local out, seen = {}, {}
    local function Add(x)
        if x and not (x.id and seen[x.id]) and #out < TONIGHT then
            out[#out + 1] = x
            if x.id then seen[x.id] = true end
        end
    end
    -- (Update 114, Jay: "It says recipe found. I don't know what that even means") the recipe-found card is gone
    for _, x in ipairs({ SellSmart() or false, Cooldown() or false, Crate() or false,
        CrateBuzz() or false, PostTonight() or false }) do
        if x then Add(x) end
    end
    for i, x in ipairs(cards or {}) do
        if i <= (personal or 0) or (x.amount or 0) >= WORTH_IT then Add(x) end
    end
    if FT.Fund and FT.Fund.Paused and FT.Fund.Paused() then
        local BUYS = { BUY = true, RESELL = true, DE = true, VENDOR = true }
        for i = #out, 1, -1 do if BUYS[out[i].kind or ""] then table.remove(out, i) end end
    end
    for _, x in ipairs(out) do
        if x.sure == nil and x.id then x.sure = T.Sure(x.id) or false end
    end
    return out
end

-- while you were away: what sold (the mail), the gold waiting in your mailboxes, your listings someone undercut.
-- Each { head, body, color, tip, click }; empty: nothing happened
function T.AwayCells()
    local cells = {}
    local rows, sold = T.Away()
    local n, first = 0, nil
    for _, r in ipairs(rows) do
        if r.sort and r.sort > 0 then n = n + 1; first = first or r end
    end
    if n > 0 then
        cells[#cells + 1] = {
            head = n == 1 and string.format(L["Sold %s"], (first.qty and first.qty > 1 and (FT.Num(first.qty) .. " ") or "") .. FT.ItemText(first.id, 22))
                or string.format(L["Sold %d things"], n),
            body = FT.C("up", "+" .. FT.Money(math.floor(sold), "gold")), rows = rows,
            click = function() FT.ShowSub("you", "portfolio") end,
        }
    end
    local mail, who = 0, {}
    if FT.Port and FT.Port.MailGold and FT.db and FT.db.chars then
        for guid, c in pairs(FT.db.chars) do
            if FT.SameSide(c.side) then
                local g = FT.Port.MailGold(guid)
                if g > 0 then mail = mail + g; who[#who + 1] = c.name or "?" end
            end
        end
    end
    if mail >= 10000 then
        table.sort(who)
        -- (Update 109) its hover: each character's gold, and mail about to run out
        local tip
        local M = FT.FlipMail
        if M and M.Characters then
            local lines = {}
            for _, x in ipairs(M.Characters()) do
                if x.gold > 0 then lines[#lines + 1] = x.name .. ": " .. FT.Money(math.floor(x.gold), "gold") end
            end
            for _, x in ipairs(M.Expiring()) do lines[#lines + 1] = FT.C("orange", string.format(L["%s: mail runs out %s"], x.name, M.DaysText(x.days))) end
            tip = table.concat(lines, "\n")
        end
        cells[#cells + 1] = { head = string.format(L["%s waiting at the mailbox"], FT.Money(math.floor(mail), "gold")),
            body = FT.C("dim", (#who <= 2 and string.format(L["on %s"], table.concat(who, L[" and "])) or string.format(L["on %d characters"], #who))), tip = tip }
    end
    local u = Undercuts()
    if u then
        cells[#cells + 1] = { head = u.what, body = FT.C("orange", L["repost it at the auction house"]), id = u.id, tip = u.tip }
    end
    return cells
end



-- (Update 112, Jay's pick "A2" of the Today mock-ups: "tiles and cards were my favorite iteration... A looks the
-- cleanest, borrow some elements of C") Today as tiles and cards. Top: your money (the strip, two columns wide), what
-- happened while you were away, your auctions. Middle: tonight's moves as cards, each with what it takes and a
-- button-word, and the days coming up. Bottom: what's in your bags and your raid night. Every tile is a click into
-- the page that has the rest.
local function Tile(parent, title, icon)
    local t = CreateFrame("Button", nil, parent)
    t.bg = UI.Fill(t, "bg1")
    t.edge = UI.Border(t, "line")
    t.ticon = t:CreateTexture(nil, "ARTWORK")
    t.ticon:SetSize(14, 14)
    t.ticon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t.ticon:SetPoint("TOPLEFT", 12, -10)
    if icon then t.ticon:SetTexture(icon) end
    t.title = UI.Text(t, 12, "muted")
    t.title:SetPoint("LEFT", t.ticon, "RIGHT", 6, 0)
    t.title:SetPoint("RIGHT", -10, 0)
    if t.title.SetWordWrap then t.title:SetWordWrap(false) end
    t.title:SetText(title)
    t.big = UI.Text(t, 20, "text")
    t.big:SetPoint("TOPLEFT", t.ticon, "BOTTOMLEFT", 0, -7)
    t.sub = UI.Text(t, 11, "muted")
    t.sub:SetPoint("LEFT", t.big, "RIGHT", 8, 0)
    t.sub:SetPoint("RIGHT", -10, 0)
    if t.sub.SetWordWrap then t.sub:SetWordWrap(false) end
    t.rows = {}
    t.go = UI.Text(t, 11, "accent")
    t.go:SetPoint("BOTTOMLEFT", 12, 9)
    t.go:SetPoint("RIGHT", -10, 0)
    if t.go.SetWordWrap then t.go:SetWordWrap(false) end
    t:SetScript("OnEnter", function(self)
        UI.SetTexColor(self.bg, "bg2", 1)
        if self.tip then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(self.title:GetText() or "", 1, 0.82, 0)
            UI.TipWords(self.tip, true)
            GameTooltip:Show()
        end
    end)
    t:SetScript("OnLeave", function(self) UI.SetTexColor(self.bg, "bg1", 1); GameTooltip:Hide() end)
    t:SetScript("OnClick", function(self) if self.click then self.click() end end)
    return t
end

-- a tile's item row: icon, name, a word on the right
local function TileRow(t, i)
    local r = t.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, t)
    r:SetHeight(UI.RowH(22))
    r:SetPoint("TOPLEFT", t.big, "BOTTOMLEFT", 0, -8 - (i - 1) * (UI.RowH(22) + 3))
    r:SetPoint("RIGHT", t, "RIGHT", -10, 0)
    r.icon = UI.Icon(r, 18)
    r.icon:SetPoint("LEFT", 0, 0)
    r.right = UI.Text(r, 12, "up", "RIGHT")
    r.right:SetPoint("RIGHT", 0, 0)
    r.name = UI.Text(r, 12, "text")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.right, "LEFT", -8, 0)
    if r.name.SetWordWrap then r.name:SetWordWrap(false) end
    -- (Update 115) an item row: its tooltip on hover, its card on a click
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self) if self.id then UI.TipItem(self, self.id) end end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnMouseUp", function(self) if self.id and not UI.ItemClick(self.id) then FT.PeekItem(self.id) end end)
    t.rows[i] = r
    return r
end
local function FillRows(t, rows, max)
    for i = 1, math.max(max, #t.rows) do
        local x = rows[i]
        if x and i <= max then
            local r = TileRow(t, i)
            r.id = x.id
            if x.id then r.icon:SetItem(x.id) end
            r.icon:SetShown(x.id ~= nil)
            UI.FitBits(r.name, x.name or (x.id and FT.ItemText(x.id, 28)) or "")
            UI.FitBits(r.right, x.right or "")
            r:Show()
        elseif t.rows[i] then
            t.rows[i]:Hide()
        end
    end
end

-- one of tonight's moves, as a card: its tag and what it takes, the item and the price, why, the gold and a word
-- that says what a click does
local function NightCard(parent)
    local m = CreateFrame("Button", nil, parent)
    m.bg = UI.Fill(m, "bg1")
    m.edge = UI.Border(m, "line")
    m.badge = UI.Badge(m, 70, 18)
    m.badge:SetPoint("TOPLEFT", 12, -10)
    m.meta = UI.Text(m, 11, "dim", "RIGHT")
    m.meta:SetPoint("TOPRIGHT", -10, -12)
    m.meta:SetPoint("LEFT", m.badge, "RIGHT", 6, 0)
    m.icon = UI.Icon(m, 32)
    m.icon:SetPoint("TOPLEFT", m.badge, "BOTTOMLEFT", 0, -9)
    m.name = UI.Text(m, 13, "text")
    m.name:SetPoint("TOPLEFT", m.icon, "TOPRIGHT", 9, 0)
    m.name:SetPoint("RIGHT", -10, 0)
    if m.name.SetWordWrap then m.name:SetWordWrap(false) end
    m.price = UI.Text(m, 12, "accent")
    m.price:SetPoint("TOPLEFT", m.name, "BOTTOMLEFT", 0, -4)
    m.price:SetPoint("RIGHT", -10, 0)
    if m.price.SetWordWrap then m.price:SetWordWrap(false) end
    m.why = UI.Text(m, 11, "muted")
    m.why:SetPoint("TOPLEFT", m.icon, "BOTTOMLEFT", 0, -8)
    m.why:SetPoint("RIGHT", -10, 0)
    m.why:SetJustifyV("TOP")
    if m.why.SetWordWrap then m.why:SetWordWrap(true) end
    if m.why.SetMaxLines then m.why:SetMaxLines(2) end
    m.gold = UI.Text(m, 17, "up")
    m.gold:SetPoint("BOTTOMLEFT", 12, 10)
    m.go = UI.Text(m, 12, "accent", "RIGHT")
    m.go:SetPoint("BOTTOMRIGHT", -10, 12)
    m:SetScript("OnEnter", function(self)
        UI.SetTexColor(self.bg, "bg2", 1)
        local x = self.move
        if not x then return end
        if FT.Trust and FT.Trust.CallTip and not x.case then return FT.Trust.CallTip(self, x) end
        if x.id then UI.TipItem(self, x.id) else GameTooltip:SetOwner(self, "ANCHOR_RIGHT") end
        if x.case then
            GameTooltip:AddLine(" ")
            for _, line in ipairs({ { "Why it pays", x.case.why }, { "Get in", x.case.getIn }, { "Get out", x.case.getOut }, { "If it goes wrong", x.case.ifWrong } }) do
                UI.TipWords(FT.C("accent", L[line[1]]) .. "  " .. line[2], true)
            end
        elseif x.tip then
            GameTooltip:AddLine(" ")
            UI.TipWords(x.tip, true)
        end
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", function(self) UI.SetTexColor(self.bg, "bg1", 1); GameTooltip:Hide() end)
    m:SetScript("OnClick", function(self)
        local x = self.move
        if not x then return end
        if FT.Trust and FT.Trust.Took then FT.Trust.Took(x) end
        if x.click then return x.click() end
        if x.id and not UI.ItemClick(x.id) then
            if FT.Trust and FT.Trust.ShowCall and not x.case then FT.Trust.ShowCall(x) else FT.PeekItem(x.id) end
        end
    end)
    function m:Fill(x)
        self.move = x
        local kind = x.kind
        if kind and not FT.Verdict(kind) and x.id then
            local call = FT.Call(x.id)
            kind = call and call.kind
        end
        self.badge:SetShown(kind ~= nil)
        if kind then self.badge:Set(kind, x.tag or x.label, x.strength, x.id) end
        local bits = {}
        local mins = T.Minutes(x)
        if mins then bits[#bits + 1] = mins end
        if x.sure then bits[#bits + 1] = x.sure end
        UI.FitBits(self.meta, table.concat(bits, "  ·  "))
        if x.id then self.icon:SetItem(x.id) elseif x.icon then self.icon:SetIcon(x.icon) end
        self.icon:SetShown(x.id ~= nil or x.icon ~= nil)
        UI.FitBits(self.name, x.name or (x.id and FT.ItemText(x.id, 30)) or "")
        -- (Update 125, the finish check) the same words twice, stacked: once
        local nameText = x.name or (x.id and FT.ItemText(x.id, 30)) or ""
        UI.FitBits(self.price, (x.price and x.price ~= nameText and x.price ~= x.name) and x.price or "")
        local why = (x.case and x.case.why) or x.what or x.tip or ""
        self.why:SetText((why:gsub("%s*Click:.*$", "")))
        UI.FitBits(self.gold, x.gold or "")
        self.go:SetText(x.go and (x.go .. " >") or "")
    end
    return m
end

-- the cases (crafting the spread, selling raid stock at the right time) as tonight's moves: the lab's winners first
-- the character you're on, by name
-- (Update 126, Jay: "If the number one thing someone's eyes gravitate to is their holdings on the today page, but
-- nothing else, and they don't interact with anything else, I feel like we've kind of failed") Today, the front door:
-- your money in one small line, your best move right now (one card, the biggest thing on the page), four doors into
-- the rest of Wolf - each with one live number - and one line for while you were away. The tiles from before stay
-- built under it (hidden) for what still reads them.
local DOORS = {
    { "market", "Market", "Interface\\Icons\\INV_Misc_Coin_02" },
    { "invest", "Invest", "Interface\\Icons\\INV_Misc_Bag_10" },
    { "make", "Make", "Interface\\Icons\\Trade_Herbalism" },
    { "you", "Holdings", "Interface\\Icons\\INV_Misc_Book_09" },
}
function T.BuildFront(p)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", PAD, -PAD)
    f:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    T.front = f
    -- your money: one small line
    f.money = UI.Text(f, 12, "muted")
    f.money:SetPoint("TOPLEFT", 2, 0)
    f.money:SetPoint("RIGHT", -2, 0)
    if f.money.SetWordWrap then f.money:SetWordWrap(false) end
    -- the one move
    f.heroHead = UI.Text(f, 11, "accent")
    f.heroHead:SetPoint("TOPLEFT", 2, -26)
    f.heroHead:SetText(L["YOUR BEST MOVE RIGHT NOW"])
    f.hero = NightCard(f)
    f.hero:SetPoint("TOPLEFT", 0, -42)
    f.hero:SetPoint("RIGHT", 0, 0)
    f.hero:SetHeight(UI.RowH(150))
    f.hero.name:SetFont(UI.FONT, UI.Size(17), "")
    f.hero.gold:SetFont(UI.FONT, UI.Size(22), "")
    f.quiet = UI.Panel(f, "bg1", "line")
    f.quiet:SetAllPoints(f.hero)
    f.quiet.head = UI.Text(f.quiet, 15, "text")
    f.quiet.head:SetPoint("TOPLEFT", 18, -20)
    f.quiet.head:SetPoint("RIGHT", -18, 0)
    f.quiet.head:SetText(L["Nothing needs you right now. Your money's fine."])
    f.quiet.body = UI.Text(f.quiet, 12, "muted")
    f.quiet.body:SetPoint("TOPLEFT", f.quiet.head, "BOTTOMLEFT", 0, -8)
    f.quiet.body:SetPoint("RIGHT", -18, 0)
    -- the four doors
    f.doors = {}
    for i, d in ipairs(DOORS) do
        local t = Tile(f, L[d[2]], d[3])
        t.key = d[1]
        t.big:SetFont(UI.FONT, UI.Size(19), "")
        t.line = UI.Wrap(UI.Text(t, 12, "muted"))
        t.line:SetPoint("TOPLEFT", t.big, "BOTTOMLEFT", 0, -6)
        t.line:SetPoint("RIGHT", -12, 0)
        f.doors[i] = t
    end
    -- while you were away: one line
    f.away = CreateFrame("Button", nil, f)
    f.away.bg = UI.Fill(f.away, "bg1")
    f.away.edge = UI.Border(f.away, "line")
    f.away:SetPoint("BOTTOMLEFT", 0, 0)
    f.away:SetPoint("RIGHT", 0, 0)
    f.away:SetHeight(UI.RowH(30))
    f.away.text = UI.Text(f.away, 12, "muted")
    f.away.text:SetPoint("LEFT", 14, 0)
    f.away.text:SetPoint("RIGHT", -14, 0)
    if f.away.text.SetWordWrap then f.away.text:SetWordWrap(false) end
    f.away:SetScript("OnClick", function() FT.ShowSub("you", "portfolio") end)
    -- the doors fill the room between the move and the away line
    local function Lay()
        local w = f:GetWidth() or 0
        local n = #f.doors
        local cw = math.floor((w - (n - 1) * GAP) / n)
        for i, t in ipairs(f.doors) do
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", f.hero, "BOTTOMLEFT", (i - 1) * (cw + GAP), -GAP)
            if f.away:IsShown() then t:SetPoint("BOTTOM", f.away, "TOP", 0, GAP) else t:SetPoint("BOTTOM", f, "BOTTOM", 0, 0) end
            t:SetWidth(cw)
        end
    end
    f.Lay = Lay
    UI.OnSize(f, Lay)
    Lay()
end

-- the doors' live numbers: { big, line, go, click }
function T.DoorFacts(key)
    if key == "market" then
        local M = FT.Market
        local up = M and M.Movers and M.Movers(1, "ch7", true) or {}
        local x = up[1]
        local mt = FT.MarketIndex and FT.MarketIndex.Text and FT.MarketIndex.Text()
        -- (the finish check) one item's week and the whole market's numbers side by side read as one contradiction:
        -- the door says the riser, and only that
        if x then
            return { big = string.format("%s %+d%%", FT.ItemText(x.id, 18), math.floor(x.ch7 * 100 + 0.5)),
                line = L["The biggest riser this week, of things that sell."], go = L["See what moved"],
                click = function() FT.SelectTab("market") end }
        end
        return { big = L["Prices"], line = mt or L["Every item's price, and whether to buy."], go = L["Open the market"],
            click = function() FT.SelectTab("market") end }
    elseif key == "invest" then
        local I = FT.Invest
        local picks = I and I.Picks()
        local click = function() FT.ShowSub("invest", "picks") end
        if not picks then return { big = L["Working it out"], line = L["What's worth buying for your spare gold."], go = L["Open the list"], click = click } end
        if FT.Spendable() < I.MIN_SPARE then
            return { big = L["Keep your gold"], line = L["Under 100g free: Wolf keeps it for repairs, training and the next level."], go = L["Open Invest"], click = click }
        end
        local first = picks[1]
        return { big = #picks == 0 and L["Nothing now"] or string.format(L["%d worth investing in"], I.Count()),
            line = first and string.format(L["Safest right now: %s, under its usual and %s sell a day."], FT.ItemText(first.id, 24), FT.Num(math.floor(first.perDay + 0.5)))
                or L["Nothing's under its usual price and selling well right now."],
            go = L["Open the list"], click = click }
    elseif key == "make" then
        local G = FT.Gather
        local kind = G and G.MyKind and G.MyKind()
        local rows = G and G.List and G.List(kind) or {}
        local top = rows[1]
        local pays = 0
        for _, c in ipairs(FT.Craft and FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts() or {}) do
            if c.known and (c.profit or 0) > 0 then pays = pays + 1 end
        end
        local recipes = pays > 0 and string.format(L["%d of your recipes pay today."], pays) or ""
        if top and top.ok then
            local b = G.BestUse(top.r, top.e)
            return { big = string.format(L["%s an hour"], FT.Money(math.floor(b.perHour), "short")),
                line = string.format(L["Your best route: %s."], top.r.zone) .. (recipes ~= "" and ("  " .. recipes) or ""),
                go = L["Plan a run"], click = function() FT.ShowSub("make", "gather") end }
        end
        -- no gathering skill yet: the best route anyway, and the skill it takes (a number, not a label)
        if top and not top.ok and G.TopSkill and G.Eval then
            local skill = G.TopSkill(top.r)
            local e = G.Eval(top.r, skill)
            if e and (e.perHour or 0) > 0 then
                return { big = string.format(L["%s an hour"], FT.Money(math.floor(e.perHour), "short")),
                    line = string.format(L["%s, once you have %s %d."], top.r.zone, L[top.r.kind == "ore" and "Mining" or "Herbalism"], skill)
                        .. (recipes ~= "" and ("  " .. recipes) or ""),
                    go = L["Open Make"], click = function() FT.ShowSub("make", "gather") end }
            end
        end
        return { big = pays > 0 and string.format(L["%d recipes pay"], pays) or L["Farm and craft"],
            line = pays > 0 and L["What you can make that sells for more than it costs today."] or L["Routes for your skill, recipes that pay, leveling a profession."],
            go = pays > 0 and L["See them"] or L["Open Make"],
            click = function() FT.ShowSub("make", pays > 0 and "craft" or "gather") end }
    else
        local I = FT.Invest
        local yours = I and I.Yours() or {}
        local h = I and I.Health(yours)
        local first = yours[1]
        return { big = h and (h.watch > 0 and (h.watch == 1 and L["1 thing to watch"] or string.format(L["%d things to watch"], h.watch)) or h.word) or L["Holdings"],
            line = first and first.title or L["Nothing you hold needs you right now."],
            go = L["See your stuff"], click = function() FT.ShowSub("you", "portfolio") end }
    end
end

function T.FillFront(moves)
    local f = T.front
    if not f then return end
    -- your money: gold, items, and today's change
    local P = FT.Port
    local gold = P and P.Gold and P.Gold() or 0
    -- ("P and P.Rows and P.Rows()" keeps only the first return: the rows, never the worth - items always read 0)
    local items = 0
    if P and P.Rows then local _, w = P.Rows(); items = w or 0 end
    local moneyText = string.format(L["Your money: %s in gold, %s in items"], FT.Money(gold, "gold"), FT.Money(math.floor(items or 0), "gold"))
    UI.FitBits(f.money, moneyText)
    -- the one move
    local x = moves and moves[1]
    T.frontMove = x
    f.hero:SetShown(x ~= nil)
    f.quiet:SetShown(x == nil)
    if x then f.hero:Fill(x)
    else
        local e = FT.Ahead and FT.Ahead.Events(7)
        e = e and e[1]
        f.quiet.body:SetText(e and string.format(L["Next on my radar: %s, %s."], e.name or e.short or "?", date("%A", e.t))
            or L["Go play: the moment something's worth doing, it's here."])
    end
    -- the doors
    for _, t in ipairs(f.doors) do
        local ok, d = pcall(T.DoorFacts, t.key)
        if ok and d then
            UI.FitBits(t.big, d.big or "")
            t.line:SetText(d.line or "")
            t.go:SetText(d.go and (d.go .. " >") or "")
            t.click = d.click
        end
    end
    -- while you were away
    local bits = {}
    local away = T.away
    if away and away.has then bits[#bits + 1] = (away.big:GetText() or "") .. " " .. (away.sub:GetText() or "") end
    local auc = T.auctions
    if auc and auc.has then bits[#bits + 1] = (auc.big:GetText() or "") .. " " .. (auc.sub:GetText() or "") end
    f.away:SetShown(#bits > 0)
    UI.FitBits(f.away.text, #bits > 0 and (FT.C("dim", L["While you were away:"] .. " ") .. table.concat(bits, FT.C("dim", "  ·  "))) or "")
    -- the doors reach down to the away line, or the bottom when there's none
    f.Lay()
end

function T.MyName()
    local c = FT.db and FT.db.chars and FT.charKey and FT.db.chars[FT.charKey]
    return c and c.name or (UnitName and UnitName("player")) or nil
end


function T.BuildSimple(p, own)
    local rowsH = { UI.RowH(124), UI.RowH(178) }
    -- top: your money, two columns wide (the strip, as it was), then two tiles
    local row1 = CreateFrame("Frame", nil, p)
    row1:SetPoint("TOPLEFT", PAD, -PAD)
    row1:SetPoint("RIGHT", -PAD, 0)
    row1:SetHeight(rowsH[1])
    own:ClearAllPoints()
    own:SetPoint("TOPLEFT", row1, "TOPLEFT", 0, 0)
    own:SetPoint("BOTTOMLEFT", row1, "BOTTOMLEFT", 0, 0)
    -- the strip's own calendar and its coming-up line: the Coming up tile has them now
    T.tile:Hide()
    T.comingBtn:Hide()
    T.tile:SetWidth(1)
    T.update:ClearAllPoints()
    T.update:SetPoint("TOPLEFT", T.worth, "TOPRIGHT", 18, -1)
    T.since:ClearAllPoints()
    T.since:SetPoint("TOPLEFT", T.worth, "BOTTOMLEFT", 0, -6)
    T.since:SetPoint("RIGHT", own, "RIGHT", -16, 0)
    T.marketBtn:ClearAllPoints()
    T.marketBtn:SetHeight(16)
    T.marketBtn:SetPoint("BOTTOMLEFT", 16, 9)
    T.marketBtn:SetPoint("RIGHT", own, "RIGHT", -16, 0)
    T.charLine:ClearAllPoints()
    T.charLine:SetPoint("TOPRIGHT", own, "TOPRIGHT", -16, -12)
    T.charLine:SetPoint("LEFT", T.label, "RIGHT", 16, 0)

    local away = Tile(row1, L["While you were away"], ICONS.mail)
    away.click = function() FT.ShowSub("you", "portfolio") end
    T.away = away
    local auc = Tile(row1, L["Your auctions"], ICONS.moves)
    T.auctions = auc

    -- middle: tonight's moves as cards, and the days coming up
    local tonight = CreateFrame("Frame", nil, p)
    tonight:SetPoint("TOPLEFT", row1, "BOTTOMLEFT", 0, -GAP)
    tonight:SetPoint("RIGHT", -PAD, 0)
    tonight:SetHeight(rowsH[2])
    tonight.cards = {}
    for i = 1, 3 do tonight.cards[i] = NightCard(tonight) end
    tonight.rows = tonight.cards -- (the old name)
    -- a quiet night: said plainly in the cards' place
    local quiet = UI.Panel(tonight, "bg1", "line")
    quiet.head = UI.Text(quiet, 14, "text")
    quiet.head:SetPoint("TOPLEFT", 16, -18)
    quiet.head:SetPoint("RIGHT", -16, 0)
    quiet.head:SetText(L["Nothing worth your time right now. Your money's fine."])
    quiet.body = UI.Text(quiet, 12, "muted")
    quiet.body:SetPoint("TOPLEFT", quiet.head, "BOTTOMLEFT", 0, -8)
    quiet.body:SetPoint("RIGHT", -16, 0)
    quiet.body:SetText(L["Prices are steady and nothing you own needs selling. Go play: I'll put it here the moment something's worth doing."])
    quiet.next = UI.Text(quiet, 12, "muted")
    quiet.next:SetPoint("TOPLEFT", quiet.body, "BOTTOMLEFT", 0, -10)
    quiet.next:SetPoint("RIGHT", -16, 0)
    tonight.quiet = quiet
    T.tonight = tonight
    T.row1 = row1
    -- an alt's better move: one line under the cards
    tonight.alt = UI.Text(tonight, 11, "muted")
    tonight.alt:SetPoint("BOTTOMLEFT", 2, 0)
    tonight.alt:SetPoint("RIGHT", -2, 0)
    if tonight.alt.SetWordWrap then tonight.alt:SetWordWrap(false) end

    -- bottom: your bags and your raid night
    local row3 = CreateFrame("Frame", nil, p)
    T.row3 = row3
    row3:SetPoint("TOPLEFT", tonight, "BOTTOMLEFT", 0, -GAP)
    row3:SetPoint("BOTTOMRIGHT", -PAD, PAD + 16)
    local bags = Tile(row3, L["Sell from your bags"], ICONS.bags)
    bags.click = function() FT.ShowSub("you", "portfolio") end
    T.bagsTile = bags
    local raid = Tile(row3, L["Raid night"], "Interface\\Icons\\INV_Misc_Head_Dragon_01")
    raid.click = function() FT.ShowSub("invest", "raidpicks") end
    T.raidTile = raid
    -- (Update 113, Jay: "stuff like this can shake up the market... have this information out for users in the Today
    -- tab") the week's news that moves prices: Wolf's Intel (Wowhead, Blizzard, MaxDPS), what it touches and how
    -- those items have moved since
    local news = Tile(row3, L["News that moves prices"], "Interface\\Icons\\INV_Letter_15")
    news.note = UI.Text(news, 11, "text")
    news.note:SetPoint("TOPLEFT", news.big, "BOTTOMLEFT", 0, -6)
    news.note:SetPoint("RIGHT", -10, 0)
    news.note:SetJustifyV("TOP")
    if news.note.SetWordWrap then news.note:SetWordWrap(true) end
    if news.note.SetMaxLines then news.note:SetMaxLines(4) end
    news.moves = UI.Text(news, 11, "muted")
    news.moves:SetPoint("TOPLEFT", news.note, "BOTTOMLEFT", 0, -6)
    news.moves:SetPoint("RIGHT", -10, 0)
    news.moves:SetJustifyV("TOP")
    if news.moves.SetWordWrap then news.moves:SetWordWrap(true) end
    if news.moves.SetMaxLines then news.moves:SetMaxLines(2) end
    T.newsTile = news
    tonight.floor = UI.Text(p, 11, "dim")
    tonight.floor:SetPoint("BOTTOMLEFT", PAD + 2, PAD - 2)
    tonight.floor:SetPoint("RIGHT", -PAD, 0)

    -- (Update 114, Jay: "if there's nothing there, it doesn't have to show you that") the top row: your money, then
    -- what sold and your auctions only when there's something, and Coming up in the rest
    function T.LayoutTop(hasAway, hasAuc)
        T.topHas = { away = hasAway and true or false, auc = hasAuc and true or false }
        local w = row1:GetWidth()
        if not w or w <= 0 then return end
        local cw = math.floor((w - 3 * GAP) / 4)
        -- one of them at most (what sold first, else your auctions), in the last column; (Update 125, Jay) no Coming
        -- up here any more (Make gold's Events has it): your money takes the rest
        local show = (hasAway and away) or (hasAuc and auc) or nil
        own:SetWidth(show and (w - cw - GAP) or w)
        for _, t in ipairs({ away, auc }) do
            t:ClearAllPoints()
            if t == show then
                t:SetPoint("TOPLEFT", row1, "TOPLEFT", w - cw, 0)
                t:SetSize(cw, rowsH[1])
                t:Show()
            else
                t:Hide()
            end
        end

    end
    UI.OnSize(row1, function()
        local h = T.topHas or {}
        T.LayoutTop(h.away, h.auc)
    end)
    UI.OnSize(tonight, function(self, w)
        local cw = math.floor((w - 2 * GAP) / 3)
        local ch = rowsH[2] - 18
        for i, c in ipairs(self.cards) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", self, "TOPLEFT", (i - 1) * (cw + GAP), 0)
            c:SetSize(i == 3 and (w - 2 * (cw + GAP)) or cw, ch)
        end
        quiet:ClearAllPoints()
        quiet:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
        quiet:SetSize(w, ch)
    end)
    -- (Update 114) the news, two thirds; your bags, a third. Raid night lives on its own tab (Jay: "not everyone raids
    -- at the same time")
    raid:Hide()
    UI.OnSize(row3, function(self, w, h)
        local third = math.floor((w - 2 * GAP) / 3)
        news:ClearAllPoints()
        news:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
        news:SetSize(third * 2 + GAP, h)
        bags:ClearAllPoints()
        bags:SetPoint("TOPLEFT", self, "TOPLEFT", (third + GAP) * 2, 0)
        bags:SetSize(w - (third + GAP) * 2, h)
        -- (Update 125) the market's rows follow the tile's height
        if T.FillNews and T.newsH ~= h then T.newsH = h; pcall(T.FillNews) end
    end)

    -- the track record, top right of the money tile (when there's one to show)
    T.record = CreateFrame("Button", nil, own)
    T.record:SetPoint("TOPRIGHT", -14, -12)
    T.record:SetSize(UI.RowH(190), UI.RowH(62))
    UI.Fill(T.record, "bg0")
    UI.Border(T.record, "line")
    T.record.top = UI.Text(T.record, 11, "muted", "RIGHT")
    T.record.top:SetPoint("TOPRIGHT", -10, -8)
    T.record.top:SetText(L["My calls last week"])
    T.record.mid = UI.Text(T.record, 13, "text", "RIGHT")
    T.record.mid:SetPoint("TOPRIGHT", T.record.top, "BOTTOMRIGHT", 0, -4)
    T.record.low = UI.Text(T.record, 11, "accent", "RIGHT")
    T.record.low:SetPoint("TOPRIGHT", T.record.mid, "BOTTOMRIGHT", 0, -4)
    T.record.low:SetText(L["See every one"] .. " >")
    T.record:SetScript("OnClick", function() if FT.Trust and FT.Trust.ShowRecord then FT.Trust.ShowRecord() end end)
    T.record:SetScript("OnEnter", function(self) self:SetAlpha(0.85) end)
    T.record:SetScript("OnLeave", function(self) self:SetAlpha(1) end)
    T.record:Hide()
    T.BuildFront(p)

end

-- what each tile says
local FillAway, FillAuctions
function FillAway()
    local t = T.away
    local rows, sold = T.Away()
    local mail = 0
    if FT.Port and FT.Port.MailGold and FT.db and FT.db.chars then
        for guid, c in pairs(FT.db.chars) do
            if FT.SameSide(c.side) then mail = mail + FT.Port.MailGold(guid) end
        end
    end
    local items = {}
    for _, r in ipairs(rows) do
        if r.sort and r.sort > 0 and #items < 2 then
            items[#items + 1] = { id = r.id, name = (r.qty and r.qty > 1 and (FT.ItemText(r.id, 22) .. " x" .. FT.Num(r.qty)) or FT.ItemText(r.id, 26)), right = r.value }
        end
    end
    if mail >= 10000 then
        t.big:SetText(FT.Money(math.floor(mail), "gold"))
        t.sub:SetText(L["at the mailbox"])
    elseif sold and sold > 0 then
        t.big:SetText(FT.C("up", "+" .. FT.Money(math.floor(sold), "gold")))
        t.sub:SetText(L["sold"])
    else
        t.big:SetText(FT.C("dim", L["Quiet"]))
        t.sub:SetText(L["nothing sold since you last played"])
    end
    -- (Update 125, the finish check) as many rows as fit above the link at its foot
    local room = math.floor(((t:GetHeight() or 0) - 84) / (UI.RowH(22) + 3))
    FillRows(t, items, math.max(1, math.min(2, room)))
    t.go:SetText(#items > 0 and (L["All of it in Holdings"] .. " >") or "")
    t.has = mail >= 10000 or (sold and sold > 0) or false
    local cells = T.AwayCells()
    local tips = {}
    for _, c in ipairs(cells) do tips[#tips + 1] = (c.head or "") .. (c.body and ("  " .. c.body) or "") end
    t.tip = #tips > 0 and table.concat(tips, "\n") or nil
    return t.has
end

function FillAuctions()
    local t = T.auctions
    local list = FT.Owned and FT.Owned.List and FT.Owned.List() or {}
    local n, worth = 0, 0
    for _, a in ipairs(list) do
        n = n + 1
        local q = a.qty or a.quantity or 1
        local each = a.price or a.buyout or (a.id and FT.Price(a.id)) or 0
        worth = worth + each * (a.price and 1 or q)
    end
    t.has = n > 0
    t.big:SetText(n > 0 and string.format(L["%d up"], n) or FT.C("dim", L["None up"]))
    t.sub:SetText(worth > 0 and string.format(L["worth %s"], FT.Money(math.floor(worth), "gold")) or "")
    local u = Undercuts()
    if u then
        FillRows(t, { { id = u.id, right = FT.C("orange", L["undercut"]) } }, 1)
        t.go:SetText(L["Repost it at the auction house"] .. " >")
        t.tip = u.tip
        t.click = function() if u.id then FT.PeekItem(u.id) end end
    else
        FillRows(t, {}, 1)
        t.go:SetText(n > 0 and FT.C("dim", L["Yours are still the cheapest."]) or FT.C("dim", L["Post from your bags at the auction house."]))
        t.tip = nil
        t.click = function() FT.ShowSub("you", "portfolio") end
    end
    return t.has
end

-- a time of day, plainly: "3 pm", "11:30 am"
local function Clock(t)
    local h, m = tonumber(date("%H", t)), tonumber(date("%M", t))
    local ap = h >= 12 and L["pm"] or L["am"]
    h = h % 12; if h == 0 then h = 12 end
    return m == 0 and string.format("%d %s", h, ap) or string.format("%d:%02d %s", h, m, ap)
end
T.Clock = Clock


-- (Update 113) the news: this week's Intel that moves prices (rule changes, what's coming, discoveries, recipes
-- found), newest first; what it touches, and how each has moved since the day it came out
local NEWS_KINDS = { rule = true, coming = true, discovery = true, recipe = true }
function T.NewsRows(days)
    local I = FT.Intel
    if not (I and I.On("intel")) then return {} end
    local today, out = FT.Day(), {}
    for _, e in ipairs(I.Entries()) do
        local seen = I.DayOf(e.seen)
        if NEWS_KINDS[e.kind or ""] and not e.shift and seen and seen >= today - (days or 7) and (e.kind ~= "recipe" or e.status == "found") then
            out[#out + 1] = { e = e, seen = seen, w = (tonumber(e.strength) or 1) * I.Trust(e.src) }
        end
    end
    table.sort(out, function(a, b) if a.seen ~= b.seen then return a.seen > b.seen end return a.w > b.w end)
    return out
end
-- how an item has moved since a day: the day's close against today's price (nil: no price that day)

-- a story's headline: its own short title (the news run writes one), else the start of its text, cut at a word
function T.Headline(e)
    local h = type(e.title) == "string" and e.title or nil
    if not h then
        local text = type(e.text) == "string" and e.text or ""
        local colon = text:find(":", 1, true)
        if colon and colon <= 32 then text = text:sub(colon + 1) end
        text = text:gsub("^%s+", "")
        h = text:match("^(.-)[%.;%(]") or text
    end
    if #h > 60 then h = h:sub(1, 58):gsub("%s+%S*$", "") .. "..." end
    return h
end


-- (Update 125, Jay: "the news in Today can be presented a little better in terms of what items have gone up and
-- what items have gone down. And if you click on it... it doesn't expand into anything") the week's market: what went
-- up and what went down (the market's own movers, liquid items that really sell), each a click from its card; this
-- week's newest story on one line over them, a click opens it whole
local function MoverRow(t, side, i)
    t.movers = t.movers or { up = {}, down = {} }
    local r = t.movers[side][i]
    if r then return r end
    r = CreateFrame("Button", nil, t)
    r:SetHeight(UI.RowH(20))
    r.icon = UI.Icon(r, 16)
    r.icon:SetPoint("LEFT", 0, 0)
    r.pct = UI.Text(r, 12, side, "RIGHT")
    r.pct:SetPoint("RIGHT", 0, 0)
    r.name = UI.Text(r, 12, "text")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.pct, "LEFT", -6, 0)
    if r.name.SetWordWrap then r.name:SetWordWrap(false) end
    r:SetScript("OnEnter", function(self)
        if not self.id then return end
        UI.TipItem(self, self.id)
        if self.story then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["In this week's news:"] .. " " .. T.Headline(self.story), 1, 0.82, 0, true)
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnClick", function(self) if self.id and not UI.ItemClick(self.id) then FT.PeekItem(self.id) end end)
    t.movers[side][i] = r
    return r
end

local function FillNews()
    local t = T.newsTile
    local rows = T.NewsRows(7)
    local I = FT.Intel
    t.title:SetText(L["This week's market"])
    t.moves:SetText("")
    t.note:Hide()
    t.sub:SetText("")
    FillRows(t, {}, 3)
    for _, r in ipairs(t.stories or {}) do r:Hide() end
    -- the items this week's stories touch: a mover among them says so on hover
    local storyOf = {}
    for _, x in ipairs(rows) do for _, id in ipairs(x.e.items or {}) do storyOf[id] = storyOf[id] or x.e end end
    -- the newest story, one line; a click opens it
    local top = rows[1] and rows[1].e
    if top then
        local src = I.Source(top.src)
        local ago = FT.Day() - rows[1].seen
        local when = ago == 0 and L["today"] or ago == 1 and L["yesterday"] or string.format(L["%d days ago"], ago)
        t.big:SetFont(UI.FONT, UI.Size(13), "")
        UI.FitBits(t.big, T.Headline(top) .. FT.C("dim", "  ·  " .. ((src and src.name) or "") .. ", " .. when))
        t.tip = (top.text or "") .. (#rows > 1 and ("\n\n" .. string.format(L["%d more this week"], #rows - 1)) or "")
        t.click = function() FT.ShowLink(T.Headline(top), top.text or "", top.url or "") end
    else
        t.big:SetFont(UI.FONT, UI.Size(13), "")
        t.big:SetText(FT.C("dim", L["No news this week that moves prices."]))
        t.tip, t.click = nil, nil
    end
    -- went up, went down: two columns
    local M = FT.Market
    -- as many rows as the tile has room for (2 to 4), clear of the line at its foot
    local room = math.floor(((t:GetHeight() or 0) - 92) / (UI.RowH(20) + 2))
    local n = math.max(2, math.min(4, room))
    local cols = { { "up", L["Went up this week"], M and M.Movers(n, "ch7", true) or {} },
        { "down", L["Went down this week"], M and M.Movers(n, "ch7", false) or {} } }
    t.colHead = t.colHead or {}
    local any = false
    for c, col in ipairs(cols) do
        local side, label, list = col[1], col[2], col[3]
        local h = t.colHead[c]
        if not h then
            h = UI.Text(t, 11, "muted")
            if h.SetWordWrap then h:SetWordWrap(false) end
            t.colHead[c] = h
        end
        h:ClearAllPoints()
        if c == 1 then
            h:SetPoint("TOPLEFT", t.big, "BOTTOMLEFT", 0, -10)
            h:SetPoint("RIGHT", t, "CENTER", -8, 0)
        else
            h:SetPoint("TOPLEFT", t, "TOP", 8, 0)
            h:SetPoint("TOP", t.colHead[1], "TOP", 0, 0)
            h:SetPoint("RIGHT", t, "RIGHT", -12, 0)
        end
        h:SetText(label)
        for i = 1, 4 do
            local x = i <= n and list[i]
            local r = MoverRow(t, side, i)
            if x then
                any = true
                r.id, r.story = x.id, storyOf[x.id]
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", h, "BOTTOMLEFT", 0, -4 - (i - 1) * (UI.RowH(20) + 2))
                r:SetPoint("RIGHT", h, "RIGHT", 0, 0)
                r.icon:SetItem(x.id)
                UI.FitBits(r.name, FT.ItemText(x.id, 30) .. (r.story and FT.C("accent", " *") or ""))
                r.pct:SetText(string.format("%+d%%", math.floor((x.ch7 or 0) * 100 + ((x.ch7 or 0) < 0 and -0.5 or 0.5))))
                r:Show()
            else
                r:Hide()
            end
        end
    end
    for _, h in ipairs(t.colHead) do h:SetShown(any) end
    t.go:SetText(any and (FT.C("dim", L["Click an item for its card"]) .. (next(storyOf) and FT.C("dim", L["  ·  * in this week's news"]) or "")) or "")
end
T.FillNews = FillNews

local function FillBags()
    local t = T.bagsTile
    local bags, total = T.BagRows()
    -- (Update 114, Jay: "In your bags just literally shows 2 gold") what to sell and what it fetches, not a gold figure
    -- that reads like the gold you carry
    t.big:SetText(#bags > 0 and string.format(#bags == 1 and L["%d item"] or L["%d items"], #bags) or FT.C("dim", L["Nothing to sell"]))
    -- (Update 125) after the auction house's cut, the same figure as Today's sell card
    t.sub:SetText(#bags > 0 and string.format(L["about %s after the cut"], FT.Money(math.floor(total * (1 - FT.Cut())), "short")) or "")
    local items = {}
    for i = 1, math.min(3, #bags) do
        local b = bags[i]
        local verb = FT.Verdict(b.label or b.signal)
        items[#items + 1] = { id = b.id, name = FT.ItemText(b.id, 22) .. " x" .. FT.Num(b.qty),
            right = verb == "CRAFT" and FT.C("purple", L["craft it"]) or FT.C("up", FT.Money(math.floor(b.value or 0), "short")) }
    end
    FillRows(t, items, 4)
    t.go:SetText(#bags > 0 and (L["Sell smart: what to post first"] .. " >") or "")
    t.click = function() FT.ShowSub("you", "portfolio"); if FT.Tabs.portfolio and FT.Tabs.portfolio.SetView then FT.Tabs.portfolio.SetView("sell") end end
end


-- (Update 117, Jay: "Everything should be connected") Today's cards are the brain's best moves: the same scored list
-- as Make gold's Best right now (FT.Best), this character's, the top three - one brain, so the two pages agree
local CARD = { READY = { "CRAFT", "READY", "Make it" }, CRAFT = { "CRAFT", "CRAFT IT", "Make it" }, SELL = { "SELL", "SELL", "Sell it" },
    FLIP = { "BUY", "FLIP IT", "Show me" }, HOLD = { "BUY", "HOLD", "Show me" }, BUY = { "BUY", "BUY", "Show me" }, FARM = { "FARM", "FARM", "Show me" },
    KEEP = { "HOLD", "KEEP IT", "Show me" } }
function T.BestMoves(n)
    local out = {}
    for _, x in ipairs(FT.Best and FT.Best.Rows() or {}) do
        if #out >= n then break end
        if not x.pointer then
            local c = CARD[x.kind] or CARD.BUY
            local item = x.id and FT.ItemText(x.id, 30) or nil
            out[#out + 1] = { id = x.id, kind = c[1], label = L[c[2]], best = x, case = x.case, amount = x.score,
                name = (x.kind == "READY" or not item) and x.title or item,
                price = (x.kind == "READY" or not item) and nil or x.title,
                what = (x.reasons and x.reasons[1]) and table.concat(x.reasons, ". ") or x.why,
                gold = "+" .. FT.Money(math.floor(x.shown or x.gold or 0), "short"), go = L[c[3]], mins = x.mins,
                sure = L[x.sure or "maybe"],
                click = x.click or (x.case and x.case.recipe and FT.Make and FT.Make.Open and function() FT.Make.Open(x.case.recipe) end) or nil }
        end
    end
    -- an alt's better craft: the line under the cards
    T.altMove = nil
    local me = T.MyName()
    for _, c in ipairs(FT.Cases and FT.Cases.Crafts() or {}) do
        if me and c.recipe and c.recipe.knownBy and not c.recipe.knownBy[me] then T.altMove = c break end
    end
    return out
end

function T.FillSimple()
    local away = FillAway()
    local auc = FillAuctions()
    T.LayoutTop(away, auc)
    local moves = T.BestMoves(3)
    local seen = {}
    for _, x in ipairs(moves) do if x.id then seen[x.id] = true end end
    -- room left: Wolf's other moves (a crate to fill, a listing to post)
    for _, x in ipairs(T.Tonight()) do
        if #moves >= 3 then break end
        -- (the cooldown cards are made above, every one of them)
        if x.from ~= "cooldown" and not (x.id and seen[x.id]) then
            moves[#moves + 1] = x
            if x.id then seen[x.id] = true end
        end
    end
    T.tonightMoves = moves
    -- (Update 126) the front door over the tiles from before
    if T.front then
        for _, fr in ipairs({ T.own, T.row1, T.tonight, T.row3 }) do if fr then fr:Hide() end end
    end
    -- an alt's better craft: one line, not a card
    local a = T.altMove
    T.tonight.alt:SetText(a and string.format(L["On %s: make %d %s (+%s)  ·  switch to them to see their moves"], a.who or "?", a.make,
        FT.ItemText(a.id, 22), FT.Money(math.floor(a.gold), "short")) or "")
    for i, c in ipairs(T.tonight.cards) do
        local x = moves[i]
        if x then c:Fill(x); c:Show() else c:Hide() end
    end
    local quiet = #moves == 0
    T.tonight.quiet:SetShown(quiet)
    if quiet then
        local e = FT.Ahead and FT.Ahead.Events(7)
        e = e and e[1]
        T.tonight.quiet.next:SetText(e and string.format(L["Next on my radar: %s, %s."], e.name or e.short or "?", date("%A", e.t)) or "")
    end
    if FT.Trust and FT.Trust.Shown then
        for _, x in ipairs(moves) do if not x.case then FT.Trust.Shown(x) end end
    end
    FillBags()
    FillNews()
    local floorLine = FT.Trust and FT.Trust.FloorLine and FT.Trust.FloorLine()
    -- (Update 125, the finish check) no second "prices updated" line: the header says how fresh they are
    T.tonight.floor:SetText(floorLine or "")
    T.FillFront(moves)
    -- (Update 125, Jay: "My calls last week... is completely pointless") not on Today any more
    T.record:Hide()
    if T.marketLine then
        local mt = FT.MarketIndex and FT.MarketIndex.Text()
        T.marketBtn:SetShown(mt ~= nil)
        if mt then UI.FitBits(T.marketLine, FT.C("accent", L["The market"]) .. ":  " .. mt) end
    end
end

function T.Build(p)
    -- (Update 74, the UI study) your gold first: what you own, how it moved today and this week, a line of it over
    -- time - the reason people open Today. Under it, at most three next moves (or your first flip), and the reward
    -- (what sold). The calendar is one line here and opens on a click.
    local own = UI.Panel(p, "bg1", "line")
    own:SetPoint("TOPLEFT", PAD, -PAD)
    own:SetPoint("TOPRIGHT", -PAD, -PAD)
    own:SetHeight(UI.RowH(94)) -- (86.1: 78, and the market line under your gold)
    own:EnableMouse(true)
    -- (Update 85, the art pass) the zone you're in, from the game's own map, faint behind the strip
    T.artFrame = CreateFrame("Frame", nil, own)
    T.artFrame:SetPoint("TOPLEFT", 1, -1)
    T.artFrame:SetPoint("BOTTOMRIGHT", -1, 1)
    T.artFrame:SetFrameLevel(own:GetFrameLevel())
    T.artFrame.tiles = {}
    T.own = own
    local purse = own:CreateTexture(nil, "ARTWORK")
    purse:SetSize(14, 14)
    purse:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    purse:SetTexture(ICONS.purse)
    purse:SetPoint("TOPLEFT", 16, -11)
    T.purse = purse
    local label = UI.Text(own, 12, "muted")
    label:SetPoint("LEFT", purse, "RIGHT", 7, 0)
    label:SetText(L["Your gold and items"])
    T.label = label
    -- (Update 80) the character you're on, when it isn't your main: what it made today and this session
    T.charLine = UI.Text(own, 11, "muted", "RIGHT")
    T.charLine:SetPoint("TOPRIGHT", own, "TOPRIGHT", -(12 + 3 * 50 + 2 * 4 + 16), -12)
    T.charLine:SetPoint("LEFT", label, "RIGHT", 16, 0)
    T.charBtn = CreateFrame("Frame", nil, own)
    T.charBtn:SetAllPoints(T.charLine)
    T.charBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["What this character made"], 1, 1, 1)
        GameTooltip:AddLine(L["Loot, quests, the vendor and sales, less what it spent. Gold mailed between your own characters isn't counted."], 0.75, 0.78, 0.82, true)
        GameTooltip:AddLine(L["Main, alt or bank alt: Settings > Basics > This character."], 0.6, 0.64, 0.7, true)
        GameTooltip:Show()
    end)
    T.charBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    T.worth = UI.Text(own, 26, "text")
    T.worth:SetPoint("TOPLEFT", purse, "BOTTOMLEFT", 0, -6)
    T.update = UI.Text(own, 13, "up")
    T.update:SetPoint("TOPLEFT", T.worth, "TOPRIGHT", 18, -1)
    T.since = UI.Text(own, 11, "muted")
    T.since:SetPoint("TOPLEFT", T.update, "BOTTOMLEFT", 0, -4)
    -- (Update 75) the 14-day line went (two days of data drew one meaningless diagonal); in its place the calendar's
    -- next day, a tear-off page: the month, the day, what's on. A click opens the calendar.
    -- (Jay's pick "2") the next three days, each a small page: the weekday, the date, what's on
    T.tile = CreateFrame("Button", nil, own)
    T.tile:SetPoint("TOPRIGHT", -12, -8)
    T.tile:SetPoint("BOTTOMRIGHT", -12, 8)
    T.tile:SetWidth(3 * 50 + 2 * 4)
    T.tile.days = {}
    for i = 1, 3 do
        local d = CreateFrame("Frame", nil, T.tile)
        d:SetPoint("TOP", 0, 0)
        d:SetPoint("BOTTOM", 0, 0)
        d:SetWidth(50)
        d:SetPoint("LEFT", (i - 1) * 54, 0)
        d.edge = UI.Border(d, i == 1 and "accent" or "line")
        d.wday = UI.Text(d, 10, "dim", "CENTER")
        d.wday:SetPoint("TOP", 0, -5)
        d.num = UI.Text(d, 16, "text", "CENTER")
        d.num:SetPoint("TOP", d.wday, "BOTTOM", 0, -2)
        d.what = UI.Text(d, 10, "muted", "CENTER")
        d.what:SetPoint("TOP", d.num, "BOTTOM", 0, -2)
        d.what:SetPoint("LEFT", 3, 0)
        d.what:SetPoint("RIGHT", -3, 0)
        if d.what.SetWordWrap then d.what:SetWordWrap(false) end
        d:EnableMouse(false)
        T.tile.days[i] = d
    end
    T.tile:SetScript("OnClick", function(_, button)
        if button == "RightButton" and FT.Goal then FT.Goal.Menu() return end
        T.ToggleCalendar()
    end)
    -- (Update 85) a leveling alt: its next gold goal, in the tile's place
    T.goal = CreateFrame("Frame", nil, own)
    T.goal:SetPoint("TOPRIGHT", -16, -14)
    T.goal:SetPoint("BOTTOMRIGHT", -16, 12)
    T.goal:SetWidth(UI.RowH(340))
    T.goal.name = UI.Text(T.goal, 13, "text")
    T.goal.name:SetPoint("TOPLEFT", 0, 0)
    T.goal.have = UI.Text(T.goal, 13, "accent", "RIGHT")
    T.goal.have:SetPoint("TOPRIGHT", 0, 0)
    T.goal.bar = CreateFrame("Frame", nil, T.goal)
    T.goal.bar:SetHeight(8)
    T.goal.bar:SetPoint("TOPLEFT", T.goal.name, "BOTTOMLEFT", 0, -7)
    T.goal.bar:SetPoint("RIGHT", 0, 0)
    UI.Fill(T.goal.bar, "bg0")
    UI.Border(T.goal.bar, "line")
    T.goal.fill = UI.Tex(T.goal.bar, "ARTWORK", "accent", 0.75)
    T.goal.fill:SetPoint("TOPLEFT", 1, -1)
    T.goal.fill:SetPoint("BOTTOMLEFT", 1, 1)
    T.goal.sub = UI.Text(T.goal, 11, "dim")
    T.goal.sub:SetPoint("TOPLEFT", T.goal.bar, "BOTTOMLEFT", 0, -7)
    T.goal.sub:SetPoint("RIGHT", 0, 0)
    T.goal:Hide()
    T.goal:EnableMouse(true)
    T.goal:SetScript("OnMouseUp", function() if not T.Alt() and FT.Goal then FT.Goal.Menu() end end)
    T.goal:SetScript("OnEnter", function(self)
        if T.Alt() or not FT.Goal then return end
        local g = FT.Goal.Now()
        if not g then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine(g.name, 1, 0.82, 0)
        UI.TipWords(L["Your gold on every character, in their mailboxes and on its way between them."], true)
        if g.pace then GameTooltip:AddLine(string.format(L["This week: %s a day"], FT.Money(math.floor(g.pace), "gold")), 0.7, 0.72, 0.75) end
        GameTooltip:AddLine(L["Click: another goal, or the calendar back"], 0.6, 0.64, 0.7)
        GameTooltip:Show()
    end)
    T.goal:SetScript("OnLeave", function() GameTooltip:Hide() end)
    T.tile:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    T.tile:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:AddLine(L["Coming up"], 1, 0.82, 0)
        for i, e in ipairs(FT.Ahead and FT.Ahead.Events(14) or {}) do
            if i > 5 then break end
            GameTooltip:AddDoubleLine(e.name or e.short or "?", date("%a %b %d", e.t), 0.85, 0.87, 0.9, 0.6, 0.64, 0.7)
        end
        GameTooltip:AddLine(L["Click: the calendar, and what each day pulls on"], 0.6, 0.64, 0.7)
        if FT.Goal then GameTooltip:AddLine(L["Right-click: set a gold goal (it shows here)"], 0.6, 0.64, 0.7) end
        GameTooltip:Show()
    end)
    T.tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
    T.spark = UI.Sparkline(own, 220, 34) -- (kept hidden for old callers)
    T.spark:SetPoint("TOPRIGHT", T.tile, "TOPLEFT", -16, -4)
    T.spark:Hide()
    T.update:SetPoint("RIGHT", T.tile, "LEFT", -16, 0)
    T.since:SetPoint("RIGHT", T.tile, "LEFT", -16, 0)
    -- (kept for the tests and the hover: where the day's change came from)
    T.split = UI.SplitBar(own, 220, 6)
    T.split:SetPoint("TOPRIGHT", T.spark, "BOTTOMRIGHT", 0, -6)
    T.split:Hide()
    T.splitText = UI.Text(own, 10, "dim", "RIGHT")
    T.splitText:SetPoint("TOPRIGHT", T.spark, "BOTTOMRIGHT", 0, -4)
    T.splitText:Hide()
    -- coming up, one line; a click opens the calendar where the moves are (and back)
    T.comingBtn = CreateFrame("Button", nil, own)
    T.comingBtn:SetHeight(18)
    T.comingBtn:SetPoint("BOTTOMRIGHT", T.tile, "BOTTOMLEFT", -16, 0)
    T.comingBtn.text = UI.Text(T.comingBtn, 11, "muted", "RIGHT")
    T.comingBtn.text:SetPoint("RIGHT", 0, 0)
    T.comingBtn:SetScript("OnClick", function() T.ToggleCalendar() end)
    T.comingBtn:SetScript("OnEnter", function(self) self.text:SetAlpha(0.7) end)
    T.comingBtn:SetScript("OnLeave", function(self) self.text:SetAlpha(1) end)
    -- (Update 86.1, Jay) the market in one line, under your gold: how the busiest goods moved, and what it means
    T.marketBtn = CreateFrame("Button", nil, own)
    T.marketBtn:SetHeight(16)
    T.marketBtn:SetPoint("BOTTOMLEFT", 16, 8)
    T.marketBtn:SetPoint("RIGHT", T.comingBtn, "LEFT", -16, 0)
    T.marketLine = UI.Text(T.marketBtn, 11, "muted")
    T.marketLine:SetPoint("LEFT", 0, 0)
    T.marketLine:SetPoint("RIGHT", 0, 0)
    if T.marketLine.SetWordWrap then T.marketLine:SetWordWrap(false) end
    T.marketBtn:SetScript("OnEnter", function(self) if FT.MarketIndex then FT.MarketIndex.Tip(self) end end)
    T.marketBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    T.marketBtn:SetScript("OnClick", function() FT.SelectTab("market") end)
    own:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Your gold and items"], 1, 1, 1)
        GameTooltip:AddLine(L["Bags, banks, mail and the auction house of your characters on this server, at the latest prices, plus their gold."], 0.75, 0.78, 0.82, true)
        local prices, you = T.Split()
        if prices and (prices ~= 0 or you ~= 0) then
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine(L["The prices did"], Signed(prices), 0.6, 0.64, 0.7)
            GameTooltip:AddDoubleLine(you >= 0 and L["You picked up"] or L["You spent"], Signed(you), 0.6, 0.64, 0.7)
        end
        local movers = T.YourMovers()
        if #movers > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["What moved most"], 1, 0.82, 0)
            for i = 1, math.min(5, #movers) do
                local m = movers[i]
                GameTooltip:AddDoubleLine(FT.ItemText(m.id, 28), Signed(m.gold), 0.85, 0.87, 0.9, 1, 1, 1)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click: all of it (Holdings)."], 0.58, 0.55, 0.5)
        GameTooltip:Show()
    end)
    own:SetScript("OnLeave", function() GameTooltip:Hide() end)
    own:SetScript("OnMouseUp", function() FT.ShowSub("you", "portfolio") end)

    -- the middle: your next moves (or your first flip, or the calendar) on the left, what sold on the right
    local top = CreateFrame("Frame", nil, p)
    top:SetPoint("TOPLEFT", own, "BOTTOMLEFT", 0, -GAP)
    top:SetPoint("RIGHT", -PAD, 0)
    top:SetHeight(UI.RowH(236))
    T.coming = BuildComing(top)
    T.moves = BuildMoves(top)
    T.first = BuildFirstFlip(top)
    T.up = Box(top, L["While you were away"], ICONS.mail)
    T.awayTotal = UI.Text(T.up, 13, "text", "RIGHT")
    T.awayTotal:SetPoint("TOPRIGHT", -12, -10)
    T.up.list = ItemList(T.up, false, true)
    T.up.list:SetEmptyText(L["Nothing sold or came back since you last played. Sales show once you open your mail."])
    T.cards = { T.moves }
    -- (Update 89, Jay: the Desk and Today merged) the book for the character you're on (Extra/Logic20.lua, drawn by
    -- Extra/UI13.lua) is the middle: Your next moves, the whole height under your gold; In your bags went into it
    if FT.Book and FT.Tabs.desk and FT.Tabs.desk.BuildBook then
        T.book = FT.Tabs.desk.BuildBook(top)
    end
    UI.OnSize(top, function(self, w, h)
        local cw = math.floor((w - GAP * 2) / 3)
        for _, f in ipairs({ T.coming, T.moves, T.first, T.book or false }) do
          if f then
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
            f:SetSize(cw * 2 + GAP, h)
          end
        end
        T.up:ClearAllPoints()
        T.up:SetPoint("TOPLEFT", self, "TOPLEFT", (cw + GAP) * 2, 0)
        T.up:SetSize(cw, h)
    end)

    -- under it: what you carry
    local bottom = CreateFrame("Frame", nil, p)
    bottom:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -GAP)
    bottom:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    T.bags = Box(bottom, L["In your bags"], ICONS.bags)
    T.bagsTotal = UI.Text(T.bags, 13, "text", "RIGHT")
    T.bagsTotal:SetPoint("TOPRIGHT", -12, -10)
    T.bags.list = ItemList(T.bags, true, true)
    T.bags.list:SetEmptyText(L["Nothing to do with what's in your bags: keep it."])
    T.bags:SetAllPoints(bottom)
    if T.book then
        top:ClearAllPoints()
        top:SetPoint("TOPLEFT", own, "BOTTOMLEFT", 0, -GAP)
        top:SetPoint("BOTTOMRIGHT", -PAD, PAD)
        bottom:Hide()
        T.moves:Hide()
    end
    T.bottom = bottom
    -- (Update 109) the simple Today: the old middle and bottom stay built (hidden) for whoever calls them
    T.top = top
    T.BuildSimple(p, own)
    top:Hide()
    bottom:Hide()
    T.simple = true
    built = true
end

-- (Update 74) the calendar opens where the moves are; the line says how to get back
function T.ToggleCalendar(open)
    if open == nil then open = not T.calOpen end
    T.calOpen = open and true or false
    T.Middle()
    if T.calOpen then T.FillComing() end
end

-- the middle's left: the calendar (when opened), else your first flip (until your first sale), else your moves
function T.Middle()
    if not built then return end
    local ff, a, b, c = T.FirstFlip()
    local which = T.calOpen and "cal" or (ff and not ff.done and "first") or "moves"
    -- (Update 85) a leveling alt: On your way, always
    if T.Alt() then which = "moves" end
    -- (Update 89) the book: always, but for the calendar (your first flip is one of its lines' kind now)
    if T.book then which = T.calOpen and "cal" or "book" end
    T.coming:SetShown(which == "cal")
    T.first:SetShown(which == "first")
    T.moves:SetShown(which == "moves")
    if T.book then T.book:SetShown(which == "book") end
    if which == "first" then T.FillFirstFlip(ff, a, b, c) end
    T.middle = which
    -- (Update 75) the tile: today and the next two days, what's on each (a day's own start first, else what runs
    -- through it); with the calendar open, the line back to your moves
    local events = FT.Ahead and FT.Ahead.Events(4) or {}
    local t0 = date("*t")
    local midnight = time({ year = t0.year, month = t0.month, day = t0.day, hour = 0 })
    for i, d in ipairs(T.tile.days) do
        local ds = midnight + (i - 1) * 86400
        local de = ds + 86400
        local pick
        for _, e in ipairs(events) do
            if e.t >= ds and e.t < de then pick = e break end
        end
        if not pick then
            for _, e in ipairs(events) do if e.t < de and (e.ends or e.t) > ds then pick = e break end end
        end
        d.wday:SetText(i == 1 and L["Today"] or date("%a", ds + 3600))
        d.num:SetText(date("%d", ds + 3600))
        UI.FitBits(d.what, pick and ((pick.short or pick.name or ""):gsub(" week$", "")) or FT.C("dim", "—"))
    end
    T.comingBtn:SetShown(T.calOpen and true or false)
    T.comingBtn.text:SetText(FT.C("accent", L["Back to your moves"]) .. FT.C("dim", "  ›"))
    T.comingBtn:SetWidth(math.max(40, math.ceil(T.comingBtn.text:GetStringWidth() or 100) + 4))
end

-- (v0.52) your movers: what you own (every character) that moved with the last prices, the biggest in gold first
function T.YourMovers()
    local out = {}
    for _, r in ipairs(FT.Port and FT.Port.Rows and (FT.Port.Rows()) or {}) do
        local ch1 = r.stats and r.stats.ch1
        if ch1 and math.abs(ch1) >= 0.02 and r.value then
            local gold = r.value - r.value / (1 + ch1)
            if math.abs(gold) >= 100 then out[#out + 1] = { id = r.id, qty = r.qty, ch1 = ch1, gold = gold } end
        end
    end
    table.sort(out, function(a, b) return math.abs(a.gold) > math.abs(b.gold) end)
    while #out > 40 do table.remove(out) end
    -- (v0.63) each one's bar (against the biggest), what's special about its move, and the day's sum for the title
    local big, up, down = out[1] and math.abs(out[1].gold) or 1, 0, 0
    for _, x in ipairs(out) do
        x.heat = math.abs(x.gold) / big
        if x.gold >= 0 then up = up + x.gold else down = down + x.gold end
        local st = FT.An.Stats(x.id)
        local bits = { string.format(L["%s today on the %s you hold"], FT.An.Pc(x.ch1), FT.Num(x.qty)) }
        if st and st.price and st.lo30 and st.price <= st.lo30 * 1.01 then bits[#bits + 1] = L["Its lowest in 30 days."] end
        if st and st.ch7 and math.abs(st.ch7) >= 0.1 then bits[#bits + 1] = string.format(L["%s this week."], FT.An.Pc(st.ch7)) end
        x.reason = table.concat(bits, " ")
    end
    return out, up, down
end

-- (v0.52) while you were away: what your auction mail said since you last played (sold, came back, bought);
-- the total sold for the title
local awayFrom
FT.On("FT_READY", function()
    local last = FT.db and FT.db.lastSeen
    awayFrom = (last and last > time() - 14 * 86400) and last or (time() - 86400)
    -- remembered as you play (a crash keeps the last), so next time knows when you left
    FT.Ticker(300, function() FT.db.lastSeen = time() end)
end)
FT.On("PLAYER_LOGOUT", function() if FT.db then FT.db.lastSeen = time() end end)
function T.Away()
    local from = awayFrom or (time() - 86400)
    if not (FT.Journal and FT.Journal.Summary) then return {}, 0 end
    local _, rows = FT.Journal.Summary(from)
    local out, sold = {}, 0
    for _, r in ipairs(rows) do
        if r.id then
            if r.sold > 0 then
                out[#out + 1] = { id = r.id, qty = r.sold, what = FT.C("up", L["sold"]), value = FT.C("up", "+" .. FT.Money(math.floor(r.income), "gold")), sort = r.income }
                sold = sold + r.income
            end
            if r.expired > 0 then
                out[#out + 1] = { id = r.id, qty = r.expired, what = FT.C("dim", L["came back"]), value = "", sort = -1 }
            end
            if r.bought > 0 then
                out[#out + 1] = { id = r.id, qty = r.bought, what = FT.C("muted", L["bought"]), value = FT.Money(math.floor(r.spent), "gold"), sort = -2 }
            end
        end
    end
    table.sort(out, function(a, b) return a.sort > b.sort end)
    return out, sold
end

-- (v0.63) what you picked up the last 24 hours (your loot, from the game's loot lines): each with its worth now
-- and today's move
local function PickedUp()
    local got = FT.Eye and FT.Eye.Looted24 and FT.Eye.Looted24() or {}
    local out, total = {}, 0
    for id, n in pairs(got) do
        local v = FT.Worth(id)
        if v and v * n >= 1 and not FT.IsGray(id) then
            local st = FT.An.Stats(id)
            local ch = st and st.ch1
            out[#out + 1] = { id = id, qty = n, sort = v * n,
                what = ch and math.abs(ch) >= 0.01 and FT.C(ch >= 0 and "up" or "down", FT.An.Pc(ch)) or FT.C("dim", L["steady"]),
                value = FT.Money(math.floor(v * n), "gold") }
            total = total + v * n
        end
    end
    table.sort(out, function(a, b) return a.sort > b.sort end)
    while #out > 40 do table.remove(out) end
    return out, total
end

-- (v0.63) your auctions up now (the last visit's list): undercut ones first
local function Auctions()
    local list = FT.Owned and FT.Owned.List and (FT.Owned.List()) or {}
    local out, total = {}, 0
    for _, a in ipairs(list) do
        if a.itemID and not a.sold then
            local under = FT.Owned.Undercut and FT.Owned.Undercut(a)
            local v = (a.unit or 0) * (a.qty or 1)
            out[#out + 1] = { id = a.itemID, qty = a.qty or 1, sort = (under and 1e12 or 0) + v,
                what = under and FT.C("down", L["undercut"]) or FT.C("up", L["lowest"]),
                value = v > 0 and FT.Money(math.floor(v), "gold") or "" }
            total = total + v
        end
    end
    table.sort(out, function(a, b) return a.sort > b.sort end)
    return out, total
end

-- (v0.63) the third box, by how you make gold: a seller (auctions up, or sales since you left) sees what sold
-- and their auctions; a gatherer what they picked up (24h); else what happened while you were away
function T.Third()
    local away, sold = T.Away()
    local ups, upTotal = Auctions()
    if #ups > 0 or sold > 0 then
        local rows = {}
        for _, x in ipairs(away) do rows[#rows + 1] = x end
        for _, x in ipairs(ups) do rows[#rows + 1] = x end
        return rows, L["Your auctions"], sold > 0 and FT.C("up", "+" .. FT.Money(math.floor(sold), "gold") .. " " .. L["sold"])
            or (upTotal > 0 and FT.Money(math.floor(upTotal), "gold") .. FT.C("dim", " " .. L["up"]) or ""),
            L["Nothing up right now. Sales show once you open your mail."]
    end
    local got, worth = PickedUp()
    if #got > 0 then
        return got, L["Picked up (24h)"], FT.Money(math.floor(worth), "gold"), L["Nothing picked up today."]
    end
    return away, L["While you were away"], "", L["Nothing sold or came back since you last played. Sales show once you open your mail."]
end

-- what this character carries, priced, the most valuable first, with what to do with each
-- (Update 83) what in your bags wants doing (sell it, sell some down, take a profit, vendor it): the rest is kept and
-- only counts in the total
local function BagRows()
    local out, total, kept = {}, 0, 0
    local inv = FT.charKey and FT.db.inv and FT.db.inv[FT.charKey]
    for id, n in pairs(inv and inv.bags or {}) do
        if type(id) == "number" and type(n) == "number" and n > 0 then
            local s = FT.An.Stats(id)
            if s.price then
                local signal, strength, reason, label = FT.Port.HeldCall(id, s)
                local v = s.price * n
                local verb = FT.Verdict(label or signal)
                if verb == "SELL" or verb == "CRAFT" then
                    out[#out + 1] = { id = id, qty = n, value = v, signal = signal, strength = strength, reason = reason, label = label }
                elseif not FT.Tradeable or FT.Tradeable(id) then
                    kept = kept + 1
                end
                total = total + v
            end
        end
    end
    table.sort(out, function(a, b) return a.value > b.value end)
    return out, total, kept
end
T.BagRows = BagRows

-- (v0.63) the last day's change, split: what the prices did (each update's move) and what you did (the rest: what
-- you picked up, made, bought, spent). nil until there are two readings.
local function Split()
    local list = FT.Port.Snaps()
    local n = #list
    local played = FT.Port.Played()
    -- (one reading so far: no price move yet, what you did today is all of it)
    if n < 2 then if played ~= 0 then return 0, played end return nil end
    local now, from = list[n], 1
    for i = n - 1, 1, -1 do
        from = i
        if now.t - list[i].t >= 20 * 3600 then break end
    end
    local prices = 0
    for i = from + 1, n do prices = prices + (list[i].move or 0) end
    local you = (now.v - list[from].v) - prices
    if prices == 0 and you == 0 then you = played end
    return prices, you
end
T.Split = Split

-- (Update 74) what sold today (the mail read): the reward, said quietly on the gold line
local function SoldToday()
    local from = FT.DayStart and FT.DayStart(FT.Day()) or (time() - 86400)
    local n, v = 0, 0
    for _, e in ipairs(FT.Journal and FT.Journal.Events() or {}) do
        if e.k == "S" and e.t >= from then n, v = n + (e.q or 1), v + (e.v or 0) end
    end
    return n, v
end
T.SoldToday = SoldToday

-- (Update 85, the art pass) the zone you're in, from the game's own map art, faint behind the strip. Clipped to the
-- strip; a client without the map's art (or clipping) keeps the strip plain
function T.ZoneArt()
    local f = T.artFrame
    if not f then return false end
    for _, t in ipairs(f.tiles) do t:Hide() end
    if not (f.SetClipsChildren and C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures) then return false end
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    if not ok or not map then return false end
    local ok2, layers = pcall(C_Map.GetMapArtLayers, map)
    local ly = ok2 and type(layers) == "table" and layers[1]
    local ok3, tex = pcall(C_Map.GetMapArtLayerTextures, map, 1)
    if not (ly and ok3 and type(tex) == "table" and #tex > 0 and ly.layerWidth and ly.tileWidth) then return false end
    pcall(f.SetClipsChildren, f, true)
    local w, h = f:GetWidth() or 0, f:GetHeight() or 0
    if w < 50 then return false end
    local cols = math.max(1, math.ceil(ly.layerWidth / ly.tileWidth))
    local scale = w / ly.layerWidth
    local tw, th = ly.tileWidth * scale, (ly.tileHeight or ly.tileWidth) * scale
    -- the map's middle band, behind the strip
    local off = (ly.layerHeight * scale - h) / 2
    for i, fid in ipairs(tex) do
        local t = f.tiles[i]
        if not t then
            t = f:CreateTexture(nil, "BACKGROUND", nil, 2)
            f.tiles[i] = t
        end
        local c, r = (i - 1) % cols, math.floor((i - 1) / cols)
        t:SetTexture(fid)
        t:SetSize(tw + 1, th + 1)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", f, "TOPLEFT", c * tw, -(r * th - off))
        if t.SetDesaturated then t:SetDesaturated(true) end
        t:SetVertexColor(1, 0.85, 0.55)
        t:SetAlpha(0.08)
        t:Show()
    end
    T.artMap = map
    return true
end
FT.On("ZONE_CHANGED_NEW_AREA", function() if built and T.own and T.own:IsVisible() then T.ZoneArt() end end)

-- the strip on a leveling alt: who and where, this session's gold and an hour's, the next goal
-- (Update 96) the goal bar (an alt's riding goal, or the goal you picked: FT.Goal), and the header's lines ending at it
local function FillGoal(g, sub)
    T.goal.name:SetText(g.name)
    T.goal.have:SetText(string.format(L["%s of %s"], FT.Money(math.min(g.have, g.gold), "gold"), FT.Money(g.gold, "gold")))
    local share = math.max(0, math.min(1, g.have / g.gold))
    local bw = T.goal.bar:GetWidth() or 300
    T.goal.fill:SetWidth(math.max(1, (bw - 2) * share))
    T.goal.fill:SetShown(share > 0)
    UI.FitBits(T.goal.sub, sub or "")
end
local function EndAt(f)
    for _, t in ipairs({ T.update, T.since }) do
        t:ClearAllPoints()
        t:SetPoint("RIGHT", f, "LEFT", -16, 0)
    end
    T.update:SetPoint("TOPLEFT", T.worth, "TOPRIGHT", 18, -1)
    T.since:SetPoint("TOPLEFT", T.update, "BOTTOMLEFT", 0, -4)
end
T.FillGoal, T.EndAt = FillGoal, EndAt

local function FillAltStrip()
    local CG = FT.CharGold
    local c = FT.db.chars[FT.charKey] or {}
    local zone = (GetRealZoneText and GetRealZoneText()) or ""
    T.label:SetText(string.format(L["%s  ·  level %d"], c.name or "?", tonumber(c.level) or 0) .. (zone ~= "" and ("  ·  " .. zone) or ""))
    T.purse:SetTexture(ICONS.road)
    local made, _, hour = CG.Session()
    local today = CG.Made()
    made = made or 0
    T.worth:SetText((made >= 0 and "+" or "-") .. FT.Money(math.abs(made), "gold"))
    T.update:SetText(FT.C("muted", L["this session"] .. ((hour and hour >= 100) and ("  ·  " .. string.format(L["%s an hour"], FT.Money(math.floor(hour), "gold"))) or "")))
    UI.FitBits(T.since, (today and (L["Today"] .. " " .. Signed(today)) or "") .. FT.C("dim", "  ·  " .. L["your gold across characters: Holdings"]))
    local g = CG.Goal()
    T.goal:SetShown(g ~= nil)
    T.goal:SetWidth(UI.RowH(340))
    T.tile:Hide()
    EndAt(g and T.goal or T.tile)
    if g then
        local bits = {}
        if g.left == 0 then bits[#bits + 1] = FT.C("up", L["you have it: off to the trainer"])
        elseif g.hours then bits[#bits + 1] = string.format(g.hours < 1.5 and L["about an hour at your pace"] or L["about %d hours at your pace"], math.floor(g.hours + 0.5)) end
        if g.levels > 0 then bits[#bits + 1] = string.format(g.levels == 1 and L["%d level to go"] or L["%d levels to go"], g.levels) end
        FillGoal(g, table.concat(bits, "  ·  "))
    end
end

function T.FillWorth()
    if not built then return end
    if T.Alt() then
        UI.FitBits(T.charLine, "")
        T.charBtn:Hide()
        T.comingBtn:Hide()
        FillAltStrip()
        return
    end
    if T.simple then return T.FillMoney() end
    T.label:SetText(L["Your gold and items"])
    T.purse:SetTexture(ICONS.purse)
    -- (Update 96, Jay) the goal you picked, in the calendar tile's place (the calendar: Coming up, one click); none picked
    -- or Settings > "Your goal on Today" off: the calendar tile
    local g = FT.Goal and FT.S.goalTile ~= false and FT.Goal.Now()
    T.goal:SetShown(g ~= nil)
    T.tile:SetShown(not g)
    if g then
        T.goal:SetWidth(UI.RowH(260))
        FillGoal(g, FT.Goal.Line(g))
    end
    EndAt(g and T.goal or T.tile)
    local line = FT.CharGold and FT.CharGold.Line()
    UI.FitBits(T.charLine, line or "")
    T.charBtn:SetShown(line ~= nil)
    T.worth:SetText(FT.Money(FT.Port.Worth(), "gold"))
    local lastMove, dayMove = FT.Port.WorthMoves()
    -- today: since about a day ago (else the last prices' move); the week: from the daily log
    local today = dayMove or lastMove
    if today and today ~= 0 then
        T.update:SetText(Signed(today) .. FT.C("muted", " " .. L["today"]))
    else
        T.update:SetText(FT.C("dim", L["no change today yet"]))
    end
    local parts = {}
    local week, days = FT.Port.WeekMove()
    if week and week ~= 0 then
        parts[#parts + 1] = Signed(week) .. " " .. (days and days < 7 and string.format(L["in %d days"], days) or L["this week"])
    end
    local n, v = SoldToday()
    if n > 0 then parts[#parts + 1] = FT.C("up", string.format(L["sold %s today, +%s"], FT.Num(n), FT.Money(math.floor(v), "gold"))) end
    -- (Update 83) Wolf's own score, losers counted
    local score = FT.Trust and FT.Trust.Line()
    if score then parts[#parts + 1] = FT.C("muted", score) end
    UI.FitBits(T.since, table.concat(parts, FT.C("dim", "  ·  ")))
    T.spark:Hide() -- (Update 75) the calendar tile took its place
    local prices, you = Split()
    if prices and (prices ~= 0 or you ~= 0) then
        T.split:Set({ { math.abs(prices), "blue" }, { math.abs(you), "accent" } })
        T.splitText:SetText(FT.C("blue", L["prices"]) .. " " .. Signed(prices) .. FT.C("dim", "  ·  ")
            .. FT.C("accent", (you >= 0 and L["you picked up"] or L["you spent"])) .. " " .. Signed(you))
    else
        T.splitText:SetText(FT.C("dim", L["where it changed shows from the next prices"]))
    end
    return FT.Port.Worth()
end

-- (Update 109) the money strip, simple: one number, what it did since yesterday, and what it's made of
-- (Update 109, time to click: "the number should feel earned") when your money goes up while you watch (a sale's
-- mail, a craft, or while Today wasn't on screen), the total counts up from what you last saw over half a second
-- instead of jumping. Down, or the first draw: at once.
local TICK = 0.5
function T.TickTo(worth)
    local w = T.worth
    local from = T.shownWorth
    -- off screen: the number is set, but "what you last saw" stays, so the next look counts up to it
    if not w:IsVisible() then
        w:SetText(FT.Money(worth, "gold"))
        if not from or worth < from then T.shownWorth = worth end
        return
    end
    T.shownWorth = worth
    if not from or worth <= from or not T.own then
        if T.ticker then T.ticker:SetScript("OnUpdate", nil) end
        w:SetText(FT.Money(worth, "gold"))
        return
    end
    T.ticker = T.ticker or CreateFrame("Frame", nil, T.own)
    local t = 0
    T.ticker:SetScript("OnUpdate", function(self, e)
        t = t + e
        local k = math.min(1, t / TICK)
        k = 1 - (1 - k) * (1 - k) -- eases out: fast, then settles
        w:SetText(FT.Money(math.floor(from + (worth - from) * k), "gold"))
        if k >= 1 then self:SetScript("OnUpdate", nil) end
    end)
end

function T.FillMoney()
    T.label:SetText(L["Your money"])
    T.purse:SetTexture(ICONS.purse)
    for _, f in ipairs({ T.tile, T.goal, T.comingBtn, T.marketBtn }) do f:Hide() end
    -- the character you're on, when it isn't your main: what it made today (small, by your money's label)
    local line = FT.CharGold and FT.CharGold.Line()
    T.charLine:ClearAllPoints()
    T.charLine:SetPoint("TOPRIGHT", T.own, "TOPRIGHT", -(16 + (T.record:IsShown() and (T.record:GetWidth() + 16) or 0)), -12)
    T.charLine:SetPoint("LEFT", T.label, "RIGHT", 16, 0)
    UI.FitBits(T.charLine, line or "")
    T.charBtn:SetShown(line ~= nil)
    EndAt(T.record)
    local worth = FT.Port.Worth()
    T.TickTo(worth)
    local lastMove, dayMove = FT.Port.WorthMoves()
    local today = dayMove or lastMove
    if today and today ~= 0 then
        T.update:SetText(Signed(today) .. FT.C("muted", " " .. L["since yesterday"]))
    else
        T.update:SetText(FT.C("dim", L["no change since yesterday"]))
    end
    local gold = FT.Port.Gold and FT.Port.Gold() or 0
    local chars = 0
    for _, c in pairs(FT.db and FT.db.chars or {}) do if FT.SameSide(c.side) then chars = chars + 1 end end
    UI.FitBits(T.since, FT.C("muted", string.format(L["%s in gold, %s in things you own"], FT.Money(math.floor(gold), "gold"),
        FT.Money(math.max(0, math.floor(worth - gold)), "gold")) .. (chars > 1 and string.format(L[", across %d characters"], chars) or "")))
    T.spark:Hide()
    return worth
end

function T.Refresh()
    if not built then return end
    T.FillWorth()
    if T.simple then
        T.FillSimple()
        if T.ZoneArt and T.artMap == nil then T.ZoneArt() end
        return
    end
    -- (Update 86.1) the market's line: Wolf Beta and a feed under a few days old have none
    if T.marketLine then
        local mt = FT.MarketIndex and FT.MarketIndex.Text()
        T.marketBtn:SetShown(mt ~= nil)
        if mt then UI.FitBits(T.marketLine, FT.C("accent", L["The market"]) .. ":  " .. mt) end
    end
    T.Middle()
    if T.calOpen then T.FillComing() end
    if T.book then
        -- (Update 89) the book, and beside it what you picked up (on the road) or what sold and your auctions
        FT.Tabs.desk.FillBook(T.book)
        if T.ZoneArt and T.artMap == nil then T.ZoneArt() end
        if T.Alt() then
            local got, worth = FT.CharGold.Picked()
            T.up.title:SetText(L["Picked up this session"])
            T.up:SetIcon(ICONS.loot)
            T.up.list:SetEmptyText(L["Nothing picked up since you logged in."])
            T.up.list:SetItems(got, true)
            T.awayTotal:SetText(worth > 0 and FT.Money(math.floor(worth), "gold") or "")
        else
            T.up:SetIcon(ICONS.mail)
            local rows, title, right, empty = T.Third()
            T.up.title:SetText(title)
            T.up.list:SetEmptyText(empty)
            T.up.list:SetItems(rows, true)
            T.awayTotal:SetText(right)
        end
        return
    end
    T.FillMoves()
    if T.ZoneArt and T.artMap == nil then T.ZoneArt() end
    if T.Alt() then
        -- (Update 85) a leveling alt: what you picked up this session, and this trip's bags - SELL or MAIL
        local CG = FT.CharGold
        local rows, ah, vend, junk, junkV = CG.Trip()
        T.bags.title:SetText(L["From this trip"])
        T.bags.list:SetEmptyText(L["Nothing worth more than a vendor pays in your bags yet."])
        T.bags.list:SetItems(rows, true)
        local bits = {}
        if junk > 0 and junkV > 0 then bits[#bits + 1] = FT.C("dim", string.format(L["%d grays and junk: %s at a vendor"], junk, FT.Money(junkV, "short"))) end
        bits[#bits + 1] = FT.C("dim", L["at a vendor"] .. " " .. FT.Money(vend, "short"))
        bits[#bits + 1] = FT.C("dim", L["on the AH"] .. " ") .. FT.C("up", FT.Money(ah, "short"))
        T.bagsTotal:SetText(table.concat(bits, FT.C("dim", "  ·  ")))
        local got, worth = CG.Picked()
        T.up.title:SetText(L["Picked up this session"])
        T.up:SetIcon(ICONS.loot)
        T.up.list:SetEmptyText(L["Nothing picked up since you logged in."])
        T.up.list:SetItems(got, true)
        T.awayTotal:SetText(worth > 0 and FT.Money(math.floor(worth), "gold") or "")
        return
    end
    T.bags.title:SetText(L["In your bags"])
    T.up:SetIcon(ICONS.mail)
    local bags, total, kept = BagRows()
    T.bags.list:SetItems(bags, true)
    -- (Update 84) grays: one line, what a vendor pays for them all
    local grays, grayV = 0, 0
    if FT.GrayValue then grays, grayV = FT.GrayValue() end
    local bits = {}
    if grays > 0 and grayV > 0 then bits[#bits + 1] = FT.C("dim", string.format(L["vendor your grays: %s"], FT.Money(grayV, "short"))) end
    if kept > 0 then bits[#bits + 1] = FT.C("dim", string.format(L["%d kept"], kept)) end
    if total > 0 then bits[#bits + 1] = FT.Money(total, "gold") end
    T.bagsTotal:SetText(table.concat(bits, FT.C("dim", "  ·  ")))
    local rows, title, right, empty = T.Third()
    T.up.title:SetText(title)
    T.up.list:SetEmptyText(empty)
    T.up.list:SetItems(rows, true)
    T.awayTotal:SetText(right)
end

T.OnShow = T.Refresh

function T.OnItems()
    if not built then return end
    if T.simple then return T.FillSimple() end
    for _, l in ipairs({ T.bags.list, T.up.list, T.moves.list, T.coming.list, T.book and T.book.list or nil }) do l:Refresh() end
end

local function IfShown() if built and T.own:IsVisible() then T.Refresh() end end
-- (Update 80) the character line follows your gold as it comes in
FT.On("PLAYER_MONEY", function() if built and T.charLine:IsVisible() then FT.Debounce("todayChar", 1, T.FillWorth) end end)
FT.On("FT_COMING_UP", function() if built and T.own:IsVisible() then T.FillComing() end end)
FT.On("FT_WORTH_CHANGED", function() if built and T.own:IsVisible() then T.FillWorth() end end)
FT.On("FT_DEALS_READY", IfShown)
FT.On("FT_CRAFTS_READY", IfShown)
FT.On("FT_MOVERS_READY", IfShown)
FT.On("FT_FARM_READY", IfShown)
FT.On("FT_LADDER_CHANGED", IfShown)
FT.On("FT_INVENTORY_CHANGED", function() FT.Debounce("todayBags", 1, IfShown) end)
FT.On("PLAYER_MONEY", function() if built and T.own:IsVisible() then FT.Debounce("todayWorth", 1, T.FillWorth) end end)
-- (Update 89) the book's own news: a pick of yours, your auctions, rare finds, recipes read, new prices
for _, ev in ipairs({ "FT_DESK_MODE", "FT_OWNED_CHANGED", "FT_RARE_READY", "FT_RECIPES_CHANGED", "FT_MARKET_READY", "FT_WATCH_CHANGED" }) do
    FT.On(ev, function() if T.book then FT.Debounce("todayBook", 1, IfShown) end end)
end
