-- Wolf: the deals journal - what you really bought and sold at the auction house, and what it brought.
-- Written for Wolf (Dec 2026, the standalone rewrite).
--
-- The auction house's letters say it exactly: a sale's invoice gives the price, the cut, the deposit back, how
-- many and who bought. They're read when the mailbox opens; the deposit of what you post here is written as you
-- post. Kept per server and side (all your characters, both auction houses) for 90 days. The cut each house takes
-- is learned from its sales (Blackwater signs its letters with its own name).
--
-- One entry: when (t), what kind (k), the item (id), how many (q), the gold (v) and the cut (f):
--   S sold (v the price, f the cut)    B bought (v what was paid)
--   D deposit paid                     R deposit back, with a sale
--   X expired, C cancelled: came back by mail (q how many)
local ADDON, FT = ...

local J = {}
FT.Journal = J

local KEEP_DAYS, MOST = 90, 4000
local LETTER_DAYS = 30 -- how long the game keeps a letter

---------------------------------------------------------------------------
-- The record, kept as one string: "t,k,id,q,v,f;" per entry, the numbers in Wolf's short number code
---------------------------------------------------------------------------
local Enc, Dec = FT.Hist.Enc, FT.Hist.Dec
local ONE = "^" .. ("(%w*),"):rep(5) .. "(%w*)$"

local list -- the entries, oldest first (read once, then kept here)

local function Store()
    local side = FT.Side()
    side.journal = side.journal or ""
    side.journalSeen = side.journalSeen or {}
    return side
end

local function Counted(kind) return kind == "S" or kind == "B" end

