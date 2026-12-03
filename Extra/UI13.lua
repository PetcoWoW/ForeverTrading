-- Wolf: The Desk (Update 86, the Advisor update) - the tab after Today. For someone who has never made gold: Wolf,
-- the fund manager with your gold, gives today's market in a line and then one plain list of what this character
-- should do - varied (a quick win, a farm or a gathering route, a craft, a flip, what to learn), each with the steps
-- to do it, and a click that opens the part of Wolf that has it. Its brain is Extra/Logic17.lua (FT.Desk).
-- No pop-ups, no sounds: a page you open.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.desk = T

local PAD = 12
local built

local KIND_WORD = { FARM = "FARM", GATHER = "GATHER", SELL = "SELL", BUY = "BUY", CRAFT = "CRAFT", DE = "CRAFT + DE",
    FLIP = "FLIP", WATCH = "BUY", LEARN = "LEARN", LEVEL = "LEVEL UP", RARE = "RARE FIND", ERRAND = "TO DO" }
local KIND_COLOR = { FARM = "orange", GATHER = "orange", SELL = "up", BUY = "blue", CRAFT = "accent", DE = "accent",
    FLIP = "blue", WATCH = "blue", LEARN = "teal", LEVEL = "teal", RARE = "purple", ERRAND = "muted" }
local KIND_ICON = { FARM = "Interface\\Icons\\Ability_Hunter_Pathfinding", GATHER = "Interface\\Icons\\INV_Misc_Flower_02",
    SELL = "Interface\\Icons\\INV_Misc_Coin_02", BUY = "Interface\\Icons\\INV_Misc_Bag_08",
    LEARN = "Interface\\Icons\\INV_Misc_Book_09", LEVEL = "Interface\\Icons\\INV_Misc_Note_01",
    ERRAND = "Interface\\Icons\\INV_Letter_15" }
-- the list's groups: the word in front of each line, and its colour
local GROUP = { setup = { "First", "muted" }, quick = { "Quick win", "up" }, pick = { "Wolf's pick", "accent" },
    ["or"] = { "Or", "orange" }, flip = { "Flip", "purple" }, invest = { "Spare gold?", "blue" }, more = { "Make more", "teal" } }
T.KIND_WORD, T.KIND_COLOR, T.GROUP = KIND_WORD, KIND_COLOR, GROUP

