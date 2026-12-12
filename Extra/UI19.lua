-- Wolf: Today's "Right now" (Update 132, Jay's pick C2; this file was a spare). The market as it moves, in one panel
-- under your money: on the left one big chart of the group that's moving (the worst first: falling, then listings
-- piling up, then settling, then the biggest move), 1D / 1W / 1M, a hover read-out, what sold under it, its usual as a
-- dashed line and where the fall began; on the right every group that moves with a small line of its day, a tap
-- charts it, and the news that moves prices under them. Over it all: how many Wolfs are on your server and how old
-- the newest prices are. The lines are the engine's (FT.Engine.Series): its items against their usual, so 100% is
-- usual and the chart says how far off the whole group is.
local _, FT = ...
local UI = FT.UI
local L = FT.L
local T = FT.Tabs and FT.Tabs.today
if not T then return end

local ROWS = 3
local STATE = {
    falling = { "FALLING", "down" }, watching = { "WATCH", "orange" }, settling = { "SETTLED", "up" }, quiet = { "STEADY", "dim" },
}
local RANGES = { "1D", "1W", "1M" }

local function Pct(v)
    if not v then return "" end
    local p = math.floor(v * 100 + (v < 0 and -0.5 or 0.5))
    if p == 0 then return "+0%" end
    return string.format("%+d%%", p)
end
local function ChangeColor(state, ch)
    if state == "falling" then return "down" end
    if state == "watching" then return "orange" end
    if ch and ch <= -0.03 then return "down" elseif ch and ch >= 0.03 then return "up" end
    return "dim"
end
local function Chip(parent, w)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(w or 70, 18)
    f.bg = UI.RoundTex(f, "BACKGROUND", "muted", 0.22)
    f.bg:SetAllPoints()
    f.text = UI.Text(f, 10, "muted", "CENTER")
    f.text:SetPoint("CENTER", 0, 0)
    function f:Set(state)
        local s = STATE[state] or STATE.quiet
        self.text:SetText(L[s[1]])
        UI.SetTextColor(self.text, s[2])
        UI.SetTexColor(self.bg, s[2], 0.18)
    end
    return f
end

-- how a group's line says its values and times
local function Fmt(v) return v and Pct(v - 1) or "" end
local function TimeFmt(t, d, short)
    if not t then return "" end
    if d and d.range == "1D" then
        if short then return date("%a %I %p", t):gsub(" 0", " "):lower():gsub("^%l", string.upper) end
        return date("%a %I:%M %p", t):gsub(" 0", " ")
    end
    return date("%b %d", t):gsub(" 0", " ")
end

