-- Wolf: an item's price line for the charts, and the small texts the Market page shares (how old a price is, what
-- to know first, the Wowhead button). (v0.42: one clean line, no Pro chart; v0.52: the item's own window is gone -
-- an item opens on the Market page.)
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local D = {}
FT.Detail = D

---------------------------------------------------------------------------
-- The price line
---------------------------------------------------------------------------
-- the line's range: 7D (a point every 4 hours, when the item is tracked hourly), 30D or 90D (a point a day)
UI.RANGES = { { "7D", L["7D"] }, { "30D", L["30D"] }, { "90D", L["90D"] } }
local RANGE_DAYS = { ["7D"] = 7, ["30D"] = 30, ["90D"] = 90 }

-- the newest `keep` of a list of candles
local function Last(candles, keep)
    local out = {}
    for i = math.max(1, #candles - keep + 1), #candles do out[#out + 1] = candles[i] end
    return out
end

-- (v0.61) your own buys and sales of the item from `since` on (the deals journal: the auction house's mail)
local function YourTrades(id, since)
    local trades = {}
    if not (FT.Journal and since) then return trades end
    for _, e in ipairs(FT.Journal.Events() or {}) do
        local trade = (e.k == "B" or e.k == "S") and (e.q or 0) > 0
        if trade and e.id == id and e.t >= since then
            trades[#trades + 1] = { t = e.t, unit = e.v / e.q, q = e.q, buy = e.k == "B" }
        end
    end
    return trades
end

-- the chart data of an item's price (the range chosen on the Market page)
function UI.PriceChartData(id)
    local days = RANGE_DAYS[FT.S.chartRange] or 30
    local candles, hourly = nil, false
    if days == 7 then
        candles = FT.Hist.Series(id, "4H")
        hourly = #candles >= 6
    end
    if not hourly then candles = FT.Hist.Series(id, "1D") end
    local shown = Last(candles, hourly and days * 6 or days)
    return {
        candles = shown, mode = "line", title = L["Price"], hourly = hourly, defaultCount = #shown,
        fmt = function(c) return FT.Money(c, "short") end,
        trades = YourTrades(id, shown[1] and shown[1].t - 86400),
        emptyTitle = L["No price history"],
        emptyBody = L["No prices for it yet: scan My items or run a full scan at the auction house."],
    }
end

---------------------------------------------------------------------------
-- Small texts
---------------------------------------------------------------------------
-- where the price comes from and how old it is; "live" while the auction house keeps it fresh
function UI.PriceAgeText(id, s)
    if not (s and s.t) then return "" end
    local from = FT.Scanner.LiveOn(id) and FT.C("up", L["live"]) or FT.SourceName(s.source)
    return from .. " || " .. FT.Ago(s.t)
end

-- what to know first, before the item's name line: a price jump or a fast fall, then the market's own risks (a
-- fall since the last check, a flooded market, more sellers than usual)
function UI.RiskHead(s)
    local head = {}
    if s.spike then
        head[1] = FT.C("accent", L["price jump (buyout?): fair %s"]:format(FT.Money(s.fair, "short")))
    elseif s.falling then
        head[1] = FT.C("down", L["falling fast: %s, fair %s"]:format(FT.Pct(s.price / s.fair - 1, true), FT.Money(s.fair, "short")))
    end
    for _, note in ipairs(FT.An.RiskNotes(s)) do head[#head + 1] = FT.C("down", note) end
    return head
end

-- on a chart's top bar, at the right: the item's Wowhead page (it was More: the item window, which showed nothing
-- new)
function UI.MoreButton(chart, getID)
    local b = UI.Button(chart, L["Wowhead"], 10, 18, "default", function()
        local id = getID()
        if id then FT.Farm.Wowhead(id) end
    end)
    b.label:SetFont(UI.FONT, UI.Size(11), "")
    b:FitText(14)
    b:SetPoint("TOPRIGHT", -3, -2)
    b:SetFrameLevel(chart:GetFrameLevel() + 14)
    b:SetTip(L["Wowhead"], L["Its page on Wowhead (WoW Forever): a link to copy into your browser."])
    return b
end

---------------------------------------------------------------------------
-- An item, opened: on the Market page. (The old window's calls stay, doing nothing: no item windows are open.)
---------------------------------------------------------------------------
function FT.ShowDetail(id)
    if id then FT.OpenItem(id) end
end
FT.ShowItemWindow = FT.ShowDetail
function D.Items() return nil end
function D.Refresh() end
function D.Rescale() end
