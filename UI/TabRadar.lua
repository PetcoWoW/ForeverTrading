-- Wolf: the Futures page (the tab key stays "radar") - what raiders will need before the raids and how
-- you make gold from it (FT.Futures). Two sections: Consumables (ranked by how many raiders burn how much, with the
-- key materials beside them) and Gear (the crafted pre-raid pieces). Every row has the move that's yours.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.radar = T

-- (Update 73) a tab of its own: Consumables, Gear, Onyxia's fire, a raid night's kit; which raid; the phase and the
-- basket on the line under the sections
-- (Update 75) Raid & PvP's Raid: two sections, Consumables (the night's kit as a strip on top) and Gear (pre-raid BiS
-- or Onyxia's fire)
local state = { section = "consumables", raid = "all", role = "melee", gear = "bis" }
local list, matList, head, sub, seg, box, matBox, matTitle, raidDD, roleSeg, kitShop

-- each move's colour, and its word on the chip
-- (Update 85, Jay) the same words as everywhere: BUY, SELL, CRAFT and GATHER (gatherers keep GATHER: it's what to
-- do with a profession that picks it). The line beside says which kind of buy or wait it is.
-- (Update 85.1, Jay) a tag is something to do. (85.4, Jay) every row has a call: HOLD for what you own, OVERPRICED
-- for what's already climbed (late to buy); a material at its usual price with nothing to do comes off the list
local MOVES = {
    CRAFT = { "CRAFT", "purple" }, HOLD = { "HOLD", "accent" }, SELL = { "SELL", "up" }, BUY = { "BUY", "blue" },
    DIP = { "BUY", "blue" }, STOCK = { "BUY", "blue" }, GATHER = { "GATHER", "orange" },
    -- (Update 115, Jay: "some of these don't have tags") every row says something: at its usual price, FAIR PRICE
    LATE = { "OVERPRICED", "down" }, NORECIPE = { "FAIR PRICE", "muted" }, NONE = { "FAIR PRICE", "muted" },
    STEADY = { "FAIR PRICE", "muted" }, FARM = { "FARM", "orange" }, STOCKUP = { "STOCK", "teal" },
}
-- a move's place in the tag order
local MOVE_VERB = { CRAFT = "CRAFT", HOLD = "HOLD", SELL = "SELL", BUY = "BUY", DIP = "BUY", STOCK = "BUY", GATHER = "FARM",
    LATE = "PASS", NORECIPE = "WAIT", NONE = "WAIT", STEADY = "WAIT", FARM = "FARM", STOCKUP = "STOCK" }
T.MOVE_VERB = MOVE_VERB
local function MoveOrder(rows)
    -- (85.5) overpriced or at its usual price, and you can gather, farm or craft it for less: that's the move
    for _, x in ipairs(rows or {}) do
        if x.id and (x.move == "LATE" or x.move == "STEADY") and FT.Farm and FT.Farm.Way then
            local w = FT.Farm.Way(x.id)
            if w then x.move, x.moveText = (w.kind == "CRAFT" and "CRAFT") or (w.kind == "GATHER" and "GATHER") or "FARM", w.text end
        end
    end
    return FT.TagOrder(rows, function(x) return MOVE_VERB[x.move or "STEADY"] or "WAIT" end)
end
T.MoveOrder = MoveOrder
-- (for the tests) the two lists
function T.Lists() return list, matList end
local CONF_WORD = { confirmed = "confirmed", likely = "likely", unknown = "unknown" }

local function Chip(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(74, 16)
    c.bg = UI.RoundTex(c, "BACKGROUND", "muted", 0.2)
    c.bg:SetAllPoints()
    c.text = UI.Text(c, 10, "muted", "CENTER")
    c.text:SetPoint("CENTER")
    function c:SetMove(move)
        local m = MOVES[move] or MOVES.STEADY
        UI.SetTexColor(self.bg, m[2], m[3] and 0 or 0.22)
        UI.SetTextColor(self.text, m[2])
        self.text:SetText(L[m[1]])
    end
    return c
end

local function Change(v)
    if not v then return FT.C("dim", "—") end
    return FT.Pct(v) .. FT.C("dim", " " .. L["7d"])
end

local function RowSetup(row)
    row.rank = UI.Text(row, 13, "accent", "RIGHT")
    row.rank:SetPoint("LEFT", 4, 0)
    row.rank:SetWidth(28)
    row.icon = UI.Icon(row, 28)
    row.icon:SetPoint("LEFT", 38, 0)
    row.name = UI.Text(row, 12, "text")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 74, -7)
    row.name:SetPoint("RIGHT", row, "RIGHT", -190, 0)
    row.line = UI.Text(row, 11, "muted")
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 74, 7)
    row.line:SetPoint("RIGHT", row, "RIGHT", -190, 0)
    for _, t in ipairs({ row.name, row.line }) do if t.SetWordWrap then t:SetWordWrap(false) end end
    row.price = UI.Text(row, 12, "text", "RIGHT")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -96, -7)
    row.ch = UI.Text(row, 11, "muted", "RIGHT")
    row.ch:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -96, 7)
    row.chip = Chip(row)
    row.chip:SetPoint("RIGHT", row, "RIGHT", -12, 0)
    row.sep = UI.HLine(row, "line", 0.5)
    row.sep:SetPoint("BOTTOMLEFT", 10, 0)
    row.sep:SetPoint("BOTTOMRIGHT", -10, 0)
