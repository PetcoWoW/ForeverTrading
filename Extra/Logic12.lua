-- Wolf: closed beta sign-ups (Update 81; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- Wolf Beta's Closed beta tab takes a sign-up: who you are (name, realm, class, level, guild) and a short note. It's
-- held in your Wolf and handed to Petco's Wolf in a hidden addon message the next time you're both online - no
-- whisper in anyone's chat. Petco's Wolf keeps them in its saved file and lists them (/wolf signups). The game only
-- carries those between players of one faction (and realm): Horde players go through a friend.
-- Kept apart: a sign-up goes only to Petco; only a full Wolf logged in as Petco takes one; one per character.
---------------------------------------------------------------------------
local SU = {}
FT.Signup = SU

local PREFIX = "WOLFBETA"
-- (82.1) Forever names are "First Surname", and a whisper needs both: "Petco" alone never arrived
local TO_FIRST, TO_LAST = "Petco", "Forever"
local TO = TO_FIRST .. " " .. TO_LAST
local RETRY = 15 * 60 -- an unanswered sign-up asks again this often (seconds)
local NOTE_MAX = 120

local function Me()
    if not UnitName then return "?" end
    local first, second = UnitName("player")
    if type(second) == "string" and second ~= "" then return (first or "?") .. " " .. second end
    return first or "?"
end
local function IsPetco()
    if FT.LITE or not UnitName then return false end
    local first, second = UnitName("player")
    return first == TO_FIRST and (second == nil or second == "" or second == TO_LAST)
end
SU.IsPetco = IsPetco

-- the hidden message to Petco, quiet when he's offline (the game's "No player named..." is kept out of chat)
local askedAt = 0
local function Send(kind, payload, to)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    askedAt = GetTime()
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, kind .. "\t" .. (payload or ""), "WHISPER", to or TO)
end

local function Clean(s, max)
    s = tostring(s or ""):gsub("[\t\n\r|]", " "):gsub("^%s+", ""):gsub("%s+$", "")
    return s:sub(1, max or 60)
end

---------------------------------------------------------------------------
-- Wolf Beta's side
---------------------------------------------------------------------------
-- your sign-up: nil, or { note, t, sent (Petco's Wolf said it has it) }
function SU.Mine() return FT.db and FT.db.betaSignup or nil end

function SU.Request(note)
    if not FT.db then return end
    FT.db.betaSignup = { note = Clean(note, NOTE_MAX), t = time(), sent = false }
    SU.Try(true)
    FT.Fire("FT_SIGNUP_CHANGED")
end

function SU.Try(force)
    local s = SU.Mine()
    if not s or s.sent then return end
    if not force and GetTime() - askedAt < RETRY then return end
    local class -- (85.1 fix: "UnitClass and UnitClass()" kept only the first value: the class was never sent)
    if UnitClass then class = select(2, UnitClass("player")) end
    local guild = GetGuildInfo and GetGuildInfo("player")
    local realm = GetNormalizedRealmName and GetNormalizedRealmName() or ""
    local faction = UnitFactionGroup and UnitFactionGroup("player") or ""
    Send("SU", table.concat({ Clean(Me()), Clean(realm), Clean(class or ""), tostring(UnitLevel and UnitLevel("player") or 0),
        Clean(guild or ""), Clean(faction), s.note or "" }, "\t"))
end

---------------------------------------------------------------------------
-- Petco's side: the list
---------------------------------------------------------------------------
-- { { key, name, realm, class, level, guild, faction, note, t } }, newest first
function SU.List()
    local out = {}
    for key, x in pairs(FT.db and FT.db.signups or {}) do
        local r = { key = key }
        for k, v in pairs(x) do r[k] = v end
        out[#out + 1] = r
    end
    table.sort(out, function(a, b) return (a.t or 0) > (b.t or 0) end)
    return out
end

function SU.Print()
    local list = SU.List()
    if #list == 0 then FT.Print(L["No closed beta sign-ups yet."]) return end
    FT.Print(string.format(L["Closed beta sign-ups: %d"], #list))
    for _, x in ipairs(list) do
        FT.Print(string.format("%s-%s  ·  %s %s  ·  %s  ·  %s%s", x.name or "?", x.realm or "?", x.level or "?", x.class or "",
            (x.guild and x.guild ~= "") and ("<" .. x.guild .. ">") or L["no guild"], date("%b %d", x.t or time()),
            (x.note and x.note ~= "") and ("  ·  \"" .. x.note .. "\"") or ""))
    end
end

---------------------------------------------------------------------------
-- The messages
---------------------------------------------------------------------------
FT.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX or channel ~= "WHISPER" or type(text) ~= "string" then return end
    local kind, rest = text:match("^(%a+)\t?(.*)$")
    if kind == "SU" and IsPetco() then
        local name, realm, class, level, guild, faction, note = strsplit("\t", rest or "")
        if not name or name == "" then return end
        -- (the sender's own name, as the game gives it, is the key: no one signs up someone else)
        local key = (sender or name):gsub("%s", "")
        FT.db.signups = FT.db.signups or {}
        local isNew = FT.db.signups[key] == nil
        FT.db.signups[key] = { name = Clean(name), realm = Clean(realm), class = Clean(class), level = tonumber(level) or 0,
            guild = Clean(guild), faction = Clean(faction), note = Clean(note, NOTE_MAX), t = time() }
        Send("OK", "", (sender or ""):gsub("%-.*$", ""))
        if isNew then FT.Tell(string.format(L["New closed beta sign-up: %s (/wolf signups)"], Clean(name))) end
    elseif kind == "OK" and FT.LITE then
        local s = SU.Mine()
        if s and not s.sent then
            s.sent = true
            FT.Tell(L["Your closed beta sign-up reached Petco."])
            FT.Fire("FT_SIGNUP_CHANGED")
        end
    end
end)

-- the game's "No player named 'Petco' is currently playing." after a quiet try: kept out of chat
if ChatFrame_AddMessageEventFilter and ERR_CHAT_PLAYER_NOT_FOUND_S then
    local pattern = "^" .. ERR_CHAT_PLAYER_NOT_FOUND_S:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$"
    ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg)
        local name = type(msg) == "string" and msg:match(pattern)
        local short = name and name:gsub("%-.*$", "")
        return name ~= nil and (short == TO or short == TO_FIRST) and GetTime() - askedAt < 10
    end)
end

FT.On("PLAYER_ENTERING_WORLD", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    -- a sign-up not yet received: asked again a minute in, then every quarter hour while you play
    if FT.LITE then
        C_Timer.After(60, function() SU.Try(true) end)
        if C_Timer.NewTicker then C_Timer.NewTicker(RETRY, function() SU.Try(false) end) end
    end
end)
