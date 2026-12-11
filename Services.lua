-- Wolf: Make gold > Services (Update 124; it was Enchanting). Jay: "not everyone who uses the add-on has enchanting".
-- What people pay a player to do, not to buy: enchants, transmutes, portals, opening lockboxes, crafting with the
-- customer's materials. Wolf counts what trade asks for while you're online (the same reading as the enchanting
-- customers' line, Extra/UI2.lua, for every enchant, known or not), says which of them you (or an alt) can do, what to
-- charge, and what to learn next; the trades where a customer's item sat in the "will not be traded" slot and money
-- came back are your customers and tips. For an enchanter, the disenchant loop: greens under what they break into.
local _, FT = ...
local L = FT.L

local SV = {}
FT.Services = SV

local DAY = 86400
local KEEP_DAYS = 21
local AGAIN = 10 * 60 -- one person asking for the same thing again within 10 minutes counts once

-- the services that aren't enchants: { key, label, words a request uses, who can do it }
local OTHER = {
    { key = "portal", label = "Portals", words = { "portal", "port to", "mage port", "lf mage", "lf port", "need a port", "need port", "port pls", "port plz" } },
    { key = "lockpick", label = "Opening lockboxes", words = { "lockpick", "lock pick", "lockbox", "lock box", "junkbox", "pick a box", "open a box", "open my box", "open box", "lf rogue to open" } },
    { key = "transmute", label = "Transmutes", words = { "transmute", "xmute", "trans arcanite", "arcanite transmute" } },
}
local CRAFT = {
    Tailoring = { "tailor", "tailoring" }, Blacksmithing = { "blacksmith", "bs", "smith" }, Leatherworking = { "leatherworker", "leatherworking", "lw" },
    Alchemy = { "alchemist", "alch", "alchemy" }, Engineering = { "engineer", "engi", "engineering" }, Jewelcrafting = { "jewelcrafter", "jc", "jewelcrafting" },
}
SV.OTHER = OTHER

function SV.DB()
    FT.db.services = FT.db.services or {}
    local d = FT.db.services
    d.asked = d.asked or {}
    d.trades = d.trades or {}
    return d
end

local function Today() return math.floor(time() / DAY) end

-- a message, read: the service key it asks for ("e:<enchant>", "enchanter", "portal", "lockpick", "transmute",
-- "craft:<profession>"), nil when it isn't a request
function SV.Read(msg)
    local CU = FT.Customers
    if not (CU and type(msg) == "string") or FT.Secret(msg) then return nil end
    local t = " " .. FT.Fold(msg):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|h", " ") .. " "
    if CU.AnyOf(t, CU.SELLER) or t:find(" wts ", 1, true) then return nil end
    local asking = CU.AnyOf(t, CU.ASK)
    if not asking then return nil end
    for _, o in ipairs(OTHER) do
        for _, w in ipairs(o.words) do if t:find(w, 1, true) then return o.key end end
    end
    -- an enchant: by its words, with "ench" said or its slot named (so "need stam" alone isn't one)
    local ench = t:find("ench", 1, true) or t:find("chant", 1, true)
    local r = CU.Read(msg, CU.All())
    if r and r.enchant then
        local slotSaid = false
        for _, ws in ipairs(r.enchant.slot) do for _, w in ipairs(ws) do if CU.Has(t, w) then slotSaid = true break end end end
        if ench or slotSaid then return "e:" .. tostring(r.enchant.rid) end
    end
    if ench then return "enchanter" end
    -- "LF tailor", "need a bs": a crafter
    if t:find("lf ", 1, true) or t:find("looking for", 1, true) or t:find("need a", 1, true) or t:find("anyone", 1, true) then
        for prof, words in pairs(CRAFT) do
            for _, w in ipairs(words) do if CU.Has(t, w) then return "craft:" .. prof end end
        end
    end
    return nil
end

local seen = {}
function SV.Heard(msg, sender)
    if not (msg and sender) or FT.Secret(msg) or FT.Secret(sender) then return end
    local who = Ambiguate and Ambiguate(sender, "short") or sender:match("^[^-]+") or sender
    if who == (UnitName and UnitName("player")) then return end
    local key = SV.Read(msg)
    if not key then return end
    local now = time()
    local k = who .. "|" .. key
    if seen[k] and now - seen[k] < AGAIN then return end
    seen[k] = now
    local d = SV.DB()
    local day = Today()
    local a = d.asked[key] or {}
    d.asked[key] = a
    a[day] = (a[day] or 0) + 1
    FT.Fire("FT_SERVICES_ASKED", key)
    return key
end
for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_SAY", "CHAT_MSG_YELL" }) do
    FT.On(ev, function(msg, sender) SV.Heard(msg, sender) end)
end

-- the asks older than three weeks go
local function Trim()
    local d = SV.DB()
    local cut = Today() - KEEP_DAYS
    for key, a in pairs(d.asked) do
        local any = false
        for day in pairs(a) do if day < cut then a[day] = nil else any = true end end
        if not any then d.asked[key] = nil end
    end
    for i = #d.trades, 1, -1 do if (d.trades[i].t or 0) < time() - KEEP_DAYS * DAY then table.remove(d.trades, i) end end
end
FT.On("PLAYER_LOGIN", function() FT.Safe(Trim) end)

function SV.Asked(key, days)
    local a = SV.DB().asked[key]
    if not a then return 0 end
    local n, from = 0, Today() - (days or 7) + 1
    for day, c in pairs(a) do if day >= from then n = n + c end end
    return n
end

---------------------------------------------------------------------------
-- What you (and your alts on this side) can do
---------------------------------------------------------------------------
-- { enchants = { [rid] = who }, transmute = who, craft = { [prof] = who }, portal = who, lockpick = who }
function SV.Can()
    local out = { enchants = {}, craft = {}, transmutes = {} }
    local byName = {}
    for rid, d in pairs(FT.ENCHANT_DB or {}) do if type(d[1]) == "string" then byName[FT.Fold(d[1])] = rid end end
    local me = FT.charKey
    for guid, profs in pairs(FT.db.recipes or {}) do
        local c = FT.db.chars and FT.db.chars[guid]
        if c and FT.SameSide(c.side) and type(profs) == "table" then
            local who = guid == me and L["you"] or c.name or "?"
            for prof, book in pairs(profs) do
                local key = FT.ProfKey(prof)
                for _, r in ipairs(type(book) == "table" and book.list or {}) do
                    local name = type(r) == "table" and r.name
                    if type(name) == "string" then
                        local rid = byName[FT.Fold(name)]
                        if rid then
                            if not out.enchants[rid] or guid == me then out.enchants[rid] = who end
                        elseif name:find("^Transmute") then
                            out.transmute = (guid == me or not out.transmute) and who or out.transmute
                            out.transmutes[name] = who
                        elseif CRAFT[key] then
                            out.craft[key] = (guid == me or not out.craft[key]) and who or out.craft[key]
                        end
                    end
                end
            end
        end
    end
    for guid, c in pairs(FT.db.chars or {}) do
        if FT.SameSide(c.side) then
            local who = guid == me and L["you"] or c.name or "?"
            local lv = tonumber(c.level) or 0
            if c.classFile == "MAGE" and lv >= 40 and (not out.portal or guid == me) then out.portal = who end
            if c.classFile == "ROGUE" and lv >= 16 and (not out.lockpick or guid == me) then out.lockpick = who end
        end
    end
    return out
end

local function EnchantName(rid)
    local d = FT.ENCHANT_DB and FT.ENCHANT_DB[rid]
    return d and d[1]
end
function SV.Short(name) return (name or ""):gsub("^Enchant%s+", "") end

-- the asks this week, one row each: { key, label, asked, mats, tip, who (can do it), rid, learn }
-- the most asked first; with nothing heard yet, the enchants raiders and PvPers buy most that you know (asked 0)
function SV.Rows()
    local can = SV.Can()
    local rows, seenKey = {}, {}
    local function Row(key)
        if seenKey[key] then return end
        seenKey[key] = true
        local x = { key = key, asked = SV.Asked(key, 7) }
        local rid = tonumber(key:match("^e:(%d+)$"))
        if rid then
            x.rid = rid
            x.label = SV.Short(EnchantName(rid))
            x.who = can.enchants[rid]
            local c = FT.Customers and FT.Customers.Charge(rid)
            if c then x.mats, x.tip = c.mats, c.tip end
            x.learn = not x.who
        elseif key == "enchanter" then
            x.label, x.who = L["An enchanter, any enchant"], next(can.enchants) and (can.enchants[next(can.enchants)]) or nil
        elseif key:find("^craft:") then
            local prof = key:sub(7)
            x.label, x.who = string.format(L["A %s, their materials"], L[prof]:lower()), can.craft[prof]
        else
            for _, o in ipairs(OTHER) do if o.key == key then x.label = L[o.label] end end
            x.who = can[key]
        end
        rows[#rows + 1] = x
    end
    for key in pairs(SV.DB().asked) do if SV.Asked(key, 7) > 0 then Row(key) end end
    if #rows == 0 then
        for name in pairs(FT.Enchant and FT.Enchant.POPULAR or {}) do
            for rid, who in pairs(can.enchants) do if EnchantName(rid) == name and who then Row("e:" .. rid) end end
        end
    end
    table.sort(rows, function(a, b)
        if a.asked ~= b.asked then return a.asked > b.asked end
        return (a.label or "") < (b.label or "")
    end)
    return rows
end

-- learn next: the most asked enchant nobody on this side knows (asked at least 3 times this week)
function SV.LearnNext(rows)
    for _, x in ipairs(rows or SV.Rows()) do
        if x.learn and x.asked >= 3 then return x end
    end
end

---------------------------------------------------------------------------
-- Customers: a trade where their item sat in the "will not be traded" slot (an enchant, a lockbox) and money came to
-- you. Read as the trade is accepted, kept when the game says it went through.
---------------------------------------------------------------------------
local pending
FT.On("TRADE_ACCEPT_UPDATE", function()
    if not (GetTradeTargetItemInfo and GetTargetTradeMoney) then return end
    local name = GetTradeTargetItemInfo(7)
    local money = tonumber(GetTargetTradeMoney()) or 0
    if name and not FT.Secret(name) then
        pending = { t = time(), money = money, item = name, who = UnitName and UnitName("NPC") or nil }
    else
        pending = nil
    end
end)
FT.On("TRADE_CLOSED", function() if C_Timer then C_Timer.After(1, function() pending = nil end) end end)
FT.On("UI_INFO_MESSAGE", function(_, msg)
    if pending and msg and not FT.Secret(msg) and msg == ERR_TRADE_COMPLETE then
        local d = SV.DB()
        if FT.Secret(pending.who) then pending.who = nil end
        -- one trade once (the same trade read twice is the same second, item and money)
        local last = d.trades[#d.trades]
        if not (last and last.t == pending.t and last.item == pending.item and last.money == pending.money) then
            d.trades[#d.trades + 1] = pending
        end
        pending = nil
        FT.Fire("FT_SERVICES_ASKED")
    end
end)

-- the last days' customers: n, tips (copper)
function SV.Customers(days)
    local n, tips, cut = 0, 0, time() - (days or 7) * DAY
    for _, x in ipairs(SV.DB().trades) do
        if (x.t or 0) >= cut then n, tips = n + 1, tips + (x.money or 0) end
    end
    return n, tips
end

---------------------------------------------------------------------------
-- The disenchant loop (an enchanter on this side): greens listed under what they break into, up to 25, the best first
-- { n, buy, back, left, items = { { id, qty, max } } }; nil: no enchanter, or nothing worth it now
---------------------------------------------------------------------------
SV.LOOP_MAX = 25
function SV.Loop()
    local E = FT.Enchant
    if not (E and E.Skill and E.Skill()) then return nil end
    local deals = E.Deals() or {}
    local n, buy, back, items = 0, 0, 0, {}
    for _, x in ipairs(deals) do
        if n >= SV.LOOP_MAX then break end
        n = n + 1
        buy = buy + (x.cost or 0)
        back = back + (x.target or 0)
        items[#items + 1] = { id = x.id, qty = 1, max = math.floor((x.unit or 0) * 1.02) }
    end
    if n == 0 then return { n = 0, buy = 0, back = 0, left = 0, items = items, skill = E.Skill() } end
    return { n = n, buy = buy, back = back, left = back - buy, items = items, skill = E.Skill() }
end
function SV.ShopLoop()
    local l = SV.Loop()
    if not (l and l.n > 0) then return 0 end
    return FT.Shop.Set(L["Disenchant loop"], l.items)
end
