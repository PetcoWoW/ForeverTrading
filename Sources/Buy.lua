-- Wolf: buying from the order book, at the auction house.
--  * Goods that stack: the server is asked what that many of the cheapest cost right now; you see its exact price
--    (with a warning when it's dearer than the book showed, or it changed meanwhile) and confirm.
--  * Gear: the cheapest auction of exactly that version with a buyout (not yours) is found; you confirm it.
-- Nothing is bought without your click on the question that shows the server's price. One purchase at a time; a
-- purchase made in the game's own window (or by another addon) meanwhile makes ours step aside; one the server
-- doesn't answer is let go after a while.
local ADDON, FT = ...
local L = FT.L

local B = {}
FT.Buy = B

local AH = C_AuctionHouse
local Act = FT.AHAct
local Game = Act.GameFunctions("StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "CancelCommoditiesPurchase", "PlaceBid")
local WAIT = 15 -- seconds the server has to answer (a quote, a search, a purchase)
local pending   -- the purchase: { kind = "commodity" | "item", itemID, qty, expected, key, unit, total, auctionID, price, ... }

local function Name(id) return FT.ItemText(id, 40) end

-- Goods that stack are bought by quantity (the cheapest first), gear one auction at a time. nil: not known yet (the
-- game is loading the item - it's asked for). (Update 78.1) Without waiting on the item to load where it can: the
-- auction house's last search of it, then its kind (gear is never a stack; herbs, cloth, potions, gems are). Only an
-- odd one waits, asked for right away.
local GEAR = { [2] = true, [4] = true }                            -- weapons, armour
local STACKS = { [0] = true, [3] = true, [5] = true, [7] = true }  -- consumables, gems, reagents, trade goods
local askedAt = {} -- (Update 79) the server is asked about one item at most every 10 seconds ("doing that too much")

-- what the auction house itself says: its item key's info, then its last search of the item
local function HouseSays(itemID, quiet)
    if AH and AH.MakeItemKey and AH.GetItemKeyInfo and not quiet then
        askedAt[itemID] = GetTime()
        local ok, info = pcall(AH.GetItemKeyInfo, AH.MakeItemKey(itemID))
        if ok and type(info) == "table" and info.isCommodity ~= nil then return info.isCommodity end
    end
    if AH and AH.GetNumCommoditySearchResults then
        local ok, n = pcall(AH.GetNumCommoditySearchResults, itemID)
        if ok and type(n) == "number" and n > 0 then return true end
    end
    return nil
end

function B.IsCommodity(itemID)
    if not itemID then return nil end
    local quiet = askedAt[itemID] and GetTime() - askedAt[itemID] < 10
    local said = HouseSays(itemID, quiet)
    if said ~= nil then return said end
    if FT.Cached(itemID) then
        local stack = select(8, FT.GetItemInfo(itemID))
        if stack then return stack > 1 end
    end
    local class = FT.ItemClass(itemID)
    if GEAR[class] then return false end
    if STACKS[class] then return true end
    if C_Item and C_Item.RequestLoadItemDataByID and not quiet then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    return nil
end

function B.Possible()
    if not FT.ahOpen or not AH then return false end
    return AH.StartCommoditiesPurchase ~= nil
end

function B.Busy() return pending ~= nil end

local function Done(refresh)
    local p = pending
    pending = nil
    if refresh and p and FT.ahOpen then FT.Scanner.LiveNow(p.itemID) end
end

-- let the purchase go: its question closes; a stack's quote is given back to the server
local function LetGo(p, cancelQuote)
    pending = nil
    Act.Close(p)
    if cancelQuote and Game.CancelCommoditiesPurchase then pcall(Game.CancelCommoditiesPurchase) end
end

-- the server has WAIT seconds to answer, or the purchase is let go (not while the question waits for you)
local function Arm(p)
    p.deadline = GetTime() + WAIT
    C_Timer.After(WAIT + 0.1, function()
        if pending ~= p or p.asking or GetTime() < p.deadline then return end
        if p.confirmed then FT.Tell(L["No answer from the server about the purchase: check your bags and mailbox."]) end
        Done(true)
    end)
end

-- the question for this purchase; OK held back a moment when the price just changed
local function Ask(p, text, hold)
    p.asking = true
    Act.Ask(p, {
        owner = p,
        title = L["Buy"],
        text = text,
        ok = L["Buy"],
        okDelay = hold and 1.2 or nil,
        onOK = function()
            if pending ~= p then return end
            p.asking, p.confirmed = false, true
            -- the first call of your click, nothing around it (the game wants it so)
            if p.kind == "commodity" then
                Game.ConfirmCommoditiesPurchase(p.itemID, p.qty)
            else
                Game.PlaceBid(p.auctionID, p.price)
            end
            Arm(p)
        end,
        onCancel = function()
            if pending ~= p then return end
            p.asking = false
            if p.kind == "commodity" and Game.CancelCommoditiesPurchase then pcall(Game.CancelCommoditiesPurchase) end
            pending = nil
        end,
    })
end

-- a warning when the server's price is over 5% dearer than the book showed ("" when it isn't)
local function Dearer(p, unit)
    local expected = p.expected
    if not (expected and expected > 0 and unit) or unit <= expected * 1.05 then return "" end
    return "\n\n" .. FT.C("down", L["Dearer than the order book showed (%s each): some lots were bought meanwhile."]:format(FT.Money(expected)))
end

-- why a purchase can't start now (nil: it can)
local function CantStart()
    if not B.Possible() then return FT.House.Why(L["Talk to an auctioneer to buy."]) end
    if pending then
        return pending.asking and L["Answer the question about the purchase first."] or L["A purchase is waiting for the server."]
    end
    if (FT.Sell and FT.Sell.Busy()) or (FT.Owned and FT.Owned.Busy()) then return L["Finish the purchase or posting under way first."] end
    if FT.Scanner.AHBusy() then return L["The game's auction house window is busy buying or selling: finish there first."] end
end

-- Buy: qty of itemID (gear: one auction); expectedUnit: what the book showed, to warn when it went up
function B.Start(itemID, qty, expectedUnit, opts)
    local why = CantStart()
    if why then
        FT.Tell(why)
        return false
    end
    local commodity = B.IsCommodity(itemID)
    if commodity == nil then
        FT.Tell(L["The item is still loading: try again in a moment."])
        return false
    end
    qty = math.floor(qty or 1)
    if not itemID or qty < 1 then return false end
    FT.Scanner.otherAt = GetTime() -- live searches wait while we talk to the server
    local p = { kind = commodity and "commodity" or "item", itemID = itemID, qty = commodity and qty or 1, expected = expectedUnit,
        ask = opts and opts.ask, close = opts and opts.close }
    pending = p
    Arm(p)
    local asked
    if commodity then
        asked = pcall(Game.StartCommoditiesPurchase, itemID, qty)
    else
        -- gear: its auctions, the cheapest first
        local S = FT.Scanner
        p.key = S.KeyFor(itemID)
        local byPrice = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0, reverseSort = false } }
        S.sending = true
        asked = pcall(AH.SendSearchQuery, p.key, byPrice, false)
        S.sending = false
    end
    if not asked then
        pending = nil
        FT.Tell(L["The purchase didn't go through."])
        return false
    end
    return true
