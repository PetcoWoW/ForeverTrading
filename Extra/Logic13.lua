-- Wolf: Intel (Update 82; this file was one of 80.1's spares).
local _, FT = ...

---------------------------------------------------------------------------
-- (Update 82) Intel: what Wolf can't see in prices - rule changes, what's coming, meta shifts, discoveries, and
-- recipes nobody has found yet - in one shape, from several inputs, merged before anything reads it.
--
-- An entry: { id, kind ("rule" "coming" "meta" "discovery" "recipe"; any other kind shows as a plain line),
--   text (Wolf's own words), items { what it's about }, make { crafted items, for a recipe entry }, mats { its key
--   materials }, lean ("up" "down" "hold"), strength (1-3), src (a source key), url, seen (a day), on (the day it
--   happens, for the calendar), untilDay (a day),
--   scope ("all", "region:EU", "realm:<name>", "faction:Horde"), status ("open" "found" "wrong") }
-- Unknown fields are ignored and an unknown kind falls back to a plain line, so the format can grow without
-- breaking older Wolfs (the file says its version: v).
--
-- The inputs, each writing the same shape:
--   base       Data\Extra7.lua: shipped with the addon (switches, sources, the blocklist, the first entries)
--   feed       FT.FEED.intel: the hourly feed carries the current file (the daily run's), the switches with it
--   data       recipes Wolf's own data says nobody can learn yet (no source with a real chance, never on the AH,
--              no vendor seen, no character of yours knows it)
--   sightings  a recipe item or its crafted item turning up on the AH (your scans, the feed): found
--   learned    a character of yours learning it: found
--   pack       (built, off) sightings shared by your Wolf Pack
--   companion  (slot) a faster lane than the hourly feed, and players' reports - only with a server, which Wolf
--              doesn't have
-- Switches (base, then the feed's): a feature, a kind or a single entry can be turned off without an update.
---------------------------------------------------------------------------
local L = FT.L
local I = {}
FT.Intel = I

local LAUNCH = time and time({ year = 2026, month = 11, day = 4, hour = 23 }) or 0
local FADE_FROM, FADE_TO = 60, 150    -- days after launch a "nobody has found it" bet starts and ends fading
local FADE_FLOOR = 0.3

local function Base() return FT.INTEL_BASE or {} end
local function Feed()
    local f = FT.FEED and FT.FEED.intel
    if type(f) == "table" and (tonumber(f.v) or 0) >= 1 then return f end
    return nil
end
I.Feed = Feed

local function Db()
    if not FT.db then return nil end
    FT.db.intel = FT.db.intel or {}
    local d = FT.db.intel
    d.found = d.found or {}       -- [recipe key] = { d = day, how = "ah"/"feed"/"learned"/"pack"/"intel" }
    d.since = d.since or {}       -- [recipe key] = the day Wolf first saw it unfound
    d.grades = d.grades or {}     -- [source] = { r = right, n = graded }
    d.pending = d.pending or {}   -- [entry id .. ":" .. item] = { d = day, p = price, l = lean, s = source }
    d.told = d.told or {}         -- [recipe key] = true once Today told you it was found
    return d
end
I.Db = Db

---------------------------------------------------------------------------
-- Switches
---------------------------------------------------------------------------
-- a feature's switch: the feed's word, else the addon's own; Wolf Beta gets no Intel
function I.On(name)
    local f = Feed()
    local fs = f and f.switches
    if type(fs) == "table" and fs[name] ~= nil then return fs[name] == true end
    local bs = Base().switches or {}
    return bs[name] == true
end

local function KindOn(kind)
    local f = Feed()
    local k = f and f.switches and f.switches.kinds
    if type(k) == "table" and k[kind] == false then return false end
    return true
end

local function EntryOff(id)
    local f = Feed()
    local off = f and f.switches and f.switches.off
    return type(off) == "table" and id and off[id] == true
end

---------------------------------------------------------------------------
-- Sources: how far each is trusted, and what's never taken
---------------------------------------------------------------------------
local function SourceTable()
    local out = {}
    for k, v in pairs(Base().sources or {}) do out[k] = v end
    local f = Feed()
    if f and type(f.sources) == "table" then for k, v in pairs(f.sources) do out[k] = v end end
    return out
end

function I.Source(key)
    local s = SourceTable()[key or ""]
    if type(s) ~= "table" then return nil end
    return s
end

-- 0-1: the source's starting trust, moved toward its record once 10+ of its entries are graded
function I.Trust(key)
    local s = I.Source(key)
    local t = s and tonumber(s.trust) or 0.5
    local d = Db()
    local g = d and d.grades[key or ""]
    if g and (g.n or 0) >= 10 then
        local rec = (g.r or 0) / g.n
        local w = math.min(1, (g.n - 5) / 30)
        t = t * (1 - w) + rec * w
    end
    return math.max(0, math.min(1, t))
end

-- a link from a site that sells gold, boosts or carries: never shown, never counted
function I.Blocked(url)
    if type(url) ~= "string" or url == "" then return false end
    local u = url:lower()
    local lists = { Base().block or {} }
    local f = Feed()
    if f and type(f.block) == "table" then lists[#lists + 1] = f.block end
    for _, list in ipairs(lists) do
        for _, bad in ipairs(list) do
            if type(bad) == "string" and bad ~= "" and u:find(bad:lower(), 1, true) then return true end
        end
    end
    return false
end

---------------------------------------------------------------------------
-- The merge: every input's entries, the later input winning on the same id
---------------------------------------------------------------------------
local function InScope(e)
    local sc = e.scope
    if sc == nil or sc == "all" then return true end
    if not I.On("realm") then return false end
    if type(sc) ~= "string" then return false end
    local kind, val = sc:match("^(%a+):(.+)$")
    if kind == "faction" then return UnitFactionGroup and UnitFactionGroup("player") == val end
    if kind == "realm" then return FT.ServerOf and GetRealmName and FT.ServerOf(GetRealmName()) == FT.ServerOf(val) end
    if kind == "region" then
        local ids = { US = 1, KR = 2, EU = 3, TW = 4, CN = 5 }
        return GetCurrentRegion and ids[val] == GetCurrentRegion()
    end
    return false
end

-- a day: Wolf's day number, or "YYYY-MM-DD" (the file is written by hand and by the daily run)
local function DayOf(v)
    if tonumber(v) then return tonumber(v) end
    if type(v) ~= "string" then return nil end
    local y, m, d = v:match("^(%d%d%d%d)%-(%d%d)%-(%d%d)$")
    if not y then return nil end
    return FT.Day(time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }))
end
I.DayOf = DayOf

local merged, mergedAt, byItem
local function Usable(e)
    if type(e) ~= "table" or type(e.id) ~= "string" then return false end
    if EntryOff(e.id) or not KindOn(e.kind or "") then return false end
    if e.status == "wrong" then return false end
    if I.Blocked(e.url) then return false end
    local today = FT.Day()
    local untilDay = DayOf(e.untilDay)
    if untilDay and untilDay < today then return false end
    return InScope(e)
end

local function Index(list)
    byItem = {}
    for _, e in ipairs(list) do
        for _, field in ipairs({ "items", "make", "mats" }) do
            if type(e[field]) == "table" then
                for _, id in ipairs(e[field]) do
                    if tonumber(id) then
                        byItem[id] = byItem[id] or {}
                        table.insert(byItem[id], e)
                    end
                end
            end
        end
    end
end

function I.Entries()
    if not I.On("intel") then return {} end
    if merged and mergedAt and GetTime() - mergedAt < 300 then return merged end
    local seen, out = {}, {}
    local function Take(list, from)
        if type(list) ~= "table" then return end
        for _, e in ipairs(list) do
            if type(e) == "table" and type(e.id) == "string" then
                if seen[e.id] then out[seen[e.id]] = nil end
                local copy = {}
                for k, v in pairs(e) do copy[k] = v end
                copy.from = from
                out[#out + 1] = copy
                seen[e.id] = #out
            end
        end
    end
    Take(Base().entries, "base")
    -- (Update 132) stories other Wolfs passed on (the price file's own, when it has them, come after and win)
    if FT.Net and FT.Net.NewsEntries then Take(FT.Net.NewsEntries(), "net") end
    local f = Feed()
    if f then Take(f.entries, "feed") end
    -- (Update 113) what recipe changes do to their materials (Extra\Logic12.lua): each material's own entry
    if FT.RecipeShift then Take(FT.RecipeShift.Entries(), "recipes") end
    -- (off for now) the Pack's sightings come in as their own entries
    if I.On("pack") and FT.Pack and FT.Pack.IntelEntries then Take(FT.Pack.IntelEntries(), "pack") end
    local list = {}
    for i = 1, #out do
        local e = out[i]
        if e and Usable(e) then list[#list + 1] = e end
    end
    merged, mergedAt = list, GetTime()
    Index(list)
    return list
end

function I.Changed()
    merged, mergedAt, byItem = nil, nil, nil
    FT.Fire("FT_INTEL_CHANGED")
end

-- the entries about an item (as the item itself, a crafted item or a material)
function I.For(id)
    if not id then return {} end
    I.Entries()
    return byItem and byItem[id] or {}
end

local KIND_WORD = { rule = "Rule change", coming = "Coming", meta = "Meta shift", discovery = "Discovery", recipe = "Not found yet" }
function I.KindWord(kind) return L[KIND_WORD[kind] or "Intel"] end

-- one line for an item page or Today: "Coming · <text> · Icy Veins"
function I.LineOf(e)
    if not e then return nil end
    local src = I.Source(e.src)
    local text = type(e.text) == "string" and e.text or ""
    return FT.C("accent", I.KindWord(e.kind)) .. FT.C("dim", "  ·  ") .. text
        .. (src and src.name and FT.C("dim", "  ·  " .. src.name) or "")
end

function I.Line(id)
    local best
    for _, e in ipairs(I.For(id)) do
        if not best or (tonumber(e.strength) or 1) * I.Trust(e.src) > (tonumber(best.strength) or 1) * I.Trust(best.src) then best = e end
    end
    return best and I.LineOf(best) or nil
end

-- which way Intel leans an item: a number, + up / - down, about -1..1 (hold entries count as 0 but are reported)
function I.Lean(id)
    local sum, hold, why = 0, false, nil
    for _, e in ipairs(I.For(id)) do
        local w = math.min(3, tonumber(e.strength) or 1) / 3 * I.Trust(e.src)
        if e.lean == "up" then sum = sum + w elseif e.lean == "down" then sum = sum - w elseif e.lean == "hold" then hold = true end
        why = why or e.text
    end
    return math.max(-1, math.min(1, sum)), hold, why
end

---------------------------------------------------------------------------
-- Recipes nobody has found yet
---------------------------------------------------------------------------
-- a source in the sources file with a real chance (a vendor, a quest, a container, a drop seen at least once)
local function RealSource(itemID)
    local s = FT.SRC and FT.SRC[itemID]
    if type(s) ~= "string" then return false end
    for kind, rest in s:gmatch("(%a)=([^;]*)") do
        if kind ~= "d" then return true end
        for _, ch in rest:gmatch("(%d+):(%d+)") do if tonumber(ch) > 0 then return true end end
    end
    return false
end

-- an item anyone has seen on the auction house (your scans, the feed's history, Auctionator's)
local function Seen(itemID)
    if not itemID then return false, nil end
    local p, _, source = FT.Price(itemID)
    if p then return true, source end
    local d = FT.Feed and FT.Feed.On and FT.Feed.On() and FT.Feed.Daily and FT.Feed.Daily(itemID)
    if d and next(d) then return true, "feed" end
    return false, nil
end

local function RecipeKey(r) return r and (r.output and (r.output .. ":" .. tostring(r.name))) or nil end

-- the Intel entries that speak for a crafted item's recipe: status "found" settles it either way
local function IntelSays(output)
    for _, e in ipairs(I.For(output)) do
        if e.kind == "recipe" and type(e.make) == "table" then
            for _, m in ipairs(e.make) do
                if m == output then return e end
            end
        end
    end
    return nil
end

local unfoundCache, unfoundDay
local function Fade(since)
    local age = FT.Day() - (FT.Day(LAUNCH) or 0)
    if age <= FADE_FROM then return 1 end
    if age >= FADE_TO then return FADE_FLOOR end
    return 1 - (1 - FADE_FLOOR) * (age - FADE_FROM) / (FADE_TO - FADE_FROM)
end

-- Is this recipe still unlearnable? nil when it can be learned (or a trainer teaches it), else
-- { r, items (its recipe items), since (day), fade (1 .. 0.3: how much to trust it still), entry (Intel's) }
function I.Unfound(r)
    if not (r and I.On("bets")) then return nil end
    local key = RecipeKey(r)
    if not key then return nil end
    local today = FT.Day()
    if unfoundDay ~= today or not unfoundCache then unfoundCache, unfoundDay = {}, today end
    local c = unfoundCache[key]
    if c ~= nil then return c or nil end
    c = false
    local d = Db()
    local entry = IntelSays(r.output)
    if entry and entry.status == "found" then
        unfoundCache[key] = false
        return nil
    end
    local ids = type(r.name) == "string" and FT.RECIPE_ITEMS and FT.RECIPE_ITEMS[r.name:lower()]
    local known = r.knownBy and next(r.knownBy) ~= nil
    if (ids and #ids > 0 or entry) and not known and not (d and d.found[key]) then
        local open = true
        if not entry then
            local vendors = FT.db and FT.db.recipeVendors
            for _, id in ipairs(ids) do
                if RealSource(id) or Seen(id) or (vendors and vendors[id]) then open = false break end
            end
            if open and Seen(r.output) then open = false end
        end
        if open then
            local since = d and d.since[key]
            if d and not since then d.since[key] = today; since = today end
            c = { r = r, items = ids or {}, since = since or today, fade = Fade(since), entry = entry }
        end
    end
    unfoundCache[key] = c
    return c or nil
end

-- the unfound recipes an item goes into (each with the share of the recipe it is), the biggest first
function I.Waiting(itemID)
    if not (itemID and I.On("bets") and FT.Craft and FT.Craft.UsedIn) then return {} end
    local out = {}
    for _, r in ipairs(FT.Craft.UsedIn(itemID) or {}) do
        local u = I.Unfound(r)
        if u then
            local need = 0
            for _, rg in ipairs(r.reagents or {}) do if rg.itemID == itemID then need = need + (rg.qty or 1) end end
            out[#out + 1] = { r = r, u = u, need = need }
        end
    end
    table.sort(out, function(a, b) return a.need > b.need end)
    return out
end

-- a recipe found: by a sighting, a character learning it, the Pack, or Intel itself
function I.Found(r, how)
    local key = RecipeKey(r)
    local d = Db()
    if not (key and d) or d.found[key] then return end
    d.found[key] = { d = FT.Day(), how = how or "ah" }
    if unfoundCache then unfoundCache[key] = false end
    FT.Fire("FT_RECIPE_FOUND", r, how)
end

-- what Today shows: recipes found in the last 3 days that it hasn't told you about, with the materials of yours
-- that just got a buyer
function I.NewlyFound()
    local d = Db()
    if not d then return {} end
    local out = {}
    for _, r in ipairs(FT.Craft and FT.Craft.AllRecipes and FT.Craft.AllRecipes() or {}) do
        local key = RecipeKey(r)
        local f = key and d.found[key]
        if f and not d.told[key] and FT.Day() - (f.d or 0) <= 3 then out[#out + 1] = { r = r, how = f.how, key = key } end
    end
    return out
end
function I.Told(key) local d = Db(); if d and key then d.told[key] = true end end

-- sightings and learned recipes: checked after a scan and when Wolf reads your professions
local function Sweep(how)
    if not (I.On("bets") and FT.Craft and FT.Craft.AllRecipes) then return end
    local d = Db()
    if not d then return end
    for _, r in ipairs(FT.Craft.AllRecipes()) do
        local key = RecipeKey(r)
        if key and d.since[key] and not d.found[key] then
            if r.knownBy and next(r.knownBy) then
                if I.On("learned") then I.Found(r, "learned") end
            elseif I.On("sightings") then
                local ids = type(r.name) == "string" and FT.RECIPE_ITEMS and FT.RECIPE_ITEMS[r.name:lower()] or {}
                local hit, src
                for _, id in ipairs(ids) do hit, src = Seen(id); if hit then break end end
                if not hit then hit, src = Seen(r.output) end
                if hit then I.Found(r, (src == "feed" or src == "history") and "feed" or how) end
            end
        end
    end
end
I.Sweep = Sweep
FT.On("FT_SCAN_DONE", function(mode) if mode == "mine" then return end unfoundCache = nil; FT.Debounce("intelSweep", 4, function() Sweep("ah") end) end)
FT.On("FT_RECIPES_CHANGED", function() unfoundCache = nil; FT.Debounce("intelSweep", 4, function() Sweep("learned") end) end)
FT.On("PLAYER_ENTERING_WORLD", function()
    C_Timer.After(45, function()
        -- warm the record of which recipes are open (their "since"), then check them against what's known now
        if I.On("bets") and FT.Craft and FT.Craft.AllRecipes then
            FT.Job("intel", #FT.Craft.AllRecipes(), function(k) I.Unfound(FT.Craft.AllRecipes()[k]) end, function() Sweep("ah"); I.Grade() end, 2)
        end
    end)
end)

---------------------------------------------------------------------------
-- Grading: each entry that leans an item is written down with its price and checked 5-9 days later; the source
-- earns (or loses) trust by it
---------------------------------------------------------------------------
local GRADE_FROM, GRADE_TO, MAX_PENDING = 5, 9, 300

function I.Note()
    local d = Db()
    if not d then return end
    local n = 0
    for _ in pairs(d.pending) do n = n + 1 end
    for _, e in ipairs(I.Entries()) do
        if (e.lean == "up" or e.lean == "down") and type(e.items) == "table" and e.src then
            for _, id in ipairs(e.items) do
                local k = e.id .. ":" .. tostring(id)
                if not d.pending[k] and not (d.graded and d.graded[k]) and n < MAX_PENDING then
                    local p = FT.Price(id)
                    if p then d.pending[k] = { d = FT.Day(), p = p, l = e.lean, s = e.src, id = id }; n = n + 1 end
                end
            end
        end
    end
end

function I.Grade()
    local d = Db()
    if not d then return end
    d.graded = d.graded or {}
    local today = FT.Day()
    for k, x in pairs(d.pending) do
        local age = today - (x.d or today)
        if age > GRADE_TO then
            d.pending[k] = nil
        elseif age >= GRADE_FROM then
            local now = FT.Price(x.id)
            if now and x.p and x.p > 0 then
                local ch = now / x.p - 1
                local right = (x.l == "up" and ch >= 0.03) or (x.l == "down" and ch <= -0.03)
                local g = d.grades[x.s] or { r = 0, n = 0 }
                g.n = g.n + 1
                if right then g.r = g.r + 1 end
                d.grades[x.s] = g
                d.pending[k] = nil
                d.graded[k] = true
            end
        end
    end
    I.Note()
end

-- each source's record, for /wolf intel
function I.Record()
    local d = Db()
    local out = {}
    for key, s in pairs(SourceTable()) do
        local g = d and d.grades[key]
        out[#out + 1] = { key = key, name = type(s) == "table" and s.name or key, trust = I.Trust(key), r = g and g.r or 0, n = g and g.n or 0 }
    end
    table.sort(out, function(a, b) return a.trust > b.trust end)
    return out
end

FT.On("FT_LIVE_UPDATED", function() I.Changed() end)

-- /wolf intel: the entries in force, the recipes nobody has found yet, and each source's record
function I.Print()
    if not I.On("intel") then FT.Print(L["Intel is off."]) return end
    local list = I.Entries()
    FT.Print(string.format(L["Intel: %d in force"], #list))
    for _, e in ipairs(list) do FT.Print("  " .. I.LineOf(e)) end
    local open = 0
    for _, r in ipairs(FT.Craft and FT.Craft.AllRecipes and FT.Craft.AllRecipes() or {}) do if I.Unfound(r) then open = open + 1 end end
    FT.Print(string.format(L["Recipes nobody has found yet: %d"], open))
    for _, s in ipairs(I.Record()) do
        if s.n > 0 then FT.Print(string.format(L["  %s: %d of %d right, trusted %d%%"], s.name, s.r, s.n, math.floor(s.trust * 100 + 0.5))) end
    end
end
