-- Wolf: one tag filter for every list (Update 82; this file was one of 80.1's spares).
local _, FT = ...
local L = FT.L

---------------------------------------------------------------------------
-- (Update 82, the audit) Each fact has one home; everywhere else it's a tag. The lists (Market, Sells to levelers,
-- Holdings, the auction house tab's Buy list) share one filter with the same tags, so a new kind of reason (Intel's
-- next) adds a tag, not a section.
---------------------------------------------------------------------------
local TG = {}
FT.Tags = TG

-- { key, label, test(id) }, in the dropdown's order
local LIST = {
    { "all", "Every tag" },
    { "yours", "Yours", function(id) return FT.Port and FT.Port.Count(id) > 0 end },
    { "tier", "Raid crafts", function(id)
        local c = FT.Brain and FT.Brain.Call and FT.Brain.Call(id, FT.An.Stats(id))
        local tags = c and c.imp and c.imp.tags
        if not tags then return FT.Futures and FT.Futures.TierUse and FT.Futures.TierUse(id) ~= nil end
        for _, t in ipairs(tags) do if t == "tier" then return true end end
        return false
    end },
    { "raid", "Raid demand", function(id)
        local c = FT.Brain and FT.Brain.Call and FT.Brain.Call(id, FT.An.Stats(id))
        for _, t in ipairs(c and c.imp and c.imp.tags or {}) do if t == "raid" or t == "input" or t == "split" then return true end end
        return false
    end },
    { "recipe", "Waiting on a recipe", function(id)
        local b = FT.Bets and FT.Bets.For(id)
        return b and b.score >= 0.04 or false
    end },
    { "turnin", "Turn-ins and writs", function(id)
        if FT.TURNINS and FT.TURNINS[id] then return true end
        return FT.TurnIns and FT.TurnIns.Writs and FT.TurnIns.Writs(id) ~= nil or false
    end },
    { "up", "Leaning up", function(id)
        local o = FT.Outlook and FT.Outlook.For(id)
        return o and o.lean == "up" or false
    end },
    { "intel", "Intel", function(id) return FT.Intel and #FT.Intel.For(id) > 0 or false end },
}
TG.LIST = LIST
local BY = {}
for _, t in ipairs(LIST) do BY[t[1]] = t end

-- the dropdown's options (Wolf Beta has no brain, Outlook, bets or Intel: not their tags)
local FULL_ONLY = { raid = true, recipe = true, up = true, intel = true }
function TG.Options()
    local out = {}
    for _, t in ipairs(LIST) do
        local ok = not (FT.LITE and FULL_ONLY[t[1]])
        if t[1] == "intel" then ok = ok and FT.Intel and FT.Intel.On("intel") end
        if ok then out[#out + 1] = { t[1], L[t[2]] } end
    end
    return out
end

-- the brain's tags are only on its candidates: a quick no for the rest of a 6,000-item list
local cand, candAt
local BRAIN_TAG = { tier = true, raid = true }
local function Candidate(id)
    if not cand or GetTime() - candAt > 300 then
        cand, candAt = {}, GetTime()
        for _, c in ipairs(FT.Brain and FT.Brain.Candidates and FT.Brain.Candidates() or {}) do cand[c] = true end
    end
    return cand[id]
end

-- does an item carry the tag (nil/"all": every item does)
function TG.Has(id, key)
    if not key or key == "all" then return true end
    local t = BY[key]
    if not (t and t[3] and id) then return true end
    if BRAIN_TAG[key] and not Candidate(id) then return false end
    local ok, v = pcall(t[3], id)
    return ok and v and true or false
end

-- keep the rows of a list whose item carries the tag (rows: { id = ... } or ids)
function TG.Keep(rows, key)
    if not key or key == "all" then return rows end
    local out = {}
    for _, r in ipairs(rows) do
        local id = type(r) == "table" and (r.id or r.itemID) or r
        if TG.Has(id, key) then out[#out + 1] = r end
    end
    return out
end

-- the dropdown, the same everywhere: remembers its pick per list (FT.S.tagPick[name])
function TG.Dropdown(parent, name, onChange, w)
    local UI = FT.UI
    local dd = UI.Dropdown(parent, w or 150, TG.Options(), function(v)
        FT.S.tagPick = FT.S.tagPick or {}
        FT.S.tagPick[name] = v
        if onChange then onChange(v) end
    end)
    local pick = FT.S and FT.S.tagPick and FT.S.tagPick[name]
    dd:SetValue((pick and BY[pick]) and pick or "all")
    if dd.SetTip then dd:SetTip(L["Tags"], L["Show only what carries this tag: the same tags on every list."]) end
    return dd
end

function TG.Pick(name)
    local p = FT.S and FT.S.tagPick and FT.S.tagPick[name]
    return (p and BY[p]) and p or "all"
end
