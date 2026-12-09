-- Wolf: the link to Auctionator, when it's installed (Settings > Sources can turn it off).
-- Written for Wolf (Dec 2026, the standalone rewrite).
--
-- What Auctionator sees comes into Wolf's own price history as if Wolf had scanned it: its scans (every auction:
-- order books and day candles; or its summary of every item), its searches and every price it saves. Its own
-- price database fills the days Wolf has nothing for. Auctionator's tables are read as its current versions have
-- them; anything missing (an older or newer Auctionator) is simply left alone.
local ADDON, FT = ...
local L = FT.L

local A = {}
FT.Atr = A

local CALLER = "WolfOfBootyBay" -- (how Wolf signs its searches)

-- Auctionator's own table, when it's there with its price database
local function Its()
    local atr = Auctionator
    if atr and atr.Database and type(atr.Database.db) == "table" then return atr end
    return nil
end

function A.Loaded() return Its() ~= nil end

-- there, and allowed in Settings
function A.On()
    return FT.S ~= nil and FT.S.useAuctionator ~= false and A.Loaded()
end

-- Its price database: one per faction, of your faction's auction house (it keeps nothing of Blackwater's).
-- An item's record: { m = its last lowest price, h / l = { [day] = the day's highest / lowest price }, a = { [day]
-- = how many were up } }, days as numbers in strings.
function A.DB()
    if FT.house == "neutral" or not A.On() then return nil end
    return Auctionator.Database.db
end

function A.Entry(itemID)
    local db = A.DB()
    local e = db and db[tostring(itemID)]
    return type(e) == "table" and e or nil
end

-- the newest day it has a price for
function A.LastDay(e)
    local newest = nil
    for key in pairs(e.h or {}) do
        local day = tonumber(key)
        if day and day > (newest or -math.huge) then newest = day end
    end
    return newest
end

-- its price now and how many days old
function A.Current(itemID)
    local e = A.Entry(itemID)
    local price = e and e.m
    if type(price) ~= "number" or price <= 0 then return nil end
    local newest = A.LastDay(e)
    return price, newest and FT.Day() - newest or nil
end

-- { [day] = { low, high, qty } } from fromDay on (all when nil)
function A.Daily(itemID, fromDay)
    local e = A.Entry(itemID)
    local highs = e and e.h
    if type(highs) ~= "table" then return nil end
    local out = {}
    for key, high in pairs(highs) do
        local day = tonumber(key)
        if day and type(high) == "number" and day >= (fromDay or day) then
            out[day] = { low = e.l and e.l[key] or high, high = high, qty = e.a and e.a[key] }
        end
    end
    return out
end

-- The days it scanned the whole market: days with a price for 150 items or more (a search prices a few, a scan
-- thousands). Counted again at most every five minutes, and after each of its scans.
local WHOLE_MARKET = 150
local scanDays = { at = nil }
local function ForgetScanDays() scanDays.at = nil end
function A.ScanDays()
    local db = A.DB()
    if not db then return {} end
    if scanDays.at and GetTime() - scanDays.at < 300 then return scanDays.list end
    local priced = {}
    for _, e in pairs(db) do
        for key in pairs(type(e) == "table" and type(e.h) == "table" and e.h or {}) do
            local day = tonumber(key)
            if day then priced[day] = (priced[day] or 0) + 1 end
        end
    end
    local list = {}
    for day, n in pairs(priced) do
        if n >= WHOLE_MARKET then list[#list + 1] = day end
    end
    table.sort(list)
    scanDays.list, scanDays.at = list, GetTime()
    return list
end
FT.On("FT_SCAN_DONE", function(source) if source == "auctionator" then ForgetScanDays() end end)
FT.On("FT_HOUSE_CHANGED", ForgetScanDays)

-- how many days of prices it keeps (its own setting)
function A.HistoryDays()
    local config = Auctionator and Auctionator.Config
    if not (config and config.Get and config.Options) then return nil end
    local ok, days = pcall(config.Get, config.Options.PRICE_HISTORY_DAYS)
    return ok and days or nil
end

-- One scan for both addons: Wolf's Scan button starts Auctionator's own scan when it's there (its results come to
-- Wolf through the hooks below). It has no public call for that, so its scan frames are tried by name, the quick
-- summary scan first, then the full one (every auction; once every 15 minutes). When neither has started a scan a
-- moment and a half later (a version naming them otherwise), `fallback` - Wolf's own scan - runs. False: it isn't
-- there to ask (scan yourself).
local SCAN_FRAMES = { "IncrementalScanFrameRef", "FullScanFrameRef" }
function A.StartScan(fallback)
    if not (A.On() and FT.ahOpen and FT.S.scanWithAuctionator ~= false) then return false end
    local frames = type(Auctionator.State) == "table" and Auctionator.State or {}
    local started = false
    for _, name in ipairs(SCAN_FRAMES) do
        local frame = frames[name]
        if not started and type(frame) == "table" and type(frame.InitiateScan) == "function" then
            started = pcall(frame.InitiateScan, frame)
        end
    end
    if not started then return false end
    C_Timer.After(1.5, function()
        if FT.atrScanning or FT.scanning or not fallback then return end
        FT.Debug("Auctionator's scan didn't start: ours instead")
        fallback()
    end)
    return true
