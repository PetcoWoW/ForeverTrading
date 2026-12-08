-- Wolf: your auctions. Read from the server at the auction house (when it opens, after you post or cancel, and when
-- you ask) and kept for this character, so they show away from it too. Taking one off asks first (the item comes
-- back by mail; the deposit is gone). Whether someone undercut you: the market's lowest price of the item against
-- yours.
local ADDON, FT = ...
local L = FT.L

local O = {}
FT.Owned = O

local AH = C_AuctionHouse
local Act = FT.AHAct
local GameCancel = Act.GameFunctions("CancelAuction").CancelAuction
local list, readAt   -- this visit's list: { auctionID, itemID, link, qty, unit, bid, timeLeft, seconds, sold, ended }
local cancelling     -- { auctionID, itemID, link, qty, sent, sentAt, said, ask, close }

-- the cancel didn't happen: said, with the game's red message and the auction house's reason when there were any
local function Failed(p, why)
    FT.Tell(Act.WithReasons(L["The auction wasn't cancelled."], p and p.said, why))
end

local function Saved()
    FT.db.owned = FT.db.owned or {}
    return FT.db.owned
end

-- your auctions are kept per character and auction house (your faction's under the character, as always)
local function KeyOf(house)
    local char = FT.charKey
    if not char then return nil end
    if house == "neutral" then return char .. "@neutral" end
    return char
end
local function MyKey() return KeyOf(FT.house) end

function O.Possible()
    if not FT.ahOpen or not AH then return false end
    return AH.QueryOwnedAuctions ~= nil
end

function O.Busy() return cancelling ~= nil end

-- (v0.66) Away from the auction house: the last visit's list without what has surely ended since - its time ran out
-- (the seconds the server said, or the longest of its band), or the auction house's letter about it was read (sold,
-- expired, cancelled: O.Ended). Before, an auction long gone could still say "undercut".
local BAND_MOST = Act.BAND_MOST
local function Live(a, readT, now)
    if a.ended then return false end
    local age = now - (a.at or readT or now)
    if a.seconds and a.seconds > 0 then return age < a.seconds end
    local most = a.timeLeft ~= nil and BAND_MOST[a.timeLeft]
    return age < (most or 172800)
end

