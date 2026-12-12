-- Wolf: Make gold > Events (Update 124; it was Crates). Top: what's coming over the next month on one line - the
-- calendar's events, the raids, the crates all month - with today marked. Below: a card for each of the next events,
-- what it moves and what to do now (Update 125: its button puts the item on the Buy list), the raid card with your positions
-- timed for it, and the crates' cheapest fill today.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.events = T

local DAY = 86400
local page, line, cards
local CARDS = 4
local COLORS = { veil = "up", faire = "accent", bg = "orange", raid = "down" }

local function Line(parent, size, color, justify)
    local fs = UI.Text(parent, size or 12, color or "text", justify)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Card(parent)
    local c = UI.Panel(parent, "bg1", "line")
    c.when = Line(c, 10, "dim")
    c.when:SetPoint("TOPLEFT", 12, -10)
    c.name = Line(c, 14, "text")
    c.name:SetPoint("TOPLEFT", 12, -26)
    c.name:SetPoint("RIGHT", -12, 0)
    c.head = Line(c, 12, "muted")
    c.head:SetPoint("TOPLEFT", 12, -50)
    c.head:SetPoint("RIGHT", -12, 0)
    c.body = UI.Wrap(UI.Text(c, 11, "dim"))
    c.body:SetPoint("TOPLEFT", 12, -70)
    c.body:SetPoint("RIGHT", -12, 0)
    -- (Update 125, the finish check) one line each, fitted: two wrapped lines grew up into the text above
    c.worst = Line(c, 11, "dim")
    c.worst:SetPoint("BOTTOMLEFT", 12, 42)
    c.worst:SetPoint("RIGHT", -12, 0)
    c.buy = Line(c, 11, "text")
    c.buy:SetPoint("BOTTOMLEFT", c.worst, "TOPLEFT", 0, 4)
    c.buy:SetPoint("RIGHT", -12, 0)
    c.go = UI.Button(c, "", 10, 22, "primary", function() if c.fn then c.fn() end end)
    c.go:SetPoint("BOTTOMLEFT", 12, 12)
    return c
end

function T.Build(p)
    page = p
    T.bar = UI.GroupBar(p, "make")
    T.bar:SetPoint("TOPLEFT", 12, -8)
    -- what's coming
    line = UI.Panel(p, "bg1", "line")
    line:SetPoint("TOPLEFT", 12, -40)
    line:SetPoint("RIGHT", -12, 0)
    line:SetHeight(130)
    line.head = Line(line, 13, "muted")
    line.head:SetPoint("TOPLEFT", 12, -10)
    line.head:SetText(L["What's coming"])
    line.sub = Line(line, 11, "dim", "RIGHT")
    line.sub:SetPoint("TOPRIGHT", -12, -12)
    line.sub:SetText(L["The next four weeks. The white line is today."])
    line.track = CreateFrame("Frame", nil, line)
    line.track:SetPoint("TOPLEFT", 12, -34)
    line.track:SetPoint("BOTTOMRIGHT", -12, 10)
    line.ticks, line.bars, line.labels = {}, {}, {}
    line.today = UI.Tex(line.track, "OVERLAY", "text", 0.8)
    line.today:SetWidth(1)
    -- the cards
    cards = {}
    for i = 1, CARDS do
        local c = Card(p)
        cards[i] = c
    end
    T.record = Line(p, 11, "dim")
    T.record:SetPoint("BOTTOMLEFT", 14, 16)
    T.record:SetPoint("RIGHT", -14, 0)
end

local function Layout()
    local w = page:GetWidth() - 24
    local cw = math.floor((w - (CARDS - 1) * 10) / CARDS)
    for i, c in ipairs(cards) do
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", line, "BOTTOMLEFT", (i - 1) * (cw + 10), -10)
        c:SetWidth(cw)
        c:SetPoint("BOTTOM", page, "BOTTOM", 0, 40)
    end
end