function T.BuildRightNow(parent)
    local box = UI.Panel(parent, "bg1", "line")
    box:SetAllPoints()
    box.label = UI.Text(box, 11, "muted")
    box.label:SetPoint("TOPLEFT", 16, -10)
    box.label:SetText(L["RIGHT NOW"])
    box.net = UI.Text(box, 11, "dim", "RIGHT")
    box.net:SetPoint("TOPRIGHT", -16, -10)
    box.netDot = UI.Dot(box, 7, "up")
    box.netDot:SetPoint("RIGHT", box.net, "LEFT", -6, 0)

    -- the left: the chart of one group
    local hero = CreateFrame("Frame", nil, box)
    box.hero = hero
    hero.chip = Chip(hero, 78)
    hero.chip:SetPoint("TOPLEFT", 0, 0)
    hero.name = UI.Text(hero, 15, "text")
    hero.name:SetPoint("LEFT", hero.chip, "RIGHT", 10, 0)
    hero.change = UI.Text(hero, 14, "down")
    hero.change:SetPoint("LEFT", hero.name, "RIGHT", 10, 0)
    hero.ranges = {}
    for i = #RANGES, 1, -1 do
        local r = RANGES[i]
        local b = CreateFrame("Button", nil, hero)
        b:SetSize(30, 18)
        b.bg = UI.RoundTex(b, "BACKGROUND", "bg2", 1)
        b.bg:SetAllPoints()
        b.text = UI.Text(b, 10, "dim", "CENTER")
        b.text:SetPoint("CENTER")
        b.text:SetText(r)
        if i == #RANGES then b:SetPoint("TOPRIGHT", 0, 0) else b:SetPoint("RIGHT", hero.ranges[i + 1], "LEFT", -4, 0) end
        b:SetScript("OnClick", function() T.heroRange = r; T.FillRightNow() end)
        hero.ranges[i] = b
    end
    hero.chart = UI.GlowChart(hero)
    hero.chart.canvas:SetPoint("TOPLEFT", 0, -26)
    hero.chart.canvas:SetPoint("BOTTOMRIGHT", 0, 18)
    hero.legend = UI.Text(hero, 10, "dim")
    hero.legend:SetPoint("BOTTOMLEFT", 0, 2)
    hero.legend:SetText(FT.C("accent", "—") .. " " .. L["the group against its usual"] .. "    " .. FT.C("purple", "- -") .. " " .. L["usual"] .. "    " .. FT.C("blue", "▮") .. " " .. L["sold"])
    -- the story that moves this group, when there is one: one line under the chart, in place of the legend
    hero.news = UI.Text(hero, 11, "text")
    hero.news:SetPoint("BOTTOMLEFT", 0, 2)
    hero.news:SetPoint("RIGHT", 0, 0)
    if hero.news.SetWordWrap then hero.news:SetWordWrap(false) end
    hero.empty = UI.Text(hero, 12, "muted", "CENTER")
    hero.empty:SetPoint("CENTER", hero.chart.canvas, "CENTER")
    hero.empty:SetText(L["The group lines come with the next price file."])

    -- the right: the groups, a tap charts one
    local side = CreateFrame("Frame", nil, box)
    box.side = side
    side.hint = UI.Text(side, 10, "dim")
    side.hint:SetPoint("TOPLEFT", 0, 0)
    side.hint:SetText(L["Tap a group to chart it"])
    side.rows = {}
    for i = 1, ROWS do
        local r = CreateFrame("Button", nil, side)
        r:SetHeight(28)
        r.bg = UI.RoundTex(r, "BACKGROUND", "bg2", 0)
        r.bg:SetAllPoints()
        r.chip = Chip(r, 68)
        r.chip:SetPoint("LEFT", 6, 0)
        r.pct = UI.Text(r, 12, "dim", "RIGHT")
        r.pct:SetPoint("RIGHT", -6, 0)
        r.pct:SetWidth(42)
        r.spark = UI.GlowChart(r, { compact = true })
        r.spark.canvas:SetSize(70, 20)
        r.spark.canvas:SetPoint("RIGHT", r.pct, "LEFT", -6, 0)
        r.name = UI.Text(r, 12, "text")
        r.name:SetPoint("LEFT", r.chip, "RIGHT", 8, 0)
        r.name:SetPoint("RIGHT", r.spark.canvas, "LEFT", -6, 0)
        if r.name.SetWordWrap then r.name:SetWordWrap(false) end
        r:SetScript("OnClick", function(self) if self.key then T.heroKey = self.key; T.FillRightNow() end end)
        r:SetScript("OnEnter", function(self) if self.key ~= T.heroKey then UI.SetTexColor(self.bg, "bg2", 0.6) end end)
        r:SetScript("OnLeave", function(self) if self.key ~= T.heroKey then UI.SetTexColor(self.bg, "bg2", 0) end end)
        side.rows[i] = r
    end
    side.newsTop, side.fit = 18 + ROWS * 32 + 6, ROWS

    UI.OnSize(box, function(self, w, h)
        local heroW = math.floor((w - 48) * 0.60)
        hero:ClearAllPoints()
        hero:SetPoint("TOPLEFT", 16, -32)
        hero:SetSize(heroW, math.max(60, h - 44))
        side:ClearAllPoints()
        side:SetPoint("TOPLEFT", hero, "TOPRIGHT", 16, 0)
        side:SetPoint("BOTTOMRIGHT", -16, 12)
        -- as many groups as leave the news its room (a short window: one group, the news under it)
        local sideH = math.max(0, h - 44 - 12)
        side.fit = math.max(1, math.min(ROWS, math.floor((sideH - 18 - UI.RowH(110)) / 32)))
        side.newsTop = 18 + side.fit * 32 + 6
        for i, r in ipairs(side.rows) do
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -(18 + (i - 1) * 32))
            r:SetPoint("RIGHT", side, "RIGHT", 0, 0)
        end
        T.PlaceNews(T.newsOpen ~= nil)
        FT.Debounce("todayRightNow", 0.05, function() if T.FillRightNow then T.FillRightNow() end end)
    end)
    T.rightNow = box
    return box
end

-- the news: in the right column under the groups; a story opened takes the whole panel (Jay's E2: it opens in
-- place, the way back at its top), and goes back when it's closed
function T.PlaceNews(open)
    local t, box = T.newsTile, T.rightNow
    if not (t and box) then return end
    local side = box.side
    t:ClearAllPoints()
    if open then
        t:SetPoint("TOPLEFT", box, "TOPLEFT", 12, -30)
        t:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -12, 10)
        t:SetFrameLevel(box:GetFrameLevel() + 20)
        T.newsRoom = math.max(40, (box:GetHeight() or 0) - 40)
    else
        t:SetPoint("TOPLEFT", side, "TOPLEFT", 0, -side.newsTop)
        t:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", 0, 0)
        t:SetFrameLevel(box:GetFrameLevel() + 2)
        T.newsRoom = math.max(40, (side:GetHeight() or 0) - side.newsTop)
    end
    local th = t:GetHeight() or 0
    if th > 0 then T.newsRoom = th end
end

