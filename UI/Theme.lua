-- Wolf: the look and the basic pieces every window uses. Two looks (Settings > General > Look, after a
-- reload): classic (the game's own auction house: its stone-and-gold dialog edges, red buttons, gold labels; the
-- default) and dark (an exchange terminal at night).
local ADDON, FT = ...

local UI = {}
FT.UI = UI

-- the colours of each look; UI.C holds the chosen one (filled in place: everything keeps its reference to it)
UI.LOOKS = {
    dark = {
        bg0 = { 0.043, 0.051, 0.063 },   -- window
        bg1 = { 0.071, 0.082, 0.102 },   -- panels
        bg2 = { 0.098, 0.114, 0.141 },   -- raised: inputs, rows on hover
        bg3 = { 0.137, 0.157, 0.192 },   -- pressed, selected
        line = { 0.157, 0.180, 0.220 },  -- borders and grid
        text = { 0.918, 0.925, 0.937 },
        muted = { 0.600, 0.635, 0.690 },
        dim = { 0.455, 0.490, 0.545 },
        up = { 0.055, 0.796, 0.506 },
        down = { 0.965, 0.275, 0.365 },
        accent = { 0.941, 0.725, 0.043 },
        blue = { 0.231, 0.510, 0.965 },
        purple = { 0.655, 0.545, 0.980 },
        orange = { 1, 0.604, 0.180 },
        teal = { 0.180, 0.780, 0.760 }, -- (85.5) STOCK
        black = { 0, 0, 0 },
        -- a row under the mouse, a chosen row (with its alpha: UI.SEL_A)
        hl = { 0.098, 0.114, 0.141 },
        sel = { 0.941, 0.725, 0.043 },
    },
    -- the game's own: white values, gold labels (GameFontNormal), its green and red, dark leather behind
    classic = {
        bg0 = { 0.055, 0.043, 0.031 },
        bg1 = { 0.078, 0.060, 0.040 },
        bg2 = { 0.130, 0.100, 0.064 },
        bg3 = { 0.215, 0.165, 0.098 },
        line = { 0.470, 0.385, 0.215 },
        text = { 1, 1, 1 },
        muted = { 0.875, 0.745, 0.420 },
        dim = { 0.580, 0.550, 0.500 },
        up = { 0.120, 1, 0.120 },
        down = { 1, 0.240, 0.240 },
        accent = { 1, 0.820, 0 },
        blue = { 0.300, 0.620, 1 },
        purple = { 0.640, 0.210, 0.930 },
        orange = { 1, 0.604, 0.180 },
        teal = { 0.250, 0.850, 0.820 }, -- (85.5) STOCK
        black = { 0, 0, 0 },
        hl = { 0.300, 0.235, 0.110 },
        sel = { 1, 0.820, 0 },
    },
}
UI.C = {}
for k, v in pairs(UI.LOOKS.dark) do UI.C[k] = { v[1], v[2], v[3] } end
local C = UI.C
UI.SEL_A = 0.07

UI.theme = "dark"
UI.INSET = 1 -- how far the window's content keeps from its edge

-- the game's own look (Settings > General > Look)
function UI.Classic()
    return UI.theme == "classic"
end

-- the height of a control when none is given
UI.H, UI.HS = 24, 20
function UI.ControlH(h)
    return h or UI.H
end

-- A faint tint (a chosen row, a badge, a tinted button) shows on a dark background; on white it is gone: the light
-- style makes it stronger
function UI.Alpha(a)
    local faint = UI.theme == "light" and a and a > 0 and a < 0.35
    if faint then return math.min(0.4, a * 2.2) end
    return a
end

-- A colour: a name in UI.C or an {r, g, b} of its own. An unknown name gives the fallback (a name or a colour;
-- "text" when none) - every piece of the look reads its colours through here
function UI.Color(color, fallback)
    if type(color) == "table" then return color end
    local c = color and C[color]
    if c then return c end
    if type(fallback) == "table" then return fallback end
    return C[fallback or "text"]
end

-- a colour's r, g, b and an alpha (1 when none), ready to hand to the game
function UI.RGBA(color, alpha, fallback)
    local c = UI.Color(color, fallback)
    return c[1], c[2], c[3], alpha or 1
end

local function Byte(v) return math.floor(v * 255 + 0.5) end
local function Hex(c) return ("%02x%02x%02x"):format(Byte(c[1]), Byte(c[2]), Byte(c[3])) end
UI.Hex = Hex -- (a colour as text colour codes take it: "|cff" .. hex)

-- once, when the saved settings are known, before any window is built
function UI.ApplyTheme()
    UI.theme = (FT.S and FT.S.look == "dark") and "dark" or "classic"
    local look = UI.LOOKS[UI.theme]
    for k, v in pairs(look) do
        local c = C[k] or {}
        c[1], c[2], c[3] = v[1], v[2], v[3]
        C[k] = c
    end
    local classic = UI.Classic()
    -- the dialog edge is wider than a 1px line; the game's corners are square
    UI.INSET = classic and 8 or 1
    UI.RADIUS = classic and 0 or 3
    UI.SEL_A = classic and 0.14 or 0.07
    -- the colours of coloured text follow
    for k in pairs(FT.HEX) do
        if C[k] then FT.HEX[k] = Hex(C[k]) end
    end
end
FT.On("FT_DB_READY", function() UI.ApplyTheme() end)

function UI.RGB(name)
    local r, g, b = UI.RGBA(name)
    return r, g, b
end

