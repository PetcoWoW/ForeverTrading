-- Wolf: which auction house. Your faction's (Alliance or Horde) and Blackwater - the neutral one, shared by both
-- factions - have lots and prices of their own. Two things are told apart:
--  * the house you stand at (FT.atHouse, while FT.ahHere): the auctioneer you talk to tells it (one of neither
--    faction: the neutral one), unless a correction was made for that auctioneer or place (before v0.42 a button
--    put a wrong guess right; the corrections made then are still followed);
--  * the house whose prices you see (FT.house, FT.houseKey: the data read and written). Since v0.28 that's always
--    your faction's: Blackwater's prices came too late to act on. Standing at Blackwater, Wolf is offline (FT.ahOpen
--    false: nothing read from it, nothing bought or posted).
-- The Black Market is another window: not counted here. Auctionator and Mastercraft know one house per faction:
-- Mastercraft's scans made while you were at Blackwater are left out (told by their time). What's yours whichever
-- the house (the deals journal, the craft queue, Wolf users met) is kept per server and side (FT.Side).
local ADDON, FT = ...
local L = FT.L

local Ho = {}
FT.House = Ho

local KEEP_VISITS = 60 * 86400
local MAX_VISITS = 300
local neutralSince -- at Blackwater now: since when
local mapID        -- where the auctioneer talked to stands (a correction may be kept for the place)

-- the neutral house's letters are signed with its name (the faction's: with the faction's)
local NEUTRAL_SENDERS = { "Blackwater", "Черновод" }

local function Neutral(house) return house == "neutral" end

function Ho.IsNeutral() return Neutral(FT.house) end

