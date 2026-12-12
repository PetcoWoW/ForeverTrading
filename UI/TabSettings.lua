-- Wolf: Settings page. Every setting is described once below - what kind of control it is, its words, what changing
-- it does - and the sections list the settings they hold. One builder makes them all, and a section's height comes
-- from what it shows (no counting rows by hand). Basics holds what most people ever change; the rest shows with
-- "Show all settings".
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.settings = T

local controls = {} -- each control's way to show the saved value again
local ROW = 30
local UNSEEN_DAYS = 30 -- Data > Remove: items not seen on the auction house this long

local function Changed()
    FT.Fire("FT_SETTINGS_CHANGED")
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

local function AskReloadFor(what)
    return function() FT.AskReload(L[what]) end
end

local function PctOptions(list)
    local opts = {}
    for i, n in ipairs(list) do opts[i] = { n, n .. "%" } end
    return opts
end

local function DayOptions(list)
    local opts = {}
    for i, n in ipairs(list) do opts[i] = { n, n .. " days" } end
    return opts
end

---------------------------------------------------------------------------
-- The settings. kind: check, choice (options: { value, words }), money, number (suffix, min, max), text (placeholder, max); tip: its hover;
-- after: what else a change does; when: shown only if it says so.
---------------------------------------------------------------------------
local SETTINGS = {
    look = { "choice", "Look", options = { { "classic", "Classic auction house" }, { "dark", "Dark terminal" } },
        tip = "Classic: the game's own look, stone-and-gold edges, red buttons, gold labels, like the auction house. Dark: the exchange terminal at night. Takes effect after a reload.",
        after = AskReloadFor("The new look shows after the interface reloads. Reload now?") },
    realmType = { "choice", "Realm type", options = { { "auto", "Auto" }, { "pvp", "PvP" }, { "normal", "Normal" }, { "roleplay", "RP" }, { "roleplay-pvp", "RP-PvP" } },
        tip = "Which auction house's Blizzard prices are yours. Auto works it out; pick it if the API chip says it couldn't.",
        after = function()
            FT.Fire("FT_SOURCES_CHANGED")
            if FT.Feed.Take then C_Timer.After(0.2, FT.Feed.Take) end
            C_Timer.After(0.5, function() FT.UpdateAHPill(); FT.UpdateStatus() end)
        end },
    windowSize = { "choice", "Window size", options = { { "min", "Compact" }, { "std", "Standard" }, { "max", "Full screen" } },
        tip = "Compact fits most screens; Standard gives the lists more room; Full screen fills it.",
        after = function(v) FT.SetWindowSize(v) end },
    textSize = { "choice", "Text size", options = { { 0, "Normal" }, { 1, "Large" }, { 2, "Larger" } },
        tip = "Makes every text bigger without making the window bigger. Takes effect after a reload.",
        after = AskReloadFor("The new text size shows after the interface reloads. Reload now?") },
    ahBudget = { "choice", "Auction house budget", options = PctOptions({ 10, 25, 50, 100 }),
        tip = "The most Wolf's Next button spends in one visit to the auction house, as a share of the gold you came with. Next also never pays over an item's most to pay." },
    charRole = { "choice", "This character", options = { { "auto", "Worked out" }, { "main", "Main" }, { "alt", "Alt" }, { "bank", "Bank alt" } },
        tip = "Today shows what an alt or a bank alt made today and this session; your main keeps the usual. Worked out: your highest level is your main, under level 10 a bank alt.",
        after = function(v)
            local c = FT.charKey and FT.db.chars[FT.charKey]
            if c then c.role = v ~= "auto" and v or nil end
        end },
    -- (Update 96) a guided start (full Wolf)
    guided = { "check", "Guided: one step at a time",
        tip = "Wolf opens its tools a step at a time: selling smart first, then a first flip, then investing, then the Book. Each step opens once the one before has paid off. Off: everything now.",
        after = function() FT.Fire("FT_LADDER_CHANGED") end },
    -- (Update 109) the quest window's "Wolf's pick" on the reward worth the most gold
    -- (Update 109, full Wolf) someone asking for an enchant you know: a line with what to charge and [Whisper]
    enchantCustomers = { "check", "Tell me about enchanting customers",
        tip = "Someone in trade, general or a whisper asks for an enchant you know: one line from Wolf with what to charge, and a Whisper link with the offer written for you. /wolf customers lists the last ones." },
    -- (Update 121, Jay) the tip and the offer, the player's own
    enchantTip = { "choice", "Enchanting: the tip I ask", options = { { "auto", "Worked out" }, { "fixed", "My amount" }, { "none", "No tip" } },
        tip = "What the offer asks on top when the customer brings the mats. Worked out: about a tenth of what the mats cost, 50s at least, 25g at most. My amount: the amount below." },
    enchantTipAmount = { "money", "Enchanting: my tip amount", tip = "The tip when \"My amount\" is picked above." },
    enchantMsg = { "text", "Enchanting: my offer",
        placeholder = "I can do {enchant}: bring the mats and a {tip} tip, or {price} with my mats.",
        tip = "What the Whisper link writes to someone who asks for an enchant you know. {enchant} is the enchant, {tip} the tip, {price} the price with your mats. Empty: Wolf's own words (shown greyed)." },
    enchantMsgAny = { "text", "Enchanting: my reply to \"LF enchanter\"",
        placeholder = "I'm an enchanter: what do you need?",
        tip = "What the Whisper link writes to someone after any enchanter. Empty: Wolf's own words (shown greyed)." },
    -- (Update 109) WolfAPI, and Auctionator's price lookup answered by Wolf when Auctionator isn't installed
    shareAPI = { "check", "Share Wolf's prices with other addons",
        tip = "Addons that ask Auctionator for a price (crafting helpers, loot appraisers) get Wolf's when Auctionator isn't installed, so you don't need it just for that. Turning it off takes effect at your next login." },
    -- (Update 109) the errand bars at vendors and the bank
    errands = { "check", "Errand helpers at vendors and the bank",
        tip = "At a vendor: the vendor goods your next profession rank takes, bought in one click (never under your gold floor), and your grey junk sold. At the bank: the materials your next rank takes, moved to your bags." },
    questPick = { "check", "Mark the quest reward worth the most gold", tip = "When a quest offers a choice, the one worth the most gold (the auction house after its cut, or a vendor) gets a small gold mark." },
    -- (Update 109, the Trust update) the gold floor: no buy Wolf suggests ever takes your gold under it
    goldFloor = { "money", "Keep at least this much gold", tip = "No buy Wolf suggests ever takes your gold under this: the Buy list, flips, Today's moves. 0: no floor." },
    mandate = { "choice", "Your mandate", options = { { "steady", "Steady" }, { "balanced", "Balanced" }, { "aggressive", "Aggressive" } },
        when = function() return FT.Fund ~= nil end,
        tip = "How much risk Wolf takes for you. Steady: small, safe positions, a quarter of your gold at most in new buys, flagged deals left out. Balanced: half. Aggressive: three quarters, bigger and longer bets. It also sets each position's plan in the Book and how far under your peak Wolf warns you.",
        after = function() FT.Fire("FT_INVENTORY_CHANGED") end },
    dockAH = { "check", "Beside the auction house",
        tip = "While you're at the auction house, Wolf's window sits next to the game's, smaller to fit, and the one you click comes to the front. Off: where you left it.",
        after = function(on) if on then FT.DockBesideAH() else FT.UndockFromAH() end end },
    meme = { "check", "Meme mode",
        tip = "CASH OUT, HODL and APE IN in place of SELL, HOLD and BUY; TO THE MOON / RUG PULL, WHALE ALERT, DIAMOND HANDS." },
    tooltip = { "check", "Lines in item tooltips",
        tip = "Two lines on every item: what to do and its price, then its best use or craft profit. Hold Shift for more." },
    ticker = { "check", "Ticker tape under the header",
        tip = "Your watchlist and the day's biggest movers, scrolling. Takes effect after /reload.",
        after = function() FT.AskReload() end },
    tickerMove = { "check", "Keep the ticker moving under the mouse",
        tip = "Off: the tape stops while you point at it, so an item is easy to click." },
    showAdvanced = { "check", "Show all settings", tip = "Thresholds, sources, scanning, your data and more.",
        after = function() if T.Layout then T.Layout() end end },

    -- (Update 104) the route's recipes learned for you (full Wolf)
    autoLearn = { "check", "Learn the route's recipes for you",
        tip = "Level it up's recipes for the character you're on: learned at the trainer as you open it, and bought at a vendor that sells one (learning from the item takes one click: Level it up's Learn it). Each says in chat what it cost." },
    -- (Update 99, Jay: "add some festive Christmas themes... a little shout out to Christmas")
    festive = { "check", "Festive touches in December",
        tip = "From December 1 to January 6: a candy-cane stripe under Wolf's header, a little snow falling in it, and one holiday line in chat a day. Nothing on screen outside Wolf's window.",
        after = function() if FT.Festive then FT.Festive.Apply() end end },
    words = { "choice", "Words", options = { { "plain", "Plain English" }, { "trader", "Trader terms" } },
        tip = "Plain English swaps the trader terms (RSI, liquidity, volatility...) for plain words. Takes effect after a reload.",
        after = AskReloadFor("The new words show after the interface reloads. Reload now?") },
    font = { "choice", "Font", options = { { "game", "Game font (wide)" }, { "condensed", "Condensed (narrow)" } },
        tip = "The game's own font reads easiest; the condensed one fits more in a row. Takes effect after a reload.",
        after = AskReloadFor("The new font shows after the interface reloads. Reload now?") },
    scale = { "choice", "Window scale", options = PctOptions({ 90, 100, 110, 120, 130, 140, 150 }), value = function(v) return v / 100 end,
        after = function(v)
            local w = FT.Window()
            if w then
                w:SetScale(v)
                FT.ResetWindow()
            end
            FT.Detail.Rescale(v)
        end },
    minimap = { "check", "Minimap button", after = function() if FT.UpdateMinimap then FT.UpdateMinimap() end end },
    ahButton = { "check", "Wolf tab at the auction house",
        tip = "A Wolf tab in the auction house window: what you hold with its move, what to buy next, this visit, your watchlist live." },
    replaceAH = { "check", "Open Wolf instead of the auction house window",
        tip = "Talking to an auctioneer opens Wolf; the game's window stays open behind it, unseen. The \"AH: online\" pill in the header brings it back for buying and selling (and Auctionator). Walking away: the terminal goes offline with the last known prices." },
    versionCheck = { "check", "Tell me about new versions",
        tip = "Wolf users in your guild and group tell each other which version they have (a hidden addon message): a newer one shows in chat and in the status bar." },

    -- (89.9, Jay: "make it so it doesn't automatically scan in the auction house... put auto scans in the options")
    autoScan = { "check", "Scan by itself at the auction house",
        tip = "Off (the usual, like Auctionator): Wolf reads the auction house only when you press Scan, on the bar over the auction house window. On: it checks prices as you arrive when they're over an hour old and keeps the item you have open fresh. Everything pauses while you search, buy or post." },
    undercut = { "check", "Undercut by a copper",
        tip = "Off (the usual): post at the lowest listing - on Forever the newest at a price sells first, so matching sells as fast and keeps prices up. On: a copper under it." },
    deepFull = { "check", "Deep full scan (every auction)",
        tip = "Reads every single auction (the game allows it once every 15 minutes): order books and auction counts of every item, not only the lowest price. The game freezes for a few seconds while it is read. In between, the quick full scan runs." },
    scanPages = { "choice", "My items: pages per item", options = { { 1, "1 (50)" }, { 2, "2 (100)" }, { 5, "5 (250)" }, { 10, "10 (500)" } },
        tip = "Auctions read per item, cheapest first (50 a page). More pages: a deeper order book, a slower scan." },

    useFeed = { "check", "Price feed",
        tip = "Prices of every auction house, built hourly from Blizzard Entertainment's Game Data API and shipped with each update: prices before your first scan, and charts for the days you didn't scan (the last 28 days). Newer ones come with each Wolf update. Not affiliated with or endorsed by Blizzard Entertainment.",
        after = function() FT.Fire("FT_SOURCES_CHANGED"); if FT.Feed then FT.Feed.Take() end end },
    scanWithAuctionator = { "check", "One scan for both",
        tip = "Full scan runs Auctionator's scan when Auctionator is installed: one scan, and both addons get the prices." },
    useAuctionator = { "check", "Auctionator",
        tip = "Its full scans and searches go into Wolf's history, and the days you haven't scanned yourself come from its price database.",
        after = function() FT.Fire("FT_SOURCES_CHANGED") end },
    -- (v0.66) the auction house's cut is always off profits: no switch for it
    cheapestWay = { "check", "Count materials you can craft cheaper at their craft cost",
        tip = "Bars from ore, cloth bolts from cloth...: when one of your characters knows the recipe and it costs less than buying." },

    eyeChat = { "check", "The wolf's notes in chat",
        tip = "At login and /reload: your portfolio, what moved in what you hold most and watch since you were last told, and up to three moves (sell, buy, craft, gather). After a scan of yours: what moved. Only what matters; never anything on screen." },
    sessionPanel = { "check", "Session panel", tip = "The small panel on screen while a session runs: time, worth, gold an hour, your best loot.",
        after = function() FT.UpdateHUD() end },
    autoSession = { "check", "Track farming by itself",
        tip = "Your first gather or loot out of town starts a session quietly; 5 minutes without loot pauses it (that time doesn't count), 30 ends it. Saved in You > Sessions. Your own sessions stay as they are." },
    -- (v0.61) the companion's setting only where it runs (it's for friends, given by hand)
    autoLoad = { "check", "Load fresh prices when the auction house opens",
        when = function() return FT.Companion and FT.Companion.Note() ~= nil end,
        tip = "When the prices companion has newer prices waiting, Wolf reloads the moment you open the auction house (a few seconds), before you shop. Off: a chat line and the minimap dot say so, and you choose." },
    watchLive = { "check", "Watchlist deals at the auction house",
        tip = "While the auction house is open, your watched items take turns in the live searches; one listed 15% or more under its usual price is said in chat, with how many and [Buy them]." },
    -- (Update 97, a fan: "I wanted to watch Mana Potions, but it added all of the ingredients") just the item
    watchMaterials = { "choice", "Watching what you craft", options = { { "ask", "Ask" }, { "always", "With its materials" }, { "never", "Just the item" } },
        tip = "Watching an item watches just that item. When one of your characters can craft it, Wolf can watch its materials too (and its recipe), together under its name: ask the first time, always, or never." },
    farmTips = { "check", "Farm tips in chat",
        tip = "When a raw material for your level sells well (up 15% or more this week, 20+ sold a day): one line in chat with the zones for it and [Where to farm]. At most one in two hours; never in a dungeon." },
    undercutAlert = { "check", "Say in chat when you are undercut",
        tip = "At the auction house: when an auction of yours is no longer the cheapest (your own other lots aside) - once per auction and price. Sell > My auctions tells whether to wait or post it again." },

    minProfit = { "money", "Craft: minimum profit", tip = "A recipe with less profit gets WATCH instead of CRAFT." },
    minMargin = { "number", "Craft: minimum margin", suffix = "%", min = 0, max = 500 },
    sellAbove = { "number", "Sell when the price is above average by", suffix = "%", min = 1, max = 500 },
    buyBelow = { "number", "Buy when the price is below average by", suffix = "%", min = 1, max = 95 },
    avgDays = { "choice", "Average over", options = DayOptions({ 7, 14, 30 }) },
    holdTrends = { "check", "Learn from price history",
        tip = "Signals use what each item (or, until it has enough cases, its kind: herbs, ore, cloth...) really did: did its jumps hold a week later, did its dips come back, which weekday sells highest. Climbing for weeks: HODL; stretched: sell half; cracking: cash out. Off: sell anything above average, buy anything below." },
    -- (95.9) the Outlook's measured signals (full Wolf only: Wolf Beta has no Outlook)
    outlookAnchors = { "check", "Outlook: floor, craft cost, supply, chart",
        tip = "Where an item is headed also reads what a vendor pays for it, what it costs to make, whether yesterday more expired unsold than sold, and its last 12 hours. Each was tested on the price robot's record. Off: the Outlook as before, and Coming up's calls go back to their own rule." },
    spikeGuard = { "check", "Don't trust buyouts",
        tip = "Someone bought out the cheap lots and listed them far higher: the lowest price then says little. The fair price is the median of the prices of the last days up to an hour ago, each weighted by how many were listed at it and how recent it is. When the price is far above it, profits and signals count the fair price." },
    spikeAbove = { "choice", "Jump: above the fair price by", options = PctOptions({ 30, 50, 100, 200 }) },
    fallBelow = { "choice", "Falling fast: below the fair price by", options = PctOptions({ 10, 20, 30, 50 }),
        tip = "Other crafters undercut: a craft of an item falling this fast gets RISKY - by the time yours is listed the price may be lower still." },
    floodAbove = { "choice", "Flooded: more than usual by", options = PctOptions({ 30, 50, 100, 200 }),
        tip = "More listed than usual, or more sellers than usual, by this much: competitors have come, and a price that holds now may not hold long. A craft of it gets RISKY and the Sell page warns. Usual: the average of the last days up to an hour ago (sellers are counted from the searches of an item: My items, live prices, the items you open). A price 10% lower than at the last check half an hour or more ago is RISKY too." },
    dealBelow = { "choice", "Deals: resale under the fair price by", options = PctOptions({ 20, 30, 40, 50 }),
        tip = "Signals > Good deals: a lot this far under its fair price, on a market that sells most days and isn't flooded, is worth buying to list again." },
    dealMin = { "money", "Deals: minimum profit", tip = "Deals that bring less are not shown (a vendor deal too)." },

    -- (Update 109) the one switch
    sharePrices = { "check", "Share prices",
        tip = "Your auction house scans go to other Wolf users on your server, and theirs come to you: your guild, your group, and Wolf users you've met. Only what someone saw at the auction house travels, as hidden messages in the background, never in a fight. Off: nothing goes out or comes in." },
    -- (Update 132) the server's hidden Wolf channel: every Wolf user on the server and side, not only guild and group
    netRealm = { "check", "Share with every Wolf on the server",
        tip = "Prices go to and come from every Wolf user on your server and side, through a hidden channel that never shows in chat. Off: your guild and group only." },
    -- (Update 132) Midas's clicks, and the crash line
    altCard = { "check", "Alt-click: price card to chat",
        tip = "Alt-click an item in your bags, a chat link or the auction house: its price card (now, usual, the week's low, how fast it sells) goes in your chat box for you to send." },
    shiftCard = { "check", "Shift-click a chat link: its card",
        tip = "Shift-click an item link in chat while you aren't typing: its card opens in Wolf." },
    chatGroups = { "check", "A group crashing: one line in chat",
        tip = "When Wolfs on your server see a whole group (herbs, ore, cloth...) start falling, one chat line says so, at most once in six hours a group. No sound, no window." },
    netDeals = { "check", "Their deals in chat", tip = "A watchlist deal another Wolf user found: one line in chat (6 an hour at most)." },
    -- (Update 69) which pages get used, counted with no names: helps decide what Wolf keeps and what it folds away
    shareUsage = { "check", "Share which pages I use",
        tip = "Once a day, how many times each Wolf page was opened goes to the Wolf users in your guild - no names, no prices, no items. /wolf usage shows what your guild's Wolfs use." },
    keepDaily = { "choice", "Keep day candles for", options = DayOptions({ 30, 60, 90, 180 }),
        tip = "Every item seen on the auction house keeps one candle a day." },
    trackAll = { "check", "Intraday history for every item",
        tip = "Normally only the items that matter to you get intraday candles (your recipes and materials, watchlist, what you own, what you open). For every item the saved file grows a lot.",
        after = function() FT.Fire("FT_WATCH_CHANGED") end },
    keepDays = { "choice", "Keep intraday history for", options = DayOptions({ 14, 30, 45, 90 }) },
}