-- where a line takes you: the part of Wolf that has it
function T.Go(step)
    local go = step and step.go
    if not go then return end
    if go.page == "spots" then
        FT.ShowSub("make", "spots")
        -- the spot itself, picked out on the page (its name in the header's search)
        if go.spot and FT.FilterPage then FT.FilterPage(L[go.spot.n] or go.spot.n) end
    elseif go.page == "ah" then
        if FT.ahOpen and FT.SnipePanel and FT.SnipePanel.SetView then FT.SnipePanel.SetView(go.view) end
    elseif go.page == "craft" and go.recipe and FT.ShowCraft then
        FT.ShowCraft(go.recipe)
    elseif go.page == "level" then
        FT.SelectTab("craft")
        if FT.Tabs.craft and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end
    elseif go.page == "item" and go.id and FT.PeekItem then
        FT.PeekItem(go.id)
    end
end

local function GoText(step)
    local go = step and step.go
    if not go then return nil end
    if go.page == "ah" then return FT.ahOpen and L["opens it at the auction house"] or L["at the auction house"] end
    if go.page == "spots" then return L["opens the spot in Make gold > Farm"] end
    if go.page == "level" then return L["opens Craft > Level it up"] end
    if go.page == "craft" then return L["opens the recipe"] end
    return L["opens the item"]
end

-- the gold on a line's right, and the word under it
local function GoldText(x)
    if x.offer then return FT.C("teal", FT.Money(math.floor(x.offer), "short") .. L["/h"]), L["once learned"] end
    if x.rate then return "+" .. FT.Money(math.floor(x.rate), "short") .. L["/h"], L["an hour"] end
    if (x.gold or 0) > 0 then return "+" .. FT.Money(math.floor(x.gold), "short"), x.later and L["when it sells"] or "" end
    if x.cost then return FT.C("blue", FT.Money(math.floor(x.cost), "short")), L["goes in"] end
    return "", ""
end
T.GoldText = GoldText

local function StepsText(how)
    if not how then return "" end
    local bits = {}
    for i, h in ipairs(how) do bits[#bits + 1] = FT.C("accent", i .. ".") .. " " .. h end
    return table.concat(bits, "  ")
end

function T.Build(p)
    -- the top: Wolf's portrait, the greeting, who you are, and today's market in a line
    local head = UI.Panel(p, "bg1", "accent")
    head:SetPoint("TOPLEFT", PAD, -PAD)
    head:SetPoint("TOPRIGHT", -PAD, -PAD)
    head:SetHeight(UI.RowH(96))
    T.head = head
    T.portrait = UI.Portrait(head, 56, FT.LOGO)
    T.portrait:SetPoint("LEFT", 20, 0)
    T.name = UI.Text(head, 11, "accent")
    T.name:SetPoint("TOPLEFT", T.portrait, "TOPRIGHT", 30, 6)
    T.name:SetText(L["THE DESK"])
    T.greet = UI.Text(head, 18, "text")
    T.greet:SetPoint("TOPLEFT", T.name, "BOTTOMLEFT", 0, -4)
    T.greet:SetPoint("RIGHT", head, "RIGHT", -20, 0)
    T.who = UI.Text(head, 11, "muted")
    T.who:SetPoint("TOPLEFT", T.greet, "BOTTOMLEFT", 0, -6)
    T.who:SetPoint("RIGHT", head, "RIGHT", -20, 0)
    if T.who.SetWordWrap then T.who:SetWordWrap(false) end
    T.market = UI.Text(head, 12, "text")
    T.market:SetPoint("TOPLEFT", T.who, "BOTTOMLEFT", 0, -6)
    T.market:SetPoint("RIGHT", head, "RIGHT", -20, 0)
    if T.market.SetWordWrap then T.market:SetWordWrap(false) end

    -- the list
    local box = UI.Panel(p, "bg1", "line")
    box:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -10)
    box:SetPoint("BOTTOMRIGHT", -PAD, PAD)
    T.box = box
    box.title = UI.Text(box, 14, "text")
    box.title:SetPoint("TOPLEFT", 16, -12)
    box.title:SetText(L["Today's money list"])
    box.sub = UI.Text(box, 11, "dim", "RIGHT")
    box.sub:SetPoint("TOPRIGHT", -16, -14)
    box.sub:SetText(L["Click a line: Wolf opens where it's done."])
    box.rule = UI.HLine(box, "line", 0.5)
    box.rule:SetPoint("TOPLEFT", 8, -36)
    box.rule:SetPoint("TOPRIGHT", -8, -36)
    box.score = UI.Text(box, 11, "dim")
    box.score:SetPoint("BOTTOMLEFT", 16, 10)
    box.score:SetPoint("RIGHT", box, "RIGHT", -16, 0)
    box.list = UI.List(box, {
        rowHeight = UI.RowH(70),
        setup = function(row)
            row.icon = UI.Icon(row, 34)
            row.icon:SetPoint("TOPLEFT", 12, -10)
            row.group = UI.Text(row, 11, "accent")
            row.group:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, 1)
            row.gold = UI.Text(row, 14, "up", "RIGHT")
            row.gold:SetPoint("TOPRIGHT", -16, -10)
            row.goldSub = UI.Text(row, 10, "dim", "RIGHT")
            row.goldSub:SetPoint("TOPRIGHT", row.gold, "BOTTOMRIGHT", 0, -3)
            row.title = UI.Text(row, 13, "text")
            row.title:SetPoint("LEFT", row.group, "RIGHT", 8, 0)
            row.title:SetPoint("RIGHT", row, "RIGHT", -130, 0)
            if row.title.SetWordWrap then row.title:SetWordWrap(false) end
            row.why = UI.Text(row, 11, "dim")
            row.why:SetPoint("TOPLEFT", row.group, "BOTTOMLEFT", 0, -5)
            row.why:SetPoint("RIGHT", row, "RIGHT", -130, 0)
            if row.why.SetWordWrap then row.why:SetWordWrap(false) end
            row.how = UI.Text(row, 11, "muted")
            row.how:SetPoint("TOPLEFT", row.why, "BOTTOMLEFT", 0, -5)
            row.how:SetPoint("RIGHT", row, "RIGHT", -16, 0)
            if row.how.SetWordWrap then row.how:SetWordWrap(false) end
            row.line = UI.HLine(row, "line", 0.35)
            row.line:SetPoint("BOTTOMLEFT", 8, 0)
            row.line:SetPoint("BOTTOMRIGHT", -8, 0)
        end,
        update = function(row, x)
            if x.id then row.icon:SetItem(x.id) else row.icon:SetIcon(KIND_ICON[x.kind] or FT.LOGO) end
            local g = GROUP[x.group] or { "", "accent" }
            row.group:SetText(FT.C(g[2], L[g[1]]) .. FT.C("dim", "  ·  ") .. FT.C(KIND_COLOR[x.kind] or "muted", L[KIND_WORD[x.kind] or x.kind]))
            row.title:SetText(x.title or "")
            local why = x.why or ""
            -- Wolf's pick says it in Wolf's voice first
            if x.group == "pick" then why = FT.C("accent", "\"" .. FT.Desk.Voice(x) .. "\"") .. FT.C("dim", "  ·  ") .. why end
            UI.FitBits(row.why, why)
            UI.FitBits(row.how, StepsText(x.how))
            local gold, sub = GoldText(x)
            row.gold:SetText(gold)
            row.goldSub:SetText(sub)
        end,
        onClick = function(x) T.Go(x) end,
        onEnter = function(row, x)
            GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
            GameTooltip:AddLine(x.title or "", 1, 1, 1, true)
            if x.why then GameTooltip:AddLine(x.why, 0.85, 0.87, 0.9, true) end
            if x.how then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L["How"], 1, 0.82, 0)
                for i, h in ipairs(x.how) do GameTooltip:AddLine(i .. ". " .. h, 0.85, 0.87, 0.9, true) end
            end
            local where = GoText(x)
            if where then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L["Click"] .. ": " .. where, 0.6, 0.64, 0.7)
            end
            GameTooltip:Show()
        end,
    })
    box.list:SetPoint("TOPLEFT", 4, -40)
    box.list:SetPoint("BOTTOMRIGHT", -4, 30)
    box.list:SetEmptyText(L["Wolf needs prices and your professions: open the auction house once, and each profession window once."])
    built = true
