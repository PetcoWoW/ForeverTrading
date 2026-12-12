-- Wolf: what a recipe's materials cost, in the profession window (Update 131; this file was a spare). A player's
-- feedback: "Auctionator was showing me how much an enchantment would cost in materials, and a little search button
-- when you view it with the auction house open - it made finding enchantment mats really easy."
--   * the Enchanting window (and every other profession's): under the recipe you picked, what its materials cost now
--     (Wolf's prices; a vendor's goods at the vendor's price), and "Search mats" while the auction house is open -
--     it searches them (Auctionator's Shopping tab when it's there, else Wolf's own search: FT.SearchItems)
--   * an enchant's tooltip anywhere (the spell, a chat link): the same cost, one line
-- Nothing pops up and nothing searches on its own: the button is the player's press.
local _, FT = ...
local L = FT.L

local EM = {}
FT.EnchantMats = EM

-- a recipe's materials { { id, n }, ... } from the open window's own API ("craft": Enchanting's window, "trade": the
-- others'); nil when nothing is picked
local API = {
    craft = { sel = "GetCraftSelectionIndex", num = "GetCraftNumReagents", info = "GetCraftReagentInfo", link = "GetCraftReagentItemLink" },
    trade = { sel = "GetTradeSkillSelectionIndex", num = "GetTradeSkillNumReagents", info = "GetTradeSkillReagentInfo", link = "GetTradeSkillReagentItemLink" },
}
function EM.Selected(kind)
    local a = API[kind]
    local sel, num, info, link = a and _G[a.sel], a and _G[a.num], a and _G[a.info], a and _G[a.link]
    if not (sel and num and info and link) then return nil end
    local i = sel()
    if not i or i <= 0 then return nil end
    local out = {}
    for r = 1, num(i) or 0 do
        local _, _, count = info(i, r)
        local id = FT.ItemIDFromLink(link(i, r))
        if id and count then out[#out + 1] = { id, count } end
    end
    return #out > 0 and out or nil
end

-- what a list of materials costs now: total (copper), complete (every one priced), the ones to search (not a vendor's)
function EM.Cost(mats)
    local total, complete, search = 0, true, {}
    for _, m in ipairs(mats or {}) do
        local id, n = m[1], m[2]
        local each = FT.VendorOnly and FT.VendorOnly(id) and FT.VendorBuy and FT.VendorBuy(id) or nil
        if not each then
            each = FT.Price(id)
            search[#search + 1] = id
        end
        if each then total = total + each * n else complete = false end
    end
    return total, complete, search
end

-- an enchant by its spell (FT.ENCHANT_DB: [spell] = { name, material, count, ... }): its materials
function EM.OfSpell(spellID)
    local d = spellID and FT.ENCHANT_DB and FT.ENCHANT_DB[spellID]
    if not d then return nil end
    local out = {}
    for k = 2, #d - 1, 2 do if d[k] and d[k + 1] then out[#out + 1] = { d[k], d[k + 1] } end end
    return #out > 0 and out or nil
end

local function CostText(total, complete)
    return FT.Money(math.floor(total), "short") .. (complete and "" or (" " .. L["(some not priced yet)"]))
end

---------------------------------------------------------------------------
-- The window: one line by the Create button, and the button
---------------------------------------------------------------------------
local strips = {}
local function AtTheHouse()
    return FT.ahOpen or (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or false
end

local function Refresh(kind)
    local s = strips[kind]
    if not (s and s.parent:IsShown()) then return end
    local mats = EM.Selected(kind)
    if not mats then s.text:SetText(""); s.go:Hide(); s.mats = nil return end
    local total, complete, search = EM.Cost(mats)
    s.mats = search
    s.text:SetText(FT.C("dim", L["Materials"] .. ": ") .. CostText(total, complete))
    s.go:SetShown(AtTheHouse() and #search > 0)
end
EM.Refresh = Refresh

function EM.Attach(kind)
    local parent = kind == "craft" and CraftFrame or TradeSkillFrame
    local create = kind == "craft" and CraftCreateButton or TradeSkillCreateButton
    if not (parent and create) then return nil end
    if strips[kind] and strips[kind].parent == parent then return strips[kind] end
    local s = { parent = parent }
    s.go = FT.UI.Button(parent, L["Search mats"], 10, 22, "default", function()
        if s.mats and #s.mats > 0 then FT.SearchItems(s.mats) end
    end)
    if s.go.FitText then s.go:FitText(12) end
    s.go:SetPoint("RIGHT", create, "LEFT", -6, 0)
    if s.go.SetTip then s.go:SetTip(L["Search mats"], L["Searches this recipe's materials at the auction house (Auctionator's Shopping tab when it's installed)."]) end
    s.go:Hide()
    s.text = FT.UI.Text(parent, 11, "text", "RIGHT")
    s.text:SetPoint("BOTTOMRIGHT", s.go, "TOPRIGHT", 0, 4)
    strips[kind] = s
    local setSel = kind == "craft" and "CraftFrame_SetSelection" or "TradeSkillFrame_SetSelection"
    if _G[setSel] then hooksecurefunc(setSel, function() Refresh(kind) end) end
    parent:HookScript("OnShow", function() Refresh(kind) end)
    Refresh(kind)
    return s
end

local function TryAttach()
    if CraftFrame then EM.Attach("craft") end
    if TradeSkillFrame then EM.Attach("trade") end
end
FT.On("ADDON_LOADED", function(name) if name == "Blizzard_CraftUI" or name == "Blizzard_TradeSkillUI" then TryAttach() end end)
FT.On("FT_READY", TryAttach)
FT.On("FT_AH_CHANGED", function() Refresh("craft"); Refresh("trade") end)
FT.On("FT_PRICES_CHANGED", function() Refresh("craft"); Refresh("trade") end)

---------------------------------------------------------------------------
-- An enchant's tooltip: its materials' cost
---------------------------------------------------------------------------
local function AddSpell(tt, spellID)
    local mats = EM.OfSpell(spellID)
    if not mats then return end
    local total, complete = EM.Cost(mats)
    if total <= 0 then return end
    tt:AddDoubleLine("|cfff0b90bWolf|r " .. L["materials"], CostText(total, complete), 0.8, 0.82, 0.86, 1, 1, 1)
    tt:Show()
end
EM.AddSpell = AddSpell

FT.On("FT_READY", function()
    local post = TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
    if post and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Spell then
        post(Enum.TooltipDataType.Spell, function(tt, data)
            local id = data and data.id
            if FT.Secret and FT.Secret(id) then return end
            if id and (tt == GameTooltip or tt == ItemRefTooltip) then pcall(AddSpell, tt, id) end
        end)
        return
    end
    for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
        if tt and tt.HookScript then
            tt:HookScript("OnTooltipSetSpell", function(self)
                local _, id = self:GetSpell()
                if id then pcall(AddSpell, self, id) end
            end)
        end
    end
end)