end

---------------------------------------------------------------------------
-- Goods that stack: the server's price, then the purchase
---------------------------------------------------------------------------
-- the stack purchase waiting (nil: none); confirmed: only once you said yes
local function Stack(confirmed)
    local p = pending
    if p and p.kind == "commodity" and (not confirmed or p.confirmed) then return p end
end

-- the server's price holds for a while: when it runs out, the question goes
local function WatchQuote(p)
    if not AH.GetQuoteDurationRemaining then return end
    local ok, left = pcall(AH.GetQuoteDurationRemaining)
    if not ok or type(left) ~= "number" or left <= 0 then return end
    p.quote = (p.quote or 0) + 1
    local quote = p.quote
    C_Timer.After(left, function()
        if pending ~= p or not p.asking or p.quote ~= quote then return end
        FT.Tell(L["The server's price ran out: press Buy again."])
        Act.Close(p)
    end)
end

FT.On("COMMODITY_PRICE_UPDATED", function(unit, total)
    local p = Stack()
    if not p or type(total) ~= "number" then return end
    local before = p.total
    -- the same price again after you confirmed: nothing to ask (the purchase goes on)
    if p.confirmed and before == total then return end
    p.unit, p.total = unit, total
    p.confirmed = false -- a new price after you confirmed: the server asks again
    if GetMoney() < total then
        FT.Tell(L["Not enough gold: %s needed."]:format(FT.Money(total)))
        return LetGo(p, true)
    end
    local text = L["Buy %s x %s for %s?"]:format(FT.Num(p.qty), Name(p.itemID), FT.Money(total)) .. "\n"
        .. L["%s each - the server's price right now."]:format(FT.Money(unit or total / p.qty)) .. FT.FloorWarn(total)
    local changed = before ~= nil and before ~= total
    if changed then
        text = text .. "\n\n" .. FT.C("down", L["The price changed: it was %s, now %s."]:format(FT.Money(before), FT.Money(total)))
    else
        text = text .. Dearer(p, unit)
    end
    Ask(p, text, changed)
    WatchQuote(p)
end)

