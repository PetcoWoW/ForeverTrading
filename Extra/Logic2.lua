-- Wolf: a spare file (Update 76.1; it held Wolf Lite's one-time notice - Lite is retired). The game reads the
-- addon's file list only when it starts, so new code goes in a spare and an update needs only a /reload.
local _, FT = ...

-- (Update 85, Jay) the shopping list: Level it up's route or Mass craft's batch, for everyone - Auctionator or not.
-- It goes on the auction house tab's Buy list, first, each with how many and the most to pay, and counts down as you
-- buy (what came into your bags since); with Auctionator installed it's an Auctionator shopping list too. Nothing in
-- chat: the button says where it went. One list at a time - a new one replaces it.
local L = FT.L
local SH = {}
FT.Shop = SH

local function Count(id) return FT.ItemCount(id, true) end -- (89.13: C_Item; the old call counted 0)

-- items: { { id, qty, max (the most to pay a unit, copper) } }. -> how many items, whether Auctionator has it too
function SH.Set(name, items)
    local list = { name = name, t = time and time() or 0, items = {} }
    for _, x in ipairs(items or {}) do
        if x.id and x.qty and x.qty > 0 then
            list.items[#list.items + 1] = { id = x.id, qty = math.floor(x.qty + 0.5), max = x.max and math.floor(x.max) or nil, start = Count(x.id) }
        end
    end
    if FT.db then FT.db.shop = #list.items > 0 and list or nil end
    local ator = #list.items > 0 and FT.ToAuctionator and FT.ToAuctionator(name, items, true) or false
    FT.Fire("FT_SHOP_CHANGED")
    return #list.items, ator
end

-- (Update 85.4) one item onto the list (a list already there keeps its own; the item's line is replaced): the item
-- card's "Add to Buy list". qty, max: how many and the most to pay
function SH.Add(id, qty, max)
    if not (id and qty and qty > 0 and FT.db) then return false end
    local list = FT.db.shop
    if type(list) ~= "table" or type(list.items) ~= "table" then
        list = { name = L["Wolf's picks"], t = time and time() or 0, items = {} }
    end
    for i = #list.items, 1, -1 do if list.items[i].id == id then table.remove(list.items, i) end end
    list.items[#list.items + 1] = { id = id, qty = math.floor(qty + 0.5), max = max and math.floor(max) or nil, start = Count(id) }
    FT.db.shop = list
    FT.Fire("FT_SHOP_CHANGED")
    return true
end
function SH.Has(id)
    for _, x in ipairs((SH.Items())) do if x.id == id then return true end end
    return false
end

-- what's left of one item: its number less what came into your bags since the list was made
function SH.Left(x)
    return math.max(0, (x.qty or 0) - math.max(0, Count(x.id) - (x.start or 0)))
end

-- the list's items still to buy (a list done is gone)
function SH.Items()
    local list = FT.db and FT.db.shop
    if type(list) ~= "table" or type(list.items) ~= "table" then return {}, nil end
    local out = {}
    for _, x in ipairs(list.items) do
        local left = SH.Left(x)
        if left > 0 then out[#out + 1] = { id = x.id, qty = left, max = x.max } end
    end
    if #out == 0 then FT.db.shop = nil end
    return out, list.name
end

function SH.Clear()
    if FT.db then FT.db.shop = nil end
    FT.Fire("FT_SHOP_CHANGED")
end

-- the words under a Shopping list button, after a click
function SH.Said(n, ator)
    if n == 0 then return L["Nothing left to buy: you hold it all."] end
    return ator and string.format(L["%d on the auction house tab's Buy list, and in Auctionator's Shopping tab"], n)
        or string.format(L["%d on the auction house tab's Buy list"], n)
end

-- a Shopping list button's click: the list made, and the button says where it went for a few seconds (no chat)
function SH.Click(btn, name, items)
    local n, ator = SH.Set(name, items)
    if btn and btn.label then
        local was = btn.label:GetText()
        btn.label:SetText(n > 0 and L["On your Buy list"] or L["You hold it all"])
        btn.shopSaid = SH.Said(n, ator)
        if C_Timer and C_Timer.After then
            C_Timer.After(4, function() if btn.label:GetText() ~= was then btn.label:SetText(was) end end)
        end
    end
    return n, ator
end
