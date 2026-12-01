-- Wolf: a spare file (Update 76.1). Holds (Update 77): Wolf Lite's Full version tab; (Update 81) Wolf Beta's Closed
-- beta tab - what the closed beta (the full Wolf) adds. It's invite-only: the page asks no one to whisper (free: no
-- money, ever - Blizzard's and CurseForge's rules, and the point). Only in Beta (the release robot's CurseForge build).
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs = FT.Tabs or {}
FT.Tabs.full = T

-- who to ask, in game
local WHO = "Petco"

-- (only Lite has the tab: after Holdings, the last of the row)
if FT.LITE and FT.TAB_ORDER then
    local order = FT.TAB_ORDER
    local at = #order
    for i, k in ipairs(order) do if k == "settings" then at = i break end end
    table.insert(order, at, "full")
end

function T.Build(p)
    local col = CreateFrame("Frame", nil, p)
    col:SetPoint("TOP", 0, -36)
    col:SetSize(520, 420)
    local logo = UI.Icon(col, 56)
    logo:SetPoint("TOP", 0, 0)
    logo:SetIcon(FT.LOGO)
    local title = UI.Text(col, 20, "accent", "CENTER")
    title:SetPoint("TOP", logo, "BOTTOM", 0, -14)
    title:SetText(L["Wolf's closed beta"])
    local intro = UI.Text(col, 13, "text", "CENTER")
    intro:SetPoint("TOP", title, "BOTTOM", 0, -10)
    intro:SetWidth(500)
    -- (Update 81) Wolf Beta: the open part of Wolf's beta. The closed beta is invite-only: no button to whisper
    intro:SetText(L["Wolf Beta is the open part of Wolf's beta: prices and a taste of the tools. The closed beta is the full Wolf, and adds:"])
    local lines = {
        L["Wolf's brain and its Outlook: every call weighs raids, recipes and the market's week"],
        L["The auction house's Buy list, and sell-down plans for what you hold a lot of"],
        L["Production as big as you like, and Crew to craft with a friend"],
        L["Every list in full: crates, raid crafts, what levelers and raiders burn"],
        L["Level it up, farms, drops and dungeons"],
        L["Prices every hour, and updates on their own"],
    }
    local prev = intro
    for i, t in ipairs(lines) do
        local fs = UI.Text(col, 13, "text")
        fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", i == 1 and 30 or 0, i == 1 and -14 or -8)
        fs:SetWidth(460)
        fs:SetText(FT.C("accent", "•  ") .. t)
        prev = fs
    end
    local ask = UI.Text(col, 13, "text", "CENTER")
    ask:SetPoint("TOP", prev, "BOTTOM", 0, -22)
    ask:SetPoint("LEFT", col, "LEFT", 10, 0)
    ask:SetPoint("RIGHT", col, "RIGHT", -10, 0)
    ask:SetText(L["The closed beta is invite-only, for friends and guildies, and it's full for now. Wolf Beta keeps getting updates here."])
    local foot = UI.Text(col, 11, "muted", "CENTER")
    foot:SetPoint("TOP", ask, "BOTTOM", 0, -26)
    foot:SetText(string.format(L["Made by %s."], WHO))
end
