-- Wolf: where items come from, which dungeons drop what, the farm spots - taken from Wolf Data.
-- Those tables are built from open game databases (ForeverDB, cMaNGOS and the Drop Tables contributors) under their
-- own licences, so they ship apart, as their own addon (WolfData, its LICENSE and NOTICE). Wolf works without it:
-- the pages that use them say less.
local _, FT = ...

local TABLES = { "SRC_BUILT", "SRC", "SRC_N", "SRC_O", "SRC_Q", "SRC_H", "SRC_LIST_FAIRE", "SRC_LIST_PVP", "SRC_LIST_PVPMATS",
    "SRC_PVP", "SRC_EVENTS", "SRC_DEAD", "SRC_MF", "SRC_WORLD", "SRC_FEW", "SRC_GRAY", "SRC_GEAR", "DNG", "SPOTS", "ROUTES" }

local function Take()
    local data = WolfData
    if type(data) ~= "table" then return false end
    for _, name in ipairs(TABLES) do
        if data[name] ~= nil then FT[name] = data[name] end
    end
    return true
end

-- (it loads first, when it's there: Wolf's TOC names it an optional dependency)
if not Take() then
    local f = CreateFrame("Frame")
    f:RegisterEvent("ADDON_LOADED")
    f:SetScript("OnEvent", function(self, _, name)
        if name == "WolfData" and Take() then self:UnregisterAllEvents() end
    end)
end