---------------------------------------------------------------------------
-- The controls
---------------------------------------------------------------------------
-- a section: a titled panel whose rows go down from y
local function Section(parent, title)
    local s = UI.Panel(parent)
    s.title = UI.Text(s, 13, "text")
    s.title:SetPoint("TOPLEFT", 14, -12)
    s.title:SetText(title)
    s.y = -40
    return s
end

local function Next(s)
    s.y = s.y - ROW
end

-- a row's label on the left, its tip on hover
local function Label(s, text, tip)
    local l = UI.Text(s, 12, "muted")
    l:SetPoint("TOPLEFT", 14, s.y - 6)
    l:SetText(text)
    if tip then
        local hit = CreateFrame("Frame", nil, s)
        hit:SetAllPoints(l)
        hit:EnableMouse(true)
        UI.Hover(hit, function(self) UI.TipText(self, text, tip) end)
    end
    return l
end

-- a new value saved: what else it does, then the pages hear of it
local function Save(key, def, v)
    FT.S[key] = v
    if def.after then def.after(v) end
    Changed()
end

-- a typed number (a sum of money with money): clamped, saved when it changed, shown as saved
local function NumberBox(s, key, def, parse, show)
    local e
    local function Show() e:SetValue(show(FT.S[key])) end
    local function Apply()
        local v = parse(e:GetText())
        if v then
            v = math.min(def.max or v, math.max(def.min or v, v))
            if v ~= FT.S[key] then Save(key, def, v) end
        end
        Show()
    end
    e = UI.Input(s, 90, 24, "", nil, Apply)
    e:HookScript("OnEditFocusLost", Apply)
    return e, Show
