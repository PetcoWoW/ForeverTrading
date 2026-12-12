-- Wolf: a spare file (Update 76.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 80) Waylaid Crates, the brain's way (the Update 80 crate study). Every crate is a standing buy order for the
-- cheapest of its bundles; when crate filling grows, that bundle's price climbs until the next-cheapest bundle
-- costs the same, so the gap between the two is how far crates can push it. The signal that filling is picking up:
-- the empty crates' own prices on the auction house. Wolf reads each crate's tooltip in game too, so a change Blizzard
-- makes to a crate shows up the day it lands.
-- Crate data from CrateValue by MrHi6hway2 (MIT License, github.com/MrHi6hway/CrateValue): the 30 crates, their
-- item IDs and every bundle, in the game's order.
local L = FT.L
local CR = {}
FT.Crates = CR

-- { crate item, name, tier, quality (1 white: gathered, 2 green: crafted - double Favor), { { item, qty }, ... } }
CR.DATA = {
    { 248685, "Apprentice Curiosities", "Apprentice", 1, { { 10940, 20 }, { 10939, 4 }, { 10978, 6 }, { 11084, 2 } } },
    { 248702, "Apprentice Fabrics", "Apprentice", 2, { { 4231, 2 }, { 2996, 20 } } },
    { 248682, "Apprentice Herbs", "Apprentice", 1, { { 2447, 20 }, { 765, 20 }, { 2449, 10 }, { 785, 10 }, { 2450, 10 } } },
    { 248703, "Apprentice Ingots", "Apprentice", 2, { { 2840, 20 }, { 3576, 20 }, { 2841, 10 } } },
    { 248683, "Apprentice Ore", "Apprentice", 1, { { 2770, 20 }, { 2771, 20 } } },
    { 248704, "Apprentice Parts", "Apprentice", 2, { { 4359, 16 }, { 4361, 16 }, { 4363, 4 } } },
    { 248684, "Apprentice Textiles", "Apprentice", 1, { { 2589, 40 }, { 2318, 20 } } },
    { 248689, "Journeyman Curiosities", "Journeyman", 1, { { 11083, 20 }, { 11082, 4 }, { 11138, 6 }, { 11139, 2 } } },
    { 248705, "Journeyman Fabrics", "Journeyman", 2, { { 2997, 6 }, { 4305, 10 }, { 4233, 2 } } },
    { 248686, "Journeyman Herbs", "Journeyman", 1, { { 3820, 10 }, { 2453, 10 }, { 3355, 10 }, { 3369, 10 }, { 3356, 10 } } },
    { 248706, "Journeyman Ingots", "Journeyman", 2, { { 2842, 10 }, { 3575, 20 } } },
    { 248687, "Journeyman Ore", "Journeyman", 1, { { 2775, 10 }, { 2772, 20 } } },
    { 248707, "Journeyman Parts", "Journeyman", 2, { { 4371, 8 }, { 4375, 7 }, { 4382, 4 }, { 10558, 45 } } },
    { 248688, "Journeyman Textiles", "Journeyman", 1, { { 2592, 20 }, { 4306, 40 }, { 2319, 20 } } },
    { 248690, "Earthly Expert Herbs", "Expert", 1, { { 3357, 20 }, { 3818, 10 }, { 3821, 10 }, { 3358, 10 } } },
    { 248694, "Expert Curiosities", "Expert", 1, { { 11137, 20 }, { 11135, 4 }, { 11177, 6 }, { 11178, 2 } } },
    { 248708, "Expert Fabrics", "Expert", 2, { { 4339, 8 }, { 4236, 2 } } },
    { 248709, "Expert Ingots", "Expert", 2, { { 3860, 20 }, { 3859, 15 }, { 3577, 10 } } },
    { 248692, "Expert Ore", "Expert", 1, { { 2776, 10 }, { 3858, 20 } } },
    { 248710, "Expert Parts", "Expert", 2, { { 4387, 8 }, { 10559, 5 }, { 10560, 12 }, { 10561, 5 } } },
    { 248693, "Expert Textiles", "Expert", 1, { { 4338, 40 }, { 4234, 20 } } },
    { 248691, "Flowering Expert Herbs", "Expert", 1, { { 3819, 10 }, { 4625, 10 }, { 8831, 20 }, { 8836, 10 } } },
    { 248699, "Artisan Curiosities", "Artisan", 1, { { 11176, 20 }, { 11175, 4 }, { 14343, 6 }, { 14344, 2 } } },
    { 248711, "Artisan Fabrics", "Artisan", 2, { { 14048, 8 }, { 8172, 2 } } },
    { 248712, "Artisan Ingots", "Artisan", 2, { { 11371, 2 }, { 6037, 10 }, { 12359, 20 } } },
    { 248697, "Artisan Ore", "Artisan", 1, { { 7911, 10 }, { 10620, 20 }, { 11370, 20 } } },
    { 248713, "Artisan Parts", "Artisan", 2, { { 15994, 5 }, { 18631, 5 }, { 16000, 2 } } },
    { 248698, "Artisan Textiles", "Artisan", 1, { { 14047, 40 }, { 4304, 20 }, { 8170, 20 } } },
    { 248695, "Earthly Artisan Herbs", "Artisan", 1, { { 13464, 10 }, { 8838, 20 }, { 8839, 10 }, { 8845, 10 }, { 8846, 10 } } },
    { 248696, "Flowering Artisan Herbs", "Artisan", 1, { { 13463, 20 }, { 13465, 20 }, { 13466, 20 }, { 13467, 20 } } },
}
-- Merchant's Favor per sealed crate { white, green } (Artisan: player reports)
CR.FAVOR = { Apprentice = { 5, 10 }, Journeyman = { 10, 20 }, Expert = { 15, 30 }, Artisan = { 20, 40 } }
CR.LEVEL = { Apprentice = 10, Journeyman = 10, Expert = 20, Artisan = 35 }
local SIGNAL = 0.25 -- an empty crate a quarter over last week: filling is picking up

