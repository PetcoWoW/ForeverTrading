-- Wolf: the sell gate (Update 84; this file was one of 80.1's spares).
local _, FT = ...

---------------------------------------------------------------------------
-- (Update 84, Jay: "it's recommending selling greys and vendor food") One gate for everything Wolf might tell you
-- to sell or buy at the auction house. An item fails it when the auction house is the wrong place for it:
--   * gray (poor quality): a vendor buys it; Today sums them as one line
--   * a vendor sells it (food, water, thread, vials...): nobody pays more at the auction house
--   * a quest item, or conjured (made by a spell, vanishes)
-- Bound items never reach the lists (the bags are read without them). Today, Holdings, the auction house's Sell
-- list and the tooltip all ask FT.Tradeable.
---------------------------------------------------------------------------
local memo = {}
FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end wipe(memo) end)

local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local QUEST_CLASS = 12

function FT.Tradeable(id)
    if not id then return false end
    local m = memo[id]
    if m ~= nil then return m end
    local ok = true
    if FT.IsGray(id) then ok = false end
    if ok and FT.VendorItem and FT.VendorItem(id) then ok = false end
    if ok and GetInstant then
        local _, _, _, _, _, classID = GetInstant(id)
        if classID == QUEST_CLASS then ok = false end
    end
    if ok then
        local name = FT.Name(id)
        if name and name:find("^Conjured ") then ok = false end
    end
    memo[id] = ok
    return ok
end

-- the grays in this character's bags: how many, and what a vendor pays for all of them
function FT.GrayValue()
    local inv = FT.charKey and FT.db and FT.db.inv and FT.db.inv[FT.charKey]
    local n, v = 0, 0
    for id, c in pairs(inv and inv.bags or {}) do
        if type(id) == "number" and type(c) == "number" and c > 0 and FT.IsGray(id) then
            local _, _, _, sell = FT.Item(id)
            n, v = n + c, v + (sell or 0) * c
        end
    end
    return n, v
end
