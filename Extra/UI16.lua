-- Wolf: Flip at the mailbox (89.5, Jay: "you buy something and then it goes to your mail, so you can't instantly
-- relist it"). On Forever what you buy comes by mail. At a mailbox, one button takes the auction house's mail -
-- what you bought, what came back (expired, cancelled) and the gold of what sold - one letter at a time, from the
-- last, a moment apart (the way Postal-style mailbox addons do it on Forever). It never takes cash-on-delivery or
-- GM mail, keeps a bag slot free, and a second click stops it. Back at the auction house, Flip's Next posts them.
local _, FT = ...
if FT.LITE then return end
local UI = FT.UI
local L = FT.L

local M = {}
FT.FlipMail = M
M.KEEP_FREE = 1
M.GAP = 0.4

local function FreeSlots()
    local C = C_Container
    local n = 0
    for bag = 0, 4 do
        local free = (C and C.GetContainerNumFreeSlots and C.GetContainerNumFreeSlots(bag))
            or (GetContainerNumFreeSlots and GetContainerNumFreeSlots(bag)) or 0
        n = n + (tonumber(free) or 0)
    end
    return n
end
M.FreeSlots = FreeSlots

-- the auction house's mail in the inbox: { i, kind, money, items }
function M.Pending()
    local out = {}
    if not (GetInboxNumItems and GetInboxHeaderInfo and FT.Journal and FT.Journal.Classify) then return out end
    for i = 1, GetInboxNumItems() or 0 do
        local _, _, _, subject, money, cod, _, hasItem, _, _, _, _, isGM = GetInboxHeaderInfo(i)
        local kind = FT.Journal.Classify(subject)
        if kind and not ((cod or 0) > 0) and not isGM and ((money or 0) > 0 or (hasItem and hasItem ~= 0)) then
            out[#out + 1] = { i = i, kind = kind, money = money or 0, items = hasItem and hasItem ~= 0 }
        end
    end
    return out
end

-- one letter at a time, from the last (the ones before keep their places as letters go)
function M.Take()
    if M.running then M.Stop() return end
    M.running, M.took, M.steps = true, 0, 0
    local limit = #M.Pending() * 3 + 5
    local function Step()
        if not M.running then return end
        if not (MailFrame and MailFrame:IsShown()) then return M.Stop() end
        M.steps = M.steps + 1
        if M.steps > limit then return M.Stop() end
        local list = M.Pending()
        -- bags full: only the gold from what's left
        local x
        for k = #list, 1, -1 do
            local y = list[k]
            if not y.items or FreeSlots() > M.KEEP_FREE then x = y break end
            if y.money > 0 then x = { i = y.i, money = y.money, items = false } break end
        end
        if not x then return M.Stop() end
        if x.items and AutoLootMailItem then
            AutoLootMailItem(x.i)
        elseif x.money > 0 and TakeInboxMoney then
            TakeInboxMoney(x.i)
        else
            return M.Stop()
        end
        M.took = M.took + 1
        M.Draw()
        C_Timer.After(M.GAP, Step)
    end
    M.Draw()
    Step()
end
function M.Stop()
    M.running = false
    M.Draw()
end

function M.Draw()
    local b = M.button
    if not b then return end
    local n = #M.Pending()
    if M.running then
        b:SetLabel(string.format(L["Stop (took %d)"], M.took or 0))
    else
        b:SetLabel(string.format(L["Take your auction house mail (%d)"], n))
    end
    b:FitText(24)
    b:SetShown(M.running or n > 0)
end

local function Build()
    if M.button then return M.button end
    local host = InboxFrame or MailFrame
    if not host then return nil end
    local b = UI.Button(host, "", 10, 22, "default", function() M.Take() end)
    b:SetFrameStrata("HIGH")
    if OpenAllMail then
        b:SetPoint("BOTTOM", OpenAllMail, "TOP", 0, 6)
    else
        b:SetPoint("TOPRIGHT", MailFrame or host, "BOTTOMRIGHT", 0, -4)
    end
    b:SetTip(L["Wolf Flip"], L["Takes the auction house's mail: what you bought, what came back, and the gold of what sold - a letter at a time. Never cash-on-delivery or GM mail; one bag slot stays free. Click again to stop."])
    M.button = b
    return b
end

FT.On("MAIL_SHOW", function()
    C_Timer.After(0.3, function()
        if Build() then M.Draw() end
    end)
end)
FT.On("MAIL_INBOX_UPDATE", function() if M.button then FT.Debounce("flipMail", 0.2, M.Draw) end end)
FT.On("MAIL_CLOSED", function() M.running = false if M.button then M.button:Hide() end end)
