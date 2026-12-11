-- Wolf: the item card (Update 84; this file was the last of 80.1's spares). (Update 85) rebuilt to the mock-up Jay
-- picked (D, the web): the 84 card was docked into the page, squeezed the web into labelled boxes and kept text the
-- mock-up never had.
local _, FT = ...
local UI = FT.UI
local L = FT.L

---------------------------------------------------------------------------
-- (Update 85, Jay) A click on an item anywhere but Market opens its card: its own window, solid and gold-edged, in
-- the middle of the screen over a dimmed Wolf. Drag it by its title bar (it remembers where you leave it); the X, Esc,
-- a click on the dimmed window or another tab closes it.
--  * The title: the item, its price, today's move, how much sells a day, and its tag.
--  * The web: the item in a gold ring in the middle, up to six things it crafts into in rings around it on faint
--    dotted rings and spokes. A strand thickens and brightens with the gold one craft earns per unit over selling it
--    raw; faint threads past each node hint at the next step out. Something crafted: what it's made from instead.
--    A node is a click: the card walks to that item, with a back arrow.
--  * Under it, three short lines - how to read it, what you hold and paid with the week's range, who buys it - and
--    Open in Market and Watch. Nothing else: the history, the long lists and the listing count are Market's.
-- Sizes and places are the mock-up's (Wolf 85 mock-ups, ItemCard): 400 x 628; the web 380 x 340.
-- (Update 85.1, Jay's notes on the card in game) a muted dark grey card with a grey edge; soft round glows behind the
-- icons, never a square (the round mask isn't in Forever's files, so the 85 rings drew as squares); a strand as thick
-- as its share of the best gold (straight: the curved pieces drew thick and thin at their joints); brighter labels
-- that never run off the web; the name further left and a bigger tag; under the web a grid of what matters (now,
-- usual, a day, listed, what you hold, the week), the call's reason and who buys it. An enchanting material shows the
-- raid enchants it goes into (Wolf only: Wolf Beta's card keeps the crafts).
---------------------------------------------------------------------------
local C = {}
FT.ItemCard = C

local W, H = 400, 652 -- (Update 87: 600, and the Desk's line and the links under it)
local WEB_W, WEB_H = 380, 300
local CX, CY = 190, 150 -- the middle, from the web's top left (y down)
local NODE, CENTER = 40, 56
local MAX_NODES = 6
local LABEL_W = 84
-- the six places, best first (x, y from the web's top left, y down), by how many there are; a label under each stays
-- inside the web and clear of the others
-- (85.4, Jay) spread out to the edges: more room around the middle for its text and the strands
local SLOTS = {
    [1] = { { 190, 44 } },
    [2] = { { 70, 44 }, { 310, 44 } },
    [3] = { { 70, 44 }, { 310, 44 }, { 190, 226 } },
    [4] = { { 70, 44 }, { 310, 44 }, { 70, 226 }, { 310, 226 } },
    [5] = { { 70, 44 }, { 310, 44 }, { 46, 140 }, { 334, 140 }, { 190, 226 } },
    [6] = { { 70, 44 }, { 310, 44 }, { 46, 140 }, { 334, 140 }, { 122, 226 }, { 258, 226 } },
}
-- a strand's thickness: 2 (nothing over selling it raw) to 4 (the best gold of the web), whole pixels. (85.1, Jay: 1
-- to 5 straight by share drew one thick strand and hairlines - the square root keeps the small ones visible)
local W_MIN, W_MAX = 2, 4
local WEIGHT = { 5, 4, 3, 3, 2, 1 } -- (85's by rank; kept for older callers)
-- a soft round glow from the minimap's own files: tinted and added on, it's round in any client (masks aren't)
local GLOW = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight"
-- (85.4, Jay: "the lines are very low resolution") the game's own flight-path line: a soft, smooth line inside a wide
-- see-through band, tinted (a plain colour line has stepped, pixelated edges at an angle). A file of the game's, so
-- a /reload is enough
local TAXI_LINE = "Interface\\TaxiFrame\\UI-Taxi-Line"
local TAXI_SCALE = 6 -- the band is about six times the line it draws
local SEGS = 1 -- a strand: one straight line (curves of short pieces drew thick and thin at their joints)
-- (88.1, Jay: "lines of different widths look jagged, not crisp") every strand one crisp width; the gold it carries
-- shows as brightness and a faint glow around it, and small lights run out along the strongest (option B: they move
-- only while the card is open - a few textures, nothing when it's closed)
local LINE_W, GLOW_W = 2, 4
local FLOW_LINKS, FLOW_DOTS, FLOW_PERIOD = 3, 2, 1.6
-- the card's own muted greys (any look)
local CARD_BG, BAR_BG, WEB_BG = { 0.105, 0.106, 0.114 }, { 0.135, 0.137, 0.147 }, { 0.072, 0.073, 0.080 }
local EDGE = { 0.30, 0.30, 0.32 }
C.W, C.H, C.WEB_W, C.WEB_H, C.NODE, C.CENTER, C.SLOTS, C.WEIGHT = W, H, WEB_W, WEB_H, NODE, CENTER, SLOTS, WEIGHT
C.LABEL_W, C.W_MIN, C.W_MAX = LABEL_W, W_MIN, W_MAX

-- a strand's thickness for a share of the best (0..1)
local function Weight(share)
    if not share or share <= 0 then return W_MIN end
    return math.floor(W_MIN + (W_MAX - W_MIN) * math.sqrt(math.min(1, share)) + 0.5)
end
C.Weight = Weight

local card, dim, history = nil, nil, {}

local function Money(v) return v and FT.Money(math.floor(v + 0.5), "short") or FT.C("dim", "—") end

-- who buys it, in a few plain words (nil: nothing Wolf knows of)
function C.Who(id)
    local who = {}
    local B = FT.Brain
    local imp = B and B.Importance and B.Importance(id, nil)
    local seen = {}
    local WORD = { raid = L["raiders"], input = L["raid potions"], tier = L["raid crafts"], turnin = L["reputation grinders"],
        crate = L["crate fillers"] }
    for _, t in ipairs(imp and imp.tags or {}) do
        local w = WORD[t]
        if w and not seen[w] then seen[w] = true; who[#who + 1] = w end
    end
    local em = FT.RAID_ENCHANT_MATS and FT.RAID_ENCHANT_MATS[id]
    if em or (FT.RAID_ENCHANT_FORMULAS and FT.RAID_ENCHANT_FORMULAS[id]) then who[#who + 1] = L["raid enchants"]
    elseif C.EnchantCount(id) > 0 then
        local n = C.EnchantCount(id)
        who[#who + 1] = string.format(n == 1 and L["enchanters (%d enchant)"] or L["enchanters (%d enchants)"], n)
    end
    local profs = B and B.Profs and B.Profs(id) or {}
    local names = {}
    for p in pairs(profs) do names[#names + 1] = L[p] or p end
    table.sort(names)
    if #names > 0 then who[#who + 1] = string.format(L["levelers (%s)"], table.concat(names, ", ", 1, math.min(2, #names))) end
    local teaches = FT.Web and FT.Web.Teaches and FT.Web.Teaches(id)
    if teaches then who[#who + 1] = string.format(L["crafters of %s"], FT.Name(teaches) or "?") end
    if #who == 0 then return nil end
    return table.concat(who, "  ·  ")
end

-- (85.3, Jay: "the web will always lead to something") every enchantment a material goes into: the game's own list
-- (FT.ENCHANT_DB, from the Blizzard API), the raid enchant study (Wolf only) and the leveling route's enchant steps.
-- { { name ("Bracer - Minor Stamina"), slot, qty, formula, raid, popular ("raid"/"PvP"), level ("21-70") }, ... },
-- raid and popular first, then the leveling route, then the most of it each
local enchCache = {}
FT.On("FT_SCAN_DONE", function() wipe(enchCache) end)
function C.EnchantList(id)
    local c = enchCache[id]
    if c then return c end
    local list, by = {}, {}
    local function Add(name, qty)
        name = tostring(name or ""):gsub("^Enchant ", "")
        if name == "" then return nil end
        local x = by[name]
        if not x then
            local slot = name:match("^(.-) %- ")
            x = { name = name, slot = slot and slot:lower(), qty = qty or 0 }
            by[name] = x
            list[#list + 1] = x
        elseif (qty or 0) > x.qty then x.qty = qty end
        return x
    end
    for _, d in pairs(FT.ENCHANT_DB or {}) do
        for k = 2, #d - 1, 2 do
            if d[k] == id then Add(d[1], d[k + 1]) end
        end
    end
    for _, e in ipairs(FT.RAID_ENCHANTS or {}) do
        local rg = e[4]
        for i = 1, #rg, 2 do
            if rg[i] == id then
                -- (the study's "Crusader" is the game's "Weapon - Crusader")
                local name = e[1]
                if not by[name] then
                    for _, y in ipairs(list) do if y.name:match(" %- (.+)$") == name then name = y.name break end end
                end
                local x = Add(name, rg[i + 1])
                x.raid, x.formula, x.slot = true, e.formula, e[2]
            end
        end
    end
    local pop = FT.Enchant and FT.Enchant.POPULAR or {}
    for _, x in ipairs(list) do x.popular = pop["Enchant " .. x.name] end
    local route = FT.LEVEL_ROUTES and FT.LEVEL_ROUTES.Enchanting
    for _, step in ipairs(route and route.main or {}) do
        local mats = step[9] or {}
        for k = 1, #mats, 2 do
            if mats[k] == id and step[4] == 0 then
                local x = Add(step[3], math.floor(mats[k + 1] / math.max(1, step[6] or 1) + 0.5))
                x.level = step[1] .. "-" .. step[2]
            end
        end
    end
    local function Rank(x) return (x.raid and 0) or (x.popular and 1) or (x.level and 2) or 3 end
    table.sort(list, function(a, b)
        if Rank(a) ~= Rank(b) then return Rank(a) < Rank(b) end
        if a.qty ~= b.qty then return a.qty > b.qty end
        return a.name < b.name
    end)
    enchCache[id] = list
    return list
end
function C.EnchantCount(id) return #C.EnchantList(id) end

-- an enchantment as a node: its own name on it, its slot and what it takes (or who wants it) under it
local function EnchantNode(x, most)
    -- the name as the game has it ("Bracer - Minor Stamina", two lines at most); under it how many and who
    local short = x.name
    if not short:find(" - ", 1, true) and x.slot then short = (x.slot:sub(1, 1):upper() .. x.slot:sub(2)) .. " - " .. short end
    local who = (x.raid and L["raiders"]) or (x.popular == "PvP" and L["PvP"]) or (x.popular and L["raiders"])
        or (x.level and string.format(L["lvl %s"], x.level)) or nil
    return { enchant = "Enchant " .. x.name, short = short, id = x.formula, color = "purple", who = who,
        w = most > 0 and Weight(x.qty / most) or W_MIN, sub = FT.C("purple", "x" .. x.qty .. (who and ("  ·  " .. who) or "")) }
end

-- the web around it: { nodes = { {id, gain, sub (the gain or the amount), w (strand weight)} }, raw, makes, eval }.
-- (85.3) what it goes into, in this order: the crafts with a price (thicker for more gold over selling it raw), every
-- enchantment it goes into (up to three beside crafts), then the professions' other crafts with it - so a material
-- always leads somewhere; something nothing uses: what it's made from
function C.Web(id)
    local nodes = {}
    local uses, raw = FT.Craft.BestUse(id)
    local priced, other, seen = {}, {}, {}
    for _, x in ipairs(uses or {}) do
        local out = x.recipe and x.recipe.output
        if out and out > 0 and not seen[out] then
            seen[out] = true
            if x.each then priced[#priced + 1] = { id = out, gain = raw and (x.each - raw) or nil, each = x.each }
            else other[#other + 1] = { id = out, prof = x.recipe.prof } end
        end
    end
    table.sort(priced, function(a, b) return (a.each or 0) > (b.each or 0) end)
    local ench = C.EnchantList(id)
    local nE = #priced > 0 and math.min(3, #ench) or math.min(MAX_NODES, #ench)
    local nP = math.min(#priced, MAX_NODES - nE)
    local best = 0
    for i = 1, nP do best = math.max(best, priced[i].gain or 0) end
    for i = 1, nP do
        local x = priced[i]
        local w = (x.gain == nil) and W_MIN or (best > 0 and Weight(math.max(0, x.gain) / best)) or W_MIN
        nodes[#nodes + 1] = { id = x.id, gain = x.gain, w = w,
            sub = x.gain and FT.C(x.gain >= 0 and "up" or "down", (x.gain >= 0 and "+" or "-") .. FT.Money(math.floor(math.abs(x.gain) + 0.5), "short"))
                or Money(x.each) }
    end
    local mostE = 0
    for i = 1, #ench do mostE = math.max(mostE, ench[i].qty) end
    for i = 1, #ench do
        if #nodes >= MAX_NODES then break end
        nodes[#nodes + 1] = EnchantNode(ench[i], mostE)
    end
    for _, x in ipairs(other) do
        if #nodes >= MAX_NODES then break end
        nodes[#nodes + 1] = { id = x.id, w = W_MIN, color = "line", sub = FT.C("dim", L[x.prof or ""] or x.prof or "") }
    end
    if #nodes > 0 then
        return { nodes = nodes, raw = raw, makes = true, enchants = (nP == 0 and #ench > 0) or nil,
            more = #priced + #ench + #other - #nodes }
    end
    -- crafted: what it's made from (every strand the same: it takes all of them)
    local r = UI.RecipeOf and UI.RecipeOf(id)
    local e = r and FT.Craft.Eval(r)
    if r and r.reagents then
        -- (Update 85.1) each strand as thick as its share of what the craft costs
        local cost, most = {}, 0
        for i, rg in ipairs(r.reagents) do
            if rg.itemID and i <= MAX_NODES then
                cost[i] = (rg.qty or 1) * (FT.VendorBuy and FT.VendorBuy(rg.itemID) or FT.Price(rg.itemID) or 0)
                most = math.max(most, cost[i])
            end
        end
        for i, rg in ipairs(r.reagents) do
            if i > MAX_NODES then break end
            if rg.itemID then
                nodes[#nodes + 1] = { id = rg.itemID, sub = FT.C("muted", (rg.qty or 1) .. " x " .. Money(FT.Price(rg.itemID))),
                    w = most > 0 and Weight((cost[i] or 0) / most) or 2 }
            end
        end
        return { nodes = nodes, eval = e, makes = false }
    end
    return { nodes = nodes }
end

-- a round icon: a soft glow of the item's quality behind it (no ring: a square ring drew around everything)
local ENCHANT_ICON = 136244 -- Trade_Engraving
local function Round(parent, size, ring)
    local f = CreateFrame("Button", nil, parent)
    f:SetSize(size, size)
    f.ring = f:CreateTexture(nil, "BORDER")
    f.ring:SetPoint("CENTER")
    f.ring:SetSize(size * 1.7, size * 1.7)
    f.ring:SetTexture(GLOW)
    f.ring:SetBlendMode("ADD")
    f.ring.tinted = true
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", ring, -ring)
    f.icon:SetPoint("BOTTOMRIGHT", -ring, ring)
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    function f:SetItem(itemID, enchant)
        -- (85.1 fix: "itemID and FT.Item()" kept only its first value, so every icon was the question mark)
        local icon
        if itemID then icon = select(3, FT.Item(itemID)) end
        self.icon:SetTexture(icon or (enchant and ENCHANT_ICON) or 134400)
        self.itemID = itemID
        if itemID and not icon then UI.WaitIcon(self) end
        -- the glow: the item's quality (a white or grey item: Wolf's gold, faint)
        local q = itemID and FT.GetItemInfo and select(3, FT.GetItemInfo(itemID))
        local qc = q and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
        if enchant then
            local c = UI.C.purple or UI.C.accent
            self.ring:SetVertexColor(c[1], c[2], c[3], 0.8)
        elseif qc then self.ring:SetVertexColor(qc.r, qc.g, qc.b, 0.75)
        else
            local c = UI.C.accent
            self.ring:SetVertexColor(c[1], c[2], c[3], 0.45)
        end
    end
    -- UI.WaitIcon draws an icon again with SetItem when it arrives
    f.tex = f.icon
    return f
end

-- the middle's price on its tag (the tag fits the words; no words, no tag)
function C.SetCenter(f, text)
    text = text or ""
    f.centerSub:SetText(text)
    f.centerTag:SetWidth(math.max(40, math.ceil(f.centerSub:GetStringWidth() or 0) + 14))
    f.centerTag:SetShown(text ~= "")
end

-- (Update 85.4, Jay: "add more" and "goes into raid potions" read like two buttons that did nothing) the call in one
-- plain sentence: what to do, how many, at what price, and why
function C.Sentence(call)
    if not call then return "" end
    local b = call.brain
    local why = b and b.plain
    local function M(v) return v and FT.Money(math.floor(v), "short") or nil end
    local v = FT.Verdict(call.kind) or call.kind
    local out
    if v == "BUY" then
        local qty = call.size and FT.Num(call.size) or L["a few"]
        local at = M((b and b.act) or call.entry)
        out = string.format(FT.Held(call.id) and L["Buy %s more"] or L["Buy %s"], qty) .. (at and (" " .. string.format(L["under %s"], at)) or "")
    elseif v == "SELL" then
        out = (b and b.act) and string.format(L["Sell at %s or more"], M(b.act)) or L["Sell"]
    elseif v == "HOLD" then
        out = (b and b.sellAt) and string.format(L["Hold: sell at %s or more"], M(b.sellAt)) or L["Hold"]
    elseif v == "PASS" then
        out = string.format(L["Overpriced: buy under %s"], M((b and b.under) or call.entry) or "?")
    elseif v == "STOCK" then
        out = string.format(FT.Held(call.id) and L["Stock: pick up more under %s"] or L["Stock up under %s"], M((b and b.act) or call.entry) or "?")
    elseif call.via then
        -- (85.5) gather it, farm it or craft it yourself: the way, then what buying would be
        return call.via.text
    else
        return call.text or ""
    end
    -- (Update 109, "does it sell at that price?") a sell price with its proof, before the why (the line is cut at
    -- the card's width): how many went that high this week
    local sp = (v == "SELL" and b and b.act) or (v == "HOLD" and b and b.sellAt)
    local proof, tone
    if sp and call.id and FT.SellsAtLine then proof, tone = FT.SellsAtLine(call.id, sp) end
    if proof then out = out .. FT.C("dim", " - ") .. FT.C(tone == "down" and "down" or "muted", proof) end
    if why and why ~= "" then out = out .. FT.C("dim", " - ") .. FT.C("muted", why) end
    return out
end

-- (85.4) a strand drawn with the flight-path line: smooth edges at any angle
function C.Smooth(l, color, alpha, w)
    if not (l and l.isLine and l.SetTexture) then return end
    l:SetTexture(TAXI_LINE)
    local c = type(color) == "table" and color or UI.C[color] or UI.C.accent
    l:SetVertexColor(c[1], c[2], c[3], math.min(1, (alpha or 1) + 0.15))
    l:SetThickness((w or 2) * TAXI_SCALE)
end

-- a small soft glow (round in any client), tinted the web's line colour
function C.Glow(parent, size)
    local t = parent:CreateTexture(nil, "BORDER")
    t:SetSize(size, size)
    t:SetTexture(GLOW)
    t:SetBlendMode("ADD")
    local c = UI.C.line
    t:SetVertexColor(c[1], c[2], c[3], 0.9)
    return t
end

local function Dot(parent, x, y, size, color, alpha)
    local t = parent:CreateTexture(nil, "BACKGROUND", nil, 1)
    t:SetSize(size, size)
    UI.SetTexColor(t, color, alpha)
    t:SetPoint("CENTER", parent, "TOPLEFT", x, -y)
    return t
end

-- (for the strands: the web's lines take bottom-left coordinates)
local function Up(y) return WEB_H - y end

local function Build()
    local win = _G.WolfOfBootyBayFrame
    if not win then return nil end
    -- the dimmed Wolf behind it: a click on it closes the card
    dim = CreateFrame("Button", nil, win)
    dim:SetAllPoints(win)
    dim:SetFrameStrata("DIALOG")
    dim:SetFrameLevel(1)
    dim.tex = dim:CreateTexture(nil, "BACKGROUND")
    dim.tex:SetAllPoints()
    dim.tex:SetColorTexture(0.016, 0.012, 0.008, 0.62)
    dim:SetScript("OnClick", function() C.Hide() end)
    dim:Hide()
    -- the window closed: the card goes with it
    win:HookScript("OnHide", function() C.Hide() end)

    local f = CreateFrame("Frame", "WolfOfBootyBayItemCard", UIParent)
    -- (the cleanup) taller with the larger text sizes: the grid's rows and the lines under it grow
    f:SetSize(W, H + 25 * (tonumber(FT.S and FT.S.textSize) or 0))
    f:SetFrameStrata("DIALOG")
    f:SetFrameLevel(20)
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    -- solid, whatever the look: the classic look's page fill lets the stone show through (it was the 84 card's
    -- "phased into the background")
    f.fill = f:CreateTexture(nil, "BACKGROUND")
    f.fill:SetColorTexture(CARD_BG[1], CARD_BG[2], CARD_BG[3], 1)
    f.fill:SetAllPoints()
    -- (Update 85.1, Jay) a muted grey edge, not gold
    UI.Border(f, EDGE)
    f:SetScript("OnHide", function() if dim then dim:Hide() end end)
    f:Hide()
    tinsert(UISpecialFrames, "WolfOfBootyBayItemCard")
    if FT.EscFirst then FT.EscFirst(f) end

    -- the title bar: grip, back, icon, name over price · today · a day, the tag, the X. Dragged to move the card
    local bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 1, -1)
    bar:SetPoint("TOPRIGHT", -1, -1)
    bar:SetHeight(50)
    bar.fill = bar:CreateTexture(nil, "BACKGROUND")
    bar.fill:SetColorTexture(BAR_BG[1], BAR_BG[2], BAR_BG[3], 1)
    bar.fill:SetAllPoints()
    bar:EnableMouse(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() f:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        local p, _, rp, x, y = f:GetPoint(1)
        if FT.db then FT.db.ui = FT.db.ui or {}; FT.db.ui.cardPos = { p, rp, math.floor(x + 0.5), math.floor(y + 0.5) } end
    end)
    f.bar = bar
    local edge = UI.Tex(bar, "BORDER", "line", 1)
    edge:SetHeight(1)
    UI.SetTexColor(edge, EDGE, 1)
    edge:SetPoint("BOTTOMLEFT")
    edge:SetPoint("BOTTOMRIGHT")
    -- the grip: six dots, two by three
    f.grip = CreateFrame("Frame", nil, bar)
    f.grip:SetSize(10, 16)
    f.grip:SetPoint("LEFT", 8, 0)
    for i = 0, 5 do
        local t = f.grip:CreateTexture(nil, "ARTWORK")
        t:SetSize(3, 3)
        UI.SetTexColor(t, "line", 1)
        t:SetPoint("TOPLEFT", (i % 2) * 5 + 1, -(math.floor(i / 2) * 5 + 1))
    end
    f.back = UI.Button(bar, "<", 10, 24, "default", function() C.Back() end)
    f.back:SetWidth(24)
    f.back:SetPoint("LEFT", f.grip, "RIGHT", 6, 0)
    f.back:SetTip(L["Back"], L["The item before."])
    f.icon = UI.Icon(bar, 30)
    -- (Update 85.1, Jay: the name a bit left) right after the grip; the back arrow takes its room only when there's
    -- an item to go back to (C.Fill)
    f.icon:EnableMouse(true)
    f.icon:SetScript("OnEnter", function(self)
        if f.kind and f.kind ~= "item" and FT.Link then FT.Link.Tip(self, f.kind, f.key)
        elseif f.itemID then UI.TipItem(self, f.itemID) end
    end)
    f.icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
    f.close = UI.Button(bar, "X", 10, 24, "default", function() C.Hide() end)
    f.close:SetWidth(24)
    f.close:SetPoint("RIGHT", -10, 0)
    -- (Update 85.1, Jay) a bigger tag
    f.badge = UI.Badge(bar, 76, 24)
    f.badge.fontSize = 13
    f.badge:SetPoint("RIGHT", f.close, "LEFT", -8, 0)
    f.name = UI.Text(bar, 16, "text")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, 1)
    f.name:SetPoint("RIGHT", f.badge, "LEFT", -8, 0)
    if f.name.SetWordWrap then f.name:SetWordWrap(false) end
    f.line = UI.Text(bar, 11, "dim")
    f.line:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
    f.line:SetPoint("RIGHT", f.badge, "LEFT", -8, 0)
    if f.line.SetWordWrap then f.line:SetWordWrap(false) end

    -- the web
    local web = CreateFrame("Frame", nil, f)
    web:SetSize(WEB_W, WEB_H)
    web:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 9, -10)
    web.bg = web:CreateTexture(nil, "BACKGROUND")
    web.bg:SetColorTexture(WEB_BG[1], WEB_BG[2], WEB_BG[3], 1)
    web.bg:SetAllPoints()
    UI.Border(web, EDGE, 0.8)
    f.web = web
    -- faint dotted rings, and spokes every 30 degrees (drawn once)
    for _, r in ipairs({ { 66, 54, 0.35 }, { 118, 96, 0.28 }, { 170, 136, 0.18 } }) do
        local rx, ry, a = r[1], r[2], r[3]
        local n = math.floor(2 * math.pi * math.sqrt((rx * rx + ry * ry) / 2) / 7)
        for i = 1, n do
            local t = 2 * math.pi * i / n
            Dot(web, CX + rx * math.cos(t), CY + ry * math.sin(t), 2, "line", a)
        end
    end
    f.spokes = {}
    for a = 0, 330, 30 do
        local l = UI.NewLine(web, "BACKGROUND")
        local t = math.rad(a)
        local ex, ey = CX + 190 * math.cos(t), CY + 150 * math.sin(t)
        ex, ey = math.max(1, math.min(WEB_W - 1, ex)), math.max(1, math.min(WEB_H - 1, ey))
        UI.PlaceLine(l, CX, Up(CY), ex, Up(ey), 1, "line", 0.12)
        f.spokes[#f.spokes + 1] = l
    end
    -- the strands (each a curve of SEGS pieces) and two outer threads with a dot for each node
    f.strands, f.threads, f.nodes, f.labels, f.halos = {}, {}, {}, {}, {}
    for i = 1, MAX_NODES do
        local s = {}
        local h = {}
        for k = 1, SEGS do h[k] = UI.NewLine(web, "BORDER") end
        for k = 1, SEGS do s[k] = UI.NewLine(web, "ARTWORK") end
        f.strands[i], f.halos[i] = s, h
        -- (85.1, Jay) the threads end in a soft glow, not a square dot
        f.threads[i] = { UI.NewLine(web, "BORDER"), UI.NewLine(web, "BORDER"), C.Glow(web, 14), C.Glow(web, 14) }
        local b = Round(web, NODE, 2)
        b:SetFrameLevel(web:GetFrameLevel() + 3)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(self, button)
            -- (Update 87) a node is any thing: a spot, a dungeon, a profession - the card walks there
            if self.link then C.Open(self.link[1], self.link[2], true) return end
            if not self.itemID then return end
            if button == "RightButton" and FT.Link then FT.Link.Menu(self.itemID, self) return end
            if (IsShiftKeyDown() or (IsControlKeyDown and IsControlKeyDown())) and UI.ItemClick(self.itemID) then return end
            C.Show(self.itemID, true)
        end)
        b:SetScript("OnEnter", function(self)
            if self.link and FT.Link then FT.Link.Tip(self, self.link[1], self.link[2])
            elseif self.itemID then UI.TipItem(self, self.itemID); if FT.Link then FT.Link.Footer(self, "item") end
            elseif self.enchant then
                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                GameTooltip:AddLine(self.enchant, 1, 1, 1)
                GameTooltip:AddLine(L["A raid enchant: every raider who wants it is a buyer of this."], 0.7, 0.72, 0.76, true)
                GameTooltip:Show()
            end
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        f.nodes[i] = b
        -- (the cleanup) the web's places are fixed: its names grow one size at most with the larger text sizes (at
        -- the largest they ran into each other)
        local lab = UI.Text(web, 11 - math.max(0, (tonumber(FT.S and FT.S.textSize) or 0) - 1), "text", "CENTER")
        lab:SetWidth(LABEL_W)
        if lab.SetWordWrap then lab:SetWordWrap(true) end
        if lab.SetMaxLines then lab:SetMaxLines(2) end
        lab:SetJustifyV("TOP")
        f.labels[i] = lab
    end
    -- the middle: a faint glow, the gold ring, the item; under it its raw price (or a craft's profit)
    f.glow = web:CreateTexture(nil, "BACKGROUND", nil, 2)
    f.glow:SetSize(CENTER * 2.4, CENTER * 2.4)
    f.glow:SetPoint("CENTER", web, "TOPLEFT", CX, -CY)
    f.glow:SetTexture(GLOW)
    f.glow:SetBlendMode("ADD")
    f.glow:SetVertexColor(UI.C.accent[1], UI.C.accent[2], UI.C.accent[3], 0.35)
    f.center = Round(web, CENTER, 3)
    f.center:SetPoint("CENTER", web, "TOPLEFT", CX, -CY)
    f.center:SetFrameLevel(web:GetFrameLevel() + 4)
    f.center:SetScript("OnEnter", function(self)
        if f.kind and f.kind ~= "item" and FT.Link then FT.Link.Tip(self, f.kind, f.key)
        elseif f.itemID then UI.TipItem(self, f.itemID) end
    end)
    f.center:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- (85.4, Jay: the strands ran through it) the middle's price sits on its own dark tag, above the strands
    f.centerTag = CreateFrame("Frame", nil, web)
    f.centerTag:SetFrameLevel(web:GetFrameLevel() + 6)
    f.centerTag:SetSize(96, 18)
    f.centerTag:SetPoint("TOP", web, "TOPLEFT", CX, -(CY + CENTER / 2 + 3))
    f.centerTag.bg = f.centerTag:CreateTexture(nil, "BACKGROUND")
    f.centerTag.bg:SetAllPoints()
    f.centerTag.bg:SetColorTexture(WEB_BG[1], WEB_BG[2], WEB_BG[3], 0.95)
    f.centerSub = UI.Text(f.centerTag, 11, "accent", "CENTER")
    f.centerSub:SetPoint("CENTER", 0, 0)

    -- how to read it: small, right under the web
    f.note = UI.Text(f, 10, "muted")
    f.note:SetPoint("TOPLEFT", web, "BOTTOMLEFT", 4, -6)
    f.note:SetPoint("RIGHT", -14, 0)
    -- (Update 85.1, Jay: the bottom cut off, more that matters) the grid: two columns of three
    f.cells = {}
    -- (the cleanup) each row taller with the larger text sizes: at the largest, a value ran into the next label
    local ts = tonumber(FT.S and FT.S.textSize) or 0
    local GRID_TOP, ROW_H, COL_W = 26, 32 + 5 * ts, (WEB_W - 10) / 2
    for i = 1, 6 do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local cell = CreateFrame("Frame", nil, f)
        cell:SetSize(COL_W, ROW_H)
        cell:SetPoint("TOPLEFT", web, "BOTTOMLEFT", col * (COL_W + 10), -(GRID_TOP + row * ROW_H))
        cell.k = UI.Text(cell, 10, "dim")
        cell.k:SetPoint("TOPLEFT", 4, 0)
        cell.k:SetPoint("RIGHT", -4, 0)
        cell.v = UI.Text(cell, 13, "text")
        cell.v:SetPoint("TOPLEFT", cell.k, "BOTTOMLEFT", 0, -3)
        cell.v:SetPoint("RIGHT", -4, 0)
        if cell.v.SetWordWrap then cell.v:SetWordWrap(false) end
        f.cells[i] = cell
    end
    -- the call's reason, then who buys it
    f.hold = UI.Text(f, 12, "text")
    f.hold:SetPoint("TOPLEFT", web, "BOTTOMLEFT", 4, -(GRID_TOP + 3 * ROW_H + 8))
    f.hold:SetPoint("RIGHT", -14, 0)
    f.who = UI.Text(f, 12, "muted")
    f.who:SetPoint("TOPLEFT", f.hold, "BOTTOMLEFT", 0, -8)
    f.who:SetPoint("RIGHT", -14, 0)
    -- (Update 87) what the Desk says about it today, and the links on: where it comes from, who holds it, what it needs
    f.desk = UI.Text(f, 12, "accent")
    f.desk:SetPoint("TOPLEFT", f.who, "BOTTOMLEFT", 0, -8)
    f.desk:SetPoint("RIGHT", -14, 0)
    f.chips = {}
    for i = 1, 4 do
        local c = CreateFrame("Button", nil, f)
        c:SetHeight(20)
        c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        c.bg = c:CreateTexture(nil, "BACKGROUND")
        c.bg:SetAllPoints()
        c.bg:SetColorTexture(BAR_BG[1], BAR_BG[2], BAR_BG[3], 1)
        UI.Border(c, EDGE, 0.9)
        c.text = UI.Text(c, 11, "text")
        c.text:SetPoint("LEFT", 8, 0)
        c:SetScript("OnClick", function(self, button)
            if not self.link then return end
            if self.link[1] == "item" and button == "RightButton" then FT.Link.Menu(self.link[2], self) return end
            if self.link[1] == "item" or C.KINDS[self.link[1]] then C.Open(self.link[1], self.link[2], true)
            else FT.Link.Open(self.link[1], self.link[2]) end
        end)
        c:SetScript("OnEnter", function(self)
            self.text:SetAlpha(0.75)
            if self.tip then UI.TipText(self, self.tip[1], self.tip[2]); if self.link then FT.Link.Footer(self, self.link[1], false) end
            elseif self.link then FT.Link.Tip(self, self.link[1], self.link[2]) end
        end)
        c:SetScript("OnLeave", function(self) self.text:SetAlpha(1); GameTooltip:Hide() end)
        c:Hide()
        f.chips[i] = c
    end
    for _, t in ipairs({ f.note, f.hold, f.who, f.desk }) do if t.SetWordWrap then t:SetWordWrap(false) end end
    -- (84's name for the lines under the web, kept for the tests)
    f.market = f.who

    f.open = UI.Button(f, L["Open in Market"], 10, 34, "primary", function()
        if f.openFn then local fn = f.openFn; C.Hide(); fn(); return end
        if f.itemID then local id = f.itemID; C.Hide(); C.OpenMarket(id) end
    end)
    f.open:SetPoint("BOTTOMLEFT", 14, 12)
    f.open:SetPoint("BOTTOMRIGHT", -132, 12)
    f.watch = UI.Button(f, L["Watch"], 10, 34, "default", function()
        if f.itemID then FT.Market.ToggleWatch(f.itemID); C.Fill(f.itemID) end
    end)
    f.watch:SetWidth(110)
    f.watch:SetPoint("BOTTOMRIGHT", -14, 12)
    f.shop = UI.Button(f, L["Add to Buy list"], 10, 34, "default", function()
        local c = f.shopCall
        if not (f.itemID and c) then return end
        local b = c.brain
        local max = (b and b.act) or c.entry
        if FT.Shop.Add(f.itemID, c.size or 1, max and max * 1.02 or nil) then f.shop:SetLabel(L["On your Buy list"]) end
    end)
    f.shop:SetWidth(120)
    f.shop:SetPoint("BOTTOMRIGHT", f.watch, "BOTTOMLEFT", -8, 0)
    f.shop:Hide()
    -- (Update 87) names in its lines are clicks where the game lets text be clicked
    f.hyper = FT.Link and FT.Link.Hyper(f)
    return f
end

-- where the card opens: where you left it, else the middle of the screen
local function Place(f)
    f:ClearAllPoints()
    local p = FT.db and FT.db.ui and FT.db.ui.cardPos
    if type(p) == "table" and p[1] then
        f:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

local function Layout(f, web)
    local n = math.min(#web.nodes, MAX_NODES)
    local slots = SLOTS[n] or {}
    for i = 1, MAX_NODES do
        local b, lab, strand, th = f.nodes[i], f.labels[i], f.strands[i], f.threads[i]
        local x = web.nodes[i]
        local slot = slots[i]
        if x and slot then
            local nx, ny = slot[1], slot[2]
            b:ClearAllPoints()
            b:SetPoint("CENTER", f.web, "TOPLEFT", nx, -ny)
            b:SetItem(x.id, x.enchant)
            b.enchant = x.enchant
            b.link = x.link
            if x.icon then b.icon:SetTexture(x.icon) end
            if x.link and not x.id then b.ring:SetVertexColor(UI.C.accent[1], UI.C.accent[2], UI.C.accent[3], 0.45) end
            b:Show()
            lab:ClearAllPoints()
            -- (Update 85.1) inside the web, always
            local lx = math.max(LABEL_W / 2 + 4, math.min(WEB_W - LABEL_W / 2 - 4, nx))
            lab:SetPoint("TOP", f.web, "TOPLEFT", lx, -(ny + NODE / 2 + 6))
            lab.cx = lx
            if x.label then lab:SetText(x.label)
            elseif x.enchant then lab:SetText(FT.C("purple", x.short or x.enchant))
            else lab:SetText(FT.Name(x.id) and FT.ItemText(x.id, 26) or "?") end
            if not lab.sub then
                lab.sub = UI.Text(f.web, 11 - math.max(0, (tonumber(FT.S and FT.S.textSize) or 0) - 1), "up", "CENTER")
                lab.sub:SetWidth(LABEL_W + 24) -- (85.3) its own width: a long one is cut, never spills onto the next
                if lab.sub.SetWordWrap then lab.sub:SetWordWrap(false) end
            end
            lab.sub:ClearAllPoints()
            lab.sub:SetPoint("TOP", lab, "BOTTOM", 0, -1)
            UI.FitBits(lab.sub, x.sub or "") -- (the cleanup: too long at the largest text: words off its end, "...")
            lab:Show(); lab.sub:Show()
            -- the strand: one width for all (88.1); its share of the best gold shows as brightness and glow
            local share = math.max(0, math.min(1, ((x.w or W_MIN) - W_MIN) / math.max(1, W_MAX - W_MIN)))
            local color = x.color or ((x.gain and x.gain < 0) and "down" or "accent")
            local w = LINE_W
            -- brighter with the gold; a craft that loses against selling raw: faint red, no glow, no lights
            local alpha = 0.45 + 0.55 * share
            local loses = x.gain and x.gain < 0
            if loses then alpha, share = 0.45, 0 end
            b.share = (not loses and not x.enchant) and share or nil
            local dx0, dy0 = nx - CX, ny - CY
            local d0 = math.sqrt(dx0 * dx0 + dy0 * dy0)
            if d0 < 1 then d0 = 1 end
            local sx, sy = CX + dx0 / d0 * (CENTER / 2 + 4), CY + dy0 / d0 * (CENTER / 2 + 4)
            local tx, ty = nx - dx0 / d0 * (NODE / 2 + 4), ny - dy0 / d0 * (NODE / 2 + 4)
            local px, py = sx, sy
            for k = 1, SEGS do
                local t = k / SEGS
                local qx, qy = sx + (tx - sx) * t, sy + (ty - sy) * t
                UI.PlaceLine(strand[k], px, Up(py), qx, Up(qy), w, color, alpha)
                C.Smooth(strand[k], color, alpha, w)
                -- the glow: the same line, wider and faint, added on (none for a craft that loses)
                local halo = f.halos[i][k]
                if share > 0 then
                    local ga = 0.05 + 0.2 * share
                    UI.PlaceLine(halo, px, Up(py), qx, Up(qy), GLOW_W, color, ga)
                    C.Smooth(halo, color, ga, GLOW_W)
                    if halo.SetBlendMode then halo:SetBlendMode("ADD") end
                else
                    UI.HideLine(halo)
                end
                px, py = qx, qy
            end
            -- two faint threads past it, each to a dot
            local dx, dy = nx - CX, ny - CY
            local len = math.sqrt(dx * dx + dy * dy)
            if len < 1 then len = 1 end
            local ux, uy = dx / len, dy / len
            for k, turn in ipairs({ -0.45, 0.45 }) do
                local ca, sa = math.cos(turn), math.sin(turn)
                local vx, vy = ux * ca - uy * sa, ux * sa + uy * ca
                local ex = math.max(6, math.min(WEB_W - 6, nx + vx * 48))
                local ey = math.max(6, math.min(WEB_H - 6, ny + vy * 44))
                UI.PlaceLine(th[k], nx, Up(ny), ex, Up(ey), 1, "line", 0.35)
                local d = th[k + 2]
                d:ClearAllPoints()
                d:SetPoint("CENTER", f.web, "TOPLEFT", ex, -ey)
                d:Show()
            end
        else
            b:Hide()
            b.itemID, b.link = nil, nil
            lab:Hide()
            if lab.sub then lab.sub:Hide() end
            for k = 1, SEGS do UI.HideLine(strand[k]); UI.HideLine(f.halos[i][k]) end
            UI.HideLine(th[1]); UI.HideLine(th[2]); th[3]:Hide(); th[4]:Hide()
            b.share = nil
        end
    end
    C.Flow(f)
end

-- (88.1) the lights along the strongest strands: FLOW_DOTS on each of the FLOW_LINKS brightest, running out from the
-- middle and fading at both ends. Moved by the web's OnUpdate, which runs only while the card is on screen
function C.Flow(f)
    local web = f.web
    if not f.flowDots then
        f.flowDots = {}
        for k = 1, FLOW_LINKS * FLOW_DOTS do
            local d = C.Glow(web, 9)
            d:SetDrawLayer("OVERLAY")
            d:SetVertexColor(1, 0.93, 0.7, 1)
            d:Hide()
            f.flowDots[k] = d
        end
    end
    local links = {}
    for i, b in ipairs(f.nodes) do
        if b:IsShown() and b.share and b.share >= 0.25 then
            local _, _, _, nx, ny = b:GetPoint(1)
            if nx then links[#links + 1] = { x = nx, y = -ny, share = b.share } end
        end
    end
    table.sort(links, function(a, b) return a.share > b.share end)
    f.flow = {}
    for k, d in ipairs(f.flowDots) do
        local l = links[math.floor((k - 1) / FLOW_DOTS) + 1]
        if l then
            local dx, dy = l.x - CX, l.y - CY
            local len = math.max(1, math.sqrt(dx * dx + dy * dy))
            f.flow[#f.flow + 1] = { d = d, sx = CX + dx / len * (CENTER / 2 + 4), sy = CY + dy / len * (CENTER / 2 + 4),
                tx = l.x - dx / len * (NODE / 2 + 4), ty = l.y - dy / len * (NODE / 2 + 4),
                off = ((k - 1) % FLOW_DOTS) / FLOW_DOTS, period = FLOW_PERIOD + (1 - l.share) * 1.2, a = 0.5 + 0.5 * l.share }
        else
            d:Hide()
        end
    end
    if #f.flow == 0 then web:SetScript("OnUpdate", nil) return end
    f.flowT = f.flowT or 0
    web:SetScript("OnUpdate", function(_, elapsed)
        f.flowT = f.flowT + elapsed
        for _, x in ipairs(f.flow) do
            local p = ((f.flowT / x.period) + x.off) % 1
            x.d:ClearAllPoints()
            x.d:SetPoint("CENTER", web, "TOPLEFT", x.sx + (x.tx - x.sx) * p, -(x.sy + (x.ty - x.sy) * p))
            x.d:SetAlpha(math.sin(math.pi * p) * x.a)
            x.d:Show()
        end
    end)
end

C.Layout = Layout
C.Money = Money

-- (Update 87) the parts only an item has, shown or not; the chips, filled in order ({ text, link, tip })
function C.ItemParts(f, on)
    f.badge:SetShown(on)
    f.watch:SetShown(on)
    if not on then f.shop:Hide() end
    f.open:ClearAllPoints()
    f.open:SetPoint("BOTTOMLEFT", 14, 12)
    f.open:SetPoint("BOTTOMRIGHT", on and -132 or -14, 12)
    f.openFn = nil
    f.open:SetLabel(L["Open in Market"])
end
function C.SetChips(f, list)
    local x = 4
    for i, c in ipairs(f.chips) do
        local it = list and list[i]
        if it then
            c.text:SetText(it[1])
            c.link, c.tip = it[2], it[3]
            local w = math.min(W - 28 - x + 4, math.ceil(c.text:GetStringWidth() or 40) + 18)
            if w < 40 then c:Hide() else
                c:SetWidth(w)
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", f.desk, "BOTTOMLEFT", x - 4, -8)
                c:Show()
                x = x + w + 6
            end
        else
            c:Hide()
            c.link, c.tip = nil, nil
        end
    end
end
function C.SetDesk(f, kind, key)
    local st = FT.Link and FT.Link.DeskLine(kind, key)
    local title = st and (st.title or "") or ""
    -- the names in it, clickable where the game allows (the thing the card is on stays plain)
    if st and f.hyper then
        local refs = {}
        for _, r in ipairs(FT.Link.StepRefs(st)) do if not (r[1] == kind and r[2] == key) then refs[#refs + 1] = r end end
        title = FT.Link.Linkify(title, refs)
    end
    UI.FitBits(f.desk, st and (FT.C("dim", L["The Desk"] .. ": ") .. FT.C("accent", title)) or "")
end
-- the back arrow: there when there's somewhere to go back to, its hover says where
function C.BackArrow(f)
    local prev = history[#history]
    f.back:SetShown(prev ~= nil)
    f.icon:ClearAllPoints()
    f.icon:SetPoint("LEFT", prev and f.back or f.grip, "RIGHT", prev and 8 or 6, 0)
    if prev then f.back:SetTip(L["Back"], string.format(L["Back to: %s"], C.NameOf(prev[1], prev[2]))) end
end
function C.NameOf(kind, key)
    if kind == "item" then return FT.Name(key) or "?" end
    if kind == "spot" then return L[key] or key end
    if kind == "prof" then return L[key] or key end
    return tostring(key)
end

-- the item's links: where it comes from (a spot, a dungeon, the recipe), who holds it
local function ItemChips(id)
    local chips = {}
    if not FT.Link then return chips end
    local spots = FT.Link.SpotsWith(id)
    if spots[1] then
        local sp = spots[1].x.spot
        chips[#chips + 1] = { FT.C("dim", L["Farm"] .. ": ") .. (L[sp.n] or sp.n), { "spot", sp.n } }
    end
    local dng = FT.Link.DungeonsWith(id)
    if dng[1] and #chips < 2 then chips[#chips + 1] = { FT.C("dim", L["Drops in"] .. ": ") .. dng[1].name, { "dungeon", dng[1].name } } end
    local r = FT.Link.RecipeOf(id)
    -- (Update 88) and who in your Wolf Pack can make it
    local pack = FT.Crew and FT.Crew.Knows and FT.Crew.Knows(id)
    if r then chips[#chips + 1] = { FT.C("dim", L["Made by"] .. ": ") .. (L[r.prof or ""] or r.prof or "?") .. (pack and FT.C("dim", " · " .. pack[1]) or ""),
        { "recipe", r }, pack and { L["Made by"], string.format(L["%s knows it (Wolf Pack)"], table.concat(pack, ", ")) } or nil } end
    if r and r.prof and #chips < 4 then chips[#chips + 1] = { L[r.prof] or r.prof, { "prof", r.prof } } end
    local h = FT.Port.Holdings()[id]
    if h and #chips < 4 then
        local names = {}
        for name, c in pairs(h.chars) do names[#names + 1] = string.format("%s %s", name, FT.Num(c.bags + c.bank + c.mail + (c.post or 0))) end
        table.sort(names)
        chips[#chips + 1] = { FT.C("dim", L["Held by"] .. ": ") .. (#names == 1 and names[1] or string.format(L["%d characters"], #names)),
            { "char", true }, { L["Who holds it"], table.concat(names, "\n") } }
    end
    return chips
end

function C.Fill(id)
    local f = card
    if not (f and id) then return end
    f.itemID = id
    f.kind, f.key = "item", id
    C.ItemParts(f, true)
    local s = FT.An.Stats(id)
    local call = FT.Call(id)
    f.icon:SetItem(id)
    f.name:SetText(FT.ItemText(id, 30))
    -- (Update 85.1, Jay: the name a bit left) the back arrow only when there's somewhere to go back to
    C.BackArrow(f)
    local bits = { s.price and FT.Money(s.price, "short") or FT.C("dim", L["no price yet"]) }
    if s.ch1 then bits[#bits + 1] = FT.Pct(s.ch1) .. FT.C("dim", " " .. L["today"]) end
    local perDay = s.sales and s.sales.perDay
    if perDay and perDay > 0 then bits[#bits + 1] = string.format(L["%s a day"], FT.Num(math.floor(perDay + 0.5))) end
    UI.FitBits(f.line, table.concat(bits, FT.C("dim", "  ·  ")))
    f.badge:Set(call and call.kind or "NONE", nil, call and call.strength, id)

    local web = C.Web(id)
    f.center:SetItem(id)
    f.center.ring:SetVertexColor(UI.C.accent[1], UI.C.accent[2], UI.C.accent[3], 0.7) -- (a glow: tinted, never filled)
    if web.enchants then
        C.SetCenter(f, s.price and Money(s.price) or "")
        UI.FitBits(f.note, L["Enchants it goes into: thicker takes more."])
    elseif web.makes then
        C.SetCenter(f, web.raw and (Money(web.raw) .. " " .. L["raw"]) or "")
        UI.FitBits(f.note, #web.nodes > 0 and L["Thicker: more gold than selling it raw. Click one to open it."] or "")
    elseif web.eval then
        local e = web.eval
        C.SetCenter(f, e.profit and FT.C(e.profit >= 0 and "up" or "down", (e.profit >= 0 and "+" or "") .. Money(e.profit)) or "")
        UI.FitBits(f.note, L["Made from: thicker is more of the cost. Middle: a craft's profit."])
    else
        C.SetCenter(f, "")
        UI.FitBits(f.note, L["Nothing crafts it or is crafted from it."])
    end
    Layout(f, web)

    -- (Update 85.1) the grid: now, usual, a day, listed, what you hold (and paid), the week
    local own = FT.Port.Count(id)
    local holdText = FT.C("dim", L["none"])
    if own > 0 then
        holdText = FT.Num(own)
        local avg = FT.PaidEach and FT.PaidEach(id) -- (Update 98: none for a mostly farmed stack)
        if avg and avg > 0 then
            local up = s.price and (s.price - avg) / avg
            holdText = holdText .. FT.C("dim", "  " .. L["paid"] .. " ") .. Money(avg) .. (up and FT.C(up >= 0 and "up" or "down", " " .. FT.Pct(up)) or "")
        end
    end
    local ol = FT.Outlook and FT.Outlook.For(id)
    local usual = (call and call.brain and call.brain.market and call.brain.market.normal) or s.avg
    local cells = {
        { L["Now"], s.price and Money(s.price) or FT.C("dim", L["no price yet"]) },
        { L["Usual"], usual and (Money(usual) .. ((s.price and usual > 0) and FT.C(s.price >= usual and "up" or "down", "  " .. FT.Pct(s.price / usual - 1)) or "")) or FT.C("dim", "—") },
        { L["Sells a day"], (perDay and perDay > 0) and FT.Num(math.floor(perDay + 0.5)) or FT.C("dim", "—") },
        { L["Listed"], s.listed and FT.Num(s.listed) or FT.C("dim", "—") },
        { L["You hold"], holdText },
        { L["This week"], (ol and ol.low and ol.high) and (FT.Outlook.P(ol.low) .. FT.C("dim", " " .. L["to"] .. " ") .. FT.Outlook.P(ol.high)) or FT.C("dim", "—") },
    }
    for i, c in ipairs(cells) do
        f.cells[i].k:SetText(c[1])
        UI.FitBits(f.cells[i].v, c[2])
    end
    -- the call's reason (what to do, or why not yet), then who buys it
    if call then call.id = id end
    UI.FitBits(f.hold, C.Sentence(call))
    -- (85.4) a buy you can act on: onto the auction house tab's Buy list
    local cv = call and FT.Verdict(call.kind)
    local canShop = (cv == "BUY" or cv == "STOCK") and FT.Shop and FT.Shop.Add and true or false
    f.shop:SetShown(canShop)
    f.open:ClearAllPoints()
    f.open:SetPoint("BOTTOMLEFT", 14, 12)
    f.open:SetPoint("BOTTOMRIGHT", canShop and -262 or -132, 12)
    if canShop then
        f.shopCall = call
        f.shop:SetLabel(FT.Shop.Has and FT.Shop.Has(id) and L["On your Buy list"] or L["Add to Buy list"])
    end
    local who = C.Who(id)
    UI.FitBits(f.who, who and (FT.C("dim", L["Who buys it"] .. ": ") .. who) or FT.C("dim", L["Who buys it: nothing Wolf knows of yet"]))
    f.watch:SetLabel(FT.Market.IsWatched(id) and L["Watched"] or L["Watch"])
    C.SetDesk(f, "item", id)
    C.SetChips(f, ItemChips(id))
end

-- (Update 87) the card shows any thing: an item, a spot, a dungeon, a profession (C.KINDS: their fills, in
-- Extra/UI15.lua). walk: from the card itself - the thing before goes on the back trail
C.KINDS = C.KINDS or {}
local function FillAny(kind, key)
    if kind == "item" then return C.Fill(key) end
    local k = C.KINDS[kind]
    if not k then return end
    card.itemID = nil
    card.kind, card.key = kind, key
    C.ItemParts(card, false)
    k.fill(card, key)
    C.BackArrow(card)
end
C.FillAny = FillAny
function C.Open(kind, key, walk)
    if key == nil then return end
    if kind ~= "item" and not C.KINDS[kind] then return end
    card = card or Build()
    if not card then return kind == "item" and C.OpenMarket(key) or nil end
    if walk and card:IsShown() and card.kind and not (card.kind == kind and card.key == key) then
        history[#history + 1] = { card.kind, card.key }
        if #history > 12 then table.remove(history, 1) end
    elseif not walk then
        wipe(history)
    end
    if not card:IsShown() then Place(card) end
    if dim then dim:Show() end
    card:Show()
    card:Raise()
    FillAny(kind, key)
end
-- show an item's card (walk: a node of the card itself - the item before goes on the back stack)
function C.Show(id, walk) return C.Open("item", id, walk) end

function C.Back()
    local prev = table.remove(history)
    if prev then FillAny(prev[1], prev[2]) end
end
function C.History() return history end

function C.Hide() if card then card:Hide() end; if dim then dim:Hide() end end
function C.Shown() return card ~= nil and card:IsShown() end
-- (Update 117, Jay: "make sure the cards are dynamically updated as well") an open card redraws when what it shows
-- changes: new prices, a scan, your bags, the news - at most every 10 seconds, so it never flickers
local cardDue
local function Redraw(delay)
    if cardDue then return end
    cardDue = true
    C_Timer.After(delay, function()
        cardDue = nil
        if card and card:IsShown() and card.kind and card.key ~= nil then pcall(FillAny, card.kind, card.key) end
    end)
end
for ev, wait in pairs({ FT_PRICES_CHANGED = 10, FT_SCAN_DONE = 2, FT_LIVE_UPDATED = 5, FT_INTEL_CHANGED = 5, FT_INVENTORY_CHANGED = 20 }) do
    FT.On(ev, function() Redraw(wait) end)
end
function C.Frame() return card end
function C.Dim() return dim end

-- the Market page itself
function C.OpenMarket(id) return FT.OpenItem(id) end

-- (Update 84) a click on an item in a list: its card, except on Market (the full page is right there) and while the
-- window is closed. (Update 85: Wolf Beta tests the card too)
function FT.PeekItem(itemID)
    if not (FT.IsShown and FT.IsShown()) then return FT.OpenItem(itemID) end
    -- (Update 87, Jay: "Market cards are not web") on Market too: the page opens behind, its card (the web) on top
    if FT.currentTab == "market" then
        FT.OpenItem(itemID)
        if not FT.Link then return end
    end
    C.Show(itemID)
end

-- another tab, or the window closed: the card goes
hooksecurefunc(FT, "SelectTab", function() C.Hide() end)
