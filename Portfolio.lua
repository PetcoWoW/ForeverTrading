-- Wolf: what your characters own (bags, bank, mail) and what it's worth at market prices.
-- Written for Wolf (Dec 2026, the standalone rewrite).
local ADDON, FT = ...

local L = FT.L
local P = {}
FT.Port = P

-- What's held, read once until your things or the sources change:
-- itemID -> { id, total, chars = { [name] = { bags, bank, mail, post } } }
local held = nil
local function Forget() held = nil end
FT.On("FT_INVENTORY_CHANGED", Forget)
FT.On("FT_SOURCES_CHANGED", Forget)

local function Gather()
    local items = {}
    local function Count(name, id, n, where)
        if type(id) ~= "number" or type(n) ~= "number" or n <= 0 then return end
        local item = items[id] or { id = id, total = 0, chars = {} }
        items[id] = item
        local char = item.chars[name] or { bags = 0, bank = 0, mail = 0, post = 0 }
        item.chars[name] = char
        item.total, char[where] = item.total + n, char[where] + n
    end
    -- each of this side's characters, as last read (what's soulbound was left out); its mail once it was read
    for guid, inv in pairs(FT.db.inv) do
        local char = FT.db.chars[guid]
        if char and type(inv) == "table" and FT.SameSide(char.side) then
            local name = char.name or "?"
            local places = { bags = inv.bags, bank = inv.bank, mail = inv.mailT and inv.mail }
            for _, where in ipairs({ "bags", "bank", "mail" }) do
                for id, n in pairs(places[where] or {}) do Count(name, id, n, where) end
            end
        end
    end
    -- sent to one of yours and not in its mailbox as read yet: still yours, on its way
    for _, sent in ipairs(FT.db.transit or {}) do
        if FT.SameSide(sent.side) then
            for id, n in pairs(sent.items or {}) do Count(sent.toName or "?", id, n, "post") end
        end
    end
    return items
end

function P.Holdings()
    held = held or Gather()
    return held
end

-- gold in a character's mailbox (its last reading) and on its way there from your other characters
function P.MailGold(guid)
    local inv = FT.db.inv[guid]
    local g = inv and inv.mailT and inv.mailGold or 0
    for _, x in ipairs(FT.db.transit or {}) do
        if x.to == guid then g = g + (x.gold or 0) end
    end
    return g
end

function P.EachHolding(fn)
    for itemID in pairs(P.Holdings()) do fn(itemID) end
end

function P.Count(itemID)
    local h = P.Holdings()[itemID]
    return h and h.total or 0
end