end

-- a search in its Shopping tab (at the auction house)
function A.Search(terms)
    local v1 = Auctionator and Auctionator.API and Auctionator.API.v1
    local search = v1 and v1.MultiSearch
    if not search then return false end
    return (pcall(search, CALLER, terms))
end

---------------------------------------------------------------------------
-- Its scans, taken as Wolf's
---------------------------------------------------------------------------
-- An auction of its lists: a full scan's are { replicateInfo = { C_AuctionHouse.GetReplicateItemInfo() } (or
-- auctionInfo, the classic auction house), itemLink }, a search's { info = { ... }, itemLink }. Read as how many,
-- the buyout, the seller and the item.
local function Auction(entry)
    local info = entry and (entry.replicateInfo or entry.auctionInfo or entry.info)
    if not info then return nil end
    local count, buyout, seller, itemID = info[3], info[10], info[14], info[17]
    return count, buyout, seller, itemID or FT.ItemIDFromLink(entry.itemLink)
end

local function Done() FT.Fire("FT_SCAN_DONE", "auctionator") end

-- (only what it scans while you're at the auction house, and as long as it's allowed)
local function Taking() return A.On() and FT.ahOpen end

-- its full scan: every auction
function A.OnFullScan(auctions)
    FT.atrScanning = false
    if not (Taking() and type(auctions) == "table") then return Done() end
    local at = time()
    FT.Scanner.ReadList(auctions, Auction, function(read)
        FT.Scanner.SaveFull(read, at, "auctionator", function()
            FT.Print(L["Took Auctionator's full scan: no need to scan again."])
            Done()
        end)
    end)
end

