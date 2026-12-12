-- Wolf: a spare file (Update 76.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 78) Wolf beside the auction house. Open together, Wolf's window covered the game's and stayed in front of
-- it: you closed Wolf to use the auction house. Now, while you're at the auction house, Wolf's window sits right
-- of the game's, made smaller to fit the room there (never under 60%: on a narrow screen it overlaps a little), on
-- the same layer, so whichever you click comes to the front. Full screen turns compact for the visit. When you walk
-- away it goes back where it was, at its size. Settings > Basics: "Beside the auction house".
local MIN_SCALE, GAP = 0.6, 6
local saved -- { scale, strata, points, frame (the saved position), mode } while docked

local function AH() return AuctionHouseFrame or AuctionFrame end
local function Win() return _G.WolfOfBootyBayFrame end

local function Dock()
    if FT.S.dockAH == false or FT.S.replaceAH then return end
    local win, ah = Win(), AH()
    if not (win and win:IsShown() and ah and ah:IsShown() and FT.ahOpen) then return end
    if not saved then
        saved = { scale = win:GetScale(), strata = win:GetFrameStrata(), points = {}, mode = FT.S.windowSize }
        for i = 1, win:GetNumPoints() do saved.points[i] = { win:GetPoint(i) } end
        local p = FT.db.frame or {}
        saved.frame = { p.point, p.relPoint, p.x, p.y }
        -- full screen would cover the auction house: compact for the visit
        if FT.S.windowSize == "max" and FT.SetWindowSize then FT.SetWindowSize("min") end
    end
    -- the same layer as the game's window: the one you click comes to the front
    win:SetFrameStrata(ah:GetFrameStrata())
    win:SetToplevel(true)
    local ui = UIParent:GetEffectiveScale()
    local ahScale = ah:GetEffectiveScale()
    local right, top = ah:GetRight(), ah:GetTop()
    if not (right and top) then return end
    local screenW = UIParent:GetRight() * ui
    local roomPx = screenW - right * ahScale - GAP * ui
    local scale = math.min(saved.scale, roomPx / (win:GetWidth() * ui))
    scale = math.max(MIN_SCALE, scale)
    win:SetScale(scale)
    local eff = win:GetEffectiveScale()
    win:ClearAllPoints()
    win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", (right * ahScale + GAP * ui) / eff, top * ahScale / eff)
end
FT.DockBesideAH = Dock

local function Undock()
    local win = Win()
    if not saved then return end
    local s = saved
    saved = nil
    if s.mode == "max" and FT.SetWindowSize then FT.SetWindowSize("max") end
    if not win then return end
    win:SetScale(s.scale)
    win:SetFrameStrata(s.strata or "HIGH")
    if FT.db.frame then
        local p = FT.db.frame
        p.point, p.relPoint, p.x, p.y = s.frame[1], s.frame[2], s.frame[3], s.frame[4]
    end
    if s.mode ~= "max" then
        win:ClearAllPoints()
        for _, pt in ipairs(s.points) do win:SetPoint(unpack(pt)) end
        if not s.points[1] and FT.ResetWindow then FT.ResetWindow() end
    end
end
FT.UndockFromAH = Undock
function FT.DockedAtAH() return saved ~= nil end

local function Soon() C_Timer.After(0.1, Dock) end
FT.On("AUCTION_HOUSE_SHOW", Soon)
FT.On("AUCTION_HOUSE_CLOSED", Undock)
FT.On("FT_READY", function()
    -- Wolf opened (or resized) while you're at the auction house
    for _, name in ipairs({ "Show", "Toggle", "SetWindowSize" }) do
        if type(FT[name]) == "function" then
            hooksecurefunc(FT, name, function()
                if FT.ahOpen and (name ~= "SetWindowSize" or saved) then Soon() end
            end)
        end
    end
end)
