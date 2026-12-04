-- Wolf: core (saved data, events, formatting helpers, slash commands)
local ADDON, FT = ...
local L = FT.L

-- The version being released: a copy straight from the repository (not packaged) has no version in its TOC yet
-- (the packager puts the tag there) and shows this one. Set it with every release.
local RELEASE = "v0.89"
-- (Update 85.4, Jay) the hotfix of this update: shown after its number ("Update 85.4"), so you can tell which one you
-- have. Set it with every hotfix, back to 0 with a new update
local HOTFIX = 14
FT.HOTFIX = HOTFIX
-- (v0.64) Wolf Lite, the CurseForge build: prices and a taste of the tools (the release robot sets this in that zip
-- only, and leaves the farm study out of it). The full Wolf comes with the prices companion.
local LITE = false
FT.LITE = LITE
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
FT.VERSION = (GetMeta and GetMeta(ADDON, "Version")) or RELEASE
if FT.VERSION == "" or FT.VERSION:find("@", 1, true) then FT.VERSION = RELEASE end
-- (v0.58) a release build has its full version in the code too (the release robot writes it): after the prices
-- companion updates Wolf, a /reload runs the new code while the game still has the old TOC's version
if RELEASE:match("^v%d+%.%d+%.%d+$") then FT.VERSION = RELEASE:sub(2) end
FT.VERSION_TEXT = FT.VERSION:match("^%d") and ("v" .. FT.VERSION) or FT.VERSION
-- (Update 69) what people see: "Update 69" (the version's middle number), not "0.69.202611290753"
function FT.UpdateName(v)
    local mi = tostring(v or ""):match("^v?%d+%.(%d+)")
    return mi and ("Update " .. tonumber(mi)) or tostring(v or "?")
end
FT.VERSION_NAME = FT.UpdateName(FT.VERSION) .. (HOTFIX > 0 and ("." .. HOTFIX) or "")
FT.MEDIA = "Interface\\AddOns\\" .. ADDON .. "\\media\\"
-- Wolf's logo: the game's black wolf icon, brightened and its border trimmed so it reads at minimap size (v0.54)
FT.LOGO = FT.MEDIA .. "logo"
FT.URL_SUPPORT = "https://github.com/thewoolfi/ForeverTrading"
FT.URL_GITHUB = "https://github.com/PetcoWoW/ForeverTrading"
FT.URL_CURSEFORGE = "https://www.curseforge.com/wow/addons/wolf-ah-stock-market"

---------------------------------------------------------------------------
-- Events: game events and our own ("FT_*") share one dispatcher
---------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
-- (Update 69) Wolf's own error log: every error Wolf catches (an event's handler, a background job, a page) is
-- kept - the last 30, each with how many times and when last - then goes to the game's error handler as before.
-- /wolf errors shows them.
local errBuffer = {}
-- (Update 85.4) an error that repeats reaches the game's error handler (BugSack, the error sound) only its first two
-- times a session, and no more than five errors a minute in all: a friend's game was flooded by one error firing
-- over and over. Every one is still counted in Wolf's own log (/wolf errors).
local forwarded, minuteAt, minuteN = {}, 0, 0
function FT.Error(err)
    local msg = tostring(err or "?"):sub(1, 300)
    local log = FT.db and FT.db.errors
    if FT.db and type(log) ~= "table" then log = {}; FT.db.errors = log end
    if not log then log = errBuffer end
    local found
    for _, e in ipairs(log) do if e.msg == msg then found = e break end end
    if found then
        found.n, found.t = found.n + 1, time()
    else
        table.insert(log, 1, { msg = msg, n = 1, t = time(), first = time(), ver = FT.VERSION })
        while #log > 30 do table.remove(log) end
    end
    local now = GetTime and GetTime() or 0
    if now - minuteAt > 60 then minuteAt, minuteN = now, 0 end
    forwarded[msg] = (forwarded[msg] or 0) + 1
    if forwarded[msg] > 2 or minuteN >= 5 then return end
    minuteN = minuteN + 1
    geterrorhandler()(err)
end

-- (Update 85.4) a repeating task that can't snowball: a ticker whose work errors three times in a row stops (its
-- error logged), instead of erroring every tick for the rest of the session
function FT.Ticker(seconds, fn, iterations)
    local ticker, bad
    bad = 0
    ticker = C_Timer.NewTicker(seconds, function(self)
        local ok, err = pcall(fn, self)
        if ok then bad = 0 return end
        bad = bad + 1
        FT.Error(err)
        if bad >= 3 and ticker then ticker:Cancel() end
    end, iterations)
    return ticker
end
-- the same for a frame's OnUpdate (or any script that runs again and again): after three errors it does nothing
function FT.Safe(fn)
    local bad = 0
    return function(...)
        if bad >= 3 then return end
        local ok, err = pcall(fn, ...)
        if not ok then
            bad = bad + 1
            FT.Error(err)
        end
    end