-- its summary scan (the modern auction house's default): the list of every item
function A.OnSummaryScan(items)
    FT.atrScanning = false
    if not (Taking() and type(items) == "table" and items[1]) then return Done() end
    local summary = FT.Scanner.NewSummary()
    FT.Scanner.AddBrowse(summary, items)
    FT.Scanner.SaveSummary(summary, time(), "auctionator", function()
        -- (it counts each version of an item - each item level, each "of the Bear" - and Wolf each item)
        FT.Print(string.format(L["Took Auctionator's scan: %s items (%s with every gear version), no need to scan again."],
            FT.Num(summary.count), FT.Num(#items)))
        Done()
    end)
end

-- a search of its: what it found
function A.OnSearchResults(auctions)
    if not (Taking() and type(auctions) == "table" and auctions[1]) then return end
    local at = time()
    FT.Scanner.ReadList(auctions, Auction, function(read) FT.Scanner.Ingest(read, at, "auctionator") end)
end

-- when it last scanned the whole auction house (it saves that: AUCTIONATOR_SAVEDVARS.TimeOfLastBrowseScan)
function A.LastScanTime()
    if not A.On() then return nil end
    local saved = AUCTIONATOR_SAVEDVARS
    local at = type(saved) == "table" and tonumber(saved.TimeOfLastBrowseScan) or nil
    if at and at > 0 and at <= time() + 60 then return at end
    return nil
end

-- Its last scan, taken as Wolf's: every item priced that day (its price, how many were up). By itself at login
-- when it's newer than Wolf's, and when you click the AH chip. Its database is in the game already (no file to
-- read, nothing to do at the auction house). The items taken, or nil.
function A.TakeLatest(asked)
    local at, db = A.LastScanTime(), A.DB()
    if not (at and db) or FT.Hist.HasScan(at) then return nil end
    local ours = FT.Hist.LastScan("full")
    if ours and ours >= at and not asked then return nil end
    local day = tostring(FT.Day(at))
    local summary = FT.Scanner.NewSummary()
    for key, e in pairs(db) do
        local id = tonumber(key)
        local priced = id and type(e) == "table" and type(e.m) == "number" and e.m > 0 and type(e.h) == "table" and e.h[day]
        if priced then
            local up = type(e.a) == "table" and tonumber(e.a[day]) or 1
            summary.items[id] = { p = e.m, q = math.max(1, up or 1) }
            summary.count = summary.count + 1
        end
    end
    if summary.count < 100 then return nil end -- (a search of its, not a scan of the market)
    FT.Scanner.SaveSummary(summary, at, "auctionator", function(items)
        FT.Print(string.format(L["Took Auctionator's last scan (%s): %s items."], FT.Ago(at), FT.Num(items)))
        Done()
    end)
    return summary.count
end

---------------------------------------------------------------------------
-- Listening to it (set up once; Settings decide whether what's heard is taken)
---------------------------------------------------------------------------
-- its scans' events: { Auctionator.FullScan.Events, Auctionator.IncrementalScan.Events } as they are
local function ScanEvents()
    local full = Auctionator.FullScan and Auctionator.FullScan.Events
    local summary = Auctionator.IncrementalScan and Auctionator.IncrementalScan.Events
    return type(full) == "table" and full or {}, type(summary) == "table" and summary or {}
end

local listener = {}
function listener:ReceiveEvent(event, ...)
    local full, summary = ScanEvents()
    if event == full.ScanStart or event == summary.ScanStart then
        FT.atrScanning = true
        FT.Fire("FT_SCAN_START", "auctionator")
    elseif event == full.ScanComplete then
        A.OnFullScan(...)
    elseif event == summary.ScanComplete then
        A.OnSummaryScan(...)
    elseif event == full.ScanFailed or event == summary.ScanFailed then
        FT.atrScanning = false
        FT.Fire("FT_SCAN_FAILED", "auctionator")
    end
end

local hooked = false
function A.TryHook()
    if hooked then return true end
    local atr = Its()
    if not atr then return false end
    hooked = true
    -- a price it saves outside a scan (its Shopping and Selling tabs; a scan is read whole)
    hooksecurefunc(atr.Database, "SetPrice", function(_, key, price, available)
        if Taking() and not FT.atrScanning then FT.Hist.Observe(key, price, available, nil, time(), "auctionator") end
    end)
    local bus = atr.EventBus
    if bus and bus.Register then
        local events = {}
        for _, set in ipairs({ ScanEvents() }) do
            for _, which in ipairs({ "ScanStart", "ScanComplete", "ScanFailed" }) do
                events[#events + 1] = set[which]
            end
        end
        if events[1] then pcall(bus.Register, bus, listener, events) end
    end
    local search = atr.Search
    if search and type(search.GroupResultsForDB) == "function" then
        hooksecurefunc(search, "GroupResultsForDB", function(results) A.OnSearchResults(results) end)
    end
    FT.Debug("Auctionator hooked")
    FT.Fire("FT_SOURCES_CHANGED")
    return true
end

FT.On("FT_READY", function()
    -- it scanned since Wolf last looked (with Wolf off, or before it was installed): take that
    C_Timer.After(1, function() if not FT.ahOpen then A.TakeLatest(false) end end)
    if A.TryHook() then return end
    -- (it may load later: a try a second, for half a minute)
    local tries, ticker = 0, nil
    ticker = FT.Ticker(1, function()
        tries = tries + 1
        if A.TryHook() or tries >= 30 then ticker:Cancel() end
    end)
end)
FT.On("AUCTION_HOUSE_SHOW", function() A.TryHook() end)
FT.On("AUCTION_HOUSE_CLOSED", function() FT.atrScanning = false end)

---------------------------------------------------------------------------
-- (Update 109) Wolf's prices for other addons
-- WolfAPI (always): WolfAPI.GetPrice(item), .GetUsualPrice(item), .GetSalesPerDay(item), .GetData(item) - item: an
-- item ID or link; prices in copper, nil when Wolf doesn't know.
-- And, only when Auctionator isn't installed, a narrow stand-in for its price lookup (Auctionator.API.v1's
-- GetAuctionPriceByItemID/Link, GetVendorPriceByItemID/Link, GetAuctionAgeByItemID/Link, IsAuctionDataExactByItemID/
-- Link, RegisterForDBUpdate): the addons that ask Auctionator for a price (crafting helpers, loot appraisers) get
-- Wolf's, so Auctionator isn't needed just for that. Nothing else of Auctionator is pretended (no shopping lists, no
-- searches), and Wolf never reads its own stand-in as Auctionator (FT.Atr needs Auctionator's database).
-- Settings > General "Share Wolf's prices with other addons" (off: no stand-in from the next login).
---------------------------------------------------------------------------
local function ID(item)
    if type(item) == "number" then return item end
    if type(item) == "string" then return tonumber(item:match("item:(%d+)")) or tonumber(item) end
end
local function Safe(fn) return function(...) local ok, a, b = pcall(fn, ...) if ok then return a, b end end end

local API = {
    version = 1,
    GetPrice = Safe(function(item) local id = ID(item) return id and FT.Price(id) or nil end),
    GetUsualPrice = Safe(function(item)
        local id = ID(item)
        local s = id and FT.An and FT.An.Stats(id)
        return s and s.avg and math.floor(s.avg) or nil
    end),
    GetSalesPerDay = Safe(function(item)
        local id = ID(item)
        local r = id and FT.Sales and FT.Sales.Rate(id)
        return r and r.perDay or nil
    end),
    GetData = Safe(function(item)
        local id = ID(item)
        if not id then return nil end
        local s = FT.An and FT.An.Stats(id) or {}
        local c = FT.Call and FT.Call(id)
        local r = FT.Sales and FT.Sales.Rate(id)
        return { price = FT.Price(id), usual = s.avg and math.floor(s.avg) or nil, perDay = r and r.perDay or nil,
            listed = s.listed, call = c and FT.Verdict and FT.Verdict(c.kind) or nil }
    end),
}
WolfAPI = API

local STAND_IN = {}
local updates = {}
local v1 = {
    GetAuctionPriceByItemID = function(_, id) return API.GetPrice(id) end,
    GetAuctionPriceByItemLink = function(_, link) return API.GetPrice(link) end,
    GetVendorPriceByItemID = Safe(function(_, id) return FT.VendorSell and FT.VendorSell(id) or nil end),
    GetVendorPriceByItemLink = Safe(function(_, link) local id = ID(link) return id and FT.VendorSell and FT.VendorSell(id) or nil end),
    GetAuctionAgeByItemID = Safe(function(_, id)
        local p, t = FT.Price(ID(id))
        return p and t and math.floor(math.max(0, time() - t) / 86400) or nil
    end),
    IsAuctionDataExactByItemID = function() return true end,
    IsAuctionDataExactByItemLink = function() return true end,
    RegisterForDBUpdate = function(caller, fn) if type(fn) == "function" then updates[#updates + 1] = fn end end,
}
v1.GetAuctionAgeByItemLink = function(c, link) return v1.GetAuctionAgeByItemID(c, ID(link)) end
-- (A.Loaded: Auctionator's database, which the stand-in hasn't - Wolf can tell them apart)
A.STAND_IN, A.StandInV1 = STAND_IN, v1
if Auctionator == nil then
    Auctionator = { API = { v1 = v1 }, WolfStandIn = STAND_IN }
end
function A.StandingIn() return type(Auctionator) == "table" and Auctionator.WolfStandIn == STAND_IN end
-- switched off in Settings: gone at login (it was made before Wolf's settings were read)
FT.On("PLAYER_LOGIN", function()
    if A.StandingIn() and FT.S and FT.S.shareAPI == false then Auctionator = nil end
end)
-- new prices: the addons that asked hear it
for _, ev in ipairs({ "FT_MARKET_READY", "FT_SCAN_DONE" }) do
    FT.On(ev, function()
        if not A.StandingIn() then return end
        for _, fn in ipairs(updates) do pcall(fn) end
    end)
end
