-- Wolf: is there a newer version? Written for Wolf (Dec 2026, the standalone rewrite).
-- An addon can't go online, so the Wolf users of a guild or group tell each other their version, in a hidden addon
-- message: at login and on joining a group (once a minute a channel at most, never in a fight). A newer one than
-- yours: a line in chat once per version (v0.50) and a link in the status bar. Whoever is behind hears yours back,
-- so the news goes round.
local ADDON, FT = ...
local L = FT.L

local V = {}
FT.Ver = V

local PREFIX = "WOLFBBV"
local ONCE_EVERY = 60
local said = {}      -- channel (or whisper target) -> when ours was last said there
local toldBack = {}  -- sender -> true: told ours back this session

-- "v1.2.10" -> { 1, 2, 10 } (the third may be missing: 0); nil for "dev" and anything else
local function Numbers(version)
    local major, minor, fix = tostring(version):match("^v?(%d+)%.(%d+)%.?(%d*)")
    if type(version) ~= "string" or not major then return nil end
    return { tonumber(major), tonumber(minor), tonumber(fix) or 0 }
end

-- is version a newer than b
function V.Newer(a, b)
    local x, y = Numbers(a), Numbers(b)
    if not (x and y) then return false end
    for i = 1, 3 do
        if x[i] ~= y[i] then return x[i] > y[i] end
    end
    return false
end

local function Speaking()
    return FT.S and FT.S.versionCheck ~= false and C_ChatInfo and C_ChatInfo.SendAddonMessage
        and Numbers(FT.VERSION) ~= nil
end

local function Fighting() return InCombatLockdown and InCombatLockdown() end

local function SayOurs(channel, target)
    if not channel or not Speaking() then return end
    local where = target or channel
    if time() - (said[where] or -math.huge) < ONCE_EVERY then return end
    if Fighting() then
        -- (after the fight)
        FT.Debounce("verAfterFight" .. where, 5, function() SayOurs(channel, target) end)
        return
    end
    said[where] = time()
    pcall(C_ChatInfo.SendAddonMessage, PREFIX, "V\t" .. FT.VERSION, channel, target)
end

-- the group you're in: a raid, a party or none
local function Group()
    return (IsInRaid and IsInRaid() and "RAID") or (IsInGroup and IsInGroup() and "PARTY") or nil
end

local function SayEverywhere()
    if IsInGuild and IsInGuild() then SayOurs("GUILD") end
    SayOurs(Group())
end

-- the newest version heard this session (nil: none newer than ours)
function V.Newest()
    return V.newest
end

-- v0.50: told once per new version, then quiet - however it was heard (a guild member, the Wolf network, the price
-- file). FT.db.told.version: the newest version the chat line was said for.
local function MM(v)
    local a, b = tostring(v or ""):match("^v?(%d+)%.(%d+)")
    if not a then return nil end
    return tonumber(a) * 1000 + tonumber(b)
end
function V.Tell(theirs)
    if not (FT.db and theirs) then return false end
    FT.db.told = FT.db.told or {}
    local n, mine = MM(theirs), MM(FT.VERSION)
    if not (n and mine) or n <= mine then return false end
    local was = MM(FT.db.told.version)
    if was and was >= n then return false end
    local v = string.format("%d.%d", math.floor(n / 1000), n % 1000)
    FT.Say(1, V.HowToGet(v), function() FT.db.told.version, FT.db.told.versionAt = v, time() end)
    return true
end

-- (v0.58) the line for a newer Wolf: the prices companion brings it (a /reload, or a game restart when it has new
-- files), or the CurseForge app / WowUp
function V.HowToGet(v)
    local C = FT.Companion
    if C and C.Updates() then
        if C.Pending() then
            return string.format(L["Wolf %s is ready: it has new files, so it goes in when you restart the game (the prices companion brings it)."], FT.UpdateName(v))
        end
        return string.format(L["Wolf %s is ready (the prices companion brought it): %s"], FT.UpdateName(v),
            FT.ChatLink and FT.ChatLink("reload", L["Reload"], "/reload") or "/reload")
    end
    return string.format(L["A newer Wolf is out: %s (you have %s). Update it in the CurseForge app or WowUp."], FT.UpdateName(v), FT.VERSION_NAME)
end

