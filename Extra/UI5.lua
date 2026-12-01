-- Wolf: a spare file (Update 76.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 79) Wolf's price check, seen: while Wolf scans the auction house a slim strip sits on top of the game's
-- window (whichever tab is open), filling in gold with how far along it is. When it's done it says so for a moment
-- and goes. The Wolf tab's own bar says it too.
local UI = FT.UI
local L = FT.L
local strip

local function AH() return AuctionHouseFrame or AuctionFrame end

local function Build(ah)
    strip = CreateFrame("Frame", nil, ah)
    strip:SetHeight(18)
    strip:SetPoint("BOTTOMLEFT", ah, "TOPLEFT", 4, 2)
    strip:SetPoint("BOTTOMRIGHT", ah, "TOPRIGHT", -4, 2)
    strip:SetFrameStrata(ah:GetFrameStrata())
    UI.Fill(strip, "bg0", 0.92)
    UI.Border(strip, "accent", 0.35)
    strip.fill = UI.Tex(strip, "ARTWORK", "accent", 0.35)
    strip.fill:SetPoint("TOPLEFT", 1, -1)
    strip.fill:SetPoint("BOTTOMLEFT", 1, 1)
    strip.fill:SetWidth(1)
    strip.text = UI.Text(strip, 10, "text", "CENTER")
    strip.text:SetPoint("CENTER")
    strip:Hide()
end

local ticker
local function Draw()
    local ah = AH()
    if not (ah and ah:IsShown()) then return end
    if not strip then Build(ah) end
    local S = FT.Scanner
    if S and S.mode == "full" then
        local f, text = S.Progress()
        f = math.max(0.02, math.min(1, f or 0))
        strip.fill:SetWidth(math.max(1, (strip:GetWidth() - 2) * f))
        strip.text:SetText(FT.C("accent", L["Wolf"]) .. "  " .. L["checking prices"] .. FT.C("dim", "  ·  " .. (text or "") .. "  ·  " .. math.floor(f * 100) .. "%"))
        strip:Show()
    end
end

FT.On("FT_SCAN_START", function(mode)
    if mode ~= "full" or not FT.ahOpen then return end
    Draw()
    if ticker then ticker:Cancel() end
    ticker = C_Timer.NewTicker(0.25, function()
        if not (FT.Scanner and FT.Scanner.mode == "full") then
            ticker:Cancel()
            ticker = nil
            return
        end
        Draw()
    end)
end)
FT.On("FT_SCAN_DONE", function(mode)
    if mode ~= "full" or not strip or not strip:IsShown() then return end
    strip.fill:SetWidth(math.max(1, strip:GetWidth() - 2))
    strip.text:SetText(FT.C("accent", L["Wolf"]) .. "  " .. L["prices are fresh"])
    C_Timer.After(2.5, function() if strip then strip:Hide() end end)
end)
FT.On("AUCTION_HOUSE_CLOSED", function() if strip then strip:Hide() end end)
FT.On("FT_SCAN_FAILED", function(mode) if mode == "full" and strip then strip:Hide() end end)