end

function T.Refresh()
    if not built then return end
    local ok, list, me = pcall(FT.Desk.List)
    if not ok then FT.Error(list) list, me = {}, FT.Desk.Me() end
    T.greet:SetText(FT.Desk.Greeting(me, true))
    UI.FitBits(T.who, FT.Desk.MeText(me))
    -- the market: the index and what it means, and what's climbing today
    local bits = {}
    local mt = FT.MarketIndex and FT.MarketIndex.Text()
    if mt then bits[#bits + 1] = mt end
    local hot = {}
    for _, r in ipairs(FT.Market and FT.Market.Movers and FT.Market.Movers(3, "ch1", true) or {}) do
        if r.id and r.ch1 and r.ch1 > 0 then hot[#hot + 1] = (FT.Name(r.id) or "?") .. " " .. FT.C("up", FT.Pct(r.ch1)) end
    end
    if #hot > 0 then bits[#bits + 1] = L["climbing"] .. ": " .. table.concat(hot, ", ") end
    UI.FitBits(T.market, #bits > 0 and table.concat(bits, FT.C("dim", "  ·  ")) or FT.C("dim", L["The market line starts once the price feed has a few days."]))
    T.box.list:SetItems(list)
    UI.FitBits(T.box.score, FT.DeskScore and FT.DeskScore.Text(7) or "")
    if FT.DeskScore then pcall(FT.DeskScore.Note, { steps = list }) end
end
T.OnShow = function() T.Refresh() end

for _, ev in ipairs({ "FT_MARKET_READY", "FT_CRAFTS_READY", "FT_INVENTORY_CHANGED", "FT_RECIPES_CHANGED", "FT_DEALS_READY",
    "FT_RARE_READY", "FT_JOURNAL_CHANGED" }) do
    FT.On(ev, function()
        if built and FT.currentTab == "desk" then FT.Debounce("deskRefresh", 1, T.Refresh) end
    end)
end