-- a newer version heard from another Wolf user (this file's version message, or any Wolf network message).
-- (Update 70) newer means a newer Update (0.70 over 0.69): every hourly price build is "0.69.<when>", so one
-- downloaded an hour later isn't a newer Wolf - comparing the whole version said "update" to everyone on the
-- newest one. (A fix inside one Update comes with the prices companion, which goes by the code itself.)
function V.Heard(theirs)
    if not (theirs and V.ReleaseNewer(theirs, FT.VERSION)) then return end
    -- (v0.61) two lanes: friends with the prices companion get every build first, CurseForge gets one when it's
    -- released there. Without the companion, a friend's newer build isn't news (the CurseForge app says when
    -- there's one for you)
    if not (FT.Companion and FT.Companion.Note()) then return end
    if not V.newest or V.ReleaseNewer(theirs, V.newest) then
        V.newest = theirs
        FT.Fire("FT_NEWER_VERSION", theirs)
    end
    V.Tell(theirs)
end

FT.On("FT_LOGIN", function()
    local chat = C_ChatInfo
    if chat and chat.RegisterAddonMessagePrefix then pcall(chat.RegisterAddonMessagePrefix, PREFIX) end
end)
FT.On("FT_READY", function() C_Timer.After(10, SayEverywhere) end)
FT.On("GROUP_ROSTER_UPDATE", function() FT.Debounce("verGroup", 5, function() SayOurs(Group()) end) end)

-- what another Wolf says
FT.On("CHAT_MSG_ADDON", function(prefix, text, _, sender)
    if prefix ~= PREFIX or type(text) ~= "string" then return end
    local saysVersion = text:sub(1, 2) == "V\t"
    -- (whoever says theirs uses Wolf: the price exchange can whisper them later)
    if saysVersion and sender and FT.Share then FT.Share.Met(sender) end
    local theirs = saysVersion and Speaking() and text:match("^V\t(.+)$")
    if not theirs then return end
    if V.Newer(theirs, FT.VERSION) then
        V.Heard(theirs)
    elseif sender and not toldBack[sender] and V.Newer(FT.VERSION, theirs) then
        -- they're behind: ours, once, by whisper - to the name alone (on Forever what follows a "-" in a name is
        -- read as a surname, not a realm)
        toldBack[sender] = true
        SayOurs("WHISPER", (sender:gsub("%-.*$", "")))
    end
end)

---------------------------------------------------------------------------
-- The outdated reminder (v0.42): one chat line at login when a newer Wolf is out, or the prices companion is behind -
-- from the price file the companion brings every hour (FT.FEED.release / .companion, written by the release robot).
-- Once per version (v0.50; it was once a day); never a pop-up.
---------------------------------------------------------------------------
local function MajMin(v)
    local a, b = tostring(v or ""):match("^v?(%d+)%.(%d+)")
    return tonumber(a), tonumber(b)
end

-- true when release (MAJ.MIN) is newer than what's installed
function V.ReleaseNewer(release, mine)
    local a1, b1 = MajMin(release)
    local a2, b2 = MajMin(mine)
    if not (a1 and a2) then return false end
    return a1 > a2 or (a1 == a2 and b1 > b2)
end

-- (Update 86) the CurseForge build is a few hours behind on purpose (Update 109: big updates reach CurseForge 6
-- hours later): no "a newer one is out" in it - the CurseForge app brings its updates
function V.Remind()
    if FT.LITE or FT.PUBLIC or not (FT.db and FT.FEED) then return end
    FT.db.told = FT.db.told or {}
    local today = date("%Y%m%d")
    local rel = FT.FEED.release
    if rel and V.ReleaseNewer(rel, FT.VERSION) then V.Tell(rel) end
    local want, have = FT.FEED.companion, FT.COMPANION and FT.COMPANION.version
    if want and have and V.Newer(want, have) and FT.db.told.companion ~= want .. today then
        -- (Update 72) about the companion app, not Wolf: said so plainly, with the one step
        FT.Say(1, string.format(L["Your prices companion app (the wolf by your clock, not this addon) has a new version, %s (you have %s). It updates itself when it starts: right-click it, Quit, then start Wolf prices again from the Start menu."], want, have),
            function() FT.db.told.companion = want .. today end)
    end
end

-- (v0.57) still on the old one three days after the line: said once more at login, then only the minimap dot
function V.RemindAgain()
    if FT.LITE or FT.PUBLIC then return end
    local t = FT.db and FT.db.told
    if not (t and t.version and t.versionAt) then return end
    if not (V.Newest() or (FT.FEED and FT.FEED.release and V.ReleaseNewer(FT.FEED.release, FT.VERSION))) then return end
    if (MM(t.version) or 0) <= (MM(FT.VERSION) or 0) or t.again == t.version or time() - t.versionAt < 3 * 86400 then return end
    local mark = function() t.again = t.version end
    if FT.Companion and FT.Companion.Updates() then FT.Say(1, V.HowToGet(t.version), mark) return end
    FT.Say(1, string.format(L["Still on %s: %s is out. Update it in the CurseForge app or WowUp (Wolf's prices and pages are made for the newest)."],
        FT.VERSION_NAME, FT.UpdateName(t.version)), mark)
end

-- (v0.58) the prices companion put this version in: one line, once a version
function V.SelfUpdated()
    local n = FT.Companion and FT.Companion.Note()
    if not (FT.db and n and n.updated) then return end
    local mine = MM(FT.VERSION)
    if not mine or MM(n.updated) ~= mine then return end
    FT.db.told = FT.db.told or {}
    if FT.db.told.self == mine then return end
    FT.Say(1, string.format(L["Wolf %s is in: the prices companion updated it. What's new: %s"], FT.VERSION_NAME,
        FT.ChatLink and FT.ChatLink("news", L["See it"], "/wolf news") or "/wolf news"), function() FT.db.told.self = mine end)
end

-- the newest version known (heard, or the price file's), when newer than ours
function V.Outdated()
    if FT.LITE or FT.PUBLIC then return nil end
    local n = V.Newest()
    local rel = FT.FEED and FT.FEED.release
    if rel and V.ReleaseNewer(rel, FT.VERSION) and not (n and V.ReleaseNewer(n, rel)) then n = rel end
    return n
end

-- (Update 71) offered to the login's second line
FT.LoginOffer(function() V.SelfUpdated(); V.Remind(); V.RemindAgain() end)
