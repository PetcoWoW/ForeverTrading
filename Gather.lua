-- Wolf: Gathering (Update 124, Jay: "the gathering update... replaces the one section where everyone is farming").
-- A run is planned, followed and counted: Wolf Data's routes (WolfData/Spots.lua FT.ROUTES, built by
-- tools/gather/build.py from ForeverDB's node positions) priced at today's prices for the character's own skill, a
-- run that is just a session with a route on it (Portfolio.lua: FT.Session - the same tracker, the same "Your runs"),
-- and the calls on what it brought (sell, hold, craft or smelt).
local _, FT = ...
local L = FT.L

local G = {}
FT.Gather = G

G.YIELD = { herb = 1.6, ore = 2.0 }      -- items a node gives (Classic's: herbs 1-3, ore 1-3 and often more)
G.SKILL = { herb = "Herbalism", ore = "Mining" }
G.NEAR = 80                               -- yards: a stop counts as reached
local BLACK_LOTUS = 13468

---------------------------------------------------------------------------
-- The routes, read once from Wolf Data's strings
---------------------------------------------------------------------------
local routes, byKey
local function Decode()
    routes, byKey = {}, {}
    for _, x in ipairs(FT.ROUTES or {}) do
        local r = { key = x.zn .. "|" .. x.k, zone = x.zn, map = x.z, kind = x.k, len = x.len, rate = x.rate, pts = x.pts,
            types = {}, w = x.w }
        for item, n, skill in tostring(x.t or ""):gmatch("(%d+):(%d+):(%d+)") do
            r.types[#r.types + 1] = { item = tonumber(item), n = tonumber(n), skill = tonumber(skill) }
        end
        routes[#routes + 1] = r
        byKey[r.key] = r
    end
end
function G.Routes() if not routes then Decode() end return routes end
function G.Route(key) if not byKey then Decode() end return key and byKey[key] or nil end

-- its stops, { {x, y} } on the zone's map (0-1), read when first asked
function G.Stops(r)
    if r.stops then return r.stops end
    local s = {}
    for x, y in tostring(r.w or ""):gmatch("(%d+),(%d+)") do s[#s + 1] = { tonumber(x) / 1000, tonumber(y) / 1000 } end
    r.stops = s
    return s
end

---------------------------------------------------------------------------
-- What a route pays this character, today
---------------------------------------------------------------------------
local function Me() return FT.charKey and FT.db and FT.db.chars and FT.db.chars[FT.charKey] end
function G.Skill(kind)
    local c = Me()
    local profs = c and type(c.profs) == "table" and c.profs or {}
    return tonumber(profs[G.SKILL[kind] or ""]) or 0
end
function G.Level() return (UnitLevel and UnitLevel("player")) or 60 end

local function Price(id)
    local p = FT.Price and FT.Price(id)
    if (not p or p <= 0) and FT.Worth then p = FT.Worth(id) end
    return p and p > 0 and p or nil
end

-- { perHour (copper), nodes (an hour, the ones you can pick), share, need (the skill for what's out of reach), items
-- = { {id, perHour (items), value} } most valuable first, priced } - cached a minute
local evalCache, evalAt = {}, 0
function G.Eval(r, skill)
    skill = skill or G.Skill(r.kind)
    if GetTime() - evalAt > 60 then wipe(evalCache); evalAt = GetTime() end
    local ck = r.key .. ":" .. skill
    if evalCache[ck] then return evalCache[ck] end
    local yield = G.YIELD[r.kind] or 1.6
    local per, can, items, need, needValue = 0, 0, {}, nil, 0
    for _, t in ipairs(r.types) do
        local share = t.n / math.max(1, r.pts)
        local p = Price(t.item)
        local each = t.item == BLACK_LOTUS and 1 or yield
        if t.skill <= skill then
            can = can + share
            local n = r.rate * share * each
            local v = p and n * p or 0
            per = per + v
            items[#items + 1] = { id = t.item, perHour = n, value = v, priced = p ~= nil }
        elseif p and share * p > needValue then
            needValue, need = share * p, t.skill
        end
    end
    table.sort(items, function(a, b) return a.value > b.value end)
    local e = { perHour = per, nodes = r.rate * can, share = can, need = need, items = items }
    evalCache[ck] = e
    return e
end

-- (Update 126, Jay: "farming and crafting kind of go hand in hand") a route's best use: what an hour brings with
-- each item sold raw or made into what your recipes pay more for (Gathering's own after-run advice, CallFor).
-- { perHour, raw (an hour sold raw), into (the item it's best made into, or nil), call ("SMELT" / "CRAFT") }
local bestCache, bestAt = {}, 0
function G.BestUse(r, e)
    e = e or G.Eval(r)
    if GetTime() - bestAt > 60 then wipe(bestCache); bestAt = GetTime() end
    local ck = r.key .. ":" .. math.floor(e.perHour)
    if bestCache[ck] then return bestCache[ck] end
    local per, into, call, most = 0, nil, nil, 0
    for _, it in ipairs(e.items) do
        local c = G.CallFor(it.id)
        local extra = (c.call == "SMELT" or c.call == "CRAFT") and (c.gain or 0) * it.perHour or 0
        per = per + it.value + extra
        if extra > most then most, into, call = extra, c.into, c.call end
    end
    local b = { perHour = per, raw = e.perHour, into = into, call = call }
    bestCache[ck] = b
    return b
end

-- the highest skill any of its nodes needs (what picking it all takes)
function G.TopSkill(r)
    local top = 0
    for _, t in ipairs(r.types) do top = math.max(top, t.skill or 0) end
    return top
end

-- your runs on it (sessions with this route): { n, usual (an hour), best, last }
function G.Runs(key)
    local n, sum, best, last = 0, 0, 0, nil
    for _, s in ipairs(FT.Session and FT.Session.List() or {}) do
        if s.route == key and (s.secs or 0) >= 300 then
            local ph = (s.worth or 0) / s.secs * 3600
            n, sum = n + 1, sum + ph
            if ph > best then best = ph end
            if not last or (s.start or 0) > (last.start or 0) then last = s end
        end
    end
    if n == 0 then return nil end
    return { n = n, usual = sum / n, best = best, last = last }
end

-- (Update 124) the route whose last two weeks of runs brought this item (Mass craft says where a material came
-- from): its name, or nil
function G.FromRun(id)
    local best, at
    local cut = time() - 14 * 86400
    for _, s in ipairs(FT.Session and FT.Session.List() or {}) do
        if s.route and (s.start or 0) >= cut and s.items and (s.items[id] or 0) > 0 and (not at or s.start > at) then
            best, at = s.routeName or s.route, s.start
        end
    end
    return best
end

-- the list for a kind ("herb", "ore" or "both"): what pays this character most first, out of reach last
function G.List(kind)
    local out = {}
    for _, r in ipairs(G.Routes()) do
        if kind == "both" or r.kind == kind then
            local e = G.Eval(r)
            local runs = G.Runs(r.key)
            -- (Update 125, the finish check) out of reach: sorted by what it brings once you can pick it
            local ok = e.share >= 0.4
            local worth = e.perHour
            if not ok then worth = G.Eval(r, G.TopSkill(r)).perHour end
            out[#out + 1] = { r = r, e = e, runs = runs, ok = ok,
                sortBy = runs and runs.n >= 2 and runs.usual or worth }
        end
    end
    table.sort(out, function(a, b)
        if a.ok ~= b.ok then return a.ok end
        if a.sortBy ~= b.sortBy then return a.sortBy > b.sortBy end
        return a.r.key < b.r.key
    end)
    return out
end

-- the kinds this character can gather ("herb", "ore", both, or none: both, to look around)
function G.MyKind()
    local h, m = G.Skill("herb") > 0, G.Skill("ore") > 0
    if h and not m then return "herb" end
    if m and not h then return "ore" end
    -- (Update 125, Jay: no "Both") both or neither: the one you're higher in, herbs on a tie
    return G.Skill("ore") > G.Skill("herb") and "ore" or "herb"
end

---------------------------------------------------------------------------
-- What to do with what a run brought: SELL, HOLD, CRAFT (or SMELT), from the brain's call and your own recipes
---------------------------------------------------------------------------
-- { call = "SELL"/"HOLD"/"CRAFT"/"SMELT", why, into (item a craft makes) }
function G.CallFor(id)
    local raw = Price(id) or 0
    -- a recipe of yours that pays clearly more than selling it raw
    local bestGain, bestInto, smelt = 0, nil, false
    for _, r in ipairs(FT.Craft and FT.Craft.UsedIn and FT.Craft.UsedIn(id) or {}) do
        if next(r.knownBy or {}) then
            local out = Price(r.output)
            local qty = FT.Craft.QtyIn(r, id)
            if out and qty > 0 then
                -- the other materials at their prices: what one of ours brings made into it
                local others = 0
                for _, rg in ipairs(r.reagents) do
                    if rg.itemID ~= id then others = others + (Price(rg.itemID) or 0) * (rg.qty or 1) end
                end
                local per = (out * (r.outputQty or 1) * (1 - (FT.Cut and FT.Cut() or 0.05)) - others) / qty
                local gain = per - raw
                if gain > bestGain and gain > raw * 0.15 and gain >= 50 then
                    bestGain, bestInto, smelt = gain, r.output, r.prof == "Mining"
                end
            end
        end
    end
    if bestInto then
        return { call = smelt and "SMELT" or "CRAFT", into = bestInto, gain = bestGain,
            why = string.format(smelt and L["Smelt it into %s: %s more each than raw"] or L["Make it into %s: %s more each than raw"],
                FT.ItemText(bestInto, 26), FT.Money(math.floor(bestGain), "short")) }
    end
    -- (Update 125, Jay: "it says to buy under a certain price, but then it tells you to go farm") the reason is
    -- written for someone who has it to sell, never the brain's buying line
    local c = FT.Brain and FT.Brain.Call and FT.Brain.Call(id)
    local st = FT.An and FT.An.Stats(id)
    local now, usual = st and st.price, st and st.avg
    if now and usual and now < usual * 0.85 then
        return { call = "HOLD", why = string.format(L["%s now, usually %s: sell when it's back"], FT.Money(now, "short"), FT.Money(math.floor(usual), "short")) }
    end
    -- (Update 125, the finish check: one item, one opinion) what Invest says is worth buying is worth keeping
    local pick = FT.Invest and FT.Invest.PickOf and FT.Invest.PickOf(id)
    if (c and c.verdict == "BUY") or pick then
        return { call = "HOLD", why = string.format(L["worth keeping: %s"], (c and c.verdict == "BUY" and c.plain) or (pick and pick.why) or L["one of Invest's picks"]) }
    end
    local r = FT.Sales and FT.Sales.Rate and FT.Sales.Rate(id)
    local sells = r and r.perDay and r.perDay >= 1 and string.format(L["%s sell a day at %s"], FT.Num(math.floor(r.perDay + 0.5)), FT.Money(now or raw, "short")) or nil
    return { call = "SELL", why = sells or (now and string.format(L["about %s each"], FT.Money(now, "short"))) or L["no price yet"] }
end

---------------------------------------------------------------------------
-- A run: a session with a route on it
---------------------------------------------------------------------------
function G.Start(key)
    local r = G.Route(key)
    if not r or not FT.Session then return false end
    local S = FT.Session
    local cur = S.Current()
    if cur then S.Stop() end
    S.Start(false, true)
    local s = S.Current()
    if not s then return false end
    s.route, s.routeName, s.kind = r.key, r.zone, r.kind
    s.plan = math.floor(G.Eval(r).perHour)
    s.planNodes = math.floor(G.Eval(r).nodes)
    s.nodes = 0
    G.ResetStop()
    FT.Fire("FT_SESSION_CHANGED")
    FT.Fire("FT_GATHER_ROUTE")
    return true
end

function G.Current()
    local s = FT.Session and FT.Session.Current()
    return s and s.route and G.Route(s.route) or nil, s
end

-- where you are on the zone's map (x, y 0-1), the zone's uiMap, its size in yards
local sizeCache = {}
function G.MapSize(map)
    if sizeCache[map] then return sizeCache[map][1], sizeCache[map][2] end
    local W, H
    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, a = pcall(function()
            local _, p0 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0, 0))
            local _, p1 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(1, 1))
            if p0 and p1 then return { math.abs(p0.y - p1.y), math.abs(p0.x - p1.x) } end
        end)
        if ok and a then W, H = a[1], a[2] end
    end
    if not W then return nil end
    sizeCache[map] = { W, H }
    return W, H
end
function G.Where()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then return nil end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local x, y = pos.x or (pos.GetXY and pos:GetXY()), pos.y
    if not x then return nil end
    return map, x, y
end

-- the next stop: the one after the last reached, along the loop; set from where you are when a run starts
local stopIdx
function G.ResetStop() stopIdx = nil end
local DIRS = { "north", "north-east", "east", "south-east", "south", "south-west", "west", "north-west" }
local SHORT = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }
-- { i, yards, dir, short } to the next stop, or nil (not in the route's zone)
function G.Next()
    local r = G.Current()
    if not r then return nil end
    local map, px, py = G.Where()
    if map ~= r.map then return nil, "elsewhere" end
    local W, H = G.MapSize(map)
    if not W then return nil end
    local st = G.Stops(r)
    if #st == 0 then return nil end
    local function D(i) local s = st[i] return math.sqrt(((s[1] - px) * W) ^ 2 + ((s[2] - py) * H) ^ 2) end
    if not stopIdx then
        local best, bd = 1, math.huge
        for i = 1, #st do local d = D(i) if d < bd then best, bd = i, d end end
        stopIdx = best
    end
    local d = D(stopIdx)
    if d < G.NEAR then
        stopIdx = stopIdx % #st + 1
        d = D(stopIdx)
    end
    local s = st[stopIdx]
    local ang = math.atan2((s[1] - px) * W, (py - s[2]) * H) -- 0: north (the map's up), clockwise
    local k = math.floor(((ang % (2 * math.pi)) / (2 * math.pi)) * 8 + 0.5) % 8 + 1
    return { i = stopIdx, yards = d, dir = L[DIRS[k]], short = L[SHORT[k]], x = s[1], y = s[2] }
end

-- a node picked on the run: herbs and ore you loot count as one node a loot window
FT.On("FT_SESSION_LOOT", function(id)
    local r, s = G.Current()
    if not (r and s and id) then return end
    local k = FT.Farm and FT.Farm.KindOf and FT.Farm.KindOf(id)
    if (r.kind == "herb" and k == "herb") or (r.kind == "ore" and k == "ore") then
        -- (one node a loot window: what it gives comes in one or two lines; kept on the session, so a second copy
        -- of Wolf listening - the tests' reload - doesn't count it twice)
        local now = time()
        if not s.nodeAt or now - s.nodeAt > 1 then s.nodes = (s.nodes or 0) + 1 end
        s.nodeAt = now
    end
end)
