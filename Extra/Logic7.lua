-- Wolf: a spare file (Update 76.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 80) Crew - the Wolf Pack since Update 82 (Extra\Logic16.lua: invites, the Wolfs you know): you and a friend who make things together (Jay's herbs, Sarge's alchemy). Each adds the other
-- (Settings > Basics > Crew, or /wolf crew add Name); then your Wolfs tell each other what you hold of crafting
-- materials (herbs, ore, cloth, leather, reagents: counts only, nothing else) by hidden whisper, the one message the
-- live Forever realms surely carry. Production counts the crew's share: "can make 340, 220 from Sarge's", says
-- what to mail, and how a batch splits (materials back at market value, then the profit as you set, 50/50 to start).
-- Paced: a message every 1.2 seconds at most, a member asked at most every 10 minutes, nothing in a fight.
-- Kept apart (with many players on Wolf): a crew member is a character with its realm (Sarge of your realm, never a
-- Sarge of another); your Wolf sends to and reads from only the names you added, so both of you must add each
-- other before anything moves; what they share counts only in Production (never your holdings, prices or the
-- network), and a share older than a week is dropped. (Update 88) What each of you can make goes too - the items your
-- recipes make, nothing else - so Mass craft and the cards show what your pack can craft.
local L = FT.L
local CR = {}
FT.Crew = CR

local PREFIX = "WOLFCREW"
local PROTO = "1"
local GAP = 1.2
local ASK_EVERY = 600
local MSG_MAX = 240
local MATERIAL_CLASS = { [5] = true, [7] = true } -- reagents, trade goods
local KEEP = 7 * 86400 -- a share this old is dropped
local KEEP_RECIPES = 30 * 86400 -- (Update 88) recipes change slowly: a month
local MAX_ITEMS, MAX_QTY = 3000, 1000000

local function Short(name) return name and (name:gsub("%-.*$", "")) or nil end

-- "Name-Realm", the way the game names a character across connected realms (yours when none is given)
local function MyRealm()
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if not r or r == "" then r = GetRealmName and GetRealmName() or "" end
    return (r:gsub("[%s%-]", ""))
end
local function Full(name)
    if not name or name == "" then return nil end
    local n, realm = name:match("^([^%-]+)%-(.+)$")
    n = n or name
    realm = realm and realm:gsub("[%s%-]", "") or MyRealm()
    -- (82.1) Forever names are "First Surname": each part capitalized the game's way (it was "First surname")
    n = n:gsub("%s+", " "):gsub("(%S)(%S*)", function(a, b) return a:upper() .. b:lower() end)
    return realm ~= "" and (n .. "-" .. realm) or n
end
CR.Full = Full
-- (82.1) a whisper wants "First Surname": on Forever whatever follows a "-" is read as the surname, so "-Realm" goes
CR.Short = Short
function CR.Me()
    local first, second = UnitName("player")
    if type(second) == "string" and second ~= "" then return Full(first .. " " .. second) end
    return Full(first)
end

