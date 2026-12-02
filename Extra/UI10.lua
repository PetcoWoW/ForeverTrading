-- Wolf: what you paid, typed on an item's page (Update 82.2; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- (Update 82.2, a CurseForge request) What you paid, typed: "1g 20s", "1.5" (gold), "45s", "80c" -> copper (nil: can't read it)
---------------------------------------------------------------------------
function FT.ParseGold(text)
    text = (text or ""):lower():gsub(",", "."):gsub("%s+", " ")
    if text:match("^%s*$") then return nil end
    local total, any = 0, false
    for n, u in text:gmatch("([%d%.]+)%s*([gsc])") do
        local v = tonumber(n)
        if not v then return nil end
        total = total + v * (u == "g" and 10000 or u == "s" and 100 or 1)
        any = true
    end
    if not any then
        local v = tonumber(text:match("^%s*([%d%.]+)%s*$") or "")
        if not v then return nil end
        total = v * 10000
    end
    return total > 0 and math.floor(total + 0.5) or nil
end

-- the item page's "what you paid": type it, or clear it to go back to your buys' average
function FT.EditPaid(id)
    local p = FT.Paid(id)
    local typed = ""
    if p and p.manual then
        local c = math.floor(p.unit)
        local g, sv, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
        typed = ((g > 0 and (g .. "g ") or "") .. ((sv > 0) and (sv .. "s ") or "") .. ((cp > 0) and (cp .. "c") or "")):gsub("%s+$", "")
    end
    FT.UI.Confirm({ title = L["What you paid"], input = typed,
        text = L["Each, like 1g 20s. Leave it empty to use your auction house buys (what you farmed counts as free)."],
        ok = L["Save"], onOK = function(text)
            FT.SetPaid(id, FT.ParseGold(text))
        end })
end