local function Parse(text)
    local t, k, id, q, v, f = text:match(ONE)
    if not t or t == "" or not k:match("^%a$") then return nil end
    local entry = { t = Dec(t), k = k, id = Dec(id), q = Dec(q) or 0, v = Dec(v) or 0, f = Dec(f) or 0 }
    -- (Forever's letters say 0 for a sale or a buy of one, and for a stack sold whole: one at least)
    if Counted(k) and entry.q <= 0 then entry.q = 1 end
    return entry
end

local function Write(e)
    return table.concat({ Enc(e.t), e.k, e.id and Enc(e.id) or "", Enc(e.q), Enc(e.v), Enc(e.f) }, ",") .. ";"
end

local function Entries()
    if not list then
        list = {}
        for text in Store().journal:gmatch("([^;]+);") do
            list[#list + 1] = Parse(text)
        end
    end
    return list
end

-- written back, the old and the over-many left out
local function Keep()
    local from, oldest = 1, time() - KEEP_DAYS * 86400
    while list[from] and (list[from].t < oldest or #list - from >= MOST) do from = from + 1 end
    local kept, out = {}, {}
    for i = from, #list do
        kept[#kept + 1] = list[i]
        out[#out + 1] = Write(list[i])
    end
    list = kept
    Store().journal = table.concat(out)
end

-- one entry (kind as above), put in its time's place: a letter read late is of its own time
function J.Add(k, itemID, qty, value, fee, t)
    Entries()
    local function Whole(n) return math.floor((n or 0) + 0.5) end
    local e = { t = t or time(), k = k, id = itemID, q = Whole(qty), v = Whole(value), f = Whole(fee) }
    local at = #list + 1
    while at > 1 and list[at - 1].t > e.t do at = at - 1 end
    table.insert(list, at, e)
    Keep()
    FT.Debounce("journalChanged", 0.5, function() FT.Fire("FT_JOURNAL_CHANGED") end)
end

-- what you post here: its deposit
function J.Posted(itemID, qty, deposit)
    if deposit and deposit > 0 then J.Add("D", itemID, qty, deposit, 0) end
end

---------------------------------------------------------------------------
-- How many a letter is for, when its count says 0
-- (91.1, Jay: "holdings are not showing accurate numbers for what they bought it as": each stack sold whole was
-- written as one, so the buys it sold stayed on the books.) In turn: the letter's count, the "(20)" ending its
-- subject, what Wolf saw of that auction, its gold over the item's price when that's plainly a stack, else one.
---------------------------------------------------------------------------
local function Positive(n) return type(n) == "number" and n > 0 and n or nil end

local function StackBy(gold, itemID)
    local each = itemID and FT.Price and FT.Price(itemID)
    if not (each and each > 0 and type(gold) == "number" and gold > each * 1.5) then return nil end
    local n = math.floor(gold / each + 0.5)
    -- (near enough to the price apiece to be sure)
    if n >= 2 and math.abs(gold / n - each) / each <= 0.35 then return n end
    return nil
end

function J.HowMany(count, subject, known, gold, itemID)
    return Positive(count)
        or Positive(type(subject) == "string" and tonumber(subject:match("%((%d+)%)%s*$")))
        or Positive(known)
        or StackBy(gold, itemID)
        or 1
end

-- (91.1) once, when prices are in: the sales and buys written as one that were plainly a stack get their count
local function CountsBack()
    local side = Store()
    if side.journalFix911 or not (FT.Price and list) then return end
    local rows = FT.Market and FT.Market.Rows and FT.Market.Rows()
    if not (rows and #rows > 0) then return end
    local fixed = 0
    for _, e in ipairs(list) do
        if Counted(e.k) and e.q == 1 and e.id and e.v and e.v > 0 then
            local n = J.HowMany(nil, nil, nil, e.v, e.id)
            if n > 1 then e.q, fixed = n, fixed + 1 end
        end
    end
    side.journalFix911 = true
    if fixed > 0 then
        Keep()
        FT.Debug("journal: counts put back on", fixed, "letters")
    end
end
FT.On("FT_PRICES_CHANGED", function() if list then CountsBack() end end)

-- every entry, oldest first (read only)
function J.Events()
    Entries()
    CountsBack()
    return list
end

function J.Empty() return #Entries() == 0 end

-- (the saved data was cleared, or another character logged in: read afresh)
local function Forget() list = nil end
FT.On("FT_DATA_CLEARED", Forget)
FT.On("FT_LOGIN", Forget)

---------------------------------------------------------------------------
-- The auction house's letters
---------------------------------------------------------------------------
-- the game's subjects ("Auction successful: %s"...), in its language, as patterns catching the item's name
local function Catching(format)
    if type(format) ~= "string" then return nil end
    local escaped = format:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    return "^" .. escaped:gsub("%%%%s", "(.+)") .. "$"
end
local LETTERS = {
    { kind = "sold", pattern = Catching(AUCTION_SOLD_MAIL_SUBJECT) },
    { kind = "won", pattern = Catching(AUCTION_WON_MAIL_SUBJECT) },
    { kind = "expired", pattern = Catching(AUCTION_EXPIRED_MAIL_SUBJECT) },
    { kind = "cancelled", pattern = Catching(AUCTION_REMOVED_MAIL_SUBJECT) },
}

-- a subject -> its kind and the item's name (nil for any other letter)
function J.Classify(subject)
    if type(subject) ~= "string" then return nil end
    for _, letter in ipairs(LETTERS) do
        local name = letter.pattern and subject:match(letter.pattern)
        if name then return letter.kind, name end
    end
    return nil
end

-- Letters written before, by what they say (kind, item, buyer, gold, count) and when they run out (as the client
-- counts that: within five minutes). A day after, what they were known by is let go.
local SAME_WITHIN = 300

local function TimesSeen(key, expires)
    local n = 0
    for _, at in ipairs(Store().journalSeen[key] or {}) do
        if math.abs(at - expires) < SAME_WITHIN then n = n + 1 end
    end
    return n
end

local function NoteSeen(key, expires)
    local seen = Store().journalSeen
    seen[key] = seen[key] or {}
    table.insert(seen[key], expires)
end

local function ForgetOldSeen()
    local seen, yesterday = Store().journalSeen, time() - 86400
    for key, times in pairs(seen) do
        for i = #times, 1, -1 do
            if times[i] < yesterday then table.remove(times, i) end
        end
        if not times[1] then seen[key] = nil end
    end
end

-- a letter's item: its attachment's link says it for sure, with the count as newer clients' 4th answer (when their
-- 2nd is that same item); else the attachment's name, else the subject's
local function Attached(i, name)
    local link = GetInboxItemLink and GetInboxItemLink(i, 1)
    local itemID = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    if GetInboxItem then
        local attachedName, attachedID, _, count = GetInboxItem(i, 1)
        if itemID then return itemID, (attachedID == itemID and type(count) == "number") and count or nil end
        if type(attachedName) == "string" then name = attachedName end
    end
    return itemID or (name and FT.NameIndex()[name]) or nil, nil
end

-- the cut this house takes, from a sale big enough to tell it (the newest letter's word stands)
local function LearnCut(sender, price, cut, at)
    local field = FT.House.OfSender(sender) == "neutral" and "cutSeenNeutral" or "cutSeen"
    local before = FT.db[field]
    if price and type(cut) == "number" and price >= 1000 and not (before and (before.at or 0) > at) then
        FT.db[field] = { rate = cut / price, at = at }
    end
end

local function Ended(itemID, qty)
    return FT.Owned and FT.Owned.Ended and FT.Owned.Ended(itemID, qty)
end

-- What each kind of letter writes; true when it wrote. The letter: i, sender, subject, money, at, the item (id,
-- by name) and its invoice (when the game gives one: kind, price, deposit, cut, count).
local WRITE = {}

function WRITE.sold(m)
    LearnCut(m.sender, m.price, m.cut, m.at)
    local known = Ended(m.id, Positive(m.count))
    if m.invoice and m.price then
        J.Add("S", m.id, J.HowMany(m.count, m.subject, known, m.price, m.id), m.price, m.cut, m.at)
        if m.deposit and m.deposit > 0 then J.Add("R", m.id, 0, m.deposit, 0, m.at) end
    elseif type(m.money) == "number" and m.money > 0 then
        -- no invoice to read: the gold that came (the price less the cut, with the deposit back)
        J.Add("S", m.id, 1, m.money, 0, m.at)
    end
    return true
end

function WRITE.won(m)
    if not (m.invoice and m.price) then return false end
    local itemID, qty = Attached(m.i, m.name)
    itemID = itemID or m.id
    J.Add("B", itemID, Positive(m.count) or qty or J.HowMany(nil, m.subject, nil, m.price, itemID), m.price, 0, m.at)
    return true
end

local function CameBack(m, kind)
    local itemID, qty = Attached(m.i, m.name)
    itemID = itemID or m.id
    Ended(itemID, qty)
    J.Add(kind, itemID, qty or 1, 0, 0, m.at)
    return true
end
function WRITE.expired(m) return CameBack(m, "X") end
function WRITE.cancelled(m) return CameBack(m, "C") end

-- Reading the mailbox. Each invoice is a question to the server, so:
-- (Update 69) a letter read while the mailbox is open isn't asked about again (every letter taken changes the
--   inbox; asking again each time made a full mailbox say "you're doing that too fast");
-- (Update 78) a full mailbox is read a few letters a second, not all at once ("You're doing that too much");
-- a letter you take or delete is read right then, whatever the pace (it's about to go).
-- Two letters alike this visit (two auctions of one item ending together) each count, read together or not.
local PER_TURN, TURN = 3, 1
local thisVisit, alike = {}, {}
local open, waiting, lastTurn = false, false, -math.huge

local Read

local function ReadOnSoon()
    if waiting then return end
    waiting = true
    C_Timer.After(TURN, function()
        waiting = false
        if open then Read() end
    end)
end

-- one letter read: true when it wrote
local function Take(i, kind, name, sender, subject, money, daysLeft, now, Index)
    local expires = now + math.floor(daysLeft * 86400)
    local m = { i = i, kind = kind, sender = sender, subject = subject, money = money,
        -- (it came when it would run out less the time letters keep)
        at = math.min(now, expires - LETTER_DAYS * 86400) }
    if GetInboxInvoiceInfo then
        local invoice, item, buyer, price, _, deposit, cut, _, _, count = GetInboxInvoiceInfo(i)
        m.invoice, m.buyer, m.price, m.deposit, m.cut, m.count = invoice, buyer, price, deposit, cut, count
        name = item or name
    end
    m.name = name
    m.id = name and Index()[name]
    local key = table.concat({ kind, tostring(name), tostring(m.buyer), tostring(m.price or money), tostring(m.count) }, "|")
    local twin = key .. "|" .. math.floor(expires / SAME_WITHIN)
    alike[twin] = (alike[twin] or 0) + 1
    if alike[twin] <= TimesSeen(key, expires) then return false end
    NoteSeen(key, expires)
    return WRITE[kind](m)
end

-- only: the one letter to read now (taken or deleted); else as many as the pace allows
Read = function(only)
    if not (GetInboxNumItems and GetInboxHeaderInfo and FT.db) then return end
    local now = time()
    local left, more, written = PER_TURN, false, 0
    if not only then
        -- (however often the inbox changes: sooner than a turn after the last, nothing new is asked)
        if GetTime() - lastTurn < TURN then left = 0 else lastTurn = GetTime() end
    end
    local index
    local function Index()
        index = index or FT.NameIndex()
        return index
    end
    local heads = {}
    for i = 1, GetInboxNumItems() or 0 do
        local _, _, sender, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
        local kind, name = J.Classify(subject)
        if kind and type(daysLeft) == "number" then
            -- this visit's letters, by subject, gold and when they run out (to the minute), the alike counted
            local head = table.concat({ tostring(subject), tostring(money), math.floor((now + daysLeft * 86400) / 60) }, "|")
            heads[head] = (heads[head] or 0) + 1
            head = head .. "#" .. heads[head]
            if thisVisit[head] or (only and i ~= only) then
                -- (read already, or not the one asked for)
            elseif not only and left <= 0 then
                more = true
            else
                if not only then left = left - 1 end
                thisVisit[head] = true
                if Take(i, kind, name, sender, subject, money, daysLeft, now, Index) then written = written + 1 end
            end
        end
    end
    if written > 0 then FT.Debug("journal:", written, "letters of the auction house written") end
    ForgetOldSeen()
    if more then ReadOnSoon() end
end

-- read whenever the inbox changes, and the moment a letter is taken or deleted, before it goes ("Open all" and the
-- mail addons' "Collect all" are faster than any wait)
FT.On("MAIL_SHOW", function()
    open = true
    Read()
end)
FT.On("MAIL_INBOX_UPDATE", function() FT.Debounce("journalMail", 0.2, Read) end)
FT.On("MAIL_CLOSED", function()
    wipe(thisVisit)
    wipe(alike)
    open = false
end)

local hooked = false
FT.On("FT_READY", function()
    if hooked then return end
    hooked = true
    for _, name in ipairs({ "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem" }) do
        if type(_G[name]) == "function" then
            hooksecurefunc(name, function(i) pcall(Read, type(i) == "number" and i or nil) end)
        end
    end
end)

---------------------------------------------------------------------------
-- What it brought
---------------------------------------------------------------------------
-- (89.7, Jay: "the trades in Holdings need to be accurate") A sale's result is against what those units cost you:
-- first in, first out over every buy kept, not only the period's. Buying 100 and selling 10 this week isn't a loss
-- of 90, it's 90 still held. Units with no buy on record (farmed, looted, from before) cost nothing.
local function Lots()
    local held = {}
    local book = {}
    function book.Bought(e)
        held[e.id] = held[e.id] or {}
        table.insert(held[e.id], { q = e.q, unit = e.v / e.q })
    end
    function book.Sold(e)
        local cost, need, lots = 0, e.q, held[e.id]
        while lots and lots[1] and need > 0 do
            local lot = lots[1]
            local take = math.min(lot.q, need)
            cost, need, lot.q = cost + take * lot.unit, need - take, lot.q - take
            if lot.q <= 0 then table.remove(lots, 1) end
        end
        return cost
    end
    return book
end

-- what each entry adds to its item's row and to the totals
local TALLY = {
    S = function(row, tot, e, cost)
        local net = e.v - e.f
        row.sold, row.income, row.cost = row.sold + e.q, row.income + net, row.cost + cost
        tot.sold, tot.income, tot.cut, tot.cost = tot.sold + e.q, tot.income + net, tot.cut + e.f, tot.cost + cost
    end,
    B = function(row, tot, e)
        row.bought, row.spent = row.bought + e.q, row.spent + e.v
        tot.bought, tot.spent = tot.bought + e.q, tot.spent + e.v
    end,
    D = function(row, tot, e)
        row.deposits, tot.deposits = row.deposits + e.v, tot.deposits + e.v
    end,
    R = function(row, tot, e)
        row.deposits, tot.back = row.deposits - e.v, tot.back + e.v
    end,
    X = function(row, tot, e)
        row.expired, tot.expired = row.expired + e.q, tot.expired + e.q
    end,
    C = function(row, tot, e)
        row.cancelled, tot.cancelled = row.cancelled + e.q, tot.cancelled + e.q
    end,
}

local function Zeros(t, ...)
    for i = 1, select("#", ...) do t[select(i, ...)] = 0 end
    return t
end

-- Since `from` (a time): the totals { income (sales less the cut), cut, cost (of what sold), spent (on buys),
-- deposits (paid), back (deposits returned), lost (deposits not returned), result, sold, bought, expired,
-- cancelled }, and a row per item { id, sold, income, cost, bought, spent, deposits, expired, cancelled, result,
-- avgBuy, avgSell }
function J.Summary(from)
    local tot = Zeros({}, "income", "cut", "cost", "spent", "deposits", "back", "sold", "bought", "expired", "cancelled")
    local rows, rowOf = {}, {}
    local lots = Lots()
    for _, e in ipairs(Entries()) do
        local cost = 0
        if e.id and (e.q or 0) > 0 then
            if e.k == "B" then lots.Bought(e) elseif e.k == "S" then cost = lots.Sold(e) end
        end
        if e.t >= from and TALLY[e.k] then
            local key = e.id or 0
            local row = rowOf[key]
            if not row then
                row = Zeros({ id = e.id }, "sold", "income", "cost", "bought", "spent", "deposits", "expired", "cancelled")
                rowOf[key] = row
                rows[#rows + 1] = row
            end
            TALLY[e.k](row, tot, e, cost)
        end
    end
    for _, row in ipairs(rows) do
        row.result = row.income - row.cost - math.max(0, row.deposits)
        row.avgBuy = row.bought > 0 and row.spent / row.bought or nil
        row.avgSell = row.sold > 0 and row.income / row.sold or nil
    end
    -- (a deposit paid in the game's own window was never seen paid: its return is no income)
    tot.lost = math.max(0, tot.deposits - tot.back)
    tot.result = tot.income - tot.cost - tot.lost
    return tot, rows
end
