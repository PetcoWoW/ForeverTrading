-- Wolf: the links (Update 87, the connectivity update; this file was one of 86's spares).
-- (Jay: "every part of Wolf leads to another part") Wolf is a handful of things - an item, a recipe, a profession, a
-- farm spot, a dungeon, a character, a run - and each has one home. Every mention of one, anywhere, opens that home;
-- every home answers the next questions and links on. One click rule for all of it:
--   click        its home (an item: its card; on Market, the page)
--   shift-click  an item into chat;  ctrl-click  an item in the dressing room
--   right-click  the item menu: its card, Market, watch, the Buy list, craft it, where it drops, link it
-- and every hover ends with where a click goes. Each jump goes on the back arrow's trail.
local _, FT = ...
local L = FT.L

local K = {}
-- (a big update: the full Wolf only. Wolf Beta keeps its clicks as they were - every caller checks FT.Link)
if FT.LITE then return end
FT.Link = K

K.KINDS = { "item", "recipe", "prof", "spot", "dungeon", "char", "run" }

-- a profession's own icon
K.PROF_ICON = { Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing", Leatherworking = "Interface\\Icons\\Trade_LeatherWorking",
    Tailoring = "Interface\\Icons\\Trade_Tailoring", Alchemy = "Interface\\Icons\\Trade_Alchemy",
    Engineering = "Interface\\Icons\\Trade_Engineering", Enchanting = "Interface\\Icons\\Trade_Engraving",
    Mining = "Interface\\Icons\\Trade_Mining", Herbalism = "Interface\\Icons\\Spell_Nature_NatureTouchGrow",
    Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01", Cooking = "Interface\\Icons\\INV_Misc_Food_15",
    ["First Aid"] = "Interface\\Icons\\Spell_Holy_SealOfSacrifice", Fishing = "Interface\\Icons\\Trade_Fishing" }
K.GATHER = { Herbalism = true, Mining = true, Skinning = true }
K.SPOT_ICON = { mobs = "Interface\\Icons\\Ability_Hunter_Pathfinding", Herbalism = "Interface\\Icons\\INV_Misc_Flower_02",
    Mining = "Interface\\Icons\\INV_Ore_Copper_01", Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01" }
K.DUNGEON_ICON = "Interface\\Icons\\INV_Misc_Key_13"

---------------------------------------------------------------------------
-- Where you are: the zone, and its continent (a spot across the sea is a boat or a flight further)
---------------------------------------------------------------------------
local KALIMDOR = {}
for _, z in ipairs({ "Durotar", "Mulgore", "Teldrassil", "Darkshore", "The Barrens", "Ashenvale", "Stonetalon Mountains",
    "Thousand Needles", "Desolace", "Dustwallow Marsh", "Feralas", "Tanaris", "Azshara", "Felwood", "Un'Goro Crater",
    "Silithus", "Moonglade", "Winterspring", "Orgrimmar", "Thunder Bluff", "Darnassus", "Ahn'Qiraj", "Onyxia's Lair",
    "Wailing Caverns", "Razorfen Kraul", "Razorfen Downs", "Zul'Farrak", "Maraudon", "Dire Maul", "Blackfathom Deeps",
    "Ragefire Chasm", "Moonglade", "Teldrassil", "Bloodmyst Isle", "Azuremyst Isle" }) do KALIMDOR[z] = true end
function K.Here() return (GetRealZoneText and GetRealZoneText()) or (GetZoneText and GetZoneText()) or "" end
function K.Continent(zone)
    if not zone or zone == "" then return nil end
    return KALIMDOR[zone] and "K" or "E"
end
-- where a place is, against where you are: "here", "near" (the same continent), "far" (across the sea)
function K.Distance(zone)
    local here = K.Here()
    if zone == here then return "here" end
    local a, b = K.Continent(zone), K.Continent(here)
    if not (a and b) then return nil end
    return a == b and "near" or "far"
end

---------------------------------------------------------------------------
-- Finding a thing by its key
---------------------------------------------------------------------------
-- a spot: by its name (and zone, when two share one)
function K.Spot(key)
    if type(key) == "table" then key = key.n end
    for _, x in ipairs(FT.Spots and FT.Spots.All and FT.Spots.All() or {}) do
        if x.spot.n == key then return x end
    end
    return nil
end
-- the spots an item comes from, the most of it an hour first: { { x = spot row, n = an hour, v = gold an hour } }
function K.SpotsWith(id)
    local out = {}
    for _, x in ipairs(FT.Spots and FT.Spots.All and FT.Spots.All() or {}) do
        for _, list in ipairs({ x.parts, x.skinParts }) do
            for _, p in ipairs(list or {}) do
                if p.id == id then out[#out + 1] = { x = x, n = p.n, v = p.v } break end
            end
        end
    end
    table.sort(out, function(a, b) return a.n > b.n end)
    return out
end
-- a dungeon: by its name (its worth worked out once per prices: every dungeon at once is a big sum)
local dCache
FT.On("FT_PRICES_CHANGED", function() dCache = nil end)
FT.On("FT_FARM_FOR", function() dCache = nil end)
local function Dungeons()
    if not dCache then dCache = FT.Drops and FT.Drops.DungeonsNow and FT.Drops.DungeonsNow("full") or {} end
    return dCache
end
K.Dungeons = Dungeons
function K.Dungeon(name)
    for _, d in ipairs(Dungeons()) do if d.name == name or d.base == name then return d end end
    return nil
end
-- the dungeons an item drops in, the best odds first: { { name, chance } } (from the loot tables: no sums)
function K.DungeonsWith(id)
    local out, seen = {}, {}
    local g = FT.Where and FT.Where.Get and FT.Where.Get(id)
    for _, x in ipairs(g and g.drops or {}) do
        local name = x.who and FT.Drops and FT.Drops.DungeonOf and FT.Drops.DungeonOf(x.who.zones)
        if name and not seen[name] then
            seen[name] = true
            out[#out + 1] = { name = name, chance = x.chance or 0, who = x.who.name }
        end
    end
    table.sort(out, function(a, b) return a.chance > b.chance end)
    return out
end
-- the recipe that makes an item (one you can learn first)
function K.RecipeOf(id)
    return (FT.UI.RecipeOf and FT.UI.RecipeOf(id)) or nil
end
-- the character you're on and its professions (The Desk's reading)
function K.Me() return FT.Desk and FT.Desk.Me and FT.Desk.Me() or { profs = {}, craft = {}, gold = 0, level = 60 } end

---------------------------------------------------------------------------
-- Opening a thing's home
---------------------------------------------------------------------------
local CARD = { spot = true, dungeon = true, prof = true }
-- walk: from a card's own node (the card keeps the trail; its back arrow walks it back)
function K.Open(kind, key, walk)
    if key == nil then return end
    local C = FT.ItemCard
    if kind == "item" then
        if walk and C and C.Shown() then return C.Open("item", key, true) end
        return FT.PeekItem(key)
    elseif CARD[kind] then
        if C and C.Open then return C.Open(kind, key, walk) end
    elseif kind == "recipe" then
        if C then C.Hide() end
        return FT.ShowCraft and FT.ShowCraft(key)
    elseif kind == "char" then
        if C then C.Hide() end
        FT.ShowSub("you", "portfolio")
        if FT.Tabs.portfolio and FT.Tabs.portfolio.SetView then FT.Tabs.portfolio.SetView("chars") end
    elseif kind == "run" then
        if C then C.Hide() end
        FT.ShowSub("you", "sessions")
    elseif kind == "level" then
        if C then C.Hide() end
        FT.SelectTab("craft")
        local T = FT.Tabs.craft
        if type(key) == "string" and T and T.SetProf then T.SetProf(key) end
        if T and T.SetView then T.SetView("level") end
    elseif kind == "dungeonrun" then
        if C then C.Hide() end
        local d = K.Dungeon(key)
        if d and FT.ShowDungeon then FT.ShowDungeon(d, "full") end
    elseif kind == "dungeondrops" then
        if C then C.Hide() end
        FT.ShowSub("make", "spots")
        if FT.Tabs.signals and FT.Tabs.signals.ShowDungeonDrops then FT.Tabs.signals.ShowDungeonDrops(key) end
    elseif kind == "crafts" then
        if C then C.Hide() end
        FT.SelectTab("craft")
        local T = FT.Tabs.craft
        if type(key) == "string" and T and T.SetProf then T.SetProf(key) end
        if T and T.SetView then T.SetView("recipes") end
    elseif kind == "spots" then
        -- Make gold's spot list, on a name or a profession
        if C then C.Hide() end
        FT.ShowSub("make", "spots")
        if FT.FilterPage and type(key) == "string" then FT.FilterPage(key) end
    end
end

-- where a click goes, in a few words (the hover's last line)
local HINT = { item = "its card", recipe = "the recipe", prof = "the profession's card", spot = "the spot's card",
    dungeon = "the dungeon's card", char = "your characters", run = "your runs", level = "Level it up", spots = "the farm spots",
    dungeonrun = "what a run is made of", dungeondrops = "all its drops", crafts = "its profit crafts" }
function K.Hint(kind)
    if kind == "item" and FT.currentTab == "market" then return L["it in Market"] end
    return L[HINT[kind] or "it"]
end

-- the hover's last line, once: "Click: its card · Right-click: more" (a tooltip that says its click already is left)
local function HasClickLine()
    for i = 1, (GameTooltip:NumLines() or 0) do
        local fs = _G["GameTooltipTextLeft" .. i]
        local t = fs and fs:GetText()
        if t and (t:find(L["Click"], 1, true) or t:find("Click", 1, true)) then return true end
    end
    return false
end
function K.Footer(owner, kind, more, hint)
    if not (GameTooltip:IsShown() and GameTooltip:GetOwner() == owner) then return end
    if HasClickLine() then return end
    local text = L["Click"] .. ": " .. (hint or K.Hint(kind or "item"))
    if more ~= false and (kind or "item") == "item" then text = text .. "  ·  " .. L["Right-click: more"] end
    GameTooltip:AddLine(text, 0.6, 0.64, 0.7)
    GameTooltip:Show()
end

-- a thing's own short hover (a node on a card, a tag under a sentence)
function K.Tip(owner, kind, key, anchor)
    if kind == "item" then
        FT.UI.TipItem(owner, key, anchor)
        K.Footer(owner, "item")
        return
    end
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
    if kind == "spot" then
        local x = K.Spot(key)
        local sp = x and x.spot
        GameTooltip:AddLine(sp and (L[sp.n] or sp.n) or tostring(key), 1, 1, 1)
        if sp then
            local h = FT.Spots.Hour(x)
            GameTooltip:AddLine((L[sp.zone] or sp.zone) .. "  ·  " .. string.format(L["level %s"], sp.lv), 0.75, 0.78, 0.82)
            GameTooltip:AddLine(string.format(L["About %s an hour"], FT.Money(math.floor(h or 0), "gold")), 0.12, 1, 0.12)
        end
    elseif kind == "dungeon" then
        local d = K.Dungeon(key)
        GameTooltip:AddLine(tostring(key), 1, 1, 1)
        if d then
            GameTooltip:AddLine(string.format(L["Level %s"], d.lv) .. "  ·  " .. string.format(L["%s each a run"], FT.Money(math.floor(d.each or 0), "gold")), 0.75, 0.78, 0.82)
        end
    elseif kind == "prof" then
        GameTooltip:AddLine(L[key] or key, 1, 1, 1)
        local me = K.Me()
        local skill = me.profs and me.profs[key]
        GameTooltip:AddLine(skill and string.format(L["Yours: %d"], skill) or L["You don't have it"], 0.75, 0.78, 0.82)
    elseif kind == "recipe" then
        local r = key
        GameTooltip:AddLine(r and r.output and FT.ItemText(r.output) or L["A recipe"], 1, 1, 1)
    else
        GameTooltip:AddLine(K.Hint(kind), 1, 1, 1)
    end
    GameTooltip:AddLine(L["Click"] .. ": " .. K.Hint(kind), 0.6, 0.64, 0.7)
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- An item, clicked anywhere: shift and ctrl are the game's (chat, dressing room), right is the menu, left its home.
-- Returns true when it was handled.
---------------------------------------------------------------------------
function K.ItemClick(id, button, anchor, extras)
    if not id then return false end
    if FT.UI.ItemClick(id) then return true end
    if button == "RightButton" then K.Menu(id, anchor, extras) return true end
    FT.PeekItem(id)
    return true
end

-- the item menu: what you can do with an item, from anywhere. extras: the list's own first ({ text, fn })
function K.Menu(id, anchor, extras)
    if not id then return end
    local M = FT.Market
    local items = { { FT.ItemText(id, 30) } }
    for _, e in ipairs(extras or {}) do items[#items + 1] = e end
    if #items > 1 then items[#items + 1] = { "-" } end
    items[#items + 1] = { L["Open its card"], function() FT.ItemCard.Show(id) end }
    items[#items + 1] = { L["Open in Market"], function() FT.ItemCard.Hide(); FT.OpenItem(id) end }
    if M.IsWatched(id) then
        items[#items + 1] = { L["Stop watching"], function() M.Unwatch(id) end }
    else
        items[#items + 1] = { L["Watch it"], function() M.Watch(id) end }
    end
    items[#items + 1] = { L["Watch options..."], function() FT.UI.WatchMenu(id, anchor) end }
    if FT.Shop and FT.Shop.Add then
        if FT.Shop.Has and FT.Shop.Has(id) then
            items[#items + 1] = { FT.C("dim", L["On your Buy list"]) }
        else
            items[#items + 1] = { L["Add to Buy list"], function()
                local p = FT.Price(id)
                FT.Shop.Add(id, 1, p and p * 1.02 or nil)
            end }
        end
    end
    local r = K.RecipeOf(id)
    if r then items[#items + 1] = { L["Craft it (the recipe)"], function() K.Open("recipe", r) end } end
    local spots, dungeons = K.SpotsWith(id), K.DungeonsWith(id)
    if spots[1] then
        local sp = spots[1].x.spot
        items[#items + 1] = { string.format(L["Where it drops: %s"], L[sp.n] or sp.n), function() K.Open("spot", sp.n) end }
    elseif dungeons[1] then
        items[#items + 1] = { string.format(L["Where it drops: %s"], dungeons[1].name), function() K.Open("dungeon", dungeons[1].name) end }
    elseif FT.Where and FT.Where.Farmable and FT.Where.Farmable(id) and FT.ShowFarm then
        items[#items + 1] = { L["Where it drops"], function() FT.ItemCard.Hide(); FT.ShowFarm(id) end }
    end
    local _, _, _, _, link = FT.Item(id)
    if link and ChatEdit_InsertLink then
        items[#items + 1] = { L["Link it in chat"], function()
            if not ChatEdit_InsertLink(link) and ChatFrame_OpenChat then ChatFrame_OpenChat(link) end
        end }
    end
    FT.ShowMenu(anchor, items)
end

-- the Desk's line about a thing today (nil: nothing on today's list)
function K.DeskLine(kind, key)
    if FT.LITE or not (FT.Desk and FT.Desk.List) then return nil end
    local ok, list = pcall(FT.Desk.List)
    if not ok then return nil end
    for _, st in ipairs(list or {}) do
        local hit = (kind == "item" and st.id == key)
            or (kind == "spot" and st.spot and st.spot.n == key)
            or (kind == "prof" and st.prof == key)
            or (kind == "spot" and st.go and st.go.spot and st.go.spot.n == key)
        if hit then return st end
    end
    return nil
end

---------------------------------------------------------------------------
-- Names inside sentences, clickable (where the game lets plain text be clicked; elsewhere the cards show them as
-- small tags under the sentence instead)
---------------------------------------------------------------------------
function K.Wrap(kind, key, text) return "|Hwolf:" .. kind .. ":" .. tostring(key) .. "|h" .. text .. "|h" end

-- each of refs ({ kind, key, name }) made a link where its name first shows in the text (not inside a link)
function K.Linkify(text, refs)
    text = text or ""
    for _, r in ipairs(refs or {}) do
        local name = r[3]
        if type(name) == "string" and #name >= 3 then
            local s, e = text:find(name, 1, true)
            if s and not text:sub(1, s - 1):find("|H[^|]*$") and not text:sub(1, s - 1):find("|h[^|]*$") then
                text = text:sub(1, s - 1) .. K.Wrap(r[1], r[2], text:sub(s, e)) .. text:sub(e + 1)
            end
        end
    end
    return text
end

-- the things a Desk line is about: its item, its spot, its profession, what it crafts
function K.StepRefs(st)
    local refs = {}
    if not st then return refs end
    local function Item(id) if id then local n = FT.Name(id); if n then refs[#refs + 1] = { "item", id, n } end end end
    Item(st.id)
    if st.recipe and st.recipe.output ~= st.id then Item(st.recipe.output) end
    Item(st.deMat)
    local sp = st.spot or (st.go and st.go.spot)
    if sp and sp.n then
        refs[#refs + 1] = { "spot", sp.n, L[sp.n] or sp.n }
        if L[sp.n] and L[sp.n] ~= sp.n then refs[#refs + 1] = { "spot", sp.n, sp.n } end
    end
    if st.prof then refs[#refs + 1] = { "prof", st.prof, L[st.prof] or st.prof } end
    return refs
end

-- a click on a name: its home (on a card: the card walks there; an item's right-click: its menu)
function K.HyperClick(owner, link, button)
    local kind, key = tostring(link):match("^wolf:(%a+):(.*)$")
    if not kind then
        if SetItemRef then SetItemRef(link, nil, button) end
        return
    end
    if kind == "item" then key = tonumber(key) end
    if key == nil then return end
    if kind == "item" and button == "RightButton" then K.Menu(key, owner) return end
    if kind == "item" and IsShiftKeyDown and IsShiftKeyDown() and FT.UI.ItemClick(key) then return end
    local C = FT.ItemCard
    if C and C.Shown() and (kind == "item" or (C.KINDS and C.KINDS[kind])) then C.Open(kind, key, true) return end
    K.Open(kind, key)
end

-- a frame whose texts' names can be clicked: true when this game allows it (Wolf then needs no tags)
function K.Hyper(frame)
    if not (frame and frame.SetHyperlinksEnabled) then return false end
    if frame.wolfHyper then return true end
    local ok = pcall(frame.SetHyperlinksEnabled, frame, true)
    if not ok then return false end
    frame:SetScript("OnHyperlinkClick", function(self, link, _, button) K.HyperClick(self, link, button) end)
    frame:SetScript("OnHyperlinkEnter", function(self, link)
        local kind, key = tostring(link):match("^wolf:(%a+):(.*)$")
        if not kind then return end
        if kind == "item" then key = tonumber(key) end
        if key ~= nil then K.Tip(self, kind, key, "ANCHOR_CURSOR") end
    end)
    frame:SetScript("OnHyperlinkLeave", function() GameTooltip:Hide() end)
    frame.wolfHyper = true
    return true
end

---------------------------------------------------------------------------
-- (Update 88, Jay: the brain across everything) the brain's week for an item - the Outlook, which reads the web's
-- routes (the new ones too: farmers heading to a spot, levelers on a route) - as a move worth showing
---------------------------------------------------------------------------
K.WEEK_MIN = 0.04
function K.Week(id)
    local o = id and FT.Outlook and FT.Outlook.For and FT.Outlook.For(id)
    -- (shown only when it leans apart from the whole market: on a young server most things slide together)
    local tide = FT.Outlook.Tide and FT.Outlook.Tide() or 0
    if not (o and o.move) or math.abs(o.move - (tide or 0)) < K.WEEK_MIN then return nil, o end
    return o.move, o
end
function K.WeekText(id)
    local m = K.Week(id)
    if not m then return nil end
    return FT.C(m > 0 and "up" or "down", string.format("%+d%%", math.floor(m * 100 + 0.5)))
end
-- a spot's (or any list of drops') week: their moves weighted by the gold each brings, and the two that move most
function K.WeekOf(parts)
    local sum, w, movers = 0, 0, {}
    for _, p in ipairs(parts or {}) do
        local v = p.v or p.worth or 0
        local m = K.Week(p.id)
        if v > 0 then
            sum, w = sum + v * (m or 0), w + v
            if m then movers[#movers + 1] = { id = p.id, m = m, v = v } end
        end
    end
    table.sort(movers, function(a, b) return math.abs(a.m) * a.v > math.abs(b.m) * b.v end)
    return w > 0 and math.max(-0.2, math.min(0.2, sum / w)) or 0, movers
end
-- "This week: Essence of Air -8%, Elemental Air +5%" (nil: nothing moving)
function K.WeekLine(parts)
    local _, movers = K.WeekOf(parts)
    if #movers == 0 then return nil end
    local bits = {}
    for i = 1, math.min(2, #movers) do bits[#bits + 1] = (FT.Name(movers[i].id) or "?") .. " " .. K.WeekText(movers[i].id) end
    return FT.C("dim", L["The brain, this week"] .. ": ") .. table.concat(bits, FT.C("dim", ", "))
end
