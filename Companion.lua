-- Wolf: the prices companion, from the game's side. The companion (a small Windows app by the clock,
-- silent) checks for new prices every 15 minutes and saves them into the addon folder; it also leaves a note,
-- Data\Companion.lua, of when it last checked. The game reads files only at login or /reload, so the addon can't
-- see a download - but with the note it knows the companion is running, and the price robot publishes hourly: an
-- hour and a quarter after the prices it loaded were published, newer ones are on disk. Then, and only then:
-- one chat line when you open the auction house ("[Load them]" reloads), and the API chip says so.
-- (v0.61) The companion is for friends, given by hand: the addon never points to it.
local ADDON, FT = ...
local L = FT.L

local C = {}
FT.Companion = C

local CHECK = 15 * 60       -- the companion's check
local HOURLY = 60 * 60      -- the price robot
local loadedAt = time()
-- (v0.65) this load brought the same prices as the one before (a /reload too early, or Blizzard late): wait half an
-- hour before saying newer ones are waiting again, instead of a quarter
local sameAsBefore = false
FT.On("FT_READY", function()
    -- (before Feed's report writes this load's in)
    sameAsBefore = FT.FEED ~= nil and FT.db ~= nil and tonumber(FT.db.feedBuilt) == tonumber(FT.FEED.built)
end)

function C.Note()
    local n = FT.COMPANION
    if type(n) == "table" and tonumber(n.checked) then return n end
end

-- (v0.58) the companion keeps Wolf itself up to date (companion 1.1, "Keep Wolf updated" on): a newer Wolf is swapped
-- in while you play and your next /reload loads it; one with new files waits for the game to close (pending)
function C.Updates()
    local n = C.Note()
    return n ~= nil and n.auto == true and C.Running()
end
function C.Pending()
    local n = C.Note()
    return n and n.pending or nil
end

-- it had checked within 40 minutes of this login or reload: it's running
function C.Running()
    local n = C.Note()
    return n ~= nil and loadedAt - n.checked < 40 * 60
end

-- newer prices should be waiting on disk: the companion runs, the robot has published since the loaded prices (an
-- hour after them, plus the companion's quarter hour to fetch them), and there was a check after this load
function C.FreshReady()
    if not (C.Running() and FT.Feed and FT.Feed.On()) then return false end
    local built = FT.FEED and tonumber(FT.FEED.built)
    local t = FT.Feed.Time()
    if not (built and t) then return false end
    local now = time()
    -- the robot publishes within a quarter hour of Blizzard's hourly prices, the companion fetches within another:
    -- newer ones are on disk an hour and 20 minutes after the loaded ones were built (the companion's own dot,
    -- by the clock, knows for sure: it turns gold the moment they're in)
    return now - built > HOURLY + CHECK + 5 * 60 and now - t > HOURLY
        and now - loadedAt > (sameAsBefore and 30 * 60 or CHECK + 60)
end

---------------------------------------------------------------------------
-- A chat link of ours: [Load them] / [Get it]. The game's own "addon" link type: a click on it is handed to the
-- addon by EventRegistry's "SetItemRef" (nothing of the game's is replaced). A client without it gets the words.
---------------------------------------------------------------------------
local actions = {}
local registered = false
-- a link for chat: [label], which runs the action (with arg) when clicked; words: what a client without the link
-- type gets instead
function FT.ChatLink(action, label, words, arg)
    if not (EventRegistry and EventRegistry.RegisterCallback) then return words end
    if not registered then
        registered = true
        EventRegistry:RegisterCallback("SetItemRef", function(_, link)
            local a, rest = nil, nil
            if type(link) == "string" then a, rest = link:match("^addon:WolfOfBootyBay:(%w+):?(.*)") end
            if a and actions[a] then actions[a](rest ~= "" and rest or nil) end
        end, C)
    end
    return "|cffffd100|Haddon:WolfOfBootyBay:" .. action .. (arg and (":" .. tostring(arg)) or "") .. "|h[" .. label .. "]|h|r"
end
function FT.ChatAction(action, fn) actions[action] = fn end
local Link = FT.ChatLink

actions.reload = function() ReloadUI() end
actions.news = function() if FT.News then FT.News.Show() end end
local function Quiet()
    if InCombatLockdown and InCombatLockdown() then return true end
    if IsInInstance then
        local inside = IsInInstance()
        if inside then return true end
    end
    return false
end

-- (v0.57) newer prices are waiting: said at a natural pause - opening the auction house or a mailbox, out of a
-- fight and an instance - once an hour at most; the rest of the time only the minimap button's dot and the header's
-- light show it. Settings > Alerts: load them by itself when the auction house opens (off by default).
local saidAt = -3600
function C.Moment(where)
    if not C.FreshReady() or Quiet() then return end
    if where == "ah" and FT.S.autoLoad then
        FT.Print(L["Loading the fresh prices (Settings > Alerts)..."])
        C_Timer.After(0.3, ReloadUI)
        return
    end
    if GetTime() - saidAt < 3600 then return end
    saidAt = GetTime()
    FT.Print(string.format(L["Newer prices should be waiting (yours are from %s). %s"],
        FT.TimeOfDay(FT.Feed.Time()), Link("reload", L["Load them"], L["/reload loads them."])))
end
FT.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(1, function() C.Moment("ah") end) end)
FT.On("MAIL_SHOW", function() C_Timer.After(1, function() C.Moment("mail") end) end)

FT.On("FT_LOGIN", function() if C.Note() and FT.db then FT.db.companionSeen = true end end)