---------------------------------------------------------------------------
-- Font (Settings > General): the game's own Friz Quadrata (the default: wide and easy to read) or Sofia Sans
-- Condensed Medium (media/, SIL Open Font License: SofiaSansCondensed-OFL.txt), narrow - more fits in a row.
-- Should the chosen one not load (new files show only after the game is restarted): the other, then Arial Narrow.
---------------------------------------------------------------------------
local FONTS = {
    game = STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF",
    condensed = "Interface\\AddOns\\" .. ADDON .. "\\media\\SofiaSansCondensed-Medium.ttf",
    narrow = "Fonts\\ARIALN.TTF",
}
UI.FONT = FONTS.game

-- does the game load this font file? (a font string that didn't take its font has none: a new, never-shown one
-- each try)
local function Loads(path)
    local probe = UIParent:CreateFontString()
    local set, took = pcall(probe.SetFont, probe, path, 12, "")
    probe:Hide()
    return set and took ~= false and probe:GetFont() ~= nil
end

function UI.ResolveFont()
    if UI.fontResolved then return end
    UI.fontResolved = true
    local chosen = FT.S and FT.S.font == "condensed" and "condensed" or "game"
    local other = chosen == "game" and "condensed" or "game"
    for _, path in ipairs({ FONTS[chosen], FONTS[other], FONTS.narrow }) do
        if Loads(path) then
            UI.FONT = path
            return
        end
    end
end

---------------------------------------------------------------------------
-- Primitives
---------------------------------------------------------------------------
function UI.Tex(parent, layer, color, alpha, sub)
    local t = parent:CreateTexture(nil, layer or "ARTWORK", nil, sub)
    t:SetColorTexture(UI.RGBA(color or "bg1", UI.Alpha(alpha or 1)))
    return t
end

-- a texture's colour, whatever kind it is: rounded (its pieces), tinted art (a dot) or a plain fill
function UI.SetTexColor(tex, color, alpha)
    if tex.isRound then return tex:SetColor(color, alpha) end
    local paint = tex.tinted and tex.SetVertexColor or tex.SetColorTexture
    paint(tex, UI.RGBA(color, UI.Alpha(alpha or 1)))
end

