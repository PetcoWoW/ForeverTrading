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
        L["Wolf's brain, its Outlook and Intel: every call weighs raids, recipes, the market's week and what's coming"],
        L["The auction house's Buy list, and sell-down plans for what you hold a lot of"],
        L["Production as big as you like, and the Wolf Pack to craft with friends"],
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
    ask:SetText(L["The closed beta is invite-only. Sign up here: your Wolf hands it to Petco's next time you're both online - no whisper needed."])
    -- (Update 81) the sign-up: a note, a button, where it stands
    local note = UI.Input(col, 300, 24, L["A note (optional): your guild, a friend who knows you"], nil, nil)
    note:SetPoint("TOP", ask, "BOTTOM", -60, -14)
    if note.SetMaxLetters then note:SetMaxLetters(120) end
    local btn = UI.Button(col, L["Sign up"], 110, 26, "primary", function()
        FT.Signup.Request(note:GetText())
        note:ClearFocus()
    end)
    btn:SetPoint("LEFT", note, "RIGHT", 10, 0)
    local status = UI.Text(col, 11, "dim", "CENTER")
    status:SetPoint("TOP", note, "BOTTOM", 60, -10)
    status:SetPoint("LEFT", col, "LEFT", 10, 0)
    status:SetPoint("RIGHT", col, "RIGHT", -10, 0)
    if status.SetWordWrap then status:SetWordWrap(true) end
    local function Show()
        local s = FT.Signup.Mine()
        local horde = UnitFactionGroup and UnitFactionGroup("player") == "Horde"
        if s and s.sent then
            status:SetText(FT.C("up", L["Petco has your sign-up."]))
            btn:SetLabel(L["Update"])
        elseif s then
            status:SetText(horde and FT.C("accent", L["Saved. Sign-ups reach Petco on Alliance only: on Horde, ask a friend who knows him."])
                or L["Saved: it reaches Petco next time you're both online."])
            btn:SetLabel(L["Update"])
        else
            status:SetText(horde and L["Sign-ups reach Petco on Alliance only: on Horde, ask a friend who knows him."] or "")
        end
    end
    T.ShowSignup = Show
    FT.On("FT_SIGNUP_CHANGED", Show)
    Show()
    local foot = UI.Text(col, 11, "muted", "CENTER")
    foot:SetPoint("TOP", status, "BOTTOM", 0, -22)
    foot:SetText(string.format(L["Made by %s."], WHO))
end
