-- Wolf: a spare file (Update 76.1). Held Wolf Lite's Full version tab (77) and Wolf Beta's Closed beta tab (81-108).
-- (Update 109, Jay: "one singular Wolf ... it doesn't sit right with me to ask people money for this") the Support
-- page: Wolf is free, all of it. Who made it and where he plays, for anyone who'd like to mail a few gold (nothing in
-- return, and no mail filled in for them), and the CurseForge page - a comment, a like.
-- Opened from the status bar's Support, Settings > About, /wolf support.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local S = {}
FT.SupportPage = S
S.WHO = "Petco Forever"
S.SIDE = "Alliance"
S.REALM = "PvP realm"

local page
local function Build()
    local d = UI.Dialog("WolfOfBootyBaySupport", 500, 380, { bar = true })
    d.close = UI.CloseButton(d, function() d:Hide() end)
    d.close:SetPoint("TOPRIGHT", -8, -8)
    d.texts = {}
    local logo = UI.Icon(d, 52)
    logo:SetPoint("TOP", 0, -26)
    logo:SetIcon(FT.LOGO)
    local title = UI.Text(d, 18, "accent", "CENTER")
    title:SetPoint("TOP", logo, "BOTTOM", 0, -12)
    title:SetText(L["Wolf is free. All of it."])
    local function Para(anchor, gap, text, color)
        local fs = UI.Text(d, 13, color or "text", "CENTER")
        fs:SetPoint("TOP", anchor, "BOTTOM", 0, -gap)
        fs:SetPoint("LEFT", d, "LEFT", 30, 0)
        fs:SetPoint("RIGHT", d, "RIGHT", -30, 0)
        if fs.SetWordWrap then fs:SetWordWrap(true) end
        fs:SetText(text)
        d.texts[#d.texts + 1] = text
        return fs
    end
    local p1 = Para(title, 12, L["No paid version, nothing locked. Wolf is a fun experiment, and everything in it is yours."])
    local p2 = Para(p1, 14, string.format(L["If Wolf made you some gold and you'd like to say thanks, you can mail a few gold to %s (%s, %s). Totally optional: you don't get anything extra, it just helps support Wolf. Not on that side? No worries at all."],
        FT.C("accent", S.WHO), S.SIDE, S.REALM))
    local p3 = Para(p2, 14, L["The best support costs nothing: leave a comment on Wolf's CurseForge page, and give the project a like. That's also where to tell us what you'd like next, or anything that's off."])
    local btn = UI.Button(d, L["Wolf on CurseForge"], 10, 26, "primary", function() FT.ShowCurseForge() end)
    btn:FitText(28)
    btn:SetPoint("TOP", p3, "BOTTOM", 0, -18)
    btn:SetTip(L["Wolf on CurseForge"], L["The link to copy into your browser: comment, and like the project."])
    local foot = UI.Text(d, 11, "muted", "CENTER")
    foot:SetPoint("BOTTOM", 0, 14)
    foot:SetText(L["Made by Petco. Thanks for using Wolf."])
    return d
end

function FT.ShowSupportPage()
    page = page or Build()
    page:Show()
    page:Raise()
    return page
end