FT.On("COMMODITY_PRICE_UNAVAILABLE", function()
    local p = Stack()
    if not p then return end
    LetGo(p, false)
    FT.Tell(L["The price isn't available any more: the lots changed. Try again."])
    if FT.ahOpen then FT.Scanner.LiveNow(p.itemID) end
end)

FT.On("COMMODITY_PURCHASE_SUCCEEDED", function()
    local p = Stack(true)
    if not p then return end
    FT.Print(L["Bought: %s x %s for %s."]:format(FT.Num(p.qty), Name(p.itemID), FT.Money(p.total)))
    FT.Fire("FT_AH_BOUGHT", p.itemID, p.qty, p.total)
    Done(true)
end)

FT.On("COMMODITY_PURCHASE_FAILED", function()
    if not Stack(true) then return end
    FT.Tell(L["The purchase didn't go through."])
    Done(true)
end)

---------------------------------------------------------------------------
-- Gear: the cheapest auction of exactly that version, then the buyout
---------------------------------------------------------------------------
local KEY_PARTS = { "itemLevel", "itemSuffix", "battlePetSpeciesID" }
local function SameKey(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or a.itemID ~= b.itemID then return false end
    for _, part in ipairs(KEY_PARTS) do
        if (a[part] or 0) ~= (b[part] or 0) then return false end
    end
    return true
end

-- an auction you could buy out: one item, a buyout, not yours (its buyoutAmount is its whole price)
local function Buyable(info)
    return info and info.auctionID and (info.buyoutAmount or 0) > 0 and (info.quantity or 1) == 1
        and not info.containsOwnerItem and not info.containsAccountItem
end

-- the gear purchase waiting (nil: none); confirmed: only once you said yes
local function Gear(confirmed)
    local p = pending
    if p and p.kind == "item" and (not confirmed or p.confirmed) then return p end
end

local function OnItemResults(itemKey)
    local p = Gear()
    if not p or p.asking or p.confirmed or not SameKey(itemKey, p.key) then return end
    local best
    for i = 1, AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(itemKey) or 0 do
        local info = AH.GetItemSearchResultInfo(itemKey, i)
        if Buyable(info) and (not best or info.buyoutAmount < best.buyoutAmount) then best = info end
    end
    if not best then
        -- more results may come; none at all once they're all in
        local all = not AH.HasFullItemSearchResults or AH.HasFullItemSearchResults(itemKey)
        if all then
            FT.Tell(L["No auction of it to buy out right now."])
            pending = nil
        end
        return
    end
    p.auctionID, p.price = best.auctionID, best.buyoutAmount
    if GetMoney() < p.price then
        FT.Tell(L["Not enough gold: %s needed."]:format(FT.Money(p.price)))
        pending = nil
        return
    end
    local text = L["Buy out %s for %s?"]:format(best.itemLink or Name(p.itemID), FT.Money(p.price)) .. "\n"
        .. L["Its cheapest auction with a buyout right now."] .. Dearer(p, p.price) .. FT.FloorWarn(p.price)
    Ask(p, text, false)
end

FT.On("ITEM_SEARCH_RESULTS_UPDATED", OnItemResults)
FT.On("ITEM_SEARCH_RESULTS_ADDED", OnItemResults)

FT.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
    local p = Gear(true)
    if not p or (auctionID and auctionID ~= p.auctionID) then return end
    FT.Print(L["Bought out: %s for %s."]:format(Name(p.itemID), FT.Money(p.price)))
    FT.Fire("FT_AH_BOUGHT", p.itemID, 1, p.price)
    Done(true)
end)

FT.On("AUCTION_HOUSE_SHOW_ERROR", function()
    if not Gear(true) then return end
    FT.Tell(L["The purchase didn't go through."])
    Done(true)
end)

---------------------------------------------------------------------------
-- Blocked, the server too busy for our question, walking away
---------------------------------------------------------------------------
-- (Update 78: Forever lets Wolf's click buy - tested; a safety net) the game stopped ours: its window, the item searched
FT.On("FT_BLOCKED", function(func)
    if type(func) ~= "string" or not (func:find("Purchase", 1, true) or func:find("PlaceBid", 1, true)) then return end
    FT.ShowGameAH()
    if pending and pending.itemID then FT.SearchItems({ pending.itemID }) end
    FT.Tell(L["The game stopped Wolf's purchase this time: its own window is searching the item - buy there."])
    pending = nil
end)

FT.On("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    local p = pending
    if not p or p.asking or p.confirmed then return end
    FT.Tell(L["The auction house is busy: try again in a few seconds."])
    pending = nil
end)

FT.On("AUCTION_HOUSE_CLOSED", function()
    local p = pending
    if p then LetGo(p, false) end
end)
