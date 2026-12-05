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

local built

local KIND_WORD = { FARM = "FARM", GATHER = "GATHER", SELL = "SELL", BUY = "BUY", CRAFT = "CRAFT", DE = "CRAFT + DE",
    FLIP = "FLIP", WATCH = "BUY", LEARN = "LEARN", LEVEL = "LEVEL UP", RARE = "RARE FIND", ERRAND = "TO DO",
    MAIL = "MAIL", REPOST = "REPOST", HOLD = "HOLD", GOAL = "GOAL", DUNGEON = "DUNGEON" }
local KIND_COLOR = { FARM = "orange", GATHER = "orange", SELL = "up", BUY = "blue", CRAFT = "accent", DE = "accent",
    FLIP = "blue", WATCH = "blue", LEARN = "teal", LEVEL = "teal", RARE = "purple", ERRAND = "muted",
    MAIL = "teal", REPOST = "orange", HOLD = "blue", GOAL = "teal", DUNGEON = "orange" }
local KIND_ICON = { FARM = "Interface\\Icons\\Ability_Hunter_Pathfinding", GATHER = "Interface\\Icons\\INV_Misc_Flower_02",
    SELL = "Interface\\Icons\\INV_Misc_Coin_02", BUY = "Interface\\Icons\\INV_Misc_Bag_08",
    LEARN = "Interface\\Icons\\INV_Misc_Book_09", LEVEL = "Interface\\Icons\\INV_Misc_Note_01",
    ERRAND = "Interface\\Icons\\INV_Letter_15", MAIL = "Interface\\Icons\\INV_Letter_15",
    REPOST = "Interface\\Icons\\INV_Misc_Coin_02", GOAL = "Interface\\Icons\\Ability_Mount_RidingHorse",
    DUNGEON = "Interface\\Icons\\INV_Misc_Key_03", HOLD = "Interface\\Icons\\INV_Misc_Bag_08" }
