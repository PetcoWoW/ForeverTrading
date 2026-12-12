-- Wolf: the main window - header with navigation, the ticker tape, pages, status bar.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

FT.Tabs = {}

-- v0.42: four tabs - Today, Market, Make gold, You (Settings behind the gear). Make gold and You are groups of
-- pages, switched by one row of buttons on each of them (UI.GroupBar): Flip it / Craft it / Farm it / Raids / PvP, and
-- Holdings / Sessions / Characters / Journal.
-- (Update 69) Today · Market · Make gold · Holdings: You is Holdings (it opens on Holdings), the Calculator is the
-- item page's Sell math
-- (Update 73) Raids and PvP are tabs of their own; Holdings always last
-- (Update 75) Raids and PvP are one tab, Raid & PvP, with the two as its sections
-- (Update 86, the Advisor update) The Desk, right after Today; (Update 89, Jay: "the Desk and Today should just get
-- merged") its list is Today's middle now, and the tab is gone (an old link to it opens Today)
local TAB_ORDER = { "today", "market", "make", "craft", "raidpvp", "you", "settings" }
FT.TAB_ORDER = TAB_ORDER
local TAB_LABELS = { today = "Today", desk = "The Desk", market = "Market", craft = "Craft", make = "Make gold", you = "Holdings", signals = "Make gold",
    calc = "Calculator", mass = "Make gold", radar = "Raid & PvP", pvp = "Raid & PvP", raidpvp = "Raid & PvP", portfolio = "Holdings", sell = "Sell", sessions = "Your runs", settings = "Settings",
    full = "Closed beta" } -- (Update 77) Wolf Lite's last tab (Extra/UI3.lua); (Update 81) Wolf Beta's

-- the groups: their sections in order { key, label, page, view (the page's own view, if it has views) }
FT.GROUPS = {
    -- (Update 72) one row, two clicks to anything: Flip (Dips, Leveling mats), Farm (Spots, Drops, Dungeons,
    -- Gathering), Raids, PvP. Crafting is its own tab.
    -- (Update 75) five sections: Spots, Drops and Gathering are one Farm (its Show picks herbs, mining, mob drops...)
    -- (Update 84) Invest (was Deals and Sells to levelers): what the leveling routes burn, and what's worth holding
    -- for later; vendor flips went to the auction house's Buy list
    -- (Update 96) a guided start: Invest and Crates once you're on step 3 (FT.Ladder, Data/Extra5.lua)
    -- (Update 115, Jay: "When they click make gold, they want to make gold") Best right now first: every way to make
    -- gold Wolf sees, ranked; Hold: what's worth buying to hold. Enchanting's materials are in Hold now (Jay: "Enchanting
    -- should just fall under invest if there is anything worth"); its page is off the bar (old links still open it)
    -- (Update 118, Jay: "just change that back to the invest tab") Invest again, with its Levelers, Futures and Hold
    -- lanes; Best right now's list stays on Today
    -- (Update 133, Jay's G1) Crafts that pay first: every recipe in Forever, every profession's, by gold a day
    make = { { "crafts", "Crafts that pay", "cpay" },
        { "levelmats", "Invest", "signals", "make", flip = "level", full = true, show = function() return not FT.Ladder or FT.Ladder.Open("levelmats") end },
        { "de", "Enchanting", "signals", "make", flip = "de", nobar = true },
        -- (Update 80) Waylaid Crates went to Craft > Grow (Update 133, Jay: crates are the rep route to recipes)
        { "spots", "Farm", "signals", "farm", farm = "spots" },
        -- (Update 115, Jay: the dungeons "doesn't seem that useful in terms of practicality") off the bar
        { "dungeons", "Dungeons", "signals", "farm", farm = "dungeons", nobar = true },
        -- (Update 85) Mass craft was a section here; (Update 133, Jay) it's Craft's cart now, open over any view
    },
    -- (Update 69) Holdings, Trades (the journal), Sessions; Characters is a view inside Holdings
    -- (Update 75) what to buy for raid night or PvP
    raidpvp = { { "raid", "Raid", "radar" }, { "pvp", "PvP", "pvp" } },
    -- (Update 84) Your runs back with what you own - shown once you've recorded a run (most players never do)
    -- (Update 96) the Book: what you hold as a fund sees it (full Wolf; on a guided start, from step 4)
    you = { { "portfolio", "Holdings", "portfolio", "portfolio" }, { "journal", "Trades", "portfolio", "journal" },
        { "fund", "The Book", "portfolio", "fund", full = true, show = function() return not FT.Ladder or FT.Ladder.Open("fund") end },
        { "sessions", "Your runs", "sessions", show = function() return FT.Session and FT.Session.List and #FT.Session.List() > 0 end } },
}
-- the group a page belongs to (the tab that lights up for it)
local GROUP_OF = { signals = "make", cpay = "make", portfolio = "you", sessions = "you", sell = "you", radar = "raidpvp", pvp = "raidpvp" }
local groupBars = { make = {}, you = {}, raidpvp = {} }
local groupLast = { make = "crafts", you = "portfolio", raidpvp = "raid" }
-- (Update 72) a section of Make gold by its old name (Flip it, Farm it, Craft it), and by a Flip / Farm mode
local OLD_MAKE = { make = "levelmats", dips = "levelmats", farm = "spots", craft = "craft", raid = "radar", pvp = "pvp", drops = "drops", gather = "gather" }
local FARM_KEY = { spots = "spots", drops = "spots", dungeons = "dungeons", all = "spots" }
FT.FARM_KEY = FARM_KEY

-- the window, the page area and the ticker over it
local win, content, ticker
-- the header's tabs, brand and gear; the status bar's two texts
local nav, brand, gearBtn, statusLeft, statusRight
local lastPage = "today"
local quickSearch
local pages = {}

-- The window's sizes (Settings > General; v0.52 moved the choice there from the header): compact, standard, or the
-- whole screen at the window's own scale. Each gives a width and a height.
local SIZES = {
    min = function() return 1100, 640 end,
    std = function() return 1240, 740 end,
    max = function(scale) return UIParent:GetWidth() / scale, UIParent:GetHeight() / scale end,
}

-- the size chosen ("min" when none or an unknown one); nil until the settings have loaded
local function SizeMode()
    if not FT.S then return nil end
    local m = FT.S.windowSize
    return SIZES[m] and m or "min"
end

-- a frame as wide as its text and some room
local function Hug(frame, fs, room)
    frame:SetWidth(math.ceil(fs:GetStringWidth()) + room)
    return frame:GetWidth()
end

---------------------------------------------------------------------------
-- Position: where a moved window was left (FT.db.frame: point, relPoint, x, y) and the way back to it. The
-- full-screen window doesn't move.
---------------------------------------------------------------------------
local function Movable()
    return win ~= nil and SizeMode() ~= "max"
end

local function SavePos()
    if not Movable() then return end
    local at = { win:GetPoint(1) }
    local p = FT.db.frame
    p.point, p.relPoint, p.x, p.y = at[1], at[3], at[4], at[5]
end

-- the saved place as SetPoint takes it (a window never moved: a little above the middle)
local function SavedPoint()
    local p = FT.db.frame
    if not p.point then return "CENTER", UIParent, "CENTER", 0, 20 end
    return p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0
end

local function PlaceWindow()
    local mode = SizeMode() or "min"
    win:ClearAllPoints()
    win:SetSize(SIZES[mode](win:GetScale()))
    if mode == "max" then
        win:SetPoint("CENTER")
    else
        win:SetPoint(SavedPoint())
    end
end

function FT.ResetWindow()
    if win then PlaceWindow() end
end

-- A page's hook (Build, OnLayout, OnShow, OnItems...; a list: the first the tab has) on the page, with any more
-- arguments. An error is reported, never raised: one broken page doesn't take the window down. False when the tab
-- has no such hook (or no page yet).
local function PageHook(name, page, hook, ...)
    local tab = FT.Tabs[name]
    if not (tab and page) then return false end
    local fn
    for _, h in ipairs(type(hook) == "table" and hook or { hook }) do fn = fn or tab[h] end
    if not fn then return false end
    local ok, err = pcall(fn, page, ...)
    if not ok then FT.Error(err) end
    -- (Update 132, Midas's lesson) a page that breaks says so on itself, in a small card at its foot - what broke, in
    -- a line - and everything else keeps working; the card goes the next time the page draws cleanly
    if hook == "Refresh" or (type(hook) == "table" and hook[#hook] == "Refresh") or hook == "OnShow" or hook == "Build" then
        local card = page.errCard
        if not ok then
            if not card then
                card = CreateFrame("Frame", nil, page)
                card:SetPoint("BOTTOMLEFT", 12, 12)
                card:SetPoint("BOTTOMRIGHT", -12, 12)
                card:SetHeight(UI.RowH(40))
                card:SetFrameLevel(page:GetFrameLevel() + 30)
                UI.Fill(card, "bg2", 0.97, nil, 4)
                UI.Border(card, "down", 0.6, nil, 4)
                card.text = UI.Text(card, 11, "text")
                card.text:SetPoint("LEFT", 12, 0)
                card.text:SetPoint("RIGHT", -12, 0)
                if card.text.SetWordWrap then card.text:SetWordWrap(false) end
                page.errCard = card
            end
            local line = tostring(err or "?"):gsub("^[^:]*%.lua:%d+: ", ""):sub(1, 140)
            card.text:SetText(FT.C("down", L["Part of this page broke"]) .. FT.C("dim", "  ·  ") .. line .. FT.C("dim", "  ·  " .. L["the rest of Wolf works; /wolf debug tells more"]))
            card:Show()
        elseif card then
            card:Hide()
        end
    end
    return true
end

-- the open page's hook
local function OpenPageHook(hook, ...)
    return PageHook(FT.currentTab, pages[FT.currentTab], hook, ...)
end

-- the pages lay themselves out for the size (compact: charts only)
local function LayoutPages()
    for name, p in pairs(pages) do
        if p.built then PageHook(name, p, "OnLayout") end
    end
end

-- the brand: its name only in the full-screen window, else the coin (the pages' names need the room); in the
-- compact window the auction house pill is its light alone
function FT.LayoutBrand()
    if not brand then return end
    local roomy = FT.WindowMaximized()
    -- the classic look's banner carries the name, but it's off the screen when the window fills it
    if win and win.banner then win.banner:SetShown(not roomy) end
    brand.word:SetShown(roomy)
    FT.UpdateAHPill()
    -- (the classic portrait's gold ring reaches past the picture)
    local gap = roomy and 17 or (UI.Classic() and 18 or 10)
    brand.pill:ClearAllPoints()
    brand.pill:SetPoint("LEFT", roomy and brand.word or brand.logo, "RIGHT", gap, 0)
end

function FT.SetWindowSize(mode)
    FT.S.windowSize = mode
    if not win then return end
    PlaceWindow()
    LayoutPages()
    FT.LayoutBrand()
    FT.UpdateScanBox()
end

-- the window's size, for the pages: the whole screen; the compact one (the order book and the cards under the
-- charts make way)
function FT.WindowMaximized()
    return SizeMode() == "max"
end

function FT.Compact()
    return SizeMode() == "min"
end

---------------------------------------------------------------------------
-- Ticker tape: watchlist first, then what you own, then the day's biggest movers. The entries hang on one strip
-- that slides left (one anchor a frame); an entry is placed again only when it goes off the left edge and comes
-- round after the last one.
---------------------------------------------------------------------------
local TAPE_H, GAP = 26, 34 -- an entry's height; the room between two entries

-- frame's left edge `x` along to's
local function Pin(frame, to, x)
    frame:ClearAllPoints()
    frame:SetPoint("LEFT", to, "LEFT", x, 0)
end

-- the fade over one end of the tape, into the tape's own colour
local function Fade(t, side)
    local f = UI.Tex(t, "OVERLAY", "bg1", 1, 7)
    f:SetPoint("TOP" .. side)
    f:SetPoint("BOTTOM" .. side)
    f:SetWidth(30)
    local solidLeft = side == "LEFT"
    UI.Gradient(f, "HORIZONTAL", "bg1", solidLeft and 1 or 0, solidLeft and 0 or 1)
    return f
end

-- an entry: its item opens on click and shows on hover; the tape stops under the mouse so it is easy to click
-- (Settings: keep it moving). One without an item (the "no data yet" line) takes no mouse.
local function NewEntry(t)
    local e = CreateFrame("Button", nil, t)
    e:SetHeight(TAPE_H)
    e.text = UI.Text(e, 11, "text")
    e.text:SetPoint("LEFT")
    e:SetScript("OnClick", function(self) FT.OpenItem(self.itemID) end)
    e:SetScript("OnEnter", function(self)
        t.paused = not FT.S.tickerMove
        UI.TipItem(self, self.itemID, "ANCHOR_BOTTOM")
    end)
    e:SetScript("OnLeave", function()
        t.paused = false
        GameTooltip:Hide()
    end)
    return e
end

-- the entry leftmost on the screen: where it stands on the strip and its item
local function LeftmostShown(t)
    local x, id
    for i = 1, #(t.list or {}) do
        local e = t.entries[i]
        local onScreen = e and e.x and e.w and e.x + e.w + t.offset >= 0
        if onScreen and (not x or e.x < x) then x, id = e.x, e.itemID end
    end
    return x, id
end

-- the list turned to start at the item (unchanged when it isn't there or is first already)
local function StartingAt(list, id)
    for k, item in ipairs(list) do
        if item.id == id and k > 1 then
            local turned = {}
            for i = k, #list do turned[#turned + 1] = list[i] end
            for i = 1, k - 1 do turned[#turned + 1] = list[i] end
            return turned
        end
    end
    return list
end

-- far along: the strip back to the start, the entries kept where they are on the screen
local function Rebase(t)
    for i = 1, #t.list do
        local e = t.entries[i]
        e.x = e.x + t.offset
        Pin(e, t.strip, e.x)
    end
    t.right = t.right + t.offset
    t.offset = 0
end

-- each frame: the strip slides `speed` pixels a second (a hitch moves it a tenth of a second at most)
local function Roll(t, elapsed)
    local n = t.list and #t.list or 0
    local W = t:GetWidth()
    -- still: under the mouse, nothing on it, or all of it fits
    if t.paused or n == 0 or (t.total or 0) <= W then return end
    t.offset = t.offset - t.speed * math.min(elapsed, 0.1)
    if t.offset < -10000 then Rebase(t) end
    Pin(t.strip, t, t.offset)
    for i = 1, n do
        local e = t.entries[i]
        if e.x + e.w + t.offset < 0 then
            -- gone past the left edge: round to after the last one (never onto the screen's right part)
            e.x = math.max(t.right + GAP, W - t.offset)
            t.right = e.x + e.w
            Pin(e, t.strip, e.x)
        end
        -- (clients that can't clip a frame's children: an entry shows only when it is wholly inside)
        if not t.clips then
            local sx = e.x + t.offset
            e:SetShown(sx >= 0 and sx + e.w <= W)
        end
    end
end

local function BuildTicker(parent)
    local t = CreateFrame("Frame", nil, parent)
    t:SetHeight(TAPE_H)
    -- solid in both looks: the fades at its ends are the same colour
    if UI.Classic() then
        t.bg = UI.Tex(t, "BACKGROUND", "bg1", 1, -8)
        t.bg:SetAllPoints()
    else
        UI.Fill(t, "bg1", nil, "none")
    end
    t.clips = t.SetClipsChildren ~= nil and pcall(t.SetClipsChildren, t, true)
    t.entries = {}
    t.speed = 18 -- v0.42: slower (was 28)
    t.offset = 0
    Fade(t, "LEFT")
    Fade(t, "RIGHT")
    t.strip = CreateFrame("Frame", nil, t)
    t.strip:SetSize(1, TAPE_H)

    -- New entries keep the tape where it is: they start where the leftmost one on the screen stands, from that
    -- same item when it's still in the list (a refresh used to send the tape back to the start)
    function t:SetEntries(list)
        local leftX, leftID = LeftmostShown(self)
        if leftX and #list > 0 then
            list = StartingAt(list, leftID)
        else
            self.offset = 0
        end
        self.list = list
        Pin(self.strip, self, self.offset)
        local start = leftX or 12
        local x = start
        for i, item in ipairs(list) do
            local e = self.entries[i] or NewEntry(self)
            self.entries[i] = e
            e.itemID = item.id
            e:EnableMouse(item.id ~= nil)
            e.text:SetText(item.text)
            e.x, e.w = x, Hug(e, e.text, 4)
            x = x + e.w + GAP
            Pin(e, self.strip, e.x)
            e:Show()
        end
        UI.HideFrom(self.entries, #list + 1)
        self.total = x - start + 12 -- how long the whole tape is (all of it fits: it stands still)
        self.right = x - GAP -- the right edge of the last entry, on the strip
    end

    t:SetScript("OnUpdate", FT.Safe(Roll)) -- (Update 85.4: FT.Safe - an error stops it instead of repeating every frame)
    return t
end

local function TickerText(id, price, ch)
    local sym = FT.Symbol(id)
    local name = sym ~= "" and FT.C("accent", "$" .. sym) or FT.C("muted", FT.Trunc(FT.Item(id) or ("#" .. id), 20))
    return name .. "  " .. FT.Money(price, "short") .. "  " .. FT.Pct(ch)
end

local STAR, OWNED = "|cfff0b90b*|r ", "|cff0ecb81•|r " -- the watchlist's mark, the holdings'

function FT.UpdateTicker()
    if not (ticker and FT.S.ticker) then return end
    local list, seen = {}, {}
    -- an item on the tape, once; true when it went on
    local function Add(id, price, ch, mark)
        if seen[id] then return false end
        seen[id] = true
        list[#list + 1] = { id = id, text = (mark or "") .. TickerText(id, price, ch) }
        return true
    end
    for id in pairs(FT.db.watch) do
        local row = FT.Market.Row(id) or {}
        local price = row.price or FT.Price(id)
        if price then Add(id, price, row.ch1, STAR) end
    end
    -- what you own, the most valuable first (eight at most)
    local owned = 0
    for _, h in ipairs((FT.Port.Rows())) do
        if owned >= 8 then break end
        local row = FT.Market.Row(h.id) or {}
        if Add(h.id, h.price, row.ch1, OWNED) then owned = owned + 1 end
    end
    -- the risers, then the fallers
    local movers = 0
    for _, rising in ipairs({ true, false }) do
        for _, r in ipairs(FT.Market.Movers(8, "ch1", rising)) do
            if r.ch1 ~= 0 and (r.ch1 > 0) == rising and Add(r.id, r.price, r.ch1) then movers = movers + 1 end
        end
    end
    -- no moves known yet (the first days of prices - of this auction house too): the most valuable listings
    if movers == 0 then
        for _, r in ipairs(FT.Market.TopByValue(14)) do Add(r.id, r.price, r.ch1) end
    end
    if #list == 0 then
        list[1] = { text = FT.C("dim", L["No market data yet: it comes with the next update, or scan in Auctionator."]) }
    end
    ticker:SetEntries(list)
end

---------------------------------------------------------------------------
-- Status (header dot + bottom bar)
---------------------------------------------------------------------------
-- a time's colour by its age: green under an hour, `mid` until `hours` hours, red after (grey: none)
local function AgeColor(t, mid, hours)
    if not t then return "dim" end
    local age = time() - t
    return (age < 3600 and "up") or (age < hours * 3600 and mid) or "down"
end

function FT.UpdateStatus()
    if not win then return end
    -- where the prices come from: Blizzard's (the price feed), your own scan (Auctionator's count), the market;
    -- the newer of the two in green (Update 74, the UI study: on the line's hover)
    local feedT = FT.Feed.On() and FT.Feed.Time() or nil
    local own = FT.ScanTime()
    local function Age(label, t, used)
        if not t then return FT.C("dim", label .. ": " .. L["none"]) end
        return FT.C(used and "up" or "muted", label) .. " " .. FT.C(used and "text" or "muted", FT.Ago(t))
    end
    local rows = FT.Market.Rows()
    FT.statusParts = {
        Age(L["Blizzard API"], feedT, feedT and feedT >= (own or 0)),
        Age(L["Your AH scan"], own, own and own > (feedT or 0)),
        rows and L["Market: %s items"]:format(FT.Num(#rows)) or nil,
    }
    -- the line itself: how fresh the prices are
    local newest = math.max(feedT or 0, own or 0)
    if newest == 0 then
        statusLeft:SetText(FT.C("dim", L["No prices yet"]))
        return
    end
    local fresh = time() - newest < 60
    local text = fresh and L["Prices just in"] or L["Prices %s old"]:format((FT.Ago(newest):gsub(" ago$", "")))
    statusLeft:SetText(FT.C(AgeColor(newest, "muted", 12), text))
end

---------------------------------------------------------------------------
-- The scan in the header: Stop, a progress bar and what it's doing, in place of the search box while it runs
---------------------------------------------------------------------------
local scanBox

local function BuildScanBox(header, rightOf)
    local f = CreateFrame("Frame", nil, header)
    f:SetSize(280, 40)
    f:SetPoint("RIGHT", rightOf, "LEFT", -12, 0)
    f.stop = UI.Button(f, L["Stop"], 10, 22, "down", function() FT.Scanner.Stop("user") end)
    f.stop:FitText(20)
    f.stop:SetPoint("RIGHT")
    -- the bar beside Stop, along its foot (a split bar: what's done, what's left); the words over the bar
    f.bar = UI.SplitBar(f, 160, 4)
    f.bar:SetPoint("BOTTOMRIGHT", f.stop, "BOTTOMLEFT", -10, 3)
    f.text = UI.Text(f, 10, "muted", "RIGHT")
    f.text:SetPoint("BOTTOMRIGHT", f.bar, "TOPRIGHT", 0, 4)
    f.text:SetWidth(160)
    -- five times a second, only while a scan runs (and once as it ends): the rest comes with the events
    UI.Every(f, 0.2, function()
        local busy = FT.Scanner.mode ~= nil
        if busy or f.busy then
            f.busy = busy
            FT.UpdateScanBox()
        end
    end)
    scanBox = f
    return f
end

-- (Update 86) a page opened from The Desk with the header's search already on the thing it points at (a farm spot)
function FT.FilterPage(text)
    if not quickSearch then return end
    quickSearch:SetText(text or "")
    if FT.QuickSearchTyped then FT.QuickSearchTyped(quickSearch, text or "") end
end

function FT.UpdateQuickSearch()
    if not quickSearch then return end
    -- (Update 77) on every page, Market included: one search box, always in the same place
    local show = not (FT.Scanner and FT.Scanner.mode ~= nil)
    -- (Update 87) Market has its own box over its list: the header's would be a second one
    if FT.currentTab == "market" then show = false end
    if not show and quickSearch:HasFocus() then quickSearch:ClearFocus() end
    quickSearch:SetShown(show)
end

function FT.UpdateScanBox()
    local f = scanBox
    if not f then return end
    FT.UpdateQuickSearch()
    local running = FT.Scanner.mode ~= nil
    for _, part in ipairs({ f, f.stop, f.bar, f.text }) do part:SetShown(running) end
    if not running then return end
    local done, text = FT.Scanner.Progress()
    done = math.max(0, math.min(1, done or 0))
    f.bar:Set({ { done, "accent" }, { 1 - done, "bg3" } })
    f.text:SetText(text or "")
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
-- a band across the window inside its edge, at the top or the bottom: its outer corners rounded like the
-- window's, a rule along its inner side
local function Band(side, height, color)
    local f = CreateFrame("Frame", nil, win)
    local y = side == "TOP" and -UI.INSET or UI.INSET
    f:SetPoint(side .. "LEFT", UI.INSET, y)
    f:SetPoint(side .. "RIGHT", -UI.INSET, y)
    f:SetHeight(height)
    UI.Fill(f, color, nil, side:lower(), UI.RADIUS - UI.INSET)
    local inner = side == "TOP" and "BOTTOM" or "TOP"
    local rule = UI.HLine(f)
    rule:SetPoint(inner .. "LEFT")
    rule:SetPoint(inner .. "RIGHT")
    return f
end

-- a soft rounded square behind a button
local function SoftBack(b)
    local t = UI.RoundTex(b, "BACKGROUND", "bg2", 1)
    t:SetAllPoints()
    return t
end

-- a small button of the header: a shape drawn in lines, the soft square behind it under the mouse, a tooltip
local function HeaderButton(header, size, Shape, tip, onClick)
    local b = CreateFrame("Button", nil, header)
    b:SetSize(size, size)
    b.hover = SoftBack(b)
    b.hover:Hide()
    b.shape = Shape(b)
    b.shape:SetPoint("CENTER")
    -- lit while its page is open, brighter under the mouse
    function b:Update()
        local lit = self.lit and self.lit()
        self.shape:SetColor(lit and "accent" or (self:IsMouseOver() and "text" or "muted"))
    end
    b:SetScript("OnEnter", function(self)
        self.hover:Show()
        self:Update()
        UI.TipText(self, tip)
    end)
    b:SetScript("OnLeave", function(self)
        self.hover:Hide()
        self:Update()
        GameTooltip:Hide()
    end)
    b:SetScript("OnClick", onClick)
    return b
end


-- the tabs: every page but Settings (the gear); Lite's Full version tab in gold (Update 77)
local function NavItems()
    local items = {}
    for _, key in ipairs(TAB_ORDER) do
        if key ~= "settings" then
            local label = L[TAB_LABELS[key]]
            items[#items + 1] = { key, key == "full" and FT.C("accent", label) or label }
        end
    end
    return items
end

-- (Update 75) each tab says what it's for, on its hover: one line, so nobody has to open a tab to learn it
local function TabPurposes()
    local purpose = {
        today = L["Your gold, what changed and your next three moves."],
        desk = L["Wolf runs your fund: where to go and what to do with the time you have."],
        market = L["Any item: its price, whether to buy, how it's made and where it comes from."],
        make = L["Ways to make gold: cheap buys to resell, enchanting, farms and dungeons."],
        craft = L["Level a profession for less, and the crafts that pay."],
        raidpvp = L["What to buy for raid night or PvP, and what it costs."],
        you = L["What you own and what you traded."],
    }
    for _, b in ipairs(nav.tabs or {}) do
        local line = b.key and purpose[b.key]
        if line then
            b:HookScript("OnEnter", function(self)
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:AddLine(L[TAB_LABELS[self.key]] or self.key, 1, 0.82, 0)
                UI.TipWords(line, true)
                GameTooltip:Show()
            end)
            b:HookScript("OnLeave", function() GameTooltip:Hide() end)
        end
    end
end

-- (Update 86.1, Jay: Holdings ran into the arrows) the tabs fit what's left of the bar, at every window size.
-- (Update 87, Jay: "Holdings clips with the arrows" again in game) it ran only when the header changed size: the
-- light beside the name ("New prices: click") grows after, and pushes the tabs right with nothing to fit them
-- again; and on the frame the window opened the bar wasn't laid out yet, so the fit gave up. Now it fits again
-- whenever anything in the bar changes width, and tries again a moment later until the bar has its places.
local SEARCH_W, SEARCH_MIN = 210, 120
local fitTries = 0
local function FitNav()
    local back = FT.NavBackButton
    if not (nav and nav.Fit and back) then return end
    if not (nav:GetLeft() and back:GetLeft()) then
        fitTries = fitTries + 1
        if fitTries <= 20 then C_Timer.After(0.1, FitNav) end
        return
    end
    fitTries = 0
    -- (Jay: "market missing search bar") the search box at full width first; if the tabs still don't fit at their
    -- smallest, it gives up some of its width (never under SEARCH_MIN) rather than sitting under them
    quickSearch:SetWidth(SEARCH_W)
    local room = back:GetLeft() - nav:GetLeft() - 14
    local need = nav:Fit(room)
    if not (need and need > room) then return end
    local over = math.ceil(need - room)
    quickSearch:SetWidth(math.max(SEARCH_MIN, SEARCH_W - over))
    -- the narrower box moves the arrows on the next frame: fit to where they'll be
    nav:Fit(room + math.min(over, SEARCH_W - SEARCH_MIN))
end
local function FitSoon()
    C_Timer.After(0, FitNav)
    C_Timer.After(0.3, FitNav)
end

local function BuildHeader()
    local header = Band("TOP", 44, "bg0")
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() if Movable() then win:StartMoving() end end)
    header:SetScript("OnDragStop", function()
        win:StopMovingOrSizing()
        SavePos()
    end)

    -- the brand: the game's black wolf icon (the classic look: a round portrait in the gold ring) and the name
    local logo = UI.Classic() and UI.Portrait(header, 22, FT.LOGO) or UI.Icon(header, 24)
    logo:SetIcon(FT.LOGO)
    logo:SetPoint("LEFT", UI.Classic() and 10 or 14, 0)
    local word = UI.Text(header, 15, "accent")
    word:SetPoint("LEFT", logo, "RIGHT", UI.Classic() and 18 or 10, 0)
    word:SetText("WOLF")
    local pill = FT.BuildAHPill(header)
    brand = { logo = logo, word = word, pill = pill }
    FT.LayoutBrand()
    -- (Update 99) the header built: what dresses it (the festive season, Extra/Logic15.lua) hears it
    FT.Fire("FT_HEADER_BUILT", header, win)

    nav = UI.NavTabs(header, NavItems(), function(key)
        -- Market from the tabs: its home, the overview (an item opened from elsewhere goes straight to the item)
        if key == "market" and FT.Tabs.market and FT.Tabs.market.Home then FT.Tabs.market.Home() end
        FT.SelectTab(key)
    end)
    nav:SetPoint("LEFT", pill, "RIGHT", 14, 0)
    TabPurposes()

    -- on the right, from the edge in: close, Settings (the gear: again, back to the page you were on), the Wolf
    -- Pack (Update 82, Extra\UI7.lua; not in Wolf Beta), the search box or the scan
    local close = UI.CloseButton(header, function() win:Hide() end)
    close:SetPoint("RIGHT", UI.Classic() and -4 or -8, 0)
    gearBtn = HeaderButton(header, 28, function(b) return UI.Gear(b, 18, "muted") end, L["Settings"], function()
        FT.SelectTab(FT.currentTab == "settings" and lastPage or "settings")
    end)
    gearBtn.lit = function() return FT.currentTab == "settings" end
    gearBtn:SetPoint("RIGHT", close, "LEFT", -6, 0)
    local packBtn = FT.PackPanel and FT.PackPanel.Button and FT.PackPanel.Button(header)
    if packBtn then packBtn:SetPoint("RIGHT", gearBtn, "LEFT", -6, 0) end
    local rightOf = packBtn or gearBtn

    -- v0.43: search from any page. (v0.61) What you type shows the items it finds under the box (Extra\UI2.lua),
    -- and only picking one opens it - Back returns you to where you were. Hidden on Market (its own box) and
    -- while a scan shows its progress here.
    quickSearch = UI.Input(header, SEARCH_W, 24, L["Search any item..."], function(text)
        if FT.QuickSearchTyped then FT.QuickSearchTyped(quickSearch, text) end
    end, function()
        if FT.QuickSearchEnter then FT.QuickSearchEnter(quickSearch) end
    end)
    quickSearch:SetPoint("RIGHT", rightOf, "LEFT", -12, 0)
    -- (Update 75) an x while there's text: clears the box and the page it filters
    UI.ClearButton(quickSearch, function() if FT.ClearPageFilter then FT.ClearPageFilter() end end)

    BuildScanBox(header, rightOf)
    FT.UpdateScanBox()

    -- what the tour points at
    FT.MainRefs = { nav = nav, pill = pill, gear = gearBtn, scan = scanBox, search = quickSearch }
    if FT.BuildNav then FT.BuildNav(header, quickSearch, win) end
    header:HookScript("OnSizeChanged", FitSoon)
    pill:HookScript("OnSizeChanged", FitSoon)
    return header
end

-- links in the status bar: their colour, the text's on hover
local function StatusLink(status, text, color, onClick)
    local b = CreateFrame("Button", nil, status)
    b:SetHeight(20)
    b.text = UI.Text(b, 10, color)
    b.text:SetPoint("CENTER")
    function b:Say(t)
        self.text:SetText(t)
        Hug(self, self.text, 12)
    end
    b:Say(text)
    b:SetScript("OnEnter", function(self) UI.SetTextColor(self.text, "text") end)
    b:SetScript("OnLeave", function(self) UI.SetTextColor(self.text, color) end)
    b:SetScript("OnClick", onClick)
    return b
end

-- the bottom bar: how fresh the prices are (where they came from on its hover), the version, the project's page
-- and, when one was heard of, the newer version
local function BuildStatus()
    local status = Band("BOTTOM", 22, "bg1")
    statusLeft = UI.Text(status, 10, "muted")
    statusLeft:SetPoint("LEFT", 12, 0)
    local hover = CreateFrame("Frame", nil, status)
    hover:SetPoint("TOPLEFT", statusLeft, "TOPLEFT", -4, 4)
    hover:SetPoint("BOTTOMRIGHT", statusLeft, "BOTTOMRIGHT", 4, -4)
    hover:EnableMouse(true)
    hover:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(L["Where the prices come from"], 1, 0.82, 0)
        for _, p in ipairs(FT.statusParts or {}) do UI.TipWords(p) end
        GameTooltip:Show()
    end)
    hover:SetScript("OnLeave", function() GameTooltip:Hide() end)

    statusRight = UI.Text(status, 10, "dim", "RIGHT")
    statusRight:SetPoint("RIGHT", -12, 0)
    statusRight:SetText(FT.VERSION_NAME .. "   /wolf")
    local function Home() FT.ShowGitHub() end
    local page = StatusLink(status, FT.PUBLIC and "CurseForge" or "GitHub", "muted", Home)
    page:SetPoint("RIGHT", statusRight, "LEFT", -12, 0)
    -- (Update 109, Jay) Support: who Wolf's maker is, and the CurseForge page (nothing to buy, nothing asked)
    local support = StatusLink(status, L["Support"], "muted", function() FT.ShowSupportPage() end)
    support:SetPoint("RIGHT", page, "LEFT", -12, 0)
    local newer = StatusLink(status, "", "up", Home)
    newer:SetPoint("RIGHT", support, "LEFT", -8, 0)
    local function ShowNewer()
        -- (Update 109) the CurseForge build: the CurseForge app brings its updates, a few hours after others hear of them
        local v = not FT.PUBLIC and FT.Ver.Newest()
        newer:SetShown(v ~= nil)
        if v then newer:Say(string.format(L["%s is out"], FT.UpdateName(v))) end
    end
    ShowNewer()
    FT.On("FT_NEWER_VERSION", ShowNewer)
    return status
end

local function Build()
    UI.ResolveFont()
    win = CreateFrame("Frame", "WolfOfBootyBayFrame", UIParent, UI.EdgeTemplate())
    win:SetFrameStrata("HIGH")
    win:SetToplevel(true)
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:SetScale(FT.S.scale or 1)
    PlaceWindow()
    UI.Skin(win, "window", "bg0")
    -- (v0.53: no title banner over the top edge - the header has the logo, and drags the window)
    table.insert(UISpecialFrames, "WolfOfBootyBayFrame")
    if FT.EscSync then FT.EscSync() end

    -- top to bottom: the header, the ticker tape (a hairline when it's off), the pages, the status bar
    local header = BuildHeader()
    ticker = BuildTicker(win)
    FT.MainRefs.tape = ticker
    ticker:SetPoint("TOPLEFT", header, "BOTTOMLEFT")
    ticker:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT")
    if not FT.S.ticker then
        ticker:SetHeight(1)
        ticker:Hide()
    end
    local under = UI.HLine(win)
    under:SetPoint("TOPLEFT", ticker, "BOTTOMLEFT")
    under:SetPoint("TOPRIGHT", ticker, "BOTTOMRIGHT")
    local status = BuildStatus()
    content = CreateFrame("Frame", nil, win)
    content:SetPoint("TOPLEFT", under, "BOTTOMLEFT")
    content:SetPoint("BOTTOMRIGHT", status, "TOPRIGHT")

    hooksecurefunc(FT, "SelectTab", function() C_Timer.After(0, FitNav) end)
    win:SetScript("OnShow", function()
        FT.UpdateStatus()
        FT.UpdateScanBox()
        FT.UpdateTicker()
        FT.Market.EnsureFresh()
        FitSoon()
    end)
    win:SetScript("OnHide", function()
        -- (Update 109) when it was closed: a long break opens on Today
        if FT.db then FT.db.ui = FT.db.ui or {}; FT.db.ui.closedAt = time() end
        UI.CloseMenu()
        win:StopMovingOrSizing()
        -- closing the terminal with the game's window hidden behind it: the visit is over
        -- (not the hiding right after the window is made)
        if win.ready then FT.LeaveAH() end
        -- (Update 69) where you were: the next open starts there
        if win.ready and FT.db then
            FT.db.ui = FT.db.ui or {}
            local place = FT.Place(true)
            if place and FT.currentTab ~= "settings" then FT.db.ui.place = place end
        end
    end)
    win:Hide()
    win.ready = true
end

-- a page: made the first time it's asked for (its tab builds into it)
local function Page(name)
    if not pages[name] then
        local p = CreateFrame("Frame", nil, content)
        p:SetAllPoints()
        pages[name] = p
        PageHook(name, p, "Build")
        p.built = true
    end
    return pages[name]
end

-- only this page on the screen
local function ShowOnly(name)
    local page = Page(name)
    for _, p in pairs(pages) do p:SetShown(p == page) end
    return page
end

-- a section of a group: its page, then its view; every bar of the group shows it
function FT.ShowSub(group, key)
    -- (Update 133) Mass craft and Waylaid Crates moved to Craft: the cart, and Grow's crate route
    if group == "make" and (key == "mass" or key == "crates") then
        FT.SelectTab("craft")
        local C = FT.Tabs.craft
        if key == "mass" and C and C.ToggleCart then C.ToggleCart(true) end
        if key == "crates" and C and C.ShowCrates then C.ShowCrates(true) end
        return
    end
    if group == "make" and OLD_MAKE[key] then
        if key == "craft" then FT.SelectTab("craft"); if FT.Tabs.craft and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("recipes") end return end
        -- (Update 73) Raids and PvP: tabs of their own
        if key == "raid" or key == "pvp" then FT.SelectTab(key == "raid" and "radar" or "pvp") return end
        -- (Update 75) Drops and Gathering: Farm, its Show on mob drops / everything
        if key == "drops" or key == "gather" then
            FT.ShowSub("make", "spots")
            local S = FT.Tabs.signals
            if S and S.SetFarmMode then S.SetFarmMode(key == "drops" and "drops" or "spots") end
            return
        end
        if key == "farm" then
            local m = FT.Tabs.signals and FT.Tabs.signals.FarmMode and FT.Tabs.signals.FarmMode()
            key = FARM_KEY[m or ""] or "spots"
        elseif key == "make" then
            key = "levelmats"
        end
    end
    -- (Update 84) a section that isn't there (Deals went; Wolf Beta has no Invest): the group's first one
    local found
    for _, e in ipairs(FT.GROUPS[group] or {}) do
        if e[1] == key and not (e.show and not e.show()) then found = true end
    end
    if not found then
        -- (Update 85) a section of the same page first (Wolf Beta's Make gold falls back to Enchanting, as before
        -- Mass craft came in)
        for pass = 1, 2 do
            for _, e in ipairs(FT.GROUPS[group] or {}) do
                if not found and not (e.show and not e.show()) and (pass == 2 or e[3] == "signals" or group ~= "make") then
                    key, found = e[1], true
                end
            end
        end
    end
    for _, e in ipairs(FT.GROUPS[group] or {}) do
        if e[1] == key then
            if FT.Net and FT.Net.CountPage then FT.Net.CountPage(TAB_LABELS[group] .. " > " .. e[2]) end
            groupLast[group] = key
            if FT.db then FT.db.ui = FT.db.ui or {}; FT.db.ui.groupLast = groupLast end
            FT.SelectTab(e[3])
            local tab = FT.Tabs[e[3]]
            if e[4] and tab and tab.SetView then tab.SetView(e[4]) end
            -- (Update 72) the section is a mode of its page: Flip's Dips or Leveling mats, Farm's four
            if e.flip and tab and tab.SetFlipMode then tab.SetFlipMode(e.flip) end
            -- (Update 75: Farm holds spots and mob drops; either one is Farm)
            local cur = tab and tab.FarmMode and tab.FarmMode()
            local same = cur == e.farm or (e.farm == "spots" and cur == "drops")
            if e.farm and tab and tab.SetFarmMode and not same then tab.SetFarmMode(e.farm) end
            for _, b in ipairs(groupBars[group]) do b:SetValue(key) end
            return
        end
    end
end

-- the row of section buttons of a group, for a page of it (its value follows whichever section shows)
function UI.GroupBar(parent, group)
    local opts = {}
    for _, e in ipairs(FT.GROUPS[group]) do
        -- (Update 115) nobar: reachable (links, item pages) but not on the bar
        if not (e.show and not e.show()) and not e.nobar then
            if e.label then opts[#opts + 1] = { label = e.label ~= "" and L[e.label] or " " } end
            opts[#opts + 1] = { e[1], L[e[2]] }
        end
    end
    local bar = UI.Segmented(parent, opts, function(v) FT.ShowSub(group, v) end, 22)
    bar:SetValue(groupLast[group])
    table.insert(groupBars[group], bar)
    return bar
end

-- (for the tests) the section bars of a group
function FT.GroupBarsOf(group) return groupBars[group] end

-- (v0.61) where you are, for Back and Forward (Extra\UI2.lua): the page, its section, the item open on Market,
-- Farm it's mode; nil while the window is closed
function FT.Place(evenHidden)
    if not (win and (evenHidden or win:IsShown()) and FT.currentTab) then return nil end
    local tab = FT.currentTab
    local p = { tab = tab }
    local g = GROUP_OF[tab]
    if g then p.group, p.sub = g, groupLast[g] end
    if tab == "market" and FT.Tabs.market and FT.Tabs.market.CurrentItem then p.item = FT.Tabs.market.CurrentItem() end

    -- (Update 69) the page's own view: Craft it's (recipes, queue, Level it up...), Holdings' by character
    if tab == "craft" and FT.Tabs.craft and FT.Tabs.craft.View then p.view = FT.Tabs.craft.View() end
    if tab == "portfolio" and FT.Tabs.portfolio and FT.Tabs.portfolio.View and FT.Tabs.portfolio.View() == "chars" then p.view = "chars" end
    return p
end

-- a place in words: "Make gold › Farm it › Dungeons", "Market › Arcanite Bar"
function FT.PlaceName(p)
    if not p then return "" end
    local bits = { L[TAB_LABELS[p.group or p.tab] or p.tab] or p.tab }
    if p.group then
        for _, e in ipairs(FT.GROUPS[p.group] or {}) do if e[1] == p.sub then bits[#bits + 1] = L[e[2]] end end
    end
    if p.farm and FT.Tabs.signals.FarmModeName then bits[#bits + 1] = FT.Tabs.signals.FarmModeName(p.farm) end
    if p.item then bits[#bits + 1] = FT.Name(p.item) or "?" end
    return table.concat(bits, " › ")
end

-- a page's own view changed (from inside it): the group's bars follow
function FT.GroupShows(group, key)
    if not FT.GROUPS[group] then return end
    groupLast[group] = key
    for _, b in ipairs(groupBars[group]) do b:SetValue(key) end
end

function FT.SelectTab(name, ...)
    local t0 = debugprofilestop and debugprofilestop()
    local r = FT.SelectTabNow(name, ...)
    if t0 and debugprofilestop then FT.lastPageMs, FT.lastPage = debugprofilestop() - t0, FT.currentTab end
    return r
end
function FT.SelectTabNow(name)
    -- a group's tab: the section shown there last
    if FT.GROUPS[name] then
        local saved = FT.db and FT.db.ui and FT.db.ui.groupLast
        -- (v0.51: Coming up came apart - its farms are Farm it's Next week, its raids Raids)
        if saved then for g, k in pairs(saved) do groupLast[g] = (k == "coming") and "raid" or k end end
        -- (Update 72) a section from before: its new name
        if name == "make" and (OLD_MAKE[groupLast.make or ""] or groupLast.make == "raid" or groupLast.make == "pvp") then
            groupLast.make = groupLast.make == "farm" and "spots" or "levelmats"
        end
        return FT.ShowSub(name, groupLast[name])
    end
    if not FT.Tabs[name] or name == "desk" then name = "today" end
    FT.currentTab = name
    -- (Update 69) the page counts (no names; Settings > Exchange)
    if FT.Net and FT.Net.CountPage and not GROUP_OF[name] then FT.Net.CountPage(TAB_LABELS[name] or name) end
    if name ~= "settings" then
        lastPage = name
        if FT.db then FT.db.ui = FT.db.ui or {}; FT.db.ui.lastTab = name end
    end
    nav:SetValue(GROUP_OF[name] or name)
    -- (Update 74) the one search filters the page it was typed on: a new page starts unfiltered
    if FT.currentTabWas ~= name then
        if FT.ClearPageFilter then FT.ClearPageFilter() end
        if quickSearch and (quickSearch:GetText() or "") ~= "" then quickSearch:SetValue("") end
    end
    FT.currentTabWas = name
    if gearBtn then gearBtn:Update() end
    FT.UpdateQuickSearch()
    local page = ShowOnly(name)
    PageHook(name, page, { "OnShow", "Refresh" })
end

-- (Update 109, time to click) a break of half an hour or more: Today first ("how did my stuff do?"), else where you left off
local BREAK = 30 * 60
function FT.Show(tab)
    local t0 = debugprofilestop and debugprofilestop()
    if not win then Build() end
    local open = win:IsShown()
    if not tab and not open and FT.db and FT.db.ui and (FT.db.ui.closedAt or 0) > 0 and time() - FT.db.ui.closedAt >= BREAK then tab = "today" end
    win:Show()
    win:Raise()
    if tab == "sell" then
        FT.SelectTab("portfolio")
        if FT.Tabs.portfolio and FT.Tabs.portfolio.SetView then FT.Tabs.portfolio.SetView("sell") end
        tab = nil
    else
        -- (Update 69) opened: where you left off (the page, its section, its view, the item); already open: the page
        -- you're on
        local place = not tab and not open and FT.db and FT.db.ui and FT.db.ui.place
        if place and FT.NavGo then
            local ok = pcall(FT.NavGo, place)
            if not ok or not FT.currentTab then FT.SelectTab("today") end
        else
            FT.SelectTab(tab or (open and FT.currentTab) or "today")
        end
    end
    -- the window opened: what's new hears it (once a version; on a first install, the welcome: UI/News.lua)
    FT.Fire("FT_WINDOW_OPENED")
    -- (Update 109) how long that took, for /wolf debug ("feels slow" in numbers)
    if t0 and debugprofilestop then FT.lastOpenMs = debugprofilestop() - t0 end
end

-- (Update 109, time to click) Escape peels one layer: a card or a small window over Wolf closes first, then Wolf.
-- (The game's Escape hides every listed window at once, so while one of these is up, Wolf's window is off the list.)
local layered = {}
local function EscSync()
    local up
    for f in pairs(layered) do if f:IsShown() then up = true end end
    local at
    for i, n in ipairs(UISpecialFrames) do if n == "WolfOfBootyBayFrame" then at = i end end
    if up and at then table.remove(UISpecialFrames, at)
    elseif not up and not at and win then table.insert(UISpecialFrames, "WolfOfBootyBayFrame") end
end
FT.EscSync = EscSync
function FT.EscFirst(f)
    if not f or layered[f] then return end
    layered[f] = true
    f:HookScript("OnShow", EscSync)
    -- after the game's loop over the list is done
    f:HookScript("OnHide", function() C_Timer.After(0, EscSync) end)
end

-- (Update 109) Wolf's keys (Bindings.xml): open or close it; open it with the cursor in the search box; open the card of
-- the item under the mouse (any tooltip: bags, the auction house, a link in chat)
BINDING_HEADER_WOLFOFBOOTYBAY = "Wolf"
BINDING_NAME_WOLFOFBOOTYBAY_TOGGLE = L["Open or close Wolf"]
BINDING_NAME_WOLFOFBOOTYBAY_SEARCH = L["Search Wolf"]
BINDING_NAME_WOLFOFBOOTYBAY_CARD = L["Wolf's card for the item under the mouse"]
BINDING_NAME_WOLFOFBOOTYBAY_NEXT = L["Next at the auction house (buy, post)"]
BINDING_NAME_WOLFOFBOOTYBAY_MAKE = L["Make the next leveling step"]
function WolfOfBootyBay_Toggle() FT.Toggle() end
-- (Update 109, automation) the auction house panel's Next, from a key; the next leveling step, crafted
function WolfOfBootyBay_AHNext() if FT.ahOpen and FT.SnipePanel and FT.SnipePanel.Press then FT.SnipePanel.Press() end end
function WolfOfBootyBay_MakeNext() if FT.Errands then FT.Errands.NextStep() end end
function WolfOfBootyBay_Search()
    if not (win and win:IsShown()) then FT.Show() end
    local box = FT.MainRefs and FT.MainRefs.search
    if box and box:IsVisible() then box:SetFocus() end
end
function WolfOfBootyBay_CardUnderMouse()
    local tip = GameTooltip
    if not (tip and tip:IsShown() and tip.GetItem) then return end
    local _, link = tip:GetItem()
    local id = link and tonumber(link:match("item:(%d+)"))
    if id and FT.PeekItem then FT.PeekItem(id) end
end

-- (Update 69) the window made in the background a little after login, out of a fight, one piece a frame: the
-- frame, then the page it will open on, then Today - so the first open is instant instead of a pause
local function Prebuild()
    if win or not FT.db then return end
    if InCombatLockdown and InCombatLockdown() then C_Timer.After(10, Prebuild) return end
    local ok = pcall(Build)
    if not ok or not win then return end
    local place = FT.db.ui and FT.db.ui.place
    local want = {}
    local first = place and (place.tab or (place.group and FT.GROUPS[place.group] and "signals")) or "today"
    for _, e in ipairs(FT.GROUPS[place and place.group or ""] or {}) do if e[1] == place.sub then first = e[3] end end
    want[#want + 1] = first
    if first ~= "today" then want[#want + 1] = "today" end
    local i = 0
    local function NextPage()
        i = i + 1
        local name = want[i]
        if not name or not FT.Tabs[name] then return end
        if InCombatLockdown and InCombatLockdown() then C_Timer.After(5, NextPage) return end
        if not (win and win:IsShown()) then pcall(Page, name) end
        C_Timer.After(0.2, NextPage)
    end
    C_Timer.After(0.2, NextPage)
end
FT.On("FT_READY", function() C_Timer.After(6, Prebuild) end)

-- (Update 69) saved choices from before, moved into the new homes - once; and one chat line about what moved
FT.On("FT_LOGIN", function()
    if not FT.db then return end
    FT.db.migrated = FT.db.migrated or {}
    if FT.db.migrated[69] then return end
    FT.db.migrated[69] = true
    local ui = FT.db.ui or {}
    if ui.groupLast then
        if ui.groupLast.you == "chars" then ui.groupLast.you = "portfolio" end
        if ui.groupLast.you and not ({ portfolio = 1, journal = 1 })[ui.groupLast.you] then ui.groupLast.you = "portfolio" end
    end
    if ui.lastTab == "calc" then ui.lastTab = "today" end
    if FT.freshInstall then return end
    FT.LoginOffer(function()
        FT.Say(1, L["Wolf moved a few things: You is now Holdings (Trades is the old Journal, Characters a view in Holdings), the Calculator is Sell math on an item's page, and Rising / Falling are Market mood's movers."]
            .. " " .. (FT.ChatLink and FT.ChatLink("news", L["What's new"], "/wolf news") or "/wolf news"))
    end)
end)

function FT.Toggle()
    if win and win:IsShown() then
        win:Hide()
    else
        FT.Show()
    end
end

function FT.Window()
    return win
end

function FT.IsShown()
    return win ~= nil and win:IsShown()
end

-- a page's own way to open one thing: the first of these methods it has
local function OpenThing(T, methods, ...)
    for _, m in ipairs(methods) do
        if T and T[m] then return T[m](...) end
    end
end

-- open an item on the Market page: its list shows just that item (× in the search box: all again)
function FT.OpenItem(itemID)
    local T = FT.Tabs.market
    T.opening = T.Focus ~= nil
    local ok, err = pcall(FT.Show, "market")
    T.opening = nil
    if not ok then FT.Error(err) end
    OpenThing(T, { "Focus", "Select" }, itemID)
end

-- open a recipe on the Craft page
function FT.OpenRecipe(key)
    FT.Show("craft")
    OpenThing(FT.Tabs.craft, { "Open", "Select" }, key)
end

-- the page on screen follows new data (once things have settled)
local function RefreshVisible()
    if not FT.IsShown() then return end
    FT.UpdateStatus()
    OpenPageHook({ "RefreshSoft", "Refresh" })
end

local function Later() FT.Debounce("uiRefresh", 0.6, RefreshVisible) end

-- a handler that runs only while the window is open
local function WhileOpen(fn)
    return function(...)
        if FT.IsShown() then fn(...) end
    end
end

for _, event in ipairs({ "FT_SCAN_DONE", "FT_PRICES_CHANGED", "FT_RECIPES_CHANGED", "FT_LEARNED",
    "FT_INVENTORY_CHANGED", "FT_WHALES_READY" }) do
    FT.On(event, Later)
end
FT.On("FT_SCAN_DONE", function() FT.UpdateAHPill() end)
-- the tape too: the watchlist changed, the movers are known, a new market
local NewTape = WhileOpen(function()
    FT.UpdateTicker()
    Later()
end)
for _, event in ipairs({ "FT_WATCH_CHANGED", "FT_MOVERS_READY", "FT_MARKET_READY" }) do FT.On(event, NewTape) end

-- item names and icons arrived: the page draws them (its own way when it has one; else a refresh, a little later)
FT.On("FT_ITEMS_LOADED", WhileOpen(function()
    if not OpenPageHook("OnItems") then FT.Debounce("uiRefresh", 1.5, RefreshVisible) end
end))
FT.On("FT_SCAN_START", WhileOpen(function()
    FT.UpdateStatus()
    FT.UpdateScanBox()
end))
FT.On("FT_SCAN_FAILED", WhileOpen(FT.UpdateStatus))

-- a live price (id), or the auction house opened or closed (nil): the open page's item follows
local Live = WhileOpen(function(id) OpenPageHook("OnLive", id) end)
FT.On("FT_LIVE_UPDATED", Live)
-- at an auctioneer or not, online or not: the pill says it (the scan box and the page too, while open)
FT.On("FT_AH_CHANGED", function()
    FT.UpdateAHPill()
    if not FT.IsShown() then return end
    FT.UpdateScanBox()
    Live(nil)
end)

---------------------------------------------------------------------------
-- In place of the auction house window (Settings): talking to an auctioneer opens Wolf. The game's
-- window stays open behind it, unseen (closing it would end the visit): see-through and off the screen. The
-- pill in the header shows whether you are at the auction house and brings the game's window back for buying
-- and selling (and Auctionator). Walking away ends the visit: the terminal goes "offline".
---------------------------------------------------------------------------
-- the game's window while it's hidden behind ours: where it stood and whether it kept to the screen (nil: it's
-- where the game put it)
local away
local pill

local function AHFrame()
    return AuctionHouseFrame or AuctionFrame
end

-- where it goes when it's hidden (past the screen's bottom left corner), and where it comes back to when it had
-- no place of its own
local NOWHERE = { "TOPRIGHT", UIParent, "BOTTOMLEFT", -50, -50 }
local HOME = { "TOPLEFT", UIParent, "TOPLEFT", 16, -116 }

local function Place(f, points)
    f:ClearAllPoints()
    for _, p in ipairs(points) do f:SetPoint(unpack(p)) end
end

local function OffScreen(f)
    f:SetAlpha(0)
    Place(f, { NOWHERE })
end

-- seen again: not see-through, or its left edge back on the screen
local function InView(f)
    local left = f:GetLeft()
    return f:GetAlpha() > 0.05 or (left ~= nil and left > -10)
end

local function HideAHWindow()
    local f = AHFrame()
    if not f or away then return end
    away = { points = {}, clamped = f.IsClampedToScreen and f:IsClampedToScreen() }
    for i = 1, f:GetNumPoints() do away.points[i] = { f:GetPoint(i) } end
    if f.SetClampedToScreen then f:SetClampedToScreen(false) end
    OffScreen(f)
end

local function ShowAHWindow()
    local f = AHFrame()
    if not f or not away then return end
    local was = away
    away = nil
    f:SetAlpha(1)
    if f.SetClampedToScreen and was.clamped ~= nil then f:SetClampedToScreen(was.clamped) end
    Place(f, was.points[1] and was.points or { HOME })
end

-- fn until it says it's done (true): a hook placed once, as soon as what it hooks exists
local function UntilDone(fn)
    local done = false
    return function()
        if not done then done = fn() == true end
    end
end

-- the game puts its windows back in place now and then: ours stays out of sight
local HookPanels = UntilDone(function()
    if not UpdateUIPanelPositions then return false end
    hooksecurefunc("UpdateUIPanelPositions", function()
        local f = AHFrame()
        if away and f then OffScreen(f) end
    end)
    return true
end)

-- a tooltip that's up says it again (what it shows just changed)
local function Retip(frame)
    local enter = frame and GameTooltip:IsOwned(frame) and frame:GetScript("OnEnter")
    if enter then enter(frame) end
end

-- "3m", "5h", "2d" ("--": never)
local function ShortAgo(t)
    if not t then return "--" end
    local s = math.max(0, time() - t)
    if s < 3600 then return math.max(1, math.floor(s / 60)) .. "m" end
    if s < 86400 then return math.floor(s / 3600) .. "h" end
    return math.floor(s / 86400) .. "d"
end

-- the newest scan of yours: this addon's own record, or Auctionator's last scan time
function FT.ScanTime()
    local own = FT.Hist.LastScan("full")
    local atr = FT.Atr and FT.Atr.LastScanTime and FT.Atr.LastScanTime()
    local t = math.max(own or 0, atr or 0)
    return t > 0 and t or nil, (atr and atr >= (own or 0)) and "auctionator" or "own"
end

-- Blizzard's prices' time, when they're on
local function FeedTime()
    return FT.Feed.On() and FT.Feed.Time() or nil
end

-- v0.42: one freshness light. "Prices 20 min old" for the newer of your scan and Blizzard's prices; its dot green
-- under an hour, yellow under four, red older; "New prices: click" when the companion has newer ones waiting.
-- The split (your scan / Blizzard's) is in its hover.
local function PillText(t, fresh)
    if fresh then return L["New prices: click"] end
    if not t then return L["No prices yet"] end
    if FT.Compact() then return ShortAgo(t) end
    local age = math.max(0, time() - t)
    local old = age < 3600 and L["%d min"]:format(math.max(1, math.floor(age / 60))) or ShortAgo(t)
    return L["Prices %s old"]:format(old)
end

function FT.UpdateAHPill()
    if not pill then return end
    local t = math.max(FT.ScanTime() or 0, FeedTime() or 0)
    if t == 0 then t = nil end
    local fresh = FT.Companion and FT.Companion.FreshReady()
    UI.SetTexColor(pill.dot, fresh and "accent" or AgeColor(t, "accent", 4), 1)
    pill.text:SetText(PillText(t, fresh))
    Hug(pill, pill.text, 28)
end

local GOLD, LABEL, QUIET = { 0.87, 0.75, 0.42 }, { 1, 1, 1 }, { 0.6, 0.64, 0.7 }

local function PillTip(self)
    UI.SetTexColor(self.bg, "bg3", 1)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["How fresh the prices are"], 1, 1, 1)
    local scanT, who = FT.ScanTime()
    local apiT = FeedTime()
    local function Row(label, value)
        GameTooltip:AddDoubleLine(label, value, GOLD[1], GOLD[2], GOLD[3], LABEL[1], LABEL[2], LABEL[3])
    end
    Row(who == "auctionator" and L["Your AH scan (Auctionator)"] or L["Your AH scan"], scanT and FT.Ago(scanT) or L["none yet"])
    Row(L["Blizzard's prices"], apiT and (FT.TimeOfDay(apiT) .. " (" .. FT.Ago(apiT) .. ")") or (FT.Feed.WhyOff() or L["not loaded"]))
    GameTooltip:AddLine(string.format(L["Auction house: %s"], FT.House.Name(FT.house)), unpack(QUIET))
    GameTooltip:AddLine(" ")
    if FT.Companion.FreshReady() then
        GameTooltip:AddLine(L["Newer prices are in your addon folder (the prices companion fetched them). Click: load them (reloads the interface)."], 1, 0.82, 0, true)
    elseif FT.Companion.Running() then
        GameTooltip:AddLine(L["New prices come about every hour; the prices companion fetches them and chat says when they're ready."], QUIET[1], QUIET[2], QUIET[3], true)
    elseif FT.denPrices then
        GameTooltip:AddLine(L["Blizzard's prices come every hour with Wolf's Den (update it in the CurseForge app); your own scans and Auctionator's keep them fresh in between."], QUIET[1], QUIET[2], QUIET[3], true)
    else
        GameTooltip:AddLine(L["Blizzard's prices come with each Wolf update; your own scans and Auctionator's keep them fresh in between."], QUIET[1], QUIET[2], QUIET[3], true)
    end
    if FT.Atr and FT.Atr.On() then GameTooltip:AddLine(L["Click: take Auctionator's last scan again."], 0.58, 0.55, 0.5) end
    if FT.ahOpen and away then GameTooltip:AddLine(L["Right-click: show the game's auction house window."], 0.58, 0.55, 0.5) end
    GameTooltip:Show()
end

-- right: the game's window; left: newer prices loaded (a reload), Settings when there are none at all, or
-- Auctionator's last scan taken again
local function PillClick(_, button)
    if button == "RightButton" then return FT.ToggleAHWindow() end
    if FT.Companion.FreshReady() then return ReloadUI() end
    if not FeedTime() and not FT.ScanTime() then return FT.Show("settings") end
    if FT.Atr and FT.Atr.TakeLatest and not FT.Atr.TakeLatest(true) then
        FT.Print(L["Nothing newer from Auctionator: scan in Auctionator at the auction house."])
    end
end

function FT.BuildAHPill(header)
    pill = CreateFrame("Button", nil, header)
    pill:SetHeight(22)
    pill.bg = SoftBack(pill)
    UI.Border(pill, "line")
    pill.dot = UI.Dot(pill, 7, "dim", 1)
    pill.dot:SetPoint("LEFT", 8, 0)
    pill.text = UI.Text(pill, 11, "text")
    pill.text:SetPoint("LEFT", pill.dot, "RIGHT", 6, 0)
    pill:SetScript("OnEnter", PillTip)
    pill:SetScript("OnLeave", function(self)
        UI.SetTexColor(self.bg, "bg2", 1)
        GameTooltip:Hide()
    end)
    pill:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pill:SetScript("OnClick", PillClick)
    FT.UpdateAHPill()
    FT.Ticker(30, function() if pill:IsVisible() then FT.UpdateAHPill() end end)
    return pill
end

FT.On("FT_HOUSE_CHANGED", function()
    FT.UpdateAHPill()
    Retip(pill)
    if FT.IsShown() then
        FT.UpdateScanBox()
        Later()
    end
end)

-- the game's window or ours in front, while you are at the auction house
function FT.ToggleAHWindow()
    if not FT.ahHere then return end
    if away then
        ShowAHWindow()
    else
        FT.Show()
        HookPanels()
        HideAHWindow()
    end
    Retip(pill)
end

-- the game's window on the screen (when it was hidden behind Wolf)
function FT.ShowGameAH()
    if FT.ahHere and away then ShowAHWindow() end
end

-- the terminal closed with the game's window hidden: the visit ends (no unseen auction house left open) - the
-- game's own way to close the window, else the auction house's
function FT.LeaveAH()
    if not (away and FT.ahHere) then return end
    local f = AHFrame()
    ShowAHWindow()
    if f and HideUIPanel then
        pcall(HideUIPanel, f)
    elseif C_AuctionHouse and C_AuctionHouse.CloseAuctionHouse then
        pcall(C_AuctionHouse.CloseAuctionHouse)
    end
end

-- in place of the game's window: ours shown (made now the first time), then the game's hidden
local function Replace()
    if not (FT.ahHere and FT.S.replaceAH) then return end
    FT.Show()
    HookPanels()
    HideAHWindow()
    FT.UpdateAHPill()
end

-- The game (and other addons: Auctionator's tabs...) may put its window back on the screen in the first moments
-- after it opens - the very first time above all, when the game loads it: looked at again for two seconds.
local LOOK_AGAIN = { 0.15, 0.4, 0.8, 1.3, 2 }
local function KeepReplaced()
    local function Check()
        local f = AHFrame()
        if away and f and FT.ahHere and InView(f) then OffScreen(f) end
    end
    for _, delay in ipairs(LOOK_AGAIN) do C_Timer.After(delay, Check) end
end

-- the moment the game shows its window (hooked as soon as the game has loaded it)
local HookAHShow = UntilDone(function()
    local f = AHFrame()
    if not f then return false end
    f:HookScript("OnShow", function()
        if FT.S.replaceAH then C_Timer.After(0, Replace) end
    end)
    return true
end)
-- (the newer client's auction house addon, or the older one's)
local AH_ADDONS = { Blizzard_AuctionHouseUI = true, Blizzard_AuctionUI = true }
FT.On("ADDON_LOADED", function(name)
    if AH_ADDONS[name] then HookAHShow() end
end)
FT.On("FT_READY", HookAHShow)

FT.On("AUCTION_HOUSE_SHOW", function()
    FT.UpdateAHPill()
    HookAHShow()
    if not FT.S.replaceAH then return end
    -- the game shows its window in the same moment: hidden right after, and kept so
    C_Timer.After(0, function()
        Replace()
        KeepReplaced()
    end)
end)

FT.On("AUCTION_HOUSE_CLOSED", function()
    -- the game closed its window: back in place for the next time
    ShowAHWindow()
    FT.UpdateAHPill()
end)

-- status line ages ("5m ago") even when nothing else happens
FT.Ticker(30, WhileOpen(FT.UpdateStatus))

-- the screen changed size or scale: the full-screen window follows
local function ScreenChanged()
    if win and FT.WindowMaximized() then PlaceWindow() end
end
for _, event in ipairs({ "DISPLAY_SIZE_CHANGED", "UI_SCALE_CHANGED" }) do FT.On(event, ScreenChanged) end
