-- Wolf: texts. English is the key. With "Plain English" on (Settings >
-- General, the default) the trader terms are swapped for plain words: the table below, applied once at start.
-- Every other text shows as written in the code.
local ADDON, FT = ...

local L = setmetatable({}, { __index = function(_, k) return k end })
FT.L = L

-- original text -> what Plain English shows instead
local plain = {}
FT.PLAIN = plain

-- keys that aren't English text themselves: what they show with the trader terms
local base = { ["liq:high"] = "high", ["liq:medium"] = "medium", ["liq:low"] = "low" }

-- (Update 74, the UI study) the player's words, not the trader's: "usual" is "normal", a dip is cheap now. Every
-- text goes through it once (then it's kept); Trader words in Settings keeps the originals.
local function Plainify(k)
    local v = k
    v = v:gsub("%f[%a]([Uu])sual price", function(u) return (u == "U" and "N" or "n") .. "ormal price" end)
    v = v:gsub("%f[%a]([Uu])sually", function(u) return (u == "U" and "N" or "n") .. "ormally" end)
    v = v:gsub("%f[%a]its usual%f[%A]", "its normal price"):gsub("%f[%a]their usual%f[%A]", "their normal price")
    v = v:gsub("%f[%a]([Uu])sual%f[%A]", function(u) return (u == "U" and "N" or "n") .. "ormal" end)
    v = v:gsub("BUY THE DIP", "BUY NOW"):gsub("[Bb]uy the dip", function(m) return m:sub(1, 1) .. "uy now" end)
    v = v:gsub("on a dip", "cheap now")
    return v
end
FT.Plainify = Plainify

function FT.ApplyLocale(words)
    for k, v in pairs(base) do rawset(L, k, v) end
    if words ~= "trader" then
        for k, v in pairs(plain) do rawset(L, k, v) end
        setmetatable(L, { __index = function(t, k)
            if type(k) ~= "string" then return k end
            local v = Plainify(k)
            rawset(t, k, v)
            return v
        end })
    end
end

-- (Update 74) the names on screen, in plain words
plain["Dips"] = "Cheap right now"
plain["Leveling mats"] = "Sells to levelers"
plain["Flip"] = "Buy & resell"
plain["BUY THE DIP"] = "BUY NOW"

-- what to do: the signal badges (short: they sit in narrow columns)
plain["Resell"] = "Buy & resell"
plain["Sell now"] = "Cash out now"
plain["Hold / avoid"] = "HODL / stay away"

-- hype (RSI): 0-100, how much of the recent moves were up
plain["RSI"] = "Hype"
plain["RSI (14)"] = "Hype meter"
plain["RSI %d: overbought"] = "Overhyped (%d/100): lots of people already piled in"
plain["RSI %d: oversold"] = "Beaten down (%d/100): could bounce back"
plain["Price change, RSI, the signal and the craft profit of the item."] =
    "Price change, hype, what to do and the craft profit of the item."
plain["Sell: %d%% above the %d-day average or RSI 70+.  Buy: %d%% below or RSI 30-.  Craft: profit from %s and margin from %d%%."] =
    "Cash out: %d%% over normal (%d days) or overhyped  ·  Buy the dip: %d%% under or beaten down  ·  Craft: %s+ and %d%%+ profit"

-- the other numbers
plain["Indicators"] = "The numbers"
plain["vs average"] = "vs normal"
plain["Daily volatility"] = "Daily swing"
plain["Liquidity"] = "How fast it sells"
plain["liquidity"] = "how fast it sells"
plain["liq:high"] = "fast"
plain["liq:medium"] = "steady"
plain["liq:low"] = "slow"
plain["%d%% of %s liquid items up (7d)"] = "%d%% of %s up (7d)"
plain["Moving averages"] = "Average lines"
plain["MA7"] = "7-day avg"
plain["MA25"] = "25-day avg"
plain["Two smoothed lines on the price chart: MA7 and MA25, the average price of the last 7 and 25 points (days on 1D). Until there are that many, of the points there are; MA25 shows once there are more than 7."] =
    "Two smooth lines on the chart: the average price of the last 7 and the last 25 points (days, on 1D). They show the trend without the day-to-day noise."
plain["Margin"] = "Profit %"
plain["Margin / ROI"] = "Profit %"
plain["Craft: minimum margin"] = "Craft: minimum profit %"
plain["Order book"] = "Listings by price"
plain["The order book"] = "Listings by price"
plain["Check order books"] = "Check listings"
plain["Check order books (%d)"] = "Check listings (%d)"

-- the normal price (the "fair price": a median that ignores spikes)
plain["Fair price"] = "Normal price"
plain["The median of the last days' prices, weighted by how many were listed and how recent."] =
    "What it normally goes for: the middle of the last days' prices, counting busier and newer ones more."
plain["%s under the fair price (%s)."] = "%s under the normal price (%s)."
plain["%s each, fair %s: list at %s, +%s each after the cut"] = "%s each, normally %s: list at %s, +%s each after the cut"
plain["falling fast: %s, fair %s"] = "crashing: %s, normally %s"
plain["price jump (buyout?): fair %s"] = "price spike (cheap ones bought out?): normally %s"
plain["A price jump right now (buyout?): the fair price is %s - it may not last."] =
    "Price spike right now (someone bought the cheap ones?): normally %s - it may not last."
plain["Price jump (buyout?): %s above its fair price %s - sell a little under it now, it won't last"] =
    "Price spike: %s above its normal %s - sell a little under it now, it won't last"
plain["Price falling fast: %s vs its fair price"] = "Crashing: %s vs its normal price"
plain["The price is falling fast: %s vs its fair price."] = "Crashing: %s vs its normal price."
plain["Jump: above the fair price by"] = "Spike: above the normal price by"
plain["Falling fast: below the fair price by"] = "Crashing: below the normal price by"
plain["Sell when the price is above average by"] = "Cash out when it's above normal by"
plain["Buy when the price is below average by"] = "Buy the dip when it's below normal by"
plain["Selling now: price vs its %d-day average"] = "Selling now: price vs its normal %d-day price"
plain["Deals: resale under the fair price by"] = "Deals: flip when under the normal price by"
plain["Deals: resale %d%% or more under the fair price, from %s profit (Settings > Signals)."] =
    "Deals: flips %d%% or more under the normal price, from %s profit (Settings > Signals)."
plain["Signals > Good deals: a lot this far under its fair price, on a market that sells most days and isn't flooded, is worth buying to list again."] =
    "Signals > Good deals: this far under its normal price, on an item that sells most days and isn't flooded, it's worth buying to flip."
plain["To a vendor: a sure profit. Resell: the cheap lots of a steady market, listed again near the fair price. Between houses: cheaper at one auction house than the other sells it for."] =
    "To a vendor: a sure profit. Flip: the cheap ones of a steady item, listed again near the normal price. Between houses: cheaper at one auction house than the other sells it for."
plain["Under the lowest would be %s: far under its fair price (or the vendor's). Rather wait for the cheap lots to go, or let yours run out."] =
    "Under the lowest would be %s: far under its normal price (or the vendor's). Better to wait for the cheap ones to go, or let yours run out."

-- shorter where it shows all the time
plain["From the auction house's letters, read when you open your mailbox; deposits of what you post here. The cut is taken off what sold."] =
    "From your auction house mail. The cut is already taken off."
plain["Average"] = "Average price"
plain["TO VENDOR"] = "VENDOR IT"
plain["CARRY OVER"] = "AH TO AH"

-- (Update 109, the Trust update: one word list for the whole addon - what a busy player would say, not a fund's
-- words. Trader words in Settings keeps the originals)
plain["Portfolio %s"] = "Your money %s"
plain["%d worth selling (Portfolio > Sell yours)"] = "%d worth selling (Holdings > Sell yours)"
plain["BEST ASSET"] = "WORTH THE MOST"
plain["The Book"] = "Saved to sell later"
plain["The Book has a plan for each."] = "Each has a plan under Saved to sell later."
plain["What you own is %s under its peak: Wolf holds back new buys until it recovers (the Book: go on anyway)."] =
    "What you own is %s under its peak: I'm holding back new buys until it recovers (Saved to sell later: go on anyway)."
plain["What you own is %s under its peak: the Book says what to trim first."] =
    "What you own is %s under its peak: Saved to sell later says what to sell first."
plain["%d positions, %s with your gold"] = "%d saved to sell later, %s with your gold"
plain["%s under your peak of %s: trim the positions marked Rethink first."] = "%s under your peak of %s: sell the ones marked Rethink first."
plain["Each position's plan comes from what you paid and your mandate; Wolf's own buys get Wolf's exit."] =
    "Each one's plan comes from what you paid and how careful you set me to be; my own buys get my exit plan."
plain["Everything you hold as a fund sees it: what you paid, the plan to get out, your mandate, a guard on your losses and a monthly letter."] =
    "Everything you're holding to sell later: what you paid, when to sell, a guard on your losses and a monthly letter."
plain["Rethink it: under %s, your mandate's line"] = "Rethink it: under %s, past how careful you set me to be"
plain["Your mandate"] = "How careful"
plain["Steady"] = "Careful"
-- ("Balanced" stays: "Normal" is a realm type's word, which Wolf reads to tell the auction houses apart)
plain["Aggressive"] = "Bold"
plain["How much risk Wolf takes for you. Steady: small, safe positions, a quarter of your gold at most in new buys, flagged deals left out. Balanced: half. Aggressive: three quarters, bigger and longer bets. It also sets each position's plan in the Book and how far under your peak Wolf warns you."] =
    "How careful I am with your gold. Careful: small, safe buys, a quarter of your gold at most, risky deals left out. Balanced: half. Bold: three quarters, bigger and longer bets. It also sets when I say to sell what you're holding, and how far under your peak I warn you."
plain["Small, safe positions: items near their floor, small flips, flagged deals left out. A quarter of your gold at most in new buys."] =
    "Small, safe buys: items near their floor, small flips, risky deals left out. A quarter of your gold at most in new buys."
plain["Bigger positions and longer holds: events, bets on recipes, more room to fall. Three quarters of your gold at most in new buys."] =
    "Bigger buys and longer holds: events, bets on recipes, more room to fall. Three quarters of your gold at most in new buys."
plain["About %s in, half your gold at most. Positions: they pay when raid week, the levelers or the dip's end comes."] =
    "About %s in, half your gold at most. These pay when raid week, the levelers or the dip's end comes."
plain["Worth building a position in: Wolf picks it up only from the listings under its pickup price, where its dips come back."] =
    "Worth stocking up on: I only pick it up from listings under its pickup price, where its dips come back."
plain["Wolf opens its tools a step at a time: selling smart first, then a first flip, then investing, then the Book. Each step opens once the one before has paid off. Off: everything now."] =
    "Wolf opens its tools a step at a time: selling smart first, then a first flip, then investing, then holding to sell later. Each step opens once the one before has paid off. Off: everything now."
plain["Signal"] = "Call"
plain["Futures"] = "Hold for later"
plain["Futures is still being built"] = "Hold for later is still being built"
plain["Margin back to normal, after the cut: %s"] = "Profit if it gets back to normal, after the cut: %s"
plain["%s over its fair price"] = "%s over its normal price"
plain["Dearer than the order book showed (%s each): some lots were bought meanwhile."] = "Dearer than the listings showed (%s each): some were bought meanwhile."
plain["Only the cheapest lot is sure: open the item (or Check order books) for its whole order book."] =
    "Only the cheapest is sure: open the item (or Check listings) for everything listed."
plain["Click: its page, with the order book."] = "Click: its page, with everything listed."
plain["%s bait at %s ignored"] = "%s fake low price at %s ignored"
plain["a bait price under yours"] = "a fake low price under yours"
plain["The cheapest one looks like bait: don't price off it."] = "The cheapest one is a fake low price: don't price off it."
plain["list at %s: the cheapest one looks like bait"] = "list at %s: the cheapest one is a fake low price"
plain["%s listed at %s, then the rest from %s: a bait price. Matching it would sell yours at a loss to whoever is watching for it, so yours goes up at %s."] =
    "%s listed at %s, then the rest from %s: a fake low price. Matching it would sell yours at a loss to whoever is watching for it, so yours goes up at %s."
plain["%s listed under yours at %s, far under the rest: a bait price. It doesn't count as beating yours; taking yours off to match it would sell at a loss."] =
    "%s listed under yours at %s, far under the rest: a fake low price. It doesn't count as beating yours; taking yours off to match it would sell at a loss."
plain["The Sell list won't match a few cheap ones put up far under the rest - it posts where the real price starts. A bait price under your auction doesn't count as beating it."] =
    "The Sell list won't match a few cheap ones put up far under the rest - it posts where the real price starts. A fake low price under your auction doesn't count as beating it."
