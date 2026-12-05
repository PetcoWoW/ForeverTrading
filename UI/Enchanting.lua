-- Wolf: Make gold > Enchanting (Update 75) - one page for both kinds of player. "I'm investing": the enchanting
-- materials worth buying now (dust, essences, shards), who wants them (raid and PvP enchants, levelers) and the
-- buy amount. "I'm disenchanting": what listed gear gives the material you want, cheapest per material. A click on
-- a material on the investing side opens its disenchanting sources: what to hand your enchanter.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local V = {}
FT.EnchantView = V

local state = { side = nil, mat = "all" }
local f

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

-- who wants it, in a few words: "raid: Crusader · levelers 150-200"
local function WantsText(id)
    local w = FT.Enchant.Wants(id)
    if not w then return nil end
    local bits = {}
    if w.raid then bits[#bits + 1] = string.format(L["raid: %s"], w.raid) end
    if w.pvp then bits[#bits + 1] = string.format(L["PvP: %s"], w.pvp) end
    if w.level then bits[#bits + 1] = string.format(L["levelers %s"], w.level) end
    if #bits == 0 and w.any then bits[1] = w.any end
    return table.concat(bits, "  ·  ")
end

-- investing: every material with a price, buys first
local function InvestRows()
    local src = FT.Enchant.Sources()
    local matches = FT.NameMatcher(FT.Tabs.signals and FT.Tabs.signals.search)
    local out = {}
    for _, id in ipairs(FT.Enchant.MATS) do
        local c, s = FT.Call(id)
        if s and s.price and (not matches or matches(id)) then
            local best = src[id] and src[id][1]
            local x = { id = id, call = c, s = s, viaDE = best and best.net < s.price * 0.9 and best.net or nil,
                deFrom = best and best.net < s.price * 0.9 and best.id or nil }
            local usual = s.avg or s.fair
            x.dev = usual and usual > 0 and (s.price / usual - 1) or 0
            local verdict = FT.Verdict(c.kind) or "WAIT"
            x.order = (verdict == "BUY" and 0) or (x.viaDE and 1) or 2
            out[#out + 1] = x
        end
    end
    table.sort(out, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.dev < b.dev
    end)
    return out
end

-- disenchanting: the gear that gives the picked material (or the best of every one), cheapest per material
local function DERows()
    local src = FT.Enchant.Sources()
    local skill = FT.Enchant.Skill()
    local matches = FT.NameMatcher(FT.Tabs.signals and FT.Tabs.signals.search)
    local out = {}
    for _, mat in ipairs(FT.Enchant.MATS) do
        if state.mat == "all" or state.mat == mat then
            local p = FT.Price(mat)
            for i, x in ipairs(src[mat] or {}) do
                if i > (state.mat == "all" and 3 or 25) then break end
                -- worth it: a material made this way costs a tenth less than buying it
                if p and x.net < p * 0.9 and (not matches or matches(x.id)) then
                    out[#out + 1] = { id = x.id, mat = mat, src = x, matPrice = p, save = p - x.net, needs = x.skill,
                        can = skill and x.skill <= skill }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.save * a.src.per > b.save * b.src.per end)
    return out
end

function V.Build(page)
    f = CreateFrame("Frame", nil, page)
    f:SetPoint("TOPLEFT", 8, -34)
    f:SetPoint("BOTTOMRIGHT", -8, 8)
    f:Hide()
    -- (Update 84, Jay) one view: each material, and on its row the gear that disenchants into it cheaper than buying
    f.side = UI.Segmented(f, { { "invest", L["I'm investing"] }, { "de", L["I'm disenchanting"] } }, function(v)
        state.side = v
        V.Refresh()
    end, 22)
    f.side:SetPoint("TOPLEFT", 0, 0)
    f.side:Hide()
    local opts = { { "all", L["Every material"] } }
    for _, id in ipairs(FT.Enchant.MATS) do opts[#opts + 1] = { id, FT.Name(id) or ("Item " .. id) } end
    f.matDD = UI.Dropdown(f, 200, opts, function(v) state.mat = v; V.Refresh() end)
    f.matDD:SetPoint("TOPRIGHT", 0, 0)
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
        update = function(row, x)
            row.icon:SetItem(x.id)
            if x.src then
                -- disenchanting: the piece, what it gives, what a material costs this way
                UI.FitBits(row.name, FT.ItemText(x.id, 34))
                local per = x.src.per >= 1 and string.format("%.1f", x.src.per) or (math.floor(x.src.per * 100 + 0.5) .. "%")
                UI.FitBits(row.line, string.format(L["gives %s %s"], per, FT.Name(x.mat) or "?")
                    .. FT.C("dim", "  ·  ") .. (x.can and FT.C("up", L["your enchanter can"])
                        or FT.C("accent", string.format(L["needs an enchanter of %d (yours or a guildie's)"], x.needs))))
                row.price:SetText(FT.Money(x.src.price, "short"))
                row.sub:SetText(x.src.net < 1 and FT.C("up", L["the rest it gives pays for it"])
                    or string.format(L["%s a mat vs %s"], FT.Money(math.floor(x.src.net), "short"), FT.Money(x.matPrice, "short")))
                row.badge:Set(x.can and "BUY" or "WATCH", x.can and L["DE IT"] or L["FOR AN ENCHANTER"], x.can and 3 or 1, x.id)
                return
            end
            -- investing: the material, why now, who wants it
            UI.FitBits(row.name, FT.ItemText(x.id, 30))
            local c, s = x.call, x.s
            local bits = {}
            local pct = math.floor(math.abs(x.dev) * 100 + 0.5)
            if math.abs(x.dev) >= 0.05 then
                bits[#bits + 1] = FT.C(x.dev < 0 and "up" or "accent", string.format(x.dev < 0 and L["%d%% under last week"] or L["%d%% over last week"], pct))
            end
            if c.kind == "BUY" and c.size and c.afford then bits[#bits + 1] = L["buy what you can afford"]
            elseif c.kind == "BUY" and c.size then bits[#bits + 1] = string.format(L["buy about %s"], FT.Num(c.size))
            -- (85.3, Jay) the price to get in at, back as "buy under X"
            elseif c.entry then bits[#bits + 1] = string.format(L["buy under %s"], FT.Money(c.entry, "short")) end
            if x.viaDE then
                -- (Update 84) the disenchanting side, on the same row: the listed piece that gives it cheapest
                bits[#bits + 1] = FT.C("accent", (x.viaDE < 1 and L["free by disenchanting"]
                    or string.format(L["%s each by disenchanting"], FT.Money(math.floor(x.viaDE), "short")))
                    .. (x.deFrom and (" " .. string.format(L["(%s)"], FT.Name(x.deFrom) or "?")) or ""))
            end
            local wants = WantsText(x.id)
            if wants then bits[#bits + 1] = FT.C("dim", wants) end
            UI.FitBits(row.line, table.concat(bits, FT.C("dim", "  ·  ")))
            row.price:SetText(FT.Money(s.price, "short"))
            row.sub:SetText(s.sales and s.sales.perDay and FT.Sales.SellsText(s.sales) or "")
            row.badge:Set(c.kind, nil, c.strength, x.id)
        end,
        onClick = function(x)
            if UI.ItemClick(x.id) then return end
            -- (Update 77) a click opens the item's page, as everywhere else (it jumped to the disenchanting side);
            -- where a material comes from by disenchanting: I'm disenchanting and its dropdown
            FT.PeekItem(x.id)
        end,
        onEnter = function(row, x)
            UI.TipItem(row, x.id)
            GameTooltip:AddLine(" ")
            if x.src then
                GameTooltip:AddLine(string.format(L["Disenchanted, one gives about %s %s (Classic's odds). The rest of what it gives is counted off its price: %s for each %s this way, against %s to buy one."],
                    string.format("%.2f", x.src.per), FT.Name(x.mat) or "?", FT.Money(math.floor(x.src.net), "short"), FT.Name(x.mat) or "?", FT.Money(x.matPrice, "short")), 0.85, 0.87, 0.9, true)
            else
                if x.call and x.call.text then GameTooltip:AddLine(x.call.text, 0.4, 0.9, 0.4, true) end
                local w = FT.Enchant.Wants(x.id)
                if w and w.any then GameTooltip:AddLine(string.format(L["Goes into %s and other enchants."], w.raid or w.pvp or w.any), 0.85, 0.87, 0.9, true) end
                if x.deFrom then
                    GameTooltip:AddLine(string.format(L["Cheaper by disenchanting %s, listed now: %s for each one this way."], FT.Name(x.deFrom) or "?",
                        FT.Money(math.floor(x.viaDE), "short")), 0.95, 0.8, 0.4, true)
                end
                GameTooltip:AddLine(L["Click: its page."], 0.6, 0.64, 0.7)
            end
            GameTooltip:Show()
        end,
    })
    f.list:SetPoint("TOPLEFT", 1, -1)
    f.list:SetPoint("BOTTOMRIGHT", -1, 4)
    -- (Update 91) the guide look, with a Guide | List switch top right
    UI.ListGuide(f.list, "de", function(sw)
        sw:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
        f.hint:SetPoint("RIGHT", sw, "LEFT", -8, 0)
    end)
    FT.On("FT_ENCHANT_READY", function() if f:IsVisible() then V.Refresh() end end)
    return f
end

function V.Show(on)
    if f then f:SetShown(on and true or false) end
    if on then V.Refresh() end
end

function V.Refresh()
    if not (f and f:IsShown()) then return end
    local side = state.side == "de" and "de" or "invest" -- (Update 84: one view; the disenchanting list stays for Today)
    f.side:SetValue(side)
    f.matDD:SetShown(side == "de")
    f.matDD:SetValue(state.mat)
    if side == "invest" then
        local get = function(x) return x.call and x.call.kind, nil, x.id end
        local rows = InvestRows()
        local buys = FT.BuyCount(rows, get)
        rows = FT.TagOrder(rows, get) -- (Update 85) BUY first, the not-yets last under a line
        UI.FitBits(f.hint, string.format(L["Dust, essences and shards: %d worth buying now, and where disenchanting listed gear gets one cheaper."], buys))
        f.list:SetEmptyText(L["No enchanting materials with prices yet."])
        f.list:SetItems(rows, true)
    else
        local rows = DERows()
        local skill = FT.Enchant.Skill()
        UI.FitBits(f.hint, skill and string.format(L["Gear listed now that disenchants into materials cheaper than buying them. Your best enchanter: %d."], skill)
            or L["Gear listed now that disenchants into materials cheaper than buying them. None of your characters enchants: hand the list to a guildie who does."])
        f.list:SetEmptyText(FT.Enchant.Busy() and L["Working out what the listed gear disenchants into..."]
            or L["Nothing listed disenchants cheaper than buying the materials right now: new prices come every hour."])
        f.list:SetItems(rows, true)
    end
end

-- (for the tests and Today) the two sides' rows
V.InvestRows, V.DERows = InvestRows, DERows
function V.SetSide(v, mat) state.side, state.mat = v, mat or state.mat; V.Refresh() end
function V.Frame() return f end
