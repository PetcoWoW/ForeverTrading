-- Wolf: posting auctions from your bags, at the auction house. The Selling page works out the price, the deposit and
-- the cut; here, the posting itself: one question with all of it (and the warnings), then the post - goods that stack
-- by quantity (all your stacks together), anything else one item at a time. When the server warns about the price it
-- asks once more. Nothing is posted without your click; the item must still be the same one in the same place when
-- you click; one posting (or purchase) at a time; a posting made in the game's own window meanwhile makes ours step
-- aside.
local ADDON, FT = ...
local L = FT.L

local Sell = {}
FT.Sell = Sell

local AH = C_AuctionHouse
local Act = FT.AHAct
local Game = Act.GameFunctions("PostCommodity", "PostItem", "ConfirmPostCommodity", "ConfirmPostItem", "CancelSell")
local WAIT = 15 -- seconds the server has to answer a posting
local pending   -- { kind, itemID, loc, guid, qty, unit, duration, deposit, link, warnings, severe, posted, asking, warned }

local function Changed() FT.Fire("FT_SELL_STATE") end

function Sell.Possible()
    if not FT.ahOpen or not AH then return false end
    return AH.PostCommodity ~= nil and AH.PostItem ~= nil
end

function Sell.Busy() return pending ~= nil end

-- a price in whole copper (at least 1)
function Sell.Price(c)
    if not c then return nil end
    return math.max(1, math.floor(c))
end

-- the bag slot as the game wants it (nil: nothing there)
function Sell.Location(bag, slot)
    if not (bag and slot and ItemLocation and ItemLocation.CreateFromBagAndSlot) then return nil end
    local where = ItemLocation:CreateFromBagAndSlot(bag, slot)
    local exists = C_Item and C_Item.DoesItemExist
    if exists and not exists(where) then return nil end
    return where
end

