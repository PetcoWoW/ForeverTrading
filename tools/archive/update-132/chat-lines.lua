-- Archived Dec 12, 2026 (Jay: "I don't really want chat spam at all"). Update 132's chat lines, taken out.
-- 1) Extra/Logic21.lua, LiveCheck: a group starting to fall across the server
    -- (Update 132.1) one line for all of them, at most every half hour; a group said at most once in six hours
    local news = {}
    for g, l in pairs(live) do
        local s = Merged()[g]
        if s and s.liveFall and (not told[g] or time() - told[g] > 6 * 3600) then
            news[#news + 1] = { g = g, name = s.name or "?", pct = math.floor((1 - l.p) * 100 + 0.5) }
        end
    end
    if #news > 0 and FT.S and FT.S.chatGroups ~= false and time() - (told.any or 0) > 1800 then
        table.sort(news, function(a, b) return a.pct > b.pct end)
        local bits = {}
        for i, x in ipairs(news) do
            told[x.g] = time()
            if i <= 3 then bits[#bits + 1] = string.format("%s -%d%%", x.name, x.pct) end
        end
        told.any = time()
        FT.Tell(string.format(L["Falling across the server just now: %s. No buy calls on them until they settle."], table.concat(bits, ", ")))
    end

-- 2) Extra/UI20.lua: the parts check said in chat 20 s after login
FT.On("FT_READY", function()
    C_Timer.After(20, function()
        local ok, lines = pcall(FT.PartsCheck)
        if ok then for _, line in ipairs(lines) do FT.Tell(line) end end
    end)
end)
-- 3) Core.lua DEFAULTS: chatGroups = true; UI/TabSettings.lua: the "A group crashing: one line in chat" box (Alerts)
