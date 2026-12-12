-- Wolf: the farm spots (v0.63) - Farm it > Spots. The open-world farms of the farm study (Wolf Data's Spots.lua: the loot
-- and spawn data, judged against the guides), each worth what it is today: kills an hour x what a kill drops, at what
-- each sells for (FT.Worth, after the auction house's cut), never more of one item than its market takes in a day's
-- share (the rest at a vendor). Cached until new prices.
local _, FT = ...
local L = FT.L
local S = {}
FT.Spots = S

local CUT = 0.95
local JACKPOT, JACKPOT_P = 20000, 0.05  -- a rare drop: under 1 in 20, 2g or more - shown apart, not counted

local function Parse(s, scale)
    local out = {}
    for id, e in (s or ""):gmatch("(%d+):(%d+)") do out[#out + 1] = { tonumber(id), tonumber(e) / scale } end
    return out
end

local function Each(id)
    local v, via = FT.Worth(id)
    if not v then return 0, false end
    local vendor = FT.VendorSell(id) or 0
    return via == "ah" and math.max(vendor, v * CUT) or v, via == "ah", vendor
end

-- what a list of { id, per hour } brings an hour: steady, rare, and its parts best first
local function Sum(list, perHour, parts)
    local steady, rare = 0, 0
    for _, x in ipairs(list) do
        local id, n = x[1], x[2] * perHour
        local each, ah, vendor = Each(id)
        if each > 0 and n > 0 then
            if ah and each >= JACKPOT and x[2] < JACKPOT_P and perHour > 1 then  -- (a kill's odds: mobs only)
                rare = rare + each * n
            else
                local sold, rest = n, 0
                if ah then
                    local rate = FT.Sales.Rate(id)
                    if rate and rate.perDay then sold = math.min(n, math.max(0.5, rate.perDay * 0.25)) end
                    rest = n - sold
                end
                local v = each * sold + (vendor or 0) * rest
                steady = steady + v
                parts[#parts + 1] = { id = id, n = n, v = v, capped = rest > 0.5, per = x[2] }
            end
        end
    end
    return steady, rare
end

-- (Update 128, Jay: "High herbs" listing Arctic Ring and Desert Ring, "Small Thorium" listing Sungrass) a node loop's
-- items are what its nodes give: the farm study's runs also logged what the farmer killed and picked on the way. An
-- herb loop keeps herbs; a mining loop keeps ore, stone and gems, never herbs; gear is never a node's
local HERB_SUB, METAL_SUB = 9, 7
function S.NodeItems(sp)
    local need = sp.needs and sp.needs:match("^(%a+)")
    local out = {}
    for _, x in ipairs(Parse(sp.items, 100)) do
        local cls, sub = FT.ItemClass(x[1])
        local keep = true
        if cls == 2 or cls == 4 then keep = false -- (weapons, armor)
        elseif need == "Herbalism" and cls == 7 and sub == METAL_SUB then keep = false
        elseif need == "Mining" and cls == 7 and sub == HERB_SUB then keep = false end
        if keep then out[#out + 1] = x end
    end
    return out
end

-- one spot, worth what it is today
local function Row(sp)
    local lo, hi = sp.lv:match("(%d+)%-(%d+)")
    lo, hi = tonumber(lo), tonumber(hi)
    local parts, skinParts = {}, {}
    local steady, rare, skin = 0, 0, 0
    if sp.kind == "nodes" then
        steady, rare = Sum(S.NodeItems(sp), 1, parts)
    else
        steady, rare = Sum(Parse(sp.items, 10000), sp.kph, parts)
        steady = steady + (sp.coin + sp.vend) * sp.kph
        skin = Sum(Parse(sp.skin, 10000), sp.kph * 0.85, skinParts)
    end
    table.sort(parts, function(a, b) return a.v > b.v end)
    table.sort(skinParts, function(a, b) return a.v > b.v end)
    return { spot = sp, lo = lo, hi = hi, steady = steady, rare = rare, skin = skin,
        parts = parts, skinParts = skinParts, coin = sp.kind == "mobs" and sp.coin * sp.kph or 0 }
end

local cache, cacheFor, cacheLv
function S.List()
    local rows, lv = FT.Market.Rows(), FT.Me.FarmLevel()
    if cache and cacheFor == rows and cacheLv == (lv or "all") then return cache end
    local out = {}
    for _, sp in ipairs(FT.SPOTS or {}) do
        local lo = tonumber(sp.lv:match("(%d+)%-"))
        if not lv or lo <= lv + 2 then out[#out + 1] = Row(sp) end
    end
    cache, cacheFor, cacheLv = out, rows, lv or "all"
    return out
end

-- (Update 87) every spot, whatever your level: the spot cards and "where it drops" (a link can lead anywhere)
local all, allFor
function S.All()
    local rows = FT.Market.Rows()
    if all and allFor == rows then return all end
    local out = {}
    for _, sp in ipairs(FT.SPOTS or {}) do out[#out + 1] = Row(sp) end
    all, allFor = out, rows
    return out
end
FT.On("FT_PRICES_CHANGED", function() cache = nil; all = nil end)
FT.On("FT_FARM_FOR", function() cache = nil end)

-- (v0.68) your own sessions in the spot's zone, of the kind it is (herbs for an herb loop, skinning or mobs for
-- beasts...): { perHour, secs, n } once there are 20 minutes of them; an hour of them and they rank the spot
local KINDS = { Herbalism = { herbs = true }, Mining = { mining = true }, Skinning = { skinning = true, mobs = true } }
function S.Yours(x)
    local sp = x.spot
    local need = sp.needs and sp.needs:match("^(%a+)")
    local kinds = (need and KINDS[need]) or (sp.kind == "mobs" and { mobs = true, cloth = true, skinning = true }) or nil
    return FT.Session and FT.Session.ZoneRate and FT.Session.ZoneRate(sp.zone, kinds)
end

-- what it pays an hour for you: with the skins if you skin, else without; nodes need their profession.
-- (Update 70) "you": the character Farm it is for (its "For"), else any of yours; one whose professions Wolf
-- hasn't read yet: as if it had them all
function S.Hour(x)
    local need = x.spot.needs and x.spot.needs:match("^(%a+)")
    local skill = tonumber(x.spot.needs and x.spot.needs:match("(%d+)$") or "") or 1
    local profs, picked = FT.Me.FarmProfs()
    -- (Update 73.1) a picked character's list is known even when it's empty (no professions at all)
    local known = profs ~= nil and (picked or next(profs) ~= nil)
    local function Has(p) return profs ~= nil and (profs[p] or 0) >= (p == need and skill or 1) end
    local skinner = Has("Skinning") or not known
    if x.spot.kind == "nodes" then return x.steady, need and known and not Has(need) end
    local h = x.steady + (skinner and x.skin or 0)
    return h, need == "Skinning" and known and not skinner
end
