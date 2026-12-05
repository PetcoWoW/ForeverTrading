-- Wolf: the deals journal - what you really bought and sold at the auction house, and what it brought.
-- The auction house's mail says it exactly (its invoice: the price, the cut, the deposit back, how many, who),
-- read when you open your mailbox; the deposits of what you post here are written when you post. Kept per server
-- and side (all your characters, both auction houses), 90 days. The cut is learned per house (by the letter's
-- sender: Blackwater signs with its name).
--   S sold: v = the price, f = the cut          B bought: v = the price paid
--   D deposit paid: v                            R deposit back (with a sale): v
--   X expired, C cancelled (came back by mail): how many
local ADDON, FT = ...
local L = FT.L

local J = {}
FT.Journal = J

local KEEP = 90 * 86400
local MAX_EVENTS = 4000

local events      -- parsed: { { t, k, id, q, v, f }, ... } oldest first
local Enc, Dec = FT.Hist.Enc, FT.Hist.Dec

local function R()
    local r = FT.Side()
    r.journal = r.journal or ""
    r.journalSeen = r.journalSeen or {}
    return r
end

local function Load()
    if events then return events end
    events = {}
    for rec in R().journal:gmatch("([^;]+);") do
        local t, k, id, q, v, f = rec:match("^(%w+),(%a),(%w*),(%w*),(%w*),(%w*)$")
        if t then
            local e = { t = Dec(t), k = k, id = Dec(id), q = Dec(q) or 0, v = Dec(v) or 0, f = Dec(f) or 0 }
            -- a sale or a purchase written with no count (Forever's letters say 0): one
            if (k == "S" or k == "B") and e.q <= 0 then e.q = 1 end
            events[#events + 1] = e
        end
    end
    return events
end

local function Save()
    local cutoff = time() - KEEP
    local first = 1
    while events[first] and (events[first].t < cutoff or #events - first + 1 > MAX_EVENTS) do first = first + 1 end
    local kept, parts = {}, {}
    for i = first, #events do
        local e = events[i]
        kept[#kept + 1] = e
        parts[#parts + 1] = Enc(e.t) .. "," .. e.k .. "," .. (e.id and Enc(e.id) or "") .. "," .. Enc(e.q) .. ","
            .. Enc(e.v) .. "," .. Enc(e.f) .. ";"
    end
    events = kept
    R().journal = table.concat(parts)
end

-- (91.1) once: sales and buys written as one that were plainly a stack (Forever's letters say 0 for a stack sold
-- whole) get their count back from their gold and the item's price - the same test as a new letter
local function Repair()
    local r = R()
    if r.journalFix911 or not (FT.Price and events) then return end
    -- (with prices to judge by: not before the first ones are in)
    local rows = FT.Market and FT.Market.Rows and FT.Market.Rows()
    if not (rows and #rows > 0) then return end
    local fixed = 0
    for _, e in ipairs(events) do
        if (e.k == "S" or e.k == "B") and e.q == 1 and e.id and e.v and e.v > 0 then
            local q = J.HowMany and J.HowMany(nil, nil, nil, e.v, e.id) or 1
            if q > 1 then e.q, fixed = q, fixed + 1 end
        end
    end
    r.journalFix911 = true
    if fixed > 0 then Save(); FT.Debug("journal: counts put back on", fixed, "letters") end
end
FT.On("FT_PRICES_CHANGED", function() if events then Repair() end end)

-- every event kept, oldest first (read-only: { t, k, id, q, v, f })
function J.Events() Load(); Repair(); return events end

-- one event (kind as above); said to the pages
function J.Add(k, itemID, qty, value, fee, t)
    Load()
    local e = { t = t or time(), k = k, id = itemID, q = math.floor((qty or 0) + 0.5), v = math.floor((value or 0) + 0.5),
        f = math.floor((fee or 0) + 0.5) }
    -- in time order (a mail read late is of its own time)
    local i = #events
    while i > 0 and events[i].t > e.t do i = i - 1 end
    table.insert(events, i + 1, e)
    Save()
    FT.Debounce("journalChanged", 0.5, function() FT.Fire("FT_JOURNAL_CHANGED") end)
end

---------------------------------------------------------------------------
-- The auction house's mail
---------------------------------------------------------------------------
-- "Auction successful: %s" and the others, as patterns (the game's own words, in its language)
local function Pattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local p = fmt:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "^" .. p:gsub("%%%%s", "(.+)") .. "$"
end
local SUBJECTS = {
    { "sold", Pattern(AUCTION_SOLD_MAIL_SUBJECT) }, { "won", Pattern(AUCTION_WON_MAIL_SUBJECT) },
    { "expired", Pattern(AUCTION_EXPIRED_MAIL_SUBJECT) }, { "cancelled", Pattern(AUCTION_REMOVED_MAIL_SUBJECT) },
}

local function Classify(subject)
    if type(subject) ~= "string" then return nil end
    for _, s in ipairs(SUBJECTS) do
        if s[2] then
            local name = subject:match(s[2])
            if name then return s[1], name end
        end
    end
    return nil
end
J.Classify = Classify -- (89.5: Wolf Flip's mailbox button)

-- a mail read before (the same letter: its kind, item, buyer, price, count and the time it runs out - this last
-- within a few minutes, as the client counts it)
local function Seen(key, expires)
    local n = 0
    for _, e in ipairs(R().journalSeen[key] or {}) do
        if math.abs(e - expires) < 300 then n = n + 1 end
    end
    return n
end

local function MarkSeen(key, expires)
    local seen = R().journalSeen
    seen[key] = seen[key] or {}
    table.insert(seen[key], expires)
end

-- letters run out within 30 days: what they were known by goes after that
local function PruneSeen()
    local seen, now = R().journalSeen, time()
    for key, list in pairs(seen) do
        for i = #list, 1, -1 do
            if list[i] < now - 86400 then table.remove(list, i) end
        end
        if #list == 0 then seen[key] = nil end
    end
end

-- the item of a letter: its attachment, else the item of the name in the subject
-- (91.1, Jay: "holdings are not showing accurate numbers for what they bought it as") how many a letter is for
-- when its count says 0 (Forever's letters do, for a stack sold whole - each such sale was written as one, so the
-- buys it sold stayed on the books and Paid priced what you hold from buys long sold): the "(20)" in its subject,
-- else what Wolf saw of that auction, else its gold over the item's price when that's plainly a stack
local function HowMany(count, name, known, gold, id)
    if type(count) == "number" and count > 0 then return count end
    local n = type(name) == "string" and tonumber(name:match("%((%d+)%)%s*$"))
    if n and n > 0 then return n end
    if type(known) == "number" and known > 0 then return known end
    local p = id and FT.Price and FT.Price(id)
    if p and p > 0 and type(gold) == "number" and gold > p * 1.5 then
        local q = math.floor(gold / p + 0.5)
        if q >= 2 and math.abs(gold / q - p) / p <= 0.35 then return q end
    end
    return 1
end
J.HowMany = HowMany

local function ItemOf(i, name)
    -- the link says the item for sure; the count is the 4th answer of newer clients (name, itemID, texture,
    -- count), told by their 2nd being the same item
    local link = GetInboxItemLink and GetInboxItemLink(i, 1)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    if GetInboxItem then
        local a, b, _, d = GetInboxItem(i, 1)
        if id then return id, (b == id and type(d) == "number") and d or nil end
        if type(a) == "string" then name = a end
    end
    return id or (name and FT.NameIndex()[name]) or nil, nil
end

-- (Update 69) the letters already read while this mailbox is open: their invoices aren't asked for again. Asking
-- for every letter's invoice on every change of the inbox (each letter taken is one) is what made the game say
-- "you're doing that too fast" at a full mailbox.
local readThisVisit = {}
-- letters alike this visit (two auctions of one item ending together): each counts, read in one go or not
local twins = {}
-- (Update 78) a mailbox full of auction letters isn't asked about all at once (each invoice is a question to the
-- server, and dozens in one moment made the game say "You're doing that too much"): a few a second, until all are
-- read. A letter you take or delete is read right then, whatever the pace.
local PER_READ, READ_EVERY = 3, 1
local mailOpen, moreQueued, lastPaced = false, false, -math.huge
FT.On("MAIL_CLOSED", function() wipe(readThisVisit); wipe(twins); mailOpen = false end)

local ReadMail
local function ReadMore()
    if moreQueued then return end
    moreQueued = true
    C_Timer.After(READ_EVERY, function()
        moreQueued = false
        if mailOpen then ReadMail() end
    end)
end

ReadMail = function(only)
    if not (GetInboxNumItems and GetInboxHeaderInfo and FT.db) then return end
    local now, n, added = time(), GetInboxNumItems() or 0, 0
    local index
    -- the pace holds however often the inbox changes: a read sooner than a second after the last asks nothing new
    local budget, more = PER_READ, false
    if not only then
        if GetTime() - lastPaced < READ_EVERY then budget = 0 else lastPaced = GetTime() end
    end
    local headCount = {}
    for i = 1, n do
        local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
        local kind, name = Classify(subject)
        -- (the same letter again: by its subject, gold and when it runs out, to the minute; alike letters counted)
        local head = kind and type(daysLeft) == "number" and table.concat({ tostring(subject), tostring(money),
            math.floor((now + daysLeft * 86400) / 60) }, "|") or nil
        if head then
            headCount[head] = (headCount[head] or 0) + 1
            head = head .. "#" .. headCount[head]
            if readThisVisit[head] then kind = nil end
        end
        if kind and type(daysLeft) == "number" and ((only and i ~= only) or (not only and budget <= 0)) then
            if not only then more = true end
            kind = nil
        end
        if kind and type(daysLeft) == "number" then
            if not only then budget = budget - 1 end
            readThisVisit[head] = true
            local expires = now + math.floor(daysLeft * 86400)
            -- the letter came about when it would run out less the time letters keep (30 days)
            local at = math.min(now, expires - 30 * 86400)
            local invType, invItem, buyer, bid, _, deposit, cut, _, _, count
            if GetInboxInvoiceInfo then invType, invItem, buyer, bid, _, deposit, cut, _, _, count = GetInboxInvoiceInfo(i) end
            name = invItem or name
            index = index or FT.NameIndex()
            local id = name and index[name]
            local key = table.concat({ kind, tostring(name), tostring(buyer), tostring(bid or money), tostring(count) }, "|")
            local twin = key .. "|" .. math.floor(expires / 300)
            twins[twin] = (twins[twin] or 0) + 1
            if twins[twin] > Seen(key, expires) then
                MarkSeen(key, expires)
                if kind == "sold" then
                    -- the cut this auction house takes: learned from the sale (a price large enough to tell it)
                    local field = (FT.House.OfSender(sender) == "neutral") and "cutSeenNeutral" or "cutSeen"
                    local seenCut = FT.db[field]
                    if bid and type(cut) == "number" and bid >= 1000 and not (seenCut and (seenCut.at or 0) > at) then
                        FT.db[field] = { rate = cut / bid, at = at }
                    end
                    local known = FT.Owned and FT.Owned.Ended and FT.Owned.Ended(id, (type(count) == "number" and count > 0) and count or nil)
                    if invType and bid then
                        -- how many: the letter's count when it says one; Forever's say 0 for a stack sold whole (91.1)
                        J.Add("S", id, HowMany(count, subject, known, bid, id), bid, cut, at)
                        if deposit and deposit > 0 then J.Add("R", id, 0, deposit, 0, at) end
                    elseif type(money) == "number" and money > 0 then
                        -- no invoice to read: the gold that came (the price less the cut, with the deposit back)
                        J.Add("S", id, 1, money, 0, at)
                    end
                    added = added + 1
                elseif kind == "won" then
                    local itemID, qty = ItemOf(i, name)
                    if invType and bid then
                        J.Add("B", itemID or id, (type(count) == "number" and count > 0) and count or qty
                            or HowMany(nil, subject, nil, bid, itemID or id), bid, 0, at)
                        added = added + 1
                    end
                else
                    local itemID, qty = ItemOf(i, name)
                    if FT.Owned and FT.Owned.Ended then FT.Owned.Ended(itemID or id, qty) end
                    J.Add(kind == "expired" and "X" or "C", itemID or id, qty or 1, 0, 0, at)
                    added = added + 1
                end
            end
        end
    end
    if added > 0 then FT.Debug("journal:", added, "letters of the auction house written") end
    PruneSeen()
    if more then ReadMore() end
end

-- Read at once whenever the inbox changes, and the moment a letter is taken or deleted - before it goes ("Open all"
-- and mail addons' "Collect all" take letters faster than any wait); a letter read before isn't written twice.
FT.On("MAIL_INBOX_UPDATE", function() FT.Debounce("journalMail", 0.2, ReadMail) end)
FT.On("MAIL_SHOW", function()
    mailOpen = true
    ReadMail()
end)
local hooked = false
FT.On("FT_READY", function()
    if hooked then return end
    hooked = true
    for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function(i) pcall(ReadMail, type(i) == "number" and i or nil) end)
        end
    end
end)

-- what you post here: its deposit
function J.Posted(itemID, qty, deposit)
    if deposit and deposit > 0 then J.Add("D", itemID, qty, deposit, 0) end
end

---------------------------------------------------------------------------
-- What it brought
---------------------------------------------------------------------------
-- Since `from` (time): totals { income (sold, the cut taken off), cut, spent (bought), deposits (paid), back
-- (deposits back), result, sold, bought, expired, cancelled } and per item rows { id, sold, income, bought, spent,
-- expired, cancelled, result, avgBuy, avgSell }
function J.Summary(from)
    local tot = { income = 0, cut = 0, spent = 0, deposits = 0, back = 0, sold = 0, bought = 0, expired = 0, cancelled = 0 }
    local byID, rows = {}, {}
    local function Row(id)
        local key = id or 0
        local r = byID[key]
        if not r then
            r = { id = id, sold = 0, income = 0, bought = 0, spent = 0, expired = 0, cancelled = 0, deposits = 0 }
            byID[key] = r
            rows[#rows + 1] = r
        end
        return r
    end
    -- (89.7, Jay: "the trades in Holdings need to be accurate") what a sale made is against what those units cost
    -- you - first in, first out, over every buy the journal keeps, not only the period's - not the period's gold in
    -- and out: buying 100 and selling 10 this week isn't a loss of 90, it's 90 still held. Units with no buy on
    -- record (farmed, looted, from before) cost nothing.
    local lots = {}
    local function Cost(id, q)
        local l = lots[id]
        local cost, left = 0, q
        while l and l[1] and left > 0 do
            local lot = l[1]
            local take = math.min(lot.q, left)
            cost, left = cost + take * lot.unit, left - take
            lot.q = lot.q - take
            if lot.q <= 0 then table.remove(l, 1) end
        end
        return cost
    end
    for _, e in ipairs(Load()) do
        if e.id and (e.q or 0) > 0 then
            if e.k == "B" then
                lots[e.id] = lots[e.id] or {}
                table.insert(lots[e.id], { q = e.q, unit = e.v / e.q })
            end
        end
        local cost = (e.k == "S" and e.id and (e.q or 0) > 0) and Cost(e.id, e.q) or 0
        if e.t >= from then
            local r = Row(e.id)
            if e.k == "S" then
                local net = e.v - e.f
                r.sold, r.income = r.sold + e.q, r.income + net
                r.cost = (r.cost or 0) + cost
                tot.sold, tot.income, tot.cut = tot.sold + e.q, tot.income + net, tot.cut + e.f
                tot.cost = (tot.cost or 0) + cost
            elseif e.k == "B" then
                r.bought, r.spent = r.bought + e.q, r.spent + e.v
                tot.bought, tot.spent = tot.bought + e.q, tot.spent + e.v
            elseif e.k == "D" then
                r.deposits = r.deposits + e.v
                tot.deposits = tot.deposits + e.v
            elseif e.k == "R" then
                r.deposits = r.deposits - e.v
                tot.back = tot.back + e.v
            elseif e.k == "X" then
                r.expired, tot.expired = r.expired + e.q, tot.expired + e.q
            elseif e.k == "C" then
                r.cancelled, tot.cancelled = r.cancelled + e.q, tot.cancelled + e.q
            end
        end
    end
    for _, r in ipairs(rows) do
        r.cost = r.cost or 0
        r.result = r.income - r.cost - math.max(0, r.deposits)
        r.avgBuy = r.bought > 0 and r.spent / r.bought or nil
        r.avgSell = r.sold > 0 and r.income / r.sold or nil
    end
    -- deposits: what was paid and not given back (one posted in the game's window was never seen paid: its
    -- deposit back is no income)
    tot.lost = math.max(0, tot.deposits - tot.back)
    tot.cost = tot.cost or 0
    tot.result = tot.income - tot.cost - tot.lost
    return tot, rows
end

-- any event at all (the page says how to start when there are none)
function J.Empty()
    return #Load() == 0
end

FT.On("FT_DATA_CLEARED", function() events = nil end)
FT.On("FT_LOGIN", function() events = nil end)