-- the list, when it was read, and whether it's this visit's (away: the last visit's)
function O.List()
    if list and FT.ahOpen then
        local out = {}
        for _, a in ipairs(list) do if not a.ended then out[#out + 1] = a end end
        return out, readAt, true
    end
    local kept = MyKey() and Saved()[MyKey()]
    if not kept then return {}, nil, false end
    local now, out = time(), {}
    for _, a in ipairs(kept.list or {}) do
        if Live(a, kept.t, now) then out[#out + 1] = a end
    end
    return out, kept.t, false
end

-- both lists: the one kept from the last visit, this visit's
local function BothLists()
    local kept = MyKey() and Saved()[MyKey()]
    return { kept and kept.list or {}, list or {} }
end

-- (v0.66) The auction house's letter about one of yours was read (sold, expired or cancelled): that auction ended.
-- The one of that item - a sold one first, then one of that count - is marked so, in both lists. (91.1) Returns how
-- many it was: the journal's count for a letter that says 0 (Forever's, for a stack sold whole).
function O.Ended(itemID, qty)
    if not itemID then return end
    local best, bestScore
    for _, l in ipairs(BothLists()) do
        for _, a in ipairs(l) do
            if a.itemID == itemID and not a.ended then
                local score = (a.sold and 2 or 0) + ((qty and a.qty == qty) and 1 or 0)
                if not best or score > bestScore then best, bestScore = a, score end
            end
        end
    end
    if not best then return nil end
    best.ended = true
    -- the same auction in the other list (they share auction IDs)
    for _, l in ipairs(BothLists()) do
        for _, a in ipairs(l) do
            if a.auctionID and a.auctionID == best.auctionID then a.ended = true end
        end
    end
    FT.Fire("FT_OWNED_CHANGED")
    return best.qty
end

-- At once, before the server's list comes: one taken off goes, one posted comes (the list read after puts it all
-- right)
function O.Remove(auctionID)
    if not list or not auctionID then return end
    for i = #list, 1, -1 do
        if list[i].auctionID == auctionID then table.remove(list, i) end
    end
    FT.Fire("FT_OWNED_CHANGED")
end

-- a = { auctionID, itemID, link, qty, unit, seconds }: its time counted from now
function O.Add(a)
    a.at = time()
    list = list or {}
    readAt = readAt or a.at
    table.insert(list, 1, a)
    FT.Fire("FT_OWNED_CHANGED")
end

-- your lots up now: item -> unit price (rounded up) -> how many
function O.Map()
    local map = {}
    for _, a in ipairs((O.List())) do
        if a.itemID and a.unit and not a.sold then
            local prices = map[a.itemID] or {}
            map[a.itemID] = prices
            local unit = math.ceil(a.unit)
            prices[unit] = (prices[unit] or 0) + (a.qty or 1)
        end
    end
    return map
end

-- your own lots of an item: unit price -> how many
local function MineOf(itemID) return O.Map()[itemID] or {} end
O.MineOf = MineOf

-- How your auction stands against the others' (your own lots left out): { low = the others' lowest, ahead = how many
-- of theirs are cheaper than yours (nil: unknown), sure = from an order book as new as the price, bait } - nil when
-- no price is known
function O.Competition(a)
    if a.sold or not a.unit then return nil end
    local p, t, _, _, gone = FT.Price(a.itemID)
    local mine = MineOf(a.itemID)
    local book = FT.FreshBook(a.itemID, t)
    if not book then
        if not p or gone then return nil end
        -- the lowest price may be one of yours: then nobody else is known to be under you
        return { low = not mine[math.ceil(p)] and p or nil, sure = false, t = t }
    end
    local yours, low, ahead = math.ceil(a.unit), nil, 0
    for _, level in ipairs(book.levels) do
        local price = level[1]
        local theirs = level[2] - (mine[price] or 0)
        if theirs > 0 then
            low = low or price
            if price < yours then ahead = ahead + theirs end
        end
    end
    -- (Update 85.6) a few bait ones under a cliff don't beat yours: the lowest is where the real price starts (they
    -- still sell before yours: `ahead` keeps them)
    local bait
    if low and not (FT.Buy and FT.Buy.IsCommodity(a.itemID) == false) then
        local st = FT.An.Stats(a.itemID)
        local real, below = FT.Scanner.RealLevel(book.levels, mine, st and (st.fair or st.avg))
        if below then low, bait = real, below end
    end
    return { low = low, ahead = ahead, sure = true, t = book.t, bait = bait }
end

-- someone undercut you: the others' lowest under yours (nil: you're the cheapest, or no price known), and the
-- competition as above
function O.Undercut(a)
    local c = O.Competition(a)
    if not (c and c.low and a.unit) or c.low >= math.ceil(a.unit) then return nil end
    return c.low, c
end

-- the seconds an auction has left (the least of its band when only that is known; nil: unknown)
local BAND_LEAST = { [0] = 0, [1] = 1800, [2] = 7200, [3] = 28800 }
function O.SecondsLeft(a)
    if a.sold then return 0 end
    if not (a.seconds and a.seconds > 0) then
        if a.timeLeft == nil then return nil end
        return BAND_LEAST[a.timeLeft]
    end
    local _, read = O.List()
    local from = a.at or read
    local gone = from and (time() - from) or 0
    return math.max(0, a.seconds - gone)
end

-- "3 h", "25 min"
local function Hours(sec)
    if sec < 3600 then return L["%d min"]:format(math.max(1, math.floor(sec / 60))) end
    return L["%d h"]:format(math.floor(sec / 3600 + 0.5))
end

