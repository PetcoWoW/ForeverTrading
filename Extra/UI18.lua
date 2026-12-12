-- Wolf: the glow chart (Update 132; this file was a spare). Midas's look (Rebo's Midas, MIT - its smooth line texture
-- is media\aaline.tga, its licence beside it), drawn Wolf's way: a thin gold line, smooth, with a soft gold fade under
-- it; what sold as faint bars at the bottom; "usual" as a dashed purple line; where a fall began as a dashed red mark
-- with the rest of the plot faintly red; the newest value at the line's end. Gaps stay gaps: a point nobody saw has
-- no value, and the line goes over it dashed and faint, never as a price (Midas's rule, and ours).
--
-- UI.GlowChart(parent, opts) -> chart; chart:SetData(data) draws it, chart:Clear() empties it.
--   data.values  { [i] = v or nil }, n = how many points; times { [i] = t } (labels, the hover)
--   data.sold    { [i] = n } (bars), usual (a value: the dashed line), turn (an index: the red mark), turnText
--   data.fmt     function(v) -> text (the end label, the hover, the bounds); timeFmt function(t) -> text
--   opts.compact a sparkline: no labels, bars, bounds or hover
-- Every piece comes from a pool on the chart (lines, textures, texts): a redraw makes nothing new once it has drawn
-- once, so it adds no memory as Today updates (Midas's pools, the same lesson as Update 119's).
local _, FT = ...
local UI = FT.UI

local WHITE = "Interface\\Buttons\\WHITE8X8"
local AA = FT.MEDIA .. "aaline"
local AA_PAD = 1.5
local aaOK = true
local GOLD = { 0.99, 0.80, 0.38 }
local GLOW_A = 0.13

local function Pools(c)
    c._ln, c._lnN = c._ln or {}, 0
    c._tx, c._txN = c._tx or {}, 0
    c._fs, c._fsN = c._fs or {}, 0
    c._gl, c._glN = c._gl or {}, 0
end
local function Done(c)
    for i = c._lnN + 1, #c._ln do c._ln[i]:Hide() end
    for i = c._txN + 1, #c._tx do c._tx[i]:Hide() end
    for i = c._fsN + 1, #c._fs do c._fs[i]:Hide() end
    for i = c._glN + 1, #c._gl do c._gl[i]:Hide() end
end

local function Line(c, x1, y1, x2, y2, w, r, g, b, a, smooth)
    c._lnN = c._lnN + 1
    local ln = c._ln[c._lnN]
    if not ln then ln = c.canvas:CreateLine(nil, "ARTWORK"); c._ln[c._lnN] = ln end
    if smooth and aaOK then
        if ln._aa ~= true then
            if ln:SetTexture(AA) == false then aaOK = false; ln:SetTexture(WHITE); ln._aa = false
            else
                ln._aa = true
                if ln.SetSnapToPixelGrid then ln:SetSnapToPixelGrid(false) end
                if ln.SetTexelSnappingBias then ln:SetTexelSnappingBias(0) end
            end
        end
    elseif ln._aa ~= false then
        ln:SetTexture(WHITE); ln._aa = false
        if ln.SetSnapToPixelGrid then ln:SetSnapToPixelGrid(true) end
    end
    ln:SetThickness(ln._aa and (w + AA_PAD) or w)
    ln:SetVertexColor(r, g, b, a or 1)
    ln:SetStartPoint("BOTTOMLEFT", c.canvas, x1, y1)
    ln:SetEndPoint("BOTTOMLEFT", c.canvas, x2, y2)
    ln:Show()
    return ln
end

local function Tex(c, layer)
    c._txN = c._txN + 1
    local t = c._tx[c._txN]
    if not t then t = c.canvas:CreateTexture(nil, layer or "ARTWORK"); c._tx[c._txN] = t end
    t:SetDrawLayer(layer or "ARTWORK")
    t:SetTexture(WHITE)
    t:ClearAllPoints()
    t:Show()
    return t
end

local function Text(c, x, y, text, anchor, color, size)
    c._fsN = c._fsN + 1
    local s = c._fs[c._fsN]
    if not s then s = UI.Text(c.canvas, size or 10, "muted", nil, "OVERLAY"); c._fs[c._fsN] = s end
    s:SetText(text or "")
    s:ClearAllPoints()
    s:SetPoint(anchor or "CENTER", c.canvas, "BOTTOMLEFT", x, y)
    s:SetTextColor(UI.RGBA(color or "muted"))
    s:Show()
    return s
end

-- the soft fade under the line: one column per stretch of line, its top following the line (SetVertexOffset, as in
-- Midas), fading from GLOW_A under the line to nothing at the bottom. A client without vertex offsets: no glow.
local glowOK
local function Glow(c, x1, y1, x2, y2, bottom)
    if glowOK == false then return end
    c._glN = c._glN + 1
    local t = c._gl[c._glN]
    if not t then
        t = c.canvas:CreateTexture(nil, "BORDER")
        t:SetColorTexture(1, 1, 1, 1)
        if t.SetSnapToPixelGrid then t:SetSnapToPixelGrid(false) end
        if t.SetTexelSnappingBias then t:SetTexelSnappingBias(0) end
        c._gl[c._glN] = t
    end
    if glowOK == nil then glowOK = (t.SetVertexOffset ~= nil and t.SetGradient ~= nil and CreateColor ~= nil) end
    if not glowOK then t:Hide() return end
    local top = math.max(y1, y2)
    local h = math.max(1, top - bottom)
    t:ClearAllPoints()
    t:SetPoint("BOTTOMLEFT", c.canvas, "BOTTOMLEFT", x1, bottom)
    t:SetSize(math.max(1, x2 - x1), h)
    local UL, UR = UPPER_LEFT_VERTEX or 1, UPPER_RIGHT_VERTEX or 3
    t:SetVertexOffset(UL, 0, -(top - y1))
    t:SetVertexOffset(UR, 0, -(top - y2))
    c.glowTop = c.glowTop or CreateColor(GOLD[1], GOLD[2], GOLD[3], GLOW_A)
    c.glowBot = c.glowBot or CreateColor(GOLD[1], GOLD[2], GOLD[3], 0)
    t:SetGradient("VERTICAL", c.glowBot, c.glowTop)
    t:Show()
end

-- a smooth stretch through points p (each { x, y }): cubic Hermite between them, a few short segments each
local function Smooth(c, pts, w, r, g, b, a, bottom, glow)
    local n = #pts
    if n == 0 then return end
    if n == 1 then return end
    local function tan(i)
        local p0 = pts[math.max(1, i - 1)]
        local p1 = pts[math.min(n, i + 1)]
        local dx = p1.x - p0.x
        return dx ~= 0 and (p1.y - p0.y) / dx or 0
    end
    for i = 1, n - 1 do
        local p, q = pts[i], pts[i + 1]
        local dx = q.x - p.x
        local m0, m1 = tan(i) * dx, tan(i + 1) * dx
        local steps = math.max(1, math.min(10, math.floor(dx / 4)))
        local px, py = p.x, p.y
        for k = 1, steps do
            local s = k / steps
            local s2, s3 = s * s, s * s * s
            local y = (2 * s3 - 3 * s2 + 1) * p.y + (s3 - 2 * s2 + s) * m0 + (-2 * s3 + 3 * s2) * q.y + (s3 - s2) * m1
            local x = p.x + dx * s
            Line(c, px, py, x, y, w, r, g, b, a, true)
            if glow then Glow(c, px, py, x, y, bottom) end
            px, py = x, y
        end
    end
end

local function Dashed(c, x1, y1, x2, y2, w, r, g, b, a)
    local dx, dy = x2 - x1, y2 - y1
    local len = math.sqrt(dx * dx + dy * dy)
    if len < 1 then return end
    local d = 0
    while d < len do
        local e = math.min(d + 5, len)
        Line(c, x1 + dx * d / len, y1 + dy * d / len, x1 + dx * e / len, y1 + dy * e / len, w, r, g, b, a, false)
        d = d + 9
    end
end

local function Hover(c)
    local canvas = c.canvas
    canvas:EnableMouse(true)
    c.hdot = canvas:CreateTexture(nil, "OVERLAY", nil, 7)
    c.hdot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
    c.hdot:SetSize(9, 9)
    c.hline = canvas:CreateTexture(nil, "OVERLAY")
    c.hline:SetColorTexture(1, 1, 1, 0.18)
    c.hline:SetWidth(1)
    c.hbox = CreateFrame("Frame", nil, canvas)
    UI.Fill(c.hbox, "bg2", 0.96, nil, 4)
    UI.Border(c.hbox, "line", 1, nil, 4)
    c.hbox:SetFrameLevel(canvas:GetFrameLevel() + 5)
    c.ht1 = UI.Text(c.hbox, 11, "text")
    c.ht1:SetPoint("TOPLEFT", 8, -6)
    c.ht2 = UI.Text(c.hbox, 11, "accent")
    c.ht2:SetPoint("TOPLEFT", c.ht1, "BOTTOMLEFT", 0, -3)
    c.ht3 = UI.Text(c.hbox, 10, "muted")
    c.ht3:SetPoint("TOPLEFT", c.ht2, "BOTTOMLEFT", 0, -3)
    local function Hide() c.hdot:Hide(); c.hline:Hide(); c.hbox:Hide() end
    Hide()
    canvas:SetScript("OnLeave", Hide)
    canvas:SetScript("OnUpdate", function(self)
        if not (self:IsMouseOver() and c.pts and #c.pts > 0) then if c.hbox:IsShown() then Hide() end return end
        local x = GetCursorPosition() / self:GetEffectiveScale() - self:GetLeft()
        local best, bd
        for _, p in ipairs(c.pts) do
            local d = math.abs(p.x - x)
            if not bd or d < bd then best, bd = p, d end
        end
        if not best or best == c.hover then return end
        c.hover = best
        c.hdot:ClearAllPoints(); c.hdot:SetPoint("CENTER", self, "BOTTOMLEFT", best.x, best.y)
        c.hdot:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1); c.hdot:Show()
        c.hline:ClearAllPoints()
        c.hline:SetPoint("BOTTOM", self, "BOTTOMLEFT", best.x, c.plotB)
        c.hline:SetHeight(c.plotT - c.plotB); c.hline:Show()
        local d = c.data
        c.ht1:SetText(d.timeFmt and d.times and d.times[best.i] and d.timeFmt(d.times[best.i], d) or "")
        c.ht2:SetText((d.fmt or tostring)(best.v))
        local s = d.sold and d.sold[best.i]
        c.ht3:SetText(s and string.format(FT.L["%s sold"], FT.Num and FT.Num(math.floor(s + 0.5)) or math.floor(s + 0.5)) or "")
        local w = math.max(c.ht1:GetStringWidth(), c.ht2:GetStringWidth(), c.ht3:GetStringWidth()) + 16
        c.hbox:SetSize(w, s and 52 or 38)
        c.hbox:ClearAllPoints()
        local right = best.x + 12 + w <= self:GetWidth()
        c.hbox:SetPoint(right and "BOTTOMLEFT" or "BOTTOMRIGHT", self, "BOTTOMLEFT", best.x + (right and 12 or -12), math.min(best.y + 8, c.plotT - 30))
        c.hbox:Show()
    end)
end

function UI.GlowChart(parent, opts)
    opts = opts or {}
    local c = { compact = opts.compact }
    c.canvas = CreateFrame("Frame", nil, parent)
    c.frame = c.canvas
    if not c.compact then Hover(c) end

    function c:Clear()
        Pools(self); Done(self)
        self.pts = nil
        if self.hbox then self.hbox:Hide(); self.hdot:Hide(); self.hline:Hide() end
    end

    function c:SetData(d)
        self.data = d
        self.hover = nil
        Pools(self)
        local W, H = self.canvas:GetWidth(), self.canvas:GetHeight()
        local n = d and d.n or 0
        if not d or n < 2 or W < 10 or H < 8 then Done(self); self.pts = nil return end
        local compact = self.compact
        local left, right, top, bottom = 2, compact and 4 or 62, compact and 3 or 12, compact and 3 or 18
        local pw, ph = W - left - right, H - top - bottom
        local lo, hi
        for i = 1, n do
            local v = d.values[i]
            if v then lo = lo and math.min(lo, v) or v; hi = hi and math.max(hi, v) or v end
        end
        if not lo then Done(self); self.pts = nil return end
        if d.usual and not compact then lo, hi = math.min(lo, d.usual), math.max(hi, d.usual) end
        local span = hi - lo
        if span <= 0 then span = math.abs(hi) * 0.02 + 0.01 end
        lo, hi = lo - span * 0.12, hi + span * 0.12
        local function X(i) return left + (i - 1) * pw / (n - 1) end
        local function Y(v) return bottom + (v - lo) / (hi - lo) * ph end
        self.plotB, self.plotT = bottom, bottom + ph
        -- grid
        if not compact then
            for k = 0, 3 do
                local t = Tex(self, "BACKGROUND")
                t:SetVertexColor(UI.RGBA("line", 0.55))
                t:SetPoint("BOTTOMLEFT", self.canvas, "BOTTOMLEFT", left, bottom + k * ph / 3)
                t:SetSize(pw, 1)
            end
        end
        -- what sold: faint bars along the bottom third
        if d.sold and not compact then
            local mx = 0
            for i = 1, n do if (d.sold[i] or 0) > mx then mx = d.sold[i] end end
            if mx > 0 then
                local bw = math.max(1.5, pw / n - 2)
                for i = 1, n do
                    local v = d.sold[i]
                    if v and v > 0 then
                        local t = Tex(self, "BACKGROUND")
                        t:SetVertexColor(0.44, 0.50, 0.63, 0.30)
                        local bh = math.max(1, v / mx * ph * 0.28)
                        local bx = math.max(left, math.min(left + pw - bw, X(i) - bw / 2))
                        t:SetPoint("BOTTOMLEFT", self.canvas, "BOTTOMLEFT", bx, bottom)
                        t:SetSize(bw, bh)
                    end
                end
            end
        end
        -- where it began to fall
        if d.turn and not compact and d.turn < n then
            local x = X(d.turn)
            local t = Tex(self, "BACKGROUND")
            t:SetVertexColor(UI.RGBA("down", 0.06))
            t:SetPoint("BOTTOMLEFT", self.canvas, "BOTTOMLEFT", x, bottom)
            t:SetSize(math.max(1, left + pw - x), ph)
            local dr, dg, db = UI.RGBA("down")
            Dashed(self, x, bottom, x, bottom + ph, 1, dr, dg, db, 0.7)
            if d.turnText then Text(self, x + 5, bottom + ph - 6, d.turnText, "LEFT", "down", 10) end
        end
        -- usual
        if d.usual and not compact then
            local pr, pg, pb = UI.RGBA("purple")
            Dashed(self, left, Y(d.usual), left + pw, Y(d.usual), 1, pr, pg, pb, 0.85)
            -- (Update 132.1) its word at the left end, above the line: the right end has the newest value
            Text(self, left + 4, Y(d.usual) + 7, FT.L["usual"], "LEFT", "purple", 10)
        end
        -- the line: solid runs through seen points, a faint dash over a gap
        local pts, run = {}, {}
        local lastSeen
        for i = 1, n do
            local v = d.values[i]
            if v then
                local p = { x = X(i), y = Y(v), v = v, i = i }
                pts[#pts + 1] = p
                if lastSeen and lastSeen.i < i - 1 then
                    Smooth(self, run, compact and 1.4 or 1.8, GOLD[1], GOLD[2], GOLD[3], 0.95, bottom, true)
                    run = {}
                    Dashed(self, lastSeen.x, lastSeen.y, p.x, p.y, 1, GOLD[1], GOLD[2], GOLD[3], 0.45)
                end
                run[#run + 1] = p
                lastSeen = p
            end
        end
        Smooth(self, run, compact and 1.4 or 1.8, GOLD[1], GOLD[2], GOLD[3], 0.95, bottom, true)
        self.pts = pts
        -- the newest value: a dot at the line's end, its value beside it
        local last = pts[#pts]
        if last then
            local dot = Tex(self, "OVERLAY")
            dot:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask")
            dot:SetVertexColor(GOLD[1], GOLD[2], GOLD[3], 1)
            local ds = compact and 5 or 7
            dot:SetSize(ds, ds)
            dot:SetPoint("CENTER", self.canvas, "BOTTOMLEFT", last.x, last.y)
            if not compact and d.fmt then Text(self, last.x + 8, last.y, d.fmt(last.v), "LEFT", GOLD, 11) end
        end
        if not compact then
            -- the top and bottom of the scale, unless the newest value's label sits there (a short chart: none)
            if d.fmt and ph >= 90 then
                local ly = last and last.y or -100
                if math.abs((bottom + ph - 4) - ly) > 14 then Text(self, W - 2, bottom + ph - 4, d.fmt(hi), "RIGHT", "dim", 10) end
                if math.abs((bottom + 4) - ly) > 14 then Text(self, W - 2, bottom + 4, d.fmt(lo), "RIGHT", "dim", 10) end
            end
            -- the time along the bottom: first, middle, last
            if d.times and d.timeFmt then
                for _, i in ipairs({ 1, math.floor((n + 1) / 2), n }) do
                    if d.times[i] then Text(self, X(i), 6, d.timeFmt(d.times[i], d, true), i == 1 and "LEFT" or i == n and "RIGHT" or "CENTER", "dim", 10) end
                end
            end
        end
        Done(self)
    end
    return c
end