-- fn whenever the frame changes size (a frame that can't say: never)
local function OnResize(frame, fn)
    if frame and frame.HookScript then frame:HookScript("OnSizeChanged", fn) end
end

-- t over rel (its parent when none), kept in from the edges: left, top, right, bottom (one number: all round)
function UI.Inset(t, rel, left, top, right, bottom)
    top, right, bottom = top or left, right or left, bottom or left
    rel = rel or t:GetParent()
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", rel, "TOPLEFT", left, -top)
    t:SetPoint("BOTTOMRIGHT", rel, "BOTTOMRIGHT", -right, bottom)
end

-- hide every item of a list from the first'th on (the unused tail of a pool, a trail or a row of blocks)
function UI.HideFrom(list, first)
    for i = first, #list do list[i]:Hide() end
end

---------------------------------------------------------------------------
-- Slightly rounded corners (in the classic style too: its windows and panels keep the game's edges, the rounded
-- fill hides under them). A rounded rectangle is its
-- rounded corners - quarters of a disc (media\round.tga) - and up to three bands between them; a rounded border
-- is quarters of a ring (media\ringN.tga: 1 wide at radius N) and four lines. The radius shrinks to fit a small
-- rectangle. corners: "all" (the default), "top", "bottom", "left", "right", "none" (square).
---------------------------------------------------------------------------
UI.RADIUS = 3
local WHITE = "Interface\\Buttons\\WHITE8X8"
local DISC = FT.MEDIA .. "round.tga"
local CORNERS = {}
for _, v in ipairs({ "TOP", "BOTTOM" }) do
    for _, h in ipairs({ "LEFT", "RIGHT" }) do CORNERS[#CORNERS + 1] = v .. h end
end
-- the corners each choice rounds: those with its word in their name ("top": TOPLEFT and TOPRIGHT); "all": every one
local SETS = {}
for _, word in ipairs({ "all", "top", "bottom", "left", "right" }) do
    local set = {}
    for _, key in ipairs(CORNERS) do
        if word == "all" or key:find(word:upper(), 1, true) then set[key] = true end
    end
    SETS[word] = set
end

-- a corner's quarter of the round art (its texture coordinates)
local function Quarter(key)
    local x = key:find("RIGHT", 1, true) and 0.5 or 0
    local y = key:find("BOTTOM", 1, true) and 0.5 or 0
    return x, x + 0.5, y, y + 0.5
end

function UI.Rounded()
    return UI.RADIUS > 0
end

-- the art for a border's corner of radius r: the disc itself at 1, else a 1px ring (drawn up to 6)
local function Ring(r)
    return r <= 1 and DISC or FT.MEDIA .. "ring" .. math.min(r, 6) .. ".tga"
end

-- how many rounded corners share a side's length (1 or 2; 0 when neither end is rounded)
local function Shared(set, a, b) return (set[a] or set[b]) and 1 or 0 end
-- the radius a length leaves each of n corners (no limit when nothing is rounded along it, or it has no size yet)
local function Room(len, n)
    if n == 0 or not len or len <= 0 then return math.huge end
    return math.floor(len / n)
end

-- the radius of a w x h rectangle with these corners rounded: the one wanted, smaller where it would not fit
local function Radius(set, w, h, want)
    local across = Shared(set, "TOPLEFT", "BOTTOMLEFT") + Shared(set, "TOPRIGHT", "BOTTOMRIGHT")
    local down = Shared(set, "TOPLEFT", "TOPRIGHT") + Shared(set, "BOTTOMLEFT", "BOTTOMRIGHT")
    return math.max(0, math.min(want or UI.RADIUS, Room(w, across), Room(h, down)))
end

-- each corner's radius (0: square)
local function Radii(set, r)
    local at = {}
    for _, key in ipairs(CORNERS) do at[key] = set[key] and r or 0 end
    return at
end

-- A strip along one side of rel, `thick` deep, its ends kept in from the corners: `a` at the top or left end,
-- `z` at the other. The rounded fill's bands and every border line are strips.
local ENDS = {
    TOP = { "TOPLEFT", "TOPRIGHT" }, BOTTOM = { "BOTTOMLEFT", "BOTTOMRIGHT" },
    LEFT = { "TOPLEFT", "BOTTOMLEFT" }, RIGHT = { "TOPRIGHT", "BOTTOMRIGHT" },
}
local function Strip(t, rel, side, a, z, thick)
    local p, q = ENDS[side][1], ENDS[side][2]
    t:ClearAllPoints()
    if side == "TOP" or side == "BOTTOM" then
        t:SetPoint(p, rel, p, a, 0)
        t:SetPoint(q, rel, q, -z, 0)
        t:SetHeight(thick)
    else
        t:SetPoint(p, rel, p, 0, -a)
        t:SetPoint(q, rel, q, 0, z)
        t:SetWidth(thick)
    end
end

-- A rounded rectangle, used like a texture (points, shown, colour through UI.SetTexColor): an invisible base
-- that holds its place, the corner quarters, a band along the top and the bottom between them, and the middle
local Round = {}
Round.__index = Round

function Round:Layout()
    local b = self.base
    local r = Radius(self.set, b:GetWidth(), b:GetHeight(), self.want)
    if r == self.r then return end
    self.r = r
    local at = Radii(self.set, r)
    local top = math.max(at.TOPLEFT, at.TOPRIGHT)
    local bottom = math.max(at.BOTTOMLEFT, at.BOTTOMRIGHT)
    for _, t in pairs(self.corners) do
        if r > 0 then t:SetSize(r, r) end
        self.off[t] = r == 0
    end
    Strip(self.top, b, "TOP", at.TOPLEFT, at.TOPRIGHT, top)
    Strip(self.bottom, b, "BOTTOM", at.BOTTOMLEFT, at.BOTTOMRIGHT, bottom)
    self.off[self.top], self.off[self.bottom] = top == 0, bottom == 0
    UI.Inset(self.mid, b, 0, top, 0, bottom)
    self:SetShown(self.shown)
end

-- its place changed: laid out now, and again once the game has placed it
function Round:Relayout()
    self.r = nil
    self:Layout()
    C_Timer.After(0, function()
        self.r = nil
        self:Layout()
    end)
end

-- the same call on every piece
function Round:Each(method, ...)
    for _, t in ipairs(self.parts) do t[method](t, ...) end
end

function Round:SetColor(color, alpha)
    self:Each("SetVertexColor", UI.RGBA(color, UI.Alpha(alpha or 1)))
end
function Round:SetColorTexture(r, g, b, a) self:SetColor({ r, g, b }, a) end
function Round:SetVertexColor(r, g, b, a) self:SetColor({ r, g, b }, a) end

-- its place and size are the base's: a change lays the pieces out again
for _, m in ipairs({ "SetPoint", "SetSize", "SetWidth", "SetHeight" }) do
    Round[m] = function(self, ...)
        self.base[m](self.base, ...)
        self:Relayout()
    end
end
for _, m in ipairs({ "ClearAllPoints", "GetWidth", "GetHeight" }) do
    Round[m] = function(self, ...) return self.base[m](self.base, ...) end
end
-- (over rel, else its parent: never the game's SetAllPoints(nil), which is the whole screen)
function Round:SetAllPoints(rel)
    UI.Inset(self.base, rel, 0)
    self:Relayout()
end

-- shown: each piece, but those the radius left out (a corner at radius 0, a band with no depth)
function Round:SetShown(on)
    self.shown = not not on
    for _, t in ipairs(self.parts) do t:SetShown(self.shown and not self.off[t]) end
end
function Round:Show() self:SetShown(true) end
function Round:Hide() self:SetShown(false) end
function Round:IsShown() return self.shown end
function Round:IsVisible() return self.shown and self.base:IsVisible() end
function Round:SetAlpha(a) self:Each("SetAlpha", a) end
function Round:SetDrawLayer(layer, sub)
    self.base:SetDrawLayer(layer, sub)
    self:Each("SetDrawLayer", layer, sub)
end

-- like UI.Tex, slightly rounded (radius: `radius`, else UI.RADIUS); square in the classic style or with "none"
function UI.RoundTex(parent, layer, color, alpha, sub, corners, radius)
    local set = UI.Rounded() and SETS[corners or "all"]
    if not set then return UI.Tex(parent, layer, color, alpha, sub) end
    layer = layer or "ARTWORK"
    local o = setmetatable({ isRound = true, parent = parent, set = set, want = radius, shown = true,
        parts = {}, corners = {}, off = {} }, Round)
    local function New() return parent:CreateTexture(nil, layer, nil, sub) end
    local function Piece(file)
        local t = New()
        t:SetTexture(file)
        o.parts[#o.parts + 1] = t
        return t
    end
    o.base = New()
    o.base:SetColorTexture(0, 0, 0, 0)
    for _, key in ipairs(CORNERS) do
        if set[key] then
            local t = Piece(DISC)
            t:SetTexCoord(Quarter(key))
            t:SetPoint(key, o.base, key)
            o.corners[key] = t
        end
    end
    for _, band in ipairs({ "top", "bottom", "mid" }) do o[band] = Piece(WHITE) end
    o:SetColor(color or "bg1", alpha)
    -- the frame it fills changes size: the radius follows
    OnResize(parent, function() o:Layout() end)
    return o
end

-- a small round dot (a status light)
function UI.Dot(parent, size, color, alpha, layer)
    local d = size or 7
    local t = parent:CreateTexture(nil, layer or "ARTWORK")
    t:SetTexture(DISC)
    t:SetSize(d, d)
    t.tinted = true
    t:SetVertexColor(UI.RGBA(color or "dim", UI.Alpha(alpha or 1)))
    return t
end

-- a fade from (color, a1) to (color2 or color, a2), vertical or horizontal. Newer clients take two colours, older
-- ones eight numbers; a client with neither gets the colour at half strength
function UI.Gradient(tex, orientation, color, a1, a2, color2)
    local r1, g1, b1 = UI.RGBA(color)
    local r2, g2, b2 = UI.RGBA(color2 or color)
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor and tex.SetGradient
        and pcall(tex.SetGradient, tex, orientation, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2)) then
        return
    end
    if tex.SetGradientAlpha and pcall(tex.SetGradientAlpha, tex, orientation, r1, g1, b1, a1, r2, g2, b2, a2) then
        return
    end
    tex:SetColorTexture(r1, g1, b1, (a1 + a2) / 2)
end

-- the classic look: the window's stone shows through the page (bg0) and, darkened, through its panels (bg1)
local CLASSIC_FILL = { bg0 = 0.2, bg1 = 0.6 }

function UI.Fill(frame, color, alpha, corners, radius)
    color = color or "bg1"
    local stone = UI.Classic() and CLASSIC_FILL[color] or 1
    local t = UI.RoundTex(frame, "BACKGROUND", color, (alpha or 1) * stone, -8, corners, radius)
    t:SetAllPoints()
    frame.bg = t
    return t
end

-- A 1px border, slightly rounded (see UI.RoundTex; "none" or the classic style: square): a strip along each side
-- and a ring quarter at each rounded corner. One build for both - a square border is a rounded one with no corners.
function UI.Border(frame, color, alpha, corners, radius)
    local set = UI.Rounded() and SETS[corners or "all"] or {}
    local all, sides, rings = {}, {}, {}
    local function Piece()
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetTexture(WHITE)
        all[#all + 1] = t
        return t
    end
    for side in pairs(ENDS) do sides[side] = Piece() end
    for _, key in ipairs(CORNERS) do
        if set[key] then rings[key] = Piece() end
    end
    local lastR
    local function Layout()
        local r = Radius(set, frame:GetWidth(), frame:GetHeight(), radius)
        if r == lastR then return end
        lastR = r
        local at = Radii(set, r)
        Strip(sides.TOP, frame, "TOP", at.TOPLEFT, at.TOPRIGHT, 1)
        Strip(sides.BOTTOM, frame, "BOTTOM", at.BOTTOMLEFT, at.BOTTOMRIGHT, 1)
        Strip(sides.LEFT, frame, "LEFT", at.TOPLEFT, at.BOTTOMLEFT, 1)
        Strip(sides.RIGHT, frame, "RIGHT", at.TOPRIGHT, at.BOTTOMRIGHT, 1)
        for key, t in pairs(rings) do
            t:SetTexture(Ring(r))
            t:SetTexCoord(Quarter(key))
            t:ClearAllPoints()
            t:SetPoint(key)
            if r > 0 then t:SetSize(r, r) end
            t:SetShown(r > 0)
        end
    end
    frame.border = all
    function frame:SetBorderColor(c, a)
        local r, g, b, shown = UI.RGBA(c, UI.Alpha(a or 1), "line")
        for _, t in ipairs(all) do t:SetVertexColor(r, g, b, shown) end
    end
    frame:SetBorderColor(color or "line", alpha)
    Layout()
    OnResize(frame, Layout)
    C_Timer.After(0, function()
        lastR = nil
        Layout()
    end)
    return all
end

---------------------------------------------------------------------------
-- The classic look's edges: the game's own dialog (stone and gold) and tooltip edges, drawn with a backdrop
---------------------------------------------------------------------------
local TIP_EDGE = "Interface\\Tooltips\\UI-Tooltip-Border"
local CLASSIC_EDGE = { edgeFile = TIP_EDGE, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } }
local DIALOG = { bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 } }
local POPUP = { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = TIP_EDGE,
    tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } }
-- the edges' tint: the dialog's own colours; the tooltip edge goes gold, like the auction house's inner frames
local EDGE_GOLD = { 0.85, 0.70, 0.40 }
UI.EDGE_GOLD = EDGE_GOLD

-- a backdrop on any frame (newer clients: through BackdropTemplateMixin); false when the client can't
local function Backdrop(f, def)
    if not f.SetBackdrop then
        if not (BackdropTemplateMixin and Mixin) then return false end
        Mixin(f, BackdropTemplateMixin)
        if f.OnBackdropSizeChanged and f.HookScript then f:HookScript("OnSizeChanged", f.OnBackdropSizeChanged) end
    end
    return (pcall(f.SetBackdrop, f, def))
end
UI.Backdrop = Backdrop

-- a backdrop edge's colour: gold for the plain line (the game's own edge), else the colour asked for
local function GoldEdge(f)
    function f:SetBorderColor(col, a)
        self:SetBackdropBorderColor(UI.RGBA(col == "line" and EDGE_GOLD or col, a, EDGE_GOLD))
    end
