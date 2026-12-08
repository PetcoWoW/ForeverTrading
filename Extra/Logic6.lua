-- Wolf: a spare file (Update 76.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 80) Compare: an item beside the ones a buyer would weigh it against. The same thing in another strength
-- (Minor / Lesser / Greater / Superior / Major Healing Potion), Wolf's stronger-or-weaker pairs (Fire Protection and
-- Greater Fire Protection), and for a raid flask the other flasks. Each with its price against its usual, how many
-- sell a day and Wolf's call: which one is the better buy right now. Shown on the item page, at most four.
local L = FT.L
local CP = {}
FT.Compare = CP

local STRENGTH = { minor = true, lesser = true, greater = true, superior = true, major = true, mighty = true, lesser_ = true }
-- the item's family name: its words without a strength in front ("Healing Potion"); nil when nothing's taken off
local function Core(name)
    if type(name) ~= "string" then return nil end
    local first, rest = name:match("^(%S+)%s+(.+)$")
    if first and STRENGTH[first:lower()] then return rest end
    return nil, name
end

local cache, cacheDay = {}, nil
local function Family(id)
    local name = FT.Name(id)
    if not name then return {} end
    local core, plain = Core(name)
    core = core or plain
    local out = {}
    for n, other in pairs(FT.NameIndex()) do
        if other ~= id then
            local c, p = Core(n)
            if (c or p) == core and (c or p ~= name) then out[#out + 1] = other end
        end
    end
    return out
end

local function Flasks(id)
    local out = {}
    local name = FT.Name(id) or ""
    if not name:find("Flask", 1, true) then return out end
    for _, c in ipairs(FT.FUTURES and FT.FUTURES.consumables or {}) do
        local n = FT.Name(c.id) or ""
        if c.id ~= id and n:find("Flask", 1, true) then out[#out + 1] = c.id end
    end
    return out
end

-- the items to compare it with (ids, the busiest first), at most four
function CP.Similar(id)
    if not id then return {} end
    local day = FT.Day()
    if cacheDay ~= day then wipe(cache); cacheDay = day end
    if cache[id] then return cache[id] end
    local seen, list = { [id] = true }, {}
    local function Add(x) if x and not seen[x] then seen[x] = true; list[#list + 1] = x end end
    local sub = FT.BRAIN_KB and FT.BRAIN_KB.substitutes and FT.BRAIN_KB.substitutes[id]
    if sub then Add(sub.other) end
    for k, s in pairs(FT.BRAIN_KB and FT.BRAIN_KB.substitutes or {}) do if s.other == id then Add(k) end end
    for _, x in ipairs(Family(id)) do Add(x) end
    for _, x in ipairs(Flasks(id)) do Add(x) end
    -- the ones with a price, the busiest first
    local priced = {}
    for _, x in ipairs(list) do
        local st = FT.An.Stats(x)
        if st and st.price then
            local r = st.sales and st.sales.perDay or 0
            priced[#priced + 1] = { id = x, rate = r }
        end
    end
    table.sort(priced, function(a, b) if a.rate ~= b.rate then return a.rate > b.rate end return a.id < b.id end)
    local out = {}
    for i = 1, math.min(4, #priced) do out[i] = priced[i].id end
    cache[id] = out
    return out
end

-- one line of the comparison: "Greater Healing Potion  12s · 5% under usual · 40 a day · buy"
local CALL = { BUY = "buy", SELL = "sell", HOLD = "hold", WAIT = "wait", SKIP = "skip" }
local CALL_COLOR = { BUY = "up", SELL = "down", HOLD = "accent", WAIT = "muted", SKIP = "dim" }
function CP.Line(x)
    local st = FT.An.Stats(x)
    if not (st and st.price) then return nil end
    local bits = { FT.ItemText(x, 24) .. ": " .. FT.Money(st.price, "short") }
    local usual = st.fair or st.avg
    if usual and usual > 0 then
        local d = st.price / usual - 1
        if math.abs(d) >= 0.03 then
            bits[#bits + 1] = FT.C(d < 0 and "up" or "down", string.format(d < 0 and L["%d%% under usual"] or L["%d%% over usual"], math.floor(math.abs(d) * 100 + 0.5)))
        end
    end
    if st.sales and st.sales.perDay and st.sales.perDay > 0 then bits[#bits + 1] = FT.C("dim", FT.Sales.PerDayText(st.sales)) end
    local b = FT.Brain and FT.S.brain ~= false and FT.Brain.Call(x, st)
    if b and CALL[b.verdict] then bits[#bits + 1] = FT.C(CALL_COLOR[b.verdict], L[CALL[b.verdict]]) end
    return table.concat(bits, FT.C("dim", "  ·  "))
end

-- (Update 80) the item's web, the brain's way of seeing it: what it goes into (and how much of each sells), what it's
-- made from, and what's like it. { { id, rel = "into" | "from" | "like", note }, ... } - at most nine, the
-- busiest of each kind, for the item page's Web view.
function CP.Web(id)
    local into, from, like = {}, {}, {}
    local seen = { [id] = true }
    local B = FT.Brain
    if B and B.Web and not FT.LITE then
        for _, w in ipairs(B.Web(id)) do
            if w.id and not seen[w.id] then
                seen[w.id] = true
                local tierPiece = FT.Futures and FT.Futures.IsTier and FT.Futures.IsTier(w.id)
                local note = tierPiece and L["raid craft: made from the day the raids open"]
                    or w.dir == "future" and L["new: nobody makes it yet"]
                    or (w.perDay and w.perDay > 0 and (string.format(L["%s a day"], FT.Num(math.floor(w.perDay + 0.5)))
                        .. (w.dir == "up" and ("  " .. FT.C("up", L["rising"])) or w.dir == "down" and ("  " .. FT.C("down", L["falling"])) or ""))) or nil
                into[#into + 1] = { id = w.id, rel = "into", note = note }
            end
        end
    end
    if #into == 0 then
        for _, r in ipairs((FT.Craft.UsedIn(id)) or {}) do
            if r.output and not seen[r.output] then
                seen[r.output] = true
                into[#into + 1] = { id = r.output, rel = "into" }
            end
        end
    end
    local r = FT.UI.RecipeOf and FT.UI.RecipeOf(id)
    for _, rg in ipairs(r and r.reagents or {}) do
        if rg.itemID and not seen[rg.itemID] then
            seen[rg.itemID] = true
            from[#from + 1] = { id = rg.itemID, rel = "from", note = string.format(L["%d a craft"], rg.qty or 1) }
        end
    end
    for _, x in ipairs(CP.Similar(id)) do
        if not seen[x] then
            seen[x] = true
            like[#like + 1] = { id = x, rel = "like" }
        end
    end
    -- (Update 80, Jay's idea) the Waylaid Crates it fills (with its Favor, and whether it's that crate's cheapest
    -- fill), or, on a crate's own page, what fills it
    local crates = {}
    local CR = FT.Crates
    if CR then
        local isCrate
        for _, c in ipairs(CR.DATA) do if c[1] == id then isCrate = c end end
        if isCrate then
            for _, b in ipairs(isCrate[5]) do
                if not seen[b[1]] then
                    seen[b[1]] = true
                    from[#from + 1] = { id = b[1], rel = "from", note = string.format(L["%d fill it"], b[2]) }
                end
            end
        else
            for _, e in ipairs(FT.CratesFor and FT.CratesFor(id) or {}) do
                if e.crate and not seen[e.crate] then
                    seen[e.crate] = true
                    local fill = CR.Fill(id)
                    local cheapest = fill and fill.crate == e.crate
                    crates[#crates + 1] = { id = e.crate, rel = "crate", note = string.format(L["%d fill it, %d Favor"], e[4], e[5])
                        .. (cheapest and ("  ·  " .. FT.C("up", L["the cheapest fill"])) or "") }
                end
            end
        end
    end
    -- nine at most: some of each kind there is
    local out = {}
    local caps = { into = 4, from = 3, like = 3 }
    local total = #into + #from + #like
    if total > 9 then
        local spare = 9 - math.min(#into, 4) - math.min(#from, 3) - math.min(#like, 3)
        for _, k in ipairs({ "into", "like", "from" }) do
            local n = ({ into = #into, from = #from, like = #like })[k]
            while spare > 0 and caps[k] < n do caps[k] = caps[k] + 1; spare = spare - 1 end
        end
    else
        caps = { into = 9, from = 9, like = 9 }
    end
    for k, list in pairs({ into = into, from = from, like = like }) do
        for i = 1, math.min(caps[k], #list) do out[#out + 1] = list[i] end
    end
    for i = 1, math.min(2, #crates) do out[#out + 1] = crates[i] end
    return out
end
