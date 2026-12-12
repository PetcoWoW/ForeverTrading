-- Wolf: Invest, the money manager (Update 126). Jay: "we want to take our job as the money manager seriously... you
-- have access to their gold amount, you have access to what they're holding... what can we build to give them a better
-- chance in the market based on what's happening in their current financial situation?" and "a list of things that it
-- recommends a person invest in". No forecasts: every number Invest shows is today's price, the item's own last 30
-- days, how many sell a day, or what a vendor pays - things a player can check on the item's card.
--   Health: how your money is doing (gold, items that sell fast, slow to sell) in one line.
--   Picks: worth buying for your spare gold - under its usual price, selling every day, not sliding; safest first,
--          each with what to put in (sized to your gold, your mandate, what sells and what's listed).
--   Yours: what you hold, judged - keep it (it's low), a good time to sell (it's high), too much of it (weeks of
--          sales), sliding, or not selling at all (what a vendor pays).
local _, FT = ...
local L = FT.L

local F = {}
FT.Invest = F

F.MAX_PICKS = 20
F.MIN_SPARE = 1000000 -- 100g: under it, your gold stays free for repairs, training and the next level
local UNDER = 0.92        -- a pick is at least 8% under its usual price
local MIN_SOLD = 5        -- and sells at least 5 a day
local SHARE = { low = 0.25, medium = 0.12, higher = 0.06 } -- of your spare gold, at most, by risk
F.RISK_NAMES = { low = "Low", medium = "Medium", higher = "Higher" }

local function PerDay(s) return s and s.sales and s.sales.perDay or 0 end
-- the brain's reason, only when it says who buys it or why it's cheap. "Under its usual, and dips like this come back"
-- or "nothing to do" just restate the Now and Usually columns (the finish check caught 12 rows of the same line).
local REASON = { raidprep = true, raiddip = true, input = true, inputdip = true, undercost = true, stapledip = true,
    staple = true, tier = true, tierdip = true, recipebet = true, growing = true, byproduct = true, webup = true }
local function Plain(id)
    local c = FT.Brain and FT.Brain.Call and FT.Brain.Call(id)
    if c and c.plain and REASON[c.tag] then return c.plain end
end
-- your mandate (Holdings > the Book: Steady, Balanced, Aggressive) scales every size: Balanced is as written
local function Mandate() return (FT.Fund and FT.Fund.BuyShare and FT.Fund.BuyShare() or 0.5) / 0.5 end

---------------------------------------------------------------------------
-- One item as a pick, or nil (and why not, for the tests)
---------------------------------------------------------------------------
-- risk: low = sells all day and a vendor buys it back for a good part of the price; medium = sells every day; higher
function F.Risk(price, perDay, vendor)
    if perDay >= 40 and vendor and vendor >= price * 0.35 then return "low" end
    if perDay >= 10 then return "medium" end
    return "higher"
end

-- what to put in (copper), by risk: a share of your spare gold, no more than four days of what sells, no more than half
-- of what's listed (more and your own buying moves the price). nil: not even one.
function F.PutIn(price, risk, perDay, listed, spare)
    spare = spare or FT.Spendable()
    local gold = spare * (SHARE[risk] or 0.06) * Mandate()
    gold = math.min(gold, perDay * 4 * price)
    if listed and listed > 0 then gold = math.min(gold, math.floor(listed / 2) * price) end
    local qty = math.floor(gold / math.max(price, 1))
    if qty < 1 then return nil end
    return qty * price, qty
end

function F.Judge(id, spare)
    local s = FT.An and FT.An.Stats(id)
    if not (s and s.price and s.avg) then return nil, "no price" end
    local now, usual, perDay = s.price, s.avg, PerDay(s)
    if now > usual * UNDER then return nil, "not under its usual" end
    if perDay < MIN_SOLD then return nil, "sells too few" end
    -- sliding for weeks or falling now: not a pick (a cheap price that keeps getting cheaper)
    if s.sinking or s.falling then return nil, "sliding" end
    if s.flood then return nil, "flooded" end
    local vendor = FT.VendorSell and FT.VendorSell(id) or nil
    local risk = F.Risk(now, perDay, vendor)
    local put, qty = F.PutIn(now, risk, perDay, s.listed, spare)
    if not put then return nil, "can't afford one" end
    local plain = Plain(id)
    local why
    local off = math.floor((1 - now / usual) * 100 + 0.5)
    if plain then why = plain:gsub("^%l", string.upper)
    elseif risk == "low" then why = string.format(L["%d%% off, with a vendor floor under it"], off)
    elseif perDay >= 40 then why = string.format(L["%d%% off, and it sells all day"], off)
    else why = string.format(L["%d%% off, and it sells every day"], off) end
    -- what kind of buyer: raid (the brain says so), leveling, crafting (it goes into recipes)
    -- (from the brain's tags, not its words: a raid potion on a plain dip still belongs under Raid)
    local c = FT.Brain and FT.Brain.Call and FT.Brain.Call(id)
    local tags = c and c.imp and c.imp.tags or {}
    local has = {}
    for _, t in ipairs(tags) do has[t] = true end
    local usedIn = FT.Craft and FT.Craft.UsedIn and FT.Craft.UsedIn(id)
    local kinds = { raid = has.raid or has.input or has.split or has.tier or false, leveling = has.staple or has.skill or false,
        crafting = type(usedIn) == "table" and next(usedIn) ~= nil }
    return { id = id, now = now, usual = usual, perDay = perDay, vendor = vendor, risk = risk, put = put, qty = qty,
        room = usual / now - 1, why = why, kinds = kinds, listed = s.listed }
end

---------------------------------------------------------------------------
-- Picks: worked out in the background (a few items a frame), kept until prices change. nil while working.
---------------------------------------------------------------------------
local picks, job, pending
local function Universe()
    local ids, seen = {}, {}
    local function Add(id) if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
    -- the brain's own list first (what raiders, levelers and crafters buy), then the market's down-this-week items
    for _, id in ipairs(FT.Brain and FT.Brain.Candidates and FT.Brain.Candidates() or {}) do Add(id) end
    local M = FT.Market
    for _, r in ipairs(M and M.Rows and M.Rows() or {}) do
        if (r.ch7 or 0) < -0.05 and (r.days or 0) >= 7 and (r.price or 0) >= 100 and (r.qty or 0) >= 5
            and not (M.Junk and M.Junk(r)) then
            Add(r.id)
        end
    end
    return ids
end

function F.Build(done)
    if job then pending = pending or done; return end
    local ids = Universe()
    local spare = FT.Spendable()
    local out = {}
    -- what you already hold four days of sales of isn't a pick (Yours speaks for it)
    local held = FT.Port and FT.Port.Holdings and FT.Port.Holdings() or {}
    job = FT.Job("invest picks", #ids, function(i)
        local id = ids[i]
        local h = held[id]
        local x = F.Judge(id, spare)
        if x and not (h and h.total and h.total >= x.perDay * 4) then out[#out + 1] = x end
    end, function()
        local rank = { low = 1, medium = 2, higher = 3 }
        table.sort(out, function(a, b)
            if rank[a.risk] ~= rank[b.risk] then return rank[a.risk] < rank[b.risk] end
            return a.room > b.room
        end)
        -- keep them all (a filter looks past the top 20: a raid potion at #31 is still the best raid pick); the
        -- list shows the first F.MAX_PICKS of whatever it's filtered to
        picks, job = out, nil
        FT.Fire("FT_INVEST_READY")
        if done then pcall(done) end
        if pending then local p = pending; pending = nil; pcall(p) end
    end, 3)
end

-- the picks (nil while working them out: FT_INVEST_READY says when); filter: "raid", "leveling", "crafting", "low"
function F.Picks(filter)
    if not picks then F.Build() return nil end
    local out = {}
    for _, x in ipairs(picks) do
        if #out >= F.MAX_PICKS then break end
        if not filter or filter == "all" or (filter == "low" and x.risk == "low") or x.kinds[filter] then out[#out + 1] = x end
    end
    return out
end
-- (the finish check and Gathering ask) the picks as they stand, and one item's
function F.Ideas() return picks or {} end
function F.Count() return picks and #picks or 0 end
function F.PickOf(id)
    for _, x in ipairs(picks or {}) do if x.id == id then return x end end
    return nil
end
FT.On("FT_PRICES_CHANGED", function() picks = nil end)

-- (Events) one item sized the same way, whatever its price against its usual: { id, price, qty, cost, worst }
function F.Idea(id)
    local s = FT.An and FT.An.Stats(id)
    if not (s and s.price) then return nil end
    local vendor = FT.VendorSell and FT.VendorSell(id) or 0
    local perDay = PerDay(s)
    local put, qty = F.PutIn(s.price, F.Risk(s.price, perDay, vendor), math.max(perDay, 1), s.listed)
    if not put then return nil end
    return { id = id, price = s.price, qty = qty, cost = put, worst = qty * vendor }
end

---------------------------------------------------------------------------
-- Yours: what you hold, judged. Each { kind = "much" | "sliding" | "sell" | "keep" | "dead", id, title, line, worth }
---------------------------------------------------------------------------
local ORDER = { much = 1, sliding = 2, sell = 3, keep = 4, dead = 5 }
F.MIN_WORTH = 10000 -- 1g: what's worth a word
function F.Yours()
    local rows = FT.Port and FT.Port.Rows and FT.Port.Rows() or {}
    local cut = FT.Cut and FT.Cut() or 0.05
    local out = {}
    local deadIds, deadVendor = {}, 0
    for _, r in ipairs(rows) do
        local s = r.stats or {}
        local now, usual, perDay = r.price, s.avg, PerDay(s)
        local name = FT.ItemText(r.id, 28)
        if r.value >= F.MIN_WORTH and usual then
            if perDay >= 1 and r.qty > perDay * 14 then
                out[#out + 1] = { kind = "much", id = r.id, worth = r.value,
                    title = string.format(L["Too much %s"], name),
                    line = string.format(L["You hold %s: about %d weeks of what sells. Don't buy more; post a few at a time."],
                        FT.Num(r.qty), math.max(2, math.floor(r.qty / perDay / 7 + 0.5))) }
            elseif s.sinking then
                out[#out + 1] = { kind = "sliding", id = r.id, worth = r.value,
                    -- (the finish check: "keeps sliding" over a price above its usual read as a contradiction - the
                    -- facts behind the word: its month, and the weeks' averages)
                    title = string.format(L["%s is down %d%% in 30 days"], name, math.floor(-(s.ch30 or 0) * 100 + 0.5)),
                    line = string.format(L["It averaged %s this week, %s the two weeks before."],
                        FT.Money(math.floor(s.avgWeek or now), "short"), FT.Money(math.floor(s.avgBefore or usual), "short")) }
            elseif now >= usual * 1.15 and perDay >= 3 then
                                out[#out + 1] = { kind = "sell", id = r.id, worth = r.value,
                    title = string.format(L["%s is over its usual"], name),
                    line = string.format(L["%s now, usually %s. You have %s; %s sell a day."], FT.Money(now, "short"),
                        FT.Money(math.floor(usual), "short"), FT.Num(r.qty), FT.Num(math.floor(perDay + 0.5))) }
            elseif now <= usual * 0.85 and perDay >= 3 then
                local left = math.floor(r.qty * (usual - now) * (1 - cut))
                out[#out + 1] = { kind = "keep", id = r.id, worth = r.value,
                    title = string.format(L["%s is under its usual"], name),
                    line = string.format(L["%s now, usually %s, and %s sell a day. Selling yours now gets %s less than at its usual."],
                        FT.Money(now, "short"), FT.Money(math.floor(usual), "short"), FT.Num(math.floor(perDay + 0.5)), FT.Money(left, "short")) }
            end
        end
        -- nothing sold in a week: what a vendor pays for all of them
        if s.sales and (s.sales.hours or 0) >= 168 and perDay < 0.15 then
            local v = FT.VendorSell and FT.VendorSell(r.id)
            if v and v > 0 then deadIds[#deadIds + 1] = r.id; deadVendor = deadVendor + v * r.qty end
        end
    end
    if #deadIds >= 1 and deadVendor >= 1000 then
        out[#out + 1] = { kind = "dead", ids = deadIds, id = deadIds[1], worth = deadVendor,
            title = #deadIds == 1 and string.format(L["%s hasn't sold in a week"], FT.ItemText(deadIds[1], 28))
                or string.format(L["%d of your items haven't sold in a week"], #deadIds),
            line = string.format(L["Nobody's buying them at the auction house. A vendor pays %s today."], FT.Money(deadVendor, "short")) }
    end
    table.sort(out, function(a, b)
        if ORDER[a.kind] ~= ORDER[b.kind] then return ORDER[a.kind] < ORDER[b.kind] end
        return a.worth > b.worth
    end)
    return out
end

---------------------------------------------------------------------------
-- Health: { word, color, line, gold, fast, slow (copper), watch (things to watch), spare }
---------------------------------------------------------------------------
function F.Health(yours)
    yours = yours or F.Yours()
    local gold = FT.Port and FT.Port.Gold and FT.Port.Gold() or (GetMoney and GetMoney() or 0)
    local fast, slow = 0, 0
    for _, r in ipairs(FT.Port and FT.Port.Rows and FT.Port.Rows() or {}) do
        local perDay = PerDay(r.stats)
        if perDay > 0 and r.qty <= perDay * 7 then fast = fast + r.value else slow = slow + r.value end
    end
    local watch = 0
    for _, y in ipairs(yours) do if y.kind == "much" or y.kind == "sliding" or y.kind == "dead" then watch = watch + 1 end end
    local total = gold + fast + slow
    local spare = FT.Spendable()
    local h = { gold = gold, fast = fast, slow = slow, watch = watch, spare = spare }
    if total > 0 and gold < total * 0.25 and fast + slow > 0 then
        h.word, h.color = L["Mostly in your bags"], "orange"
        h.line = string.format(L["%s in gold and %s in items. Selling some gives you gold to invest."], FT.Money(gold, "gold"), FT.Money(fast + slow, "gold"))
    elseif slow > total * 0.4 then
        h.word, h.color = L["Slow to sell"], "orange"
        h.line = string.format(L["%s of your items would take over a week to sell. Don't add to them."], FT.Money(slow, "gold"))
    else
        h.word, h.color = L["Healthy"], "up"
        local watchLine = watch == 0 and L["nothing to watch"] or watch == 1 and L["one thing to watch"]
            or string.format(L["%d things to watch"], watch)
        h.line = string.format(L["%s free above your floor, %s."], FT.Money(spare, "gold"), watchLine)
    end
    return h
end
