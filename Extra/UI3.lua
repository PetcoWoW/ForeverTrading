-- Wolf: a spare file (Update 76.1). Holds (Update 77): Wolf Lite's Full version tab; (Update 81) Wolf Beta's Closed
-- beta tab - what the closed beta (the full Wolf) adds. (Update 82.2) Feedback and closed beta requests go to the
-- CurseForge page's comments (free: no money, ever - Blizzard's and CurseForge's rules, and the point). Only in Beta.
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
        L["Wolf's brain, its Outlook and Intel: every call weighs raids, recipes, the market's week and what's coming"],
        L["The auction house's Buy list, and sell-down plans for what you hold a lot of"],
        L["Mass crafting as big as you like, and the Wolf Pack to craft with friends"],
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
    -- (Update 82.2, Jay) no sign-up through the game: CurseForge's comments, where everyone sees what's asked for
    local ask = UI.Text(col, 13, "text", "CENTER")
    ask:SetPoint("TOP", prev, "BOTTOM", 0, -22)
    ask:SetPoint("LEFT", col, "LEFT", 10, 0)
    ask:SetPoint("RIGHT", col, "RIGHT", -10, 0)
    if ask.SetWordWrap then ask:SetWordWrap(true) end
    ask:SetText(L["Wolf Beta changes all the time, and what comes next comes from you: post what you'd like to see, and anything that's off, in the comments on Wolf Beta's CurseForge page."])
    local closed = UI.Text(col, 13, "text", "CENTER")
    closed:SetPoint("TOP", ask, "BOTTOM", 0, -12)
    closed:SetPoint("LEFT", col, "LEFT", 10, 0)
    closed:SetPoint("RIGHT", col, "RIGHT", -10, 0)
    if closed.SetWordWrap then closed:SetWordWrap(true) end
    closed:SetText(FT.C("accent", L["Want the closed beta?"]) .. " " .. L["Post your character's name (and Alliance or Horde) in those comments. Testers are picked at random, and Petco reaches out in the game."])
    local btn = UI.Button(col, L["CurseForge page"], 10, 26, "primary", function()
        FT.ShowLink(L["Wolf Beta on CurseForge"], L["Copy the link, open it in your browser, and post in the Comments tab:"], FT.URL_CURSEFORGE)
    end)
    btn:FitText(28)
    btn:SetPoint("TOP", closed, "BOTTOM", 0, -16)
    btn:SetTip(L["CurseForge page"], L["The link to Wolf Beta's page, to copy into your browser. The Comments tab is where to post."])
    local foot = UI.Text(col, 11, "muted", "CENTER")
    foot:SetPoint("TOP", btn, "BOTTOM", 0, -22)
    foot:SetText(string.format(L["Made by %s."], WHO))
end