-- Undercut: wait, or take it off and post it again? { kind = "wait" / "repost" / "low" / "check", target (the price
-- to post again at), text }. It weighs what's listed under yours against what sells in the time yours has left
-- (FT.Sales), and a price posted again far under the fair or the vendor's price.
function O.Advice(a)
    local low, c = O.Undercut(a)
    if not low then return nil end
    local target = low - 1
    local s = FT.An.Stats(a.itemID)
    local function Advise(kind, text) return { kind = kind, target = target, text = text } end
    local vendor = FT.SellPriceKnown(a.itemID)
    local underVendor = vendor and target * (1 - FT.Cut()) < vendor
    if underVendor or (s.fair and target < s.fair * 0.8) then
        return Advise("low", L["Under the lowest would be %s: far under its fair price (or the vendor's). Rather wait for the cheap lots to go, or let yours run out."]:format(
            FT.Money(target, "short")))
    end
    local rate, left = s.sales, O.SecondsLeft(a)
    if c.sure and rate and rate.hours >= 3 and left then
        local willSell = rate.perDay * left / 86400
        local ahead = L["%s cheaper than yours"]:format(FT.Num(c.ahead))
        local sells, inTime = FT.Sales.PerDayText(rate), Hours(left)
        if willSell >= c.ahead + a.qty then
            return Advise("wait", L["%s; at %s, about %s sell in the %s yours has left - yours too, likely. Waiting costs nothing; posting again costs a deposit."]:format(
                ahead, sells, FT.Num(math.floor(willSell)), inTime))
        end
        return Advise("repost", L["%s; at %s, only about %s sell in the %s yours has left - yours likely won't. Take it off and post it again at %s (the deposit is lost, a new one is paid)."]:format(
            ahead, sells, FT.Num(math.floor(willSell)), inTime, FT.Money(target, "short")))
    end
    if c.sure then
        return Advise("check", L["%s cheaper than yours. To sell first: take it off and post it again at %s (the deposit is lost) - or wait if they are few and go fast."]:format(
            FT.Num(c.ahead), FT.Money(target, "short")))
    end
    return Advise("check", L["Check the prices first: how many are listed under yours, now."])
end

---------------------------------------------------------------------------
-- Taken off to post again: when the item is back in the bags, the Sell page has it first
---------------------------------------------------------------------------
O.repost = {} -- itemID -> { at, target, pending (the auction), count (in the bags then), back }

function O.CancelToRepost(a)
    local advice = O.Advice(a)
    if not O.Cancel(a) then return false end
    O.repost[a.itemID] = { at = time(), target = advice and advice.target, pending = a.auctionID, count = FT.ItemCount(a.itemID) }
    return true
end

-- the auction taken off: the item is on its way by mail
local function TakenOff(itemID)
    local w = itemID and O.repost[itemID]
    if not w or not w.pending then return end
    w.pending = nil
    FT.Print(L["Take it from your mailbox: back in your bags, the Sell page has it first, at a copper under the lowest."])
end

-- posted again (or given up after a while): no longer waited for
function O.Reposted(itemID)
    if not (itemID and O.repost[itemID]) then return end
    O.repost[itemID] = nil
    FT.Fire("FT_OWNED_CHANGED")
end

function O.Waiting(itemID)
    local w = itemID and O.repost[itemID]
    if w and time() - w.at > 6 * 3600 then
        O.repost[itemID] = nil
        return nil
    end
    return w
end

-- the item came back from the mail: said once
FT.On("BAG_UPDATE_DELAYED", function()
    for itemID, w in pairs(O.repost) do
        if not w.pending and not w.back and FT.ItemCount(itemID) > (w.count or 0) then
            w.back = true
            FT.Print(L["%s is back in your bags: the Sell page has it first, at a copper under the lowest."]:format(FT.ItemText(itemID, 40)))
            FT.Fire("FT_OWNED_CHANGED")
        end
    end
end)

---------------------------------------------------------------------------
-- Undercut: said in chat when it's seen (once per auction and price), at the auction house
---------------------------------------------------------------------------
local told = {} -- auctionID -> the lowest price it was told for

