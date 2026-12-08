-- Wolf: the price chart. Candles, or a line with a soft fill (a profit line: around zero, green over and red under),
-- lines over it (moving averages, a cost), your buys and sales as B and S marks, a panel under it (listed quantity
-- or profit), a dashed last-price line with its tag on the axis, a crosshair with the values under it, mouse-wheel
-- zoom and drag to look back in time.
--
-- UI.Chart(parent) makes one; chart:SetData(data) draws it. What data can say:
--   candles    { { t, o, h, l, c, v }, ... }, oldest first (UI.LineCandles makes them from plain values)
--   mode       "line", or nil for candles; a line with centerZero is a profit line (floorZero: never under zero)
--   overlays   { { values = { [i] = v }, color, width, alpha, label }, ... }
--   trades     { { t, unit, q, buy }, ... }
--   lower      "volume" (the candles' v), or { values = { [i] = v } } - with lowerRatio, lowerLabel, lowerFmt
--   baseline   a dashed reference (zero profit, break-even); tagColor, lineColor; fmt (a value's words);
--   title, emptyTitle, emptyBody, defaultCount (how many candles show at first), hourly (times, not dates)
--
-- Drawing is one pass a change: every piece comes from a pool, the pools start over, and what wasn't used again
-- is hidden at the end.
local ADDON, FT = ...
local UI = FT.UI
local C = UI.C
local L = FT.L

-- (v0.66) your buys and sales: easy to read on every look's dark plot
local TRADE_BUY, TRADE_SELL = { 0.20, 0.82, 0.38 }, { 0.92, 0.27, 0.27 }
local ROUND = FT.MEDIA .. "round.tga"
local TIME_H, LEGEND_H = 18, 22 -- the dates' strip under the chart; the header line over it
local DAY = 86400

---------------------------------------------------------------------------
-- Numbers and times
---------------------------------------------------------------------------
-- a round step that cuts a span in about four: 1, 2 or 5 times a power of ten
local NICE = { { 1.5, 1 }, { 3, 2 }, { 7, 5 } }
local function NiceStep(span)
    if span <= 0 then return 1 end
    local power = 10 ^ math.floor(math.log10(span))
    local lead = span / power
    for _, n in ipairs(NICE) do
        if lead < n[1] then return n[2] * power end
    end
    return 10 * power
end

-- a value in the chart's own words (gold by default), never "-0"
local function Fmt(d, v)
    local text = (d.fmt or FT.GoldNumber)(v)
    if type(text) ~= "string" then return text end
    return (text:gsub("^%-(0[%.,]?0*)$", "%1"))
end

-- dates the American way: 11/25/26, 11/25 3 pm
local function Hour(t) return (date("%I %p", t):gsub("^0", ""):lower()) end
local function TimeText(d, t)
    if not t then return "" end
    if d.hourly then return date("%m/%d", t) .. " " .. FT.TimeOfDay(t):gsub("^%a+ ", "") end
    return date("%m/%d/%y", t)
end

-- the last candle of first..last at or before t (nil: before them all)
local function CandleAt(candles, first, last, t)
    local at
    for i = first, last do
        if candles[i].t > t then break end
        at = i
    end
    return at
end

-- (v0.61) your buys and sales in view, each on its candle (the newest one takes those up to two days after it);
-- (v0.66) the buys of one candle are one mark - their count, their average price - and the sales too. Also the
-- lowest and highest price traded, for the chart's range.
local function TradesInView(d, candles, first, last)
    local marks, byKey = {}, {}
    local lo, hi
    for _, tr in ipairs(d.trades or {}) do
        local i = CandleAt(candles, first, last, tr.t)
        if i and (i < last or tr.t - candles[last].t < 2 * DAY) then
            local key = i .. (tr.buy and "b" or "s")
            local m = byKey[key]
            if m then
                local q = m.tr.q + tr.q
                m.tr.unit = (m.tr.unit * m.tr.q + tr.unit * tr.q) / q
                m.tr.q = q
            else
                m = { i = i, tr = { t = tr.t, unit = tr.unit, q = tr.q, buy = tr.buy } }
                byKey[key] = m
                marks[#marks + 1] = m
            end
            lo, hi = math.min(lo or tr.unit, tr.unit), math.max(hi or tr.unit, tr.unit)
        end
    end
    return marks, lo, hi
end

-- the width of a candle's body in a slot: two thirds of it, odd so it centres on its 1px wick
local function BodyWidth(slot)
    local bw = math.max(1, math.floor(slot * 0.66))
    if bw > 2 and bw % 2 == 0 then bw = bw - 1 end
    return bw
end

-- a segment of a profit line, cut where it crosses zero: each piece { x1, v1, x2, v2 } wholly on one side
local function SplitAtZero(x1, v1, x2, v2)
    if (v1 >= 0) == (v2 >= 0) or v1 == v2 then return { { x1, v1, x2, v2 } } end
    local xm = x1 + (x2 - x1) * (v1 / (v1 - v2))
    return { { x1, v1, xm, 0 }, { xm, 0, x2, v2 } }
end

---------------------------------------------------------------------------
-- Drawing with pooled textures
---------------------------------------------------------------------------
-- a texture as a plain coloured fill
local function Solid(t, color, alpha)
    t:SetVertexColor(1, 1, 1, 1) -- (a pooled texture may have been a tinted dot)
    t:SetColorTexture(UI.RGBA(color, alpha))
    return t
end

-- a texture's `point` at (x, y) from the frame's bottom left, w x h
local function Box(t, frame, point, x, y, w, h)
    t:ClearAllPoints()
    t:SetPoint(point, frame, "BOTTOMLEFT", x, y)
    t:SetSize(w, h)
    t:Show()
    return t
end

-- a 1px rule between two of the frame's corners, moved by (x, y): across when they share a side's name
-- (BOTTOMLEFT, BOTTOMRIGHT), else down (BOTTOMLEFT, TOPLEFT)
local function Rule(t, frame, a, b, x, y)
    t:ClearAllPoints()
    t:SetPoint(a, frame, a, x, y)
    t:SetPoint(b, frame, b, x, y)
    if a:sub(1, 3) == b:sub(1, 3) then t:SetHeight(1) else t:SetWidth(1) end
    t:Show()
    return t
end

-- (no shadow: at this size it doubles the letters and looks blurry)
local function Crisp(fs)
    fs:SetShadowOffset(0, 0)
    return fs
end

-- a number on a small rounded plate: the price tag on the axis, the crosshair's two tags, the high and the low
local function Plate(parent, level, color, alpha, textColor)
    local p = CreateFrame("Frame", nil, parent)
    p:SetFrameLevel(level)
    p.bg = UI.RoundTex(p, "BACKGROUND", color, alpha)
    p.bg:SetAllPoints()
    p.text = Crisp(UI.Text(p, 11, textColor, "CENTER"))
    p.text:SetPoint("CENTER")
    return p
end

-- (v0.66) a buy or a sale: its letter on a round badge, a dot on the exact point and a hairline between
local function TradeMark(parent, level)
    local m = CreateFrame("Frame", nil, parent)
    m:SetFrameLevel(level)
    m:SetSize(17, 17)
    m.bg = m:CreateTexture(nil, "ARTWORK")
    m.bg:SetAllPoints()
    m.bg:SetTexture(ROUND)
    m.text = Crisp(UI.Text(m, 10, "text", "CENTER"))
    m.text:SetPoint("CENTER")
    m.pin = m:CreateTexture(nil, "OVERLAY")
    m.pin:SetTexture(ROUND)
    m.pin:SetSize(6, 6)
    m.stem = m:CreateTexture(nil, "BORDER")
    m.stem:SetWidth(1)
    return m
end

---------------------------------------------------------------------------
-- The chart
---------------------------------------------------------------------------
local Chart = {}

-- what a chart's data draws: "profit" (a line around zero), "line" or "candles"
local function KindOf(d)
    if not d or d.mode ~= "line" then return "candles" end
    return d.centerZero and "profit" or "line"
end

-- the plot (prices), the panel under it, and the mouse's layer over both
function Chart:Layout()
    local d = self.data
    local hasLower = d and d.lower ~= nil
    local lowerH = hasLower and math.floor(self:GetHeight() * (d.lowerRatio or 0.2)) or 0
    local axis = self.axisW
    self.plot:ClearAllPoints()
    self.plot:SetPoint("TOPLEFT", 0, -LEGEND_H)
    self.plot:SetPoint("BOTTOMRIGHT", -axis, TIME_H + lowerH + (hasLower and 4 or 0))
    self.lower:ClearAllPoints()
    self.lower:SetPoint("BOTTOMLEFT", 0, TIME_H)
    self.lower:SetPoint("BOTTOMRIGHT", -axis, TIME_H)
    self.lower:SetHeight(math.max(1, lowerH))
    self.lower:SetShown(hasLower)
    self.mouse:ClearAllPoints()
    self.mouse:SetPoint("TOPLEFT", self.plot, "TOPLEFT")
    self.mouse:SetPoint("BOTTOMRIGHT", -axis, TIME_H)
end

-- new data (keepView: the same zoom and place in time, for the same item's fresher prices)
function Chart:SetData(data, keepView)
    self.data = data
    self.kind = KindOf(data)
    self.overlays = data and data.overlays or {}
    if not keepView then self.count, self.offset = nil, 0 end
    self.hoverIndex = nil
    self:Layout()
    self:Render()
end

function Chart:Clear(title, body)
    self:SetData({ candles = {}, emptyTitle = title, emptyBody = body })
end

-- which candles show: `count` of them (90 by default, 5 at least) ending `offset` before the newest
function Chart:Window(n, default)
    local count = self.count or math.min(n, default or 90)
    self.count = math.min(n, math.max(count, 5))
    self.offset = math.max(0, math.min(self.offset or 0, n - self.count))
    self.last = n - self.offset
    self.first = self.last - self.count + 1
end

-- The price range: the visible candles' highs and lows, the overlays' values and your trades' prices, with room
-- above and below - or zero in the middle for a profit line (the same room for profit and loss). X and Y: a
-- candle's middle and a value's height in the plot.
function Chart:Scale(d, candles, tradeLo, tradeHi)
    local lo, hi = tradeLo or math.huge, tradeHi or -math.huge
    for i = self.first, self.last do
        lo, hi = math.min(lo, candles[i].l), math.max(hi, candles[i].h)
        for _, ov in ipairs(self.overlays) do
            local v = ov.values[i]
            if v then lo, hi = math.min(lo, v), math.max(hi, v) end
        end
    end
    if d.centerZero then
        local reach = math.max(math.abs(lo), math.abs(hi))
        if reach <= 0 then reach = 1 end
        lo, hi = -reach * 1.15, reach * 1.15
    else
        if hi <= lo then
            local widen = lo ~= 0 and math.abs(lo) * 0.05 or 1
            lo, hi = lo - widen, hi + widen
        end
        local pad = (hi - lo) * 0.08
        lo, hi = lo - pad, hi + pad
        if d.floorZero then lo = math.max(lo, 0) end
    end
    self.lo, self.hi = lo, hi
    local H, first = self.plot:GetHeight(), self.first
    local slot = self.plot:GetWidth() / self.count
    self.slot = slot
    self.Y = function(v) return (v - lo) / (hi - lo) * H end
    self.X = function(i) return (i - first + 0.5) * slot end
end

-- The price grid and its labels in the axis, right-aligned to the chart's edge (a long number never runs past
-- it). Labels keep their own height apart at any text size, and none sits where the last price's tag is.
function Chart:PriceGrid(d, lastPrice)
    local lo, hi, Y = self.lo, self.hi, self.Y
    local tagY = lastPrice >= lo and lastPrice <= hi and Y(lastPrice) or nil
    local apart = math.ceil(UI.Size(11) * 1.2) + 2
    local fromTag = 9 + apart / 2
    local faint = self.kind == "line" and 0.3 or 0.6
    local step = NiceStep((hi - lo) / 4)
    local start = math.ceil(lo / step) * step
    local prevY
    for k = 0, 11 do
        local g = start + k * step
        if g > hi then break end
        if math.abs(g) < step * 1e-6 then g = 0 end -- (never "-0")
        local y = Y(g)
        Rule(Solid(self.grid:Get(), "line", faint), self.plot, "BOTTOMLEFT", "BOTTOMRIGHT", 0, y)
        local nearTag = tagY and math.abs(y - tagY) < fromTag
        local nearLast = prevY and math.abs(y - prevY) < apart
        if not (nearTag or nearLast) then
            prevY = y
            local fs = self.ylabels:Get()
            fs:ClearAllPoints()
            fs:SetPoint("RIGHT", self.plot, "BOTTOMRIGHT", self.axisW - 4, y)
            fs:SetJustifyH("RIGHT")
            fs:SetText(Fmt(d, g))
            fs:Show()
        end
    end
end

-- (v0.52) as many dates as fit the width at this text size (six at most), never two over each other or past the
-- chart's edges; a faint line up from each (not on the simple line: its dates are enough)
function Chart:TimeAxis(d, candles)
    local first, last, X = self.first, self.last, self.X
    local width = (self:GetWidth() or self.plot:GetWidth()) - self.axisW
    local probe = self.tlabels:Get()
    probe:SetText(d.hourly and "12a" or "11/28")
    local each = (probe:GetStringWidth() or 30) + 14
    probe:Hide()
    local fit = math.max(2, math.min(6, math.floor(width / each)))
    local every = math.max(1, math.ceil(self.count / fit))
    local simpleLine = self.kind == "line"
    local placed = {}
    -- (from the oldest that falls on the step, so the newest always has a date)
    for i = last - math.floor((last - first) / every) * every, last, every do
        local x = X(i)
        if not simpleLine then
            Rule(Solid(self.grid:Get(), "line", 0.35), self.plot, "BOTTOMLEFT", "TOPLEFT", x, 0)
        end
        local fs = self.tlabels:Get()
        fs:SetText(d.hourly and Hour(candles[i].t) or date("%m/%d", candles[i].t))
        local half = (fs:GetStringWidth() or 0) / 2 + 2
        local at = math.max(half, math.min(width - half, x))
        local clash = false
        for _, p in ipairs(placed) do clash = clash or math.abs(p - at) < half * 2 + 4 end
        if clash then
            fs:Hide()
        else
            placed[#placed + 1] = at
            fs:ClearAllPoints()
            fs:SetPoint("CENTER", self, "BOTTOMLEFT", at, TIME_H / 2)
            fs:Show()
        end
    end
end

-- a soft fill between a segment (x1, y1)-(x2, y2) and the base height, in columns `colW` wide: strongest at the
-- line, faint at the base, on either side of it
function Chart:Shade(x1, y1, x2, y2, colW, base, color, faint, strong)
    local span = math.max(0.001, x2 - x1)
    local px = x1
    while px < x2 do
        local w = math.min(colW, x2 - px)
        local y = y1 + (y2 - y1) * ((px + w / 2 - x1) / span)
        local h = math.abs(y - base)
        if h > 1 then
            local f = self.fills:Get()
            if y >= base then
                UI.Gradient(f, "VERTICAL", color, faint, strong)
            else
                UI.Gradient(f, "VERTICAL", color, strong, faint)
            end
            Box(f, self.plot, "BOTTOMLEFT", px, math.min(y, base), w, h)
        end
        px = px + w
    end
end

-- one point drawn alone (a chart of a single day)
function Chart:Point(i, v, color, size)
    Box(Solid(self.rects:Get(), color, 1), self.plot, "CENTER", self.X(i), self.Y(v), size, size)
end

-- a profit line: the zero line, the line green over it and red under (cut where it crosses), each side shaded
function Chart:ProfitLine(_, candles)
    local X, Y, first, last = self.X, self.Y, self.first, self.last
    local y0 = Y(0)
    Rule(Solid(self.grid:Get(), "muted", 0.85), self.plot, "BOTTOMLEFT", "BOTTOMRIGHT", 0, y0)
    if self.count == 1 then
        local v = candles[first].c
        self:Point(first, v, v >= 0 and "up" or "down", 5)
    end
    for i = first, last - 1 do
        for _, piece in ipairs(SplitAtZero(X(i), candles[i].c, X(i + 1), candles[i + 1].c)) do
            local x1, v1, x2, v2 = piece[1], piece[2], piece[3], piece[4]
            local color = UI.Color((v1 + v2) >= 0 and "up" or "down")
            self.lines:Get():Place(x1, Y(v1), x2, Y(v2), 1.8, color, 1)
            self:Shade(x1, Y(v1), x2, Y(v2), 3, y0, color, 0.03, 0.26)
        end
    end
end

-- The high and the low of what's shown: a dot on each and its number on a plate - over the high and under the low,
-- or the other way where there's no room (the title over the plot, the dates under it), always wholly inside
function Chart:HighLow(d, candles, color)
    local hiI, loI = self.first, self.first
    for i = self.first, self.last do
        if candles[i].c > candles[hiI].c then hiI = i end
        if candles[i].c < candles[loI].c then loI = i end
    end
    if self.count < 3 or hiI == loI then return end
    local W, H = self.plot:GetWidth(), self.plot:GetHeight()
    for _, spot in ipairs({ { hiI, "H", 1 }, { loI, "L", -1 } }) do
        local i, word, side = spot[1], spot[2], spot[3]
        local x, y = self.X(i), self.Y(candles[i].c)
        if side < 0 and y < 20 then side = 1 elseif side > 0 and y > H - 20 then side = -1 end
        local dot = self.rects:Get()
        dot:SetTexture(ROUND)
        dot:SetVertexColor(color[1], color[2], color[3], 0.9)
        Box(dot, self.plot, "CENTER", x, y, 6, 6)
        local plate = self.marks:Get()
        plate.text:SetText(FT.C("muted", word .. " ") .. Fmt(d, candles[i].c))
        local pw = math.ceil((plate.text:GetStringWidth() or 60) + 10)
        plate:SetSize(pw, UI.Size(11) + 6)
        plate:ClearAllPoints()
        plate:SetPoint(side > 0 and "BOTTOM" or "TOP", self.plot, "BOTTOMLEFT",
            math.max(pw / 2 + 1, math.min(W - pw / 2 - 1, x)), y + side * 7)
        plate:Show()
    end
end

-- a price line: rising green, falling red (or its own colour), a glow under it and a soft fill down to the axis
function Chart:PriceLine(d, candles)
    local X, Y, first, last = self.X, self.Y, self.first, self.last
    local color = UI.Color(d.lineColor or ((candles[last].c >= candles[first].c) and "up" or "down"))
    if self.count == 1 then self:Point(first, candles[first].c, color, 4) end
    for i = first, last - 1 do
        local x1, y1 = X(i), Y(candles[i].c)
        local x2, y2 = X(i + 1), Y(candles[i + 1].c)
        self.lines:Get():Place(x1, y1, x2, y2, 5, color, 0.14) -- (the glow)
        self.lines:Get():Place(x1, y1, x2, y2, 2, color, 1)
        self:Shade(x1, y1, x2, y2, 2, 0, color, 0, 0.24)
    end
    self:HighLow(d, candles, color)
end

-- candles: green when it closed at or over its open, red under; the wick from the low to the high
function Chart:Candles(_, candles, bw)
    local X, Y = self.X, self.Y
    for i = self.first, self.last do
        local c = candles[i]
        local color = c.c >= c.o and "up" or "down"
        local x = math.floor(X(i))
        Box(Solid(self.rects:Get(), color, 1), self.plot, "BOTTOMLEFT", x, Y(c.l), 1, math.max(1, Y(c.h) - Y(c.l)))
        local top, bottom = Y(math.max(c.o, c.c)), Y(math.min(c.o, c.c))
        Box(Solid(self.rects:Get(), color, 1), self.plot, "BOTTOMLEFT", x - (bw - 1) / 2, bottom, bw, math.max(1, top - bottom))
    end
end

-- lines over the chart (moving averages, a cost), through every two neighbouring values it has
function Chart:Overlays()
    local X, Y = self.X, self.Y
    for _, ov in ipairs(self.overlays) do
        local v, color = ov.values, UI.Color(ov.color)
        for i = self.first + 1, self.last do
            local a, b = v[i - 1], v[i]
            if a and b then self.lines:Get():Place(X(i - 1), Y(a), X(i), Y(b), ov.width or 1.2, color, ov.alpha or 0.95) end
        end
    end
end

-- (v0.66) your buys and sales: a green B under the point, a red S over it (where there's no room, the other side),
-- placed in its candle's slot by the time of day it happened
function Chart:TradeMarks(candles)
    local W, H = self.plot:GetWidth(), self.plot:GetHeight()
    for _, mark in ipairs(self.tradeAt) do
        local i, tr = mark.i, mark.tr
        local here, nextOne = candles[i], candles[i + 1]
        local along = 0
        if nextOne and nextOne.t > here.t then along = math.min(1, (tr.t - here.t) / (nextOne.t - here.t)) end
        local px, py = self.X(i) + along * self.slot, self.Y(tr.unit)
        local color = tr.buy and TRADE_BUY or TRADE_SELL
        local side = tr.buy and -1 or 1
        if side < 0 and py < 30 then side = 1 elseif side > 0 and py > H - 30 then side = -1 end
        local m = self.trademarks:Get()
        m.bg:SetVertexColor(UI.RGBA(color))
        m.pin:SetVertexColor(UI.RGBA(color))
        m.stem:SetColorTexture(UI.RGBA(color, 0.8))
        m.text:SetText("|cffffffff" .. (tr.buy and "B" or "S") .. "|r")
        m:ClearAllPoints()
        m:SetPoint("CENTER", self.plot, "BOTTOMLEFT", math.max(10, math.min(W - 10, px)), py + side * 18)
        m.pin:ClearAllPoints()
        m.pin:SetPoint("CENTER", self.plot, "BOTTOMLEFT", px, py)
        m.stem:ClearAllPoints()
        m.stem:SetPoint(side > 0 and "BOTTOM" or "TOP", self.plot, "BOTTOMLEFT", px, py + side * 3)
        m.stem:SetHeight(9)
        m:Show()
    end
end

-- a dashed line across the plot from x on: `dash` long every `every` pixels
function Chart:Dashes(y, x, dash, every, color, alpha)
    local W = self.plot:GetWidth()
    while x < W do
        Box(Solid(self.dashes:Get(), color, alpha), self.plot, "BOTTOMLEFT", x, y, math.min(dash, W - x), 1)
        x = x + every
    end
end

-- the newest price: a dashed line at it (not on the simple line, whose end shows it) and its tag on the axis, in
-- the colour of its last move (or of its side of zero)
function Chart:LastPrice(d, candles, n)
    local price = candles[n].c
    if price < self.lo or price > self.hi then
        self.tag:Hide()
        return
    end
    local up
    if d.centerZero then
        up = price >= 0
    elseif self.kind == "line" and n >= 2 then
        up = price >= candles[n - 1].c
    else
        up = n < 2 or price >= candles[n].o
    end
    local color = UI.Color(d.tagColor or (up and "up" or "down"))
    local y = self.Y(price)
    if self.kind ~= "line" then self:Dashes(y, 0, 4, 7, color, 0.7) end
    self.tag.bg:SetColorTexture(UI.RGBA(color))
    self.tag.text:SetText(Fmt(d, price))
    self.tag:ClearAllPoints()
    self.tag:SetPoint("LEFT", self.plot, "BOTTOMRIGHT", 1, y)
    self.tag:Show()
end

-- The panel under the chart: a bar a candle - its listed quantity (volume: coloured like its candle) or its own
-- value (green over zero, red under; zero in the middle when any is under)
function Chart:LowerPanel(d, candles, bw)
    local values, signed, most = {}, false, 0
    for i = self.first, self.last do
        local v
        if d.lower == "volume" then v = candles[i].v else v = d.lower.values[i] end
        values[i] = v
        if v then
            signed = signed or v < 0
            most = math.max(most, math.abs(v))
        end
    end
    self.lowerValues = values
    Rule(Solid(self.lgrid:Get(), "line", 0.6), self.lower, "TOPLEFT", "TOPRIGHT", 0, 0)
    if most == 0 then return end
    local LH = self.lower:GetHeight()
    local base = signed and LH / 2 or 0
    local reach = signed and (LH / 2 - 2) or (LH - 12)
    for i = self.first, self.last do
        local v = values[i]
        if v and v ~= 0 then
            local h = math.max(1, math.abs(v) / most * reach)
            local up
            if d.lower == "volume" then up = candles[i].c >= candles[i].o else up = v >= 0 end
            local bar = Solid(self.bars:Get(), up and "up" or "down", 0.45)
            Box(bar, self.lower, "BOTTOMLEFT", math.floor(self.X(i)) - (bw - 1) / 2, v >= 0 and base or (base - h), bw, h)
        end
    end
end

-- nothing to draw (no candles, or no room yet): the empty state when there's no data, the rest cleared
-- each kind's drawing
local DRAW = { profit = "ProfitLine", line = "PriceLine", candles = "Candles" }

function Chart:Blank(d, n)
    self.empty:Set(d.emptyTitle or L["No data"], d.emptyBody or "")
    self.empty:SetShown(n == 0)
    self.legend:SetText("")
    self.legendMA:SetText("")
    self:FitHead()
    self.lowerText:SetText("")
    self.tag:Hide()
end

function Chart:Render()
    for _, pool in ipairs(self.pools) do pool:Reset() end
    local d = self.data or {}
    local candles = d.candles or {}
    local n = #candles
    self.title:SetText(d.title or "")
    local drawn = n > 0 and self.plot:GetWidth() > 10 and self.plot:GetHeight() > 10
    if not drawn then
        self:Blank(d, n)
    else
        self.empty:Hide()
        self:Window(n, d.defaultCount)
        local tradeLo, tradeHi
        self.tradeAt, tradeLo, tradeHi = TradesInView(d, candles, self.first, self.last)
        self:Scale(d, candles, tradeLo, tradeHi)
        self:PriceGrid(d, candles[n].c)
        self:TimeAxis(d, candles)
        local bw = BodyWidth(self.slot)
        self[DRAW[self.kind]](self, d, candles, bw)
        self:Overlays()
        self:TradeMarks(candles)
        if d.baseline and d.baseline > self.lo and d.baseline < self.hi then
            self:Dashes(self.Y(d.baseline), 0, 2, 5, "muted", 0.5)
        end
        self:LastPrice(d, candles, n)
        if d.lower then self:LowerPanel(d, candles, bw) end
    end
    for _, pool in ipairs(self.pools) do pool:HideRest() end
    if drawn then self:UpdateLegend(self.hoverIndex or self.last) end
end

-- The header line for one candle: its time and values (open, high, low, close - or the one value of a line), what
-- the lines over it read there, and your buys and sales of that candle; the panel's value under it
function Chart:UpdateLegend(i)
    local d = self.data
    local c = d and d.candles and d.candles[i]
    if not c then return end
    local prev = d.candles[i - 1]
    local change = prev and prev.c > 0 and (c.c / prev.c - 1) or nil
    local when = FT.C("muted", TimeText(d, c.t))
    local function V(v) return FT.C("text", Fmt(d, v)) end
    local function Pair(letter, v) return FT.C("dim", letter .. " ") .. V(v) end
    local values
    if self.kind == "profit" then
        values = FT.C(c.c >= 0 and "up" or "down", Fmt(d, c.c))
    elseif self.kind == "line" then
        values = V(c.c) .. "  " .. FT.Pct(change)
    else
        values = table.concat({ Pair("O", c.o), Pair("H", c.h), Pair("L", c.l), Pair("C", c.c), FT.Pct(change) }, "  ")
    end
    self.legend:SetText(when .. "   " .. values)

    local parts = {}
    for _, ov in ipairs(self.overlays) do
        local v = ov.values[i]
        if v and ov.label then
            parts[#parts + 1] = "|cff" .. UI.Hex(UI.Color(ov.color)) .. ov.label .. " " .. Fmt(d, v) .. "|r"
        end
    end
    -- (v0.61) your buys and sales on that day
    for _, mark in ipairs(self.tradeAt or {}) do
        if mark.i == i then
            local tr = mark.tr
            local words = tr.buy and L["you bought %s at %s"] or L["you sold %s at %s"]
            parts[#parts + 1] = FT.C(tr.buy and "up" or "down", words:format(FT.Num(tr.q), FT.Money(math.floor(tr.unit), "short")))
        end
    end
    self.legendMA:SetText(table.concat(parts, "   "))
    self:FitHead()

    if not d.lower then return end
    local v = self.lowerValues and self.lowerValues[i]
    local text = "—"
    if v ~= nil then text = d.lower == "volume" and FT.Num(v) or (d.lowerFmt or FT.Money)(v) end
    self.lowerText:SetText((d.lowerLabel or "") .. "  " .. text)
end

-- The header line - the title, then the values under the mouse - in the chart's width: what doesn't fit is cut
-- ("..."), the lines' values go first
function Chart:FitHead()
    local w = self:GetWidth()
    if not w or w <= 0 then return end
    local avail = w - 16
    self.title:SetWidth(0)
    local titleW = self.title:GetStringWidth()
    if titleW > avail then self.title:SetWidth(avail) end
    local room = avail - math.min(titleW, avail) - 10
    self.legend:SetWidth(0)
    local legendW = self.legend:GetStringWidth()
    local extra = self.legendMA:GetText() or ""
    local extraW = extra ~= "" and 14 + self.legendMA:GetStringWidth() or 0
    if legendW + extraW <= room then
        self.legendMA:SetShown(extra ~= "")
        return
    end
    self.legendMA:Hide()
    if legendW > room then self.legend:SetWidth(math.max(1, room)) end
end

---------------------------------------------------------------------------
-- The mouse: a crosshair with the time and the price under it, wheel to zoom, drag to look back
---------------------------------------------------------------------------
-- the cursor's place in the plot, from its bottom left
function Chart:Cursor()
    local x, y = GetCursorPosition()
    local s = self.plot:GetEffectiveScale()
    return x / s - (self.plot:GetLeft() or 0), y / s - (self.plot:GetBottom() or 0)
end

-- dragged: the view moves by whole candles, as far as the oldest and the newest
function Chart:Drag(px)
    local n = #self.data.candles
    local moved = math.floor((px - self.dragX) / self.slot + 0.5)
    local offset = math.max(0, math.min(self.dragOffset + moved, n - self.count))
    if offset == self.offset then return end
    self.offset = offset
    self:Render()
end

function Chart:HideCrosshair()
    for _, part in ipairs({ self.cx, self.cy, self.cyTag, self.cxTag, self.hdot }) do part:Hide() end
end

-- the crosshair on candle i: a line up through it with its time under the chart; on the simple line a dot on
-- the point, else a line across at the cursor with its price on the axis
function Chart:Crosshair(i, py)
    local d = self.data
    local x = self.X(i)
    self.cx:ClearAllPoints()
    self.cx:SetPoint("TOP", self.plot, "TOPLEFT", x, 0)
    self.cx:SetPoint("BOTTOM", self, "BOTTOMLEFT", x, TIME_H)
    self.cx:Show()
    self.cxTag.text:SetText(TimeText(d, d.candles[i].t))
    self.cxTag:SetWidth(self.cxTag.text:GetStringWidth() + 12)
    self.cxTag:ClearAllPoints()
    self.cxTag:SetPoint("CENTER", self, "BOTTOMLEFT", x, TIME_H / 2)
    self.cxTag:Show()
    local H = self.plot:GetHeight()
    local simple = self.kind == "line"
    self.hdot:SetShown(simple)
    if simple then
        local rising = d.candles[self.last].c >= d.candles[self.first].c
        self.hdot:ClearAllPoints()
        self.hdot:SetPoint("CENTER", self.plot, "BOTTOMLEFT", x, self.Y(d.candles[i].c))
        UI.SetTexColor(self.hdot, rising and "up" or "down", 1)
    end
    local across = not simple and py >= 0 and py <= H
    self.cy:SetShown(across)
    self.cyTag:SetShown(across)
    if not across then return end
    Rule(self.cy, self.plot, "BOTTOMLEFT", "BOTTOMRIGHT", 0, py)
    self.cyTag.text:SetText(Fmt(d, self.lo + py / H * (self.hi - self.lo)))
    self.cyTag:ClearAllPoints()
    self.cyTag:SetPoint("LEFT", self.plot, "BOTTOMRIGHT", 1, py)
end

-- each frame the mouse is over the plot
function Chart:Hover()
    local d = self.data
    if not (d and self.first and self.slot) or #d.candles == 0 then return end
    local px, py = self:Cursor()
    if self.dragging then self:Drag(px) end
    local i = math.max(self.first, math.min(self.last, self.first + math.floor(px / self.slot)))
    self:Crosshair(i, py)
    if self.hoverIndex == i then return end
    self.hoverIndex = i
    self:UpdateLegend(i)
    if self.onHover then self.onHover(i, d.candles[i]) end
end

function Chart:Leave()
    self.mouse:SetScript("OnUpdate", nil)
    self:HideCrosshair()
    self.hoverIndex = nil
    if self.last then self:UpdateLegend(self.last) end
    if self.onHover then self.onHover(nil) end
end

-- the wheel: a fifth fewer candles up (closer), a quarter more down; 8 at least
function Chart:Zoom(delta)
    local d = self.data
    if not (d and #d.candles > 0 and self.count) then return end
    local n = #d.candles
    local count = math.floor(self.count * (delta > 0 and 0.8 or 1.25) + 0.5)
    count = math.min(n, math.max(count, 8))
    if count == self.count then return end
    self.count = count
    self:Render()
end

local function HookMouse(ch)
    local m = ch.mouse
    -- (a fresh guard each time the mouse comes in: an error stops the hover, not every frame after)
    m:SetScript("OnEnter", function(self) self:SetScript("OnUpdate", FT.Safe(function() ch:Hover() end)) end)
    m:SetScript("OnLeave", function()
        if not ch.dragging then ch:Leave() end
    end)
    m:SetScript("OnMouseWheel", function(_, delta) ch:Zoom(delta) end)
    m:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" then return end
        ch.dragging, ch.dragX, ch.dragOffset = true, ch:Cursor(), ch.offset or 0
    end)
    -- (let go outside: the leave that was held back while dragging)
    m:SetScript("OnMouseUp", function(self)
        ch.dragging = false
        if not self:IsMouseOver() then ch:Leave() end
    end)
end

function UI.Chart(parent)
    local ch = CreateFrame("Frame", nil, parent)
    for name, fn in pairs(Chart) do ch[name] = fn end
    ch.kind, ch.overlays = "candles", {}
    -- the price axis: wider with the larger text sizes
    ch.axisW = 64 + 7 * (tonumber(FT.S and FT.S.textSize) or 0)
    UI.Fill(ch, "bg1")

    ch.plot = CreateFrame("Frame", nil, ch)
    ch.lower = CreateFrame("Frame", nil, ch)
    ch.mouse = CreateFrame("Frame", nil, ch)
    local top = ch:GetFrameLevel() + 10
    ch.mouse:SetFrameLevel(top)
    ch.mouse:EnableMouse(true)
    ch.mouse:EnableMouseWheel(true)

    -- the pools, each of one kind of piece and layer
    local function Textures(frame, layer, sub)
        return UI.Pool(frame, function(o) return o:CreateTexture(nil, layer, nil, sub) end)
    end
    ch.grid = Textures(ch.plot, "BACKGROUND", 2)
    ch.fills = Textures(ch.plot, "BORDER")
    ch.rects = Textures(ch.plot, "ARTWORK")
    ch.lines = UI.Pool(ch.plot, function(o) return UI.NewLine(o, "OVERLAY") end)
    ch.dashes = Textures(ch.plot, "OVERLAY")
    ch.bars = Textures(ch.lower, "ARTWORK")
    ch.lgrid = Textures(ch.lower, "BACKGROUND", 2)
    -- the axis' numbers a size up, crisp
    ch.ylabels = UI.Pool(ch, function(o) return Crisp(UI.Text(o, 11, "muted", "LEFT")) end)
    ch.tlabels = UI.Pool(ch, function(o) return Crisp(UI.Text(o, 11, "dim", "CENTER")) end)
    -- the high and the low on small dark plates (the line never runs through their numbers); the trades' marks
    ch.marks = UI.Pool(ch, function(o) return Plate(o, top - 1, "bg0", 0.82, "text") end)
    ch.trademarks = UI.Pool(ch, function(o) return TradeMark(o, top - 1) end)
    ch.pools = { ch.grid, ch.fills, ch.rects, ch.lines, ch.dashes, ch.bars, ch.lgrid, ch.ylabels, ch.tlabels,
        ch.marks, ch.trademarks }

    -- the header line: the title, the values under the mouse, the lines' values; the panel's label
    ch.title = UI.Text(ch, 11, "text")
    ch.title:SetPoint("TOPLEFT", 8, -5)
    ch.legend = UI.Text(ch, 11, "muted")
    ch.legend:SetPoint("LEFT", ch.title, "RIGHT", 10, 0)
    ch.legendMA = UI.Text(ch, 11, "muted")
    ch.legendMA:SetPoint("LEFT", ch.legend, "RIGHT", 14, 0)
    ch.lowerText = UI.Text(ch.lower, 10, "dim")
    ch.lowerText:SetPoint("TOPLEFT", 6, -2)

    -- the last price's tag on the axis; the crosshair, its two tags and the dot on the line
    ch.tag = Plate(ch, top + 1, "up", 1, "black")
    ch.tag:SetSize(ch.axisW - 2, 18)
    ch.cx = UI.Tex(ch.mouse, "OVERLAY", "muted", 0.45)
    ch.cx:SetWidth(1)
    ch.cy = UI.Tex(ch.mouse, "OVERLAY", "muted", 0.45)
    ch.cyTag = Plate(ch, top + 2, "bg3", 1, "text")
    ch.cyTag:SetSize(ch.axisW - 2, 18)
    ch.cxTag = Plate(ch, top + 2, "bg3", 1, "text")
    ch.cxTag:SetSize(80, TIME_H - 2)
    ch.hdot = UI.Dot(ch.mouse, 9, "up", 1, "OVERLAY")
    ch:HideCrosshair()

    ch.empty = UI.EmptyState(ch, "", "")
    ch.empty:SetPoint("CENTER", 0, 10)
    ch.empty:Hide()

    HookMouse(ch)
    ch:HookScript("OnSizeChanged", function(self)
        self:Layout()
        self:Render()
    end)
    ch:Layout()
    return ch
end

-- candles from a plain list of { t, value } (portfolio worth, market value...)
function UI.LineCandles(points, key)
    local out = {}
    for _, p in ipairs(points) do
        local v = p[key or "value"]
        if v then out[#out + 1] = { t = p.t, o = v, h = v, l = v, c = v } end
    end
    return out
end
