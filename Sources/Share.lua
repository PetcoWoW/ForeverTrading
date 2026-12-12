-- Wolf: Wolf users of one guild or group pass each other their auction house prices.
--
-- Prices of the whole market more than an hour old (or Exchange pressed): Wolf asks the guild, then the group, who
-- has fresher ones. Whoever has offers; the asker picks the freshest, and that one sends its last full scan in the
-- background, as hidden addon messages, paused in a fight. Everyone listening whose prices are older takes them in
-- too (and can pass them on later).
--
-- How fast: the game lets each prefix send about one message a second (LayerSwap's measurements on Forever), so a
-- transfer runs on up to three prefixes at once, its "lanes" - three messages a second, some 750 bytes, within
-- the 800 a second addon libraries keep to under the server's flood limit - when both sides know them (1.1.1
-- knows only the first).
--
-- Where: the live Forever realms restrict addon messages (C_ChatInfo.AreOutgoingAddonChatMessagesRestricted;
-- LayerSwap's author saw its channel messages refused there) - a hidden whisper is the one kind they surely carry.
-- So when the guild and the group bring nothing, the question goes out as hidden whispers: to the group, to Wolf
-- users met before who are online in the guild, and (Exchange pressed) to the rest of the guild online. The
-- answer and the transfer then go by whisper too.
--
-- The messages, fields parted by tabs (times as server time: players' clocks differ; numbers in base 36):
--   Q ask     proto, house, the time of our newest market prices, "m" (Exchange pressed) or "-", lanes we take
--   O offer   proto, house, the time of theirs, how many items
--   N no      proto, house, the asker, why ("old", "same", "off", "busy"), the time of theirs - only to a pressed
--             Exchange, so that it can say who is there and why nothing came
--   P pick    proto, the one picked, its time, the lanes we take, the data format we read ("2": compact)
--   B begin   proto, house, time, items, lanes      D data  n, "item,price,listed,age;..."        (any lane)
--   C begin   as B, its data compact                Z data  n, numbers in printable characters    (any lane)
--   E end     messages, items                       K still here (the sender is in a fight)
--   T test    proto, a token, every compact character: /wolf share test sends it to itself each way it can and
--             sees which come back, and whether every character came back as it went
-- A channel: "GUILD", "PARTY", "RAID", or "W:<name>" - a hidden whisper to that player.
--
-- (Update 109, Jay: "the people with the link can benefit the most ... if they do scan we get updated prices") the
-- network: one switch, Settings "Share prices" (on). Beyond the guild and group, Wolf users met anywhere are asked
-- too, by hidden whisper, and they pass each other the names of the Wolf users they know ("H": proto, house, names),
-- so every scan on a server reaches the others. Only first-hand scans travel, never the price feed (EachOfOurs).
-- (Update 109-122 the CurseForge build took others' scans 3 hours late; an ask from one of those still says up to
-- when, "Q" field 7, and gets prices up to then.)
--
-- (Update 123, Jay: "make sure when people do scan, it goes to every single Wolf user") a scan, told: when your full
-- scan is done, "A" (proto, house, the scan's time, how many items) goes to the guild, the group and by hidden
-- whisper to the Wolf users met on this server and side (ANNOUNCE_MAX, most recent first). Whoever's prices are
-- older asks the one who told them, at once, instead of waiting for the hourly ask. And whoever takes a scan tells
-- the ones they know in turn (once a scan), so it goes round the server.
local ADDON, FT = ...
local L = FT.L

local X = {}
FT.Share = X

local PREFIX = "WOLFBBD"
local LANE_PREFIX = { PREFIX, "WOLFBBD2", "WOLFBBD3" } -- the first carries everything; the others data only
local LANES = 3               -- lanes used at most: the one number to turn down should the server call it flooding
local PROTO = "1"
local FORMAT = "2"            -- the compact data (1.1.4 on); the old one is "1"
local AUTO_EVERY = 3600       -- asks by itself when the prices are older than this, at most this often
local NEWER_BY = 1200         -- an offer counts when it is 20 minutes or more newer than ours
local MAX_AGE = 3 * 86400     -- older scans aren't offered or taken (a day was too short: one who scans every
                              -- other day had nothing for one who has no prices at all)
local WINDOW = 3 * 3600       -- what is sent: the prices seen in the 3 hours up to the scan, and since
local OFFER_WAIT = 4          -- seconds an asker listens for offers
local PICK_WAIT = 12          -- seconds the one picked has to begin
local SEND_EVERY = 1.0        -- a message a second, on each lane
local IDLE_TIMEOUT = 90       -- a transfer silent this long is over
local STREAM_GAP = 300        -- our scan goes to the same channel at most once in 5 minutes
local MAX_ITEMS = 8000
local MSG_MAX = 245           -- an addon message holds 255 characters
local MAX_PRICE = 1e10        -- a million gold
local WHISPER_BURST = 8       -- the game lets some 10 messages of an addon out at once, then about one a second
local WHISPER_GAP = 1.1
local WHISPER_MAX = 25        -- players whispered when Exchange is pressed
local WHISPER_AUTO = 6        -- asking by itself: the group and Wolf users met before only
local PEER_DAYS = 60          -- a Wolf user not heard from this long is forgotten
local ANNOUNCE_MAX = 40       -- (Update 123) Wolf users told of a new scan by whisper, most recent first
local ANNOUNCE_JITTER = 4     -- seconds a told Wolf waits at most before asking (so not all ask in one moment)
local GOSSIP_MAX = 12         -- names passed in one "H"
local GOSSIP_EVERY = 6 * 3600 -- a Wolf user gets our list at most this often
local NET_WHISPERS = 10       -- asking by itself: Wolf users met anywhere, at most this many

-- (Update 109) the one switch: Settings "Share prices" (on)
function X.On() return not (FT.S and FT.S.sharePrices == false) end

local LANE_OF = {}
for lane, prefix in ipairs(LANE_PREFIX) do LANE_OF[prefix] = lane end

local Enc, Dec = FT.Hist.Enc, FT.Hist.Dec

-- a line for /wolf debug
local function Log(...) FT.Debug("share:", ...) end

---------------------------------------------------------------------------
-- The compact data: numbers as printable characters, no separators. Of the 92 printable characters (none of
-- tab, "|" and "\"), the first 46 are a number's leading digits and the other 46 its last: under 46 a number
-- takes one character, under 2116 two, under 97 336 three, under 4.5 million four. An item: the step up from the
-- item before (the items go in id order), its price, listed x 2 (+1 when an age follows), the age (minutes
-- before the scan).
---------------------------------------------------------------------------
local Z = { BASE = 46, lead = {}, last = {}, leadOf = {}, lastOf = {} }
do
    local chars = {}
    for b = 33, 126 do
        if b ~= 124 and b ~= 92 then chars[#chars + 1] = string.char(b) end
    end
    for d = 0, Z.BASE - 1 do
        local lead, last = chars[d + 1], chars[d + 1 + Z.BASE]
        Z.lead[d], Z.last[d] = lead, last
        Z.leadOf[lead:byte()], Z.lastOf[last:byte()] = d, d
    end
    Z.ALL = table.concat(chars)
end

function Z.Put(out, v)
    v = math.max(0, math.floor(v))
    local base = Z.BASE
    local leading = {}
    local rest = math.floor(v / base)
    while rest > 0 do
        table.insert(leading, 1, Z.lead[rest % base])
        rest = math.floor(rest / base)
    end
    for _, c in ipairs(leading) do out[#out + 1] = c end
    out[#out + 1] = Z.last[v % base]
end

-- items list[from], ..., list[from + k - 1] ({ id, price, listed, age }) as a message's data
function Z.Pack(list, from, k)
    local items = { unpack(list, from, from + k - 1) }
    table.sort(items, function(a, b) return a[1] < b[1] end)
    local out, id = {}, 0
    for _, x in ipairs(items) do
        local age = x[4] or 0
        Z.Put(out, x[1] - id)
        Z.Put(out, x[2])
        Z.Put(out, (x[3] or 0) * 2 + (age > 0 and 1 or 0))
        if age > 0 then Z.Put(out, age) end
        id = x[1]
    end
    return table.concat(out)
end

-- the numbers in a message's data; nil when a character isn't one of ours (it came changed on the way)
function Z.Unpack(text)
    local nums, acc = {}, 0
    for i = 1, #text do
        local b = text:byte(i)
        local lead = Z.leadOf[b]
        if lead then
            acc = acc * Z.BASE + lead
        else
            local last = Z.lastOf[b]
            if not last then return nil end
            nums[#nums + 1] = acc * Z.BASE + last
            acc = 0
        end
    end
    return nums
end

-- the old data: "item,price,listed,age" in base 36 (listed empty when none, the age left off when none)
local function PlainItem(x)
    local s = ("%s,%s,%s"):format(Enc(x[1]), Enc(x[2]), x[3] > 0 and Enc(x[3]) or "")
    if x[4] > 0 then s = s .. "," .. Enc(x[4]) end
    return s
end

---------------------------------------------------------------------------
-- Clocks and names
---------------------------------------------------------------------------
-- times on the wire are the server's: ours plus the difference
local function ClockGap() return GetServerTime and GetServerTime() - time() or 0 end
local function ToWire(t) return t + ClockGap() end
local function FromWire(w) return w - ClockGap() end

-- On Forever a character is "First Surname" and its realms are one world: chat writes a sender "First Surname-Realm",
-- while a whisper wants "First Surname" (whatever follows a "-" it reads as the surname)
local function Short(name)
    if type(name) ~= "string" then return "" end
    return (name:gsub("%-.*$", ""))
end

local function SurnameSep()
    local consts = Constants and Constants.CharacterNameSeparatorConsts
    local sep = consts and consts.CHARACTERNAME_SURNAME_SEPARATOR
    if type(sep) == "string" and sep ~= "" then return sep end
    return " "
end

-- a unit's name as chat writes it (UnitName gives the player's two parts at once, anyone else's apart)
local function ChatName(unit)
    local ok, name = pcall(function()
        local first, surname = UnitName(unit)
        if type(first) ~= "string" or first == "" then return nil end
        if type(surname) == "string" and surname ~= "" then return first .. SurnameSep() .. surname end
        return first
    end)
    if ok then return name end
end

local function InGuild() return IsInGuild and IsInGuild() end

-- each member of the guild: fn(name, online, guid)
local function EachGuildMember(fn)
    if not (InGuild() and GetNumGuildMembers and GetGuildRosterInfo) then return end
    for i = 1, GetNumGuildMembers() do
        local info = { GetGuildRosterInfo(i) }
        if info[1] then fn(info[1], info[9], info[17]) end
    end
end

-- our own name as chat writes it: the guild roster's way of writing it when it has us (should UnitName leave the
-- surname out)
local me
local function LearnMyName()
    me = ChatName("player")
    local guid = UnitGUID and UnitGUID("player")
    if not guid then return end
    EachGuildMember(function(name, _, theirs)
        if theirs == guid then me = Short(name) end
    end)
end

local function MyName()
    if not me then LearnMyName() end
    return me or UnitName("player")
end

local function IsMe(name)
    local short = Short(name)
    if short == "" then return false end
    return short == MyName() or short == UnitName("player")
end

local function Fighting() return InCombatLockdown and InCombatLockdown() end

-- a scan of our own running: fresher prices than anyone's are on their way
local function Scanning() return FT.scanning or FT.atrScanning or (FT.Scanner and FT.Scanner.mode ~= nil) end

local function Fresh(t) return t and t > 0 and time() - t <= MAX_AGE end

local function Size(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

---------------------------------------------------------------------------
-- The ways a message goes
---------------------------------------------------------------------------
-- the guild, then the group (a raid or a party)
-- (Update 132) the realm's Wolf channel first, when we're in it (Sources/Net.lua): "C"
local function Broadcasts()
    local ways = {}
    if FT.Net and FT.Net.ChanID and FT.Net.ChanID() then ways[#ways + 1] = "C" end
    if InGuild() then ways[#ways + 1] = "GUILD" end
    if IsInRaid and IsInRaid() then
        ways[#ways + 1] = "RAID"
    elseif IsInGroup and IsInGroup() then
        ways[#ways + 1] = "PARTY"
    end
    return ways
end

local function IsWhisper(channel) return type(channel) == "string" and channel:sub(1, 2) == "W:" end

local whisperedAt = {} -- name -> GetTime() of our last hidden whisper (the game's "no such player" for it is ours)

-- the fields, tab-parted, on a lane: sent, or false and the game's answer
local function SayOn(lane, channel, ...)
    local api = C_ChatInfo and C_ChatInfo.SendAddonMessage
    if not api then return false, "no API" end
    local chatType, target = channel, nil
    if channel == "C" then
        target = FT.Net and FT.Net.ChanID and FT.Net.ChanID()
        if not target then return false, "no channel" end
        chatType = "CHANNEL"
    elseif IsWhisper(channel) then
        chatType, target = "WHISPER", channel:sub(3)
        whisperedAt[target] = GetTime()
    end
    local ok, res = pcall(api, LANE_PREFIX[lane] or PREFIX, table.concat({ ... }, "\t"), chatType, target)
    if not ok or res == false then return false, res end
    -- newer clients answer with a code: Success (0) is sent
    local success = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
    if type(res) == "number" and res ~= success then return false, res end
    return true
end

local function Say(channel, ...) return SayOn(1, channel, ...) end

-- after a short random wait: a guild's answers don't all come at once
local function Soon(fn) C_Timer.After(0.3 + math.random() * 1.7, fn) end

---------------------------------------------------------------------------
-- Wolf users met (this server and side): short name -> { n = the name, t = when heard }
---------------------------------------------------------------------------
local function Peers()
    local side = FT.Side()
    side.peers = side.peers or {}
    return side.peers
end

-- a Wolf user heard: anything of the exchange, or its version
function X.Met(sender)
    local key = Short(sender)
    if not FT.db or key == "" or IsMe(sender) then return end
    local peer = Peers()[key] or {}
    peer.n, peer.t, peer.house = key, time(), FT.houseKey
    Peers()[key] = peer
    -- (Update 109) the network: they get the names we know (6 hours apart at most), a moment later
    if X.SendNames and (peer.namesAt or 0) < time() - GOSSIP_EVERY then C_Timer.After(2 + math.random() * 3, function() pcall(X.SendNames, key) end) end
end

-- (Update 109) the network's names: the Wolf users we know on this server, passed to one who asks or offers, at
-- most every 6 hours each; theirs, taken in
function X.Names()
    local list = {}
    for _, p in pairs(Peers()) do
        if type(p) == "table" and p.n and (not p.house or p.house == FT.houseKey) then list[#list + 1] = p end
    end
    table.sort(list, function(a, b) if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end return a.n < b.n end)
    local out = {}
    for i = 1, math.min(GOSSIP_MAX, #list) do out[i] = list[i].n end
    return out
end
local namesAt = 0
function X.SendNames(to)
    if not X.On() or not to or Fighting() then return end
    -- one list every half a minute at most, whoever it's for
    if GetTime() - namesAt < 30 then return end
    local p = Peers()[Short(to)]
    if p and (p.namesAt or 0) > time() - GOSSIP_EVERY then return end
    local names = X.Names()
    if #names == 0 then return end
    if p then p.namesAt = time() end
    namesAt = GetTime()
    SayOn(1, "W:" .. Short(to), "H", PROTO, FT.houseKey or "", table.concat(names, ","))
end
function X.OnNames(sender, house, text)
    if not X.On() or house ~= FT.houseKey or type(text) ~= "string" then return end
    local peers = Peers()
    for name in text:gmatch("[^,]+") do
        local key = Short(name)
        if key ~= "" and not IsMe(key) and not peers[key] then
            -- heard of, not heard from: an old time, so the ones we've talked to come first
            peers[key] = { n = key, t = time() - PEER_DAYS * 86400 / 2, house = house }
        end
    end
end

local function ReadRoster()
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then
        pcall(GuildRoster)
    end
end

-- who a question goes to by whisper: the group, Wolf users met before online in the guild, then (Exchange
-- pressed) the rest of the guild online
local function WhisperTargets(manual)
    local list, have = {}, {}
    local function Add(name)
        if type(name) ~= "string" or name == "" then return end
        local key = Short(name)
        if have[key] or IsMe(name) then return end
        have[key] = true
        list[#list + 1] = name
    end
    local unitKind = IsInRaid and IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers and GetNumGroupMembers() or 0 do
        local unit = unitKind .. i
        if UnitExists(unit) and UnitIsConnected(unit) then Add(ChatName(unit)) end
    end
    local online = {}
    EachGuildMember(function(name, isOnline)
        if isOnline then online[#online + 1] = Short(name) end
    end)
    local peers = Peers()
    for _, name in ipairs(online) do
        if peers[Short(name)] then Add(name) end
    end
    if manual then
        for _, name in ipairs(online) do Add(name) end
    end
    -- (Update 109) the network: Wolf users met anywhere on this server, the most lately heard first (one who's
    -- offline: the game's "no player named" is kept out of chat)
    local met = {}
    for key, p in pairs(peers) do if type(p) == "table" and (not p.house or p.house == FT.houseKey) then met[#met + 1] = p end end
    table.sort(met, function(a, b) if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end return a.n < b.n end)
    for _, p in ipairs(met) do Add(p.n) end
    for i = #list, (manual and WHISPER_MAX or math.max(WHISPER_AUTO, NET_WHISPERS)) + 1, -1 do list[i] = nil end
    return list
end

---------------------------------------------------------------------------
-- State. One ask, one offer and one transfer out at a time; transfers in by sender.
---------------------------------------------------------------------------
local ask      -- { ways, at, way, round, offers, picked, manual, replies, sentAny, heardBroadcast }
local offer    -- { channel, t, count, beaten }: ours, said after a short wait
local out      -- { channel, t, list, i, seq, fails, lanes, dense, ticker, keptAt }
local ins = {} -- sender -> { t, count, got, taken, value, lastAt, shownAt, from, dense }
local round = 0       -- every way asked gets its own number: an old timer can't touch a newer ask
local lastAuto = 0
local sentTo = {}     -- channel -> when our scan last went there
local test            -- /wolf share test: { token, self, sent, heard, chars, notFound }

local function Receiving()
    local _, st = next(ins)
    return st
end

local function NewRound()
    round = round + 1
    return round
end

---------------------------------------------------------------------------
-- Asking
---------------------------------------------------------------------------
local TryNextWay

-- an answer belongs to the ask going on: its way (a whisper ask hears everyone on their own whisper)
local function Answers(channel)
    if not (ask and channel) then return false end
    return ask.way == channel or (ask.way == "W" and IsWhisper(channel))
end

local function WhyNot(r)
    local why = r.why
    if why == "old" and (r.t or 0) <= 0 then return L["hasn't scanned the whole auction house yet"] end
    if why == "old" then return L["their last scan is too old to pass on (%s, older than 3 days)"]:format(FT.Ago(r.t)) end
    if why == "same" then return L["their scan (%s) isn't fresher than your prices"]:format(FT.Ago(r.t)) end
    if why == "off" then return L["has Share my scans turned off"] end
    if why == "nostart" then return L["offered its prices but didn't begin sending: try again in a few minutes"] end
    return L["busy (sending prices or in a fight): try again in a few minutes"]
end

-- Exchange pressed and nothing came: who answered, and why they had nothing to give
local function Report(a)
    local names = {}
    for name in pairs(a.replies) do names[#names + 1] = name end
    if #names == 0 then
        FT.Print(a.sentAny and L["No Wolf user in your guild or group answered: they have to be in the game right now, in your guild or group, on your server and side. (An older Wolf stays silent when it has nothing to give: ask them to update it.)"]
            or L["The game didn't let the question out (it holds addon messages back for a while): try again in a minute."])
        return
    end
    table.sort(names)
    FT.Print(L["Nobody in your guild or group has fresher prices right now."])
    for i = 1, math.min(#names, 6) do
        FT.Print("  " .. names[i] .. ": " .. WhyNot(a.replies[names[i]]))
    end
end

-- the better of two offers: the fresher, then the bigger, then the first by name
local function Better(a, b)
    if a.t ~= b.t then return a.t > b.t end
    if a.count ~= b.count then return a.count > b.count end
    return a.name < b.name
end

local function PickBest(r)
    if not ask or ask.round ~= r or ask.picked then return end
    local best
    for _, o in pairs(ask.offers) do
        if not best or Better(o, best) then best = o end
    end
    Log("offers on", ask.way, "-", Size(ask.offers), best and ("picked " .. best.name) or "none")
    if not best then return TryNextWay() end
    ask.picked = best.name
    Say(best.channel, "P", PROTO, best.name, Enc(best.wire), tostring(LANES), FT.db.shareOldFormat and "1" or FORMAT)
    -- (1.1.3 and older send the old format whatever is asked: they don't know the new one)
    C_Timer.After(PICK_WAIT, function()
        if not (ask and ask.round == r and ask.picked) then return end
        Log(ask.picked, "didn't begin")
        ask.replies[Short(ask.picked)] = { why = "nostart" }
        TryNextWay()
    end)
end

-- the question, the same every way
local function AskOn(channel)
    local have = FT.Hist.MarketTime()
    local ok, code = Say(channel, "Q", PROTO, FT.houseKey or "", Enc(have > 0 and ToWire(have) or 0),
        ask.manual and "m" or "-", tostring(LANES))
    if ok then ask.sentAny = true end
    return ok, code, have
end

-- the question as hidden whispers: a burst, then one a second. The first burst's answers are looked at as soon as
-- they're in (those asked first are likeliest to have Wolf), everyone's after the last whisper.
local function AskByWhisper()
    local targets = WhisperTargets(ask.manual)
    Log("asking by whisper:", #targets > 0 and table.concat(targets, ", ") or "nobody to whisper")
    if #targets == 0 then return TryNextWay() end
    local r = ask.round
    for i, name in ipairs(targets) do
        C_Timer.After(i <= WHISPER_BURST and 0 or (i - WHISPER_BURST) * WHISPER_GAP, function()
            if not ask or ask.round ~= r or ask.picked then return end
            local ok, code = AskOn("W:" .. name)
            if not ok then Log("whisper to", name, "not sent:", tostring(code)) end
        end)
    end
    C_Timer.After(OFFER_WAIT, function()
        if ask and ask.round == r and next(ask.offers) then PickBest(r) end
    end)
    local last = math.max(0, #targets - WHISPER_BURST) * WHISPER_GAP
    C_Timer.After(last + OFFER_WAIT, function() PickBest(r) end)
end

TryNextWay = function()
    if not ask then return end
    ask.at = ask.at + 1
    ask.round = NewRound()
    local way = ask.ways[ask.at]
    if not way then
        if ask.manual then Report(ask) end
        ask = nil
        return
    end
    -- someone answered on the guild or the group: those ways work here, and everyone on them heard us
    if way == "W" and ask.heardBroadcast then return TryNextWay() end
    ask.way, ask.offers, ask.picked = way, {}, nil
    if way == "W" then return AskByWhisper() end
    local ok, code, have = AskOn(way)
    Log("asking on", way, "- ours:", FT.Ago(have), ok and "- sent" or ("- not sent: " .. tostring(code)))
    if not ok then return TryNextWay() end
    local r = ask.round
    C_Timer.After(OFFER_WAIT, function() PickBest(r) end)
end

-- the guild, then the group, then by whisper; manual: Exchange pressed, how it goes said in chat
function X.Ask(manual)
    if ask or out or Receiving() then
        if manual then FT.Tell(L["The price exchange is already running."]) end
        return false
    end
    local ways = Broadcasts()
    if #ways == 0 and not next(Peers()) then
        if manual then FT.Tell(L["The price exchange needs a guild or a group with other Wolf users."]) end
        return false
    end
    ReadRoster()
    if manual then FT.Tell(L["Asking Wolf users in your guild and group for fresher prices..."]) end
    ways[#ways + 1] = "W"
    ask = { ways = ways, at = 0, manual = manual, replies = {} }
    TryNextWay()
    return true
end

---------------------------------------------------------------------------
-- Giving
---------------------------------------------------------------------------
-- our prices to give: of our own scans and received ones, never the price feed's (Dec 6). fn(id, price, listed,
-- seen) for each seen in the window up to our newest scan
local function EachOfOurs(newest, fn, upTo)
    FT.Hist.EachSince(newest - WINDOW, function(id, p, q, t)
        if upTo and t > upTo then return end
        local latest = FT.Hist.Latest(id)
        if latest and latest.source == "feed" and latest.t == t then return end
        fn(id, p, q, t)
    end)
end

local cutFor = {} -- channel -> the newest an asker takes (the CurseForge build's ask)
local function OnAsk(channel, sender, house, haveWire, flags, cutWire)
    if house ~= FT.houseKey then
        Log(Short(sender), "asks for another server or side:", house, "(ours:", tostring(FT.houseKey) .. ")")
        return
    end
    local mine = FT.Hist.OwnMarketTime()
    -- nothing to give: said in debug, and to the asker when Exchange was pressed
    local function No(why)
        Log(Short(sender), "asks on", channel, "- ours:", FT.Ago(mine), "- not offered:", why)
        if flags ~= "m" then return end
        Soon(function() Say(channel, "N", PROTO, FT.houseKey, sender, why, mine > 0 and Enc(ToWire(mine)) or "0") end)
    end
    if not X.On() then return No("off") end
    -- (Update 109) an ask that takes nothing newer than a time: our prices up to then
    local cut = cutWire and cutWire ~= "" and Dec(cutWire)
    cut = cut and FromWire(cut)
    if cut and mine > cut then mine = cut end
    cutFor[channel] = cut or nil
    local sentLately = sentTo[channel] and time() - sentTo[channel] < STREAM_GAP
    if out or offer or Fighting() or sentLately then return No("busy") end
    if not Fresh(mine) then return No("old") end
    if mine < FromWire(Dec(haveWire) or 0) + NEWER_BY then return No("same") end
    local n = 0
    EachOfOurs(mine, function() n = n + 1 end, cut)
    if n == 0 then return No("old") end
    Log(Short(sender), "asks on", channel, "- offering", n, "prices of", FT.Ago(mine))
    offer = { channel = channel, t = mine, count = math.min(n, MAX_ITEMS) }
    -- a short wait: someone with fresher prices may speak first
    Soon(function()
        local o = offer
        offer = nil
        if not o or o.beaten or out then return end
        local ok, code = Say(o.channel, "O", PROTO, FT.houseKey, Enc(ToWire(o.t)), Enc(o.count))
        if not ok then Log("offer not sent:", tostring(code)) end
    end)
end

-- the next message's data from item o.i on: its text, and the item after its last
local function NextData(o)
    local room = MSG_MAX - (2 + #Enc(o.seq + 1) + 1)
    if o.dense then
        -- as many items as fit (one more never makes the text shorter): halving the range
        local lo, hi = 1, math.min(#o.list - o.i + 1, 120)
        local fit, text = 0, nil
        while lo <= hi do
            local mid = math.floor((lo + hi) / 2)
            local t = Z.Pack(o.list, o.i, mid)
            if #t <= room then
                fit, text, lo = mid, t, mid + 1
            else
                hi = mid - 1
            end
        end
        if fit == 0 then fit, text = 1, Z.Pack(o.list, o.i, 1) end
        return text, o.i + fit
    end
    local parts, used, k = {}, 0, o.i
    while o.list[k] do
        local s = PlainItem(o.list[k])
        if used + #s + 1 > room then break end
        parts[#parts + 1] = s
        used, k = used + #s + 1, k + 1
    end
    return table.concat(parts, ";"), k
end

local function StopSending()
    if out and out.ticker then out.ticker:Cancel() end
    out = nil
end

-- every second: a message on each lane; the end, on the first, a second after the last; in a fight only "still
-- here" now and then
local function SendTick()
    local o = out
    if not o then return end
    if Fighting() then
        if GetTime() - (o.keptAt or 0) > 30 then
            o.keptAt = GetTime()
            Say(o.channel, "K")
        end
        return
    end
    if o.i > #o.list then
        Say(o.channel, "E", Enc(o.seq), Enc(#o.list))
        return StopSending()
    end
    for lane = 1, o.lanes do
        if o.i > #o.list then return end
        local text, nextI = NextData(o)
        if not SayOn(lane, o.channel, o.dense and "Z" or "D", Enc(o.seq + 1), text) then
            -- left the guild or the group, or the game holds messages back: again next time, until it's hopeless
            o.fails = o.fails + 1
            if o.fails >= 20 then StopSending() end
            return
        end
        o.seq, o.i, o.fails = o.seq + 1, nextI, 0
    end
end

-- our last scan to a channel, on as many lanes as the asker takes, compact when it reads that
local function SendScan(channel, lanes, dense)
    lanes = math.max(1, math.min(LANES, lanes or 1))
    local mine = FT.Hist.OwnMarketTime()
    local cut = cutFor[channel]
    if cut and mine > cut then mine = cut end
    if not Fresh(mine) then return end
    local list = {}
    EachOfOurs(mine, function(id, p, q, t)
        if p and p > 0 and p < MAX_PRICE then
            list[#list + 1] = { id, math.floor(p + 0.5), math.floor(q or 0), math.max(0, math.floor((mine - t) / 60)) }
        end
    end, cut)
    if #list == 0 then return end
    -- the listings worth most first: a transfer cut short still has what matters most
    local function Worth(x) return x[2] * math.max(1, x[3]) end
    table.sort(list, function(a, b) return Worth(a) > Worth(b) end)
    for i = #list, MAX_ITEMS + 1, -1 do list[i] = nil end
    sentTo[channel] = time()
    local ok, code = Say(channel, dense and "C" or "B", PROTO, FT.houseKey, Enc(ToWire(mine)), Enc(#list), tostring(lanes))
    Log("sending", #list, "prices on", channel, "-", lanes, "lanes", dense and "compact" or "",
        ok and "" or ("- not sent: " .. tostring(code)))
    if not ok then return end
    out = { channel = channel, t = mine, list = list, i = 1, seq = 0, fails = 0, lanes = lanes, dense = dense }
    out.ticker = FT.Ticker(SEND_EVERY, SendTick)
end

-- picked: the lanes the asker takes (none said: 1.1.1, one), compact when it reads that (1.1.4 on)
local function OnPick(channel, picked, lanesText, formatText)
    if not IsMe(picked) or out or not X.On() then return end
    if sentTo[channel] and time() - sentTo[channel] < STREAM_GAP then
        Log("picked on", channel, "- sent there less than 5 minutes ago")
        return
    end
    SendScan(channel, tonumber(lanesText) or 1, formatText == FORMAT)
end

---------------------------------------------------------------------------
-- Taking
---------------------------------------------------------------------------
-- an offer heard: ours isn't needed when it's as fresh; the ask going on takes it down
local function OnOffer(channel, sender, house, tWire, countText)
    if house ~= FT.houseKey then return end
    local w = Dec(tWire)
    if not w then return end
    local t, count = FromWire(w), Dec(countText) or 0
    Log("offer from", Short(sender), "on", channel, "-", FT.Ago(t), count, "prices")
    if offer and offer.channel == channel and t >= offer.t - 60 then offer.beaten = true end
    if not Answers(channel) then return end
    if not IsWhisper(channel) then ask.heardBroadcast = true end
    if not ask.picked and Fresh(t) then
        ask.offers[sender] = { name = sender, t = t, wire = w, count = count, channel = channel }
    end
end

-- nothing for us (Exchange pressed): why, for the report
local function OnNo(channel, sender, house, asker, why, tWire)
    if not (ask and ask.manual) or house ~= FT.houseKey or not IsMe(asker) then return end
    local w = Dec(tWire) or 0
    Log(Short(sender), "has nothing to give:", why)
    if not IsWhisper(channel) then ask.heardBroadcast = true end
    ask.replies[Short(sender)] = { why = why, t = w > 0 and FromWire(w) or 0 }
end

local function OnBegin(channel, sender, house, tWire, countText, dense)
    if house ~= FT.houseKey or ins[sender] then return end
    if Scanning() then
        Log(Short(sender), "begins - not taken: our own scan runs")
        return
    end
    local w, count = Dec(tWire), Dec(countText) or 0
    if not w or count <= 0 or count > MAX_ITEMS then return end
    local t = math.min(FromWire(w), time())
    if not Fresh(t) then return end
    -- the one we picked: the ask is over
    local manual = false
    if Answers(channel) and Short(ask.picked) == Short(sender) then
        manual = ask.manual
        ask = nil
    end
    -- not fresher than ours, or two coming in already: nothing to take
    if t < FT.Hist.MarketTime() + NEWER_BY or Size(ins) >= 2 then
        if manual then FT.Tell(L["Nobody in your guild or group has fresher prices right now."]) end
        return
    end
    local from = Short(sender)
    Log("receiving", count, "prices from", from, "-", FT.Ago(t))
    ins[sender] = { t = t, count = count, got = 0, taken = 0, value = 0, lastAt = GetTime(), shownAt = GetTime(),
        from = from, dense = dense }
    if manual then FT.Tell(L["Receiving prices from %s (their scan: %s)..."]:format(from, FT.Ago(t))) end
end

-- a price far from what we know is a mistake (or a joke): left out
local function Believable(id, p)
    local ours, _, source = FT.Price(id)
    if not ours or ours <= 0 or source == "peer" then return true end
    return p < ours * 50 and p > ours / 50
end

-- one price of a transfer: item, price, listed (nil: unknown), age in minutes before their scan
local function Take(st, id, p, q, age)
    if not (id and p) or id <= 0 or id >= 10000000 or p <= 0 or p >= MAX_PRICE then return end
    st.got = st.got + 1
    if q and (q <= 0 or q > 1000000) then q = nil end
    if not Believable(id, p) then return end
    FT.Hist.Observe(id, p, q, nil, st.t - math.min(age or 0, WINDOW / 60) * 60, "peer")
    st.taken = st.taken + 1
    st.value = st.value + p * (q or 0)
end

-- a long transfer: the pages catch up once a minute, not on every message
local function Heard(st)
    st.lastAt = GetTime()
end
local function CatchUp(st)
    if GetTime() - st.shownAt <= 60 then return end
    st.shownAt = GetTime()
    FT.Fire("FT_PRICES_CHANGED", "peer")
end

local function OnPlainData(sender, data)
    local st = ins[sender]
    if not st or st.dense or type(data) ~= "string" then return end
    Heard(st)
    for item in data:gmatch("[^;]+") do
        if st.got >= st.count then break end
        local id, p, q, age = item:match("^(%w+),(%w+),(%w*),?(%w*)$")
        Take(st, Dec(id), Dec(p), Dec(q), Dec(age))
    end
    CatchUp(st)
end

local function OnCompactData(sender, data)
    local st = ins[sender]
    if not (st and st.dense) or type(data) ~= "string" then return end
    Heard(st)
    local nums = Z.Unpack(data)
    if not nums then
        -- this way changes characters: this transfer brings nothing, and from now on the old format is asked for
        ins[sender] = nil
        FT.db.shareOldFormat = true
        FT.Print(L["The exchange: the compact data came changed on the way. From now on the old format is asked for - press Exchange again."])
        return
    end
    local i, id = 1, 0
    while nums[i + 2] and st.got < st.count do
        local listed2, age = nums[i + 2], 0
        id = id + nums[i]
        local p = nums[i + 1]
        i = i + 3
        if listed2 % 2 == 1 then
            age = nums[i] or 0
            i = i + 1
        end
        Take(st, id, p, math.floor(listed2 / 2), age)
    end
    CatchUp(st)
end

-- a transfer over (its end heard, or silent too long): what came stays; all of it (or nearly) counts as a scan
-- of the market, and the next hourly ask waits for it
local function Finish(sender, ended)
    local st = ins[sender]
    if not st then return end
    ins[sender] = nil
    if st.taken == 0 then return end
    if ended or st.got >= st.count * 0.9 then
        FT.Hist.MarkScan("peer", st.t)
        FT.R().meta.lastPeerFrom = st.from
        if not FT.Hist.HasScan(st.t) then
            FT.Hist.LogScan({ t = st.t, items = st.got, value = st.value, source = "peer", summary = true })
        end
    end
    FT.Print(L["Received %s prices from %s (their scan: %s)."]:format(FT.Num(st.taken), st.from, FT.Ago(st.t)))
    FT.Fire("FT_SCAN_DONE", "peer")
    -- (Update 123) passed on: the Wolf users we know hear of it from us too
    if ended or st.got >= st.count * 0.9 then C_Timer.After(2 + math.random() * 3, function() X.Announce(st.t, st.got) end) end
end

-- Exchange pressed while it runs: it stops. Asking ends; what came in stays (it's in the history), the rest of
-- that transfer is let go; sending ends (those taking it keep the part that came, never counted as a whole scan,
-- once they hear nothing more). Said in chat.
function X.Stop()
    local said
    for sender, st in pairs(ins) do
        ins[sender] = nil
        if st.taken > 0 then
            FT.Fire("FT_SCAN_DONE", "peer")
            said = L["Exchange stopped: %s prices from %s kept."]:format(FT.Num(st.taken), st.from)
        end
    end
    if out then
        StopSending()
        said = said or L["Exchange stopped: no more of your prices are sent."]
    end
    if ask or offer then
        ask, offer = nil, nil
        NewRound()
    end
    FT.Print(said or L["Exchange stopped."])
end

-- another auction house: the exchange is of one (its key goes with every message; 1.1.1 knows only the faction's)
FT.On("FT_HOUSE_CHANGED", function()
    StopSending()
    offer, ask = nil, nil
    wipe(ins)
end)

---------------------------------------------------------------------------
-- (Update 123) A scan, told: to the guild, the group and the Wolf users we know - once a scan
---------------------------------------------------------------------------
local told = { t = 0, names = {}, guild = false } -- the last scan we told of, and who heard it by whisper
-- (Update 128, the Scan bar's count went 5, 6, 5, 6 over and over: whispers go out one a second and the offline ones
-- bounce back one by one) the count is said once every whisper has gone and had time to bounce; until then, sending
local BOUNCE_WAIT = 3
function X.Announced()
    if told.t == 0 then return nil end
    if told.doneAt and GetTime() < told.doneAt then return nil, told.guild, true end
    return Size(told.names), told.guild
end
function X.Announce(t, count)
    if not X.On() or FT.S.shareSend == false or not t or t <= 0 or t == told.t or not FT.houseKey then return false end
    if Fighting() then C_Timer.After(10, function() X.Announce(t, count) end) return false end
    told = { t = t, names = {}, guild = false }
    local fields = { "A", PROTO, FT.houseKey, Enc(ToWire(t)), Enc(math.min(count or 0, MAX_ITEMS)) }
    local inGuild = {}
    for _, channel in ipairs(Broadcasts()) do
        if Say(channel, unpack(fields)) and channel == "GUILD" then told.guild = true end
    end
    if told.guild then EachGuildMember(function(name) inGuild[Short(name)] = true end) end
    -- the rest by whisper: the ones heard from most lately first
    local list = {}
    for _, p in pairs(Peers()) do
        if type(p) == "table" and p.n and (not p.house or p.house == FT.houseKey) and not inGuild[p.n] and not IsMe(p.n) then
            list[#list + 1] = p
        end
    end
    table.sort(list, function(a, b) if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end return a.n < b.n end)
    local whispers = math.min(ANNOUNCE_MAX, #list)
    told.doneAt = GetTime() + math.max(0, whispers - WHISPER_BURST) * WHISPER_GAP + (whispers > 0 and BOUNCE_WAIT or 0)
    if whispers > 0 then C_Timer.After(told.doneAt - GetTime() + 0.1, function() FT.Fire("FT_SHARE_ANNOUNCED") end) end
    for i = 1, math.min(ANNOUNCE_MAX, #list) do
        local name = list[i].n
        C_Timer.After(i <= WHISPER_BURST and 0 or (i - WHISPER_BURST) * WHISPER_GAP, function()
            if told.t ~= t then return end
            if Say("W:" .. name, unpack(fields)) then
                told.names[name] = true
                FT.Fire("FT_SHARE_ANNOUNCED")
            end
        end)
    end
    Log("told of our scan of", FT.Ago(t), "- guild:", tostring(told.guild), "- whispers:", math.min(ANNOUNCE_MAX, #list))
    FT.Fire("FT_SHARE_ANNOUNCED")
    return true
end
-- "no such player": not told after all
function X.NotTold(name)
    if told.names[name] then
        told.names[name] = nil
        FT.Fire("FT_SHARE_ANNOUNCED")
    end
end

-- someone tells of a scan: fresher than ours, we ask them (and whoever else is on that channel) at once
function X.OnAnnounce(channel, sender, house, tWire, countText)
    if not X.On() or house ~= FT.houseKey or IsMe(sender) then return end
    local w = Dec(tWire)
    if not w then return end
    local t = math.min(FromWire(w), time())
    Log(Short(sender), "tells of a scan of", FT.Ago(t), "on", channel, "-", Dec(countText) or 0, "items")
    if not Fresh(t) or t < FT.Hist.MarketTime() + NEWER_BY then return end
    C_Timer.After(0.5 + math.random() * ANNOUNCE_JITTER, function()
        if ask or out or Receiving() or Fighting() or Scanning() then return end
        if t < FT.Hist.MarketTime() + NEWER_BY then return end -- (someone else's came first)
        ReadRoster()
        ask = { ways = { channel }, at = 0, manual = false, replies = {} }
        TryNextWay()
    end)
end

---------------------------------------------------------------------------
-- What's heard
---------------------------------------------------------------------------
-- the kinds that carry proto first, and what each does with the fields after it
local ASKED = {
    Q = function(channel, sender, f) OnAsk(channel, sender, f[3], f[4], f[5], f[7]) end,
    H = function(channel, sender, f) X.OnNames(sender, f[3], f[4]) end,
    A = function(channel, sender, f) X.OnAnnounce(channel, sender, f[3], f[4], f[5]) end,
    O = function(channel, sender, f) OnOffer(channel, sender, f[3], f[4], f[5]) end,
    N = function(channel, sender, f) OnNo(channel, sender, f[3], f[4], f[5], f[6]) end,
    P = function(channel, _, f) OnPick(channel, f[3], f[5], f[6]) end,
    B = function(channel, sender, f) OnBegin(channel, sender, f[3], f[4], f[5], false) end,
    C = function(channel, sender, f) OnBegin(channel, sender, f[3], f[4], f[5], true) end,
}
-- the transfer's own: no proto
local STREAM = {
    D = function(sender, f) OnPlainData(sender, f[3]) end,
    Z = function(sender, f) OnCompactData(sender, f[3]) end,
    K = function(sender) if ins[sender] then Heard(ins[sender]) end end,
    E = function(sender) Finish(sender, true) end,
}

-- our own test message came back: that way works (and the compact characters came as they went, or not)
local function TestEcho(channel, f)
    if not (test and f[1] == "T" and f[3] == test.token) then return end
    local key = channel == "WHISPER" and "W" or channel
    test.heard[key], test.chars[key] = true, f[4] == Z.ALL
end

FT.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    local lane = LANE_OF[prefix]
    if not lane or type(text) ~= "string" or not sender then return end
    local f = { strsplit("\t", text) }
    local kind = f[1]
    if lane > 1 and kind ~= "D" and kind ~= "Z" then return end
    if IsMe(sender) then return TestEcho(channel, f) end
    if kind == "T" then return end
    X.Met(sender)
    if channel == "WHISPER" then channel = "W:" .. Short(sender) end
    if channel == "CHANNEL" then channel = "C" end
    if STREAM[kind] then return STREAM[kind](sender, f) end
    Log("heard", kind, "from", Short(sender), "on", channel)
    -- a newer exchange than ours: not understood
    if f[2] ~= PROTO then return end
    if ASKED[kind] then ASKED[kind](channel, sender, f) end
end)

---------------------------------------------------------------------------
-- /wolf share test: which ways the game carries our hidden messages here
---------------------------------------------------------------------------
local function WayName(key)
    if key == "GUILD" then return L["guild"] end
    if key == "C" then return L["the server's Wolf channel"] end
    if key == "W" then return L["whisper"] end
    return L["group"]
end

-- does the realm restrict addon messages: yes, no, unknown (the game's answer may be a value an addon can't
-- compare)
local function Restricted()
    local query = C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
    if type(query) ~= "function" then return L["unknown"] end
    local ok, said = pcall(function()
        local r = query()
        if r == true then return L["yes"] end
        if r == false then return L["no"] end
    end)
    return ok and said or L["unknown"]
end

local function TestResult(t, key)
    if t.heard[key] and t.chars[key] then
        FT.db.shareOldFormat = nil -- the compact data comes through: asked for again, should it have been given up
        return L["works"]
    end
    -- it came, but the compact data wouldn't come as it went: an exchange with 1.1.4 would bring nothing
    if t.heard[key] then return L["works, but some characters come changed: the compact exchange can't go this way"] end
    if key == "W" and t.notFound then return L["the game found no player named %s"]:format(t.self) end
    return L["sent, but it didn't come back: this way seems not to work here"]
end

function X.Test()
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    FT.Print(L["Exchange test: which ways the game carries Wolf's hidden messages (the realm restricts addon messages: %s)..."]:format(Restricted()))
    LearnMyName()
    local t = { token = tostring(math.random(100000, 999999)), sent = {}, heard = {}, chars = {}, self = MyName() }
    test = t
    local ways = Broadcasts()
    ways[#ways + 1] = "W:" .. t.self
    for _, channel in ipairs(ways) do
        local key = IsWhisper(channel) and "W" or channel
        local ok, code = Say(channel, "T", PROTO, t.token, Z.ALL)
        if ok then
            t.sent[#t.sent + 1] = key
        else
            FT.Print("  " .. WayName(key) .. ": " .. L["the game refused to send it (code %s)"]:format(tostring(code)))
        end
    end
    C_Timer.After(3, function()
        if test ~= t then return end
        test = nil
        for _, key in ipairs(t.sent) do
            local way = WayName(key) .. (key == "W" and (" (" .. t.self .. ")") or "")
            FT.Print("  " .. way .. ": " .. TestResult(t, key))
        end
    end)
end

-- The game answers a whisper to nobody with "No player named X": for our hidden whispers, that goes to debug,
-- not to your chat
local NOT_FOUND
if type(ERR_CHAT_PLAYER_NOT_FOUND_S) == "string" then
    local literal = ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")
    NOT_FOUND = "^" .. literal:gsub("%%%%s", "(.+)") .. "$"
end

local function HideNotFound(_, _, msg)
    -- (Update 111: a secret message can't be read - let it through as it is)
    if not NOT_FOUND or type(msg) ~= "string" or FT.Secret(msg) then return false end
    local name = msg:match(NOT_FOUND)
    local at = name and whisperedAt[name]
    if not at or GetTime() - at > 10 then return false end
    if test and test.self == name then test.notFound = true end
    X.NotTold(name)
    Log("whisper to", name, "- the game says there is no such player")
    return true
end

---------------------------------------------------------------------------
-- By itself: prices older than an hour, at most once an hour
---------------------------------------------------------------------------
local function AskByItself()
    if not X.On() or X.noAuto or FT.S.shareAsk == false or ask or out or Receiving() or Fighting() or Scanning() then return end
    local now = time()
    if now - FT.Hist.MarketTime() < AUTO_EVERY or now - lastAuto < AUTO_EVERY then return end
    if #Broadcasts() == 0 and not next(Peers()) then return end
    lastAuto = now
    X.Ask(false)
end

-- our own scan of the whole market done: what's coming in that isn't fresher stops, and asking by itself ends -
-- the prices just read are the freshest there are
FT.On("FT_SCAN_DONE", function(kind)
    if kind == "peer" then return end
    -- (Update 123) a whole-house scan of ours: every Wolf user we can reach hears of it
    if kind == "full" then C_Timer.After(1, function() X.Announce(FT.Hist.OwnMarketTime(), FT.db and FT.db.lastFullCount) end) end
    local mine = FT.Hist.MarketTime()
    for sender, st in pairs(ins) do
        if st.t < mine + NEWER_BY then
            ins[sender] = nil
            Log("receiving from", st.from, "ended - our own scan is fresher")
            if st.taken > 0 then FT.Fire("FT_PRICES_CHANGED", "peer") end
        end
    end
    if ask and not ask.manual then
        ask = nil
        NewRound()
    end
end)

local function EndSilent()
    for sender, st in pairs(ins) do
        if GetTime() - st.lastAt > IDLE_TIMEOUT then Finish(sender, false) end
    end
end

FT.On("FT_LOGIN", function()
    local register = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix
    if not register then return end
    for _, prefix in ipairs(LANE_PREFIX) do pcall(register, prefix) end
end)

-- the guild roster came: our own name as chat writes it, again
FT.On("GUILD_ROSTER_UPDATE", function() FT.Debounce("shareMe", 2, LearnMyName) end)

FT.On("FT_READY", function()
    -- Wolf users not heard from in a long time are forgotten
    local peers, since = Peers(), time() - PEER_DAYS * 86400
    for key, p in pairs(peers) do
        if type(p) ~= "table" or (p.t or 0) < since then peers[key] = nil end
    end
    ReadRoster()
    local addFilter = ChatFrame_AddMessageEventFilter or (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter)
    if addFilter then pcall(addFilter, "CHAT_MSG_SYSTEM", HideNotFound) end
    C_Timer.After(40, AskByItself)
    FT.Ticker(60, AskByItself)
    FT.Ticker(5, EndSilent)
end)
