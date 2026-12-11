-- Wolf: Make gold > Gathering (Update 124). Left: the routes for the character you're on, what an hour pays it today
-- and what its own runs there made. Right: the picked route drawn (its stops in order), what an hour brings, what I'd
-- do with it after, and Start run. Mob farms and dungeons keep their pages (a link at the top right).
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.gather = T

local page, list, detail
local state = { kind = nil, picked = nil }
local KIND_WORD = { herb = "Herbs", ore = "Ore" }

local function Picked()
    local key = state.picked
    if key and FT.Gather.Route(key) then return FT.Gather.Route(key) end
    return nil
end

local function RunsLine(x)
    local runs = x.runs
    if runs then
        return string.format(runs.n == 1 and L["Your 1 run here: %s an hour"] or L["Your %d runs here: best %s an hour, usual %s"],
            runs.n, FT.Money(math.floor(runs.best), "short"), FT.Money(math.floor(runs.usual), "short"))
    end
    return L["Not run yet: the number is today's prices"]
end

local function TopNames(e, n)
    local names = {}
    for i = 1, math.min(n, #e.items) do names[#names + 1] = FT.ItemText(e.items[i].id, 22) end
    return table.concat(names, ", ")
end

---------------------------------------------------------------------------
-- The route, drawn: its stops in order, joined, the start a little larger
---------------------------------------------------------------------------
local function DrawRoute(canvas, r)
    canvas.lines = canvas.lines or {}
    canvas.dots = canvas.dots or {}
    for _, l in ipairs(canvas.lines) do l:Hide() end
    for _, d in ipairs(canvas.dots) do d:Hide() end
    if not r then return end
    local st = FT.Gather.Stops(r)
    local w, h = canvas:GetWidth() or 0, canvas:GetHeight() or 0
    if w < 10 or h < 10 or #st == 0 then return end
    -- fitted to the box, the zone's shape kept
    local minx, miny, maxx, maxy = 1, 1, 0, 0
    for _, s in ipairs(st) do
        minx, miny = math.min(minx, s[1]), math.min(miny, s[2])
        maxx, maxy = math.max(maxx, s[1]), math.max(maxy, s[2])
    end
    local pad = 14
    local sx = (w - 2 * pad) / math.max(0.05, maxx - minx)
    local sy = (h - 2 * pad) / math.max(0.05, maxy - miny)
    local sc = math.min(sx, sy)
    local ox = pad + ((w - 2 * pad) - (maxx - minx) * sc) / 2
    local oy = pad + ((h - 2 * pad) - (maxy - miny) * sc) / 2
    local function P(s) return ox + (s[1] - minx) * sc, -(oy + (s[2] - miny) * sc) end
    for i, s in ipairs(st) do
        local nx = st[i % #st + 1]
        local l = canvas.lines[i]
        if not l and canvas.CreateLine then
            l = canvas:CreateLine(nil, "ARTWORK")
            l:SetThickness(1.5)
            canvas.lines[i] = l
        end
        if l then
            local x1, y1 = P(s)
            local x2, y2 = P(nx)
            l:SetStartPoint("TOPLEFT", canvas, x1, y1)
            l:SetEndPoint("TOPLEFT", canvas, x2, y2)
            l:SetColorTexture(UI.RGBA("muted", 0.7))
            l:Show()
        end
        local d = canvas.dots[i]
        if not d then
            d = UI.RoundTex(canvas, "OVERLAY", "up", 1)
            canvas.dots[i] = d
        end
        local size = i == 1 and 9 or 6
        d:SetSize(size, size)
        UI.SetTexColor(d, i == 1 and "accent" or "up", i == 1 and 1 or 0.9)
        local x, y = P(s)
        d:ClearAllPoints()
        d:SetPoint("CENTER", canvas, "TOPLEFT", x, y)
        d:Show()
    end
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local function Line(parent, size, color)
    local fs = UI.Text(parent, size or 12, color or "text")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function BuildDetail(p)
    local d = UI.Panel(p, "bg1", "line")
    d.title = Line(d, 16, "text")
    d.title:SetPoint("TOPLEFT", 14, -12)
    d.title:SetPoint("RIGHT", -14, 0)
    -- (Update 125) two short lines, not one long one cut off: what an hour brings, then the lap
    d.sub = Line(d, 12, "text")
    d.sub:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -4)
    d.sub:SetPoint("RIGHT", -14, 0)
    d.sub2 = Line(d, 11, "dim")
    d.sub2:SetPoint("TOPLEFT", d.sub, "BOTTOMLEFT", 0, -3)
    d.sub2:SetPoint("RIGHT", -14, 0)
    d.map = UI.Panel(d, "bg0", "line")
    d.map:SetPoint("TOPLEFT", 14, -70)
    d.map:SetPoint("RIGHT", -14, 0)
    d.map:SetHeight(160)
    -- (the drawing keeps clear of the box's edges: nothing written inside it)
    d.canvas = CreateFrame("Frame", nil, d.map)
    d.canvas:SetPoint("TOPLEFT", 4, -4)
    d.canvas:SetPoint("BOTTOMRIGHT", -4, 4)
    -- what an hour brings, and what I'd do with it after: two columns
    d.left = CreateFrame("Frame", nil, d)
    d.left:SetPoint("TOPLEFT", d.map, "BOTTOMLEFT", 0, -10)
    d.left:SetPoint("RIGHT", d, "CENTER", -6, 0)
    d.left:SetHeight(120)
    d.right = CreateFrame("Frame", nil, d)
    d.right:SetPoint("TOPLEFT", d, "CENTER", 6, 0)
    d.right:SetPoint("TOP", d.left, "TOP")
    d.right:SetPoint("RIGHT", -14, 0)
    d.right:SetHeight(150)
    d.lh = Line(d.left, 12, "muted")
    d.lh:SetPoint("TOPLEFT")
    d.lh:SetText(L["What an hour brings, today"])
    d.rh = Line(d.right, 12, "muted")
    d.rh:SetPoint("TOPLEFT")
    d.rh:SetText(L["Best use"])
    d.lrows, d.rrows = {}, {}
    for i = 1, 4 do
        local a = CreateFrame("Frame", nil, d.left)
        a:SetHeight(18)
        a:SetPoint("TOPLEFT", 0, -6 - i * 20)
        a:SetPoint("RIGHT")
        a.l = Line(a, 12, "text")
        a.l:SetPoint("LEFT")
        a.r = Line(a, 12, "text")
        a.r:SetPoint("RIGHT")
        a.l:SetPoint("RIGHT", a.r, "LEFT", -8, 0)
        d.lrows[i] = a
        -- (Update 125) what to do, then why, on a line of its own (it was cut off on one); (Update 126) all four of
        -- what an hour brings, not three
        do
            local b = Line(d.right, 12, "text")
            b:SetPoint("TOPLEFT", 0, -20 - (i - 1) * 32)
            b:SetPoint("RIGHT")
            b.why = Line(d.right, 11, "dim")
            b.why:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
            b.why:SetPoint("RIGHT")
            d.rrows[i] = b
        end
    end
    d.start = UI.Button(d, L["Start run"], 120, 30, "primary", function() T.Start() end)
    d.start:SetPoint("BOTTOMLEFT", 14, 14)
    d.start:SetTip(L["Start run"], L["Counts what you pick from here and shows the route faintly on your minimap and world map. A quiet line under the minimap follows the run; right-click it to change how it shows."])
    d.show = UI.Button(d, L["Show on my map"], 10, 30, "default", function() T.ShowOnMap() end)
    d.show:FitText(24)
    d.show:SetPoint("LEFT", d.start, "RIGHT", 8, 0)
    d.note = Line(d, 11, "dim")
    d.note:SetPoint("LEFT", d.show, "RIGHT", 12, 0)
    d.note:SetPoint("RIGHT", -14, 0)
    return d
end

function T.Build(p)
    page = p
    T.bar = UI.GroupBar(p, "make")
    T.bar:SetPoint("TOPLEFT", 12, -8)
    T.kind = UI.Segmented(p, { { "herb", L["Herbs"] }, { "ore", L["Ore"] } }, function(v)
        state.kind = v
        T.Refresh()
    end, 22)
    T.kind:SetPoint("TOPLEFT", 12, -40)
    T.who = Line(p, 12, "dim")
    T.who:SetPoint("LEFT", T.kind, "RIGHT", 14, 0)
    T.mobs = UI.Button(p, L["Mob farms and dungeons"], 10, 22, "default", function() FT.ShowSub("make", "spots") end)
    T.mobs:FitText(20)
    T.mobs:SetPoint("TOPRIGHT", -12, -40)
    T.mobs:SetTip(L["Mob farms and dungeons"], L["Spots to farm mobs (skinning included), their drops, and dungeon runs: their own page, as before."])
    local box = UI.Panel(p, "bg1", "line")
    box:SetPoint("TOPLEFT", 12, -70)
    box:SetPoint("BOTTOMLEFT", 12, 12)
    box:SetWidth(380)
    T.box = box
    list = UI.List(box, {
        rowHeight = 52,
        setup = function(row)
            row.name = Line(row, 13, "text")
            row.name:SetPoint("TOPLEFT", 10, -6)
            row.gold = Line(row, 13, "accent")
            row.gold:SetPoint("TOPRIGHT", -14, -6)
            row.name:SetPoint("RIGHT", row.gold, "LEFT", -8, 0)
            row.what = Line(row, 11, "muted")
            row.what:SetPoint("TOPLEFT", 10, -22)
            row.what:SetPoint("RIGHT", -14, 0)
            row.runs = Line(row, 11, "dim")
            row.runs:SetPoint("TOPLEFT", 10, -36)
            row.runs:SetPoint("RIGHT", -14, 0)
        end,
        update = function(row, x)
            local r, e = x.r, x.e
            row.name:SetText(r.zone)
            -- (Update 125) out of reach: what it brings once you can pick it, dimmed (it said "no prices")
            local show = e
            if e.share == 0 then show = FT.Gather.Eval(r, FT.Gather.TopSkill(r)) end
            -- (Update 126) its best use: sold raw, or made into what your recipes pay more for
            local best = x.ok and FT.Gather.BestUse(r, e)
            local made = best and best.into and best.perHour > best.raw * 1.05
            local hour = made and best.perHour or show.perHour
            row.gold:SetText(hour > 0 and FT.C(e.share == 0 and "dim" or "accent", FT.Money(math.floor(hour), "short") .. L["/h"]) or FT.C("dim", L["no prices yet"]))
            if made then
                UI.FitBits(row.what, string.format(L["%s it into %s (raw: %s/h)"], best.call == "SMELT" and L["Smelt"] or L["Make"],
                    FT.ItemText(best.into, 24), FT.Money(math.floor(best.raw), "short")))
            else
                UI.FitBits(row.what, TopNames(show, 3))
            end
            if not x.ok and e.need then
                -- (Update 125, the finish check) said once in the line above the list: your skill; here, what it takes
                row.runs:SetText(FT.C("orange", string.format(L["Needs %s %d"], L[FT.Gather.SKILL[r.kind]], e.need)))
            else
                row.runs:SetText(RunsLine(x))
            end
            row:SetAlpha(x.ok and 1 or 0.6)
        end,
        isSelected = function(x) return x.r.key == state.picked end,
        onClick = function(x) state.picked = x.r.key; list:Refresh(); T.ShowDetail() end,
        onEnter = function(row, x)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(x.r.zone .. ": " .. L[KIND_WORD[x.r.kind]], 1, 1, 1)
            GameTooltip:AddLine(string.format(L["%d spawn points on a loop of %s yards; about %d nodes an hour, the ones you can pick %d."],
                x.r.pts, FT.Num(x.r.len), x.r.rate, math.floor(x.e.nodes + 0.5)), 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine(L["Gold an hour: those nodes at today's prices. Your own runs here replace the estimate."], 0.6, 0.64, 0.7, true)
            GameTooltip:Show()
        end,
    })
    list:SetPoint("TOPLEFT", 1, -1)
    list:SetPoint("BOTTOMRIGHT", -1, 1)
    list:SetEmptyText(L["No routes: Wolf Data isn't loaded (it comes with Wolf)."])
    detail = BuildDetail(p)
    detail:SetPoint("TOPLEFT", box, "TOPRIGHT", 12, 0)
    detail:SetPoint("BOTTOMRIGHT", -12, 12)
    detail.canvas:SetScript("OnSizeChanged", function() if detail.r then DrawRoute(detail.canvas, detail.r) end end)
end

function T.ShowDetail()
    if not detail then return end
    local r = Picked()
    detail.r = r
    if not r then
        detail:Hide()
        return
    end
    detail:Show()
    local e = FT.Gather.Eval(r)
    detail.title:SetText(r.zone)
    -- (the finishing pass) nothing you can pick here yet: what it brings once you can, and the skill that takes
    local ahead = e.share == 0
    if ahead then
        local top = FT.Gather.TopSkill(r)
        e = FT.Gather.Eval(r, top)
        detail.sub:SetText(string.format(L["About %s an hour, once you have %s %d"], FT.Money(math.floor(e.perHour), "short"),
            L[r.kind == "ore" and "Mining" or "Herbalism"], top))
    else
        detail.sub:SetText(string.format(L["About %s an hour at today's prices"], FT.Money(math.floor(e.perHour), "short")))
    end
    detail.sub2:SetText(string.format(L["%d nodes an hour · a loop of %s yards · the gold dot is the start"], math.floor(e.nodes + 0.5), FT.Num(r.len)))
    DrawRoute(detail.canvas, r)
    for i, row in ipairs(detail.lrows) do
        local it = e.items[i]
        if it then
            row.l:SetText(FT.ItemText(it.id, 24) .. FT.C("dim", " x" .. FT.Num(math.floor(it.perHour + 0.5))))
            row.r:SetText(it.priced and FT.Money(math.floor(it.value), "short") or FT.C("dim", L["no price"]))
            row:Show()
        else
            row:Hide()
        end
    end
    local COLOR = { SELL = "up", HOLD = "teal", CRAFT = "orange", SMELT = "orange" }
    for i, fs in ipairs(detail.rrows) do
        local it = e.items[i]
        if it then
            local c = FT.Gather.CallFor(it.id)
            fs:SetText(FT.C(COLOR[c.call] or "text", L[c.call]) .. "  " .. FT.ItemText(it.id, 26))
            fs.why:SetText(c.why or "")
        else
            fs:SetText("")
            fs.why:SetText("")
        end
    end
    local cur = FT.Gather.Current()
    local running = cur and cur.key == r.key
    detail.start:SetLabel(running and L["Running"] or L["Start run"])
    detail.start:SetUsable(not running)
    detail.note:SetText(running and L["Right-click the line under your minimap to pause or end it."] or L["Counts only what you gather after Start run."])
end

function T.Start()
    local r = Picked()
    if not r then return end
    if FT.Gather.Start(r.key) then T.ShowDetail() end
end

function T.ShowOnMap()
    local r = Picked()
    if not r then return end
    FT.Gather.showKey = r.key
    if ToggleWorldMap and WorldMapFrame and not WorldMapFrame:IsShown() then pcall(ToggleWorldMap) end
    if WorldMapFrame and WorldMapFrame.SetMapID then pcall(WorldMapFrame.SetMapID, WorldMapFrame, r.map) end
    FT.Fire("FT_GATHER_ROUTE")
end

function T.Refresh()
    if not list then return end
    if state.kind ~= "herb" and state.kind ~= "ore" then state.kind = FT.Gather.MyKind() end
    local h, m = FT.Gather.Skill("herb"), FT.Gather.Skill("ore")
    -- one gathering profession: its routes, no switch; both or none: Herbs / Ore
    local one = (h > 0) ~= (m > 0)
    if one then state.kind = h > 0 and "herb" or "ore" end
    T.kind:SetShown(not one)
    T.who:ClearAllPoints()
    if one then T.who:SetPoint("TOPLEFT", 14, -44) else T.who:SetPoint("LEFT", T.kind, "RIGHT", 14, 0) end
    T.who:SetPoint("RIGHT", T.mobs, "LEFT", -12, 0)
    T.kind:SetValue(state.kind)
    -- (Update 125, the finish check) your skill said once, here; no profession: what to learn, once
    local skill = state.kind == "ore" and m or h
    local rows = FT.Gather.List(state.kind)
    -- (Update 126) the best for you, in one line: the route and what to do with it
    local bestLine
    local top = rows and rows[1]
    if skill > 0 and top and top.ok then
        local b = FT.Gather.BestUse(top.r, top.e)
        if b.into and b.perHour > b.raw * 1.05 then
            bestLine = string.format(L["Your best: %s, made into %s: about %s an hour."], top.r.zone, FT.ItemText(b.into, 24), FT.Money(math.floor(b.perHour), "short"))
        elseif b.raw > 0 then
            bestLine = string.format(L["Your best: %s, sold as you pick it: about %s an hour."], top.r.zone, FT.Money(math.floor(b.raw), "short"))
        end
    end
    T.who:SetText(skill == 0 and string.format(L["Learn %s to pick these. Here's what each route brings once you can."], L[state.kind == "ore" and "Mining" or "Herbalism"])
        or bestLine and FT.C("text", bestLine)
        or string.format(L["For you: level %d · Herbalism %d · Mining %d"], FT.Gather.Level(), h, m))
    list:SetItems(rows, true)
    if not state.picked or not FT.Gather.Route(state.picked) then state.picked = rows[1] and rows[1].r.key or nil end
    T.ShowDetail()
end
T.OnShow = T.Refresh

FT.On("FT_PRICES_CHANGED", function() if page and page:IsVisible() then FT.Debounce("gatherPage", 1, T.Refresh) end end)
FT.On("FT_SESSION_CHANGED", function() if page and page:IsVisible() then FT.Debounce("gatherPage", 0.3, T.Refresh) end end)
