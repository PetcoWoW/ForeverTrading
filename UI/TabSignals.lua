-- Wolf: the Money page - ways to make gold from the market right now:
--  Make gold (one ranked list: carry it between the houses, flip it, vendor it) and the Farm Board (raw materials by
--  the gold the market pays for them a day). What to do with what you own is Portfolio > Sell yours.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs.signals = T

-- a row of a list: icon, name over a reason, the value top right, a badge under it, a hairline at its foot
local function RowSetup(row)
    row.icon = UI.Icon(row, 26)
    row.icon:SetPoint("LEFT", 10, 0)
    row.name = UI.Text(row, 12, "text")
    row.reason = UI.Text(row, 11, "dim")
    for _, line in ipairs({ { row.name, "TOPLEFT", -6 }, { row.reason, "BOTTOMLEFT", 6 } }) do
        line[1]:SetPoint(line[2], 44, line[3])
        line[1]:SetPoint("RIGHT", -100, 0)
    end
    row.value = UI.Text(row, 12, "text", "RIGHT")
    row.value:SetPoint("TOPRIGHT", -10, -6)
    row.badge = UI.Badge(row, 84, 16)
    row.badge:SetPoint("BOTTOMRIGHT", -10, 5)
    row.line = UI.HLine(row, "line", 0.6)
    row.line:SetPoint("BOTTOMLEFT", 10, 0)
    row.line:SetPoint("BOTTOMRIGHT", -10, 0)
end

---------------------------------------------------------------------------
-- Good deals (FT.Deals): what to buy right now for a profit. (Update 69) Flip it > Dips: the five best, a gold or
-- more each after the cut, on prices of the last 6 hours. (No deals between the houses since v0.28: only your
-- faction's house is followed.)
---------------------------------------------------------------------------
local dealsView
local DIP_MIN, DIPS, FRESH = 10000, 5, 6 * 3600
local DEALS_HINT

local function Money(v)
    return FT.Money(math.floor(v + 0.5), "short")
end

-- how long what you'd buy takes to sell (nil: not known)
local function SellsIn(d)
    local perDay = d.sales and d.sales.perDay
    if not (perDay and perDay > 0) then return nil end
    local days = (d.qty or 1) / perDay
    if days < 1 then return FT.C("up", L["sells within a day"]) end
    if days <= 3 then return L["sells in %d days"]:format(math.ceil(days)) end
    return FT.C("down", L["slow: %d days to sell"]:format(math.ceil(days)))
end
T.SellsIn = SellsIn

-- what it costs against the gold on this character: fine, a big part of it, or more than you have (true)
local function Budget(d)
    local cost = d.cost or (d.unit and d.unit * (d.qty or 1))
    local money = GetMoney and GetMoney() or 0
    if not cost or money <= 0 then return nil, false end
    if cost > money then return FT.C("down", L["costs %s: more than you have"]:format(Money(cost))), true end
    -- (Update 109) past your gold floor: flagged like too dear (Settings > Basics)
    local floor = FT.Floor()
    if floor > 0 and money - cost < floor then
        return FT.C("down", L["costs %s: under your %s floor"]:format(Money(cost), FT.Money(floor, "short"))), true
    end
    local color = cost > money / 3 and "accent" or "dim"
    local words = cost > money / 3 and L["costs %s: over a third of your gold"] or L["costs %s"]
    return FT.C(color, words:format(Money(cost))), false
end
T.Budget = Budget

-- what you'd lose at worst (it doesn't sell and goes at its 30-day low, or to a vendor): "no risk" / "risk 12g"
local function Risk(d)
    if not d.worst then return nil end
    if d.worst <= 0 then return FT.C("up", L["no risk"]) end
    return FT.C(d.worst > (d.profit or 0) and "accent" or "dim", L["risk %s"]:format(Money(d.worst)))
end

-- what each kind of deal says to do
local DEAL_WORDS = {
    VENDOR = function(d) return L["Buy for %s, a vendor pays %s"]:format(Money(d.unit), Money(d.target)) end,
    DE = function(d) return L["Buy for %s and disenchant it: worth %s in its materials"]:format(Money(d.unit), Money(d.target)) end,
    RECIPE = function(d) return L["A vendor sells it for %s (one at a time): it sells here for %s"]:format(Money(d.unit), Money(d.target)) end,
    RESELL = function(d) return L["Buy for %s (usually %s), list at %s"]:format(Money(d.unit), Money(d.fair), Money(d.target)) end,
}
-- the kinds sold back on the auction house (how fast it sells matters)
local RELISTED = { RESELL = true }
local BADGE = { RESELL = "FLIP IT", VENDOR = "VENDOR IT", DE = "DE IT", RECIPE = "BUY NOW" }

