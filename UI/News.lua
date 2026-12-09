-- Wolf: "What's new" - once a version, the first time the window opens after an update: a few lines on
-- what came, each with a button to where it is. On a first install the tour is offered instead (UI/Tour.lua).
-- Again any time: Settings > About, /wolf news.
local ADDON, FT = ...
local UI = FT.UI
local L = FT.L

local N = {}
FT.News = N

-- per version: { title, text, where it is (a function, or nil) } - made when shown: the language is applied at
-- start, after the files are read (a table made with them would keep the English)
local function News()
    return {
        ["v0.109"] = {
            { L["What I'd do tonight"], L["Today is simpler: your money, what happened while you were away, and the moves worth making tonight. Hover one: what, why, how sure, and the worst case. How my calls did keeps score."], function() FT.SelectTab("today") end },
            { L["Does it sell at that price?"], L["Every sell price comes with its proof: how many sold at that price or more this week."], nil },
            { L["Your gold floor"], L["Settings > Basics: the gold you always keep. No buy Wolf suggests takes you under it."], function() FT.SelectTab("settings") end },
            { L["Search recipes and enchants"], L["Type any recipe or enchant, typos and all: what it does, where to learn it, its materials and the cheapest way to get them."], nil },
            { L["Errands and keys"], L["At a vendor or the bank, Wolf's bar gets your next rank's goods in one click. Esc > Key Bindings > Wolf: keys for search, an item's card, Next at the auction house, and the next leveling step."], nil },
            { L["Share prices"], L["One switch: your scans go to other Wolf users on your server, and theirs come to you."], function() FT.SelectTab("settings") end },
        },
        ["v0.108"] = {
            { L["Wolf, all its own"], L["Every part of Wolf is its own now: rewritten from scratch, and checked to work as before. Where items come from, dungeon drops and the farm spots come as Wolf Data in the same download: restart the game once so it loads."], nil },
        },
        ["v0.107"] = {
            { L["The tip, fixed"], L["The Full version tab names who to mail - Petco Forever, Alliance, PvP realm - and fills the letter in at any mailbox."], function() FT.Show("full") end, lite = true },
        },
        ["v0.106"] = {
            { L["Get the full Wolf"], L["The Full version tab says how: a tip of gold with your Discord name, and Wolf's maker sets you up with the full Wolf."], function() FT.Show("full") end, lite = true },
        },
        ["v0.105"] = {
            { L["Where it's made"], L["Level it up and Mass craft say what a craft needs - an anvil, a forge, a loom - under its Make button. Click a step to open your profession at it."], function() FT.SelectTab("craft") end },
        },
        ["v0.104"] = {
            { L["Recipes learned for you"], L["Open your trainer: Wolf learns the recipes your leveling route needs. At a recipe vendor it buys the route's; Learn it on the step learns it in one click."], function() FT.SelectTab("craft") end, full = true },
        },
        ["v0.103"] = {
            { L["Make: your materials count"], L["Make crafts with what's in your bags even when the profession window says it can't make any."], function() FT.SelectTab("craft") end },
        },
        ["v0.102"] = {
            { L["Make it: fixed for Forever"], L["The Make button works with Forever's profession window: it opens at the recipe and starts making them."], function() FT.SelectTab("craft") end },
        },
        ["v0.101"] = {
            { L["Make it: one click crafts"], L["Level it up's steps and Mass craft's cards have a Make button: it opens your profession at the recipe, and the next click starts making them."], function() FT.SelectTab("craft") end },
        },
        ["v0.100"] = {
            { L["Leveling mats that add up"], L["Level it up counts the bags of the character you pick, and what you made early for a later step. Every route checked from 1 to 300."], function() FT.SelectTab("craft") end },
        },
        ["v0.99"] = {
            { L["Happy holidays"], L["Until January 6: a candy-cane stripe and a little snow in Wolf's header, and a holiday line a day. Settings > General turns it off."], nil },
        },
        ["v0.98"] = {
            { L["Farmed says farmed"], L["A stack you mostly farmed shows \"farmed\" in Holdings' Paid column, not the price of the one you bought. Hover it for the buys; right-click if one wasn't a buy."], function() FT.SelectTab("portfolio") end },
        },
        ["v0.97"] = {
            { L["A smoother login"], L["Wolf makes less than half the throwaway memory it did after login, so the game stops stuttering while it cleans up."], nil },
            { L["Watch just the item"], L["Watching something watches just it. If you can craft it, Wolf asks once whether to watch its materials too: Settings > Alerts."], nil },
            { L["The Book's \"paid\" is honest"], L["Only what you bought at the auction house says \"paid\". What you farmed says what it was worth when you got it, from your latest loot."], function() FT.ShowSub("you", "fund") end, full = true },
        },
        ["v0.96"] = {
            { L["Sell smart"], L["Today's first card: what's in your bags that the auction house pays clearly more for than a vendor, and what to post first. No risk."], function() FT.Show("sell") end },
            { L["Every move says what it takes"], L["Its minutes, and on a buy its worst case: what you'd lose if it never sold again."], function() FT.Show("today") end },
            { L["A gold goal"], L["Epic riding, a raid night's kit or a sum: on Today with how far along you are and how long at your pace. Right-click the calendar to set one."], function() if FT.Goal then FT.Goal.Menu() end end },
            { L["The Book"], L["Everything you hold as a fund sees it: what you paid, the plan to get out, your mandate, a guard on your losses and a monthly letter."], function() FT.ShowSub("you", "fund") end, full = true },
        },
        ["v0.95"] = {
            { L["The season book"], L["Winter Veil's shopping list is on Coming up: click its day. A heads-up as its buying begins, and on its last day if you hold what it called for. Winter Squid's page says when its season ends."], function() FT.SelectTab("today") end, full = true },
            { L["Holdings counts once"], L["Items taken from the mail with Open all, or from the bank, and the window closed right away no longer count twice."], function() FT.SelectTab("portfolio") end },
            { L["A lighter login"], L["Wolf holds about a quarter less memory after login and no longer freezes for half a second 20 s in: its work after login is spread over frames, and price history is let go once read."], nil },
            { L["Honest flips"], L["Each flip says how many of what's listed Wolf buys, the whole math on hover, and an orange \"!\" when it needs a closer look. Settings > Signals can hide those."], nil, full = true },
            { L["Share your trades"], L["Holdings > Trades > Share: what your trades made, as one line in guild chat. Only when you press it."], function() FT.SelectTab("portfolio") end },
            { L["Your own disenchanting odds"], L["Every disenchant you do teaches Wolf what Forever's gear really breaks into: after 20 of one kind, the odds are half yours."], nil },
            { L["Hold: little room to fall"], L["Make gold > Invest > Hold: items selling close to what a vendor pays for them. A slow or wrong call costs time, not gold. Stocks first."], function() FT.ShowSub("make", "levelmats"); if FT.Tabs.signals then FT.Tabs.signals.investLane = "hold"; FT.Tabs.signals.RefreshMats() end end, full = true },
            { L["The Outlook reads the floor"], L["Where an item is headed now also reads what a vendor pays for it, what it costs to make, whether yesterday more expired than sold, and its last 12 hours. Each was tested on the price robot's record first. Settings > Signals turns it off."], nil, full = true },
            { L["A sniper that works"], L["Snipe, on the shelf: Wolf reads the house again and again until you press Stop, and a deal shows the moment it's listed at or under the most to pay - to resell, to vendor or to disenchant. Next buys it only at that price or under."], nil, full = true },
            { L["Wolf's lines on every item tooltip"], L["Most items showed no Wolf lines in their tooltips (bags, the auction house, vendors, chat links): fixed."], nil },
            { L["Light at the auction house"], L["Reading your own auctions no longer makes Wolf rebuild everything: no more lag at the auction house."], nil },
            { L["What you have, what you paid"], L["Level it up and recipes count what this character carries; your other characters' items are said apart. Holdings' Paid is right again."], function() FT.SelectTab("craft"); if FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end end },
        },
        ["v0.91"] = {
            { L["One look everywhere"], L["Every Make gold section and Holdings reads like Level it up: the best move on top, then a card a thing by what to do with it. Guide | List, top right, brings the list back (kept per page)."], function() FT.ShowSub("make", "de") end },
            { L["The Wolf shelf"], L["Beside the auction house: what to post, what to buy, what's in the mail, in that order. A click searches it in the game's own window and lights what Wolf would buy. Scan is on it, top right."], nil, full = true },
            { L["Calls that earned it"], L["Wolf tested its own calls on past prices. Weak buys were right about half the time, so they're a watch now, and every Flip deal says Likely until Wolf's record says Sure."], nil },
        },
        ["v0.90"] = {
            { L["Level it up, like the guide"], L["Each rank its own section: before you start, the trainer to go to (your side's) and the vendor goods it takes; then a card a step with what it needs - what you have, what's missing, what to make - and the guide's tips. Everything is still the list."], function() FT.SelectTab("craft"); if FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end end },
            { L["Raid night"], L["Raid & PvP has a Raid night view: your role's kit as a plan - what to buy, what's cheaper to craft (and what that takes), what you have."], function() FT.SelectTab("radar"); FT.Tabs.radar.SetSection("night") end },
            { L["Mass craft's plan"], L["The plan: what's in Mass craft as buy, craft and sell - what's missing, how many crafts, what it sells for and how long that takes."], function() FT.ShowSub("make", "mass"); FT.Tabs.craft.SetMassView("plan") end },
            { L["Your next moves, as cards"], L["Each move's why in full, its first step, the gold and its button."], function() FT.SelectTab("today") end, full = true },
        },
        ["v0.89"] = {
            { L["Wolf Flip"], L["The auction house tab is a flipping terminal: deals under their usual price, your goods to post and repost, one Next for all of it. One setting - how much of your gold it may use. What you buy comes by mail: a button at the mailbox collects it, and Next posts it at the price Wolf kept."], nil },
            { L["You can retire Auctionator"], L["With the companion's hourly prices and Flip, Wolf does Auctionator's jobs: prices, shopping lists, posting at the right price, reposting what's beaten. Keep it if you like it; Wolf works either way."], nil },
            { L["One Today"], L["The Desk joined Today: Your next moves is the book for the character you're on - a bank alt, a leveling alt or your main - each line with its gold, how sure Wolf is, and a button to do it."], function() FT.SelectTab("today") end },
            { L["Mass craft in three numbers"], L["Buy everything, with what you hold, if you held it all: the rest in the bar's hover."], function() FT.ShowSub("make", "mass") end },
            { L["Lighter at login"], L["Only the recipes that can pay are priced at login, and the daily study waits until you've settled in."], nil },
        },
        ["v0.88"] = {
            { L["The brain reads the connections"], L["Farm spots, dungeons and leveling routes join the brain's web: one drop jumping sends farmers to its spot and its other drops dip; levelers buying one step's material come for the next. Each link counts only once the prices prove it."], nil },
            { L["The brain on the cards"], L["A spot's, a dungeon's and a profession's web show which way the brain sees each item going this week, with a line on the biggest moves."], function() FT.ShowSub("make", "spots") end },
            { L["The Desk reads the week"], L["Farms rank by this week's prices too: a spot whose drops lean down ranks lower, and its line says so."], function() FT.SelectTab("desk") end },
            { L["The Pack shares recipes"], L["Add each other in the Wolf Pack: Mass craft lists what your packmates can make too, the cards say who can, and Mass craft shows when the Pack last shared."], function() FT.ShowSub("make", "mass") end },
        },
        ["v0.87"] = {
            { L["Everything leads somewhere"], L["Every thing in Wolf has a home: click a name anywhere and it opens there - an item's card, a recipe, a profession, a farm spot, a dungeon. Each hover ends with where a click goes; Back retraces the way."], nil },
            { L["A web for every card"], L["Farm spots, dungeons and professions have cards like items: a spot's drops, a dungeon's best loot, what pays at a profession - click one and the card walks there."], function() FT.ShowSub("make", "spots") end },
            { L["Right-click any item"], L["One menu, everywhere: its card, Market, watch it, the Buy list, craft it, where it drops, link it in chat."], nil },
            { L["Where it comes from"], L["An item's card now says where to farm it, the dungeon it drops in, what makes it, which of your characters hold it, and what The Desk says about it today."], nil },
            { L["The Desk knows where you are"], L["When two farms pay about the same, the one in your zone wins (marked you're here); one across the sea counts the trip."], function() FT.SelectTab("desk") end },
        },
        ["v0.86"] = {
            { L["The Desk"], L["A new tab after Today: Wolf runs your fund. Today's market in a line, then today's money list for your character - quick wins, where to farm or gather, what to craft and flip, what to learn - each with its steps."], function() FT.SelectTab("desk") end },
            { L["Bait prices skipped"], L["The Sell list won't match a few cheap ones put up far under the rest - it posts where the real price starts. A bait price under your auction doesn't count as beating it."], nil },
            { L["How long it takes to sell"], L["Every Sell row at the auction house says how long it takes at its price."], nil },
            { L["Rare finds"], L["Seldom-listed items up now under even their usual low: on the Buy list and on The Desk."], nil },
            { L["Craft and disenchant"], L["Crafted blues you've never seen show in Make gold > Craft with the shard they break into, and how many a day its market takes."], function() FT.SelectTab("craft") end },
            { L["The market index"], L["One number for the whole market (the 25 busiest goods): on the Market overview and The Desk."], nil },
        },
        ["v0.85"] = {
            { L["Tags you act on"], L["BUY, SELL, CRAFT, GATHER: a tag is something to do, doing first. What you hold shows how many; what's not time yet says the price to wait for. Buys come on a dip again (85.1)."], nil },
            { L["The item card, its own window"], L["Click an item anywhere but Market: its card opens in the middle of the screen. The web shows what it crafts into, thicker for more gold; drag the card where you like it."], nil },
            { L["Mass craft"], L["Make gold > Mass craft: making a lot of one thing has its own place now."], function() FT.ShowSub("make", "mass") end },
            { L["Shopping lists, for everyone"], L["Level it up and Mass craft put what's left to buy on the auction house tab's Buy list, counting down as you buy - and in Auctionator too when you have it. Level it up's Everything shows each material once."], function() FT.SelectTab("craft"); if FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end end },
            { L["Today on your alt"], L["Leveling an alt? Today shows this session's gold, your riding goal, a farm near you, what to mail your main, and what you picked up."], function() FT.Show("today") end },
        },
        ["v0.84"] = {
            { L["The item card"], L["Click an item anywhere but Market: its card opens beside the page you're on. Its web shows what it crafts into and what that earns over selling it raw; click one to walk there. Under it: the price, the week, the call, who buys it."], nil },
            { L["Level it up, one list"], L["One total, every step with what it needs (counting what you hold), and the recipes to learn right where you need them, with where to get them."], function() FT.SelectTab("craft"); if FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end end },
            { L["Invest"], L["Make gold > Invest: what levelers burn, and Futures - what's worth holding for later. Raid & PvP's Stock ahead has the raid materials, raid enchants included."], function() FT.ShowSub("make", "levelmats") end },
            { L["Cleaner calls"], L["Grays, vendor food and quest items never get a call; Today sums your grays in one line. No more ~ on numbers."], nil },
        },
        ["v0.83"] = {
            { L["Four words"], L["Every call says BUY, SELL, CRAFT or KEEP - the same for everyone. Nothing to do says nothing. Hover a call: the numbers behind it."], nil },
            { L["Wolf's buys, followed through"], L["Buy what Wolf says and it tells you when to sell: take the profit, cut it, or free the gold. Today keeps its score, losers counted."], nil },
            { L["Craft, rebuilt"], L["Profit crafts (the ones you know, or every recipe), Mass craft, and Level it up: the route on the left, what it needs and costs on the right. Click a step for its part."], function() FT.SelectTab("craft"); if FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("level") end end },
            { L["What an item makes"], L["An item's page: sold as it is, against each thing it crafts into."], function() FT.Show("market") end },
            { L["Your runs"], L["Your farming sessions moved next to the farming: Make gold > Your runs."], function() FT.ShowSub("you", "sessions") end },
        },
        ["v0.82"] = {
            { L["Intel"], L["What prices can't show: rule changes, what's coming, meta shifts and recipes nobody has found yet, with their source. In an item's hover and on Today's calendar; /wolf intel lists it."], nil },
            { L["Recipe bets"], L["A material waiting on a recipe nobody has found is held, not dumped - and a small buy at its floor. The auction house's Buy list has them; Today says when one is found."], nil },
            { L["The Wolf Pack"], L["The Pack button: invite the Wolfs among your guild, group and friends, accept invites, and see who's sharing. Right-click a name to invite."], function() if FT.PackPanel then FT.PackPanel.Toggle(true) end end },
            { L["One call, one filter"], L["Every page says the same thing about an item, and the lists share one tag filter."], nil },
        },
        ["v0.81"] = {
            { L["The Outlook"], L["Every item's week: leaning up, down or steady, a likely range and why - the market's tide, what its price just did, and what's coming at the end of its web. On each item page (hover the call)."], nil },
            { L["Sell down"], L["Holdings > Sell yours: more of something than sells in three days gets a plan - each day's share as it is and into what you can craft, never under its usual price. Right-click: today's crafts go into Production."], function() FT.SelectTab("portfolio"); FT.Tabs.portfolio.SetView("sell") end },
            { L["Turn-ins and writs"], L["Who hands an item in and how many at a time, and Forever's Craftsman's Writs: a writ is an order for the item it names, so writs that sell are buyers for it."], nil },
        },
        ["v0.80"] = {
            { L["Mass craft"], L["Make gold > Mass craft: how many you can make, what it costs and brings, what crafting adds over selling the materials, and the batch the market takes. Your Wolf Pack's materials count too."], function() FT.ShowSub("make", "mass") end },
            { L["Compare and the web"], L["An item's page compares it with its kind, and its Web shows what it goes into, what it's made from and the crates it fills."], function() FT.Show("market") end },
            { L["Waylaid Crates"], L["Make gold > Crates: every crate's cheapest fill and how far crate fillers can push it."], function() FT.ShowSub("make", "crates") end },
            { L["Raid crafts"], L["Raid & PvP > Gear > Raid crafts: every tier piece and raid epic needs Malleable Essence from the raids. What they cost to make, and their materials to stock before Dec 9."], function() FT.SelectTab("radar"); FT.Tabs.radar.SetSection("gear"); FT.Tabs.radar.SetGear("tier") end },
        },
        ["v0.79"] = {
            { L["Buy as much as you like"], L["25, 50, 75 or 100% of what Wolf would buy, or your own number, beside Next. The bar shows the gold you'll have left."], nil },
            { L["Fresh prices first"], L["Old prices when you reach the auction house? Wolf scans as you arrive, with a gold strip showing how far along, before it suggests a buy."], nil },
            { L["Ready to sell"], L["What you bought that's now worth selling is counted on Sell and listed first."], nil },
        },
        ["v0.78"] = {
            { L["Wolf at the counter"], L["The auction house's Wolf tab has Buy, Sell and Your auctions, and one Next button: each press buys, posts or takes off one row, and the next moves up. Never over an item's most to pay, never over the visit's budget."], nil },
            { L["Beside the auction house"], L["While you're there, Wolf's window sits next to the game's, smaller to fit; the one you click comes to the front."], nil },
            { L["Fixed: the mailbox"], L["No more \"You're doing that too much\" when you open a full mailbox."], nil },
        },
        ["v0.77"] = {
            { L["Wolf knows why"], L["Every call now weighs why an item matters - raids coming, what levelers burn, what it goes into, what crafters make on it - against what the market is doing. One short line: buy, buy a few, hold, wait or don't buy, with a price and the reason. Hover for more."], function() FT.Show("market") end },
            { L["Sells to levelers, full"], L["Everything levelers and raiders burn, with Wolf's call on each: buys first, then the price to buy in at. It came up nearly empty before."], function() FT.ShowSub("make", "levelmats") end },
            { L["Fixed: craft costs and vendor items"], L["Wolf thought a vendor sold Dreamfoil, leathers and 500 more items cheaply: their craft costs were far too low and the buy lists left them out. Level it up now starts at your skill."], function() FT.SelectTab("craft") end },
            { L["One search box"], L["The search at the top stays on every page, Market too, and clicking an item anywhere opens its page."], nil },
        },
        ["v0.76"] = {
            { L["Buys you can actually get into"], L["Cheap now means cheap against last week, not against launch prices. Wolf stopped waiting on everything that's still sliding: tested on Forever's own prices, those dips came back. Every item has a price to get in at."], function() FT.ShowSub("make", "levelmats") end },
            { L["Your route's mats"], L["Craft > Level it up > This route's mats: everything the route eats, a buy now or the price to get in at."], function() FT.SelectTab("craft") end },
            { L["A new look"], L["Flat tabs with a gold line under the one you're on, engraved buttons, and a coloured edge on every buy and sell."], nil },
        },
        ["v0.75"] = {
            { L["Enchanting, for everyone"], L["Investing: the dust, essences and shards worth buying now, and who wants them. Disenchanting: what listed gear gives the material you want, cheapest first. No enchanter? Hand the list to a guildie."], function() FT.ShowSub("make", "de") end },
            { L["Raid & PvP, one tab"], L["Consumables and gear for raid night or battlegrounds. Click any item: how it's made, right there."], function() FT.SelectTab("raidpvp") end },
            { L["A simpler item page"], L["Its price, how it's made and where it comes from on one page. Type a number in How many? to see what buying or selling that many comes to."], function() FT.Show("market") end },
            { L["Fixed"], L["Searching then picking an item no longer leaves Make gold filtered. Sales numbers no longer count reposts. Vendor goods stay off the lists."], nil },
        },
        ["v0.74"] = {
            { L["Your gold, first"], L["Today opens on what you own and how it moved today and this week, then at most three next moves. New to flipping? Your first flip walks you through one small, safe flip."], function() FT.SelectTab("today") end },
            { L["One call, everywhere"], L["The item page, tooltips and lists say the same thing. A dump on something that really sells is a buy now; every buy says how many."], nil },
            { L["Calmer"], L["Big Back and Forward, one search box, no ticker, plain words, and Details on an item page when you want them."], nil },
            { L["More ways to make gold"], L["Disenchant in Make gold, your cooldowns and Waylaid Crates as next moves on Today, and items reputation grinders or crates buy say so."], function() FT.ShowSub("make", "de") end },
        },
        ["v0.73"] = {
            { L["Raids and PvP: tabs of their own"], L["Raids: consumables by raid, Onyxia's fire, a raid night kit by role with one shopping list, the phase and the basket. PvP: the kit by level, twinks, holiday weeks, engineering."], function() FT.SelectTab("radar") end },
            { L["Sales over listings"], L["Nothing is a buy unless it sells. What you don't hold says BUY, WAIT or PASS; SELL and HOLD are for what you hold. Vendor mats stay out."], nil },
            { L["Your AH tab, two tabs"], L["Yours: what you hold beside your watchlist. Buy next: its own tab, with your watched dips, leveling-mat dips and raid demand."], nil },
            { L["Leveling mats: the best dips"], L["Only what's under its usual price and selling, best first, 15 at most. The line on top says why the rest aren't there."], function() FT.ShowSub("make", "levelmats") end },
            { L["Spots: Show"], L["Mob grinding, herbs, mining or skinning, for the character you pick: only its level and its professions."], function() FT.ShowSub("make", "spots") end },
        },
        ["v0.72"] = {
            { L["Craft: its own tab"], L["Level it up first: pick a character and a way to 300 - the guide, cheapest today, trainer recipes only, or least gold out - with the cost and one shopping list. Then Best crafts, Worth learning, the queue."], function() FT.SelectTab("craft") end },
            { L["Make gold in one row"], L["Flip: Dips, Leveling mats. Farm: Spots, Drops, Dungeons, Gathering. Raids, PvP. Everything two clicks away."], function() FT.ShowSub("make", "levelmats") end },
            { L["Watch: one click"], L["Watch puts the item on your watchlist with its materials and recipe, under its name. Click again: all off."], function() FT.Show("market"); FT.Tabs.market.SetFilter("fav") end },
            { L["A tracker that ends"], L["Farming sessions pause at your pace and end when you're done: town, a flight, your hearthstone, a dungeon. It shows active time of the whole."], nil },
        },
        ["v0.71"] = {
            { L["Your AH tab, about you"], L["At the auction house, Wolf's tab shows what you hold with its move (sell into it, undercut, hold) and Buy next: five buys tied to your stock, each with how many and the most to pay, mats checked too."], nil },
            { L["Hot right now"], L["Farm it's top rows: farms the market just lifted, held on two price reads, only while they last."], function() FT.ShowSub("make", "farm"); FT.Tabs.signals.SetFarmMode("spots") end },
            { L["Quieter"], L["Two chat lines at log-in, no \"~\" on every number (hover for how one's made), mail between your characters still counts as yours, and no more \"doing that too fast\" while flying around."], nil },
        },
        ["v0.70"] = {
            { L["Your Holdings, whole"], L["Some log-ins didn't get the realm's name, so Wolf kept two piles of data and alts' items went missing from Holdings. Now there's one: everything is merged back, nothing lost."], function() FT.ShowSub("you", "portfolio") end },
            { L["Spots for who you pick"], L["Pick a character in Farm it > Spots' \"For\": spots that need a profession it hasn't are left out (one click shows them), and skins only count for a skinner."], function() FT.ShowSub("make", "farm") end },
            { L["The right update notice"], L["Wolf no longer says there's an update when you're on the newest; the minimap button glows softly when there really is one."], nil },
        },
        -- (Update 69) one batch
        ["v0.69"] = {
            { L["Honest prices"], L["One stack listed at a thirtieth of its price, or a gray at 100g, no longer sets an item's price. Values come from what sold; a lone listing counts only when the market is real."], nil },
            { L["Holdings"], L["You is now Holdings: what you hold by item or by character, your listings and undercuts on each row, and hover for what it cost you and how to sell out. Trades is the old Journal."], function() FT.ShowSub("you", "portfolio") end },
            { L["Level it up, to 300"], L["Craft it > Level it up: the route from your skill to 300 at today's prices, a cheaper step on the days there is one, and one shopping list. Flip it > Materials > Leveling mats: when to buy what the guides use."], function() FT.SelectTab("craft"); FT.Tabs.craft.SetView("level") end },
            { L["Make gold, sharper"], L["Drops: steady apart from jackpots, capped by what the market takes, with a why on every row. Flip it's Dips: the best five, a gold or more each."], function() FT.ShowSub("make", "make") end },
            { L["Where you left off"], L["Wolf opens on the page you closed it on. The Calculator is Sell math on an item's page; Market marks what you hold and craft on every row."], nil },
        },
        ["v0.64"] = {
            { L["Wolf Lite"], L["CurseForge now gets Wolf Lite: prices and a taste of the tools. Yours is the full Wolf, kept up to date by the companion."], nil },
        },
        ["v0.63"] = {
            { L["Spots"], L["Farm it > Spots: open-world farms, with and without professions, by what an hour pays today. Hover one: what it's made of."], function() FT.ShowSub("make", "farm"); FT.Tabs.signals.SetFarmMode("spots") end },
            { L["Farms for every character"], L["Farm it shows every farm with its level; For, on the right, picks one character."], function() FT.ShowSub("make", "farm") end },
            { L["A Today that fits you"], L["Where the day's change came from, in one bar; your auctions if you sell, what you picked up if you gather."], nil },
        },
        ["v0.62"] = {
            { L["What really sells"], L["Wolf values items at what they sold for, not what's listed: a pattern listed at 30g that sells at 12g is 12g."], nil },
            { L["Shopping verdicts"], L["At the auction house, hovering a listing: BUY NOW, FAIR or WAIT for its own price."], nil },
            { L["Materials to buy"], L["Make gold > Flip it > Materials: each one's buy-below line, and what you paid."], function() FT.ShowSub("make", "make"); FT.Tabs.signals.SetFlipMode("mats") end },
        },
        ["v0.61"] = {
            { L["Back and Forward"], L["By the search box, like a browser: back to where you were. The search shows what it finds under it; only picking one opens it."], nil },
            { L["Right-click the wolf"], L["By the minimap, while a session runs: its card, with Show on screen and Stop and save."], nil },
            { L["Dungeons, checked"], L["Click a dungeon in Farm it: its card, what a run is made of. Its gold now matches what players see."], function() FT.ShowSub("make", "farm") end },
            { L["Your auctions, where you look"], L["An item's page says when your listing is undercut; your buys and sales show on its chart."], nil },
        },
        ["v0.58"] = {
            { L["Wolf updates itself"], L["The prices companion now keeps Wolf up to date: a new one comes in while you play, and your next /reload loads it."], nil },
        },
        ["v0.57"] = {
            { L["Your worth at a glance"], L["You > Holdings: the total, then each part's gold and share with its top items. What it is: herbs, ore, cloth, gear..."], function() FT.ShowSub("you", "portfolio") end },
            { L["Solo dungeons"], L["Farm it > Dungeons > Solo: the whole run's loot for one, slower, well under your level. For classes that hold big pulls."], function() FT.ShowSub("make", "farm") end },
            { L["Farming tracked by itself"], L["Your first gather starts a session quietly; 5 idle minutes pause it, 30 end it. In You > Sessions."], function() FT.ShowSub("you", "sessions") end },
            { L["Quiet alerts"], L["A dot on the minimap button when fresh prices or a new Wolf are waiting; right-click it to load or update."], nil },
        },
        ["v0.56"] = {
            { L["Honest drops"], L["Drops lists real farms only, no world epics, ranked by steady gold an hour; rare drops apart. Dungeons go by wing."], function() FT.ShowSub("make", "farm") end },
            { L["Where to farm it"], L["Redesigned: the best way for you to get it first, then other spots with their odds, and your own loot in a line."], nil },
        },
        ["v0.55"] = {
            { L["Drops"], L["Make gold > Farm it > Drops: what mobs drop that sells - patterns, gear, rare reagents - with the mob, its level and the odds. Priciest first, or gold a kill."], function() FT.ShowSub("make", "farm") end },
            { L["Dungeons"], L["Farm it > Dungeons: which dungeon pays best, a full clear or the trash, at today's prices, split five ways. Click one: what drops in it."], function() FT.ShowSub("make", "farm") end },
        },
        ["v0.54"] = {
            { L["Calculator suggests"], L["Type a few letters of an item: pick it from the list. Buying and selling use today's price, even when your last scan is older."], function() FT.SelectTab("calc") end },
            { L["Where your items sit"], L["You's donut is a solid ring of your items; hover a slice for its numbers in the middle. Your coins sit in the middle with the total."], function() FT.ShowSub("you", "portfolio") end },
            { L["A clearer wolf"], L["A brighter logo on the minimap, and the folded tracker's buttons all one size."], nil },
        },
        ["v0.53"] = {
            { L["A new face"], L["Wolf's logo is the game's own black wolf, on the minimap button and in the header. The banner over the window is gone."], nil },
        },
        ["v0.52"] = {
            { L["Today is about you"], L["Your movers (what you own that moved) and While you were away (what sold, what came back) in place of the market's gainers and losers."], function() FT.Show("today") end },
            { L["The market's own lists"], L["Market's home: gainers or losers, and Most traded or Market Makers, each on a switch."], function() FT.Show("market") end },
            { L["Compact and lighter"], L["Wolf opens compact; Standard and Full screen are in Settings. No text ends in \"...\" at any size, and Wolf does less work in the background."], function() FT.SelectTab("settings") end },
        },
        ["v0.51"] = {
            { L["Calculator"], L["Its own page, next to You: buying or selling any amount, with or without an item, and a cheat sheet of your last sums."], function() FT.SelectTab("calc") end },
            { L["Raids and PvP"], L["Make gold is Flip it, Craft it, Farm it, Raids and PvP: the PvP kit studied like the raids, around the battleground weeks. Next week's farms are on Today's Coming up."], function() FT.ShowSub("make", "pvp") end },
            { L["How to learn it"], L["Every craftable item says where its recipe is. Sources are shorter: no chests, the world drop first for gear."], function() FT.Show("market") end },
            { L["Your best moves"], L["Now with your undercut listings and what to post tonight. The calendar's events open their page; All of it shows four weeks."], function() FT.Show("today") end },
        },
        ["v0.50"] = {
            { L["Coming up"], L["Make gold > Coming up and a calendar on Today: the Darkmoon Faire, battleground weeks, the raids, and next week's best farms, each with how sure Wolf is."], function() FT.Show("today") end },
            { L["Where everything comes from"], L["Every item's page says where it's from: the mobs, nodes, vendors, Merchant's Favor and quests, Forever's new ones too. Crafted materials say Craft it, with their timers."], function() FT.Show("market") end },
            { L["Buy/sell calculator"], L["On an item's Market section: what buying N costs up the listings, what selling N takes home after the cut, and what your N do to the price."], function() FT.Show("market") end },
            { L["Level it up, Worth learning"], L["Craft it: the cheapest way to skill up, and the recipes worth learning for your professions, with where to get them."], function() FT.SelectTab("craft") end },
            { L["Your best moves"], L["Today's three cards are one: your best asset first, then the moves, scrolling."], function() FT.Show("today") end },
        },
        ["v0.43"] = {
            { L["Search from any page"], L["The search box at the top of the window: type and Market opens with it. Wolf now always opens on Today."], function() FT.Show("today") end },
            { L["What you own, live"], L["Loot, mail, buys, crafts and gold show on Today and You as they happen, and Today says what you picked up today apart from what prices did."], function() FT.Show("today") end },
            { L["Where a recipe comes from"], L["A craft's window says if its recipe is from a trainer, a merchant (where) or a drop, and if it's on the auction house now and at what price."], function() FT.ShowSub("make", "craft") end },
        },
        ["v0.42"] = {
            { L["Simple Wolf: four tabs"], L["Today, Market, Make gold, You. Today: what you own and what the last prices did to it, your top 3, your bags, what's going up and down."], function() FT.Show("today") end },
            { L["Six verdicts"], L["BUY, SELL, HOLD, WAIT, CRAFT, FARM, one colour each everywhere. CASH OUT and HODL only with Settings > Meme mode on."], nil },
            { L["Item pages read top to bottom"], L["The verdict first, one clean chart, and beside it when it sells, the market, its price, what it makes or costs to make, where to farm it."], function() FT.Show("market") end },
            { L["Where your gold sits"], L["You > Holdings: a donut of where it is and how quickly it turns into gold. Click a slice to see just that."], function() FT.ShowSub("you", "portfolio") end },
            { L["The Wolf network"], L["Wolf users in your guild and group share the prices that changed after a scan (no /reload), what sold, farm rates and deals."], nil },
            { L["Session panel folds"], L["The - on the session panel leaves just the gold and gold an hour."], nil },
        },
        ["v0.41"] = {
            { L["When it sells: its price by the hour"], L["The hours it's cheapest (buy then) and priciest (post just before): on an item's chart, When it sells."], nil },
        },
        ["v0.40"] = {
            { L["Smarter sell or hold"], L["Wolf now reads an item's climb, the raids ahead and whether it's an endgame material: hold, sell a third, or sell into the run-up."], nil },
            { L["Best crafts"], L["What a material makes, by what one of it brings or the best sellers: from an item's chart or Where to farm."], nil },
            { L["Wowhead on the chart"], L["The chart's More button is now Wowhead: every item opens on the Market page."], nil },
        },
        ["v0.39"] = {
            { L["Where to farm"], L["Money > Raw mats: click a material for the spots for your level, the mobs you got it from and its Wowhead page."], function() FT.Show("signals"); FT.Tabs.signals.SetView("farm") end },
            { L["Farm tips in chat"], L["A raw material for your level selling well: one line in chat with where to get it (Settings > Alerts)."], nil },
            { L["Wowhead links"], L["On the item window and in the right-click menu, to WoW Forever's pages."], nil },
        },
        ["v0.38"] = {
            { L["Smarter lists"], L["Grey items and white gear stay out of the lists unless you search them; TO THE MOON needs real sales behind a move."], nil },
            { L["Faster"], L["Opening an item, the market and the watchlist take a few milliseconds now; new prices load in the background."], nil },
        },
        ["v0.36"] = {
            { L["Watchlist groups"], L["Your watchlist in groups (yours and by kind); watch an item with its materials; right-click opens the watchlist menu."], function() FT.Show("market"); FT.Tabs.market.SetFilter("fav") end },
            { L["The Wolf tab at the auction house"], L["This visit (bought, posted, against usual), your watchlist live with Buy, deals, past visits."], nil },
            { L["When it sells"], L["On an item's chart: hour by hour, the busiest time of day and the best day."], nil },
        },
        ["v0.35"] = {
            { L["The breakdown beside the chart"], L["The craft breakdown is on the item's page in every window size, and the More window is solid and tidy."], nil },
        },
        ["v0.34"] = {
            { L["The craft breakdown"], L["Click a crafted item (a flask in Futures): every material's cost and move, the profit of a craft, and whether to craft, hold or sell."], function() FT.ShowSub("make", "raid") end },
        },
        ["v0.33"] = {
            { L["The notes follow what's yours"], L["At login and /reload: your portfolio, then what moved in what you hold most and watch since last time. After a scan of yours: what moved."], nil },
        },
        ["v0.31"] = {
            { L["Wolf, with a new face"], L["The addon is now just Wolf, with its own logo. Everything of yours carries over."], nil },
        },
        ["v0.30"] = {
            { L["Mail to your bank alt"], L["What you mail to your own characters stays in your portfolio until they open the mailbox."], function() FT.Show("portfolio") end },
            { L["The new prices companion"], L["A real Windows app now: silent, starts with Windows, updates itself. Chat says when newer prices are ready to load."], function() FT.Show("settings") end },
        },
        ["v0.29"] = {
            { L["On CurseForge"], L["Search Wolf in the CurseForge app for new versions. Hourly prices: the prices companion (Windows)."], function() FT.Show("settings") end },
        },
        ["v0.28"] = {
            { L["Your faction's auction house only"], L["Blackwater, the neutral house, isn't tracked any more: its prices came too late to act on. No more AH TO AH deals."], nil },
        },
        ["v0.27"] = {
            { L["Buy the dip"], L["Futures now says BUY THE DIP when a raid consumable or its herbs fell this week with the raids ahead."], function() FT.ShowSub("make", "raid") end },
        },
        ["v0.26"] = {
            { L["Futures: what raiders will need"], L["The Radar became Futures: the consumables every class will burn, ranked, with the herbs behind them and your move on each."], function() FT.ShowSub("make", "raid") end },
        },
        ["v0.25"] = {
            { L["The wolf knows what you've got"], L["Your top 3 on the Terminal now come from what you hold, watch, can craft and gather. Hover one for why."], function() FT.Show("market") end },
            { L["Quiet, and only in chat"], L["A few lines after login and after the auction house, each once a day. No pop-ups."], nil },
        },
        ["v0.24"] = {
            { L["Smarter search"], L["Type parts of words in any order: \"thor ore\" finds Thorium Ore."], function() FT.Show("market") end },
            { L["Tidier Terminal"], L["Category, subcategory and sort live in the Filter popup now; what's set shows as chips you can clear."], function() FT.Show("market") end },
            { L["Smoother"], L["No lag while crafting; the ticker keeps its place and stops under the mouse."], nil },
        },
        ["v0.23"] = {
            { L["The classic auction house look"], L["The game's own style everywhere: stone-and-gold edges, red buttons, gold labels, the game's tabs. Prefer the dark terminal? Settings > Look."],
                function() FT.Show("settings") end },
        },
        ["v0.22"] = {
            { L["Radar"], L["A new page: what's starting to sell faster before its price moves, what a rising craft is made of, what's cooling off, and the next raid opening. It grades its own calls."],
                function() FT.ShowSub("make", "raid") end },
            { L["Snipe at the auction house"], L["The Wolf tab at the auction house is Snipe now: after a scan, what's listed under its price with how sure (Safe, Good, Gamble) and Buy, plus the items worth searching again and again."] },
            { L["A cleaner chart"], L["One smooth line with its high and low, 7D / 30D / 90D, dates as 11/25. Pro chart keeps the candles."],
                function() FT.Show("market") end },
        },
        ["v0.21"] = {
            { L["Fresh prices, by the clock"], L["The Wolf prices companion (Windows): every 15 minutes it puts the newest prices in your addon folder and tells you to /reload. Settings > About > Prices companion."],
                function() FT.Show("settings") end },
            { L["Sessions you can tidy"], L["Right-click a session to rename or delete it. Opened, each find shows its price then and now, and what the stack gained or lost since."],
                function() FT.Show("sessions") end },
        },
        ["v0.20"] = {
            { L["One price everywhere"], L["The session panel, sessions, tooltips and the Portfolio now all use the same market price (it was after the 5% cut on the panel). Always the newest of your scan, the Blizzard API and Auctionator; Shift on a tooltip says which and when."] },
            { L["A bigger session panel"], L["Scroll it with the mouse wheel, drag its corner for more rows, hover a row for what it was worth when you found it and now. What you just looted shows on top for a moment."] },
        },
        ["v0.19"] = {
            { L["A pickier engine"], L["Deals are checked like a broker would: it really sells, the price is its real one, no one is pushing or dumping it, and flipping it worked before on its own history. Each deal shows its risk and record. A cheap price on a falling market now says WAIT, not BUY."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("make") end },
            { L["Item page in three answers"], L["Market (healthy, thin, stagnant, being pushed up or dumped), Price (where it's going) and The call (what to do, how sure, its record). No more price alerts or order book."],
                function() FT.Show("market") end },
            { L["Portfolio groups and session details"], L["Holdings in Materials, Crafted, BoE gear and Other. Click a past session to see what you found, worth then and now."],
                function() FT.Show("portfolio") end },
        },
        ["v0.18"] = {
            { L["Fresher Blizzard prices"], L["New prices go out within about 15 minutes of Blizzard's own update, instead of up to a few hours later. No more \"likely out, /reload\" guesses: after a login or /reload, one line says whether you got new prices. The API chip says when yours are from."] },
        },
        ["v0.17"] = {
            { L["Smoother"], L["Loading in no longer stutters: the price data is read item by item as it's needed, the heavy work at login is spread thinner and later, and nothing heavy runs in a fight. About 15% less memory."] },
        },
        ["v0.16"] = {
            { L["Blizzard prices fixed"], L["They load now whatever the game calls your realm. The API chip and the status bar say how old they are; if they ever can't load, the chip says why (Settings > Basics > Realm type)."] },
            { L["Craft for profit, every profession"], L["Every profession's crafts, whoever knows them: sell what it makes or disenchant it, whichever pays. Pick one profession, or only what you know; your crafters' skills are on top."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("craft") end },
        },
        ["v0.15"] = {
            { L["Sessions"], L["Right-click the minimap button: Start a session. Everything you loot counts, valued at today's prices, with gold an hour on a small panel. Portfolio > Sessions keeps your runs."],
                function() FT.Show("sessions") end },
            { L["It checks itself"], L["Every day it writes down its calls and a week later grades them. Each signal shows its record (right 7 of 10); a rule that keeps being wrong switches itself off."],
                function() FT.Show("market") end },
            { L["Recap, pings, sharing"], L["A market recap at login, a line when something you own has a good day to sell, Share on any item for guild chat, To Auctionator for shopping lists, and This week on the Terminal."] },
        },
        ["v0.14"] = {
            { L["Disenchanting"], L["Gear tooltips say whether to disenchant it or sell it. Money > Make gold lists gear worth buying to disenchant, for your best enchanter's skill. Classic's odds: Forever's may differ."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("make") end },
        },
        ["v0.13"] = {
            { L["Craft for profit"], L["Money > Craft for profit: every recipe in WoW Forever whose product sells every day, by the gold it should make a day. Click one: every material, what it costs, and crafting vs buying it ready."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("craft") end },
            { L["Before you buy"], L["Make gold now says how fast it sells and what it costs you, and warns when it's more than a third of your gold. What you can't afford goes last."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("make") end },
        },
        ["v0.12"] = {
            { L["Tickers"], L["Every item has a ticker now: $THOR, $ACRY, $RUGG. The tape shows your watchlist, then what you own, then the day's movers."],
                function() FT.Show("market") end },
            { L["Today's 3 moves"], L["On the Terminal: the best thing to carry, to flip and to farm right now, with the gold each should make."],
                function() FT.Show("market"); FT.Tabs.market.ShowOverview() end },
        },
        ["v0.11"] = {
            { L["Where the prices come from"], L["Top left: AH (your last scan, Auctionator's too) and API (Blizzard's hourly prices). The lit one is what you see. Auctionator's last scan is taken at login by itself."] },
            { L["Fewer pages"], L["Terminal, Money (Make gold, Farm) and Portfolio (Holdings, Sell yours, Characters, Journal). Scanning, posting and undercuts: Auctionator does those."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("make") end },
            { L["Plain reasons"], L["Every signal says why in plain words, and how sure it is: Sure, Likely or Guess. Hover the badge for the numbers."],
                function() FT.Show("market") end },
            { L["Lighter tooltips"], L["Two lines on every item, Shift for more. Worked out once, never in combat: no slowdown in your bags."] },
        },
        ["v0.10"] = {
            { L["Bug pass"], L["Money > Sell yours and Farm Board switch properly now; the biggest movers and banners skip tiny markets and one-off prices."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("farm") end },
        },
        ["v0.9"] = {
            { L["Quiet alerts"], L["Alerts are one line in chat now, nothing to click away. Want pop-ups back? Settings > Alerts > Pop-up alerts."],
                function() FT.Show("settings") end },
        },
        ["v0.8"] = {
            { L["Signals that learn"], L["Each signal now checks what really happened before: did this item's jumps hold a week later, did its dips come back, which day it sells highest. Until an item has enough cases, it goes by its kind (all herbs, all ore...)."],
                function() FT.Show("market") end },
            { L["Long hold"], L["A button on any item's chart: you know it'll be worth more later. It says HODL until you unmark it."],
                function() FT.Show("market") end },
        },
        ["v0.7"] = {
            { L["HODL what's climbing"], L["A price that's high because it's climbed for weeks now says HODL, or SELL HALF when it's stretched. A sudden jump, or a climb that cracks, still says CASH OUT."],
                function() FT.Show("signals") end },
        },
        ["v0.6"] = {
            { L["Best use"], L["Every recipe a material goes into, all 2,300 of WoW Forever's, ranked by what one of it brings. Click a Farm Board row, or Best use on an item's chart."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("farm") end },
            { L["In the tooltip too"], L["A material's tooltip names its best use and how it compares to selling it as it is."] },
        },
        ["v0.5"] = {
            { L["TO THE MOON / RUG PULL"], L["A banner when something you own or watch jumps or crashes 30% in a day, and one for the market's biggest move."],
                function() FT.Show("market") end },
            { L["Whales and Market Makers"], L["After a Full scan: the sellers with the most gold listed (Terminal), WHALE ALERT when one seller holds most of an item you care about."],
                function() FT.Show("market") end },
            { L["APE IN"], L["The strongest buy signals now say APE IN. Turn the whole meme layer off in Settings > Alerts > Meme mode."],
                function() FT.Show("settings") end },
        },
        ["v0.4"] = {
            { L["The Money tab"], L["Carry it, Flip it, Vendor it, Sell yours, the Farm Board: one list for each way to make gold, the best move right now on top."],
                function() FT.Show("signals") end },
            { L["Farm Board"], L["Raw materials by the gold the market pays for them a day. Right-click one for a Wowhead link."],
                function() FT.Show("signals"); FT.Tabs.signals.SetView("farm") end },
            { L["Characters"], L["Portfolio > Characters: every character's gold and holdings, and when its bank was last seen. Log your bank alt in once to count it."],
                function() FT.Show("portfolio"); FT.Tabs.portfolio.SetView("chars") end },
        },
        ["v0.3"] = {
            { L["Four tabs"], L["Terminal, Money, Portfolio, Sell. Craft is off until you turn it on: Settings > General."],
                nil },
            { L["Simple view"], L["Each item shows the four numbers that matter, what to do, and one clean chart: green when it went up, red when down. Pro chart: candles and averages."],
                function() FT.Show("market") end },
        },
        ["v0.2"] = {
            { L["Where your prices come from"], L["The status bar shows Blizzard's time and your scan's: the newer one in green. Yellow means they are over two hours old."],
                nil },
            { L["One scan for both"], L["Full scan runs Auctionator's scan when it's installed, and its scans come into this addon too: no need to scan twice."],
                function() FT.Show("settings") end },
            { L["Your history counts"], L["Signals now count the days Auctionator scanned, so your old Auctionator history works from day one."],
                nil },
        },
        ["v0.1"] = {
            { L["Welcome to Wolf"], L["The auction house as a stock market: tickers, moves, what to buy and sell, and your portfolio."],
                nil },
            { L["Easier to read"], L["The game's own wide font, bigger text and window sizes up to 150%: Settings > General."],
                function() FT.Show("settings") end },
            { L["The price feed"], L["Prices of every auction house come with each update, built hourly from Blizzard's own auction data: prices before your first scan, charts for the days you didn't scan, and what really sells over a whole week."],
                function() FT.Show("market") end },
            { L["Plain English"], L["Trader terms like RSI and liquidity are swapped for plain words. Prefer the trader terms? Settings > General > Words."],
                function() FT.Show("settings") end },
        },
    }
end

-- a hotfix: what's new is that of the version it fixes, then its own lines (seen already with that version: not shown
-- again by itself)
local HOTFIX_OF = {}

-- what's new is written per minor version ("v0.1"): the hourly price-feed releases only change the last number
local function NewsKey()
    return (FT.VERSION_TEXT or ""):match("^(v%d+%.%d+)") or FT.VERSION_TEXT
end
local function ListFor(v)
    local all, list = News(), {}
    local base = HOTFIX_OF[v]
    for _, it in ipairs(base and all[base] or {}) do list[#list + 1] = it end
    for _, it in ipairs(all[v] or {}) do
        -- (Update 90) a line on the full Wolf's: not Wolf Beta's. (Update 106) a line on Wolf Beta's: not the full Wolf's
        if not (it.full and FT.LITE) and not (it.lite and not FT.LITE) then list[#list + 1] = it end
    end
    return #list > 0 and list or nil
end
N.ListFor = ListFor

local win

local function Build()
    -- at the main window's scale
    win = UI.Dialog("WolfOfBootyBayNews", 560, 300, { color = "bg0" })
    win:SetScale(FT.S.scale or 1)
    -- seen: not again for this version
    win:SetScript("OnHide", function()
        if FT.db then FT.db.newsSeen = NewsKey() end
    end)

    win.title = UI.Text(win, 16, "text")
    win.title:SetPoint("TOPLEFT", 20, -18)
    local close = UI.CloseButton(win, function() win:Hide() end, 26)
    close:SetPoint("TOPRIGHT", UI.Classic() and -6 or -10, UI.Classic() and -6 or -10)
    win.sub = UI.Text(win, 11, "dim")
    win.sub:SetPoint("TOPLEFT", win.title, "BOTTOMLEFT", 0, -4)

    win.rows = {}
    win.ok = UI.Button(win, L["Got it"], 10, 26, "primary", function() win:Hide() end)
    win.ok:FitText(36)
    win.ok:SetPoint("BOTTOMRIGHT", -20, 16)
end

local function Row(i)
    local r = win.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, win)
    r.title = UI.Text(r, 13, "accent")
    r.title:SetPoint("TOPLEFT", 0, 0)
    -- the text under the title, wrapped, leaving room for Show on the right
    r.text = UI.Wrap(UI.Text(r, 11, "muted"))
    r.text:SetPoint("TOPLEFT", r.title, "BOTTOMLEFT", 0, -3)
    r.text:SetPoint("RIGHT", -96, 0)
    r.go = UI.Button(r, L["Show"], 10, 22, "default", function()
        if r.goFn then
            win:Hide()
            r.goFn()
        end
    end)
    r.go:FitText(20)
    r.go:SetPoint("TOPRIGHT", 0, -2)
    win.rows[i] = r
    return r
end

function N.Hide()
    if win then win:Hide() end
end

-- the window for a list: { title, text, where it is (a function, or nil) }
local function ShowList(title, sub, list)
    if not win then Build() end
    local width = 560
    win:SetWidth(width)
    win.title:SetText(title)
    win.sub:SetText(sub or L["Press Show to go there."])
    local y = -64
    for i, item in ipairs(list) do
        local r = Row(i)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 20, y)
        r:SetPoint("RIGHT", win, "RIGHT", -20, 0)
        r.title:SetText(item[1])
        r.text:SetText(item[2])
        r.goFn = item[3]
        r.go:SetShown(item[3] ~= nil)
        -- as tall as its title and its text's lines
        r:SetHeight(18 + math.max(14, math.ceil(r.text:GetStringHeight())))
        r:Show()
        y = y - r:GetHeight() - 12
    end
    UI.HideFrom(win.rows, #list + 1)
    win:SetHeight(-y + 56)
    win:Show()
    win:Raise()
end

N.ShowList = ShowList

-- the window for this version (nothing new for it: nothing shown)
function N.Show()
    local list = ListFor(NewsKey())
    if not list then
        FT.Print(string.format(L["Nothing new written for %s."], FT.VERSION_NAME))
        return
    end
    ShowList(string.format(L["What's new in Wolf %s"], FT.VERSION_NAME), nil, list)
end

-- (Update 96, Jay: "I don't want to scare them off") the first time Wolf opens: what it is, a goal, the first step
function N.Welcome()
    ShowList(L["Welcome to Wolf"], L["Three things, then it's yours."], {
        { L["Wolf manages your gold like a fund manager"], L["It looks at every price and says plainly what to sell, what to buy and what to keep. You make every move; nothing happens without you."], nil },
        { L["Pick a goal"], L["Epic riding, a raid night's kit or a sum of gold: Today shows how far along you are and how long at your pace."], function() if FT.Goal then FT.Goal.Menu() end end },
        { L["Your first step: sell smart"], L["What's already in your bags, sold where it pays. No risk: just more gold from what you have."], function() FT.Show("sell") end },
    })
end

-- The main window opened: once a session, what's new for a version not seen yet - or, on a first install,
-- the tour offered
function N.OnWindow()
    if N.checked or not FT.db then return end
    N.checked = true
    if FT.freshInstall and not FT.db.tourOffered then
        FT.db.tourOffered = true
        FT.db.newsSeen = NewsKey()
        -- (Update 75) no tour any more: Today's Your first flip teaches by doing; (Update 96) three lines of welcome
        N.Welcome()
        return
    end
    if FT.db.newsSeen ~= NewsKey() then
        if ListFor(NewsKey()) and FT.db.newsSeen ~= HOTFIX_OF[NewsKey()] then
            N.Show()
        else
            FT.db.newsSeen = NewsKey()
        end
    end
end
FT.On("FT_WINDOW_OPENED", function() C_Timer.After(0.4, N.OnWindow) end)

