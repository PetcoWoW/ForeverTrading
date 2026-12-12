-- Wolf: the Wolf network (v0.42). Wolf users in your guild and group share, in small hidden addon messages, beside
-- the full-scan exchange (Share.lua):
--   L  live prices: after your own scan, the prices that changed (not the whole scan) - others take them at once,
--      no /reload
--   F  farm rates: what your farm log saw per mob (corpses, items) - pooled into Forever's real drops
--   S  sale prices: what sold of yours (the auction house mail) - "Wolf users sold N lately at ~X"
--   G  deal calls: a watchlist deal you found at the auction house - one chat line for the others
--   V  recipe merchants (v0.43): a vendor selling a recipe, where it stands - the craft window says it
--   O  nodes and chests (v0.50): which one gave what - with F, Wolf's own Forever loot table
-- The junk guard: a price far from what we know (3x or more either way) is held until a second user agrees (within
-- 10%, inside two hours); anything 50x off is dropped. Only guild and group: Forever refuses addon messages in chat
-- channels. Nothing is sent in a fight; at most a message a second, queued.
local ADDON, FT = ...
local L = FT.L

local N = {}
FT.Net = N

local PREFIX = "WOLFNET1"
local PROTO = "1"
local SEND_EVERY = 1.2
local MSG_MAX = 236          -- (and the version, a few more)
local MAX_LIVE = 400          -- prices in one round of live updates
local CHANGED = 0.03          -- a price counts as changed from 3% on
local OUTLIER = 3             -- 3x either way of what we know: held until a second user agrees
local DROP = 50               -- 50x: dropped
local AGREE = 0.10
local AGREE_WITHIN = 2 * 3600
local FARM_EVERY = 30 * 60
local DEAL_GAP = 30 * 60      -- the same item's deal said again at most this often
local DEALS_AN_HOUR = 6
local QUEUE_MAX = 300         -- (Update 132) messages waiting to go, at most

local queue = {}
local bestOf = {} -- (v0.51) the pooled loot's index: "F" / "O" -> item -> { key, per, c } (Index below)
local pending = {} -- id -> { p, from, t } a price waiting for a second user
local heardDeal, dealsHour, dealsHourAt = {}, 0, 0

-- (Update 109) under the one switch, Share prices
local function On() return FT.S and FT.S.net ~= false and FT.S.sharePrices ~= false end
local function Enc(n) return FT.Hist.Enc(math.floor(n + 0.5)) end
local function Dec(s) return FT.Hist.Dec(s) end
-- times go over the wire as server time: clocks differ
local function Skew() return (GetServerTime and GetServerTime() or time()) - time() end
local function Wire(t) return t + Skew() end
local function Local(w) return w - Skew() end
local function Short(name) return name and (name:gsub("%-.*$", "")) or "?" end
local function IsMe(sender)
    local me = UnitName and UnitName("player")
    return me and Short(sender) == me
end
local function Fighting() return InCombatLockdown and InCombatLockdown() end

---------------------------------------------------------------------------
-- (Update 132) The realm's Wolf channel: every Wolf on this server joins one unlisted channel with a password,
-- hidden from every chat window (its notices filtered out), so the network reaches every Wolf user on the server and
-- side, not only your guild and group (Jay checked in game that Forever carries addon messages in a custom channel).
-- A name that can't be joined moves us to the next; every 10 minutes one on a later name tries the first again, so
-- the network comes back together. Settings > Exchange "Share with every Wolf on the server" turns it off (guild and
-- group only, as before). Nothing is shown or said in chat, ever.
---------------------------------------------------------------------------
local CHAN_NAMES = { "WolfPackNetA", "WolfPackNetB", "WolfPackNetC" }
local CHAN_PASS = "howl131"
local chan = { index = 0, name = nil, id = nil, tries = 0, failed = nil }
N.chan = chan
local function RealmOn() return On() and FT.S.netRealm ~= false end
local function OurChannel(name)
    if type(name) ~= "string" or (FT.Secret and FT.Secret(name)) then return false end
    return name:find("WolfPackNet", 1, true) ~= nil
end
N.OurChannel = OurChannel
local function HideChannel(name)
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local frame = _G["ChatFrame" .. i]
        if frame and ChatFrame_RemoveChannel then pcall(ChatFrame_RemoveChannel, frame, name) end
    end
end
local filtered
local function Filter(_, _, _, _, _, channelString, _, _, _, _, baseName)
    return OurChannel(baseName) or OurChannel(channelString)
end
local function LiveID(name)
    if not (name and GetChannelName) then return nil end
    local ok, id = pcall(GetChannelName, name)
    return ok and type(id) == "number" and id > 0 and id or nil
