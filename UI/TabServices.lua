-- Wolf: Make gold > Services (Update 124; it was Enchanting). Your shop: what trade asks for this week (enchants,
-- transmutes, portals, lockboxes, crafting with the customer's materials), who on your side can do each, what to
-- charge; your customers and tips; for an enchanter, the disenchant loop; and the most-asked thing to learn next.
-- Enchanting's materials as an investment are in Invest (ENCHANT DEMAND).
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.services = T

local page, list, loop, learn

local function Line(parent, size, color, justify)
    local fs = UI.Text(parent, size or 12, color or "text", justify)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

function T.Build(p)
    page = p
    T.bar = UI.GroupBar(p, "make")
    T.bar:SetPoint("TOPLEFT", 12, -8)
    -- your shop
    local top = UI.Panel(p, "bg1", "line")
    top:SetPoint("TOPLEFT", 12, -40)
    top:SetPoint("RIGHT", -12, 0)
    top:SetHeight(48)
    T.top = top
    top.title = Line(top, 16, "muted")
    top.title:SetPoint("LEFT", 14, 0)
    top.title:SetText(L["Your services"])
    top.skills = Line(top, 12, "text")
    top.skills:SetPoint("LEFT", top.title, "RIGHT", 18, 0)
    top.week = Line(top, 12, "muted")
    top.week:SetPoint("LEFT", top.skills, "RIGHT", 18, 0)
    top.open = UI.Check(top, L["Open for business"], function(on)
        FT.S.enchantCustomers = on and true or false
        FT.Fire("FT_SETTINGS_CHANGED", "enchantCustomers")
    end)
    top.open:SetPoint("RIGHT", -14, 0)
    if top.open.SetTip then top.open:SetTip(L["Open for business"], L["Someone asks for an enchant you know: one quiet line from Wolf with what to charge, and a Whisper link (you press Enter). Off: Wolf still counts what's asked, and says nothing."]) end
    -- what's asked
    local left = UI.Panel(p, "bg1", "line")
    T.left = left
    left:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -10)
    left:SetPoint("BOTTOMLEFT", 12, 40)
    left:SetPoint("RIGHT", p, "CENTER", 90, 0)
    left.head = Line(left, 13, "muted")
    left.head:SetPoint("TOPLEFT", 12, -10)
    left.head:SetText(L["What people ask for in trade, this week"])
    local COLS = { { "asked", L["Asked"], 140 }, { "mats", L["Mats now"], 90 }, { "tip", L["Tip"], 60 } }
    left.cols = {}
    local x = -150
    for i = #COLS, 1, -1 do
        local c = Line(left, 11, "dim", "RIGHT")
        left.cols[#left.cols + 1] = c
        c:SetPoint("TOPRIGHT", x, -12)
        c:SetWidth(70)
        c:SetText(COLS[i][2])
        x = x - 76
    end
    list = UI.List(left, {
        rowHeight = 30,
        setup = function(row)
            row.name = Line(row, 12, "text")
            row.name:SetPoint("LEFT", 10, 0)
            row.who = Line(row, 11, "dim", "RIGHT")
            row.who:SetPoint("RIGHT", -12, 0)
            row.who:SetWidth(132)
            row.tip = Line(row, 12, "muted", "RIGHT")
            row.tip:SetPoint("RIGHT", -150, 0)
            row.tip:SetWidth(70)
            row.mats = Line(row, 12, "muted", "RIGHT")
            row.mats:SetPoint("RIGHT", row.tip, "LEFT", -6, 0)
            row.mats:SetWidth(70)
            row.asked = Line(row, 12, "text", "RIGHT")
            row.asked:SetPoint("RIGHT", row.mats, "LEFT", -6, 0)
            row.asked:SetWidth(70)
            row.name:SetPoint("RIGHT", row.asked, "LEFT", -8, 0)
        end,
        update = function(row, x)
            row.name:SetText(x.label or "?")
            row.asked:SetText(x.asked > 0 and FT.Num(x.asked) or FT.C("dim", "-"))
            row.mats:SetText(x.mats and x.mats > 0 and FT.Money(math.floor(x.mats), "short") or FT.C("dim", "-"))
            row.tip:SetText(x.tip and x.tip > 0 and FT.Money(x.tip, "short") or FT.C("dim", "-"))
            if x.who then row.who:SetText(FT.C("up", x.who == L["you"] and L["You can"] or string.format(L["%s can"], x.who)))
            elseif x.learn then row.who:SetText(FT.C("accent", L["Learn it?"]))
            else row.who:SetText(FT.C("dim", L["Nobody on your side"])) end
        end,
        onEnter = function(row, x)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(x.label or "?", 1, 1, 1)
            GameTooltip:AddLine(string.format(L["Asked %d times this week in trade, while you were online."], x.asked), 0.8, 0.8, 0.8, true)
            local line = x.rid and FT.Customers and FT.Customers.ChargeLine(x.rid)
            if line then GameTooltip:AddLine(line, 0.87, 0.75, 0.42, true) end
            if x.rid then GameTooltip:AddLine(L["Click: the recipe, where to learn it and its materials."], 0.6, 0.64, 0.7, true) end
            GameTooltip:Show()
        end,
        onClick = function(x)
            if x.rid and FT.ShowRecipe then
                local d = FT.ENCHANT_DB[x.rid]
                FT.ShowRecipe({ rid = x.rid, name = d and d[1], enchant = true })
            end
        end,
    })
    list:SetPoint("TOPLEFT", 1, -30)
    list:SetPoint("BOTTOMRIGHT", -1, 1)
    list:SetEmptyText(L["Nothing asked for yet. It fills up the more you play."])
    -- the disenchant loop
    loop = UI.Panel(p, "bg1", "line")
    loop:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
    loop:SetPoint("RIGHT", -12, 0)
    loop:SetHeight(190)
    loop.head = Line(loop, 13, "muted")
    loop.head:SetPoint("TOPLEFT", 12, -10)
    loop.head:SetText(L["The disenchant loop"])
    loop.say = UI.Wrap(UI.Text(loop, 12, "text"))
    loop.say:SetPoint("TOPLEFT", 12, -32)
    loop.say:SetPoint("RIGHT", -12, 0)
    loop.rows = {}
    loop.labels = {}
    for i, k in ipairs({ "Buy them", "What they break into, after the cut", "Profit" }) do
        local l = Line(loop, 12, "muted")
        l:SetPoint("TOPLEFT", 12, -72 - i * 20)
        l:SetText(L[k])
        loop.labels[i] = l
        local v = Line(loop, 12, "text", "RIGHT")
        v:SetPoint("TOPRIGHT", -12, -72 - i * 20)
        loop.rows[i] = v
    end
    loop.go = UI.Button(loop, L["Add to Buy list"], 10, 24, "primary", function()
        local n = FT.Services.ShopLoop()
        loop.go:SetLabel(n > 0 and L["On your Buy list"] or L["Add to Buy list"])
    end)
    loop.go:FitText(20)
    loop.go:SetPoint("BOTTOMLEFT", 12, 12)
    -- learn next
    learn = UI.Panel(p, "bg1", "line")
    learn:SetPoint("TOPLEFT", loop, "BOTTOMLEFT", 0, -10)
    learn:SetPoint("RIGHT", -12, 0)
    learn:SetPoint("BOTTOM", left, "BOTTOM")
    learn.head = Line(learn, 13, "muted")
    learn.head:SetPoint("TOPLEFT", 12, -10)
    learn.head:SetText(L["Learn next"])
    learn.name = Line(learn, 13, "text")
    learn.name:SetPoint("TOPLEFT", 12, -32)
    learn.name:SetPoint("RIGHT", -12, 0)
    learn.say = UI.Wrap(UI.Text(learn, 11, "muted"))
    learn.say:SetPoint("TOPLEFT", 12, -52)
    learn.say:SetPoint("RIGHT", -12, 0)
    learn.open = UI.Button(learn, L["Where to learn it"], 10, 22, "default", function()
        local x = learn.x
        if x and x.rid then FT.ShowRecipe({ rid = x.rid, name = FT.ENCHANT_DB[x.rid][1], enchant = true }) end
    end)
    learn.open:FitText(18)
    learn.open:SetPoint("BOTTOMLEFT", 12, 10)
    -- where the numbers come from
    T.note = Line(p, 11, "dim")
    T.note:SetPoint("BOTTOMLEFT", 14, 16)
    T.note:SetPoint("RIGHT", -14, 0)
    T.note:SetText(L["Counted from trade chat while you're online."])
end

function T.Refresh()
    if not list then return end
    local SV = FT.Services
    -- the shop
    local E = FT.Enchant
    local skill = E and E.Skill and E.Skill()
    local can = SV.Can()
    local nE = 0
    for _ in pairs(can.enchants) do nE = nE + 1 end
    local bits = {}
    if skill then bits[#bits + 1] = string.format(L["Enchanting %d · %d known"], skill, nE) end
    if can.transmute then bits[#bits + 1] = L["Transmutes"] end
    if can.portal then bits[#bits + 1] = L["Portals"] end
    if can.lockpick then bits[#bits + 1] = L["Lockboxes"] end
    for prof in pairs(can.craft) do bits[#bits + 1] = L[prof] end
    T.top.skills:SetText(#bits > 0 and table.concat(bits, FT.C("dim", "  ·  ")) or FT.C("dim", L["No services on your side yet: what's asked shows what each would bring."]))
    local n, tips = SV.Customers(7)
    T.top.week:SetText(n > 0 and string.format(L["Last 7 days: %d customers · %s in tips"], n, FT.Money(tips, "short")) or "")
    T.top.open:SetChecked(FT.S.enchantCustomers ~= false)
    T.top.open:SetShown(nE > 0)
    -- what's asked
    local rows = SV.Rows()
    list:SetItems(rows, true)
    -- (the finish check) no column names over an empty list
    for _, c in ipairs(T.left.cols) do c:SetShown(#rows > 0) end
    -- the loop
    local l = SV.Loop()
    -- (Update 125, the finish check) no enchanter: one line, no empty rows or button
    local showRows = l ~= nil and l.n > 0
    for i, v in ipairs(loop.rows) do v:SetShown(showRows); loop.labels[i]:SetShown(showRows) end
    loop.go:SetShown(showRows)
    if not l then
        loop.say:SetText(L["For enchanters: buy greens that break into more than they cost. No enchanter on your account yet."])
    elseif l.n == 0 then
        loop.say:SetText(string.format(L["Nothing listed right now that breaks into more than it costs (your skill: %d)."], l.skill))
    else
        loop.say:SetText(string.format(L["%d greens and blues are listed under what they break into, for your skill (%d). I'd stop at %d."],
            #(FT.Enchant.Deals() or {}), l.skill, math.min(l.n, SV.LOOP_MAX)))
        loop.rows[1]:SetText(FT.Money(math.floor(l.buy), "short"))
        loop.rows[2]:SetText(FT.Money(math.floor(l.back), "short"))
        loop.rows[3]:SetText(FT.C(l.left >= 0 and "up" or "down", FT.SignedMoney(math.floor(l.left))))
        loop.go:SetUsable(true)
        loop.go:SetLabel(L["Add to Buy list"])
    end
    -- learn next
    local x = SV.LearnNext(rows)
    learn.x = x
    if x then
        learn.name:SetText(x.label)
        local c = FT.Customers and FT.Customers.Charge(x.rid)
        learn.say:SetText(string.format(L["Asked %d times this week, and nobody on your side knows it."], x.asked)
            .. (c and c.tip > 0 and (" " .. string.format(L["Each customer is a %s tip."], FT.Money(c.tip, "short"))) or ""))
        learn.open:Show()
    else
        learn.name:SetText(FT.C("dim", L["Nothing yet"]))
        learn.say:SetText(L["Once something you can't do is asked for 3 times in a week, it's here."])
        learn.open:Hide()
    end
end
T.OnShow = T.Refresh

FT.On("FT_SERVICES_ASKED", function() if page and page:IsVisible() then FT.Debounce("servicesPage", 1, T.Refresh) end end)
FT.On("FT_DEALS_READY", function() if page and page:IsVisible() then T.Refresh() end end)
