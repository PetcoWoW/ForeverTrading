-- Wolf: a spare file (Update 80.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart. (Update 82's tag filter lived here; Update 83 took it out: the lists say one thing each.)
local _, FT = ...
FT.On("FT_READY", function() if FT.S then FT.S.tagPick = nil end end)