-- (86.1, Jay: "the icon is wrong") a profession's own icon for learning or leveling one
local PROF_ICON = { Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing", Leatherworking = "Interface\\Icons\\Trade_LeatherWorking",
    Tailoring = "Interface\\Icons\\Trade_Tailoring", Alchemy = "Interface\\Icons\\Trade_Alchemy",
    Engineering = "Interface\\Icons\\Trade_Engineering", Enchanting = "Interface\\Icons\\Trade_Engraving",
    Mining = "Interface\\Icons\\Trade_Mining", Herbalism = "Interface\\Icons\\Spell_Nature_NatureTouchGrow",
    Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" }
function T.IconFor(x)
    return (x.prof and PROF_ICON[x.prof]) or KIND_ICON[x.kind] or FT.LOGO
end
-- the list's groups: the word in front of each line, and its colour
local GROUP = { setup = { "First", "muted" }, quick = { "Quick win", "up" }, pick = { "Wolf's pick", "accent" },
    ["or"] = { "Or", "orange" }, flip = { "Flip", "purple" }, invest = { "Spare gold?", "blue" }, more = { "Make more", "teal" },
    -- (Update 89) the book's lines
    sell = { "Sell call", "up" }, craft = { "From your bags", "accent" }, dip = { "Dip buy", "blue" },
    calendar = { "Timing", "teal" }, repost = { "Undercut", "orange" }, rare = { "Rare find", "purple" },
    farm = { "Farm", "orange" }, goal = { "Goal", "teal" }, first = { "Start here", "up" } }
T.KIND_WORD, T.KIND_COLOR, T.GROUP = KIND_WORD, KIND_COLOR, GROUP

-- where a line takes you: the part of Wolf that has it
function T.Go(step)
    local go = step and step.go
    if not go then return end
    if go.page == "spots" then
        -- (Update 87) the spot's own card: its drops in the web, what it needs, where it is - and Make gold a click on
        if go.spot and FT.Link then FT.Link.Open("spot", go.spot.n) return end
        FT.ShowSub("make", "spots")
        -- the spot itself, picked out on the page (its name in the header's search)
        if go.spot and FT.FilterPage then FT.FilterPage(L[go.spot.n] or go.spot.n) end
    elseif go.page == "ah" then
        -- (Update 89) the auction house tab is Wolf Flip: the line's item is the one Next acts on there
        local P = FT.SnipePanel
        if FT.ahOpen and P and P.SetView then
            if FT.OpenAHPanel then FT.OpenAHPanel() end
            P.SetView(FT.Flip and "flip" or go.view)
            if FT.Flip and go.id and P.PickItem then P.PickItem(go.id) end
        end
    elseif go.page == "craft" and go.recipe and FT.ShowCraft then
        FT.ShowCraft(go.recipe)
    elseif go.page == "level" then
        -- (Update 87) on the profession it's about
        if FT.Link then FT.Link.Open("level", go.prof or true) return end
        FT.SelectTab("craft")
        if FT.Tabs.craft and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end
    elseif go.page == "item" and go.id and FT.PeekItem then
        FT.PeekItem(go.id)
    elseif go.page == "dungeon" and go.name and FT.Link then
        FT.Link.Open("dungeon", go.name)
    end
end

-- (Update 89) one click to act: the line's button. Where the act needs the auction house and it isn't open, or the
-- line has no place to go (mail it, hold it), the Desk card with the steps
local ACT = { SELL = "Sell", REPOST = "Repost", BUY = "Buy", FLIP = "Buy", RARE = "Buy", WATCH = "Buy", CRAFT = "Craft",
    DE = "Craft", FARM = "Go", GATHER = "Go", DUNGEON = "Go", MAIL = "Steps", HOLD = "Why", LEARN = "Plan", LEVEL = "Plan",
    ERRAND = "Steps", GOAL = "Steps" }
function T.ActWord(x)
    local go = x and x.go
    if go and go.page == "ah" and not FT.ahOpen then return L["Steps"] end
    if not go then return L[ACT[x.kind] == "Why" and "Why" or "Steps"] end
    return L[ACT[x.kind] or "Open"]
end
function T.Act(x)
    local go = x and x.go
    if (not go or (go.page == "ah" and not FT.ahOpen)) and FT.DeskCard then FT.DeskCard.Show(x) return end
    T.Go(x)
end

-- the Desk card's button: where it takes you
function T.GoButton(step)
    local go = step and step.go
    if not go then return L["Got it"] end
    if go.page == "ah" then return FT.ahOpen and L["Open it at the auction house"] or L["Got it: to the auction house"] end
    if go.page == "spots" then return L["Open the spot's card"] end
    if go.page == "level" then return L["Open Level it up"] end
    if go.page == "craft" then return L["Open the recipe"] end
    if go.page == "dungeon" then return L["Open the dungeon's card"] end
    return L["Open the item"]
end

local function GoText(step)
    local go = step and step.go
    if not go then return nil end
    if go.page == "ah" then return FT.ahOpen and L["opens it at the auction house"] or L["at the auction house"] end
    if go.page == "spots" then return L["opens the spot in Make gold > Farm"] end
    if go.page == "level" then return L["opens Craft > Level it up"] end
    if go.page == "craft" then return L["opens the recipe"] end
    if go.page == "dungeon" then return L["opens the dungeon's card"] end
    return L["opens the item"]
end

-- the gold on a line's right, and the word under it
local function GoldText(x)
    if x.offer then return FT.C("teal", FT.Money(math.floor(x.offer), "short") .. L["/h"]), L["once learned"] end
    if x.rate then return "+" .. FT.Money(math.floor(x.rate), "short") .. L["/h"], L["an hour"] end
    if (x.gold or 0) > 0 then return "+" .. FT.Money(math.floor(x.gold), "short"), x.later and L["when it sells"] or "" end
    if x.kind == "GOAL" then return x.cost and FT.C("teal", FT.Money(math.floor(x.cost), "short")) or FT.C("up", L["ready"]), x.cost and L["to go"] or "" end
    if x.cost then return FT.C("blue", FT.Money(math.floor(x.cost), "short")), L["goes in"] end
    return "", ""
end
T.GoldText = GoldText

-- (Update 89, Jay: "the Desk and Today should just get merged") the Desk isn't a tab any more: its list is Today's
-- middle, "Your next moves" - the book for the character you're on (Extra/Logic20.lua), its chips (Wolf's read, bank
-- alt, leveling, main) on the panel's head. Today builds it here and fills it here.
function T.BuildBook(parent)
    local box = UI.Panel(parent, "bg1", "line")
    T.box = box
    box.title = UI.Text(box, 13, "muted")
    box.title:SetPoint("TOPLEFT", 12, -10)
    box.title:SetText(L["Your next moves"])
    if FT.Tabs.today and FT.Tabs.today.TitleIcon then FT.Tabs.today.TitleIcon(box, FT.Tabs.today.ICONS.moves) end
    -- (89.5, Jay) one Today for every character: no chips for bank alt, leveling, main
    box.title:SetPoint("RIGHT", box, "RIGHT", -12, 0)
    if box.title.SetWordWrap then box.title:SetWordWrap(false) end
    box.rule = UI.HLine(box, "line", 0.5)
    box.rule:SetPoint("TOPLEFT", 8, -32)
    box.rule:SetPoint("TOPRIGHT", -8, -32)
    box.list = UI.List(box, {
        rowHeight = UI.RowH(54),
        setup = function(row)
            row.icon = UI.Icon(row, 32)
            row.icon:SetPoint("LEFT", 12, 0)
            row.group = UI.Text(row, 11, "accent")
            row.group:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 12, 0)
            row.act = UI.Button(row, "", 64, 22, "ghost", function() if row.x then T.Act(row.x) end end)
            row.act:SetPoint("RIGHT", -12, 0)
            row.gold = UI.Text(row, 14, "up", "RIGHT")
            row.gold:SetPoint("TOPRIGHT", -88, -9)
            row.goldSub = UI.Text(row, 10, "dim", "RIGHT")
            row.goldSub:SetPoint("TOPRIGHT", row.gold, "BOTTOMRIGHT", 0, -3)
            row.title = UI.Text(row, 13, "text")
            row.title:SetPoint("LEFT", row.group, "RIGHT", 8, 0)
            row.title:SetPoint("RIGHT", row, "RIGHT", -200, 0)
            if row.title.SetWordWrap then row.title:SetWordWrap(false) end
            row.why = UI.Text(row, 11, "dim")
            row.why:SetPoint("TOPLEFT", row.group, "BOTTOMLEFT", 0, -5)
            row.why:SetPoint("RIGHT", row, "RIGHT", -200, 0)
            if row.why.SetWordWrap then row.why:SetWordWrap(false) end
            row.line = UI.HLine(row, "line", 0.35)
            row.line:SetPoint("BOTTOMLEFT", 8, 0)
            row.line:SetPoint("BOTTOMRIGHT", -8, 0)
        end,
        update = function(row, x)
            row.x = x
            row.act.label:SetText(T.ActWord(x))
            -- (95.5) the button says where it takes you
            local goes = GoText(x)
            row.act:SetTip(T.ActWord(x), goes and (L["Click: "] .. goes) or L["Click: the steps - what to do, and where."])
            if x.id then row.icon:SetItem(x.id) else row.icon:SetIcon(T.IconFor(x)) end
            local g = GROUP[x.group] or { "", "accent" }
            row.group:SetText(FT.C(g[2], L[g[1]]) .. FT.C("dim", "  ·  ") .. FT.C(KIND_COLOR[x.kind] or "muted", L[KIND_WORD[x.kind] or x.kind]))
            UI.FitClip(row.title, x.title or "")
            local why = x.why or ""
            -- the top line says it in Wolf's voice first
            if x.group == "pick" or x.top then why = FT.C("accent", "\"" .. FT.Desk.Voice(x) .. "\"") .. FT.C("dim", "  ·  ") .. why end
            UI.FitClip(row.why, why)
            local gold, sub = GoldText(x)
            row.gold:SetText(gold)
            -- how sure Wolf is, beside it
            local conf = FT.Book and FT.Book.ConfText(x) or ""
            row.goldSub:SetText((conf ~= "" and sub ~= "") and (conf .. FT.C("dim", " · ") .. sub) or (conf ~= "" and conf or sub))
        end,
        onClick = function(x)
            if FT.DeskCard then FT.DeskCard.Show(x) else T.Go(x) end
        end,
        onEnter = function(row, x)
            if x.id then
                UI.TipItem(row, x.id)
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(x.title or "", 1, 0.82, 0, true)
            else
                GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                GameTooltip:AddLine(x.title or "", 1, 1, 1, true)
            end
            if x.why then GameTooltip:AddLine(x.why, 0.85, 0.87, 0.9, true) end
            if x.how then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(L["How"], 1, 0.82, 0)
                for i, h in ipairs(x.how) do GameTooltip:AddLine(i .. ". " .. h, 0.85, 0.87, 0.9, true) end
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Click: the steps"] .. (GoText(x) and ("  ·  " .. T.ActWord(x) .. ": " .. GoText(x)) or ""), 0.6, 0.64, 0.7, true)
            GameTooltip:Show()
        end,
    })
    box.list:SetPoint("TOPLEFT", 4, -36)
    box.list:SetPoint("BOTTOMRIGHT", -4, 4)
    box.list:SetEmptyText(L["Wolf needs prices and your professions: open the auction house once, and each profession window once."])
    -- (Update 90, Jay) the moves as guide cards: each one's why in full (it wraps, never cut), its first step, the
    -- gold, and its button; the list stays behind it for an empty day's message
    box.guide = UI.Guide(box)
    box.guide:SetPoint("TOPLEFT", 4, -36)
    box.guide:SetPoint("BOTTOMRIGHT", -4, 4)
    built = true
    return box
