-- Wolf: Make gold > Invest, as your fund (Update 124). Top: the fund (in how many positions, paid, worth now, free to
-- invest above your gold floor). Left: what I'd add this week - each idea a position: its reason, how many at
-- today's price, the way out, the worst case, how often calls like it were right; Take it / Not for me. Right: your
-- positions, each with one status (needs a look, ready to sell, on plan) and one line; a click opens its story.
-- Along the bottom: my record, by reason. The old lanes (Levelers, Futures, Hold) stay a click away.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.invest = T

local page, ideas, positions, story
local STATUS = { look = { "NEEDS A LOOK", "orange" }, sell = { "READY TO SELL", "up" }, plan = { "ON PLAN", "dim" } }

local function Line(parent, size, color, justify)
    local fs = UI.Text(parent, size or 12, color or "text", justify)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Stat(parent, title)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(120, 34)
    f.t = Line(f, 11, "dim")
    f.t:SetPoint("TOPLEFT")
    f.t:SetText(title)
    f.v = Line(f, 14, "text")
    f.v:SetPoint("TOPLEFT", 0, -15)
    return f
end

function T.Build(p)
    page = p
    T.bar = UI.GroupBar(p, "make")
    T.bar:SetPoint("TOPLEFT", 12, -8)
    -- the fund
    local top = UI.Panel(p, "bg1", "line")
    top:SetPoint("TOPLEFT", 12, -40)
    top:SetPoint("RIGHT", -12, 0)
    top:SetHeight(48)
    T.top = top
    top.title = Line(top, 16, "muted")
    top.title:SetPoint("LEFT", 14, 0)
    top.title:SetText(L["Your fund"])
    top.n = Stat(top, L["Positions"])
    top.n:SetPoint("LEFT", top.title, "RIGHT", 24, -2)
    top.worth = Stat(top, L["Worth now"])
    top.worth:SetPoint("LEFT", top.n, "RIGHT", 10, 0)
    top.free = Stat(top, L["Free to invest"])
    top.free:SetPoint("LEFT", top.worth, "RIGHT", 10, 0)
    top.lanes = UI.Button(top, L["The old lanes"], 10, 22, "default", function() FT.ShowSub("make", "levelmats") end)
    top.lanes:FitText(20)
    top.lanes:SetPoint("RIGHT", -10, 0)
    top.lanes:SetTip(L["The old lanes"], L["Levelers, Futures and Hold: every material with its call, as before."])
    top.note = Line(top, 11, "dim", "RIGHT")
    top.note:SetPoint("RIGHT", top.lanes, "LEFT", -12, 0)
    top.note:SetPoint("LEFT", top.free, "RIGHT", 12, 0)
    -- what I'd add
    local left = UI.Panel(p, "bg1", "line")
    left:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -10)
    left:SetPoint("BOTTOMLEFT", 12, 46)
    left:SetPoint("RIGHT", p, "CENTER", -6, 0)
    left.head = Line(left, 13, "muted")
    left.head:SetPoint("TOPLEFT", 12, -10)
    left.head:SetText(L["What I'd add this week"])
    ideas = UI.List(left, {
        rowHeight = 66,
        setup = function(row)
            row.tag = Line(row, 10, "muted")
            row.tag:SetPoint("TOPLEFT", 10, -6)
            row.name = Line(row, 13, "text")
            row.name:SetPoint("LEFT", row.tag, "RIGHT", 8, 0)
            row.buy = Line(row, 12, "text", "RIGHT")
            row.buy:SetPoint("TOPRIGHT", -14, -6)
            row.name:SetPoint("RIGHT", row.buy, "LEFT", -8, 0)
            row.why = Line(row, 11, "muted")
            row.why:SetPoint("TOPLEFT", 10, -24)
            row.why:SetPoint("RIGHT", -14, 0)
            row.out = Line(row, 11, "dim")
            row.out:SetPoint("TOPLEFT", 10, -40)
            row.out:SetPoint("RIGHT", -150, 0)
            row.take = UI.Button(row, L["Take it"], 10, 20, "primary", function() if row.item then FT.Invest.Take(row.item) end end)
            row.take:FitText(14)
            row.take:SetPoint("BOTTOMRIGHT", -14, 6)
            row.skip = UI.Button(row, L["Not for me"], 10, 20, "default", function() if row.item then FT.Invest.Skip(row.item) end end)
            row.skip:FitText(14)
            row.skip:SetPoint("RIGHT", row.take, "LEFT", -6, 0)
        end,
        update = function(row, x)
            row.tag:SetText(L[x.label])
            row.name:SetText(FT.ItemText(x.id, 26))
            row.buy:SetText(string.format(L["Buy %s now · %s"], FT.Num(x.qty), FT.Money(math.floor(x.cost), "short")))
            row.why:SetText(x.why or "")
            local bits = { x.out }
            bits[#bits + 1] = string.format(L["Worst case: %s"], FT.Money(math.floor(x.worst), "short"))
            if x.of >= 5 then bits[#bits + 1] = string.format(L["calls like this: %d of %d right"], x.right, x.of) end
            UI.FitBits(row.out, table.concat(bits, FT.C("dim", "  ·  ")))
        end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L[x.label] .. ": " .. (x.why or ""), 0.87, 0.75, 0.42, true)
            GameTooltip:AddLine(x.out, 0.8, 0.8, 0.8, true)
            GameTooltip:AddLine(string.format(L["Take it puts %s on the Wolf tab's Buy list at up to %s each, and the position here."],
                FT.Num(x.qty), FT.Money(math.floor(x.price * 1.1), "short")), 0.6, 0.64, 0.7, true)
            GameTooltip:Show()
        end,
    })
    ideas:SetPoint("TOPLEFT", 1, -30)
    ideas:SetPoint("BOTTOMRIGHT", -1, 1)
    ideas:SetEmptyText(L["Nothing I'd add right now: no call strong enough, or no prices yet."])
    -- your positions
    local right = UI.Panel(p, "bg1", "line")
    right:SetPoint("TOPLEFT", p, "CENTER", 6, 0)
    right:SetPoint("TOP", left, "TOP")
    right:SetPoint("BOTTOMRIGHT", -12, 46)
    right.head = Line(right, 13, "muted")
    right.head:SetPoint("TOPLEFT", 12, -10)
    right.head:SetText(L["Your positions"])
    right.book = UI.Button(right, L["Everything you hold: The Book"], 10, 20, "default", function() FT.ShowSub("you", "fund") end)
    right.book:FitText(14)
    right.book:SetPoint("TOPRIGHT", -8, -6)
    positions = UI.List(right, {
        rowHeight = 46,
        setup = function(row)
            row.name = Line(row, 13, "text")
            row.name:SetPoint("TOPLEFT", 10, -6)
            row.status = Line(row, 10, "dim")
            row.status:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
            row.money = Line(row, 11, "dim", "RIGHT")
            row.money:SetPoint("TOPRIGHT", -14, -7)
            row.line = Line(row, 11, "muted")
            row.line:SetPoint("TOPLEFT", 10, -24)
            row.line:SetPoint("RIGHT", -14, 0)
        end,
        update = function(row, x)
            row.name:SetText(FT.ItemText(x.id, 24) .. FT.C("dim", " x" .. FT.Num(x.qty)))
            local st = STATUS[x.status]
            row.status:SetText(x.waiting and FT.C("dim", L["TO BUY"]) or FT.C(st[2], L[st[1]]))
            row.money:SetText((x.paid and (L["paid"] .. " " .. FT.Money(math.floor(x.paid), "short") .. "  ·  ") or "")
                .. L["now"] .. " " .. (x.price and FT.Money(x.price, "short") or "?"))
            row.line:SetText(x.waiting and L["On the Wolf tab's Buy list."] or FT.C(x.status == "look" and "orange" or "muted", x.line or L[FT.Invest.REASONS[x.reason].out]))
        end,
        onClick = function(x) T.Story(x) end,
    })
    positions:SetPoint("TOPLEFT", 1, -30)
    positions:SetPoint("BOTTOMRIGHT", -1, 1)
    positions:SetEmptyText(L["No positions yet: take one of the ideas, or buy something Wolf backs."])
    -- my record, by reason
    T.record = Line(p, 11, "dim")
    T.record:SetPoint("BOTTOMLEFT", 14, 18)
    T.record:SetPoint("RIGHT", -14, 0)
end

function T.Refresh()
    if not ideas then return end
    local F = FT.Invest
    local pos = F.Positions()
    local sum = F.Summary(pos)
    T.top.n.v:SetText(FT.Num(sum.n))
    T.top.worth.v:SetText(FT.Money(math.floor(sum.worth), "short")
        .. (sum.paid > 0 and math.floor(sum.worth - sum.paid) ~= 0 and FT.C(sum.worth >= sum.paid and "up" or "down", "  " .. FT.SignedMoney(math.floor(sum.worth - sum.paid))) or ""))
    T.top.free.v:SetText(FT.Money(math.floor(sum.free), "short"))
    T.top.note:SetText(FT.Floor() > 0 and string.format(L["above your %s gold floor"], FT.Money(FT.Floor(), "short")) or "")
    local paused = FT.Fund and FT.Fund.Paused and FT.Fund.Paused()
    ideas:SetEmptyText(paused and L["Your loss guard is on: no new buys until you say go on in The Book."]
        or L["Nothing I'd add right now: no call strong enough, or no prices yet."])
    ideas:SetItems(F.Ideas(), true)
    positions:SetItems(pos, true)
    local bits = {}
    for _, k in ipairs(F.ORDER) do
        local r, n = F.Record(k)
        if n >= 5 then bits[#bits + 1] = string.format(L["%s %d of %d"], L[F.REASONS[k].label]:lower(), r, n) end
    end
    T.record:SetText(#bits > 0 and (FT.C("muted", L["My record, by reason:"]) .. "  " .. table.concat(bits, FT.C("dim", "  ·  ")))
        or FT.C("dim", L["My record by reason shows once enough calls of each kind are graded (5 or more)."]))
end
T.OnShow = T.Refresh

---------------------------------------------------------------------------
-- One position's story: what you paid, what it's worth, the reason (and whether it still holds), its price since, what
-- I'm watching, the plan now
---------------------------------------------------------------------------
function T.Story(x)
    if not story then
        story = UI.Dialog("WolfOfBootyBayPosition", 560, 400, { bar = true })
        story.close = UI.CloseButton(story, function() story:Hide() end)
        story.close:SetPoint("TOPRIGHT", -8, -8)
        story.kicker = Line(story, 11, "dim")
        story.kicker:SetPoint("TOPLEFT", 20, -16)
        story.title = Line(story, 18, "text")
        story.title:SetPoint("TOPLEFT", 20, -32)
        story.sub = Line(story, 12, "muted")
        story.sub:SetPoint("TOPLEFT", 20, -58)
        story.sub:SetPoint("RIGHT", -20, 0)
        story.note = UI.Wrap(UI.Text(story, 12, "orange"))
        story.note:SetPoint("TOPLEFT", 20, -80)
        story.note:SetPoint("RIGHT", -20, 0)
        story.spark = UI.Sparkline(story, 520, 90)
        story.spark:SetPoint("TOPLEFT", 20, -118)
        story.watchHead = Line(story, 12, "muted")
        story.watchHead:SetPoint("TOPLEFT", 20, -222)
        story.watchHead:SetText(L["What I'm watching"])
        story.watch = {}
        for i = 1, 4 do
            local fs = Line(story, 12, "text")
            fs:SetPoint("TOPLEFT", 20, -224 - i * 20)
            fs:SetPoint("RIGHT", -20, 0)
            story.watch[i] = fs
        end
        story.sell = UI.Button(story, L["Sell some now"], 10, 28, "primary", function()
            story:Hide()
            if FT.ahOpen and FT.OpenAHPanel then FT.OpenAHPanel(); FT.SnipePanel.SetView("sell")
            else FT.Tell(L["At the auction house, the Wolf tab's Sell list has it."]) end
        end)
        story.sell:FitText(24)
        story.sell:SetPoint("BOTTOMLEFT", 20, 16)
        story.closePos = UI.Button(story, L["Close the position"], 10, 28, "default", function()
            if story.x then FT.Invest.Close(story.x.id) end
            story:Hide()
        end)
        story.closePos:FitText(24)
        story.closePos:SetPoint("LEFT", story.sell, "RIGHT", 8, 0)
    end
    story.x = x
    story.kicker:SetText((L["POSITION"] .. " · " .. L[x.label]):upper())
    story.title:SetText(FT.ItemText(x.id, 30) .. FT.C("dim", " x" .. FT.Num(x.qty)))
    local worth = (x.price or 0) * x.qty
    story.sub:SetText((x.paid and string.format(L["Paid %s"], FT.Money(math.floor(x.paid * x.qty), "short")) .. "  ·  " or "")
        .. string.format(L["worth %s now"], FT.Money(math.floor(worth), "short"))
        .. (x.since and x.since > 0 and ("  ·  " .. string.format(L["held %d days"], x.since)) or ""))
    if x.status == "look" then
        story.note:SetText(L["The reason changed: "] .. (x.line or ""))
        UI.SetTextColor(story.note, "orange")
    else
        story.note:SetText(x.line or L[FT.Invest.REASONS[x.reason].out])
        UI.SetTextColor(story.note, "muted")
    end
    local values = {}
    for _, d in ipairs(FT.Hist and FT.Hist.Daily and FT.Hist.Daily(x.id, 30) or {}) do values[#values + 1] = d.c or d.low or d.p end
    if story.spark.SetValues then story.spark:SetValues(values, x.status == "look" and "orange" or "muted") end
    local why = x.call and x.call.why or {}
    for i, fs in ipairs(story.watch) do
        local w = why[i]
        fs:SetText(w and (FT.C(x.status == "look" and i == 1 and "orange" or "up", "·") .. "  " .. w) or "")
    end
    story.sell:SetUsable(not x.waiting)
    story:Show()
    story:Raise()
end

FT.On("FT_INVEST_CHANGED", function() if page and page:IsVisible() then T.Refresh() end end)
FT.On("FT_PRICES_CHANGED", function() if page and page:IsVisible() then FT.Debounce("fundPage", 1, T.Refresh) end end)
