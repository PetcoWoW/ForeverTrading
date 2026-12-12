-- Wolf: clicks outside Wolf, and the parts that must match (Update 132; this file was a spare). Three of Midas's good
-- habits (Rebo's Midas):
--   Alt-click an item - in your bags, a chat link, the auction house - puts its price card in your chat box: what it
--     costs now, its usual, the week's low and how fast it sells. It's in the box for you to send (Enter), on the
--     channel you last spoke in: the one-click answer to a guildmate's "price check?". Nothing is ever sent for you.
--   Shift-click an item link in chat (while you aren't typing) opens its card in Wolf.
--   Wolf Data (beside Wolf, from the same download) from another version, or Wolf's Den's prices days old, or Wolf
--     updated while the game ran: one chat line says so, once a session.
-- Settings > Interface turns the clicks off (FT.S.altCard, FT.S.shiftCard).
local _, FT = ...
local L = FT.L

local function G(c) return FT.MoneyPlain(math.floor(c + 0.5)) end

-- the card's words: "[Thorium Bar] Wolf: 2g 10s now · usual 2g 60s · week's low 1g 95s · sells 140 a day"
function FT.PriceCardText(itemID)
    if not itemID then return nil end
    local s = FT.An and FT.An.Stats(itemID)
    local now = s and s.price
    local _, _, _, _, link = FT.Item(itemID)
    local name = link or FT.ItemText(itemID)
    if not now then return string.format(L["%s Wolf: no price yet"], name) end
    local bits = { string.format(L["%s now"], G(now)) }
    local r = FT.Feed and FT.Feed.Read and FT.Feed.Read(itemID)
    local usual = (r and r.usual) or (s and (s.fair or s.avg))
    if usual then bits[#bits + 1] = string.format(L["usual %s"], G(usual)) end
    local low
    for _, d in ipairs(FT.Hist and FT.Hist.Daily and FT.Hist.Daily(itemID, 7) or {}) do
        if d.l and d.l > 0 and (not low or d.l < low) then low = d.l end
    end
    if low then bits[#bits + 1] = string.format(L["week's low %s"], G(low)) end
    local rate = FT.Sales and FT.Sales.Rate and FT.Sales.Rate(itemID)
    if rate and rate.perDay and rate.perDay >= 1 then bits[#bits + 1] = string.format(L["sells %s a day"], FT.Num(math.floor(rate.perDay + 0.5))) end
    return name .. " " .. L["Wolf:"] .. " " .. table.concat(bits, " · ")
end

-- in the box you're typing in, or a new one on the channel you last spoke in
function FT.PostPriceCard(itemID)
    local text = FT.PriceCardText(itemID)
    if not text then return false end
    local box = ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()
    if box then box:Insert(text) return true end
    if ChatFrame_OpenChat then ChatFrame_OpenChat(text) return true end
    return false
end

local function Typing() return ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() ~= nil end

if hooksecurefunc and HandleModifiedItemClick then
    hooksecurefunc("HandleModifiedItemClick", function(link)
        if not (FT.S and FT.S.altCard ~= false) then return end
        if not (IsAltKeyDown and IsAltKeyDown()) or (IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown()) then return end
        if InCombatLockdown and InCombatLockdown() then return end
        local id = FT.ItemIDFromLink(link)
        if id and not (FT.Secret and FT.Secret(id)) then FT.PostPriceCard(id) end
    end)
end

local function OnLink(link)
    if not (FT.S and FT.S.shiftCard ~= false) then return end
    if not (IsShiftKeyDown and IsShiftKeyDown()) or Typing() then return end
    if InCombatLockdown and InCombatLockdown() then return end
    if type(link) ~= "string" or not link:find("^item:") then return end
    local id = tonumber(link:match("^item:(%d+)"))
    if id and FT.PeekItem then
        if not (FT.IsShown and FT.IsShown()) and FT.Show then FT.Show() end
        FT.PeekItem(id)
    end
end
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("SetItemRef", function(_, link) OnLink(link) end)
elseif hooksecurefunc and SetItemRef then
    hooksecurefunc("SetItemRef", function(link) OnLink(link) end)
end

---------------------------------------------------------------------------
-- The parts that must match
---------------------------------------------------------------------------
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local Loaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
local function Mid(v) local m = tostring(v or ""):match("^v?%d+%.(%d+)") return m and tonumber(m) end

function FT.PartsCheck()
    local out = {}
    local mine = Mid(FT.VERSION)
    -- Wolf Data comes in Wolf's own download: another version means one of the two didn't update
    if Loaded and GetMeta and Loaded("WolfData") then
        local theirs = Mid(GetMeta("WolfData", "Version"))
        if mine and theirs and theirs ~= mine and theirs > 0 and mine > 108 and theirs > 108 then
            out[#out + 1] = string.format(L["Wolf Data is from Update %d and Wolf from Update %d: update them together (the companion or CurseForge does both), then restart the game once."], theirs, mine)
        end
    end
    -- Wolf's Den's prices (CurseForge's Wolf): days old means the Den isn't updating
    if FT.denPrices and FT.FEED and tonumber(FT.FEED.built) then
        local days = math.floor((time() - tonumber(FT.FEED.built)) / 86400)
        if days >= 3 then out[#out + 1] = string.format(L["Wolf's Den's prices are %d days old: update Wolf's Den in CurseForge (it comes every hour)."], days) end
    end
    -- the code says a newer Wolf than the file list the game read at launch: updated while the game ran
    local toc = GetMeta and GetMeta("WolfOfBootyBay", "Version")
    local tocMid = Mid(toc)
    if mine and tocMid and tocMid < mine then
        out[#out + 1] = string.format(L["Wolf was updated to Update %d while the game ran: restart the game once to load its new files (a /reload isn't enough)."], mine)
    end
    return out
end

FT.On("FT_READY", function()
    C_Timer.After(20, function()
        local ok, lines = pcall(FT.PartsCheck)
        if ok then for _, line in ipairs(lines) do FT.Tell(line) end end
    end)
end)