-- the older one-bundle-per-crate list (Data/Markets.lua), now one entry per bundle: what asks for an item
do
    local flat = {}
    for _, c in ipairs(CR.DATA) do
        local favor = CR.FAVOR[c[3]][c[4]]
        for _, b in ipairs(c[5]) do flat[#flat + 1] = { c[2], CR.LEVEL[c[3]], b[1], b[2], favor, crate = c[1] } end
    end
    FT.CRATES = flat
end

---------------------------------------------------------------------------
-- The model
---------------------------------------------------------------------------
local rows, rowsAt, byFill
local function Build()
    rows, byFill = {}, {}
    for _, c in ipairs(CR.DATA) do
        local fills = {}
        for _, b in ipairs(c[5]) do
            local p = FT.Price(b[1])
            fills[#fills + 1] = { id = b[1], qty = b[2], unit = p, cost = p and p * b[2] or nil }
        end
        table.sort(fills, function(a, b) return (a.cost or math.huge) < (b.cost or math.huge) end)
        local first, second = fills[1], fills[2]
        local favor = CR.FAVOR[c[3]][c[4]]
        local st = FT.An.Stats(c[1])
        local buzz = st and st.ch7
        local r = { crate = c[1], name = c[2], tier = c[3], favor = favor, fills = fills, cheapest = first, next = second,
            cratePrice = FT.Price(c[1]), buzz = buzz, signal = buzz ~= nil and buzz >= SIGNAL }
        if first and first.cost and second and second.cost and second.cost > first.cost then
            r.gap = second.cost / first.cost - 1
            r.cap = second.cost / first.qty
        end
        if first and first.cost then r.perFavor = ((r.cratePrice or 0) + first.cost) / favor end
        r.held = first and FT.Port and FT.Port.Count(first.id) or 0
        rows[#rows + 1] = r
        if first and first.cost then
            local cur = byFill[first.id]
            if not cur or (r.gap or 0) > (cur.gap or 0) then byFill[first.id] = r end
        end
    end
    table.sort(rows, function(a, b) return (a.gap or -1) > (b.gap or -1) end)
    rowsAt = GetTime()
end
local function Fresh() if not rows or GetTime() - (rowsAt or 0) > 300 then Build() end end
FT.On("FT_SCAN_DONE", function() rows = nil end)
FT.On("FT_MARKET_READY", function() rows = nil end)

-- every crate: { name, tier, favor, cheapest {id, qty, unit, cost}, next, gap, cap, perFavor, cratePrice, buzz, signal, held }
function CR.Rows() Fresh() return rows end

-- the crate an item is the cheapest fill of (the widest gap), or nil
function CR.Fill(id)
    if not id then return nil end
    Fresh()
    return byFill[id]
end

-- filling is picking up: three crates or more a quarter over last week
function CR.SignalOn()
    Fresh()
    local n = 0
    for _, r in ipairs(rows) do if r.signal then n = n + 1 end end
    return n >= 3, n
end

-- the old shape for one crate by its name: its cheapest fill now { name, level, item, qty, favor }
function FT.CrateNamed(itemName)
    local key = itemName and (itemName:match("^Waylaid Crate: (.+)$") or itemName:match("^Waylaid Supplies: (.+)$"))
    if not key then return nil end
    for _, r in ipairs(CR.Rows()) do
        if r.name == key and r.cheapest then return { r.name, CR.LEVEL[r.tier], r.cheapest.id, r.cheapest.qty, r.favor } end
    end
    return nil
end

---------------------------------------------------------------------------
-- The crates' own words: their tooltips, read in game (a Blizzard change corrects the list by itself)
---------------------------------------------------------------------------
local synced = false
function CR.SyncFromGame()
    if synced or not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return end
    local idx = FT.NameIndex()
    local changed = 0
    for _, c in ipairs(CR.DATA) do
        -- only crates the game has loaded: reading another would ask the server
        if FT.Cached(c[1]) then
            local ok, data = pcall(C_TooltipInfo.GetItemByID, c[1])
            local found = {}
            for _, line in ipairs(ok and data and data.lines or {}) do
                local t = line.leftText
                if type(t) == "string" then
                    for qty, name in t:gmatch("%-%s*(%d+)%s+([^\n\r]+)") do
                        local id = idx[(name:gsub("%s+$", ""))]
                        if id then found[#found + 1] = { id, tonumber(qty) } end
                    end
                end
            end
            if #found > 0 then
                local same = #found == #c[5]
                for i, b in ipairs(found) do if not (c[5][i] and c[5][i][1] == b[1] and c[5][i][2] == b[2]) then same = false end end
                if not same then c[5] = found; changed = changed + 1 end
            end
        end
    end
    synced = true
    if changed > 0 then
        rows = nil
        FT.Debug("crates: " .. changed .. " crates read anew from the game")
    end
end
FT.On("FT_READY", function() C_Timer.After(30, CR.SyncFromGame) end)

---------------------------------------------------------------------------
-- Make gold > Crates: every crate's cheapest fill, its room to rise, gold per Favor, what you hold of it
---------------------------------------------------------------------------
local UI -- (FT.UI: the UI files load after this one; set when the view is built)
local V = {}
FT.CratesView = V
local f
-- (Update 133) every list built (Make gold's, and Craft > Grow's since crates moved there): the newest is the one
-- shown; Refresh fills whichever is on screen
local built = {}

local function RowSetup(row)
    row.icon = UI.Icon(row, 28)
    row.icon:SetPoint("LEFT", 10, 0)
    row.name = UI.Text(row, 12, "text")
    row.name:SetPoint("TOPLEFT", row, "TOPLEFT", 46, -7)
    row.name:SetPoint("RIGHT", row, "RIGHT", -210, 0)
    row.line = UI.Text(row, 11, "muted")
    row.line:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 46, 7)
    row.line:SetPoint("RIGHT", row, "RIGHT", -210, 0)
    for _, t in ipairs({ row.name, row.line }) do if t.SetWordWrap then t:SetWordWrap(false) end end
    row.price = UI.Text(row, 12, "text", "RIGHT")
    row.price:SetPoint("TOPRIGHT", row, "TOPRIGHT", -108, -7)
    row.sub = UI.Text(row, 10, "dim", "RIGHT")
    row.sub:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -108, 7)
    row.badge = UI.Badge(row, 88, 20)
    row.badge:SetPoint("RIGHT", -10, 0)
    row.sep = UI.HLine(row, "line", 0.5)
    row.sep:SetPoint("BOTTOMLEFT", 10, 0)
    row.sep:SetPoint("BOTTOMRIGHT", -10, 0)
end

local function Pct(v) return math.floor(v * 100 + 0.5) .. "%" end

function V.Build(page)
    UI = FT.UI
    f = CreateFrame("Frame", nil, page)
    f:SetPoint("TOPLEFT", 8, -34)
    f:SetPoint("BOTTOMRIGHT", -8, 8)
    f:Hide()
    f.hint = UI.Text(f, 11, "dim")
    f.hint:SetPoint("TOPLEFT", 0, -6)
    f.hint:SetPoint("RIGHT", 0, 0)
    f.hint.allBits = true
    if f.hint.SetWordWrap then f.hint:SetWordWrap(false) end
    f.box = UI.Panel(f, "bg1", "line")
    f.box:SetPoint("TOPLEFT", 0, -26)
    f.box:SetPoint("BOTTOMRIGHT", 0, 0)
    f.list = UI.List(f.box, {
        rowHeight = UI.RowH(46), setup = RowSetup,
        -- (Update 128, Jay: "Crate information needs to be presented better") the crate first, then what fills it and
        -- for how much; on the right what a Favor costs that way (the number to compare crates by). No "room to rise"
        -- (it read as a forecast): the tooltip says how far crate demand can push a fill. One tag: FILL (or
        -- OVERPRICED when the fill costs more than it should)
        update = function(row, r)
            local c = r.cheapest
            row.icon:SetItem(c and c.id or r.crate)
            UI.FitBits(row.name, L[r.name] .. FT.C("dim", "  ·  " .. string.format(L["%d Favor"], r.favor)))
            local bits = {}
            if c then
                bits[#bits + 1] = FT.C("text", string.format(L["Fill with %s %s"], FT.Num(c.qty), FT.ItemText(c.id, 26)))
                    .. (c.cost and FT.C("dim", " (" .. FT.Money(math.floor(c.cost), "short") .. ")") or "")
            else
                bits[#bits + 1] = FT.C("dim", L["no fill priced yet"])
            end
            if r.held and r.held > 0 then bits[#bits + 1] = FT.C("accent", string.format(L["you hold %s"], FT.Num(r.held))) end
            if r.signal and r.buzz then bits[#bits + 1] = FT.C("up", string.format(L["empty crates %s this week"], "+" .. Pct(r.buzz))) end
            UI.FitBits(row.line, table.concat(bits, FT.C("dim", "  ·  ")))
            row.price:SetText(r.perFavor and string.format(L["%s a Favor"], FT.Money(math.floor(r.perFavor), "short")) or FT.C("dim", "-"))
            row.sub:SetText(r.cratePrice and string.format(L["crate %s included"], FT.Money(r.cratePrice, "short")) or "")
            local b = FT.Brain and c and FT.Brain.Call(c.id, FT.An.Stats(c.id))
            local kind, label = "BUY", L["FILL"]
            if b and b.verdict == "SELL" then kind, label = "EXPENSIVE", nil end
            if not c then kind, label = "WATCH", nil end
            row.badge:Set(kind, label, 1, c and c.id)
        end,
        onClick = function(r)
            local id = r.cheapest and r.cheapest.id or r.crate
            if UI.ItemClick(id) then return end
            FT.PeekItem(id)
        end,
        onEnter = function(row, r)
            UI.TipItem(row, r.cheapest and r.cheapest.id or r.crate)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(string.format(L["Waylaid Crate: %s takes any one of:"], L[r.name]), 1, 0.82, 0)
            for _, x in ipairs(r.fills) do
                GameTooltip:AddDoubleLine(FT.Num(x.qty) .. " x " .. (FT.Name(x.id) or "?"), x.cost and FT.Money(math.floor(x.cost), "short") or "—", 0.85, 0.87, 0.9, 1, 1, 1)
            end
            if r.gap and r.next then
                GameTooltip:AddLine(string.format(L["Crate fillers buy the cheapest fill. It stays the cheapest up to %s each; past that, %s is."], FT.Money(math.floor(r.cap), "short"), FT.Name(r.next.id) or "?"), 0.6, 0.64, 0.7, true)
            end
            if r.cratePrice then
                GameTooltip:AddLine(string.format(L["An empty crate: %s%s"], FT.Money(r.cratePrice, "short"), r.buzz and (", " .. FT.Pct(r.buzz) .. " " .. L["this week"]) or ""), 0.6, 0.64, 0.7, true)
            end
            GameTooltip:AddLine(L["Click: its page (and its web)"], 0.6, 0.64, 0.7)
            GameTooltip:Show()
        end,
    })
    -- (Update 91) the guide look: each crate's cheapest fill, the best first
    UI.ListGuide(f.list, "crates", function(sw)
        sw:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
        f.hint:SetPoint("RIGHT", sw, "LEFT", -8, 0)
    end, { group = function() return "all", L["The crates"] end, left = function(r) return r.signal and L["Filling"] or L["Fill"] end })
    f.list:SetPoint("TOPLEFT", 1, -1)
    f.list:SetPoint("BOTTOMRIGHT", -1, 4)
    f.list:SetEmptyText(L["No crate fills with prices yet: they come with the next price update."])
    built[#built + 1] = f
    return f
end

function V.Show(on)
    if f then f:SetShown(on and true or false) end
    if on then V.Refresh() end
end

function V.Refresh()
    for _, b in ipairs(built) do if b:IsShown() then f = b end end
    if not (f and f:IsShown()) then return end
    UI = FT.UI
    local rows = CR.Rows()
    local on, n = CR.SignalOn()
    UI.FitBits(f.hint, on and FT.C("up", string.format(L["Crates are filling again: %d empty crates up a quarter this week."], n))
        or L["Every Waylaid Crate, its cheapest fill and what a Favor costs that way. Cheapest Favor first."])
    -- (Update 128) cheapest Favor first: the number a crate filler compares
    local sorted = {}
    for i, r in ipairs(rows) do sorted[i] = r end
    table.sort(sorted, function(a, b)
        if (a.perFavor ~= nil) ~= (b.perFavor ~= nil) then return a.perFavor ~= nil end
        return (a.perFavor or 0) < (b.perFavor or 0)
    end)
    f.list:SetItems(sorted, true)
end