end

-- frame with the classic look's thin gold edge; false when the look or the client doesn't do it
function UI.ClassicEdge(f, color, edge)
    if not UI.Classic() then return false end
    if not Backdrop(f, edge or CLASSIC_EDGE) then return false end
    GoldEdge(f)
    f:SetBorderColor(color or "line", 1)
    return true
end

-- a template that can carry the classic look's edge
function UI.EdgeTemplate()
    return (UI.Classic() and BackdropTemplateMixin) and "BackdropTemplate" or nil
end

-- The outside of a frame of its own (not inside another window). kind: "window" (the game's dialog: stone inside,
-- the stone-and-gold edge) or "popup" (a menu, a toast, a small panel: the tooltip's dark inside and edge).
-- The dark look: a fill (color, alpha) and a 1px border (border). Returns the inset of its content.
function UI.Skin(f, kind, color, alpha, border)
    if UI.Classic() then
        local def = kind == "window" and DIALOG or POPUP
        if Backdrop(f, def) then
            GoldEdge(f)
            if kind == "window" then
                -- warm, like the auction house's leather; the gold edge as the game draws it
                f:SetBackdropColor(0.92, 0.82, 0.68, 1)
                f:SetBackdropBorderColor(1, 1, 1, 1)
                function f:SetBorderColor() end
            else
                f:SetBackdropColor(0.045, 0.035, 0.025, math.max(0.9, alpha or 1))
                f:SetBorderColor("line", 1)
            end
            -- the fill some code repaints: under the edge, nearly clear
            local inset = def.insets.left
            f.bg = UI.Tex(f, "BACKGROUND", "bg0", kind == "window" and 0.15 or 0, -8)
            UI.Inset(f.bg, f, inset)
            f.skinned = kind
            return inset
        end
    end
    UI.Fill(f, color or "bg1", alpha)
    if border ~= false then UI.Border(f, border or "line") end
    return 1
end

-- the classic look: the game's dialog title banner over the top edge, with a gold title; nil in the dark look
local HEADER = "Interface\\DialogFrame\\UI-DialogBox-Header"
function UI.TitleBanner(f, text, size)
    if not UI.Classic() then return nil end
    local b = CreateFrame("Frame", nil, f)
    b:SetFrameLevel((f:GetFrameLevel() or 1) + 20)
    b.text = UI.Text(b, size or 13, "accent", "CENTER")
    b.text:SetPoint("CENTER", 0, -1)
    local left = b:CreateTexture(nil, "ARTWORK")
    left:SetTexture(HEADER)
    left:SetTexCoord(0.2265625, 0.31640625, 0, 0.640625)
    left:SetSize(23, 41)
    local right = b:CreateTexture(nil, "ARTWORK")
    right:SetTexture(HEADER)
    right:SetTexCoord(0.68359375, 0.7734375, 0, 0.640625)
    right:SetSize(23, 41)
    local mid = b:CreateTexture(nil, "ARTWORK")
    mid:SetTexture(HEADER)
    mid:SetTexCoord(0.31640625, 0.68359375, 0, 0.640625)
    mid:SetHeight(41)
    mid:SetPoint("TOPLEFT", left, "TOPRIGHT")
    mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
    left:SetPoint("TOPLEFT")
    right:SetPoint("TOPRIGHT")
    function b:SetTitle(t)
        self.text:SetText(t or "")
        self:SetSize(math.max(120, math.ceil(self.text:GetStringWidth()) + 70), 41)
    end
    b:SetPoint("BOTTOM", f, "TOP", 0, -16)
    b:SetTitle(text)
    return b
end

-- the classic look: the game's input box edge (InputBoxTemplate's three pieces) on an edit box; false otherwise
local INPUT = "Interface\\Common\\Common-Input-Border"
function UI.InputEdge(e)
    if not UI.Classic() then return false end
    local l = e:CreateTexture(nil, "BACKGROUND")
    local r = e:CreateTexture(nil, "BACKGROUND")
    local m = e:CreateTexture(nil, "BACKGROUND")
    for _, t in ipairs({ l, r, m }) do t:SetTexture(INPUT) end
    l:SetTexCoord(0, 0.0625, 0, 0.625)
    r:SetTexCoord(0.9375, 1, 0, 0.625)
    m:SetTexCoord(0.0625, 0.9375, 0, 0.625)
    l:SetPoint("TOPLEFT"); l:SetPoint("BOTTOMLEFT"); l:SetWidth(8)
    r:SetPoint("TOPRIGHT"); r:SetPoint("BOTTOMRIGHT"); r:SetWidth(8)
    m:SetPoint("TOPLEFT", l, "TOPRIGHT"); m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    -- a dark inside under the edge: the text reads on any page
    e.bg = UI.Tex(e, "BACKGROUND", "black", 0.55, -8)
    UI.Inset(e.bg, e, 3)
    local parts = { l, r, m }
    function e:SetBorderColor(col)
        local lit = col == "accent"
        for _, t in ipairs(parts) do
            if lit then t:SetVertexColor(1, 0.9, 0.6, 1) else t:SetVertexColor(1, 1, 1, 1) end
        end
    end
    return true