local function Bar(i)
    local b = line.bars[i]
    if not b then
        b = UI.Tex(line.track, "ARTWORK", "accent", 0.5)
        b:SetHeight(12)
        b.label = Line(line.track, 10, "muted")
        b.label:SetPoint("LEFT", b, "LEFT", 4, 0)
        line.bars[i] = b
    end
    return b
end

local function DrawLine(events, best, now)
    local track = line.track
    local w = math.max(100, track:GetWidth())
    local from = now - (now % DAY)
    local span = FT.Events.AHEAD * DAY
    local function X(t) return math.max(0, math.min(w, (t - from) / span * w)) end
    -- the dates along the top: every 7 days
    for i = 0, 4 do
        local t = from + i * 7 * DAY
        local fs = line.ticks[i + 1]
        if not fs then fs = Line(track, 10, "dim"); line.ticks[i + 1] = fs end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", X(t), 0)
        fs:SetText(date("%b %d", t))
    end
    line.today:ClearAllPoints()
    line.today:SetPoint("TOPLEFT", X(now), -14)
    line.today:SetHeight(track:GetHeight() - 14)
    -- the events, packed into lanes (one that ended before the next starts shares its lane; the crates last, all
    -- month)
    local n = 0
    local lanes = math.max(1, math.floor((track:GetHeight() - 18) / 16)) - (best and 1 or 0)
    local laneEnd, used = {}, 0
    for _, e in ipairs(events) do
        local x1, x2 = X(e.t), X(e.ends)
        local lane
        for i = 1, lanes do
            -- (room for its label too: about 90 px)
            if not laneEnd[i] or laneEnd[i] + 4 <= x1 then lane = i break end
        end
        if lane then
        laneEnd[lane] = math.max(x2, x1 + 90)
        used = math.max(used, lane)
        n = n + 1
        local b = Bar(n)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", x1, -18 - (lane - 1) * 16)
        b:SetWidth(math.max(6, x2 - x1))
        UI.SetTexColor(b, COLORS[e.kind] or "accent", e.on and 0.7 or 0.45)
        b.label:SetText(e.short or e.name)
        b:Show()
        b.label:Show()
        end
    end
    if best then
        n = n + 1
        local b = Bar(n)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, -18 - used * 16)
        b:SetWidth(w)
        UI.SetTexColor(b, "line", 0.6)
        b.label:SetText(L["Waylaid Crates, all month"])
        b:Show()
        b.label:Show()
    end
    for i = n + 1, #line.bars do line.bars[i]:Hide(); line.bars[i].label:Hide() end
end

