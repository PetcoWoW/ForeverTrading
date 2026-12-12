-- Wolf: a spare file (Update 76.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 123, Jay: "give people an option for a full scan button. Keep it manual... instead of having to click on a
-- tab, have it docked on [the auction house's] window somewhere where it's visible. And when they click it, have it be
-- a progress bar so it shows them how long the scan takes and how many items are getting scanned") The Scan bar: a
-- slim strip on top of the game's auction house window, whichever tab is open, while you're there. Left: how fresh
-- Wolf's prices are; right: Scan. Pressed, the strip fills in gold as the house is read - items so far, the time,
-- how far along (against the last scan's count) - and Scan turns to Stop. Done, it says how many items in how long,
-- then who it's going to (every Wolf user on your server and side: Sources/Share.lua). Wolf never presses it for you
-- (Settings, Scanning: "Scan by itself" for that). Before 123 this was only the strip that showed a scan running.
local UI = FT.UI
local L = FT.L
local SB = {}
FT.ScanBar = SB
SB.DONE_SHOW = 20 -- seconds the result stays before the bar goes back to how fresh the prices are

local bar, ticker
local result -- { items, secs, at } the last scan, said for a moment after it ends

local function AH() return AuctionHouseFrame or AuctionFrame end
local function S() return FT.Scanner end
local function Clock(sec) sec = math.max(0, math.floor(sec)) return string.format("%d:%02d", math.floor(sec / 60), sec % 60) end

local function Build(ah)
    bar = CreateFrame("Frame", "WolfOfBootyBayScanBar", ah)
    bar:SetHeight(24)
    bar:SetPoint("BOTTOMLEFT", ah, "TOPLEFT", 4, 2)
    bar:SetPoint("BOTTOMRIGHT", ah, "TOPRIGHT", -4, 2)
    bar:SetFrameStrata(ah:GetFrameStrata())
    UI.Fill(bar, "bg0", 0.92)
    UI.Border(bar, "accent", 0.35)
    bar.fill = UI.Tex(bar, "ARTWORK", "accent", 0.35)
    bar.fill:SetPoint("TOPLEFT", 1, -1)
    bar.fill:SetPoint("BOTTOMLEFT", 1, 1)
    bar.fill:SetWidth(1)
    bar.fill:Hide()
    bar.icon = bar:CreateTexture(nil, "OVERLAY")
    bar.icon:SetSize(16, 16)
    bar.icon:SetPoint("LEFT", 5, 0)
    bar.icon:SetTexture(FT.LOGO)
    bar.button = UI.Button(bar, L["Scan"], 10, 20, "accent", function() SB.Press() end)
    bar.button:SetPoint("RIGHT", -3, 0)
    bar.button:FitText(24)
    bar.text = UI.Text(bar, 11, "text", "LEFT")
    bar.text:SetPoint("LEFT", bar.icon, "RIGHT", 6, 0)
    bar.text:SetPoint("RIGHT", bar.button, "LEFT", -8, 0)
    if bar.text.SetWordWrap then bar.text:SetWordWrap(false) end
    bar:Hide()
end

-- the words and the fill, for whatever is going on
function SB.Draw()
    local ah = AH()
    if not (ah and ah:IsShown()) then return end
    if not bar then Build(ah) end
    local sc = S()
    local online = FT.ahOpen and sc and sc.Supported and sc.Supported()
    if not online then bar:Hide() return end
    bar:Show()
    local b = bar.button
    if sc.mode == "full" then
        local f = math.max(0.02, math.min(1, (sc.Progress()) or 0))
        local n = sc.phase == "read" and (sc.done or 0) or (sc.sum and sc.sum.count or 0)
        local what = sc.phase == "read" and L["%s auctions"] or L["%s items"]
        bar.fill:SetWidth(math.max(1, (bar:GetWidth() - 2) * f))
        bar.fill:Show()
        local words = sc.phase == "wait" and L["Scanning the auction house: waiting for the server..."]
            or sc.phase == "save" and L["Scanning the auction house: saving..."]
            or string.format(L["Scanning the auction house: %s"], string.format(what, FT.Num(n)))
        UI.FitBits(bar.text, words .. FT.C("dim", "  ·  " .. Clock(GetTime() - (sc.startedAt or GetTime())) .. "  ·  " .. math.floor(f * 100) .. "%"))
        b:SetLabel(L["Stop"])
        b:SetTip(L["Stop"], L["Stops the scan. What it read so far isn't kept."])
    else
        bar.fill:Hide()
        if result and time() - result.at <= SB.DONE_SHOW then
            -- who it went to (Sources/Share.lua): the guild, and Wolf users told by whisper (the offline ones drop off)
            local sent, guild, sending = nil, false, false
            if FT.Share and FT.Share.Announced then sent, guild, sending = FT.Share.Announced() end
            local share
            if sending then
                share = L["sending to Wolf users..."]
            elseif sent then
                local users = sent > 0 and string.format(sent == 1 and L["%d Wolf user"] or L["%d Wolf users"], sent)
                share = guild and users and string.format(L["sent to your guild and %s"], users)
                    or guild and L["sent to your guild's Wolf users"]
                    or users and string.format(L["sent to %s"], users)
                    or L["no other Wolf users to send it to yet"]
            elseif FT.Share and FT.Share.On and not FT.Share.On() then
                share = L["not shared (Settings > Exchange)"]
            end
            UI.FitBits(bar.text, FT.C("up", string.format(L["Scan done: %s items in %s"], FT.Num(result.items), Clock(result.secs)))
                .. (share and FT.C("dim", "  ·  " .. share) or ""))
        else
            local age = sc.PriceAge and sc.PriceAge() or math.huge
            local words = age == math.huge and FT.C("orange", L["No prices yet: press Scan"])
                or FT.C(age > (sc.FRESH_FOR or 900) and "orange" or "dim", string.format(L["Prices from %s"], FT.Ago(time() - age)))
            -- (Update 128) the newest prices are the hourly file's and it's over 70 minutes old: a newer one is very
            -- likely downloaded already (the Den updates hourly, the companion every 15 minutes), and the game reads it
            -- only at a /reload. Said here, quietly, never as a pop-up
            local ft = FT.Feed and FT.Feed.Time and FT.Feed.Time()
            if ft and age ~= math.huge and time() - ft > 70 * 60 and time() - age <= ft + 60 then
                words = words .. FT.C("dim", "  ·  " .. L["a /reload brings the newest hourly prices"])
            end
            UI.FitBits(bar.text, FT.C("accent", L["Wolf"]) .. "  " .. words)
        end
        b:SetLabel(L["Scan"])
        b:SetTip(L["Scan"], L["Reads the whole auction house for fresh prices, in seconds, and sends them to every Wolf user on your server and side. Wolf never scans unless you press it (Settings > Scanning to change that)."])
    end
    b:FitText(24)
    b:SetUsable(sc.mode == "full" or not (FT.Buy and FT.Buy.Busy and FT.Buy.Busy()))
end

function SB.Press()
    local sc = S()
    if not sc then return end
    if sc.mode == "full" then sc.Stop("user", true) SB.Draw() return end
    if not sc.ScanNow() then FT.Tell(L["The scan can't start right now: open the auction house, and wait for a purchase or posting to finish."]) end
    SB.Draw()
end

-- drawn often while a scan runs, now and then otherwise (the prices' age, the result fading)
local function Watch()
    if ticker then return end
    ticker = FT.Ticker(0.25, function()
        local ah = AH()
        if not (ah and ah:IsShown() and FT.ahOpen) then
            ticker:Cancel()
            ticker = nil
            return
        end
        local sc = S()
        if sc and sc.mode == "full" then SB.Draw()
        else FT.Debounce("scanBarIdle", 1, SB.Draw) end
    end)
end

FT.On("AUCTION_HOUSE_SHOW", function() C_Timer.After(0.5, function() SB.Draw(); Watch() end) end)
FT.On("FT_AH_CHANGED", function() SB.Draw() end)
FT.On("FT_SCAN_START", function(mode)
    if mode ~= "full" or not FT.ahOpen then return end
    result = nil
    SB.Draw()
    Watch()
end)
FT.On("FT_SCAN_DONE", function(mode)
    if mode ~= "full" then return end
    local sc = S()
    result = { items = FT.db and tonumber(FT.db.lastFullCount) or 0, secs = GetTime() - (sc and sc.startedAt or GetTime()), at = time() }
    SB.Draw()
end)
FT.On("FT_SCAN_FAILED", function(mode) if mode == "full" then SB.Draw() end end)
FT.On("FT_SHARE_ANNOUNCED", function() SB.Draw() end)
FT.On("AUCTION_HOUSE_CLOSED", function() if bar then bar:Hide() end end)
