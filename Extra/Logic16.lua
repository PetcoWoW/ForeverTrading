-- Wolf: the Wolf Pack (Update 82; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- (Update 82) The Wolf Pack: what was Crew (Extra\Logic7.lua, still the wire and the shares), made easy to join.
--   Wolfs you know   one quiet check of your guild, your group and your online friends: whose Wolf answers. Nobody
--                    else is asked, and only a full Wolf answers (never Wolf Beta); a check by whisper is answered
--                    only for someone on your friends list. No server-wide channel: that would list everyone on
--                    Wolf for anyone who joined it.
--   Invites          Invite adds them to your pack and tells their Wolf; their Pack page shows it with Accept /
--                    Not now (a dot on the Pack button, no pop-up). Accepting adds you back - and the shares start,
--                    as before only once both have added each other.
--   Right-click      "Invite to Wolf Pack" on a name in chat, the guild list, the friends list, a party or raid
--                    frame, where the game's menus allow it.
-- Same realm (or connected realms) and same faction: hidden whispers go no further. Closed beta (full Wolf) only.
---------------------------------------------------------------------------
local PK = {}
FT.Pack = PK
local CR = FT.Crew

local PREFIX = "WOLFPACK"
local PROTO = "1"
local CHECK_EVERY = 300   -- one check of the people you know every 5 minutes at most
local SEEN_KEEP = 3600    -- a Wolf that answered stays listed this long
local MAX_INVITES = 10

local seen = {}           -- full name -> GetTime() it answered
local lastCheck = 0

local function Short(name) return name and (name:gsub("%-.*$", "")) or nil end
local function DB()
    FT.db.crew = FT.db.crew or { members = {}, stock = {}, split = 50 }
    FT.db.crew.invites = FT.db.crew.invites or {} -- full name -> time it came
    return FT.db.crew
end

function PK.On() return not FT.LITE end

---------------------------------------------------------------------------
-- Who you know: your friends (online), your guild (online), your group
---------------------------------------------------------------------------
local function Friends()
    local out = {}
    local FL = C_FriendList
    if FL and FL.GetNumFriends and FL.GetFriendInfoByIndex then
        for i = 1, FL.GetNumFriends() or 0 do
            local f = FL.GetFriendInfoByIndex(i)
            if f and f.name then out[CR.Full(f.name)] = f.connected and true or false end
        end
    end
    return out
end
PK.Friends = Friends

local function IsFriend(name)
    local full = CR.Full(name)
    return full and Friends()[full] ~= nil
end

local function Send(kind, channel, to)
    if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
    if InCombatLockdown and InCombatLockdown() then return end
    -- (82.1) a whisper wants "First Surname" (Forever reads what follows a "-" as the surname)
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, kind .. "\t" .. PROTO, channel, to and CR.Short(to) or nil)
end

-- ask the people you know whose Wolf is there: one message to the guild, one to the group, a whisper to each online
-- friend (spread out). Returns false when it asked too recently.
function PK.Check(force)
    if not PK.On() then return false end
    if not force and GetTime() - lastCheck < CHECK_EVERY then return false end
    lastCheck = GetTime()
    if IsInGuild and IsInGuild() then Send("P", "GUILD") end
    if IsInRaid and IsInRaid() then Send("P", "RAID") elseif IsInGroup and IsInGroup() then Send("P", "PARTY") end
    local k = 0
    for name, online in pairs(Friends()) do
        if online then
            k = k + 1
            C_Timer.After(1.2 * k, function() Send("P", "WHISPER", name) end)
        end
    end
    return true
end