end

-- each kind of control: made on the section's row, and its way to show the saved value (a refresh never overwrites
-- what you're typing)
local MAKE = {
    check = function(s, key, def, text, tip)
        local c = UI.Check(s, text, function(on) Save(key, def, on) end)
        c:SetPoint("TOPLEFT", 14, s.y - 4)
        if tip then c:SetTip(text, tip) end
        return function() c:SetChecked(FT.S[key]) end
    end,
    choice = function(s, key, def, text, tip)
        Label(s, text, tip)
        local opts = {}
        local value = def.value or function(v) return v end
        for i, o in ipairs(def.options) do opts[i] = { value(o[1]), type(o[2]) == "string" and L[o[2]] or o[2] } end
        local dd = UI.Dropdown(s, 170, opts, function(v) Save(key, def, v) end)
        dd:SetPoint("TOPRIGHT", -14, s.y)
        return function() dd:SetValue(FT.S[key]) end
    end,
    money = function(s, key, def, text, tip)
        Label(s, text, tip)
        local m
        m = UI.MoneyInput(s, function(v)
            v = v or 0
            if v ~= FT.S[key] then Save(key, def, v) end
            m:SetValue(FT.S[key])
        end)
        m:SetPoint("TOPRIGHT", -14, s.y)
        return function() if not m:HasFocus() then m:SetValue(FT.S[key]) end end
    end,
    -- (Update 121) words of the player's own: the label, the box under it the width of the section
    text = function(s, key, def, text, tip)
        Label(s, text, tip)
        s.y = s.y - 24
        local e
        local function Apply()
            local v = (e:GetText() or ""):gsub("^%s+", ""):gsub("%s+$", ""):sub(1, def.max or 200)
            if v ~= (FT.S[key] or "") then Save(key, def, v) end
        end
        e = UI.Input(s, 200, 24, def.placeholder and L[def.placeholder] or "", nil, function() Apply(); e:ClearFocus() end)
        e:SetMaxLetters(def.max or 200)
        e:ClearAllPoints()
        e:SetPoint("TOPLEFT", 14, s.y)
        e:SetPoint("TOPRIGHT", -14, s.y)
        e:HookScript("OnEditFocusLost", Apply)
        return function() if not e:HasFocus() then e:SetText(FT.S[key] or "") end end
    end,
    number = function(s, key, def, text, tip)
        Label(s, text, tip)
        local e, Show = NumberBox(s, key, def, tonumber, tostring)
        e:SetPoint("TOPRIGHT", -14 - (def.suffix and 34 or 0), s.y)
        if def.suffix then
            local unit = UI.Text(s, 12, "dim")
            unit:SetPoint("LEFT", e, "RIGHT", 8, 0)
            unit:SetText(def.suffix)
        end
        return function() if not e:HasFocus() then Show() end end
    end,
}

