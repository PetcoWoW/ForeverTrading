-- Wolf: reputation turn-ins and Craftsman's Writs as demand (Update 81; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- The turn-ins (Data/Extra6.lua, the 81 study): what each takes and for whom, joined into the labels every item
-- page reads (FT.TURNINS), and the Craftsman's Writs: an order for a crafted item, sold on the auction house - so a
-- writ that sells is buyers for the item it names.
---------------------------------------------------------------------------
local T = {}
FT.TurnIns = T

FT.TURNINS = FT.TURNINS or {}
local byItem = {}
for _, r in ipairs(FT.REP_TURNINS or {}) do
    local id, per, rep, who, note = r[1], r[2], r[3], r[4], r[5]
    byItem[id] = byItem[id] or {}
    table.insert(byItem[id], { per = per, rep = rep, who = who, note = note })
    if not FT.TURNINS[id] then
        FT.TURNINS[id] = string.format("%s: %d a turn-in (%s)", who, per, note)
    end
end

-- what the writs ask for: item -> { writ ids }
local writFor = {}
for writ, item in pairs(FT.WRITS or {}) do
    writFor[item] = writFor[item] or {}
    table.insert(writFor[item], writ)
end

-- the turn-ins that take an item: { { per, rep, who, note } }, or nil
function T.For(id) return id and byItem[id] or nil end

-- the writs that ask for an item, and how many of them sell a day (all together): ids, perDay
function T.Writs(id)
    local w = id and writFor[id]
    if not w then return nil, 0 end
    local perDay = 0
    for _, writ in ipairs(w) do
        local r = FT.Sales and FT.Sales.Rate(writ)
        perDay = perDay + (r and r.perDay or 0)
    end
    return w, perDay
end

-- the item a writ asks for (for the writ's own page)
function T.WritItem(writ) return writ and FT.WRITS and FT.WRITS[writ] or nil end

-- one line for an item's page: who hands it in, or which writs ask for it
function T.Line(id)
    local t = T.For(id)
    if t then
        local bits = {}
        for _, x in ipairs(t) do bits[#bits + 1] = string.format(L["%s takes %d a turn-in"], x.who, x.per) end
        return table.concat(bits, "  ·  ")
    end
    local w, perDay = T.Writs(id)
    if w then
        return perDay >= 0.5 and string.format(L["Craftsman's Writs ask for it: %s writs sell a day"], FT.Num(math.floor(perDay + 0.5)))
            or L["A Craftsman's Writ asks for it"]
    end
    local item = T.WritItem(id)
    if item then return string.format(L["An order for %s: whoever holds it needs one"], FT.ItemText(item, 30)) end
    return nil
end

-- the item page's "who buys it" lines: the writs too
local baseLines = FT.DemandLines
function FT.DemandLines(id)
    local out = baseLines and baseLines(id) or {}
    if not (FT.TURNINS and FT.TURNINS[id]) then
        local line = T.Line(id)
        if line then out[#out + 1] = line end
    end
    return out
end
