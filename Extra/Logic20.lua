-- Wolf: The Desk by character (Update 89, Jay: "put yourself in the perspective of a hedge fund manager... builds a
-- profile on every single player... a bank character is different, a leveling alt is different, a main is
-- different"). Wolf reads which kind of character you're on and gives that one its own book:
--   bank alt (low level, holds the goods, or the one usually at the auction house): sell calls on everything the
--     account holds, undercut reposts, dip buys, rare finds, and what to mail where. No farms, no leveling.
--   leveling alt: a farm and a gathering loop for its level, what to sell or mail from the trip, the riding goal.
--     No big positions.
--   main (the level cap): farms and dungeons, crafts from its professions (the account's materials included), the
--     raid and battleground calendar, sell calls.
-- Under it the account book: every position on every character of this realm and side, so a line can cross them
-- ("mail it to the bank alt: it sells there"). Each line has its gold, how sure Wolf is (Sure, Likely, A bet) and one
-- click to act; ranked by gold, 8 at most. The greeting says which kind Wolf read, and the Desk's chips change it.
-- Nothing is guessed here: every number comes from the page that already shows it (Holdings, the Sell and Buy
-- lists, Your auctions, Mass craft, Farm, Dungeons, the raid calendar); this file picks for the character and says it.
local _, FT = ...
local L = FT.L

local D = FT.Desk
if not D then return end
local B = {}
FT.Book = B

local MAX_LEVEL = 60
local CAP = 8                    -- lines on the Desk at most
local MIN_LINE = 5000            -- 50s: under it, not a line
local BANK_LEVEL = 20            -- under it, a character that holds the goods (or does the selling) is a bank alt
local BANK_SHARE, AH_SHARE = 0.3, 0.5
B.CAP, B.MIN_LINE = CAP, MIN_LINE
B.CONF = { [3] = { "Sure", "up" }, [2] = { "Likely", "accent" }, [1] = { "A bet", "orange" } }
B.WEIGHT = { [3] = 1, [2] = 0.8, [1] = 0.5 }

-- the auction house visits of each character: the one usually there does the selling
FT.On("AUCTION_HOUSE_SHOW", function()
    local c = FT.charKey and FT.db and FT.db.chars[FT.charKey]
    if c then c.ahN = (tonumber(c.ahN) or 0) + 1 end
end)

---------------------------------------------------------------------------
-- The account book: who's who on this realm and side
---------------------------------------------------------------------------
local bookCache, bookAt
for _, ev in ipairs({ "FT_INVENTORY_CHANGED", "FT_MARKET_READY", "FT_SOURCES_CHANGED", "FT_DESK_MODE" }) do
    FT.On(ev, function() bookCache = nil end)
end

-- the goods each character holds, at market prices: { [name] = copper }, total
local function GoodsBy()
    local by, total = {}, 0
    for _, h in ipairs((FT.Port.Rows())) do
        for name, c in pairs(h.chars or {}) do
            local v = (c.bags + c.bank + c.mail + c.post) * h.price
            by[name] = (by[name] or 0) + v
            total = total + v
        end
    end
    return by, total
end

-- what Wolf reads this character as, by itself: "bank", "level" or "main"
local function AutoMode(guid, c, goods, goodsTotal, ahTotal)
    local role = FT.CharGold and FT.CharGold.Role and FT.CharGold.Role(guid) or "main"
    local lv = tonumber(c.level) or MAX_LEVEL
    if role == "bank" then return "bank" end
    if lv < BANK_LEVEL then
        local share = goodsTotal > 0 and (goods[c.name or ""] or 0) / goodsTotal or 0
        local ah = ahTotal > 0 and (tonumber(c.ahN) or 0) / ahTotal or 0
        if share >= BANK_SHARE or (ah >= AH_SHARE and (tonumber(c.ahN) or 0) >= 3) then return "bank" end
    end
    if lv < MAX_LEVEL then return "level" end
    return "main"
end

-- { chars = { { key, name, level, mode, auto, picked, goods, gold, ahN } }, byKey, bank (key), main (key), goods, gold }
-- (what you are right now: a level up, a role picked in Settings or on Today's chips reads again at once)
local function Sig()
    local c = FT.charKey and FT.db.chars[FT.charKey]
    return c and table.concat({ tostring(c.level), tostring(c.role), tostring(c.desk), tostring(UnitLevel and UnitLevel("player")) }, ":") or ""
end
local bookSig
function B.Book()
    if bookCache and GetTime() - bookAt < 30 and bookSig == Sig() then return bookCache end
    bookSig = Sig()
    local goods, goodsTotal = GoodsBy()
    local ahTotal = 0
    for _, c in pairs(FT.db.chars or {}) do
        if FT.SameSide(c.side) then ahTotal = ahTotal + (tonumber(c.ahN) or 0) end
    end
    local out = { chars = {}, byKey = {}, goods = goodsTotal, gold = FT.Port.Gold() }
    for key, c in pairs(FT.db.chars or {}) do
        if FT.SameSide(c.side) and c.name then
            local auto = AutoMode(key, c, goods, goodsTotal, ahTotal)
            local x = { key = key, name = c.name, level = tonumber(c.level) or 0, auto = auto, picked = c.desk,
                mode = c.desk or auto, goods = goods[c.name] or 0, ahN = tonumber(c.ahN) or 0,
                gold = key == FT.charKey and (GetMoney and GetMoney() or 0) or (tonumber(c.money) or 0) }
            out.chars[#out.chars + 1] = x
            out.byKey[key] = x
        end
    end
    -- the bank: the bank alt with the most goods; the main: the highest level, then the most gold
    for _, x in ipairs(out.chars) do
        local b = out.bank and out.byKey[out.bank]
        if x.mode == "bank" and (not b or x.goods > b.goods) then out.bank = x.key end
        local m = out.main and out.byKey[out.main]
        if x.mode == "main" and (not m or x.level > m.level or (x.level == m.level and x.gold > m.gold)) then out.main = x.key end
    end
    table.sort(out.chars, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.name < b.name end)
    bookCache, bookAt = out, GetTime()
    return out
end

-- this character's mode, and whether Wolf worked it out (false: you picked it)
-- (89.5, Jay: "whatever you have on the main should just show for everybody... remove the other tabs") Today is the
-- main's book on every character; the account book still knows the bank alt, so a line can say "mail it there"
B.ONE = true
function B.Mode(guid)
    if B.ONE then return "main", true, "main" end
    guid = guid or FT.charKey
    local x = guid and B.Book().byKey[guid]
    if not x then return "main", true end
    return x.mode, x.picked == nil, x.auto
end

-- the Desk's chips: "auto" (Wolf's read), "bank", "level", "main"
function B.SetMode(v)
    local c = FT.charKey and FT.db.chars[FT.charKey]
    if not c then return end
    c.desk = (v == "bank" or v == "level" or v == "main") and v or nil
    bookCache = nil
    FT.Fire("FT_DESK_MODE")
end

local function NameOf(key) local x = key and B.Book().byKey[key] return x and x.name end
B.NameOf = NameOf

---------------------------------------------------------------------------
-- The lines. Each: { kind, group, title, why, gold (copper it should make), conf (3 sure, 2 likely, 1 a bet), go,
-- id, later (it pays when it sells), rate (a farm's gold an hour) }
---------------------------------------------------------------------------
local function Keep() return 1 - FT.Cut() end
local function PerDay(id) local r = FT.Sales.Rate(id) return r and r.perDay or 0 end
local function Money(v) return FT.Money(math.floor(v), "short") end

-- where an item is: how many here, and the others holding it ("Bankie 40, Alty 12")
local function Where(h, me)
    local here, others, n = 0, {}, 0
    for name, c in pairs(h.chars or {}) do
        local q = c.bags + c.bank + c.mail + c.post
        if name == me.name then here = q elseif q > 0 then others[#others + 1] = { name, q } n = n + q end
    end
    table.sort(others, function(a, b) return a[2] > b[2] end)
    local bits = {}
    for i = 1, math.min(2, #others) do bits[i] = others[i][1] end
    return here, n, table.concat(bits, ", ")
end

-- 1. sell calls on what the account holds (Holdings' calls: the brain's SELL, or a pile sold down a slice at a time)
local function SellLines(out, me, mode, book)
    local keep = Keep()
    local bank = book.bank ~= FT.charKey and NameOf(book.bank) or nil
    if bank == me.name then bank = nil end
    local n = 0
    for _, h in ipairs((FT.Port.Rows())) do
        if n >= 4 then break end
        if h.signal == "SELL" then
            local qty = h.qty
            local pile = h.label ~= nil
            if pile then qty = math.min(qty, math.max(1, math.floor(PerDay(h.id) * 0.3 * 3))) end
            local here, away, who = Where(h, me)
            local conf = pile and 2 or math.max(1, math.min(3, h.strength or 2))
            local gold = h.price * qty * keep
            local x
            if gold >= MIN_LINE then
                if mode ~= "bank" and bank and here > 0 then
                    -- not the seller: to the one that sells
                    local q = math.min(qty, here)
                    x = { kind = "MAIL", gold = h.price * q * keep, id = h.id, later = true, conf = conf, to = bank,
                        title = string.format(L["Mail %s %s to %s: it sells there"], FT.Num(q), FT.ItemText(h.id), bank),
                        why = (h.reason or "") .. FT.C("dim", "  ·  ") .. string.format(L["%s after the cut"], Money(h.price * q * keep)),
                        go = { page = "item", id = h.id } }
                elseif here >= qty * 0.5 or (here > 0 and mode ~= "bank") then
                    local q = math.min(qty, here)
                    x = { kind = "SELL", gold = h.price * q * keep, id = h.id, conf = conf,
                        title = string.format(pile and L["Sell %s %s a few at a time: today's share"] or L["Sell your %s %s"], FT.Num(q), FT.ItemText(h.id)),
                        why = (h.reason or "") .. FT.C("dim", "  ·  ") .. string.format(L["%s after the cut"], Money(h.price * q * keep)),
                        go = { page = "ah", view = "sell", id = h.id } }
                elseif away > 0 and (mode == "bank" or (mode == "main" and not bank)) then
                    -- the seller: what the others hold comes here first
                    local q = math.min(qty, away)
                    x = { kind = "MAIL", gold = h.price * q * keep, id = h.id, later = true, conf = conf, from = who,
                        title = string.format(L["Have %s mail you %s %s, then sell"], who, FT.Num(q), FT.ItemText(h.id)),
                        why = (h.reason or "") .. FT.C("dim", "  ·  ") .. string.format(L["%s after the cut, once it's here"], Money(h.price * q * keep)),
                        go = { page = "item", id = h.id } }
                end
            end
            if x and x.gold >= MIN_LINE then
                x.group = "sell"
                out[#out + 1] = x
                n = n + 1
            end
        end
    end
end

-- 2. crafts from what you hold: a recipe this character knows (or, on the bank alt, the main's), the materials the
-- account holds, the number the market takes - and what crafting adds over selling the materials as they are
local function Count(id) return FT.Port.Count(id) end
local function HeldCrafts(c)
    local n
    for _, part in ipairs(c.eval.parts or {}) do
        if part.source ~= "vendor" then
            local k = math.floor(Count(part.itemID) / math.max(part.qty or 1, 1))
            n = n and math.min(n, k) or k
        end
    end
    return n or 0
end
local function CraftLines(out, me, mode, book)
    local list = FT.Craft and FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts()
    if not list then return end
    local who = mode == "bank" and NameOf(book.main) or me.name
    if not who or (mode == "bank" and who == me.name) then return end
    local keep = Keep()
    local ench = FT.Enchant and FT.Enchant.Skill and FT.Enchant.Skill() or 0
    local n = 0
    for _, c in ipairs(list) do
        if n >= 2 then break end
        local r = c.recipe
        if c.known and r and r.knownBy and r.knownBy[who] and c.eval and c.eval.parts and (c.profit or 0) > 0
            and (c.mode ~= "de" or ench >= (c.deSkill or 1)) then
            local can = HeldCrafts(c)
            local q = math.max(r.outputQty or 1, 1)
            local takes = c.mode == "de" and (c.perDayCrafts or 5) or ((c.perDay or 0) * 0.5 / q)
            local k = math.min(can, math.max(0, math.floor(takes)))
            if k >= 1 then
                -- over selling them raw: what the materials would bring after the cut
                local raw = 0
                for _, part in ipairs(c.eval.parts) do
                    local p = part.source ~= "vendor" and (FT.Price(part.itemID) or part.unit) or nil
                    if p then raw = raw + p * (part.qty or 1) * keep else raw = raw + (part.unit or 0) * (part.qty or 1) end
                end
                local each = (c.eval.revenue or 0) - raw
                local gold = each * k
                if gold >= MIN_LINE then
                    n = n + 1
                    local perDay = c.mode == "de" and (c.perDayCrafts or 0) or (c.perDay or 0)
                    local x = { kind = c.mode == "de" and "DE" or "CRAFT", group = "craft", gold = gold, id = c.id, recipe = r,
                        conf = perDay >= 5 and 3 or (perDay >= 1 and 2 or 1), later = true,
                        go = { page = "craft", recipe = r } }
                    if mode == "bank" then
                        x.kind, x.to = "MAIL", who
                        x.title = string.format(L["Mail %s the materials for %d %s"], who, k * q, FT.ItemText(c.id))
                        x.why = string.format(L["The account holds them; %s knows it. +%s more than the materials sell for, and the market takes about %s a day."],
                            who, Money(gold), FT.Num(math.floor(perDay + 0.5)))
                    else
                        x.title = string.format(c.mode == "de" and L["Make %d %s from what you hold and disenchant them"] or L["Make %d %s from what you hold"],
                            k * q, FT.ItemText(c.id))
                        x.why = string.format(L["+%s more than the materials sell for as they are; the market takes about %s a day."],
                            Money(gold), FT.Num(math.floor(perDay + 0.5)))
                    end
                    out[#out + 1] = x
                end
            end
        end
    end
end

-- 3. dip buys, sized and priced (the Buy list's positions: half your gold at most), and the best flip
local INVEST_CONF = { DIP = 2, WATCH = 2, AHEAD = 2, LEVEL = 2, STOCK = 2, TIER = 1, BET = 1, MORE = 1 }
-- where each kind of position is expected to sell, against its usual price (the Buy list's own targets): a dip back
-- to its usual, demand ahead a tenth over, the raid crafts a fifth, a recipe bet three tenths
local INVEST_UP = { DIP = 1, WATCH = 1, AHEAD = 1.1, LEVEL = 1.05, STOCK = 1.05, TIER = 1.2, BET = 1.3, MORE = 1.05 }
-- (Update 96) the mandate's share of your gold for new buys (Steady a quarter, Balanced half, Aggressive three quarters)
local function Share() return FT.Fund and FT.Fund.BuyShare and FT.Fund.BuyShare() or 0.5 end
local function DipLines(out, me)
    -- (Update 96) the drawdown guard: no new buys while what you own is far under its peak (the Book: go on anyway)
    if FT.Fund and FT.Fund.Paused and FT.Fund.Paused() then return end
    local P = FT.SnipePanel
    -- (the cleanup: above your gold floor, as every other buy since Update 109)
    local gold = math.max(0, (FT.Port.Gold() or 0) - FT.Floor())
    if P and P.BuyNext and gold >= 200000 then
        local n, spent = 0, 0
        for _, x in ipairs(P.BuyNext() or {}) do
            if n >= 2 then break end
            local conf = INVEST_CONF[x.kind]
            if conf and x.qty and x.qty > 0 and x.price and x.price > 0 then
                local qty = math.min(x.qty, math.floor((gold * Share() - spent) / x.price))
                -- (the Buy list's own "gain" ranks its rows, sized before your gold caps them: the Desk says what the
                -- position should make, at the size it can be)
                local s = FT.An.Stats(x.id)
                local usual = s and s.avg or x.max or x.price
                local gain = (usual * (INVEST_UP[x.kind] or 1) * Keep() - x.price) * qty
                if qty >= 1 and gain >= MIN_LINE then
                    n, spent = n + 1, spent + qty * x.price
                    out[#out + 1] = { kind = "BUY", group = "dip", gold = gain, cost = qty * x.price, id = x.id, later = true, conf = conf,
                        title = string.format(L["Buy %s %s up to %s each"], FT.Num(qty), FT.ItemText(x.id), Money(x.max or x.price)),
                        why = (x.why or "") .. FT.C("dim", "  ·  ") .. string.format(L["about %s in"], Money(qty * x.price)),
                        go = { page = "ah", view = "buy", id = x.id } }
                end
            end
        end
    end
    local best
    for _, d in ipairs(FT.Deals and FT.Deals.List() or {}) do
        if d.kind == "RESELL" and (d.profit or 0) >= MIN_LINE and (d.cost or 0) <= math.max(0, me.gold - FT.Floor()) * Share() and (not best or d.profit > best.profit) then best = d end
    end
    if best then
        local perDay = best.sales and best.sales.perDay or 0
        out[#out + 1] = { kind = "FLIP", group = "dip", gold = best.profit, cost = best.cost, id = best.id, later = true,
            conf = perDay >= 5 and 2 or 1,
            title = string.format(L["Buy %s %s for %s, relist at %s"], FT.Num(best.qty or 1), FT.ItemText(best.id), Money(best.cost or 0), Money(best.target or 0)),
            why = string.format(L["+%s after the cut when they sell; about %s sell a day."], Money(best.profit), FT.Num(math.floor(perDay + 0.5))),
            go = { page = "item", id = best.id } }
    end
end

-- 4. the calendar: the raids (hold the herbs into raid week, sell into it, craft for it) and battleground weeks
local function CalendarLines(out, me)
    if FT.Eye and FT.Eye.Moves then
        for _, m in ipairs(FT.Eye.Moves(8) or {}) do
            if (m.kind == "RAIDHOLD" or m.kind == "RAIDSELL" or m.kind == "RAIDCRAFT") and type(m.gold) == "number" and m.gold >= MIN_LINE then
                out[#out + 1] = { kind = m.kind == "RAIDHOLD" and "HOLD" or (m.kind == "RAIDSELL" and "SELL" or "CRAFT"), group = "calendar",
                    gold = m.gold, id = m.id, conf = m.kind == "RAIDCRAFT" and 2 or 1, later = m.kind ~= "RAIDSELL",
                    title = m.text, why = m.why, go = { page = "item", id = m.id } }
            end
        end
    end
    local F = FT.Futures
    if F and F.PvPMaterials and F.BGWeek then
        local bg, on = F.BGWeek()
        if bg and on then
            local keep, best = Keep(), nil
            for _, m in ipairs(F.PvPMaterials(10)) do
                local p = m.market and m.market.price
                if m.move == "SELL" and p and m.held > 0 then
                    local q = math.min(m.held, math.max(1, math.floor((m.market.perDay or 0) * 0.3 * 3)))
                    local v = p * q * keep
                    if v >= MIN_LINE and (not best or v > best.gold) then best = { id = m.id, gold = v, q = q } end
                end
            end
            if best then
                out[#out + 1] = { kind = "SELL", group = "calendar", gold = best.gold, id = best.id, conf = 2,
                    title = string.format(L["%s is on: sell %s %s into it"], bg.short or L["Battleground week"], FT.Num(best.q), FT.ItemText(best.id)),
                    why = L["More players in battlegrounds: the kit sells most this week."],
                    go = { page = "ah", view = "sell", id = best.id } }
            end
        end
    end
end

-- 5. your auctions beaten for long enough: take them off and post again (Your auctions has them)
local function RepostLines(out)
    local P = FT.SnipePanel
    if not (P and P.MineRows) then return end
    local n, gold, id = 0, 0, nil
    for _, x in ipairs(P.MineRows() or {}) do
        if x.act then
            n = n + 1
            id = id or x.id
            gold = gold + (x.adv and x.adv.target or 0) * (x.qty or 1) * Keep()
        end
    end
    if n == 0 then return end
    out[#out + 1] = { kind = "REPOST", group = "repost", gold = gold, conf = 3, later = true, id = n == 1 and id or nil,
        title = string.format(n == 1 and L["Repost %d auction that's been beaten"] or L["Repost %d auctions that have been beaten"], n),
        why = string.format(L["They won't sell where they are. At the new price they bring about %s."], Money(gold)),
        go = { page = "ah", view = "mine" } }
end

-- 6. rare finds your gold covers: seldom listed, and up now under even its usual low
local function RareLines(out, me)
    local n = 0
    for _, x in ipairs(FT.Rare and FT.Rare.List() or {}) do
        if n >= 1 then break end
        if x.price <= math.max(0, me.gold - FT.Floor()) * Share() and x.profit >= MIN_LINE then
            n = n + 1
            out[#out + 1] = { kind = "RARE", group = "rare", gold = x.profit, cost = x.price, id = x.id, later = true, conf = 2,
                title = string.format(L["Rare find: %s at %s"], FT.ItemText(x.id), Money(x.price)),
                why = string.format(L["Usually %s, and it hardly ever goes under %s. Seldom listed: buy it, list it at its usual, wait for the buyer."],
                    Money(x.usual), Money(x.typical)),
                go = { page = "item", id = x.id } }
        end
    end
end

-- farms: the best mob spot and the best gathering loop for this character, each for an hour
local function FarmLines(out, me)
    local open = D.Spots(me)
    local mob, node
    for _, row in ipairs(open or {}) do
        if row.x.spot.kind == "nodes" then node = node or row else mob = mob or row end
        if mob and node then break end
    end
    for _, row in ipairs({ mob, node }) do
        local st = D.FarmStep(row)
        st.group, st.gold, st.mins, st.conf = "farm", row.h, 60, 2
        out[#out + 1] = st
    end
end

-- a dungeon for the main: the best run its level clears, gold an hour
local function DungeonLines(out, me)
    local K = FT.Link
    local list = K and K.Dungeons and K.Dungeons() or {}
    for _, d in ipairs(list) do
        if not d.high and (d.hour or 0) >= MIN_LINE then
            out[#out + 1] = { kind = "DUNGEON", group = "farm", gold = d.hour, rate = d.hour, conf = d.measured and 2 or 1, place = d.name,
                title = string.format(L["Run %s"], L[d.name] or d.name),
                why = string.format(L["About %s an hour at today's prices: the drops, the coin and what the mobs carry."], Money(d.hour)),
                go = { page = "dungeon", name = d.name } }
            return
        end
    end
end

-- the leveling alt's trip: what in its bags sells, and what goes to the main
local function TripLines(out, me)
    local CG = FT.CharGold
    if not (CG and CG.Trip) then return end
    local rows = CG.Trip()
    local sell, sellN, mail, mailN, top, mailTop = 0, 0, 0, 0, nil, nil
    for _, x in ipairs(rows or {}) do
        if x.signal == "SELL" then sell, sellN, top = sell + x.value * Keep(), sellN + 1, top or x.id
        elseif x.signal == "MAIL" then mail, mailN, mailTop = mail + x.value, mailN + 1, mailTop or x.id end
    end
    local main = NameOf(B.Book().main)
    local bank = NameOf(B.Book().bank)
    if main == me.name then main = nil end
    if bank == me.name then bank = nil end
    if mailN > 0 and main and mail >= MIN_LINE then
        out[#out + 1] = { kind = "MAIL", group = "sell", gold = mail, conf = 2, later = true, id = mailN == 1 and mailTop or nil, to = main,
            title = string.format(mailN == 1 and L["Mail %d thing from this trip to %s"] or L["Mail %d things from this trip to %s"], mailN, main),
            why = string.format(L["%s crafts with them: worth about %s."], main, Money(mail)) }
    end
    if sellN > 0 and sell >= MIN_LINE then
        local to = bank or (main ~= me.name and main) or nil
        out[#out + 1] = { kind = to and "MAIL" or "SELL", group = "sell", gold = sell, conf = 2, id = sellN == 1 and top or nil, to = to, later = to ~= nil,
            title = to and string.format(sellN == 1 and L["Mail %d thing from this trip to %s to sell"] or L["Mail %d things from this trip to %s to sell"], sellN, to)
                or string.format(sellN == 1 and L["Sell %d thing from this trip"] or L["Sell %d things from this trip"], sellN),
            why = string.format(L["The auction house pays about %s for them after the cut, more than a vendor."], Money(sell)),
            go = not to and { page = "ah", view = "sell" } or nil }
    end
end

-- the riding goal: gold to go, and the levels (Today's strip draws it on a leveling alt; kept for anyone asking)
local function GoalLine(out, me)
    local CG = FT.CharGold
    local g
    for _, x in ipairs(CG and CG.GOALS or {}) do
        if me.level < x.level then g = { name = L[x.name], levels = x.level - me.level, left = math.max(0, x.gold - me.gold) } break end
    end
    if not g then return end
    local left = g.left
    out[#out + 1] = { kind = "GOAL", group = "goal", gold = 0, cost = left > 0 and left or nil, done = left <= 0,
        title = left > 0 and string.format(L["%s: %s to go"], g.name, Money(left)) or string.format(L["%s: you have the gold"], g.name),
        why = left > 0 and string.format(L["%d levels away. The farm above pays it in about %s."], g.levels or 0,
            me.farmRate and me.farmRate > 0 and FT.Duration and FT.Duration(left / me.farmRate * 3600) or L["a few sessions"])
            or string.format(L["%d levels away: keep it for the trainer."], g.levels or 0) }
end
B.GoalLine = GoalLine

-- a cooldown that's ready (a transmute, Mooncloth, the Salt Shaker): the closest thing to free gold
local function CooldownLines(out)
    for _, cd in ipairs(FT.Craft and FT.Craft.ReadyCooldowns and FT.Craft.ReadyCooldowns() or {}) do
        if (cd.profit or 0) >= MIN_LINE then
            out[#out + 1] = { kind = "CRAFT", group = "craft", gold = cd.profit, conf = 3, recipe = cd.recipe, id = cd.recipe and cd.recipe.output,
                title = string.format(L["%s's %s is ready"], cd.who, L[cd.name] or cd.name),
                why = string.format(L["+%s a craft, once every %d days: don't leave it waiting."], Money(cd.profit), cd.days),
                go = { page = "craft", recipe = cd.recipe } }
        end
    end
end

-- (from Today's old moves) what doesn't wait: a recipe nobody had is found (its materials just got a buyer), a
-- Waylaid Crate in your bags, crates filling again. One at most, pinned under the first line
local function Alert()
    local T = FT.Tabs.today
    if not T then return nil end
    for _, fn in ipairs({ T.RecipeFound, T.Crate, T.CrateBuzz }) do
        local ok, x = pcall(fn or function() end)
        if ok and x and x.what then
            return { kind = x.kind == "FARM" and "ERRAND" or "BUY", group = "calendar", gold = 0, conf = 2, id = x.id, pinned = true,
                title = x.what, why = x.tip, go = x.id and { page = "item", id = x.id } or nil }
        end
    end
    return nil
end
B.Alert = Alert

---------------------------------------------------------------------------
-- The book for the character you're on
---------------------------------------------------------------------------
local MODE_LINES = {
    bank = { SellLines, RepostLines, DipLines, CraftLines, CalendarLines, RareLines },
    level = { TripLines, FarmLines, RepostLines },
    main = { SellLines, RepostLines, CraftLines, CooldownLines, FarmLines, DungeonLines, CalendarLines, DipLines, RareLines },
}
local PER_GROUP = { sell = 3, craft = 2, dip = 2, calendar = 2, repost = 1, rare = 1, farm = 3 }
B.MODE_LINES = MODE_LINES

function B.List(mode)
    local me = D.Me()
    local book = B.Book()
    mode = mode or B.Mode()
    me.mode = mode
    local cands = {}
    for _, fn in ipairs(MODE_LINES[mode] or MODE_LINES.main) do
        local ok, err = pcall(fn, cands, me, mode, book)
        if not ok then FT.Debug("book:", err) end
    end
    -- one line per item, by gold weighed by how sure (a fund ranks by what it expects: a bet's gold counts half,
    -- a likely one's four fifths); a few per kind so the page stays varied
    for _, st in ipairs(cands) do st.rank = (st.gold or 0) * (B.WEIGHT[st.conf or 2] or 0.8) end
    table.sort(cands, function(a, b) return a.rank > b.rank end)
    local out, seen, per = {}, {}, {}
    -- first: a profession window Wolf hasn't read (every craft call is a guess until then)
    for _, st in ipairs(D.Flavor("errands", 60).steps) do
        if st.setup and mode ~= "bank" then st.group = "setup" out[#out + 1] = st break end
    end
    if mode ~= "level" then
        local ok, a = pcall(Alert)
        if ok and a then out[#out + 1] = a end
    end
    -- (Update 74's first flip, from Today's old middle) someone who has never sold: one small, safe flip first, until
    -- the first sale
    local T = FT.Tabs.today
    local okF, ff, bought, posted = pcall(function() if T and T.FirstFlip then return T.FirstFlip() end end)
    if okF and ff and not ff.done and ff.id then
        local keep = Keep()
        out[#out + 1] = { kind = "FLIP", group = "first", gold = (ff.postAt * keep - ff.buyAt) * (ff.qty or 5), conf = 3, id = ff.id,
            pinned = true, first = true, later = true,
            title = posted and string.format(L["Your first flip: %s is up, wait for the sale"], FT.ItemText(ff.id))
                or bought and string.format(L["Your first flip: post your %s at %s"], FT.ItemText(ff.id), Money(ff.postAt))
                or string.format(L["Your first flip: buy %d %s at %s or less, post at %s"], ff.qty or 5, FT.ItemText(ff.id), Money(ff.buyAt), Money(ff.postAt)),
            why = L["Buy a few of something cheap that sells fast, post them at its normal price, get the gold. Small and safe."],
            go = { page = "ah", view = bought and "sell" or "buy", id = ff.id } }
    end
    for _, st in ipairs(cands) do
        -- (one line per item and kind of line: a repost of your auction and a sell call on the stock you hold are
        -- two moves, a sell call and a timing line on the same herbs are one)
        local g0 = (st.group == "calendar" or st.group == "sell") and "sell" or st.group
        local key = st.id and (tostring(g0) .. ":" .. st.id) or (st.kind .. ":" .. (st.title or ""))
        local g = st.group or "sell"
        if #out < CAP and not seen[key] and (per[g] or 0) < (PER_GROUP[g] or 2) then
            seen[key] = true
            per[g] = (per[g] or 0) + 1
            out[#out + 1] = st
        end
    end
    -- the leveling alt's riding goal; the main's upgrade (a profession to learn, or one to level until it pays)
    -- (the riding goal is Today's strip on a leveling alt, with its bar: not a line too)
    if mode == "main" and #out < CAP then
        local ok, plan = pcall(D.Plan, 60)
        local up = ok and plan and plan.upgrade
        if up then up.group = "more" up.conf = up.conf or 2 out[#out + 1] = up end
    end
    for i, st in ipairs(out) do
        st.how = st.how or D.How(st)
        st.top = i == 1 or nil
    end
    return out, me
end

-- (replaces the Update 86 list: the Desk is the book now)
D.List = function() return B.List() end

-- the greeting: the hour, the fund's size, and which kind of character Wolf read
local MODE_GREET = { bank = "%s, %s. The bank alt: here's the book.", level = "%s, %s. On the road: here's what pays.",
    main = "%s, %s. Your main: here's the book." }
B.MODE_WORD = { bank = "bank alt", level = "leveling alt", main = "main" }
local greet = D.Greeting
D.Greeting = function(me, list)
    if not (list and me and me.mode) then return greet(me, list) end
    local h = tonumber(date("%H")) or 12
    local when = h < 12 and L["Morning"] or (h < 18 and L["Afternoon"] or L["Evening"])
    local gold = (me.gold or 0) + (me.worth or 0)
    local who = gold >= 10000000 and L["boss"] or (gold >= 1000000 and L["partner"] or L["rookie"])
    return string.format(L[MODE_GREET[me.mode] or MODE_GREET.main], when, who)
end

-- how sure, in a word and its colour
function B.ConfText(x)
    local c = x and x.conf and B.CONF[x.conf]
    if not c then return "" end
    return FT.C(c[2], L[c[1]])
end

---------------------------------------------------------------------------
-- The steps for the new kinds of line (the Desk card shows them)
---------------------------------------------------------------------------
local how = D.How
D.How = function(st)
    local k = st.kind
    if k == "MAIL" and st.from then
        return { string.format(L["Log on to %s."], st.from), string.format(L["At a mailbox, send it to %s."], FT.db.chars[FT.charKey] and FT.db.chars[FT.charKey].name or "?"),
            L["Back here, open the mailbox and take it."], L["Sell it with Wolf's Sell list."] }
    elseif k == "MAIL" then
        return { L["Go to a mailbox (every town has one)."], string.format(L["Send it to %s."], st.to or "?"),
            st.recipe and string.format(L["On %s, make it at the profession window."], st.to or "?") or string.format(L["On %s, sell it with Wolf's Sell list."], st.to or "?") }
    elseif k == "REPOST" then
        return { L["Go to any auction house."], L["Open Wolf's tab beside it and pick Your auctions."], L["Press Next on each line: Wolf takes it off and posts it again."] }
    elseif k == "HOLD" then
        return { L["Keep it: don't list it this week."], L["Wolf says SELL when raid week comes."] }
    elseif k == "GOAL" then
        return { L["Keep this gold for the trainer: don't spend it on the auction house."], L["The farm above gets you there fastest."] }
    elseif k == "DUNGEON" then
        return { string.format(L["Go to %s with a group (or solo, if you clear it)."], L[st.place or ""] or st.place or "?"),
            L["Loot everything: Wolf counts it."], L["Back in town, sell at the auction house: Wolf's Sell list prices everything for you."] }
    elseif k == "BUY" then
        return { L["At the auction house, open Wolf's Buy list and press Next."], L["Not over the price shown."], L["Wolf says SELL on each when its time comes."] }
    end
    return how(st)
end