-- (91.1, Jay: "it's showing things that they don't actually have in their bags as if they had it") what this
-- character can use now: its bags and bank (the game's count) and its own mailbox (its last reading). What your
-- other characters hold, or what's on its way to them, is theirs: said apart (P.Away), never counted as yours here.
function P.Here(itemID)
    if not itemID then return 0 end
    local n = FT.ItemCount(itemID, true) or 0
    local inv = FT.charKey and FT.db.inv and FT.db.inv[FT.charKey]
    if inv and inv.mailT and inv.mail then n = n + (inv.mail[itemID] or 0) end
    return n
end
-- what your other characters hold of it (bags, bank, mail, on its way to them)
function P.Away(itemID)
    if not itemID then return 0 end
    local total = P.Count(itemID)
    local inv = FT.charKey and FT.db.inv and FT.db.inv[FT.charKey]
    local mine = 0
    if inv then
        mine = (inv.bags and inv.bags[itemID] or 0) + (inv.bank and inv.bank[itemID] or 0)
            + ((inv.mailT and inv.mail and inv.mail[itemID]) or 0)
    end
    return math.max(0, total - mine)
end
function P.AwayText(itemID)
    local n = P.Away(itemID)
    return n > 0 and FT.C("dim", " " .. string.format(L["(%s on your other characters)"], FT.Num(n))) or ""
end

-- gold of this side's characters
function P.Gold()
    local total, seen = 0, {}
    if FT.charKey then
        total = GetMoney()
        seen[FT.charKey] = true
    end
    for guid, c in pairs(FT.db.chars) do
        if not seen[guid] and FT.SameSide(c.side) and type(c.money) == "number" then
            total = total + c.money
            seen[guid] = true
        end
    end
    -- in mailboxes and on the way between your characters (a bank alt's gold before it opens the mailbox)
    for guid, c in pairs(FT.db.chars) do
        if FT.SameSide(c.side) then total = total + P.MailGold(guid) end
    end
    return total
end

-- (Update 82, the audit; Update 131, Jay's audit: "what are we doing here?") the one call on something you hold,
-- wherever it shows (Today, Holdings, the Sell view). Three systems used to tag a row on their own (the brain's holder
-- call, the old rulebook's sell, the Wolf's-buy exit with its "sell from" price); now one, in this order: a vendor pays
-- more; falling for a reason (the engine); a pile too big to sell at once; a buy the engine backs; else nothing.
-- -> signal, strength, reason, label
function P.HeldCall(id, s, total)
    -- (Update 84) the auction house is the wrong place for it (gray, a vendor's goods, quest, conjured): no call
    if FT.Tradeable and not FT.Tradeable(id) then return nil, 0, nil, nil end
    local price = s and s.price
    local vendor = FT.SellPriceKnown and FT.SellPriceKnown(id) or 0
    if price and vendor > 0 and vendor >= price * (1 - FT.Cut()) then
        return "VENDOR", 2, L["A vendor pays more than the auction house after its cut"], nil
    end
    local c = FT.Engine and FT.Engine.Call(id)
    if c and (c.trap or (c.tag or ""):find("^group_")) then return "WATCH", 2, c.plain, L["FALLING"] end
    total = total or P.Count(id)
    local pile = price and FT.SellDown and FT.SellDown.Pile(id, total, price)
    if pile then
        return "SELL", 1, string.format(L["Sell a few a day for about %d days: all at once would drop the price"], math.min(30, math.ceil(pile.days))), L["SELL DOWN"]
    end
    if c and c.verdict == "BUY" then return "BUY", 1, c.plain, L["ADD MORE"] end
    return "OWN", 0, c and c.market and c.plain or nil, nil
end

-- What's held that has a price, the most valuable first: { id, qty, price, value, ch7, stats, signal, strength,
-- reason, label, chars }; then what it's all worth, and what it was worth a week ago (by each one's week change)
function P.Rows()
    local rows, worth, weekAgo = {}, 0, 0
    for id, item in pairs(P.Holdings()) do
        local stats = FT.An.Stats(id)
        local price = stats.price
        if price then
            local row = { id = id, qty = item.total, price = price, value = price * item.total, ch7 = stats.ch7, stats = stats,
                chars = item.chars }
            row.signal, row.strength, row.reason, row.label = P.HeldCall(id, stats, item.total)
            rows[#rows + 1] = row
            worth = worth + row.value
            weekAgo = weekAgo + (row.ch7 and row.value / (1 + row.ch7) or row.value)
        end
    end
    table.sort(rows, function(a, b) return a.value > b.value end)
    return rows, worth, weekAgo
end

-- (Update 74, the rulebook 14) an item's share of what you're worth (items + listings + gold); nil under 100g in all
-- (a new character's few items aren't "a concentrated bet"). Worked out once per price update.
local shareFor, shareTotal, shareBy
function P.Share(id)
    local rows = FT.Market and FT.Market.Rows and FT.Market.Rows()
    if shareFor ~= rows or not shareBy then
        shareFor, shareBy = rows, {}
        local items
        items, shareTotal = P.Rows()
        shareTotal = (shareTotal or 0) + (GetMoney and GetMoney() or 0)
        for _, x in ipairs(items) do shareBy[x.id] = x.value end
    end
    if not (shareTotal and shareTotal >= 1000000 and shareBy[id]) then return nil end
    return shareBy[id] / shareTotal
end
FT.On("FT_INVENTORY_CHANGED", function() shareBy = nil end)

---------------------------------------------------------------------------
-- What you own, at every price update (v0.42): a snapshot each time new prices come in (Blizzard's with a reload,
-- your scans, a guild member's scan). { t = the prices' time, v = items + listings + gold, at = when it was taken,
-- move = what those prices did }, the last 48 per side. Today shows what the last one did to your worth.
---------------------------------------------------------------------------
local SNAPS = 48

local function PricesTime()
    local scanT = FT.ScanTime and FT.ScanTime() or nil
    local apiT = FT.Feed and FT.Feed.On() and FT.Feed.Time() or nil
    local t = math.max(scanT or 0, apiT or 0)
    return t > 0 and t or nil
end

-- (Update 132, Midas's lesson: your money says what it's really worth) an item a vendor sells - any amount, to
-- anyone - is worth what a vendor pays you for it: its auction house listings are asks that rarely sell (a stack of
-- throwing knives "worth" 2g each made a fortune that wasn't). Only your own sales can prove more: the best you sold
-- one for in your journal, never over today's price
local proven, provenOK = {}, false
FT.On("FT_JOURNAL_CHANGED", function() provenOK = false end)
local function Proven(id)
    if not provenOK then
        provenOK = true
        wipe(proven)
        local evs = FT.Journal and FT.Journal.Events and FT.Journal.Events() or {}
        local from = time() - 30 * 86400
        for _, e in ipairs(evs) do
            if e.k == "S" and e.id and e.t >= from and (e.q or 0) > 0 then
                local unit = e.v / e.q
                if unit > (proven[e.id] or 0) then proven[e.id] = unit end
            end
        end
    end
    return proven[id]
end
function P.UnitValue(id, s)
    s = s or FT.An.Stats(id)
    local price = s and s.price
    if not price then return nil end
    if FT.VendorItem and FT.VendorItem(id) then
        local v = FT.VendorSell and FT.VendorSell(id) or 0
        local p = Proven(id)
        if p and p > v then return math.min(p, price) end
        return v
    end
    return price
end
-- what share of a listing is likely to sell: its sell-through, as the robot reads it (a busy material keeps most of
-- its value, a slow listing much less); unknown: 60%
local function SellOdds(id)
    local r = FT.Feed and FT.Feed.Read and FT.Feed.Read(id)
    if r and r.thru then return math.max(0.3, math.min(1, r.thru + 0.2)) end
    return 0.6
end
P.SellOdds = SellOdds

-- your listings on the auction house (not sold yet): posting moves an item there, it stays yours. (Update 132) each
-- counted at what it's worth (above) times the odds it sells
function P.ListedWorth()
    local total = 0
    if not (FT.Owned and FT.Owned.List) then return 0 end
    for _, b in ipairs((FT.Owned.List())) do
        if b.itemID and not b.sold then
            local v = P.UnitValue(b.itemID)
            if v then total = total + v * (b.qty or 1) * SellOdds(b.itemID) end
        end
    end
    return total
end

-- items (bags, bank, mail, on the way), listings and gold: what Today's "Everything you own" says
function P.Worth()
    local total = 0
    for id, h in pairs(P.Holdings()) do
        local v = P.UnitValue(id)
        if v then total = total + v * h.total end
    end
    return total + P.ListedWorth() + P.Gold()
end

function P.Snaps()
    if not FT.db then return {} end
    FT.db.worthLog = FT.db.worthLog or {}
    local key = FT.sideKey or "?"
    FT.db.worthLog[key] = FT.db.worthLog[key] or {}
    return FT.db.worthLog[key]
end

-- What you did today, at the prices of the moment: loot, gold, buys, crafts, sales (a price update is not in it).
-- { day, v } per side; a new day starts again from 0.
function P.Played()
    if not (FT.db and FT.sideKey) then return 0 end
    FT.db.worthPlay = FT.db.worthPlay or {}
    local x = FT.db.worthPlay[FT.sideKey]
    if not x or x.day ~= FT.Day() then return 0 end
    return x.v or 0
end

local function AddPlayed(d)
    FT.db.worthPlay = FT.db.worthPlay or {}
    local x = FT.db.worthPlay[FT.sideKey]
    if not x or x.day ~= FT.Day() then
        x = { day = FT.Day(), v = 0 }
        FT.db.worthPlay[FT.sideKey] = x
    end
    x.v = x.v + d
end

-- which readings the worth is made of: a character, bank or mailbox read for the first time adds what was already
-- there, which is not something you picked up
local function Readings()
    local k = 0
    for guid, inv in pairs(FT.db.inv or {}) do
        local c = FT.db.chars[guid]
        if c and FT.SameSide(c.side) and type(inv) == "table" then
            k = k + 1 + (inv.bankT and 1000 or 0) + (inv.mailT and 1000000 or 0)
        end
    end
    return k
end

-- What you hold, counted (items with listings, and gold): what changed since the last count, at the prices of now,
-- is what you picked up or spent. Kept in memory only: the first count after a login is the starting point.
local basket
local function Count()
    local items = {}
    for id, h in pairs(P.Holdings()) do items[id] = h.total end
    if FT.Owned and FT.Owned.List then
        for _, b in ipairs((FT.Owned.List())) do
            if b.itemID and not b.sold then items[b.itemID] = (items[b.itemID] or 0) + (b.qty or 1) end
        end
    end
    return { items = items, gold = P.Gold(), k = Readings() }
end

local function TrackPlay()
    local now = Count()
    local before = basket
    basket = now
    if not before or before.k ~= now.k then return end
    local d = now.gold - before.gold
    for id, n in pairs(now.items) do
        local was = before.items[id] or 0
        if n ~= was then
            local s = FT.An.Stats(id)
            if s and s.price then d = d + (n - was) * s.price end
        end
    end
    for id, was in pairs(before.items) do
        if not now.items[id] then
            local s = FT.An.Stats(id)
            if s and s.price then d = d - was * s.price end
        end
    end
    d = math.floor(d)
    if d ~= 0 then AddPlayed(d) end
end
P.TrackPlay = TrackPlay

-- A snapshot is taken when new prices come in; its `move` is what those prices did (the worth just before them
-- is kept up to date as your bags and gold change, so what you picked up meanwhile is not counted as a move).
function P.Snapshot()
    if not (FT.db and FT.sideKey) then return end
    TrackPlay()
    local t = PricesTime()
    if not t then return end
    local list = P.Snaps()
    local last = list[#list]
    local v = math.floor(P.Worth())
    if v <= 0 then return end
    local k = basket and basket.k
    if last and last.t == t then
        -- the same prices: your things changed (counted above), not the prices
        last.v, last.at, last.k = v, time(), k
    elseif last and last.t > t then
        return -- older prices than the last snapshot's (a reload before the newest arrived): nothing to say
    else
        list[#list + 1] = { t = t, v = v, at = time(), k = k, move = (last and last.k == k) and (v - last.v) or nil }
        while #list > SNAPS do table.remove(list, 1) end
    end
    -- (Update 74) a day's last worth, 60 days: Today's week and its line of your gold over time
    do
        FT.db.worthDaily = FT.db.worthDaily or {}
        -- (Update 75) no seeding from older snapshots: they were often counted another way (other characters, other
        -- items), which drew a false fall on Today. 74's seeded days are dropped once; the days start from here.
        if not FT.db.worthDaily75 then FT.db.worthDaily, FT.db.worthDaily75 = {}, true end
        local d = FT.db.worthDaily[FT.sideKey]
        if not d then
            d = {}
            FT.db.worthDaily[FT.sideKey] = d
        end
        d[FT.Day()] = v
        for day in pairs(d) do if day < FT.Day() - 60 then d[day] = nil end end
    end
    FT.Fire("FT_WORTH_CHANGED")
end

-- the last update's move, the move since about a day ago (nil when there's nothing to compare) and the newest snapshot
function P.WorthMoves()
    local list = P.Snaps()
    local n = #list
    if n == 0 then return nil end
    local now = list[n]
    local lastMove = now.move
    if lastMove == nil and n >= 2 and not now.k then lastMove = now.v - list[n - 1].v end -- a v0.42 snapshot
    local dayAgo
    for i = n - 1, 1, -1 do
        dayAgo = list[i]
        if now.t - list[i].t >= 20 * 3600 then break end
    end
    return lastMove, dayAgo and (now.v - dayAgo.v) or nil, now
end

-- (Update 74) your worth a week ago (the closest day 7+ days back; else the oldest of 2+ days back): the change,
-- and over how many days (nil: too new)
function P.WeekMove()
    local d = FT.db and FT.db.worthDaily and FT.db.worthDaily[FT.sideKey]
    if not d then return nil end
    local today = FT.Day()
    local now = d[today]
    if not now then return nil end
    local best
    for day in pairs(d) do
        if day <= today - 7 and (not best or day > best) then best = day end
    end
    if not best then
        for day in pairs(d) do if day <= today - 2 and (not best or day < best) then best = day end end
    end
    if not best then return nil end
    return now - d[best], today - best
end

FT.On("FT_MARKET_READY", function() FT.Debounce("worthSnap", 3, P.Snapshot) end)
FT.On("FT_SCAN_DONE", function() FT.Debounce("worthSnap", 3, P.Snapshot) end)
-- your things change (loot, mail, a buy, a craft, a listing, gold): the worth follows, and Today and You with it
local function Track() FT.Debounce("worthSnap", 2, P.Snapshot) end
FT.On("FT_INVENTORY_CHANGED", Track)
FT.On("FT_OWNED_CHANGED", Track)
FT.On("PLAYER_MONEY", Track)

-- What today's holdings were worth on each of the last `days` days (14): { { t, value } }, oldest first. Each item
-- at its close that day (or the last before); before its first known day, at its first price (no false jump).
function P.History(days)
    days = days or 14
    local today = FT.Day()
    local first = today - days + 1
    local worth = {}
    for id, item in pairs(P.Holdings()) do
        local closes = FT.Hist.Daily(id, days + 3)
        local at, price = 1, closes[1] and closes[1].c
        for day = first, closes[1] and today or first - 1 do
            -- (the newest close on or before the day)
            while closes[at] and closes[at].day <= day do
                price, at = closes[at].c, at + 1
            end
            if price then worth[day] = (worth[day] or 0) + price * item.total end
        end
    end
    local out = {}
    for day = first, today do
        if worth[day] then out[#out + 1] = { t = FT.DayStart(day), value = worth[day] } end
    end
    return out
end

-- The group a holding goes in, for the Portfolio list: "gear" (armor and weapons that bind when equipped: can be
-- sold), "mat" (trade goods, reagents, gems, anything a recipe uses), "crafted" (what professions make, potions and
-- other consumables) or "other"
local groupOf = {}
function P.Group(id)
    local g = groupOf[id]
    if g then return g end
    local _, _, _, equipLoc, _, classID = FT.GetItemInfoInstant(id)
    local bind = select(14, FT.GetItemInfo(id))
    if (classID == 2 or classID == 4) and equipLoc and equipLoc ~= "" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE" then
        g = (bind == 2 or bind == nil) and "gear" or "other"
        if bind == nil then return g end -- not loaded yet: asked again next time
    elseif classID == 7 or classID == 5 or classID == 3 or (FT.Craft and FT.Craft.UsedIn and FT.Craft.UsedIn(id)) then
        g = "mat"
    elseif classID == 0 or (FT.Craft and FT.Craft.ByOutput and FT.Craft.ByOutput(id)) then
        g = "crafted"
    else
        g = "other"
    end
    if classID then groupOf[id] = g end
    return g
end

-- Every character of this side (your bank alt too): gold, what its bags, bank and mail are worth, and when each
-- was last seen - a character counts only from its own logins, so an old "last seen" means old numbers.
-- { guid, name, classFile, current, gold, worth, seenT, bankT, mailT, moneyT }, the richest first
function P.Characters()
    local worth = {}
    for _, h in ipairs((P.Rows())) do
        for name, c in pairs(h.chars or {}) do
            worth[name] = (worth[name] or 0) + h.price * (c.bags + c.bank + c.mail + (c.post or 0))
        end
    end
    local out = {}
    for guid, c in pairs(FT.db.chars) do
        if FT.SameSide(c.side) then
            local inv = FT.db.inv[guid] or {}
            local current = guid == FT.charKey
            local gold = (current and GetMoney() or (type(c.money) == "number" and c.money or 0)) + P.MailGold(guid)
            out[#out + 1] = {
                guid = guid, name = c.name or "?", classFile = c.classFile, current = current,
                gold = gold, worth = worth[c.name or "?"] or 0, seenT = current and time() or c.seenT,
                bankT = inv.bankT, mailT = inv.mailT, moneyT = c.moneyT,
            }
        end
    end
    for _, x in ipairs(out) do x.total = x.gold + x.worth end
    table.sort(out, function(a, b) return a.total > b.total end)
    return out
end

-- when each character was here last: at login and at logout
local function Seen()
    local me = FT.charKey and FT.db.chars[FT.charKey]
    if me then me.seenT = time() end
end
FT.On("FT_LOGIN", Seen)
FT.On("PLAYER_LOGOUT", Seen)

---------------------------------------------------------------------------
-- Sessions: a farming run (mining, herbs, a dungeon...) - everything you loot, what it's worth now, gold an hour.
-- Counted from the game's own loot lines (yours only: "You receive loot", items pushed into your bags, gold you
-- loot), so mail, auction buys, trades and crafts never get in. Survives a /reload or a relog. AFK pauses it.
---------------------------------------------------------------------------
local Ses = {}
FT.Session = Ses

-- 3725 -> "1 h 2 min"
function FT.Duration(secs)
    secs = math.floor(secs or 0)
    local h, m = math.floor(secs / 3600), math.floor((secs % 3600) / 60)
    if h > 0 then return string.format(L["%d h %d min"], h, m) end
    return string.format(L["%d min"], m)
end
local MAX_SAVED = 50
local RATE_AFTER = 600 -- gold an hour shows from this many seconds into a session

-- the game's loot lines as patterns, from its own strings (any language): %s the item, %d how many
local function Pattern(fmt)
    if type(fmt) ~= "string" then return nil end
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
    return "^" .. p .. "$"
end
local lootPatterns
local function LootPatterns()
    if lootPatterns then return lootPatterns end
    lootPatterns = {}
    -- the "x5" ones first: the plain ones would match them too
    for _, key in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }) do
        local p = Pattern(_G[key])
        if p then lootPatterns[#lootPatterns + 1] = p end
    end
    if #lootPatterns == 0 then
        lootPatterns = { "^You receive loot: (.+)x(%d+)%.$", "^You receive item: (.+)x(%d+)%.$", "^You receive loot: (.+)%.$", "^You receive item: (.+)%.$" }
    end
    return lootPatterns
end

-- (Update 112) "You create: [Thorium Bar]x5." -> itemID, 5: what you craft and smelt (Holdings: "Made")
local createPatterns
function Ses.ParseCreate(msg)
    if type(msg) ~= "string" then return nil end
    if not createPatterns then
        createPatterns = {}
        for _, key in ipairs({ "LOOT_ITEM_CREATED_SELF_MULTIPLE", "LOOT_ITEM_CREATED_SELF" }) do
            local p = Pattern(_G[key])
            if p then createPatterns[#createPatterns + 1] = p end
        end
        if #createPatterns == 0 then createPatterns = { "^You create: (.+)x(%d+)%.$", "^You create: (.+)%.$" } end
    end
    for _, p in ipairs(createPatterns) do
        local link, n = msg:match(p)
        if link then
            local id = FT.ItemIDFromLink(link) or tonumber(link:match("item:(%d+)"))
            if id then return id, tonumber(n) or 1 end
        end
    end
    return nil
end

-- "You receive loot: [Thorium Ore]x3." -> itemID, 3
function Ses.ParseLoot(msg)
    if type(msg) ~= "string" then return nil end
    for _, p in ipairs(LootPatterns()) do
        local link, n = msg:match(p)
        if link then
            local id = FT.ItemIDFromLink(link) or tonumber(link:match("item:(%d+)"))
            if id then return id, tonumber(n) or 1 end
        end
    end
    return nil
end

-- "You loot 1 Gold, 20 Silver, 5 Copper" (and your share of a group's) -> copper
local moneyPatterns
function Ses.ParseMoney(msg)
    if type(msg) ~= "string" then return 0 end
    if not moneyPatterns then
        moneyPatterns = {}
        for key, mult in pairs({ GOLD_AMOUNT = 10000, SILVER_AMOUNT = 100, COPPER_AMOUNT = 1 }) do
            local f = _G[key] or (key == "GOLD_AMOUNT" and "%d Gold") or (key == "SILVER_AMOUNT" and "%d Silver") or "%d Copper"
            moneyPatterns[#moneyPatterns + 1] = { f:gsub("%%d", "(%%d+)"), mult }
        end
    end
    local total = 0
    for _, p in ipairs(moneyPatterns) do
        local n = msg:match(p[1])
        if n then total = total + tonumber(n) * p[2] end
    end
    return total
end

-- what one is worth now: its market price - the same number as its tooltip and the Portfolio (FT.Price, the newest
-- of your scans, the Blizzard API and Auctionator) - else what a vendor pays when the auction house has none;
-- nil: no price anywhere yet (shown as such, never counted as 0 without saying so)
-- (v0.62) What an item really goes for, not what it's listed at. The prices are listings: on a thin market a
-- listing can sit at 30g for weeks while what sells goes for 12g. So: what it sold for (the price robot comparing
-- the auction house hour by hour, your own scans, your guild's) when sales were seen - never more than it's listed
-- at; with no sale seen on a thin market (under one a day) of patterns and gear, or only a couple listed, a
-- careful share of the listing - said so; never under what a vendor pays. info: { listed, sold, unproven }
local UNPROVEN = 0.6
local worthCache, worthFor = {}, nil
local WorthNow
function FT.Worth(itemID)
    -- (kept until new prices: drops, dungeons and sessions ask for the same items again and again)
    local rows = FT.Market.Rows()
    if worthFor ~= rows then worthCache, worthFor = {}, rows end
    local c = worthCache[itemID]
    if c then return c[1], c[2], c[3] end
    local v, via, info = WorthNow(itemID)
    worthCache[itemID] = { v, via, info }
    return v, via, info
end
FT.On("FT_PRICES_CHANGED", function() worthFor = nil end)

-- (v0.63) a gray (poor quality) item: vendor trash, whatever it's listed at. (Update 69) Known from Wolf's own item
-- data first (the game's cache doesn't know an item you haven't seen), then a gray the game told us about before,
-- then the game - asked to load what it doesn't know yet, so the next look knows
-- (Update 71) never asks the server: an item the game hasn't loaded is judged by the rest of the ladder
local RawQ = (C_Item and C_Item.GetItemQualityByID) or function(id) return select(3, GetItemInfo(id)) end
local function GetQ(id)
    if not FT.Cached(id) then return nil end
    return RawQ(id)
end
function FT.IsGray(itemID)
    if not itemID then return false end
    if FT.SRC_GRAY and FT.SRC_GRAY[itemID] then return true end
    local learned = FT.db and FT.db.gray
    if learned and learned[itemID] then return true end
    local r = FT.Market.Row(itemID)
    local q = r and r.q
    if q == nil then
        local ok, x = pcall(GetQ, itemID)
        q = ok and x or nil
        if r and type(q) == "number" and FT.Market.NoteQuality then FT.Market.NoteQuality(itemID, q) end
    end
    if q == 0 and FT.db then
        FT.db.gray = FT.db.gray or {}
        FT.db.gray[itemID] = true
    end
    return q == 0
end

-- (Update 69) One trust ladder for what an item is worth, everywhere (Drops, Spots, Dungeons, Craft it, Today, the
-- session): 1. what it really sold for; 2. what it's listed at - only when that market is real (sales seen, a few
-- sellers or a few listed, or close to its usual price); 3. what a vendor pays. Grays: always the vendor. Never above
-- three times its month's usual price, so one odd listing can't make an item worth 100g.
local TOO_HIGH, NEAR_USUAL = 3, 1.5
function WorthNow(itemID)
    local vendor = FT.VendorSell(itemID)
    local hasV = vendor and vendor > 0
    if FT.IsGray(itemID) then
        return hasV and vendor or nil, hasV and "vendor" or nil, nil
    end
    local listed, _, _, qty = FT.Price(itemID)
    if not listed or listed <= 0 then
        if hasV then return vendor, "vendor", nil end
        return nil, nil, nil
    end
    local usual, days = FT.Hist.Typical(itemID, 30)
    local capped
    if usual and listed > usual * TOO_HIGH then listed, capped = usual, true end
    local rate = FT.Sales.Rate(itemID)
    local sold = rate and (rate.sold or 0) >= 2 and rate.avgPrice or nil
    if sold and usual and sold > usual * TOO_HIGH then sold = usual end
    local v, info
    if sold then
        v, info = math.min(listed, sold), { listed = listed, sold = sold }
    else
        local l = FT.Hist.Latest(itemID)
        local sellers = l and l.sl
        local real = (rate and (rate.sold or 0) >= 1) or (sellers and sellers >= 2) or (qty or 0) >= 3
            or (usual and (days or 0) >= 5 and listed <= usual * NEAR_USUAL)
        local r = FT.Market.Row(itemID)
        local cls = r and r.cls
        local thin = not rate or (rate.perDay or 0) < 1
        -- (Update 69) gear, patterns and anything green or better sell one at a time, and anyone can list one at any
        -- price: a sale is the evidence, a listing never is. One sale seen: that. None: what it surely brings -
        -- what it disenchants into (its dust and essences at what they go for), else what a vendor pays.
        local q = r and r.q
        if q == nil then
            local ok, x = pcall(GetQ, itemID)
            q = ok and x or nil
        end
        local oneOff = cls == 9 or cls == 2 or cls == 4 or (type(q) == "number" and q >= 2)
        local once = oneOff and rate and (rate.sold or 0) >= 1 and rate.avgPrice or nil
        -- (none this week: the month's, from the price robot)
        if oneOff and not once and FT.Feed and FT.Feed.Month then once = FT.Feed.Month(itemID) end
        if once and usual and once > usual * TOO_HIGH then once = usual end
        if once then
            v, info = math.min(listed, once), { listed = listed, sold = once }
        elseif oneOff then
            local de = FT.Enchant and FT.Enchant.Value and FT.Enchant.Value(itemID)
            if de and de > 0 and (not hasV or de > vendor) then
                -- (its materials' price after the AH's cut: said as a price before the cut, like every "ah" worth)
                return de / math.max(1 - FT.Cut(), 0.5), "ah", { listed = listed, unproven = true, de = true }
            end
            if hasV then return vendor, "vendor", { listed = listed, unproven = true } end
            return nil, nil, { listed = listed, unproven = true }
        elseif not real then
            -- a trade good or consumable with a lone listing and no sale: the vendor's price is the honest one
            if hasV then return vendor, "vendor", { listed = listed, unproven = true } end
            v, info = listed * UNPROVEN, { listed = listed, unproven = true }
        elseif thin and (qty or 0) <= 2 then
            v, info = listed * UNPROVEN, { listed = listed, unproven = true }
        else
            v = listed
        end
    end
    if capped then info = info or {}; info.capped = usual end
    if hasV and vendor > v then return vendor, "vendor", info end
    return v, "ah", info
end

-- listed vs what it sells for, in words when they part ("listed 30g · sells ~12g"; "listed 30g, no sale seen yet")
function FT.WorthNote(itemID)
    local v, _, info = FT.Worth(itemID)
    if not (info and info.listed) then return nil end
    if info.de then return string.format(FT.L["listed %s, no sale seen: valued at what it disenchants into"], FT.Money(info.listed, "short")) end
    if info.unproven then return string.format(FT.L["listed %s, no sale seen yet"], FT.Money(info.listed, "short")) end
    if info.sold and info.sold < info.listed * 0.8 then
        return string.format(FT.L["listed %s · sells %s"], FT.Money(info.listed, "short"), FT.Money(math.floor(v), "short"))
    end
    return nil
end

-- (v0.62) What you paid for an item: what you typed on its page, else your auction house buys (the auction house's
-- mail, the 90 days the journal keeps). (Update 83, a CurseForge request) the average over everything you hold: what
-- you bought counts at what you paid, what you farmed, looted or had before the records counts as free - so a stack
-- topped up from farming brings the average down, and mail between your characters changes nothing (they're one
-- pile). { unit, qty (bought), held, free (held past what was bought), manual }
-- (89.7, Jay: "the paid in Holdings doesn't seem accurate") first in, first out: your buys are lots in the order you
-- made them, and each sale takes from the oldest lot first - so what you still hold is priced at the buys it came
-- from, not at the average of everything you ever bought (100 bought at 1g and sold, then 50 at 3g: you paid 3g for
-- the 50, not 1g 67s). What you hold past the lots left (farmed, looted, from before the records) counts free; when
-- you hold fewer than the lots left (crafted with, sold to a vendor, used), the newest lots are the ones you hold.
-- (Update 98, Jay: "it says I paid for Death Lotus... I don't think I ever bought it") buys you say weren't buys:
-- FT.db.notBought[itemID] = time - the buys of it up to then are left out
local paidIdx, paidN, paidEv, paidV, paidVNow = nil, nil, nil, nil, 0
local function Lots()
    local ev = FT.Journal and FT.Journal.Events() or {}
    if paidN == #ev and paidEv == ev and paidV == paidVNow and paidIdx then return paidIdx end
    paidIdx, paidN, paidEv, paidV = {}, #ev, ev, paidVNow
    local notBought = FT.db and FT.db.notBought or {}
    for _, e in ipairs(ev) do
        local id, q = e.id, e.q or 0
        if id and q > 0 and (e.k == "S" or (e.k == "B" and not (notBought[id] and e.t <= notBought[id]))) then
            local x = paidIdx[id]
            if not x then x = { lots = {} } paidIdx[id] = x end
            if e.k == "B" then
                x.lots[#x.lots + 1] = { q = q, unit = (e.v or 0) / q, t = e.t }
            else
                -- a sale: from the oldest lot first
                local left = q
                while left > 0 and x.lots[1] do
                    local lot = x.lots[1]
                    if lot.q <= left then
                        left = left - lot.q
                        table.remove(x.lots, 1)
                    else
                        lot.q = lot.q - left
                        left = 0
                    end
                end
            end
        end
    end
    return paidIdx
end

-- the buys of an item you say weren't (a letter misread, someone else's): left out from now on
function FT.ForgetBuys(itemID)
    FT.db.notBought = FT.db.notBought or {}
    FT.db.notBought[itemID] = time()
    paidVNow = paidVNow + 1
    FT.Fire("FT_PAID_CHANGED", itemID)
end
-- the buys behind what you paid, newest first: { { t, q, unit } } (the ones you still hold)
local function Receipts(lots, held)
    local out, need = {}, held
    for i = #lots, 1, -1 do
        if need <= 0 then break end
        local lot = lots[i]
        local take = math.min(lot.q, need)
        out[#out + 1] = { t = lot.t, q = take, unit = lot.unit }
        need = need - take
    end
    return out
end

function FT.Paid(itemID)
    local m = FT.db and FT.db.paid and FT.db.paid[itemID]
    if m and m.unit then return { unit = m.unit, qty = m.qty, manual = true } end
    local x = Lots()[itemID]
    if not (x and x.lots[1]) then return nil end
    local p = FT.PaidOf(itemID, x)
    if p then
        local total = 0
        for _, lot in ipairs(x.lots) do total = total + lot.q end
        p.buys = Receipts(x.lots, (p.held and p.held > 0) and math.min(p.held, total) or total)
    end
    return p
end
-- (Update 98) what you paid each, for the pages that compare a price with it - nil when most of what you hold was
-- farmed (one bought among a hundred farmed isn't what the stack cost)
function FT.PaidEach(itemID)
    local p = FT.Paid(itemID)
    if not (p and p.unit and p.unit > 0) then return nil end
    if not p.manual and (p.free or 0) > (p.qty or 0) then return nil end
    return p.unit
end
function FT.PaidOf(itemID, x)
    -- what you hold: bags, bank, mail - and what's up on the auction house (posted isn't sold)
    local held = P.Count(itemID) or 0
    local up = FT.Owned and FT.Owned.Mine and FT.Owned.Mine(itemID)
    if up and up.qty then held = held + up.qty end
    local q, v = 0, 0
    for _, lot in ipairs(x.lots) do q, v = q + lot.q, v + lot.q * lot.unit end
    if held > q then
        -- more than the buys left: the rest counts free (unit: the average over all you hold; bought: what you paid
        -- each for the ones you bought)
        return { unit = v / held, bought = v / q, qty = q, held = held, free = held - q, first = x.lots[1].t }
    end
    if held > 0 and held < q then
        -- fewer than the buys left: the newest ones are what you hold
        local need, cost, first = held, 0, nil
        for i = #x.lots, 1, -1 do
            local lot = x.lots[i]
            local take = math.min(lot.q, need)
            cost, need, first = cost + take * lot.unit, need - take, lot.t
            if need <= 0 then break end
        end
        return { unit = cost / held, bought = cost / held, qty = held, held = held, free = 0, first = first }
    end
    return { unit = v / q, bought = v / q, qty = q, held = held, free = 0, first = x.lots[1].t }
end
-- (Update 85.5, Jay) a position in a line: "You have 40 · paid 12s · now +25% · 6 days" (nil: you hold none)
function FT.PositionText(itemID)
    local held = P.Count(itemID) or 0
    if held <= 0 then return nil end
    local bits = { string.format(FT.L["You have %s"], FT.Num(held)) }
    local p = FT.Paid(itemID)
    local now = FT.Price(itemID)
    if p and not p.manual and (p.free or 0) > (p.qty or 0) then
        -- (Update 98) mostly farmed: not a price paid averaged over what cost nothing
        bits[#bits + 1] = string.format(FT.L["%s farmed, %s bought"], FT.Num(p.free), FT.Num(p.qty or 0))
    elseif p and p.unit and p.unit > 0 then
        bits[#bits + 1] = string.format(FT.L["paid %s"], FT.Money(math.floor(p.unit), "short"))
        if now then
            local ch = (now - p.unit) / p.unit
            bits[#bits + 1] = FT.C(ch >= 0 and "up" or "down", string.format(FT.L["now %s"], FT.Pct(ch)))
        end
        if p.first then
            local days = math.floor((time() - p.first) / 86400)
            if days >= 1 then bits[#bits + 1] = string.format(days == 1 and FT.L["%d day"] or FT.L["%d days"], days) end
        end
    end
    return table.concat(bits, FT.C("dim", "  ·  "))
end

function FT.SetPaid(itemID, unit)
    FT.db.paid = FT.db.paid or {}
    FT.db.paid[itemID] = unit and unit > 0 and { unit = unit, t = time() } or nil
    FT.Fire("FT_PAID_CHANGED", itemID)
end
-- "you paid ~1g 05s for 80 · now +12%"
function FT.PaidText(itemID)
    local p = FT.Paid(itemID)
    if not p then return nil end
    local now = FT.Price(itemID)
    local txt
    local mostlyFarmed = not p.manual and (p.free or 0) > (p.qty or 0)
    if mostlyFarmed then
        -- (Update 98, Jay: Death Lotus, 1 bought of ~100) mostly farmed: how many of each, and no change "since you
        -- paid" averaged over what cost nothing
        txt = string.format(FT.L["%s farmed or from before (free), %s bought at %s each"], FT.Num(p.free), FT.Num(p.qty or 0),
            FT.Money(math.floor(p.bought or p.unit), "short"))
    elseif p.free and p.free > 0 then
        -- (89.7) what you paid each for the ones you bought, and the farmed ones apart
        -- (Update 98) mostly farmed: said so first
        txt = string.format(FT.L["you paid %s each for %s; %s farmed or from before (free)"], FT.Money(math.floor(p.bought or p.unit), "short"),
            FT.Num(p.qty or 0), FT.Num(p.free)) .. " · " .. string.format(FT.L["average over all %s"], FT.Money(math.floor(p.unit), "short"))
    elseif p.manual then
        txt = string.format(FT.L["you paid %s (yours)"], FT.Money(math.floor(p.unit), "short"))
    else
        txt = p.qty and string.format(FT.L["you paid %s for %s"], FT.Money(math.floor(p.unit), "short"), FT.Num(p.qty))
            or string.format(FT.L["you paid %s"], FT.Money(math.floor(p.unit), "short"))
    end
    if now and p.unit > 0 and not mostlyFarmed then
        local ch = (now - p.unit) / p.unit
        txt = txt .. " · " .. FT.C(ch >= 0 and "up" or "down", string.format(FT.L["now %s"], FT.Pct(ch)))
    end
    -- (Update 98, Jay: "where is it pulling the data from for what they paid?") the buys behind it, from the
    -- auction house's "won" letters
    if p.buys and p.buys[1] then
        local lines = {}
        for i = 1, math.min(3, #p.buys) do
            local b = p.buys[i]
            lines[#lines + 1] = string.format(FT.L["Bought %s on %s at %s each"], FT.Num(b.q), date("%m/%d", b.t), FT.Money(math.floor(b.unit), "short"))
        end
        if #p.buys > 3 then lines[#lines + 1] = string.format(FT.L["and %d more buys"], #p.buys - 3) end
        txt = txt .. "\n" .. FT.C("dim", table.concat(lines, "\n") .. "\n" .. FT.L["(from the auction house's \"won\" letters; right-click if one wasn't a buy)"])
    end
    return txt
end

function Ses.UnitValue(itemID)
    return FT.Worth(itemID)
end

function Ses.Current() return FT.db.session end
function Ses.Running() local s = FT.db.session return s ~= nil and not s.paused end

local function Zone()
    return (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or "?"
end

-- seconds it has run (pauses left out)
function Ses.Elapsed(s)
    s = s or FT.db.session
    if not s then return 0 end
    return (s.secs or 0) + ((not s.paused and s.since) and (time() - s.since) or 0)
end

-- { worth, perHour, items = { { id, qty, value, via } } (most valuable first), money }
function Ses.Summary(s)
    s = s or FT.db.session
    if not s then return nil end
    local items, worth, unpriced = {}, s.money or 0, 0
    for id, qty in pairs(s.items or {}) do
        local unit, via = Ses.UnitValue(id)
        local v = (unit or 0) * qty
        worth = worth + v
        if not unit then unpriced = unpriced + 1 end
        items[#items + 1] = { id = id, qty = qty, value = v, unit = unit, via = via,
            thenUnit = s.found and s.found[id] and qty > 0 and s.found[id] / qty or nil, last = s.lastLoot == id }
    end
    table.sort(items, function(a, b)
        if a.value ~= b.value then return a.value > b.value end
        return a.id < b.id
    end)
    local secs = Ses.Elapsed(s)
    -- gold an hour only from 10 minutes on (a lucky first minute made it look huge), and without the single most
    -- valuable find too (one rare drop shouldn't set your rate)
    local best = items[1] and items[1].value or 0
    local ok = secs >= RATE_AFTER
    return { worth = worth, perHour = ok and worth / secs * 3600 or nil,
        perHourNoBest = ok and #items > 1 and (worth - best) / secs * 3600 or nil, bestItem = items[1],
        items = items, money = s.money or 0, secs = secs, unpriced = unpriced, rateIn = math.max(0, RATE_AFTER - secs) }
end

function Ses.Start(auto)
    local cur = FT.db.session
    if cur and not (cur.auto and not auto) then return end
    -- (v0.57) your own session takes over from a farming one: that one is saved first
    if cur then Ses.Stop() end
    local inside, ikind = false, nil
    if IsInInstance then inside, ikind = IsInInstance() end
    FT.db.session = { start = time(), since = time(), secs = 0, items = {}, money = 0, zone = Zone(), auto = auto or nil,
        lastAt = time(), loots = 0, instance = inside and ikind or nil }
    if not auto then
        FT.Print(L["Session started: everything you loot counts. Stop it with a right-click on the minimap button."])
    end
    FT.Fire("FT_SESSION_CHANGED")
end

function Ses.Pause(on)
    local s = FT.db.session
    if not s then return end
    if on == nil then on = not s.paused end
    if on and not s.paused then
        s.secs = Ses.Elapsed(s)
        s.since, s.paused = nil, true
    elseif not on and s.paused then
        s.since, s.paused, s.afk = time(), nil, nil
    end
    FT.Fire("FT_SESSION_CHANGED")
end

-- (v0.57) a farming session's name: where, and what it was mostly (herbs, mining, skinning, cloth, or mobs)
local AUTO_KIND = { herb = "herbs", ore = "mining", leather = "skinning", cloth = "cloth" }
local function KindOf(s)
    local by = {}
    for id, qty in pairs(s.items or {}) do
        local k = FT.Farm and FT.Farm.KindOf(id)
        k = k and AUTO_KIND[k] or "mobs"
        by[k] = (by[k] or 0) + qty
    end
    local best, n = "mobs", 0
    for k, q in pairs(by) do if q > n then best, n = k, q end end
    return best
end
Ses.KindOf = KindOf

local function AutoName(s)
    local by, total = {}, 0
    for id, qty in pairs(s.items or {}) do
        local k = FT.Farm and FT.Farm.KindOf(id)
        k = k and AUTO_KIND[k] or "mobs"
        by[k] = (by[k] or 0) + qty
        total = total + qty
    end
    local best, n = "mobs", 0
    for k, q in pairs(by) do if q > n then best, n = k, q end end
    return string.format("%s · %s, %d min", s.zone or "?", L[best], math.floor((s.secs or 0) / 60 + 0.5))
end

-- (v0.61) what a session is called while it runs: its zone, and for a farming one what it's mostly ("Felwood · herbs")
function Ses.Label(s)
    s = s or FT.db.session
    if not s then return nil end
    if s.auto then return (AutoName(s):gsub(", %d+ min$", "")) end
    return s.zone or "?"
end

-- (v0.61) on screen: the small session window. Yours by Settings (Session panel), a farming one only when pinned;
-- the minimap's session card pins or unpins either
function Ses.OnScreen(s)
    s = s or FT.db.session
    if not s then return false end
    if s.pinned ~= nil then return s.pinned end
    return not s.auto and FT.S.sessionPanel ~= false
end
function Ses.SetOnScreen(on)
    local s = FT.db.session
    if not s then return end
    s.pinned = on and true or false
    FT.Fire("FT_SESSION_CHANGED")
    if FT.UpdateHUD then FT.UpdateHUD() end
end

local AUTO_MIN_SECS, AUTO_MIN_LOOTS = 300, 3
function Ses.Stop()
    local s = FT.db.session
    if not s then return end
    if s.auto then
        -- too little to mean anything: not kept
        s.secs = Ses.Elapsed(s)
        if s.secs < AUTO_MIN_SECS or (s.loots or 0) < AUTO_MIN_LOOTS then
            FT.db.session = nil
            FT.Fire("FT_SESSION_CHANGED")
            return
        end
        s.name = AutoName(s)
    end
    local sum = Ses.Summary(s)
    s.secs = Ses.Elapsed(s)
    s.stop = time()
    s.worth = math.floor(sum.worth)
    s.kind = KindOf(s) -- (v0.68) for Spots: what you farmed there (herbs, mining, skinning, cloth, mobs)
    -- (v0.68) your best this week: the best gold an hour of your sessions of the last 7 days (20 minutes or more)
    local bestWeek = true
    if sum.perHour and s.secs >= 1200 then
        local n = 0
        for _, x in ipairs(FT.db.sessions or {}) do
            if (x.stop or 0) > time() - 7 * 86400 and (x.secs or 0) >= 1200 then
                n = n + 1
                if (x.worth or 0) / x.secs * 3600 >= sum.perHour then bestWeek = false end
            end
        end
        bestWeek = bestWeek and n >= 2
    else
        bestWeek = false
    end
    local best = bestWeek and ("  " .. FT.C("up", L["your best spot this week"])) or ""
    s.name = s.name or string.format("%s, %d min", s.zone or "?", math.floor(s.secs / 60 + 0.5))
    FT.db.sessions = FT.db.sessions or {}
    table.insert(FT.db.sessions, 1, s)
    for i = #FT.db.sessions, MAX_SAVED + 1, -1 do FT.db.sessions[i] = nil end
    FT.db.session = nil
    if s.auto then
        FT.Print(string.format(L["Farming session saved: %s, %s an hour (You > Sessions)."], s.name,
            sum.perHour and FT.Money(math.floor(sum.perHour), "short") or FT.Money(s.worth, "short")) .. best)
    else
        FT.Print(string.format(L["Session done: %s in %s, %s an hour."], FT.Money(s.worth, "short"),
            FT.Duration and FT.Duration(s.secs) or (math.floor(s.secs / 60) .. " min"),
            sum.perHour and FT.Money(math.floor(sum.perHour), "short") or "?") .. best)
    end
    FT.Fire("FT_SESSION_CHANGED")
end

function Ses.List() return FT.db.sessions or {} end

-- (Update 72) your farming at a glance, the last `days` (7): { n, secs, worth, perHour, dungeonSecs, worldSecs,
-- kinds = { [kind] = secs }, best (the session with the best gold an hour, 20 minutes or more), top = { id, qty,
-- value } (what brought the most) }; nil when there's none
function Ses.Stats(days)
    local since = time() - (days or 7) * 86400
    local out = { n = 0, secs = 0, worth = 0, dungeonSecs = 0, worldSecs = 0, kinds = {} }
    local found = {}
    for _, s in ipairs(FT.db.sessions or {}) do
        if (s.stop or s.start or 0) >= since and (s.secs or 0) > 0 then
            out.n = out.n + 1
            out.secs = out.secs + s.secs
            out.worth = out.worth + (s.worth or 0)
            local dungeon = s.instance == "party" or s.instance == "raid"
                or (s.instance == nil and FT.Drops and FT.Drops.DungeonOf and FT.Drops.DungeonOf(s.zone)) and true or false
            if dungeon then out.dungeonSecs = out.dungeonSecs + s.secs else out.worldSecs = out.worldSecs + s.secs end
            local k = s.kind or KindOf(s)
            out.kinds[k] = (out.kinds[k] or 0) + s.secs
            local rate = s.secs >= 1200 and (s.worth or 0) / s.secs * 3600 or nil
            if rate and (not out.best or rate > out.bestRate) then out.best, out.bestRate = s, rate end
            for id, qty in pairs(s.items or {}) do found[id] = (found[id] or 0) + qty end
        end
    end
    if out.n == 0 then return nil end
    out.perHour = out.secs >= 600 and out.worth / out.secs * 3600 or nil
    for id, qty in pairs(found) do
        local v = (Ses.UnitValue(id) or 0) * qty
        if not out.top or v > out.top.value then out.top = { id = id, qty = qty, value = v } end
    end
    return out
end

-- a saved session renamed (empty: its zone and length again), or deleted
function Ses.Rename(s, name)
    name = name and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
    s.name = name ~= "" and name or string.format("%s, %d min", s.zone or "?", math.floor((s.secs or 0) / 60 + 0.5))
    FT.Fire("FT_SESSION_CHANGED")
end
function Ses.Delete(s)
    for i, x in ipairs(FT.db.sessions or {}) do
        if x == s then table.remove(FT.db.sessions, i) break end
    end
    FT.Fire("FT_SESSION_CHANGED")
end

-- (v0.68) your own gold an hour in a zone, from your sessions there of the last 30 days (kinds: which of herbs,
-- mining, skinning, cloth, mobs count; nil all): { perHour, secs, n } - nil under 20 minutes in all
function Ses.ZoneRate(zone, kinds)
    if not zone then return nil end
    local worth, secs, n, since = 0, 0, 0, time() - 30 * 86400
    for _, s in ipairs(Ses.List()) do
        if s.zone == zone and (s.stop or 0) > since and (not kinds or kinds[s.kind or KindOf(s)]) then
            worth, secs, n = worth + (s.worth or 0), secs + (s.secs or 0), n + 1
        end
    end
    if secs < 1200 then return nil end
    return { perHour = worth / secs * 3600, secs = secs, n = n }
end

-- your gold an hour over your saved sessions (nil: none of an hour or more in all)
function Ses.UsualPerHour()
    local worth, secs = 0, 0
    for _, s in ipairs(Ses.List()) do worth, secs = worth + (s.worth or 0), secs + (s.secs or 0) end
    return secs >= 3600 and worth / secs * 3600 or nil
end

---------------------------------------------------------------------------
-- (v0.57) The farming tracker: a session that runs itself. Your first gather or loot out of town (not resting in a
-- city or inn, not in a battleground) starts one, quietly - nothing on screen. Kept in Holdings > Sessions with where
-- and what ("Felwood · herbs"), one line in chat; one under 5 minutes or 3 loots isn't kept. Starting your own
-- session saves it and takes over. Settings > Alerts.
-- (Update 72) It ends when you're done, and only then:
--  * quiet for a while: paused, and those minutes don't count. "A while" is your own pace: four of your usual gaps
--    between loots (fast herbing: a few minutes; slow nodes: longer), 3 to 10 minutes
--  * paused 15 minutes, or logged out 10: over
--  * a city or an inn for two minutes, a flight, your hearthstone, a dungeon or a battleground: over at once
--  * after a pause, loot somewhere else (another zone) or of another kind (mobs after herbs): a new session
--  * after a pause one stray loot doesn't wake it (a mob on your way somewhere): two within 3 minutes do
---------------------------------------------------------------------------
local AUTO_END, OUT_END, REST_END = 900, 600, 120
local IDLE_MIN, IDLE_MAX, IDLE_GAPS, IDLE_FIRST = 180, 600, 4, 300
local WAKE_WITHIN = 180
local HEARTH = { [8690] = true, [556] = true } -- Hearthstone, Astral Recall
local function OutInTheWorld()
    if IsResting and IsResting() then return false end
    if IsInInstance then
        local inside, kind = IsInInstance()
        if inside and (kind == "pvp" or kind == "arena") then return false end
    end
    return true
end

-- a loot line (not an item handed to you): starts a farming session when none runs
local function OwnLoot(msg)
    for _, key in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_SELF" }) do
        local p = _G[key] and _G[key]:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
        if p and msg:match("^" .. p .. "$") then return true end
    end
    return not _G.LOOT_ITEM_SELF and msg:find("^You receive loot") ~= nil
end
function Ses.AutoMaybe(msg, money)
    if FT.S.autoSession == false or FT.db.session or not OutInTheWorld() then return end
    if not money and not OwnLoot(msg) then return end
    Ses.Start(true)
end

-- your pace: how long without loot means you've stopped (four of your usual gaps, 3 to 10 minutes)
function Ses.IdleAfter(s)
    local g = s and s.gaps
    if type(g) ~= "table" or #g < 4 then return IDLE_FIRST end
    local t = {}
    for i, v in ipairs(g) do t[i] = v end
    table.sort(t)
    return math.max(IDLE_MIN, math.min(IDLE_MAX, t[math.ceil(#t / 2)] * IDLE_GAPS))
end
local function NoteGap(s, now)
    if not (s.lastAt and not s.paused) then return end
    s.gaps = type(s.gaps) == "table" and s.gaps or {}
    s.gaps[#s.gaps + 1] = now - s.lastAt
    while #s.gaps > 20 do table.remove(s.gaps, 1) end
end

-- a farming session over, for a reason you'd agree with
local function AutoEnd(why)
    local s = FT.db and FT.db.session
    if not (s and s.auto) then return end
    FT.Debug("farming session over:", why)
    Ses.Stop()
end
Ses.AutoEnd = AutoEnd

-- the idle check (every 30 seconds): paused after your quiet stretch (taken back off), over after 15 minutes
-- paused; a city or an inn for two minutes, or a flight: over
function Ses.AutoTick(now)
    local s = FT.db.session
    if not (s and s.auto) then return end
    now = now or time()
    if UnitOnTaxi and UnitOnTaxi("player") then return AutoEnd("flight") end
    if IsResting and IsResting() then
        s.restAt = s.restAt or now
        if now - s.restAt >= REST_END then return AutoEnd("resting") end
    else
        s.restAt = nil
    end
    local idle = Ses.IdleAfter(s)
    if not s.paused and now - (s.lastAt or s.start) > idle then
        s.secs = math.max(0, Ses.Elapsed(s) - (now - (s.lastAt or s.start)))
        s.since, s.paused, s.idle, s.pausedAt = nil, true, true, s.lastAt or now
        FT.Fire("FT_SESSION_CHANGED")
    elseif s.paused and now - (s.pausedAt or now) > AUTO_END then
        AutoEnd("paused")
    end
end
FT.Ticker(30, function() if FT.db then pcall(Ses.AutoTick) end end)

-- your hearthstone: done here
FT.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
    if unit == "player" and HEARTH[spellID] then AutoEnd("hearth") end
end)
-- a dungeon or a battleground: done out there (one inside starts on its own)
FT.On("PLAYER_ENTERING_WORLD", function()
    local s = FT.db and FT.db.session
    if not (s and s.auto and IsInInstance) then return end
    local inside = IsInInstance()
    if inside and s.zone ~= Zone() then AutoEnd("instance") end
end)

-- what a loot is, for a session's kind: herbs, mining, skinning, cloth, or mobs
local function LootKind(id)
    local k = id and FT.Farm and FT.Farm.KindOf(id)
    return k and AUTO_KIND[k] or "mobs"
end

-- a loot after an idle pause: somewhere else or something else - a new session; the same, twice within 3 minutes -
-- on again (from the first). true: this loot goes on to be counted (in the session there is now)
local function Wake(s, id, n, msg)
    if not (s and s.paused and s.idle) then return true end
    local now = time()
    if s.zone ~= Zone() or ((s.loots or 0) >= 3 and id and LootKind(id) ~= KindOf(s)) then
        AutoEnd("somewhere else")
        Ses.AutoMaybe(msg)
        return true
    end
    local w = s.waking
    -- (a second loot line in the same second is the same node or corpse: not a second loot)
    if w and now > w.t and now - w.t <= WAKE_WITHIN then
        s.since, s.paused, s.idle, s.pausedAt, s.waking = w.t, nil, nil, nil, nil
        for wid, wn in pairs(w.items or {}) do s.items[wid] = (s.items[wid] or 0) + wn end
        s.money = (s.money or 0) + (w.money or 0)
        s.loots = (s.loots or 0) + (w.loots or 0)
        FT.Fire("FT_SESSION_CHANGED")
        return true
    end
    -- the first: held until a second shows you're back (more of it in the same second: added to it)
    if not (w and w.t == now) then s.waking = { t = now, items = {}, money = 0, loots = 0 } end
    if id then s.waking.items[id] = (s.waking.items[id] or 0) + (n or 1); s.waking.loots = s.waking.loots + 1 end
    return false
end

FT.On("CHAT_MSG_LOOT", function(msg)
    if not FT.db.session and type(msg) == "string" then Ses.AutoMaybe(msg) end
    local s = FT.db.session
    local id, n = Ses.ParseLoot(msg)
    if s and s.auto then
        -- only your own loot keeps a farming session going (an item handed to you doesn't)
        if not OwnLoot(msg) then return end
        if s.paused and s.idle then
            if not Wake(s, id, n, msg) then return end
            s = FT.db.session
        end
    end
    if not s or s.paused then return end
    if id then
        local now = time()
        if s.auto then NoteGap(s, now) end
        s.items[id] = (s.items[id] or 0) + n
        -- what it was worth when found (the session's page shows then against now)
        s.found = s.found or {}
        s.found[id] = (s.found[id] or 0) + math.floor((Ses.UnitValue(id) or 0) * n)
        s.lastLoot, s.lastN, s.lastT = id, n, now
        s.lastAt, s.loots = now, (s.loots or 0) + 1
        FT.Fire("FT_SESSION_LOOT", id, n)
    end
end)
FT.On("CHAT_MSG_MONEY", function(msg)
    if not FT.db.session and Ses.ParseMoney(msg) > 0 then Ses.AutoMaybe(msg, true) end
    local s = FT.db.session
    if s and s.auto and s.paused and s.idle then
        -- (coin wakes it the same way: twice; the coin of the first is held with it)
        if not Wake(s, nil, nil, msg) then
            if s.waking then s.waking.money = (s.waking.money or 0) + Ses.ParseMoney(msg); s.waking.loots = (s.waking.loots or 0) + 1 end
            return
        end
        s = FT.db.session
    end
    if not s or s.paused then return end
    local c = Ses.ParseMoney(msg)
    if c > 0 then
        local now = time()
        if s.auto then NoteGap(s, now) end
        s.money = (s.money or 0) + c
        s.lastAt, s.loots = now, (s.loots or 0) + 1
        FT.Fire("FT_SESSION_LOOT")
    end
end)
-- away from the keyboard: paused, and on again when you're back (only if AFK paused it)
FT.On("PLAYER_FLAGS_CHANGED", function(unit)
    if unit ~= "player" or not FT.db.session then return end
    local afk = UnitIsAFK and UnitIsAFK("player")
    local s = FT.db.session
    if afk and not s.paused then
        Ses.Pause(true)
        s.afk = true
    elseif not afk and s.paused and s.afk then
        Ses.Pause(false)
    end
end)
-- logged out mid-session: the time away doesn't count
FT.On("PLAYER_LOGOUT", function()
    local s = FT.db.session
    if s then s.outAt = time() end
    if s and not s.paused then
        s.secs = Ses.Elapsed(s)
        s.since = nil
        s.resume = true
    end
end)
FT.On("FT_READY", function()
    local s = FT.db.session
    if s and s.auto then
        -- a farming session: a /reload goes straight on; longer away, the quiet time is taken off and it waits
        -- paused for the next loot; 30 minutes or more since the last loot, it's over
        local now = time()
        local last = s.lastAt or s.start
        if s.resume then
            s.resume = nil
            if now - last <= Ses.IdleAfter(s) then
                s.since = now
            else
                s.secs = math.max(0, (s.secs or 0) - math.max(0, (s.outAt or now) - last))
                s.paused, s.idle, s.pausedAt = true, true, last
            end
        end
        -- (Update 72) logged out 10 minutes, or 15 since the last loot: over
        if now - last > AUTO_END or (s.outAt and now - s.outAt > OUT_END) then Ses.Stop() else FT.Fire("FT_SESSION_CHANGED") end
        return
    end
    if s and s.resume then
        s.since, s.resume = time(), nil
        FT.Print(L["Your session goes on (the time logged out doesn't count)."])
        FT.Fire("FT_SESSION_CHANGED")
    end
end)

---------------------------------------------------------------------------
-- The market recap at login (one line, like a stock app's morning summary) and sell-day pings: something you own
-- on a good day to sell - once a day each, a few at most, in one line
---------------------------------------------------------------------------
local loginAt
FT.On("FT_READY", function() loginAt = time() end)

local function BestMove()
    local best
    for _, d in ipairs(FT.Deals.List() or {}) do
        if not best or (d.profit or 0) > (best.profit or 0) then best = d end
    end
    if not best then return nil end
    local H = FT.House
    local what = FT.ItemText(best.id)
    local how = (best.kind == "HOUSES" and string.format(L["carry %s to %s"], what, H.Name(best.sellHouse)))
        or (best.kind == "VENDOR" and string.format(L["vendor %s"], what)) or string.format(L["flip %s"], what)
    return how .. " " .. FT.C("up", "(+" .. FT.Money(math.floor(best.profit), "short") .. ")")
end

function P.Recap()
    local rows, total = P.Rows()
    local worth = (total or 0) + P.Gold()
    local r = FT.db.recap or {}
    FT.db.recap = r
    local bits = { string.format(L["Portfolio %s"], FT.Money(math.floor(worth), "short")) }
    if r.worth and r.worth > 0 then
        bits[1] = bits[1] .. " " .. FT.Pct(worth / r.worth - 1) .. FT.C("dim", " " .. L["since last time"])
    end
    local toSell = 0
    for _, h in ipairs(rows) do if h.signal == "SELL" or h.signal == "TRIM" then toSell = toSell + 1 end end
    if toSell > 0 then bits[#bits + 1] = string.format(L["%d worth selling (Portfolio > Sell yours)"], toSell) end
    local move = BestMove()
    if move then bits[#bits + 1] = L["best move"] .. ": " .. move end
    local right, n = FT.An.Scorecard()
    if n >= 10 then bits[#bits + 1] = FT.C("dim", string.format(L["its calls: %d%% right"], math.floor(right / n * 100 + 0.5))) end
    FT.Print(FT.C("accent", L["Market recap"]) .. "  " .. table.concat(bits, FT.C("dim", "  ·  ")))
    r.worth, r.t = worth, time()
end

-- (v0.25: the Eye says this at login, with your moves - P.Recap stays for /wolf recap)

function P.SellPings()
    if FT.S.sellPing == false then return end
    if loginAt and time() - loginAt < 90 then return end -- the recap just said it
    local today = FT.Day()
    local pinged = FT.db.pinged
    if not pinged or pinged.day ~= today then pinged = { day = today }; FT.db.pinged = pinged end
    local lines = {}
    for _, h in ipairs((P.Rows())) do
        if #lines >= 3 then break end
        if not pinged[h.id] and (h.signal == "SELL" or h.signal == "TRIM") and (h.strength or 0) >= 2 then
            local s = FT.An.Stats(h.id)
            pinged[h.id] = true
            local _, _, _, _, link = FT.Item(h.id)
            lines[#lines + 1] = (link or FT.ItemText(h.id)) .. " x" .. FT.Num(h.qty)
                .. (s.dev and (" " .. FT.Pct(s.dev)) or "")
        end
    end
    if #lines > 0 then
        FT.Print(FT.C("up", L["Good day to sell"]) .. "  " .. table.concat(lines, FT.C("dim", "  ·  ")))
    end
end
-- (v0.25: what to sell is the Eye's, once it knows enough - FT.Eye)

---------------------------------------------------------------------------
-- Auctionator shopping lists: a list of ours (deals to buy, a craft's materials) as one of Auctionator's, so
-- buying is a click away in its Shopping tab (Auctionator.API.v1; without it: the names in chat)
---------------------------------------------------------------------------
-- (v0.68) each entry an itemID, or { id, qty (how many to buy), max (the most to pay a unit, copper) }: the list
-- then stops at your price and counts down to your number, in Auctionator
function FT.ToAuctionator(listName, ids, quiet)
    local names, seen, opts = {}, {}, {}
    for _, x in ipairs(ids or {}) do
        local id = type(x) == "table" and x.id or x
        local name = id and FT.Item(id)
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
            if type(x) == "table" then opts[name] = x end
        end
    end
    if #names == 0 then
        if not quiet then FT.Tell(L["Nothing to put in a list yet."]) end
        return false
    end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    local caller = "WolfOfBootyBay"
    if api and api.CreateShoppingList then
        local terms = {}
        for _, name in ipairs(names) do
            local ok, term = false, nil
            local o = opts[name]
            local q = { searchString = name, isExact = true }
            if o and o.max and o.max > 0 then q.maxPrice = math.floor(o.max) end
            if o and o.qty and o.qty > 0 then q.quantity = math.floor(o.qty) end
            if api.ConvertToSearchString then
                ok, term = pcall(api.ConvertToSearchString, caller, q)
                -- (an older Auctionator without these fields: the plain search)
                if not (ok and type(term) == "string") then ok, term = pcall(api.ConvertToSearchString, caller, { searchString = name, isExact = true }) end
            end
            terms[#terms + 1] = (ok and type(term) == "string") and term or ('"' .. name .. '"')
        end
        if api.DeleteShoppingList then pcall(api.DeleteShoppingList, caller, listName) end
        local ok = pcall(api.CreateShoppingList, caller, listName, terms)
        if ok then
            if not quiet then FT.Tell(string.format(L["Auctionator shopping list \"%s\": %d items. Open Auctionator's Shopping tab at the auction house."], listName, #names)) end
            return true
        end
    end
    if not quiet then FT.Tell(string.format(L["Search these in Auctionator: %s"], table.concat(names, ", "))) end
    return false
end

---------------------------------------------------------------------------
-- (Update 69) Positions: what what you hold cost you, what it's worth now, and how to get out of it.
-- Basis: your auction house buys (the mail, FT.Paid), and what you picked up at its worth the moment you looted it
-- (FT.db.basis). Something held before Wolf kept this starts at its price the first day Holdings sees it.
---------------------------------------------------------------------------
local function Basis()
    local b = FT.db and FT.db.basis
    if type(b) ~= "table" then
        b = {}
        if FT.db then FT.db.basis = b end
    end
    return b
end

-- (Update 97, Jay: "we gotta make sure it's accurate numbers") the loot is kept as lots, a day's loot in one, so what
-- you hold is priced at the loots it came from (the newest first, as with buys) - not at the average of every one
-- you ever looted and long since sold. { t, lots = { { t, q, v, seeded }, ... } } oldest first; a record from before
-- (q, v, t) becomes one lot.
local MAX_LOTS = 40
local function LotsOf(x)
    if not x.lots then
        x.lots = {}
        if (x.q or 0) > 0 then x.lots[1] = { t = x.t or time(), q = x.q, v = x.v or 0, seeded = x.seeded } end
        x.q, x.v, x.seeded = nil, nil, nil
    end
    -- the oldest two as one past the cap
    while #x.lots > MAX_LOTS do
        local a, b = x.lots[1], x.lots[2]
        b.q, b.v, b.t, b.seeded, b.made = a.q + b.q, a.v + b.v, a.t, a.seeded and b.seeded or nil, a.made and b.made or nil
        table.remove(x.lots, 1)
    end
    return x.lots
end

FT.On("CHAT_MSG_LOOT", function(msg)
    if not (FT.db and Ses.ParseLoot) then return end
    local id, n = Ses.ParseLoot(msg)
    -- (Update 112) what you make counts too, as made (it was "held before Wolf" until now)
    local made
    if not id then
        id, n = Ses.ParseCreate(msg)
        made = id and true or nil
    end
    if not id then return end
    local v = FT.Worth(id)
    if not v then return end
    n = n or 1
    local b = Basis()
    local x = b[id]
    if not x then x = { t = time() }; b[id] = x end
    local lots = LotsOf(x)
    local last = lots[#lots]
    if last and not last.seeded and last.made == made and FT.Day(last.t) == FT.Day() then
        last.q, last.v = last.q + n, last.v + v * n
    else
        lots[#lots + 1] = { t = time(), q = n, v = v * n, made = made }
        LotsOf(x)
    end
end)

local SELL_SHARE = 0.2 -- of a day's sales one seller can take without pushing the price down
-- { held, unit (what each cost you), bought, boughtEach, picked, seeded, since, now (worth each), gain, pct, perDay,
--   demandDays, sellDays, postToday, raid = FT.Futures.DemandAhead } for an item you hold (nil: not held)
-- What you hold: the auction buys you still hold first (FT.Paid: what you paid), the rest from your loot, the newest
-- lots first (its worth when looted); past those, held from before Wolf: its worth the first day seen.
function FT.Position(itemID, held)
    if not (itemID and held and held > 0) then return nil end
    local now = FT.Worth(itemID)
    local paid = FT.Paid(itemID)
    local cost, have, bought, boughtEach = 0, 0, 0, nil
    if paid and paid.unit and paid.unit > 0 then
        if paid.manual then
            -- a price you typed: all of it
            cost, have = paid.unit * held, held
        else
            bought = math.min(held, paid.qty or 0)
            boughtEach = paid.bought or paid.unit
            cost, have = boughtEach * bought, bought
        end
    end
    local b = Basis()
    local x = b[itemID]
    local picked, seededQ, madeQ, since = 0, 0, 0, paid and paid.first
    if have < held then
        if not x then x = { t = time() }; b[itemID] = x end
        local lots = LotsOf(x)
        for i = #lots, 1, -1 do
            if have >= held then break end
            local lot = lots[i]
            local take = math.min(lot.q, held - have)
            if take > 0 then
                cost, have = cost + take * (lot.v / lot.q), have + take
                if lot.seeded then seededQ = seededQ + take elseif lot.made then madeQ = madeQ + take else picked = picked + take end
                since = math.min(since or lot.t, lot.t)
            end
        end
        if have < held and now then
            -- held from before: from today's worth, kept as the oldest lot
            local rest = held - have
            local first = lots[1]
            if first and first.seeded then
                first.q, first.v = first.q + rest, first.v + rest * now
            else
                table.insert(lots, 1, { t = time(), q = rest, v = rest * now, seeded = true })
            end
            cost, have, seededQ = cost + rest * now, held, seededQ + rest
            since = math.min(since or time(), lots[1].t)
        end
    end
    local p = { held = held, now = now, bought = bought, boughtEach = boughtEach, picked = picked, made = madeQ,
        seeded = seededQ > 0 or nil, seededQ = seededQ, since = since }
    if have > 0 then
        p.unit = cost / have
        if now then
            p.gain = (now - p.unit) * held
            p.pct = p.unit > 0 and (now - p.unit) / p.unit or nil
        end
    end
    local rate = FT.Sales.Rate(itemID)
    if rate and (rate.perDay or 0) > 0 then
        p.perDay = rate.perDay
        p.demandDays = held / rate.perDay
        p.postToday = math.max(1, math.floor(rate.perDay * SELL_SHARE))
        p.sellDays = held / math.max(rate.perDay * SELL_SHARE, 0.2)
    end
    p.raid = FT.Futures and FT.Futures.DemandAhead and FT.Futures.DemandAhead(itemID) or nil
    -- (Update 73) at the Black Market's ceiling it can't climb for the raids: nothing to hold for
    local cap = FT.PriceCap and FT.PriceCap(itemID)
    if cap and p.raid and (FT.Price(itemID) or 0) >= cap * 0.9 then p.raid, p.capped = nil, cap end
    return p
end

-- the hover's lines: { {left, right}, ... }
function FT.PositionLines(p)
    if not p then return {} end
    local L, out = FT.L, {}
    if p.unit and p.now then
        local how = {}
        if p.bought > 0 then how[#how + 1] = string.format(L["bought %s"], FT.Num(p.bought)) end
        if p.picked > 0 then how[#how + 1] = string.format(L["picked up %s"], FT.Num(p.picked)) end
        if (p.made or 0) > 0 then how[#how + 1] = string.format(L["made %s"], FT.Num(p.made)) end
        if p.seeded then how[#how + 1] = string.format(L["held since %s"], date("%m/%d", p.since)) end
        out[#out + 1] = { L["You got it at"], string.format("%s %s", FT.Money(math.floor(p.unit), "short"),
            #how > 0 and ("(" .. table.concat(how, ", ") .. ")") or "") }
        out[#out + 1] = { L["Since then"], FT.C((p.gain or 0) >= 0 and "up" or "down", string.format("%s%s (%s)",
            (p.gain or 0) >= 0 and "+" or "-", FT.Money(math.floor(math.abs(p.gain or 0)), "short"), FT.Pct(p.pct or 0))) }
    end
    if p.demandDays then
        out[#out + 1] = { L["Days of demand you hold"], string.format(L["%s (it sells %s a day)"],
            FT.Num(math.max(1, math.floor(p.demandDays + 0.5))), FT.Num(math.floor(p.perDay + 0.5))) }
        out[#out + 1] = { L["Selling it all"], string.format(L["%s days at %s a day, so the price holds"],
            FT.Num(math.max(1, math.ceil(p.sellDays))), FT.Num(p.postToday)) }
    end
    if p.raid and p.raid.days then
        local start = math.max(0, p.raid.days - 7)
        out[#out + 1] = { L["Sell window"], start <= 0 and FT.C("up", string.format(L["now: the raids open in %d days"], p.raid.days))
            or string.format(L["from %d days from now (the raids open in %d)"], start, p.raid.days) }
    elseif p.postToday then
        out[#out + 1] = { L["Post today"], FT.Num(math.min(p.held, p.postToday)) }
    end
    return out
end

-- (Update 69) the raid early warning: once per raid opening, a chat line when it's a week or two away and you hold
-- what its consumables are made of
local function RaidWarning()
    if not (FT.db and FT.Futures and FT.Futures.Days and FT.Port and FT.Port.Holdings) then return end
    local days, ev = FT.Futures.Days()
    if not (days and ev and ev.t and days <= 14 and days >= 3) then return end
    FT.db.told = FT.db.told or {}
    if FT.db.told.raidWarn == ev.t then return end
    local worth, n, best, bestV = 0, 0, nil, 0
    for id, h in pairs(FT.Port.Holdings()) do
        if (h.total or 0) > 0 and FT.Futures.DemandAhead(id) then
            local v = (FT.Worth(id) or 0) * h.total
            worth, n = worth + v, n + 1
            if v > bestV then best, bestV = id, v end
        end
    end
    if n == 0 or worth < 10000 then return end
    if FT.ChatAction then FT.ChatAction("holdings", function() FT.Show(); FT.ShowSub("you", "portfolio") end) end
    FT.Say(2, string.format(FT.L["Raids open in %d days: you hold %d things raid consumables are made of (%s, most in %s). They usually climb toward raid night: start posting about a week out."],
        days, n, FT.Money(math.floor(worth), "gold"), FT.ItemText(best)) .. " " .. (FT.ChatLink and FT.ChatLink("holdings", FT.L["Holdings"]) or ""),
        function() FT.db.told.raidWarn = ev.t end)
end
FT.LoginOffer(function() RaidWarning() end)
FT.RaidWarning = RaidWarning

-- (Update 69) the weekly recap: once a week, the first time prices are in, one chat line - what the auction house
-- brought you in the last 7 days, your best trade, what you picked up, and what you hold on paper
local function WeeklyRecap()
    if not (FT.db and FT.Journal and FT.Journal.Summary) then return end
    FT.db.told = FT.db.told or {}
    local week = math.floor((time() - 4 * 86400) / (7 * 86400)) -- (weeks from a Monday)
    if FT.db.told.recap == week then return end
    if FT.db.told.recap == nil then FT.db.told.recap = week return end -- (not the first week Wolf counts: nothing to sum yet)
    local tot, rows = FT.Journal.Summary(time() - 7 * 86400)
    local best
    for _, r in ipairs(rows) do if r.id and r.result > 0 and (not best or r.result > best.result) then best = r end end
    local picked = 0
    for id, n in pairs(FT.Eye and FT.Eye.Looted and FT.Eye.Looted(7) or {}) do picked = picked + (FT.Worth(id) or 0) * n end
    if tot.income <= 0 and picked < 10000 then return end
    local L = FT.L
    local bits = { string.format(L["%s from sales"], FT.Money(math.floor(tot.income), "gold")) }
    if best then bits[#bits + 1] = string.format(L["best: %s +%s"], FT.ItemText(best.id), FT.Money(best.result, "gold")) end
    if picked >= 10000 then bits[#bits + 1] = string.format(L["picked up %s"], FT.Money(math.floor(picked), "gold")) end
    if FT.ChatAction then FT.ChatAction("trades", function() FT.Show(); FT.ShowSub("you", "journal") end) end
    FT.Say(6, string.format(L["Your week: %s."], table.concat(bits, ", ")) .. " "
        .. (FT.ChatLink and FT.ChatLink("trades", L["Trades"], "") or ""), function() FT.db.told.recap = week end)
end
FT.LoginOffer(function() WeeklyRecap() end)
FT.WeeklyRecap = WeeklyRecap

---------------------------------------------------------------------------
-- (Update 96, Jay: "I want the identity of our add-on to be a hedge fund manager... if you take every user's holdings as
-- if Wolf is like the manager of their funds") The Book: everything you hold seen the way a fund sees it - what kind
-- of position it is, what you paid, why you hold it, the plan to get out, how long it's been - with your mandate
-- (Steady, Balanced, Aggressive: how much risk Wolf takes for you), a guard on your losses from your peak (the
-- high-water mark), and a letter each month. Full Wolf; on a guided start, from step 4 (Data/Extra5.lua).
---------------------------------------------------------------------------
local F = {}
FT.Fund = F
local DAY = 86400

-- the mandate: { buy = share of your gold the buy lists may put in, take = profit to take on your own buys, cut = loss
-- to rethink at, warn / stop = falls from your peak: Wolf says so / stops suggesting new buys }
F.MANDATES = {
    steady = { name = "Steady", buy = 0.25, take = 0.15, cut = -0.10, warn = 0.10, stop = 0.20, hideFlagged = true,
        what = "Small, safe positions: items near their floor, small flips, flagged deals left out. A quarter of your gold at most in new buys." },
    balanced = { name = "Balanced", buy = 0.5, take = 0.25, cut = -0.20, warn = 0.15, stop = 0.25,
        what = "The usual mix: flips, items near their floor, stocking up for events. Half your gold at most in new buys." },
    aggressive = { name = "Aggressive", buy = 0.75, take = 0.40, cut = -0.30, warn = 0.25, stop = 0.40,
        what = "Bigger positions and longer holds: events, bets on recipes, more room to fall. Three quarters of your gold at most in new buys." },
}
function F.Mandate()
    local m = FT.S and FT.S.mandate
    if not F.MANDATES[m or ""] then m = (FT.Ladder and FT.Ladder.On()) and "steady" or "balanced" end
    return m, F.MANDATES[m]
end
function F.BuyShare() local _, m = F.Mandate() return m.buy end
function F.HideFlagged() local _, m = F.Mandate() return m.hideFlagged == true end

-- your worth's peak these 90 days (the high-water mark) and how far under it you are now (0.12: 12% under)
function F.Drawdown()
    local d = FT.db and FT.db.worthDaily and FT.db.worthDaily[FT.sideKey]
    if not d then return nil end
    local today = FT.Day()
    local peak, now
    for day, v in pairs(d) do
        if day >= today - 90 and type(v) == "number" then
            if not peak or v > peak then peak = v end
        end
    end
    now = d[today] or P.Worth()
    if not (peak and peak > 0 and now) then return nil end
    return math.max(0, 1 - now / peak), peak, now
end
-- "warn", "stop" or nil; and whether you said to go on anyway (FT.db.fund.resume: until a new peak)
function F.Guard()
    local dd, peak = F.Drawdown()
    if not dd then return nil end
    local _, m = F.Mandate()
    FT.db.fund = FT.db.fund or {}
    local f = FT.db.fund
    if f.resume and f.resume ~= peak then f.resume = nil end
    if dd >= m.stop and f.resume ~= peak then return "stop", dd, peak end
    if dd >= m.warn then return "warn", dd, peak end
    return nil, dd, peak
end
-- new buys held back (the guard's stop, on full Wolf)
function F.Paused()
    local g = F.Guard()
    return g == "stop"
end
function F.Resume()
    local _, _, peak = F.Guard()
    FT.db.fund = FT.db.fund or {}
    FT.db.fund.resume = peak
    FT.Fire("FT_INVENTORY_CHANGED")
end

-- what kind of position a holding is
local function Kind(id, pos, price)
    for _, b in pairs(FT.SEASON_BOOK or {}) do
        for _, x in ipairs(b.buy or {}) do if x[1] == id then return "event" end end
    end
    if pos and pos.raid then return "raid" end
    if FT.Trust and FT.Trust.Buy and FT.Trust.Buy(id) then return "wolf" end
    local v = FT.SellPriceKnown(id) or 0
    if v > 0 and price and price <= v * 1.5 then return "floor" end
    if FT.Brain and FT.Brain.Profs and next(FT.Brain.Profs(id)) then return "craft" end
    return "other"
end
F.KINDS = { event = "Event", raid = "Raid stock", wolf = "Wolf's buy", floor = "Near the floor", craft = "Craft material", other = "Held" }

-- the plan for a position: Wolf's own exit on its buys; on yours, from what you paid and the mandate
local function Plan(id, pos)
    if FT.Trust and FT.Trust.Exit then
        local sig, _, reason = FT.Trust.Exit(id)
        if sig then return reason, sig end
    end
    if not (pos and pos.unit and pos.unit > 0 and pos.now) then return nil end
    local _, m = F.Mandate()
    local keep = 1 - FT.Cut()
    local target = pos.unit * (1 + m.take) / keep
    local floor = pos.unit * (1 + m.cut)
    if pos.now * keep >= pos.unit * (1 + m.take) then
        return string.format(FT.L["Take the profit: it's over your %s target"], FT.Money(math.floor(target), "short")), "SELL"
    end
    if pos.now <= floor then
        return string.format(FT.L["Rethink it: under %s, your mandate's line"], FT.Money(math.floor(floor), "short")), "SELL"
    end
    return string.format(FT.L["Sell from %s; rethink under %s"], FT.Money(math.floor(target), "short"), FT.Money(math.floor(floor), "short")), nil
end

-- every position: { id, qty, value, kind, kindName, paid (each), pct, plan, planSignal, days (held), share (of your
-- worth), flags = { "a quarter of what you own", ... }, signal, label, reason }, the biggest first; and your worth
function F.Positions()
    local rows, total = P.Rows()
    local worth = (total or 0) + P.Gold()
    local out = {}
    for _, r in ipairs(rows) do
        local pos = FT.Position(r.id, r.qty)
        local kind = Kind(r.id, pos, r.price)
        local plan, planSig = Plan(r.id, pos)
        local x = { id = r.id, qty = r.qty, value = r.value, kind = kind, kindName = FT.L[F.KINDS[kind]], paid = pos and pos.unit,
            -- (Update 97, Jay: "it's saying I bought Death Lotus... I farmed all of it") how it was got: auction
            -- buys, loot (its worth when looted) or held before Wolf (its worth the first day seen) - "paid" only for buys
            bought = pos and pos.bought or 0, boughtEach = pos and pos.boughtEach, picked = pos and pos.picked or 0,
            seeded = pos and pos.seeded or nil,
            pct = pos and pos.pct, plan = plan, planSignal = planSig, days = pos and pos.since and math.floor((time() - pos.since) / DAY) or nil,
            share = worth > 0 and r.value / worth or 0, signal = planSig or r.signal, label = r.label, reason = r.reason, flags = {} }
        if x.share >= 0.25 then x.flags[#x.flags + 1] = FT.L["a quarter of what you own"] end
        if pos and pos.demandDays and pos.demandDays > 7 then
            x.flags[#x.flags + 1] = string.format(FT.L["%d days of the server's sales: sell a few a day"], math.floor(pos.demandDays + 0.5))
        end
        out[#out + 1] = x
    end
    table.sort(out, function(a, b) return a.value > b.value end)
    return out, worth
end

-- the month in a letter: { { title, text, fn } } (the What's new window's rows)
local function MarketMonth()
    local s = FT.MarketIndex and FT.MarketIndex.Series and FT.MarketIndex.Series()
    local p = s and s.points
    if not (p and #p >= 8) then return nil end
    local from = p[math.max(1, #p - 30)].level
    return from and from > 0 and p[#p].level / from - 1 or nil
end
function F.Month()
    local d = FT.db and FT.db.worthDaily and FT.db.worthDaily[FT.sideKey]
    if not d then return nil end
    local today = FT.Day()
    local first
    for day = today - 30, today - 7 do if d[day] then first = day break end end
    if not (first and d[today] and d[first] > 0) then return nil end
    return d[today] / d[first] - 1, today - first, d[today]
end
function F.Letter()
    local L = FT.L
    local out = {}
    local ch, days, worth = F.Month()
    local mkt = MarketMonth()
    if ch then
        out[#out + 1] = { string.format(L["Your last %d days"], days), string.format(L["What you own is worth %s: %s."], FT.Money(math.floor(worth), "gold"), FT.Pct(ch))
            .. (mkt and (" " .. string.format(L["The market: %s."], FT.Pct(mkt))) or "") }
    else
        out[#out + 1] = { L["Your month"], L["A week of your worth is needed first: the letter fills in as Wolf watches it."] }
    end
    local pos = F.Positions()
    local up, down = {}, {}
    for _, x in ipairs(pos) do if x.pct then if x.pct > 0 then up[#up + 1] = x else down[#down + 1] = x end end end
    table.sort(up, function(a, b) return a.pct > b.pct end)
    table.sort(down, function(a, b) return a.pct < b.pct end)
    local function Names(list)
        local t = {}
        for i = 1, math.min(3, #list) do t[#t + 1] = FT.ItemText(list[i].id, 22) .. " " .. FT.Pct(list[i].pct) end
        return table.concat(t, ", ")
    end
    if #up > 0 then out[#out + 1] = { L["What worked"], Names(up) } end
    if #down > 0 then out[#out + 1] = { L["What didn't"], Names(down) .. ". " .. L["The Book has a plan for each."] } end
    local rec = FT.Trust and FT.Trust.Line and FT.Trust.Line()
    out[#out + 1] = { L["Wolf's record"], rec or L["Too few of Wolf's buys closed this month to say."] }
    local ev = {}
    for i, e in ipairs(FT.Ahead and FT.Ahead.Events(30) or {}) do
        if i > 3 then break end
        ev[#ev + 1] = (e.name or e.short) .. " " .. date("%b %d", e.t)
    end
    if #ev > 0 then out[#out + 1] = { L["Next month"], table.concat(ev, ", ") } end
    out[#out + 1] = { L["Share it"], L["One line in guild chat, in percentages only: nobody sees your gold."], F.ShareLetter }
    return out
end
function F.ShareLetter()
    local ch = F.Month()
    if not ch then FT.Print(FT.L["Nothing to share yet: a week of your worth is needed first."]) return end
    local mkt = MarketMonth()
    local pos = F.Positions()
    local best
    for _, x in ipairs(pos) do if x.pct and (not best or x.pct > best.pct) then best = x end end
    local msg = string.format(FT.L["Wolf's letter: my holdings %s this month"], FT.Pct(ch)) .. (mkt and string.format(FT.L[" (the market %s)"], FT.Pct(mkt)) or "")
        .. (best and best.pct > 0 and string.format(FT.L[", best: %s %s"], FT.Name(best.id) or "?", FT.Pct(best.pct)) or "") .. "."
    if IsInGuild and IsInGuild() and SendChatMessage then SendChatMessage(msg, "GUILD") else FT.Print(msg) end
end
function F.ShowLetter()
    if FT.News and FT.News.ShowList then
        FT.News.ShowList(string.format(FT.L["The letter: %s"], date("%B %Y")), FT.L["Your gold, managed like a fund: the month in a few lines."], F.Letter())
    end
end

-- once a month (and when the guard trips): a line in chat
local function Told()
    if not FT.db then return end
    if FT.Ladder and not FT.Ladder.Open("fund") then return end
    FT.db.fund = FT.db.fund or {}
    local f = FT.db.fund
    local month = date("%Y-%m")
    if f.letter ~= month and F.Month() then
        if FT.ChatAction then FT.ChatAction("letter", F.ShowLetter) end
        FT.Say(6, FT.L["Your monthly letter is ready."] .. " " .. (FT.ChatLink and FT.ChatLink("letter", FT.L["Read it"], "") or ""),
            function() f.letter = month end)
    end
    local g, dd = F.Guard()
    if g and f.told ~= g .. ":" .. FT.Day() then
        FT.Say(3, g == "stop" and string.format(FT.L["What you own is %s under its peak: Wolf holds back new buys until it recovers (the Book: go on anyway)."], FT.Pct(dd):gsub("^%+", ""))
            or string.format(FT.L["What you own is %s under its peak: the Book says what to trim first."], FT.Pct(dd):gsub("^%+", "")),
            function() f.told = g .. ":" .. FT.Day() end)
    end
end
FT.LoginOffer(function() Told() end)
FT.On("FT_READY", function()
    C_Timer.After(1, function()
        if FT.S and not F.MANDATES[FT.S.mandate or ""] then FT.S.mandate = (FT.Ladder and FT.Ladder.On()) and "steady" or "balanced" end
    end)
end)