-- "commodity" (sold by quantity, all stacks together) / "item" (one auction per item) / nil (the auction house won't
-- take it, or the game can't tell yet)
function Sell.Kind(loc)
    if not loc or not AH or not AH.GetItemCommodityStatus then return nil end
    local ok, status = pcall(AH.GetItemCommodityStatus, loc)
    if not ok or not status then return nil end
    local codes = Enum and Enum.ItemCommodityStatus or {}
    if status == (codes.Commodity or 2) then return "commodity" end
    if status == (codes.Item or 1) then return "item" end
    return nil
end

function Sell.Valid(loc)
    if not loc or not AH or not AH.IsSellItemValid then return false end
    local ok, valid = pcall(AH.IsSellItemValid, loc, false)
    return ok and valid and true or false
end

-- the deposit the auction house keeps (and gives back when it sells)
function Sell.Deposit(kind, itemID, loc, duration, qty)
    if not AH then return nil end
    local ok, deposit
    if kind == "commodity" and AH.CalculateCommodityDeposit then
        ok, deposit = pcall(AH.CalculateCommodityDeposit, itemID, duration, qty)
    elseif loc and AH.CalculateItemDeposit then
        ok, deposit = pcall(AH.CalculateItemDeposit, loc, duration, qty)
    end
    if ok and type(deposit) == "number" then return deposit end
    return nil
end

-- How long an auction runs: short, medium, long (the game's 1, 2, 3). WoW Forever: 2, 8 and 24 hours - Auctionator,
-- when it's there, knows this server's own.
local HOURS = { 2, 8, 24 }
local DURATION_NAMES = { "Short", "Medium", "Long" }
function Sell.Hours(i)
    local own = Auctionator and Auctionator.Constants and Auctionator.Constants.Durations
    local hours = type(own) == "table" and DURATION_NAMES[i] and own[DURATION_NAMES[i]]
    if type(hours) == "number" then return hours end
    return HOURS[i] or HOURS[2]
end

-- the whole posting in words (for the question), with its warnings
function Sell.Text(p)
    local total = p.unit * p.qty
    local cut = math.floor(total * FT.Cut())
    local lines = {
        L["Post %s x %s at %s each?"]:format(FT.Num(p.qty), p.link or FT.ItemText(p.itemID, 40), FT.Money(p.unit)),
        L["For all: %s. For %d hours."]:format(FT.Money(total), Sell.Hours(p.duration)),
        L["Deposit %s (back when it sells), the auction house's cut: %s."]:format(p.deposit and FT.Money(p.deposit) or "—", FT.Money(cut)),
        L["You get %s when it all sells."]:format(FT.Money(total - cut)),
    }
    if p.warnings and p.warnings[1] then
        lines[#lines + 1] = ""
        for _, warning in ipairs(p.warnings) do lines[#lines + 1] = warning end
    end
    return table.concat(lines, "\n")
end

-- the item is still the same one in the same place (bags can change while the question waits). Plain calls (the
-- item is there): nothing wrapped in your click before the posting itself.
local function Still(p)
    local loc, Item = p.loc, C_Item
    if not (loc and Item and Item.DoesItemExist and Item.DoesItemExist(loc)) then return false end
    if Item.GetItemID and Item.GetItemID(loc) ~= p.itemID then return false end
    if p.guid and Item.GetItemGUID and Item.GetItemGUID(loc) ~= p.guid then return false end
    if p.kind ~= "commodity" then return true end
    local have = FT.ItemCount(p.itemID)
    return not have or have >= p.qty
end

local function Done(refresh)
    local p = pending
    pending = nil
    Changed()
    if refresh and p and FT.ahOpen then FT.Scanner.LiveNow(p.itemID) end
end

-- the server has WAIT seconds to answer the posting, or it's let go (not while a question waits for you)
local function Arm(p)
    p.deadline = GetTime() + WAIT
    C_Timer.After(WAIT + 0.1, function()
        if pending ~= p or p.asking or GetTime() < p.deadline then return end
        if p.posted then FT.Tell(L["No answer from the server about the posting: look in the auction house window."]) end
        Done(true)
    end)
end

-- the game's posting (confirm: the second word, after a warning). One item per auction is posted at its own price;
-- only goods that stack go by quantity. True: the auction house wants it confirmed before it's made.
local function Call(p, confirm)
    if p.kind == "commodity" then
        local Post = confirm and Game.ConfirmPostCommodity or Game.PostCommodity
        return Post(p.loc, p.duration, p.qty, p.unit)
    end
    local Post = confirm and Game.ConfirmPostItem or Game.PostItem
    return Post(p.loc, p.duration, 1, nil, p.unit)
end

local Ask

-- the bags changed under the question: said, and let go
local function BagsChanged()
    FT.Tell(L["Your bags changed: the posting is cancelled. Check it and press Post again."])
end

local function OnPost(p, warn)
    if pending ~= p then return end
    p.asking = false
    if not Still(p) then
        BagsChanged()
        return Done(false)
    end
    p.posted, p.sentAt = true, GetTime()
    -- the first call of your click, nothing around it (the game wants it so)
    local wantsWord = Call(p, warn)
    FT.Debug("sell: called", warn and "Confirm" or "Post", p.kind, p.duration, p.qty, p.unit, "- the game answered", tostring(wantsWord))
    FT.Scanner.otherAt = GetTime() -- live searches wait
    Arm(p)
    if not wantsWord or warn then return end
    -- the auction house asks to confirm the posting: once more, then it's made
    p.posted, p.warned = false, true
    Ask(p, FT.C("accent", L["The auction house asks to confirm the posting."]) .. "\n\n" .. Sell.Text(p), L["Post"], true)
end

local function OnKeep(p)
    if pending ~= p or p.posted then return end
    -- the server holds a warned posting: it lets go of it
    if p.warned and Game.CancelSell then pcall(Game.CancelSell) end
    pending = nil
    Changed()
end

Ask = function(p, text, okLabel, warn)
    p.asking = true
    Act.Ask(p, {
        owner = p,
        title = L["Post an auction"],
        text = text,
        ok = okLabel,
        okStyle = warn and "down" or "primary",
        okDelay = (warn or p.severe) and 1.2 or nil,
        onOK = function() OnPost(p, warn) end,
        onCancel = function() OnKeep(p) end,
    })
end

-- p = { kind, itemID, loc, guid, qty, unit, duration, deposit, link, warnings, severe }: asks, then posts
function Sell.Post(p)
    if not Sell.Possible() then
        FT.Tell(FT.House.Why(L["Talk to an auctioneer to sell."]))
        return false
    end
    if pending or (FT.Buy and FT.Buy.Busy()) or (FT.Owned and FT.Owned.Busy()) then
        FT.Tell(L["Finish the purchase or posting under way first."])
        return false
    end
    if FT.Scanner.AHBusy() then
        FT.Tell(L["The game's auction house window is busy buying or selling: finish there first."])
        return false
    end
    if not (p.loc and p.kind and (p.qty or 0) > 0 and (p.unit or 0) > 0) then return false end
    if p.kind ~= "commodity" then p.qty = 1 end
    p.unit = Sell.Price(p.unit)
    if p.deposit and GetMoney() < p.deposit then
        FT.Tell(L["Not enough gold for the deposit: %s needed."]:format(FT.Money(p.deposit)))
        return false
    end
    local text = Sell.Text(p)
    pending = p
    Changed()
    Ask(p, text, L["Post"], false)
    FT.Debug("sell: question shown")
    return true
end

---------------------------------------------------------------------------
-- The server's answers
---------------------------------------------------------------------------
-- the posting we sent (nil: none, or not sent yet)
local function Sent() return pending and pending.posted and pending or nil end

-- a price far from the usual one: the server asks for a second word
FT.On("AUCTION_HOUSE_POST_WARNING", function()
    FT.Debug("sell: event POST_WARNING")
    local p = Sent()
    if not p or p.warned then return end
    p.warned, p.posted = true, false
    Ask(p, FT.C("down", L["The auction house warns: this price is far from the usual one. Post anyway?"]) .. "\n\n" .. Sell.Text(p),
        L["Post anyway"], true)
end)

-- posted: said in chat, and in My auctions at once (the server's list follows); the deposit for the deals journal
local function Posted(p, auctionID)
    FT.Print(L["Posted: %s x %s at %s each."]:format(FT.Num(p.qty), p.link or FT.ItemText(p.itemID, 40), FT.Money(p.unit)))
    if FT.Owned then
        FT.Owned.Add({ auctionID = auctionID, itemID = p.itemID, link = p.link, qty = p.qty, unit = p.unit,
            seconds = Sell.Hours(p.duration) * 3600 })
        FT.Owned.Reposted(p.itemID) -- (taken off to post again: posted again)
    end
    if FT.Journal then FT.Journal.Posted(p.itemID, p.qty, p.deposit) end
    FT.Fire("FT_AH_POSTED", p.itemID, p.qty, p.unit)
    Done(true)
end

FT.On("AUCTION_HOUSE_AUCTION_CREATED", function(auctionID)
    FT.Debug("sell: event AUCTION_CREATED")
    local p = Sent()
    if p then Posted(p, auctionID) end
end)

FT.On("AUCTION_HOUSE_SHOW_ERROR", function(code)
    FT.Debug("ah: event SHOW_ERROR", tostring(code), Act.ErrorName(code))
    local p = Sent()
    if not p then return end
    Done(true)
    -- the game's own red message usually comes in the same moment: said with it
    C_Timer.After(0.3, function()
        FT.Tell(Act.WithReasons(L["The posting didn't go through: check the auction house window."], p.said, Act.ErrorName(code)))
    end)
end)

-- the game's own line in chat, "Auction created.", when the event above doesn't come
FT.On("CHAT_MSG_SYSTEM", function(message)
    local p = Sent()
    if not p or type(message) ~= "string" then return end
    FT.Debug("sell: system line", message)
    if ERR_AUCTION_STARTED and message == ERR_AUCTION_STARTED then Posted(p, nil) end
end)

-- the game's red message right after our posting (its reason)
FT.On("UI_ERROR_MESSAGE", function(_, message)
    FT.Debug("ah: red message", tostring(message))
    local p = Sent()
    if p and p.sentAt and GetTime() - p.sentAt < 3 and type(message) == "string" then p.said = message end
end)

-- the game blocked our posting: the game's window it is
FT.On("FT_BLOCKED", function(func)
    if type(func) ~= "string" or not func:find("Post", 1, true) then return end
    FT.ShowGameAH()
    FT.Tell(L["The game stopped Wolf's posting this time: post it in the game's Sell tab (Wolf's price still holds)."])
    if pending then Done(false) end
end)

-- bags changed while the question waits: if it isn't the same item any more, the question goes
FT.On("BAG_UPDATE_DELAYED", function()
    local p = pending
    if not (p and p.asking) or Still(p) then return end
    BagsChanged()
    Act.Close(p)
end)

FT.On("AUCTION_HOUSE_CLOSED", function()
    local p = pending
    if not p then return end
    pending = nil
    Act.Close(p)
    Changed()
end)