end

-- the classic look: the game's check box (its box and gold tick); false otherwise
function UI.CheckArt(box)
    if not UI.Classic() then return false end
    local t = box:CreateTexture(nil, "ARTWORK")
    t:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    t:SetSize(24, 24)
    t:SetPoint("CENTER")
    local tick = box:CreateTexture(nil, "OVERLAY")
    tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    tick:SetSize(24, 24)
    tick:SetPoint("CENTER")
    local lit = box:CreateTexture(nil, "OVERLAY")
    lit:SetTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
    lit:SetBlendMode("ADD")
    lit:SetSize(24, 24)
    lit:SetPoint("CENTER")
    box.art, box.tick, box.lit = t, tick, lit
    function box:SetBorderColor(col)
        if col == "muted" then self.lit:Show() else self.lit:Hide() end
    end
    lit:Hide()
    return true
end

-- construction tape: gold and black blocks across its width (redrawn when it changes size)
function UI.HazardTape(parent, h)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(h or 8)
    f.blocks = {}
    local function Draw(self)
        local w = math.max(0, self:GetWidth() or 0)
        local bw, n = 14, 0
        local x = 0
        while x < w do
            n = n + 1
            local t = self.blocks[n]
            if not t then
                t = self:CreateTexture(nil, "ARTWORK")
                self.blocks[n] = t
            end
            t:ClearAllPoints()
            t:SetPoint("TOPLEFT", x, 0)
            t:SetPoint("BOTTOMLEFT", x, 0)
            t:SetWidth(math.min(bw, w - x))
            if n % 2 == 1 then t:SetColorTexture(1, 0.78, 0.05, 1) else t:SetColorTexture(0.06, 0.05, 0.04, 1) end
            t:Show()
            x = x + bw
        end
        UI.HideFrom(self.blocks, n + 1)
    end
    f:SetScript("OnSizeChanged", Draw)
    f:SetScript("OnShow", Draw)
    return f
