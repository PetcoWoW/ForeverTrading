-- Wolf: Wolf Lite (v0.64), the CurseForge build. Prices, the auction hover and the Market tab in full; the gold
-- tools as a taste (each list's first few, UI.List:SetTaste); no farm study, no undercut alerts or session tracker.
-- The full Wolf comes with the prices companion. Here: the one line that says so, once, after the switch.
local _, FT = ...
local L = FT.L

FT.On("PLAYER_LOGIN", function()
    if not FT.LITE or FT.db.liteNoted then return end
    FT.db.liteNoted = true
    C_Timer.After(8, function()
        FT.Print(L["Wolf on CurseForge is now Wolf Lite: prices and a taste of the tools. Your saved data is kept. The full Wolf: ask in game."])
    end)
end)