-- one setting on its section's row, its tip said another way there when asked (nothing when it isn't for this Wolf)
local function Add(s, key, ownTip)
    local def = SETTINGS[key]
    if def.when and not def.when() then return end
    local tip = ownTip or def.tip
    if type(tip) == "function" then tip = tip() end
    controls[#controls + 1] = MAKE[def[1]](s, key, def, L[def[2]], tip and L[tip])
    Next(s)
end

-- a row of its own: words on the left (or none), a button on the right
local function ButtonRow(s, words, label, style, onClick)
    local b = UI.Button(s, L[label], 10, 24, style or "default", onClick)
    b:FitText(24)
    b:SetPoint("TOPRIGHT", -14, s.y)
    local text = UI.Text(s, 11, "dim")
    text:SetPoint("TOPLEFT", 14, s.y - 6)
    text:SetPoint("RIGHT", b, "LEFT", -10, 0)
    if words then text:SetText(L[words]) end
    Next(s)
    return text, b
end

---------------------------------------------------------------------------
-- The rows that aren't one setting
---------------------------------------------------------------------------
-- (Update 96) the gold goal on Today
local function GoalRow(s)
    Label(s, L["Your gold goal"], L["A goal on Today in the calendar's place: epic riding, a raid night's kit or a sum, how far along you are and how long at your pace."])
    s.goalBtn = UI.Button(s, L["Pick a goal"], 10, 22, "default", function() if FT.Goal then FT.Goal.Menu() end end)
    s.goalBtn:FitText(20)
    s.goalBtn:SetPoint("TOPRIGHT", -14, s.y)
    Next(s)
end

-- what came from the guild last, and asking now
local function AskRow(s)
    T.shareText = ButtonRow(s, nil, "Ask now", nil, function() FT.Share.Ask(true) end)
end

-- how big the saved file is, and clearing this auction house's history
local function FootprintRow(s)
    T.footprint = ButtonRow(s, nil, "Clear history", "down", function()
        UI.Confirm({
            title = L["Clear history"],
            text = L["Clear Wolf's price history (day candles, intraday, order books) of this server's auction house: %s? The other auction house's, Auctionator's and Mastercraft's data stay."]:format(FT.House.Name()),
            ok = L["Clear history"],
            okStyle = "down",
            onOK = function()
                FT.Hist.ClearAll()
                FT.Tell(L["Price history cleared."])
                T.Refresh()
            end,
        })
    end)
end

-- items long gone from the auction house: their history out (a smaller saved file, a quicker login)
local function UnseenRow(s)
    T.unseen = ButtonRow(s, nil, "Remove", nil, function()
        local items, chars = FT.Hist.DropUnseen(UNSEEN_DAYS, false)
        if items == 0 then
            return FT.Tell(L["Nothing to remove: every item was seen in the last %d days (or matters to you)."]:format(UNSEEN_DAYS))
        end
        UI.Confirm({
            title = L["Remove items long gone"],
            text = L["Remove the history of %s items not seen on the auction house for %d days or more (both auction houses, about %s KB)? Those that matter to you stay: your recipes and their materials, watchlist, what you own."]:format(
                FT.Num(items), UNSEEN_DAYS, FT.Num(math.ceil(chars / 1024))),
            ok = L["Remove"],
            okStyle = "down",
            onOK = function()
                local n, c = FT.Hist.DropUnseen(UNSEEN_DAYS, true)
                FT.Tell(L["Removed the history of %s items not seen for %d days (about %s KB): the saved file is smaller from the next logout or /reload."]:format(
                    FT.Num(n), UNSEEN_DAYS, FT.Num(math.ceil(c / 1024))))
                T.unseenAt = nil
                T.Refresh()
            end,
        })
    end)
end

local function ReloadRow(s)
    ButtonRow(s, "Language and ticker changes need a reload.", "Reload UI", nil, function() ReloadUI() end)
end

-- the version, Auctionator, where the data comes from; the project's page and what's new
local function AboutRows(s)
    T.about = UI.Wrap(UI.Text(s, 11, "muted"))
    T.about:SetPoint("TOPLEFT", 14, s.y)
    T.about:SetPoint("RIGHT", -14, 0)
    T.about:SetJustifyV("TOP")
    T.about:SetHeight(6 * ROW)
    local page = UI.Button(s, FT.PUBLIC and "CurseForge" or "GitHub", 10, 24, "default", function() FT.ShowGitHub() end)
    page:FitText(28)
    page:SetPoint("BOTTOMLEFT", 14, 12)
    -- (Update 109) the Support page
    local support = UI.Button(s, L["Support"], 10, 24, "default", function() FT.ShowSupportPage() end)
    support:FitText(28)
    support:SetPoint("LEFT", page, "RIGHT", 8, 0)
    local news = UI.Button(s, L["What's new"], 10, 24, "default", function() FT.News.Show() end)
    news:FitText(28)
    news:SetPoint("BOTTOMLEFT", page, "TOPLEFT", 0, 8)
    s.y = s.y - 8 * ROW
end

---------------------------------------------------------------------------
-- The sections, in their columns: each a list of settings and rows. basic: shown when not everything is.
---------------------------------------------------------------------------
local SECTIONS = {
    { "Basics", "left", basic = true, rows = { "look", "realmType", "windowSize", "textSize", "ahBudget", "charRole", "guided",
        GoalRow, "mandate", "goldFloor", "dockAH", "meme", "tooltip", "ticker", "tickerMove", "showAdvanced" } },
    { "General", "left", rows = { "look", "autoLearn", "festive", "words", "font", "textSize", "windowSize", "scale", "ticker",
        "tickerMove", "minimap", "ahButton", "replaceAH",
        { "tooltip", tip = "Price change, RSI, the signal and the craft profit of the item." }, "questPick", "errands", "enchantCustomers", "enchantTip", "enchantTipAmount", "enchantMsg", "enchantMsgAny", "shareAPI", "versionCheck", "altCard", "shiftCard" } },
    { "Scanning", "left", rows = { "autoScan", "undercut", "deepFull", "scanPages" } },
    { "Sources", "left", rows = { "useFeed", "scanWithAuctionator", "useAuctionator" } },
    { "Prices", "left", rows = { "cheapestWay" } },
    { "Alerts", "left", basic = true, rows = { "eyeChat", "sessionPanel", "autoSession", "autoLoad",
        { "meme", tip = "TO THE MOON and RUG PULL names on the Terminal, WHALE ALERT when one seller holds most of an item, APE IN on the strongest buys." },
        "watchLive", "watchMaterials", "farmTips", "undercutAlert", "chatGroups" } },
    { "Signals", "right", rows = { "minProfit", "minMargin", "sellAbove", "buyBelow", "avgDays", "holdTrends", "outlookAnchors",
        "spikeGuard", "spikeAbove", "fallBelow", "floodAbove", "dealBelow", "dealMin" } },
    { "Exchange", "right", rows = { "sharePrices", "netRealm", "netDeals", "shareUsage", AskRow } },
    { "Data", "right", rows = { "keepDaily", "trackAll", "keepDays", FootprintRow, UnseenRow, ReloadRow } },
    { "About", "right", basic = true, rows = { AboutRows } },
}

-- a section with its rows; its height from where the rows ended
local function BuildSection(parent, spec)
    local s = Section(parent, L[spec[1]])
    for _, row in ipairs(spec.rows) do
        if type(row) == "function" then
            row(s)
        elseif type(row) == "table" then
            Add(s, row[1], row.tip)
        else
            Add(s, row)
        end
    end
    s:SetHeight(-s.y + 4)
    return s
end

function T.Build(p)
    local scroll, content = UI.ScrollArea(p)
    scroll:SetPoint("TOPLEFT", 8, -8)
    scroll:SetPoint("BOTTOMRIGHT", -8, 8)
    local cols = { left = CreateFrame("Frame", nil, content), right = CreateFrame("Frame", nil, content) }
    local built = {}
    for i, spec in ipairs(SECTIONS) do built[i] = BuildSection(cols[spec[2]], spec) end

    -- the sections of a column, one under the other, as many as show; its height
    local function Stack(col, all)
        local y = 0
        for i, spec in ipairs(SECTIONS) do
            local s = built[i]
            local shown = spec[2] == col and (all or spec.basic)
            s:SetShown(shown)
            if shown then
                s:ClearAllPoints()
                s:SetPoint("TOPLEFT", cols[col], "TOPLEFT", 0, y)
                s:SetPoint("TOPRIGHT", cols[col], "TOPRIGHT", 0, y)
                y = y - s:GetHeight() - 10
            end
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
        for i, name in ipairs({ "left", "right" }) do
            cols[name]:ClearAllPoints()
            cols[name]:SetPoint("TOPLEFT", content, "TOPLEFT", (i - 1) * (cw + 10), 0)
            cols[name]:SetWidth(cw)
        end
        local all = FT.S.showAdvanced and true or false
        local h1, h2 = Stack("left", all), Stack("right", all)
        cols.left:SetHeight(h1)
        cols.right:SetHeight(h2)
        content:SetHeight(math.max(h1, h2))
        if scroll.SetHorizontalScroll then scroll:SetHorizontalScroll(0) end
        local most = math.max(0, content:GetHeight() - scroll:GetHeight())
        if scroll:GetVerticalScroll() > most then scroll:SetVerticalScroll(most) end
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
    for _, show in ipairs(controls) do show() end
    local items, size = FT.Hist.Footprint()
    T.footprint:SetText(L["%d items, about %s KB saved"]:format(items, FT.Num(math.ceil(size / 1024))))
    -- counted at most once a minute (it reads both auction houses' data)
    if not T.unseenAt or GetTime() - T.unseenAt > 60 then
        T.unseenAt = GetTime()
        T.unseen:SetText(L["Not seen for %d+ days: %s items"]:format(UNSEEN_DAYS, FT.Num(FT.Hist.DropUnseen(UNSEEN_DAYS, false))))
    end
    local meta = FT.R().meta
    T.shareText:SetText(meta.lastPeer and L["Last received: %s from %s"]:format(FT.Ago(meta.lastPeer), meta.lastPeerFrom or "?")
        or L["Nothing received yet"])
    local lines = {
        "Wolf  ||  " .. FT.C("text", FT.VERSION_NAME) .. FT.C("dim", " (" .. FT.VERSION .. ")"),
        "Auctionator: " .. (FT.Atr.Loaded() and FT.C("up", L["connected"]) or FT.C("down", L["not loaded"])),
        -- (Dec 6) Blizzard's API terms, section 2(m): Blizzard named as the source, plainly, and no endorsement implied
        L["Auction data and recipes from Blizzard Entertainment's Game Data API. Not affiliated with or endorsed by Blizzard Entertainment."],
        L["Your own auction house scans count too (scan in Auctionator: it's taken right away)."],
        L["Type /wolf to open or close this window."],
    }
    -- (Update 84) the dial: how much of the auction house's gold Wolf has a reason for (the feed works it out daily)
    local dial = FT.Web and FT.Web.Dial and FT.Web.Dial()
    if dial then lines[#lines + 1] = L["Wolf understands %d%% of the gold the auction house moves each day."]:format(math.floor(dial.pct * 100 + 0.5)) end
    T.about:SetText(table.concat(lines, "\n"))
end

T.OnShow = T.Refresh
T.Spec = { settings = SETTINGS, sections = SECTIONS } -- (for the tests)
