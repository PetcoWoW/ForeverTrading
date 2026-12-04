-- Wolf: a spare file (Update 76.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 80) what the character you're on makes. Gold today and this session, per character: what it picked up
-- (loot, quests, the vendor, sales) less what it spent. Gold mailed between your own characters isn't counted either
-- way (a bank alt sending to your main made nothing). Today's top strip says it for an alt you're leveling or a bank
-- alt; your main keeps the usual. Which is which: worked out (your highest level is your main, under level 10 is a
-- bank alt), or set in Settings > Basics > This character.
local L = FT.L
local CG = {}
FT.CharGold = CG

local session = { start = nil, own = 0 }
local snap = {} -- the open mailbox: letter -> { sender, money } (to know whose gold you take)

local function Me() return FT.charKey and FT.db and FT.db.chars[FT.charKey] end

local function Today(c)
    local day = FT.Day()
    if not c.gday or c.gday.day ~= day then
        c.gday = { day = day, start = c.money or GetMoney(), own = 0 }
    end
    return c.gday
end

-- moving gold between your own characters: +sent (it left without being spent), -taken (it came without being made)
local function Own(delta)
    local c = Me()
    if not c then return end
    Today(c).own = Today(c).own + delta
    session.own = session.own + delta
end

FT.On("FT_LOGIN", function()
    local c = Me()
    if not c then return end
    session.start, session.own, session.t = GetMoney(), 0, time()
    Today(c)
    FT.S.charRole = c.role or "auto"
end)