-- the newest price anyone saw (yours, a Wolf's, the feed's)
local seenAt = 0
FT.On("FT_SCAN_DONE", function() seenAt = time() end)
FT.On("FT_PRICES_CHANGED", function(source) if source and source ~= "feed" and source ~= "clear" then seenAt = time() end end)
local function Fresh()
    local t = seenAt
    if FT.Net and FT.Net.lastLive and FT.Net.lastLive.t and FT.Net.lastLive.t > t then t = FT.Net.lastLive.t end
    local F = FT.Feed
    local h = F and F.House and F.House()
    if h and h.t and h.t > t then t = h.t end
    return t > 0 and t or nil
end

function T.FillRightNow()
    local box = T.rightNow
    if not (box and box:IsVisible()) then return end
    local E = FT.Engine
    local movers = E and E.Movers and E.Movers(ROWS) or {}
    -- the network line
    local n = FT.Net and FT.Net.WolfsHere and FT.Net.WolfsHere() or 1
    local onChan = FT.Net and FT.Net.ChanID and FT.Net.ChanID()
    local t = Fresh()
    local ago = t and FT.Ago(t) or nil
    local bits = {}
    if onChan then bits[#bits + 1] = n == 1 and L["you're the first Wolf on your server this hour"] or string.format(L["%d Wolfs on your server"], n) end
    if ago then bits[#bits + 1] = string.format(L["prices %s"], ago) end
    box.net:SetText(table.concat(bits, "  ·  "))
    UI.SetTexColor(box.netDot, onChan and "up" or "dim", 1)
    box.netDot:SetShown(#bits > 0)

    -- which group is charted: the one you tapped while it's still listed, else the first
    local pick
    for _, m in ipairs(movers) do if m.key == T.heroKey then pick = m end end
    pick = pick or movers[1]
    T.heroKey = pick and pick.key or nil
    local range = T.heroRange or "1D"
    local hero = box.hero
    for i, b in ipairs(hero.ranges) do
        local on = RANGES[i] == range
        UI.SetTexColor(b.bg, on and "accent" or "bg2", on and 0.25 or 1)
        UI.SetTextColor(b.text, on and "accent" or "dim")
    end
    if pick then
        hero.chip:Set(pick.state)
        hero.chip:Show()
        hero.name:SetText(pick.name or "")
        local say = Pct(pick.change)
        if pick.live and pick.state == "falling" then say = string.format(L["%s  ·  Wolfs saw it %s"], say, FT.Ago(pick.live.t)) end
        hero.change:SetText(say)
        UI.SetTextColor(hero.change, ChangeColor(pick.state, pick.change))
        local s = E.Series(pick.key, range)
        local ok = s and s.n and s.n >= 2
        if ok then
            local any = 0
            for i = 1, s.n do if s.values[i] then any = any + 1 end end
            ok = any >= 2
        end
        if ok then
            hero.chart:SetData({ values = s.values, n = s.n, times = s.times, sold = s.sold, usual = 1, turn = s.turn,
                turnText = s.turn and string.format(L["started falling %s"], TimeFmt(s.times[s.turn], s, true)) or nil,
                fmt = Fmt, timeFmt = TimeFmt, range = range })
            hero.empty:Hide()
        else
            hero.chart:Clear()
            hero.empty:Show()
        end
    else
        hero.chip:Hide()
        hero.name:SetText(L["The market"])
        hero.change:SetText("")
        hero.chart:Clear()
        hero.empty:Show()
    end
    -- the news that touches the charted group (the watcher's groups), newest first
    local story
    if pick and T.NewsRows then
        for _, x in ipairs(T.NewsRows(7)) do
            for _, gk in ipairs(type(x.e.groups) == "table" and x.e.groups or {}) do
                if gk == pick.key then story = x break end
            end
            if story then break end
        end
    end
    if story then
        UI.FitBits(hero.news, FT.C("accent", L["NEWS"]) .. "  " .. (T.Headline and T.Headline(story.e) or story.e.text or "")
            .. FT.C("dim", "  ·  " .. ((FT.Intel.Source(story.e.src) or {}).name or "")))
    else
        hero.news:SetText("")
    end
    hero.legend:SetShown(story == nil)
    hero.news:SetShown(story ~= nil)
    -- the groups
    for i, r in ipairs(box.side.rows) do
        local m = i <= (box.side.fit or ROWS) and movers[i] or nil
        r.key = m and m.key or nil
        if m then
            r.chip:Set(m.state)
            r.name:SetText(m.name or "")
            r.pct:SetText(Pct(m.change))
            UI.SetTextColor(r.pct, ChangeColor(m.state, m.change))
            local s = E.Series(m.key, "1D")
            if s then r.spark:SetData({ values = s.values, n = s.n }) else r.spark:Clear() end
            UI.SetTexColor(r.bg, "bg2", m.key == T.heroKey and 1 or 0)
            r:Show()
        else
            r:Hide()
        end
    end
    box.side.hint:SetShown(#movers > 1)
end

for _, ev in ipairs({ "FT_GROUPS_CHANGED", "FT_NET_CHANNEL", "FT_PRICES_CHANGED" }) do
    FT.On(ev, function() FT.Debounce("todayRightNow", 2, function() if T.FillRightNow then T.FillRightNow() end end) end)
end
