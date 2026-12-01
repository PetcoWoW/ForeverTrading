-- Wolf: a spare file (Update 76.1). Holds (Update 77): Wolf Lite's Full version tab - a small page that says what the
-- full Wolf adds and who to ask for it (it's free: no money, ever - Blizzard's and CurseForge's rules, and the point).
-- Only in Lite (the release robot's CurseForge build); the full Wolf never shows it.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs = FT.Tabs or {}
FT.Tabs.full = T

-- who to ask, in game
local WHO, WHERE = "Petco", "WoW Forever, Alliance, PvP realm"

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
    title:SetText(L["The full Wolf"])
    local intro = UI.Text(col, 13, "text", "CENTER")
    intro:SetPoint("TOP", title, "BOTTOM", 0, -10)
    intro:SetWidth(500)
    intro:SetText(L["Wolf Lite is a taste. The full Wolf is free for friends and guildies, and adds:"])
    local lines = {
        L["Wolf's brain: every call weighs raids, leveling and recipes, not just the price"],
        L["Sells to levelers: what levelers and raiders burn, with a call on each"],
        L["Level it up: every profession to 300 at today's prices"],
        L["Farms, drops and dungeons worth your time"],
        L["Prices every hour, and updates on their own (the Wolf prices app)"],
    }
    local prev = intro
    for i, t in ipairs(lines) do
        local fs = UI.Text(col, 13, "text")
        fs:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", i == 1 and 40 or 0, i == 1 and -14 or -8)
        fs:SetWidth(440)
        fs:SetText(FT.C("accent", "•  ") .. t)
        prev = fs
    end
    local ask = UI.Text(col, 14, "text", "CENTER")
    ask:SetPoint("TOP", prev, "BOTTOM", 0, -22)
    ask:SetPoint("LEFT", col, "LEFT", 10, 0)
    ask:SetPoint("RIGHT", col, "RIGHT", -10, 0)
    ask:SetText(string.format(L["To get it, message %s in game (%s). It's free."], FT.C("accent", WHO), WHERE))
    local btn = UI.Button(col, string.format(L["Whisper %s"], WHO), 160, 28, "primary", function()
        if ChatFrame_OpenChat then ChatFrame_OpenChat("/w " .. WHO .. " ") end
    end)
    btn:SetPoint("TOP", ask, "BOTTOM", 0, -14)
    local note = UI.Text(col, 11, "dim", "CENTER")
    note:SetPoint("TOP", btn, "BOTTOM", 0, -8)
    note:SetWidth(500)
    note:SetText(string.format(L["A whisper reaches %s when he's online and you're Alliance; otherwise, look him up next time you play."], WHO))
    local foot = UI.Text(col, 11, "muted", "CENTER")
    foot:SetPoint("TOP", note, "BOTTOM", 0, -26)
    foot:SetText(string.format(L["Made by %s for friends and guildies."], WHO))
end
