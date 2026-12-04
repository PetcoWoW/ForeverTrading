-- Wolf: Settings page.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.settings = T

local controls = {}
local ROW = 30
local UNSEEN_DAYS = 30 -- Data > Remove: items not seen on the auction house this long

local function Changed()
    FT.Fire("FT_SETTINGS_CHANGED")
end

local function Section(parent, title, rows)
    local s = UI.Panel(parent, "bg1", "line")
    s.title = UI.Text(s, 13, "text")
    s.title:SetPoint("TOPLEFT", 14, -12)
    s.title:SetText(title)
    s:SetHeight(44 + rows * ROW)
    s.y = -40
    return s
end

local function Label(s, text, tip)
    local l = UI.Text(s, 12, "muted")
    l:SetPoint("TOPLEFT", 14, s.y - 6)
    l:SetText(text)
    if tip then
        local hit = CreateFrame("Frame", nil, s)
        hit:SetAllPoints(l)
        hit:EnableMouse(true)
        hit:SetScript("OnEnter", function(self) UI.TipText(self, text, tip) end)
        hit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    return l
end

local function Next(s)
    s.y = s.y - ROW
end

local function Check(s, key, text, tip, after)
    local c = UI.Check(s, text, function(on)
        FT.S[key] = on
        if after then after(on) end
        Changed()
    end)
    c:SetPoint("TOPLEFT", 14, s.y - 4)
    if tip then c:SetTip(text, tip) end
    controls[#controls + 1] = function() c:SetChecked(FT.S[key]) end
    Next(s)
    return c
end

local function Choice(s, key, text, options, tip, after)
    Label(s, text, tip)
    local dd = UI.Dropdown(s, 170, options, function(v)
        FT.S[key] = v
        if after then after(v) end
        Changed()
    end)
    dd:SetPoint("TOPRIGHT", -14, s.y)
    controls[#controls + 1] = function() dd:SetValue(FT.S[key]) end
    Next(s)
    return dd
end

-- number field; money = true takes "12g 50s"; min / max clamp
-- an amount of money: gold, silver and copper boxes
local function MoneyField(s, key, text, tip)
    Label(s, text, tip)
    local m
    m = UI.MoneyInput(s, function(v)
        v = v or 0
        if v ~= FT.S[key] then
            FT.S[key] = v
            Changed()
        end
        m:SetValue(FT.S[key])
    end)
    m:SetPoint("TOPRIGHT", -14, s.y)
    controls[#controls + 1] = function() if not m:HasFocus() then m:SetValue(FT.S[key]) end end
    Next(s)
    return m
end

local function Number(s, key, text, suffix, tip, money, min, max)
    Label(s, text, tip)
    local e
    local function Show()
        e:SetValue(money and FT.MoneyPlain(FT.S[key]) or tostring(FT.S[key]))
    end
    local function Apply()
        local v
        if money then v = FT.ParseMoney(e:GetText()) else v = tonumber(e:GetText()) end
        if v then
            if min then v = math.max(min, v) end
            if max then v = math.min(max, v) end
            if v ~= FT.S[key] then
                FT.S[key] = v
                Changed()
            end
        end
        Show()
    end
    e = UI.Input(s, 90, 24, "", nil, Apply)
    e:SetPoint("TOPRIGHT", -14 - (suffix and 34 or 0), s.y)
    e:HookScript("OnEditFocusLost", Apply)
    if suffix then
        local u = UI.Text(s, 12, "dim")
        u:SetPoint("LEFT", e, "RIGHT", 8, 0)
        u:SetText(suffix)
    end
    -- a refresh never overwrites what you are typing
    controls[#controls + 1] = function() if not e:HasFocus() then Show() end end
    Next(s)
    return e
end

-- "reload now?" after a change that only shows after a reload (language, style, ticker tape)
function FT.AskReload(text)
    UI.Confirm({
        title = L["Reload UI"],
        text = text or L["This change shows after the interface reloads. Reload now?"],
        ok = L["Reload UI"],
        cancel = L["Later"],
        onOK = function() ReloadUI() end,
    })
end

function T.Build(p)
    local scroll, content = UI.ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -8, 8)

    local left = CreateFrame("Frame", nil, content)
    local right = CreateFrame("Frame", nil, content)

    -- the basics: what most people ever change; the rest behind "Show all settings"
    local bs = Section(left, L["Basics"], 11)
    Choice(bs, "look", L["Look"], { { "classic", L["Classic auction house"] }, { "dark", L["Dark terminal"] } },
        L["Classic: the game's own look, stone-and-gold edges, red buttons, gold labels, like the auction house. Dark: the exchange terminal at night. Takes effect after a reload."],
        function() FT.AskReload(L["The new look shows after the interface reloads. Reload now?"]) end)
    Choice(bs, "realmType", L["Realm type"], { { "auto", L["Auto"] }, { "pvp", "PvP" }, { "normal", L["Normal"] }, { "roleplay", "RP" }, { "roleplay-pvp", "RP-PvP" } },
        L["Which auction house's Blizzard prices are yours. Auto works it out; pick it if the API chip says it couldn't."],
        function()
            FT.Fire("FT_SOURCES_CHANGED")
            if FT.Feed.Take then C_Timer.After(0.2, FT.Feed.Take) end
            C_Timer.After(0.5, function() FT.UpdateAHPill(); FT.UpdateStatus() end)
        end)
    Choice(bs, "windowSize", L["Window size"], { { "min", L["Compact"] }, { "std", L["Standard"] }, { "max", L["Full screen"] } },
        L["Compact fits most screens; Standard gives the lists more room; Full screen fills it."], function(v) FT.SetWindowSize(v) end)
    Choice(bs, "textSize", L["Text size"], { { 0, L["Normal"] }, { 1, L["Large"] }, { 2, L["Larger"] } },
        L["Makes every text bigger without making the window bigger. Takes effect after a reload."],
        function() FT.AskReload(L["The new text size shows after the interface reloads. Reload now?"]) end)
    Choice(bs, "ahBudget", L["Auction house budget"], { { 10, "10%" }, { 25, "25%" }, { 50, "50%" }, { 100, "100%" } },
        L["The most Wolf's Next button spends in one visit to the auction house, as a share of the gold you came with. Next also never pays over an item's most to pay."])
    Choice(bs, "charRole", L["This character"], { { "auto", L["Worked out"] }, { "main", L["Main"] }, { "alt", L["Alt"] }, { "bank", L["Bank alt"] } },
        L["Today shows what an alt or a bank alt made today and this session; your main keeps the usual. Worked out: your highest level is your main, under level 10 a bank alt."],
        function(v)
            local c = FT.charKey and FT.db.chars[FT.charKey]
            if c then c.role = v ~= "auto" and v or nil end
        end)
    Check(bs, "dockAH", L["Beside the auction house"], L["While you're at the auction house, Wolf's window sits next to the game's, smaller to fit, and the one you click comes to the front. Off: where you left it."],
        function(on) if on then FT.DockBesideAH() else FT.UndockFromAH() end end)
    Check(bs, "meme", L["Meme mode"], L["CASH OUT, HODL and APE IN in place of SELL, HOLD and BUY; TO THE MOON / RUG PULL, WHALE ALERT, DIAMOND HANDS."])
    Check(bs, "tooltip", L["Lines in item tooltips"], L["Two lines on every item: what to do and its price, then its best use or craft profit. Hold Shift for more."])
    Check(bs, "ticker", L["Ticker tape under the header"], L["Your watchlist and the day's biggest movers, scrolling. Takes effect after /reload."],
        function() FT.AskReload() end)
    Check(bs, "tickerMove", L["Keep the ticker moving under the mouse"], L["Off: the tape stops while you point at it, so an item is easy to click."])
    Check(bs, "showAdvanced", L["Show all settings"], L["Thresholds, sources, scanning, your data and more."],
        function() if T.Layout then T.Layout() end end)

    -- general
    local g = Section(left, L["General"], 15)
    Choice(g, "look", L["Look"], { { "classic", L["Classic auction house"] }, { "dark", L["Dark terminal"] } },
        L["Classic: the game's own look, stone-and-gold edges, red buttons, gold labels, like the auction house. Dark: the exchange terminal at night. Takes effect after a reload."],
        function() FT.AskReload(L["The new look shows after the interface reloads. Reload now?"]) end)
    Choice(g, "words", L["Words"], { { "plain", L["Plain English"] }, { "trader", L["Trader terms"] } },
        L["Plain English swaps the trader terms (RSI, liquidity, volatility...) for plain words. Takes effect after a reload."],
        function() FT.AskReload(L["The new words show after the interface reloads. Reload now?"]) end)
    Choice(g, "font", L["Font"], { { "game", L["Game font (wide)"] }, { "condensed", L["Condensed (narrow)"] } },
        L["The game's own font reads easiest; the condensed one fits more in a row. Takes effect after a reload."],
        function() FT.AskReload(L["The new font shows after the interface reloads. Reload now?"]) end)
    Choice(g, "textSize", L["Text size"], { { 0, L["Normal"] }, { 1, L["Large"] }, { 2, L["Larger"] } },
        L["Makes every text bigger without making the window bigger. Takes effect after a reload."],
        function() FT.AskReload(L["The new text size shows after the interface reloads. Reload now?"]) end)
    Choice(g, "windowSize", L["Window size"], { { "min", L["Compact"] }, { "std", L["Standard"] }, { "max", L["Full screen"] } },
        L["Compact fits most screens; Standard gives the lists more room; Full screen fills it."], function(v) FT.SetWindowSize(v) end)
    Choice(g, "scale", L["Window scale"], { { 0.9, "90%" }, { 1.0, "100%" }, { 1.1, "110%" }, { 1.2, "120%" }, { 1.3, "130%" }, { 1.4, "140%" }, { 1.5, "150%" } },
        nil, function(v)
            local w = FT.Window()
            if w then
                w:SetScale(v)
                FT.ResetWindow()
            end
            FT.Detail.Rescale(v)
        end)
    -- (v0.42: no Simple view switch - Wolf is simple, no Pro chart or indicators)
    Check(g, "ticker", L["Ticker tape under the header"], L["Your watchlist and the day's biggest movers, scrolling. Takes effect after /reload."],
        function() FT.AskReload() end)
    Check(g, "tickerMove", L["Keep the ticker moving under the mouse"], L["Off: the tape stops while you point at it, so an item is easy to click."])
    Check(g, "minimap", L["Minimap button"], nil, function() if FT.UpdateMinimap then FT.UpdateMinimap() end end)
    Check(g, "ahButton", L["Wolf tab at the auction house"], L["A Wolf tab in the auction house window: what you hold with its move, what to buy next, this visit, your watchlist live."])
    Check(g, "replaceAH", L["Open Wolf instead of the auction house window"],
        L["Talking to an auctioneer opens Wolf; the game's window stays open behind it, unseen. The \"AH: online\" pill in the header brings it back for buying and selling (and Auctionator). Walking away: the terminal goes offline with the last known prices."])
    Check(g, "tooltip", L["Lines in item tooltips"], L["Price change, RSI, the signal and the craft profit of the item, and a material's best use."])
    Check(g, "versionCheck", L["Tell me about new versions"],
        L["Wolf users in your guild and group tell each other which version they have (a hidden addon message): a newer one shows in chat and in the status bar."])

    -- scanning
    local sc = Section(left, L["Scanning"], 4)
    Check(sc, "liveRefresh", L["Live price of the open item"],
        L["While the auction house is open, the item you have open (on the Market or in its own window) is searched again every 8 seconds: its price and order book stay fresh. On the Craft page the recipe's item and its materials take turns, so its cost and profit stay fresh too. It pauses while you search, buy or sell yourself, and slows down when the server is busy."])
    -- (Update 89) Wolf Flip: its sniper, and undercut or match (Flip's one setting, the gold share, is on Flip itself)
    if FT.Flip then
        Check(sc, "flipSnipe", L["Flip reads the auction house"], L["While Wolf Flip is open at the auction house, it reads the browse list about every 30 seconds for deals. It waits a minute after anything you search, buy or post, and slows down when the server is busy."])
        Check(sc, "undercut", L["Undercut by a copper"], L["Off (the usual): post at the lowest listing - on Forever the newest at a price sells first, so matching sells as fast and keeps prices up. On: a copper under it."])
    end
    Check(sc, "freshScan", L["Fresh prices at the auction house"], L["When the newest prices (yours, Auctionator's, the companion's) are over an hour old, Wolf checks them as you arrive. It stops the moment you post, search or buy, so it never holds you up."])
    Check(sc, "deepFull", L["Deep full scan (every auction)"],
        L["Reads every single auction (the game allows it once every 15 minutes): order books and auction counts of every item, not only the lowest price. The game freezes for a few seconds while it is read. In between, the quick full scan runs."])
    Choice(sc, "scanPages", L["My items: pages per item"], { { 1, "1 (50)" }, { 2, "2 (100)" }, { 5, "5 (250)" }, { 10, "10 (500)" } },
        L["Auctions read per item, cheapest first (50 a page). More pages: a deeper order book, a slower scan."])

    -- sources
    local so = Section(left, L["Sources"], 3)
    Check(so, "useFeed", L["Price feed"],
        L["Prices of every auction house, built hourly from Blizzard's own auction data and shipped with each update: prices before your first scan, and charts for the days you didn't scan. Newer ones come with each Wolf update."],
        function() FT.Fire("FT_SOURCES_CHANGED"); if FT.Feed then FT.Feed.Take() end end)
    Check(so, "scanWithAuctionator", L["One scan for both"],
        L["Full scan runs Auctionator's scan when Auctionator is installed: one scan, and both addons get the prices."])
    Check(so, "useAuctionator", "Auctionator",
        L["Its full scans and searches go into Wolf's history, and the days you haven't scanned yourself come from its price database."],
        function() FT.Fire("FT_SOURCES_CHANGED") end)

    -- prices
    -- (v0.66) the auction house's cut is always off profits: no switch for it
    local pr = Section(left, L["Prices"], 1)
    Check(pr, "cheapestWay", L["Count materials you can craft cheaper at their craft cost"],
        L["Bars from ore, cloth bolts from cloth...: when one of your characters knows the recipe and it costs less than buying."])

    -- alerts
    -- (v0.61) the companion's setting only where it runs (it's for friends, given by hand)
    local hasCompanion = FT.Companion and FT.Companion.Note() ~= nil
    local al = Section(left, L["Alerts"], hasCompanion and 8 or 7)
    Check(al, "eyeChat", L["The wolf's notes in chat"], L["At login and /reload: your portfolio, what moved in what you hold most and watch since you were last told, and up to three moves (sell, buy, craft, gather). After a scan of yours: what moved. Only what matters; never anything on screen."])
    Check(al, "sessionPanel", L["Session panel"], L["The small panel on screen while a session runs: time, worth, gold an hour, your best loot."],
        function() FT.UpdateHUD() end)
    Check(al, "autoSession", L["Track farming by itself"],
        L["Your first gather or loot out of town starts a session quietly; 5 minutes without loot pauses it (that time doesn't count), 30 ends it. Saved in You > Sessions. Your own sessions stay as they are."])
    if hasCompanion then
        Check(al, "autoLoad", L["Load fresh prices when the auction house opens"],
            L["When the prices companion has newer prices waiting, Wolf reloads the moment you open the auction house (a few seconds), before you shop. Off: a chat line and the minimap dot say so, and you choose."])
    end
    Check(al, "meme", L["Meme mode"],
        L["TO THE MOON and RUG PULL names on the Terminal, WHALE ALERT when one seller holds most of an item, APE IN on the strongest buys."])
    Check(al, "watchLive", L["Watchlist deals at the auction house"],
        L["While the auction house is open, your watched items take turns in the live searches; one listed 15% or more under its usual price is said in chat, with how many and [Buy them]."])
    Check(al, "farmTips", L["Farm tips in chat"],
        L["When a raw material for your level sells well (up 15% or more this week, 20+ sold a day): one line in chat with the zones for it and [Where to farm]. At most one in two hours; never in a dungeon."])
    Check(al, "undercutAlert", L["Say in chat when you are undercut"],
        L["At the auction house: when an auction of yours is no longer the cheapest (your own other lots aside) - once per auction and price. Sell > My auctions tells whether to wait or post it again."])

    -- signals
    local sg = Section(right, L["Signals"], 12)
    MoneyField(sg, "minProfit", L["Craft: minimum profit"], L["A recipe with less profit gets WATCH instead of CRAFT."])
    Number(sg, "minMargin", L["Craft: minimum margin"], "%", nil, false, 0, 500)
    Number(sg, "sellAbove", L["Sell when the price is above average by"], "%", nil, false, 1, 500)
    Number(sg, "buyBelow", L["Buy when the price is below average by"], "%", nil, false, 1, 95)
    Choice(sg, "avgDays", L["Average over"], { { 7, L["7 days"] }, { 14, L["14 days"] }, { 30, L["30 days"] } })
    Check(sg, "holdTrends", L["Learn from price history"],
        L["Signals use what each item (or, until it has enough cases, its kind: herbs, ore, cloth...) really did: did its jumps hold a week later, did its dips come back, which weekday sells highest. Climbing for weeks: HODL; stretched: sell half; cracking: cash out. Off: sell anything above average, buy anything below."])
    Check(sg, "spikeGuard", L["Don't trust buyouts"],
        L["Someone bought out the cheap lots and listed them far higher: the lowest price then says little. The fair price is the median of the prices of the last days up to an hour ago, each weighted by how many were listed at it and how recent it is. When the price is far above it, profits and signals count the fair price."])
    Choice(sg, "spikeAbove", L["Jump: above the fair price by"], { { 30, "30%" }, { 50, "50%" }, { 100, "100%" }, { 200, "200%" } })
    Choice(sg, "fallBelow", L["Falling fast: below the fair price by"], { { 10, "10%" }, { 20, "20%" }, { 30, "30%" }, { 50, "50%" } },
        L["Other crafters undercut: a craft of an item falling this fast gets RISKY - by the time yours is listed the price may be lower still."])
    Choice(sg, "floodAbove", L["Flooded: more than usual by"], { { 30, "30%" }, { 50, "50%" }, { 100, "100%" }, { 200, "200%" } },
        L["More listed than usual, or more sellers than usual, by this much: competitors have come, and a price that holds now may not hold long. A craft of it gets RISKY and the Sell page warns. Usual: the average of the last days up to an hour ago (sellers are counted from the searches of an item: My items, live prices, the items you open). A price 10% lower than at the last check half an hour or more ago is RISKY too."])
    Choice(sg, "dealBelow", L["Deals: resale under the fair price by"], { { 20, "20%" }, { 30, "30%" }, { 40, "40%" }, { 50, "50%" } },
        L["Signals > Good deals: a lot this far under its fair price, on a market that sells most days and isn't flooded, is worth buying to list again."])
    MoneyField(sg, "dealMin", L["Deals: minimum profit"], L["Deals that bring less are not shown (a vendor deal too)."])

    -- exchange
    local ex = Section(right, L["Exchange"], 6)
    Check(ex, "shareAuto", L["Ask guild and group for fresh prices"],
        L["When your prices of the whole market are more than an hour old, Wolf asks its users in your guild (then your group) who has fresher ones; the freshest sends its last full scan in the background. At most once an hour."])
    Check(ex, "net", L["Wolf network"],
        L["With Wolf users in your guild and group: the prices that changed after a scan (no /reload), what sold, farm rates per mob and watchlist deals. Hidden addon messages, never in a fight. Odd prices wait until two users agree."])
    Check(ex, "netDeals", L["Their deals in chat"], L["A watchlist deal another Wolf user found: one line in chat (6 an hour at most)."])
    -- (Update 69) which pages get used, counted with no names: helps decide what Wolf keeps and what it folds away
    Check(ex, "shareUsage", L["Share which pages I use"], L["Once a day, how many times each Wolf page was opened goes to the Wolf users in your guild - no names, no prices, no items. /wolf usage shows what your guild's Wolfs use."])
    Check(ex, "shareSend", L["Share my scans"],
        L["When someone in your guild or group asks, your full scan (less than 3 days old and fresher than theirs) goes to them in the background: hidden addon messages, one a second, paused in a fight."])
    T.shareText = UI.Text(ex, 11, "dim")
    T.shareText:SetPoint("TOPLEFT", 14, ex.y - 6)
    local askNow = UI.Button(ex, L["Ask now"], 10, 24, "default", function() FT.Share.Ask(true) end)
    askNow:FitText(24)
    askNow:SetPoint("TOPRIGHT", -14, ex.y)
    T.shareText:SetPoint("RIGHT", askNow, "LEFT", -10, 0)
    Next(ex)

    -- data
    local dt = Section(right, L["Data"], 6)
    Choice(dt, "keepDaily", L["Keep day candles for"], { { 30, L["30 days"] }, { 60, L["60 days"] }, { 90, L["90 days"] }, { 180, L["180 days"] } },
        L["Every item seen on the auction house keeps one candle a day."])
    Check(dt, "trackAll", L["Intraday history for every item"],
        L["Normally only the items that matter to you get intraday candles (your recipes and materials, watchlist, what you own, what you open). For every item the saved file grows a lot."],
        function() FT.Fire("FT_WATCH_CHANGED") end)
    Choice(dt, "keepDays", L["Keep intraday history for"], { { 14, L["14 days"] }, { 30, L["30 days"] }, { 45, L["45 days"] }, { 90, L["90 days"] } })
    T.footprint = UI.Text(dt, 11, "dim")
    T.footprint:SetPoint("TOPLEFT", 14, dt.y - 6)
    local clear = UI.Button(dt, L["Clear history"], 10, 24, "down", function()
        UI.Confirm({
            title = L["Clear history"],
            text = string.format(L["Clear Wolf's price history (day candles, intraday, order books) of this server's auction house: %s? The other auction house's, Auctionator's and Mastercraft's data stay."],
                FT.House.Name()),
            ok = L["Clear history"],
            okStyle = "down",
            onOK = function()
                FT.Hist.ClearAll()
                FT.Tell(L["Price history cleared."])
                T.Refresh()
            end,
        })
    end)
    clear:FitText(24)
    clear:SetPoint("TOPRIGHT", -14, dt.y)
    Next(dt)
    -- items long gone from the auction house: their history out (a smaller saved file, a quicker login)
    T.unseen = UI.Text(dt, 11, "dim")
    T.unseen:SetPoint("TOPLEFT", 14, dt.y - 6)
    local drop = UI.Button(dt, L["Remove"], 10, 24, "default", function()
        local items, chars = FT.Hist.DropUnseen(UNSEEN_DAYS, false)
        if items == 0 then
            FT.Tell(string.format(L["Nothing to remove: every item was seen in the last %d days (or matters to you)."], UNSEEN_DAYS))
            return
        end
        UI.Confirm({
            title = L["Remove items long gone"],
            text = string.format(L["Remove the history of %s items not seen on the auction house for %d days or more (both auction houses, about %s KB)? Those that matter to you stay: your recipes and their materials, watchlist, what you own."],
                FT.Num(items), UNSEEN_DAYS, FT.Num(math.ceil(chars / 1024))),
            ok = L["Remove"],
            okStyle = "down",
            onOK = function()
                local n, c = FT.Hist.DropUnseen(UNSEEN_DAYS, true)
                FT.Tell(string.format(L["Removed the history of %s items not seen for %d days (about %s KB): the saved file is smaller from the next logout or /reload."],
                    FT.Num(n), UNSEEN_DAYS, FT.Num(math.ceil(c / 1024))))
                T.unseenAt = nil
                T.Refresh()
            end,
        })
    end)
    drop:FitText(24)
    drop:SetPoint("TOPRIGHT", -14, dt.y)
    T.unseen:SetPoint("RIGHT", drop, "LEFT", -10, 0)
    Next(dt)
    local reload = UI.Button(dt, L["Reload UI"], 10, 24, "default", function() ReloadUI() end)
    reload:FitText(24)
    reload:SetPoint("TOPRIGHT", -14, dt.y)
    local rl = UI.Text(dt, 11, "dim")
    rl:SetPoint("TOPLEFT", 14, dt.y - 6)
    rl:SetText(L["Language and ticker changes need a reload."])
    Next(dt)

    -- about
    local ab = Section(right, L["About"], 7)
    T.about = UI.Text(ab, 11, "muted")
    T.about:SetPoint("TOPLEFT", 14, -40)
    T.about:SetPoint("RIGHT", ab, "RIGHT", -14, 0)
    if T.about.SetWordWrap then T.about:SetWordWrap(true) end
    T.about:SetJustifyV("TOP")
    T.about:SetHeight(5 * ROW)
    local gh = UI.Button(ab, FT.LITE and "CurseForge" or "GitHub", 10, 24, "default", function() FT.ShowGitHub() end)
    gh:FitText(28)
    gh:SetPoint("BOTTOMLEFT", 14, 12)
    local support = gh
    local news = UI.Button(ab, L["What's new"], 10, 24, "default", function() FT.News.Show() end)
    news:FitText(28)
    news:SetPoint("BOTTOMLEFT", support, "TOPLEFT", 0, 8)

    local function Stack(col, sections)
        local y = 0
        for _, s in ipairs(sections) do
            s:ClearAllPoints()
            s:SetPoint("TOPLEFT", col, "TOPLEFT", 0, y)
            s:SetPoint("TOPRIGHT", col, "TOPRIGHT", 0, y)
            y = y - s:GetHeight() - 10
        end
        return -y
    end
    -- two columns as wide as the page is now. A window changing size passes through sizes on the way (down to
    -- nothing): those are let go, and it is laid out again once the window has settled. The scroll stays inside
    -- the page (never sideways, never past the end).
    local function Layout()
        local w = scroll:GetWidth()
        if not w or w < 200 then return end
        local cw = math.floor((w - 10) / 2)
        content:SetWidth(w)
        left:ClearAllPoints()
        left:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
        left:SetWidth(cw)
        right:ClearAllPoints()
        right:SetPoint("TOPLEFT", content, "TOPLEFT", cw + 10, 0)
        right:SetWidth(cw)
        local all = FT.S.showAdvanced
        for _, s in ipairs({ g, sc, so, pr, sg, ex, dt }) do s:SetShown(all and true or false) end
        local h1 = Stack(left, all and { bs, g, sc, so, pr, al } or { bs, al })
        local h2 = Stack(right, all and { sg, ex, dt, ab } or { ab })
        left:SetHeight(h1)
        right:SetHeight(h2)
        content:SetHeight(math.max(h1, h2))
        if scroll.SetHorizontalScroll then scroll:SetHorizontalScroll(0) end
        local maxS = math.max(0, content:GetHeight() - scroll:GetHeight())
        if scroll:GetVerticalScroll() > maxS then scroll:SetVerticalScroll(maxS) end
        if scroll.UpdateScrollChildRect then scroll:UpdateScrollChildRect() end
    end
    local function Settled()
        Layout()
        C_Timer.After(0, Layout)
        C_Timer.After(0.2, Layout)
    end
    scroll:HookScript("OnSizeChanged", Settled)
    p:HookScript("OnShow", Settled)
    -- the window's size mode changed (compact, standard, full screen)
    T.OnLayout = Settled
    T.Layout = Settled
    Layout()
end

function T.Refresh()
    for _, fn in ipairs(controls) do fn() end
    local items, size = FT.Hist.Footprint()
    T.footprint:SetText(string.format(L["%d items, about %s KB saved"], items, FT.Num(math.ceil(size / 1024))))
    -- counted at most once a minute (it reads both auction houses' data)
    if not T.unseenAt or GetTime() - T.unseenAt > 60 then
        T.unseenAt = GetTime()
        local n = FT.Hist.DropUnseen(UNSEEN_DAYS, false)
        T.unseen:SetText(string.format(L["Not seen for %d+ days: %s items"], UNSEEN_DAYS, FT.Num(n)))
    end
    local meta = FT.R().meta
    if meta.lastPeer then
        T.shareText:SetText(string.format(L["Last received: %s from %s"], FT.Ago(meta.lastPeer), meta.lastPeerFrom or "?"))
    else
        T.shareText:SetText(L["Nothing received yet"])
    end
    local lines = {
        "Wolf  ||  " .. FT.C("text", FT.VERSION_NAME) .. FT.C("dim", " (" .. FT.VERSION .. ")"),
        "Auctionator: " .. (FT.Atr.Loaded() and FT.C("up", L["connected"]) or FT.C("down", L["not loaded"])),
        L["Prices: Blizzard's hourly API, and your auction house scans (scan in Auctionator: it's taken right away). Recipes: every one in WoW Forever, from Blizzard."],
        L["Type /wolf to open or close this window."],
    }
    -- (Update 84) the dial: how much of the auction house's gold Wolf has a reason for (the feed works it out daily)
    local dial = FT.Web and FT.Web.Dial and FT.Web.Dial()
    if dial then lines[#lines + 1] = string.format(L["Wolf understands %d%% of the gold the auction house moves each day."], math.floor(dial.pct * 100 + 0.5)) end
    T.about:SetText(table.concat(lines, "\n"))
end

T.OnShow = T.Refresh