-- one line anyone gets: what to do, the gold each, the risk and how flipping it went before, how many, how fast it
-- sells, what it costs you
local function DealText(d)
    local bits = {}
    local function Add(bit) if bit then bits[#bits + 1] = bit end end
    Add((DEAL_WORDS[d.kind] or DEAL_WORDS.RESELL)(d))
    Add(FT.C("up", "+" .. Money(d.perUnit) .. " " .. L["each"]))
    Add(Risk(d))
    if d.record then
        local ok, n, own = d.record[1], d.record[2], d.record[3]
        local said = own and L["worked %d/%d"]:format(ok, n) or L["%d%% worked"]:format(math.floor(ok / n * 100 + 0.5))
        Add(FT.C(ok / n >= 0.8 and "up" or "accent", said))
    end
    Add(FT.C("dim", d.noBook and L["the cheapest one"] or L["%s of them"]:format(FT.Num(d.qty))))
    if RELISTED[d.kind] or not DEAL_WORDS[d.kind] then Add(SellsIn(d)) end
    Add((Budget(d)))
    return table.concat(bits, FT.C("dim", "  ·  "))
end

local GREEN, BODY, WARN, HINT = { 0.4, 0.85, 0.5 }, { 0.85, 0.87, 0.9 }, { 0.95, 0.75, 0.3 }, { 0.6, 0.62, 0.66 }
local function Tip(text, color) GameTooltip:AddLine(text, color[1], color[2], color[3], true) end

-- the worst case and the replayed record, in a deal's hover
local function DealRiskLines(d)
    if d.worst and d.worst <= 0 then
        Tip(L["Worst case: none - a vendor (or its lowest price in a month) still pays what you paid."], GREEN)
    elseif d.worst then
        Tip(L["Worst case: if it doesn't sell and you let it go at its lowest price of the last weeks, you lose %s."]:format(Money(d.worst)), WARN)
    end
    if d.record then
        local ok, n, own = d.record[1], d.record[2], d.record[3]
        Tip(own and L["Replayed on its price history: a dip this deep came back within 3 days %d of %d times."]:format(ok, n)
            or L["Replayed on items like it: dips this deep came back within 3 days %d%% of the time (%d cases)."]:format(math.floor(ok / n * 100 + 0.5), n), BODY)
    elseif d.kind == "RESELL" then
        Tip(L["No dip this deep in its history yet to replay: a newer market, so a bit riskier."], WARN)
    end
end

-- a disenchant deal: what it usually gives (the classic odds)
local function DisenchantTip(d)
    GameTooltip:AddLine(L["Disenchanted, it usually gives:"], BODY[1], BODY[2], BODY[3])
    for _, o in ipairs(FT.Enchant.Outcome(d.id) or {}) do
        local n = o[3] == math.floor(o[3]) and tostring(o[3]) or ("%.1f"):format(o[3])
        local price = FT.Price(o[1])
        GameTooltip:AddDoubleLine(("%d%%  %s x%s"):format(math.floor(o[2] * 100 + 0.5), FT.ItemText(o[1]), n),
            price and FT.Money(price, "short") or L["no price"], 0.8, 0.82, 0.86, 1, 1, 1)
    end
    GameTooltip:AddLine(L["Classic's odds: WoW Forever's may differ."], 0.6, 0.64, 0.7, true)
end

-- a vendor's limited recipe: who sells it, where, and what it brings here
local function RecipeTip(d)
    local v = FT.db.recipeVendors and FT.db.recipeVendors[d.id]
    Tip(L["Buy it from %s for %s - it sells a few at a time and restocks slowly - and list it here at %s. Players pay for not making the trip."]:format(
        v and v.n or L["its vendor"], Money(d.unit), Money(d.target)), BODY)
    if v and v.z then GameTooltip:AddLine(v.z, 0.6, 0.64, 0.7) end
    Tip(L["Profit: %s"]:format(Money(d.profit)), GREEN)
end

local function DealTip(row, d)
    UI.TipItem(row, d.id)
    GameTooltip:AddLine(" ")
    if d.kind == "DE" then
        DisenchantTip(d)
    elseif d.kind == "RECIPE" then
        RecipeTip(d)
    else
        local qty = d.noBook and L["the cheapest lot"] or L["%s pcs"]:format(FT.Num(d.qty))
        Tip(L["Buy: %s for %s"]:format(qty, Money(d.cost)), BODY)
        Tip(d.kind == "VENDOR" and L["Sell them to a vendor for %s each: no cut, no waiting."]:format(Money(d.target))
            or L["List them again at %s each (the auction house's cut is counted; the deposit comes back when they sell)."]:format(Money(d.target)), BODY)
        Tip(L["Profit: %s"]:format(Money(d.profit)), GREEN)
        DealRiskLines(d)
        if d.cheap and d.cap and d.cheap > d.qty then
            Tip(L["%s pcs are this cheap: buy no more than %s - more doesn't sell in two days."]:format(FT.Num(d.cheap), FT.Num(d.qty)), WARN)
        end
        if d.noBook then Tip(L["Only the cheapest lot is sure: open the item (or Check order books) for its whole order book."], HINT) end
        Tip(L["Click: its page, with the order book."], HINT)
    end
    GameTooltip:Show()
end

local ShownDeals -- below (the To Auctionator button needs it first)

local function BuildDeals(p)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 8, -34) -- (Update 74: the line above it went)
    f:SetPoint("BOTTOMRIGHT", -8, 8)
    f:Hide()
    -- the deals on the page as an Auctionator shopping list; (v0.68) the most to pay: where half the deal's margin
    -- is still yours, after the cut
    f.toAtr = UI.Button(f, L["To Auctionator"], 10, 24, "default", function()
        local ids = {}
        for i, d in ipairs((ShownDeals())) do
            if i > 30 then break end
            ids[#ids + 1] = { id = d.id, qty = d.qty, max = d.unit and d.perUnit and (d.unit + d.perUnit * 0.5) or nil }
        end
        FT.ToAuctionator(L["Wolf: Make gold"], ids)
    end)
    f.toAtr:FitText(24)
    f.toAtr:SetPoint("TOPRIGHT")
    f.toAtr:SetTip(L["To Auctionator"], L["The deals here (bought at this auction house) as an Auctionator shopping list: buy them from its Shopping tab."])
    f.count = UI.Text(f, 11, "dim", "RIGHT")
    f.count:SetPoint("RIGHT", f.toAtr, "LEFT", -12, 0)
    DEALS_HINT = L["Under their usual price, a gold or more each after the AH's cut, on items that really sell."]
    f.hint = UI.WordWrap(UI.Text(f, 11, "dim"), false)
    f.hint:SetPoint("TOPLEFT", 0, -6)
    f.hint:SetPoint("RIGHT", f.count, "LEFT", -12, 0)
    f.hint:SetText(DEALS_HINT)
    f.box = UI.Panel(f)
    f.box:SetPoint("TOPLEFT", 0, -28)
    f.box:SetPoint("BOTTOMRIGHT", 0, 16)
    f.note = UI.Text(f, 10, "dim", "LEFT")
    f.note:SetPoint("BOTTOMLEFT", 2, 0)
    f.note:SetPoint("RIGHT")
    f.note:SetText(L["Profits are estimates at today's prices, after the AH's cut; hover a row for how."])
    f.list = UI.List(f.box, {
        rowHeight = UI.RowH(46),
        setup = RowSetup,
        update = function(row, d)
            row.icon:SetItem(d.id)
            row.name:SetText(FT.ItemText(d.id, 40))
            UI.FitBits(row.reason, DealText(d)) -- (a long line drops its last parts, never cut mid-word)
            row.value:SetText(FT.C("up", "+" .. Money(d.profit)))
            row.badge:Set(d.kind, BADGE[d.kind] and L[BADGE[d.kind]] or nil, d.noBook and 1 or 3)
        end,
        rightClick = true,
        -- (Update 87) a right click: the item menu
        onClick = function(d, button, row)
            if button == "RightButton" then
                if FT.Link then FT.Link.Menu(d.id, row) end
                return
            end
            if not UI.ItemClick(d.id) then FT.ShowDetail(d.id) end
        end,
        onEnter = DealTip,
    })
    f.list:SetPoint("TOPLEFT", 1, -2)
    f.list:SetPoint("BOTTOMRIGHT", -1, 2)
    if f.list.empty then f.list.empty:SetWidth(460) end
    return f
end

-- the deals worth the trip: (Update 74) a leveling material on a buy has its home in Sells to levelers, not here
-- again; Dips get the limited-stock vendor recipes that resell; the most profit first
local function Candidates()
    local list, _, building = FT.Deals.List()
    local leveling = {}
    if FT.Brain then
        for _, id in ipairs(FT.Brain.Candidates()) do
            local call = FT.Brain.Call(id, FT.An.Stats(id))
            if call and call.verdict == "BUY" then leveling[id] = true end
        end
    end
    local out = {}
    for _, d in ipairs(list or {}) do
        if not (d.kind == "RESELL" and leveling[d.id]) then out[#out + 1] = d end
    end
    for _, d in ipairs(FT.RecipeFlips and FT.RecipeFlips() or {}) do out[#out + 1] = d end
    table.sort(out, function(a, b) return (a.profit or 0) > (b.profit or 0) end)
    return out, building
end

-- The deals shown: (Update 69) a gold or more each after the AH's cut (8s flips aren't worth the trip), on prices
-- of the last hours, that pass the search - the best five, then what you can't pay for last. Also their total, and
-- how many only their prices' age hides.
function ShownDeals()
    local list, building = Candidates()
    local matches = FT.NameMatcher(T.search)
    local since = time() - FRESH
    local out, total, older = {}, 0, 0
    for _, d in ipairs(list) do
        if #out < DIPS and (d.perUnit or 0) >= DIP_MIN and (not matches or matches(d.id)) then
            if d.t >= since then
                out[#out + 1] = d
                total = total + d.profit
            else
                older = older + 1
            end
        end
    end
    local order, over = {}, {}
    for i, d in ipairs(out) do order[d], over[d] = i, select(2, Budget(d)) end
    table.sort(out, function(a, b)
        if over[a] ~= over[b] then return over[b] end
        return order[a] < order[b]
    end)
    return out, total, building, older
end

-- no deals on the page: why (no prices yet, old prices, vendor prices still coming, too little history, the
-- minimum profit)
local function WhyNoDeals(older)
    if T.search ~= "" then return L["Nothing matches"] end
    local info = FT.Deals.Info()
    if info and info.items == 0 then
        return L["No prices yet. They come with the next update (Blizzard's hourly prices), or scan in Auctionator at the auction house."]
    end
    local why = {}
    if older > 0 then
        why[#why + 1] = L["%d more with older prices: choose 24 h, or scan in Auctionator."]:format(older)
    elseif info and info.newest and info.newest < time() - FRESH then
        why[#why + 1] = L["Newest prices: %s. Scan in Auctionator, or /reload for Blizzard's newest."]:format(FT.Ago(info.newest))
    end
    if FT.Deals.Loading() > 0 then why[#why + 1] = L["Vendor prices are still loading: deals to a vendor follow."] end
    if info and info.history == 0 then why[#why + 1] = L["Flipping needs at least 3 days of prices."] end
    if info and info.small > 0 and (FT.S.dealMin or 0) > 0 then
        why[#why + 1] = L["%d smaller ones (under %s profit) are hidden: Settings > Signals."]:format(info.small, Money(FT.S.dealMin))
    end
    if #why == 0 then return L["No good deals right now. New prices come every hour: check back after the next update."] end
    table.insert(why, 1, L["No good deals right now."])
    return table.concat(why, "\n\n")
end

-- how far the search for deals has got
local function LookingText()
    local pct = FT.Deals.Progress and FT.Deals.Progress()
    return pct and L["Finding deals... %d%%"]:format(math.floor(pct * 100)) or L["Looking for deals..."]
end

-- while the deals are still being found: only the percentage again every half second (the whole list took ~25 ms
-- a time); the list itself when they're ready (FT_DEALS_READY)
local function TickProgress()
    if not (dealsView and dealsView:IsVisible()) then return end
    local _, _, still = FT.Deals.List()
    if not still then return end
    local text = LookingText()
    dealsView.count:SetText(text)
    if #(dealsView.list.items or {}) == 0 then
        dealsView.list:SetEmptyText(text)
        dealsView.list:Refresh()
    end
    C_Timer.After(0.5, TickProgress)
end

function T.RefreshDeals()
    local f = dealsView
    if not (f and f:IsShown()) then return end
    local shown, total, building, older = ShownDeals()
    local looking = LookingText()
    if building and not T.progressTicking then
        T.progressTicking = true
        C_Timer.After(0.5, function() T.progressTicking = false; TickProgress() end)
    end
    f.list:SetEmptyText((building and #shown == 0) and looking or WhyNoDeals(older))
    -- vendor prices still coming: said in place of the hint
    local left = FT.Deals.Loading()
    f.hint:SetText(left > 0 and L["Loading vendor prices: %s items left - deals to a vendor follow as they come."]:format(FT.Num(left)) or DEALS_HINT)
    f.list:SetItems(shown, true)
    f.count:SetText(#shown > 0 and L["%d deals, +%s in all"]:format(#shown, Money(total)) or (building and looking or ""))
end

local DEAL_VIEWS = { make = true }

-- (Update 73.1) Spots' Show: every spot, or one kind
local SPOT_KINDS = { { "all", "All farms" }, { "mobs", "Mob grinding" }, { "Herbalism", "Herbs" }, { "Mining", "Mining" }, { "Skinning", "Skinning" },
    { "drops", "Mob drops" } } -- (Update 75) Drops is a Show of Farm, not a section
local sellView, farmView, craftView -- the Sell yours, Farm Board and Craft for profit views (built in T.Build)

---------------------------------------------------------------------------
-- (v0.62) Flip it > Materials: the raw materials people trade (herbs, ore, cloth, leather, enchanting, elemental),
-- each with today's lowest, a "buy below" line (its usual less your Buy-below setting, Settings > Signals) and a
-- verdict: BUY NOW under it, WAIT over its usual (or while it's still sliding), FAIR between. Yours first (what
-- your characters' professions use), and what you paid when Wolf knows (your auction house mail, or Set what I
-- paid on the item's page).
---------------------------------------------------------------------------
T.flipMode = "mats" -- (Update 84) Deals went: Invest first
local matsShow = "level" -- (Update 72) Flip's materials are the leveling ones (what your professions use: the Craft tab)
local MAT_SUBS = { [9] = true, [7] = true, [5] = true, [6] = true, [12] = true, [10] = true }

local function YourProfs()
    local out = {}
    for name, lv in pairs(FT.Me and FT.Me.Profs() or {}) do if (lv or 0) > 0 then out[FT.ProfKey(name)] = true end end
    return out
end

-- (Update 77) Sells to levelers is the investing list: every material the leveling routes burn, what raid potions and
-- flasks are made of, turn-ins and smelting skill-ups - each with the brain's call and a price. Buys first, then the
-- ones with a price to buy in at, then the rest; one route's materials when Level it up sent you here. Before 77 it
-- showed only dips and came up nearly empty (a vendor mix-up also left out ~500 items).
local LEVEL_MAX = 80
local RANK = { BUY = 0, WAIT = 2, HOLD = 3, SELL = 4 }
local function LevelMatRows()
    local match = FT.NameMatcher(T.search)
    local out = {}
    local prof = T.levelProf
    local B = FT.Brain
    if not B then return out end
    for _, id in ipairs(B.Candidates()) do
        local profs = B.Profs(id)
        -- (Update 82, the audit) leveling materials only: the raid-only ones live in Raid & PvP (and the tag filter
        -- brings them up anywhere)
        local raidDriven = false
        if not prof then
            local imp = B.Importance(id, nil)
            for _, t in ipairs(imp and imp.tags or {}) do if t == "raid" or t == "tier" then raidDriven = true end end
        end
        -- (Update 84, Jay) levelers only: what raiders drive (Cured Rugged Hide) is Raid & PvP's Stock ahead
        if next(profs) ~= nil and not raidDriven and (not prof or profs[prof]) and (not match or match(id)) then
            local s = FT.An.Stats(id)
            local b = s and s.price and B.Call(id, s)
            -- (Update 132, Jay: "Levelers had more recommendations before") an item the robot doesn't read (under 10
            -- sales a day) has no engine call: it's listed anyway, at today's price against its usual, so the lane
            -- shows everything the routes burn again - the study's buys still come first
            if s and s.price and not (b and b.market) and not (b and b.verdict == "SKIP") then
                local normal = s.fair or s.avg or s.price
                b = { verdict = "HOLD", tag = "thin", plain = L["sells under 10 a day: no call, today's price"], say = nil,
                    market = { now = s.price, normal = normal, perDay = s.sales and s.sales.perDay or 0 }, strength = 1 }
            end
            -- (Update 131) the engine's call is the call (the old rulebook's veto went with it)
            if b and b.verdict ~= "SKIP" and b.market and not FT.VendorSkip(id, s.price) then
                local mk = b.market
                local verdict = b.verdict
                local rank = RANK[verdict] or 3
                if verdict ~= "BUY" and b.entry then rank = 1 end
                local names = {}
                for p in pairs(profs) do names[#names + 1] = p end
                table.sort(names)
                local who = #names > 0 and table.concat(names, ", ", 1, math.min(2, #names)) .. (#names > 2 and " +" .. (#names - 2) or "")
                    or L["raid crafting"]
                -- (Update 84) a row that isn't a buy says the price to buy under, so every row says something to do
                -- (Update 85) the brain's buy the buy rules held back says why (it was always "too small")
                -- (Update 118, Jay: a price to buy under that never comes is useless) no buy-under prices: the call
                -- and why, at today's price
                local line = (verdict == "BUY" and b.say) or (verdict == "STOCK" and (b.none .. "  ·  " .. (b.plain or "")))
                    or b.plain or b.say
                local perDay = mk.perDay or 0
                out[#out + 1] = {
                    id = id, fit = true,
                    reason = (verdict == "BUY" and FT.C("up", line) or line) .. FT.C("dim", "  ·  " .. who .. "  ·  " ..
                        string.format(L["sells %s a day"], FT.Num(math.floor(perDay + 0.5)))),
                    value = FT.C(verdict == "BUY" and "up" or "text", FT.Money(mk.now, "short")) .. FT.C("dim", "  " ..
                        string.format(L["normal %s"], FT.Money(math.floor(mk.normal), "short"))),
                    -- (Update 132, Jay) what the market is doing, never Keep / Pass / Not yet
                    signal = (verdict == "BUY" and "BUY") or (b.trap or (b.tag or ""):find("^group_")) and "FALLING"
                        or (verdict == "WAIT" and "WATCHING") or "STEADY",
                    strength = b.strength or 1, why = b.why,
                    rank = rank, score = -rank * 1e6 + math.min(perDay * (mk.now or 0) / 10000, 99999),
                }
                -- (85.5) cheaper for you to gather, farm or craft than to buy at this price: that's the call
                local row = out[#out]
                if (row.signal == "EXPENSIVE" or row.signal == "STOCK") and FT.Farm and FT.Farm.Way then
                    local w = FT.Farm.Way(id)
                    if w then row.signal, row.reason = w.kind, w.text .. FT.C("dim", "  ·  ") .. row.reason end
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.score > b.score end)
    for i = #out, (prof and 80 or LEVEL_MAX) + 1, -1 do out[i] = nil end
    return out
end

T.LevelMatRows = LevelMatRows


-- (Update 112, the paper-trading study) Invest is cases: what passed the lab on honest prices (crafting what sells
-- 15%+ over its materials after the cut; selling raid stock at the right point of the raids), each with why, how in,
-- how out and what if it goes wrong. The buy-under rows, the leveling lane, Futures and Hold lost money once a buy
-- cost what a visit pays (tools/study/lab: invest.py, the paper ledger); a route's materials stay (Level it up).
-- (Update 115) Best right now: every way to make gold Wolf sees this minute (FT.Best, Extra\Logic12.lua), ranked;
-- Hold: the holds alone

local function CaseRows()
    local out = {}
    for _, c in ipairs(FT.Cases and FT.Cases.All() or {}) do
        local reason
        if c.kind == "CRAFT" then
            reason = FT.C("up", string.format(L["Make %d"], c.make)) .. FT.C("dim", "  ·  ")
                .. string.format(L["sells for %s after the cut, materials %s (+%d%%)"], FT.Money(math.floor(c.brings), "short"),
                    FT.Money(math.floor(c.cost), "short"), math.floor(c.margin * 100 + 0.5))
                .. FT.C("dim", "  ·  " .. c.who)
        else
            reason = FT.C("up", string.format(L["Sell %s of your %s"], FT.Num(c.qty), FT.Num(c.held))) .. FT.C("dim", "  ·  ")
                .. string.format(L["at %s each after the cut"], FT.Money(math.floor(c.each), "short"))
                .. FT.C("dim", "  ·  " .. string.format(L["sells %s a day"], FT.Num(math.floor(c.perDay + 0.5))))
        end
        out[#out + 1] = { id = c.id, fit = true, reason = reason, case = c,
            value = FT.C("up", "+" .. FT.Money(math.floor(c.gold), "short")),
            signal = c.kind, strength = 3, rank = 0,
            why = { FT.C("accent", L["Why it pays"]) .. "  " .. c.why, FT.C("accent", L["Get in"]) .. "  " .. c.getIn,
                FT.C("accent", L["Get out"]) .. "  " .. c.getOut, FT.C("accent", L["If it goes wrong"]) .. "  " .. c.ifWrong } }
    end
    return out
end
T.CaseRows = CaseRows

-- (Update 131, Jay: what made his friends gold - Sage Blade, the Dark Iron market, a farm with a recipe, levelers)
-- Make gold's lanes: Crafts that pay, Markets to watch, Levelers (Hold went: buy now, sell by a date, on a guess). The
-- farms worth it are the Farm page's.

-- Crafts that pay: a ready cooldown on any character; the lab's cases (a craft 15%+ over its materials after the cut);
-- then every craft a character of yours knows that sells over its materials and sells every day
local function CraftLaneRows()
    local out, seen = {}, {}
    local match = FT.NameMatcher(T.search)
    for _, x in ipairs(FT.Craft and FT.Craft.ReadyCooldowns and FT.Craft.ReadyCooldowns() or {}) do
        local id = x.recipe and x.recipe.output
        if id and not seen[id] and (not match or match(id)) then
            seen[id] = true
            out[#out + 1] = { id = id, fit = true, signal = "CRAFT", label = L["READY"], strength = 3, rank = 0,
                reason = FT.C("up", string.format(L["Ready on %s"], x.who)) .. FT.C("dim", "  ·  ")
                    .. string.format(L["+%s over its materials"], FT.Money(math.floor(x.profit), "short")),
                value = FT.C("up", "+" .. FT.Money(math.floor(x.profit), "short")) }
        end
    end
    for _, r in ipairs(CaseRows()) do
        if r.case and r.case.kind == "CRAFT" and not seen[r.id] and (not match or match(r.id)) then seen[r.id] = true; out[#out + 1] = r end
    end
    for _, c in ipairs(FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts() or {}) do
        local rec = c.recipe
        local who = rec and FT.Craft.KnownByText(rec) or ""
        if c.known and c.mode == "sell" and who ~= "" and (c.perDay or 0) >= 1 and c.profit and c.profit > 0 and not seen[c.id]
            and not (FT.Craft.TimerOf and FT.Craft.TimerOf(c.id)) and (not match or match(c.id)) then
            seen[c.id] = true
            out[#out + 1] = { id = c.id, fit = true, signal = "CRAFT", strength = 2, rank = 1,
                reason = string.format(L["+%s a craft over its materials"], FT.Money(math.floor(c.profit), "short"))
                    .. FT.C("dim", "  ·  " .. who .. "  ·  " .. string.format(L["sells %s a day"], FT.Num(math.floor(c.perDay + 0.5)))),
                value = FT.C("up", "+" .. FT.Money(math.floor(c.profit), "short")) }
        end
    end
    return out
end
T.CraftLaneRows = CraftLaneRows

-- Markets to watch: a group that's moving (falling, piling up, settling), your watchlist with each item's call, the
-- buys the study backs right now, and what you hold that's falling for a reason
local GROUP_WORD = { falling = "falling", watching = "listings piling up", settling = "settled at a new price" }
local function WatchLaneRows()
    local out, seen = {}, {}
    local E, F = FT.Engine, FT.Feed
    if not E then return out end
    local match = FT.NameMatcher(T.search)
    local function Row(id, rank)
        if seen[id] or (match and not match(id)) then return end
        local c = E.Call(id)
        if not (c and c.market) then return end
        seen[id] = true
        local mk = c.market
        -- (Update 132, Jay: "remove Keep, Pass and Not yet from Markets to watch") what it's doing, in its own words
        local sig = (c.verdict == "BUY" and "BUY") or ((c.trap or c.tag:find("^group_")) and "FALLING") or (c.verdict == "WAIT" and "WATCHING") or "STEADY"
        local pd = FT.Sales.PerDayText(FT.Sales.Rate(id))
        out[#out + 1] = { id = id, fit = true, signal = sig, strength = c.strength or 1, rank = rank,
            reason = (sig == "BUY" and FT.C("up", c.plain) or c.plain) .. (c.where and FT.C("dim", "  ·  " .. c.where) or "")
                .. (pd and FT.C("dim", "  ·  " .. pd) or ""),
            value = FT.C(sig == "BUY" and "up" or "text", FT.Money(mk.now or mk.normal, "short")) .. FT.C("dim", "  " .. string.format(L["usual %s"], FT.Money(math.floor(mk.normal), "short"))) }
    end
    for _, a in ipairs(E.Alerts()) do
        out[#out + 1] = { id = a.sample, title = string.format("%s: %s", a.name or L["a group"], L[GROUP_WORD[a.state]]), fit = true, rank = -1,
            signal = a.state == "settling" and "SETTLED" or (a.state == "watching" and "WATCHING") or "FALLING", strength = 2,
            reason = a.p24 and string.format(L["price %+d%% on its last 24 hours, listings %+d%%"], math.floor((a.p24 - 1) * 100 + 0.5), math.floor(((a.l24 or 1) - 1) * 100 + 0.5)) or "" }
    end
    for _, h in ipairs(FT.Port and FT.Port.Rows and FT.Port.Rows() or {}) do
        local c = E.Call(h.id)
        if c and (c.trap or (c.tag or ""):find("^group_")) then Row(h.id, 0) end
    end
    for id in pairs(FT.db.watch or {}) do Row(id, 1) end
    -- (Update 132, Jay: "Markets to watch is really good... a very default list, expand on it") beyond the buys: the
    -- day's biggest moves on busy items, what's selling far faster than usual at a steady price, and books thinning
    -- out under a steady price (the study's one mild up sign: 27% rose 5%+ against 16%) - each with what it means
    local moved, fast, thin = {}, {}, {}
    for id in pairs(F and F.ReadIDs and F.ReadIDs() or {}) do
        local r = F.Read(id)
        local now = r and FT.Price(id)
        if r and now and (now <= r.usual * 0.8 or (r.vwap and r.vwap <= r.usual * 0.85)) then
            local c = E.Call(id)
            if c and c.verdict == "BUY" then Row(id, 2) end
        end
        if r and r.vwap and r.usual > 0 then
            local dev = r.vwap / r.usual - 1
            if math.abs(dev) >= 0.10 then moved[#moved + 1] = { id = id, dev = dev } end
            if r.salesx and r.salesx >= 1.8 and math.abs(dev) < 0.05 then fast[#fast + 1] = { id = id, x = r.salesx } end
            if r.l24 and r.l24 <= 0.7 and r.p24 and r.p24 >= 0.98 then thin[#thin + 1] = { id = id, l = r.l24 } end
        end
    end
    table.sort(moved, function(a, b) return math.abs(a.dev) > math.abs(b.dev) end)
    for i = 1, math.min(12, #moved) do Row(moved[i].id, 3) end
    local function Plain(id, rank, sig, reason)
        if seen[id] or (match and not match(id)) then return end
        local c = E.Call(id)
        if not (c and c.market) then return end
        seen[id] = true
        local mk = c.market
        out[#out + 1] = { id = id, fit = true, signal = sig, strength = 1, rank = rank, reason = reason,
            value = FT.C("text", FT.Money(mk.now or mk.normal, "short")) .. FT.C("dim", "  " .. string.format(L["usual %s"], FT.Money(math.floor(mk.normal), "short"))) }
    end
    table.sort(fast, function(a, b) return a.x > b.x end)
    for i = 1, math.min(8, #fast) do
        Plain(fast[i].id, 4, "WATCHING", string.format(L["selling %.1fx its usual at a steady price: buyers are in"], fast[i].x))
    end
    table.sort(thin, function(a, b) return a.l < b.l end)
    for i = 1, math.min(8, #thin) do
        Plain(thin[i].id, 5, "WATCHING", string.format(L["listings down %d%% on the day at a steady price: a mild up sign"], math.floor((1 - thin[i].l) * 100 + 0.5)))
    end
    table.sort(out, function(a, b) return a.rank < b.rank end)
    return out
end
T.WatchLaneRows = WatchLaneRows

local function MatRows()
    if matsShow == "level" then
        if T.levelProf then return LevelMatRows() end
        if T.investLane == "level" then return LevelMatRows() end
        return WatchLaneRows()
    end
    local profs = YourProfs()
    local th = (FT.S.buyBelow or 15) / 100
    local match = FT.NameMatcher(T.search)
    local out = {}
    for _, r in ipairs(FT.Market.Rows() or {}) do
        if r.cls == 7 and MAT_SUBS[r.sub] and r.price and (not match or match(r.id)) and not FT.VendorSkip(r.id, r.price) then
            local rate = FT.Sales.Rate(r.id)
            local perDay = rate and rate.perDay or 0
            local yours = false
            for _, rc in ipairs(FT.Craft.UsedIn(r.id) or {}) do if profs[rc.prof] then yours = true break end end
            if perDay >= 3 and (matsShow == "all" or yours) then
                local s = FT.An.Stats(r.id)
                local sig, _, why = FT.An.BuySignal(s)
                local below = s.avg and s.avg * (1 - th) or nil
                local label, signal, strength
                if sig == "BUY" then label, signal, strength = L["BUY"], "BUY", 3
                elseif sig == "EXPENSIVE" or sig == "WATCH" then label, signal, strength = nil, "WAIT", 2
                elseif sig == "FAIR" then label, signal, strength = nil, "WAIT", 1
                else label, signal, strength = nil, "NODATA", 0 end
                local bits = {}
                if below then bits[#bits + 1] = string.format(L["buy below %s"], FT.Money(math.floor(below), "short")) end
                if sig == "WATCH" or sig == "EXPENSIVE" then bits[#bits + 1] = FT.C("dim", why) end
                local paid = FT.PaidText(r.id)
                if paid then bits[#bits + 1] = paid end
                bits[#bits + 1] = FT.C("dim", FT.Sales.PerDayText(rate))
                out[#out + 1] = {
                    id = r.id, fit = true, reason = table.concat(bits, FT.C("dim", "  ·  ")),
                    value = FT.C(sig == "BUY" and "up" or "text", FT.Money(r.price, "short")) .. FT.C("dim", " " .. L["now"]),
                    signal = signal, label = label, strength = strength,
                    rank = (sig == "BUY" and 0 or (sig == "FAIR" and 1 or 2)), dev = s.dev or 0, vol = perDay * r.price,
                }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.rank == 0 and a.dev ~= b.dev then return a.dev < b.dev end
        return a.vol > b.vol
    end)
    return out
end
T.MatRows = MatRows

-- (Update 69) Materials' Show: "yours", "all" or "level" (Leveling mats)
function T.SetMatsShow(v)
    matsShow = v
    if T.matsView and T.matsView.show then T.matsView.show:SetValue(v) end
    T.RefreshMats()
end

function T.SetFlipMode(v)
    -- (Update 72) "level": Leveling mats, Flip's second section
    if v == "level" or v == "deals" then v = "mats" end -- (Update 84: Deals went; Invest takes its place)
    -- (Update 118) an old Hold link: Invest's Hold lane
    if v == "hold" then v = "mats"; T.investLane = "crafts" end
    local key = nil
    matsShow = "level"
    T.levelProf = nil -- (Update 76) a section click: every route again
    T.flipMode = v
    if FT.GroupShows then FT.GroupShows("make", key or (v == "mats" and "levelmats") or (v == "de" and "de") or (v == "crates" and "crates") or "levelmats") end
    if T.matsView and T.matsView.mode then T.matsView.mode:SetValue(v) end
    T.SetView("make")
    if v == "mats" then T.RefreshMats() elseif v == "de" then FT.EnchantView.Refresh()
    elseif v == "crates" then FT.CratesView.Refresh() else T.RefreshDeals() end
    if FT.NavNote then FT.NavNote() end
end

function T.RefreshMats()
    local f = T.matsView
    if not (f and f:IsShown()) then return end
    local rows = MatRows()
    -- (Update 118, Jay: "change that back to the invest tab") Invest's lanes again: no market essay, no crafts, items only
    local lane = T.investLane or "crafts"
    f.list:SetEmptyText((lane == "crafts" and L["No craft that pays on your characters right now."])
        or (lane == "watch" and L["Nothing moving right now: no group falling, no buy the study backs."])
        or L["No prices for leveling materials yet: they come with the next price update."])
    if f.lane then f.lane:SetValue(lane) end
    f.hint:SetText((lane == "crafts" and L["What your characters can make for more than its materials."])
        or (lane == "watch" and L["Groups on the move, your watchlist, and the buys the price study backs."])
        or L["What levelers burn, each with Wolf's call: buys first."])
    -- (Update 85, Jay) BUY first, then the rest; the count is the rows that show BUY
    local now = FT.BuyCount(rows)
    if lane == "level" or T.levelProf then rows = FT.TagOrder(rows) end
    -- (Update 128) prices arriving while it's open don't reshuffle it: once a minute at most
    rows = FT.Steady("invest:" .. lane .. ":" .. (T.levelProf or ""), rows)
    f.list:SetItems(rows, true)
    f.count:SetText(now > 0 and FT.C("up", string.format(L["%d to buy now"], now)) or "")
    -- (Update 77) the old line counting why each material wasn't a dip went with the dip-only list
    local line
    -- (Update 76) one route's materials (from Level it up)
    if T.levelProf then
        line = string.format(L["%s's route: what it eats - a buy now, or the price to get in at."], L[T.levelProf] or T.levelProf)
    end
    if f.allRoutes then f.allRoutes:SetShown(T.levelProf ~= nil) end
    if line then
        f.hint.allBits = true -- (it explains the list: every count)
        UI.FitBits(f.hint, line)
        f.count:SetText("")
    end
end

function T.SetView(view)
    -- the old names (the tour, What's new, other pages): one Make gold list now; Sell yours is in Portfolio
    if view == "sell" then
        FT.SelectTab("portfolio")
        FT.Tabs.portfolio.SetView("sell")
        return
    end
    if view == "deals" or view == "HOUSES" or view == "RESELL" or view == "VENDOR" or view == "signals" then view = "make" end
    T.view = view
    if T.viewSeg then T.viewSeg:SetValue(view) end
    -- (Update 116, Jay: "best right now and hold have the exact same information") Hold keeps its own button: setting the
    -- bar back to Best right now ran Best's click and undid the filter
    if FT.GroupShows and view == "make" then FT.GroupShows("make", (T.flipMode == "mats" and "levelmats") or (T.flipMode == "de" and "de") or (T.flipMode == "crates" and "crates") or "levelmats") end
    if FT.GroupShows and view == "farm" and FT.FARM_KEY then FT.GroupShows("make", FT.FARM_KEY[T.FarmMode and T.FarmMode() or "all"] or "spots") end
    local deals = DEAL_VIEWS[view]
    if dealsView then
        dealsView:SetShown((deals and T.flipMode ~= "mats" and T.flipMode ~= "de" and T.flipMode ~= "crates") or false)
    end
    if T.matsView then T.matsView:SetShown((deals and T.flipMode == "mats") or false) end
    if T.enchView then T.enchView:SetShown((deals and T.flipMode == "de") or false) end
    if T.cratesView then T.cratesView:SetShown((deals and T.flipMode == "crates") or false) end
    if sellView then sellView:SetShown(view == "sell") end
    if farmView then farmView:SetShown(view == "farm") end
    if craftView then craftView:SetShown(view == "craft") end
    T.Refresh()
end

---------------------------------------------------------------------------
-- A plain list view (Sell yours, the Farm Board): a bar on top, one list
---------------------------------------------------------------------------
local function ListView(p, onClick, onEnter, rightClick)
    local f = CreateFrame("Frame", nil, p)
    f:SetPoint("TOPLEFT", 8, -34) -- (Update 74: the line above it went)
    f:SetPoint("BOTTOMRIGHT", -8, 8)
    f:Hide()
    f.hint = UI.Text(f, 11, "dim")
    f.hint:SetPoint("TOPLEFT", 0, -32)
    f.hint:SetPoint("RIGHT", 0, 0)
    if f.hint.SetWordWrap then f.hint:SetWordWrap(false) end
    f.count = UI.Text(f, 11, "dim", "RIGHT")
    f.count:SetPoint("TOPRIGHT", 0, -6)
    local box = UI.Panel(f, "bg1", "line")
    box:SetPoint("TOPLEFT", 0, -50)
    box:SetPoint("BOTTOMRIGHT", 0, 0)
    f.box = box
    f.list = UI.List(box, {
        rowHeight = UI.RowH(46),
        setup = RowSetup,
        update = function(row, x)
            row.icon:SetItem(x.id)
            row.name:SetText(x.title or (FT.ItemText(x.id, 40) .. (x.qty and FT.C("dim", "  x" .. FT.Num(x.qty)) or "")))
            row.reason.fitText = nil -- (not a deal line fitted before)
            if x.fit then UI.FitBits(row.reason, x.reason or "") else row.reason:SetText(x.reason or "") end
            row.value:SetText(x.value or "")
            row.badge:Set(x.signal, x.label, x.strength or 2, x.id)
        end,
        onClick = onClick,
        onEnter = onEnter,
        rightClick = rightClick,
    })
    f.list:SetPoint("TOPLEFT", 1, -2)
    f.list:SetPoint("BOTTOMRIGHT", -1, 2)
    if f.list.empty then f.list.empty:SetWidth(460) end
    return f
end

-- Sell yours: each thing you own (every character) and the best way to turn it into gold - the vendor, this
-- auction house, or the other one when it pays clearly more after its cut; how many to list at once
local function SellYours()
    local out = {}
    local here = FT.house
    local other = (here == "neutral") and "faction" or "neutral"
    local H = FT.House
    for _, h in ipairs((FT.Port.Rows())) do
        local id = h.id
        -- the price to list at here: not under a bait lot, not at a spike that won't last (FT.An.Stats listAt)
        local st = h.stats
        local listAt = (st and st.listAt) or h.price
        local netHere = listAt * (1 - FT.Cut(here))
        local vendor = FT.SellPriceKnown(id) or 0
        -- only this house since v0.28 (no "sell it at the other house")
        local pOther = nil
        local netOther = pOther and pOther * (1 - FT.Cut(other)) or 0
        local x = { id = id, qty = h.qty }
        local unit, house
        if vendor > 0 and vendor >= netHere and vendor >= netOther then
            x.signal, unit = "VENDOR", vendor
            x.reason = L["A vendor pays more than the auction house"]
        elseif netOther > netHere * 1.1 then
            x.signal, x.label, unit, house = "HOUSES", L["AH TO AH"], netOther, other
            x.reason = string.format(L["%s pays %s (here %s)"], H.Name(other), FT.Money(pOther, "short"),
                FT.Money(h.price, "short"))
        else
            unit, house = netHere, here
            local own = h.signal == "SELL" or h.signal == "HOLD" or h.signal == "TRIM"
            x.signal = own and h.signal or "SELL"
            x.label = (not own) and L["SELL"] or nil
            x.reason = h.reason or string.format(L["%s each here"], FT.Money(listAt, "short"))
            if st and st.bait then
                x.reason = x.reason .. FT.C("dim", "  ·  ") .. FT.C("accent", string.format(L["list at %s: the cheapest one looks like bait"], FT.Money(listAt, "short")))
            end
        end
        -- how many at once: what sells there in two days
        local rate = house and FT.Sales.RateIn(house, id)
        if rate and rate.perDay and rate.perDay > 0 then
            local cap = math.max(1, math.floor(rate.perDay * 2 + 0.5))
            if cap < h.qty then x.reason = x.reason .. FT.C("dim", "  ·  ") .. string.format(L["list %s at a time"], FT.Num(cap)) end
        elseif house and rate and rate.hours and rate.hours >= 12 then
            x.reason = x.reason .. FT.C("dim", "  ·  ") .. FT.C("down", L["hardly sells"])
        end
        x.sortV = unit * h.qty
        x.value = FT.C("up", FT.Money(math.floor(x.sortV), "short"))
        -- (Update 81) a pile - more than three days of a seller's share - gets its sell-down plan
        if x.signal ~= "VENDOR" and FT.SellDown and FT.SellDown.Pile(id, h.qty, h.price) then
            local plan = FT.SellDown.Plan(id, h.qty)
            if plan then
                x.plan = plan
                x.signal, x.label = "SELL", L["SELL DOWN"]
                x.reason, x.fit = FT.SellDown.Line(plan), true
                local lines = FT.SellDown.Lines(plan)
                local crafts = false
                for _, t in ipairs(plan.today) do if t.kind == "craft" and t.known then crafts = true end end
                if crafts then lines[#lines + 1] = FT.C("accent", L["Right-click: today's crafts go into Mass craft."]) end
                x.why = table.concat(lines, "\n")
                x.sortV = x.sortV * 1.5 -- (the piles first)
            end
        end
        out[#out + 1] = x
    end
    table.sort(out, function(a, b) return a.sortV > b.sortV end)
    return out
end

-- The Farm Board: raw materials ranked by the gold the market pays for them a day (price x how many sell a
-- day), with the week's move. Where to farm them is up to you: right-click gives a Wowhead link.
local FARM_KINDS = {
    { "all", "All materials" }, { "ore", "Ore & stone" }, { "herb", "Herbs" }, { "leather", "Leather" }, { "cloth", "Cloth" },
    { "elemental", "Elemental" }, { "gem", "Gems" },
}
-- (v0.55) what Farm it shows: materials (their kind in a dropdown), Drops, Dungeons, Spots (v0.63: the open-world
-- farms; Next week's calls stay on Today's Coming up)
-- (Update 83) Dungeons once: its own section
local FARM_MODES = { { "all", "Materials" }, { "drops", "Drops" }, { "spots", "Spots" } }
local farmMode = "all"
local dropSort, dropDungeon, dungeonMode = "price", nil, "full"
local FARM_CLASS = FT.Farm.CLASS -- the item classes and subclasses of each (FT.Farm)
local farmKind = "all"

local function FarmKindOf(r)
    -- (v0.50: crafted materials - bars, bolts, cured hides, transmutes - aren't farmed)
    if FT.Where and r.id and not FT.Where.Farmable(r.id) then return nil end
    for k, c in pairs(FARM_CLASS) do
        if r.cls == c[1] and (c[2] == nil or r.sub == c[2]) then return k end
    end
    return nil
end

-- What one farmer could make of it a day: you sell a share of what sells (a fifth), and no more than you'd
-- gather in an hour or so (40). The whole market's trade (price x everyone's sales: "12,821g a day") told a new
-- player nothing about what they would make.
-- Something that sells under 20 a day is rare (a gem, a rare drop): no one farms three of those a day, so it
-- ranks after the ones you can go and gather.
local FARM_SHARE, FARM_MAX, FARM_COMMON = 0.2, 40, 20
local FARM_DAY_MIN = 50000 -- (Update 131) 5g
local function FarmYours(price, perDay)
    return price * math.min((perDay or 0) * FARM_SHARE, FARM_MAX)
end
local function FarmRank(price, perDay)
    local v = FarmYours(price, perDay)
    if (perDay or 0) < FARM_COMMON then return v / 1000 end
    return v
end
T.FarmYours = FarmYours

-- One item's line on the farm list (nil: not something you farm, or not the kind chosen)
local function FarmEntry(r)
    local kind = r.price and FarmKindOf(r)
    if not (kind and (farmKind == "all" or farmKind == kind) and not r.gone) then return nil end
    local rate = FT.Sales.Rate(r.id)
    local perDay = rate and rate.perDay or 0
    -- (Update 131, Jay's audit: skinning for 77 copper) a farm a day's selling share pays under 5g for isn't one
    if FarmYours(r.price, perDay) < FARM_DAY_MIN then return nil end
    -- (95.14) its words are written once it's among the 80 kept (FarmSort): for every item they were ~50 MB of
    -- throwaway text at each login
    return { id = r.id, sortV = FarmRank(r.price, perDay), yours = FarmYours(r.price, perDay), price = r.price, perDay = perDay,
        rate = rate, ch7 = r.ch7 }
end
local function FarmWords(e)
    local rate, ch7 = e.rate, e.ch7
    local bits = {}
    if rate then bits[#bits + 1] = FT.Sales.PerDayText(rate) else bits[#bits + 1] = L["sales not seen yet"] end
    if ch7 then bits[#bits + 1] = FT.Pct(ch7) .. " " .. L["this week"] end
    if e.yours > 0 then bits[#bits + 1] = string.format(L["you could sell %s a day"], FT.Money(math.floor(e.yours), "short")) end
    e.reason = table.concat(bits, FT.C("dim", "  ·  "))
    e.value = FT.C("up", FT.Money(e.price, "short")) .. FT.C("dim", " " .. L["each"])
    e.signal = (ch7 or 0) >= 0.1 and "SELL" or ((ch7 or 0) <= -0.1 and "BUY" or "HOLD")
    e.label = ((ch7 or 0) >= 0.1 and L["HOT"]) or ((ch7 or 0) <= -0.1 and L["COOLING"]) or L["STEADY"]
    e.rate = nil
end

local function FarmSort(out)
    table.sort(out, function(a, b) return a.sortV > b.sortV end)
    while #out > 80 do table.remove(out) end
    for _, e in ipairs(out) do FarmWords(e) end
    return out
end

-- Made once per market list and farm choice (the overview asks every time it draws). New prices: the last list
-- stays until the new one is worked out in the background, a few ms a frame - not all of it in one frame.
local farmCache, farmFor, farmKindFor, farmJob, farmStale
local function FarmLater()
    local rows = FT.Market.Rows()
    if not rows or not farmCache then farmCache, farmStale = nil, false return end
    if farmJob then farmJob.Cancel() end
    local kindNow, out = farmKind, {}
    farmJob = FT.Job("farm", #rows, function(k)
        if FT.Market.Rows() ~= rows then return false end
        local e = FarmEntry(rows[k])
        if e then out[#out + 1] = e end
    end, function()
        farmJob, farmStale = nil, false
        if farmKind ~= kindNow then return end
        farmCache, farmFor, farmKindFor = FarmSort(out), rows, kindNow
        if T.RefreshFarm then T.RefreshFarm() end
    end, 3)
end
-- (91.1, Jay: "running at 300 MB while the auction house is up") the Farm list is worked out again only while its
-- page is on screen: new prices at the auction house rebuilt it - every item in the market - in the background
-- whatever page was open (it's worked out on the page's next opening instead)
local function Stale()
    farmStale = farmCache ~= nil
    if farmView and farmView:IsVisible() then FT.Debounce("farmList", 0.5, FarmLater) end
end
FT.On("FT_MARKET_READY", Stale)
FT.On("FT_SCAN_DONE", function(mode) if mode ~= "mine" then Stale() end end)
-- (95.14, Jay: "on login Wolf takes up too much memory... smooth it all") the first list of a login, worked out in the
-- background a few ms a frame: Today's best move (the login's chat line) asked for it all at once, every item in the
-- market in one frame (half a second, 20 s after login)
local farmFirst
local function FarmFirst()
    local rows = FT.Market.Rows()
    if farmFirst or not rows or (farmCache and farmFor == rows and farmKindFor == farmKind) then return end
    local kindNow, out = farmKind, {}
    farmFirst = FT.Job("farm:first", #rows, function(k)
        if FT.Market.Rows() ~= rows then farmFirst = nil return false end
        local e = FarmEntry(rows[k])
        if e then out[#out + 1] = e end
    end, function()
        farmFirst = nil
        if farmKind ~= kindNow or FT.Market.Rows() ~= rows then return end
        farmCache, farmFor, farmKindFor, farmStale = FarmSort(out), rows, kindNow, false
        if T.RefreshFarm then T.RefreshFarm() end
        FT.Fire("FT_FARM_READY")
    end, 3)
end
FT.On("FT_MARKET_READY", function() if not farmCache then C_Timer.After(3, FarmFirst) end end)
-- soon: a caller that can do without it for now (Today's cards): the list as it stands (nil before the first),
-- the first one started in the background
local function FarmRows(soon)
    local rowsNow = FT.Market.Rows()
    -- the same list, or the last one while the new one is worked out
    if farmCache and farmKindFor == farmKind and (farmFor == rowsNow or farmJob or farmStale) then return farmCache end
    if soon then FarmFirst() return farmCache end
    local out = {}
    for _, r in ipairs(rowsNow or {}) do
        local e = FarmEntry(r)
        if e then out[#out + 1] = e end
    end
    farmCache, farmFor, farmKindFor = FarmSort(out), rowsNow, farmKind
    return farmCache
end

T.ListView, T.SellYours = ListView, SellYours

-- Craft for profit: every recipe of WoW Forever whose product sells every day, by the gold it should make a day
local function BuildCraftView(p)
    local f = ListView(p, function(x)
        if UI.ItemClick(x.id) then return end
        FT.ShowCraft(x.recipe)
    end, function(row, x)
        UI.TipItem(row, x.id)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L["Click: every material, what it costs, and crafting vs buying it ready."], 0.6, 0.64, 0.7, true)
        GameTooltip:Show()
    end)
    -- every profession by default; one profession, and only what your characters know, on a choice
    local profs = { { "all", L["All professions"] } }
    for _, p in ipairs({ "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid", "Leatherworking", "Mining", "Tailoring" }) do
        profs[#profs + 1] = { p, L[p] }
    end
    f.prof = UI.Dropdown(f, 150, profs, function(v)
        T.craftProf = v
        T.RefreshCraft()
    end)
    f.prof:SetPoint("TOPLEFT", 0, 0)
    T.craftProf = T.craftProf or "all"
    f.prof:SetValue(T.craftProf)
    f.known = UI.Segmented(f, { { "all", L["Every recipe"] }, { "known", L["Ones you know"] } }, function(v)
        T.craftFilter = v
        T.RefreshCraft()
    end, 22)
    f.known:SetPoint("LEFT", f.prof, "RIGHT", 8, 0)
    T.craftFilter = T.craftFilter or "all"
    f.known:SetValue(T.craftFilter)
    f.hint:SetText(L["Every profession's crafts worth making: sell what it makes, or disenchant it. The ones you know say so in green."])
    f.list:SetEmptyText(L["Working out every recipe..."])
    return f
end

function T.RefreshCraft()
    if not (craftView and craftView:IsShown()) then return end
    local list = FT.Craft.ProfitCrafts(function() T.RefreshCraft() end)
    if not list then
        craftView.list:SetEmptyText(L["Working out every recipe..."])
        craftView.list:SetItems({}, true)
        return
    end
    local matches = FT.NameMatcher(T.search)
    local out = {}
    local ench = FT.Enchant and FT.Enchant.Skill()
    for _, c in ipairs(list) do
        if (T.craftFilter ~= "known" or c.known) and (T.craftProf == "all" or c.prof == T.craftProf) and (not matches or matches(c.id)) then
            local e = c.eval
            local qty = c.recipe.outputQty or 1
            local how
            if c.mode == "de" then
                how = string.format(L["Costs %s to make, disenchants for %s"], FT.Money(math.floor(e.cost), "short"), FT.Money(math.floor(c.deValue or 0), "short"))
                -- (Update 85.6) into what, and how many a day it's worth making: a tenth of what that sells a day
                if c.deMat then
                    how = how .. FT.C("dim", "  ·  " .. (c.deMatPerDay and string.format(L["%s, sells %s a day"], FT.Name(c.deMat) or "?", FT.Num(math.floor(c.deMatPerDay + 0.5)))
                        or (FT.Name(c.deMat) or "?")))
                end
                if c.perDayCrafts and c.perDayCrafts > 5 then
                    how = how .. FT.C("accent", "  ·  " .. string.format(L["room for about %d a day"], math.floor(c.perDayCrafts)))
                end
                if not ench or (c.deSkill and ench < c.deSkill) then how = how .. FT.C("accent", "  ·  " .. string.format(L["needs an enchanter (%d)"], c.deSkill or 1)) end
            else
                how = string.format(L["Costs %s to make, sells for %s"], FT.Money(math.floor(e.cost), "short"), FT.Money(math.floor(e.revenue), "short"))
                how = how .. FT.C("dim", "  ·  " .. (c.perDay and string.format(L["sells %s a day"], FT.Num(math.floor(c.perDay + 0.5))) or L["sales not seen yet"]))
            end
            out[#out + 1] = {
                id = c.id, recipe = c.recipe, qty = qty > 1 and qty or nil,
                signal = c.mode == "de" and "DE" or "CRAFT",
                label = c.mode == "de" and L["CRAFT + DE"] or L["CRAFT IT"], strength = c.known and 3 or 1,
                reason = how .. FT.C("dim", "  ·  " .. L[c.recipe.prof or "?"])
                    .. (c.cooldown and FT.C("accent", "  ·  " .. string.format(L["once every %d days (cooldown)"], c.cooldown)) or "")
                    .. (c.known and FT.C("up", "  ·  " .. L["you know it"]) or ""),
                value = FT.C("up", "+" .. FT.Money(math.floor(c.profit), "short")) .. FT.C("dim", " " .. L["each craft"]),
            }
        end
    end
    -- your crafters, on the line under the choices
    local crafters = FT.Craft.CraftersText and FT.Craft.CraftersText()
    craftView.hint:SetText(crafters and (FT.C("accent", L["Your crafters"]) .. ":  " .. crafters)
        or L["Every profession's crafts worth making: sell what it makes, or disenchant it. Log in each crafter once so their professions show here."])
    craftView.list:SetEmptyText(T.craftFilter == "known" and L["None of the recipes you know makes a profit right now. Open your profession windows once so they're known."]
        or L["No craft makes a profit on a product that sells every day right now."])
    craftView.count:SetText(#out > 0 and string.format(L["%d crafts"], #out) or "")
    craftView.list:SetItems(out, true)
end
FT.On("FT_CRAFTS_READY", function() T.RefreshCraft() end)
T.FarmRows = function(soon) return FarmRows(soon) end

local SpotTip -- (v0.63, with Spots below)

-- (v0.55) a dungeon's tooltip: what pays in it, the coin, the time
local function DungeonTip(row, x)
    local d = x.dungeonInfo
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(d.name, 1, 0.82, 0)
    UI.TipWords(string.format(L["Level %s  ·  the door is in %s"], d.lv, L[d.door] or d.door))
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine((dungeonMode == "trash" and L["The trash, steady"] or L["A run, steady"]), FT.Money(math.floor(d.steady), "gold"), 0.85, 0.87, 0.9, 1, 1, 1)
    if not d.solo then
        GameTooltip:AddDoubleLine(string.format(L["Each, in a group of %d"], 5), FT.Money(math.floor(d.each), "gold"), 0.85, 0.87, 0.9, 0.12, 1, 0.12)
    end
    GameTooltip:AddDoubleLine(L["Of it, coin"], FT.Money(math.floor(d.coin), "gold"), 0.6, 0.64, 0.7, 0.6, 0.64, 0.7)
    if d.jackpot > 0 then
        GameTooltip:AddDoubleLine(L["Rare drops, on average (not counted above)"], "+" .. FT.Money(math.floor(d.jackpot), "gold"), 0.95, 0.75, 0.3, 0.95, 0.75, 0.3)
    end
    for _, t in ipairs(d.top) do
        local n = t.n >= 10 and FT.Num(math.floor(t.n + 0.5)) or string.format("%.1f", t.n)
        GameTooltip:AddDoubleLine(FT.ItemText(t.id, 32) .. FT.C("dim", "  x" .. n .. (t.jackpot and ("  " .. L["rare"]) or "")),
            FT.Money(math.floor(t.worth), "short"), 1, 1, 1, t.jackpot and 0.95 or 0.85, t.jackpot and 0.75 or 0.87, t.jackpot and 0.3 or 0.9)
    end
    GameTooltip:AddLine(" ")
    if d.measured then
        GameTooltip:AddLine(string.format(L["Your own runs here: %s an hour"], FT.Money(math.floor(d.measured), "gold")), 0.12, 1, 0.12, true)
    else
        GameTooltip:AddLine(string.format(d.solo and L["About %d min a clear on your own: %s an hour. Run it with the session tracker on and Wolf measures it."]
            or L["About %d min a full clear of every wing: %s an hour each. Run it with the session tracker on and Wolf measures it."],
            d.min, FT.Money(math.floor(d.hour), "gold")), 0.6, 0.64, 0.7, true)
    end
    local how = FT.DUNGEON_FARMS and FT.DUNGEON_FARMS[d.name]
    if how then
        UI.TipWords(L["How it's farmed"] .. ": " .. how.how, true)
        GameTooltip:AddLine(L["Who solos it"] .. ": " .. how.solo, 0.75, 0.78, 0.82, true)
    end
    if d.hardSolo then
        GameTooltip:AddLine(L["Hard solo: under 8 levels below you, its elites hit back. Smaller pulls, and slower."], 1, 0.6, 0.18, true)
    end
    GameTooltip:AddLine(L["The average of its loot tables: a lucky epic beats it, a dry run doesn't."], 0.6, 0.64, 0.7, true)
    GameTooltip:AddLine(L["Click: its card - its best loot, how it's farmed, what a run is made of"], 0.6, 0.64, 0.7)
    GameTooltip:Show()
end

local function BuildFarmView(p)
    local f = ListView(p, function(x, button, row)
        -- (Update 87) a dungeon or a spot: its card, its loot or drops in its web (what a run is made of, all its
        -- drops and the spot's place on Make gold are links on it)
        if x.dungeonInfo then
            if FT.Link then FT.Link.Open("dungeon", x.dungeonInfo.name) else FT.ShowDungeon(x.dungeonInfo, dungeonMode) end
            return
        end
        if x.spotInfo and FT.Link then FT.Link.Open("spot", x.spotInfo.spot.n) return end
        if not x.id then return end
        if button == "RightButton" then
            if FT.Link then FT.Link.Menu(x.id, row, { { L["Where to farm it"], function() FT.ShowFarm(x.id) end } }) else UI.WatchMenu(x.id) end
            return
        end
        if UI.ItemClick(x.id) then return end
        FT.ShowFarm(x.id)
    end, function(row, x)
        if x.dungeonInfo then DungeonTip(row, x) return end
        if x.spotInfo then SpotTip(row, x) return end
        UI.TipItem(row, x.id)
        GameTooltip:AddLine(" ")
        if x.call then
            UI.TipWords(FT.Ahead.SureLine(x.call), true)
            if x.call.event then GameTooltip:AddLine(string.format(L["%s is on the calendar: a known pull."], x.call.event.name), 0.75, 0.78, 0.82, true) end
        end
        if x.drop and x.drop.others > 0 then
            GameTooltip:AddLine(string.format(L["%d more mobs drop it: its page lists them."], x.drop.others), 0.75, 0.78, 0.82, true)
        end
        -- (Update 71) a hot farm: how its hour is made, today against usual
        if x.hot then
            local h = x.hot
            GameTooltip:AddLine(string.format(L["Hot right now: %s. About %d kills an hour, all its loot at today's prices: about %s an hour, against %s at the usual ones."],
                h.who.name, math.floor(h.kills + 0.5), FT.Money(math.floor(h.now), "gold"), FT.Money(math.floor(h.usual), "gold")), 0.4, 0.9, 0.4, true)
            for _, r in ipairs(h.what) do
                GameTooltip:AddDoubleLine(FT.ItemText(r.id, 26), string.format("%s %s", FT.Money(math.floor(r.now), "short"), FT.Pct(r.rise)), 0.85, 0.87, 0.9, 0.4, 0.9, 0.4)
            end
            GameTooltip:AddLine(L["Held on two price reads in a row; what you'd drop past what the market takes is counted at a vendor's price. Rises can fade by the time you get there."], 0.6, 0.64, 0.7, true)
        end
        GameTooltip:AddLine(L["Click: where to farm it || Right-click: more"], 0.6, 0.64, 0.7)
        GameTooltip:Show()
    end, true)
    local modes = {}
    for _, k in ipairs(FARM_MODES) do modes[#modes + 1] = { k[1], L[k[2]] } end
    f.kind = UI.Segmented(f, modes, function(v)
        farmMode = v
        if v ~= "drops" then dropDungeon = nil end
        T.RefreshFarm()
        if FT.NavNote then FT.NavNote() end
    end, 22)
    f.kind:SetPoint("TOPLEFT", 0, -1)
    f.kind:SetValue(farmMode)
    f.kind:Hide() -- (Update 72) the section row above picks the mode
    T.farmKindBar = f.kind
    -- (v0.61) a dungeon's drops (its card's All its drops)
    function T.ShowDungeonDrops(name)
        dropDungeon, farmMode = name, "drops"
        f.kind:SetValue("drops")
        if FT.GroupShows then FT.GroupShows("make", "spots") end
        T.RefreshFarm()
        if FT.NavNote then FT.NavNote() end
    end
    -- (v0.61) Farm it's mode, for Back and Forward
    function T.FarmMode() return farmMode end
    function T.SetFarmMode(v)
        if v == "all" then v = "spots" end -- (Update 75) Gathering went: Farm's Show has herbs and mining
        farmMode = v
        if v ~= "drops" then dropDungeon = nil end
        f.kind:SetValue(v)
        if FT.GroupShows and FT.FARM_KEY then FT.GroupShows("make", FT.FARM_KEY[v] or "spots") end
        T.RefreshFarm()
        if FT.NavNote then FT.NavNote() end
    end
    function T.FarmModeName(v) for _, k in ipairs(FARM_MODES) do if k[1] == v then return L[k[2]] end end return v end
    -- next to it, the choice of the mode: the kind of material / how drops sort / full clears or the trash
    local mats = {}
    for _, k in ipairs(FARM_KINDS) do mats[#mats + 1] = { k[1], L[k[2]] } end
    f.mat = UI.Dropdown(f, 130, mats, function(v)
        farmKind = v
        T.RefreshFarm()
    end)
    -- (v0.63) who the farms are for: all your characters (each farm with its level), or one (only what its level
    -- can do) - on the second row's right
    f.forLabel = UI.Text(f, 12, "muted")
    f.forPick = UI.Dropdown(f, 170, {}, function(v)
        FT.Me.SetFarmFor(v ~= "all" and v or nil)
        T.RefreshFarm()
    end)
    -- (Update 91) the guide look: one section of the farms this mode shows, the best one first in a box
    UI.ListGuide(f.list, "farm", function(sw) sw:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0) end, {
        group = function() return "all", (farmMode == "dungeons" and L["Dungeons"]) or (farmMode == "drops" and L["Drops"])
            or (farmMode == "spots" and L["Spots"]) or L["What you gather"] end,
    })
    f.forPick:SetPoint("RIGHT", f.list.guideSwitch, "LEFT", -12, 0)
    f.forLabel:SetPoint("RIGHT", f.forPick, "LEFT", -8, 0)
    f.forLabel:SetText(L["For"])
    function f.FillFor()
        local opts = { { "all", L["All my characters"] } }
        for _, c in ipairs(FT.Me.Chars()) do opts[#opts + 1] = { c.key, string.format("%s (%d)", c.name, c.level) } end
        f.forPick:SetOptions(opts)
        f.forPick:SetValue(FT.db.farmFor or "all")
    end
    -- (v0.61) the mode's own choice on a second row, with its label: the sections stay alone on the first
    f.row2 = UI.Text(f, 12, "muted")
    f.row2:SetPoint("TOPLEFT", 2, -2)
    f.mat:SetPoint("LEFT", f.row2, "RIGHT", 10, 0)
    f.mat:SetValue(farmKind)
    f.sort = UI.Segmented(f, { { "price", L["Priciest"] }, { "hour", L["Per hour"] } }, function(v)
        dropSort = v
        T.RefreshFarm()
    end, 22)
    f.sort:SetPoint("LEFT", f.row2, "RIGHT", 10, 0)
    f.sort:SetValue(dropSort)
    f.trash = UI.Segmented(f, { { "full", L["Full clear"] }, { "trash", L["Trash only"] }, { "solo", L["Solo"] } }, function(v)
        dungeonMode = v
        T.RefreshFarm()
    end, 22)
    f.trash:SetPoint("LEFT", f.row2, "RIGHT", 10, 0)
    f.trash:SetValue("full")
    -- (Update 73.1) Spots: Show one kind of farm
    local kinds = {}
    for _, k in ipairs(SPOT_KINDS) do kinds[#kinds + 1] = { k[1], L[k[2]] } end
    f.spotKind = UI.Dropdown(f, 140, kinds, function(v) T.SetSpotKind(v) end)
    f.spotKind:SetPoint("LEFT", f.row2, "RIGHT", 10, 0)
    f.spotKind:Hide()
    f.allDrops = UI.Button(f, L["All drops"], 80, 22, "default", function()
        dropDungeon = nil
        T.RefreshFarm()
    end)
    f.allDrops:FitText(16)
    f.allDrops:SetPoint("LEFT", f.sort, "RIGHT", 12, 0)
    f.hint:SetText(L["Raw materials by what one farmer could sell of them a day, best first. Click one: where to farm it for your level."])
    f.list:SetEmptyText(L["No sales seen yet: the price feed fills this over a few hours."])
    return f
end

-- (v0.55) Drops: mob drops that sell, with the mob, its zone and level, and the odds
local function DropRows()
    local list = FT.Drops.List(function() if farmView and farmView:IsShown() and farmMode == "drops" then T.RefreshFarm() end end)
    if not list then return nil end
    local out = {}
    for _, e in ipairs(FT.Drops.Shown(list, dropSort, dropDungeon, FT.NameMatcher(T.search))) do
        local w = e.who
        local bits = { w.name }
        local where = e.dungeon or (w.zones and w.zones:match("^[^,]+"))
        if where then bits[#bits + 1] = L[where] or where end
        if w.lv then bits[#bits + 1] = string.format(L["level %s"], w.lv) .. (FT.Drops.Elite(w) and (" " .. L["elite"]) or "") end
        bits[#bits + 1] = (not e.guess and FT.Drops.Odds(e.chance)) or FT.C("accent", L["rate unknown"])
        if e.rare then bits[#bits + 1] = FT.C("accent", L["a rare spawn: up now and then"]) end
        if (e.ch7 or 0) <= -0.15 then bits[#bits + 1] = FT.C("down", FT.Pct(e.ch7) .. " " .. L["this week"]) end
        if e.note then bits[#bits + 1] = FT.C("orange", e.note) end
        -- (Update 85.5, Jay) the drop is overpriced on the auction house right now: farming it pays most now
        local dc = FT.Brain and FT.Brain.Call and FT.Brain.Call(e.id, FT.An.Stats(e.id))
        e.high = dc and dc.verdict == "SELL" or false
        if e.high then bits[#bits + 1] = FT.C("up", L["selling high now"]) end
        -- (Update 69) why this number, on every row
        if e.why then bits[#bits + 1] = FT.C("dim", e.why) end
        local value
        if dropSort == "hour" then
            value = e.perHour and (FT.C(e.jackpot and "accent" or "up", FT.Money(math.floor(e.perHour + 0.5), "short"))
                .. FT.C("dim", " " .. L["an hour"]))
                or FT.C("dim", FT.Money(e.price, "short") .. " " .. L["each"])
        else
            value = FT.C("up", FT.Money(e.price, "short")) .. FT.C("dim", " " .. L["each"])
        end
        out[#out + 1] = {
            id = e.id, drop = e, fit = true, reason = table.concat(bits, FT.C("dim", "  ·  ")), value = value,
            signal = "FARM", label = e.rare and L["RARE SPAWN"] or (e.jackpot and L["JACKPOT"]) or (e.group and L["GROUP"] or L["SOLO"]),
            strength = (e.chance > 0 and not e.guess) and 2 or 1, high = e.high,
        }
    end
    -- (85.5) what sells high now first (each kept in the list's own order)
    local keyed = {}
    for i, x in ipairs(out) do keyed[i] = { x = x, i = i } end
    table.sort(keyed, function(a, b) if (a.x.high and true or false) ~= (b.x.high and true or false) then return a.x.high and true or false end return a.i < b.i end)
    for i, k in ipairs(keyed) do out[i] = k.x end
    return out
end

-- (v0.55) Dungeons: each one's average clear at today's prices, split five ways
local function DungeonRows()
    local q = (T.search or ""):lower()
    local out = {}
    for _, d in ipairs(FT.Drops.Dungeons(dungeonMode)) do
        if q == "" or d.name:lower():find(q, 1, true) then
            local names = {}
            for i = 1, math.min(3, #d.top) do names[#names + 1] = FT.Name(d.top[i].id) or "?" end
            local bits = { string.format(L["level %s"], d.lv), L[d.door] or d.door }
            local how = FT.DUNGEON_FARMS and FT.DUNGEON_FARMS[d.name]
            if d.solo and how then
                -- (v0.63) who solos it (the farm study): yours first when your class is one of them
                local _, cls = UnitClass("player")
                local mine = cls and how.solo:lower():find(cls:lower(), 1, true)
                bits[1] = FT.C(mine and "up" or "accent", L["solo"] .. ": " .. how.solo)
            elseif d.solo and d.soloFrom then
                bits[1] = FT.C("accent", string.format(L["solo from level %d"], d.soloFrom))
            end
            if d.jackpotEach >= 10000 then bits[#bits + 1] = FT.C("accent", "+" .. FT.Money(math.floor(d.jackpotEach), "gold") .. " " .. L["in rare drops"]) end
            if #names > 0 then bits[#bits + 1] = table.concat(names, ", ") end
            out[#out + 1] = {
                id = d.top[1] and d.top[1].id, title = FT.C("text", d.name), dungeonInfo = d, fit = true,
                reason = table.concat(bits, FT.C("dim", "  ·  ")),
                value = FT.C("up", FT.Money(math.floor(d.each), "gold")) .. FT.C("dim", " " .. (d.solo and L["a run"] or L["each"])),
                signal = "FARM", label = d.hardSolo and L["HARD SOLO"] or string.format(L["%d MIN"], d.min), strength = d.high and 1 or 2,
            }
        end
    end
    return out
end
T.DropRows, T.DungeonRows = DropRows, DungeonRows

-- (Update 71) Hot right now: the farms the market lifted since the last prices (FT.Hot), on top of Spots and Drops
local function HotRows()
    if (T.search or "") ~= "" or not FT.Hot then return {} end
    local out = {}
    for _, x in ipairs(FT.Hot.List()) do
        local w = x.who
        local r = x.what[1]
        local bits = { L[x.dungeon or (w.zones and w.zones:match("^[^,]+")) or ""] or "", w.lv and string.format(L["level %s"], w.lv) or nil }
        local kept = {}
        for _, b in ipairs(bits) do if b and b ~= "" then kept[#kept + 1] = b end end
        -- (Update 128) how long it has been up, not a clock time that reads like days ago
        local lasted = time() - (r.since or time())
        local how = lasted < 3600 and L["just now"] or string.format(L["for %dh"], math.floor(lasted / 3600))
        kept[#kept + 1] = FT.C("up", string.format(L["%s %s, up %s"], FT.Name(r.id) or "?", FT.Pct(r.rise), how))
        kept[#kept + 1] = FT.C("dim", string.format(L["usually %s an hour"], FT.Money(math.floor(x.usual), "gold")))
        if r.perDay then kept[#kept + 1] = FT.C("dim", string.format(L["it sells %s a day"], FT.Num(math.floor(r.perDay + 0.5)))) end
        out[#out + 1] = {
            id = r.id, title = FT.C("text", w.name), fit = true, hot = x,
            reason = table.concat(kept, FT.C("dim", "  ·  ")),
            value = FT.C("accent", FT.Money(math.floor(x.now), "gold")) .. FT.C("dim", " " .. L["an hour"]),
            signal = "BUY", label = L["HOT NOW"], strength = 3, sortV = 1e12,
        }
    end
    return out
end
T.HotRows = HotRows
local function WithHot(rows)
    local hot = HotRows()
    if #hot == 0 then return rows end
    local out = {}
    for _, r in ipairs(hot) do out[#out + 1] = r end
    for _, r in ipairs(rows or {}) do out[#out + 1] = r end
    return out
end
FT.On("FT_HOT_READY", function()
    if farmView and farmView:IsShown() and (farmMode == "spots" or farmMode == "drops") and T.RefreshFarm then T.RefreshFarm() end
end)

function T.RefreshSell()
    if not (sellView and sellView:IsShown()) then return end
    local list = SellYours()
    local matches = FT.NameMatcher(T.search)
    if matches then
        local kept = {}
        for _, x in ipairs(list) do if matches(x.id) then kept[#kept + 1] = x end end
        list = kept
    end
    local total = 0
    for _, x in ipairs(list) do total = total + x.sortV end
    sellView.count:SetText(#list > 0 and string.format(L["%d items, worth %s"], #list, FT.Money(math.floor(total), "short")) or "")
    sellView.list:SetItems(list, true)
end

-- (v0.63) Spots: the open-world farms (FT.Spots), with and without professions, by what they pay an hour today
local KIND_LABEL = { Skinning = "SKINNING", Herbalism = "HERBS", Mining = "MINING" }
-- (Update 70) a character picked in "For": the spots that need a profession it hasn't are left out (Dane: ore
-- loops at the top for one who doesn't mine), counted, one click shows them
local spotsAll = false
function T.ShowAllSpots(v) spotsAll = v and true or false end
-- (Update 73.1) Show: every spot, or one kind (Dane: "the good mob grinding farms for my level")
-- (Update 131) under this an hour isn't worth the trip: 5g at 55 and up, 2g from 40, 50s under that (a low character's
-- farms pay less, and they're still its best)
local function FarmMin()
    local lv = (FT.Me and FT.Me.FarmLevel and FT.Me.FarmLevel()) or (UnitLevel and UnitLevel("player")) or 60
    return lv >= 55 and 50000 or lv >= 40 and 20000 or 5000
end
local LOW_LEVELS = 10 -- a picked character: spots more than ten levels under it are left out (one click shows them)
local function SpotKind() return FT.db and FT.db.ui and FT.db.ui.spotKind or "all" end
function T.SetSpotKind(v)
    if v == "drops" then return T.SetFarmMode("drops") end
    FT.db.ui = FT.db.ui or {}
    FT.db.ui.spotKind = v ~= "all" and v or nil
    if farmView and farmView.spotKind then farmView.spotKind:SetValue(v) end
    if T.FarmMode() ~= "spots" then return T.SetFarmMode("spots") end
    T.RefreshFarm()
end
local function SpotRows()
    local q = (T.search or ""):lower()
    local out = {}
    local hidden, hiddenNeeds, low, cheap = 0, {}, 0, 0
    local floor = FarmMin()
    local _, picked = FT.Me.FarmProfs()
    local lv = picked and FT.Me.FarmLevel()
    local kind = SpotKind()
    for _, x in ipairs(FT.Spots.List()) do
        local sp = x.spot
        local hour, missing = FT.Spots.Hour(x)
        local need0 = sp.needs and sp.needs:match("^(%a+)")
        local isKind = kind == "all" or (kind == "mobs" and sp.kind == "mobs" and need0 ~= "Skinning") or need0 == kind
        if not isKind then
            missing = "skip"
        elseif lv and x.hi and x.hi < lv - LOW_LEVELS and not spotsAll then
            low = low + 1
            missing = "skip"
        elseif missing and picked and not spotsAll then
            hidden = hidden + 1
            hiddenNeeds[need0 or "?"] = true
            missing = "skip"
        end
        if missing ~= "skip" then
        local names = {}
        for i = 1, math.min(3, #x.parts) do names[#names + 1] = FT.Name(x.parts[i].id) or "?" end
        local hay = (sp.n .. " " .. sp.zone .. " " .. table.concat(names, " ")):lower()
        -- (Update 131, Jay's audit: "no drop rate... doesn't trust the numbers") the top item says how often it drops
        -- and how many an hour that makes
        local top = x.parts[1]
        if top and names[1] then
            local odds = (sp.kind == "mobs" and top.per and top.per > 0 and top.per < 1) and string.format(L["1 in %s kills"], FT.Num(math.floor(1 / top.per + 0.5))) or nil
            local n = top.n and top.n >= 1 and string.format(L["%s an hour"], FT.Num(math.floor(top.n + 0.5))) or nil
            local say = {}
            if odds then say[#say + 1] = odds end
            if n then say[#say + 1] = n end
            if #say > 0 then names[1] = names[1] .. " (" .. table.concat(say, ", ") .. ")" end
        end
        -- (Update 131: copper an hour isn't a farm) under the floor an hour (FarmMin), left out unless "show all"
        if not missing and hour < floor and not spotsAll then cheap = cheap + 1; missing = "skip" end
        if missing ~= "skip" and (q == "" or hay:find(q, 1, true)) then
            local bits = { L[sp.zone] or sp.zone, string.format(L["level %s"], sp.lv) .. (sp.elite and (" " .. L["elite"]) or "") }
            if #names > 0 then bits[#bits + 1] = table.concat(names, ", ") end
            local need = sp.needs and sp.needs:match("^(%a+)")
            if missing then
                bits[#bits + 1] = FT.C("orange", string.format(L["needs %s"], L[need] or need))
            elseif sp.kind == "mobs" and x.skin >= 5000 and not FT.Me.FarmHas("Skinning") then
                bits[#bits + 1] = FT.C("accent", "+" .. FT.Money(math.floor(x.skin), "gold") .. " " .. L["with Skinning"])
            end
            if sp.src == "data" then bits[#bits + 1] = FT.C("accent", L["Wolf's find"]) end
            -- (v0.68) your own sessions there: shown, and from an hour of them it's what the spot ranks by
            local yours = FT.Spots.Yours(x)
            if yours then
                bits[#bits + 1] = FT.C("up", string.format(L["you: %s an hour"], FT.Money(math.floor(yours.perHour), "gold")))
                if yours.secs >= 3600 and not missing then hour = yours.perHour end
            end
            out[#out + 1] = {
                id = x.parts[1] and x.parts[1].id or (x.skinParts[1] and x.skinParts[1].id), title = FT.C("text", L[sp.n] or sp.n),
                spotInfo = x, fit = not missing, sortV = missing and hour * 0.01 or hour,
                reason = table.concat(bits, FT.C("dim", "  ·  ")),
                value = FT.C(missing and "dim" or "up", FT.Money(math.floor(hour), "gold")) .. FT.C("dim", " " .. L["an hour"]),
                signal = "FARM", label = L[KIND_LABEL[need or ""] or (sp.elite and "ELITE" or "SOLO")], strength = missing and 1 or 2,
            }
        end
        end
    end
    table.sort(out, function(a, b) return a.sortV > b.sortV end)
    local needs = {}
    for n in pairs(hiddenNeeds) do needs[#needs + 1] = L[n] or n end
    table.sort(needs)
    return out, hidden, table.concat(needs, L[" or "]), low, cheap
end
T.SpotRows = SpotRows

-- (v0.63) a spot's tooltip: what an hour there is made of, and where the spot came from
function SpotTip(row, x)
    local s, sp = x.spotInfo, x.spotInfo.spot
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine(L[sp.n] or sp.n, 1, 0.82, 0)
    UI.TipWords(string.format(L["%s  ·  level %s"], L[sp.zone] or sp.zone, sp.lv) .. (sp.needs and ("  ·  " .. sp.needs) or ""))
    GameTooltip:AddLine(L[sp.note] or sp.note, 0.75, 0.78, 0.82, true)
    GameTooltip:AddLine(" ")
    local function Part(p)
        local n = p.n >= 10 and FT.Num(math.floor(p.n + 0.5)) or string.format("%.1f", p.n)
        GameTooltip:AddDoubleLine(FT.ItemText(p.id, 30) .. FT.C("dim", "  x" .. n .. (p.capped and ("  " .. L["more than sells"]) or "")),
            FT.Money(math.floor(p.v), "short"), 1, 1, 1, 0.85, 0.87, 0.9)
    end
    for i = 1, math.min(6, #s.parts) do Part(s.parts[i]) end
    if s.coin >= 100 then GameTooltip:AddDoubleLine(L["Coin"], FT.Money(math.floor(s.coin), "short"), 0.6, 0.64, 0.7, 0.85, 0.87, 0.9) end
    if s.skin >= 100 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine(L["Skinning them, as well"], "+" .. FT.Money(math.floor(s.skin), "gold"), 0.85, 0.87, 0.9, 0.12, 1, 0.12)
        for i = 1, math.min(3, #s.skinParts) do Part(s.skinParts[i]) end
    end
    if s.rare >= 10000 then
        GameTooltip:AddDoubleLine(L["Rare drops, on average (not counted)"], "+" .. FT.Money(math.floor(s.rare), "gold"), 0.95, 0.75, 0.3, 0.95, 0.75, 0.3)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(sp.kind == "nodes" and string.format(L["About %d nodes an hour on a loop of the zone, at today's prices."], sp.kph)
        or string.format(L["About %d kills an hour if you keep moving, at today's prices. Run it with the session tracker on and Wolf measures it."], sp.kph),
        0.6, 0.64, 0.7, true)
    local yours = FT.Spots.Yours(s)
    if yours then
        GameTooltip:AddLine(string.format(L["Your sessions in %s: %s an hour over %s (%d)."], L[sp.zone] or sp.zone,
            FT.Money(math.floor(yours.perHour), "gold"), FT.Duration and FT.Duration(yours.secs) or (math.floor(yours.secs / 60) .. " min"), yours.n),
            0.12, 1, 0.12, true)
        if yours.secs >= 3600 then GameTooltip:AddLine(L["An hour or more of yours: the spot ranks by your own gold an hour."], 0.6, 0.64, 0.7, true) end
    end
    local from = (sp.src == "data" and L["Wolf's find: the loot and spawn data rank it high, and the guides don't name it."])
        or (sp.src == "guide" and L["From the guides: the data can't time it."])
        or L["A guides' spot, and the numbers back it."]
    GameTooltip:AddLine(from, 0.6, 0.64, 0.7, true)
    GameTooltip:AddLine(L["Click: the spot's card - its drops, what it needs, where it is"], 0.6, 0.64, 0.7)
    GameTooltip:Show()
end

function T.RefreshFarm()
    if not (farmView and farmView:IsShown()) then return end
    local f = farmView
    if farmStale and not farmJob then FT.Debounce("farmList", 0.5, FarmLater) end -- (91.1: new prices while away)
    f.mat:SetShown(farmMode == "all")
    f.sort:SetShown(farmMode == "drops")
    f.trash:SetShown(farmMode == "dungeons")
    f.allDrops:SetShown(farmMode == "drops" and dropDungeon ~= nil)
    -- (v0.63) For: where a level matters (Dungeons, Spots)
    local forOn = farmMode == "dungeons" or farmMode == "spots"
    f.forPick:SetShown(forOn); f.forLabel:SetShown(forOn)
    -- (Update 72) the count beside For (they share the first row now)
    f.count:ClearAllPoints()
    if forOn then f.count:SetPoint("RIGHT", f.forLabel, "LEFT", -16, 0) else f.count:SetPoint("RIGHT", f.list.guideSwitch, "LEFT", -12, 0) end
    if forOn then f.FillFor() end
    -- (v0.61) two rows: the sections, then this mode's own choice (Spots has only For, on the right)
    f.row2:SetShown(true)
    f.row2:SetText((farmMode == "all" and L["What you gather"]) or (farmMode == "drops" and L["Show"])
        or (farmMode == "spots" and L["Show"]) or L["How you run it"])
    f.spotKind:SetShown(farmMode == "spots" or farmMode == "drops")
    f.spotKind:SetValue(farmMode == "drops" and "drops" or SpotKind())
    f.sort:ClearAllPoints()
    f.sort:SetPoint("LEFT", f.spotKind, "RIGHT", 10, 0)
    -- (Update 72) the mode's own choice (and For) on the first row - the sections are the row above - the hint
    -- under it
    local top = 0
    f.hint:ClearAllPoints()
    f.hint:SetPoint("TOPLEFT", 0, -32 - top)
    f.hint:SetPoint("RIGHT", 0, 0)
    f.box:ClearAllPoints()
    f.box:SetPoint("TOPLEFT", 0, -50 - top)
    -- (Update 71) the numbers carry no "~": one quiet line under the list says they're estimates
    if not f.note then
        f.note = UI.Text(f, 10, "dim", "LEFT")
        f.note:SetPoint("BOTTOMLEFT", 2, 0)
        f.note:SetPoint("RIGHT", 0, 0)
        f.note:SetText(L["Gold and times are estimates at today's prices; hover a row for how each is made."])
    end
    -- (Update 71.1) Hot right now says where it stands under Spots and Drops, rows or not
    -- (Update 74) the "estimates" footer went (each row's hover says how it's made): the line is Hot's alone
    local hotLine = (farmMode == "spots" or farmMode == "drops") and FT.Hot
    f.note:SetShown(hotLine and true or false)
    f.box:SetPoint("BOTTOMRIGHT", 0, hotLine and 16 or 0)
    if hotLine then
        local n = #FT.Hot.List()
        local watching = FT.Hot.Watching()
        local hot = n > 0 and FT.C("orange", string.format(L["Hot right now: %d on top"], n))
            or (watching > 0 and (FT.C("orange", L["Hot right now"]) .. FT.C("dim", ": " .. string.format(L["%d items rising - a farm shows on top once a rise holds on the next prices"], watching))))
            or (FT.C("orange", L["Hot right now"]) .. FT.C("dim", ": " .. L["nothing's jumped - a farm shows on top when one does"]))
        UI.FitBits(f.note, hot)
    end
    f.count:SetText("")
    if f.more and farmMode ~= "spots" then f.more:Hide() end
    if farmMode == "spots" then
        local rows, hidden, needs, low, cheap = SpotRows()
        f.hint:SetText(L["Open-world farms, by what an hour pays today - with and without professions. Hover one: what it's made of."])
        -- (Update 70) the ones left out for the picked character, and a click to see them anyway
        if not f.more then
            f.more = CreateFrame("Button", nil, f)
            f.more.text = UI.Text(f.more, 11, "accent", "RIGHT")
            f.more.text:SetPoint("RIGHT", 0, 0)
            f.more:SetHeight(16)
            f.more:SetScript("OnClick", function() spotsAll = not spotsAll; T.RefreshFarm() end)
            f.more:SetScript("OnEnter", function(self) self.text:SetAlpha(0.7) end)
            f.more:SetScript("OnLeave", function(self) self.text:SetAlpha(1) end)
        end
        local bits = {}
        if hidden > 0 then bits[#bits + 1] = string.format(L["%d need %s"], hidden, needs) end
        if low > 0 then bits[#bits + 1] = string.format(L["%d for lower levels"], low) end
        if cheap > 0 then bits[#bits + 1] = string.format(L["%d paying under %s an hour"], cheap, FT.Money(FarmMin(), "short")) end
        local moreText = (#bits > 0 and (table.concat(bits, " · ") .. L[": show them"]))
            or (spotsAll and select(2, FT.Me.FarmProfs()) and L["Show only what this character can farm"]) or nil
        f.more:ClearAllPoints()
        f.more:SetPoint("TOPRIGHT", 0, -32 - top)
        f.more.text:SetText(moreText or "")
        f.more:SetWidth(math.max(1, f.more.text:GetStringWidth() + 4))
        f.more:SetShown(moreText ~= nil)
        if moreText then f.hint:SetText(L["Open-world farms, by what an hour pays today. Hover one: what it's made of."]) end
        f.hint:SetPoint("RIGHT", moreText and f.more or f, moreText and "LEFT" or "RIGHT", moreText and -10 or 0, 0)
        f.list:SetEmptyText(L["No spot for that level yet."])
        f.count:SetText(string.format(L["%d spots"], #rows))
        f.list:SetItems(WithHot(rows), true)
        return
    end
    if farmMode == "drops" then
        local rows = DropRows()
        f.hint:SetText(dropDungeon and string.format(L["What drops in %s and sells, best first."], dropDungeon)
            or L["Drops you can farm, and the mob. No world drops: any mob can give those."])
        f.list:SetEmptyText(rows and L["No drop sells for a gold or more yet: the price feed fills this over a few hours."] or L["Working out the drops..."])
        f.count:SetText(rows and #rows > 0 and string.format(L["%d drops"], #rows) or "")
        f.list:SetItems(rows and WithHot(rows) or {}, true)
        return
    end
    if farmMode == "dungeons" then
        local rows = DungeonRows()
        local hint
        if dungeonMode == "solo" then
            hint = L["Solo: all the loot is yours. Each says who solos it (green: your class); hover one for how it's farmed."]
        elseif dungeonMode == "trash" then
            hint = L["The trash only (no bosses): the steady gold of a run, split five ways."]
        else
            hint = L["Each run's steady gold at today's prices, split five ways; rare drops apart. Click one: its card."]
        end
        f.hint:SetText(hint)
        f.list:SetEmptyText(dungeonMode == "solo" and L["No dungeon is far enough under your level to solo yet."] or L["No dungeon found."])
        f.count:SetText(string.format(L["%d dungeons"], #rows))
        f.list:SetItems(rows, true)
        return
    end
    f.hint:SetText(L["Raw materials by what one farmer could sell of them a day, best first. Click one: where to farm it for your level."])
    f.list:SetEmptyText(L["No sales seen yet: the price feed fills this over a few hours."])
    local list = FarmRows()
    local matches = FT.NameMatcher(T.search)
    if matches then
        local kept = {}
        for _, x in ipairs(list) do if matches(x.id) then kept[#kept + 1] = x end end
        list = kept
    end
    f.list:SetItems(list, true)
end
FT.On("FT_DROPS_READY", function() if farmMode == "drops" then T.RefreshFarm() end end)

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------
function T.Build(p)
    local head = CreateFrame("Frame", nil, p)
    head:SetPoint("TOPLEFT", 8, -8)
    head:SetPoint("TOPRIGHT", -8, -8)
    head:SetHeight(40)
    -- v0.50: the section bar in the same spot on every Make gold and You page (top left); the line under it
    T.title = UI.Text(head, 16, "text")
    T.title:SetText(L["Money"])
    T.title:Hide()
    T.rules = UI.Text(head, 11, "dim")
    T.rules:SetPoint("TOPLEFT", 4, -28)
    T.rules:SetPoint("RIGHT", head, "RIGHT", -8, 0)
    T.rules:Hide() -- (Update 74, the UI study) no "Best move right now" line: Today has your next moves

    -- the search, next to the title: every column keeps only what matches ("name" in quotes: that name exactly)
    T.search = ""
    T.searchBox = UI.Input(head, 220, 22, L["Filter this list..."], function(text)
        T.search = text or ""
        FT.Debounce("signalsSearch", 0.25, T.Refresh)
    end)
    T.searchBox:SetPoint("TOPRIGHT", head, "TOPRIGHT", -4, 0)
    T.searchBox:Hide() -- (Update 74) one search: the header's box filters this list (T.HeaderFilter)
    UI.ClearButton(T.searchBox, function()
        T.search = ""
        T.Refresh()
    end)
    -- one way to make gold per view; Signals: the four columns
    T.view = T.view or "make"
    T.viewSeg = UI.GroupBar(head, "make")
    T.viewSeg:SetPoint("TOPLEFT", head, "TOPLEFT", 4, 0)
    T.viewSeg:SetValue(T.view)
    dealsView = BuildDeals(p)
    farmView = BuildFarmView(p)
    T.farmView = farmView
    -- (v0.62) Flip it > Materials
    do
        local f = ListView(p, function(x)
            -- (Update 115) a Best row does its own thing: a craft opens the recipe, a bag sale the Sell page
            local b = x.best
            if x.click then return x.click() end
            if b and b.case and b.case.recipe and FT.Make and FT.Make.Open then return FT.Make.Open(b.case.recipe) end
            if b and b.pointer then return FT.Print and FT.Print(L["Open the auction house: the Wolf tab there has Snipe."]) end
            if x.id then FT.PeekItem(x.id) end
        end, function(row, x)
            if x and x.id then
                UI.TipItem(row, x.id)
                -- (Update 77) the brain's reasons, short
                if x.why and #x.why > 0 then
                    GameTooltip:AddLine(" ")
                    for _, w in ipairs(x.why) do UI.TipWords(w, true) end
                    GameTooltip:Show()
                end
            end
        end)
        f:Hide()
        if f.kind then f.kind:Hide() end
        -- (Update 72) Leveling mats only (what your professions use is in the Craft tab; the long "All" list went),
        -- picked from the section row: nothing of its own on top but its hint, and a way to the routes
        f.toRoutes = UI.Button(f, L["Level it up"], 10, 22, "default", function()
            FT.SelectTab("craft"); if FT.Tabs.craft and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end
        end)
        f.toRoutes:FitText(20)
        f.toRoutes:SetPoint("TOPRIGHT", 0, -2)
        f.toRoutes:SetTip(L["Level it up"], L["The routes these come from: each profession to 300 at today's prices, in the Craft tab."])
        -- (Update 76) back from one route's materials to every route's buys
        f.allRoutes = UI.Button(f, L["Every route"], 10, 22, "default", function() T.levelProf = nil; T.RefreshMats() end)
        f.allRoutes:FitText(20)
        f.allRoutes:SetPoint("RIGHT", f.toRoutes, "LEFT", -8, 0)
        f.allRoutes:Hide()
        f.count:ClearAllPoints()
        f.count:SetPoint("RIGHT", f.toRoutes, "LEFT", -12, 0)
        f.hint:ClearAllPoints()
        f.hint:SetPoint("TOPLEFT", 190, -6)
        f.hint:SetPoint("RIGHT", f.count, "LEFT", -12, 0)
        f.hint:SetText(L["What levelers burn, each with Wolf's call: buys first."])
        -- (Update 84, back in 118) Invest's lanes: what levelers burn now, Hold. (Update 128, Jay: "Hold for later tab
        -- useless": gone)
        -- (Update 132, Jay: "Crafts that pay is a little redundant... could just go to Craft") two lanes: the ready
        -- cooldowns and profit crafts are the Craft tab's
        f.lane = UI.Segmented(f, {
            { "watch", L["Markets to watch"], tip = L["Groups on the move (falling, piling up, settled), your watchlist, and the buys the price study backs right now."] },
            { "level", L["Levelers"], tip = L["What the leveling routes use up now: the materials people buy to level their professions, each with Wolf's call."] } }, function(v)
            T.investLane = v
            T.RefreshMats()
        end, 22)
        f.lane:SetPoint("TOPLEFT", 0, -2)
        if T.investLane == "futures" or T.investLane == "hold" or T.investLane == "crafts" then T.investLane = "watch" end
        f.lane:SetValue(T.investLane or "watch")
        f.hint:ClearAllPoints()
        f.hint:SetPoint("LEFT", f.lane, "RIGHT", 12, 0)
        f.hint:SetPoint("RIGHT", f.count, "LEFT", -12, 0)
        f.box:ClearAllPoints()
        f.box:SetPoint("TOPLEFT", 0, -28)
        f.box:SetPoint("BOTTOMRIGHT", 0, 0)
        T.matsView = f
        -- (Update 91) the guide look, the Guide | List switch top right (Level it up moves left of it)
        UI.ListGuide(f.list, "levelmats", function(sw)
            sw:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -2)
            f.toRoutes:ClearAllPoints()
            f.toRoutes:SetPoint("RIGHT", sw, "LEFT", -8, 0)
        end)
        f:HookScript("OnShow", function() T.RefreshMats() end)
        FT.On("FT_BRAIN_READY", function() if f:IsShown() then T.RefreshMats() end end)
        FT.On("FT_CRAFTS_READY", function() if f:IsShown() then T.RefreshMats() end end)
    end
    craftView = BuildCraftView(p)
    -- (Update 75) Enchanting: its own page (investing / disenchanting), UI\Enchanting.lua
    T.enchView = FT.EnchantView.Build(p)
    -- (Update 80) Crates: Extra/Logic8.lua
    if FT.CratesView then
        T.cratesView = FT.CratesView.Build(p)
        T.cratesView:HookScript("OnShow", function() FT.CratesView.Refresh() end)
    end
    -- the deals are looked for again on new prices only while they are on the screen (Sell yours and the
    -- line under the title use them too)
    FT.Deals.watching = function() return dealsView:IsVisible() or (T.viewSeg and T.viewSeg:IsVisible()) end
end

function T.Refresh()
    FT.Deals.Ensure()
    if DEAL_VIEWS[T.view] or T.view == "sell" or T.view == "farm" or T.view == "craft" then
        -- (Update 75: the hidden "best move" line isn't worked out any more)
        if DEAL_VIEWS[T.view] then
            if T.flipMode == "mats" then T.RefreshMats()
            elseif T.flipMode == "de" then FT.EnchantView.Refresh()
            elseif T.flipMode == "crates" and FT.CratesView then FT.CratesView.Refresh()
            else T.RefreshDeals() end
        end
        if T.view == "sell" then T.RefreshSell() end
        if T.view == "farm" then T.RefreshFarm() end
        if T.view == "craft" then T.RefreshCraft() end
        return
    end
end

T.OnShow = T.Refresh

-- item names and colours arrived: the rows on screen show them (and a search may find more now)
function T.OnItems()
    if T.search and T.search ~= "" then
        FT.Debounce("signalsSearch", 0.5, T.Refresh)
        return
    end
    if dealsView and dealsView:IsShown() then
        dealsView.list:Refresh()
        FT.Debounce("dealsHint", 1, T.RefreshDeals)
    end
end

-- the deals were looked for again; the auction house opened or closed (Check order books needs it)
FT.On("FT_DEALS_READY", function() T.RefreshDeals() end)
FT.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0.5, T.RefreshDeals) end)
FT.On("AUCTION_HOUSE_CLOSED", function() C_Timer.After(0.5, T.RefreshDeals) end)
FT.On("FT_AH_CHANGED", function() C_Timer.After(0.1, T.RefreshDeals) end)

-- (Update 74) the header's search, on this page: the list's filter
function T.HeaderFilter(text)
    T.search = text or ""
    FT.Debounce("signalsSearch", 0.25, function() if T.Refresh then T.Refresh() end end)
end
