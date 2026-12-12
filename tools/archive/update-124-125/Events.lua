-- Wolf: Make gold > Events (Update 124; it was Crates). What's coming, and what each one does to the auction house:
-- Forever's calendar (Wolf Data's FT.SRC_EVENTS: the Faire, battleground holiday weeks, Winter Veil...), the raids'
-- opening (Futures), and the Waylaid Crates all month. Each event is a card: what to stock and when to sell, from the
-- season book (Data/Extra4.lua) and the event lists; Invest takes them as EVENT positions (FT.Events.Stock).
local _, FT = ...
local L = FT.L

local EV = {}
FT.Events = EV
local DAY = 86400
EV.AHEAD = 31

-- what each kind of event says, and the way out: { head, out, items() }
local KIND = {
    veil = { head = "Stock before it starts", out = "Sell while it runs: buyers come in its first days." },
    faire = { head = "Ticket turn-ins move these", out = "Buy the week before; sell while the Faire is up." },
    bg = { head = "The holiday week's PvP kit", out = "Sell during the week: bonus honor brings PvPers out." },
    raid = { head = "Raid week", out = "Sell as the raids start." },
}
for _, k in ipairs({ "lunar", "love", "noble", "midsummer", "hallow", "harvest", "children" }) do
    KIND[k] = KIND[k] or { head = "Stock before it starts", out = "Sell while it runs." }
end
EV.KIND = KIND

-- the items an event moves (the season book's first, then the calendar's lists)
local function Items(kind)
    if FT.Ahead and FT.Ahead.EventItems then return FT.Ahead.EventItems(kind) or {} end
    return {}
end

-- the events in the next `days` days, each with its items priced: { t, ends, kind, name, short, items = { { id, why,
-- price } }, days (to go), on (running now) }
function EV.Coming(days, now)
    now = now or time()
    local out = {}
    for _, e in ipairs(FT.Ahead and FT.Ahead.Events(days or EV.AHEAD, now) or {}) do
        local x = { t = e.t, ends = e.ends, kind = e.kind, name = e.name, short = e.short, where = e.where,
            on = e.t <= now, days = math.max(0, math.ceil((e.t - now) / DAY)), items = {} }
        for _, id in ipairs(Items(e.kind)) do
            local p = FT.Price(id)
            if p then
                x.items[#x.items + 1] = { id = id, price = p, why = FT.Season and FT.Season.Why(e.kind, id) }
            end
        end
        -- the ones that sell most first
        table.sort(x.items, function(a, b)
            local ra = FT.Sales and FT.Sales.Rate(a.id) or nil
            local rb = FT.Sales and FT.Sales.Rate(b.id) or nil
            return (ra and ra.perDay or 0) > (rb and rb.perDay or 0)
        end)
        out[#out + 1] = x
    end
    return out
end

-- what to stock now for Invest: an event's items when its buying has begun (its ramp, or a week) and it hasn't ended;
-- { id, why, out, event }
function EV.Stock(now)
    now = now or time()
    local out, seen = {}, {}
    for _, e in ipairs(EV.Coming(EV.AHEAD, now)) do
        if e.kind ~= "raid" then
            local ramp = (FT.Season and FT.Season.Ramp(e.kind)) or 7
            if e.on or e.t - now <= ramp * DAY then
                for i, it in ipairs(e.items) do
                    if i <= 3 and not seen[it.id] then
                        seen[it.id] = true
                        out[#out + 1] = { id = it.id, event = e.name,
                            why = string.format(L["%s, %s: %s"], e.short or e.name, e.on and L["on now"] or string.format(L["in %d days"], e.days), it.why or L[KIND[e.kind] and KIND[e.kind].head or "it moves this"]),
                            out = L[KIND[e.kind] and KIND[e.kind].out or "Sell while it runs."] }
                    end
                end
            end
        end
    end
    return out
end

-- the raid card: your Invest positions timed for raid week
function EV.RaidPositions()
    local out, look = {}, {}
    for _, p in ipairs(FT.Invest and FT.Invest.Positions() or {}) do
        if p.reason == "raid" and not p.waiting then
            out[#out + 1] = p
            if p.status == "look" then look[#look + 1] = p end
        end
    end
    return out, look
end

-- the crates card: the cheapest fill today
function EV.Crates()
    local rows = FT.Crates and FT.Crates.Rows() or {}
    local best
    for _, r in ipairs(rows) do
        if r.cheapest and r.cheapest.cost and (not best or (r.perFavor or math.huge) < (best.perFavor or math.huge)) then best = r end
    end
    return best, #rows
end