end
function N.ChanID()
    if not RealmOn() then return nil end
    if chan.id and LiveID(chan.name) ~= chan.id then chan.id = nil end
    return chan.id
end
function N.JoinChannel()
    if not RealmOn() or chan.failed or chan.id then return end
    if not filtered and ChatFrame_AddMessageEventFilter then
        filtered = true
        for _, ev in ipairs({ "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHAT_MSG_CHANNEL", "CHAT_MSG_CHANNEL_JOIN",
            "CHAT_MSG_CHANNEL_LEAVE" }) do pcall(ChatFrame_AddMessageEventFilter, ev, Filter) end
    end
    chan.index = chan.index + 1
    local name = CHAN_NAMES[chan.index]
    if not name then chan.failed = true return end
    chan.name, chan.tries = name, chan.tries + 1
    local join = JoinTemporaryChannel or JoinChannelByName
    if join then pcall(join, name, CHAN_PASS) end
    C_Timer.After(3 * chan.tries, function()
        if chan.name ~= name then return end
        chan.id = LiveID(name)
        if chan.id then
            chan.tries = 0
            HideChannel(name)
            FT.Fire("FT_NET_CHANNEL")
        elseif chan.tries < 3 then
            chan.index = chan.index - 1 -- (a slow login: the same name again)
            N.JoinChannel()
        else
            chan.tries = 0
            N.JoinChannel() -- (taken: the next name)
        end
    end)
end
function N.LeaveChannel()
    if chan.name and LeaveChannelByName then pcall(LeaveChannelByName, chan.name) end
    chan.index, chan.name, chan.id, chan.tries, chan.failed = 0, nil, nil, 0, nil
end
FT.On("FT_READY", function()
    C_Timer.After(15, N.JoinChannel)
    -- on a later name, or out of it: back to the first now and then
    FT.Ticker(600, function()
        if not RealmOn() then if chan.name then N.LeaveChannel() end return end
        if not N.ChanID() or chan.index > 1 then N.LeaveChannel(); N.JoinChannel() end
    end)
end)
FT.On("FT_SETTINGS_CHANGED", function()
    if RealmOn() and not chan.name then N.JoinChannel() elseif not RealmOn() and chan.name then N.LeaveChannel() end
end)

