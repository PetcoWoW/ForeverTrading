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

-- the auction house's mail in the inbox: { i, kind, money, items }. (Update 109) all: every letter with gold or
-- things in it (never cash-on-delivery or GM mail)
function M.Pending(all)
    local out = {}
    if not (GetInboxNumItems and GetInboxHeaderInfo and FT.Journal and FT.Journal.Classify) then return out end
    for i = 1, GetInboxNumItems() or 0 do
        local _, _, _, subject, money, cod, _, hasItem, _, _, _, _, isGM = GetInboxHeaderInfo(i)
        local kind = FT.Journal.Classify(subject) or (all and "mail")
        if kind and not ((cod or 0) > 0) and not isGM and ((money or 0) > 0 or (hasItem and hasItem ~= 0)) then
            out[#out + 1] = { i = i, kind = kind, money = money or 0, items = hasItem and hasItem ~= 0 }
        end
    end
    return out
end

-- one letter at a time, from the last (the ones before keep their places as letters go)
function M.Take(all)
    if M.running then M.Stop() return end
    M.running, M.took, M.steps, M.all = true, 0, 0, all and true or false
    local limit = #M.Pending(all) * 3 + 5
    local function Step()
        if not M.running then return end
        if not (MailFrame and MailFrame:IsShown()) then return M.Stop() end
        M.steps = M.steps + 1
        if M.steps > limit then return M.Stop() end
        local list = M.Pending(M.all)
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
    local all = #M.Pending(true)
    if M.running then
        b:SetLabel(string.format(L["Stop (took %d)"], M.took or 0))
    else
        b:SetLabel(string.format(L["Take your auction house mail (%d)"], n))
    end
    b:FitText(24)
    b:SetShown((M.running and not M.all) or (not M.running and n > 0))
    -- (Update 109) and all of it: every letter's gold and things
    local a = M.allButton
    if a then
        a:SetLabel(M.running and M.all and string.format(L["Stop (took %d)"], M.took or 0) or string.format(L["Take all mail (%d)"], all))
        a:FitText(24)
        a:SetShown((M.running and M.all) or (not M.running and all > 0 and not OpenAllMail))
    end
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
    -- (Update 109) every letter (where the game has no Open All of its own)
    local a = UI.Button(host, "", 10, 22, "default", function() M.Take(true) end)
    a:SetFrameStrata("HIGH")
    a:SetPoint("BOTTOM", b, "TOP", 0, 4)
    a:SetTip(L["Take all mail"], L["Every letter's gold and things, a letter at a time. Never cash-on-delivery or GM mail; one bag slot stays free. Click again to stop."])
    M.allButton = a
    return b
end

FT.On("MAIL_SHOW", function()
    C_Timer.After(0.3, function()
        if Build() then M.Draw() end
    end)
end)
FT.On("MAIL_INBOX_UPDATE", function() if M.button then FT.Debounce("flipMail", 0.2, M.Draw) end end)
FT.On("MAIL_CLOSED", function() M.running = false if M.button then M.button:Hide() end if M.allButton then M.allButton:Hide() end end)

---------------------------------------------------------------------------
-- (Update 109) mail on every character: when each one's mail runs out (read at its mailbox), and its gold waiting.
-- At login, once a day: a character's mail with things or gold in it that goes back or is lost within 3 days.
-- /wolf mail: every character's mailbox gold and its soonest expiry.
---------------------------------------------------------------------------
M.WARN_DAYS = 3
function M.ReadExpiry()
    if not (FT.charKey and FT.db and GetInboxNumItems and GetInboxHeaderInfo) then return end
    local soon
    for i = 1, GetInboxNumItems() or 0 do
        local _, _, _, _, money, cod, daysLeft, hasItem = GetInboxHeaderInfo(i)
        if daysLeft and ((money or 0) > 0 or (hasItem and hasItem ~= 0)) and not ((cod or 0) > 0) then
            local at = time() + math.floor(daysLeft * 86400)
            if not soon or at < soon then soon = at end
        end
    end
    FT.db.inv = FT.db.inv or {}
    local inv = FT.db.inv[FT.charKey] or {}
    FT.db.inv[FT.charKey] = inv
    inv.mailExpire = soon
end
FT.On("MAIL_INBOX_UPDATE", function() FT.Debounce("mailExpire", 0.5, M.ReadExpiry) end)
FT.On("MAIL_CLOSED", function() pcall(M.ReadExpiry) end)

-- { {name, gold, expire} } for your characters on this side, gold first
function M.Characters()
    local out = {}
    for guid, c in pairs(FT.db and FT.db.chars or {}) do
        if FT.SameSide(c.side) then
            local inv = FT.db.inv and FT.db.inv[guid]
            local gold = FT.Port and FT.Port.MailGold and FT.Port.MailGold(guid) or 0
            local exp = inv and inv.mailExpire
            if gold > 0 or exp then out[#out + 1] = { name = c.name or "?", gold = gold, expire = exp, guid = guid } end
        end
    end
    table.sort(out, function(a, b) return a.gold > b.gold end)
    return out
end
-- the characters whose mail runs out within WARN_DAYS: { {name, days} }
function M.Expiring()
    local out = {}
    for _, x in ipairs(M.Characters()) do
        if x.expire and x.expire - time() <= M.WARN_DAYS * 86400 then
            out[#out + 1] = { name = x.name, days = math.max(0, math.floor((x.expire - time()) / 86400)) }
        end
    end
    return out
end
local function DaysText(d) return d < 1 and L["today"] or (d == 1 and L["in 1 day"] or string.format(L["in %d days"], d)) end
M.DaysText = DaysText
function M.Report()
    local list = M.Characters()
    if #list == 0 then FT.Tell(L["No mail known on your characters: open each one's mailbox once."]) return end
    for _, x in ipairs(list) do
        local bits = { x.name }
        if x.gold > 0 then bits[#bits + 1] = FT.Money(math.floor(x.gold), "gold") .. " " .. L["waiting"] end
        if x.expire then bits[#bits + 1] = FT.C(x.expire - time() <= M.WARN_DAYS * 86400 and "orange" or "dim",
            string.format(L["mail runs out %s"], DaysText(math.max(0, math.floor((x.expire - time()) / 86400))))) end
        FT.Tell(table.concat(bits, "  ·  "))
    end
end
if FT.LoginOffer then
    FT.LoginOffer(function()
        if not FT.db then return end
        FT.db.told = FT.db.told or {}
        local today = FT.Day and FT.Day() or date("%Y%m%d")
        if FT.db.told.mailExpire == today then return end
        local list = M.Expiring()
        if #list == 0 then return end
        local bits = {}
        for _, x in ipairs(list) do bits[#bits + 1] = x.name .. " (" .. DaysText(x.days) .. ")" end
        FT.Say(1, string.format(L["Mail running out: %s. Visit a mailbox on them, or it goes back."], table.concat(bits, ", ")),
            function() FT.db.told.mailExpire = today end)
    end)
end
