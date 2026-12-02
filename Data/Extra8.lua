-- Wolf: the web's starting weights (Update 83; this file was one of 80.1's spares). What Extra\UI8.lua uses until
-- the hourly feed brings the weights learned from every day of prices kept (FT.FEED.web, tools/web/learn.mjs).
-- From the learner's first run (Dec 1, 29 days, the twelve auction houses pooled): a route's weight is earned only
-- once its record is clearly better than a coin flip.
local _, FT = ...

FT.WEB_BASE = {
    v = 1,
    types = {
        cost = { w = 0.243, hit = 0.53, ex = 0.009 },       -- a material moves, then what it makes follows
        margin = { w = 0.453, hit = 0.626, ex = 0.031 },    -- crafting turns profitable, then its materials rise
        sibling = { w = 0.143, hit = 0.518, ex = 0.0017 },  -- crafts sharing a material move together (a small edge)
        revert = { w = 0.737, hit = 0.592, ex = 0.033 },    -- a spike turns back (the Outlook's own table carries it)
        pullback = { w = 0, hit = 0.499, ex = 0 },          -- a craft spikes, its materials fall back: not proven
        substitute = { w = 0, hit = 0.501, ex = 0 },        -- same kind of craft: not proven
        intel = { w = 0.5, hit = 0.5, ex = 0.03 },          -- an Intel fact's lean, times its source's trust
        phase = { w = 0.4, hit = 0.5, ex = 0.05 },          -- a Classic phase-playbook prior (Data\Extra9.lua)
    },
}