end

-- the book, drawn: its lines, the chips, the mode in the title
function T.FillBook(box)
    box = box or T.box
    if not box then return end
    local ok, list, me = pcall(FT.Desk.List)
    if not ok then FT.Error(list) list, me = {}, FT.Desk.Me() end
    box.title:SetText(L["Your next moves"])
    box.list:SetItems(list)
    -- (Update 90) the cards: the list only when there's nothing to show (its message)
    local blocks = {}
    for _, x in ipairs(list or {}) do
        local g = GROUP[x.group] or { "", "accent" }
        local why = x.why or ""
        if x.group == "pick" or x.top then why = FT.C("accent", "\"" .. FT.Desk.Voice(x) .. "\"") .. FT.C("dim", "  ·  ") .. why end
        local gold, sub = GoldText(x)
        local conf = FT.Book and FT.Book.ConfText(x) or ""
        local under = (conf ~= "" and sub ~= "") and (conf .. FT.C("dim", " · ") .. sub) or (conf ~= "" and conf or sub)
        blocks[#blocks + 1] = { kind = "card", item = x.id, icon = not x.id and T.IconFor(x) or nil,
            left = FT.C(g[2], L[g[1]]),
            title = FT.C(KIND_COLOR[x.kind] or "muted", L[KIND_WORD[x.kind] or x.kind]) .. "  " .. (x.title or ""),
            lines = { why .. ((under and under ~= "") and (FT.C("dim", "  ·  ") .. FT.C("dim", under)) or "") },
            tip = x.how and x.how[1] and (L["First"] .. ": " .. x.how[1]) or nil,
            right = gold,
            act = { T.ActWord(x), function() T.Act(x) end },
            onClick = function() if FT.DeskCard then FT.DeskCard.Show(x) else T.Go(x) end end,
            onEnter = function(f) local fn = box.list.opts and box.list.opts.onEnter; if fn then fn(f, x) end end }
    end
    box.guide:SetBlocks(blocks, T.bookWas == #blocks)
    T.bookWas = #blocks
    box.guide:SetShown(#blocks > 0)
    box.list:SetShown(#blocks == 0)
    T.list, T.me = list, me
    if FT.DeskScore then pcall(FT.DeskScore.Note, { steps = list }) end
end

-- (old callers: the Desk's refresh is Today's)
function T.Refresh()
    local today = FT.Tabs.today
    if today and today.Refresh then today.Refresh() elseif T.box then T.FillBook(T.box) end
end
