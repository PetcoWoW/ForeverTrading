-- Wolf: the cards for a spot, a dungeon and a profession (Update 87, the connectivity update; this file was one of
-- 86's spares). (Jay: "I like the web for materials that links to other stuff, but we don't have it for the other
-- things") The item card's window and its web, for every thing Wolf has a home for:
--   a farm spot    its drops around it, thicker for more gold an hour; what it needs, where it is, your runs there
--   a dungeon      its best loot around it, thicker for more of a run; how it's farmed, who solos it
--   a profession   crafting: what pays at it today, thicker for more a day (a click: the item's card, its recipe in
--                  the web); gathering: the spots that pay for it; your skill, the climb to 300, what pays it back
-- A node, a link under the web and the back arrow walk the same card; the big button opens the thing's page.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local C = FT.ItemCard
local K = FT.Link
C.KINDS = C.KINDS or {}

local MAX = 6
local function Money(v) return v and FT.Money(math.floor(v + 0.5), "short") or FT.C("dim", "—") end
local function Gold(v) return FT.Money(math.floor((v or 0) + 0.5), "gold") end

-- the header and the middle, the same for each kind
local function Head(f, icon, name, line)
    f.icon:SetIcon(icon)
    f.name:SetText(name)
    UI.FitBits(f.line, line or "")
    f.center:SetItem(nil)
    f.center.icon:SetTexture(icon)
    f.center.ring:SetVertexColor(UI.C.accent[1], UI.C.accent[2], UI.C.accent[3], 0.7)
end
local function Cells(f, cells)
    for i = 1, #f.cells do
        local c = cells[i]
        f.cells[i].k:SetText(c and c[1] or "")
        UI.FitBits(f.cells[i].v, c and c[2] or "")
    end
end
local function Where(zone)
    local d = K.Distance(zone)
    if d == "here" then return FT.C("up", L["you're here"]) end
    if d == "far" then return FT.C("dim", L["across the sea"]) end
    return nil
end
-- a node for each of a list, thicker for more of `key` (the best: the thickest)
local function Nodes(list, key, make)
    local best = 0
    for i = 1, math.min(MAX, #list) do best = math.max(best, list[i][key] or 0) end
    local out = {}
    for i = 1, math.min(MAX, #list) do
        local x = list[i]
        local n = make(x)
        n.w = n.w or (best > 0 and C.Weight((x[key] or 0) / best) or C.W_MIN)
        out[#out + 1] = n
    end
    return { nodes = out }
end

---------------------------------------------------------------------------
-- A farm spot
---------------------------------------------------------------------------
C.KINDS.spot = { fill = function(f, key)
    local x = K.Spot(key)
    local sp = x and x.spot
    if not sp then
        Head(f, K.SPOT_ICON.mobs, L[key] or tostring(key), FT.C("dim", L["Not in Wolf's spots"]))
        C.Layout(f, { nodes = {} })
        C.SetChips(f, {})
        return
    end
    local need = sp.needs and sp.needs:match("^(%a+)")
    local skill = tonumber(sp.needs and sp.needs:match("(%d+)$") or "") or 1
    local icon = K.SPOT_ICON[need or "mobs"] or K.SPOT_ICON.mobs
    local bits = { L[sp.zone] or sp.zone, string.format(L["level %s"], sp.lv) .. (sp.elite and (" " .. L["elite"]) or "") }
    local w = Where(sp.zone)
    if w then bits[#bits + 1] = w end
    Head(f, icon, L[sp.n] or sp.n, table.concat(bits, FT.C("dim", "  ·  ")))
    -- the web: its drops (with the skins for a skinner), the most gold an hour first
    local hour, missing = FT.Spots.Hour(x)
    local parts = {}
    for _, p in ipairs(x.parts or {}) do parts[#parts + 1] = p end
    local me = K.Me()
    if sp.kind == "mobs" and (me.profs.Skinning or 0) > 0 then
        for _, p in ipairs(x.skinParts or {}) do parts[#parts + 1] = p end
    end
    table.sort(parts, function(a, b) return a.v > b.v end)
    -- (Update 88) each drop with the brain's week for it, when it leans
    C.Layout(f, Nodes(parts, "v", function(p)
        local wk = K.WeekText(p.id)
        return { id = p.id, sub = FT.C("up", Money(p.v) .. L["/h"]) .. (wk and (" " .. wk) or "") }
    end))
    C.SetCenter(f, FT.C(missing and "dim" or "up", Gold(hour) .. L["/h"]))
    UI.FitBits(f.note, L["What an hour here is made of: thicker pays more. Click one to open it."])
    local yours = FT.Spots.Yours and FT.Spots.Yours(x)
    Cells(f, {
        { L["An hour"], FT.C(missing and "dim" or "up", Gold(hour)) .. (missing and FT.C("orange", "  " .. L["needs a profession"]) or "") },
        { L["Level"], sp.lv .. (sp.elite and FT.C("orange", "  " .. L["elite"]) or "") },
        { sp.kind == "mobs" and L["Kills an hour"] or L["Kind"], sp.kind == "mobs" and FT.Num(math.floor((sp.kph or 0) + 0.5)) or (L[need or ""] or need or "—") },
        { L["Coin an hour"], (x.coin or 0) > 0 and Money(x.coin) or FT.C("dim", "—") },
        { L["Rare drops"], (x.rare or 0) > 0 and FT.C("purple", "+" .. Money(x.rare) .. L["/h"]) or FT.C("dim", "—") },
        { L["Your runs here"], yours and FT.C("up", Gold(yours.perHour) .. L["/h"]) or FT.C("dim", L["none yet"]) },
    })
    -- what it needs, and where it came from
    local have = need and (me.profs[need] or 0) or nil
    local needName = need and (L[need] or need)
    if need and f.hyper then needName = K.Wrap("prof", need, needName) end
    if need then
        UI.FitBits(f.hold, (have and have >= skill)
            and FT.C("up", string.format(L["Needs %s %d: you have %d."], needName, skill, have))
            or FT.C("orange", string.format(L["Needs %s %d: you have %s."], needName, skill, have and have > 0 and tostring(have) or L["none"])))
    else
        UI.FitBits(f.hold, string.format(L["No profession needed: anyone of level %s farms it."], sp.lv))
    end
    -- (Update 88) the brain's week for its drops, else where the spot came from
    UI.FitBits(f.who, K.WeekLine(parts) or FT.C("dim", sp.src == "data" and L["Wolf's find: from its loot and spawn data."] or L["A guides' spot, and the numbers back it."]))
    C.SetDesk(f, "spot", sp.n)
    local chips = {}
    if need then chips[#chips + 1] = { (L[need] or need) .. " " .. skill, { "prof", need } } end
    chips[#chips + 1] = { L[sp.zone] or sp.zone, nil, { L[sp.zone] or sp.zone, w and (FT.C("dim", L["Where you are"]) .. ": " .. K.Here()) or nil } }
    if yours then chips[#chips + 1] = { L["Your runs"], { "run", true } } end
    chips[#chips + 1] = { L["All farm spots"], { "spots", sp.n } }
    C.SetChips(f, chips)
    f.open:SetLabel(L["Show it on Make gold"])
    f.openFn = function() K.Open("spots", sp.n) end
end }

---------------------------------------------------------------------------
-- A dungeon
---------------------------------------------------------------------------
C.KINDS.dungeon = { fill = function(f, key)
    local d = K.Dungeon(key)
    if not d then
        Head(f, K.DUNGEON_ICON, tostring(key), FT.C("dim", L["Not in Wolf's dungeons"]))
        C.Layout(f, { nodes = {} })
        C.SetChips(f, {})
        return
    end
    local bits = { string.format(L["Level %s"], d.lv), string.format(L["the door is in %s"], L[d.door] or d.door or "?"),
        string.format(L["%d min a run"], d.min or 0) }
    local w = Where(d.door)
    if w then bits[#bits + 1] = w end
    Head(f, K.DUNGEON_ICON, d.name, table.concat(bits, FT.C("dim", "  ·  ")))
    local top = {}
    for _, t in ipairs(d.top or {}) do top[#top + 1] = t end
    C.Layout(f, Nodes(top, "worth", function(t)
        local wk = K.WeekText(t.id)
        return { id = t.id, sub = FT.C(t.jackpot and "purple" or "up", Money(t.worth / 5)) .. (wk and (" " .. wk) or ""), color = t.jackpot and "purple" or nil }
    end))
    C.SetCenter(f, FT.C("up", Gold(d.each)))
    UI.FitBits(f.note, L["Its best loot, your share a run: thicker is more."])
    Cells(f, {
        { L["Each a run"], FT.C("up", Gold(d.each)) },
        { L["An hour each"], Gold(d.hour) },
        { L["A run"], string.format(L["%d min"], d.min or 0) },
        { L["Coin a run"], Money((d.coin or 0) / 5) },
        { L["Rare drops"], (d.jackpotEach or 0) > 0 and FT.C("purple", Money(d.jackpotEach)) or FT.C("dim", "—") },
        { L["Your runs here"], d.measured and FT.C("up", Gold(d.measured) .. L["/h"]) or FT.C("dim", L["none yet"]) },
    })
    local how = FT.DUNGEON_FARMS and FT.DUNGEON_FARMS[d.name]
    UI.FitBits(f.hold, how and (FT.C("dim", L["How it's farmed"] .. ": ") .. how.how) or FT.C("dim", L["A full clear in a group of 5: your share."]))
    UI.FitBits(f.who, K.WeekLine(top) or (how and (FT.C("dim", L["Who solos it"] .. ": ") .. how.solo)) or "")
    C.SetDesk(f, "dungeon", d.name)
    C.SetChips(f, {
        { L["What a run is made of"], { "dungeonrun", d.name } },
        { L["All its drops"], { "dungeondrops", d.name } },
        { L[d.door] or d.door or "?", nil, { L["The door"], L[d.door] or d.door } },
    })
    f.open:SetLabel(L["What a run is made of"])
    f.openFn = function() K.Open("dungeonrun", d.name) end
end }

---------------------------------------------------------------------------
-- A profession
---------------------------------------------------------------------------
C.KINDS.prof = { fill = function(f, prof)
    local me = K.Me()
    local skill = me.profs[prof]
    local icon = K.PROF_ICON[prof] or FT.LOGO
    local gather = K.GATHER[prof]
    Head(f, icon, L[prof] or prof, (skill and string.format(L["Yours: %d"], skill) or FT.C("dim", L["You don't have it"]))
        .. FT.C("dim", "  ·  " .. (gather and L["gathering"] or L["crafting"])))
    C.SetDesk(f, "prof", prof)
    if gather then
        -- the spots that pay for it, the best an hour first
        local spots = {}
        local need = 0
        for _, x in ipairs(FT.Spots.All()) do
            local n = x.spot.needs and x.spot.needs:match("^(%a+)")
            if n == prof or (prof == "Skinning" and x.spot.kind == "mobs" and (x.skin or 0) > 0) then
                local s = tonumber(x.spot.needs and x.spot.needs:match("(%d+)$") or "") or 1
                local h = n == prof and x.steady or x.skin
                spots[#spots + 1] = { x = x, h = h, s = s }
                need = math.max(need, s)
            end
        end
        table.sort(spots, function(a, b) return a.h > b.h end)
        local open = 0
        for _, y in ipairs(spots) do if (skill or 0) >= y.s then open = open + 1 end end
        C.Layout(f, Nodes(spots, "h", function(y)
            local first = y.x.parts[1] or y.x.skinParts[1]
            return { link = { "spot", y.x.spot.n }, icon = first and select(3, FT.Item(first.id)) or K.SPOT_ICON[prof],
                label = FT.C("text", FT.Trunc(L[y.x.spot.n] or y.x.spot.n, 13)), sub = FT.C(((skill or 0) >= y.s) and "up" or "dim", Gold(y.h) .. L["/h"]) }
        end))
        C.SetCenter(f, spots[1] and FT.C("up", Gold(spots[1].h) .. L["/h"]) or "")
        UI.FitBits(f.note, L["The spots it pays at: thicker pays more an hour. Click one for its card."])
        Cells(f, {
            { L["Your skill"], skill and tostring(skill) or FT.C("dim", L["none"]) },
            { L["Best spot"], spots[1] and FT.C("up", Gold(spots[1].h) .. L["/h"]) or FT.C("dim", "—") },
            { L["Spots for it"], FT.Num(#spots) },
            { L["Open to you now"], FT.Num(open) },
            { L["The most it needs"], need > 1 and tostring(need) or FT.C("dim", "—") },
            { L["Levels by"], L["gathering"] },
        })
        UI.FitBits(f.hold, skill and L["It levels as you gather: the spots open up as your skill climbs."]
            or L["A trainer teaches it for a few silver; it levels as you gather."])
        UI.FitBits(f.who, "")
        C.SetChips(f, { { L["Its farm spots"], { "spots", L[prof] or prof } } })
        f.open:SetLabel(L["Show its farm spots"])
        f.openFn = function() K.Open("spots", L[prof] or prof) end
        return
    end
    -- crafting: what pays at it today, the most a day first (yours to make, and ones to learn)
    local list = {}
    for _, c in ipairs(FT.Craft and FT.Craft.ProfitCrafts and FT.Craft.ProfitCrafts() or {}) do
        if c.prof == prof and (c.daily or 0) > 0 then list[#list + 1] = c end
    end
    table.sort(list, function(a, b) return (a.daily or 0) > (b.daily or 0) end)
    local known, worth = 0, 0
    for _, c in ipairs(list) do
        if c.known then known = known + 1 end
        if (c.daily or 0) >= 50000 then worth = worth + 1 end
    end
    C.Layout(f, Nodes(list, "daily", function(c)
        local wk = K.WeekText(c.id)
        return { id = c.id, sub = FT.C(c.known and "up" or "muted", "+" .. Gold(c.daily) .. L["/day"]) .. (wk and (" " .. wk) or "") }
    end))
    C.SetCenter(f, list[1] and FT.C("up", "+" .. Money(list[1].daily) .. L["/day"]) or "")
    UI.FitBits(f.note, L["What pays at it today: thicker is more a day. Grey: one to learn."])
    local plan = skill and skill < 300 and FT.Level and FT.Level.Plan and FT.Level.Plan(prof, skill)
    local cost = plan and (plan.best or plan.total)
    local payback = cost and list[1] and list[1].daily and list[1].daily > 0 and cost / list[1].daily or nil
    Cells(f, {
        { L["Your skill"], skill and tostring(skill) or FT.C("dim", L["none"]) },
        { L["Best a day"], list[1] and FT.C("up", "+" .. Money(list[1].daily)) or FT.C("dim", "—") },
        { L["Worth making"], string.format(L["%d recipes"], worth) },
        { L["You know"], string.format(L["%d that pay"], known) },
        { L["To 300"], (skill and skill >= 300) and FT.C("up", L["done"]) or (cost and Money(cost) or FT.C("dim", "—")) },
        { L["Pays back in"], payback and (payback < 1 and L["a day"] or string.format(L["%d days"], math.ceil(payback))) or FT.C("dim", "—") },
    })
    if not skill then
        UI.FitBits(f.hold, L["You don't have it: a trainer teaches it."])
    elseif known > 0 then
        UI.FitBits(f.hold, string.format(L["%d of your recipes pay today."], known))
    else
        UI.FitBits(f.hold, FT.C("orange", L["Nothing you can make pays today."]) .. " " .. L["Level it up shows the climb and what's up there."])
    end
    UI.FitBits(f.who, payback and FT.C("dim", string.format(L["The climb against its best recipe: about %d days of selling."], math.ceil(payback))) or "")
    C.SetChips(f, {
        { L["Level it up"], { "level", prof } },
        { L["Its profit crafts"], { "crafts", prof } },
    })
    f.open:SetLabel(L["Open Level it up"])
    f.openFn = function() K.Open("level", prof) end
end }
