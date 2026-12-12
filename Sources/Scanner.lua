-- Wolf: the auction house scanner - written for Wolf (Dec 2026, the standalone rewrite).
-- Four ways prices come in from the auction house (Forever has the modern one: C_AuctionHouse):
--   Full scan  - the browse list (every item's lowest price and how many, in seconds), or "deep": every single
--                auction (ReplicateItems, the account may ask once per 15 minutes) - order books of everything
--   My items   - one search per item you care about (recipes, watchlist, what you own): its order book
--   Live       - the item(s) open in Wolf, searched again every few seconds while the auction house is open
--   Yours      - whatever you (or another addon) search or scan, read as it comes
-- Every answer the game sends goes through one router (Route, below) that hands it to whichever of these asked.
local ADDON, FT = ...
local L = FT.L

local S = {}
FT.Scanner = S

local AH = C_AuctionHouse
local REPLY_WAIT = 3            -- seconds a "my items" search waits for its answer
local LIST_FRESH = 2 * 3600     -- a full scan's list of what's listed is used this long
local DEEP_EVERY = 15 * 60      -- the game allows one whole-house read per account this often
local PAGE_WAIT = 20            -- the browse list's next page this late: keep what came
local ROBUST_SHARE = 0.05       -- an item's price: where the cheapest 5% of what's listed ends
local BAIT_NEED, BAIT_GAP, BAIT_MIN, BAIT_UNDER = 0.05, 1.25, 4, 0.8

local events = CreateFrame("Frame")
local function Positive(...) -- every value given is a number over 0
    for i = 1, select("#", ...) do
        local v = select(i, ...)
        if type(v) ~= "number" or v <= 0 then return false end
    end
    return true
end
local function Keys(t)
    local out = {}
    for k in pairs(t) do out[#out + 1] = k end
    return out
end

local function Modern() return AH ~= nil and AH.SendSearchQuery ~= nil and AH.SendBrowseQuery ~= nil end
S.Supported = Modern
local function CanAsk() return not AH.IsThrottledMessageSystemReady or AH.IsThrottledMessageSystemReady() end
S.CanAsk = CanAsk

-- (Update 129) The server's search budget: "Search queries are restricted to 100 calls per minute"
-- (warcraft.wiki.gg, C_AuctionHouse.SendSearchQuery; AHSentinel measured the same on Forever). Past it the server
-- drops searches - so every search counts (yours, other add-ons', Wolf's), Wolf keeps under BUDGET in any minute,
-- and the last SNIPE_RESERVE of them only the sniper may use.
S.BUDGET, S.BUDGET_WINDOW, S.SNIPE_RESERVE = 90, 60, 15
S.SEARCH_KINDS = { SendBrowseQuery = true, SendSearchQuery = true, SendSellSearchQuery = true,
    SearchForFavorites = true, SearchForItemKeys = true }
local spent, spentHead, spentTail = {}, 1, 0 -- times of the searches, oldest at spentHead, newest at spentTail
local function Prune()
    local cut = GetTime() - S.BUDGET_WINDOW
    while spentHead <= spentTail and spent[spentHead] < cut do
        spent[spentHead] = nil
        spentHead = spentHead + 1
    end
    if spentHead > spentTail then spent, spentHead, spentTail = {}, 1, 0 end -- (empty: start over, no holes)
end
function S.NoteSearch()
    spentTail = spentTail + 1
    spent[spentTail] = GetTime()
end
-- searches in the last minute
function S.Spent()
    Prune()
    return spentTail - spentHead + 1
end
-- room for one more: the sniper's ("snipe") may use the whole budget, everything else stops SNIPE_RESERVE short
function S.Room(prio)
    local cap = prio == "snipe" and S.BUDGET or S.BUDGET - S.SNIPE_RESERVE
    return S.Spent() < cap
end
local function Cheapest()
    local byPrice = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
    return { { sortOrder = byPrice, reverseSort = false } }
end
-- a request of ours to the auction house (S.sending tells the hooks below it's not you)
local function Ask(fn, ...)
    S.sending = true
    local ok = pcall(fn, ...)
    S.sending = false
    return ok
end
local function BrowseFor(text)
    return Ask(AH.SendBrowseQuery, { searchString = text or "", sorts = text and Cheapest() or {}, filters = {}, itemClassFilters = {} })
end

---------------------------------------------------------------------------
-- Books: auctions gathered per item and price level
---------------------------------------------------------------------------
-- acc = { items = { [id] = item }, auctions, value }; item = { levels = { [price] = { price, qty, auctions } },
-- auctions, qty, sellers = { [name] = true }, sellerCount, byOwner, rows, partial }
function S.NewAcc() return { items = {}, auctions = 0, value = 0 } end

-- `count` at `unit` copper each in `auctions` auctions; `owners` a name or a list, `ownerCount` how many sellers the
-- game counts there (its list of names may be shorter)
function S.AddLevel(acc, itemID, unit, count, auctions, owners, ownerCount)
    if not Positive(itemID, unit, count) then return end
    local price = math.ceil(unit)
    local n = auctions or 1
    local item = acc.items[itemID]
    if not item then
        item = { levels = {}, auctions = 0, qty = 0, sellers = {}, sellerCount = 0 }
        acc.items[itemID] = item
    end
    local level = item.levels[price]
    if not level then
        level = { price, 0, 0 }
        item.levels[price] = level
    end
    level[2], level[3] = level[2] + count, level[3] + n
    item.auctions, item.qty = item.auctions + n, item.qty + count
    local names = type(owners) == "string" and { owners } or owners
    if type(names) == "table" then
        for _, who in ipairs(names) do
            if type(who) == "string" and who ~= "" and not item.sellers[who] then
                item.sellers[who] = true
                item.sellerCount = item.sellerCount + 1
            end
        end
    end
    if type(ownerCount) == "number" and ownerCount > item.sellerCount then item.sellerCount = ownerCount end
    acc.auctions, acc.value = acc.auctions + n, acc.value + price * count
end

-- one auction: `count` for `buyout` copper in all (a bid-only auction, buyout 0, isn't a price)
function S.Add(acc, itemID, count, buyout, owner)
    if not Positive(count, buyout) then return end
    local each = buyout / count
    S.AddLevel(acc, itemID, each, count, 1, owner)
    local item = acc.items[itemID]
    if not item then return end
    local named = type(owner) == "string" and owner ~= ""
    if named then -- (who has how many up: only a deep scan names every seller - FT.Whales)
        item.byOwner = item.byOwner or {}
        item.byOwner[owner] = (item.byOwner[owner] or 0) + count
    end
    if FT.Hist.Tracked(itemID) then -- (auction by auction, for your items: what sells - FT.Sales)
        item.rows = item.rows or {}
        item.rows[#item.rows + 1] = { p = math.ceil(each), q = count, o = FT.Sales.OwnersKey(owner) }
    end
end

local function PriceUp(a, b) return a[1] < b[1] end
local function Ladder(item)
    local out = {}
    for _, level in pairs(item.levels) do out[#out + 1] = level end
    table.sort(out, PriceUp)
    return out
end

-- An item's price: where the cheapest 5% of what's listed ends - a stray stack far under the rest (a typo, gone in
-- minutes) isn't the price. The price robot measures the same way.
local function RobustLow(ladder, qty)
    local need, run = math.max(1, math.ceil((qty or 0) * ROBUST_SHARE)), 0
    for _, level in ipairs(ladder) do
        run = run + (level[2] or 0)
        if run >= need then return level[1] end
    end
    return ladder[1][1]
end
S.RobustLow = RobustLow

-- Bait: a few cheap ones under a cliff (one at 2s, forty at 3s 95c - match the 2s and the next seller undercuts you
-- by half). Leaving out your own lots (`mine`: price -> how many), the real price is where what's listed reaches a
-- twentieth (2 at least); what's under it is bait when that price is 25% or more over the cheapest. A staircase of
-- small steps is just the market. Under 4 listed can't tell; with `usual` given, the cheap ones must also be a fifth
-- under it (else the cliff is the dear ones, not bait). Returns the price to go by, and { qty, low } of the bait.
function S.RealLevel(levels, mine, usual)
    if type(levels) ~= "table" or not levels[1] then return nil end
    local steps, total = {}, 0
    for _, level in ipairs(levels) do
        local q = (level[2] or 0) - (mine and mine[level[1]] or 0)
        if q > 0 then
            steps[#steps + 1] = { level[1], q }
            total = total + q
        end
    end
    if total == 0 then return nil end
    local low = steps[1][1]
    if total < BAIT_MIN or (usual and usual > 0 and low >= usual * BAIT_UNDER) then return low, nil end
    local need, under = math.max(2, math.ceil(total * BAIT_NEED)), 0
    for i, step in ipairs(steps) do
        if under + step[2] >= need then
            if i > 1 and step[1] >= low * BAIT_GAP then return step[1], { qty = under, low = low } end
            return low, nil
        end
        under = under + step[2]
    end
    return low, nil
end

---------------------------------------------------------------------------
-- Into the history
---------------------------------------------------------------------------
local function Record(id, item, t, source, kind)
    local ladder = Ladder(item)
    local whole = not item.partial
    FT.Hist.SetBook(id, { t = t, levels = ladder, auctions = item.auctions, qty = item.qty, sellers = item.sellerCount,
        source = source, partial = item.partial })
    FT.Hist.Observe(id, RobustLow(ladder, item.qty), item.qty, (kind == "full" or whole) and item.auctions or nil, t,
        source, (whole and item.sellerCount > 0) and item.sellerCount or nil)
    if item.rows then FT.Sales.Observe(id, item.rows, t, item.partial, kind) end
end

-- every item of `acc` into the history, a few a frame; done(how many)
function S.Ingest(acc, t, source, done)
    local ids = Keys(acc.items)
    FT.Job("scan:save", #ids, function(k) Record(ids[k], acc.items[ids[k]], t, source, "full") end,
        function() if done then done(#ids) end end)
end

-- after a whole-house read: what we know of that wasn't listed is gone for now; then after()
local function NotListed(seen, t, after)
    local missing = {}
    FT.Hist.EachItem(function(id) if seen[id] == nil then missing[#missing + 1] = id end end)
    local function MarkOne(k) FT.Hist.Gone(missing[k], t) end
    FT.Job("scan:gone", #missing, MarkOne, after)
end
local function Saving() if S.mode == "full" then S.phase = "save" end end

-- a list of auctions another addon hands over (`info(entry)` -> count, buyout, owner, itemID); done(acc)
function S.ReadList(list, info, done)
    local acc = S.NewAcc()
    FT.Job("scan:list", #list, function(k)
        local count, buyout, owner, id = info(list[k])
        S.Add(acc, id, count, buyout, owner)
    end, function() done(acc) end)
end

-- every auction of the house (ours, or another addon's): books, prices, gone, the scan log; done(items)
function S.SaveFull(acc, t, source, done)
    Saving()
    local function Logged(items)
        local entry = { t = t, source = source, items = items }
        entry.auctions, entry.value = acc.auctions, acc.value
        FT.Hist.LogScan(entry)
        FT.Hist.MarkScan("full", t)
        if FT.Whales then pcall(FT.Whales.FromScan, acc, t) end
        if done then done(items) end
    end
    S.Ingest(acc, t, source, function(items) NotListed(acc.items, t, function() Logged(items) end) end)
end

-- What the last full scan found listed, and the key it's listed under (gear: item level and version), kept for
-- your items: "my items" after a /reload goes on from it instead of reading the whole house again.
local function KeyText(key)
    if type(key) ~= "table" then return "0:0" end
    return (key.itemLevel or 0) .. ":" .. (key.itemSuffix or 0)
end
function S.SaveListed(t)
    local keep = {}
    for id, key in pairs(S.listed or {}) do
        if FT.Hist.Tracked(id) then keep[id] = KeyText(key) end
    end
    local r = FT.R()
    r.listed, r.meta.listedAt = keep, t
end
function S.LoadListed()
    if S.listed then return end
    local r = FT.R()
    local at = r.meta.listedAt
    if not (at and type(r.listed) == "table") then return end
    local found = {}
    for id, text in pairs(r.listed) do
        local level, suffix = tostring(text):match("^(%d+):(%d+)$")
        level, suffix = tonumber(level) or 0, tonumber(suffix) or 0
        found[id] = (level == 0 and suffix == 0) and true
            or { itemID = id, itemLevel = level, itemSuffix = suffix, battlePetSpeciesID = 0 }
    end
    S.listed, S.listedAt = found, at
end

-- The browse list summed up: per item its lowest price and how many (gear versions together). `reuse`: the last
-- summary read again - its entries written over, not made anew (the sniper reads the house every minute); S.Sweep
-- then drops what this read didn't have.
function S.NewSummary(reuse)
    if reuse and reuse.items then
        reuse.read, reuse.count = (reuse.read or 1) + 1, 0
        return reuse
    end
    return { items = {}, count = 0, read = 1 }
end
function S.Sweep(sum)
    local now = sum and sum.read or 1
    if now <= 1 then return end
    for id, e in pairs(sum.items) do if e.r ~= now then sum.items[id] = nil end end
end
function S.AddBrowse(sum, results)
    for _, row in ipairs(results or {}) do
        local key = row.itemKey
        local id, p, q = key and key.itemID, row.minPrice, row.totalQuantity
        if Positive(id, p, q) then
            local e = sum.items[id]
            if not e then
                sum.items[id] = { p = p, q = q, key = key, r = sum.read }
                sum.count = sum.count + 1
            elseif e.r ~= sum.read then -- (from the last read: this one's first sight of it)
                e.p, e.q, e.key, e.r = p, q, key, sum.read
                sum.count = sum.count + 1
            else
                if p < e.p then e.p, e.key = p, key end
                e.q = e.q + q
            end
        end
    end
end

-- a whole browse list (ours, Auctionator's, the feed's): prices, gone, the scan log; done(items)
function S.SaveSummary(sum, t, source, done)
    Saving()
    local ids = Keys(sum.items)
    local worth = 0
    FT.Job("scan:save", #ids, function(k)
        local e = sum.items[ids[k]]
        FT.Hist.Observe(ids[k], e.p, e.q, nil, t, source)
        worth = worth + e.p * e.q
    end, function()
        NotListed(sum.items, t, function()
            local found = {}
            for id, e in pairs(sum.items) do found[id] = e.key or true end
            S.listed, S.listedAt = found, t
            S.SaveListed(t)
            FT.Hist.LogScan({ t = t, items = #ids, value = worth, source = source, summary = true })
            FT.Hist.MarkScan(source == "feed" and "feed" or "full", t)
            if done then done(#ids) end
        end)
    end)
end

---------------------------------------------------------------------------
-- Reading one item's search results
---------------------------------------------------------------------------
local function MaxRows() return (FT.S.scanPages or 5) * 50 end

-- the rows of a search into one item's book: (item, rows the game has, whether that's all of them)
local function ReadRows(id, count, rowAt, whole, unitOf)
    local acc, rows = S.NewAcc(), {}
    for i = 1, math.min(count, MaxRows()) do
        local info = rowAt(i)
        local unit = info and unitOf(info)
        if unit and unit > 0 then
            local q = info.quantity or 1
            S.AddLevel(acc, id, unit, q, 1, info.owners, info.totalNumberOfOwners)
            rows[#rows + 1] = { p = math.ceil(unit), q = q, o = FT.Sales.OwnersKey(info.owners, info.totalNumberOfOwners),
                tl = FT.Sales.TimeLeft(info) }
        end
    end
    local item = acc.items[id]
    if item then item.rows = rows end
    return item, count, whole
end
-- stackable goods: one key per item, a price per unit
local function ReadCommodity(id)
    local n = AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(id) or 0
    local whole = not AH.HasFullCommoditySearchResults or AH.HasFullCommoditySearchResults(id)
    return ReadRows(id, n, function(i) return AH.GetCommoditySearchResultInfo(id, i) end, whole,
        function(info) return info.quantity and info.unitPrice end)
end
-- everything else (gear, bags): listed under a key per version; buyoutAmount is the price of one (none: bid only)
local function ReadItemKey(key)
    local n = AH.GetNumItemSearchResults and AH.GetNumItemSearchResults(key) or 0
    local whole = not AH.HasFullItemSearchResults or AH.HasFullItemSearchResults(key)
    return ReadRows(key.itemID, n, function(i) return AH.GetItemSearchResultInfo(key, i) end, whole,
        function(info) return info.buyoutAmount end)
end

-- one item's search into the history (false: nothing listed in it)
local function SaveItem(id, item, n, whole, source)
    if not (item and next(item.levels)) then return false end
    item.partial = (not whole or n > MaxRows()) or nil
    Record(id, item, time(), source, "search")
    return true
end
-- a search that found none listed (confirmed): gone, an empty book
local function NoneListed(id, source)
    local t = time()
    FT.Hist.Gone(id, t, source ~= "mine" and source or nil)
    FT.Hist.SetBook(id, { t = t, levels = {}, auctions = 0, qty = 0, sellers = 0, source = source })
    FT.Sales.Observe(id, {}, t, false, "search")
end

---------------------------------------------------------------------------
-- The scan under way
---------------------------------------------------------------------------
S.mode = nil -- nil, "full" or "mine"

local function Reset()
    if S.ticker then S.ticker:Cancel() end
    if S.timeoutTimer then S.timeoutTimer:Cancel() end
    for _, f in ipairs({ "ticker", "timeoutTimer", "mode", "phase", "current", "sum" }) do S[f] = nil end
    for _, f in ipairs({ "waiting", "wantMore", "asked", "deep", "auto" }) do S[f] = false end
    FT.scanning = false
end

local WHY_STOPPED = {
    closed = "The scan stopped: you left the auction house.",
    other = "The full scan stopped: a search at the auction house replaced its list before it finished. Press Full scan again.",
    timeout = "The full scan stopped: the auction house didn't answer.",
    user = "The scan stopped.",
}
function S.Stop(why, quiet)
    S.chainMine = false
    local was = S.mode
    if not was then return end
    Reset()
    if not quiet then FT.Print(L[WHY_STOPPED[why] or WHY_STOPPED.user]) end
    FT.Fire("FT_SCAN_FAILED", was)
    if was == "mine" then FT.Fire("FT_SCAN_DONE", "mine") end
end
function S.Running() return S.mode ~= nil end

local function Done(mode, text)
    Reset()
    if text then FT.Print(text) end
    FT.Fire("FT_SCAN_DONE", mode)
    if mode == "full" and S.chainMine then -- ("my items" asked for this scan first: it goes on now)
        S.chainMine = false
        C_Timer.After(0.5, function() return S.StartMine(true) end)
    end
end

local function Paused() return S.pausedUntil ~= nil and GetTime() < S.pausedUntil end
local function Clock(sec) return string.format("%d:%02d", math.floor(sec / 60), sec % 60) end
S.Clock = Clock

-- seconds until the next deep read is allowed (0: now)
function S.DeepWait()
    local last = FT.db.lastReplicate
    return last and math.max(0, DEEP_EVERY - (time() - last)) or 0
end

S.FRESH_FOR = 15 * 60       -- prices this new count as fresh
S.ARRIVE_AFTER = 60 * 60    -- the check on arrival: only when the newest prices are older than this
-- how old the newest prices are (yours, Auctionator's, the companion's), in seconds
function S.PriceAge()
    local t = math.max(FT.ScanTime and FT.ScanTime() or 0, FT.Hist.LastScan("feed") or 0)
    if t <= 0 then return math.huge end
    return math.max(0, time() - t)
end

-- for the progress bar: fraction 0-1, and words
function S.Progress()
    if S.mode == "full" then
        local phase = S.phase
        if phase == "wait" then return 0.03, L["Full scan: waiting for the server..."] end
        if phase == "browse" then
            -- (Update 123) against the last full scan's count when there's one: a bar that fills like the real thing
            local n = S.sum and S.sum.count or 0
            local last = FT.db and tonumber(FT.db.lastFullCount)
            local f = last and last > 0 and 0.05 + 0.85 * math.min(1, n / last) or 0.05 + 0.85 * n / (n + 3000)
            return math.min(0.9, f), string.format(L["Full scan: %s items"], FT.Num(n))
        end
        if phase == "read" then
            local all = S.total or 0
            local f = all > 0 and S.done / all or 0
            return 0.05 + 0.85 * f, string.format(L["Full scan: %s / %s auctions"], FT.Num(S.done or 0), FT.Num(all))
        end
        return 0.95, L["Full scan: saving..."]
    end
    if S.mode == "mine" then
        local n = S.queue and #S.queue or 0
        local words = string.format(L["My items: %d / %d"], math.min(S.idx, n), n)
        if Paused() then
            words = words .. "  " .. L["(paused: you are searching)"]
        elseif S.current then
            words = words .. "  " .. (FT.Item(S.current) or "")
        end
        return n > 0 and (S.idx - 1) / n or 0, words
    end
    return nil
end

local function AtTheHouse(quiet)
    if Modern() and FT.ahOpen then return true end
    if not quiet then
        FT.Tell(Modern() and FT.House.Why(L["Open the auction house first."]) or L["This client's auction house can't be scanned by Wolf."])
    end
    return false
end

---------------------------------------------------------------------------
-- Full scan
---------------------------------------------------------------------------
local function AskDeep()
    if not AH.ReplicateItems or not Ask(AH.ReplicateItems) then return false end
    FT.db.lastReplicate = time()
    return true
end

-- the browse list is in (or as much as will come): saved
local function BrowseIn()
    if S.ticker then
        S.ticker:Cancel()
        S.ticker = nil
    end
    local sum = S.sum
    S.Sweep(sum)
    S.lastBrowse = { items = sum.items, t = time(), count = sum.count }
    -- (Update 123) how many items it read: the next scan's progress bar counts against it
    if FT.db and (sum.count or 0) > 0 then FT.db.lastFullCount = sum.count end
    local function Said(items) Done("full", string.format(L["Full scan done: %s items."], FT.Num(items))) end
    S.SaveSummary(sum, time(), "full", Said)
end

-- the browse scan's clock (5 a second): ask, ask for more, give up on silence
local function BrowseTick()
    if S.mode ~= "full" then return end
    if S.phase == "wait" and not S.asked and CanAsk() then
        local sentOk = BrowseFor(nil)
        S.asked = sentOk
        if sentOk == false then return S.Stop("timeout") end
        S.waitFrom = GetTime()
    elseif S.phase == "browse" and S.wantMore and CanAsk() then
        S.wantMore = false
        Ask(AH.RequestMoreBrowseResults)
        S.waitFrom = GetTime()
    end
    if GetTime() - (S.waitFrom or GetTime()) > PAGE_WAIT then
        if S.phase == "browse" and S.sum and S.sum.count > 0 then return BrowseIn() end
        S.Stop("timeout")
    end
end

-- a full scan begins
local function BeginFull()
    S.mode, S.phase = "full", "wait"
    S.startedAt = GetTime() -- (Update 123: the Scan bar's clock)
    S.done, S.total = 0, 0
    FT.scanning = true
end
local function BeginBrowse(reuse)
    S.deep, S.asked, S.sum, S.waitFrom = false, false, S.NewSummary(reuse), GetTime()
    S.ticker = FT.Ticker(0.2, BrowseTick)
end

function S.StartFull(quiet)
    if not AtTheHouse(quiet) then return false end
    if S.mode == "full" then
        if not quiet then FT.Tell(L["A scan is already running."]) end
        return false
    end
    if S.mode == "mine" then -- the full scan takes over (what My items read is kept)
        S.Stop("user", true)
    end
    BeginFull()
    S.fullTried = time()
    if FT.S.deepFull and S.DeepWait() == 0 and AskDeep() then
        S.deep = true
        local function NoAnswer() -- (two minutes and the whole house hasn't come)
            S.timeoutTimer = nil
            if S.phase == "wait" and S.mode == "full" then S.Stop("timeout") end
        end
        S.timeoutTimer = C_Timer.NewTimer(120, NoAnswer)
    else
        if FT.S.deepFull and not quiet then
            FT.Tell(string.format(L["A deep scan is allowed once every 15 minutes (next in %s): reading the browse list instead."], Clock(S.DeepWait())))
        end
        BeginBrowse(nil)
    end
    FT.Fire("FT_SCAN_START", "full")
    return true
end

-- the browse list came while our full scan reads it (true: it was ours)
local BrowseWhole
local function TakeBrowse(added)
    local phase = S.phase
    if S.deep or S.mode ~= "full" then return false end
    if phase == "wait" then
        if not S.asked then return false end -- (not asked yet: someone else's list)
    elseif phase ~= "browse" then
        return true -- (already saving: a late page of ours)
    end
    local rows = added
    if not rows then -- the whole list (again): read from the start
        S.sum = S.NewSummary(nil)
        rows = AH.GetBrowseResults()
    end
    S.AddBrowse(S.sum, rows)
    S.phase, S.waitFrom = "browse", GetTime()
    if BrowseWhole() then
        S.phase = "save"
        BrowseIn()
    else
        S.wantMore = true
    end
    return true
end

-- the whole house, auction by auction, a slice a frame; finish(acc, t) when read (nil: given up)
local function ReadHouse(job, track, finish)
    local n = AH.GetNumReplicateItems and AH.GetNumReplicateItems() or 0
    local acc, t = S.NewAcc(), time()
    return n, FT.Job(job, n, function(k)
        if track and S.mode ~= "full" then return false end
        -- (the game counts from 0) its answer: quantity 3rd, total buyout 10th, seller 14th, item 17th
        local _, _, qty, _, _, _, _, _, _, total, _, _, _, seller, _, _, id = AH.GetReplicateItemInfo(k - 1)
        S.Add(acc, id, qty, total, seller)
        if track then S.done = k end
    end, function() finish(acc, t) end)
end

local function ReadDeep()
    if S.timeoutTimer then
        S.timeoutTimer:Cancel()
        S.timeoutTimer = nil
    end
    S.phase, S.done, S.total = "read", 0, AH.GetNumReplicateItems() or 0
    local function Read(acc, t)
        S.ticker = nil
        local function Said(items)
            if FT.db and (items or 0) > 0 then FT.db.lastFullCount = items end
            Done("full", string.format(L["Full scan done: %s items, %s auctions."], FT.Num(items), FT.Num(acc.auctions)))
        end
        S.SaveFull(acc, t, "full", Said)
    end
    local _, job = ReadHouse("scan:read", true, Read)
    S.ticker = job
end

-- Another addon's whole-house read (TSM, Auctionator, Goonberg, anything): the game hands every addon the same list,
-- so Wolf reads it as a scan of its own and doesn't spend the account's next one. Nothing said in chat.
local function ReadOthers()
    if S.mode or S.readingOther then return end
    S.readingOther, S.otherReplicateAt = true, nil
    if (AH.GetNumReplicateItems and AH.GetNumReplicateItems() or 0) == 0 then S.readingOther = false return end
    local function Read(acc, t)
        local function Kept(items)
            S.readingOther = false
            S.lastOthers = { t = t, items = items, auctions = acc.auctions }
            FT.Debug("scan: another addon's whole-house read kept:", items, "items,", acc.auctions, "auctions")
        end
        S.SaveFull(acc, t, "full", Kept)
    end
    ReadHouse("scan:others", false, Read)
end
S.ReadOthers = ReadOthers

---------------------------------------------------------------------------
-- My items: one search each, the longest unseen first
---------------------------------------------------------------------------
function S.MineList()
    local want = {}
    FT.Craft.EachItem(function(id) want[id] = true end)
    for id in pairs(FT.db.watch) do want[id] = "watch" end
    if FT.Port and FT.Port.Holdings then
        -- what you own counts once it's been on the auction house (soulbound and quest items never are)
        for id in pairs(FT.Port.Holdings()) do
            if not want[id] and FT.Price(id) then want[id] = true end
        end
    end
    local now = time()
    local listed = S.listedAt and now - S.listedAt < LIST_FRESH and S.listed or nil
    local list, seenAt = {}, {}
    for id, why in pairs(want) do
        -- vendor goods unless watched; after a recent full scan, only what it found listed
        local worth = (why == "watch" or not FT.VendorOnly(id)) and (not listed or listed[id])
        if worth then
            local book = FT.Hist.Book(id)
            local at = (book and book.source ~= "mastercraft" and book.t) or 0
            if now - at > 600 then
                list[#list + 1] = id
                seenAt[id] = at
            end
        end
    end
    table.sort(list, function(a, b)
        if seenAt[a] == seenAt[b] then return a < b end
        return seenAt[a] < seenAt[b]
    end)
    return list
end

-- each item goes through stages: "key" (searched as the bare item), "name" (gear: the browse list by its name, to find
-- the key it's listed under), "exact" (that key searched)
local function NextInLine()
    S.idx = S.idx + 1
    S.current, S.exactKey = nil, nil
    S.stage, S.retries = "key", 0
    S.waiting, S.wantMore = false, false
    local id = S.queue and S.queue[S.idx]
    local key = id and S.listed and S.listed[id]
    if type(key) == "table" then S.stage, S.exactKey = "exact", key end
end
-- found false: confirmed none listed
local function MineDone(found)
    if found == false and S.current then NoneListed(S.current, "mine") end
    NextInLine()
end
local function ByName() S.stage, S.waiting, S.retries = "name", false, 0 end

local function MineAsk()
    local id = S.queue[S.idx]
    if not CanAsk() or not S.Room("mine") then return end
    S.current = id
    local ok
    if S.stage == "name" then
        local name = FT.Item(id)
        if not name then -- (no name known yet: once more at the end)
            if not S.deferred[id] then
                S.deferred[id] = true
                S.queue[#S.queue + 1] = id
            end
            return NextInLine()
        end
        ok = BrowseFor(name)
    elseif S.stage == "exact" then
        ok = Ask(AH.SendSearchQuery, S.exactKey, Cheapest(), false)
    else
        ok = Ask(function() AH.SendSearchQuery(AH.MakeItemKey(id), Cheapest(), false) end)
    end
    if not ok then return NextInLine() end
    S.waiting, S.sentAt = true, GetTime()
end

local function MineTick()
    if S.mode ~= "mine" then return end
    if FT.ahOpen ~= true then return S.Stop("closed") end
    if Paused() then return end
    if S.waiting then
        if GetTime() - S.sentAt > REPLY_WAIT then
            S.waiting = false
            if S.stage == "key" then
                ByName()
            else
                S.retries = S.retries + 1
                if S.retries >= 2 then NextInLine() end -- (no answer twice: nothing new known, on to the next)
            end
        end
        return
    end
    if S.wantMore then -- a long list's next rows
        if CanAsk() then
            S.wantMore = false
            if S.moreKind == "commodity" then
                Ask(AH.RequestMoreCommoditySearchResults, S.current)
            else
                Ask(AH.RequestMoreItemSearchResults, S.moreKey)
            end
            S.waiting, S.sentAt = true, GetTime()
        end
        return
    end
    if not S.queue[S.idx] then return Done("mine", string.format(L["My items scanned: %d."], #S.queue)) end
    MineAsk()
end

-- the My items button: minutes of searches, so it asks first
function S.AskMine()
    if not AtTheHouse(false) then return false end
    if S.mode then
        FT.Tell(L["A scan is already running."])
        return false
    end
    S.LoadListed()
    local n = #S.MineList()
    if n == 0 then return S.StartMine() end -- (it says why)
    FT.UI.Confirm({
        title = L["My items"],
        text = string.format(L["My items searches the auction house for each of your items - what your recipes make and use, your watchlist, what you own: %s items now, one search each. That takes a few minutes; a search of yours pauses it, and live prices wait."], FT.Num(n)),
        ok = L["Continue"],
        onOK = function() S.StartMine() end,
    })
    return true
end

-- ids: only these (no full scan first)
function S.StartMine(quiet, ids)
    if not AtTheHouse(quiet) then return false end
    if S.mode then
        if not quiet then FT.Tell(L["A scan is already running."]) end
        return false
    end
    -- without a recent full scan, one first (seconds): it says what's listed at all and under which key
    S.LoadListed()
    local now = time()
    local fresh = S.listedAt and now - S.listedAt < LIST_FRESH
    if not ids and not fresh and not (S.fullTried and now - S.fullTried < 120) and S.StartFull(quiet) then
        S.chainMine = true
        return true
    end
    local queue = ids or S.MineList()
    if #queue == 0 then
        if not quiet then FT.Tell(L["Nothing to scan: your items were all seen in the last 10 minutes (or no recipes are known yet)."]) end
        return false
    end
    for i = 1, #queue do FT.RequestItem(queue[i]) end -- (names asked for now: the by-name searches need them)
    S.mode, S.queue = "mine", queue
    S.idx, S.deferred = 0, {}
    NextInLine()
    S.pausedUntil = nil
    FT.scanning = true
    S.ticker = FT.Ticker(0.1, MineTick)
    FT.Fire("FT_SCAN_START", "mine")
    return true
end

---------------------------------------------------------------------------
-- Live: the items open in Wolf, searched again in turn while the auction house is open. One search at a time, only
-- when nothing else runs, never right after one of yours, slower when the server says it's busy.
---------------------------------------------------------------------------
local LIVE_ONE, LIVE_TURNS, LIVE_SLOW = 8, 4, 30 -- seconds: one item / each of several / the server busy
-- head: the first item (the one opened); turn: whose turn it was; answered: id -> when its prices came
local live = { turn = 0, sentAt = 0, slowUntil = 0 }
live.rest, live.answered, live.named = {}, {}, {} -- id -> resting until / answered at / looked up by name
local ItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo

-- The key an item is searched by: stackable goods the item itself; gear the key the last full scan (or a search by
-- name) found it under, else one with its own item level. how: "known", "level" or "bare".
function S.KeyFor(id)
    S.LoadListed()
    local known = S.listed and S.listed[id]
    if type(known) == "table" then
        return known, "known"
    end
    local stackable = FT.Buy and FT.Buy.IsCommodity(id)
    local level = stackable == false and select(4, ItemInfo(id))
    if level and level > 0 then
        local made, key = pcall(AH.MakeItemKey, id, level)
        if made and type(key) == "table" then return key, "level" end
    end
    return AH.MakeItemKey(id), "bare"
end

-- a key found by name: used from now on, and kept
local function Learn(id, key)
    S.LoadListed()
    S.listed = S.listed or {}
    S.listed[id] = key
    local r = FT.R()
    r.listed = r.listed or {}
    r.listed[id] = KeyText(key)
end

-- the game's own window on screen: its browse list is yours (not overwritten by searches by name)
local function GameWindowUp()
    local f = AuctionHouseFrame
    if not (f and f:IsVisible()) then return false end
    return f:GetAlpha() > 0.05
end

-- gear with nothing under its key: its versions looked up by name, once
local function LookUpByName(id)
    if live.named[id] or GameWindowUp() or not S.Room("live") then return false end
    local name = FT.Name(id)
    if not name then return false end
    live.named[id] = true
    if not BrowseFor(name) then return false end
    live.browseFor, live.browseAt = id, GetTime()
    return true
end
S.otherAt = 0
S.YIELD_AFTER = 30

-- what's on screen, all taking turns: the item window's, the open page's, the
-- auction house tab's next rows, and when nothing else your watchlist
local function OnScreen()
    if not (FT.S.autoScan and FT.S.liveRefresh) then return nil end
    local list, seen = {}, {}
    local function Add(id)
        if id and not seen[id] then
            seen[id] = true
            list[#list + 1] = id
        end
    end
    local front = FT.SnipePanel and FT.SnipePanel.LiveItems and FT.SnipePanel.LiveItems()
    for _, id in ipairs(front or {}) do Add(id) end -- (the auction house tab's rows go first)
    local windows = FT.Detail and FT.Detail.Items and FT.Detail.Items() -- (item windows)
    for _, id in ipairs(windows or {}) do Add(id) end
    -- (Update 128, calls that follow the price) then the items behind Today's buys and sells: their calls are the
    -- ones a stale price hurts most
    if S.CallIds then for _, id in ipairs(S.CallIds()) do Add(id) end end
    local page = FT.IsShown and FT.IsShown() and FT.Tabs and FT.Tabs[FT.currentTab] -- (the open page)
    if page then
        local many = page.LiveItems and page.LiveItems()
        if many then
            for _, id in ipairs(many) do Add(id) end
        elseif page.LiveItem then
            Add(page.LiveItem())
        end
    end
    if FT.AHVisit and #list == 0 then
        for _, id in ipairs(FT.AHVisit.LiveWatch(12)) do Add(id) end
    end
    return list[1] and list or nil
end

-- the game's window busy with an item (buying, or selling one placed): it goes first
local BUY_PANES, SELL_PANES = { "CommoditiesBuyFrame", "ItemBuyFrame" }, { "CommoditiesSellFrame", "ItemSellFrame" }
local function PaneUp(f, name)
    local pane = f[name]
    return type(pane) == "table" and pane.IsVisible ~= nil and pane:IsVisible() and pane or nil
end
local function GameBusy()
    local f = AuctionHouseFrame
    if not (f and f:IsVisible()) then return false end
    for _, name in ipairs(BUY_PANES) do if PaneUp(f, name) then return true end end
    for _, name in ipairs(SELL_PANES) do
        local pane = PaneUp(f, name)
        if pane then
            local read, placed = pcall(function() return pane.GetItem and pane:GetItem() end)
            if placed or not read then return true end
        end
    end
    return false
end
S.AHBusy = GameBusy

local function Resting(id, now) return live.rest[id] and now < live.rest[id] end

local function LiveRound()
    if not (FT.ahOpen and Modern()) then
        live.list = nil
        return
    end
    local list = OnScreen()
    live.list = list
    if not (list and list[1]) then
        live.head = nil
        -- nothing left to check: the game's window gets back what it showed
        -- (Update 128: not while the sniper runs - a restore a second would crowd its searches out)
        if S.dirty and not S.mode and GetTime() - (live.sentAt or 0) > 2
            and not (FT.Snipe and FT.Snipe.Running and FT.Snipe.Running()) then S.Restore() end
        return
    end
    -- (a scan, ours or Auctionator's, goes first; and the sniper's searches while it runs)
    live.blocked = FT.atrScanning or S.mode ~= nil or (FT.Snipe and FT.Snipe.Running and FT.Snipe.Running()) or false
    if live.blocked then return end
    local now = GetTime()
    if list[1] ~= live.head then live.head, live.turn, live.sentAt = list[1], 0, 0 end
    local every = (now < live.slowUntil and LIVE_SLOW) or (#list > 1 and LIVE_TURNS) or LIVE_ONE
    live.every = every
    local turn
    if live.now then -- an item just opened goes before the rest
        for k, id in ipairs(list) do
            if id == live.now and not Resting(id, now) then turn = k end
        end
        if not turn then live.now = nil end
    end
    if not turn then
        if live.sentAt + every > now then return end
        turn = live.turn % #list + 1
        for _ = 1, #list do
            if not Resting(list[turn], now) then break end
            turn = turn % #list + 1
        end
        if Resting(list[turn], now) then return end -- (all of them resting)
    end
    -- (Update 128, Jay: "make it non intrusive when they don't wanna scan and just search") your own searches come
    -- first: Wolf's checks wait until you've left the auction house alone for half a minute (your searches already
    -- bring their prices in)
    if now - (S.otherAt or 0) < S.YIELD_AFTER or GameBusy() or not CanAsk() or not S.Room("live") then return end
    local byName = live.browseFor and now - live.browseAt < 10
    if byName then return end -- (our search by name answers first)
    local id = list[turn]
    live.waiting = Ask(AH.SendSearchQuery, S.KeyFor(id), Cheapest(), false)
    live.id, live.turn, live.sentAt = id, turn, now
    if live.now == id then live.now = nil end
end

-- kept live: its prices came in the last half minute
function S.LiveOn(id)
    local at = id and live.answered[id]
    if not (at and FT.ahOpen) then return false end
    return GetTime() - at < 30
end

-- an item kept live (the green circle): when its round began and how long a round takes. 0, 0: kept live, waiting
-- for its first search. nil: not kept live.
function S.LiveTick(id)
    local list = live.list
    if not (FT.ahOpen and list and id) then return nil end
    local n = #list
    for k = 1, n do
        if list[k] == id then
            local waiting = live.blocked or live.sentAt == 0 or not live.every or list[1] ~= live.head
            if waiting then return 0, 0 end
            local round = live.every * n
            return live.sentAt + live.every * ((k - live.turn - 1) % n + 1) - round, round
        end
    end
    return nil
end

-- an item opened: its search goes now, not in its turn
function S.LiveNow(id)
    live.now = id
    if not id then live.sentAt = 0 end
    LiveRound()
end
function S.LiveState()
    local ids = {}
    for i, id in ipairs(live.list or {}) do ids[i] = tostring(id) end
    local ago = live.sentAt > 0 and string.format("%.1f", GetTime() - live.sentAt) or "-"
    return ("live %s | at the auction house %s | items %s | waiting on a scan %s | last search %s s ago | every %s s"):format(
        tostring(FT.S.liveRefresh), tostring(FT.ahOpen), table.concat(ids, ","), tostring(live.blocked), ago, tostring(live.every))
end

---------------------------------------------------------------------------
-- The router: every answer goes to whoever asked - My items, Live, a search by name, else it's yours
---------------------------------------------------------------------------
-- My items waiting on this item: its answer (true: taken)
local function ToMine(id, item, n, whole, more)
    if not (S.mode == "mine" and S.current == id and S.waiting) then return false end
    S.waiting = false
    if not whole and n < MaxRows() then -- more rows to come
        S.wantMore, S.moreKind, S.moreKey = true, more.kind, more.key
        return true
    end
    if n == 0 then
        if more.kind == "item" and S.stage == "key" then ByName() else MineDone(false) end
        return true
    end
    SaveItem(id, item, n, whole, "mine")
    MineDone(true)
    return true
end

-- (Update 128, the Snipe tab) a search the sniper sent: its answer, every listing, goes to FT.Snipe (true: taken)
local snipe = { waiting = false }
local sweep = { waiting = false }
-- (Update 129) a search of the sniper's still unanswered after 5 seconds: never answered (the timer's ones count
-- towards "needs a press")
local function Overdue(t)
    if t.waiting and GetTime() - t.sentAt >= 5 then
        t.waiting = false
        if FT.Snipe and FT.Snipe.Unanswered then FT.Snipe.Unanswered(t.pressed) end
    end
end
local function SnipeFree()
    Overdue(snipe); Overdue(sweep)
    return not (snipe.waiting or sweep.waiting)
end
-- pressed: sent from your key press (Buy, or the mouse wheel over it)
function S.SnipeAsk(id, pressed)
    if not (FT.ahOpen and Modern() and id) or not SnipeFree() then return false end
    if S.mode or live.waiting or not CanAsk() or not S.Room("snipe") then return false end
    if not Ask(AH.SendSearchQuery, S.KeyFor(id), Cheapest(), false) then return false end
    snipe.waiting, snipe.id, snipe.sentAt, snipe.pressed = true, id, GetTime(), pressed
    return true
end
-- (Update 129) an area's sweep: the cheapest price of up to 100 items in one search (the browse list's answer)
function S.SweepAsk(keys, pressed, kind)
    if not (FT.ahOpen and Modern() and AH.SearchForItemKeys and keys and keys[1]) or not SnipeFree() then return false end
    if S.mode or live.waiting or not CanAsk() or not S.Room("snipe") then return false end
    if not Ask(AH.SearchForItemKeys, keys, Cheapest()) then return false end
    sweep.waiting, sweep.sentAt, sweep.pressed, sweep.n, sweep.kind = true, GetTime(), pressed, #keys, kind
    return true
end
function S.SnipeBusy() return not SnipeFree() end
-- the sweep's answer (true: taken)
local function TakeSweep(added)
    if not sweep.waiting then return false end
    local rows = added or (AH.GetBrowseResults and AH.GetBrowseResults()) or {}
    if not added then sweep.waiting = false end
    -- each item's cheapest goes into Wolf's prices too, as a search of yours would
    local sum, now = S.NewSummary(), time()
    S.AddBrowse(sum, rows)
    for id, e in pairs(sum.items) do FT.Hist.Observe(id, e.p, e.q, nil, now, "search") end
    -- (Update 132) a group's sweep is for the prices only: the sniper's area doesn't hear it
    if sweep.kind ~= "group" and FT.Snipe and FT.Snipe.OnSweep then FT.Snipe.OnSweep(rows) end
    return true
end
local function ToSnipe(id, item, n, whole, stackable)
    if not (snipe.waiting and snipe.id == id) then return false end
    snipe.isStack = stackable
    snipe.waiting = false
    if n > 0 then
        SaveItem(id, item, n, whole, "live")
        FT.Market.Touch(id)
        FT.Fire("FT_LIVE_UPDATED", id) -- (the brain's call for it follows the price)
    elseif not snipe.isStack then
        LookUpByName(id) -- (gear: its versions by name, once; the key found is the next search's)
    end
    if FT.Snipe and FT.Snipe.OnResult then FT.Snipe.OnResult(id, item and item.rows or {}, n) end
    return true
end

-- Live waiting on this item (true: taken). Stackable goods have one key: nothing under it is none listed. Gear has a
-- key per version: nothing under this one leaves what we know, and looks it up by name (else rests two minutes).
local function ToLive(id, item, n, whole, stackable)
    if not (live.waiting and live.id == id) then return false end
    live.waiting = false
    if n > 0 then
        SaveItem(id, item, n, whole, "live")
    elseif whole and stackable then
        NoneListed(id, "live")
    else
        if S.listed and type(S.listed[id]) == "table" then S.listed[id] = true end
        if not LookUpByName(id) then live.rest[id] = GetTime() + 120 end
        return true
    end
    live.answered[id] = GetTime()
    FT.Market.Touch(id)
    FT.Fire("FT_LIVE_UPDATED", id)
    return true
end

local function OnCommodity(id)
    if not id then return end
    local item, n, whole = ReadCommodity(id)
    if ToSnipe(id, item, n, whole, true) or ToMine(id, item, n, whole, { kind = "commodity" }) or ToLive(id, item, n, whole, true) then return end
    if n > 0 then SaveItem(id, item, n, whole, "search") end
end

local function OnItemKey(key)
    if type(key) ~= "table" or not key.itemID then return end
    local id = key.itemID
    local item, n, whole = ReadItemKey(key)
    if ToSnipe(id, item, n, whole, false) or ToMine(id, item, n, whole, { kind = "item", key = key }) or ToLive(id, item, n, whole, false) then return end
    if n > 0 then SaveItem(id, item, n, whole, "search") end
end

-- the cheapest browse row of item `id` (a version of gear, by its key)
local function CheapestRowOf(id, rows)
    local best
    for _, row in ipairs(rows) do
        local k = row.itemKey
        if k and k.itemID == id and row.minPrice and row.minPrice > 0 and (not best or row.minPrice < best.minPrice) then
            best = row
        end
    end
    return best
end
function BrowseWhole() return not AH.HasFullBrowseResults or AH.HasFullBrowseResults() end

local function OnBrowse(added)
    if TakeBrowse(added) then return end
    if TakeSweep(added) then return end
    local rows = added or (AH.GetBrowseResults and AH.GetBrowseResults()) or {}
    -- Live's search by name: the cheapest version's key is searched next
    local want = live.browseFor
    if want and live.browseAt > GetTime() - 10 then
        local best = CheapestRowOf(want, rows)
        if best or BrowseWhole() then
            live.browseFor = nil
            if best then
                Learn(want, best.itemKey)
                live.rest[want], live.now, live.sentAt = nil, want, 0
            else
                live.rest[want] = GetTime() + 120
            end
        end
    end
    -- My items' search by name: the same, for the item it's on
    if S.waiting and S.mode == "mine" and S.stage == "name" then
        local best = CheapestRowOf(S.current, rows)
        if best then
            S.stage, S.exactKey = "exact", best.itemKey
            S.waiting = false
        elseif BrowseWhole() then
            S.waiting = false
            MineDone(false)
        end
        return
    end
    -- your own search: each item's lowest price
    local sum, now = S.NewSummary(), time()
    S.AddBrowse(sum, rows)
    for id, e in pairs(sum.items) do FT.Hist.Observe(id, e.p, e.q, nil, now, "search") end
end

local ROUTES = {
    COMMODITY_SEARCH_RESULTS_UPDATED = OnCommodity,
    COMMODITY_SEARCH_RESULTS_ADDED = OnCommodity,
    ITEM_SEARCH_RESULTS_UPDATED = OnItemKey,
    ITEM_SEARCH_RESULTS_ADDED = OnItemKey,
    AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = function() OnBrowse(nil) end,
    AUCTION_HOUSE_BROWSE_RESULTS_ADDED = OnBrowse,
    AUCTION_HOUSE_BROWSE_FAILURE = function()
        local browsing = S.mode == "full" and not S.deep
        if browsing then S.Stop("timeout") end
    end,
    REPLICATE_ITEM_LIST_UPDATE = function()
        if S.mode == "full" and S.deep and S.phase == "wait" then
            ReadDeep()
        elseif S.otherReplicateAt and GetTime() - S.otherReplicateAt < 300 and FT.ahOpen then
            ReadOthers() -- another addon's whole-house read, within 5 minutes of its asking
        end
    end,
    AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED = function() -- the server is busy: live slows down for two minutes
        live.slowUntil = GetTime() + 120
        live.waiting = false
        snipe.waiting, sweep.waiting = false, false
        if FT.Snipe and FT.Snipe.Dropped then FT.Snipe.Dropped() end
    end,
}
events:SetScript("OnEvent", function(_, event, ...)
    local route = ROUTES[event]
    if route then route(...) end
end)

---------------------------------------------------------------------------
-- Searches that aren't ours: yours, another addon's
---------------------------------------------------------------------------
-- what replaces the game's browse list, and the searches of yours that can be asked again
local BROWSE_KINDS = { SendBrowseQuery = true, ReplicateItems = true, RequestMoreBrowseResults = true, SearchForItemKeys = true }
local REPLAY = { SendBrowseQuery = true, SendSearchQuery = true, SearchForFavorites = true }
S.BROWSE_KINDS, S.REPLAY = BROWSE_KINDS, REPLAY

-- When a scan of ours replaced what the game's window shows (the window up, no search of yours since): your last
-- search asked again - or, with none, the game's first view (your favorites) - so the list comes back as it was.
function S.Restore()
    if not (S.dirty and FT.ahOpen and not S.mode) then return false end
    local f = AuctionHouseFrame
    if not (f and f:IsVisible()) then return false end
    if not CanAsk() then
        C_Timer.After(1, S.Restore)
        return false
    end
    local q = S.userQ
    S.dirty, S.restoring = false, true
    local ok = false
    if q then
        local fn = AH[q.name]
        if type(fn) == "function" then ok = pcall(fn, unpack(q, 1, q.n)) end
    elseif type(AH.SearchForFavorites) == "function" then
        ok = pcall(AH.SearchForFavorites, Cheapest())
    end
    S.restoring = false
    return ok
end
for _, ev in ipairs({ "FT_SCAN_DONE", "FT_SCAN_FAILED" }) do
    FT.On(ev, function() C_Timer.After(0.5, S.Restore) end)
end

-- a request to the auction house that isn't ours
local REPLACES_BROWSE = { SendBrowseQuery = true, ReplicateItems = true }
local function NotOurs(name, ...)
    if S.SEARCH_KINDS[name] then S.NoteSearch() end -- (Update 129: every search counts, whoever sent it)
    if S.sending then
        -- ours: a scan's searches, or any browse of ours, replace what the game's window shows
        if S.mode or BROWSE_KINDS[name] or name == "SendSearchQuery" then S.dirty = true end
        return
    end
    if S.restoring then return end -- (Wolf putting your list back isn't you)
    if REPLAY[name] then S.userQ, S.dirty, S.searchAt = { name = name, n = select("#", ...), ... }, false, GetTime() end
    if name == "ReplicateItems" then -- another addon's whole-house read: read when it comes, and the account's next 15 min
        S.otherReplicateAt = GetTime()
        if FT.db then FT.db.lastReplicate = time() end
    end
    S.otherAt = GetTime()
    if S.mode == "full" and S.auto then -- the check Wolf started by itself gives way to anything you do
        S.Stop("yield", true)
        return
    end
    if S.mode == "mine" then -- yours first: ours goes on a few seconds after your last
        S.pausedUntil = GetTime() + 4
        S.waiting, S.wantMore = false, false
    elseif S.mode == "full" and not S.deep and REPLACES_BROWSE[name] then
        S.Stop("other") -- the browse list we read was replaced
    end
end

-- every auction house request anyone can make, watched (each is still made as asked: a hook only listens)
local WATCHED = {
    "SendBrowseQuery", "SendSearchQuery", "SendSellSearchQuery", "SearchForFavorites", "SearchForItemKeys",
    "ReplicateItems", "RequestMoreBrowseResults", "RequestMoreCommoditySearchResults",
    "RequestMoreItemSearchResults", "PostItem", "PostCommodity", "StartCommoditiesPurchase", "PlaceBid",
    "CancelAuction",
}
local hooked = false
local function Hook()
    if hooked then return end
    if not Modern() then return end
    hooked = true
    for _, name in ipairs(WATCHED) do
        if type(AH[name]) == "function" then
            hooksecurefunc(AH, name, function(...) NotOurs(name, ...) end)
        end
    end
end

---------------------------------------------------------------------------
-- At the auction house, or away
---------------------------------------------------------------------------
local liveClock

-- Online: at the auction house whose prices are on (House.lua) - its answers read, live searches, scans. Offline:
-- away, or looking at the other house's prices while standing at this one.
function S.SetOnline(on)
    on = on and true or false
    local was = FT.ahOpen == true
    if was == on then return end
    FT.ahOpen = on
    if on then
        if not Modern() then return end
        Hook()
        for event in pairs(ROUTES) do pcall(events.RegisterEvent, events, event) end
        liveClock = liveClock or FT.Ticker(1, LiveRound)
    else
        if liveClock then
            liveClock:Cancel()
            liveClock = nil
        end
        live.id, live.head, live.list, live.waiting, live.browseFor = nil, nil, nil, false, nil
        live.rest, live.answered, live.named = {}, {}, {}
        S.userQ, S.dirty = nil, false
        if S.mode then S.Stop("closed") end
        events:UnregisterAllEvents()
    end
    FT.Fire("FT_AH_CHANGED")
end

-- What arriving checks (only when you chose it: Settings, autoScan). The full Wolf: the items Today acts on,
-- searched one by one (a dozen at most, every 10 minutes). Wolf Beta: a quick full scan when the newest prices are
-- over an hour old (once an hour at most). Either gives way to anything you do.
S.BOOK_EVERY, S.BOOK_MAX = 600, 12
function S.BookIds()
    local ids, seen = {}, {}
    local function Add(id)
        if type(id) == "number" and not seen[id] and #ids < S.BOOK_MAX then
            seen[id] = true
            ids[#ids + 1] = id
        end
    end
    local T = FT.Tabs and FT.Tabs.desk
    local ok, list = pcall(function() return T and T.list or (FT.Desk and FT.Desk.List and (FT.Desk.List())) end)
    for _, x in ipairs(ok and list or {}) do Add(x.id) end
    return ids
end

-- the items behind Today's BUY and SELL calls (6 at most)
function S.CallIds()
    local ids = {}
    local T = FT.Tabs and FT.Tabs.desk
    local ok, list = pcall(function() return T and T.list or (FT.Desk and FT.Desk.List and (FT.Desk.List())) end)
    for _, x in ipairs(ok and type(list) == "table" and list or {}) do
        local v = x.verdict or x.signal or x.kind
        if type(x.id) == "number" and (v == "BUY" or v == "SELL") then ids[#ids + 1] = x.id end
        if #ids >= 6 then break end
    end
    return ids
end

local function ArrivalCheck()
    if not FT.S.autoScan or not FT.ahOpen or S.mode == "full" then return end
    local tried = FT.db and tonumber(FT.db.freshTried) or 0
    local function Note() if FT.db then FT.db.freshTried = time() end end
    if S.BookIds then
        if FT.S.freshScan ~= false and not S.mode and time() - tried > S.BOOK_EVERY then
            local ids = S.BookIds()
            if #ids > 0 and S.StartMine(true, ids) then
                S.auto = true
                Note()
            end
        end
        return
    end
    if FT.S.freshScan ~= false and S.PriceAge() > S.ARRIVE_AFTER and time() - tried > S.ARRIVE_AFTER then
        if S.mode then S.Stop("user", true) end
        if S.StartFull(true) then
            S.auto = true
            Note()
        end
    end
end

FT.On("AUCTION_HOUSE_SHOW", function()
    local here = true
    if FT.House then here = FT.House.Online() end -- (looking at the other house's prices: offline)
    S.SetOnline(here)
    C_Timer.After(2.5, ArrivalCheck)
end)
FT.On("AUCTION_HOUSE_CLOSED", function() S.SetOnline(false) end)
-- the other house: its own keys (read from its data when asked)
FT.On("FT_HOUSE_CHANGED", function()
    S.listed, S.listedAt = nil, nil
    live.answered = {}
end)

-- the Scan button (Update 123: on the game's auction house window, UI/Extras.lua): a full scan, when you press it.
-- What "My items" or an arrival check was reading gives way to it
function S.ScanNow()
    if not FT.ahOpen or S.mode == "full" then return false end
    if S.mode then S.Stop("user", true) end
    local ok = S.StartFull(true)
    if ok then S.auto = false end
    return ok
end

---------------------------------------------------------------------------
-- The "Search on AH" buttons: Auctionator's Shopping tab when installed; else the game's search (one item) or
-- My items for a list (an item and its materials)
---------------------------------------------------------------------------
function FT.SearchItems(ids)
    local names = {}
    for _, id in ipairs(ids) do names[#names + 1] = FT.Item(id) end
    if #names > 0 and FT.Atr.Loaded() and FT.Atr.Search(names) then return true end
    if not AtTheHouse(false) then return false end
    if #ids == 1 then
        if not names[1] then return false end
        pcall(AH.SendBrowseQuery, { searchString = names[1], sorts = Cheapest(), filters = {}, itemClassFilters = {} })
        return true
    end
    return S.StartMine(false, ids)
end
