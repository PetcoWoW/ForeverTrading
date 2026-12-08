-- Wolf: a spare file (Update 80.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart. (Update 82's tag filter lived here; Update 83 took it out: the lists say one thing each.)
local _, FT = ...
FT.On("FT_READY", function() if FT.S then FT.S.tagPick = nil end end)

---------------------------------------------------------------------------
-- (Update 99, Jay: "we should add some festive Christmas themes to the add-on... just a little shout out to
-- Christmas coming up soon. Something festive.") December 1 to January 6: a candy-cane stripe under the header, a
-- little snow drifting in it (inside Wolf's window only: streamer-safe), and one holiday line in chat a day. The
-- skin stays as it is. Settings > General > Festive touches.
---------------------------------------------------------------------------
local L = FT.L
local F = {}
FT.Festive = F

function F.Season(t)
    local d = date("*t", t or time())
    return d.month == 12 or (d.month == 1 and d.day <= 6)
end
function F.On(t)
    return FT.S ~= nil and FT.S.festive ~= false and F.Season(t)
end

local RED, WHITE, GREEN = { 0.82, 0.12, 0.14 }, { 0.96, 0.95, 0.92 }, { 0.16, 0.55, 0.27 }
local STRIPE, FLAKES = 9, 12
local deco -- { stripe, segs, snow, flakes }

-- the candy cane: red and white, a green one now and then, along the header's bottom edge
local function Stripe(f)
    local w = f:GetWidth() or 0
    local n = math.ceil(w / STRIPE)
    for i = 1, n do
        local t = deco.segs[i]
        if not t then
            t = f:CreateTexture(nil, "OVERLAY")
            deco.segs[i] = t
        end
        local c = (i % 2 == 1) and RED or ((i % 8 == 0) and GREEN or WHITE)
        t:SetColorTexture(c[1], c[2], c[3], 0.9)
        t:ClearAllPoints()
        t:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * STRIPE, 0)
        t:SetSize(math.min(STRIPE, w - (i - 1) * STRIPE), 2)
        t:Show()
    end
    for i = n + 1, #deco.segs do deco.segs[i]:Hide() end
end

-- a flake starts over: somewhere along the top, its own size, pace and sway
local function Drop(fl, w, top)
    fl.x = math.random() * math.max(1, w)
    fl.y = top and 0 or math.random() * 40
    fl.speed = 5 + math.random() * 7      -- pixels a second: slow
    fl.sway = math.random() * 6.28
    fl.size = 2 + math.random() * 2
    fl.tex:SetSize(fl.size, fl.size)
    fl.tex:SetAlpha(0.35 + math.random() * 0.35)
end

local function Build(header)
    deco = { segs = {}, flakes = {} }
    local stripe = CreateFrame("Frame", nil, header)
    stripe:SetPoint("BOTTOMLEFT", 0, 0)
    stripe:SetPoint("BOTTOMRIGHT", 0, 0)
    stripe:SetHeight(2)
    stripe:SetFrameLevel(header:GetFrameLevel() + 5)
    stripe:SetScript("OnSizeChanged", function(self) Stripe(self) end)
    deco.stripe = stripe
    local snow = CreateFrame("Frame", nil, header)
    snow:SetAllPoints(header)
    snow:SetFrameLevel(header:GetFrameLevel() + 1) -- under the tabs and buttons: never in the way of a click
    snow:EnableMouse(false)
    deco.snow = snow
    for i = 1, FLAKES do
        local tex = snow:CreateTexture(nil, "BACKGROUND", nil, 7)
        tex:SetTexture("Interface\\AddOns\\WolfOfBootyBay\\media\\round.tga")
        tex:SetVertexColor(WHITE[1], WHITE[2], WHITE[3])
        local fl = { tex = tex }
        Drop(fl, header:GetWidth() or 600, false)
        deco.flakes[i] = fl
    end
    local acc = 0
    snow:SetScript("OnUpdate", function(self, el)
        -- (30 a second at most: a little snow costs next to nothing)
        acc = acc + el
        if acc < 0.033 then return end
        local dt = acc
        acc = 0
        local w, h = self:GetWidth() or 0, self:GetHeight() or 44
        for _, fl in ipairs(deco.flakes) do
            fl.y = fl.y + fl.speed * dt
            fl.sway = fl.sway + dt * 0.8
            if fl.y > h then Drop(fl, w, true) end
            fl.tex:ClearAllPoints()
            fl.tex:SetPoint("CENTER", self, "TOPLEFT", fl.x + math.sin(fl.sway) * 4, -fl.y)
        end
    end)
end

-- dressed or not, as the season and the setting say
function F.Apply()
    if not deco then return end
    local on = F.On()
    deco.stripe:SetShown(on)
    deco.snow:SetShown(on)
    if on then Stripe(deco.stripe) end
end

FT.On("FT_HEADER_BUILT", function(header)
    if not header or deco then return end
    Build(header)
    F.Apply()
end)

-- one holiday line a day, at login (chat only)
local LINES = {
    "Happy holidays from Wolf! May your bags be full and your undercuts few.",
    "Wolf wishes you a merry Winter Veil. Greatfather Winter brings gifts; the auction house brings gold.",
    "Happy holidays! A good time to sell what's been sitting in your bank: everyone's shopping.",
    "Season's greetings from Wolf: hot cocoa, cold snow, warm profits.",
}
function F.Line(t)
    t = t or time()
    local day = FT.Day and FT.Day(t) or math.floor(t / 86400)
    local line = L[LINES[(day % #LINES) + 1]]
    -- before the Feast: how long until it opens (Forever's calendar)
    for _, e in ipairs(FT.SRC_EVENTS or {}) do
        if e[3] == "veil" then
            local starts, ends = e[1], e[1] + (e[2] or 0) * 3600
            -- (Wolf Beta has no season book: no shopping list to point to)
            local list = FT.Season and (" " .. L["Its shopping list is on Coming up."]) or ""
            if t < starts and starts - t < 30 * 86400 then
                local days = math.ceil((starts - t) / 86400)
                line = line .. " " .. (days == 1 and L["The Feast of Winter Veil opens tomorrow."]
                    or string.format(L["The Feast of Winter Veil opens in %d days."], days)) .. list
                break
            elseif t >= starts and t < ends then
                line = line .. " " .. L["The Feast of Winter Veil is on."] .. list
                break
            end
        end
    end
    return line
end
FT.On("FT_READY", function()
    if not (F.On() and FT.db) then return end
    local today = FT.Day and FT.Day() or 0
    if FT.db.festiveSaid == today then return end
    FT.db.festiveSaid = today
    C_Timer.After(6, function() FT.Print(F.Line()) end)
end)