-- one card for an event: what it moves, and the first item as an idea to take
local function EventCard(c, e)
    local K = FT.Events.KIND[e.kind] or {}
    c.when:SetText((e.on and L["ON NOW"] or (e.days <= 1 and L["TOMORROW"] or string.format(L["IN %d DAYS"], e.days))) .. "  ·  " .. date("%b %d", e.t))
    c.name:SetText(e.kind == "raid" and L["The raids open"] or e.name)
    if e.kind == "raid" then
        local pos, look = FT.Events.RaidPositions()
        c.head:SetText(#pos > 0 and string.format(L["%d of your positions are timed for it."], #pos) or L["Raid week: what raiders buy goes up."])
        local names = {}
        for i, x in ipairs(pos) do if i <= 4 then names[#names + 1] = FT.ItemText(x.id, 22) end end
        local raids = (e.name or ""):match(":%s*(.+)$")
        c.body:SetText((raids and (raids .. ". ") or "") .. (#names > 0 and (table.concat(names, ", ") .. ".") or L["Buy Invest's raid picks before then."]))
        c.buy:SetText(#look > 0 and FT.C("orange", string.format(L["%s needs a look."], FT.ItemText(look[1].id, 24))) or "")
        c.worst:SetText("")
        c.go:SetTip(nil)
        c.go:SetLabel(L["Open Invest"])
        c.go:FitText(18)
        c.go:Show()
        c.fn = function() FT.ShowSub("make", "invest") end
        return
    end
    c.head:SetText(L[K.head or "What it moves"])
    local names = {}
    for i, it in ipairs(e.items) do if i <= 3 then names[#names + 1] = FT.ItemText(it.id, 22) end end
    local first = e.items[1]
    c.body:SetText((#names > 0 and (table.concat(names, ", ") .. ". ") or L["Nothing priced for it yet."])
        .. (first and first.why and (" " .. L[first.why]) or "") .. (K.out and ("  " .. L[K.out]) or ""))
    local idea = first and FT.Invest and FT.Invest.Idea(first.id, "event", { size = "half", say = first.why })
    if idea then
        idea.out = L[K.out or "Sell while it runs."]
        idea.why = string.format(L["%s: %s"], e.short or e.name, first.why or L[K.head or ""])
        UI.FitBits(c.buy, string.format(L["Buy %s %s at %s each"], FT.Num(idea.qty), FT.ItemText(first.id, 22), FT.Money(math.floor(idea.price), "short")))
        UI.FitBits(c.worst, string.format(L["Worst case: %s back from a vendor"], FT.Money(math.floor(idea.worst), "short")))
        -- (Update 125, Jay: "I add Darkmoon Faire to invest... it doesn't pop up") straight onto the auction house
        -- tab's Buy list, and the button says so
        local listed = FT.Shop.Has(first.id)
        c.go:SetLabel(listed and L["On your Buy list"] or L["Add to Buy list"])
        c.go:SetUsable(not listed)
        c.go:FitText(18)
        c.go:Show()
        c.fn = function()
            FT.Shop.Add(first.id, idea.qty, math.floor(idea.price * 1.1))
            T.Refresh()
        end
        c.go:SetTip(L["Add to Buy list"], string.format(L["%s x%s at up to %s each, on the Wolf tab's Buy list at the auction house. Nothing is bought for you."],
            FT.ItemText(first.id, 30), FT.Num(idea.qty), FT.Money(math.floor(idea.price * 1.1), "short")))
    else
        c.buy:SetText("")
        c.worst:SetText("")
        c.go:Hide()
        c.fn = nil
    end
end

local function CratesCard(c, best, n)
    c.when:SetText(L["ALL MONTH"])
    c.name:SetText(L["Waylaid Crates"])
    if best then
        local f = best.cheapest
        c.head:SetText(L["Today's cheapest fill"])
        c.body:SetText(string.format(L["Cheapest fill: %d %s (%s crate), %s in all."], f.qty, FT.ItemText(f.id, 24), L[best.name], FT.Money(math.floor(f.cost), "short")))
    else
        c.head:SetText(L["No crate fills priced yet."])
        c.body:SetText(L["A scan prices them."])
    end
    c.buy:SetText("")
    c.worst:SetText("")
    c.go:SetTip(nil)
    c.go:SetLabel(L["Show the fills"])
    c.go:SetUsable(true)
    c.go:FitText(18)
    c.go:Show()
    c.fn = function() FT.ShowSub("make", "crates") end
end

function T.Refresh()
    if not line then return end
    Layout()
    local now = time()
    local events = FT.Events.Coming(FT.Events.AHEAD, now)
    local best, n = FT.Events.Crates()
    DrawLine(events, best, now)
    -- the next events (a battleground week only if nothing else fills the card), then the crates
    local picked = {}
    for _, e in ipairs(events) do if e.kind ~= "bg" and #picked < CARDS - 1 then picked[#picked + 1] = e end end
    for _, e in ipairs(events) do if e.kind == "bg" and #picked < CARDS - 1 then picked[#picked + 1] = e end end
    for i, c in ipairs(cards) do
        if picked[i] then EventCard(c, picked[i]); c:Show()
        elseif i == #picked + 1 then CratesCard(c, best, n); c:Show()
        else c:Hide() end
    end
    local r, of = 0, 0
    if FT.Season then r, of = FT.Season.Record() end
    -- (Update 125, the finish check) how the event picks did, only once there's something to show
    T.record:SetText(of >= 5 and string.format(L["Event picks so far: %d of %d paid."], r, of) or "")
end
T.OnShow = T.Refresh
FT.On("FT_SHOP_CHANGED", function() if page and page:IsVisible() then T.Refresh() end end)
