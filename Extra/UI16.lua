-- Wolf: mail. (Update 123, Jay: "remove the mail thing") the mailbox buttons are gone - Flip's "Take your auction
-- house mail" (89.5) and "Take all mail" (109): the game's own Open All does it. What stays: when each character's
-- mail runs out, and its gold waiting (Today's mailbox line, /wolf mail).
local _, FT = ...
local L = FT.L

local M = {}
FT.FlipMail = M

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