-- sent: the letter to one of yours that went out (Sources/Game.lua keeps it as "in transit")
FT.On("MAIL_SEND_SUCCESS", function()
    C_Timer.After(0, function()
        local t = FT.db and FT.db.transit
        local last = t and t[#t]
        if last and last.from == FT.charKey and (last.gold or 0) > 0 and not last.countedGold then
            last.countedGold = true
            Own(last.gold)
        end
    end)
end)

-- taken: gold off a letter from one of yours
local function Snap()
    wipe(snap)
    for i = 1, (GetInboxNumItems and GetInboxNumItems() or 0) do
        local _, _, sender, _, money, cod = GetInboxHeaderInfo(i)
        if sender and (money or 0) > 0 and not ((cod or 0) > 0) then snap[i] = { sender = sender, money = money } end
    end
end
FT.On("MAIL_SHOW", Snap)
FT.On("MAIL_INBOX_UPDATE", function() FT.Debounce("charGoldSnap", 0.3, Snap) end)
local function Took(i)
    local s = type(i) == "number" and snap[i]
    if not s then return end
    snap[i] = nil
    if FT.Game and FT.Game.OwnChar and FT.Game.OwnChar(s.sender) then Own(-s.money) end
end
if hooksecurefunc then
    for _, name in ipairs({ "TakeInboxMoney", "AutoLootMailItem" }) do
        if _G[name] then pcall(hooksecurefunc, name, Took) end
    end
end

-- what this character made today and this session (copper; nil before log-in)
function CG.Made()
    local c = Me()
    if not c then return nil end
    local now = GetMoney()
    local d = Today(c)
    return now - d.start + d.own, session.start and (now - session.start + session.own) or nil
end

-- "main", "alt" (leveling or not your main), "bank"
local MAX_LEVEL = 60
function CG.Role(guid)
    guid = guid or FT.charKey
    local c = FT.db and FT.db.chars[guid]
    if not c then return "main" end
    if c.role and c.role ~= "auto" then return c.role end
    if (tonumber(c.level) or 0) > 0 and (tonumber(c.level) or 0) < 10 then return "bank" end
    -- your main: the highest level on this server and side, then the most gold
    local best, bestL, bestM
    for g, x in pairs(FT.db.chars) do
        if x.side == c.side then
            local lv, m = tonumber(x.level) or 0, tonumber(x.money) or 0
            if not best or lv > bestL or (lv == bestL and m > bestM) then best, bestL, bestM = g, lv, m end
        end
    end
    return best == guid and "main" or "alt"
end

-- the strip's words for the character you're on (nil: your main - the usual)
function CG.Line()
    local c = Me()
    if not c then return nil end
    local role = CG.Role()
    if role == "main" then return nil end
    local today, sess = CG.Made()
    if not today then return nil end
    local function S(v) return FT.C(v >= 0 and "up" or "down", (v >= 0 and "+" or "-") .. FT.Money(math.abs(v), "gold")) end
    local who = role == "bank" and string.format(L["%s (bank)"], c.name or "?")
        or ((tonumber(c.level) or 0) < MAX_LEVEL and string.format(L["%s, level %d"], c.name or "?", tonumber(c.level) or 0) or (c.name or "?"))
    local bits = { FT.C("text", who), S(today) .. " " .. L["today"] }
    if sess and sess ~= today then bits[#bits + 1] = S(sess) .. " " .. L["this session"] end
    return table.concat(bits, FT.C("dim", "  ·  "))
end

FT.On("PLAYER_LEVEL_UP", function(level)
    local c = Me()
    if c then c.level = tonumber(level) or UnitLevel("player") end
end)

-- (Update 80) the item page's Web: the item in the middle, what it goes into on the right (gold), what it's made from
-- on the left (blue), what's like it above and below (purple), each with its price against its usual. A click on one
-- opens it, so you can walk the web. (FT.Compare.Web has the data.)
local UI = FT.UI
local REL_COLOR = { into = "accent", from = "blue", like = "purple", crate = "orange" }
local REL_WORD = { into = "goes into", from = "made from", like = "like it", crate = "fills a Waylaid Crate" }

local function Node(parent)
    local n = CreateFrame("Button", nil, parent)
    n:SetSize(132, 40)
    UI.Fill(n, "bg1", 0.96)
    n.edge = UI.Border(n, "line")
    n.icon = UI.Icon(n, 24)
    n.icon:SetPoint("LEFT", 6, 0)
    n.name = UI.Text(n, 10, "text")
    n.name:SetPoint("TOPLEFT", n.icon, "TOPRIGHT", 6, 1)
    n.name:SetPoint("RIGHT", -5, 0)
    n.price = UI.Text(n, 10, "muted")
    n.price:SetPoint("BOTTOMLEFT", n.icon, "BOTTOMRIGHT", 6, -1)
    n.price:SetPoint("RIGHT", -5, 0)
    n:SetScript("OnClick", function(self) if self.id then FT.OpenItem(self.id) end end)
    n:SetScript("OnEnter", function(self)
        if not self.id then return end
        UI.TipItem(self, self.id)
        GameTooltip:AddLine(" ")
        if self.x and self.x.rel then
            GameTooltip:AddLine(FT.L[REL_WORD[self.x.rel]] .. (self.x.note and ("  ·  " .. self.x.note) or ""), 0.85, 0.87, 0.9, true)
        end
        local line = FT.Compare.Line(self.id)
        if line then GameTooltip:AddLine(line, 0.85, 0.87, 0.9, true) end
        GameTooltip:AddLine(FT.L["Click: its page (and its web)"], 0.6, 0.64, 0.7)
        GameTooltip:Show()
    end)
    n:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return n
end

local function PriceText(id)
    local st = FT.An.Stats(id)
    if not (st and st.price) then return FT.C("dim", FT.L["no price"]) end
    local t = FT.Money(st.price, "short")
    local usual = st.fair or st.avg
    if usual and usual > 0 then
        local d = st.price / usual - 1
        if math.abs(d) >= 0.03 then t = t .. " " .. FT.C(d < 0 and "up" or "down", (d < 0 and "-" or "+") .. math.floor(math.abs(d) * 100 + 0.5) .. "%") end
    end
    return t
end

function UI.Web(parent)
    local w = CreateFrame("Frame", nil, parent)
    UI.Fill(w, "bg0", 0.4)
    w.nodes, w.lines = {}, {}
    w.center = Node(w)
    w.center:SetSize(150, 44)
    w.center.edge = UI.Border(w.center, "accent", 0.9)
    w.legend = UI.Text(w, 10, "dim")
    w.legend:SetPoint("BOTTOMLEFT", 8, 6)
    w.legend:SetText(FT.C("blue", FT.L["made from"]) .. FT.C("dim", "  ·  ") .. FT.C("accent", FT.L["goes into"]) .. FT.C("dim", "  ·  ")
        .. FT.C("purple", FT.L["like it"]) .. FT.C("dim", "  ·  ") .. FT.C("orange", FT.L["crates"]) .. FT.C("dim", "  ·  " .. FT.L["click one to walk the web"]))
    w.empty = UI.Text(w, 12, "dim", "CENTER")
    w.empty:SetPoint("CENTER", 0, -50)

    function w:Set(id)
        self.id = id
        self:Draw()
    end

    function w:Draw()
        local id = self.id
        if not id then return end
        local W, H = self:GetWidth(), self:GetHeight()
        if not W or W <= 0 then return end
        local list = FT.Compare.Web(id)
        local cx, cy = W / 2, H / 2 + 8
        local c = self.center
        c.id, c.x = id, nil
        c.icon:SetItem(id)
        UI.FitBits(c.name, FT.ItemText(id, 22))
        c.price:SetText(PriceText(id))
        c:ClearAllPoints()
        c:SetPoint("CENTER", self, "BOTTOMLEFT", cx, cy)
        -- each kind on its side: into right, from left, like above and below
        local groups = { into = {}, from = {}, like = {}, crate = {} }
        for _, x in ipairs(list) do table.insert(groups[x.rel], x) end
        local placed = {}
        local rx, ry = W / 2 - 80, H / 2 - 36
        local function Arc(xs, a0, a1)
            local n = #xs
            for i, x in ipairs(xs) do
                local a = n == 1 and (a0 + a1) / 2 or a0 + (a1 - a0) * (i - 1) / (n - 1)
                local rad = math.rad(a)
                placed[#placed + 1] = { x = x, px = cx + math.cos(rad) * rx, py = cy + math.sin(rad) * ry }
            end
        end
        -- (Update 80) the crates it fills join what it goes into, on the right (in orange)
        local right = {}
        for _, x in ipairs(groups.into) do right[#right + 1] = x end
        for _, x in ipairs(groups.crate) do right[#right + 1] = x end
        Arc(right, #right > 4 and 60 or 50, #right > 4 and -60 or -50)
        Arc(groups.from, 130, 230)
        local likeTop, likeBottom = {}, {}
        for i, x in ipairs(groups.like) do table.insert(i % 2 == 1 and likeTop or likeBottom, x) end
        Arc(likeTop, 75, 105)
        Arc(likeBottom, 255, 285)
        for i, p in ipairs(placed) do
            local n = self.nodes[i] or Node(self)
            self.nodes[i] = n
            n.id, n.x = p.x.id, p.x
            n.icon:SetItem(p.x.id)
            UI.FitBits(n.name, FT.ItemText(p.x.id, 20))
            n.price:SetText(PriceText(p.x.id))
            n:ClearAllPoints()
            n:SetPoint("CENTER", self, "BOTTOMLEFT", p.px, p.py)
            n:Show()
            local l = self.lines[i] or UI.NewLine(self, "BACKGROUND")
            self.lines[i] = l
            UI.PlaceLine(l, cx, cy, p.px, p.py, 1.5, REL_COLOR[p.x.rel], 0.55)
        end
        for i = #placed + 1, #self.nodes do self.nodes[i]:Hide() end
        for i = #placed + 1, #self.lines do UI.HideLine(self.lines[i]) end
        self.empty:SetShown(#placed == 0)
        self.empty:SetText(FT.L["Nothing tied to it has a price yet."])
    end
    w:SetScript("OnSizeChanged", function(self) self:Draw() end)
    return w
end

---------------------------------------------------------------------------
-- (Update 85, Jay) Today on a leveling alt. Your main's Today is the money desk; on an alt you're leveling it says
-- what helps on the road: this session's gold and gold an hour, the next gold goal (riding), a farm near you, what's
-- worth gathering on your route, what to mail your main, and what you picked up - each tagged SELL (worth more on the
-- auction house than at a vendor) or MAIL (your main crafts with it, or its leveling route takes it).
---------------------------------------------------------------------------
local MAX = 60
-- (WoW Forever's riding: Apprentice at 40 is 100 gold with your first mount; Journeyman at 60, 1,000 gold - the
-- trainers' prices before a reputation discount; Method, Warcraft Tavern, Dec 2026)
local GOALS = { { level = 40, gold = 1000000, name = "Riding at 40" }, { level = 60, gold = 10000000, name = "Riding at 60" } }
CG.GOALS = GOALS

-- leveling: an alt (not your main, not a bank alt) under the level cap
function CG.Leveling()
    local c = Me()
    if not c then return false end
    local lv = tonumber(c.level) or (UnitLevel and UnitLevel("player")) or MAX
    -- (Update 89) the book's read of the character (Extra/Logic20.lua), your pick on Today's chips included
    if FT.Book and FT.Book.Mode then return FT.Book.Mode() == "level" and lv < MAX, lv end
    if CG.Role() ~= "alt" then return false end
    return lv < MAX, lv
end

-- this session: what it made, for how long, gold an hour (nil before ten minutes)
function CG.Session()
    if not session.start then return nil end
    local made = GetMoney() - session.start + session.own
    local secs = time() - (session.t or time())
    local hour = secs >= 600 and made * 3600 / secs or nil
    return made, secs, hour
end

-- the next gold goal: { name, gold (copper), have, left, hours (at this session's pace) }
function CG.Goal()
    local ok, lv = CG.Leveling()
    if not ok then return nil end
    for _, g in ipairs(GOALS) do
        if lv < g.level then
            local have = GetMoney()
            local left = math.max(0, g.gold - have)
            local _, _, hour = CG.Session()
            return { name = L[g.name], gold = g.gold, have = have, left = left, levels = g.level - lv,
                hours = (hour and hour > 0 and left > 0) and left / hour or nil }
        end
    end
    return nil
end

local function Zone() return (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or "" end
local function Worth(id) local p = FT.Price(id); local s = FT.An.Stats(id); return p, s and s.sales and s.sales.perDay or 0 end

-- a spot of an item for your level: in the zone you're in first, then the closest to your level
local function SpotFor(entry, lv, here)
    local best, bestScore
    for _, sp in ipairs(entry.spots or {}) do
        local lo, hi = sp[2], sp[3]
        if lo and hi and lv >= lo - 3 and lv <= hi + 3 then
            local score = (sp[1] == here and 100 or 0) - math.abs(lv - (lo + hi) / 2)
            if not bestScore or score > bestScore then best, bestScore = sp, score end
        end
    end
    return best, bestScore
end

-- what's worth farming near you: cloth, leather (with a skinner) and elementals from mobs of your level, by the gold
-- they move a day; { id, zone, what, price, here }
function CG.Farm()
    local ok, lv = CG.Leveling()
    if not ok then return nil end
    local here, mine = Zone(), (FT.Me and FT.Me.MyProfs()) or {}
    local best, bestV
    for id, e in pairs(FT.FarmSpots or {}) do
        if type(id) == "number" and type(e) == "table" and (e.kind == "cloth" or e.kind == "elemental" or (e.kind == "leather" and (mine.Skinning or 0) > 0)) then
            local sp = SpotFor(e, lv, here)
            local p, perDay = Worth(id)
            if sp and p and perDay >= 5 then
                local v = p * math.min(perDay, 500) * (sp[1] == here and 2 or 1)
                if not bestV or v > bestV then best, bestV = { id = id, zone = sp[1], what = sp[4], price = p, here = sp[1] == here }, v end
            end
        end
    end
    return best
end

-- what this character can gather on its route: herbs and ore its skill picks, in the zones of its level
function CG.Gather()
    local ok, lv = CG.Leveling()
    if not ok then return nil end
    local here, mine = Zone(), (FT.Me and FT.Me.MyProfs()) or {}
    local skills = { herb = mine.Herbalism or 0, ore = mine.Mining or 0 }
    if skills.herb == 0 and skills.ore == 0 then return nil end
    local best, bestV
    for id, e in pairs(FT.FarmSpots or {}) do
        local sk = type(e) == "table" and skills[e.kind]
        if type(id) == "number" and sk and sk > 0 and sk >= (e.skill or 1) then
            local sp = SpotFor(e, lv, here)
            local p, perDay = Worth(id)
            if sp and p and perDay >= 5 then
                local v = p * math.min(perDay, 500) * (sp[1] == here and 2 or 1)
                if not bestV or v > bestV then best, bestV = { id = id, zone = sp[1], price = p, perDay = perDay, here = sp[1] == here }, v end
            end
        end
    end
    return best
end

-- your main: its key and record (nil: none known)
function CG.Main()
    for g, c in pairs(FT.db and FT.db.chars or {}) do
        if FT.SameSide(c.side) and CG.Role(g) == "main" then return g, c end
    end
    return nil
end

-- what your main wants of an item: "crafts" (a recipe of its professions takes it) or nil
function CG.MainWants(id)
    local _, main = CG.Main()
    local profs = main and type(main.profs) == "table" and main.profs
    if not profs then return nil end
    for _, r in ipairs((FT.Craft and FT.Craft.UsedIn and FT.Craft.UsedIn(id)) or {}) do
        local rank = r.prof and profs[r.prof]
        if type(rank) == "number" and rank > 0 then return r.prof end
    end
    return nil
end

-- From this trip: this character's bags, each SELL (the auction house pays more than a vendor) or MAIL (your main
-- crafts with it); the rest (grays, vendor junk) is one line. -> rows, AH total, vendor total, junk count, junk value
function CG.Trip()
    local out, ah, vend, junk, junkV = {}, 0, 0, 0, 0
    local inv = FT.charKey and FT.db.inv and FT.db.inv[FT.charKey]
    for id, n in pairs(inv and inv.bags or {}) do
        if type(id) == "number" and type(n) == "number" and n > 0 and (not FT.Tradeable or FT.Tradeable(id)) then
            -- (85.1 fix: "FT.GetItemInfo and FT.GetItemInfo(id)" kept only the first value: the vendor price was lost)
            local sell
            if FT.GetItemInfo then sell = select(11, FT.GetItemInfo(id)) end
            local vendorEach = tonumber(sell) or 0
            local p = FT.Price(id)
            local prof = CG.MainWants(id)
            vend = vend + vendorEach * n
            if prof then
                out[#out + 1] = { id = id, qty = n, value = (p or vendorEach) * n, signal = "MAIL", label = L["MAIL"], prof = prof,
                    reason = string.format(L["Your main's %s takes it"], L[prof] or prof) .. (p and FT.C("dim", "  ·  " .. string.format(L["or the AH at %s"], FT.Money(p, "short"))) or "") }
                ah = ah + (p or vendorEach) * n
            elseif p and p > vendorEach * 1.15 then
                out[#out + 1] = { id = id, qty = n, value = p * n, signal = "SELL", strength = 2,
                    reason = string.format(L["The AH pays %s, a vendor %s"], FT.Money(p * n, "short"), FT.Money(vendorEach * n, "short")) }
                ah = ah + p * n
            else
                junk, junkV = junk + 1, junkV + vendorEach * n
                ah = ah + vendorEach * n
            end
        end
    end
    local grays, grayV = 0, 0
    if FT.GrayValue then grays, grayV = FT.GrayValue() end
    junk, junkV, vend = junk + grays, junkV + grayV, vend + grayV
    ah = ah + grayV
    table.sort(out, function(a, b) if (a.signal == "SELL") ~= (b.signal == "SELL") then return a.signal == "SELL" end return a.value > b.value end)
    return out, ah, vend, junk, junkV
end

-- picked up this session: your best drop first; { id, qty, value, what }, total
function CG.Picked()
    local got = FT.Eye and FT.Eye.LootedSession and FT.Eye.LootedSession() or {}
    local out, total = {}, 0
    for id, n in pairs(got) do
        local v = FT.Worth(id)
        if v and v * n >= 1 and not FT.IsGray(id) then
            local st = FT.An.Stats(id)
            local ch = st and st.ch1
            out[#out + 1] = { id = id, qty = n, sort = v * n, value = FT.Money(math.floor(v * n), "gold"),
                what = ch and math.abs(ch) >= 0.01 and FT.C(ch >= 0 and "up" or "down", FT.An.Pc(ch) .. " " .. L["today"]) or FT.C("dim", L["steady"]) }
            total = total + v * n
        end
    end
    table.sort(out, function(a, b) return a.sort > b.sort end)
    if out[1] then out[1].what = FT.C("accent", L["best drop"]) .. FT.C("dim", "  ·  ") .. (out[1].what or "") end
    while #out > 30 do table.remove(out) end
    return out, total
end
