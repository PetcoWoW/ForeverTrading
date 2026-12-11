-- Wolf: Invest, the money manager's page (Update 126; the mock-up Jay picked: "I like the new mock-up a lot better").
-- On top, how your money is doing in one line and a bar (gold, items that sell fast, slow to sell). Picks: "Worth
-- investing in", safest first, each with today's price, its usual, how many sell a day, what a vendor pays, the risk,
-- why, and what to put in from your spare gold; beside it, the first few things about what you hold. Raid: the picks
-- raiders buy. Yours: everything about what you hold. A row opens the item's card. No forecasts anywhere.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
-- (the page is "money": "invest" is its tab's name, and a page by a tab's name opens the tab)
FT.Tabs.money = T

local page, health, list, side, yoursList
T.view = "picks"
T.filter = "all"
local KIND = { much = { "WATCH OUT", "orange" }, sliding = { "WATCH OUT", "orange" }, dead = { "WATCH OUT", "orange" },
    sell = { "GOOD TIME TO SELL", "accent" }, keep = { "KEEP IT", "up" } }
local RISK_COLOR = { low = "up", medium = "accent", higher = "orange" }
local COLS = { -- key, title, width (from the right: Put in, then the rest; Why takes what's left)
    { "put", "Put in", 70 }, { "risk", "Risk", 58 }, { "vendor", "Vendor", 64 }, { "sold", "Sell a day", 70 },
    { "usual", "Usually", 74 }, { "now", "Now", 74 },
}
local NAME_W = 190

local function Line(parent, size, color, justify)
    local fs = UI.Text(parent, size or 12, color or "text", justify)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function OpenItem(id)
    if id and not (UI.ItemClick and UI.ItemClick(id)) then FT.OpenItem(id) end
end

---------------------------------------------------------------------------
-- The health strip: a word, a line, and the money bar
---------------------------------------------------------------------------
local function BuildHealth(p)
    local h = UI.Panel(p, "bg1", "line")
    h:SetPoint("TOPLEFT", 12, -40)
    h:SetPoint("RIGHT", -12, 0)
    h:SetHeight(44)
    h.word = Line(h, 17, "up")
    h.word:SetPoint("LEFT", 14, 0)
    h.line = Line(h, 12, "muted")
    h.line:SetPoint("LEFT", h.word, "RIGHT", 14, 0)
    h.line:SetPoint("RIGHT", h, "CENTER", 60, 0)
    h.segs, h.keys = {}, {}
    h.track = UI.Tex(h, "BACKGROUND", "line", 0.6)
    h.track:SetHeight(7)
    h.track:SetPoint("TOPLEFT", h, "CENTER", 80, 12)
    h.track:SetPoint("RIGHT", -14, 0)
    for i, c in ipairs({ "accent", "up", "orange" }) do
        local t = UI.Tex(h, "ARTWORK", c, 0.85)
        t:SetHeight(7)
        h.segs[i] = t
        h.keys[i] = Line(h, 11, "dim")
    end
    h.keys[1]:SetPoint("TOPLEFT", h.track, "BOTTOMLEFT", 0, -6)
    h.keys[2]:SetPoint("LEFT", h.keys[1], "RIGHT", 14, 0)
    h.keys[3]:SetPoint("LEFT", h.keys[2], "RIGHT", 14, 0)
    return h
end

local function FillHealth(x)
    health.word:SetText(x.word)
    UI.SetTextColor(health.word, x.color)
    UI.FitBits(health.line, x.line)
    local total = x.gold + x.fast + x.slow
    local w = math.max(1, health.track:GetWidth())
    local left = 0
    local parts = { { x.gold, L["Gold"] }, { x.fast, L["Sells fast"] }, { x.slow, L["Slow to sell"] } }
    for i, part in ipairs(parts) do
        local share = total > 0 and part[1] / total or 0
        local seg = health.segs[i]
        seg:ClearAllPoints()
        seg:SetPoint("TOPLEFT", health.track, "TOPLEFT", left, 0)
        seg:SetWidth(math.max(0.01, w * share))
        seg:SetShown(share > 0)
        left = left + w * share
        health.keys[i]:SetText(string.format("%s %d%%", part[2], math.floor(share * 100 + 0.5)))
    end
end

---------------------------------------------------------------------------
-- Build
---------------------------------------------------------------------------
function T.Build(p)
    page = p
    T.bar = UI.GroupBar(p, "invest")
    T.bar:SetPoint("TOPLEFT", 12, -8)
    health = BuildHealth(p)
    T.health = health
    -- the right side: what you hold, the first few (Picks and Raid)
    side = CreateFrame("Frame", nil, p)
    side:SetPoint("TOPRIGHT", health, "BOTTOMRIGHT", 0, -10)
    side:SetPoint("BOTTOM", p, "BOTTOM", 0, 34)
    side:SetWidth(280)
    T.side = side
    side.head = Line(side, 13, "muted")
    side.head:SetPoint("TOPLEFT", 2, -2)
    side.head:SetText(L["Yours"])
    side.all = UI.Button(side, L["All of it"], 10, 20, "default", function() FT.ShowSub("invest", "yours") end)
    side.all:FitText(14)
    side.all:SetPoint("TOPRIGHT", 0, 0)
    side.cards = {}
    for i = 1, 3 do
        local c = CreateFrame("Button", nil, side)
        c.bg = UI.Panel(c, "bg1", "line")
        c.bg:SetAllPoints()
        c.edge = UI.Tex(c, "ARTWORK", "accent", 1)
        c.edge:SetPoint("TOPLEFT")
        c.edge:SetPoint("BOTTOMLEFT")
        c.edge:SetWidth(3)
        c.kind = Line(c, 10, "accent")
        c.kind:SetPoint("TOPLEFT", 12, -9)
        c.title = Line(c, 13, "text")
        c.title:SetPoint("TOPLEFT", 12, -24)
        c.title:SetPoint("RIGHT", -10, 0)
        c.line = UI.Wrap(UI.Text(c, 11, "muted"))
        c.line:SetPoint("TOPLEFT", 12, -42)
        c.line:SetPoint("RIGHT", -10, 0)
        c:SetHeight(96)
        c:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -26 - (i - 1) * 104)
        c:SetPoint("RIGHT", side, "RIGHT")
        c:SetScript("OnClick", function(self) if self.x then OpenItem(self.x.id) end end)
        side.cards[i] = c
    end
    side.none = UI.Wrap(UI.Text(side, 12, "dim"))
    side.none:SetPoint("TOPLEFT", 2, -30)
    side.none:SetPoint("RIGHT")
    side.none:SetText(L["Nothing to say about what you hold: no item is high, low, sliding or piling up."])
    -- the picks
    local left = UI.Panel(p, "bg1", "line")
    T.left = left
    left:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -10)
    left:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -12, 0)
    left.head = Line(left, 15, "accent")
    left.head:SetPoint("TOPLEFT", 12, -10)
    left.sub = Line(left, 11, "dim")
    left.sub:SetPoint("LEFT", left.head, "RIGHT", 10, -1)
    T.filters = UI.Segmented(left, { { "all", L["All"] }, { "low", L["Low risk"] },
        { "leveling", L["Leveling"] }, { "crafting", L["Crafting"] } }, function(v) T.filter = v; T.Refresh() end, 20)
    T.filters:SetPoint("TOPRIGHT", -10, -7)
    T.filters:SetValue("all")
    left.sub:SetPoint("RIGHT", T.filters, "LEFT", -10, 0)
    left.cols = {}
    local x = -12
    for _, c in ipairs(COLS) do
        local h = Line(left, 10, "dim", "RIGHT")
        h:SetPoint("TOPRIGHT", x, -36)
        h:SetWidth(c[3])
        h:SetText(L[c[2]])
        left.cols[#left.cols + 1] = h
        x = x - c[3] - 4
    end
    local nameHead = Line(left, 10, "dim")
    nameHead:SetPoint("TOPLEFT", 12, -36)
    nameHead:SetText(L["Item"])
    left.cols[#left.cols + 1] = nameHead
    local whyHead = Line(left, 10, "dim")
    whyHead:SetPoint("TOPLEFT", 12 + NAME_W + 8, -36)
    whyHead:SetText(L["Why"])
    left.cols[#left.cols + 1] = whyHead
    list = UI.List(left, {
        rowHeight = 30,
        setup = function(row)
            row.icon = UI.Icon(row, 18)
            row.icon:SetPoint("LEFT", 10, 0)
            row.name = Line(row, 12, "text")
            row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.name:SetWidth(NAME_W - 24)
            row.cells = {}
            local cx = -12
            for _, c in ipairs(COLS) do
                local v = Line(row, 12, "text", "RIGHT")
                v:SetPoint("RIGHT", cx, 0)
                v:SetWidth(c[3])
                row.cells[c[1]] = v
                cx = cx - c[3] - 4
            end
            row.why = Line(row, 11, "muted")
            row.why:SetPoint("LEFT", 12 + NAME_W + 8, 0)
            row.why:SetPoint("RIGHT", row.cells.now, "LEFT", -8, 0)
        end,
        update = function(row, x)
            row.icon:SetItem(x.id)
            UI.FitBits(row.name, FT.ItemText(x.id, 30))
            row.cells.now:SetText(FT.Money(x.now, "short"))
            row.cells.usual:SetText(FT.C("up", FT.Money(math.floor(x.usual), "short")))
            row.cells.sold:SetText(FT.Num(math.floor(x.perDay + 0.5)))
            row.cells.vendor:SetText(x.vendor and FT.C("dim", FT.Money(x.vendor, "short")) or FT.C("dim", "-"))
            row.cells.risk:SetText(FT.C(RISK_COLOR[x.risk], L[FT.Invest.RISK_NAMES[x.risk]]))
            row.cells.put:SetText(FT.C("accent", FT.Money(x.put, "gold")))
            UI.FitBits(row.why, x.why or "")
        end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format(L["%s now, usually %s (its last 30 days). %s sell a day."], FT.Money(x.now, "short"),
                FT.Money(math.floor(x.usual), "short"), FT.Num(math.floor(x.perDay + 0.5))), 0.9, 0.9, 0.9, true)
            GameTooltip:AddLine(string.format(L["Put in up to %s: %s of them."], FT.Money(x.put, "short"), FT.Num(x.qty)), 0.87, 0.75, 0.42, true)
            if x.vendor and x.vendor > 0 then
                GameTooltip:AddLine(string.format(L["Worst case, a vendor pays %s for them."], FT.Money(x.vendor * x.qty, "short")), 0.6, 0.64, 0.7, true)
            end
            GameTooltip:AddLine(L["Click: its card."], 0.6, 0.64, 0.7, true)
            GameTooltip:Show()
        end,
        onClick = function(x) OpenItem(x.id) end,
    })
    list:SetPoint("TOPLEFT", 1, -52)
    list:SetPoint("BOTTOMRIGHT", -1, 1)
    -- Yours, the whole list (in the picks' place)
    yoursList = UI.List(p, {
        rowHeight = 50,
        setup = function(row)
            row.kind = Line(row, 10, "accent")
            row.kind:SetPoint("TOPLEFT", 12, -8)
            row.title = Line(row, 13, "text")
            row.title:SetPoint("TOPLEFT", 12, -22)
            row.title:SetPoint("RIGHT", -14, 0)
            row.line = Line(row, 11, "muted")
            row.line:SetPoint("TOPLEFT", 12, -38)
            row.line:SetPoint("RIGHT", -14, 0)
        end,
        update = function(row, y)
            local k = KIND[y.kind]
            row.kind:SetText(FT.C(k[2], L[k[1]]))
            UI.FitBits(row.title, y.title)
            UI.FitBits(row.line, y.line)
        end,
        onEnter = function(row, y)
            UI.TipItem(row, y.id)
            GameTooltip:Show()
        end,
        onClick = function(y) OpenItem(y.id) end,
    })
    yoursList:SetPoint("TOPLEFT", health, "BOTTOMLEFT", 0, -10)
    yoursList:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -12, 34)
    yoursList:SetEmptyText(L["Nothing to say about what you hold: no item is high, low, sliding or piling up."])
    T.yoursList = yoursList
    T.list = list
    T.note = Line(p, 11, "dim")
    T.note:SetPoint("BOTTOMLEFT", 14, 12)
    T.note:SetPoint("RIGHT", -14, 0)
end

---------------------------------------------------------------------------
-- Refresh
---------------------------------------------------------------------------
local function FillSide(yours)
    for i, c in ipairs(side.cards) do
        local y = yours[i]
        c.x = y
        if y then
            local k = KIND[y.kind]
            c.kind:SetText(L[k[1]])
            UI.SetTextColor(c.kind, k[2])
            UI.SetTexColor(c.edge, k[2], 1)
            UI.FitBits(c.title, y.title)
            c.line:SetText(y.line)
            c:Show()
        else
            c:Hide()
        end
    end
    side.none:SetShown(#yours == 0)
    side.all:SetShown(#yours > 3)
end

function T.SetView(view)
    T.view = view == "raid" and "raid" or view == "yours" and "yours" or "picks"
    if page and page:IsVisible() then T.Refresh() end
end

function T.Refresh()
    if not list then return end
    local I = FT.Invest
    local yours = I.Yours()
    FillHealth(I.Health(yours))
    local isYours = T.view == "yours"
    T.left:SetShown(not isYours)
    side:SetShown(not isYours)
    yoursList:SetShown(isYours)
    if isYours then
        yoursList:SetItems(yours, true)
        T.note:SetText(L["Usually = its own price over its last 30 days. Click any of them for its card."])
        return
    end
    FillSide(yours)
    local raid = T.view == "raid"
    T.filters:SetShown(not raid)
    T.left.head:SetText(raid and L["What raiders buy"] or L["Worth investing in"])
    local spare = FT.Spendable()
    T.left.sub:SetText(string.format(L["safest first · sized to your %s free"], FT.Money(spare, "gold")))
    local rows = I.Picks(raid and "raid" or T.filter)
    if rows and spare < I.MIN_SPARE then rows = {} end
    for _, h in ipairs(T.left.cols) do h:SetShown(rows ~= nil and #rows > 0) end
    if not rows then
        list:SetEmptyText(L["Working out the picks..."])
        list:SetItems({}, true)
    else
        if spare < I.MIN_SPARE then
            list:SetEmptyText(string.format(L["Under %s free, Wolf keeps your gold for repairs, training and the next level."], FT.Money(I.MIN_SPARE, "gold")))
        else
            list:SetEmptyText(raid and L["Nothing raiders buy is under its usual price right now."]
                or L["Nothing's under its usual price and selling well right now."])
        end
        list:SetItems(rows, true)
    end
    T.note:SetText(L["Usually = its own price over its last 30 days. Vendor = what a vendor pays for one. No price predictions."])
end
T.OnShow = T.Refresh

FT.On("FT_INVEST_READY", function() if page and page:IsVisible() then T.Refresh() end end)
FT.On("FT_INVENTORY_CHANGED", function() if page and page:IsVisible() then FT.Debounce("investPage", 1, T.Refresh) end end)
FT.On("FT_PRICES_CHANGED", function() if page and page:IsVisible() then FT.Debounce("investPage", 1, T.Refresh) end end)
