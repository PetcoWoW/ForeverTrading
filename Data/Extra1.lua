-- Wolf: Wolf's Den (its own addon, WolfDen - Wolf Beta's companion on CurseForge, updated once a day): the daily
-- prices of every US auction house and every crafting recipe. (This file was a spare in the file list.)
--  * the recipes: Wolf's own when it carries them (the full Wolf does), else the Den's (Wolf Beta leaves its own out)
--  * the prices: the Den's daily file or Wolf's own (the hourly one the full Wolf gets): whichever was built later.
--    Chosen once, here; the other is let go so it doesn't sit in memory.
local _, FT = ...

-- the recipe file's tables (Data/Recipes.lua: the recipes, the enchants, the recipe items)
local RECIPES = { "RECIPE_DB", "ENCHANT_DB", "RECIPE_ITEMS" }

-- what only the hourly file carries, kept when the Den's prices are the newer ones
local KEEP = { "release", "companion", "intel", "web", "dial" }

local function Usable(f)
    return type(f) == "table" and type(f.regions) == "table"
end

local function Take()
    local den = WolfDen
    if type(den) ~= "table" then return false end
    for _, name in ipairs(RECIPES) do
        if FT[name] == nil and type(den[name]) == "table" then FT[name] = den[name] end
        -- (Update 132: the companion puts the Den beside the full Wolf too) Wolf's own recipes are the ones used: the
        -- Den's copy is let go, so it isn't held twice
        if FT[name] ~= den[name] then den[name] = nil end
    end
    local daily = den.FEED
    if Usable(daily) then
        local mine = FT.FEED
        if not Usable(mine) or (tonumber(daily.built) or 0) > (tonumber(mine.built) or 0) then
            if type(mine) == "table" then
                for _, k in ipairs(KEEP) do
                    if daily[k] == nil then daily[k] = mine[k] end
                end
            end
            FT.FEED = daily
            FT.denPrices = true
        end
    end
    den.FEED = nil
    return true
end
FT.TakeDen = Take

-- (it loads first, when it's there: Wolf's TOC names it an optional dependency)
if not Take() then
    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDON_LOADED")
    f:SetScript("OnEvent", function(self, _, name)
        if name == "WolfDen" and Take() then
            self:UnregisterAllEvents()
            if FT.Fire then FT.Fire("FT_SOURCES_CHANGED") end
        end
    end)
end
