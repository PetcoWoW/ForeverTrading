-- Wolf: goals, the ladder and the welcome (Update 96, Jay: "your average WoW player is... your average 30 to 40-year-old
-- dad or working professional... they're used to buying gold. They're not used to farming gold... building wealth...
-- I don't want to scare them off"). (Was a spare file, Update 76.1: in the file list already, so this update needs
-- only a /reload.)
--
-- Goals: one gold goal for the account (epic riding, a raid night's kit, a sum), on Today with how far along you are
-- and how long at your pace. The ladder: four steps, each opening once the one before has paid off - sell what you
-- have (no risk), your first flip (a few gold at risk), invest (slower), run the Book (the full fund) - for a guided
-- start (Settings > Guided: on for new installs, off for anyone who had Wolf before it). The welcome: three lines the
-- first time Wolf opens.
local _, FT = ...
local L = FT.L
local DAY = 86400

---------------------------------------------------------------------------
-- Goals
---------------------------------------------------------------------------
local G = {}
FT.Goal = G

-- (WoW Forever's riding: Apprentice at 40 is 100 gold with your first mount; Journeyman at 60, 1,000 gold - the
-- trainers' prices before a reputation discount; Method, Warcraft Tavern, Dec 2026)
G.PRESETS = {
    { key = "riding40", name = "Riding at 40", gold = 1000000 },
    { key = "riding60", name = "Epic riding at 60", gold = 10000000 },
    { key = "raidkit", name = "A raid night's kit" },
    { key = "g500", name = "500 gold", gold = 5000000 },
    { key = "g2000", name = "2,000 gold", gold = 20000000 },
    { key = "g5000", name = "5,000 gold", gold = 50000000 },
}

-- what a raid night's consumables cost for your role (the Raid page's role: melee when none picked)
local function RaidKit()
    if not (FT.Futures and FT.Futures.Kit) then return nil end
    local role = FT.Tabs and FT.Tabs.radar and FT.Tabs.radar.kitRole or "melee"
    local ok, _, total = pcall(FT.Futures.Kit, role, FT.Tabs and FT.Tabs.radar and FT.Tabs.radar.kitRaid)
    return ok and total and total > 0 and math.floor(total) or nil
end

function G.Set(key)
    if not FT.db then return end
    if not key then FT.db.goal = nil
    else
        for _, p in ipairs(G.PRESETS) do
            if p.key == key then
                local gold = p.gold or (key == "raidkit" and RaidKit())
                if not gold then FT.Print(L["The raid kit has no prices yet: try again after the next prices."]) return end
                FT.db.goal = { key = key, name = p.name, gold = gold, set = time() }
            end
        end
    end
    FT.Fire("FT_GOAL_CHANGED")
end

-- your gold: on every character of this side, in their mailboxes and on its way between them
local function Have()
    return FT.Port and FT.Port.Gold and FT.Port.Gold() or (GetMoney and GetMoney()) or 0
end

-- the gold log: your gold once a day (the last reading of the day), 30 days kept - your pace
local function Log()
    if not FT.db then return end
    FT.db.goldLog = FT.db.goldLog or {}
    local log = FT.db.goldLog
    local today = FT.Day()
    log[today] = Have()
    for d in pairs(log) do if d < today - 30 then log[d] = nil end end
end
FT.On("PLAYER_MONEY", function() FT.Debounce("goldLog", 30, Log) end)
FT.On("FT_READY", function() C_Timer.After(8, Log) end)

-- gold a day at your pace: over the last week of the log (nil under a day of it)
function G.Pace()
    local log = FT.db and FT.db.goldLog
    if not log then return nil end
    local today = FT.Day()
    local from
    for d = today - 7, today - 1 do if log[d] then from = d break end end
    if not from then return nil end
    return (Have() - log[from]) / (today - from)
end

-- the goal now: { name, gold, have, left, share (0-1), days (at your pace, nil: no pace yet or not growing) }
function G.Now()
    local g = FT.db and FT.db.goal
    if not g then return nil end
    local have = Have()
    local left = math.max(0, g.gold - have)
    local pace = G.Pace()
    return { key = g.key, name = L[g.name] or g.name, gold = g.gold, have = have, left = left,
        share = math.max(0, math.min(1, have / g.gold)), pace = pace,
        days = (pace and pace > 0 and left > 0) and left / pace or nil }
end

-- the line under its bar: how long at your pace, and what tonight's selling would add
function G.Line(g)
    g = g or G.Now()
    if not g then return "" end
    local bits = {}
    if g.left == 0 then
        bits[#bits + 1] = FT.C("up", L["you have it"])
    elseif g.days then
        bits[#bits + 1] = g.days < 1.5 and L["about a day at your pace"] or string.format(L["about %d days at your pace"], math.floor(g.days + 0.5))
    elseif g.pace then
        bits[#bits + 1] = L["your gold went down this week"]
    else
        bits[#bits + 1] = L["your pace shows after a day"]
    end
    local sell = FT.Tabs and FT.Tabs.today and FT.Tabs.today.SellSmart and FT.Tabs.today.SellSmart()
    if g.left > 0 and sell and sell.sellSmart then
        bits[#bits + 1] = string.format(L["selling smart tonight: +%s"], FT.Money(math.floor(sell.sellSmart.ah), "gold"))
    end
    return table.concat(bits, "  ·  ")
end

-- the menu: the goals, and putting the calendar back
function G.Menu()
    local items = {}
    for _, p in ipairs(G.PRESETS) do
        local gold = p.gold or (p.key == "raidkit" and RaidKit())
        local label = L[p.name] .. (gold and FT.C("dim", "  " .. FT.Money(gold, "gold")) or "")
        items[#items + 1] = { label, function() if FT.S then FT.S.goalTile = nil end G.Set(p.key) end }
    end
    items[#items + 1] = { "-" }
    if FT.db and FT.db.goal then
        items[#items + 1] = { L["No goal: show the calendar"], function() G.Set(nil) end, "muted" }
    end
    FT.ShowMenu(nil, items)
end
FT.On("FT_GOAL_CHANGED", function()
    local T = FT.Tabs and FT.Tabs.today
    if T and T.FillWorth then pcall(T.FillWorth) end
end)

---------------------------------------------------------------------------
-- The ladder
---------------------------------------------------------------------------
local LD = {}
FT.Ladder = LD
LD.STEPS = {
    { name = "Sell smart", what = "More gold from what you already have: the right price, the right place. No risk." },
    { name = "Your first flip", what = "One small, safe trade: buy a few under their usual price, sell at it. The worst case is said up front." },
    { name = "Invest", what = "Items close to what a vendor pays for them (little room to fall), and stocking up before events. Slower, still careful." },
    { name = "Run the Book", what = "The full fund: every position with its plan, a monthly letter, a guard on losses, and Wolf's own record." },
}

-- guided: on for a new install (Settings > Guided), off for anyone who had Wolf before it
function LD.On()
    -- (Wolf Beta has no Invest and no Book: its later steps would open nothing - goals and selling smart it has)
    if FT.LITE then return false end
    return FT.S and FT.S.guided == true or false
end

local function EverSold()
    for _, e in ipairs(FT.Journal and FT.Journal.Events() or {}) do if e.k == "S" then return true end end
    return false
end
local function Worth()
    return FT.Port and FT.Port.Worth and FT.Port.Worth() or 0
end

-- the step you're on (1-4): 1 until a sale through the auction house; 2 until your first flip is sold; 3 until three
-- days later with 500 gold or more to your name; then 4. Once reached, never lower (FT.db.ladder.step)
function LD.Step()
    if not FT.db then return 1 end
    FT.db.ladder = FT.db.ladder or { step = 1 }
    local d = FT.db.ladder
    local step = d.step or 1
    if step == 1 and EverSold() then step = 2 end
    if step == 2 then
        local ff = FT.db.firstFlip
        if ff and ff.done and (ff.income or 0) > 0 then step = 3 end
    end
    if step == 3 then
        d.at3 = d.at3 or time()
        if time() - d.at3 >= 3 * DAY and Worth() >= 5000000 then step = 4 end
    end
    if step ~= d.step then
        d.step = step
        if step > 1 then FT.Tell(string.format(L["Step %d of 4 open: %s. %s"], step, L[LD.STEPS[step].name], L[LD.STEPS[step].what])) end
        FT.Fire("FT_LADDER_CHANGED", step)
        -- (the page buttons are made once: what just opened shows after a reload)
        if step >= 3 and LD.On() and FT.AskReload then
            FT.AskReload(string.format(L["Step %d is open: %s. Reload now to see it?"], step, L[LD.STEPS[step].name]))
        end
    end
    return step
end

-- open to you: everything when not guided, else up to your step. Page keys: "levelmats" (Invest), "crates" (step 3),
-- "fund" (the Book, step 4)
local NEEDS = { levelmats = 3, crates = 3, fund = 4 }
function LD.Open(key)
    local need = NEEDS[key]
    if not need or not LD.On() then return true end
    return LD.Step() >= need
end

-- the short line for Today: "Step 2 of 4: your first flip"
function LD.Line()
    if not LD.On() then return nil end
    local s = LD.Step()
    return string.format(L["Step %d of 4: %s"], s, L[LD.STEPS[s].name])
end
function LD.Tip(owner)
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
    GameTooltip:AddLine(L["Your steps with Wolf"], 1, 0.82, 0)
    local s = LD.Step()
    for i, st in ipairs(LD.STEPS) do
        local c = i < s and { 0.4, 0.8, 0.4 } or (i == s and { 1, 0.82, 0 } or { 0.55, 0.55, 0.55 })
        GameTooltip:AddLine(string.format("%d. %s", i, L[st.name]), c[1], c[2], c[3])
        GameTooltip:AddLine(L[st.what], 0.7, 0.72, 0.75, true)
    end
    GameTooltip:AddLine(L["Each step opens once the one before has paid off. Settings > Guided shows everything now."], 0.6, 0.64, 0.7, true)
    GameTooltip:Show()
end
FT.On("FT_READY", function()
    -- a new install starts guided; anyone who had Wolf before keeps everything (their setting stays as it was)
    if FT.S and FT.S.guided == nil then FT.S.guided = FT.freshInstall and true or false end
end)
