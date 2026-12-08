-- Wolf: a spare file (Update 76.1). Holds (Update 77): Wolf Lite's Full version tab; (Update 81) Wolf Beta's Closed
-- beta tab - what the closed beta (the full Wolf) adds. (Update 82.2) Feedback and closed beta requests go to the
-- CurseForge page's comments. (Update 106, Jay) the full Wolf by a tip of gold with your Discord name. Only in Beta.
local _, FT = ...
local UI = FT.UI
local L = FT.L

local T = {}
FT.Tabs = FT.Tabs or {}
FT.Tabs.full = T

-- who to ask, in game
local WHO = "Petco"
-- (Update 106, Jay: "when people tip gold, have them send me their Discord username when they tip the gold in the
-- mail, and then I'll reach back out to them ... help them get the version with all the updates") mail goes only to
-- a character on your own realm and side: Jay's, by realm and side
-- (Update 107, Jay) who to mail, always shown: no guessing the player's realm (since Forever's Nov 20 patch the game
-- gives addons no realm name, and the old check sent every player to the comments). Mail from another realm or side
-- simply doesn't arrive - the game says so - and the page says where Jay plays
T.TIP_GOLD = 50
T.TIP_SHOW = "Petco Forever"
T.TIP_WHERE = "Alliance, PvP realm"
function T.TipTo() return T.TIP_SHOW end
-- at a mailbox: the letter filled in - Jay's character, and a subject asking for the Discord name
function T.FillMail()
    local to = T.TipTo()
    if not to then return false end
    if not (MailFrame and MailFrame:IsShown() and SendMailNameEditBox) then return false end
    if MailFrameTab_OnClick and MailFrameTab2 then pcall(MailFrameTab_OnClick, MailFrameTab2, 2) end
    SendMailNameEditBox:SetText(to)
    if SendMailSubjectEditBox then
        SendMailSubjectEditBox:SetText(L["Wolf - my Discord: "])
        SendMailSubjectEditBox:SetFocus()
        if SendMailSubjectEditBox.SetCursorPosition then SendMailSubjectEditBox:SetCursorPosition(#SendMailSubjectEditBox:GetText()) end
    end
    -- the tip's gold in the letter's money (they still press Send)
    if SendMailMoney and MoneyInputFrame_SetCopper then pcall(MoneyInputFrame_SetCopper, SendMailMoney, T.TIP_GOLD * 10000) end
    return true
end

-- (only Lite has the tab: after Holdings, the last of the row)
if FT.LITE and FT.TAB_ORDER then
    local order = FT.TAB_ORDER
    local at = #order
    for i, k in ipairs(order) do if k == "settings" then at = i break end end
    table.insert(order, at, "full")
end

---------------------------------------------------------------------------
-- (Update 85, Jay) the weekly invite: once a week, each Wolf Beta account rolls by itself (no server; 1 in 200 in
-- Update 85, 1 in 40 since 85.6: a few players a week across Wolf Beta's). Picked: the Closed beta tab says so and hands over the full Wolf's companion
-- (it brings the full Wolf with it), the minimap button glows until the tab is opened, and a CurseForge comment is
-- asked for, not required. No pop-up, nothing in chat, and nobody is told who it was. The link is kept scrambled in
-- this file: it's never shown to anyone the roll didn't pick.
---------------------------------------------------------------------------
-- (85.6, Jay: "I don't mind people getting in") 1 in 40: about five a week where 1 in 200 made one
-- (95.7, Jay: "it is Christmas time. Feeling a little generous... let it happen every single day... a random winner
-- once a day") a roll a day, 1 in 200: about one a day across Wolf Beta's ~200 players a week (some days none, some
-- two - with no server, no Wolf knows who else rolled)
local ODDS = 200
local DAY = 86400
local LINK = { 111,119,127,117,128,65,50,58,108,118,123,107,128,103,59,106,114,120,52,93,108,119,110,116,100,118,90,58,92,124,115,105,58,119,114,115,104,108,120,114,122,50,111,116,132,117,111,122,102,113,54,102,122,114,125,104,113,116,116,123,54,90,122,113,115,87,117,116,104,114,122,86,112,121,130,119,49,112,125,114 }
local KEY = { 7, 3, 11, 5, 13 }
T.ODDS = ODDS
function T.Link()
    local out = {}
    for i, n in ipairs(LINK) do out[i] = string.char(n - KEY[(i - 1) % #KEY + 1]) end
    return table.concat(out)
end

-- this account's draw - (Update 106, Jay) no longer rolled: the full Wolf comes from a tip now. Anyone picked
-- before keeps their link
function T.Picked()
    if not (FT.LITE and FT.db) then return false end
    local inv = FT.db.invite
    if type(inv) ~= "table" then inv = {}; FT.db.invite = inv end
    return inv.picked ~= nil
end
T.DAY = DAY
-- picked, and the tab not opened since: the minimap button's glow says something's waiting
function T.InviteWaiting() return T.Picked() and not (FT.db.invite and FT.db.invite.seen) end
FT.On("FT_READY", function()
    if FT.LITE and T.Picked() and FT.UpdateMinimapDot then C_Timer.After(6, FT.UpdateMinimapDot) end
end)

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
        L["Wolf's brain: every call weighs raids, recipes, the market's week and what's coming"],
        L["The auction house's Buy list, and sell-down plans for what you hold a lot of"],
        L["Mass crafting as big as you like, and the Wolf Pack to craft with friends"],
        L["Every list in full: crates, raid crafts, what levelers and raiders burn"],
        L["Level it up, farms, drops and dungeons"],
        L["Prices every hour, and updates on their own"],
        -- (Update 106, Jay: the automation is the full Wolf's - said here)
        L["Automation: Make crafts each leveling step in one click, and the route's recipes are learned for you at the trainer"],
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
    local picked = T.Picked()
    if picked then
        -- (Update 85) the weekly invite: this account was picked
        title:SetText(L["You've been picked for Wolf's closed beta"])
        -- (85.6, Jay) what the download is, plainly, so nobody's scared to install it; keep the link to yourself
        closed:SetText(L["This is your invite to the full Wolf. The button gives you a link to Wolf prices: a small Windows app from Wolf's maker that installs the full Wolf and keeps its prices fresh every hour. It's free, its code is public on GitHub, and it only installs and updates Wolf: no accounts, nothing sent anywhere. Windows may warn you the first time because it's a new app: choose More info, then Run anyway. It's a closed beta, so please keep the link to yourself. And tell us what you'd like to see next in the comments on Wolf Beta's CurseForge page."])
        FT.db.invite.seen = true
        if FT.UpdateMinimapDot then FT.UpdateMinimapDot() end
    else
        -- (Update 106, Jay) the full Wolf by a tip: mail Jay's character a few gold with your Discord name; he reaches
        -- out and sets you up. Wolf's code is public - nothing's hidden; the full Wolf's hourly prices just can't
        -- come through CurseForge
        title:SetText(L["Get the full Wolf"])
        -- (Update 107) always who and where: the name, the side and the realm type
        local how = string.format(L["Support Wolf: mail %s (%s) a %dg tip with your Discord name in the subject. %s will reach out on Discord and set you up with the full Wolf: its hourly prices and every update."],
            FT.C("accent", T.TIP_SHOW), T.TIP_WHERE, T.TIP_GOLD, WHO)
        closed:SetText(how .. "\n\n" .. FT.C("muted", L["Why a tip? The full Wolf's prices update every hour through a small companion app, and CurseForge only takes addon files. Wolf is open source and Wolf Beta stays free."]))
    end
    local to = T.TipTo()
    local btn = UI.Button(col, picked and L["Get the full Wolf"] or (to and L["Fill in the mail"] or L["CurseForge page"]), 10, 26, "primary", function()
        if picked then
            FT.ShowLink(L["The full Wolf"], L["Copy the link into your browser. It downloads WolfPricesSetup.exe: run it, and it installs the full Wolf in place of Wolf Beta. Please don't share the link: it's a closed beta."], T.Link())
            return
        end
        if to then
            if T.FillMail() then
                FT.Print(string.format(L["The mail to %s is filled in with the %dg: add your Discord name after the subject and press Send."], T.TIP_SHOW, T.TIP_GOLD))
            else
                FT.Print(string.format(L["At a mailbox, press this again: the mail to %s is filled in for you (your Discord name goes in the subject)."], T.TIP_SHOW))
            end
            return
        end
        FT.ShowLink(L["Wolf Beta on CurseForge"], L["Copy the link, open it in your browser, and post in the Comments tab:"], FT.URL_CURSEFORGE)
    end)
    btn:FitText(28)
    btn:SetPoint("TOP", closed, "BOTTOM", 0, -16)
    if not picked then
        if to then
            btn:SetTip(L["Fill in the mail"], string.format(L["At a mailbox: the mail to %s with the %dg tip, the subject ready for your Discord name. You press Send."], T.TIP_SHOW, T.TIP_GOLD))
        else
            btn:SetTip(L["CurseForge page"], L["The link to Wolf Beta's page, to copy into your browser. The Comments tab is where to post."])
        end
    end
    local foot = UI.Text(col, 11, "muted", "CENTER")
    foot:SetPoint("TOP", btn, "BOTTOM", 0, -22)
    foot:SetText(string.format(L["Made by %s."], WHO))
end
