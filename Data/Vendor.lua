-- Wolf: what crafting materials cost at a vendor.
-- 1. what a merchant really charged you (recorded when you visit one: Sources/Game.lua)
-- 2. what Mastercraft recorded the same way
-- 3. for the common vendor-sold reagents below: an estimate from the item's sell price (vendors sell
--    for about four times what they pay)
local ADDON, FT = ...

local VENDOR_REAGENTS = {
    -- threads
    [2320] = true, [2321] = true, [4291] = true, [8343] = true, [14341] = true,
    -- vials
    [3371] = true, [3372] = true, [8925] = true, [18256] = true,
    -- flux, rods, wood, stock, coal, ink
    [2880] = true, [3466] = true, [18567] = true, [6217] = true, [4470] = true, [11291] = true,
    [4399] = true, [4400] = true, [3857] = true, [10647] = true, [10648] = true,
    -- dyes and bleach
    [2324] = true, [2604] = true, [2605] = true, [4340] = true, [4341] = true, [4342] = true,
    [6260] = true, [6261] = true, [10290] = true,
    -- salt, spices, drinks used in cooking
    [4289] = true, [2678] = true, [2692] = true, [3713] = true, [2665] = true, [159] = true,
    [1179] = true, [2596] = true, [17194] = true, [17196] = true,
    -- poisons (the poison supplier): Dust of Decay, Essence of Pain, Deathweed, Essence of Agony,
    -- Dust of Deterioration
    [2928] = true, [2930] = true, [5173] = true, [8923] = true, [8924] = true,
}
FT.VENDOR_REAGENTS = VENDOR_REAGENTS

-- (Update 75) finished goods a vendor sells that the sources miss: out of every buy list (Raid & PvP included)
local VENDOR_GOODS = {
    [8529] = true, -- Noggenfogger Elixir: Sprinkle Noggenfogger, Gadgetzan
}
FT.VENDOR_GOODS = VENDOR_GOODS

-- price per item at a vendor, and how sure we are ("seen" / "estimate")
-- (Update 77) a vendor the sources name counts only when the market agrees: if it sells briskly on the auction
-- house for well over what that vendor would charge, the vendor isn't a real way to get it (a Darkmoon Faire or
-- quartermaster stock, a far-off limited seller). Before 77 Dreamfoil was costed at 3s 52 from such a vendor (35s on
-- the AH), and ~500 items were dropped from every buy list as "vendor items".
local fakeMemo = {}
FT.On("FT_SCAN_DONE", function() wipe(fakeMemo) end)
-- (89.10, Jay: "it's putting all the white vendor stuff in the auction house to buy... I paid 14 gold for stuff I can
-- buy off a vendor") only for what's also gathered (Dreamfoil from a far-off vendor): thread, dye, flux, flour, spices,
-- parchment - a vendor's, however briskly the lazy buy them on the auction house
local function Gathered(itemID)
    if VENDOR_REAGENTS[itemID] then return false end -- the everyday list: a vendor's, always
    local g = FT.Where and FT.Where.Get and FT.Where.Get(itemID)
    return g and ((g.nodes and #g.nodes > 0) or (g.skin and #g.skin > 0)) or false
end
local function NotReallyVendor(itemID, estimate)
    local m = fakeMemo[itemID]
    if m == nil then
        m = false
        if not Gathered(itemID) then fakeMemo[itemID] = false return false end
        local p = FT.Price and FT.Price(itemID)
        if not p then return false end -- no price yet (the feed still loading): ask again later
        if estimate and p > estimate * 1.5 then
            local rate = FT.Feed and FT.Feed.Rate and FT.Feed.Rate(itemID)
            local sold = rate and rate.perDay or (FT.Sales and FT.Sales.Rate(itemID) or {}).perDay or 0
            m = sold >= 10
        end
        fakeMemo[itemID] = m
    end
    return m
end
FT.NotReallyVendor = NotReallyVendor

function FT.VendorBuy(itemID)
    if not itemID then return nil end
    local own = FT.db and FT.db.vendor[itemID]
    if own then return own, "seen" end
    -- (v0.50: and anything a vendor of your side sells, from the sources - vendors charge about four times what
    -- they pay; Update 77: when the market agrees)
    local everyday = VENDOR_REAGENTS[itemID] or VENDOR_GOODS[itemID]
    if everyday or (FT.Where and FT.Where.VendorSold(itemID)) then
        local _, _, _, sellPrice = FT.Item(itemID)
        if sellPrice and sellPrice > 0 then
            local est = sellPrice * 4
            if everyday or not NotReallyVendor(itemID, est) then return est, "estimate" end
        end
    end
    return nil
end

-- (Update 73) a vendor sells it (any amount): an auction house pick only when it's cheaper there than at the
-- vendor (by a tenth) and it actually sells (3 a day) - else every list leaves it out (a craft's breakdown still
-- shows it, from the vendor)
local vendorMemo = {}
FT.On("FT_SCAN_DONE", function() wipe(vendorMemo) end)
function FT.VendorItem(id)
    if not id then return false end
    if VENDOR_REAGENTS[id] or VENDOR_GOODS[id] then return true end
    -- (89.10) a merchant you visited sold it to you
    if FT.db and FT.db.vendor and FT.db.vendor[id] then return true end
    local m = vendorMemo[id]
    if m == nil then
        -- (only items the sources say a vendor sells are looked up: cheap for the thousands that aren't)
        local src = FT.SRC and FT.SRC[id]
        m = type(src) == "string" and src:find("v=", 1, true) ~= nil and FT.Where and FT.Where.VendorSold(id) or false
        -- (Update 77) and the market agrees (see NotReallyVendor)
        if m then
            local _, _, _, sellPrice = FT.Item(id)
            if sellPrice and sellPrice > 0 and NotReallyVendor(id, sellPrice * 4) then m = false end
        end
        vendorMemo[id] = m and true or false
    end
    return m and true or false
end
-- (89.10, Jay: "anything that you can buy off of a vendor... that would burn a new player") a vendor sells it: never
-- bought on the auction house, cheaper there or not (Update 73 let it through at a tenth under the vendor's - a few
-- cheap listings, then the book walked up). Gathered things a vendor also sells: as before.
-- Herbs, ore and leather some vendor also sells (a few at a time) still come from the auction house when it's cheaper
-- there: FT.VendorOnly is the rest - what nobody gathers.
function FT.VendorOnly(id)
    return FT.VendorItem(id) and not Gathered(id)
end
function FT.VendorSkip(id, price)
    if not FT.VendorItem(id) then return false end
    if FT.VendorOnly(id) then return true end
    local v = FT.VendorBuy(id)
    price = price or FT.Price(id)
    local rate = FT.Sales and FT.Sales.Rate(id)
    if v and price and price < v * 0.9 and rate and (rate.perDay or 0) >= 3 then return false end
    return true
end

-- The vendor price floor (v0.50): what a vendor sells it for, when the auction house asks more - never pay over
-- that. Returns the vendor's price and how sure ("seen" / "estimate"), nil when the auction house is cheaper or
-- no vendor sells it.
function FT.VendorFloor(itemID, ahPrice)
    local v, how = FT.VendorBuy(itemID)
    if not v or not ahPrice or ahPrice <= v then return nil end
    return v, how
end

-- what a vendor pays you for one
function FT.VendorSell(itemID)
    local _, _, _, sellPrice = FT.Item(itemID)
    if sellPrice and sellPrice > 0 then return sellPrice end
    return nil
end
