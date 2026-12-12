-- Wolf: the run, in game (Update 124, Jay: "a lot more low-key and subtle... it shouldn't intrude on the gameplay too
-- much, unless the player asks for it... give the user some UI agency"). One faint line under the minimap while a
-- session runs ("43g/h · 15 nodes · next 120 yds NE"); hover: the details, then it tucks away; right-click: how it
-- shows (off, one line, the panel), the route on the minimap and world map, fade in combat, lock, see-through,
-- size, pause, end. It is the session tracker's (Portfolio.lua), so a run from Gathering and a session that started
-- by itself are one thing on screen. The route: faint dots on the minimap (the next stop a small ring) and a faint
-- line on the world map, only while a run with a route goes. The run card: opened from the line after a run, or
-- from Holdings > Your runs.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local R = {}
FT.RunLine = R

local DEFAULTS = { show = "line", mini = true, world = true, fade = true, lock = false, alpha = 0.6, scale = 1, auto = true }
local function O(k)
    FT.db.ui = FT.db.ui or {}
    local o = FT.db.ui.runLine
    if type(o) ~= "table" then o = {}; FT.db.ui.runLine = o end
    if o[k] == nil then return DEFAULTS[k] end
    return o[k]
end
local function Set(k, v)
    O("show")
    FT.db.ui.runLine[k] = v
    R.Update()
    R.DrawMaps()
end
R.Option, R.SetOption = O, Set

---------------------------------------------------------------------------
-- The line
---------------------------------------------------------------------------
local line
local function Build()
    local f = CreateFrame("Button", "WolfOfBootyBayRunLine", UIParent)
    f:SetSize(190, 18)
    f:SetFrameStrata("LOW")
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    f:RegisterForDrag("LeftButton")
    f.bg = UI.Tex(f, "BACKGROUND", "bg0", 1)
    f.bg:SetAllPoints()
    f.text = UI.Text(f, 11, "muted", "CENTER")
    f.text:SetPoint("LEFT", 6, 0)
    f.text:SetPoint("RIGHT", -6, 0)
    if f.text.SetWordWrap then f.text:SetWordWrap(false) end
    f:SetScript("OnDragStart", function(self) if not O("lock") then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local p, _, rp, x, y = self:GetPoint(1)
        Set("pos", { p, rp, x, y })
    end)
    f:SetScript("OnEnter", function(self) R.Tip(self) end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f:SetScript("OnClick", function(self, button)
        if button == "RightButton" then R.Menu(self) return end
        if FT.Gather and FT.Gather.lastRunAt and not FT.Session.Current() then R.Card(FT.Gather.lastRun) return end
        FT.ShowSub("make", "gather")
    end)
    line = f
    R.Place()
    return f
end

function R.Place()
    if not line then return end
    line:ClearAllPoints()
    local pos = O("pos")
    if type(pos) == "table" and pos[1] then
        line:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    elseif Minimap then
        line:SetPoint("TOP", Minimap, "BOTTOM", 0, -18)
    else
        line:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -20, -200)
    end
end

-- "43g/h · 15 nodes · next 120 yds NE" (a session with no route: gold an hour, what it's worth, how long)
function R.Text(s, sum)
    local bits = {}
    if s.paused then bits[#bits + 1] = FT.C("accent", L["paused"]) end
    bits[#bits + 1] = sum.perHour and FT.C("text", FT.Money(math.floor(sum.perHour), "short") .. L["/h"])
        or FT.C("text", FT.Money(math.floor(sum.worth), "short"))
    if s.route then
        bits[#bits + 1] = string.format(L["%d nodes"], s.nodes or 0)
        local nx, why = FT.Gather.Next()
        if nx then bits[#bits + 1] = string.format(L["next %d yds %s"], math.floor(nx.yards / 5 + 0.5) * 5, nx.short)
        elseif why == "elsewhere" then bits[#bits + 1] = string.format(L["route in %s"], s.routeName or "?") end
    else
        bits[#bits + 1] = FT.Duration(sum.secs)
    end
    return table.concat(bits, FT.C("dim", " · "))
end

function R.Update()
    local S = FT.Session
    local s = S and S.Current()
    local show = O("show")
    -- the panel is the old session window (UI/Extras.lua: FT.UpdateHUD); off: nothing
    local recent = FT.Gather and FT.Gather.lastRunAt and time() - FT.Gather.lastRunAt < 120
    local want = show == "line" and (s and (not s.auto or O("auto")) or recent)
    if not want then
        if line then line:Hide() end
        return
    end
    local f = line or Build()
    f:SetScale(O("scale"))
    local a = O("alpha")
    if O("fade") and InCombatLockdown and InCombatLockdown() then a = 0.12 end
    f:SetAlpha(1)
    f.bg:SetAlpha(a * 0.8)
    f.text:SetAlpha(math.min(1, a + 0.3))
    if s then
        f.text:SetText(R.Text(s, S.Summary(s)))
    else
        local r = FT.Gather.lastRun
        f.text:SetText(string.format(L["Run saved: %s in %s · click for its card"], FT.Money(r.worth or 0, "short"), FT.Duration(r.secs or 0)))
    end
    local w = math.max(150, math.min(320, (f.text:GetStringWidth() or 120) + 16))
    f:SetWidth(w)
    f:Show()
end

-- the hover: the details, then it tucks away
function R.Tip(owner)
    local s = FT.Session.Current()
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    if not s then
        GameTooltip:AddLine(L["Your last run"], 1, 1, 1)
        GameTooltip:AddLine(L["Click: its card. Right-click: how this line shows."], 0.6, 0.64, 0.7, true)
        GameTooltip:Show()
        return
    end
    local sum = FT.Session.Summary(s)
    local G, MUTED = { 0.87, 0.75, 0.42 }, { 0.6, 0.64, 0.7 }
    local function Row(a, b) GameTooltip:AddDoubleLine(a, b, G[1], G[2], G[3], 1, 1, 1) end
    GameTooltip:AddDoubleLine(s.routeName and (s.routeName .. ": " .. L[s.kind == "ore" and "Ore" or "Herbs"]) or FT.Session.Label(s),
        string.format("%d:%02d", math.floor(sum.secs / 60), sum.secs % 60), 1, 1, 1, MUTED[1], MUTED[2], MUTED[3])
    Row(L["Gold an hour"], (sum.perHour and FT.Money(math.floor(sum.perHour), "short") or string.format(L["in %d min"], math.ceil(sum.rateIn / 60)))
        .. (s.plan and FT.C("dim", "  " .. string.format(L["plan %s"], FT.Money(s.plan, "short"))) or ""))
    if s.route then
        local hours = sum.secs / 3600
        local pace = hours > 0.15 and math.floor((s.nodes or 0) / hours + 0.5) or nil
        Row(L["Pace"], (pace and string.format(L["%d nodes an hour"], pace) or string.format(L["%d nodes so far"], s.nodes or 0))
            .. (s.planNodes and FT.C("dim", "  " .. string.format(L["plan %d"], s.planNodes)) or ""))
    end
    Row(L["Bags worth"], FT.Money(math.floor(sum.worth), "short"))
    local nx = s.route and FT.Gather.Next()
    if nx then Row(L["Next node"], string.format(L["%d yds %s"], math.floor(nx.yards / 5 + 0.5) * 5, nx.dir)) end
    -- slower than plan for a while: one quiet line, the next route offered
    local slow = R.Slow(s, sum)
    if slow then GameTooltip:AddLine(slow, 1, 0.6, 0.2, true) end
    GameTooltip:AddLine(L["Right-click: how this line shows, pause, end the run."], MUTED[1], MUTED[2], MUTED[3], true)
    GameTooltip:Show()
end

-- (a run well under its plan after 10 minutes: the next best route nearby, said in the hover only)
function R.Slow(s, sum)
    if not (s.route and s.plan and sum.secs >= 600 and sum.perHour and sum.perHour < s.plan * 0.7) then return nil end
    local best
    for _, x in ipairs(FT.Gather.List(s.kind or "herb")) do
        if x.ok and x.r.key ~= s.route and x.e.perHour > (sum.perHour or 0) then best = x break end
    end
    if not best then return nil end
    return string.format(L["Slower than plan here. %s pays about %s an hour today."], best.r.zone, FT.Money(math.floor(best.e.perHour), "short"))
end

function R.Menu(anchor)
    local s = FT.Session.Current()
    local function Mark(on) return on and "|cffffd100*|r " or "   " end
    local show = O("show")
    local items = {
        { Mark(show == "line") .. L["One line"], function() Set("show", "line") end },
        { Mark(show == "panel") .. L["Panel"], function() Set("show", "panel"); FT.UpdateHUD() end },
        { Mark(show == "off") .. L["Off"], function() Set("show", "off"); FT.UpdateHUD() end },
        { "-" },
        { Mark(O("mini")) .. L["Route on the minimap"], function() Set("mini", not O("mini")) end },
        { Mark(O("world")) .. L["Route on the world map"], function() Set("world", not O("world")) end },
        { Mark(O("fade")) .. L["Fade out in combat"], function() Set("fade", not O("fade")) end },
        { Mark(O("lock")) .. L["Lock where it sits"], function() Set("lock", not O("lock")) end },
        { Mark(O("auto")) .. L["Show farming that starts by itself"], function() Set("auto", not O("auto")) end },
        { string.format(L["See-through: %d%%"], math.floor((1 - O("alpha")) * 100 + 0.5)), function()
            local steps = { 0.3, 0.45, 0.6, 0.8, 1 }
            local cur, nxt = O("alpha"), steps[1]
            for i, v in ipairs(steps) do if math.abs(v - cur) < 0.01 then nxt = steps[i % #steps + 1] end end
            Set("alpha", nxt)
        end },
        { string.format(L["Size: %d%%"], math.floor(O("scale") * 100 + 0.5)), function()
            local steps = { 0.9, 1, 1.15, 1.3 }
            local cur, nxt = O("scale"), steps[2]
            for i, v in ipairs(steps) do if math.abs(v - cur) < 0.01 then nxt = steps[i % #steps + 1] end end
            Set("scale", nxt)
        end },
        { L["Put it back under the minimap"], function() Set("pos", false); R.Place() end },
    }
    if s then
        items[#items + 1] = { "-" }
        items[#items + 1] = { s.paused and L["Resume run"] or L["Pause run"], function() FT.Session.Pause() end }
        items[#items + 1] = { L["End run"], function()
            FT.Session.Stop()
            if FT.Gather.lastRun then R.Card(FT.Gather.lastRun) end
        end }
    end
    FT.ShowMenu(anchor, items)
end

---------------------------------------------------------------------------
-- The route on the maps: faint, and only while a run with a route goes (or "Show on my map" was pressed)
---------------------------------------------------------------------------
local miniDots, worldOverlay = {}, nil
local MINI_YARDS = { [0] = 233.33, 200, 166.67, 133.33, 100, 66.67 } -- the outdoor minimap's radius by zoom

local function ShownRoute()
    local r = FT.Gather and FT.Gather.Current()
    if r then return r, true end
    local key = FT.Gather and FT.Gather.showKey
    return key and FT.Gather.Route(key) or nil, false
end

local function MiniDot(i)
    local d = miniDots[i]
    if not d and Minimap then
        d = CreateFrame("Frame", nil, Minimap)
        d:SetSize(8, 8)
        d:SetFrameLevel((Minimap:GetFrameLevel() or 1) + 6)
        d.ring = UI.RoundTex(d, "OVERLAY", "muted", 1)
        d.ring:SetAllPoints()
        miniDots[i] = d
    end
    return d
end

function R.DrawMini()
    local r, running = ShownRoute()
    local hideAll = function() for _, d in ipairs(miniDots) do d:Hide() end end
    if not (r and running and O("mini") and O("show") ~= "off" and Minimap) then return hideAll() end
    local map, px, py = FT.Gather.Where()
    if map ~= r.map then return hideAll() end
    local W, H = FT.Gather.MapSize(map)
    if not W then return hideAll() end
    local zoom = Minimap.GetZoom and Minimap:GetZoom() or 0
    local radius = MINI_YARDS[zoom] or 233.33
    local mw = (Minimap:GetWidth() or 140) / 2
    local rot = GetCVar and GetCVar("rotateMinimap") == "1"
    local facing = rot and GetPlayerFacing and GetPlayerFacing() or 0
    local st = FT.Gather.Stops(r)
    local nx = FT.Gather.Next()
    local n = 0
    for i = 1, #st do
        local dx, dy = (st[i][1] - px) * W, (st[i][2] - py) * H
        local dist = math.sqrt(dx * dx + dy * dy)
        local isNext = nx and nx.i == i
        if dist < radius or isNext then
            if rot then
                local c, s = math.cos(facing), math.sin(facing)
                dx, dy = dx * c - dy * s, dx * s + dy * c
            end
            local k = math.min(1, (radius * 0.92) / math.max(dist, 1))
            if dist < radius then k = 1 end
            n = n + 1
            local d = MiniDot(n)
            local size = isNext and 9 or 5
            d:SetSize(size, size)
            UI.SetTexColor(d.ring, isNext and "accent" or "muted", isNext and 0.9 or 0.5)
            d:ClearAllPoints()
            d:SetPoint("CENTER", Minimap, "CENTER", dx * k / radius * mw, -dy * k / radius * mw)
            d:Show()
        end
    end
    for i = n + 1, #miniDots do miniDots[i]:Hide() end
end

function R.DrawWorld()
    local W = WorldMapFrame
    if not (W and W.ScrollContainer and W.ScrollContainer.Child) then return end
    local r = ShownRoute()
    local child = W.ScrollContainer.Child
    if not worldOverlay then
        worldOverlay = CreateFrame("Frame", nil, child)
        worldOverlay:SetAllPoints(child)
        worldOverlay:SetFrameLevel((child:GetFrameLevel() or 1) + 50)
        worldOverlay.lines, worldOverlay.dots = {}, {}
    end
    local o = worldOverlay
    local mapID = W.GetMapID and W:GetMapID()
    local on = r and O("world") and O("show") ~= "off" and mapID == r.map
    for _, l in ipairs(o.lines) do l:Hide() end
    for _, d in ipairs(o.dots) do d:Hide() end
    if not on then return end
    local w, h = child:GetWidth() or 0, child:GetHeight() or 0
    if w < 10 or h < 10 then return end
    -- (Update 125, Jay: "it doesn't even show on the map... it seems very faint") the map's canvas is scaled: sizes
    -- here are screen pixels turned into the canvas's own, so the line is 3 px and the dots 8 px however far you zoom;
    -- gold and clear when you asked to see it, softer while a run goes (the line under the minimap's own setting)
    local px = 1
    if child.GetEffectiveScale and UIParent and UIParent.GetEffectiveScale then
        local cs, us = child:GetEffectiveScale() or 1, UIParent:GetEffectiveScale() or 1
        if cs > 0 then px = us / cs end
    end
    local running = FT.Gather.Current() ~= nil
    local alpha = running and math.max(0.5, tonumber(O("alpha")) or 0.6) or 0.9
    local st = FT.Gather.Stops(r)
    for i, s in ipairs(st) do
        local nx = st[i % #st + 1]
        local l = o.lines[i]
        if not l and o.CreateLine then
            l = o:CreateLine(nil, "OVERLAY")
            o.lines[i] = l
        end
        if l then
            l:SetThickness(3 * px)
            l:SetStartPoint("TOPLEFT", o, s[1] * w, -s[2] * h)
            l:SetEndPoint("TOPLEFT", o, nx[1] * w, -nx[2] * h)
            l:SetColorTexture(UI.RGBA("accent", alpha * 0.85))
            l:Show()
        end
        local d = o.dots[i]
        if not d then
            d = UI.RoundTex(o, "OVERLAY", "up", 1)
            o.dots[i] = d
        end
        local size = (i == 1 and 12 or 8) * px
        d:SetSize(size, size)
        UI.SetTexColor(d, i == 1 and "accent" or "up", alpha)
        d:ClearAllPoints()
        d:SetPoint("CENTER", o, "TOPLEFT", s[1] * w, -s[2] * h)
        d:Show()
    end
end

function R.DrawMaps()
    R.DrawMini()
    if WorldMapFrame and WorldMapFrame:IsShown() then R.DrawWorld() end
end

-- a light clock: the line and the minimap dots twice a second while a session runs; nothing otherwise
local ticker
local function Tick()
    local s = FT.Session and FT.Session.Current()
    local recent = FT.Gather and FT.Gather.lastRunAt and time() - FT.Gather.lastRunAt < 120
    if not s and not recent then
        if ticker then ticker:Cancel(); ticker = nil end
        if line then line:Hide() end
        R.DrawMini()
        return
    end
    R.Update()
    R.DrawMini()
end
local function Watch()
    if ticker then return end
    ticker = FT.Ticker(0.5, Tick)
    Tick()
end
FT.On("FT_SESSION_CHANGED", Watch)
-- (Update 125) the map lays itself out a moment after it opens or changes zone: drawn now, and again just after
local function DrawSoon()
    R.DrawMaps()
    if C_Timer then
        C_Timer.After(0.1, function() if WorldMapFrame and WorldMapFrame:IsShown() then R.DrawWorld() end end)
        C_Timer.After(0.5, function() if WorldMapFrame and WorldMapFrame:IsShown() then R.DrawWorld() end end)
    end
end
R.DrawSoon = DrawSoon
FT.On("FT_GATHER_ROUTE", function() Watch(); DrawSoon() end)
FT.On("FT_READY", function()
    C_Timer.After(3, Watch)
    if WorldMapFrame and WorldMapFrame.HookScript then
        pcall(WorldMapFrame.HookScript, WorldMapFrame, "OnShow", function() DrawSoon() end)
        if hooksecurefunc and WorldMapFrame.OnMapChanged then
            pcall(hooksecurefunc, WorldMapFrame, "OnMapChanged", function() DrawSoon() end)
        end
        -- zooming or resizing the map: the canvas changes size
        local child = WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.Child
        if child and child.HookScript then
            pcall(child.HookScript, child, "OnSizeChanged", function() if WorldMapFrame:IsShown() then R.DrawWorld() end end)
        end
    end
end)
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do FT.On(e, function() R.Update() end) end

---------------------------------------------------------------------------
-- The run card: what you made, how long, and each item's call (sell, hold, craft or smelt)
---------------------------------------------------------------------------
local card
local CALL_COLOR = { SELL = "up", HOLD = "teal", CRAFT = "orange", SMELT = "orange" }
function R.Card(s)
    if not s then return end
    if not card then
        card = UI.Dialog("WolfOfBootyBayRunCard", 600, 420, { bar = true })
        card.close = UI.CloseButton(card, function() card:Hide() end)
        card.close:SetPoint("TOPRIGHT", -8, -8)
        card.kicker = UI.Text(card, 11, "dim")
        card.kicker:SetPoint("TOPLEFT", 20, -16)
        card.title = UI.Text(card, 20, "accent")
        card.title:SetPoint("TOPLEFT", 20, -32)
        card.sub = UI.Text(card, 12, "muted")
        card.sub:SetPoint("TOPLEFT", 20, -60)
        card.sub:SetPoint("RIGHT", -20, 0)
        card.rows = {}
        for i = 1, 8 do
            local row = CreateFrame("Frame", nil, card)
            row:SetHeight(26)
            row:SetPoint("TOPLEFT", 20, -92 - (i - 1) * 28)
            row:SetPoint("RIGHT", -20, 0)
            row.bg = UI.Tex(row, "BACKGROUND", "bg1", i % 2 == 0 and 0.6 or 0.25)
            row.bg:SetAllPoints()
            row.name = UI.Text(row, 12, "text")
            row.name:SetPoint("LEFT", 8, 0)
            row.name:SetWidth(170)
            row.worth = UI.Text(row, 12, "text", "RIGHT")
            row.worth:SetPoint("LEFT", 182, 0)
            row.worth:SetWidth(70)
            row.call = UI.Text(row, 12, "up")
            row.call:SetPoint("LEFT", 264, 0)
            row.call:SetWidth(52)
            row.why = UI.Text(row, 11, "muted")
            row.why:SetPoint("LEFT", 318, 0)
            row.why:SetPoint("RIGHT", -6, 0)
            if row.why.SetWordWrap then row.why:SetWordWrap(false) end
            card.rows[i] = row
        end
        card.post = UI.Button(card, L["Post the SELLs at the auction house"], 10, 30, "primary", function()
            card:Hide()
            if FT.ahOpen and FT.OpenAHPanel then
                FT.OpenAHPanel()
                if FT.SnipePanel and FT.SnipePanel.SetView then FT.SnipePanel.SetView("sell") end
            else
                FT.Tell(L["At the auction house, the Wolf tab's Sell list has them."])
            end
        end)
        card.post:FitText(24)
        card.post:SetPoint("BOTTOMLEFT", 20, 16)
        card.again = UI.Button(card, L["Run it again"], 10, 30, "default", function()
            card:Hide()
            if card.s and card.s.route then FT.Gather.Start(card.s.route) end
        end)
        card.again:FitText(24)
        card.again:SetPoint("LEFT", card.post, "RIGHT", 8, 0)
    end
    card.s = s
    local secs = s.secs or 0
    local ph = secs > 0 and (s.worth or 0) / secs * 3600 or 0
    card.kicker:SetText((s.routeName and (s.routeName .. " · " .. L[s.kind == "ore" and "Ore" or "Herbs"]) or (s.zone or "")):upper())
    card.title:SetText(string.format(L["You made %s in %s"], FT.Money(s.worth or 0, "short"), FT.Duration(secs)))
    local runs = s.route and FT.Gather.Runs(s.route)
    card.sub:SetText(string.format(L["%s an hour"], FT.Money(math.floor(ph), "short"))
        .. (s.plan and ("  ·  " .. string.format(L["plan %s"], FT.Money(s.plan, "short"))) or "")
        .. (runs and runs.n > 1 and ("  ·  " .. string.format(L["your usual here %s"], FT.Money(math.floor(runs.usual), "short"))) or "")
        .. (s.nodes and s.nodes > 0 and ("  ·  " .. string.format(L["%d nodes"], s.nodes)) or ""))
    local items = {}
    for id, qty in pairs(s.items or {}) do
        local unit = FT.Worth(id)
        items[#items + 1] = { id = id, qty = qty, value = (unit or 0) * qty }
    end
    table.sort(items, function(a, b) return a.value > b.value end)
    local anySell = false
    for i, row in ipairs(card.rows) do
        local it = items[i]
        if it then
            local c = FT.Gather.CallFor(it.id)
            anySell = anySell or c.call == "SELL"
            row.name:SetText(FT.ItemText(it.id, 22) .. FT.C("dim", " x" .. FT.Num(it.qty)))
            row.worth:SetText(FT.Money(math.floor(it.value), "short"))
            row.call:SetText(L[c.call])
            UI.SetTextColor(row.call, CALL_COLOR[c.call] or "text")
            row.why:SetText(c.why or "")
            row:Show()
        else
            row:Hide()
        end
    end
    card.post:SetUsable(anySell)
    card.again:SetShown(s.route ~= nil)
    card:Show()
    card:Raise()
end