local migrated
local function DB()
    FT.db.crew = FT.db.crew or { members = {}, stock = {}, split = 50 }
    local d = FT.db.crew
    -- (names from before the realm was kept: they were added on your realm)
    if not migrated then
        migrated = true
        local moves = {}
        for n in pairs(d.members) do
            if Full(n) ~= n then moves[#moves + 1] = n end
        end
        -- (names from before the realm was kept, and (82.1) "First surname" from before surnames kept their capital)
        for _, n in ipairs(moves) do
            d.members[n] = nil
            d.members[Full(n)] = true
            if d.stock[n] then d.stock[Full(n)] = d.stock[n]; d.stock[n] = nil end
        end
    end
    return d
end

-- how a member is shown: just the name on your realm, "Name (Realm)" from another
function CR.Display(key)
    local n, realm = (key or ""):match("^([^%-]+)%-(.+)$")
    if not n then return key end
    return realm == MyRealm() and n or (n .. " (" .. realm .. ")")
end

function CR.Members()
    local out = {}
    for n in pairs(DB().members) do out[#out + 1] = n end
    table.sort(out)
    return out
end

function CR.Add(name)
    if FT.LITE then FT.Print(L["The Wolf Pack comes with Wolf's closed beta."]) return end
    name = Full(name and name:gsub("^%s+", ""):gsub("%s+$", ""))
    if not name then return end
    DB().members[name] = true
    FT.Print(string.format(L["%s is in your Wolf Pack. Nothing of yours is sent until they add you too."], CR.Display(name)))
    CR.Ask(name)
    FT.Fire("FT_CREW_CHANGED")
end

function CR.Remove(name)
    local full = Full(name)
    if not full then return end
    for n in pairs(DB().members) do
        -- (by its full name, or just the name when only one member has it)
        if n:lower() == full:lower() or (not name:find("-", 1, true) and Short(n):lower() == Short(full):lower()) then
            DB().members[n] = nil
            DB().stock[n] = nil
            if DB().recipes then DB().recipes[n] = nil end
        end
    end
    FT.Fire("FT_CREW_CHANGED")
end

-- the member a message came from: the exact character and realm you added, else nil
local function IsMember(sender)
    local full = Full(sender)
    if not full then return nil end
    for n in pairs(DB().members) do if n:lower() == full:lower() then return n end end
    return nil
end
CR.IsMember = IsMember

-- their last share, while it's under a week old
local function Stock(name)
    local s = DB().members[name] and DB().stock[name]
    if s and s.t and time() - s.t > KEEP then
        DB().stock[name] = nil
        return nil
    end
    return s
end
CR.Stock = Stock

-- what a crew member holds of an item (from their last share); all of them together when no name
function CR.Count(id, who)
    if not FT.db or not FT.db.crew then return 0 end
    local n = 0
    for name in pairs(DB().members) do
        local s = (not who or who == name) and Stock(name)
        if s and s.items then n = n + (s.items[id] or 0) end
    end
    return n
end

-- who holds it, for the card ("220 from Sarge's")
function CR.Holders(id)
    local out = {}
    for name in pairs(DB().members) do
        local s = Stock(name)
        local q = s and s.items and s.items[id]
        if q and q > 0 then out[#out + 1] = { name = CR.Display(name), qty = q, t = s.t } end
    end
    table.sort(out, function(a, b) return a.qty > b.qty end)
    return out
end

---------------------------------------------------------------------------
-- The wire: a queue, one message every GAP seconds
---------------------------------------------------------------------------
local queue, ticker = {}, nil
local function Pump()
    if InCombatLockdown and InCombatLockdown() then return end
    local m = table.remove(queue, 1)
    if m and C_ChatInfo and C_ChatInfo.SendAddonMessage then
        pcall(C_ChatInfo.SendAddonMessage, PREFIX, m.text, "WHISPER", Short(m.to))
    end
    if #queue == 0 and ticker then ticker:Cancel(); ticker = nil end
end
local whispered = {} -- name -> GetTime(): a member who's offline makes the game say "No player named..." - kept quiet
local function Send(to, ...)
    whispered[Short(to):lower()] = GetTime()
    queue[#queue + 1] = { to = to, text = table.concat({ ... }, "\t") }
    if not ticker and C_Timer and C_Timer.NewTicker then ticker = FT.Ticker(GAP, Pump) end
end
CR.Queued = function() return #queue end

-- what you hold of materials, as "id:qty,id:qty"
local function MyStock()
    local parts = {}
    for id, h in pairs(FT.Port.Holdings()) do
        local cls = FT.ItemClass(id)
        if cls and MATERIAL_CLASS[cls] and (h.total or 0) > 0 then parts[#parts + 1] = id .. ":" .. math.floor(h.total) end
    end
    return parts
end

-- (Update 88, Jay: "even when we add each other on Wolf Pack it doesn't seem to be doing anything") the recipes too:
-- what any of your characters can make, as the items they make ("id,id,..."): nothing else about them
local function MyRecipes()
    local outs, seen = {}, {}
    for _, r in ipairs(FT.Craft and FT.Craft.List and FT.Craft.List() or {}) do
        if type(r.output) == "number" and not seen[r.output] then
            seen[r.output] = true
            outs[#outs + 1] = tostring(r.output)
        end
    end
    return outs
end

-- a list in messages that fit: kind, proto, the part, how many parts, the list
local function Chunked(to, kind, parts)
    local chunks, cur = {}, {}
    local len = 0
    for _, p in ipairs(parts) do
        if len + #p + 1 > MSG_MAX - 20 then
            chunks[#chunks + 1] = table.concat(cur, ",")
            cur, len = {}, 0
        end
        cur[#cur + 1] = p
        len = len + #p + 1
    end
    if #cur > 0 or #chunks == 0 then chunks[#chunks + 1] = table.concat(cur, ",") end
    for i, c in ipairs(chunks) do Send(to, kind, PROTO, i, #chunks, c) end
end

local function Share(to)
    local parts = MyStock()
    -- in messages that fit: "S", proto, the part, how many parts, the items
    local chunks, cur = {}, {}
    local len = 0
    for _, p in ipairs(parts) do
        if len + #p + 1 > MSG_MAX - 20 then
            chunks[#chunks + 1] = table.concat(cur, ",")
            cur, len = {}, 0
        end
        cur[#cur + 1] = p
        len = len + #p + 1
    end
    if #cur > 0 or #chunks == 0 then chunks[#chunks + 1] = table.concat(cur, ",") end
    for i, c in ipairs(chunks) do Send(to, "S", PROTO, i, #chunks, c) end
    -- (Update 88) and what you can make
    Chunked(to, "R", MyRecipes())
end
CR.MyRecipes = MyRecipes

-- (Update 88) what a member can make (from their last share, under a month old): a set of items
local function Recipes(name)
    local r = DB().members[name] and DB().recipes and DB().recipes[name]
    if r and r.t and time() - r.t > KEEP_RECIPES then
        DB().recipes[name] = nil
        return nil
    end
    return r
end
CR.Recipes = Recipes
-- who in your pack can make an item: { "Sarge", ... } (nil: nobody)
function CR.Knows(id)
    if not (id and FT.db and FT.db.crew and FT.db.crew.recipes) then return nil end
    local out
    for name in pairs(DB().members) do
        local r = Recipes(name)
        if r and r.outs and r.outs[id] then out = out or {}; out[#out + 1] = CR.Display(name) end
    end
    if out then table.sort(out) end
    return out
end

local asked, shared = {}, {}
-- ask a member for theirs: a hello, nothing of yours. Yours goes only to a member whose hello comes back - someone
-- who added you too - so a name you add that hasn't added you gets a hello and nothing else.
function CR.Ask(name, force)
    name = IsMember(name)
    if not name then return end
    if not force and asked[name] and GetTime() - asked[name] < ASK_EVERY then return end
    asked[name] = GetTime()
    Send(name, "H", PROTO)
end

function CR.AskAll(force)
    for _, n in ipairs(CR.Members()) do CR.Ask(n, force) end
end

local incoming = {} -- name -> { parts, n }
local incomingR = {} -- (Update 88) name -> { parts, n }: their recipes
FT.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX or type(text) ~= "string" or channel ~= "WHISPER" then return end
    local who = IsMember(sender)
    if not who then return end -- only your crew
    local kind, proto, a, b, c = strsplit("\t", text)
    if proto ~= PROTO then return end
    if kind == "H" then
        -- they added you (a hello from your member): ours to them, and a hello back so theirs comes too
        if not shared[who] or GetTime() - shared[who] > 30 then
            shared[who] = GetTime()
            Share(who)
        end
        if not asked[who] or GetTime() - asked[who] > 30 then
            asked[who] = GetTime()
            Send(who, "H", PROTO)
        end
    elseif kind == "S" then
        local i, n = tonumber(a), tonumber(b)
        if not (i and n) or n > 50 then return end
        local inc = incoming[who]
        if not inc or i == 1 then inc = { parts = {}, n = n }; incoming[who] = inc end
        inc.parts[i] = c or ""
        local done = true
        for k = 1, inc.n do if not inc.parts[k] then done = false end end
        if done then
            local items, count = {}, 0
            for k = 1, inc.n do
                for id, q in (inc.parts[k]):gmatch("(%d+):(%d+)") do
                    id, q = tonumber(id), tonumber(q)
                    -- (materials only, in sane amounts: nothing else is taken from a message)
                    if count < MAX_ITEMS and q and q > 0 and q <= MAX_QTY then
                        local cls = FT.ItemClass(id)
                        if not cls or MATERIAL_CLASS[cls] then
                            items[id] = q
                            count = count + 1
                        end
                    end
                end
            end
            DB().stock[who] = { t = time(), items = items }
            incoming[who] = nil
            FT.Fire("FT_CREW_CHANGED")
            FT.Fire("FT_QUEUE_CHANGED")
        end
    elseif kind == "R" then
        -- (Update 88) what they can make: item ids only, in sane amounts
        local i, n = tonumber(a), tonumber(b)
        if not (i and n) or n > 50 then return end
        local inc = incomingR[who]
        if not inc or i == 1 then inc = { parts = {}, n = n }; incomingR[who] = inc end
        inc.parts[i] = c or ""
        for k = 1, inc.n do if not inc.parts[k] then return end end
        local outs, count = {}, 0
        for k = 1, inc.n do
            for id in (inc.parts[k]):gmatch("(%d+)") do
                id = tonumber(id)
                if id and id > 0 and count < MAX_ITEMS then outs[id] = true; count = count + 1 end
            end
        end
        DB().recipes = DB().recipes or {}
        DB().recipes[who] = { t = time(), outs = outs, n = count }
        incomingR[who] = nil
        FT.Fire("FT_CREW_CHANGED")
    end
end)

FT.On("FT_READY", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    -- a moment after you log in: your crew online hears from you
    C_Timer.After(20, function() CR.AskAll() end)
end)

-- /wolf crew [add|remove Name]
local slash = SlashCmdList.WOLFOFBOOTYBAY
SlashCmdList.WOLFOFBOOTYBAY = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if cmd and cmd:lower() == "crew" then
        local verb, name = rest:match("^(%S*)%s*(.-)$")
        verb = (verb or ""):lower()
        if verb == "add" and name ~= "" then CR.Add(name)
        elseif (verb == "remove" or verb == "rm") and name ~= "" then CR.Remove(name)
        else
            local m = CR.Members()
            local shown = {}
            for i, n in ipairs(m) do shown[i] = CR.Display(n) end
            FT.Print(#m > 0 and (L["Your Wolf Pack"] .. ": " .. table.concat(shown, ", ")) or L["No Wolf Pack yet: /wolf pack invite Name"])
            CR.AskAll(true)
        end
        return
    end
    return slash(msg)
end

-- the game's "No player named Sarge is currently playing" for our own hidden whisper: not shown
if ChatFrame_AddMessageEventFilter and ERR_CHAT_PLAYER_NOT_FOUND_S then
    local pattern = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        local name = type(msg) == "string" and msg:match(pattern)
        local t = name and whispered[Short(name):lower()]
        return t ~= nil and GetTime() - t < 10
    end)
end