-- the house's name: your faction's (in the game's language), or Blackwater
function Ho.Name(house)
    if Neutral(house or FT.house) then return L["Blackwater"] end
    local _, faction = UnitFactionGroup("player")
    return faction or L["Your faction"]
end

-- "Alliance" / "Horde" / "Neutral": the colour of the chip
function Ho.Faction(house)
    if Neutral(house or FT.house) then return "Neutral" end
    return UnitFactionGroup("player") or "Neutral"
end

-- the house of an auction house letter, by its sender (nil: not told)
function Ho.OfSender(sender)
    if type(sender) ~= "string" or sender == "" then return nil end
    for _, name in ipairs(NEUTRAL_SENDERS) do
        if sender:find(name, 1, true) then return "neutral" end
    end
    return "faction"
end

---------------------------------------------------------------------------
-- Visits to Blackwater (Mastercraft's scans made then were of its lots)
---------------------------------------------------------------------------
local function Visits()
    local visits = FT.db.neutralVisits or {}
    FT.db.neutralVisits = visits
    return visits
end

local function BeginVisit() neutralSince = neutralSince or time() end

local function EndVisit()
    if not neutralSince then return end
    local visits = Visits()
    visits[#visits + 1] = { neutralSince, time() }
    neutralSince = nil
    -- the old ones go (and the oldest, past MAX_VISITS)
    local since = time() - KEEP_VISITS
    while visits[1] and (visits[1][2] < since or #visits > MAX_VISITS) do table.remove(visits, 1) end
end

-- were we at Blackwater at `t`? (a minute's slack either side)
function Ho.WasNeutral(t)
    if not FT.db or type(t) ~= "number" then return false end
    if neutralSince and t >= neutralSince - 60 then return true end
    for _, visit in ipairs(Visits()) do
        local from, to = visit[1], visit[2]
        if t >= from - 60 and t <= to + 60 then return true end
    end
    return false
end

---------------------------------------------------------------------------
-- Switching
---------------------------------------------------------------------------
local function Scanning() return FT.scanning or FT.atrScanning or (FT.Scanner and FT.Scanner.mode ~= nil) end

local function SetOnline(on)
    if FT.Scanner and FT.Scanner.SetOnline then FT.Scanner.SetOnline(on) end
end

-- the auction house you stand at is the one whose prices are on: Wolf is online there
function Ho.Online() return FT.ahHere == true and FT.atHouse == FT.house end

-- why nothing can be done at the auction house now: standing at the one not tracked says so; else `text` (talk to
-- an auctioneer...)
function Ho.Why(text)
    if not FT.ahHere or FT.ahOpen or FT.atHouse == FT.house then return text end
    return L["You stand at %s, which isn't tracked: Wolf follows your faction's auction house."]:format(Ho.Name(FT.atHouse))
end

-- online or offline at the auction house you stand at, as the houses are now (away from it: nothing to do)
local opening = false -- the auction house is opening: the scanner goes online itself, a moment later
local function Sync()
    if FT.ahHere and not opening then SetOnline(Ho.Online()) end
end

local SCANNING = "Not while scanning: the prices being read belong to the auction house they come from."

-- Whose data is read and written from now on: your faction's, always (Blackwater isn't followed since v0.28); told
-- in chat when `say`. False when it can't now (a scan runs) - unless `force` (an auctioneer just talked to: nothing
-- can be scanning yet, whatever a flag left from before says).
function Ho.Set(_, say, force)
    local house = "faction"
    if house == FT.house then return true end
    if not force and Scanning() then
        FT.Print(L[SCANNING])
        return false
    end
    -- nothing more is read from the auction house here into the prices being left
    if FT.ahOpen then SetOnline(false) end
    FT.house, FT.houseKey = house, FT.HouseKey(house)
    local char = FT.charKey and FT.db.chars[FT.charKey]
    if char then char.house = Neutral(house) and "neutral" or nil end
    FT.Debug("house:", house, FT.houseKey, "at", tostring(FT.atHouse))
    FT.Fire("FT_HOUSE_CHANGED", house)
    Sync()
    if say then FT.Print(L["Auction house: %s."]:format(Ho.Name(house))) end
    return true
end

-- An item window of its own house: fn runs with that house's data on (and offline - nothing of it is live or bought
-- there), then everything is as it was. The modules keep their caches per house (FT_HOUSE_USE).
function Ho.With(house, fn, ...)
    if not house or house == FT.house then return fn(...) end
    local was = { FT.house, FT.houseKey, FT.ahOpen }
    FT.house, FT.houseKey, FT.ahOpen = house, FT.HouseKey(house), false
    FT.Fire("FT_HOUSE_USE")
    local result = { n = 0 }
    local function Keep(...) result.n = select("#", ...); for i = 1, result.n do result[i] = select(i, ...) end end
    Keep(pcall(fn, ...))
    FT.house, FT.houseKey, FT.ahOpen = was[1], was[2], was[3]
    FT.Fire("FT_HOUSE_USE")
    if not result[1] then
        FT.Error(result[2])
        return nil
    end
    return unpack(result, 2, result.n)
end

-- a house remembered for an auctioneer or a place (nil: none)
local function Remembered(book, key)
    local house = key and FT.db[book] and FT.db[book][key]
    if house == "faction" or house == "neutral" then return house end
end

-- the creature we talk to at the auction house (nil: none - a player, or nobody), and its id
local function Auctioneer()
    for _, unit in ipairs({ "npc", "target" }) do
        if UnitExists(unit) and not UnitIsPlayer(unit) then
            local guid = UnitGUID(unit)
            local parts = type(guid) == "string" and { strsplit("-", guid) } or {}
            return unit, parts[1] == "Creature" and tonumber(parts[6]) or nil
        end
    end
end

-- the auctioneer talked to: its house - remembered for it or for its place, else by its faction (none: the neutral
-- house); nil when it can't be told - and the auctioneer's id
local function Detect()
    local byPlace = Remembered("houseByMap", mapID)
    local unit, id = Auctioneer()
    if not unit then return byPlace, nil end
    local known = Remembered("houseByNpc", id) or byPlace
    if known then return known, id end
    local faction = UnitFactionGroup(unit)
    return (faction == "Alliance" or faction == "Horde") and "faction" or "neutral", id
end

-- the chip in the header: nothing to switch to - your faction's house is the only one followed
function Ho.Toggle()
    FT.Print(L["Wolf follows your faction's auction house. Blackwater, the neutral one, isn't tracked: its prices come too late to act on."])
end

-- before anything else reads the auction house (this file is read before the scanner and the others): the house you
-- stand at, and its prices on
FT.On("AUCTION_HOUSE_SHOW", function()
    if not FT.db then return end
    mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or nil
    local house = Detect()
    if not house then
        FT.Debug("house: the auctioneer can't be told - your faction's house")
        house = "faction"
    end
    FT.ahHere, FT.atHouse = true, house
    if Neutral(house) then
        BeginVisit()
        -- offline here (its prices aren't ours): said once a session
        if not Ho.toldNeutral then
            Ho.toldNeutral = true
            FT.Print(L["Blackwater, the neutral auction house, isn't tracked: Wolf stays offline here and follows your faction's."])
        end
    end
    opening = true
    Ho.Set(house, true, true)
    opening = false
end)

FT.On("AUCTION_HOUSE_CLOSED", function()
    EndVisit()
    FT.ahHere, FT.atHouse = false, nil
    mapID = nil
end)