local function TellUndercuts()
    if FT.S.undercutAlert == false or not list then return end
    local news = {}
    for _, a in ipairs(list) do
        local low = not a.sold and O.Undercut(a)
        if low and a.auctionID and told[a.auctionID] ~= low then
            told[a.auctionID] = low
            news[#news + 1] = { a = a, low = low }
        end
    end
    for i = 1, math.min(#news, 4) do
        local a = news[i].a
        FT.Print(L["Undercut: %s - yours %s, now %s."]:format(a.link or FT.ItemText(a.itemID, 40),
            FT.Money(math.ceil(a.unit), "short"), FT.Money(O.Undercut(a), "short")))
    end
    if #news > 4 then FT.Print(L["...and %d more: Sell > My auctions."]:format(#news - 4)) end
end

local function SoonTell() FT.Debounce("undercuts", 2, TellUndercuts) end

---------------------------------------------------------------------------
-- (v0.61) Undercut since when, and since the last prices: your listings (kept away from the auction house too)
-- against the newest prices - a reload with the prices companion's, a scan of yours or a guildmate's. Each one
-- undercut keeps the time it was first seen; after a login or /reload, the ones new since last time are one quiet
-- line in chat with [See them] (Sell > My auctions)
---------------------------------------------------------------------------
function O.CheckSinceLast()
    if FT.LITE then return {} end -- (v0.64) undercut alerts: the full Wolf's
    local l = O.List()
    local before = FT.db.undercut or {}
    local now, news = {}, {}
    for _, a in ipairs(l or {}) do
        if a.auctionID and not a.sold then
            local low = O.Undercut(a)
            if low then
                local prev = before[a.auctionID]
                now[a.auctionID] = { low = low, since = prev and prev.since or time() }
                if not prev then news[#news + 1] = a end
            end
        end
    end
    FT.db.undercut = now
    return news
end
function O.UndercutSince(a)
    local x = a and a.auctionID and FT.db and FT.db.undercut and FT.db.undercut[a.auctionID]
    return x and x.since or nil
end
-- your listings of an item now: { qty, unit (the lowest of yours), low (the others' lowest under it), since }
function O.Mine(itemID)
    local out
    for _, a in ipairs((O.List()) or {}) do
        if a.itemID == itemID and not a.sold and a.unit then
            out = out or { qty = 0 }
            out.qty = out.qty + (a.qty or 1)
            if not out.unit or a.unit < out.unit then out.unit = a.unit end
            local low = O.Undercut(a)
            if low and (not out.low or low < out.low) then out.low, out.since = low, O.UndercutSince(a) end
        end
    end
    return out
end

FT.ChatAction("auctions", function() FT.Show("sell") end)
local checkedThisLogin = false
FT.On("FT_MARKET_READY", function()
    if checkedThisLogin then return end
    checkedThisLogin = true
    C_Timer.After(15, function()
        local news = O.CheckSinceLast()
        if #news == 0 or FT.S.undercutAlert == false then return end
        local names = {}
        for i = 1, math.min(2, #news) do names[i] = news[i].link or FT.ItemText(news[i].itemID, 30) end
        FT.Print(string.format(#news == 1 and L["Undercut since the last prices: %s. %s"] or L["%d of your auctions undercut since the last prices: %s. %s"],
            #news == 1 and names[1] or #news, #news == 1 and FT.ChatLink("auctions", L["See it"], L["Sell > My auctions."]) or table.concat(names, ", "),
            #news > 1 and FT.ChatLink("auctions", L["See them"], L["Sell > My auctions."]) or nil))
    end)
end)
FT.On("FT_OWNED_CHANGED", SoonTell)
FT.On("FT_SCAN_DONE", SoonTell)
-- a live price of an item you have up: said again
FT.On("FT_LIVE_UPDATED", function(itemID)
    for _, a in ipairs(list or {}) do
        if a.itemID == itemID then return SoonTell() end
    end
end)

---------------------------------------------------------------------------
-- Reading them from the server (at the auction house); asked again a few times when the server is busy
---------------------------------------------------------------------------
local BY_NAME = { { sortOrder = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Name or 1, reverseSort = false } }
local tries = 0
function O.Query(again)
    if not O.Possible() then return false end
    tries = again and tries + 1 or 1
    local ready = not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady()
    local asked = ready and pcall(AH.QueryOwnedAuctions, BY_NAME)
    FT.Debug("owned: asked the server, ready", ready, "ok", asked, "try", tries)
    local at = GetTime()
    O.askedAt = at
    if tries < 4 then
        -- no answer to this ask yet: once more
        C_Timer.After(ready and 4 or 1, function()
            local answered = readAt and readAt >= time() - 5
            if O.askedAt == at and not answered and FT.ahOpen then O.Query(true) end
        end)
    end
    return asked and true or false
end

-- a stackable good (its buyout is per unit; anything else's is for the whole auction)
local function IsCommodity(itemKey)
    if not AH.GetItemKeyInfo or not itemKey then return false end
    local ok, info = pcall(AH.GetItemKeyInfo, itemKey)
    return ok and type(info) == "table" and info.isCommodity == true
end

-- the server's auction as ours
local function FromServer(a, soldStatus)
    local qty = a.quantity or 1
    local unit = a.buyoutAmount
    if unit and qty > 1 and not IsCommodity(a.itemKey) then unit = unit / qty end
    return { auctionID = a.auctionID, itemID = a.itemKey.itemID, link = a.itemLink, qty = qty, unit = unit, bid = a.bidAmount,
        timeLeft = a.timeLeft, seconds = a.timeLeftSeconds, sold = a.status == soldStatus }
end

FT.On("OWNED_AUCTIONS_UPDATED", function()
    -- read by the game's own window while the other house's prices are on: not ours to keep
    if not FT.ahOpen or not AH or not AH.GetNumOwnedAuctions or not AH.GetOwnedAuctionInfo then return end
    local soldStatus = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1
    local out = {}
    for i = 1, AH.GetNumOwnedAuctions() or 0 do
        local a = AH.GetOwnedAuctionInfo(i)
        if a and a.itemKey and a.itemKey.itemID then out[#out + 1] = FromServer(a, soldStatus) end
    end
    list, readAt = out, time()
    FT.Debug("owned: the server sent", #out, "auctions")
    if MyKey() then Saved()[MyKey()] = { t = readAt, list = out } end
    FT.Fire("FT_OWNED_CHANGED")
    -- the auction you wanted to take off while the list was being read: its question now
    local w = O.wanted
    O.wanted = nil
    if not w or GetTime() - w.at >= 15 then return end
    for _, a in ipairs(out) do
        if a.auctionID == w.auctionID then return O.Cancel(a, w.opts) end
    end
    FT.Tell(L["That auction isn't up any more (sold or ended)."])
end)

-- read fresh after posting, and a few seconds after going online at the auction house (it opened, or its own prices
-- are on again); away: the list of the house whose prices are on, as last read
local function QuerySoon(delay)
    C_Timer.After(delay, function() if FT.ahOpen then O.Query() end end)
end
FT.On("AUCTION_HOUSE_AUCTION_CREATED", function() QuerySoon(0.5) end)
FT.On("FT_AH_CHANGED", function()
    if FT.ahOpen then return QuerySoon(3) end
    if not list then return end
    list, readAt = nil, nil
    FT.Fire("FT_OWNED_CHANGED")
end)
FT.On("AUCTION_HOUSE_CLOSED", function()
    list = nil
    FT.Fire("FT_OWNED_CHANGED")
end)

-- the other house's prices on: its list as last read (read again when online there)
FT.On("FT_HOUSE_CHANGED", function()
    list, readAt = nil, nil
    FT.Fire("FT_OWNED_CHANGED")
end)

---------------------------------------------------------------------------
-- Taking one off
---------------------------------------------------------------------------
-- (Update 78: Forever lets Wolf's click cancel - tested; a safety net) the game stopped ours: its own window
local function InTheGamesWindow()
    FT.ShowGameAH()
    FT.Tell(L["The game stopped Wolf's take-off this time: take it off in the game's Auctions tab."])
end

function O.Blocked() return O.gameOnly == true end

-- the question's text: what comes off, what it costs (nil: not enough gold for it - said)
local function Question(a)
    local text = L["Take %s x %s off the auction house?"]:format(FT.Num(a.qty), a.link or FT.ItemText(a.itemID, 40)) .. "\n"
        .. L["It comes back by mail; the deposit isn't returned."]
    if not AH.GetCancelCost then return text end
    local ok, cost = pcall(AH.GetCancelCost, a.auctionID)
    if not ok or type(cost) ~= "number" or cost <= 0 then return text end
    if GetMoney() < cost then
        FT.Tell(L["Not enough gold: %s needed."]:format(FT.Money(cost)))
        return nil
    end
    return text .. "\n" .. L["Cancelling costs %s."]:format(FT.Money(cost))
end

function O.Cancel(a, opts)
    if O.gameOnly then
        InTheGamesWindow()
        return false
    end
    if not O.Possible() or not GameCancel then
        FT.Tell(FT.House.Why(L["Talk to an auctioneer to cancel."]))
        return false
    end
    if cancelling or (FT.Buy and FT.Buy.Busy()) or (FT.Sell and FT.Sell.Busy()) then
        FT.Tell(L["Finish the purchase or posting under way first."])
        return false
    end
    if a.sold then return false end
    -- the list must be the server's of this visit (the one kept from last time may be out of date): it's read, and
    -- the question comes by itself when it's here. (One just posted shows before the server numbers it: its number
    -- comes with the list.)
    local _, _, live = O.List()
    if not live or not a.auctionID then
        O.wanted = a.auctionID and { auctionID = a.auctionID, at = GetTime(), opts = opts } or nil
        O.Query()
        FT.Print(L["Reading your auctions from the auction house: the question comes in a moment."])
        return false
    end
    local text = Question(a)
    if not text then return false end
    local p = { auctionID = a.auctionID, itemID = a.itemID, link = a.link, qty = a.qty, ask = opts and opts.ask, close = opts and opts.close }
    cancelling = p
    Act.Ask(p, {
        owner = p,
        title = L["Cancel the auction"],
        text = text,
        ok = L["Cancel the auction"],
        cancel = L["Keep it"],
        okStyle = "down",
        onOK = function()
            if cancelling ~= p then return end
            p.sent, p.sentAt = true, GetTime()
            -- the very first thing in your click, nothing around it (the game wants it so)
            GameCancel(p.auctionID)
            FT.Debug("owned: CancelAuction called, auction", p.auctionID)
            -- no word in a while: the list is read again anyway
            C_Timer.After(10, function()
                if cancelling ~= p then return end
                cancelling = nil
                O.Query()
            end)
        end,
        onCancel = function()
            if p.sent then return end
            if cancelling == p then cancelling = nil end
            -- not taken off: not waited for to post again
            local w = O.repost[p.itemID]
            if w and w.pending == p.auctionID then O.repost[p.itemID] = nil end
        end,
    })
    return true
end

-- the game blocked our cancel: from now on (this session) the game's window does it
FT.On("FT_BLOCKED", function(func)
    if type(func) ~= "string" or not func:find("CancelAuction", 1, true) then return end
    O.gameOnly = true
    if cancelling then
        cancelling = nil
        InTheGamesWindow()
    end
    FT.Fire("FT_OWNED_CHANGED")
end)

-- the one we sent came off: said, and out of the list
local function CameOff(p)
    FT.Print(L["Taken off: %s x %s (it comes by mail)."]:format(FT.Num(p.qty), p.link or FT.ItemText(p.itemID, 40)))
    FT.Fire("FT_AH_CANCELLED", p.itemID, p.qty, p.unit)
    cancelling = nil
    O.Remove(p.auctionID)
    TakenOff(p.itemID)
end

local function Sent() return cancelling and cancelling.sent and cancelling or nil end

FT.On("AUCTION_CANCELED", function(auctionID)
    FT.Debug("owned: event AUCTION_CANCELED", tostring(auctionID))
    local p = Sent()
    if p and (auctionID == nil or auctionID == p.auctionID) then
        CameOff(p)
    elseif auctionID then
        O.Remove(auctionID)
    end
    C_Timer.After(0.5, O.Query)
end)

FT.On("AUCTION_HOUSE_SHOW_ERROR", function(code)
    local p = Sent()
    if not p then return end
    cancelling = nil
    -- the game's own red message usually comes in the same moment: said with it
    C_Timer.After(0.3, function() Failed(p, Act.ErrorName(code)) end)
    C_Timer.After(0.5, O.Query)
end)

-- the game's own line in chat, "Auction cancelled.", when the event above doesn't come
FT.On("CHAT_MSG_SYSTEM", function(message)
    local p = Sent()
    if not p or type(message) ~= "string" then return end
    FT.Debug("owned: system line", message)
    if not ERR_AUCTION_REMOVED or message ~= ERR_AUCTION_REMOVED then return end
    CameOff(p)
    C_Timer.After(0.5, O.Query)
end)

-- the game's red message right after our cancel (its reason)
FT.On("UI_ERROR_MESSAGE", function(_, message)
    local p = Sent()
    if p and p.sentAt and GetTime() - p.sentAt < 3 and type(message) == "string" then p.said = message end
end)

FT.On("AUCTION_HOUSE_CLOSED", function()
    local p = cancelling
    if not p then return end
    cancelling = nil
    Act.Close(p)
end)