end
function FT.ErrorReport()
    local log = (FT.db and FT.db.errors) or errBuffer
    if #log == 0 then FT.Print(FT.L["No errors logged. Good."]) return end
    FT.Print(string.format(FT.L["Wolf's last %d errors (newest first) - /wolf errors clear empties the list:"], #log))
    for i = 1, math.min(#log, 10) do
        local e = log[i]
        FT.Print(FT.C("dim", string.format("%s x%d, %s: ", e.ver or "?", e.n, FT.Ago and FT.Ago(e.t) or "")) .. e.msg)
    end
end

local handlers = {}

function FT.On(event, fn)
    if not handlers[event] then
        handlers[event] = {}
        if not event:find("^FT_") then
            -- an event this client doesn't know must not break the addon
            pcall(eventFrame.RegisterEvent, eventFrame, event)
        end
    end
    table.insert(handlers[event], fn)
end

-- (Update 85.4) a handler that keeps erroring (ten times) is switched off for the session: one broken piece can't
-- keep firing on every bag update or chat message
local handlerBad = {}
function FT.Fire(event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local h = list[i]
        if (handlerBad[h] or 0) < 10 then
            local ok, err = pcall(h, ...)
            if not ok then
                handlerBad[h] = (handlerBad[h] or 0) + 1
                FT.Error(err)
            end
        end
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...) FT.Fire(event, ...) end)

-- Run fn once, `delay` seconds after the last call with the same key. One timer per key, however
-- often it is called (a full scan saves thousands of prices in a few frames).
local pending = {}
function FT.Debounce(key, delay, fn)
    local due = GetTime() + delay
    local p = pending[key]
    if p then
        p.due, p.fn = due, fn
        return
    end
    p = { due = due, fn = fn }
    pending[key] = p
    local function Check()
        local left = p.due - GetTime()
        if left > 0.01 then
            C_Timer.After(left, Check)
            return
        end
        pending[key] = nil
        -- what it cost, for /wolf perf (a task done all at once shows as one long frame)
        local t0 = debugprofilestop and debugprofilestop()
        local ok, err = pcall(p.fn)
        if not ok then FT.Error(err) end
        if t0 and FT.PerfNote then
            local ms = debugprofilestop() - t0
            FT.PerfNote("delayed:" .. tostring(key), 1, ms, 1, ms, ms / 1000)
        end
    end
    C_Timer.After(delay, Check)
end

---------------------------------------------------------------------------
-- Long jobs, a little each frame - and what they cost (/wolf perf)
---------------------------------------------------------------------------
-- a job works this many milliseconds of a frame (fewer in a fight): smooth on a slow computer, quick on a fast one
local FRAME_MS, FIGHT_MS = 4, 2 -- of a 16 ms frame (60 fps): a quarter, so loading in stays smooth
local clock = debugprofilestop
FT.Clock = clock
FT.perf = {} -- name -> its last run: { n, ms (work), frames, worst (the longest frame), wall (seconds), at, runs }

function FT.PerfNote(name, n, ms, frames, worst, wall)
    local p = FT.perf[name] or { runs = 0 }
    FT.perf[name] = p
    p.n, p.ms, p.frames, p.worst, p.wall, p.at = n, ms, frames or 1, worst or ms, wall or ms / 1000, time()
    p.runs = p.runs + 1
end

-- step(i) for i = 1..n, as many as fit in each frame's share; done() at the end. A step returning false stops the
-- job (done isn't called). The job: job:Cancel().
-- budget: ms per frame for a job nobody waits on (the lists made ahead: deals, crafts) - lighter on the frame rate
function FT.Job(name, n, step, done, budget)
    local job = {}
    local i, spent, frames, worst, began = 1, 0, 0, 0, GetTime()
    local ticker
    local errs = 0
    ticker = C_Timer.NewTicker(0, function()
        local t0 = clock()
        local stop = t0 + math.min(budget or FRAME_MS, (InCombatLockdown and InCombatLockdown()) and FIGHT_MS or FRAME_MS)
        while i <= n do
            -- (Update 85.4) a step that errors is skipped (it was retried every frame, forever: the same item failing
            -- 60 times a second); ten errors end the job
            local ok, r = pcall(step, i)
            if not ok then
                errs = errs + 1
                FT.Error(r)
                if errs >= 10 then
                    ticker:Cancel()
                    if done then pcall(done) end
                    return
                end
            elseif r == false then
                ticker:Cancel()
                return
            end
            i = i + 1
            if clock() >= stop then break end
        end
        local d = clock() - t0
        spent, frames = spent + d, frames + 1
        if d > worst then worst = d end
        if i > n then
            ticker:Cancel()
            FT.PerfNote(name, n, spent, frames, worst, GetTime() - began)
            if done then
                local ok, err = pcall(done)
                if not ok then FT.Error(err) end
            end
        end
    end)
    function job.Cancel() ticker:Cancel() end
    -- how far it is: done, of
    function job.Progress() return math.min(i - 1, n), n end
    return job
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
FT.DEFAULTS = {
    tickerMove = false,
    rightClickWatch = false,
    farmTips = true,        -- a raw material for your level selling well: one line in chat with where to farm it
    watchLive = true,       -- at the auction house: the watchlist searched live, a deal on one said in chat -- the Market list's right-click: on, it watches / unwatches; off, the watchlist menu     -- the ticker keeps moving under the mouse (off: it stops so the item is easy to click)
    look = "classic",       -- classic (the game's own auction house look) / dark (the exchange terminal), after a reload
    words = "plain",        -- plain (Plain English) / trader (the trader terms), after a reload
    useFeed = true,         -- the price feed shipped with the addon (Sources/Feed.lua)
    scanWithAuctionator = true, -- Full scan runs Auctionator's scan when it's installed (one scan feeds both)
    holdTrends = true,      -- a steady climb is held (HODL / sell half) rather than sold the day it's above average
    net = true,             -- the Wolf network: live prices, sales, farm rates and deal calls with guild and group
    netDeals = true,        -- deal calls of other Wolf users in chat
    shareUsage = true,      -- (Update 69) page counts, no names, to the guild's Wolfs once a day
    meme = false,           -- the meme layer (off since v0.42: the six verdicts): TO THE MOON / RUG PULL banners, whale alerts, APE IN
    simple = true,          -- Simple view: the key numbers only, one clean chart (after a reload)
    showCraft = false,      -- the Craft tab (after a reload)
    chartStyle = "simple",  -- simple (one line, green/red) / pro (candles, averages, the second chart)
    useAuctionator = true,  -- its scans and searches go into our history; days we don't have come from it
    liveRefresh = true,     -- the item you have open is searched again every few seconds at the auction house
    shareAuto = false,      -- prices older than an hour: ask guild and group for fresher ones (off: the hourly API covers it)
    shareSend = true,       -- give our fresh scan to guild and group members who ask
    -- (89.9, Jay: "make it so it doesn't automatically scan in the auction house, the player can choose like
    -- Auctionator") off: Wolf reads the auction house only when you press Scan. On: the arrival check (freshScan),
    -- the open item's live price (liveRefresh) and Flip's read once a minute (flipSnipe), as before 89.9
    autoScan = false,
    flipSnipe = true,       -- (Update 89) Wolf Flip's sniper, while Flip is open at the auction house
    flipShare = 50,         -- (Update 89) Flip's one setting: the share of your gold flipping may tie up
    freshScan = true,       -- (Update 79) a quick full scan at the auction house when prices are over an hour old (79.1)
    deepFull = false,       -- full scan reads every auction (ReplicateItems, once every 15 minutes)
    scanPages = 2,          -- pages (50 auctions each, cheapest first) read per item in "my items"
    keepDaily = 90,         -- days of day candles kept
    ahCut = true,           -- the auction house's cut taken off profits (FT.Cut: as its letters say it is)
    cheapestWay = true,     -- a material you can craft cheaper counts at its craft cost
    minProfit = 2000,       -- copper: below this a craft is not a "CRAFT" signal
    dealBelow = 30,         -- percent under the fair price that makes a lot a resale deal
    dealMin = 2000,         -- copper: deals that bring less aren't shown
    undercutAlert = true,   -- at the auction house: a line in chat when an auction of yours is undercut
    spikeGuard = true,      -- a price blown up by a buyout (few lots far above the fair price) isn't counted on
    spikeAbove = 50,        -- percent above the fair price that counts as a jump (a buyout)
    fallBelow = 20,         -- percent below the fair price that counts as falling fast (crafts get RISKY)
    floodAbove = 50,        -- percent more listed (or more sellers) than usual that counts as a flooded market
    minMargin = 10,         -- percent
    sellAbove = 10,         -- percent above the average price -> SELL
    buyBelow = 15,          -- percent below the average price -> BUY
    avgDays = 14,           -- days in the average price
    tooltip = true,
    versionCheck = true,    -- tell guild and group which version we have, hear about newer ones
    minimap = true,
    minimapAngle = 205,
    showAdvanced = false,
    realmType = "auto",     -- your realm's ruleset for Blizzard's prices: auto, pvp, normal, roleplay, roleplay-pvp
    sessionPanel = true,    -- the session panel on screen while a session runs
    autoSession = true,     -- (v0.57) a session starts by itself at your first gather or loot out of town
    autoLoad = false,       -- (v0.57) newer prices waiting: load them by itself when the auction house opens
    eyeChat = true,         -- the wolf's notes in chat: after login and after the auction house, your moves (FT.Eye)
    recap = true,           -- (before v0.25: the login line, now the Eye's)
    sellPing = true,        -- a line when something you own has a good day to sell (once a day each)   -- Settings: every section (off: the basics, alerts and About)
    alertPopup = false,     -- alerts as pop-ups on screen (off: a line in chat, nothing to dismiss)
    alertSound = true,
    alertChat = true,
    trackAll = false,       -- intraday history for every item (more memory)
    keepDays = 45,
    maxSnaps = 240,
    scale = 1.1,
    windowSize = "min",     -- (v0.52) compact by default; standard and full screen in Settings
    font = "game",          -- game (Friz Quadrata, wide) / condensed (Sofia Sans Condensed), after a reload
    textSize = 1,           -- added to every text's size: 0 normal, 1 large, 2 larger (after a reload)
    ticker = false,         -- (Update 74) off: nothing moves that you didn't ask for (Settings turns it on)
    ahButton = true,
    replaceAH = false,      -- talking to an auctioneer opens Wolf in place of the game's window
    sellDuration = 2,       -- posting: 1 short, 2 medium, 3 long (WoW Forever: 2, 8, 24 hours)
    ahBudget = 25,
    dockAH = true,
    buySize = 50,           -- (Update 79) the auction house tab's buys: % of what Wolf would buy (25/50/75/100)          -- (Update 78) Wolf's window beside the auction house while you're there          -- (Update 78) the auction house tab: the most one visit spends, % of the gold you came with
    chartTF = "1D",
    chartRange = "30D",     -- the simple chart: 7D, 30D or 90D
    showMA = false,
}

local function Fill(t, defaults)
    for k, v in pairs(defaults) do
        if t[k] == nil then
            t[k] = v
        end
    end
end

-- One server of WoW Forever has numbered realms that are layers of it ("CAMWOW EU5 Realm 8 PvP"):
-- they share the auction house, so their data is kept together under "eu-pvp" (the same key
-- Mastercraft uses for its price book).
local SERVER_KINDS = {
    [""] = "normal", pve = "normal", normal = "normal", pvp = "pvp", rp = "roleplay", roleplay = "roleplay",
    ["rp-pvp"] = "roleplay-pvp", rppvp = "roleplay-pvp", ["roleplay-pvp"] = "roleplay-pvp",
    hc = "hardcore", hardcore = "hardcore",
}
local SERVER_REGIONS = { EU = "eu", US = "us", NA = "us", KR = "kr", TW = "tw", CN = "cn" }
function FT.ServerOf(realm)
    if type(realm) ~= "string" or realm == "" then return "?" end
    local init = 1
    while true do
        local s, _, region, kind = realm:find("%f[%a](%a%a)%d*%s+[Rr]ealm%s+%d+%s*(.-)%s*$", init)
        if not s then return realm end
        local r = SERVER_REGIONS[region:upper()]
        if r then
            kind = kind:lower():gsub("[^%w]+", "-"):gsub("^%-+", ""):gsub("%-+$", "")
            kind = SERVER_KINDS[kind] or kind
            return r .. "-" .. kind
        end
        init = s + 1
    end
end

-- (Update 71.1) the server's number in a character's GUID ("Player-6926-004E3BDF": 6926) - the one thing about a
-- character's realm WoW Forever never gets wrong
local function RealmID(guid)
    return type(guid) == "string" and tonumber(guid:match("^Player%-(%d+)%-")) or nil
end
FT.RealmID = RealmID

-- the realm's name (nil: none yet). (Update 71.1) Only GetRealmName(), and the name it gave before on this server:
-- the other ways of asking gave a character's own name at some log-ins on Forever ("Petco", "Greenfield"), and
-- Wolf filed alts under realms that don't exist
function FT.RealmName()
    local r = GetRealmName and GetRealmName()
    local rid = RealmID(UnitGUID and UnitGUID("player"))
    if type(r) == "string" and r ~= "" then
        if rid and FT.db then
            FT.db.realmByID = type(FT.db.realmByID) == "table" and FT.db.realmByID or {}
            FT.db.realmByID[rid] = r
        end
        return r
    end
    return rid and FT.db and type(FT.db.realmByID) == "table" and FT.db.realmByID[rid] or nil
end

-- the pile of data your side of this server keeps (FT.db.realms[key]). (Update 71.1) Decided once per server and
-- faction (by the GUID's server number) and kept: the pile your characters there already use (the highest level
-- one's), else the realm's name. A realm name that comes out different at a log-in no longer starts a new pile.
function FT.SideKey()
    local faction = tostring(UnitFactionGroup and UnitFactionGroup("player") or "?")
    local rid = RealmID(UnitGUID and UnitGUID("player"))
    local k = rid and (rid .. "-" .. faction)
    local home = FT.db and type(FT.db.homeSide) == "table" and FT.db.homeSide or nil
    if k and home and home[k] then return home[k] end
    local side
    if k and FT.db and type(FT.db.chars) == "table" then
        local bestLv
        for guid, c in pairs(FT.db.chars) do
            local s = c.side
            if RealmID(guid) == rid and type(s) == "string" and s:sub(1, 2) ~= "?-" and s:match("%-(%a+)$") == faction then
                local lv = tonumber(c.level) or 0
                if not side or lv > bestLv then side, bestLv = s, lv end
            end
        end
    end
    side = side or (FT.ServerOf(FT.RealmName() or "?") .. "-" .. faction)
    if k and FT.db and side:sub(1, 2) ~= "?-" then
        FT.db.homeSide = home or {}
        FT.db.homeSide[k] = side
    end
    return side
end

-- the data key of an auction house: your faction's is the server and side (as always); Blackwater, the neutral
-- one, is shared by both factions
function FT.HouseKey(house)
    if house == "neutral" then return FT.ServerOf(FT.RealmName() or "?") .. "-Neutral" end
    return FT.sideKey or FT.SideKey()
end

local function Realm(key)
    local realms = FT.db.realms
    local r = realms[key]
    if not r then
        r = {}
        realms[key] = r
    end
    r.snaps = r.snaps or {}
    r.books = r.books or {}
    r.scans = r.scans or {}
    r.days = r.days or {}
    r.today = r.today or {}
    r.meta = r.meta or {}
    return r
end

-- Data of the auction house on (snapshots, order books, scan log, sales): your faction's or Blackwater (House.lua)
function FT.R()
    return Realm(FT.houseKey or FT.sideKey or FT.SideKey())
end

-- Data of this server and side whichever the auction house (the deals journal, the craft queue, users met)
function FT.Side()
    return Realm(FT.sideKey or FT.SideKey())
end

local function InitDB()
    FT.freshInstall = WolfOfBootyBayDB == nil
    WolfOfBootyBayDB = WolfOfBootyBayDB or {}
    local db = WolfOfBootyBayDB
    db.settings = db.settings or {}
    Fill(db.settings, FT.DEFAULTS)
    db.realms = db.realms or {}
    db.watch = db.watch or {}
    db.viewed = db.viewed or {}
    db.recipes = db.recipes or {}
    db.chars = db.chars or {}
    db.inv = db.inv or {}
    db.vendor = db.vendor or {}
    db.frame = db.frame or {}
    -- (v0.51) saved data nothing reads any more: the old Radar's self-check
    db.radar = nil
    -- (v0.52) and the item window's places
    db.detailFrame, db.detailFrames = nil, nil
    -- 1.1: price charts are one line; the moving averages start switched off
    if (db.version or 1) < 2 then
        db.settings.showMA = false
        db.settings.chartType = nil
    end
    -- 1.2: "my items" reads the cheapest 100 auctions per item (was 250): a faster scan
    if (db.version or 1) < 3 and db.settings.scanPages == 5 then db.settings.scanPages = 2 end
    -- 1.3: "my items" only when you press it (it takes minutes)
    db.settings.autoMine = nil
    -- 1.4: the full scan at the auction house only when you press it (the setting starts switched off again)
    if (db.version or 1) < 5 then db.settings.autoFull = false end
    -- 0.42 (6): the six verdicts; meme words only when switched on (they used to start on); the simple chart only
    if (db.version or 1) < 6 then
        db.settings.meme = false
        db.settings.chartStyle = "simple"
        db.settings.showMA = false
        if db.settings.chartTF == "1H" or db.settings.chartTF == "4H" then db.settings.chartTF = "1D" end
    end
    -- (Update 74) the ticker goes off once for everyone (the UI study: motion nobody acts on); Settings turns it on
    if not db.tickerOff74 then db.settings.ticker, db.tickerOff74 = false, true end
    -- (Update 76) "normal" is last week's typical price now: the buy rules' old records were graded on the old
    -- normal, so they start again
    if not db.score76 then
        if type(db.score) == "table" then
            for _, rule in ipairs({ "buy", "buydump", "buyflip", "buyclimb", "buyday", "buyback", "buysupply", "buyfalls", "buyslide" }) do db.score[rule] = nil end
        end
        db.score76 = true
    end
    db.version = 6
    FT.db = db
    FT.S = db.settings
end

-- the words the window uses: "plain" (Plain English, the default) or "trader" (the trader terms)
function FT.Words()
    return FT.S and FT.S.words or "plain"
end

---------------------------------------------------------------------------
-- Formatting
---------------------------------------------------------------------------
FT.HEX = {
    text = "eaecef", muted = "848e9c", dim = "5e6673", up = "0ecb81", down = "f6465d",
    accent = "f0b90b", blue = "3b82f6", purple = "a78bfa", orange = "ff9a2e", teal = "2ec7c2", gold = "e8b923", silver = "c0c6cc", copper = "d9894a",
}

function FT.C(hex, s)
    return "|cff" .. (FT.HEX[hex] or hex) .. tostring(s) .. "|r"
end

-- the game's own coin icons, as tall as the text around them
local function Coin(kind)
    return "|TInterface\\MoneyFrame\\UI-" .. kind .. "Icon:0:0:1:0|t"
end
FT.COIN = { gold = Coin("Gold"), silver = Coin("Silver"), copper = Coin("Copper") }
local G_SUFFIX = FT.COIN.gold
local S_SUFFIX = FT.COIN.silver
local C_SUFFIX = FT.COIN.copper

-- where a price came from, for people
function FT.SourceName(source)
    local names = { full = L["your AH scan"], mine = L["My items"], auctionator = L["Auctionator scan"], feed = L["Blizzard API"],
        history = L["saved prices"], live = L["live search"], peer = L["exchange"] }
    return names[source] or L["scan"]
end

-- the same, short, for a tooltip's price: "API 1h", "your scan 12m", "Auctionator 2d" (so ours can't be taken
-- for Auctionator's own line under it)
local SHORT_SOURCE = { feed = "API", full = "your scan", mine = "your scan", live = "your scan", auctionator = "Auctionator",
    history = "saved", peer = "shared" }
function FT.PriceTag(source, t)
    local name = L[SHORT_SOURCE[source] or "scan"]
    if not t then return name end
    local d = math.max(0, time() - t)
    local age = (d < 3600 and math.floor(d / 60) .. "m") or (d < 86400 and math.floor(d / 3600) .. "h") or (math.floor(d / 86400) .. "d")
    return name .. " " .. age, name, age
end

-- where an item's price is from and when, the same words everywhere: "Blizzard API, 3:05 pm (1h ago)"
function FT.PriceFrom(itemID)
    local p, t, source = FT.Price(itemID)
    if not p then
        local v = FT.VendorSell and FT.VendorSell(itemID)
        return v and v > 0 and L["a vendor's price (not on the auction house)"] or L["no price yet"]
    end
    if not t then return FT.SourceName(source) end
    return string.format("%s, %s (%s)", FT.SourceName(source), FT.TimeOfDay(t), FT.Ago(t))
end

function FT.Thousands(n)
    local s = tostring(math.floor(n))
    local out, k = s, 0
    repeat
        out, k = out:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
    until k == 0
    return out
end

-- copper -> "42g 12s 30c"; mode "short": at most two units ("42g 12s", "1,204g")
function FT.Money(c, mode)
    if c == nil then return "|cff5e6673—|r" end
    local neg = c < 0
    c = math.floor(math.abs(c) + 0.5)
    local g = math.floor(c / 10000)
    local s = math.floor((c % 10000) / 100)
    local cp = c % 100
    local out
    if mode == "gold" and g >= 1 then
        out = FT.Thousands(math.floor(c / 10000 + 0.5)) .. G_SUFFIX
    elseif mode == "short" or mode == "gold" then
        if g >= 1000 then
            out = FT.Thousands(g) .. G_SUFFIX
        elseif g >= 1 then
            out = g .. G_SUFFIX .. (s > 0 and (" " .. s .. S_SUFFIX) or "")
        elseif s >= 1 then
            out = s .. S_SUFFIX .. (cp > 0 and (" " .. cp .. C_SUFFIX) or "")
        else
            out = cp .. C_SUFFIX
        end
    else
        local parts = {}
        if g > 0 then parts[#parts + 1] = FT.Thousands(g) .. G_SUFFIX end
        if s > 0 or (g > 0 and cp > 0) then parts[#parts + 1] = s .. S_SUFFIX end
        if cp > 0 or #parts == 0 then parts[#parts + 1] = cp .. C_SUFFIX end
        out = table.concat(parts, " ")
    end
    return (neg and "-" or "") .. out
end

-- copper -> "1500g50s25c" for input boxes: exact, no colours, read back by FT.ParseMoney
function FT.MoneyPlain(c)
    if not c then return "" end
    c = math.floor(c + 0.5)
    local g, s, cp = math.floor(c / 10000), math.floor((c % 10000) / 100), c % 100
    local out = ""
    if g > 0 then out = out .. g .. "g" end
    if s > 0 then out = out .. s .. "s" end
    if cp > 0 or out == "" then out = out .. cp .. "c" end
    return out
end

-- a profit with its sign: "+1g 20s" / "-35s"
function FT.SignedMoney(c)
    if c and c > 0 then return "+" .. FT.Money(c, "short") end
    return FT.Money(c, "short")
end

-- Plain number in gold for chart axes: 42.12 / 0.35
function FT.GoldNumber(c)
    if not c then return "" end
    local g = c / 10000
    if math.abs(g) >= 1000 then return FT.Thousands(g) end
    if math.abs(g) >= 100 then return string.format("%.1f", g) end
    if math.abs(g) >= 1 then return string.format("%.2f", g) end
    return string.format("%.4f", g)
end

-- fraction -> "+5.3%" in green / red
function FT.Pct(v, plain)
    if v == nil or v ~= v then return "|cff5e6673—|r" end
    local p = v * 100
    local s
    if math.abs(p) >= 1000 then
        s = string.format("%+.0f%%", p)
    else
        s = string.format("%+.1f%%", p)
    end
    if plain then return s end
    if p > 0.05 then return FT.C("up", s) end
    if p < -0.05 then return FT.C("down", s) end
    return FT.C("muted", s)
end

function FT.Num(n)
    if not n then return "—" end
    return FT.Thousands(n)
end

-- a clock time: "3:05 pm" today, "Tue 3:05 pm" before
function FT.TimeOfDay(t)
    if not t then return "" end
    local s = date("%I:%M %p", t):gsub("^0", ""):lower()
    if date("%Y%m%d", t) ~= date("%Y%m%d") then s = date("%a", t) .. " " .. s end
    return s
end

function FT.Ago(t)
    if not t or t <= 0 then return L["never"] end
    local d = time() - t
    if d < 60 then return L["just now"] end
    if d < 3600 then return string.format(L["%dm ago"], math.floor(d / 60)) end
    if d < 86400 then return string.format(L["%dh ago"], math.floor(d / 3600)) end
    return string.format(L["%dd ago"], math.floor(d / 86400))
end

---------------------------------------------------------------------------
-- Days, as Auctionator counts them (its price history is kept per day)
---------------------------------------------------------------------------
local DAY0 = time({ year = 2020, month = 1, day = 1, hour = 0 })
function FT.Day0()
    return (Auctionator and Auctionator.Constants and Auctionator.Constants.SCAN_DAY_0) or DAY0
end
function FT.Day(t)
    return math.floor(((t or time()) - FT.Day0()) / 86400)
end
function FT.DayStart(day)
    return day * 86400 + FT.Day0()
end

---------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------
local GetInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local IsCached = C_Item and C_Item.IsItemDataCachedByID
-- the game's item info, whichever this client has (WoW Forever has only the C_Item ones). (Update 71.1) Only for an
-- item the game has loaded: asking about one it hasn't sends the server a request, and a list of alts' bank items
-- did that dozens at a time ("You're doing that too fast"). Not loaded: nil now, asked for slowly (FT.RequestItem).
FT.GetItemInfo = function(id)
    if not (GetInfo and id) then return nil end
    if IsCached and not IsCached(id) then FT.RequestItem(id, true) return nil end
    return GetInfo(id)
end
FT.GetItemInfoInstant = function(id) if GetInstant then return GetInstant(id) end end

-- Item names we have seen, saved per game language: searching thousands of items needs their names
-- without asking the server for each one
local nameBook
local function NameBook()
    if not nameBook then
        FT.db.names = FT.db.names or {}
        local lang = GetLocale()
        FT.db.names[lang] = FT.db.names[lang] or {}
        nameBook = FT.db.names[lang]
    end
    return nameBook
end

-- Their quality too: the game forgets items for a moment while the auction house loads thousands of others,
-- and a name shown without it would flash white
local qualityBook
local function QualityBook()
    if not qualityBook then
        FT.db.quality = FT.db.quality or {}
        qualityBook = FT.db.quality
    end
    return qualityBook
end

function FT.RememberName(itemID, name)
    if itemID and type(name) == "string" and name ~= "" and FT.db then NameBook()[itemID] = name end
end

-- Lower case for searching, Russian letters too: Lua's lower() knows only A-Z, so "трава" never found "Трава".
-- А-Я are the bytes D0 90..AF, а-п D0 B0..BF, р-я D1 80..8F; Ё D0 81, ё D1 91.
local CYRILLIC = { ["\208\129"] = "\209\145" }
for i = 0, 31 do
    CYRILLIC["\208" .. string.char(0x90 + i)] = i < 16 and ("\208" .. string.char(0xB0 + i)) or ("\209" .. string.char(0x80 + i - 16))
end
function FT.Fold(s)
    if type(s) ~= "string" then return "" end
    return (s:lower():gsub("\208[\128-\175]", CYRILLIC))
end

-- A search as typed: "name" in quotes is that name exactly; anything else, word by word, each word a part of the
-- name in any order ("thor ore" finds Thorium Ore, "ore thor" too; "lotus bl" Black Lotus).
-- Returns a test fn(itemID) -> true when the item's name matches (nil: an empty search, everything matches).
-- a search looks at every item's name: each folded once, not on every keystroke
local folded = {}
local foldedN = 0
local function FoldedName(name)
    local f = folded[name]
    if f then return f end
    f = FT.Fold(name)
    foldedN = foldedN + 1
    if foldedN > 40000 then folded, foldedN = {}, 0 end
    folded[name] = f
    return f
end

function FT.NameMatcher(text)
    local q = FT.Fold(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if q == "" then return nil end
    local exact = q:match('^"(.+)"$')
    local words = {}
    if not exact then
        for w in q:gsub('"', ""):gmatch("%S+") do words[#words + 1] = w end
        if #words == 0 then return nil end
    end
    return function(itemID)
        local name = FT.Name(itemID)
        if not name then return false end
        name = FoldedName(name)
        if exact then return name == exact end
        for _, w in ipairs(words) do
            if not name:find(w, 1, true) then return false end
        end
        return true
    end
end

-- the name of an item without asking the server (nil when the game hasn't loaded it and we never saw it).
-- GetItemInfo itself asks the server for an item it doesn't have: only called for items the game has.
function FT.Name(itemID)
    if not itemID then return nil end
    if IsCached and not IsCached(itemID) then return NameBook()[itemID] end
    local name, _, quality = GetInfo(itemID)
    if name then
        local book = NameBook()
        if book[itemID] ~= name then book[itemID] = name end
        if quality and QualityBook()[itemID] ~= quality then QualityBook()[itemID] = quality end
        return name
    end
    return NameBook()[itemID]
end

-- The auction house's cut of a sale, a fraction: as the last letter of a sale of that house (the one on when not
-- said) told it (its cut over its price - it isn't the same everywhere now), else 5% (Blackwater: 15%)
function FT.Cut(house)
    local neutral = (house or FT.house) == "neutral"
    local c = FT.db and (neutral and FT.db.cutSeenNeutral or FT.db.cutSeen)
    -- (v0.66) a learned cut only when it's believable: a letter that says none (0) taught "no cut" before, and
    -- every profit came out the cut too big
    if type(c) == "table" and type(c.rate) == "number" and c.rate >= 0.02 and c.rate < 0.3 then return c.rate end
    return neutral and 0.15 or 0.05
end

-- name -> item, of every item name seen (in this game language; of two items with one name, one of them)
function FT.NameIndex()
    local idx = {}
    if not FT.db then return idx end
    for id, name in pairs(NameBook()) do
        if type(name) == "string" and not idx[name] then idx[name] = id end
    end
    return idx
end

-- what a vendor pays for one, without asking the server (for looking through thousands of items: nil while
-- the game hasn't loaded the item and we never saw it)
function FT.SellPriceKnown(itemID)
    if not (itemID and FT.db) then return nil end
    FT.db.sellPrices = FT.db.sellPrices or {}
    local book = FT.db.sellPrices
    if IsCached and not IsCached(itemID) then return book[itemID] or nil end
    local _, _, _, _, _, _, _, _, _, _, sellPrice = GetInfo(itemID)
    if type(sellPrice) == "number" and sellPrice > 0 then
        if book[itemID] ~= sellPrice then book[itemID] = sellPrice end
        return sellPrice
    end
    return nil
end

-- name, quality, icon, sellPrice, link (name from our book while the game hasn't loaded the item yet)
-- (89.13, Jay: "doesn't detect bolts in my bag") how many of an item this character has (bank: the bank too). The
-- game moved the plain GetItemCount to C_Item; Level it up and the shopping list asked the old one, got nothing,
-- and counted 0 for everything
function FT.ItemCount(itemID, bank)
    if not itemID then return 0 end
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    return fn and fn(itemID, bank and true or false) or 0
end

function FT.Item(itemID)
    if not itemID then return nil end
    -- (Update 71.1) not loaded yet: what we know, and the game asked slowly
    local name, link, quality, icon, sellPrice, _
    if not IsCached or IsCached(itemID) then
        name, link, quality, _, _, _, _, _, _, icon, sellPrice = GetInfo(itemID)
    end
    if not icon and GetInstant then
        icon = select(5, GetInstant(itemID))
    end
    if name then
        local book = NameBook()
        if book[itemID] ~= name then book[itemID] = name end
        if quality and QualityBook()[itemID] ~= quality then QualityBook()[itemID] = quality end
    else
        FT.RequestItem(itemID)
        name = NameBook()[itemID]
        quality = QualityBook()[itemID]
    end
    return name, quality, icon, sellPrice, link
end

-- quality and required level without asking the server (nil while the game hasn't loaded the item; the
-- quality from our book then)
function FT.ItemFacts(itemID)
    if IsCached and not IsCached(itemID) then return QualityBook()[itemID], nil end
    local name, _, quality, _, minLevel = GetInfo(itemID)
    if name and quality and QualityBook()[itemID] ~= quality then QualityBook()[itemID] = quality end
    return quality or QualityBook()[itemID], minLevel
end

function FT.ItemCached(itemID)
    return not IsCached or IsCached(itemID)
end

-- classID, subClassID, icon without waiting for the item to load
function FT.ItemClass(itemID)
    if not (GetInstant and itemID) then return nil end
    local _, _, _, equipLoc, icon, classID, subClassID = GetInstant(itemID)
    return classID, subClassID, icon, equipLoc
end

local requested = {}
-- quiet: only its name is wanted (kept for searching); nothing on screen redraws when it arrives
local quietAsk = {}
-- a search is on: what was asked quietly redraws the list when it arrives after all
function FT.LoudItems() wipe(quietAsk) end
-- (Update 71) asking the server about items, paced: at most 4 a second, each item once a session. A burst of
-- hundreds (a background list working out values) made the game say "you're doing that too fast" out of nowhere.
local askQueue, askTicker = {}, nil
local skipTick = false
local function AskNext()
    -- (Update 79) at the auction house, 2 a second: its own questions (searches, prices) share the server's patience
    if FT.ahOpen then
        skipTick = not skipTick
        if skipTick then return end
    end
    local id = table.remove(askQueue, 1)
    if id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    if #askQueue == 0 and askTicker then askTicker:Cancel(); askTicker = nil end
end
function FT.RequestItem(itemID, quiet)
    -- (Update 78.1) asked again after half a minute: a request the server dropped, or one pushed out of the queue,
    -- left an item "still loading" for the whole session
    if not itemID or (requested[itemID] and GetTime() - requested[itemID] < 30) then return end
    requested[itemID] = GetTime()
    if quiet then quietAsk[itemID] = true end
    askQueue[#askQueue + 1] = itemID
    if #askQueue > 200 then -- (the newest are what's on screen now)
        local dropped = table.remove(askQueue, 1)
        requested[dropped] = nil
    end
    if not askTicker and C_Timer and C_Timer.NewTicker then askTicker = FT.Ticker(0.25, AskNext) end
end
-- (Update 71) the game knows this item already (asking it about one it doesn't sends a request to the server: a
-- list working through hundreds mustn't)
function FT.Cached(itemID)
    if not itemID then return false end
    if C_Item and C_Item.IsItemDataCachedByID then
        local ok, c = pcall(C_Item.IsItemDataCachedByID, itemID)
        return ok and c and true or false
    end
    return true
end

FT.On("GET_ITEM_INFO_RECEIVED", function(itemID, ok)
    if itemID and quietAsk[itemID] then
        quietAsk[itemID] = nil
        if ok then FT.Name(itemID) end -- kept in the name book
        return
    end
    FT.Debounce("itemsLoaded", 0.4, function() FT.Fire("FT_ITEMS_LOADED") end)
end)

function FT.QualityHex(q)
    if FT.UI and FT.UI.theme == "light" then
        if not q or q <= 1 then return "ff" .. FT.HEX.text end
        if q == 2 then return "ff1a9e00" end -- a darker green than the game's, for white
    end
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c and c.hex then return c.hex:gsub("^|c", "") end
    return "ffeaecef"
end

-- the first n characters of a UTF-8 text (Russian letters are two bytes each: never cut one in half)
function FT.Trunc(s, n)
    if not s or not n then return s end
    local chars, i, len = 0, 1, #s
    while i <= len do
        chars = chars + 1
        if chars > n then
            -- cut before this character, leaving room for the ellipsis
            local cut, k, c = 1, 1, 0
            while k <= len and c < n - 1 do
                local b = s:byte(k)
                local size = (b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1
                k = k + size
                c = c + 1
                cut = k
            end
            return s:sub(1, cut - 1) .. "…"
        end
        local b = s:byte(i)
        i = i + ((b >= 240 and 4) or (b >= 224 and 3) or (b >= 192 and 2) or 1)
    end
    return s
end

function FT.ItemText(itemID, maxLen)
    local name, quality = FT.Item(itemID)
    if not name then return "|cff5e6673" .. L["Loading..."] .. " #" .. tostring(itemID) .. "|r" end
    if maxLen then name = FT.Trunc(name, maxLen) end
    return "|c" .. FT.QualityHex(quality) .. name .. "|r"
end

function FT.ItemIDFromLink(link)
    if type(link) == "number" then return link end
    return link and tonumber(link:match("item:(%d+)"))
end

---------------------------------------------------------------------------
-- Messages
---------------------------------------------------------------------------
-- (Update 83) Wolf keeps out of chat: people open the window, they don't read chat. A line reaches chat only when
-- you asked for it (a /wolf command, and its answers for a little while after: some come back from other players),
-- with debug on, or through FT.Tell (the few that must: an action of yours that needs saying and has nowhere else to
-- show). The rest goes to a short log in memory (/wolf log: for bug reports).
local chatAskedAt = -1e9
local chatLog = {}
FT.CHAT_LOG = chatLog
function FT.ChatAsked() chatAskedAt = GetTime() end
local function ToChat(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cfff0b90bWolf|r: " .. tostring(msg))
end
function FT.Print(msg)
    if FT.debug or GetTime() - chatAskedAt <= 15 then return ToChat(msg) end
    chatLog[#chatLog + 1] = date("%H:%M ") .. tostring(msg)
    if #chatLog > 60 then table.remove(chatLog, 1) end
end
function FT.Tell(msg) ToChat(msg) end

function FT.Debug(...)
    if FT.debug then
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
        FT.Print("|cff848e9c[debug]|r " .. table.concat(parts, " "))
    end
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
FT.On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    InitDB()
    FT.ApplyLocale(FT.Words())
    FT.Fire("FT_DB_READY")
end)

-- the game stopped one of our calls (one only allowed from its own code or right in a click): say which
local function Blocked(addon, func)
    if addon ~= ADDON then return end
    FT.Debug("blocked:", tostring(func))
    FT.Fire("FT_BLOCKED", tostring(func))
end
FT.On("ADDON_ACTION_BLOCKED", Blocked)
FT.On("ADDON_ACTION_FORBIDDEN", Blocked)

FT.On("PLAYER_LOGIN", function()
    FT.charKey = UnitGUID("player")
    FT.sideKey = FT.SideKey()
    local c = FT.db.chars[FT.charKey] or {}
    FT.db.chars[FT.charKey] = c
    -- your faction's auction house, always (v0.28: Blackwater, the neutral one, isn't followed - its prices arrive
    -- too late to act on there; c.house from before is forgotten)
    c.house = nil
    FT.house = "faction"
    FT.houseKey = FT.HouseKey(FT.house)
    c.name = UnitName("player")
    c.realm = FT.RealmName() or c.realm
    c.server = FT.sideKey:match("^(.-)%-%a+$") or FT.ServerOf(c.realm)
    c.faction = UnitFactionGroup("player")
    c.classFile = select(2, UnitClass("player"))
    c.level = UnitLevel("player")
    local was = c.side
    c.side = FT.sideKey
    -- (Update 69 fix) one pile of data per realm: what was kept under "?" joins it (Update 71.1: and the pile this
    -- character used before, when a log-in filed it under a wrong realm name)
    FT.MergeUnknownRealm(was)
    FT.Fire("FT_LOGIN")
    -- the realm wasn't known yet: again in a moment, and when the world's in
    if FT.sideKey:sub(1, 2) == "?-" then C_Timer.After(3, FT.FixSide) end
    -- the other addons finish their own start on PLAYER_LOGIN: hook them a moment later
    C_Timer.After(0.5, function() FT.Fire("FT_READY") end)
end)

-- (Update 71) Login says two lines at most: your portfolio, and the one most important other thing. A line that
-- would come at login is offered (FT.Say) and the login picks the best (lowest prio): a new Wolf 1, raids soon 2,
-- a big move in what you hold 3, today's best move 4, coming up tomorrow 5, the week's recap 6. What wasn't picked
-- isn't marked said: it can come another time, and it's on Today. Called any other time, FT.Say just says it.
local collecting
function FT.Say(prio, text, mark)
    if not text then return end
    if collecting then
        collecting[#collecting + 1] = { prio = prio or 9, text = text, mark = mark, n = #collecting }
        return
    end
    if mark then mark() end
    FT.Print(text)
end
local producers = {}
function FT.LoginOffer(fn) producers[#producers + 1] = fn end
local loginBrokered = false
function FT.LoginSecondLine()
    if loginBrokered then return end
    loginBrokered = true
    collecting = {}
    for _, fn in ipairs(producers) do
        local ok, err = pcall(fn)
        if not ok then FT.Debug("login line:", err) end
    end
    local list = collecting
    collecting = nil
    table.sort(list, function(a, b) if a.prio ~= b.prio then return a.prio < b.prio end return a.n < b.n end)
    local x = list[1]
    if x then
        if x.mark then x.mark() end
        FT.Print(x.text)
    end
end
-- (with the portfolio line, or by itself when that one's off)
FT.On("FT_READY", function() C_Timer.After(120, FT.LoginSecondLine) end)

-- (Update 71) a character's side is yours: the same, or your faction's on a pile kept under "?" (the realm's name
-- not given at that log-in) - so an alt there is still yours for Holdings, mail, professions
function FT.SameSide(side)
    if side == FT.sideKey then return true end
    if type(side) ~= "string" or not FT.sideKey then return false end
    local server, faction = side:match("^(.-)%-(%a+)$")
    local myServer, myFaction = FT.sideKey:match("^(.-)%-(%a+)$")
    if not (faction and faction == myFaction) then return false end
    return server == myServer or server == "?" or myServer == "?"
end

-- (Update 69 fix) WoW Forever gives the realm's name at some log-ins and not at others: Wolf kept two piles of
-- data per faction ("?-Alliance" and "Forever-Alliance") and characters landed in either, so Holdings and the
-- price history saw half. Now there's one: the realm's own name, and the "?" pile is merged into it - every field:
-- what only one has is kept, a list (scans) joined, an item's history the longer one, the journal's trades joined
-- with none twice - and every character from "?" moves over.
local function MergeInto(dst, src, depth)
    for k, v in pairs(src) do
        local d = dst[k]
        if d == nil then
            dst[k] = v
        elseif type(d) == "string" and type(v) == "string" then
            if k == "journal" and depth == 0 then
                local recs, have = {}, {}
                for rec in (d .. v):gmatch("([^;]+);") do
                    if not have[rec] then have[rec] = true; recs[#recs + 1] = rec end
                end
                local Dec = FT.Hist and FT.Hist.Dec
                table.sort(recs, function(a, b)
                    local ta, tb = a:match("^(%w+)"), b:match("^(%w+)")
                    return (Dec and Dec(ta) or 0) < (Dec and Dec(tb) or 0)
                end)
                dst[k] = #recs > 0 and (table.concat(recs, ";") .. ";") or ""
            elseif #v > #d then
                dst[k] = v
            end
        elseif type(d) == "table" and type(v) == "table" then
            if d[1] ~= nil or v[1] ~= nil then
                for _, x in ipairs(v) do d[#d + 1] = x end
                if type(d[1]) == "table" and d[1].t then
                    table.sort(d, function(a, b) return (a.t or 0) < (b.t or 0) end)
                end
            else
                MergeInto(d, v, depth + 1)
            end
        elseif type(d) == "number" and type(v) == "number" and k == "t" then
            dst[k] = math.max(d, v)
        end
    end
end
FT.MergeRealmData = function(dst, src) MergeInto(dst, src, 0) end

-- the "?" piles of this realm (your faction's and the neutral one) into the realm's own; your characters from "?"
-- with them. true: something moved
function FT.MergeUnknownRealm(was)
    if not (FT.db and FT.sideKey) or FT.sideKey:sub(1, 2) == "?-" then return false end
    local server = FT.sideKey:match("^(.-)%-%a+$") or FT.sideKey
    local realm = FT.RealmName() or server
    local realms, moved = FT.db.realms, false
    local function Into(old, new)
        if old == new or not realms[old] then return end
        if realms[new] then MergeInto(realms[new], realms[old], 0) else realms[new] = realms[old] end
        realms[old] = nil
        moved = true
    end
    for _, side in ipairs({ "Alliance", "Horde", "Neutral" }) do
        local old, new = "?-" .. side, server .. "-" .. side
        Into(old, new)
        for _, c in pairs(FT.db.chars) do
            if c.side == old then
                c.side, c.realm, c.server = new, realm, server
                moved = true
            end
        end
        -- (Update 71) mail on its way between your characters goes with them
        for _, x in ipairs(FT.db.transit or {}) do
            if x.side == old then x.side = new end
        end
    end
    -- (Update 71.1) your characters on this server (the same number in their GUID), filed under a realm name a
    -- log-in got wrong: their pile joins yours, and they come home
    local rid = RealmID(FT.charKey)
    local faction = FT.sideKey:match("%-(%a+)$")
    local function Shared(old)
        for g2, c2 in pairs(FT.db.chars) do
            if c2.side == old and RealmID(g2) ~= rid then return true end
        end
        return false
    end
    if rid and faction and type(was) == "string" and was ~= FT.sideKey and was:match("%-(%a+)$") == faction and not Shared(was) then
        Into(was, FT.sideKey)
    end
    if rid and faction then
        for guid, c in pairs(FT.db.chars) do
            local old = c.side
            if RealmID(guid) == rid and type(old) == "string" and old ~= FT.sideKey and old:match("%-(%a+)$") == faction then
                -- (a pile a character of another server uses stays as it is)
                if not Shared(old) then Into(old, FT.sideKey) end
                for _, x in ipairs(FT.db.transit or {}) do
                    if x.side == old then x.side = FT.sideKey end
                end
                c.side, c.realm, c.server = FT.sideKey, realm, server
                moved = true
            end
        end
    end
    if moved then FT.Debug("realm: data merged into", FT.sideKey) end
    return moved
end

-- the realm wasn't known at log-in: once it is, the same - and everything reads from the realm's own pile
function FT.FixSide()
    if not (FT.sideKey and FT.sideKey:sub(1, 2) == "?-") then return end
    local realm = FT.RealmName()
    if not realm then return end
    local new = FT.SideKey()
    if new:sub(1, 2) == "?-" then return end
    FT.sideKey = new
    FT.houseKey = FT.HouseKey(FT.house)
    FT.MergeUnknownRealm()
    FT.Fire("FT_DATA_CLEARED")
    FT.Fire("FT_HOUSE_CHANGED", FT.house)
end
FT.On("PLAYER_ENTERING_WORLD", function() if FT.sideKey then FT.FixSide() end end)

---------------------------------------------------------------------------
-- /wolf perf: what the long jobs cost the last time, the memory, the saved prices
---------------------------------------------------------------------------
local PERF_JOBS = {
    { "scan:read", "Reading every auction (deep scan)" },
    { "scan:list", "Reading a scan of Auctionator" },
    { "scan:save", "Saving a scan" },
    { "scan:gone", "Marking what is no longer listed" },
    { "market", "Market: every item" },
    { "market+", "Market: the changed items" },
    { "deals", "Deals: every item" },
    { "deals+", "Deals: the changed items" },
    { "prune", "Pruning old history" },
}

local function Ms(v)
    return string.format("%.1f", v or 0)
end

local function MB(kb)
    return string.format(L["%.1f MB"], (kb or 0) / 1024)
end

function FT.PerfReport()
    FT.Print(L["Performance (this session):"])
    local mine
    local update = UpdateAddOnMemoryUsage or (C_AddOns and C_AddOns.UpdateAddOnMemoryUsage)
    local usage = GetAddOnMemoryUsage or (C_AddOns and C_AddOns.GetAddOnMemoryUsage)
    if update and usage then
        pcall(update)
        local ok, kb = pcall(usage, ADDON)
        if ok and type(kb) == "number" then mine = kb end
    end
    FT.Print("  " .. string.format(L["Memory: Wolf %s, all addons %s"], mine and MB(mine) or "?",
        MB(collectgarbage("count"))))
    local items, size = FT.Hist.Footprint()
    FT.Print("  " .. string.format(L["Saved prices: %s items, %s characters; %s waiting to be written (at logout or /reload)"],
        FT.Num(items), FT.Num(size), FT.Num(FT.Hist.Unwritten())))
    local rowsN, deep, movers = FT.Market.Depth()
    FT.Print("  " .. string.format(L["Market: %s items, %s with prices on 3+ days of the last two weeks, %s can be top gainers or losers"],
        FT.Num(rowsN), FT.Num(deep), FT.Num(movers)) .. (FT.Atr.On() and "" or
        (" " .. L["(Auctionator is off: only the days Wolf saw itself count)"])))
    local lo = FT.db.perfLogout
    if type(lo) == "table" and lo.ms then
        FT.Print("  " .. string.format(L["Writing them at the last logout: %s ms (%s records)"], Ms(lo.ms), FT.Num(lo.n or 0)))
    end
    local any = false
    for _, job in ipairs(PERF_JOBS) do
        local p = FT.perf[job[1]]
        if p then
            any = true
            FT.Print("  " .. string.format(L["%s: %s - %s ms of work in %s frames (the longest %s ms), %s s in all, %s"],
                L[job[2]], FT.Num(p.n), Ms(p.ms), FT.Num(p.frames), Ms(p.worst), string.format("%.1f", p.wall or 0),
                FT.Ago(p.at)))
        end
    end
    if not any then FT.Print("  " .. L["Nothing measured yet this session: make a scan or open the Market."]) end
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_WOLFOFBOOTYBAY1 = "/wolf"
SLASH_WOLFOFBOOTYBAY2 = "/wolfbb"
SLASH_WOLFOFBOOTYBAY3 = "/booty"
-- (Update 83) One chat command: /wolf opens the window. The window, the minimap button and Settings do the rest.
FT.COMMANDS = {
    { "/wolf", "open or close the window" },
}
-- (Update 83) the rest still work, unlisted: page names, farm, scan, stop, share, reset, news, signups (Petco's), and
-- for bug reports only (when Petco asks): errors, debug, perf, usage, build, log, intel, web

SlashCmdList.WOLFOFBOOTYBAY = function(msg)
    FT.ChatAsked()
    msg = (msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    if cmd == "" then
        FT.Toggle()
    elseif cmd == "market" or cmd == "craft" or cmd == "signals" or cmd == "radar" or cmd == "futures" or cmd == "portfolio" or cmd == "sell" or cmd == "settings" or cmd == "sessions" then
        FT.Show(cmd == "futures" and "radar" or cmd)
    elseif cmd == "words" and (rest == "plain" or rest == "trader") then
        FT.S.words = rest
        if FT.AskReload then
            FT.AskReload(L["The new words show after the interface reloads. Reload now?"])
        else
            FT.Print(L["Words changed. Type /reload to apply."])
        end
    elseif cmd == "farm" or cmd == "session" then
        local S = FT.Session
        if rest == "stop" or (rest == "" and S.Current()) then S.Stop()
        elseif rest == "pause" then S.Pause()
        else S.Start() end
    elseif cmd == "reset" then
        FT.db.frame = {}
        if FT.ResetWindow then FT.ResetWindow() end
        FT.Print(L["Window position reset."])
    elseif cmd == "debug" then
        FT.debug = not FT.debug
        FT.Print("debug " .. tostring(FT.debug) .. (FT.debug and " - buying, posting and cancelling tell every step in chat" or ""))
        if FT.debug and FT.DebugReport then FT.DebugReport() end
    elseif cmd == "scan" then
        if rest == "mine" or rest == "my" then
            FT.Scanner.AskMine()
        else
            FT.Scanner.StartFull()
        end
    elseif cmd == "credits" or cmd == "support" then
        FT.ShowSupport()
    elseif cmd == "github" or cmd == "git" then
        FT.ShowGitHub()
    elseif cmd == "curseforge" or cmd == "cf" or cmd == "update" then
        FT.ShowCurseForge()
    elseif cmd == "stop" then
        FT.Scanner.Stop("user")
    elseif cmd == "share" or cmd == "exchange" then
        if rest == "test" then
            FT.Share.Test()
        elseif rest == "stop" then
            FT.Share.Stop()
        else
            FT.Share.Ask(true)
        end
    elseif cmd == "perf" then
        FT.PerfReport()
    elseif cmd == "usage" then
        if FT.Net and FT.Net.UsageReport then FT.Net.UsageReport() end
    elseif cmd == "errors" then
        if rest == "clear" then FT.db.errors = {}; FT.Print(FT.L["Error list emptied."])
        elseif FT.ErrorReport then FT.ErrorReport() end
    elseif cmd == "signups" and FT.Signup then
        FT.Signup.Print() -- (Update 81) the closed beta's sign-ups (Petco's Wolf)
    elseif cmd == "intel" and FT.Intel then
        FT.Intel.Print() -- (Update 82) what Intel knows now, and how each source has done
    elseif cmd == "web" and FT.Web then
        FT.Web.Print() -- (Update 83) the web's routes: their weights and records
    elseif cmd == "news" then
        FT.News.Show()
    elseif cmd == "build" then
        -- (v0.58) the build running (a /reload after the companion's update shows the new one) and the companion's note
        FT.Print(string.format(L["This is Wolf %s."], FT.VERSION_NAME .. " (" .. FT.VERSION .. ")"))
        local n = FT.Companion and FT.Companion.Note()
        if n then
            FT.Print(FT.C("dim", string.format(L["Prices companion %s, checked %s%s%s."], n.version or "?", FT.Ago(n.checked),
                n.updated and (", " .. string.format(L["last put in Wolf %s %s"], n.updated, n.updatedAt and FT.Ago(n.updatedAt) or "")) or "",
                n.pending and (", " .. string.format(L["Wolf %s waits for a game restart"], n.pending)) or "")))
        else
            FT.Print(FT.C("dim", L["No prices companion seen (Settings > About)."]))
        end
    elseif cmd == "log" then
        -- (Update 83) what Wolf would have said in chat, for a bug report
        for _, line in ipairs(FT.CHAT_LOG) do FT.Print(FT.C("dim", line)) end
        if #FT.CHAT_LOG == 0 then FT.Print(FT.C("dim", "(empty)")) end
    else
        FT.Toggle() -- (Update 83) anything else: the window
    end
end

-- The addon this one is built on, still turned on: both would scan, both would add tooltip lines and both would
-- answer price-sharing requests. Said once per login.
FT.On("FT_READY", function()
    local loaded = (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("ForeverTrading"))
        or (IsAddOnLoaded and IsAddOnLoaded("ForeverTrading"))
    if loaded then
        FT.Tell(FT.L["ForeverTrading is also turned on: Wolf does everything it does. Turn ForeverTrading off in the AddOns list so they don't scan and fill your tooltips twice."])
    end
end)