end

local function MatSetup(row)
    row.icon = UI.Icon(row, 24)
    row.icon:SetPoint("LEFT", 10, 0)
    row.name = UI.Text(row, 12, "text")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 42, -7)
    row.name:SetPoint("RIGHT", row, "RIGHT", -150, 0)
    row.line = UI.Text(row, 10, "dim")
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 42, 7)
    row.line:SetPoint("RIGHT", row, "RIGHT", -150, 0)
    for _, t in ipairs({ row.name, row.line }) do if t.SetWordWrap then t:SetWordWrap(false) end end
    row.price = UI.Text(row, 11, "text", "RIGHT")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -88, -7)
    row.ch = UI.Text(row, 10, "muted", "RIGHT")
    row.ch:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -88, 7)
    row.chip = Chip(row)
    row.chip:SetSize(70, 16)
    row.chip:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.sep = UI.HLine(row, "line", 0.5)
    row.sep:SetPoint("BOTTOMLEFT", 8, 0)
    row.sep:SetPoint("BOTTOMRIGHT", -8, 0)
end


-- the header's own caution tape: gold with black words, striped edges, beside the title (still being built)
local SIGN_H = 20 -- (Update 72) the lead line has a row of its own under Make gold's (longer) section row
local function Tape(parent)
    local t = CreateFrame("Frame", nil, parent)
    t:SetSize(150, 16)
    local bg = t:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 0.78, 0.05, 1)
    local top = UI.HazardTape(t, 3)
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    local bottom = UI.HazardTape(t, 3)
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    local text = UI.Text(t, 9, "black", "CENTER")
    text:SetShadowOffset(0, 0)
    text:SetPoint("CENTER", 0, 0)
    text:SetText(L["UNDER CONSTRUCTION"])
    t:SetWidth(math.ceil(text:GetStringWidth()) + 18)
    t:EnableMouse(true)
    t:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(L["Futures is still being built"], 1, 0.82, 0)
        UI.TipWords(L["Built from the pre-raid study and today's market; the raids will teach it more."], true)
        GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return t
end

-- (v0.51) the PvP page draws its rows the same way
T.Chip, T.RowSetup, T.MatSetup, T.MOVES, T.Change = Chip, RowSetup, MatSetup, MOVES, Change