-- where a message goes: the realm's channel when we're in it (it reaches the guild and group too); else the guild,
-- then the group. Each entry: { chatType, target }
local function Channels()
    local out = {}
    local id = N.ChanID()
    if id then out[1] = { "CHANNEL", id } return out end
    if IsInGuild and IsInGuild() then out[#out + 1] = { "GUILD" } end
    if IsInRaid and IsInRaid() then out[#out + 1] = { "RAID" } elseif IsInGroup and IsInGroup() then out[#out + 1] = { "PARTY" } end
    return out
end
N.Channels = Channels
-- (dungeons, battlegrounds, raids: the channel waits, as in a fight)
local function Held()
    if InCombatLockdown and InCombatLockdown() then return true end
    local inInst, kind = false, nil
    if IsInInstance then inInst, kind = IsInInstance() end
    return inInst and kind ~= "none" and kind ~= nil
end

-- v0.50: every message ends with the sender's Wolf version ("v0.50"): a newer one heard means one chat line
-- (FT.Ver.Heard). Older Wolfs read the fields they know and leave the rest.
local function VerTag()
    local a, b = tostring(FT.VERSION or ""):match("^v?(%d+)%.(%d+)")
    return a and ("v" .. a .. "." .. b) or nil
end
N.VerTag = VerTag

local function Push(...)
    if not On() then return end
    local parts = { ... }
    local tag = VerTag()
    if tag then parts[#parts + 1] = tag end
    local text = table.concat(parts, "\t")
    if #text > 250 then return end
    for _, ch in ipairs(Channels()) do queue[#queue + 1] = { ch[1], text, ch[2] } end
    -- (a busy realm: the oldest go first, the queue never grows past QUEUE_MAX)
    while #queue > QUEUE_MAX do table.remove(queue, 1) end
end

-- (Update 132, Midas's lesson) every send is checked: one the game refused or throttled goes back to the front of the
-- queue and the pump waits, 2 seconds, then 4, 8 and at most 16, until one goes through again - so a busy channel
-- never shows the game's "messages limited" error and nothing is lost to it
local pause = { until_ = 0, wait = 0 }
N.pause = pause
local function Sent(ok, res)
    if not ok or res == false then return false end
    local success = Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success or 0
    return not (type(res) == "number" and res ~= success)
end
local function Pump()
    if #queue == 0 or Fighting() or Held() or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if GetTime() < pause.until_ then return end
    local m = table.remove(queue, 1)
    -- (a channel left since it was queued: the guild instead)
    if m[1] == "CHANNEL" and not N.ChanID() then
        if IsInGuild and IsInGuild() then m[1], m[3] = "GUILD", nil else return end
    end
    if Sent(pcall(C_ChatInfo.SendAddonMessage, PREFIX, m[2], m[1], m[3])) then
        pause.wait = 0
        return
    end
    m.tries = (m.tries or 0) + 1
    if m.tries <= 4 then table.insert(queue, 1, m) end
    pause.wait = math.min(16, math.max(2, pause.wait * 2))
    pause.until_ = GetTime() + pause.wait
end
N.Pump = Pump

-- what's in the queue (for the Settings line and the tests)
function N.Queued() return #queue end

---------------------------------------------------------------------------
-- The junk guard
---------------------------------------------------------------------------
-- "take": use it now; "hold": far off, waiting for a second user; "drop"
local function Guard(id, p, from, t)
    local own = FT.Price(id)
    local s = FT.An and FT.An.Stats(id)
    local known = (s and (s.fair or s.avg)) or own
    if not known or known <= 0 then return "take" end
    local r = p / known
    if r > DROP or r < 1 / DROP then return "drop" end
    if r < OUTLIER and r > 1 / OUTLIER then return "take" end
    local w = pending[id]
    if w and Short(w.from) ~= Short(from) and math.abs(w.p - p) <= AGREE * math.max(w.p, p) and math.abs(w.t - t) <= AGREE_WITHIN then
        pending[id] = nil
        return "take", (w.p + p) / 2
    end
    pending[id] = { p = p, from = from, t = t }
    return "hold"
end
N.Guard = Guard

---------------------------------------------------------------------------
-- L: live prices
---------------------------------------------------------------------------
local function SentDB()
    FT.db.netSent = FT.db.netSent or {}
    local k = FT.houseKey or "?"
    FT.db.netSent[k] = FT.db.netSent[k] or {}
    return FT.db.netSent[k]
end

-- the prices of our scan that changed since we last said them: the busiest first, MAX_LIVE at most
function N.Changed()
    local rows = FT.Market.Rows() or {}
    local sent = SentDB()
    local out = {}
    for _, r in ipairs(rows) do
        if r.id and r.price and r.price > 0 then
            local was = sent[r.id]
            if not was or math.abs(r.price - was) > was * CHANGED then out[#out + 1] = r end
        end
    end
    table.sort(out, function(a, b) return (a.price * (a.qty or 1)) > (b.price * (b.qty or 1)) end)
    while #out > MAX_LIVE do table.remove(out) end
    return out
end

function N.SendLive(t)
    if not On() or #Channels() == 0 then return 0 end
    local list = N.Changed()
    if #list == 0 then return 0 end
    local sent = SentDB()
    local head = { "L", PROTO, FT.houseKey or "?", Enc(Wire(t or time())) }
    local parts, len, n = {}, 0, 0
    local function Flush()
        if #parts == 0 then return end
        local h = table.concat(head, "\t")
        Push(h, table.concat(parts, ";"))
        parts, len = {}, 0
    end
    local base = #table.concat(head, "\t") + 1
    for _, r in ipairs(list) do
        local rec = Enc(r.id) .. "," .. Enc(r.price)
        if base + len + #rec + 1 > MSG_MAX then Flush() end
        parts[#parts + 1] = rec
        len = len + #rec + 1
        sent[r.id] = r.price
        n = n + 1
    end
    Flush()
    return n
end

local function OnLive(sender, side, tWire, payload)
    if side ~= FT.houseKey or type(payload) ~= "string" then return end
    local t = math.min(Local(Dec(tWire) or 0), time())
    if time() - t > 3 * 3600 then return end
    local took = 0
    for rec in payload:gmatch("[^;]+") do
        local a, b = rec:match("^(%w+),(%w+)$")
        local id, p = Dec(a), Dec(b)
        if id and p and id > 0 and p > 0 and p < 1e10 then
            local verdict, agreed = Guard(id, p, sender, t)
            if verdict == "take" then
                FT.Hist.Observe(id, agreed or p, nil, nil, t, "peer")
                took = took + 1
            end
        end
    end
    if took > 0 then
        N.lastLive = { from = Short(sender), n = took, t = t }
        FT.Debounce("netLive", 2, function() FT.Fire("FT_PRICES_CHANGED", "peer") end)
    end
end

-- (Update 132, Midas's lesson: what the auction house shows you is a price) every price you see at the auction
-- house - your own searches, Wolf's, another addon's - goes to the other Wolfs on the server too: gathered, then
-- said at most once every LIVE_EVERY seconds, LIVE_BATCH prices a message, only when it moved CHANGED or more
-- since we last said it (or wasn't said for half an hour). With a hundred Wolfs searching, everyone's prices are
-- minutes old, and nobody scans more for it.
local LIVE_EVERY, LIVE_BATCH, LIVE_SAY_AGAIN = 30, 10, 1800
local seen, seenN = {}, 0
local saidAt = {}
local LIVE_SOURCES = { search = true, live = true, mine = true, snipe = true, auctionator = true }
function N.Seen(id, p, t, source)
    if not (LIVE_SOURCES[source] and id and p and p > 0) then return end
    if not seen[id] then seenN = seenN + 1 end
    seen[id] = { p = p, t = t or time() }
end
function N.SendSeen()
    if seenN == 0 or not On() or #Channels() == 0 then return 0 end
    local sent = SentDB()
    local list = {}
    for id, x in pairs(seen) do
        local was = sent[id]
        if not was or math.abs(x.p - was) > was * CHANGED or time() - (saidAt[id] or 0) > LIVE_SAY_AGAIN then
            list[#list + 1] = { id = id, p = x.p, t = x.t }
        end
    end
    wipe(seen); seenN = 0
    if #list == 0 then return 0 end
    table.sort(list, function(a, b) return a.t > b.t end)
    local n = 0
    for i = 1, #list, LIVE_BATCH do
        local parts = {}
        local tNew = 0
        for k = i, math.min(#list, i + LIVE_BATCH - 1) do
            local r = list[k]
            parts[#parts + 1] = Enc(r.id) .. "," .. Enc(r.p)
            sent[r.id], saidAt[r.id] = r.p, time()
            if r.t > tNew then tNew = r.t end
            n = n + 1
        end
        Push("L", PROTO, FT.houseKey or "?", Enc(Wire(tNew)), table.concat(parts, ";"))
        if n >= LIVE_BATCH * 3 then break end -- (the rest waits for the next round)
    end
    return n
end

-- (Update 132) W: the news. A story the news watcher found (Wowhead, every 10 minutes) reaches a Wolf with its hourly
-- price file; that Wolf passes it on - its headline, day and the groups it touches - so Wolfs without the hourly file
-- (CurseForge's) see it too. Once a story per session; stories heard are kept 7 days, 30 at most. The full story (its
-- link) comes with the next price file.
local NEWS_KEEP, NEWS_MAX = 7 * 86400, 30
local told = {}
function N.SendNews()
    if not On() or #Channels() == 0 or not (FT.Intel and FT.Intel.Entries) then return 0 end
    local n, today = 0, FT.Day()
    for _, e in ipairs(FT.Intel.Entries()) do
        local day = FT.Intel.DayOf and FT.Intel.DayOf(e.seen)
        if e.from == "feed" and e.src == "wowhead" and day and day >= today - 1 and not told[e.id] and type(e.id) == "string" and #e.id <= 40 then
            told[e.id] = true
            local groups = {}
            for _, g in ipairs(type(e.groups) == "table" and e.groups or {}) do if tonumber(g) then groups[#groups + 1] = Enc(g) end end
            local title = tostring(e.title or e.text or ""):gsub("[\t\n]", " "):sub(1, 140)
            Push("W", PROTO, e.id, e.seen or "", table.concat(groups, ","), title)
            n = n + 1
            if n >= 5 then break end
        end
    end
    return n
end
local function OnNews(sender, id, seen, groupsText, title)
    if type(id) ~= "string" or not id:match("^[a-z0-9][a-z0-9-]*$") or #id > 40 then return end
    if type(title) ~= "string" or title == "" or type(seen) ~= "string" or not seen:match("^%d%d%d%d%-%d%d%-%d%d$") then return end
    FT.db.netNews = FT.db.netNews or {}
    local store = FT.db.netNews
    if store[id] then return end
    local groups = {}
    for g in tostring(groupsText or ""):gmatch("[^,]+") do local v = Dec(g) if v then groups[#groups + 1] = v end end
    store[id] = { id = id, kind = "rule", src = "wowhead", seen = seen, text = title:sub(1, 140), groups = groups, scope = "all", strength = 2, heard = time() }
    told[id] = true -- (heard: not said again by us)
    local list = {}
    for k, e in pairs(store) do
        if time() - (e.heard or 0) > NEWS_KEEP then store[k] = nil else list[#list + 1] = e end
    end
    if #list > NEWS_MAX then
        table.sort(list, function(a, b) return (a.heard or 0) < (b.heard or 0) end)
        for i = 1, #list - NEWS_MAX do store[list[i].id] = nil end
    end
    if FT.Intel and FT.Intel.Changed then FT.Debounce("netNews", 3, FT.Intel.Changed) end
end
function N.NewsEntries()
    local out = {}
    for _, e in pairs(FT.db and FT.db.netNews or {}) do out[#out + 1] = e end
    return out
end
FT.On("FT_INTEL_CHANGED", function() FT.Debounce("netNewsSend", 30, function() pcall(N.SendNews) end) end)

-- the Wolfs heard on the server this last hour (Today's "N Wolfs on your server"), you counted
local heard = {}
function N.Heard(sender) if sender then heard[Short(sender)] = time() end end
function N.WolfsHere()
    local n, now = 1, time()
    for k, t in pairs(heard) do if now - t <= 3600 then n = n + 1 else heard[k] = nil end end
    return n
end

-- our own scan done: say what changed (a few seconds after, the market list first)
FT.On("FT_SCAN_DONE", function(kind)
    if kind == "peer" or not On() then return end
    C_Timer.After(5, function() N.SendLive(time()) end)
end)

---------------------------------------------------------------------------
-- F: farm rates - per mob, what our farm log saw
---------------------------------------------------------------------------
function N.SendFarm(force)
    if not On() or #Channels() == 0 then return 0 end
    local mobs = FT.db.farm and FT.db.farm.mobs or {}
    FT.db.netFarmSent = FT.db.netFarmSent or {}
    local n = 0
    for npc, m in pairs(mobs) do
        if (m.c or 0) >= 5 and (force or FT.db.netFarmSent[npc] ~= m.c) then
            local items = {}
            for id, got in pairs(m.items or {}) do
                items[#items + 1] = Enc(id) .. ":" .. Enc(got)
                if #items >= 12 then break end
            end
            if #items > 0 then
                local name = (m.n or "?"):gsub("[\t;:,]", " "):sub(1, 30)
                Push("F", PROTO, Enc(tonumber(npc) or 0), name, Enc(m.c), table.concat(items, ","))
                FT.db.netFarmSent[npc] = m.c
                n = n + 1
                if n >= 20 then break end
            end
        end
    end
    return n
end

-- O (v0.50): the same for nodes and chests - which one gave what, so Forever's new things find their source
function N.SendObjects(force)
    if not On() or #Channels() == 0 then return 0 end
    local objs = FT.db.farm and FT.db.farm.objs or {}
    FT.db.netObjSent = FT.db.netObjSent or {}
    local n = 0
    for obj, o in pairs(objs) do
        if (o.c or 0) >= 3 and (force or FT.db.netObjSent[obj] ~= o.c) then
            local items = {}
            for id, got in pairs(o.items or {}) do
                items[#items + 1] = Enc(id) .. ":" .. Enc(got)
                if #items >= 12 then break end
            end
            if #items > 0 then
                local zone = (o.z or "?"):gsub("[\t;:,]", " "):sub(1, 30)
                Push("O", PROTO, Enc(tonumber(obj) or 0), zone, Enc(o.c), table.concat(items, ","))
                FT.db.netObjSent[obj] = o.c
                n = n + 1
                if n >= 20 then break end
            end
        end
    end
    return n
end

local function OnObjects(sender, objText, zone, cText, itemsText)
    local obj, c = Dec(objText), Dec(cText)
    if not (obj and c and c > 0 and c < 1e6 and type(itemsText) == "string") then return end
    FT.db.netObj = FT.db.netObj or {}
    local o = FT.db.netObj[obj] or { by = {} }
    o.z = zone
    local items = {}
    for a, b in itemsText:gmatch("(%w+):(%w+)") do
        local id, got = Dec(a), Dec(b)
        if id and got and got >= 0 and got <= c * 20 then items[id] = got end
    end
    o.by[Short(sender)] = { c = c, items = items, t = time() }
    FT.db.netObj[obj] = o
    bestOf.O = nil
end

-- (v0.51) the pooled loot, kept light: what a Wolf user said more than 60 days ago goes, and an index item -> the
-- best mob / node is made once (again when something new is heard), not a walk through all of it per item
local OLD = 60 * 86400
local function PruneBy(t)
    local now = time()
    for key, m in pairs(t or {}) do
        local any = false
        for who, b in pairs(m.by or {}) do
            if (b.t or 0) < now - OLD then m.by[who] = nil else any = true end
        end
        if not any then t[key] = nil end
    end
end
local function Index(kind)
    if bestOf[kind] then return bestOf[kind] end
    local t = FT.db and (kind == "F" and FT.db.netFarm or FT.db.netObj) or {}
    local sums = {}
    for key, m in pairs(t) do
        local per = {}
        for _, b in pairs(m.by or {}) do
            for id, got in pairs(b.items or {}) do
                local x = per[id] or { c = 0, got = 0 }
                x.c, x.got = x.c + (b.c or 0), x.got + got
                per[id] = x
            end
        end
        for id, x in pairs(per) do
            if x.c >= 10 and x.got > 0 then
                local cur = sums[id]
                if not cur or x.got / x.c > cur.per then sums[id] = { key = key, per = x.got / x.c, c = x.c } end
            end
        end
    end
    bestOf[kind] = sums
    return sums
end
N.PruneBy = PruneBy
FT.On("FT_READY", function()
    if FT.db then PruneBy(FT.db.netFarm); PruneBy(FT.db.netObj) end
    -- sales heard: a month at most
    local now = time()
    for id, list in pairs(FT.db and FT.db.netSales or {}) do
        for i = #list, 1, -1 do if (list[i].t or 0) < now - 30 * 86400 then table.remove(list, i) end end
        if #list == 0 then FT.db.netSales[id] = nil end
    end
end)

-- the best node or chest for an item, pooled: "Wolf users: <node> 0.12 a node (340 nodes) · <zone>"
function N.LootText(id)
    local x = Index("O")[id]
    if not x then return nil end
    local best, bestPer, bestC, bestObj = FT.db.netObj[x.key], x.per, x.c, x.key
    if not best then return nil end
    local name = FT.SRC_O and FT.SRC_O[bestObj] and FT.SRC_O[bestObj]:match("^([^|]*)") or L["a node"]
    return FT.C("text", name) .. FT.C("dim", "  ·  " .. string.format(L["Wolf users: %s a node (%s nodes)"], string.format("%.2f", bestPer), FT.Num(bestC))
        .. (best.z and ("  ·  " .. best.z) or ""))
end

local function OnFarm(sender, npcText, name, cText, itemsText)
    local npc, c = Dec(npcText), Dec(cText)
    if not (npc and c and c > 0 and c < 1e6 and type(itemsText) == "string") then return end
    FT.db.netFarm = FT.db.netFarm or {}
    local m = FT.db.netFarm[npc] or { by = {} }
    m.n = name
    local items = {}
    for a, b in itemsText:gmatch("(%w+):(%w+)") do
        local id, got = Dec(a), Dec(b)
        -- a drop rate over 20 a corpse is a mistake
        if id and got and got >= 0 and got <= c * 20 then items[id] = got end
    end
    m.by[Short(sender)] = { c = c, items = items, t = time() }
    FT.db.netFarm[npc] = m
    bestOf.F = nil
end

-- the best mob for an item, pooled over every Wolf user heard: "Wolf users: <mob> 0.35 a corpse (120 corpses)"
function N.FarmText(id)
    local x = Index("F")[id]
    if not x then return nil end
    local best, bestPer, bestC = FT.db.netFarm[x.key], x.per, x.c
    if not best then return nil end
    return FT.C("text", best.n or "?") .. FT.C("dim", "  ·  " .. string.format(L["Wolf users: %s a corpse (%s corpses)"], string.format("%.2f", bestPer), FT.Num(bestC)))
end

---------------------------------------------------------------------------
-- S: sale prices
---------------------------------------------------------------------------
function N.Sold(id, unit, qty, t)
    if not (id and unit and unit > 0) then return end
    Push("S", PROTO, FT.houseKey or "?", Enc(id), Enc(unit), Enc(qty or 1), Enc(Wire(t or time())))
end

local function OnSold(sender, side, a, b, c, d)
    if side ~= FT.houseKey then return end
    local id, unit, qty, w = Dec(a), Dec(b), Dec(c), Dec(d)
    if not (id and unit and unit > 0 and qty and qty > 0 and w) then return end
    if Guard(id, unit, sender, Local(w)) == "drop" then return end
    FT.db.netSales = FT.db.netSales or {}
    local list = FT.db.netSales[id] or {}
    list[#list + 1] = { u = unit, q = qty, t = Local(w), by = Short(sender) }
    while #list > 20 do table.remove(list, 1) end
    FT.db.netSales[id] = list
end

-- "Wolf users sold 12 in the last week at ~38g" (nil: none heard)
function N.SoldText(id)
    local list = FT.db and FT.db.netSales and FT.db.netSales[id]
    if not list then return nil end
    local q, v, from = 0, 0, time() - 7 * 86400
    for _, x in ipairs(list) do
        if x.t >= from then q, v = q + x.q, v + x.u * x.q end
    end
    if q == 0 then return nil end
    return string.format(L["Wolf users sold %s this week at %s"], FT.Num(q), FT.Money(math.floor(v / q), "short"))
end

-- our sales, from the journal (the auction house mail)
if FT.Journal and FT.Journal.Add then
    local realAdd = FT.Journal.Add
    FT.Journal.Add = function(k, itemID, qty, value, fee, t)
        realAdd(k, itemID, qty, value, fee, t)
        if k == "S" and itemID and (qty or 0) > 0 and (value or 0) > 0 then N.Sold(itemID, value / qty, qty, t) end
    end
end

---------------------------------------------------------------------------
-- G: deal calls
---------------------------------------------------------------------------
function N.Deal(id, price, under)
    if not (id and price) then return end
    Push("G", PROTO, FT.houseKey or "?", Enc(id), Enc(price), Enc(math.floor(math.abs(under or 0) * 100)))
end

local function OnDeal(sender, side, a, b, c)
    if side ~= FT.houseKey or FT.S.netDeals == false then return end
    local id, price, pct = Dec(a), Dec(b), Dec(c)
    if not (id and price and pct) or pct < 10 or pct > 95 then return end
    if heardDeal[id] and time() - heardDeal[id] < DEAL_GAP then return end
    if time() - dealsHourAt > 3600 then dealsHour, dealsHourAt = 0, time() end
    if dealsHour >= DEALS_AN_HOUR then return end
    heardDeal[id] = time()
    dealsHour = dealsHour + 1
    FT.Print(FT.C("accent", string.format(L["Wolf · %s"], Short(sender))) .. "  " .. string.format(L["%s listed at %s, %d%% under usual"],
        FT.ItemText(id), FT.Money(price, "short"), pct))
end

---------------------------------------------------------------------------
-- V: a merchant that sells a recipe (v0.43)
---------------------------------------------------------------------------
local function Clean(t) return (tostring(t or ""):gsub("[\t|]", " "):sub(1, 40)) end
function N.RecipeVendor(id, npc, zone, price, limited)
    if not (id and npc) then return end
    Push("V", PROTO, FT.houseKey or "?", Enc(id), Clean(npc), Clean(zone), Enc(price or 0), limited and "1" or "0")
end

local function OnVendor(sender, side, a, npc, zone, b, lim)
    local id = Dec(a)
    if not (id and npc and npc ~= "") then return end
    local _, _, _, _, _, classID = FT.GetItemInfoInstant(id)
    if classID and classID ~= 9 then return end
    FT.db.recipeVendors = FT.db.recipeVendors or {}
    if FT.db.recipeVendors[id] then return end -- your own sighting (or the first one heard) stays
    local price = Dec(b)
    FT.db.recipeVendors[id] = { n = Clean(npc), z = Clean(zone), p = (price and price > 0) and price or nil, l = lim == "1" or nil,
        t = time(), by = Short(sender) }
end

---------------------------------------------------------------------------
-- Messages
---------------------------------------------------------------------------
FT.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX or type(text) ~= "string" or not sender or IsMe(sender) or not On() then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "CHANNEL" then return end
    local kind, proto, a, b, c, d, e = strsplit("\t", text)
    if proto ~= PROTO then return end
    if FT.Share and FT.Share.Met then FT.Share.Met(sender) end
    N.Heard(sender)
    local ver = text:match("\t(v%d+%.%d+)$")
    if ver and FT.Ver and FT.Ver.Heard then FT.Ver.Heard(ver) end
    if kind == "L" then OnLive(sender, a, b, c)
    elseif kind == "F" then OnFarm(sender, a, b, c, d)
    elseif kind == "O" then OnObjects(sender, a, b, c, d)
    elseif kind == "S" then OnSold(sender, a, b, c, d, e)
    elseif kind == "G" then OnDeal(sender, a, b, c, d)
    elseif kind == "V" then OnVendor(sender, a, b, c, d, e, select(8, strsplit("\t", text)))
    elseif kind == "U" then N.OnUsage(sender, a, b)
    elseif kind == "W" then OnNews(sender, a, b, c, d)
    end
end)

---------------------------------------------------------------------------
-- (Update 69) Usage: how many times each page was opened, by day - no names kept, ever. Each Wolf sends the days
-- before today once (guild only); each one hears the others: per day, how many Wolfs (a hash of who, so one
-- person isn't counted twice) and the pages' totals. /wolf usage. Settings > Exchange > Share which pages I use.
---------------------------------------------------------------------------
local USAGE_KEEP = 14
local function UsageDB()
    local u = FT.db and FT.db.usage
    if type(u) ~= "table" then
        u = { mine = {}, guild = {}, sent = 0 }
        if FT.db then FT.db.usage = u end
    end
    u.mine, u.guild = u.mine or {}, u.guild or {}
    return u
end
local function Hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return string.format("%08x", h)
end
local function Prune(t, today)
    for d in pairs(t) do if tonumber(d) and tonumber(d) < today - USAGE_KEEP then t[d] = nil end end
end

function N.CountPage(key)
    if not (FT.db and key) then return end
    local u = UsageDB()
    local d = FT.Day()
    local day = u.mine[d]
    if not day then day = {}; u.mine[d] = day; Prune(u.mine, d); Prune(u.guild, d) end
    day[key] = (day[key] or 0) + 1
end

-- the finished days not sent yet, one message each (the busiest pages first, as many as fit)
function N.SendUsage()
    if not (FT.S and FT.S.shareUsage ~= false and On() and IsInGuild and IsInGuild()) then return end
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    local u = UsageDB()
    local today = FT.Day()
    for d, pages in pairs(u.mine) do
        if d < today and d > (u.sent or 0) then
            local list = {}
            for k, n in pairs(pages) do list[#list + 1] = { k, n } end
            table.sort(list, function(a, b) return a[2] > b[2] end)
            local bits, len = {}, 0
            for _, x in ipairs(list) do
                local s = Clean(x[1]):gsub("[,=]", "") .. "=" .. Enc(x[2])
                if len + #s > 180 then break end
                bits[#bits + 1] = s
                len = len + #s + 1
            end
            -- (to the guild only: a group of strangers isn't who reads it)
            queue[#queue + 1] = { "GUILD", table.concat({ "U", PROTO, Enc(d), table.concat(bits, ","), VerTag() or "" }, "\t") }
            u.sent = math.max(u.sent or 0, d)
        end
    end
end

function N.OnUsage(sender, dText, pagesText)
    if not (FT.db and type(pagesText) == "string") then return end
    local d = Dec(dText or "")
    if not d then return end
    local u = UsageDB()
    local g = u.guild[d]
    if not g then g = { who = {}, pages = {} }; u.guild[d] = g end
    local who = Hash(Short(sender))
    if g.who[who] then return end -- that one's day is counted already
    g.who[who] = true
    for k, v in pagesText:gmatch("([^,=]+)=([^,]+)") do
        local n = Dec(v)
        if n and n > 0 and n < 10000 then g.pages[k] = (g.pages[k] or 0) + n end
    end
end

-- /wolf usage: the guild's last 7 days (yours in)
function N.UsageReport()
    local u = UsageDB()
    local today = FT.Day()
    local pages, people, days = {}, {}, 0
    for d = today - 7, today - 1 do
        local g = u.guild[d]
        local mine = u.mine[d]
        if g or mine then days = days + 1 end
        if g then
            for h in pairs(g.who) do people[h] = true end
            for k, n in pairs(g.pages) do pages[k] = (pages[k] or 0) + n end
        end
        if mine then
            people.me = true
            for k, n in pairs(mine) do pages[k] = (pages[k] or 0) + n end
        end
    end
    local n = 0
    for _ in pairs(people) do n = n + 1 end
    local list = {}
    for k, v in pairs(pages) do list[#list + 1] = { k, v } end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    FT.Print(string.format(L["Wolf in your guild, the last 7 days: %d people (you too), pages opened:"], n))
    if #list == 0 then FT.Print(FT.C("dim", L["Nothing counted yet: the counts come in a day at a time."])) end
    for i = 1, math.min(#list, 20) do FT.Print("  " .. list[i][1] .. "  " .. FT.C("accent", FT.Num(list[i][2]))) end
end

FT.On("FT_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
end)

FT.On("FT_READY", function()
    FT.Ticker(SEND_EVERY, Pump)
    FT.Ticker(LIVE_EVERY, function() if not Fighting() and not Held() then N.SendSeen() end end)
    C_Timer.After(90, function() N.SendFarm(false); N.SendObjects(false) end)
    C_Timer.After(120, function() pcall(N.SendUsage) end)
    C_Timer.After(150, function() pcall(N.SendNews) end)
    FT.Ticker(FARM_EVERY, function() N.SendFarm(false); N.SendObjects(false) end)
end)