end

-- an icon's item: its art, or the question mark while the game doesn't have it (asked for, drawn again when it
-- comes: UI.WaitIcon)
local UNKNOWN = 134400
local function ShowItem(icon, itemID)
    local _, _, art = FT.Item(itemID)
    icon.tex:SetTexture(art or UNKNOWN)
    icon.itemID = itemID
    if itemID and not art then UI.WaitIcon(icon) end
end

-- a round portrait (the game's portrait mask) with the gold ring the minimap buttons have
function UI.Portrait(parent, size, icon)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetAllPoints()
    f.tex:SetTexture(icon)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    if f.CreateMaskTexture then
        local mask = f:CreateMaskTexture()
        mask:SetTexture("Interface\\CHARACTERFRAME\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(f.tex)
        if f.tex.AddMaskTexture then f.tex:AddMaskTexture(mask) end
    end
    local ring = f:CreateTexture(nil, "OVERLAY")
    ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    -- as on a minimap button: a 20px icon in a 31px button, the ring 53px from the button's top left
    ring:SetSize(size * 2.65, size * 2.65)
    ring:SetPoint("TOPLEFT", -size * 0.275, size * 0.275)
    function f:SetIcon(i) self.tex:SetTexture(i) end
    f.SetItem = ShowItem
    return f
end

-- (Update 84) icons waiting for their item: each drawn again when the game has it (the question mark only while
-- it loads)
local waiting = setmetatable({}, { __mode = "k" })
function UI.WaitIcon(icon)
    if icon.itemID then
        waiting[icon] = icon.itemID
        FT.RequestItem(icon.itemID)
    end
end
FT.On("FT_ITEMS_LOADED", function()
    for icon, id in pairs(waiting) do
        if icon.itemID ~= id then
            waiting[icon] = nil
        else
            local _, _, ic = FT.Item(id)
            if ic then waiting[icon] = nil; icon:SetItem(id) end
        end
    end
end)

-- a filled frame with a border (border false: none), slightly rounded
-- (both edges default to the plain line colour)
function UI.Panel(parent, color, border)
    local edged = border ~= false
    local f = CreateFrame("Frame", nil, parent, edged and UI.EdgeTemplate() or nil)
    UI.Fill(f, color or "bg1")
    if not edged then return f end
    -- the classic edge: the fill sits inside it
    if UI.ClassicEdge(f, border) then UI.Inset(f.bg, f, 3) else UI.Border(f, border) end
    return f
end

-- a 1px rule: across (its height set) or down (its width)
local function Rule(parent, color, alpha, thin)
    local t = UI.Tex(parent, "BORDER", color or "line", alpha)
    t[thin](t, 1)
    return t
end
function UI.HLine(parent, color, alpha) return Rule(parent, color, alpha, "SetHeight") end
function UI.VLine(parent, color, alpha) return Rule(parent, color, alpha, "SetWidth") end

-- a text's size with the Text size setting added (Settings > General)
function UI.Size(size)
    local bump = FT.S and tonumber(FT.S.textSize) or 0
    return (size or 12) + bump
end

-- A line of "a · b · c" (or "a || b") that keeps only the parts that fit whole, instead of cutting the last one with "...";
-- again when its frame changes size
-- (Update 74, the UI study) a row's line is at most three short bits; the rest is in its hover (a line that must
-- say more - a page's strip - sets fs.allBits)
UI.MAX_BITS = 3
local function Whole(fs)
    local text = fs.fitText or ""
    if not fs.allBits and UI.MAX_BITS then
        local n, from = 0, 1
        while true do
            local a = text:find("·", from, true)
            if not a then break end
            n = n + 1
            if n >= UI.MAX_BITS then
                text = text:sub(1, a - 1):gsub("|c%x%x%x%x%x%x%x%x%s*$", ""):gsub("%s+$", "")
                break
            end
            from = a + 2
        end
    end
    fs:SetText(text)
    local w = fs:GetWidth()
    if not w or w <= 0 or (fs:GetStringWidth() or 0) <= w + 0.5 then return end
    -- the places it can end: before each " · " or " || " (from the last one back)
    local cuts = {}
    for _, sep in ipairs({ "·", "||" }) do
        local from = 1
        while true do
            local a = text:find(sep, from, true)
            if not a then break end
            cuts[#cuts + 1] = a
            from = a + #sep
        end
    end
    table.sort(cuts)
    for k = #cuts, 1, -1 do
        local part = text:sub(1, cuts[k] - 1):gsub("|c%x%x%x%x%x%x%x%x%s*$", ""):gsub("%s+$", "")
        fs:SetText(part)
        if (fs:GetStringWidth() or 0) <= w + 0.5 then return end
    end
end

-- Two lines from one too long for fs at its size (v0.51: a source line wraps rather than ending in "..."): split
-- at the last space that fits; the colour that was on carries over. Returns the text whole when it fits.
function UI.SplitLine(fs, text)
    local w = fs:GetWidth()
    fs:SetText(text)
    if not w or w <= 0 or (fs:GetStringWidth() or 0) <= w + 0.5 then return text end
    local cut
    local from = 1
    while true do
        local a = text:find(" ", from, true)
        if not a then break end
        fs:SetText(text:sub(1, a - 1))
        if (fs:GetStringWidth() or 0) > w + 0.5 then break end
        cut, from = a, a + 1
    end
    if not cut then return text end
    local first, rest = text:sub(1, cut - 1), text:sub(cut + 1):gsub("^[%s·]+", "")
    -- the colour on at the cut
    local colour
    for c, close in first:gmatch("(|c%x%x%x%x%x%x%x%x)()") do colour = c end
    local lastClose = 0
    for p in first:gmatch("()|r") do lastClose = p end
    local lastOpen = 0
    for p in first:gmatch("()|c%x%x%x%x%x%x%x%x") do lastOpen = p end
    if colour and lastOpen > lastClose then rest = colour .. rest end
    return first, rest
end

-- a text kept to one line and fitted by `how`, now and whenever its frame changes size (`hooked`: the key that
-- says it is already watching)
local function Refit(fs, text, how, hooked)
    fs.fitText = text or ""
    UI.WordWrap(fs, false)
    if not fs[hooked] then
        fs[hooked] = true
        OnResize(fs:GetParent(), function() if fs.fitText then how(fs) end end)
    end
    how(fs)
end

function UI.FitBits(fs, text) Refit(fs, text, Whole, "fitHooked") end

-- (Update 89) FitBits, and when even its first bit is too long, whole words off the end and "..." (a sentence in a
-- narrow row: the hover has all of it)
local function Clip(fs)
    Whole(fs)
    local w = fs:GetWidth()
    local text = fs:GetText() or ""
    if not w or w <= 0 or (fs:GetStringWidth() or 0) <= w + 0.5 then return end
    local words = {}
    for word in text:gmatch("%S+") do words[#words + 1] = word end
    for n = #words - 1, 1, -1 do
        fs:SetText(table.concat(words, " ", 1, n):gsub("[,;:%.%s]+$", "") .. "...")
        if (fs:GetStringWidth() or 0) <= w + 0.5 then return end
    end
end
function UI.FitClip(fs, text) Refit(fs, text, Clip, "clipHooked") end

-- A text that shrinks (up to `less` points, 2 by default) before it would be cut short: a name in a narrow column
function UI.FitSize(fs, text, size, less)
    local full = UI.Size(size or 12)
    fs:SetFont(UI.FONT, full, "")
    fs:SetText(text or "")
    local w = fs:GetWidth()
    if not w or w <= 0 then return end
    for s = full - 1, full - (less or 2), -1 do
        if (fs:GetStringWidth() or 0) <= w + 0.5 then return end
        fs:SetFont(UI.FONT, s, "")
    end
end

-- (v0.63) an item's name in a list: always the list's size, a long one ends in "..." (the game cuts a one-line text
-- at its width) - no shrinking, so names line up
function UI.Ellipsis(fs, text, size)
    -- (the font set once: a list's rows are filled again on every scroll)
    local px = UI.Size(size or 12)
    if fs.ellipsis ~= px then
        fs:SetFont(UI.FONT, px, "")
        fs.ellipsis = px
    end
    fs:SetText(text or "")
end

-- a two-line row's height: a little more with the larger text sizes
function UI.RowH(base)
    return base + 3 * (FT.S and tonumber(FT.S.textSize) or 0)
end

-- a text that wraps onto more lines (on) or keeps to one; the game wraps a text that has a width unless told not to
function UI.WordWrap(fs, on)
    if fs.SetWordWrap then fs:SetWordWrap(on and true or false) end
    return fs
end

function UI.Text(parent, size, color, justify, layer)
    local fs = UI.WordWrap(parent:CreateFontString(nil, layer or "OVERLAY"), false)
    fs:SetFont(UI.FONT, UI.Size(size), "")
    fs:SetTextColor(UI.RGBA(color or "text"))
    fs:SetJustifyH(justify or "LEFT")
    fs:SetJustifyV("MIDDLE")
    -- a shadow: full in the classic look, softer in the dark one; none on a light page (it reads as a smudge there)
    fs:SetShadowColor(0, 0, 0, UI.Classic() and 1 or 0.6)
    local drop = UI.theme == "light" and 0 or 1
    fs:SetShadowOffset(drop, -drop)
    return fs
end

function UI.SetTextColor(fs, color)
    fs:SetTextColor(UI.RGBA(color))
end

-- an item icon's edge: its quality's colour from green up (greens green, blues blue...), else a dark frame
local PLAIN_EDGE = { 0, 0, 0, 0.6 }
local function QualityEdge(itemID)
    local q = itemID and FT.GetItemInfo and select(3, FT.GetItemInfo(itemID))
    local qc = q and q >= 2 and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if not qc then return unpack(PLAIN_EDGE) end
    return qc.r, qc.g, qc.b, 0.9
end

-- item icon in its edge, showing the inner 84% of the art (the game's icons have a border baked in)
function UI.Icon(parent, size)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f.edge = f:CreateTexture(nil, "BACKGROUND")
    f.edge:SetAllPoints()
    f.edge:SetColorTexture(unpack(PLAIN_EDGE))
    f.tex = f:CreateTexture(nil, "ARTWORK")
    UI.Inset(f.tex, f, 1)
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    function f:SetItem(itemID)
        ShowItem(self, itemID)
        self.edge:SetColorTexture(QualityEdge(itemID))
    end
    function f:SetIcon(icon)
        self.tex:SetTexture(icon or UNKNOWN)
    end
    return f
end

---------------------------------------------------------------------------
-- Lines between two points of a frame. Where the client has them, the game's own lines; where it doesn't, a
-- trail of small squares. Both answer the same two calls - line:Place(x1, y1, x2, y2, thickness, color, alpha) and
-- line:Hide() - so nothing that draws them has to ask which kind it holds.
---------------------------------------------------------------------------
-- every point is measured from the frame's bottom left (both kinds agree on it)
local ORIGIN = "BOTTOMLEFT"

local function Stroke(l, x1, y1, x2, y2, thickness, color, alpha)
    l:SetStartPoint(ORIGIN, l.owner, x1, y1)
    l:SetEndPoint(ORIGIN, l.owner, x2, y2)
    l:SetThickness(thickness or 1)
    l:SetColorTexture(UI.RGBA(color, alpha))
    l:Show()
end

local Trail = { isLine = false }
Trail.__index = Trail

-- a square every 2px along the way
function Trail:Place(x1, y1, x2, y2, thickness, color, alpha)
    local dx, dy = x2 - x1, y2 - y1
    local steps = math.max(1, math.floor(math.sqrt(dx * dx + dy * dy) / 2))
    local size, r, g, b, a = thickness or 1, UI.RGBA(color, alpha)
    for i = 1, steps do
        local d = self.dots[i] or self.parent:CreateTexture(nil, self.layer)
        self.dots[i] = d
        d:SetColorTexture(r, g, b, a)
        d:SetSize(size, size)
        d:ClearAllPoints()
        d:SetPoint("CENTER", self.parent, ORIGIN, x1 + dx * i / steps, y1 + dy * i / steps)
        d:Show()
    end
    UI.HideFrom(self.dots, steps + 1)
end

function Trail:Hide()
    UI.HideFrom(self.dots, 1)
end

function UI.NewLine(parent, layer)
    layer = layer or "ARTWORK"
    if not parent.CreateLine then
        return setmetatable({ parent = parent, layer = layer, dots = {} }, Trail)
    end
    local l = parent:CreateLine(nil, layer)
    l.isLine, l.owner, l.Place = true, parent, Stroke
    return l
end

function UI.PlaceLine(l, ...) l:Place(...) end
function UI.HideLine(l) l:Hide() end

-- a small chevron of two lines: its three points (x, y in halves of its size) for each way it points
local CHEVRON = {
    down = { 0, 1.5, 1, 0.5, 2, 1.5 },
    up = { 0, 0.5, 1, 1.5, 2, 0.5 },
    right = { 0.5, 2, 1.5, 1, 0.5, 0 },
    left = { 1.5, 2, 0.5, 1, 1.5, 0 },
}
function UI.Chevron(parent, size, color)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size or 8, size or 8)
    f.arms = { UI.NewLine(f, "OVERLAY"), UI.NewLine(f, "OVERLAY") }
    function f:SetDir(dir, c)
        local p, half = CHEVRON[dir] or CHEVRON.down, self:GetWidth() / 2
        for i, arm in ipairs(self.arms) do
            local k = 2 * i - 1 -- arm i: from point i to point i + 1
            arm:Place(p[k] * half, p[k + 1] * half, p[k + 2] * half, p[k + 3] * half, 1.5, c or color or "muted")
        end
    end
    f:SetDir("down")
    return f
end

-- a gear drawn with lines (Settings), in the style's colours: a ring of short segments and teeth out from it
local GEAR_SEGMENTS, GEAR_TEETH = 18, 8
function UI.Gear(parent, size, color)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(size, size)
    f.lines = {}
    function f:SetColor(c, alpha)
        local s = self:GetWidth()
        local mid, ring, tip = s / 2, s * 0.27, s * 0.47
        -- the point `r` out from the middle, `turn` of the way round
        local function At(r, turn)
            local angle = turn * 2 * math.pi
            return mid + r * math.cos(angle), mid + r * math.sin(angle)
        end
        local used = 0
        local function Segment(r1, turn1, r2, turn2, width)
            used = used + 1
            local l = self.lines[used] or UI.NewLine(self, "OVERLAY")
            self.lines[used] = l
            local x1, y1 = At(r1, turn1)
            local x2, y2 = At(r2, turn2)
            l:Place(x1, y1, x2, y2, width, c, alpha)
        end
        for k = 0, GEAR_SEGMENTS - 1 do
            Segment(ring, k / GEAR_SEGMENTS, ring, (k + 1) / GEAR_SEGMENTS, s * 0.13)
        end
        for k = 0, GEAR_TEETH - 1 do
            local turn = (k + 0.5) / GEAR_TEETH
            Segment(ring, turn, tip, turn, s * 0.17)
        end
    end
    f:SetColor(color or "muted")
    return f
end

-- pool of textures / font strings / lines that a widget redraws often
function UI.Pool(owner, make)
    local pool = { items = {}, used = 0 }
    function pool:Get()
        self.used = self.used + 1
        local it = self.items[self.used]
        if not it then
            it = make(owner)
            self.items[self.used] = it
        end
        return it
    end
    function pool:Reset()
        self.used = 0
    end
    -- (every kind it holds can Hide: lines too)
    function pool:HideRest()
        UI.HideFrom(self.items, self.used + 1)
    end
    return pool
end