-- the Wolfs that answered, not in your pack yet, newest first: { name (full), display }
function PK.Known()
    local out = {}
    local members = DB().members
    for name, t in pairs(seen) do
        if GetTime() - t < SEEN_KEEP and not members[name] then out[#out + 1] = { name = name, display = CR.Display(name), t = t } end
    end
    table.sort(out, function(a, b) return a.t > b.t end)
    return out
end

---------------------------------------------------------------------------
-- Invites
---------------------------------------------------------------------------
-- (82.1) a name typed without its surname: Forever needs "First Surname" to whisper. Found among the Wolfs that
-- answered, your friends and your guild when only one there has that first name; else nil (and why)
function PK.Resolve(name)
    name = name and name:gsub("^%s+", ""):gsub("%s+$", "") or ""
    if name == "" then return nil end
    if name:find(" ", 1, true) or name:find("-", 1, true) then return CR.Full(name) end
    local first = name:lower()
    local hits = {}
    local function Try(full)
        local f = full and CR.Short(full):match("^(%S+)")
        if f and f:lower() == first then hits[CR.Full(full)] = true end
    end
    for n in pairs(seen) do Try(n) end
    for n in pairs(Friends()) do Try(n) end
    if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, GetNumGuildMembers() do Try((GetGuildRosterInfo(i))) end
    end
    local list = {}
    for n in pairs(hits) do list[#list + 1] = n end
    if #list == 1 then return list[1] end
    return nil, #list > 1 and "many" or "none"
end

function PK.Invite(name)
    if not PK.On() then FT.Print(L["The Wolf Pack comes with Wolf's closed beta."]) return end
    local full, why = PK.Resolve(name)
    if not full then
        if why then FT.Print(string.format(why == "many" and L["More than one %s: type the full name (first and last), like Petco Forever."]
            or L["Type the full name (first and last), like Petco Forever: Forever needs both to reach %s."], name)) end
        return
    end
    CR.Add(full)
    Send("I", "WHISPER", full)
    FT.Fire("FT_CREW_CHANGED")
end

function PK.Invites()
    local out = {}
    for name, t in pairs(DB().invites) do
        if DB().members[name] then DB().invites[name] = nil
        elseif time() - t > 7 * 86400 then DB().invites[name] = nil
        else out[#out + 1] = { name = name, display = CR.Display(name), t = t } end
    end
    table.sort(out, function(a, b) return a.t > b.t end)
    return out
end

function PK.Accept(name)
    DB().invites[name] = nil
    CR.Add(name)
    FT.Fire("FT_CREW_CHANGED")
end

function PK.NotNow(name)
    DB().invites[name] = nil
    FT.Fire("FT_CREW_CHANGED")
end

function PK.Leave(name)
    CR.Remove(name)
    Send("L", "WHISPER", name)
end

-- each member and where it stands: sharing (their last share), or waiting for them to add you back
function PK.Members()
    local out = {}
    for _, n in ipairs(CR.Members()) do
        local s = CR.Stock(n)
        out[#out + 1] = { name = n, display = CR.Display(n), sharing = s ~= nil, t = s and s.t }
    end
    return out
end

-- (Intel's pack input, built and off: sightings shared by your pack come in here)
function PK.IntelEntries() return {} end

---------------------------------------------------------------------------
-- The wire
---------------------------------------------------------------------------
FT.On("CHAT_MSG_ADDON", function(prefix, text, channel, sender)
    if prefix ~= PREFIX or type(text) ~= "string" or not PK.On() then return end
    local kind, proto = strsplit("\t", text)
    if proto ~= PROTO then return end
    local who = CR.Full(sender)
    if not who or who == CR.Me() then return end
    if kind == "P" then
        -- a check: answered for your guild and group, and by whisper only for a friend
        if channel == "WHISPER" and not IsFriend(who) then return end
        if channel ~= "WHISPER" and channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" then return end
        Send("Y", "WHISPER", who)
    elseif kind == "Y" and channel == "WHISPER" then
        seen[who] = GetTime()
        FT.Fire("FT_CREW_CHANGED")
    elseif kind == "I" and channel == "WHISPER" then
        if DB().members[who] then return end
        local n = 0
        for _ in pairs(DB().invites) do n = n + 1 end
        if n >= MAX_INVITES then return end
        DB().invites[who] = time()
        seen[who] = GetTime()
        FT.Fire("FT_CREW_CHANGED")
    elseif kind == "L" and channel == "WHISPER" then
        -- they left your pack: their share goes, they stay in your list until you remove them (waiting again)
        if DB().stock[who] then DB().stock[who] = nil end
        FT.Fire("FT_CREW_CHANGED")
    end
end)

FT.On("FT_READY", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
end)

---------------------------------------------------------------------------
-- Right-click a name: "Invite to Wolf Pack" (the game's newer menus; nothing where they aren't)
---------------------------------------------------------------------------
local MENUS = { "MENU_UNIT_FRIEND", "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER",
    "MENU_UNIT_COMMUNITIES_GUILD_MEMBER", "MENU_UNIT_GUILD", "MENU_UNIT_CHAT_ROSTER" }
local function AddMenus()
    if not (Menu and Menu.ModifyMenu) or not PK.On() then return end
    for _, tag in ipairs(MENUS) do
        pcall(Menu.ModifyMenu, tag, function(_, root, ctx)
            local name = ctx and ctx.name
            if not name or name == "" then return end
            if ctx.server and ctx.server ~= "" and not name:find("-", 1, true) then name = name .. "-" .. ctx.server end
            local full = CR.Full(name)
            if not full or full == CR.Me() or DB().members[full] then return end
            if root.CreateDivider then root:CreateDivider() end
            root:CreateButton(L["Invite to Wolf Pack"], function() PK.Invite(full) end)
        end)
    end
end
FT.On("FT_READY", function() pcall(AddMenus) end)

-- /wolf pack [invite Name]
local slash = SlashCmdList.WOLFOFBOOTYBAY
SlashCmdList.WOLFOFBOOTYBAY = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    if cmd and cmd:lower() == "pack" then
        local verb, name = rest:match("^(%S*)%s*(.-)$")
        verb = (verb or ""):lower()
        if (verb == "invite" or verb == "add") and name ~= "" then PK.Invite(name)
        elseif FT.PackPanel then FT.Show(FT.currentTab or "today"); FT.PackPanel.Toggle(true)
        else return slash("crew") end
        return
    end
    return slash(msg)
end
