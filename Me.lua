local _, FT = ...
local L = FT.L

-- Wolf knows you (v0.50): your characters' professions and skill, your level, where you farm - so the calls fit
-- you. A skinning farm for a character with no skinner, a drop from mobs far over your level: not a farm for you.
local M = {}
FT.Me = M

-- your side's characters' professions: { [prof] = best skill }
function M.Profs()
    local out = {}
    for _, c in pairs(FT.db and FT.db.chars or {}) do
        if c.side == FT.sideKey and type(c.profs) == "table" then
            for p, rank in pairs(c.profs) do
                if type(rank) == "number" then out[p] = math.max(out[p] or 0, rank) end
            end
        end
    end
    return out
end

-- this character's professions, else nil (not read yet)
function M.MyProfs()
    local c = FT.charKey and FT.db and FT.db.chars and FT.db.chars[FT.charKey]
    return c and type(c.profs) == "table" and c.profs or nil
end

function M.Has(prof)
    return (M.Profs()[prof] or 0) > 0
end

function M.Level()
    return (UnitLevel and UnitLevel("player")) or 60
end

-- (v0.63) Who the farms are for. All your characters by default (a bank alt at level 1 isn't who farms, and alts
-- farm different spots): every farm shows, with its level. Farm it's "For" can pick one character: then only what
-- that one's level can do. FT.db.farmFor: a character's key, or nil for all.
FT.On("PLAYER_LEVEL_UP", function(lv) local c = FT.db and FT.charKey and FT.db.chars[FT.charKey]; if c then c.level = tonumber(lv) or UnitLevel("player") end end)
function M.Chars()
    local out = {}
    for key, c in pairs(FT.db and FT.db.chars or {}) do
        if c.side == FT.sideKey and c.name and c.level then out[#out + 1] = { key = key, name = c.name, level = c.level, class = c.classFile } end
    end
    table.sort(out, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.name < b.name end)
    return out
end
-- the level farms are filtered by: the picked character's, or nil (all)
function M.FarmLevel()
    local key = FT.db and FT.db.farmFor
    local c = key and FT.db.chars[key]
    if c and c.level then return c.level end
    return nil
end
-- the level farms are measured against (the "best for you" answers): the picked one, else your highest
function M.MainLevel()
    local lv = M.FarmLevel()
    if lv then return lv end
    local best = 0
    for _, c in ipairs(M.Chars()) do best = math.max(best, c.level) end
    return best > 0 and best or M.Level()
end
function M.SetFarmFor(key)
    FT.db.farmFor = key
    FT.Fire("FT_FARM_FOR")
end

-- (Update 70) the professions farms are judged by: the character Farm it's "For" picked (nil: Wolf hasn't read
-- that one's professions yet), else all of yours on this realm - and whether a character is picked
function M.FarmProfs()
    local key = FT.db and FT.db.farmFor
    local c = key and FT.db.chars[key]
    if c then return type(c.profs) == "table" and c.profs or nil, true end
    return M.Profs(), false
end
function M.FarmHas(prof)
    local p = M.FarmProfs()
    return p ~= nil and (p[prof] or 0) > 0
end

-- can you farm it? true, or false and why ("needs Skinning", "level 58 mobs"). Nothing known about you yet: yes.
function M.CanFarm(id)
    if not (id and FT.Where) then return true end
    local need = FT.Where.Needs(id)
    if need and next(M.Profs()) and not M.Has(need) then
        return false, string.format(L["needs %s"], L[need] or need)
    end
    local lv = FT.Where.DropLevel(id)
    local mine = M.FarmLevel()
    if lv and mine and lv > mine + 5 then
        return false, string.format(L["level %d mobs"], lv)
    end
    return true
end

-- a line for the Coming up page: what Wolf knows of you ("Jay 60 · Mining 300, Engineering 285")
function M.Text()
    local p = M.Profs()
    local list = {}
    for k, v in pairs(p) do list[#list + 1] = { k, v } end
    table.sort(list, function(a, b) return a[2] > b[2] end)
    local bits = {}
    for i = 1, math.min(4, #list) do bits[#bits + 1] = (L[list[i][1]] or list[i][1]) .. " " .. list[i][2] end
    if #bits == 0 then return nil end
    return table.concat(bits, ", ")
end