function T.Build(p)
    head = UI.Text(p, 16, "text")
    head:SetPoint("TOPLEFT", 12, -10 - SIGN_H)
    head:SetText(L["Raid prep"])
    T.sign = Tape(p)
    T.sign:SetPoint("LEFT", head, "RIGHT", 10, 0)
    T.sign:Hide() -- v0.42: Raid prep, a section of Make gold - no construction tape
    sub = UI.Text(p, 11, "dim")
    sub:SetPoint("TOPLEFT", head, "TOPRIGHT", 12, 1)
    if sub.SetWordWrap then sub:SetWordWrap(true) end
    if sub.SetMaxLines then sub:SetMaxLines(2) end
    sub:SetJustifyV("TOP")
    T.group = UI.GroupBar(p, "raidpvp")
    T.group:SetPoint("TOPLEFT", 12, -8)
    -- (Update 90, Jay) Raid night: your role's kit as a prep guide - what to buy, what to craft, what you have
    seg = UI.Segmented(p, { { "consumables", L["Consumables"] }, { "gear", L["Gear"] }, { "night", L["Raid night"] } }, function(v)
        state.section = v
        T.Layout()
        T.Refresh()
    end, 22)
    T.seg = seg
    head:Hide()
    seg:SetPoint("LEFT", T.group, "RIGHT", 16, 0)
    -- Gear: pre-raid BiS or Onyxia's fire
    -- (Update 80) and the raid crafts: every recipe that takes the raids' Malleable Essence, with their materials
    T.gearDD = UI.Dropdown(p, 190, { { "bis", L["Pre-raid BiS"] }, { "tier", L["Raid crafts"] }, { "fire", L["Onyxia's fire"] } },
        function(v) state.gear = v; T.Layout(); T.Refresh() end)
    T.gearDD:SetPoint("TOPRIGHT", -8, -8)
    T.gearDD:SetValue(state.gear)
    -- which raid: the Natural flasks work only in Hyjal Summit and the Barrow Deeps; Onyxia wants the Classic ones
    raidDD = UI.Dropdown(p, 190, { { "all", L["Every raid"] }, { "hyjal", L["Hyjal and Barrow Deeps"] }, { "onyxia", L["Onyxia's Lair"] } },
        function(v) state.raid = v; T.Refresh() end)
    raidDD:SetPoint("TOPRIGHT", -8, -8)
    raidDD:SetValue(state.raid)
    roleSeg = UI.Segmented(p, { { "all", L["Everyone"] }, { "tank", L["Tank"] }, { "melee", L["Melee"] }, { "rogue", L["Rogue"] },
        { "hunter", L["Hunter"] }, { "caster", L["Caster"] }, { "healer", L["Healer"] } }, function(v) state.role = v; FT.S.raidRole = v; T.Refresh() end, 22)
    -- (Update 112, Jay's pick "Raid 2") the role is yours, kept: your kit on top of the list, everyone else's under it
    state.role = (FT.S and FT.S.raidRole) or state.role
    roleSeg:SetValue(state.role)
    T.roleLabel = UI.Text(p, 11, "muted", "RIGHT")
    T.roleLabel:SetText(L["I raid as"])
    T.roleLabel:SetPoint("RIGHT", roleSeg, "LEFT", -6, 0)
    kitShop = UI.Button(p, L["Shopping list"], 10, 22, "default", function()
        local kit = FT.Futures.Kit(state.role, state.raid)
        local items = {}
        for _, x in ipairs(kit) do items[#items + 1] = { id = x.id, qty = x.uses, max = x.price and math.floor(x.price * 1.1) or nil } end
        FT.Shop.Click(kitShop, L["Wolf: raid night"], items) -- (Update 85) Wolf's Buy list, and Auctionator's
    end)
    kitShop:FitText(20)
    kitShop:SetPoint("TOPRIGHT", -8, -34)
    roleSeg:SetPoint("RIGHT", kitShop, "LEFT", -8, 0)
    kitShop:SetTip(L["Shopping list"], L["One raid night of this kit on the auction house tab's Buy list, first (a tenth over today's price at most), and an Auctionator shopping list too when it's installed."])
    sub:ClearAllPoints()
    sub:SetPoint("TOPLEFT", 14, -38)
    sub.allBits = true -- (a page's strip)
    sub:SetPoint("RIGHT", -8, 0)
    if sub.SetWordWrap then sub:SetWordWrap(false) end
    if sub.SetMaxLines then sub:SetMaxLines(1) end
    seg:SetValue(state.section)

    box = UI.Panel(p, "bg1", "line")
    list = UI.List(box, {
        rowHeight = UI.RowH(48), setup = RowSetup,
        update = function(row, x)
            -- (Update 112) a group's header: your kit, then everyone else's
            if x.header then
                row.icon:Hide()
                row.rank:SetText("")
                UI.FitBits(row.name, FT.C("accent", x.text))
                UI.FitBits(row.line, x.sub or "")
                UI.SetTextColor(row.line, "dim")
                row.price:SetText("")
                row.ch:SetText("")
                row.chip:Hide()
                return
            end
            row.icon:Show()
            row.chip:Show()
            row.icon:SetItem(x.id)
            local m = x.market
            if x.kit then
                row.rank:SetText("x" .. x.uses)
                row.name:SetText(FT.ItemText(x.id, 34) .. FT.C("dim", "  " .. (x.c.raids or L["every raid"])))
            elseif x.fire then
                row.rank:SetText("")
                row.name:SetText(FT.ItemText(x.id, 40))
            elseif x.tier then
                row.rank:SetText("")
                row.name:SetText(FT.ItemText(x.id, 34) .. FT.C("dim", "  " .. (L[x.prof] or x.prof or "")))
            elseif x.c then
                row.rank:SetText(x.rank and ("#" .. x.rank) or "")
                row.name:SetText(FT.ItemText(x.id, 34) .. FT.C("dim", "  " .. x.c.roles))
            else
                row.rank:SetText(tostring(x.g.specs))
                row.name:SetText(FT.ItemText(x.id, 34) .. FT.C("dim", "  " .. L[x.g.slot] .. ": " .. x.g.who))
            end
            -- (v0.51) next week's call, how sure, from Coming up (which came apart)
            local c = FT.Ahead and FT.Ahead.Call(x.id)
            local call = (c and c.sure >= 40) and (FT.C("dim", "  ·  ") .. FT.C(c.move >= 0 and "up" or "down", FT.An.Pc(c.move))
                .. FT.C("dim", " " .. L["next week"] .. ", " .. c.sure .. "% " .. L["sure"])) or ""
            if x.kit then
                local held = FT.Port.Here(x.id)
                local missing = math.max(0, (x.uses or 1) - held)
                call = FT.C("dim", "  ·  ") .. (x.only and FT.C("muted", string.format(L["only %s"], x.only)) or missing == 0 and FT.C("up", string.format(L["have %s: all of it"], FT.Num(held)))
                        or ((held > 0 and (string.format(L["have %s,"], FT.Num(held)) .. " ") or "") .. string.format(L["missing %s"], FT.Num(missing))))
                    .. FT.C("dim", "  ·  ") .. (x.total and string.format(L["%s for the night"], FT.Money(math.floor(x.total), "short")) or L["no price yet"])
                    .. (x.craft and FT.C("up", "  ·  " .. string.format(L["cheaper to craft: %s each"], FT.Money(math.floor(x.craft), "short"))) or "")
            end
            -- (Update 125, the finish check) no line starts with a separator: the call alone loses its leading dot
            local lineText = (x.moveText or "") .. call
            if (x.moveText or "") == "" then lineText = lineText:gsub("^|c%x%x%x%x%x%x%x%x%s*·%s*|r", "") end
            UI.FitBits(row.line, lineText)
            UI.SetTextColor(row.line, (MOVES[x.move] or MOVES.STEADY)[2])
            local cap = FT.PriceCap and FT.PriceCap(x.id)
            row.price:SetText((m.price and FT.Money(m.price, "short") or FT.C("dim", L["none listed"]))
                .. (cap and FT.C("dim", " / " .. FT.Money(cap, "short")) or ""))
            row.ch:SetText(Change(m.ch7))
            row.chip:SetMove(x.move)
        end,
        -- (Update 75) a click shows how it's made, here (its page is a button on the card)
        onClick = function(x) if x.header then return end if not UI.ItemClick(x.id) then T.ShowCard(x.id) end end,
        clickHint = L["its details on the right"],
        onEnter = function(row, x)
            if x.header then return end
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            local m = x.market
            if x.fire then
                UI.TipWords(x.note, true)
            elseif x.tier then
                GameTooltip:AddLine(string.format(L["A raid craft: it takes %d Malleable Essence of Nature, which only the raids give."], x.mall), 1, 0.82, 0, true)
                GameTooltip:AddDoubleLine(L["Materials at today's prices"], FT.Money(math.floor(x.cost)), 0.6, 0.64, 0.7, 1, 1, 1)
                GameTooltip:AddDoubleLine(L["Who makes it"], x.known and FT.Craft.KnownByText(x.r) or L["none of yours knows it"], 0.6, 0.64, 0.7, 1, 1, 1)
            elseif x.c then
                GameTooltip:AddLine(string.format(L["#%d for raids: %s"], x.rank or 0, x.c.roles), 1, 0.82, 0)
                UI.TipWords(x.c.note, true)
                GameTooltip:AddDoubleLine(L["How sure"], L[CONF_WORD[x.c.conf] or "?"] .. (x.c.raids and ("  ·  " .. x.c.raids) or ""), 0.6, 0.64, 0.7, 1, 1, 1)
            else
                GameTooltip:AddLine(string.format(L["Pre-raid BiS for %d specs: %s"], x.g.specs, x.g.who), 1, 0.82, 0, true)
            end
            GameTooltip:AddDoubleLine(L["Listed / sold a day"], FT.Num(m.listed or 0) .. " / " .. FT.Num(math.floor((m.perDay or 0) + 0.5)), 0.6, 0.64, 0.7, 1, 1, 1)
            if m.ch30 then GameTooltip:AddDoubleLine(L["Since its first weeks"], FT.Pct(m.ch30), 0.6, 0.64, 0.7, 1, 1, 1) end
            local c = FT.Ahead and FT.Ahead.Call(x.id)
            if c and c.sure >= 40 then
                UI.TipWords(FT.Ahead.SureLine(c), true)
            end
            local cap = FT.PriceCap and FT.PriceCap(x.id)
            if cap then GameTooltip:AddLine(string.format(L["The Black Market vendor sells it at %s, any amount: a ceiling no price goes past."], FT.Money(cap)), 0.95, 0.8, 0.4, true) end
            -- (Update 75) the materials went to the craft card (a click): the hover stays short
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(x.moveText or "", 0.4, 0.9, 0.4, true)
            GameTooltip:Show()
        end,
    })
    list:SetPoint("TOPLEFT", 1, -1)
    list:SetPoint("BOTTOMRIGHT", -1, 4)

    -- the key materials: what most of the list is made of
    matBox = UI.Panel(p, "bg1", "line")
    matBox:SetPoint("TOPRIGHT", -8, -40 - SIGN_H)
    matBox:SetPoint("BOTTOMRIGHT", -8, 8)
    matBox:SetWidth(360)
    matTitle = UI.Text(matBox, 12, "accent")
    matTitle:SetPoint("TOPLEFT", 10, -8)
    matTitle:SetText(L["Key materials"])
    local matSub = UI.Text(matBox, 10, "dim")
    T.matSub = matSub
    matSub:SetPoint("TOPLEFT", matTitle, "BOTTOMLEFT", 0, -2)
    matSub:SetPoint("RIGHT", matBox, "RIGHT", -10, 0)
    matSub:SetText(L["What most of the raid consumables are made of"])
    matList = UI.List(matBox, {
        rowHeight = UI.RowH(46), setup = MatSetup,
        update = function(row, x)
            if x.pending then
                row.icon:SetItem(nil)
                UI.FitBits(row.name, FT.C("accent", (x.name:gsub(" of Nature$", ""))))
                UI.FitBits(row.line, L["raid-only, from Dec 9"])
                row.price:SetText(FT.C("dim", "—"))
                row.ch:SetText("")
                row.chip:SetMove("STEADY")
                return
            end
            row.icon:SetItem(x.id)
            row.name:SetText(FT.ItemText(x.id, 26))
            local bits = { x.raidOnly and L["raid-only"] or x.per and string.format(L["%d raid enchants"], x.n or 0)
                or string.format(L["%d recipes"], #(x.into or {})) }
            if x.note then bits[#bits + 1] = FT.C("accent", x.note:match(": ([^;,]+)") or "") end
            if x.capped then bits[#bits + 1] = FT.C("accent", L["capped supply"]) end
            if x.held > 0 then bits[#bits + 1] = string.format(L["you hold %s"], FT.Num(x.held)) end
            if (x.gathered or 0) > 0 then bits[#bits + 1] = string.format(L["gathered %s"], FT.Num(x.gathered)) end
            UI.FitBits(row.line, table.concat(bits, "  ·  "))
            row.price:SetText(x.market.price and FT.Money(x.market.price, "short") or FT.C("dim", "—"))
            row.ch:SetText(Change(x.market.ch7))
            row.chip:SetMove(x.move)
        end,
        onClick = function(x) if x.id and not UI.ItemClick(x.id) then FT.PeekItem(x.id) end end,
        onEnter = function(row, x)
            if x.pending then
                GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                GameTooltip:AddLine(x.name, 1, 0.82, 0)
                UI.TipWords(x.ro.note, true)
                GameTooltip:Show()
                return
            end
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            if x.note then GameTooltip:AddLine(x.note, 0.95, 0.8, 0.4, true) end
            if x.ro then GameTooltip:AddLine(x.ro.note, 0.95, 0.8, 0.4, true) end
            if x.capped then GameTooltip:AddLine(x.capped, 0.95, 0.8, 0.4, true) end
            GameTooltip:AddLine(x.moveText or "", 0.4, 0.9, 0.4, true)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(L["Goes into"], 1, 0.82, 0)
            for i, id in ipairs(x.into or {}) do
                if i > 8 then break end
                UI.TipWords(FT.ItemText(id, 34))
            end
            GameTooltip:Show()
        end,
    })
    matList:SetPoint("TOPLEFT", 1, -40)
    matList:SetPoint("BOTTOMRIGHT", -1, 4)
    -- (Update 75) the craft card, where the key materials are (closing it brings them back)
    T.guide = UI.Guide(p)
    T.guide:SetPoint("TOPLEFT", 8, -40 - SIGN_H)
    T.guide:SetPoint("BOTTOMRIGHT", -8, 8)
    T.guide:Hide()
    T.card = UI.CraftCard(p)
    T.card:SetPoint("TOPRIGHT", -8, -40 - SIGN_H)
    T.card:SetPoint("BOTTOMRIGHT", -8, 8)
    T.card:SetWidth(360)
    T.card.onClose = function() T.Layout() end
    T.Layout()
end

function T.ShowCard(id)
    if not T.card then return FT.PeekItem(id) end
    T.card:ShowItem(id)
    T.Layout()
end

-- (Update 80) Gear's list: "bis", "tier" (raid crafts) or "fire"
function T.SetGear(v)
    state.gear = v
    if T.gearDD then T.gearDD:SetValue(v) end
    T.Layout()
    T.Refresh()
end

function T.SetSection(v)
    -- (Update 75) the old sections by their old names
    if v == "kit" then v = "consumables" elseif v == "fire" then v, state.gear = "gear", "fire" end
    state.section = v
    if T.card then T.card:Hide() end
    if T.seg and T.seg.SetValue then T.seg:SetValue(v) end
    T.Layout()
    T.Refresh()
end

-- Consumables: the list and the key materials beside it; Gear, Onyxia's fire, the kit: the list, wide
function T.Layout()
    if not box then return end
    -- (Update 90) Raid night: the guide over the whole page
    local night = state.section == "night"
    if T.guide then T.guide:SetShown(night) end
    box:SetShown(not night)
    if night then
        matBox:Hide()
        if T.card then T.card:Hide() end
        roleSeg:Show(); kitShop:Show(); raidDD:Show(); T.gearDD:Hide(); T.roleLabel:Show()
        sub:SetPoint("RIGHT", T.roleLabel, "LEFT", -12, 0)
        return
    end
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 8, -40 - SIGN_H)
    box:SetPoint("BOTTOMLEFT", 8, 8)
    if T.card and T.card:IsShown() then
        matBox:Hide()
        box:SetPoint("RIGHT", T.card, "LEFT", -8, 0)
    elseif state.section == "consumables" or state.gear == "tier" then
        matBox:Show()
        box:SetPoint("RIGHT", matBox, "LEFT", -8, 0)
    else
        matBox:Hide()
        box:SetPoint("RIGHT", -8, 0)
    end
    local kit = state.section == "consumables"
    roleSeg:SetShown(kit)
    kitShop:SetShown(kit)
    raidDD:SetShown(kit)
    T.roleLabel:SetShown(kit)
    T.gearDD:SetShown(not kit)
    sub:SetPoint("RIGHT", kit and T.roleLabel or sub:GetParent(), kit and "LEFT" or "RIGHT", kit and -12 or -8, 0)
end

-- the raid-only material first in the materials list: watched from the day it's listed
local function RaidOnlyRow()
    local F = FT.Futures
    local roID, ro = F.RaidOnly()
    if not ro then return nil end
    if roID then
        local m = F.Market(roID)
        return { id = roID, raidOnly = true, ro = ro, market = m, held = FT.Port.Count(roID), into = {},
            move = (m.ch7 and m.ch7 <= -0.1) and "DIP" or "STEADY",
            moveText = (m.ch7 and m.ch7 <= -0.1) and L["Falling as more raiders disenchant: buy when it settles"] or L["New from the raids: watch where it settles"] }
    end
    -- (Update 84, Jay) not found yet: no row (it shows the day it's first seen)
    return nil
end

-- (Update 84, Jay) a material nobody can get yet (never seen on the auction house, none of yours holds it): left out
-- until it first shows up
function T.Gettable(x)
    if not (x and x.id) then return x ~= nil end
    if (x.held or 0) > 0 or FT.Port.Count(x.id) > 0 then return true end
    local m = x.market
    if m and m.price then return true end
    return FT.Price(x.id) ~= nil or (FT.VendorItem and FT.VendorItem(x.id)) or false
end

-- the line under the sections: where the raids are, and the basket
local function Strip()
    local F = FT.Futures
    local ph = F.Phase()
    local bits = { ph and FT.C(ph.color, ph.text) or F.Headline() }
    local b = F.Basket()
    if b then
        bits[#bits + 1] = string.format(L["raid basket %s"], FT.Money(math.floor(b.total), "short"))
            .. (b.ch7 and (" " .. FT.Pct(b.ch7) .. FT.C("dim", " " .. L["this week"])) or "")
    end
    return table.concat(bits, FT.C("dim", "  ·  "))
end
T.Strip = Strip

-- (Update 75) the list without what a vendor sells, priced items ranked first; what has no price yet goes last,
-- unranked, rather than taking #7-9
local function Ranked(items)
    local priced, none = {}, {}
    for _, row in ipairs(items) do
        if not (FT.VendorItem and FT.VendorItem(row.id)) then
            -- a copy: the study's rows are shared (the raid basket reads their ranks)
            local x = {}
            for k, v in pairs(row) do x[k] = v end
            if x.market and x.market.price then priced[#priced + 1] = x else none[#none + 1] = x end
        end
    end
    for i, x in ipairs(priced) do if x.rank then x.rank = i end end
    for _, x in ipairs(none) do x.rank, x.unpriced = nil, true; priced[#priced + 1] = x end
    return priced
end
T.Ranked = Ranked

-- (Update 75) the night's kit, one line: what this role burns in a night and how much of it you hold
local function KitLine()
    -- (Update 78) the kit you looked at last: the auction house tab's Buy list has it too
    T.kitRole, T.kitRaid = state.role, state.raid
    local kit, total = FT.Futures.Kit(state.role, state.raid)
    local have, need = 0, 0
    for _, x in ipairs(kit) do
        need = need + 1
        if FT.Port.Here(x.id) >= (x.uses or 1) then have = have + 1 end -- (91.1: on this character)
    end
    if need == 0 then return nil end
    return string.format(L["Your raid night (%s): %s"], L[state.role:gsub("^%l", string.upper)], FT.Money(math.floor(total), "short"))
        .. FT.C(have == need and "up" or "dim", "  ·  " .. string.format(L["you have %d of %d"], have, need))
end

-- (Update 90) the raid night as a prep guide: what's missing to buy, what's cheaper to craft (and what that takes),
-- what you have; each a card with how many the night takes, what you hold, what's missing and what it costs
function T.NightBlocks()
    local F = FT.Futures
    local kit, total = F.Kit(state.role, state.raid)
    local money = function(v) return FT.Money(math.floor((v or 0) + 0.5), "short") end
    local buy, craft, have = {}, {}, {}
    local buyCost, craftCost, n, ready = 0, 0, 0, 0
    for _, x in ipairs(kit) do
        n = n + 1
        local held = FT.Port.Here(x.id) -- (91.1) on the character going to raid; the others' said apart
        local missing = math.max(0, (x.uses or 1) - held)
        local each = x.craft or x.price
        local line = string.format(L["the night takes %s"], FT.Num(x.uses or 1)) .. FT.C("dim", "  ·  ")
            .. (missing == 0 and FT.C("up", string.format(L["have %s: all of it"], FT.Num(held)))
                or ((held > 0 and (string.format(L["have %s,"], FT.Num(held)) .. " ") or "") .. FT.C("down", string.format(L["missing %s"], FT.Num(missing))) .. FT.Port.AwayText(x.id)))
        local card = { kind = "card", left = "x" .. FT.Num(x.uses or 1), item = x.id, title = FT.ItemText(x.id, 40),
            lines = { line }, tip = x.c and x.c.raids and string.format(L["For: %s"], x.c.raids) or nil,
            right = missing > 0 and each and money(each * missing) or (missing == 0 and FT.C("up", L["have it all"]) or FT.C("dim", L["no price yet"])) }
        if missing == 0 then
            ready = ready + 1
            have[#have + 1] = card
        elseif x.craft and x.recipe then
            -- cheaper to craft: what the crafts take, against what you hold
            local q = math.max(x.recipe.outputQty or 1, 1)
            local crafts = math.ceil(missing / q)
            local e = FT.Craft.Eval(x.recipe)
            local mats = {}
            for _, part in ipairs(e and e.parts or {}) do
                local need = (part.qty or 1) * crafts
                local hold = math.min(FT.Port.Here(part.itemID), need)
                local vendor = part.source == "vendor" or part.source == "vendor~"
                mats[#mats + 1] = FT.Num(need) .. " " .. FT.ItemText(part.itemID, 22) .. " "
                    .. (hold >= need and FT.C("up", L["have them"]) or ((hold > 0 and (string.format(L["have %s,"], FT.Num(hold)) .. " ") or "")
                        .. FT.C("down", string.format(L["missing %s"], FT.Num(need - hold)))))
                    .. (vendor and FT.C("dim", " " .. L["vendor"]) or "")
            end
            card.lines[2] = FT.C("accent", string.format(L["craft %d (%s each, against %s to buy):"], crafts, money(x.craft), money(x.price)))
                .. " " .. table.concat(mats, FT.C("dim", "  ·  "))
            craftCost = craftCost + x.craft * missing
            craft[#craft + 1] = card
        else
            if each then buyCost = buyCost + each * missing end
            buy[#buy + 1] = card
        end
    end
    local blocks = {}
    if n == 0 then return blocks end
    blocks[#blocks + 1] = { kind = "box", icon = "Interface\\Icons\\INV_Misc_Map_01",
        title = FT.C("accent", L["Before raid night"]) .. "  " .. string.format(L["%s's kit for %s: %s"],
            L[(state.role:gsub("^%l", string.upper))], ({ all = L["every raid"], hyjal = L["Hyjal and Barrow Deeps"], onyxia = L["Onyxia's Lair"] })[state.raid] or L["every raid"], money(total)),
        lines = { string.format(L["You have %d of %d ready."], ready, n) .. " " .. L["The shopping list puts what's missing on your Buy list."] } }
    local function Part(title, cards, cost)
        if not cards[1] then return end
        blocks[#blocks + 1] = { kind = "section", title = title, range = string.format(L["%d items"], #cards),
            right = cost and cost > 0 and (FT.C("dim", L["to get"] .. " ") .. money(cost)) or "" }
        for _, c in ipairs(cards) do blocks[#blocks + 1] = c end
    end
    Part(L["To buy"], buy, buyCost)
    Part(L["To craft"], craft, craftCost)
    Part(L["You have them"], have, nil)
    return blocks
end

function T.Refresh()
    if not list then return end
    local F = FT.Futures
    if state.section == "night" then
        UI.FitBits(sub, KitLine() or Strip())
        T.guide:SetBlocks(T.NightBlocks(), T.nightFor == state.role .. state.raid)
        T.nightFor = state.role .. state.raid
        return
    end
    if state.section == "consumables" then
        UI.FitBits(sub, KitLine() or Strip())
        -- (85.4) every row a call: nothing to buy (nobody knows its recipe, none listed) comes off the list
        local items = {}
        for _, x in ipairs(Ranked(F.Consumables(state.raid))) do
            if x.move ~= "NORECIPE" and x.move ~= "NONE" and x.move ~= "STEADY" then items[#items + 1] = x end
        end
        list:SetEmptyText(L["The study's list is empty."])
        -- (Update 112, Jay: "if they click healer, it doesn't show them the healer consumes") your kit first, under its
        -- own header with what the night costs and what you have; everyone else's under it, ranked as before
        local kit, total = F.Kit(state.role, state.raid)
        local rows, mine = {}, {}
        if kit[1] then
            local ready = 0
            local counted = 0
            for _, k in ipairs(kit) do
                if not k.only then
                    counted = counted + 1
                    if FT.Port.Here(k.id) >= (k.uses or 1) then ready = ready + 1 end
                end
            end
            rows[#rows + 1] = { header = true, text = string.format(L["Your kit, as a %s"], L[(state.role:gsub("^%l", string.upper))]),
                sub = string.format(L["%d items · %s a night · you have %d ready"], counted, FT.Money(math.floor(total or 0), "short"), ready) }
            for _, k in ipairs(kit) do
                k.kit = true
                rows[#rows + 1] = k
                mine[k.id] = true
            end
            rows[#rows + 1] = { header = true, text = L["Everyone else's"], sub = L["What raiders buy, ranked: the market's side of raid night"] }
        end
        for _, x in ipairs(items) do if not mine[x.id] then rows[#rows + 1] = x end end
        list:SetItems(rows, true)
        matList:SetEmptyText(L["Working out the materials..."])
        local mats = {}
        -- (Update 73) the raid-only material first: watched from the day it's listed
        mats[#mats + 1] = RaidOnlyRow()
        for _, x in ipairs(F.Materials(10)) do if T.Gettable(x) then mats[#mats + 1] = x end end
        -- (Update 84) Stock ahead: and what raiders enchant with
        local seen = {}
        for _, x in ipairs(mats) do if x.id then seen[x.id] = true end end
        for _, x in ipairs(F.EnchantMats and F.EnchantMats(8) or {}) do
            if not seen[x.id] then mats[#mats + 1] = x end
        end
        matTitle:SetText(L["Stock ahead"])
        T.matSub:SetText(L["What raid consumables and raid enchants are made of"])
        matList:SetItems(MoveOrder(mats), true)
    elseif state.gear == "tier" then
        -- (Update 80) the raid crafts and what they're made of
        UI.FitBits(sub, F.TierHeadline())
        list:SetEmptyText(L["No raid crafts in the recipe data."])
        list:SetItems(F.TierPieces(), true)
        local mats = { RaidOnlyRow() }
        for _, x in ipairs(F.TierMats(14)) do mats[#mats + 1] = x end
        matTitle:SetText(L["Stock for raid crafts"])
        T.matSub:SetText(L["What they're made of: bought from the day the raids open"])
        matList:SetEmptyText(L["Working out the materials..."])
        matList:SetItems(MoveOrder(mats), true)
    elseif state.gear == "fire" then
        UI.FitBits(sub, Strip())
        list:SetEmptyText(L["Nothing on the fire list."])
        list:SetItems(F.Fire(), true)
    else
        UI.FitBits(sub, Strip())
        list:SetEmptyText(L["The study's list is empty."])
        -- (85.4) a piece nobody has listed and you can't make: no call, off the list
        local gear = {}
        for _, x in ipairs(F.Gear()) do if x.move ~= "NONE" then gear[#gear + 1] = x end end
        list:SetItems(gear, true)
    end
end
T.OnShow = T.Refresh
FT.On("FT_INVENTORY_CHANGED", function() if list and list:IsVisible() then FT.Debounce("futures", 1, T.Refresh) end end)
FT.On("FT_MARKET_READY", function() if list and list:IsVisible() then FT.Debounce("futures", 1, T.Refresh) end end)
FT.On("FT_RAID_ONLY_FOUND", function() if list and list:IsVisible() then FT.Debounce("radarPage", 1, T.Refresh) end end)
