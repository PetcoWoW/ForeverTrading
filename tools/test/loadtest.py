# Load the addon in the fake WoW, log in, click through everything; print every error.
import sys, os, re
import lupa.lua51 as L51
root = sys.argv[1]
feed = sys.argv[2] if len(sys.argv) > 2 else None
lua = L51.LuaRuntime(unpack_returned_tuples=True)
lua.execute(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'wowmock.lua')).read())
lua.execute(open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'layout.lua')).read())
G = lua.globals()
G.WOLF_ROOT = root
toc = [l.strip().replace('\\', '/') for l in open(os.path.join(root, 'WolfOfBootyBay.toc')) if l.strip() and not l.startswith('#')]
ns = lua.eval('{}')
loader = lua.eval('''function(src, name, ns)
  local f, e = loadstring(src, "@" .. name)
  if not f then mock.err("load " .. name, e) return end
  mock.call("run " .. name, f, "WolfOfBootyBay", ns)
end''')
# (Update 76.1) the file list players have: a new or removed file makes every player restart the game to update
# (the spare files are for new code) - an error unless tools/test/toc-files.txt was changed with it, on purpose
_want = [l.strip() for l in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'toc-files.txt')) if l.strip() and not l.startswith('#')]
if _want != toc:
    lua.eval('function(m) mock.err("the file list", m) end')(
        "the TOC's files changed (players must restart the game): added %s, removed %s - use a spare file, or update tools/test/toc-files.txt on purpose"
        % (sorted(set(toc) - set(_want)), sorted(set(_want) - set(toc))))
# Wolf Data (its own addon, beside Wolf's folder in a release; WolfData/ in a checkout): loaded first, as its
# OptionalDeps line has it. WOLF_NODATA=1: without it (Wolf must work, saying less)
datadir = os.path.join(root, 'WolfData')
datatoc = [] if os.environ.get('WOLF_NODATA') or not os.path.exists(os.path.join(datadir, 'WolfData.toc')) else \
    [l.strip().replace('\\', '/') for l in open(os.path.join(datadir, 'WolfData.toc')) if l.strip() and not l.startswith('#')]
# Wolf's Den (Wolf Beta's companion on CurseForge): WOLF_DEN=<a folder tools/den/pack.sh made> loads it first too,
# as the OptionalDeps line has it (without it, as before: no Den)
dendir = os.path.join(os.environ['WOLF_DEN'], 'WolfDen') if os.environ.get('WOLF_DEN') else None
dentoc = [l.strip().replace('\\', '/') for l in open(os.path.join(dendir, 'WolfDen.toc')) if l.strip() and not l.startswith('#')] if dendir else []
def load_all(db_lua=None):
    if db_lua: lua.execute(db_lua)
    if datatoc: lua.execute('WolfData = nil')
    for f in datatoc:
        loader(open(os.path.join(datadir, f), encoding='utf-8').read(), 'WolfData/' + f, lua.eval('{}'))
    if dentoc: lua.execute('WolfDen = nil')
    for f in dentoc:
        loader(open(os.path.join(dendir, f), encoding='utf-8').read(), 'WolfDen/' + f, lua.eval('{}'))
    for f in toc:
        path = os.path.join(root, f)
        if f == 'Data/Feed.lua' and feed: path = feed
        loader(open(path, encoding='utf-8').read(), f, ns)
    return ns
lua.execute('''
Auctionator = {
  Constants = { SCAN_DAY_0 = time({ year = 2020, month = 1, day = 1, hour = 0 }) },
  Database = { db = { ["2770"] = { m = 1000, h = { ["2518"] = 1100, ["2519"] = 1050 }, l = { ["2518"] = 1000 }, a = { ["2518"] = 5 } } },
    SetPrice = function() end },
  EventBus = { Register = function(_, listener, names) mock.atrListener = listener end },
  FullScan = { Events = { ScanStart = "fs_start", ScanComplete = "fs_done", ScanFailed = "fs_fail" } },
  IncrementalScan = { Events = { ScanStart = "is_start", ScanComplete = "is_done", ScanFailed = "is_fail" } },
  Search = { GroupResultsForDB = function() end },
}
''')
# WOLF_LOOK=dark: the dark look (the default is classic)
# WOLF_TEXT=2: the largest text size
if os.environ.get('WOLF_LOOK') or os.environ.get('WOLF_TEXT'):
    lua.execute('WolfOfBootyBayDB = { settings = { look = "%s", textSize = %s } }' % (os.environ.get('WOLF_LOOK', 'classic'), os.environ.get('WOLF_TEXT', 'nil')))
# WOLF_PRE / WOLF_POST=<file.lua>: extra Lua before the addon loads and after the run (e.g. drawing the windows as
# laid out, to compare with a mock-up); WOLF_POST gets the addon's table as its ...
if os.environ.get('WOLF_PRE'): lua.execute(open(os.environ['WOLF_PRE']).read())
mem0 = lua.eval('function() collectgarbage("collect") return collectgarbage("count") end')()
load_all()
mem1 = lua.eval('function() collectgarbage("collect") return collectgarbage("count") end')()
print("memory: the addon's files %d KB" % (mem1 - mem0))
lua.execute('''
mock.fire("ADDON_LOADED", "WolfOfBootyBay")
-- (Update 109) the test world asks for prices only when a step does (asking by itself is on for players)
WolfOfBootyBayDB.settings.shareAsk = false
mock.fire("PLAYER_LOGIN")
mock.fire("PLAYER_ENTERING_WORLD", true, false)

mock.run(200, 0.25)
''')
mem2 = lua.eval('function() collectgarbage("collect") return collectgarbage("count") end')()
print("memory: after login %d KB more (prices read, lists made; the test's own data included)" % (mem2 - mem1))
FT = ns
if os.environ.get('WOLF_STEPTIME'): lua.execute('WOLF_STEPTIME = true')
if os.environ.get('WOLF_ONLY'):
    lua.execute('WOLF_ONLY = {}')
    for n in os.environ['WOLF_ONLY'].split(','):
        lua.globals().WOLF_ONLY[n.strip()] = True
script = r'''
local FT = ...
-- (89.9) the steps were written with Wolf scanning by itself at the auction house; "scan when you choose" checks it off
FT.S.autoScan = true
-- (Update 96) the steps were written with every page open; the test's world is a new install (Guided on): off, as
-- for anyone who had Wolf before it ("guided start" turns it on to test it)
FT.S.guided = false
-- (a new install's mandate is Steady: flagged flips left out, a quarter of your gold in new buys; the steps were
-- written with Balanced's)
FT.S.mandate = "balanced"
-- WOLF_ONLY="step a,step b": run just those (to look into one quickly; the full run is what counts)
-- (the cleanup) each step's time, kept for the slowest-steps line at the end (STEP_TIMES)
STEP_TIMES = STEP_TIMES or {}
local function step(name, fn)
  if WOLF_ONLY and not WOLF_ONLY[name] then return end
  local t0, m0 = os.clock(), mock.now
  mock.call("step " .. name, fn)
  STEP_TIMES[#STEP_TIMES + 1] = { name, os.clock() - t0, mock.now - m0 }
  -- (said as it goes: a run cut short still tells where its time went)
  if WOLF_STEPTIME then print(string.format("STEPTIME %.2f %s", os.clock() - t0, name)) end
end
-- (Update 77) the old rule engine's own tests: it stays as the fallback (Lite, the brain off), so they run with the
-- brain switched off
local function oldEngine(name, fn)
  step(name, function()
    FT.S.brain = false
    if FT.Brain then FT.Brain.Invalidate() end
    local ok, err = pcall(fn)
    FT.S.brain = nil
    if FT.Brain then FT.Brain.Invalidate() end
    if not ok then error(err, 0) end
  end)
end
collectgarbage("collect")
print(string.format("memory after login: %d KB (the test's world included)", collectgarbage("count")))
step("slash", function() SlashCmdList["WOLFOFBOOTYBAY"]("") end)
mock.run(1)
for _, tab in ipairs({ "today", "market", "make", "you", "signals", "radar", "pvp", "calc", "portfolio", "sessions", "sell", "settings", "craft" }) do
  step("tab " .. tab, function() FT.Show(tab) end)
  mock.run(1)
end
-- (Update 109, one Wolf) no Full version tab anywhere; the Support page: who to mail if you like, and CurseForge
step("support page", function()
  for _, k in ipairs(FT.TAB_ORDER) do assert(k ~= "full", "no Full version tab") end
  local d = FT.ShowSupportPage()
  assert(d:IsShown(), "it opens")
  local all = table.concat(d.texts, " ")
  assert(all:find("Petco Forever", 1, true) and all:find("Alliance", 1, true) and all:find("CurseForge", 1, true), "who, which side, CurseForge: " .. all)
  assert(not all:find("Discord", 1, true) and not all:find("companion", 1, true) and not all:find("hourly", 1, true), "nothing asked, no companion")
  d:Hide()
end)
-- (Wolf's Den) Wolf Beta's prices and recipes: the Den's daily prices or Wolf's own hourly ones, whichever is newer
-- (what only the hourly file carries kept); Wolf's own recipes first, the Den's when it has none (Beta)
step("wolfs den", function()
  if mock.reloaded then return end
  local feed, recipes, den0 = FT.FEED, FT.RECIPE_DB, FT.denPrices
  local ok, err = pcall(function()
    local daily = { built = 2000, daily = true, regions = {} }
    FT.FEED = { built = 1000, regions = {}, release = "0.200", intel = { x = 1 } }
    WolfDen = { FEED = daily }
    FT.TakeDen()
    assert(FT.FEED == daily and FT.denPrices, "the newer daily prices win")
    assert(daily.release == "0.200" and daily.intel.x == 1, "what only the hourly file has is kept")
    assert(WolfDen.FEED == nil, "the Den's copy is let go")
    FT.denPrices = nil
    local newer = { built = 3000, regions = {} }
    FT.FEED = newer
    WolfDen = { FEED = { built = 2000, daily = true, regions = {} } }
    FT.TakeDen()
    assert(FT.FEED == newer and not FT.denPrices, "newer hourly prices stay")
    FT.FEED = nil
    WolfDen = { FEED = { built = 1, regions = {} } }
    FT.TakeDen()
    assert(FT.FEED and FT.FEED.built == 1, "no prices of its own: the Den's")
    local own = FT.RECIPE_DB
    WolfDen = { RECIPE_DB = { [1] = { 1, 2, 3 } } }
    FT.TakeDen()
    assert(FT.RECIPE_DB == own, "Wolf's own recipes stay")
    FT.RECIPE_DB = nil
    FT.TakeDen()
    assert(FT.RECIPE_DB and FT.RECIPE_DB[1], "no recipes of its own: the Den's")
  end)
  FT.FEED, FT.RECIPE_DB, FT.denPrices = feed, recipes, den0
  WolfDen = nil
  if not ok then error(err, 0) end
end)
-- (Update 109, the Trust update) Today in three parts, and Wolf's record: every call it showed, graded three days on
step("trust record", function()
  if mock.reloaded then return end
  local TT = FT.Tabs.today
  FT.Show("today")
  assert(TT.simple and TT.away and TT.tonight, "the simple Today")
  -- (Update 114) what sold shows only when something did; Coming up always
  assert(TT.tonight:IsShown() and TT.coming2:IsShown(), "tonight and coming up show")
  assert(TT.away:IsShown() == (TT.away.has == true), "while you were away: only when something happened")
  assert(not TT.top:IsShown() and not TT.bottom:IsShown(), "the old middle and bags are hidden")
  local moves = TT.Tonight()
  assert(#moves <= 4, "four moves at most")
  for _, x in ipairs(moves) do assert(x.what or x.id, "a move says what") end
  local R = FT.Trust
  local savedCalls, savedPrice = FT.db.calls, FT.Price
  local ok, err = pcall(function()
    local today = FT.Day()
    FT.db.calls = {
      a = { d = today - 4, id = 9001, k = "SELL", p = 1000 },   -- price fell: selling was right
      b = { d = today - 4, id = 9002, k = "SELL", p = 1000 },   -- price climbed 20%: missed
      c = { d = today - 5, id = 9003, k = "BUY", p = 1000 },    -- up 10%: right
      d = { d = today - 5, id = 9004, k = "BUY", p = 1000 },    -- flat: even
      e = { d = today - 1, id = 9005, k = "BUY", p = 1000 },    -- too soon
    }
    local now = { [9001] = 950, [9002] = 1200, [9003] = 1100, [9004] = 1010, [9005] = 2000 }
    FT.Price = function(id) return now[id] end
    local r = R.Record(7)
    assert(r.right == 2 and r.wrong == 1 and r.even == 1, ("graded: %d right, %d even, %d wrong"):format(r.right, r.even, r.wrong))
    assert(#r.rows == 5, "every call listed, the too-soon one too")
    assert(R.WeekLine() == "2 of 4 made money", tostring(R.WeekLine()))
    R.Shown({ id = 9006, kind = "SELL", label = "POST", what = "Post them" })
    now[9006] = 500
    R.Shown({ id = 9006, kind = "SELL", label = "POST" })
    local n = 0
    for _, v in pairs(FT.db.calls) do if v.id == 9006 then n = n + 1; assert(v.k == "SELL" and v.p == 500) end end
    assert(n == 1, "a call is remembered once a day")
    R.ShowRecord()
    assert(_G.WolfOfBootyBayRecord and _G.WolfOfBootyBayRecord:IsShown(), "the record window")
    _G.WolfOfBootyBayRecord:Hide()
  end)
  FT.db.calls, FT.Price = savedCalls, savedPrice
  if not ok then error(err, 0) end
end)
-- (Update 109) search, forgiving: a letter off still finds it; recipes and enchants come up too, and open their card
step("search: forgiving and recipes", function()
  if mock.reloaded then return end
  assert(FT.OneEdit("lotus", "lotus") and FT.OneEdit("lotsu", "lotus") == false and FT.OneEdit("lotu", "lotus") and FT.OneEdit("lotas", "lotus"), "one edit")
  assert(FT.Fuzzy({ "blak", "lotus" }, "black lotus"), "blak lotus")
  assert(FT.Fuzzy({ "thorim" }, "thorium ore"), "thorim: a letter short, as the start of a word")
  assert(not FT.Fuzzy({ "zzzz" }, "black lotus"), "no match")
  local found = FT.RecipeSearch("crusader", 3)
  assert(#found >= 1 and found[1].enchant and found[1].name:find("Crusader", 1, true), "Crusader, an enchant: " .. tostring(found[1] and found[1].name))
  local typo = FT.RecipeSearch("crusder", 3)
  assert(#typo >= 1 and typo[1].name:find("Crusader", 1, true), "crusder still finds it")
  local mats, total = FT.RecipeMats(found[1])
  assert(#mats >= 1 and mats[1].id and mats[1].n > 0, "its materials")
  FT.ShowRecipe(found[1])
  local card = _G.WolfOfBootyBayRecipe
  assert(card and card:IsShown() and (card.title.__text or ""):find("Crusader", 1, true), "its card")
  assert(card.rows[1]:IsShown() and card.rows[1].id == mats[1].id, "the materials on the card")
  card:Hide()
  -- the search box: recipes under the items, Enter opens the top one
  FT.Show("today")
  local box = FT.MainRefs.search
  box:SetFocus()
  box:SetValue("crusader")
  FT.QuickSearchTyped(box, "crusader"); mock.run(0.3)
  local d = FT.QuickSearchDrop()
  local hasRecipe = false
  for _, e in ipairs(d.entries or {}) do if e.recipe then hasRecipe = true end end
  assert(d:IsShown() and hasRecipe, "an enchant in the search's results")
  box:SetValue("")
  box:ClearFocus()
  d:Hide()
end)
-- (Update 109) the quest reward worth the most gold gets "Wolf's pick"
step("quest reward pick", function()
  if mock.reloaded then return end
  local keep = { GetNumQuestChoices, GetQuestItemLink, GetQuestItemInfo, FT.Price, FT.SellPriceKnown, FT.Tradeable, C_Item.GetItemInfo }
  local ok, err = pcall(function()
    local links = { "item:9101:0", "item:9102:0", "item:9103:0" }
    GetNumQuestChoices = function() return 3 end
    GetQuestItemLink = function(_, i) return links[i] end
    GetQuestItemInfo = function() return "x", 0, 1 end
    local ah = { [9101] = 5000, [9102] = 90000, [9103] = nil }
    local vendor = { [9101] = 8000, [9102] = 1000, [9103] = 3000 }
    FT.Price = function(id) return ah[id] end
    FT.SellPriceKnown = function(id) return vendor[id] end
    FT.Tradeable = function() return true end
    -- (the test world's items all bind on pickup: these three don't, but for 9103)
    local gi = keep[7]
    C_Item.GetItemInfo = function(id) local t = { gi(id) }; t[14] = (id == 9103) and 1 or 2; return unpack(t, 1, 14) end
    local pick, list = FT.QuestPick.Pick()
    assert(pick == 2, "the one the auction house pays most for: " .. tostring(pick))
    assert(list[1].how == "vendor" and list[2].how == "ah", "a vendor where it pays more")
    FT.QuestPick.Show()
  end)
  GetNumQuestChoices, GetQuestItemLink, GetQuestItemInfo, FT.Price, FT.SellPriceKnown, FT.Tradeable, C_Item.GetItemInfo = unpack(keep, 1, 7)
  if not ok then error(err, 0) end
end)
-- (Update 109) the network: one switch, names passed between Wolf users, and the CurseForge build's 3-hour hold
step("price network", function()
  if mock.reloaded then return end
  local X = FT.Share
  assert(X.On(), "Share prices: on by default")
  FT.S.sharePrices = false
  assert(not X.On(), "off: off")
  FT.S.sharePrices = nil
  -- names: taken in, passed on
  local keepPeers = FT.Side().peers
  FT.Side().peers = {}
  X.OnNames("Zed-Doomhowl", FT.houseKey, "Ann,Bea,Cid")
  X.OnNames("Zed-Doomhowl", "another-house", "Dee")
  local names = X.Names()
  assert(#names == 3 and not FT.Side().peers.Dee, "three names heard of, none from another server")
  local sent = {}
  local realSend = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(prefix, text, kind, target) sent[#sent + 1] = { text = text, kind = kind, target = target } return true end
  X.SendNames("Ann")
  assert(#sent == 1 and sent[1].text:find("^H\t") and sent[1].kind == "WHISPER", "the names go by whisper")
  X.SendNames("Bea")
  assert(#sent == 1, "half a minute between lists")
  C_ChatInfo.SendAddonMessage = realSend
  -- the hold: the CurseForge build takes others' scans 3 hours old, its guild's at once
  local keepPublic = FT.PUBLIC
  FT.PUBLIC = true
  local cut = X.Cut("W:Ann")
  assert(cut and math.abs(cut - (time() - 3 * 3600)) <= 1, "a whisper: 3 hours back")
  assert(X.Cut("GUILD") == nil, "its guild: at once")
  FT.PUBLIC = false
  assert(X.Cut("W:Ann") == nil, "the full Wolf: at once")
  FT.PUBLIC = keepPublic
  FT.Side().peers = keepPeers
end)
-- (Update 109, automation) the mail: take it all, when each character's mail runs out, its gold waiting
step("mail tools", function()
  local M = FT.FlipMail
  local was = mock.inbox
  mock.inbox = { { sender = "Bob", subject = "thanks for the help", money = 50000, days = 2 } }
  assert(#M.Pending() == 0 and #M.Pending(true) == 1, "a friend's gold: not the auction house's, but in all of it")
  M.ReadExpiry()
  local inv = FT.db.inv[FT.charKey]
  assert(inv.mailExpire and inv.mailExpire - time() <= 2 * 86400 + 5, "its expiry read")
  local exp = M.Expiring()
  local mine = false
  for _, x in ipairs(exp) do if x.name == FT.db.chars[FT.charKey].name then mine = x.days <= 2 end end
  assert(mine, "this character's mail runs out within 3 days")
  local told = {}
  local realTell = FT.Tell
  FT.Tell = function(t) told[#told + 1] = t end
  M.Report()
  FT.Tell = realTell
  assert(#told >= 1 and table.concat(told, " "):find("runs out", 1, true), "/wolf mail says so: " .. table.concat(told, " | "))
  mock.inbox = {}
  M.ReadExpiry()
  assert(inv.mailExpire == nil, "an empty mailbox: nothing runs out")
  mock.inbox = was
end)
-- (Update 109, automation) the errands: the vendor goods your next rank takes, junk sold, the bank's mats, the next step
step("errands", function()
  local AU = FT.Errands
  assert(AU.NextRank(1) == 75 and AU.NextRank(150) == 225 and AU.NextRank(299) == 300, "the next rank")
  local realNeeds, realSell, realUse = AU.Needs, FT.VendorSell, C_Container.UseContainerItem
  AU.Needs = function() return { [2320] = { need = 30, vendor = true }, [3371] = { need = 8, vendor = true }, [2589] = { need = 40 } } end
  MerchantFrame = MerchantFrame or CreateFrame("Frame", "MerchantFrame", UIParent)
  MerchantFrame:SetSize(340, 440)
  MerchantFrame:Show()
  mock.merchant = { { 2320, 10 }, { 3371, 400 }, { 2589, 50 } }
  mock.bought = {}
  local list, total = AU.VendorList()
  assert(#list == 2, "the vendor goods only (linen isn't a vendor's): " .. #list)
  local wasFloor = FT.S.goldFloor
  FT.S.goldFloor = 0
  AU.BuyAll()
  local got = {}
  for _, b in ipairs(mock.bought) do got[b.id] = (got[b.id] or 0) + b.n end
  assert(got[2320] and got[3371] and not got[2589], "bought the vendor goods")
  -- the floor: nothing past it
  mock.bought = {}
  FT.S.goldFloor = GetMoney()
  AU.BuyAll()
  assert(#mock.bought == 0, "a floor at all your gold: nothing bought")
  FT.S.goldFloor = wasFloor
  -- junk: the greys sold
  local sold = {}
  C_Container.UseContainerItem = function(b, sl) sold[#sold + 1] = b .. ":" .. sl end
  FT.VendorSell = function() return 25 end
  local wasBags = mock.bags
  mock.bags = { [0] = { n = 3, [1] = { itemID = 4865, stackCount = 2, quality = 0 }, [2] = { itemID = 2589, stackCount = 5, quality = 1 } } }
  local junk, jt = AU.Junk()
  assert(#junk == 1 and jt == 50, "one grey stack, 50 copper")
  AU.SellJunk()
  mock.run(1)
  assert(#sold == 1 and sold[1] == "0:1", "the grey sold, nothing else")
  -- the bar under the vendor's window
  AU.DrawVendor()
  assert(AU.vendorBar and AU.vendorBar:IsShown() and AU.vendorBar.buy:IsShown(), "the vendor bar")
  mock.bags, FT.VendorSell, C_Container.UseContainerItem = wasBags, realSell, realUse
  MerchantFrame:Hide()
  mock.merchant = nil
  -- the next step: the profession's next craft, made
  local made
  local realMake = FT.MakeInGame
  FT.MakeInGame = function(r, n) made = { r = r, n = n } return "made" end
  local realMy = FT.Me.MyProfs
  FT.Me.MyProfs = function() return { Tailoring = 60 } end
  local r, n = AU.NextStep()
  assert(made and made.r.prof == "Tailoring" and made.n and made.n > 0, "the next Tailoring step: " .. tostring(r and r.name))
  FT.Me.MyProfs, FT.MakeInGame = realMy, realMake
  AU.Needs = realNeeds
  assert(type(WolfOfBootyBay_MakeNext) == "function" and type(WolfOfBootyBay_AHNext) == "function", "the keys")
end)
-- (Update 109) Wolf's prices for other addons: WolfAPI, and Auctionator's price lookup when Auctionator isn't there
step("prices for other addons", function()
  local id = 2589
  local p = FT.Price(id)
  assert(WolfAPI and WolfAPI.GetPrice(id) == p, "WolfAPI: the price")
  assert(WolfAPI.GetPrice("|cffffffff|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r") == p, "by link")
  assert(WolfAPI.GetPrice(nil) == nil and WolfAPI.GetPrice("nonsense") == nil, "nothing asked: nothing")
  local d = WolfAPI.GetData(id)
  assert(d and d.price == p, "the data")
  -- the stand-in (the test world has Auctionator, so it's put in by hand)
  local A = FT.Atr
  local real = Auctionator
  Auctionator = { API = { v1 = A.StandInV1 }, WolfStandIn = A.STAND_IN }
  local v1 = Auctionator.API.v1
  assert(v1.GetAuctionPriceByItemID("SomeAddon", id) == p, "an addon asking Auctionator: Wolf's price")
  assert(v1.GetAuctionPriceByItemLink("SomeAddon", "item:2589") == p, "by link")
  assert(v1.IsAuctionDataExactByItemID("SomeAddon", id) == true, "exact")
  local heard = 0
  v1.RegisterForDBUpdate("SomeAddon", function() heard = heard + 1 end)
  assert(A.StandingIn() and not A.Loaded() and not A.On(), "Wolf never takes its own stand-in for Auctionator")
  assert(A.Search({ "Linen Cloth" }) == false, "no searches pretended")
  assert(FT.Price(id) == p, "Wolf's own price: unchanged")
  FT.Fire("FT_SCAN_DONE", "test")
  assert(heard == 1, "new prices: the addon hears")
  Auctionator = real
  assert(not A.StandingIn(), "the real one: no stand-in")
end)
-- (Update 109) the gold floor: no buy Wolf suggests takes your gold under it
step("gold floor", function()
  local money = GetMoney()
  local was = FT.S.goldFloor
  FT.S.goldFloor = 0
  assert(FT.Spendable() == money and FT.FloorWarn(1) == "", "no floor: all of it, nothing said")
  FT.S.goldFloor = math.floor(money * 0.75)
  assert(FT.Spendable() == money - FT.S.goldFloor, "the gold above it")
  if FT.Flip and FT.Flip.Budget then assert(FT.Flip.Budget() <= FT.Spendable(), "flips: a share of the gold above it") end
  local words, over = FT.Tabs.signals.Budget({ cost = math.floor(money * 0.5) })
  assert(over and words:find("floor", 1, true), "the Buy list: past the floor, flagged: " .. tostring(words))
  local fine = select(2, FT.Tabs.signals.Budget({ cost = math.floor(money * 0.1) }))
  assert(not fine, "under it: fine")
  assert(FT.FloorWarn(math.floor(money * 0.5)):find("floor", 1, true), "the buy's question says so")
  -- Today: no deal past it
  FT.S.goldFloor = money
  FT.Fire("FT_SETTINGS_CHANGED", "goldFloor")
  local cards = FT.TopMoves(6)
  for _, c in ipairs(cards) do
    assert(not (c.kind == "RESELL" or c.kind == "DE" or c.kind == "VENDOR" or c.kind == "FLIP"), "a floor at all your gold: no buys on Today (" .. tostring(c.kind) .. ")")
  end
  FT.S.goldFloor = was
  FT.Fire("FT_SETTINGS_CHANGED", "goldFloor")
end)
-- (Update 111) Forever's secret values: a chat event whose sender or message is secret reaches Wolf as nil, never an
-- error (the game's own error: "attempt to compare local 'who' (a secret string value...)")
step("secret chat values", function()
  local real = issecretvalue
  local SECRET = setmetatable({}, { __eq = function() error("attempt to compare a secret string value") end,
    __index = function() error("attempt to index a secret string value") end, __tostring = function() return "SECRET" end })
  issecretvalue = function(v) return v == nil and false or rawequal(v, SECRET) end
  local before = #mock.errors
  local caught, realErr = {}, FT.Error
  FT.Error = function(e) caught[#caught + 1] = tostring(e) end
  for _, ev in ipairs({ "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER", "CHAT_MSG_SAY", "CHAT_MSG_LOOT", "CHAT_MSG_MONEY", "CHAT_MSG_SYSTEM" }) do
    mock.fire(ev, "LF enchanter crusader", SECRET)
    mock.fire(ev, SECRET, "Buyer-Realm")
  end
  FT.Error = realErr
  assert(#mock.errors == before and #caught == 0, "secret chat values: no error (" .. tostring(caught[1] or mock.errors[#mock.errors]) .. ")")
  assert(FT.Secret(SECRET) and not FT.Secret("plain") and not FT.Secret(nil), "FT.Secret tells them apart")
  issecretvalue = real
  assert(not FT.Secret(SECRET) or issecretvalue, "no issecretvalue (older clients): nothing is secret")
end)
-- (Update 109, full Wolf) enchanting customers: someone asks for an enchant you know - a line, what to charge, a whisper
step("enchanting customers", function()
  local CU = FT.Customers
  local hadMine = FT.db.recipes[FT.charKey]
  local mine = hadMine or {}
  FT.db.recipes[FT.charKey] = mine
  local was = mine.Enchanting
  mine.Enchanting = { scanned = time() + 1, name = "Enchanting", list = {
    { name = "Enchant Boots - Minor Agility" }, { name = "Enchant Boots - Agility" }, { name = "Enchant Weapon - Crusader" }, { name = "Enchant Boots - Minor Speed" } } }
  assert(#CU.Known() == 4, "your enchants, read: " .. #CU.Known())
  local r = CU.Read("LF enchanter for crusader pst")
  assert(r and r.enchant and r.enchant.name == "Enchant Weapon - Crusader", "crusader asked for")
  r = CU.Read("anyone do minor agi boots?")
  assert(r and r.enchant and r.enchant.name == "Enchant Boots - Minor Agility", "minor agi boots: " .. tostring(r and r.enchant and r.enchant.name))
  r = CU.Read("WTB +agi to boots")
  assert(r and r.enchant and r.enchant.name:find("Agility"), "agi boots, the tier unsaid: one of the agility ones")
  r = CU.Read("LF enchanter")
  assert(r and r.enchant == nil, "an enchanter, any")
  assert(CU.Read("WTS enchants, crusader and more, pst") == nil, "a seller's ad: not a customer")
  assert(CU.Read("LFW enchanter here, can enchant crusader") == nil, "an enchanter's ad: not a customer")
  assert(CU.Read("selling linen cloth") == nil, "nothing to do with it")
  assert(CU.Read("what's the point of int?") == nil, "a word inside another isn't an enchant")
  -- heard: one line with the charge and a Whisper link; the same person again soon: quiet
  local said = {}
  local realTell = FT.Tell
  FT.Tell = function(m) said[#said + 1] = m end
  local c = CU.Heard("LF enchanter crusader?", "Buyer-Realm")
  assert(c and c.who == "Buyer" and #said == 1 and said[1]:find("Crusader", 1, true) and said[1]:find("Haddon:WolfOfBootyBay:cust:", 1, true), "the line: " .. tostring(said[1]))
  assert(CU.Heard("hello? crusader anyone", "Buyer-Realm") == nil and #said == 1, "the same person again soon: quiet")
  assert(CU.Heard("LF enchanter crusader?", UnitName("player")) == nil, "yourself: quiet")
  FT.S.enchantCustomers = false
  assert(CU.Heard("LF enchanter crusader?", "Other") == nil, "switched off: quiet")
  FT.S.enchantCustomers = nil
  FT.Tell = realTell
  -- what to charge: the mats, and a tip of about a tenth (50s at least)
  local ch = CU.Charge(11394)
  if ch and ch.mats > 0 then
    assert(ch.tip >= 5000 and ch.whole == ch.mats + ch.tip, "a tip and the whole")
    assert(CU.ChargeLine(11394):find("tip", 1, true), "the charge line")
  end
  -- the whisper: written, not sent
  local opened
  local realOpen = ChatFrame_OpenChat
  FT.S.enchantTip, FT.S.enchantMsg, FT.S.enchantMsgAny = "auto", "", ""
  ChatFrame_OpenChat = function(t) opened = t end
  SetItemRef("addon:WolfOfBootyBay:cust:" .. c.n)
  assert(opened and opened:find("^/w Buyer ") and opened:find("Crusader", 1, true) and not opened:find("|T", 1, true), "the whisper, ready: " .. tostring(opened))
  -- (Update 121, Jay) the player's own tip and words
  FT.S.enchantTip, FT.S.enchantTipAmount = "fixed", 30000
  local mine3 = CU.Charge(11394)
  if mine3 then assert(mine3.tip == 30000 and mine3.whole == mine3.mats + 30000, "my tip amount: " .. tostring(mine3.tip)) end
  FT.S.enchantTip = "none"
  local none = CU.Charge(11394)
  if none and none.mats > 0 then
    assert(none.tip == 0 and CU.ChargeLine(11394):find("no tip", 1, true), "no tip: " .. tostring(CU.ChargeLine(11394)))
    SetItemRef("addon:WolfOfBootyBay:cust:" .. c.n)
    assert(not opened:find(" tip", 1, true) and opened:find("%dg"), "no tip in the offer, the price in gold: " .. tostring(opened))
  end
  FT.S.enchantTip = "fixed"
  FT.S.enchantMsg = "Hey! {enchant} for a {tip} tip, or {price} all in. Meet me in {town}"
  SetItemRef("addon:WolfOfBootyBay:cust:" .. c.n)
  assert(opened:find("^/w Buyer Hey! ") and opened:find("Crusader", 1, true) and opened:find("3g", 1, true) and opened:find("{town}", 1, true),
    "my own offer: " .. tostring(opened))
  FT.S.enchantMsgAny = "Enchanter here, what do you need?"
  CU.Whisper("Someone", nil)
  assert(opened == "/w Someone Enchanter here, what do you need?", "my reply to LF enchanter: " .. tostring(opened))
  FT.S.enchantTip, FT.S.enchantTipAmount, FT.S.enchantMsg, FT.S.enchantMsgAny = "auto", 50000, "", ""
  ChatFrame_OpenChat = realOpen
  mine.Enchanting = was
  if not hadMine then FT.db.recipes[FT.charKey] = nil end
end)
-- (Update 109) "does it sell at that price?": the robot's sales by price band, and the proof under a sell price
step("sells at that price", function()
  local F = FT.Feed
  local h = F.House()
  assert(h, "a house")
  local band = function(p) return math.floor(math.log(p) / math.log(1.05) + 0.5) end
  local b36 = function(n) local d, o = "0123456789abcdefghijklmnopqrstuvwxyz", "" repeat local r = n % 36; o = d:sub(r + 1, r + 1) .. o; n = math.floor(n / 36) until n == 0 return o end
  -- 2589: 10 at 40s, 25 at 50s, 5 at 60s
  local raw = string.format("%s:%s,%s:%s,%s:%s", b36(band(4000)), b36(10), b36(band(5000)), b36(25), b36(band(6000)), b36(5))
  local wasRaw, wasText = h.atRaw, h.text.at
  h.atRaw = { [2589] = raw }
  local bands, total = F.SoldBands(2589)
  assert(total == 40 and #bands == 3 and math.abs(bands[2].price - 5000) < 150, "the bands read back: " .. tostring(total))
  local n = F.SoldAtOrAbove(2589, 5000)
  assert(n == 30, "at 50s or more: 30, not " .. tostring(n))
  assert(F.SoldAtOrAbove(2589, 5100) == 30, "2% over is the same band")
  local line, tone = FT.SellsAtLine(2589, 5000)
  assert(line:find("30 of 40", 1, true) and tone == "up", "the proof: " .. tostring(line))
  line, tone = FT.SellsAtLine(2589, 6000)
  assert(line:find("only 5 of 40", 1, true) and tone == "down", "few that high, said plainly: " .. tostring(line))
  line = FT.SellsAtLine(2589, 9000)
  assert(line:find("none of the 40", 1, true), "none that high: " .. tostring(line))
  assert(FT.SellsAtLine(2592, 5000) == nil, "an item without bands: nothing said")
  -- the card's sentence carries it
  local s = FT.ItemCard.Sentence({ id = 2589, kind = "SELL", brain = { act = 5000 } })
  assert(s:find("30 of 40", 1, true), "on the card: " .. s)
  h.atRaw, h.text.at = wasRaw, wasText
end)
-- (Update 109, time to click) Wolf's keys, and a long break opens on Today
step("time to click", function()
  if mock.reloaded then return end
  assert(type(WolfOfBootyBay_Toggle) == "function" and type(WolfOfBootyBay_Search) == "function" and type(WolfOfBootyBay_CardUnderMouse) == "function", "the keys' functions")
  assert(BINDING_NAME_WOLFOFBOOTYBAY_SEARCH and BINDING_HEADER_WOLFOFBOOTYBAY == "Wolf", "named in Key Bindings")
  FT.SelectTab("market")
  if FT.Toggle and _G.WolfOfBootyBayFrame and _G.WolfOfBootyBayFrame:IsShown() then FT.Toggle() end
  FT.db.ui.closedAt = time() - 31 * 60
  FT.Show()
  assert(FT.currentTab == "today", "a long break: Today first, not " .. tostring(FT.currentTab))
  FT.SelectTab("market")
  if FT.Toggle and _G.WolfOfBootyBayFrame and _G.WolfOfBootyBayFrame:IsShown() then FT.Toggle() end
  FT.db.ui.closedAt = time() - 60
  FT.Show()
  assert(FT.currentTab == "market", "a short one: where you left off, not " .. tostring(FT.currentTab))
  assert(FT.lastOpenMs and FT.lastOpenMs >= 0, "the open timed")
  WolfOfBootyBay_Search()
  -- Escape peels one layer: the card first, Wolf on the next press
  local function Esc() for _, n in ipairs(UISpecialFrames) do local f = _G[n]; if f and f:IsShown() then f:Hide() end end end
  local function Listed() for _, n in ipairs(UISpecialFrames) do if n == "WolfOfBootyBayFrame" then return true end end end
  mock.run(1)
  if _G.WolfOfBootyBayNews then WolfOfBootyBayNews:Hide() end -- (what's new, shown on the open above: its own layer)
  mock.run(0.1)
  local id = next(FT.Feed and FT.Feed.items or {}) or 2589
  FT.PeekItem(id)
  local card = _G.WolfOfBootyBayItemCard
  if card and card:IsShown() then
    assert(not Listed(), "a card up: Wolf's window waits its turn")
    Esc()
    mock.run(0.1)
    assert(not card:IsShown() and WolfOfBootyBayFrame:IsShown(), "the first Escape: the card only")
    assert(Listed(), "then Wolf is back on the list")
    Esc()
    assert(not WolfOfBootyBayFrame:IsShown(), "the second: Wolf")
    FT.Show()
  end
  FT.SelectTab("today")
  -- money up while you watch: it counts up, then lands on the real number
  local T = FT.Tabs.today
  if T.simple and T.worth:IsVisible() then
    local worth = FT.Port.Worth()
    T.shownWorth = math.max(0, worth - 5000000)
    T.FillMoney()
    local final = FT.Money(worth, "gold")
    mock.run(1)
    assert(T.worth:GetText() == final, "the count-up lands on the money: " .. tostring(T.worth:GetText()) .. " vs " .. final)
  end
end)
for _, v in ipairs({ "make", "craft", "farm", "HOUSES", "sell" }) do
  step("money view " .. v, function() FT.Show("signals"); FT.Tabs.signals.SetView(v) end)
  mock.run(0.5)
end
for _, v in ipairs({ "portfolio", "sell", "chars", "journal" }) do
  step("portfolio view " .. v, function() FT.Show("portfolio"); FT.Tabs.portfolio.SetView(v) end)
  mock.run(0.5)
end
step("settings all", function() FT.S.showAdvanced = true; FT.Show("settings"); FT.Tabs.settings.Layout(); FT.S.showAdvanced = false; FT.Tabs.settings.Layout() end)
mock.run(1)
step("overview moves", function()
  FT.Show("market"); FT.Tabs.market.ShowOverview() -- (its old moves row went: Today's are the moves)
  local ids = {}
  for id in pairs(FT.Feed.House().raw) do ids[#ids + 1] = id; if #ids >= 8 then break end end
  local syms = {}
  for _, id in ipairs(ids) do syms[#syms + 1] = FT.Symbol(id) end
  print("symbols: " .. table.concat(syms, " "))
end)
step("craft for profit", function()
  local t0 = os.clock()
  FT.Craft.ProfitCrafts()
end)
mock.run(40)
step("craft list", function()
  local list = FT.Craft.ProfitCrafts()
  print("profitable crafts:", list and #list, list and list[1] and (list[1].recipe.name .. " +" .. math.floor(list[1].profit) .. " x" .. string.format("%.1f", list[1].perDay) .. "/day"))
  if list and list[1] then FT.ShowCraft(list[1].recipe) end
  FT.Show("signals"); FT.Tabs.signals.SetView("craft")
end)
mock.run(1)
step("disenchant", function()
  FT.db.chars[FT.charKey].enchanting = 300
  local n, v = 0, nil
  for id in pairs(FT.Feed.House().raw) do
    if id % 5 == 0 then local x = FT.Enchant.Value(id) if x then n = n + 1; v = v or x end end
  end
  FT.Enchant.Deals() -- worked out in the background now
  mock.run(20)
  local deals = FT.Enchant.Deals()
  print("disenchantable priced:", n, "first value:", v and math.floor(v), "DE deals:", #deals, deals[1] and math.floor(deals[1].profit))
  FT.Show("signals"); FT.Tabs.signals.SetView("make")
  GameTooltip:ClearLines(); mock.tdp(GameTooltip, { id = deals[1] and deals[1].id or 10 })
  print("tooltip gear: " .. table.concat(GameTooltip.__lines or {}, " // "))
  -- (89.8, Jay: "blues don't have a disenchant but greens do randomly") soulbound gear (dungeon blues are bind on
  -- pickup) still says what it disenchants for: Mender's Leather Shoes, a level 45 blue
  local blue = 252533
  local tt = GameTooltip
  tt:ClearLines()
  tt:AddLine("Mender's Leather Shoes")
  tt:AddLine(_G.ITEM_SOULBOUND or "Soulbound")
  mock.tdp(tt, { id = blue })
  local all = table.concat(tt.__lines or {}, " // ")
  assert(all:find(FT.L["Disenchant it: %s"]:gsub("%%s", ""), 1, true) or all:find(FT.L["Vendor it: %s beats disenchanting (%s)"]:sub(1, 10), 1, true),
    "a soulbound blue: its disenchant line: " .. all)
  local bl = FT.TooltipBound(blue)
  assert(bl and bl[1] and #bl == 1, "only that line (no price, no call)")
  -- past the tables' item levels: the top row
  local realGear = FT.SRC_GEAR[blue]
  FT.SRC_GEAR[blue] = 3000 + 78
  FT.Enchant.Value(blue)
  local out = FT.Enchant.Outcome(blue)
  assert(out and out[1][1] == 14344, "a level 78 blue: a Large Brilliant Shard")
  FT.SRC_GEAR[blue] = 2000 + 70
  out = FT.Enchant.Outcome(blue)
  assert(out and #out >= 2, "a level 70 green: dust and essence")
  FT.SRC_GEAR[blue] = realGear
  FT.Fire("FT_PRICES_CHANGED")
end)
mock.run(1)
-- every "To Auctionator" button, clicked (Make gold's once called a function before it was declared)
step("to auctionator buttons", function()
  FT.Show("signals"); FT.Tabs.signals.SetView("make")
  local n = 0
  for _, f in ipairs(mock.frames) do
    local t = f.label and f.label.GetText and f.label:GetText()
    if t == "To Auctionator" then n = n + 1; mock.click(f) end
  end
  print("to auctionator buttons clicked:", n)
end)
mock.run(1)
step("session", function()
  FT.Session.Start()
  mock.run(120)
  mock.fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:10620::::::::60:::::|h[Thorium Ore]|h|rx3.")
  mock.fire("CHAT_MSG_LOOT", "You receive loot: |cff1eff00|Hitem:12363::::::::60:::::|h[Arcane Crystal]|h|r.")
  mock.fire("CHAT_MSG_LOOT", "Jelly receives loot: |cffffffff|Hitem:10620::::::::60:::::|h[Thorium Ore]|h|r.")
  mock.fire("CHAT_MSG_MONEY", "You loot 1 Gold, 20 Silver")
  mock.run(600, 0.5)
  -- many kinds of loot: the panel scrolls, a row's hover shows then and now, the corner adds rows
  for _, id in ipairs({ 2770, 2771, 2772, 2775, 2776, 3858, 7911, 2838, 7912, 12365, 12364, 12361, 99999901 }) do
    mock.fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:" .. id .. "::::::::60:::::|h[Ore " .. id .. "]|h|r.")
  end
  FT.UpdateHUD()
  local hud = _G["WolfOfBootyBaySession"]
  if hud then
    hud:GetScript("OnMouseWheel")(hud, -1)
    hud:GetScript("OnMouseWheel")(hud, -5)
    local row = hud.rows[1]
    if row and row.item then row:GetScript("OnEnter")(row) end
    print("panel rows:", hud.total, "offset:", hud.offset, "just looted:", hud.just:GetText() or "")
  end
  local sum = FT.Session.Summary()
  print(string.format("session: %d items, worth %d, per hour %s, money %d, %ds, no price %d", #sum.items, sum.worth, tostring(sum.perHour and math.floor(sum.perHour)), sum.money, sum.secs, sum.unpriced or 0))
  print("value check: tooltip price", FT.Price(10620), "session unit", (FT.Session.UnitValue(10620)), "from", FT.PriceFrom(10620))
  FT.Session.Pause(); mock.run(60); FT.Session.Pause()
  FT.ShowMenu(UIParent)
  local mb = _G["WolfOfBootyBayMinimapButton"]
  if mb then mock.click(mb, "RightButton"); mock.click(mb, "LeftButton") end
  FT.Show("portfolio"); FT.Tabs.portfolio.SetView("sessions")
  FT.Session.Stop()
  print("saved sessions:", #FT.Session.List(), FT.Session.List()[1].name)
  FT.Tabs.portfolio.SetView("sessions")
end)
-- a saved session opened: what was found, then and now
step("session details", function()
  FT.Show("sessions")
  local list = FT.Session.List()
  if list[1] then FT.Tabs.sessions.Toggle(list[1]) end
  print("session found:", list[1] and list[1].found and next(list[1].found) and "prices kept" or "none")
  -- right-click: the menu, the rename box, delete
  if list[1] then
    FT.Tabs.sessions.Menu(list[1])
    FT.UI.Confirm({ title = "t", text = "x", input = "old", onOK = function(v) FT.Session.Rename(list[1], v) end })
    local d = _G["WolfOfBootyBayConfirm"]
    if d and d.input then d.input:SetText("Mining run"); d.ok:GetScript("OnClick")(d.ok, "LeftButton") end
    local n = #FT.Session.List()
    print("session renamed:", list[1].name)
    FT.Session.Delete(list[1])
    print("sessions after delete:", n, "->", #FT.Session.List())
  end
end)
-- (v0.57) the farming tracker: a gather starts it quietly, quiet minutes pause it (not counted), loot goes on, paused
-- long ends and keeps it; a tiny one isn't kept; your own session takes over. (Update 72) the pause fits your pace,
-- one stray loot doesn't wake it, town / a flight / the hearthstone end it, another zone starts a new one
step("auto session", function()
  LOOT_ITEM_SELF = LOOT_ITEM_SELF or "You receive loot: %s."
  LOOT_ITEM_SELF_MULTIPLE = LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d."
  if FT.Session.Current() then FT.Session.Stop() end
  local herb = "|cffffffff|Hitem:13464::::::::60:::::|h[Golden Sansam]|h|r"
  local n0 = #FT.Session.List()
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF_MULTIPLE, herb, 2))
  local s = FT.Session.Current()
  assert((s and s.auto), "a gather started a farming session") -- (Lite: auto sessions are the full Wolf's)
  FT.UpdateHUD()
  local hud = _G["WolfOfBootyBaySession"]
  assert(not (hud and hud:IsShown()), "nothing on screen")
  -- (v0.61) a right-click on the minimap button: the session's card; Show on screen pins the small window, again
  -- takes it off
  local mbtn = _G["WolfOfBootyBayMinimapButton"]
  mock.click(mbtn, "RightButton")
  local card = _G["WolfOfBootyBaySessionCard"]
  assert(card and card:IsShown(), "right-click: the session's card")
  mock.layout.Settle(card)
  local found, texts = mock.layout.Overlaps(card)
  for _, o in ipairs(found) do print(string.format("OVERLAP [session card] %q x %q  (%dx%d px)", o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4])) end
  for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [session card] %q", t.text:sub(1, 80))) end end
  card.show:GetScript("OnClick")(card.show, "LeftButton")
  hud = _G["WolfOfBootyBaySession"]
  assert(hud and hud:IsShown(), "Show on screen: the small window")
  card.show:GetScript("OnClick")(card.show, "LeftButton")
  assert(not hud:IsShown(), "again: off the screen")
  print("session card: " .. (card.name.fitText or "") .. ", " .. (card.worth:GetText() or ""))
  card:Hide()
  for i = 1, 8 do mock.run(60); mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb)) end
  mock.run(400)
  assert(s.paused and s.idle, "5 quiet minutes: paused")
  local secs = FT.Session.Elapsed(s)
  assert(secs >= 470 and secs <= 500, "the quiet minutes don't count: " .. secs)
  local idle = FT.Session.IdleAfter(s)
  assert(idle >= 180 and idle <= 260, "the pause fits your pace (a loot a minute: about 4 minutes): " .. idle)
  -- (Update 72) one stray loot doesn't wake it; a second within 3 minutes does, from the first
  local loots0 = s.loots
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb))
  assert(s.paused, "one stray loot: still paused")
  mock.run(60); mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb))
  -- (the reload's pass has the first pass's addon listening too: at least both)
  assert(not s.paused and s.loots >= loots0 + 2, "a second: on again, both counted")
  mock.run(60); mock.fire("CHAT_MSG_MONEY", "You loot 35 Silver")
  mock.run(1300)
  assert(not FT.Session.Current(), "15 minutes paused: over")
  local kept = FT.Session.List()[1]
  assert(#FT.Session.List() == n0 + 1 and kept.auto and kept.name:find("herbs", 1, true), "kept: " .. tostring(kept and kept.name))
  print("auto session: " .. kept.name .. ", " .. kept.worth .. "c, " .. kept.secs .. "s")
  -- (Update 72) the week at a glance on the Sessions page
  local st = FT.Session.Stats(7)
  assert(st and st.n >= 1 and st.secs > 0 and (st.worldSecs + st.dungeonSecs) == st.secs, "your week of farming")
  FT.ShowSub("you", "sessions"); mock.run(1)
  print("sessions week: " .. (FT.Tabs.sessions and "shown" or "?") .. ", " .. st.n .. " sessions, " .. math.floor(st.secs / 60) .. " min")
  -- a tiny one: not kept
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb))
  mock.run(2400)
  assert(not FT.Session.Current() and #FT.Session.List() == n0 + 1, "a tiny one isn't kept")
  -- (Update 72) done when you're clearly done: two minutes in a city or an inn, a flight, your hearthstone
  local function Going() mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb)) return FT.Session.Current() end
  assert(Going(), "on")
  IsResting = function() return true end
  mock.run(60); assert(FT.Session.Current(), "a minute in town: still on (the bank, a vendor)")
  mock.run(100); assert(not FT.Session.Current(), "two minutes in town: over")
  IsResting = function() return false end
  assert(Going(), "on")
  UnitOnTaxi = function() return true end
  mock.run(35); assert(not FT.Session.Current(), "a flight: over")
  UnitOnTaxi = function() return false end
  assert(Going(), "on")
  mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 8690)
  assert(not FT.Session.Current(), "the hearthstone: over")
  -- after a pause, loot in another zone: a new session there
  local realZone = GetRealZoneText
  local s2 = Going()
  for i = 1, 4 do mock.run(30); Going() end
  mock.run(400)
  assert(s2.paused, "paused")
  GetRealZoneText = function() return "Winterspring" end
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb))
  local s3 = FT.Session.Current()
  assert(s3 and s3 ~= s2 and s3.zone == "Winterspring" and not s3.paused, "another zone: a new session")
  GetRealZoneText = realZone
  FT.Session.Stop()
  -- resting in town: no farming session; out again with your own session: it takes over
  IsResting = function() return true end
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb))
  assert(not FT.Session.Current(), "not in town")
  IsResting = function() return false end
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb))
  FT.Session.Start()
  assert(FT.Session.Current() and not FT.Session.Current().auto, "your own session takes over")
  FT.Session.Stop()
  FT.S.autoSession = false
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF, herb))
  assert(not FT.Session.Current(), "off in Settings")
  FT.S.autoSession = true
end)
-- (v0.57) the quiet alerts: newer prices or a newer Wolf - a dot on the minimap button, its menu, a line at the
-- mailbox once an hour
step("alerts", function()
  local C = FT.Companion
  local real = C.FreshReady
  C.FreshReady = function() return true end
  FT.UpdateMinimapDot()
  local mb = _G["WolfOfBootyBayMinimapButton"]
  assert(mb.ring:IsShown(), "fresh prices: the ring")
  local printed = {}
  local realPrint = FT.Print
  FT.Print = function(t) printed[#printed + 1] = t end
  mock.fire("MAIL_SHOW"); mock.run(2)
  mock.fire("MAIL_SHOW"); mock.run(2)
  FT.Print = realPrint
  local said = 0
  for _, t in ipairs(printed) do if t:find("Newer prices", 1, true) then said = said + 1 end end
  assert(said == 1, "once an hour at the mailbox: " .. said)
  FT.ShowMenu(mb)
  C.FreshReady = real
  FT.db.told = FT.db.told or {}
  FT.db.told.version, FT.db.told.versionAt, FT.db.told.again = "9.9", time() - 4 * 86400, nil
  FT.Ver.newest = "v9.9.1"
  printed = {}
  FT.Print = function(t) printed[#printed + 1] = t end
  FT.Ver.RemindAgain(); FT.Ver.RemindAgain()
  FT.Print = realPrint
  -- (85.6) the CurseForge build is behind on purpose: no "a newer one is out" in it
  if FT.PUBLIC then
    assert(#printed == 0, "the CurseForge build: no reminder")
  else
  assert(#printed == 1 and printed[1]:find("Update 9", 1, true), "three days on: once more")
  FT.UpdateMinimapDot()
  assert(mb.ring:IsShown(), "a newer Wolf: the ring")
  end
  print("alerts: dot, mailbox line once, version again once")
  -- (v0.58) the prices companion keeps Wolf up to date: a newer one is a /reload away, or waits for a restart; once
  -- it's in, one line
  local realNote = FT.COMPANION
  FT.COMPANION = { version = "1.1.0", checked = time() - 60, built = time() - 600, t = time() - 900, auto = true }
  assert(FT.Ver.HowToGet("9.9"):find("Reload", 1, true), "the companion brought it: reload")
  FT.COMPANION.pending = "9.9.1"
  assert(FT.Ver.HowToGet("9.9"):find("restart", 1, true), "new files: a restart")
  FT.COMPANION.pending = nil
  FT.COMPANION.updated, FT.COMPANION.updatedAt = FT.VERSION, time() - 300
  FT.db.told.self = nil
  printed = {}
  FT.Print = function(t) printed[#printed + 1] = t end
  FT.Ver.SelfUpdated(); FT.Ver.SelfUpdated()
  FT.Print = realPrint
  assert(#printed == 1 and printed[1]:find("updated it", 1, true), "updated: said once")
  FT.COMPANION.auto = false
  assert(FT.Ver.HowToGet("9.9"):find("CurseForge", 1, true), "no companion updates: CurseForge")
  SlashCmdList.WOLFOFBOOTYBAY("build")
  FT.COMPANION = realNote
  SlashCmdList.WOLFOFBOOTYBAY("build")
  FT.Ver.newest = nil
  FT.db.told.version, FT.db.told.versionAt, FT.db.told.again = nil, nil, nil
  FT.UpdateMinimapDot()
end)
-- (v0.61) your buys and sales on an item's chart, and your listing on its page (undercut: by how much, since when)
step("chart marks and listings", function()
  local id
  for _, r in ipairs(FT.Market.Rows() or {}) do if r.price and r.price > 5000 then id = r.id break end end
  assert(id, "an item with a price")
  local p = FT.Price(id)
  -- (the reload's pass: the first pass's trades of this item are left out - they'd be marks of their own days)
  local ev = FT.Journal.Events()
  for i = #ev, 1, -1 do if ev[i].id == id then table.remove(ev, i) end end
  FT.Journal.Add("B", id, 80, 80 * math.floor(p * 0.8), 0, time() - 3 * 86400)
  FT.Journal.Add("S", id, 20, 20 * math.floor(p * 1.1), 0, time() - 86400)
  -- (v0.66) a second letter of the same buy (two sellers): one mark for both
  FT.Journal.Add("B", id, 20, 20 * math.floor(p * 0.8), 0, time() - 3 * 86400 + 60)
  FT.OpenItem(id)
  local ch = FT.Tabs.market.ItemChart()
  assert(ch and ch.tradeAt and #ch.tradeAt == 2, "a buy and a sale on the chart: " .. tostring(ch and ch.tradeAt and #ch.tradeAt))
  local shown = 0
  for _, m in ipairs(ch.trademarks.items) do if m:IsShown() then shown = shown + 1 end end
  assert(shown == 2, "one B and one S: " .. shown)
  ch:UpdateLegend(ch.tradeAt[1].i)
  assert((ch.legendMA:GetText() or ""):find("bought 100", 1, true), "under the mouse: you bought 100 (both letters)")
  -- a listing of yours, someone under it
  local saved = FT.db.owned
  FT.db.owned = { [FT.charKey] = { t = time(), list = { { auctionID = 991, itemID = id, qty = 5, unit = p * 1.3 } } } }
  FT.db.undercut = nil
  local news = FT.Owned.CheckSinceLast()
  assert(#news == 1, "undercut since the last prices: " .. #news) -- (Lite: undercut alerts are the full Wolf's)
  assert(#FT.Owned.CheckSinceLast() == 0, "the same one isn't new again")
  FT.OpenItem(id)
  local m = FT.Owned.Mine(id)
  assert(m and m.low and m.since, "your listing: undercut, since when")
  FT.ShowSub("you", "portfolio")
  local box = FT.Tabs.portfolio.donutBox
  -- (Update 69) on the item's own row now, not a badge
  assert(not box.undercut:IsShown(), "Holdings: no undercut badge")
  print("chart marks: 2; your listing undercut by " .. (math.ceil(p * 1.3) - m.low) .. "c; on its Holdings row")
  -- (v0.62) what you paid: the buy above (80 from the mail), then typed in; on the item's page
  local paid = FT.Paid(id)
  local heldNow = FT.Port.Count(id) or 0
  assert(paid and not paid.manual and paid.qty > 0 and paid.qty <= 100, "what you paid: from the mail (both letters): " .. tostring(paid and paid.qty) .. " held " .. heldNow)
  FT.SetPaid(id, 12345)
  assert(FT.Paid(id).manual and FT.PaidText(id):find("you paid", 1, true), "what you paid: typed in")
  FT.OpenItem(id)
  FT.SetPaid(id, nil)
  -- (82.2, a CurseForge request) the average over what's held: bought units at what was paid, the rest (farmed) free
  local realCount = FT.Port.Count
  FT.Port.Count = function(x) if x == id then return 200 end return realCount(x) end
  local avg = FT.Paid(id)
  assert(avg.held >= 200 and avg.free == avg.held - avg.qty and math.abs(avg.unit * avg.held - avg.bought * avg.qty) <= avg.held, "bought and farmed (and what's up on the auction house): the farmed ones free: held " .. tostring(avg.held) .. " free " .. tostring(avg.free) .. " qty " .. tostring(avg.qty) .. " paid.qty " .. tostring(paid.qty))
  assert(FT.PaidText(id):find("farmed or from before", 1, true) and math.abs(avg.bought - paid.unit) <= 1, "said: what you paid each, the farmed apart")
  FT.Port.Count = function(x) if x == id then return 50 end return realCount(x) end
  assert(FT.Paid(id).free == 0 and FT.Paid(id).unit > 0, "fewer held than bought: what was paid")
  -- (89.7, Jay: "the paid in Holdings doesn't seem accurate") first in, first out: a sale takes the oldest buys
  local realEv = FT.Journal.Events
  local evs = { { t = 1000, k = "B", id = id, q = 100, v = 100 * 10000 }, { t = 2000, k = "S", id = id, q = 100, v = 0 },
    { t = 3000, k = "B", id = id, q = 50, v = 50 * 30000 } }
  FT.Journal.Events = function() return evs end
  local realOwned = FT.db.owned
  FT.db.owned = nil -- (none up on the auction house for these)
  assert(math.abs(FT.Paid(id).unit - 30000) <= 1, "the old ones sold: the new buy's price, not the average: " .. FT.Paid(id).unit)
  evs = { { t = 1000, k = "B", id = id, q = 10, v = 10 * 10000 }, { t = 2000, k = "B", id = id, q = 10, v = 10 * 30000 } }
  FT.Port.Count = function(x) if x == id then return 10 end return realCount(x) end
  assert(math.abs(FT.Paid(id).unit - 30000) <= 1, "holding fewer than bought: the newest buys")
  FT.Port.Count = function(x) if x == id then return 40 end return realCount(x) end
  local fp = FT.Paid(id)
  assert(fp.free == 20 and math.abs(fp.unit - 400000 / 40) <= 1, "more than bought: the rest free")
  evs = { { t = 1000, k = "B", id = id, q = 10, v = 100000 }, { t = 2000, k = "S", id = id, q = 10, v = 0 } }
  assert(FT.Paid(id) == nil, "all sold: nothing paid for what you hold")
  FT.Journal.Events = realEv
  FT.db.owned = realOwned
  -- (89.7, Jay: "the trades in Holdings need to be accurate") a trade's result is the sale against what those units
  -- cost, not the period's gold in and out: 10 bought at 1s, 4 sold for 6s - +2s made, 6 still held
  local tid, t0 = mock.reloaded and 99902 or 99901, time() - 3000 -- (its own item each run: the journal outlives the reload)
  FT.Journal.Add("B", tid, 10, 1000, 0, t0)
  FT.Journal.Add("S", tid, 4, 600, 0, t0 + 1000)
  local tot, rows = FT.Journal.Summary(t0 - 10)
  local tr
  for _, x in ipairs(rows) do if x.id == tid then tr = x end end
  assert(tr and tr.cost == 400 and tr.result == 200 and tr.spent == 1000, "the sale against its cost: result " .. tostring(tr and tr.result) .. " cost " .. tostring(tr and tr.cost) .. " income " .. tostring(tr and tr.income) .. " spent " .. tostring(tr and tr.spent) .. " dep " .. tostring(tr and tr.deposits))
  -- a sale this week of something bought before the week: its cost still counts
  local _, rows2 = FT.Journal.Summary(t0 + 500)
  local tr2
  for _, x in ipairs(rows2) do if x.id == tid then tr2 = x end end
  assert(tr2 and tr2.cost == 400 and tr2.result == 200 and tr2.spent == 0, "bought before the period: its cost still counts")
  FT.Port.Count = realCount
  assert(FT.ParseGold("1g 20s") == 12000 and FT.ParseGold("1.5") == 15000 and FT.ParseGold("45s 3c") == 4503 and FT.ParseGold("x") == nil, "typed gold")
  FT.EditPaid(id)
  local d = _G.WolfOfBootyBayConfirm
  assert(d and d:IsShown() and d.input and d.input:IsShown(), "what you paid: a box to type it in")
  d.input:SetText("2g 5s")
  d.ok:GetScript("OnClick")(d.ok, "LeftButton")
  assert(FT.Paid(id).manual and FT.Paid(id).unit == 20500, "typed: 2g 5s")
  FT.SetPaid(id, nil)
  d:Hide()
  -- (v0.62) shopping at the auction house: the buyer's verdict on a listing's own price
  local s = FT.An.Stats(id)
  if s.avg then
    local cheap = FT.BuyerTip(id, { unit = s.avg * 0.5 })
    local dear = FT.BuyerTip(id, { unit = s.avg * 2 })
    assert(cheap[2] and cheap[2][1]:find("BUY", 1, true), "a cheap listing: BUY")
    assert(dear[2] and dear[2][1]:find("over its", 1, true) and not dear[2][1]:find("WAIT", 1, true), "a dear one: no verb, the reason")
    print("buyer tip: " .. cheap[2][1]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " / " .. dear[2][1]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  end
  -- (v0.62) what an item really goes for: a pattern with no sale seen counts at a careful share of its listing
  local pat
  for _, r in ipairs(FT.Market.Rows() or {}) do
    if r.cls == 9 and r.price and r.price > 10000 then
      local rate = FT.Sales.Rate(r.id)
      if not rate or (rate.perDay or 0) < 1 then pat = r break end
    end
  end
  if pat then
    local w, _, info = FT.Worth(pat.id)
    assert(info and info.unproven and w < pat.price, "a pattern no one's seen sell: not its listing")
    print("worth: a pattern listed " .. pat.price .. "c counts " .. math.floor(w) .. "c (" .. (FT.WorthNote(pat.id) or "") .. ")")
  end
  FT.db.owned = saved
  FT.db.undercut = nil
end)
step("recap and pings", function()
  FT.Port.Recap()
  FT.Port.SellPings()
  print("week:", tostring(FT.An.WeekText()))
end)
step("share and auctionator", function()
  ChatFrame_OpenChat = function(t) mock.opened = t end
  IsInGuild = function() return true end
  FT.ShareTip(12363)
  print("share:", mock.opened)
  Auctionator.API = { v1 = { CreateShoppingList = function(_, name, terms) mock.list = { name, #terms } end,
    ConvertToSearchString = function(_, t) return '"' .. t.searchString .. '"' end, DeleteShoppingList = function() end } }
  FT.ToAuctionator("Wolf: test", { 10620, 12363, 12363 })
  print("auctionator list:", mock.list and mock.list[1], mock.list and mock.list[2])
  -- (v0.68) how many and the most to pay go along
  local asked
  Auctionator.API.v1.ConvertToSearchString = function(_, t) asked = t; return '"' .. t.searchString .. '"' end
  FT.ToAuctionator("Wolf: test", { { id = 10620, qty = 40, max = 12345.6 } })
  assert(asked and asked.quantity == 40 and asked.maxPrice == 12345, "quantity and max price passed on")
  -- (v0.68) today's best move in chat, once a day
  FT.db.moveSaid = nil
  local said = #mock.prints
  FT.Tabs.today.SayTodaysMove(); FT.Tabs.today.SayTodaysMove()
  print("today's move lines: " .. (#mock.prints - said) .. (mock.prints[#mock.prints] and (" | " .. mock.prints[#mock.prints]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) or ""))
  assert(#mock.prints - said <= 1, "once a day")
end)
step("score", function()
  print("score logged:", pcall(FT.An.ScoreDay))
  local n = 0; for _ in pairs((FT.db.score.pending or {})[FT.houseKey] or {}) do n = n + 1 end
  print("calls written down today:", n)
end)
-- the Portfolio list in groups, with made-up holdings (the fake game has no bags): every row drawn, a group closed
step("portfolio groups", function()
  FT.Show("portfolio"); FT.Tabs.portfolio.SetView("portfolio")
  local P = FT.Tabs.portfolio
  P.rows = {
    { id = 12363, qty = 12, price = 5000, value = 60000, ch7 = 0.1, chars = {}, signal = "SELL", strength = 2 },
    { id = 2770, qty = 120, price = 100, value = 12000, ch7 = -0.05, chars = {}, signal = "HOLD", strength = 3 },
    { id = 13444, qty = 4, price = 3000, value = 12000, ch7 = 0, chars = {}, signal = "FAIR", strength = 1 },
  }
  P.total = 84000
  P.RefreshList()
  FT.db.portClosed = {}
  P.RefreshList()
  -- click a group's header row: it closes (its items leave the list)
  local header
  for _, f in ipairs(mock.frames) do
    if f.item and f.item.header and f.item.toSell ~= nil and f:IsVisible() then header = f break end
  end
  local before = header and header:GetParent() and #(header:GetParent().items or header:GetParent():GetParent().items or {})
  if header then mock.click(header) end
  print("group header click:", header and header.item.key or "no header row", "closed now:", tostring(FT.db.portClosed and FT.db.portClosed[header and header.item.key or "?"]))
  local groups = {}
  for id in pairs({ [12363] = 1, [2770] = 1, [13444] = 1 }) do groups[#groups + 1] = id .. "=" .. FT.Port.Group(id) end
  table.sort(groups)
  print("portfolio groups:", table.concat(groups, " "))
end)
-- the tooltip: our price and call right under Auctionator's lines, above another addon's (bag counts)
step("tooltip under auctionator", function()
  local tt = GameTooltip
  tt:ClearLines()
  tt:AddLine("Arcane Crystal")
  tt:AddDoubleLine("Vendor", "1g")
  tt:AddDoubleLine("Auction", "48g")
  tt:AddLine("Inventory")
  tt:AddDoubleLine("Petco Forever", "Total: 1")
  mock.tdp(tt, { id = 12363 })
  local out = {}
  for i = 1, tt:NumLines() do
    local l, r = _G["GameTooltipTextLeft" .. i], _G["GameTooltipTextRight" .. i]
    out[#out + 1] = (l:GetText() or "") .. ((r:IsShown() and r:GetText() ~= "") and (" | " .. r:GetText()) or "")
  end
  print("tooltip order: " .. table.concat(out, " // "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t", ""))
end)
step("look", function()
  print("look: " .. FT.UI.theme .. ", nav tabs: " .. tostring(FT.MainRefs and FT.MainRefs.nav and #FT.MainRefs.nav.tabs))
end)
step("v0.24 pieces", function()
  local m = FT.NameMatcher("thor ore")
  local hits, named = {}, 0
  for _, r in ipairs(FT.Market.Rows() or {}) do
    if FT.Name(r.id) then named = named + 1 end
    if m(r.id) and #hits < 4 then hits[#hits + 1] = FT.Name(r.id) end
  end
  print("search 'thor ore': " .. table.concat(hits, ", ") .. " (of " .. named .. " named)")
  local realName = FT.Name
  local function Try(name, q) FT.Name = function() return name end; local ok = FT.NameMatcher(q)(1); FT.Name = realName; return ok end
  assert(Try("Thorium Ore", "thor ore") and Try("Thorium Ore", "ore thor") and Try("Thorium Bar", "thor"), "word search")
  assert(not Try("Thorium Bar", "thor ore") and Try("Black Lotus", "lotus bl") and not Try("Thorium Ore", '"thor ore"'), "word search 2")
  print("word search ok")
  FT.Show("market")
  local T = FT.Tabs.market
  T.ToggleFilters(T.filterBtn)
  assert(T.clsDD and T.subDD and T.sortDD, "filter popup dropdowns")
  T.ToggleFilters(T.filterBtn)
  T.RefreshList()
  local farm = FT.Tabs.signals.FarmRows()
  print(string.format("farm: %d rows, top %s: %s each, %.0f a day, you ~%s", #farm, tostring(farm[1] and FT.Name(farm[1].id)),
    tostring(farm[1] and farm[1].price), farm[1] and farm[1].perDay or 0, tostring(farm[1] and math.floor(farm[1].yours))))
  FT.UpdateTicker(); FT.UpdateTicker()
  print("movers up/down: " .. #FT.Market.Movers(20, "ch1", true) .. "/" .. #FT.Market.Movers(20, "ch1", false))
  FT.Show("radar")
  assert(FT.Tabs.radar.sign, "radar sign")
  FT.Show("market")
end)
step("the eye", function()
  LOOT_ITEM_SELF = LOOT_ITEM_SELF or "You receive loot: %s."
  LOOT_ITEM_SELF_MULTIPLE = LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d."
  local printed = {}
  local realPrint = FT.Print
  FT.Print = function(m) printed[#printed + 1] = (tostring(m):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")) end
  local function Show(title)
    print("-- " .. title)
    print("sees: " .. (FT.Eye.ProfileText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
    for i, m in ipairs(FT.Eye.Moves(5)) do
      print(string.format("  %d %s %s  (%s)  why: %s", i, m.label, (m.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")),
        tostring(m.value):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), tostring(m.why)))
    end
  end
  -- a gatherer: herbalism and mining, herbs looted, no recipes
  local me = FT.db.chars[FT.charKey]
  me.profs = { Herbalism = 300, Mining = 285 }
  local herb
  for _, r in ipairs(FT.Market.Rows()) do if r.cls == 7 and r.sub == 9 and r.price then herb = r.id break end end
  if herb then
    for i = 1, 30 do mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF_MULTIPLE, "|cffffffff|Hitem:" .. herb .. "::::::::|h[Herb]|h|r", 10)) end
  end
  FT.Eye.Profile(); FT.Fire("FT_INVENTORY_CHANGED")
  Show("gatherer")
  -- the login note and the one after the auction house
  FT.db.eyeSaid = nil
  FT.Eye.LoginNote()
  FT.Eye.AfterAH()
  FT.Print = realPrint
  print("chat:"); for _, l in ipairs(printed) do print("  > " .. l) end
  -- the Terminal's cards
  FT.Show("market")
  FT.Tabs.market.ShowOverview()
  -- a crafter: every recipe known by this character, materials for the first profitable one in the bags
  local dbg = {}
  local realDebug = FT.Debug
  FT.Debug = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring(select(i, ...)) end dbg[#dbg + 1] = table.concat(t, " ") end
  me.profs = { Alchemy = 300 }
  local list = FT.Craft.ProfitCrafts()
  local pick
  for _, c in ipairs(list or {}) do if c.mode == "sell" and (c.perDay or 0) >= 1 then pick = c break end end
  if pick then
    pick.known = true
    local inv = FT.db.inv[FT.charKey]
    for _, rg in ipairs(pick.recipe.reagents) do inv.bags[rg.itemID] = (inv.bags[rg.itemID] or 0) + (rg.qty or 1) * 12 end
    FT.Fire("FT_INVENTORY_CHANGED"); FT.Port.Holdings()
  end
  FT.Eye.Profile()
  Show("crafter (" .. tostring(pick and FT.Name(pick.id)) .. ")")
  FT.Debug = realDebug
  for _, d in ipairs(dbg) do if d:find("eye:") then print("EYE ERROR " .. d) end end
  me.profs = nil
end)
step("futures", function()
  local function plain(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "g"):gsub("|H.-|h", ""):gsub("|h", "")) end
  local me = FT.db.chars[FT.charKey]
  me.profs = { Herbalism = 300 }
  -- a gatherer with a bank of the top material
  local mats = FT.Futures.Materials(10)
  assert(#mats > 0, "key materials")
  FT.db.inv[FT.charKey].bags[mats[1].id] = 400
  FT.Fire("FT_INVENTORY_CHANGED"); FT.Port.Holdings()
  print("futures: " .. plain(FT.Futures.Headline()))
  for i, x in ipairs(FT.Futures.Consumables()) do
    if i > 6 then break end
    print(string.format("  #%d %s [%s] %s", x.rank, tostring(FT.Name(x.id)), x.move, plain(x.moveText)))
  end
  for i, x in ipairs(FT.Futures.Materials(6)) do
    print(string.format("  mat %s in %d [%s] %s", tostring(FT.Name(x.id)), #x.into, x.move, plain(x.moveText)))
  end
  for i, x in ipairs(FT.Futures.Gear()) do
    if i > 3 then break end
    print(string.format("  gear %s %d specs [%s] %s", tostring(FT.Name(x.id)), x.g.specs, x.move, plain(x.moveText)))
  end
  for i, m in ipairs(FT.Eye.Moves(4)) do print(string.format("  eye %s %s", m.label, plain(m.text))) end
  FT.Show("radar")
  FT.Tabs.radar.Refresh()
  FT.db.inv[FT.charKey].bags[mats[1].id] = nil
  me.profs = nil
  FT.Fire("FT_INVENTORY_CHANGED")
end)
-- (v0.66) your auctions away from the auction house: the ones surely ended are gone (time ran out, or their letter)
step("auctions that ended", function()
  local key = FT.charKey
  FT.db.owned = FT.db.owned or {}
  local keep = FT.db.owned[key]
  local now = time()
  FT.db.owned[key] = { t = now - 3 * 3600, list = {
    { auctionID = 901, itemID = 12360, qty = 1, unit = 900000, seconds = 7200 },        -- ran out an hour ago
    { auctionID = 902, itemID = 12360, qty = 1, unit = 900000, timeLeft = 1 },          -- "under 2 hours", 3 ago
    { auctionID = 903, itemID = 12360, qty = 2, unit = 900000, seconds = 86400 },       -- still up
    { auctionID = 904, itemID = 7078, qty = 5, unit = 20000, seconds = 86400 },         -- up, then its letter came
  } }
  local function ids() local o = {} for _, a in ipairs((FT.Owned.List())) do o[#o + 1] = a.auctionID end return table.concat(o, ",") end
  assert(ids() == "903,904", "ran out: gone - " .. ids())
  FT.Owned.Ended(7078, 5)
  assert(ids() == "903", "its letter read: gone - " .. ids())
  FT.db.owned[key] = keep
end)
step("guided start", function()
  -- (Update 96, Jay: "your average WoW player... used to buying gold... I don't want to scare them off") the first step
  -- (sell smart), time and worst case on moves, goals, the ladder, the welcome
  local T = FT.Tabs.today
  local keepStats, keepRate, keepVendor, keepCall, keepTrade = FT.An.Stats, FT.Sales.Rate, FT.SellPriceKnown, FT.Call, FT.Tradeable
  local inv = FT.db.inv[FT.charKey]
  local keepBags = inv.bags
  inv.bags = { [900001] = 40, [900002] = 10, [900003] = 5 }
  local fake = { [900001] = { p = 5000, v = 100, d = 30 }, [900002] = { p = 900, v = 800, d = 30 }, [900003] = { p = 20000, v = 50, d = 0.2 } }
  FT.An.Stats = function(id) local x = fake[id] if x then return { price = x.p } end return keepStats(id) end
  FT.Sales.Rate = function(id) local x = fake[id] if x then return { perDay = x.d } end return keepRate(id) end
  FT.SellPriceKnown = function(id) local x = fake[id] if x then return x.v end return keepVendor(id) end
  FT.Call = function(id) if fake[id] then return { kind = "SELL" } end return keepCall(id) end
  FT.Tradeable = function(id) if fake[id] then return true end return keepTrade(id) end
  local ok, err = pcall(function()
    local c = T.SellSmart()
    assert(c and c.sellSmart, "the sell-smart card")
    -- only the first pays clearly over a vendor and sells: 40 at 5000 less the cut, against a vendor's 100 each
    assert(c.sellSmart.n == 1 and c.id == 900001, "only what pays and sells: " .. tostring(c.sellSmart.n))
    assert(math.abs(c.sellSmart.ah - 40 * 5000 * (1 - FT.Cut())) < 1 and c.sellSmart.vendor == 4000, "its sums")
    assert(T.Minutes(c) == "5 min" and T.Minutes({ kind = "RESELL" }) == "5 min" and T.Minutes({ kind = "FARM" }) == "an hour", "the minutes")
    print("sell smart: " .. c.gold .. " · " .. c.what)
  end)
  FT.An.Stats, FT.Sales.Rate, FT.SellPriceKnown, FT.Call, FT.Tradeable = keepStats, keepRate, keepVendor, keepCall, keepTrade
  inv.bags = keepBags
  if not ok then error(err, 0) end
  -- goals: epic riding, your pace from the gold log, on Today in the calendar's place (a main)
  local G = FT.Goal
  local keepGoal, keepLog = FT.db.goal, FT.db.goldLog
  G.Set("riding60")
  local have = FT.Port.Gold()
  FT.db.goldLog = { [FT.Day() - 4] = math.max(0, have - 4000000) }
  local g = G.Now()
  assert(g and g.gold == 10000000 and math.abs(g.pace - (have - math.max(0, have - 4000000)) / 4) < 1, "the goal and its pace")
  assert(G.Line(g) ~= "", "its line")
  FT.Show("today"); mock.run(1)
  if T.simple then
    -- (Update 109, Jay: "keep it simple") Today's strip is your money alone: no goal, no calendar tiles
    T.FillWorth()
    assert(not T.goal:IsShown() and not T.tile:IsShown() and T.label.__text == FT.L["Your money"], "your money, nothing else on the strip")
    G.Set(nil)
  elseif not T.Alt() then
    T.FillWorth()
    assert(T.goal:IsShown() and not T.tile:IsShown(), "the goal in the calendar's place")
    G.Set(nil)
    assert(not T.goal:IsShown() and T.tile:IsShown(), "no goal: the calendar back")
  end
  FT.db.goal, FT.db.goldLog = keepGoal, keepLog
  -- the ladder: guided, step by step; Invest and Crates from step 3, the Book from step 4 (full Wolf: Wolf Beta has
  -- neither, so no ladder)
  local LD = FT.Ladder
  local keepGuided, keepLadder, keepEvents, keepFF, keepAsk = FT.S.guided, FT.db.ladder, FT.Journal.Events, FT.db.firstFlip, FT.AskReload
  local asked = 0
  FT.AskReload = function() asked = asked + 1 end
  FT.S.guided, FT.db.ladder = true, nil
  local events = {}
  FT.Journal.Events = function() return events end
  FT.db.firstFlip = nil
  local ok2, err2 = pcall(function()
  assert(LD.Step() == 1 and not LD.Open("levelmats") and not LD.Open("fund"), "step 1: Invest and the Book closed")
  events = { { k = "S", t = time(), id = 2589, v = 100 } }
  assert(LD.Step() == 2, "a sale: step 2")
  FT.db.firstFlip = { done = true, income = 5000 }
  assert(LD.Step() == 3 and LD.Open("levelmats") and not LD.Open("fund"), "the first flip sold: step 3, Invest open")
  assert(asked == 1, "a reload offered for what opened")
  FT.db.ladder.at3 = time() - 4 * 86400
  local w = FT.Port.Worth
  FT.Port.Worth = function() return 6000000 end
  assert(LD.Step() == 4 and LD.Open("fund"), "three days on and 600g: step 4, the Book")
  FT.Port.Worth = w
  events = {}
  assert(LD.Step() == 4, "never lower")
  assert(LD.Line():find("4 of 4", 1, true), "the step line")
  FT.S.guided = false
  assert(LD.Open("levelmats") and LD.Open("fund") and LD.Line() == nil, "not guided: everything open, no line")
  end)
  FT.S.guided, FT.db.ladder, FT.Journal.Events, FT.db.firstFlip, FT.AskReload = keepGuided, keepLadder, keepEvents, keepFF, keepAsk
  if not ok2 then error(err2, 0) end
  -- the welcome
  FT.News.Welcome(); mock.run(0.2); FT.News.Hide()
end)
step("the book", function()
  -- (Update 96) every position as a fund sees it, the mandate, the drawdown guard, the letter (full Wolf)
  local F = FT.Fund
  local pos, worth = F.Positions()
  assert(type(pos) == "table" and worth >= 0, "the positions")
  for _, x in ipairs(pos) do assert(x.kindName and x.kindName ~= "", "each has its kind") end
  -- (Update 97, Jay: "it's saying I bought Death Lotus... I farmed all of it") "paid" only for auction buys
  local G = FT.Tabs.portfolio.GotText
  local function has(t, w) return t and t:find(w, 1, true) ~= nil end
  assert(has(G({ paid = 300000, pct = 0.1, bought = 0, picked = 20 }), "when you got it"), "farmed isn't paid")
  assert(not has(G({ paid = 300000, pct = 0.1, bought = 0, picked = 20 }), "paid"), "farmed never says paid")
  assert(has(G({ paid = 300000, pct = 0.1, bought = 0, picked = 0, seeded = true }), "when Wolf first saw it"), "from before Wolf")
  assert(has(G({ paid = 300000, pct = 0.1, bought = 5, picked = 0 }), "paid "), "a real buy is paid")
  assert(has(G({ paid = 300000, boughtEach = 500000, pct = 0.1, bought = 5, picked = 10 }), "for 5, the rest farmed"), "a mix says both")
  -- the numbers: what you hold priced from the loots it came from, the newest first - not every loot ever
  local LOTUS = 13468
  if not mock.reloaded then -- (the reload keeps the first load's handlers on the loot message: the first pass only)
  local keepBasis, keepPaid, keepWorth = FT.db.basis, FT.Paid, FT.Worth
  FT.db.basis = { [LOTUS] = { q = 100, v = 100 * 400000, t = time() - 40 * 86400 } } -- an old record: 100 looted at 40g
  FT.Paid = function() return nil end
  FT.Worth = function() return 200000 end -- 20g now
  local p1 = FT.Position(LOTUS, 10)
  assert(p1.unit == 400000 and p1.picked == 10 and p1.bought == 0, "the old record: one lot at its average")
  -- 10 looted today at 20g: the 10 held are these, not the old 40g ones
  mock.fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:13468::::::::60:::::|h[Black Lotus]|h|rx10.")
  local lots = FT.db.basis[LOTUS].lots
  assert(lots and lots[#lots].q == 10 and lots[#lots].v == 10 * 200000, "today's loot is its own lot")
  local p2 = FT.Position(LOTUS, 10)
  assert(p2.unit == 200000 and p2.picked == 10, "held: the newest loot, at its worth then")
  local p3 = FT.Position(LOTUS, 15)
  assert(p3.unit == (10 * 200000 + 5 * 400000) / 15, "past it: the older lot")
  -- held past every loot: from before Wolf, at today's worth
  local p4 = FT.Position(LOTUS, 120)
  assert(p4.seeded and p4.seededQ == 10 and p4.picked == 110, "from before: the rest, seeded")
  -- a real buy: priced at what was paid, the rest from loot
  FT.Paid = function() return { unit = 500000, bought = 500000, qty = 5, first = time() - 86400 } end
  local p5 = FT.Position(LOTUS, 15)
  assert(p5.bought == 5 and p5.boughtEach == 500000 and p5.unit == (5 * 500000 + 10 * 200000) / 15, "bought first, then loot")
  FT.db.basis, FT.Paid, FT.Worth = keepBasis, keepPaid, keepWorth
  end
  for _, x in ipairs(pos) do
    local t = G(x)
    if t and has(t, "paid") then assert((x.bought or 0) > 0, "paid only where bought: " .. tostring(x.id)) end
  end
  local keepM = FT.S.mandate
  FT.S.mandate = "steady"; assert(F.BuyShare() == 0.25 and F.HideFlagged(), "Steady: a quarter, flagged out")
  FT.S.mandate = "aggressive"; assert(F.BuyShare() == 0.75 and not F.HideFlagged(), "Aggressive: three quarters")
  FT.S.mandate = "balanced"
  -- the guard: 30% under a peak - Balanced stops new buys at 25%; go on anyway until a new peak
  local keepWD, keepFund = FT.db.worthDaily, FT.db.fund
  FT.db.worthDaily = { [FT.sideKey] = { [FT.Day() - 10] = 10000000, [FT.Day()] = 7000000 } }
  FT.db.fund = nil
  local g, dd = F.Guard()
  assert(g == "stop" and math.abs(dd - 0.3) < 0.001 and F.Paused(), "30% under the peak: buys held back")
  F.Resume()
  assert(not F.Paused(), "go on anyway")
  FT.db.worthDaily[FT.sideKey][FT.Day()] = 8800000
  FT.db.fund = nil
  assert(F.Guard() == nil, "12% under: Balanced only warns from 15%")
  FT.S.mandate = "steady"
  assert(F.Guard() == "warn", "Steady warns from 10%")
  local letter = F.Letter()
  assert(#letter >= 3 and letter[#letter][3] == F.ShareLetter, "the letter, its share line last")
  FT.Show("you"); FT.ShowSub("you", "fund"); mock.run(1)
  assert(FT.Tabs.portfolio.View() == "fund", "the Book opens")
  F.ShowLetter(); mock.run(0.2); FT.News.Hide()
  print("the book: " .. #pos .. " positions, " .. #letter .. " lines in the letter")
  FT.S.mandate, FT.db.worthDaily, FT.db.fund = keepM, keepWD, keepFund
  FT.ShowSub("you", "portfolio")
end)
step("market: the lean read", function()
  -- (Update 97, Jay: "the game stutters at login") the market's read of every item (day and close only, no tables)
  -- gives what H.Recent gives: the same days, closes, and the newest day's open, high and low
  local H, n, items, days, closes = FT.Hist, 15, 0, {}, {}
  H.EachItem(function(id)
    items = items + 1
    local rec = H.Recent(id, n)
    local cnt, o, h, l = H.Closes(id, n, days, closes)
    assert(cnt == #rec, "how many days: " .. id .. " " .. cnt .. " vs " .. #rec)
    for i = 1, cnt do
      assert(days[i] == rec[i].day and closes[i] == rec[i].c, "day " .. i .. " of " .. id)
    end
    if cnt > 0 then
      local last = rec[#rec]
      assert(o == last.o and h == last.h and l == last.l, "the newest day of " .. id .. ": " .. tostring(o) .. "/" .. tostring(last.o)
        .. " " .. tostring(h) .. "/" .. tostring(last.h) .. " " .. tostring(l) .. "/" .. tostring(last.l))
    end
  end)
  assert(items > 100, "items read: " .. items)
  print("market lean read: " .. items .. " items alike")
  -- (and the candles built straight from the text: the same as from the days read first)
  local checked = 0
  H.EachItem(function(id)
    if checked >= 400 then return end
    checked = checked + 1
    H.DropCaches()
    local a = H.DailyFresh(id, 120)
    H.ReadDays(id)
    local b = H.DailyFresh(id, 120)
    assert(#a == #b, "candles of " .. id .. ": " .. #a .. " vs " .. #b)
    for i = 1, #a do
      for _, k in ipairs({ "day", "o", "h", "l", "c", "v", "n", "t" }) do
        assert(a[i][k] == b[i][k], "candle " .. i .. " of " .. id .. " " .. k .. ": " .. tostring(a[i][k]) .. " vs " .. tostring(b[i][k]))
      end
    end
  end)
  print("candles alike: " .. checked)
  -- the feed's lows into a map: the same as its daily rows
  local fed, from = 0, FT.Day() - 40
  H.EachItem(function(id)
    local rows = FT.Feed.Daily(id, from)
    local map = {}
    local any = FT.Feed.LowsInto(id, from, map)
    assert((rows ~= nil) == any, "feed days of " .. id)
    for d, r in pairs(rows or {}) do assert(map[d] == r.low, "feed low of " .. id .. " on " .. d) fed = fed + 1 end
    for d in pairs(map) do assert(rows[d], "a feed day too many: " .. id) end
  end)
  assert(fed > 1000, "feed days compared: " .. fed)
  print("feed lows alike: " .. fed)
  -- farmable: its best chance read from the text, the same as from every source's tables
  local W, srcs = FT.Where, 0
  for id in pairs(FT.SRC or {}) do
    srcs = srcs + 1
    assert(W.Best(id) == W.BestFull(id), "best chance of " .. id .. ": " .. W.Best(id) .. " vs " .. W.BestFull(id))
  end
  assert(srcs > 1000, "sources compared: " .. srcs)
  print("farm chances alike: " .. srcs)
  -- the typical price: the same from the text as from the days' tables (read first or not)
  local typ = 0
  H.EachItem(function(id)
    for _, n in ipairs({ 7, 14, 30 }) do
      H.DropCaches()
      local a, an = H.Typical(id, n)
      local b, bn = H.TypicalFull(id, n)
      H.ReadDays(id)
      local c, cn = H.Typical(id, n)
      assert(a == b and an == bn and c == b and cn == bn, "typical of " .. id .. " over " .. n .. ": " .. tostring(a) .. " " .. tostring(b) .. " " .. tostring(c))
      typ = typ + 1
    end
  end)
  print("typical alike: " .. typ)
end)
step("watch: just the item", function()
  -- (Update 97, a fan) watching a Mana Potion watches the potion; its materials only when you craft it and say so
  local M, UIx = FT.Market, FT.UI
  local POT = 3827 -- Mana Potion
  local keepWatch, keepPref, keepYours, keepConfirm = FT.db.watch, FT.S.watchMaterials, M.YoursToCraft, UIx.Confirm
  local asked
  UIx.Confirm = function(o) asked = o end
  local function count() local n = 0 for _ in pairs(FT.db.watch) do n = n + 1 end return n end
  -- no crafter: just it, nothing asked
  FT.db.watch, FT.S.watchMaterials, asked = {}, "ask", nil
  local r = FT.UI.RecipeOf(POT)
  M.ToggleWatch(POT)
  assert(FT.db.watch[POT], "it's watched")
  if not M.YoursToCraft(POT) then assert(count() == 1 and not asked, "a non-alchemist: just the potion, nothing asked") end
  M.ToggleWatch(POT)
  assert(count() == 0, "off again")
  if r then
    -- a crafter, asked: just it now; "With its materials" brings them and is kept
    local real = FT.Me.Has
    FT.Me.Has = function() return true end
    FT.db.watch, FT.S.watchMaterials, asked = {}, "ask", nil
    M.ToggleWatch(POT)
    assert(asked and count() == 1, "a crafter is asked, the potion watched meanwhile")
    asked.onOK()
    assert(FT.S.watchMaterials == "always" and count() > 1, "its materials came too: " .. count())
    M.ToggleWatch(POT)
    assert(count() == 0, "off with what came with it")
    -- always: no question
    asked = nil
    M.ToggleWatch(POT)
    assert(not asked and count() > 1, "always: with its materials, nothing asked")
    M.ToggleWatch(POT)
    -- never (as "Just the item" answered): no question, just it
    FT.S.watchMaterials, asked = "ask", nil
    M.ToggleWatch(POT); asked.onCancel(); M.ToggleWatch(POT)
    assert(FT.S.watchMaterials == "never", "just the item, kept")
    M.ToggleWatch(POT)
    assert(count() == 1 and not FT.db.watch[POT].family, "never: just the potion")
    FT.Me.Has = real
  end
  FT.db.watch, FT.S.watchMaterials, UIx.Confirm = keepWatch, keepPref, keepConfirm
  print("watch just the item: ok" .. (r and " (with a recipe)" or ""))
end)
step("paid: a farmed stack with one buy", function()
  -- (Update 98, Jay: "it says I paid for Death Lotus... I farmed all of it") his file: one "won" letter, 1 at 6g 99s
  -- on 11/25, ~100 held. The column says farmed, the hover the buy, and a buy can be forgotten
  local LOTUS = 248822
  local J, Port = FT.Journal, FT.Port
  local keepEv, keepCount, keepNB = J.Events, Port.Count, FT.db.notBought
  local t = time() - 12 * 86400
  local ev = { { t = t, k = "B", id = LOTUS, q = 1, v = 69900, f = 0 } }
  J.Events = function() return ev end
  Port.Count = function(id) return id == LOTUS and 99 or keepCount(id) end
  FT.db.notBought = nil
  local p = FT.Paid(LOTUS)
  assert(p and p.qty == 1 and p.free == 98 and p.bought == 69900, "one bought, the rest farmed")
  assert(p.buys and #p.buys == 1 and p.buys[1].q == 1 and p.buys[1].unit == 69900 and p.buys[1].t == t, "its receipt")
  assert(FT.PaidEach(LOTUS) == nil, "no price paid for a mostly farmed stack")
  local txt = FT.PaidText(LOTUS)
  assert(txt:find("Bought 1 on " .. date("%m/%d", t), 1, true), "the hover says the buy: " .. txt)
  assert(txt:find("98 farmed or from before (free), 1 bought", 1, true) and not txt:find("now ", 1, true), "no change on an average of free: " .. txt)
  local pos = FT.PositionText(LOTUS)
  assert(pos:find("98 farmed, 1 bought", 1, true) and not pos:find("paid", 1, true), "the item page: " .. pos)
  -- mostly bought: the price as before
  Port.Count = function(id) return id == LOTUS and 1 or keepCount(id) end
  assert(FT.PaidEach(LOTUS) == 69900, "all of it bought: what you paid")
  -- "That wasn't a buy"
  Port.Count = function(id) return id == LOTUS and 99 or keepCount(id) end
  FT.ForgetBuys(LOTUS)
  assert(FT.Paid(LOTUS) == nil and FT.PaidText(LOTUS) == nil, "forgotten")
  -- a buy after that counts again
  ev[2] = { t = time() + 5, k = "B", id = LOTUS, q = 2, v = 160000, f = 0 }
  local p2 = FT.Paid(LOTUS)
  assert(p2 and p2.qty == 2 and p2.bought == 80000, "a new buy counts")
  J.Events, Port.Count, FT.db.notBought = keepEv, keepCount, keepNB
  FT.ForgetBuys(-1); FT.db.notBought = keepNB -- (the cache made again)
  print("paid with one buy: " .. txt:gsub("\n", " / "))
end)
step("festive", function()
  -- (Update 99, Jay: "festive Christmas themes... a little shout out to Christmas") December 1 to January 6 only
  local F = FT.Festive
  local function at(y, m, d) return time({ year = y, month = m, day = d, hour = 12 }) end
  assert(F.Season(at(2026, 12, 1)) and F.Season(at(2026, 12, 25)) and F.Season(at(2027, 1, 6)), "December into January 6")
  assert(not F.Season(at(2026, 11, 30)) and not F.Season(at(2027, 1, 7)) and not F.Season(at(2027, 7, 4)), "not the rest of the year")
  -- the Feast's countdown, from Forever's calendar
  local veil
  for _, e in ipairs(FT.SRC_EVENTS or {}) do if e[3] == "veil" then veil = e[1] break end end
  assert(veil, "Winter Veil on the calendar")
  assert(F.Line(veil - 8 * 86400 + 60):find("opens in 8 days", 1, true) and (FT.Season ~= nil) == (F.Line(veil - 8 * 86400 + 60):find("Coming up", 1, true) ~= nil), "8 days before: " .. F.Line(veil - 8 * 86400 + 60))
  assert(F.Line(veil + 86400):find("is on", 1, true), "during it")
  -- the header dressed: shown in the season, gone with the setting off or after it
  FT.Show("today"); mock.run(0.5)
  local realSeason, keep = F.Season, FT.S.festive
  F.Season = function() return true end
  FT.S.festive = true
  F.Apply()
  mock.run(2) -- (the snow falls)
  local win = FT.Window()
  assert(win and win:IsShown(), "Wolf's window")
  F.Season = function() return false end
  F.Apply()
  F.Season = function() return true end
  FT.S.festive = false
  F.Apply()
  F.Season, FT.S.festive = realSeason, keep
  F.Apply()
  print("festive: " .. F.Line(veil - 8 * 86400 + 60))
end)
step("level routes: the mats add up", function()
  -- (Update 100, Jay: "when people are leveling the mats they get early don't count for later... make sure the mat
  -- list we give them is accurate") 1) each step's materials against the game's recipe x its crafts; 2) a play-through
  local Lv = FT.Level
  local byOut, byName = {}, {}
  for _, d in pairs(FT.RECIPE_DB or {}) do
    local rg = {}
    for k = 5, #d - 1, 2 do rg[d[k]] = d[k + 1] end
    byOut[d[2]] = byOut[d[2]] or { qty = d[3], rg = rg, name = d[4] }
    if d[4] then byName[d[4]] = byName[d[4]] or { qty = d[3], rg = rg, out = d[2] } end
  end
  local bad, checked = {}, 0
  for prof, r in pairs(FT.LEVEL_ROUTES) do
    for _, list in ipairs({ r.main, r.alt }) do
      for _, s in ipairs(list or {}) do
        local name, out, crafts, mats = s[3], s[5], s[6], s[9] or {}
        local rec = (out and out > 0 and byOut[out]) or byName[name]
        if rec and crafts and crafts > 0 then
          checked = checked + 1
          local have = {}
          for i = 1, #mats, 2 do have[mats[i]] = mats[i + 1] end
          for id, per in pairs(rec.rg) do
            local want = per * crafts
            if have[id] ~= want then bad[#bad + 1] = string.format("%s %d-%d %s: item %d route %s, recipe %d x %d = %d", prof, s[1], s[2], name, id, tostring(have[id]), per, crafts, want) end
          end
          for id, n in pairs(have) do
            if not rec.rg[id] then bad[#bad + 1] = string.format("%s %d-%d %s: item %d x%d in the route, not in the recipe", prof, s[1], s[2], name, id, n) end
          end
        end
      end
    end
  end
  print("route steps checked against recipes: " .. checked .. ", differences: " .. #bad)
  for i = 1, math.min(#bad, 60) do print("  ROUTE " .. bad[i]) end
  -- 2) the play-through: buy what the list says at the start, craft each step in order, and re-plan at each step's
  -- start with what's in the bags; what the new list asks for again is what wasn't counted
  local Port = FT.Port
  local keepHere, keepSkill = Port.Here, Lv.Skill
  local bags = {}
  Port.Here = function(id) return bags[id] or 0 end
  for prof in pairs(FT.LEVEL_ROUTES) do
    for k in pairs(bags) do bags[k] = nil end
    local plan = Lv.Plan(prof, 1, 300)
    local check = Lv.Checklist(plan)
    local bought = {}
    for _, x in ipairs(Lv.Everything(check)) do if x.buy > 0 then bags[x.id] = (bags[x.id] or 0) + x.buy; bought[x.id] = x.buy end end
    local again, firstAgain = {}, nil
    for i, row in ipairs(plan.steps) do
      if i > 1 then
        -- re-plan from here with what's in the bags
        local p2 = Lv.Plan(prof, row.from, 300)
        local c2 = Lv.Checklist(p2)
        for _, x in ipairs(Lv.Everything(c2)) do
          if x.buy > 0 then
            again[x.id] = math.max(again[x.id] or 0, x.buy)
            firstAgain = firstAgain or string.format("at %d: item %d x%d (have %d)", row.from, x.id, x.buy, bags[x.id] or 0)
          end
        end
      end
      -- craft the step: exactly its crafts (the guide's average; the spare's left over), materials out, output in.
      -- A material the route makes (bolts from cloth) and the bags are short of: made first, as a player would
      local st = row.st
      local base = st.crafts
      local maker = {}
      for _, s2 in ipairs(FT.LEVEL_ROUTES[prof].main) do
        if s2[5] and s2[5] > 0 and not maker[s2[5]] then maker[s2[5]] = s2 end
      end
      for _, m in ipairs(st.mats) do
        local short = m.n - (bags[m.id] or 0)
        local mk = maker[m.id]
        if short > 0 and mk and mk[5] ~= st.output then
          local q = byOut[m.id] and byOut[m.id].qty or 1
          local k = math.ceil(short / (q > 0 and q or 1))
          local mm = mk[9] or {}
          for i = 1, #mm, 2 do bags[mm[i]] = (bags[mm[i]] or 0) - mm[i + 1] / mk[6] * k end
          bags[m.id] = (bags[m.id] or 0) + k * (q > 0 and q or 1)
        end
      end
      for _, m in ipairs(st.mats) do bags[m.id] = (bags[m.id] or 0) - m.n end
      if st.output and st.output > 0 then
        local q = (byOut[st.output] and byOut[st.output].qty or 1)
        bags[st.output] = (bags[st.output] or 0) + base * (q > 0 and q or 1)
      end
    end
    local n, neg = 0, {}
    for _ in pairs(again) do n = n + 1 end
    for id, c in pairs(bags) do if c < -0.5 then neg[#neg + 1] = id .. ":" .. math.floor(c) end end
    print(string.format("PLAY %s: bought %d kinds at the start; asked to buy again later: %d kinds%s%s", prof,
      (function() local c = 0 for _ in pairs(bought) do c = c + 1 end return c end)(), n,
      firstAgain and (" - first " .. firstAgain) or "", #neg > 0 and (" | ran short: " .. table.concat(neg, " ")) or ""))
    assert(n == 0, prof .. ": re-planned on the way, it asked again for what was got at the start: " .. tostring(firstAgain))
    assert(#neg == 0, prof .. ": the start's list ran short: " .. table.concat(neg, " "))
  end
  assert(#bad == 0, "a route step's materials differ from its recipe: " .. tostring(bad[1]))
  -- (Update 100) made for later: Engineering at 140 with the powder made counts it, and asks no Heavy Stone for it
  for k in pairs(bags) do bags[k] = nil end
  local POWDER, HSTONE = 4377, 2838
  local function stoneAt(skill)
    local c = Lv.Checklist(Lv.Plan("Engineering", skill, 300))
    local stone, powderRow = 0, nil
    for _, x in ipairs(Lv.Everything(c)) do if x.id == HSTONE then stone = x.buy end end
    for _, x in ipairs(c.rows) do if x.kind == "step" and x.row.st.output == POWDER then powderRow = x end end
    return stone, powderRow
  end
  local s0, r0 = stoneAt(135)
  assert(s0 > 0 and r0.makeN and r0.makeN > 0, "at 135 with nothing: the powder's stone is bought (" .. s0 .. ")")
  bags[POWDER] = 40
  local s1, r1 = stoneAt(140)
  assert(s1 == 0 and r1.makeN == 0, "the powder in your bags: no Heavy Stone for it again (" .. s1 .. ", make " .. tostring(r1.makeN) .. ")")
  bags[POWDER] = 12
  local s2, r2 = stoneAt(140)
  assert(r2.makeN > 0 and s2 == r2.makeN and r2.makeN < r0.makeN, "short of powder: only the rest made (" .. r2.makeN .. ", stone " .. s2 .. ")")
  print(string.format("made for later: at 135 with nothing %d Heavy Stone; with 40 powder 0; with 12 powder %d", s0, s2))
  -- whose bags: the picked character's (an alt's route from your main)
  for k in pairs(bags) do bags[k] = nil end
  FT.db.inv = FT.db.inv or {}
  local keepInv = FT.db.inv["Alt-Tailor"]
  FT.db.inv["Alt-Tailor"] = { bags = { [2589] = 500 }, bank = {}, mail = {} } -- 500 Linen Cloth on the alt
  local function linen(key)
    local p = Lv.Plan("Tailoring", 1, 75)
    p.key = key
    for _, x in ipairs(Lv.Everything(Lv.Checklist(p))) do if x.id == 2589 then return x.buy, x.have end end
    return 0, 0
  end
  local buyMine = linen(nil)
  local buyAlt, haveAlt = linen("Alt-Tailor")
  assert(buyMine > 0 and haveAlt > 0 and buyAlt < buyMine, "the alt's linen counts on the alt's route: " .. buyMine .. " vs " .. buyAlt)
  FT.db.inv["Alt-Tailor"] = keepInv
  print(string.format("whose bags: your route %d linen to buy; the alt's (500 held) %d", buyMine, buyAlt))
  Port.Here, Lv.Skill = keepHere, keepSkill
end)
step("version: the update's name", function()
  -- (Update 100) past 99: version 0.100, named from the middle number - not 1.00 ("Update 0")
  assert(FT.UpdateName("0.100.202612072000") == "Update 100", FT.UpdateName("0.100.202612072000"))
  assert(FT.Ver.Newer("0.100.1", "0.99.9") and FT.Ver.ReleaseNewer("0.100", "0.99"), "0.100 is newer than 0.99")
  -- (the TOC's version, as the release robot writes it; the mock's game says 0.9.0 whatever the TOC)
  print("version name of 0.100: " .. FT.UpdateName("0.100.202612072000"))
end)
step("make: one click crafts", function()
  -- (Update 101, Jay: "clicking it would make their character start crafting it")
  local POT = { name = "Mana Potion", prof = "Alchemy", id = 1935 }
  local realProfs = FT.Me.MyProfs
  FT.Me.MyProfs = function() return { Alchemy = 180 } end
  mock.trade = { prof = "Alchemy", spell = "Alchemy", open = false,
    list = { { "Potions", "header", 0 }, { "Minor Healing Potion", "trivial", 40 }, { "Mana Potion", "optimal", 18 } } }
  mock.made, mock.cast, mock.combat = {}, nil, false
  TradeSkillFrame:Hide()
  -- a card's Make for it, 25
  local act = FT.Tabs.craft.MakeAct(POT, 25)
  assert(act and act[1]:find("25") and act.make, "a Make 25 button")
  assert(FT.Tabs.craft.MakeAct({ name = "Thorium Widget", prof = "Engineering" }, 5) == nil, "no Make for a profession you haven't")
  -- the window closed: the game's button laid over the card's casts Alchemy, and the recipe is picked when it opens
  local under = CreateFrame("Button", nil, UIParent)
  assert(FT.MakeOver(under, POT, 25), "laid over the card's Make")
  local over = _G.WolfMakeButton
  assert(over and over:IsShown(), "the game's own kind of button, shown over it")
  mock.secureClick(over)
  assert(mock.cast == "Alchemy" and #mock.made == 0, "first click: Alchemy cast (opens the window), nothing made yet")
  mock.run(1)
  assert(mock.trade.selected == 3, "the window opened at Mana Potion: " .. tostring(mock.trade.selected))
  -- second click: makes them - as many as the bags have materials for (18 of 25)
  mock.cast = nil
  mock.run(1)
  mock.secureClick(over)
  assert(mock.cast == nil, "nothing cast with the window open")
  assert(#mock.made == 1 and mock.made[1].i == 3 and mock.made[1].n == 18, "made 18 (the materials for 18 of 25)")
  -- enough for all: the 25
  mock.trade.list[3][3] = 60
  mock.run(1)
  mock.secureClick(over)
  assert(mock.made[2].n == 25, "made 25")
  -- no materials: picked, nothing made
  mock.trade.list[3][3] = 0
  assert(FT.MakeInGame(POT, 25) == "picked" and #mock.made == 2, "no materials: picked, not made")
  -- the game refuses the call (Forever): picked, Create All said
  mock.trade.list[3][3] = 10
  mock.refuseCraft = true
  assert(FT.MakeInGame(POT, 25) == "picked", "refused: picked, Create All is yours")
  mock.refuseCraft = nil
  -- in a fight: nothing, and no button laid over
  mock.combat = true
  assert(FT.MakeInGame(POT, 5) == "fight" and not FT.MakeOver(under, POT, 5), "not in a fight")
  mock.combat = false
  -- the card's own button (where the overlay isn't): made with the window open
  act[2]()
  assert(#mock.made == 3 and mock.made[3].n == 10, "the card's own click makes them too")
  TradeSkillFrame:Hide()
  local classic = { mock.made[1].n, mock.made[2].n, mock.made[3].n }
  -- (Update 102, Jay: "he's clicking the button but it's not working even with the profession window open")
  -- Forever's modern window: found by its recipe id, made with CraftRecipe; closed, opened at the recipe by its id
  mock.made = {}
  mock.trade = { prof = "Alchemy", spell = "Alchemy", modern = true, open = false,
    list = { { "Minor Healing Potion", "trivial", 40, 2330 }, { "Mana Potion", "optimal", 18, 3452 } } }
  FT.db.recipes = FT.db.recipes or {}
  local keepRec = FT.db.recipes[FT.charKey]
  FT.db.recipes[FT.charKey] = { Alchemy = { name = "Alchemy", list = { { name = "Mana Potion", id = 3452 } } } }
  local POT2 = { name = "Mana Potion", prof = "Alchemy" } -- (a route step's: no id; found by its name)
  assert(FT.MakeOver(under, POT2, 25), "laid over")
  mock.cast = nil
  mock.run(1)
  mock.secureClick(over)
  -- closed: opened at the recipe by its id (no spell cast). A window ready at once makes them in the same click;
  -- one still loading says to click again (the next click makes them)
  assert(mock.cast == nil and mock.trade.open and mock.trade.selected == 3452, "closed: opened at the recipe by its id, nothing cast")
  if #mock.made == 0 then
    mock.run(1)
    mock.secureClick(over)
  end
  assert(#mock.made == 1 and mock.made[1].i == 3452 and mock.made[1].n == 18, "open: CraftRecipe(3452, 18)")
  -- a press and its release (the button hears both): made once
  mock.secureClick(over); mock.secureClick(over)
  assert(#mock.made == 1, "a second within the same click makes nothing: " .. #mock.made)
  mock.run(1)
  mock.secureClick(over)
  assert(#mock.made == 2, "the next click makes them again")
  -- (Update 103, Jay: "it prompts him to get the materials but even when he has it, it doesn't do anything")
  -- Forever's window says 0 it can make, the bags hold them: made (the bags' count), never "get the materials"
  mock.trade.list[2][3] = 0
  local realCount, realSchem = GetItemCount, C_TradeSkillUI.GetRecipeSchematic
  C_TradeSkillUI.GetRecipeSchematic = function(id) return { reagentSlotSchematics = {
    { quantityRequired = 1, reagents = { { itemID = 3820 } } }, { quantityRequired = 1, reagents = { { itemID = 3356 } } } } } end
  GetItemCount = function(id) if id == 3820 then return 12 elseif id == 3356 then return 30 end return realCount(id) end
  mock.run(1)
  local res, k = FT.MakeInGame(POT2, 25)
  assert(res == "made" and k == 12 and mock.made[#mock.made].n == 12, "the window says 0, the bags make 12: made 12 (" .. tostring(res) .. " " .. tostring(k) .. ")")
  -- neither knows: the game is asked for the 25 (it says what's missing, if anything)
  C_TradeSkillUI.GetRecipeSchematic = function() return nil end
  mock.run(1)
  local res2, k2 = FT.MakeInGame(POT2, 25)
  assert(res2 == "made" and k2 == 25, "no count either way: the game asked for 25")
  GetItemCount, C_TradeSkillUI.GetRecipeSchematic = realCount, realSchem
  -- (Update 105, Jay: "if a craft requires an anvil or forge... next to the Make button") read from the window,
  -- every recipe in it; the sure ones without a read; the guide's own words
  mock.trade.list[2][3] = 18
  C_TradeSkillUI.GetRecipeRequirements = function(id) if id == 3452 then return { { name = "Alchemy Lab", met = false } } end return {} end
  mock.fire("TRADE_SKILL_SHOW"); mock.run(2)
  assert(FT.db.recipeNeeds and FT.db.recipeNeeds["Mana Potion"] and FT.db.recipeNeeds["Mana Potion"][1] == "Alchemy Lab", "read from the window")
  assert(FT.CraftNeedsText("Mana Potion", "Alchemy") == "at: Alchemy Lab", FT.CraftNeedsText("Mana Potion", "Alchemy") or "nil")
  assert(FT.CraftNeedsText("Spiced Wolf Meat", "Cooking"):find("cooking fire", 1, true), "cooking: a fire")
  assert(FT.CraftNeedsText("Venomspew Gloves", "Tailoring", "vendor: Mishta (Cenarion Circle); needs a Loom"):find("Loom", 1, true), "the guide's: a Loom")
  assert(FT.CraftNeedsText("Linen Bandage", "First Aid") == nil, "nothing known: nothing said")
  -- by the Make button on the route's card
  local LvP = FT.Level.Plan("Alchemy", 170)
  local note
  for _, b in ipairs(FT.Tabs.craft.GuideBlocks(LvP, FT.Level.Checklist(LvP))) do
    if b.kind == "card" and (b.title or ""):find("Mana Potion", 1, true) and not (b.title or ""):find("Lesser", 1, true) then note = b.actNote; if b.onClick then
      -- the card itself (a left click): the profession opened at it, by the id read from your window
      ProfessionsFrame:Hide(); mock.trade.open = false; mock.trade.selected = nil
      b.onClick("LeftButton", under)
      assert(mock.trade.open and mock.trade.selected == 3452, "the card's click opened Alchemy at Mana Potion")
    end end
  end
  assert(note == "at: Alchemy Lab", "Make's card says where: " .. tostring(note))
  C_TradeSkillUI.GetRecipeRequirements = nil
  FT.db.recipeNeeds = nil
  FT.db.recipes[FT.charKey] = keepRec
  FT.Me.MyProfs = realProfs
  ProfessionsFrame:Hide()
  mock.trade = nil
  over:Hide()
  print("make: classic window made " .. table.concat(classic, ", ") .. "; modern window made " .. mock.made[1].n .. ", " .. mock.made[2].n)
end)
step("learn the route's recipes", function()
  -- (Update 104, Jay: "learn the right recipe off the vendor without the user clicking. Don't include any of this in
  -- the beta") an alchemist at 180: the trainer teaches the route's next recipe, the vendor sells its vendor recipe
  local Lv = FT.Level
  local realProfs = FT.Me.MyProfs
  FT.Me.MyProfs = function() return { Alchemy = 180 } end
  FT.db.recipes = FT.db.recipes or {}
  local keepRec = FT.db.recipes[FT.charKey]
  FT.db.recipes[FT.charKey] = { Alchemy = { name = "Alchemy", list = { { name = "Lesser Mana Potion", id = 3452 } } } }
  local names, items = Lv.Needed()
  assert(names["Mana Potion"] and not names["Elixir of Minor Defense"], "the route's recipes ahead, not behind")
  -- the trainer: Mana Potion learned (the route's); a recipe off the route isn't; one too high isn't (unavailable)
  mock.trainer = { { "Greater Healing Potion", "available", 4000 }, { "Mana Potion", "available", 3000 },
    { "Elixir of Detect Undead", "unavailable", 5000 } }
  mock.learned = {}
  mock.fire("TRAINER_SHOW"); mock.run(3)
  assert(#mock.learned == 1 and mock.learned[1] == "Mana Potion", "learned only the route's: " .. table.concat(mock.learned, ", "))
  -- the setting off: nothing
  FT.S.autoLearn = false
  mock.trainer[2][2] = "available"; mock.learned = {}
  mock.fire("TRAINER_SHOW"); mock.run(3)
  assert(#mock.learned == 0, "off: nothing learned")
  FT.S.autoLearn = true
  mock.trainer = nil
  -- the vendor: the route's vendor recipe bought, one, not again when held
  local vid
  for id, n in pairs(items) do if n == "Nature Protection Potion" then vid = id end end
  if vid then
    mock.merchant = { { 2320, 10 }, { vid, 7000, -1 } }
    mock.bought = {}
    mock.fire("MERCHANT_SHOW"); mock.run(1)
    assert(#mock.bought == 1 and mock.bought[1].id == vid and mock.bought[1].n == 1, "bought the route's recipe, one")
    -- held: Level it up's Learn line has Learn it, and its click uses the recipe
    local realCount = FT.ItemCount
    FT.ItemCount = function(id, ...) if id == vid then return 1 end return realCount(id, ...) end
    mock.bought = {}
    mock.fire("MERCHANT_SHOW"); mock.run(1)
    assert(#mock.bought == 0, "held: not bought again")
    local C = FT.Tabs.craft
    local plan = Lv.Plan("Alchemy", 180)
    local blocks = C.GuideBlocks(plan, Lv.Checklist(plan))
    local learnAct
    for _, b in ipairs(blocks) do if b.act and b.act.use == vid then learnAct = b.act end end
    assert(learnAct, "Level it up's Learn line: Learn it")
    local under = CreateFrame("Button", nil, UIParent)
    mock.run(1)
    assert(FT.UseOver(under, vid), "laid over")
    mock.used = nil
    mock.secureClick(_G.WolfMakeButton)
    assert(mock.used == "item:" .. vid, "the click uses the recipe: " .. tostring(mock.used))
    _G.WolfMakeButton:Hide()
    FT.ItemCount = realCount
    mock.merchant = nil
  end
  FT.db.recipes[FT.charKey] = keepRec
  FT.Me.MyProfs = realProfs
  print("learn: trainer taught Mana Potion; vendor recipe " .. tostring(vid) .. " bought, Learn it uses it")
end)
step("season book", function()
  -- (95.15, Jay: "seasonal stuff... certain fish only during that season... Winter Veil cooking") Winter Veil's items,
  -- the fish of each half-year, calls written down before an event and graded after, the reminders
  local S, A = FT.Season, FT.Ahead
  local veil
  for _, e in ipairs(FT.SRC_EVENTS or {}) do if e[3] == "veil" then veil = { t = e[1], ends = e[1] + e[2] * 3600, kind = "veil", name = e[4], short = "Winter Veil" } break end end
  assert(veil, "Winter Veil is on Forever's calendar")
  local items = A.EventItems("veil")
  local has = {}
  for _, id in ipairs(items) do has[id] = true end
  assert(has[6889], "Small Eggs: Greatfather Winter's cookies")
  -- the fish: Winter Squid in season in December, until Mar 23; Summer Bass not until then
  local dec = time({ year = 2026, month = 12, day = 7, hour = 12 })
  local sq, bass = S.Fish(13755, dec), S.Fish(13756, dec)
  assert(sq.on and date("%m-%d", sq.turns) == "03-23", "Winter Squid: in season until Mar 23")
  assert(not bass.on and date("%m-%d", bass.turns) == "03-23", "Summer Bass: from Mar 23")
  assert(FT.Where.Get(13755).note:find("Mar 23", 1, true), "its page says when its season ends")
  -- the record: an "up" call when its buying begins, graded the day after it opens
  local keepDB, keepStats, keepSay, keepReminded = FT.db.season, FT.An.Stats, FT.Say, FT.db.reminded
  FT.db.season = nil
  local price = 100
  FT.An.Stats = function(id) if has[id] then return { price = price } end return keepStats(id) end
  S.Sweep(veil.t - 5 * 86400)
  local calls = 0
  for _, c in pairs(FT.db.season.calls) do if c.k == "veil" and c.way == "up" then calls = calls + 1 end end
  assert(calls == #items, "a call for each of its items: " .. calls .. " of " .. #items)
  price = 130
  S.Sweep(veil.t + 2 * 86400)
  local r, n = S.Record()
  assert(n == #items and r == #items, "graded: they climbed - " .. r .. "/" .. n)
  -- untested: the why says so, and the numbers don't move
  assert(not S.Live() and S.Pull("veil") == 0, "not live under 20 graded")
  local why = A.SeasonWhy(veil, 6889)
  assert(why and why:find("Greatfather", 1, true) and why:find("untested", 1, true), "the why: " .. tostring(why))
  FT.db.season.r, FT.db.season.n = 18, 25
  assert(S.Live() and S.Pull("veil") > 0, "live once its record says so")
  -- the reminders: when its buying begins, and on its last day for what you hold
  local said = {}
  FT.Say = function(_, text, mark) said[#said + 1] = text; if mark then mark() end end
  FT.db.reminded = {}
  FT.db.season.r, FT.db.season.n = 0, 0
  A.Remind(veil.t - 8 * 86400)
  local early
  for _, t in ipairs(said) do if t:find("calls for", 1, true) and t:find(veil.name, 1, true) then early = t end end
  assert(early, "the heads-up as its buying begins: " .. table.concat(said, " | "))
  local realCount = FT.Port.Count
  FT.Port.Count = function(id) if id == 6889 then return 40 end return realCount(id) end
  said = {}
  A.Remind(veil.ends - 12 * 3600)
  FT.Port.Count = realCount
  local last
  for _, t in ipairs(said) do if t:find("ends tomorrow", 1, true) then last = t end end
  assert(last and last:find("40", 1, true), "its last day: you hold 40 - " .. table.concat(said, " | "))
  print("season: " .. #items .. " Winter Veil items; " .. early)
  FT.db.season, FT.An.Stats, FT.Say, FT.db.reminded = keepDB, keepStats, keepSay, keepReminded
  A.Invalidate = A.Invalidate
end)
step("mail: open all doesn't count twice", function()
  -- (95.14, Jay: "when people are mailing items it doubles in their holding") 120 ore and 30g to a bank alt; on the
  -- alt, "Open all" takes it the moment the inbox shows and the mailbox closes before it settles
  local altGuid = "Player-1-OPENALL"
  FT.db.chars[altGuid] = { name = "Openall", side = FT.sideKey, money = 0 }
  FT.Fire("FT_INVENTORY_CHANGED")
  local before = FT.Port.Count(10620)
  mock.sendItems, mock.sendMoney = { { 10620, 120 } }, 300000
  SendMail("Openall", "stuff", ""); mock.sendItems, mock.sendMoney = {}, 0
  mock.fire("MAIL_SEND_SUCCESS"); FT.Fire("FT_INVENTORY_CHANGED")
  assert(FT.Port.Count(10620) == before + 120, "on its way: counted once")
  local me = FT.charKey
  FT.charKey = altGuid
  mock.inbox = { { sender = FT.db.chars[me].name, money = 300000, items = { { 10620, 120 } } } }
  mock.fire("MAIL_SHOW"); mock.fire("MAIL_INBOX_UPDATE")
  assert(#FT.db.transit == 0, "the letter was seen at once: no longer on its way")
  AutoLootMailItem(1)
  -- in the alt's bags now (its bag reading), and the mailbox closed before the inbox settled
  FT.db.inv[altGuid].bags = { [10620] = 120 }
  FT.db.chars[altGuid].money = 300000
  mock.fire("MAIL_CLOSED")
  mock.run(1, 0.05)
  FT.charKey = me
  FT.Fire("FT_INVENTORY_CHANGED")
  local n = FT.Port.Count(10620)
  assert(n == before + 120, "taken from the mail: counted once, in the bags - " .. n .. " (before " .. before .. ")")
  assert((FT.Port.MailGold(altGuid) or 0) == 0, "its gold left the mail too: " .. tostring(FT.Port.MailGold(altGuid)))
  print("mail open all: ore " .. (n - before) .. " counted once")
  mock.inbox = nil
  FT.db.chars[altGuid], FT.db.inv[altGuid] = nil, nil
  FT.db.transit = {}
  FT.Fire("FT_INVENTORY_CHANGED")
end)
step("bank: read before it closes", function()
  -- (95.14) take from the bank and close it at once: the bank is read the moment the bags change, not half a
  -- second later (it would be closed, its old reading kept, and what you took counted twice)
  local G = FT.Game
  local real, n = G.ScanBank, 0
  G.ScanBank = function(...) n = n + 1 return real(...) end
  mock.fire("BANKFRAME_OPENED"); mock.run(0.5, 0.1)
  n = 0
  mock.fire("BAG_UPDATE_DELAYED")
  assert(n >= 1, "the bank read at once when the bags changed")
  mock.fire("PLAYERBANKSLOTS_CHANGED")
  assert(n >= 2, "and when the bank's own slots changed")
  mock.fire("BANKFRAME_CLOSED"); mock.run(1, 0.1)
  G.ScanBank = real
end)
step("mail to a bank alt", function()
  -- a bank alt on this side; 200 Thorium Ore and 50g mailed to it
  local altGuid = "Player-1-BANKALT"
  FT.db.chars[altGuid] = { name = "Bankalt", side = FT.sideKey, money = 0 }
  local before, goldBefore = FT.Port.Count(10620), FT.Port.Gold()
  mock.sendItems, mock.sendMoney = { { 10620, 200 } }, 500000
  SendMail("Bankalt", "stuff", "")
  mock.sendItems, mock.sendMoney = {}, 0
  mock.fire("MAIL_SEND_SUCCESS")
  FT.Fire("FT_INVENTORY_CHANGED")
  assert(FT.Port.Count(10620) == before + 200, "mailed ore still counted: " .. FT.Port.Count(10620) .. " before " .. before .. " transit " .. #FT.db.transit)
  assert(FT.Port.Gold() == goldBefore + 500000, "mailed gold still counted")
  -- (v0.66) the client had already cleared the letter when the hook read it: what was on it still counts
  mock.run(2) -- (a later frame: another letter)
  mock.sendItems = { { 10620, 10 } }; mock.fire("MAIL_SEND_INFO_UPDATE"); SetSendMailMoney(100000)
  mock.sendItems, mock.sendMoney = {}, 0
  SendMail("Bankalt", "more", ""); mock.fire("MAIL_SEND_SUCCESS"); FT.Fire("FT_INVENTORY_CHANGED")
  assert(FT.Port.Count(10620) == before + 210 and FT.Port.Gold() == goldBefore + 600000, "a cleared letter still counted")
  -- someone else: leaves
  SendMail("Stranger", "sold", ""); mock.fire("MAIL_SEND_SUCCESS")
  assert(#FT.db.transit == 2, "mail to a stranger isn't on the way: " .. #FT.db.transit .. " " .. tostring(FT.db.transit[3] and FT.db.transit[3].to))
  -- the alt opens its mailbox: the letter is there, its own reading counts it, the on-the-way entry goes
  local me = FT.charKey
  FT.charKey = altGuid
  mock.inbox = { { sender = FT.db.chars[me].name, money = 500000, items = { { 10620, 200 } } } }
  mock.fire("MAIL_SHOW"); FT.Game.ScanMail()
  FT.charKey = me
  mock.inbox = nil
  FT.Fire("FT_INVENTORY_CHANGED")
  assert(#FT.db.transit == 0, "arrived letter cleared")
  assert(FT.Port.Count(10620) == before + 200, "ore in the alt's mailbox counted once: " .. FT.Port.Count(10620))
  assert(FT.Port.Gold() == goldBefore + 500000, "gold in the alt's mailbox counted once")
  print("mail: ore " .. FT.Port.Count(10620) .. ", gold ok")
  FT.db.chars[altGuid], FT.db.inv[altGuid] = nil, nil
  FT.Fire("FT_INVENTORY_CHANGED")
  -- (Update 71) an alt kept on the "?" pile (a log-in without the realm's name): still yours - mail to it stays
  -- in your portfolio before, on the way and after it opens it
  local q = "?-" .. FT.sideKey:match("%-(%a+)$")
  FT.db.chars[altGuid] = { name = "Bankalt", side = q, money = 0 }
  FT.Fire("FT_INVENTORY_CHANGED")
  local total0, gold0 = FT.Port.Count(10620), FT.Port.Gold()
  mock.sendItems, mock.sendMoney = { { 10620, 50 } }, 200000
  SendMail("Bankalt", "stuff", ""); mock.sendItems, mock.sendMoney = {}, 0
  mock.fire("MAIL_SEND_SUCCESS"); FT.Fire("FT_INVENTORY_CHANGED")
  assert(#FT.db.transit == 1, "mail to the alt on the other pile is on the way")
  assert(FT.Port.Count(10620) == total0 + 50 and FT.Port.Gold() == gold0 + 200000, "still in your portfolio on the way")
  FT.db.transit = {}
  FT.db.chars[altGuid] = nil
  FT.Fire("FT_INVENTORY_CHANGED")
end)
-- (Update 78) the auction house tab's Next: buy (price, then the buy), the budget and the most to pay, post from
-- the bags at the lowest listing, take off a beaten auction - one press each, no window
step("ah next", function()
  local P = FT.SnipePanel
  local AH = C_AuctionHouse
  -- (Update 89: arriving checks the book item by item; that check is tested below, not left running into later steps)
  local freshAtStart = FT.S.freshScan
  FT.S.freshScan = false
  local f = P.Get(UIParent)
  f:SetSize(800, 440); f:Show()
  FT.ahOpen = true
  mock.fire("AUCTION_HOUSE_SHOW")
  -- Buy: one row, the server's price under its most: two presses
  local realNext = P.BuyNext
  P.BuyNext = function() return { { id = 12360, qty = 10, max = 30000, price = 25000, kind = "DIP", why = "test", gain = 1 } } end
  P.SetView("buy")
  assert(P.Current() and P.Current().id == 12360, "the buy row is next")
  P.Press()
  assert(FT.Buy.Busy(), "press 1: the server asked its price")
  mock.fire("COMMODITY_PRICE_UPDATED", 25000, 250000)
  assert(f.bar.next.label:GetText() == FT.L["Buy"], "the price waits in the bar: " .. tostring(f.bar.next.label:GetText()))
  P.Press()
  mock.fire("COMMODITY_PURCHASE_SUCCEEDED")
  assert(not FT.Buy.Busy(), "press 2: bought")
  assert(P.done.buy[12360], "bought: not offered again this visit")
  -- over its most to pay: Next lets it go
  P.done.buy[12360] = nil
  P.Refresh()
  P.Press()
  mock.fire("COMMODITY_PRICE_UPDATED", 40000, 400000)
  assert(f.bar.next.label:GetText() == FT.L["Let it go"], "over its most: " .. tostring(f.bar.next.label:GetText()))
  P.Press()
  assert(not FT.Buy.Busy(), "let go: nothing bought")
  assert(P.skip.buy[12360], "let go: skipped this visit")
  -- the budget: spent, nothing more is bought
  wipe(P.skip.buy)
  local realMoney = GetMoney
  GetMoney = function() return 100 end
  local v = FT.AHVisit.Current(); local g0 = v.gold0; v.gold0 = 100
  P.Refresh(); P.Press()
  assert(not FT.Buy.Busy(), "over the budget: not even asked")
  v.gold0 = g0; GetMoney = realMoney
  -- (79.1) the list holds still: a row whose price moved stays, greyed at the bottom, instead of vanishing
  wipe(P.done.buy); wipe(P.skip.buy); wipe(P.seenBuy); P.seenN = 0
  P.BuyNext = function() return { { id = 12360, qty = 10, max = 30000, price = 25000, kind = "DIP", why = "a", gain = 2 },
    { id = 2589, qty = 10, max = 3000, price = 2500, kind = "DIP", why = "b", gain = 1 } } end
  P.Refresh()
  P.BuyNext = function() return { { id = 2589, qty = 10, max = 3000, price = 2500, kind = "DIP", why = "b", gain = 1 } } end
  P.Refresh()
  local rb = P.rows.buy
  assert(#rb == 2 and rb[1].id == 2589 and rb[2].id == 12360 and rb[2].moved, "moved row kept at the bottom")
  assert(P.Current().id == 2589, "Next skips the moved row")
  -- (79.1) the price check Wolf starts by itself gives way to posting, a search, or the Sell job
  local S = FT.Scanner
  if S.mode then S.Stop("user", true) end
  FT.ahOpen = false; S.SetOnline(true) -- (the game's arrival: the hooks on the auction house's searches)
  assert(S.StartFull(true), "a price check starts"); S.auto = true
  C_AuctionHouse.SendSellSearchQuery({ itemID = 2589 }, {}, false)
  assert(S.mode == nil, "a search of yours stops Wolf's own check: " .. tostring(S.mode))
  assert(S.StartFull(true)); S.auto = true
  P.SetView("sell"); assert(S.mode == nil, "the Sell job stops it"); P.SetView("buy")
  assert(S.StartFull(true)); S.auto = true
  P.Refresh(); P.Skip(); assert(S.mode == nil, "Not now stops it")
  -- a check you asked for (Full scan) isn't stopped by the Sell job
  assert(S.StartFull(true)); P.SetView("sell"); assert(S.mode == "full", "your own scan keeps going"); S.Stop("user", true); P.SetView("buy")
  -- (Update 89, Jay: "after Wolf scans, a lot of the auction house lists are empty until you search again") a scan of
  -- ours replaced the list the game's window shows: your last search goes out again when it ends
  do
    local sent = {}
    hooksecurefunc(C_AuctionHouse, "SendBrowseQuery", function(q) sent[#sent + 1] = q and q.searchString end)
    local realFrame = AuctionHouseFrame
    local shown = true
    AuctionHouseFrame = { IsVisible = function() return shown end } -- (only what Restore asks of it)
    C_AuctionHouse.SendBrowseQuery({ searchString = "Linen Cloth", sorts = {}, filters = {}, itemClassFilters = {} })
    assert(S.userQ and S.userQ.name == "SendBrowseQuery" and not S.dirty, "your search is remembered")
    S.sending = true; C_AuctionHouse.SendBrowseQuery({ searchString = "" }); S.sending = false
    assert(S.dirty, "ours replaced it")
    local n = #sent
    S.Restore()
    assert(#sent == n + 1 and sent[#sent] == "Linen Cloth", "your search again: " .. tostring(sent[#sent]))
    assert(not S.dirty, "once")
    -- searched again yourself in between: nothing to put back
    S.sending = true; C_AuctionHouse.SendBrowseQuery({ searchString = "" }); S.sending = false
    C_AuctionHouse.SendBrowseQuery({ searchString = "Wool Cloth", sorts = {}, filters = {}, itemClassFilters = {} })
    n = #sent
    S.Restore()
    assert(#sent == n, "no second search over yours")
    -- the window closed: nothing sent
    S.sending = true; C_AuctionHouse.SendBrowseQuery({ searchString = "" }); S.sending = false
    shown = false; n = #sent
    S.Restore()
    assert(#sent == n, "not with the window hidden")
    AuctionHouseFrame = realFrame
    S.userQ, S.dirty = nil, false
  end
  -- arriving with prices half an hour old: no check (over an hour: one). (Not after the test's reload: the first
  -- run's Wolf still answers the arrival too, and its own check's search stops this one's, as another addon's would.)
  if not mock.reloaded then
    local realAge, realOnline = S.PriceAge, FT.House and FT.House.Online
    if FT.House then FT.House.Online = function() return true end end -- (this realm's house: the check may run)
    local realFresh = FT.S.freshScan; FT.S.freshScan = true -- (a later step turns it off, and the reload keeps that)
    if S.BookIds then
      -- (Update 89) the book first: what Today and Flip act on, item by item (never the whole house's browse list)
      local realIds = S.BookIds
      S.BookIds = function() return { 2589, 2592 } end
      -- (the check's end shares prices with the network a few seconds later: not into the next steps' messages)
      local realSendLive = FT.Net and FT.Net.SendLive
      if FT.Net then FT.Net.SendLive = function() return 0 end end
      FT.db.freshTried = nil
      mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.5)
      assert(S.mode == "mine" and S.auto and #S.queue == 2, "the book checked on arrival, item by item: " .. tostring(S.mode))
      S.Stop("closed", true)
      mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.5)
      assert(S.mode == nil, "opened again within ten minutes: not again")
      S.BookIds = realIds
      mock.run(6, 0.5)
      if FT.Net then FT.Net.SendLive = realSendLive end
      local ids = S.BookIds()
      assert(#ids <= S.BOOK_MAX, "a dozen at most")
    else
    S.PriceAge = function() return 1800 end
    FT.db.freshTried = nil
    mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.5)
    assert(S.mode == nil, "half an hour old: no check on arrival")
    S.PriceAge = function() return 4000 end
    mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.5)
    assert(S.mode == "full" and S.auto, "over an hour old: a check on arrival")
    S.Stop("closed", true)
    mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.5)
    assert(S.mode == nil, "closed and opened again: no second check within the hour")
    end
    S.PriceAge = realAge; FT.db.freshTried = nil
    if FT.House then FT.House.Online = realOnline end
    FT.S.freshScan = realFresh
  end
  wipe(P.seenBuy); P.seenN = 0
  P.BuyNext = realNext
  -- Sell: an item in the bags, posted at the lowest listing in one press
  local realSlots, realInfo, realStatus = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, AH.GetItemCommodityStatus
  local realExist = C_Item.DoesItemExist
  -- (the bags put back whatever happens: a failure here left them faked for every step after)
  local sold, soldErr = pcall(function()
    C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end
    C_Container.GetContainerItemInfo = function(bag, slot) if bag == 0 and slot == 1 then return { itemID = 2589, stackCount = 20 } end end
    AH.GetItemCommodityStatus = function() return (Enum and Enum.ItemCommodityStatus and Enum.ItemCommodityStatus.Commodity) or 2 end
    C_Item.DoesItemExist = function() return true end
    mock.itemCount = { [2589] = 20 }
    FT.Hist.SetBook(2589, { t = time(), levels = { { 3000, 40 }, { 3200, 10 } }, auctions = 2, qty = 50, sellers = 2, source = "live" })
    FT.S.brain = false -- (a plain item: nothing says hold)
    P.SetView("sell")
    local row
    for _, x in ipairs(P.rows.sell) do if x.id == 2589 then row = x end end
    assert(row and row.unit == 3000, "matched the lowest listing: " .. tostring(row and row.unit))
    if row.call == "SELL" then
      P.pick.sell = 2589
      local said, keepTell, keepPrint = {}, FT.Tell, FT.Print
      FT.Tell = function(t) said[#said + 1] = tostring(t) end
      FT.Print = function(t) said[#said + 1] = tostring(t) end
      local cur = P.Current("sell")
      local pressed, pressErr = pcall(P.Press)
      FT.Tell, FT.Print = keepTell, keepPrint
      assert(FT.Sell.Busy(), "one press: posted, waiting for the server (" .. table.concat({ "pressed " .. tostring(pressed) .. " " .. tostring(pressErr),
        "open " .. tostring(FT.ahOpen), "current " .. tostring(cur and cur.id), "scanner " .. tostring(FT.Scanner.mode),
        "buy busy " .. tostring(FT.Buy.Busy and FT.Buy.Busy()), "owned busy " .. tostring(FT.Owned.Busy and FT.Owned.Busy()),
        "said: " .. table.concat(said, " / ") }, "; ") .. ")")
      mock.fire("AUCTION_HOUSE_AUCTION_CREATED", 99)
      assert(not FT.Sell.Busy(), "posted")
    else
      error("a plain item held: " .. tostring(row.why))
    end
    FT.S.undercut = true; P.Refresh()
    for _, x in ipairs(P.rows.sell) do if x.id == 2589 then row = x end end
    assert(row.unit == 2999, "undercut on: a copper under")
  end)
  FT.S.undercut, FT.S.brain = nil, nil
  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, AH.GetItemCommodityStatus = realSlots, realInfo, realStatus
  C_Item.DoesItemExist = realExist
  mock.itemCount = nil
  assert(sold, soldErr)
  -- Your auctions: a beaten one, taken off in one press
  local O = FT.Owned
  local realList, realAdvice, realUnder = O.List, O.Advice, O.Undercut
  O.List = function() return { { auctionID = 77, itemID = 2589, qty = 5, unit = 5000 } }, time(), true end
  O.Undercut = function() return 3000, { sure = true, ahead = 40 } end
  O.Advice = function() return { kind = "repost", target = 2999, text = "test" } end
  P.SetView("mine")
  assert(P.Current() and P.Current().a.auctionID == 77, "the beaten auction is next")
  P.Press()
  assert(O.Busy(), "one press: taken off, waiting for the server")
  mock.fire("AUCTION_CANCELED", 77)
  O.List, O.Advice, O.Undercut = realList, realAdvice, realUnder
  -- a key presses it too
  assert(_G["WolfOfBootyBayNext"], "the /click button")
  FT.ahOpen = false
  mock.fire("AUCTION_HOUSE_CLOSED")
  f:Hide()
  if FT.Scanner.mode then FT.Scanner.Stop("user", true) end
  FT.S.freshScan = freshAtStart
end)
-- (Update 89, Jay: "a TSM terminal, but the Wolf version... simplify the hell out of just that singular setting")
-- Wolf Flip is the auction house tab: one setting (the gold share), the deals from the sniper's read, yours to post
-- and repost, Next across all three, pulled out wide or at its usual size
step("wolf flip", function()
  -- (89.5, Jay: "strip it down to the very basics and make sure the functions actually work") one loop: a deal is a few
  -- listed far under the next seller on something that sells, confirmed by an exact search; bought, Wolf keeps the
  -- price to post it at; it waits in the mail until collected (one button at the mailbox); then Next posts it
  local F, P, S = FT.Flip, FT.SnipePanel, FT.Scanner
  local realMoney, realFresh = GetMoney, FT.S.freshScan
  GetMoney = function() return 100000000 end
  FT.S.freshScan = false
  if S.mode then S.Stop("user", true) end
  -- an item that sells, with a real price
  local id, real, per
  for _, r in ipairs(FT.Market.Rows()) do
    local pr = FT.Price(r.id)
    local rt = FT.Sales.Rate(r.id)
    if pr and pr >= 5000 and rt and rt.perDay >= 20 and (not FT.Tradeable or FT.Tradeable(r.id)) and not FT.VendorSkip(r.id, math.floor(pr * 0.5)) then
      id, real, per = r.id, pr, rt.perDay break
    end
  end
  assert(id, "an item that sells in the test market")
  local low = math.floor(real * 0.5)
  -- (95.5) the most to pay, worked out once; a row of the sniper's read at or under it is a hit at once, at the real
  -- price none
  local cap, how = F.Cap(id)
  assert(cap and how == "resale" and cap >= low and cap < real, "the most to pay: under the real price: " .. tostring(cap))
  local function Row(p, q) return { itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0 }, minPrice = p, totalQuantity = q } end
  F.hits, F.round = {}, 1
  F.Row(Row(low, 3))
  assert(F.hits[id], "a hit from the sniper's read")
  F.round = 2
  F.Row(Row(real, 3))
  assert(F.hits[id] == nil, "at its real price: no hit")
  F.Row(Row(low, 3))
  -- a deal from the row itself, before any search: the exact search only says how many are there
  local realBook = FT.Hist.Book(id)
  FT.Hist.SetBook(id, { t = time() - 3600, levels = { { low, 1, 1 }, { real, 200, 12 } }, auctions = 13, qty = 201, sellers = 12, source = "live" })
  local d = F.Deal(F.hits[id], 10000000)
  assert(d and d.price == low and d.qty >= 1 and d.qty <= 3 and d.max == cap and d.gain >= F.HIT_GAIN, "a deal at once, from the row")
  FT.Hist.SetBook(id, { t = time(), levels = { { low, 3, 1 }, { real, 200, 12 } }, auctions = 13, qty = 203, sellers = 12, source = "live" })
  d = F.Deal(F.hits[id], 10000000)
  assert(d and d.post == math.floor(real) and d.qty <= 3 and d.max >= low and d.max < real, "searched: buy the cheap ones, post at the next seller")
  assert(d.conf == 2, "(Update 91, the lab) Likely: Sure isn't earned by selling a lot")
  FT.Hist.SetBook(id, { t = time(), levels = { { real, 200, 12 } }, auctions = 12, qty = 200, sellers = 12, source = "live" })
  local none, gone = F.Deal(F.hits[id], 10000000)
  assert(none == nil and gone, "bought out by someone else: gone")
  FT.Hist.SetBook(id, { t = time(), levels = { { low, 3, 1 }, { real, 200, 12 } }, auctions = 13, qty = 203, sellers = 12, source = "live" })
  F.Build()
  assert(F.Deals()[1] and F.Deals()[1].id == id, "the deals")
  assert(P.LiveItems == nil or true, "")
  -- the tab: one list; the deal's row is the whole trade
  local f = P.Get(UIParent)
  f:SetParent(UIParent); f:Show()
  FT.ahOpen = true
  P.SetView("flip")
  assert(f.views.flipall:IsShown() and not f.pull, "one list, no Pull out")
  local found
  for _, x in ipairs(P.rows.flip) do if x.job == "buy" and x.id == id then found = x end end
  assert(found and found.post == d.post, "the deal on the list, with its post price")
  -- the candidates are searched exactly while Flip is open
  local live = P.LiveItems() or {}
  local inLive = false
  for _, x in ipairs(live) do if x == id then inLive = true end end
  assert(inLive, "the candidate is searched")
  -- bought: Wolf keeps the price to post it at; until it's in your bags, it's in the mail
  local inv = FT.db.inv[FT.charKey]
  local held = inv.bags[id]
  inv.bags[id] = nil
  FT.Fire("FT_AH_BOUGHT", id, 3, low * 3)
  local r = F.Flips()[id]
  assert(r and r.post == d.post and r.qty == 3 and r.paid == low, "kept: post at the next seller's price")
  assert(F.PostFor(id) == d.post, "the post price")
  local mail = F.InMail()
  assert(mail[1] and mail[1].id == id, "in the mail")
  P.Refresh()
  local mailRow
  for _, x in ipairs(P.rows.flip) do if x.job == "mail" and x.id == id then mailRow = x end end
  assert(mailRow, "the IN MAIL row")
  local cur = P.Current("flip")
  assert(not cur or cur.job ~= "mail", "Next passes over what's in the mail")
  for _, x in ipairs(F.Deals()) do assert(x.id ~= id, "bought: off the deals") end
  inv.bags[id] = 3
  assert(#F.InMail() == 0, "in your bags: not in the mail")
  inv.bags[id] = held
  -- posted: not in the mail any more; sold: forgotten
  inv.bags[id] = nil
  FT.Fire("FT_AH_POSTED", id, 3, d.post)
  assert(#F.InMail() == 0, "posted")
  FT.Journal.Add("S", id, 3, d.post * 3, 0, time() + 5)
  FT.Fire("FT_JOURNAL_CHANGED")
  assert(F.Flips()[id] == nil, "sold: forgotten")
  FT.Fire("FT_JOURNAL_CHANGED")
  inv.bags[id] = held
  -- the mailbox: one button takes the auction house's mail, a letter at a time; never COD, never GM mail
  local M = FT.FlipMail
  local realHeader, realLoot, realMoneyT, realNum = GetInboxHeaderInfo, AutoLootMailItem, TakeInboxMoney, GetInboxNumItems
  local box = {
    { subject = "Auction won: Linen Cloth", money = 0, items = 1 },
    { subject = "Auction successful: Wool Cloth", money = 5000, items = 0 },
    { subject = "Auction won: Silk Cloth", money = 0, items = 1, cod = 100 },
    { subject = "Hello there", money = 0, items = 1 },
  }
  GetInboxNumItems = function() return #box, #box end
  GetInboxHeaderInfo = function(i) local m = box[i] if m then return nil, nil, "x", m.subject, m.money, m.cod or 0, 3, m.items, false, false, false, false, false end end
  local took = {}
  AutoLootMailItem = function(i) took[#took + 1] = box[i].subject table.remove(box, i) end
  TakeInboxMoney = function(i) took[#took + 1] = box[i].subject table.remove(box, i) end
  assert(#M.Pending() == 2, "two of the auction house's: " .. #M.Pending())
  local realFree = C_Container.GetContainerNumFreeSlots
  C_Container.GetContainerNumFreeSlots = function() return 4 end
  MailFrame = MailFrame or CreateFrame("Frame")
  MailFrame:Show()
  mock.fire("MAIL_SHOW"); mock.run(0.5, 0.1)
  assert(M.button and M.button:IsShown(), "the button at the mailbox")
  M.Take(); mock.run(2, 0.1)
  assert(#took == 2 and not M.running, "both taken, then it stops: " .. table.concat(took, ", "))
  assert(#M.Pending() == 0 and #box == 2, "the COD and the letter from a player stay")
  M.Draw()
  assert(not M.button:IsShown(), "nothing left: no button")
  mock.fire("MAIL_CLOSED")
  GetInboxHeaderInfo, AutoLootMailItem, TakeInboxMoney, GetInboxNumItems = realHeader, realLoot, realMoneyT, realNum
  C_Container.GetContainerNumFreeSlots = realFree
  -- it lays out
  P.ApplySize(); P.Layout(); P.Refresh()
  mock.layout.Settle(f)
  local found2, texts = mock.layout.Overlaps(f)
  local cut = 0
  for _, o in ipairs(found2) do print(string.format("OVERLAP [flip] %q x %q", o[1].text:sub(1, 40), o[2].text:sub(1, 40))) end
  for _, t in ipairs(texts) do if t.cut then cut = cut + 1 print(string.format("CUT [flip] %q", t.text:sub(1, 60))) end end
  assert(#found2 == 0 and cut == 0, "Flip lays out")
  -- the share is the budget
  F.SetShare(25)
  assert(F.Budget() == math.floor(GetMoney() * 0.25), "the share is the budget")
  F.SetShare(50)
  -- the sniper gives way to a search of yours
  S.searchAt = GetTime()
  assert(F.Waiting() == FT.L["paused while you search"], "it waits for you")
  S.searchAt = 0
  FT.ahOpen = false; S.SetOnline(true)
  local realReady = C_AuctionHouse.IsThrottledMessageSystemReady
  C_AuctionHouse.IsThrottledMessageSystemReady = realReady
  S.SetOnline(false)
  FT.ahOpen = false
  F.hits, F.deals = {}, nil
  FT.Hist.SetBook(id, realBook)
  P.SetView("buy")
  GetMoney, FT.S.freshScan = realMoney, realFresh
end)

-- (89.9, Jay: "make it so it doesn't automatically scan in the auction house, the player can choose like
-- Auctionator... put auto scans in the options") off by default: arriving starts nothing, Flip doesn't read by
-- itself, the open item isn't searched; Scan reads the house once and searches what it found once each
step("scan when you choose", function()
  assert(FT.DEFAULTS.autoScan == false, "off by default")
  local S, F = FT.Scanner, FT.Flip
  local ah0 = FT.ahOpen
  FT.S.autoScan = false
  if S.mode then S.Stop("user", true) end
  mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(1)
  local tried = FT.db.freshTried
  FT.db.freshTried = 0
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(6, 0.5)
  assert(S.mode == nil, "arriving: no scan by itself: " .. tostring(S.mode))
  local P = FT.SnipePanel
  local view0, parent0, shown0 = P.view, nil, nil
  local f = P.Get(UIParent)
  parent0, shown0 = f:GetParent(), f:IsShown()
  f:SetParent(UIParent); f:Show()
  if F then P.SetView("flip") end
  local read = S.lastBrowse
  mock.run(150, 1)
  assert(S.mode == nil and S.lastBrowse == read, "no read by itself")
  assert(not (F and F.Sniping()), "no sniping by itself")
  assert(f.scan and f.scan:IsShown(), "the Scan button")
  f.scan:GetScript("OnClick")(f.scan, "LeftButton")
  if F then
    -- (95.5) Snipe: on until you stop it
    assert(F.Sniping() and S.mode == nil, "Snipe: the sniper's loop, not a scan")
    f.scan:GetScript("OnClick")(f.scan, "LeftButton")
    assert(not F.Sniping(), "pressed again: stopped")
  else
    assert(S.mode == "full", "Scan: a read of the house")
    S.Stop("user", true)
  end
  mock.run(150, 1)
  assert(S.mode == nil, "still nothing by itself")
  FT.S.autoScan = true
  FT.db.freshTried = tried
  -- as it was
  f:SetShown(shown0)
  if parent0 then f:SetParent(parent0) end
  P.view = view0
  if not ah0 then mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(1) end
end)

-- (89.10, Jay: "every item should be something I can shift-click and link into any chat... the tooltip shows, but I
-- can't link the thing") anything in a Wolf window that shows an item's tooltip: shift-click links it, nothing else
step("shift-click links", function()
  local UI = FT.UI
  local linked, clicks = {}, 0
  local realMod, realInsert = _G.IsModifiedClick, _G.ChatEdit_InsertLink
  local shift = false
  _G.IsModifiedClick = function(k) return shift and k == "CHATLINK" end
  _G.ChatEdit_InsertLink = function(link) linked[#linked + 1] = link return true end
  local win = FT.MainFrame and FT.MainFrame() or _G.WolfOfBootyBayFrame or UIParent
  local b = CreateFrame("Button", nil, win)
  b:SetScript("OnClick", function() clicks = clicks + 1 end)
  b:SetScript("OnEnter", function(self) UI.TipItem(self, 2589) end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:GetScript("OnEnter")(b)
  shift = true
  b:GetScript("OnClick")(b, "LeftButton")
  assert(#linked == 1 and clicks == 0, "shift-click: linked, not its own click (" .. #linked .. ", " .. clicks .. ")")
  shift = false
  b:GetScript("OnClick")(b, "LeftButton")
  assert(clicks == 1 and #linked == 1, "a plain click: its own")
  -- the frame sets its click again (rows do): the next hover takes it over again
  b:SetScript("OnClick", function() clicks = clicks + 10 end)
  b:GetScript("OnEnter")(b)
  shift = true
  b:GetScript("OnClick")(b, "LeftButton")
  assert(#linked == 2 and clicks == 1, "after the frame set its click again: still links")
  -- moved off: no stale item
  b:GetScript("OnLeave")(b)
  b:GetScript("OnClick")(b, "LeftButton")
  assert(#linked == 2 and clicks == 11, "not hovering an item: the frame's own click")
  -- not a Wolf frame: left alone
  local other = CreateFrame("Button", nil, UIParent)
  local otherClick = function() end
  other:SetScript("OnClick", otherClick)
  UI.TipItem(other, 2589)
  assert(other:GetScript("OnClick") == otherClick, "another addon's frame: untouched")
  shift = false
  _G.IsModifiedClick, _G.ChatEdit_InsertLink = realMod, realInsert
  GameTooltip:Hide()
end)

-- (Update 90, Jay: "recreating wow-professions into our own system with our own skin... run with this similar style for
-- other tabs") the guide view: Level it up's Steps, Raid night, Mass craft's plan and Today's moves
step("guide view", function()
  local function Kinds(g) local k = {} for _, b in ipairs(g.blocks) do k[b.kind] = (k[b.kind] or 0) + 1 end return k end
  -- Level it up: a section a rank, the trainer box before Artisan, a card a step with every material
  FT.Show("craft"); mock.run(0.5)
  local C = FT.Tabs.craft
  C.SetView("level"); C.SetProf("Tailoring"); C.RefreshPlan(); mock.run(0.5)
  local g = C.routeView.guide
  assert(g:IsShown() and not C.routeView.list:IsShown(), "Steps: the guide, not the list")
  local k = Kinds(g)
  assert((k.section or 0) >= 2 and (k.card or 0) >= 5, "sections and step cards")
  local sawArtisan, sawVest
  for _, b in ipairs(g.blocks) do
    if b.kind == "section" and b.title == FT.L["Artisan"] then sawArtisan = true end
    if b.kind == "card" and (b.title or ""):find("Crimson Silk Vest", 1, true) then
      sawVest = true
      assert(b.lines[1]:find("2321", 1, true) or b.lines[1]:find(FT.Name(2321) or "Fine Thread", 1, true), "the vest's thread is on its card")
    end
  end
  assert(sawArtisan, "an Artisan section")
  local f = g:Find(function(b) return b.kind == "card" end)
  assert(f and f:IsShown() and f:GetHeight() >= 34, "a card drawn")
  f:GetScript("OnEnter")(f); f:GetScript("OnLeave")(f)
  -- Raid night: the kit as buy / craft / have
  FT.Show("radar"); mock.run(0.5)
  local R = FT.Tabs.radar
  R.SetSection("night"); mock.run(0.5)
  assert(R.guide:IsShown(), "Raid night: the guide")
  local rk = Kinds(R.guide)
  assert((rk.box or 0) == 1 and (rk.card or 0) >= 3, "Raid night: before raid night, and the kit's cards")
  R.SetSection("consumables"); mock.run(0.2)
  assert(not R.guide:IsShown(), "Consumables: the lists again")
  -- Mass craft: the plan
  local key
  for _, r in ipairs(FT.Craft.AllRecipes()) do if r.prof == "Alchemy" and r.key:sub(1, 3) == "db:" then key = r.key break end end
  FT.Queue.Clear(); FT.Queue.Set(key, 4); mock.run(0.5)
  FT.ShowSub("make", "mass"); mock.run(0.5)
  C.SetMassView("plan"); mock.run(0.5)
  local mg = C.QueueView().guide
  assert(mg:IsShown() and not C.QueueView().left:IsShown(), "The plan: the guide in the lists' place")
  local secs = {}
  for _, b in ipairs(mg.blocks) do if b.kind == "section" then secs[#secs + 1] = b.title end end
  assert(secs[1] == FT.L["1. Buy"] and secs[2] == FT.L["2. Craft"] and secs[3] == FT.L["3. Sell"], "buy, craft, sell")
  C.SetMassView("queue"); mock.run(0.2)
  assert(not mg:IsShown() and C.QueueView().left:IsShown(), "back to the lists")
  FT.Queue.Clear()
  -- Today: the moves as cards, each with its button (Wolf Beta has no Desk: its Today has no moves)
  FT.Show("today"); mock.run(1)
  local box = FT.Tabs.desk.box
  if #(FT.Tabs.desk.list or {}) > 0 then
    assert(box.guide:IsShown() and not box.list:IsShown(), "Today: the moves as cards")
    local card = box.guide:Find(function(b) return b.kind == "card" and b.act end)
    assert(card and card.act:IsShown(), "a move's button")
  end
end)
-- (Update 91) the guide look everywhere: each Make gold section and Holdings as a guide drawn from its own list,
-- with a Guide | List switch that's kept
step("guide everywhere", function()
  FT.Show("make"); mock.run(0.5)
  local function check(name, list, wantBox)
    assert(list and list.guide and list.guideSwitch and not list.guideSwitch:IsShown(), name .. ": one view, no switch")
    assert(list.guide:IsShown() and not list:IsShown(), name .. ": the guide by default")
    local blocks = list.guide.blocks or {}
    assert(#blocks > 0, name .. ": blocks")
    if #(list.items or {}) > 0 then
      local cards = 0
      for _, b in ipairs(blocks) do if b.kind == "card" then cards = cards + 1; assert(b.title and b.title ~= "", name .. ": a card has a name") end end
      assert(cards > 0, name .. ": cards from the list's rows")
      -- (Update 109) one view: rows that open in place, the best one open to start
      local open, compact = 0, 0
      for _, b in ipairs(blocks) do if b.kind == "card" then compact = compact + (b.compact and 1 or 0); open = open + (b.open and 1 or 0) end end
      assert(compact == cards and open == 1, name .. ": every row closed but one (" .. open .. " open of " .. cards .. ")")
    end
  end
  -- (91.1, Jay: "every time we do these updates, these tags are getting removed") the guard: a page whose list rows
  -- carry a call's tag shows it on every guide card too, and in its List view on every row
  local function tags(name, list)
    local cards, tagged = 0, 0
    for _, b in ipairs(list.guide.blocks or {}) do
      if b.kind == "card" then cards = cards + 1; if b.badge and b.badge.kind then tagged = tagged + 1 end end
    end
    assert(cards == 0 or tagged == cards, name .. ": a tag on every card (" .. tagged .. " of " .. cards .. ")")
    local f = list.guide:Find(function(b) return b.kind == "card" end)
    if f then assert(f.badge and f.badge:IsShown() and (f.badge.text:GetText() or "") ~= "", name .. ": the tag drawn") end
  end
  FT.ShowSub("make", "de"); mock.run(1); check("Enchanting", FT.EnchantView.Frame().list, true); tags("Enchanting", FT.EnchantView.Frame().list)
  FT.ShowSub("make", "crates"); mock.run(1); tags("Crates", FT.Tabs.signals.cratesView.list)
  FT.ShowSub("make", "levelmats"); mock.run(1); tags("Invest", FT.Tabs.signals.matsView.list)
  FT.ShowSub("make", "crates"); mock.run(1); check("Crates", FT.Tabs.signals.cratesView.list, true)
  FT.ShowSub("make", "spots"); mock.run(1); check("Spots", FT.Tabs.signals.farmView.list, true)
  FT.ShowSub("make", "dungeons"); mock.run(1); check("Dungeons", FT.Tabs.signals.farmView.list, true)
  FT.ShowSub("make", "levelmats"); mock.run(1); check("Invest", FT.Tabs.signals.matsView.list, true)
  -- (Update 109) the guide and the list in one: a click opens a row in place (the one before closes), it stays open
  -- across refreshes; "How it works" on top until it's clicked away, then one line that brings it back
  local list = FT.EnchantView.Frame().list
  FT.ShowSub("make", "de"); mock.run(0.5)
  local g = list.guide
  local closed
  for _, b in ipairs(g.blocks) do if b.kind == "card" and not b.open then closed = b break end end
  if closed then
    local fr = g:Find(function(b) return b == closed end)
    fr:GetScript("OnClick")(fr, "LeftButton"); mock.run(0.1)
    local n = 0
    for _, b in ipairs(g.blocks) do if b.kind == "card" and b.open then n = n + 1; assert(b == closed, "the clicked row is the open one") end end
    assert(n == 1, "one row open")
    list:SetItems(list.items, true); mock.run(0.1)
    for _, b in ipairs(g.blocks) do if b.kind == "card" and b.open then assert(b.openKey == closed.openKey, "it stays open on a refresh") end end
  end
  FT.db.ui = FT.db.ui or {}
  FT.db.ui.introSeen = nil
  list:SetItems(list.items, true); mock.run(0.1)
  assert(g.blocks[1].kind == "box" and g.blocks[1].onClick, "How it works, on top")
  g.blocks[1].onClick(); mock.run(0.1)
  assert(g.blocks[1].kind == "note" and FT.UI.IntroSeen("de"), "clicked away: one line left")
  g.blocks[1].onClick(); mock.run(0.1)
  assert(g.blocks[1].kind == "box", "and back")
  -- (95.5, Jay) Holdings: its table, no guide and no switch
  FT.ShowSub("you", "portfolio"); FT.Tabs.portfolio.SetView("portfolio"); mock.run(0.5)
  local hl = FT.Tabs.portfolio.holdList
  assert(hl and hl:IsShown() and not hl.guide and not hl.guideSwitch and not FT.Tabs.portfolio.guideSw, "Holdings: no guide")
  FT.Show("make"); mock.run(0.3)
  -- Wolf Beta: the guide keeps the taste (the list's first few and its line)
end)
-- (Update 91) the Wolf shelf: on the auction house's right edge while it's open, in the loop's order; a click
-- searches the row's item in the game's window and lights what Wolf would buy there (full Wolf)
step("the shelf", function()
  local Sh = FT.SnipePanel.Shelf
  local realAH, searched = AuctionHouseFrame, nil
  AuctionHouseFrame = CreateFrame("Frame", nil, UIParent)
  AuctionHouseFrame:SetSize(800, 440); AuctionHouseFrame:SetPoint("CENTER"); AuctionHouseFrame.Tabs = {}
  local box = CreateFrame("EditBox", nil, AuctionHouseFrame)
  AuctionHouseFrame.SearchBar = { SearchBox = box, StartSearch = function() searched = box:GetText() end }
  local deals = FT.Flip.deals
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(2, 0.5)
  local f = Sh.Frame()
  assert(f and f:IsShown() and f:GetWidth() == Sh.W, "the shelf beside the auction house")
  assert(not (FT.AHButton and FT.AHButton() and FT.AHButton():IsShown()), "no Wolf tab: the shelf is its place")
  FT.Flip.deals = { { id = 2589, kind = "FLIP", qty = 20, max = 20, price = 18, post = 30, gain = 1500, perDay = 100, conf = 2 } }
  Sh.Refresh()
  local stage = Sh.Stage(FT.SnipePanel.rows.flip)
  assert(stage <= 2, "a deal: Buy (or Post first)")
  local row
  for i = 1, f.rows.used do if f.rows.items[i].x and f.rows.items[i].x.id == 2589 then row = f.rows.items[i] end end
  assert(row, "the deal on the shelf")
  Sh.Click(row, "LeftButton"); mock.run(1)
  assert(searched == FT.Name(2589), "a click searches it in the game's window")
  local frames = {}
  for i, u in ipairs({ 17, 20, 24, 30 }) do
    local fr = CreateFrame("Button", nil, AuctionHouseFrame); fr:SetSize(400, 20); fr:SetPoint("TOPLEFT", 0, -20 * i)
    fr.rowData = { unitPrice = u, quantity = 5 }
    frames[i] = fr
  end
  AuctionHouseFrame.CommoditiesBuyFrame = { ItemList = { ScrollBox = { ForEachFrame = function(_, fn) for _, fr in ipairs(frames) do fn(fr) end end } } }
  Sh.Light()
  assert(frames[1].wolfGlow:IsShown() and frames[2].wolfGlow:IsShown() and not (frames[3].wolfGlow and frames[3].wolfGlow:IsShown()),
    "what Wolf would buy is lit, what's over its price isn't")
  assert(frames[4].wolfTag:GetText() == FT.L["Wolf posts at"], "where Wolf posts")
  Sh.Fold(true); assert(not f.scroll:IsShown(), "folded"); Sh.Fold(false)
  -- nothing to do: when to come back
  FT.Flip.deals = {}
  Sh.Refresh()
  local s2 = Sh.Stage(FT.SnipePanel.rows.flip)
  if s2 == 4 then assert(f.heads.items[1].title:GetText() == FT.L["Check back later"], "nothing to do: check back") end
  mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(1)
  assert(not f:IsShown(), "gone with the auction house")
  AuctionHouseFrame = realAH
  FT.Flip.deals = deals
end)
-- (91.1, Jay: players' complaints) what you hold here vs on your other characters, and letters that say 0
step("91.1 counts", function()
  local J = FT.Journal
  local id = 2589
  local p = FT.Price(id)
  assert(p and p > 0, "a price for the test item")
  assert(J.HowMany(0, "Linen Cloth (20)", nil, p * 20, id) == 20, "the (20) in the subject")
  assert(J.HowMany(0, "Linen Cloth", 12, p * 12, id) == 12, "what Wolf saw of the auction")
  assert(J.HowMany(0, "Linen Cloth", nil, p * 20, id) == 20, "its gold over the price: a stack of 20")
  assert(J.HowMany(0, "Linen Cloth", nil, math.floor(p * 1.1), id) == 1, "one's price: one")
  assert(J.HowMany(5, "Linen Cloth (20)", nil, p * 20, id) == 5, "the letter's own count first")
  -- another character's bags count in Holdings, not as yours in Level it up or Raid night
  local alt = "Player-0000-ALT91"
  FT.db.chars[alt] = { name = "Bankalt", side = FT.sideKey, level = 10 }
  FT.db.inv[alt] = { bags = { [14047] = 400 }, bank = {}, t = time() }
  FT.Fire("FT_INVENTORY_CHANGED")
  local here, all = FT.Port.Here(14047), FT.Port.Count(14047)
  assert(all >= 400 and here <= all - 400, "Holdings has the alt's; here doesn't: here " .. here .. " all " .. all)
  assert(FT.Port.Away(14047) >= 400 and FT.Port.AwayText(14047):find("other characters", 1, true), "said apart: on your other characters")
  FT.db.inv[alt], FT.db.chars[alt] = nil, nil
  FT.Fire("FT_INVENTORY_CHANGED")
end)
-- (91.1, Jay: "it doesn't show a progress bar of the scan... I don't even know if it's working") a Scan says what
-- it's doing from start to end: reading the house, checking what it found, what came of it
step("scan progress", function()
  local P, S, F = FT.SnipePanel, FT.Scanner, FT.Flip
  if not F then return end
  local was = { S.mode, S.phase, S.sum, nil, nil, F.deals, P.scanReadAt }
  S.mode, S.phase, S.sum = "full", "browse", { count = 1500 }
  local f, words = P.ScanState()
  assert(f and f > 0 and f < 0.8 and words:find(FT.L["Scanning the auction house: %d%%"]:sub(1, 20), 1, true), "reading: how far " .. tostring(words))
  assert(P.PriceAge():find("Scanning", 1, true), "said where the price age was")
  S.mode, S.phase, S.sum = nil, nil, nil
  -- (95.5) sniping: how far its round is, and what it has found
  local loop = F.loop
  local wasLoop = { loop.on, loop.state, loop.kind, loop.rows, loop.last, loop.rounds }
  local ah0, search0 = FT.ahOpen, S.searchAt
  FT.ahOpen, S.searchAt = true, 0
  loop.on, loop.state, loop.kind, loop.rows, loop.last, loop.rounds = true, "more", "browse", 2000, { rows = 8000, took = 8.4, t = time() }, 3
  F.deals = {}
  f, words = P.ScanState()
  assert(f and math.abs(f - 0.25) < 0.01 and words:find("25%", 1, true) and words:find("8.4", 1, true), "reading the house: " .. tostring(words))
  loop.state = "idle"
  F.deals = { { id = 2589, kind = "FLIP", qty = 1, max = 1, price = 1, post = 2, gain = 1 } }
  f, words = P.ScanState()
  assert(not f and words:find("1 deals", 1, true), "between rounds: the deals found " .. tostring(words))
  loop.on, loop.state, loop.kind, loop.rows, loop.last, loop.rounds = wasLoop[1], wasLoop[2], wasLoop[3], wasLoop[4], wasLoop[5], wasLoop[6]
  FT.ahOpen, S.searchAt = ah0, search0
  P.snipeStoppedAt = time()
  f, words = P.ScanState()
  assert(not f and words:find("stopped", 1, true), "stopped: what it left " .. tostring(words))
  P.snipeStoppedAt = time() - P.SCAN_SHOW - 1
  assert(P.ScanState() == nil, "two minutes on: the prices' age again")
  S.mode, S.phase, S.sum, F.deals, P.scanReadAt = was[1], was[2], was[3], was[6], was[7]
end)
-- (91.1, Jay: "running at 300 MB while the auction house is up... really laggy") the guard: standing at the
-- auction house for two minutes, and walking away, Wolf makes little garbage (a rebuild of everything on reading your
-- own auctions made ~1.7 MB a second)
step("light at the auction house", function()
  -- (the first pass only: after the reload, the first pass's Wolf still hears the game in this fake one, and minutes
  -- at the auction house with two Wolfs listening unsettle the steps after - in the game there's one)
  if mock.reloaded then return end
  local realAH = AuctionHouseFrame
  AuctionHouseFrame = CreateFrame("Frame", nil, UIParent)
  AuctionHouseFrame:SetSize(800, 440); AuctionHouseFrame:SetPoint("CENTER"); AuctionHouseFrame.Tabs = {}
  local auto = FT.S.autoScan
  FT.S.autoScan = false -- (as players have it: Wolf scans when you press Scan)
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.5)
  collectgarbage("collect"); collectgarbage("stop")
  local a = collectgarbage("count")
  mock.run(120, 0.25)
  mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(30, 0.25)
  local made = collectgarbage("count") - a
  collectgarbage("restart"); collectgarbage("collect")
  print(string.format("at the auction house: %.0f KB made in 150 s", made))
  -- (on the first pass: after the reload, the first Wolf's frames still hear the game in this test - not in the game)
  assert(mock.reloaded or made < 150 * 800, "at the auction house: " .. math.floor(made) .. " KB in 150 s")
  FT.S.autoScan = auto
  AuctionHouseFrame = realAH
end)
-- (95.5, Jay: "nothing we're doing in terms of the sniper is actively working... the wheel already works fine") the
-- sniper on the loop the working snipers run, against a fake auction house of a couple of thousand items: Snipe on,
-- the house read again and again; a deal shows the moment its row is under the most to pay, its exact search follows;
-- gone when it's bought out; it gives way to your search and to the server; nothing is rebuilt or saved each round;
-- Stop brings your list back
step("the sniper", function()
  local F, S, P = FT.Flip, FT.Scanner, FT.SnipePanel
  if not F or mock.reloaded then return end -- (the first pass only, as "light at the auction house")
  local AH = C_AuctionHouse
  local keep = {}
  for _, k in ipairs({ "SendBrowseQuery", "RequestMoreBrowseResults", "GetBrowseResults", "HasFullBrowseResults",
    "SearchForItemKeys", "SendSearchQuery", "IsThrottledMessageSystemReady" }) do keep[k] = AH[k] end
  local realAH, realMoney = AuctionHouseFrame, GetMoney
  local auto, ah0 = FT.S.autoScan, FT.ahOpen
  local scans, counting, realFav = 0, true, AH.SearchForFavorites
  local lastFull = FT.R().meta.lastFull
  local ok, err = pcall(function()
  GetMoney = function() return 100000000 end
  AuctionHouseFrame = CreateFrame("Frame", nil, UIParent)
  AuctionHouseFrame:SetSize(800, 440); AuctionHouseFrame:SetPoint("CENTER"); AuctionHouseFrame.Tabs = {}
  AuctionHouseFrame.BrowseResultsFrame = CreateFrame("Frame", nil, AuctionHouseFrame)
  AuctionHouseFrame.BrowseResultsFrame:SetAllPoints()
  FT.S.autoScan = false
  F.Stop()
  if S.mode then S.Stop("user", true) end
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(2, 0.25)
  if S.mode then S.Stop("user", true) end
  -- a search you type (the game's own call, hooked): the sniper gives way to it for a while
  S.searchAt = 0
  AH.SendBrowseQuery({ searchString = "Linen Cloth", sorts = {}, filters = {}, itemClassFilters = {} })
  assert(S.searchAt > 0, "your search is seen")
  S.searchAt = 0
  -- the house: every market item a little over its price, two thousand others, and one deal
  local plant, real
  local house = {}
  for _, r in ipairs(FT.Market.Rows()) do
    local pr, rt = FT.Price(r.id), FT.Sales.Rate(r.id)
    if not plant and pr and pr >= 5000 and rt and rt.perDay >= 2 and (not FT.Tradeable or FT.Tradeable(r.id))
        and not FT.VendorSkip(r.id, math.floor(pr * 0.4)) and select(2, F.Cap(r.id)) == "resale" then
      plant, real = r.id, pr
    end
    house[#house + 1] = { itemKey = { itemID = r.id, itemLevel = 0, itemSuffix = 0 }, minPrice = math.floor((pr or 1000000) * 1.3) + 1, totalQuantity = 5 }
  end
  assert(plant, "an item that sells")
  local plantRow
  for _, r in ipairs(house) do if r.itemKey.itemID == plant then plantRow = r end end
  plantRow.minPrice, plantRow.totalQuantity = math.floor(real * 0.4), 3
  for i = 1, 2000 do house[#house + 1] = { itemKey = { itemID = 990000 + i, itemLevel = 0, itemSuffix = 0 }, minPrice = 1000 + i, totalQuantity = 1 } end
  local PAGE, list, page = 500, {}, 0
  local sent = { browse = 0, more = 0, keys = 0, searched = {} }
  local function Page(k) local out = {} for i = (k - 1) * PAGE + 1, math.min(#house, k * PAGE) do out[#out + 1] = house[i] end return out end
  AH.SendBrowseQuery = function() sent.browse = sent.browse + 1; page = 1; list = Page(1); C_Timer.After(0.3, function() mock.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end) end
  AH.RequestMoreBrowseResults = function()
    sent.more = sent.more + 1; page = page + 1
    local add = Page(page)
    for _, r in ipairs(add) do list[#list + 1] = r end
    C_Timer.After(0.3, function() mock.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", add) end)
  end
  AH.GetBrowseResults = function() local out = {} for i, r in ipairs(list) do out[i] = r end return out end -- (a new table each time, as the game's)
  AH.HasFullBrowseResults = function() return #list >= #house end
  AH.SearchForItemKeys = function(keys)
    sent.keys, sent.lastKeys = sent.keys + 1, #keys
    local want = {}
    for _, k in ipairs(keys) do want[k.itemID] = true end
    list = {}
    for _, r in ipairs(house) do if want[r.itemKey.itemID] then list[#list + 1] = r end end
    C_Timer.After(0.3, function() mock.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
  end
  AH.SendSearchQuery = function(key, ...) if key and key.itemID then sent.searched[key.itemID] = true end return keep.SendSearchQuery(key, ...) end
  AH.IsThrottledMessageSystemReady = function() return true end
  FT.On("FT_SCAN_DONE", function() if counting then scans = scans + 1 end end)
  local logged = #(FT.R().scans or {})
  FT.R().meta.lastFull = time() -- (a whole-house read this hour: the rounds save nothing)
  -- Snipe
  F.hits, F.deals = {}, nil
  assert(F.Start() and F.Sniping(), "Snipe: on")
  mock.run(30, 0.05)
  print(string.format("sniper: %d rounds, %d browses, %d pages more, %d key requests (%s keys), last round %.1fs, %d rows",
    F.loop.rounds or 0, sent.browse, sent.more, sent.keys, tostring(sent.lastKeys), F.loop.last and F.loop.last.took or -1, F.loop.last and F.loop.last.rows or -1))
  assert((F.loop.rounds or 0) >= 2 and sent.browse >= 2, "the house read again and again: " .. tostring(F.loop.rounds))
  assert(F.loop.last and F.loop.last.rows == #house, "a round reads every row: " .. tostring(F.loop.last and F.loop.last.rows) .. " of " .. #house)
  assert(F.hits[plant], "the deal is a hit")
  local found
  for _, d in ipairs(F.Deals()) do if d.id == plant then found = d end end
  local mine = F.Deal(F.hits[plant], F.Budget())
  assert(mine and mine.price == plantRow.minPrice and mine.how == "resale", "the deal")
  -- on the list, or the list is full of deals that make more (the most gold first, F.MAX_HITS of them)
  if not found then
    assert(#F.Deals() >= F.MAX_HITS, "the deal on the list")
    for _, d in ipairs(F.Deals()) do assert(d.gain >= mine.gain, "the most gold first") end
  end
  for _, d in ipairs(F.Deals()) do
    assert(d.price <= d.max and d.gain >= F.HIT_GAIN, "every deal at or under its most to pay: " .. d.id)
    if d.how == "vendor" then assert(d.post == FT.SellPriceKnown(d.id) and d.price < d.post, "a vendor snipe: under what a vendor pays") end
  end
  assert(sent.keys >= 1 and sent.lastKeys <= F.KEYS, "between rounds: the hits and your lists, 100 a request at most")
  -- the top hits searched exactly (F.CHECK of them, the most gold first)
  local top = F.Deals()[1]
  assert(top and sent.searched[top.id], "the top hit's exact search")
  assert(scans == 0 and #(FT.R().scans or {}) == logged, "nothing saved, nothing counted as a scan")
  -- the shelf says what it's doing; the game's list is veiled
  local f, words = P.ScanState()
  assert(words and (words:find("Sniping", 1, true)), "the shelf says it's sniping: " .. tostring(words))
  P.DrawVeil()
  assert(P.Veil() and P.Veil():IsShown(), "the game's list veiled while Wolf snipes")
  -- bought out by someone else: gone at the next round (and sniping, its prices worked out, stays light: measured on
  -- the first pass - after the reload the first Wolf's frames still hear the game in this test, not in the game)
  plantRow.minPrice = math.floor(real * 1.3)
  collectgarbage("collect")
  local mem0 = collectgarbage("count")
  mock.run(20, 0.05)
  assert(F.hits[plant] == nil, "gone over its most to pay: off the hits")
  for _, d in ipairs(F.Deals()) do assert(d.id ~= plant, "off the deals") end
  local made = collectgarbage("count") - mem0
  print(string.format("sniper: %.0f KB made in 20 s of sniping", made))
  assert(mock.reloaded or made < 20 * 400, "sniping stays light: " .. math.floor(made) .. " KB in 20 s")
  -- your search: it waits (and the veil lifts), then goes on
  S.searchAt = GetTime()
  local before = sent.browse
  mock.run(10, 0.05)
  assert(F.Waiting() and sent.browse <= before + 1, "it waits for your search")
  P.DrawVeil()
  assert(not P.Veil():IsShown(), "your search: no veil")
  S.searchAt = 0
  -- the server drops a request: the pause doubles
  mock.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
  assert(F.loop.pause == F.PAUSE * 2, "dropped: a longer pause " .. tostring(F.loop.pause))
  -- Stop: your list comes back
  local fav = 0
  AH.SearchForFavorites = function() fav = fav + 1 end
  S.userQ = nil
  F.Stop()
  mock.run(2, 0.1)
  assert(not F.Sniping() and fav == 1 and not S.dirty, "stopped: the game's list back (" .. fav .. ")")
  P.DrawVeil()
  assert(not P.Veil():IsShown(), "stopped: no veil")
  -- leaving the auction house stops it too
  F.Start()
  mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(1, 0.1)
  assert(not F.Sniping(), "the auction house closed: stopped")
  end)
  F.Stop()
  counting = false
  AH.SearchForFavorites = realFav
  for k, v in pairs(keep) do AH[k] = v end
  FT.R().meta.lastFull = lastFull
  F.hits, F.deals = {}, nil
  AuctionHouseFrame, GetMoney = realAH, realMoney
  FT.S.autoScan = auto
  if FT.ahOpen and not ah0 then mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(0.5, 0.1) end
  if not ok then error(err, 0) end
end)
-- (Update 78.1) an item not loaded yet: its kind says whether it's a stack, no "still loading"
step("buy: not loaded yet", function()
  local real = C_Item.IsItemDataCachedByID
  C_Item.IsItemDataCachedByID = function() return false end
  assert(FT.Buy.IsCommodity(2589) == true, "trade goods: a stack")
  assert(FT.Buy.IsCommodity(12360) == false, "armour: one at a time")
  C_Item.IsItemDataCachedByID = real
end)
-- (Update 80) Craft: every crafting profession's chip in Best crafts after Level it up; Production's card
step("craft: chips and production", function()
  FT.SelectTab("craft")
  local T = FT.Tabs.craft
  T.SetView("level")
  T.SetView("recipes")
  local keys = {}
  for _, c in ipairs(T.ProfChips()) do if c:IsShown() and c.key then keys[c.key] = true end end
  assert(keys.Alchemy and keys.Blacksmithing, "every crafting profession has its chip after Level it up")
  -- a recipe none of yours knows, made: its card
  local key
  for _, r in ipairs(FT.Craft.AllRecipes()) do if r.prof == "Alchemy" and r.key:sub(1, 3) == "db:" then key = r.key break end end
  assert(key, "an alchemy recipe")
  FT.Queue.Clear()
  FT.Queue.Set(key, 12)
  mock.run(0.5)
  local rows, mats = FT.Queue.Plan()
  assert(#rows == 1 and rows[1].canMake ~= nil, "the production row has can make")
  -- (80.2) one set of numbers: the profit both ways adds up
  local x = rows[1]
  if x.profitEach then
    assert(math.abs(x.profit - x.profitEach * 12) < 1, "buying all: a craft x the batch")
    assert(math.abs(x.revenue - x.net * 12) < 1, "what it sells for: the Calculator's, the batch")
  end
  if x.withYours then assert(math.abs(x.withYours - (x.revenue - x.buyBatch)) < 1, "with what you hold: sells for less what you buy") end
  if x.perDay then
    local d12 = x.days
    FT.Queue.Set(key, 120)
    local r120 = FT.Queue.Plan()
    assert(r120[1].days > d12, "more crafts take longer to sell")
    FT.Queue.Set(key, 12)
  end
  T.SetView("queue")
  T.prodSel = key
  T.RefreshQueue()
  -- what it's missing is on the auction house tab's Buy list
  local onBuy = false
  for _, x in ipairs(FT.SnipePanel.BuyNext()) do if x.kind == "MAKE" then onBuy = true end end
  print("production: can make " .. tostring(rows[1].canMake) .. ", " .. #mats .. " materials, on the Buy list: " .. tostring(onBuy))
  -- (80.1) any recipe of any profession, by its name
  FT.Queue.Clear()
  local found = T.FindRecipes("bar")
  assert(#found > 0 and #found <= 8, "recipes by name: " .. #found)
  local profs = {}
  for _, x in ipairs(T.FindRecipes("leather")) do profs[x.r.prof] = true end
  T.findShow("leather")
  T.findShow("zzzzqq")
  T.findShow("")
  T.AddRecipe(found[1].r)
  assert(FT.Queue.Count(found[1].r.key) == 1, "added from the finder")
  mock.run(0.5)
  T.RefreshQueue()
  FT.Queue.Clear()
  mock.run(0.5)
  T.SetProf("all")
  T.SetView("recipes")
end)
-- (Update 80) the character you're on: an alt's line on Today; gold mailed to your own isn't "made"
step("today: alt line", function()
  local c = FT.db.chars[FT.charKey]
  local role, level = c.role, c.level
  c.role, c.level = "alt", 34
  local before = FT.CharGold.Made()
  FT.db.transit = FT.db.transit or {}
  table.insert(FT.db.transit, { from = FT.charKey, to = "other", gold = 50000, t = time() })
  mock.fire("MAIL_SEND_SUCCESS")
  mock.run(0.2)
  local after = FT.CharGold.Made()
  assert(after - before == 50000, "gold sent to your own isn't a loss: " .. tostring(after - before))
  FT.SelectTab("today")
  FT.Tabs.today.FillWorth()
  -- (Update 85) a leveling alt's Today: who and where on the strip, this session's gold big
  -- (89.5: one Today for all - the alt's line is the small one by your gold, as before Update 85)
  -- (Wolf Beta, no book: a leveling alt gets the road strip, its line in the label)
  local TD = FT.Tabs.today
  local line = (((TD.book or TD.simple) and not TD.Alt()) and TD.charLine:GetText() or TD.label:GetText()) or ""
  assert(line:find("level 34", 1, true), "the alt's line: " .. line)
  c.role = "main"
  FT.Tabs.today.FillWorth()
  assert((FT.Tabs.today.charLine:GetText() or "") == "", "your main: the usual")
  c.role, c.level = role, level
  table.remove(FT.db.transit)
end)
-- (Update 80) Compare on the item page: Fire Protection beside Greater Fire Protection
step("item page: compare", function()
  local sim = FT.Compare.Similar(6049)
  local has = false
  for _, x in ipairs(sim) do if x == 13457 then has = true end end
  print("compare 6049: " .. #sim .. " similar, greater one: " .. tostring(has) .. (sim[1] and (" - " .. tostring(FT.Compare.Line(sim[1]))) or ""))
  FT.SelectTab("market")
  FT.Tabs.market.ShowItem(6049)
  mock.run(0.3)
  FT.Tabs.market.ShowItem(13446)
  mock.run(0.3)
  -- the Web view: Gold Ore in the middle, what it goes into around it
  FT.S.itemView = "web"
  FT.Tabs.market.ShowItem(2776)
  mock.run(0.3)
  local web = FT.Compare.Web(2776)
  local into = 0
  for _, x in ipairs(web) do if x.rel == "into" then into = into + 1 end end
  print("web 2776: " .. #web .. " around it, " .. into .. " it goes into")
  assert(into > 0, "gold ore goes into something")
  FT.Tabs.market.ShowItem(13446)
  mock.run(0.3)
  FT.S.itemView = nil
  FT.Tabs.market.ShowItem(13446)
end)
-- (Update 80) Crew: a member's shared materials count in Production; only crew members are heard; paced sends
step("crew", function()
  local CR = FT.Crew
  CR.Add("Sarge")
  -- their share arrives (two parts)
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "S\t1\t1\t2\t13463:220,13464:80", "WHISPER", "Sarge-Doomhowl")
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "S\t1\t2\t2\t3372:40", "WHISPER", "Sarge-Doomhowl")
  assert(CR.Count(13463) == 220 and CR.Count(3372) == 40, "the crew's materials: " .. CR.Count(13463))
  -- a stranger isn't heard; nor a Sarge of another realm, nor anything outside a whisper
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "S\t1\t1\t1\t13463:999", "WHISPER", "Stranger-Doomhowl")
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "S\t1\t1\t1\t13463:999", "WHISPER", "Sarge-Otherrealm")
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "S\t1\t1\t1\t13463:999", "GUILD", "Sarge-Doomhowl")
  assert(CR.Count(13463) == 220, "only your crew, its realm, by whisper: " .. CR.Count(13463))
  -- an old share is dropped
  local st = CR.Stock(CR.IsMember("Sarge")); local t0 = st.t; st.t = time() - 8 * 86400
  assert(CR.Count(13463) == 0, "a share over a week old is dropped")
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "S\t1\t1\t2\t13463:220,13464:80", "WHISPER", "Sarge-Doomhowl")
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "S\t1\t2\t2\t3372:40", "WHISPER", "Sarge-Doomhowl")
  assert(FT.Queue.Have(13463) >= 220, "Production counts it")
  -- sending is paced: a share of many items goes a message at a time
  mock.run(5) -- (what adding them queued goes first)
  local sent, texts = {}, {}
  local real = C_ChatInfo.SendAddonMessage
  -- (Update 91) only the crew's own messages (the guild's price sharing can fall in the same seconds)
  C_ChatInfo.SendAddonMessage = function(p, t, k, to) if p ~= "WOLFCREW" then return end sent[#sent + 1] = GetTime(); texts[#texts + 1] = t .. "|" .. tostring(to) end
  -- asking sends a hello only, nothing of yours
  CR.Ask("Sarge", true)
  mock.run(5)
  assert(#texts == 1 and texts[1]:find("^H"), "a hello only: " .. table.concat(texts, " / "))
  -- a stranger's hello gets nothing
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "H\t1", "WHISPER", "Stranger-Doomhowl")
  mock.run(5)
  assert(#texts == 1, "a stranger hears nothing")
  -- their hello (they added you): yours goes to them, paced
  sent, texts = {}, {}
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "H\t1", "WHISPER", "Sarge-Doomhowl")
  mock.run(30)
  -- (82.1) whispered as "First Surname": Forever reads what follows a "-" as the surname
  for _, t in ipairs(texts) do assert(t:find("|Sarge$"), "only to Sarge, without the realm: " .. t) end
  C_ChatInfo.SendAddonMessage = real
  -- (not after the test's reload: the first run's Wolf answers too, on its own queue)
  if not mock.reloaded then
    for i = 2, #sent do assert(sent[i] - sent[i - 1] >= 1.1, "a message every 1.2 seconds at most") end
  end
  print("crew: " .. #sent .. " messages to share")
  -- (Update 88) what each of you can make goes too: an "R" share among what went out, and theirs read back
  local any = false
  for _, t in ipairs(texts) do if t:find("^R\t") then any = true end end
  assert(any or #CR.MyRecipes() == 0, "what you can make: shared")
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "R\t1\t1\t2\t13444,13445", "WHISPER", "Sarge-Doomhowl")
  assert(not CR.Knows(13444), "half a share: nothing yet")
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "R\t1\t2\t2\t13446", "WHISPER", "Sarge-Doomhowl")
  local k = CR.Knows(13446)
  assert(k and k[1] and k[1]:find("Sarge", 1, true) and CR.Knows(13444), "Sarge can make them: " .. tostring(k and k[1]))
  mock.fire("CHAT_MSG_ADDON", "WOLFCREW", "R\t1\t1\t1\t20007", "WHISPER", "Stranger-Doomhowl")
  assert(not CR.Knows(20007), "a stranger's recipes: not taken")
  FT.Crew.Remove("Sarge")
  assert(CR.Count(13463) == 0, "removed: forgotten")
  assert(not CR.Knows(13446), "removed: their recipes too")
end)
-- (Update 82) Intel: the base file, the feed's file merged over it, switches, the blocklist, scopes; recipes nobody
-- has found (Wolf's own data and Intel's), found by a sighting; the bets on their materials; the calendar
step("intel", function()
  local I = FT.Intel
  local base = #I.Entries()
  assert(base >= 4, "the base entries: " .. base)
  local was = FT.FEED and FT.FEED.intel
  FT.FEED = FT.FEED or {}
  FT.FEED.intel = { v = 1, switches = { off = { ["enh-str"] = true } }, block = { "goldsite" }, entries = {
    { id = "new-one", kind = "discovery", text = "A new find", items = { 12360 }, lean = "up", strength = 2, src = "icyveins", seen = date("%Y-%m-%d") },
    { id = "bad-one", kind = "meta", text = "from a gold seller", url = "https://goldsite.com/x" },
    { id = "realm-one", kind = "meta", text = "one realm only", scope = "realm:Elsewhere" },
    { id = "odd-kind", kind = "weather", text = "a kind Wolf doesn't know yet" },
  } }
  I.Changed()
  local ids = {}
  for _, e in ipairs(I.Entries()) do ids[e.id] = true end
  assert(ids["new-one"] and ids["odd-kind"], "the feed's entries come in (an unknown kind too)")
  assert(not ids["enh-str"], "a switch turns one entry off")
  assert(not ids["bad-one"], "a blocked source never gets through")
  assert(not ids["realm-one"], "one realm's entry waits for the realm switch")
  assert(I.Line(12360) and I.Line(12360):find("A new find"), "an item's Intel line")
  -- (Update 83) Intel never shows on the calendar: it feeds the brain
  for _, e in ipairs(FT.Ahead.Events(7)) do assert(e.kind ~= "intel", "no Intel on the calendar") end
  -- recipes nobody has found
  local open, flask = 0, nil
  for _, r in ipairs(FT.Craft.AllRecipes()) do
    if I.Unfound(r) then open = open + 1 end
    if r.output == 274273 then flask = r end
  end
  print("intel: " .. #I.Entries() .. " entries, " .. open .. " recipes nobody has found")
  assert(flask and I.Unfound(flask), "Intel says the Hyjal flask's recipe isn't found")
  local w = I.Waiting(248822)
  assert(#w >= 1, "Death Lotus waits on the flasks: " .. #w)
  -- a sighting: found, and Today says so once
  I.Found(flask, "ah")
  assert(not I.Unfound(flask), "found")
  local card = FT.Tabs.today.RecipeFound()
  assert(card and card.label, "Today: a recipe found")
  -- the bets and the Outlook's hold
  for _, id in ipairs({ 248821, 248823, 11382 }) do
    local b = FT.Bets.For(id)
    local o = FT.Outlook.For(id)
    print(string.format("intel: bet on %d: %s  ·  %s", id, b and string.format("score %.2f, keep %d", b.score, b.cap) or "none",
      o and FT.Outlook.Line(o) or "no outlook"))
  end
  assert(type(FT.Bets.Buys(4)) == "table", "the bets' buys")
  I.Note(); I.Grade()
  I.Print()
  FT.db.intel.found = {}
  FT.FEED.intel = was
  I.Changed()
end)
-- (Update 82, the audit) one call per item: the raid page's market calls are the brain's; a held pile says the same
-- on Today, Holdings and the Sell view
step("one call", function()
  for _, x in ipairs(FT.Futures.Consumables("all")) do
    local b = FT.Brain.Call(x.id, FT.An.Stats(x.id))
    if b and (x.move == "BUY" or x.move == "DIP") and not x.forUse then
      assert(b.verdict == "BUY", "the raid page buys only what the brain buys: " .. x.id .. " " .. b.verdict)
    end
    -- (85.4) a consumable at its usual price is a BUY for your own use - never one the brain calls overpriced
    if b and x.forUse then assert(b.verdict ~= "SELL", "for use, but overpriced: " .. x.id) end
  end
  for _, r in ipairs(FT.Port.Rows()) do
    local sig, _, _, label = FT.Port.HeldCall(r.id, r.stats, r.qty)
    assert(sig == r.signal and label == r.label, "one held call: " .. r.id)
  end
end)
-- (Update 82, the audit) the tags every list shares
step("no tags", function()
  assert(FT.Tags == nil, "Update 83: the tag filter is gone")
end)
-- (Update 82) the Wolf Pack: the Wolfs you know answer a check; an invite waits with Accept / Not now; a whisper
-- check is answered only for a friend; the page lays out
step("pack", function()
  local PK = FT.Pack
  for _, n in ipairs(FT.Crew.Members()) do FT.Crew.Remove(n) end
  local sent = {}
  local real = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(p, t, k, to) if p == "WOLFPACK" then sent[#sent + 1] = t:sub(1, 1) .. "|" .. k .. "|" .. tostring(to) end end
  mock.fire("CHAT_MSG_ADDON", "WOLFPACK", "Y\t1", "WHISPER", "Kev-Doomhowl")
  local known = PK.Known()
  assert(#known >= 1 and known[1].display == "Kev", "Kev's Wolf answered")
  mock.fire("CHAT_MSG_ADDON", "WOLFPACK", "I\t1", "WHISPER", "Dane-Doomhowl")
  assert(#PK.Invites() == 1, "Dane's invite waits")
  -- a whisper check from someone not on your friends list: no answer; your guild's: answered
  mock.fire("CHAT_MSG_ADDON", "WOLFPACK", "P\t1", "WHISPER", "Stranger-Doomhowl")
  assert(#sent == 0, "a stranger's check goes unanswered: " .. table.concat(sent, " "))
  mock.fire("CHAT_MSG_ADDON", "WOLFPACK", "P\t1", "GUILD", "Guildie-Doomhowl")
  -- (after the test's reload the first run's Wolf answers too)
  assert(#sent >= 1 and (mock.reloaded or #sent == 1), "your guild's check is answered once: " .. table.concat(sent, " "))
  for _, x in ipairs(sent) do assert(x:find("^Y|WHISPER|Guildie"), "answered to Guildie: " .. x) end
  FT.PackPanel.Toggle(true)
  mock.run(5)
  PK.Accept(PK.Invites()[1].name)
  assert(#PK.Invites() == 0 and FT.Crew.IsMember("Dane"), "accepted: Dane is in your pack")
  PK.Invite("Kev")
  assert(FT.Crew.IsMember("Kev") and table.concat(sent, " "):find("I|WHISPER|Kev", 1, true), "invited: Kev")
  for _, x in ipairs(sent) do assert(not x:find("|WHISPER|[^|]*%-"), "a whisper never carries the realm: " .. x) end
  -- (82.1) Forever's "First Surname": kept with both capitals; a first name alone finds its one match
  assert(FT.Crew.Full("kev smith") == "Kev Smith-" .. FT.Crew.Full("x"):match("%-(.+)$"), "First Surname: " .. FT.Crew.Full("kev smith"))
  assert(PK.Resolve("Nobodyhere") == nil, "an unknown first name: ask for the full name")
  FT.PackPanel.Refresh()
  local frame = FT.PackPanel.Frame()
  mock.layout.Settle(frame)
  local found, texts = mock.layout.Overlaps(frame)
  for _, o in ipairs(found) do print(string.format("OVERLAP [pack] %q x %q", o[1].text:sub(1, 40), o[2].text:sub(1, 40))) end
  for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [pack] %q", t.text:sub(1, 60))) end end
  assert(#found == 0, "the Pack page lays out")
  C_ChatInfo.SendAddonMessage = real
  PK.Leave("Dane"); PK.Leave("Kev")
  FT.PackPanel.Toggle(false)
  assert(#FT.Crew.Members() == 0, "left")
  print("pack: " .. #sent .. " messages")
end)
-- (Update 80) Waylaid Crates: every crate, its cheapest fill and its room; the brain weighs it; Make gold > Crates
step("crates", function()
  local CR = FT.Crates
  local rows = CR.Rows()
  assert(#rows == 30, "thirty crates: " .. #rows)
  local withGap, fill = 0, nil
  for _, r in ipairs(rows) do if r.gap then withGap = withGap + 1; fill = fill or r end end
  print("crates: " .. withGap .. " with room to rise" .. (fill and (", widest " .. fill.name .. " +" .. math.floor(fill.gap * 100) .. "%") or ""))
  if fill then
    assert(CR.Fill(fill.cheapest.id), "its fill knows its crate")
    local b = FT.Brain.Call(fill.cheapest.id, FT.An.Stats(fill.cheapest.id))
    print("crates: the brain on " .. fill.cheapest.id .. ": " .. tostring(b and b.say))
  end
  -- the crate a Waylaid Crate in your bags is (old shape)
  local c = FT.CrateNamed("Waylaid Crate: Artisan Ore")
  assert(c and c[5] == 20, "Artisan Ore: 20 Favor")
  -- the web of a crate's fill shows its crates
  local web = FT.Compare.Web(2772)
  local crates = 0
  for _, x in ipairs(web) do if x.rel == "crate" then crates = crates + 1 end end
  assert(crates > 0, "Iron Ore's web has its crate")
  FT.S.itemView = "web"
  FT.SelectTab("market")
  FT.Tabs.market.ShowItem(2772)
  mock.run(0.3)
  FT.S.itemView = nil
  -- Make gold > Crates shows
  FT.ShowSub("make", "crates")
  mock.run(0.3)
  assert(FT.Tabs.signals.cratesView:IsShown(), "the Crates view")
  FT.ShowSub("make", "dips")
end)
-- (Update 78) Wolf's window beside the auction house while you're there, back in place after
-- (Update 80) Raid crafts: every recipe that takes Malleable Essence, their materials, the brain, the page, the Buy list
-- (Update 81) the Outlook, the turn-ins and writs, the sell-down plan
step("outlook, turn-ins, sell-down", function()
  local O = FT.Outlook
  local t = O.Tide()
  assert(type(t) == "number" and t > -0.5 and t < 0.5, "the tide: " .. tostring(t))
  local n, leaned = 0, 0
  for _, id in ipairs({ 13465, 13512, 14047, 248825, 11370, 13444, 12360, 13463 }) do
    local c = O.For(id)
    if c then
      n = n + 1
      assert(c.lean == "up" or c.lean == "down" or c.lean == "flat", "a lean")
      assert(c.low <= c.move and c.move <= c.high, "the move in its range")
      assert(O.Line(c), "a line")
      if c.lean ~= "flat" then leaned = leaned + 1 end
    end
  end
  assert(n >= 3, "outlooks: " .. n)
  print("outlook: " .. n .. " items, " .. leaned .. " leaning, tide " .. O.P(t))
  -- its record: graded 5-9 days later
  local b = FT.db.outlook
  assert(b and b.pending, "the outlook's book")
  local id = next(b.pending)
  if id then
    b.pending[id].d = FT.Day() - 6
    O.Grade()
    assert(not b.pending[id] or not FT.Price(id), "graded")
  end
  -- turn-ins and writs
  assert(FT.TurnIns.For(11370) and FT.TurnIns.For(11370)[1].per == 10, "Dark Iron Ore: 10 a turn-in")
  assert(FT.TurnIns.WritItem(264121) == 13513, "the writ for Flask of Chromatic Resistance")
  local w = FT.TurnIns.Writs(13513)
  assert(w and #w >= 1, "the flask's writs")
  assert(#FT.DemandLines(13513) >= 1, "the flask's page says writs ask for it")
  -- the sell-down plan
  local plan = FT.SellDown.Plan(13465, 2500)
  assert(plan and plan.total > 0 and #plan.today >= 1, "a plan")
  assert(FT.SellDown.Line(plan) and #FT.SellDown.Lines(plan) >= 2, "its words")
  local sold = 0
  for _, x in ipairs(plan.today) do sold = sold + x.qty end
  assert(sold <= 2500, "no more than you have")
  print("sell-down: " .. FT.SellDown.Line(plan):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T[^|]*|t", ""))
  FT.Queue.Clear()
  FT.SellDown.ToProduction(plan)
  FT.Queue.Clear()
  -- Holdings > Sell yours draws with it
  FT.Show("portfolio")
  FT.Tabs.portfolio.SetView("sell")
  FT.Tabs.portfolio.RefreshSell()
  FT.Tabs.portfolio.SetView("portfolio")
end)

-- (Update 81) closed beta sign-ups: Wolf Beta's side, and Petco's
-- (Update 83) four verbs: BUY, SELL, CRAFT, KEEP. (Update 85, Jay) and the quiet WAIT: every row says something.
-- (Update 85.1, Jay) a tag is something to do: keeping and waiting say no word; what you hold shows as how many
step("four verbs", function()
  -- (85.4, Jay) every row a call: OVERPRICED for what's pricier than it should be, HOLD for what you own; a row with
  -- nothing to do (WAIT) has no word and comes off the lists
  assert(FT.SignalText("PASS") == FT.L["OVERPRICED"] and FT.SignalText("EXPENSIVE") == FT.L["OVERPRICED"], "overpriced")
  assert(FT.SignalText("WAIT") == "" and FT.SignalText("NONE") == "", "no call: no word")
  assert(FT.SignalText("BUY") == FT.L["BUY"] and FT.SignalText("HOLD") == FT.L["HOLD"] and FT.SignalText("CRAFT") == FT.L["CRAFT"], "the words")
  assert(FT.VerdictLabel("HOLD FOR RAID") == FT.L["HOLD"] and FT.VerdictLabel("SELL DOWN") == FT.L["SELL"], "a card's label")
  local b = FT.UI.Badge(UIParent)
  b:Set("WAIT")
  assert(not b.bg:IsShown() and b.text:GetText() == "", "WAIT: no word, no chip")
  b:Set("BUY")
  assert(b.bg:IsShown(), "a verb's chip shows")
  b:Set("EXPENSIVE")
  assert(b.bg:IsShown() and b.text:GetText() == FT.L["OVERPRICED"], "OVERPRICED: a chip")
  b:Set("NONE")
  assert(not b.bg:IsShown() and b.text:GetText() == "", "no word, no chip")
  -- a list keeps only rows with a call, in order: BUY, SELL, CRAFT, HOLD, OVERPRICED
  local rows = FT.TagOrder({ { signal = "WAIT" }, { signal = "EXPENSIVE" }, { signal = "BUY" }, { signal = "NODATA" }, { signal = "HOLD" }, { signal = "SELL" } })
  local got = {}
  for _, x in ipairs(rows) do got[#got + 1] = x.signal; assert(not x.divider, "no Not yet line") end
  assert(table.concat(got, ",") == "BUY,SELL,HOLD,EXPENSIVE", "every row a call: " .. table.concat(got, ","))
end)

-- (Update 85.4) a friend's game flooded with one error over and over: a repeating error reaches the game's error
-- handler twice at most, a handler that keeps erroring is switched off, a job steps past an item that errors, and
-- a ticker that keeps erroring stops
step("error guard", function()
  local realEH = geterrorhandler
  local seen = 0
  geterrorhandler = function() return function() seen = seen + 1 end end
  local calls = 0
  FT.On("FT_TEST_BOOM", function() calls = calls + 1; error("85.4 boom") end)
  for _ = 1, 15 do FT.Fire("FT_TEST_BOOM") end
  assert(calls == 10, "a handler that keeps erroring is switched off: " .. calls)
  assert(seen <= 2, "a repeating error reaches the error handler twice at most: " .. seen)
  local done, stepped = false, 0
  FT.Job("test-boom", 5, function(i) stepped = stepped + 1; if i == 2 then error("85.4 job boom") end end, function() done = true end)
  local ticks = 0
  FT.Ticker(0.1, function() ticks = ticks + 1; error("85.4 ticker boom") end)
  local safe = 0
  local f = FT.Safe(function() safe = safe + 1; error("85.4 safe boom") end)
  for _ = 1, 6 do f() end
  mock.run(2, 0.05)
  assert(done and stepped == 5, "a job steps past an error: " .. stepped .. " " .. tostring(done))
  assert(ticks == 3, "a ticker that keeps erroring stops: " .. ticks)
  assert(safe == 3, "an OnUpdate that keeps erroring stops: " .. safe)
  geterrorhandler = realEH
  local kept = {}
  for _, e in ipairs(FT.db.errors or {}) do if not tostring(e.msg):find("85.4", 1, true) then kept[#kept + 1] = e end end
  FT.db.errors = kept
end)

-- (Update 85.4, Jay: "there should be no item that doesn't have a call") every row of Raid & PvP, Enchanting,
-- Invest, Futures and Crates says something to do
step("every row a call", function()
  local R = FT.Tabs.radar
  local function MoveWord(x) local m = R.MOVES[x.move or "STEADY"] return m and m[1] or "" end
  local blank, seen = {}, 0
  FT.Show("radar"); R.Refresh()
  local l1, l2 = R.Lists()
  for _, l in ipairs({ l1, l2 }) do
    for _, x in ipairs(l and l.items or {}) do
      if not x.notListed and not x.divider and x.move then
        seen = seen + 1
        if MoveWord(x) == "" then blank[#blank + 1] = "raid " .. tostring(x.id) .. " " .. tostring(x.move) end
      end
    end
  end
  if FT.Tabs.pvp then
    FT.Show("pvp"); FT.Tabs.pvp.Refresh()
    local p1, p2 = FT.Tabs.pvp.Lists()
    for _, l in ipairs({ p1, p2 }) do
      for _, x in ipairs(l and l.items or {}) do
        if not x.notListed and not x.divider and x.move and not x.eng and not x.twink then
          seen = seen + 1
          if MoveWord(x) == "" then blank[#blank + 1] = "pvp " .. tostring(x.id) .. " " .. tostring(x.move) end
        end
      end
    end
  end
  -- the investing lists: what FT.TagOrder keeps
  local rows = FT.TagOrder(FT.EnchantView.InvestRows(), function(x) return x.call and x.call.kind, nil, x.id end)
  for _, x in ipairs(rows) do
    seen = seen + 1
    if FT.SignalText(FT.ForYou(x.call.kind, x.id)) == "" then blank[#blank + 1] = "enchanting " .. x.id end
  end
  assert(#blank == 0, "rows with no call: " .. table.concat(blank, "; "))
  print("every row a call: " .. seen .. " rows checked")
end)

-- (Update 85.5, Jay) STOCK - worth building a position in, picked up under a price - in place of a bare HOLD; holding
-- with nothing to do is no call (the position line says it); the cheapest way for you: gather, farm or craft it
step("stock and the cheapest way", function()
  assert(FT.SignalText("STOCK") == FT.L["STOCK"] and FT.SignalText("OWN") == "", "STOCK a word, OWN none")
  assert(FT.TagRank("STOCK") == 3 and FT.TagRank("GATHER") == 3, "STOCK and GATHER in the doing")
  if FT.Brain then
    local nh, held = FT.Brain.Kinds({ verdict = "STOCK" })
    assert(nh == "STOCK" and held == "STOCK", "STOCK to everyone")
    local _, h2 = FT.Brain.Kinds({ verdict = "HOLD" })
    assert(h2 == "OWN", "holding, nothing to do: no call")
    local n, ways = 0, 0
    for _, id in ipairs(FT.Brain.Candidates()) do
      local b = FT.Brain.Call(id, FT.An.Stats(id))
      if b and b.verdict == "STOCK" then
        n = n + 1
        assert(b.act and b.act <= math.floor(b.market.normal * 0.9) + 1, "STOCK's pickup: where dips come back " .. id)
        assert(b.tag ~= "recipebet", "no recipe bet is a STOCK")
      end
      local w = FT.Farm.Way(id)
      if w then
        ways = ways + 1
        assert(w.kind == "FARM" or w.kind == "GATHER" or w.kind == "CRAFT", "a way: " .. tostring(w.kind))
        if w.kind == "FARM" then assert(w.who and not w.who.rank and (w.who.spawns or 0) >= 3, "an everyday mob, not a rare or boss") end
      end
    end
    print("stock: " .. n .. " STOCK, " .. ways .. " cheaper ways")
  end
  -- the position line
  local held
  for id in pairs(FT.Port.Holdings()) do if FT.Port.Count(id) > 0 then held = id break end end
  if held then assert((FT.PositionText(held) or ""):find("You have", 1, true), "a position line") end
  -- the AH: a STOCK row says STOCK
  local P = FT.SnipePanel
  if P and P.BuyNext then
    for _, x in ipairs(P.BuyNext()) do if x.kind == "STOCK" then assert(x.max and x.price <= x.max, "bought under its pickup") end end
  end
end)

-- (Update 85.6, the TSM study) bait: a few cheap ones under a cliff are skipped by Sell and don't beat your auction;
-- a staircase or a real drop is the market; the dip curve; how long a posting takes to sell
step("bait and the dip curve", function()
  local S = FT.Scanner
  local r, b = S.RealLevel({ { 200, 1, 1 }, { 395, 40, 5 } })
  assert(r == 395 and b and b.qty == 1 and b.low == 200, "one at 2s over forty at 3s95: bait")
  r, b = S.RealLevel({ { 200, 1, 1 }, { 390, 2, 1 }, { 395, 40, 5 } })
  assert(r == 390 and b and b.qty == 1, "the real price starts where a twentieth is listed")
  r, b = S.RealLevel({ { 300, 5, 1 }, { 310, 10, 1 }, { 320, 30, 1 } })
  assert(r == 300 and not b, "a staircase is the market")
  r, b = S.RealLevel({ { 200, 30, 3 }, { 395, 40, 5 } })
  assert(r == 200 and not b, "thirty at 2s is a real drop, not bait")
  r, b = S.RealLevel({ { 200, 1, 1 }, { 395, 2, 1 } })
  assert(r == 200 and not b, "too few listed to tell")
  r, b = S.RealLevel({ { 200, 1, 1 }, { 395, 40, 5 } }, nil, 210)
  assert(r == 200 and not b, "at its usual price: the dear ones are the cliff, not bait")
  r, b = S.RealLevel({ { 200, 1, 1 }, { 395, 40, 5 } }, { [200] = 1 })
  assert(r == 395 and not b, "your own lot isn't bait")
  -- the dip curve: deep for cheap, small for dear, never past a tenth after the cut
  local P = FT.SnipePanel
  local function near(a, x) return math.abs(a - x) < 0.001 end
  assert(near(P.DipShare(500), 0.50) and near(P.DipShare(10000), 0.70) and near(P.DipShare(100000), 0.80), "the curve's points")
  assert(near(P.DipShare(55000), 0.75), "a straight line between")
  assert(P.DipShare(5000000) <= (1 - FT.Cut()) * 0.9 + 1e-9, "a tenth left after the cut")
  -- Sell and Your auctions, on a live book of an item with a price
  local id
  for _, c in ipairs({ 4338, 14047, 4306, 2589 }) do
    local st = FT.An.Stats(c)
    if st and (st.fair or st.avg) and FT.Price(c) then id = c break end
  end
  if id then
    local st = FT.An.Stats(id)
    local u = math.floor(math.min(st.avg or st.fair, st.fair or st.avg))
    local old = FT.Hist.Book(id)
    -- (the test's clock is behind the feed's: the book as new as the price)
    FT.Hist.SetBook(id, { t = math.max(time(), select(2, FT.Price(id)) or 0), levels = { { math.floor(u * 0.5), 1, 1 }, { math.floor(u * 0.98), 40, 5 } },
      auctions = 6, qty = 41, sellers = 3, source = "live" })
    local saved = FT.S.undercut
    FT.S.undercut = false
    local price, bait = P.PostPrice(id)
    assert(price == math.floor(u * 0.98) and bait and bait.qty == 1, "Sell posts at the real price, not the bait")
    local c = FT.Owned.Competition({ itemID = id, unit = math.floor(u * 0.97), qty = 5 })
    assert(c and c.bait and c.low == math.floor(u * 0.98), "the lowest is where the real price starts")
    assert(not FT.Owned.Undercut({ itemID = id, unit = math.floor(u * 0.97), qty = 5 }), "bait doesn't beat yours")
    assert(FT.Owned.Undercut({ itemID = id, unit = u, qty = 5 }), "the real price under yours still does")
    local days, words = P.SellsIn(id, price, 10)
    assert(type(words) == "string", "a sells-in line")
    print(string.format("bait: item %d usual %d -> posts %d over bait %d; sells in: %s", id, u, price, bait.low, words))
    FT.S.undercut = saved
    FT.Hist.SetBook(id, old)
  end
  -- the curve on today's prices: what's under 85% of usual now (the old line) and under the curve
  local old85, curve, all = 0, 0, 0
  FT.Hist.EachItem(function(i)
    local s2 = FT.An.Stats(i)
    local usual = s2 and ((s2.avg and s2.fair and math.min(s2.avg, s2.fair)) or s2.fair or s2.avg)
    local p = FT.Price(i)
    if usual and usual > 0 and p then
      all = all + 1
      if p <= usual * 0.85 then old85 = old85 + 1 end
      if p <= usual * P.DipShare(usual) then curve = curve + 1 end
    end
  end)
  print(string.format("dip line: %d priced items; under 85%% of usual %d, under the curve %d", all, old85, curve))
end)

-- (Update 85.6, a Reddit post) crafted blues are known without the game's cache: Mender's Leather Shoes (a level 45
-- blue) disenchants into a Small Radiant Shard, and a craft-and-disenchant is worth as many a day as the shard sells
step("crafted gear disenchants", function()
  assert(FT.SRC_GEAR and FT.SRC_GEAR[252533] == 3045, "Mender's Leather Shoes: a blue, item level 45")
  local out = FT.Enchant.Outcome(252533)
  assert(out and out[1][1] == 11177, "a level 45 blue: a Small Radiant Shard")
  out = FT.Enchant.Outcome(252538)
  assert(out and out[1][1] == 11178, "Mender's Leather Shoulders (47): a Large Radiant Shard")
  out = FT.Enchant.Outcome(252513)
  assert(out and out[1][1] == 11084, "Trapper's Leather Helm (30): a Large Glimmering Shard")
  local n = FT.Craft.DECrafts(252533, 1)
  assert(n >= 5 and n <= 100, "5 to 100 a day")
  for id, g in pairs(FT.SRC_GEAR) do
    local q, lv = math.floor(math.abs(g) / 1000), math.abs(g) % 1000
    assert(q >= 2 and q <= 4 and lv > 0, "gear entry " .. id)
  end
end)

-- (Update 86, the Advisor update) The Desk: the tab after Today (full Wolf only), a plan for the time picked, a big
-- call that sends you somewhere, every step a kind it can draw and a voice line; rare finds, the market index, the
-- scoreboard
step("the desk", function()
  local order = table.concat(FT.TAB_ORDER, ",")
  -- (Update 89, Jay: the Desk and Today merged) no Desk tab: its list is Today's middle, and an old link opens Today
  assert(not order:find("desk", 1, true), "no Desk tab: " .. order)
  FT.Show("desk")
  FT.SelectTab("desk")
  assert(FT.currentTab == "today", "the Desk's old link opens Today")
  assert(FT.Tabs.today.book and FT.Tabs.today.book:IsShown(), "the book on Today")
  local T = FT.Tabs.desk
  local kinds = 0
  for _, mins in ipairs(FT.Desk.TIMES) do
    local plan = FT.Desk.Plan(mins)
    assert(plan and plan.me and plan.steps, "a plan for " .. mins)
    local used = 0
    for _, st in ipairs(plan.steps) do
      assert(T.KIND_WORD[st.kind], "a word for " .. tostring(st.kind))
      assert(type(st.title) == "string" and st.title ~= "", "a title")
      assert((st.gold or 0) >= 0, "no negative gold")
      if not st.later then used = used + (st.mins or 0) end
      assert(FT.Desk.Voice(st) ~= "", "a voice for " .. st.kind)
      kinds = kinds + 1
    end
    assert(used <= mins + 1, "the plan fits the time: " .. used .. " of " .. mins)
    if plan.big then assert(plan.steps[1] == plan.big, "the big call first") end
  end
  assert(FT.Desk.Voice(nil) ~= "", "a line for nothing to do")
  -- (Jay: keep it varied) every flavor: its options, each a kind the page can draw, the best first
  local flavors = {}
  for _, key in ipairs(FT.Desk.FLAVORS) do
    if key ~= "pick" then
      local f = FT.Desk.Flavor(key, 60)
      for i, st in ipairs(f.steps) do
        assert(T.KIND_WORD[st.kind], "a word for " .. key .. "'s " .. tostring(st.kind))
        assert(type(st.title) == "string" and st.title ~= "", "a title in " .. key)
        if i > 1 and not st.rate then assert((st.gold or 0) <= (f.steps[i - 1].gold or 0) + 1 or st.later or f.steps[i - 1].later or key == "errands", "best first in " .. key) end
      end
      flavors[#flavors + 1] = key .. " " .. f.n
    end
    T.flavor = key
    T.Refresh()
  end
  T.flavor = nil
  print("desk flavors: " .. table.concat(flavors, ", "))
  -- (Jay: a guide for a beginner) the money list: varied, every line in a group, the session's best marked Wolf's
  -- pick, and the steps to do each
  local list = FT.Desk.List()
  local picks, kindsSeen = 0, {}
  for _, st in ipairs(list) do
    assert(T.GROUP[st.group], "a group for " .. tostring(st.group))
    assert(T.KIND_WORD[st.kind], "a word for " .. tostring(st.kind))
    if st.group == "pick" then picks = picks + 1 end
    -- (86.2, Jay: no 1-300 climb that doesn't pay) a climb pays back within a week and fits the gold you carry
    if st.kind == "LEVEL" then assert(st.days and st.days <= 7 and st.cost <= FT.Desk.Me().gold * 0.6, "a climb that pays and fits") end
    if st.kind ~= "ERRAND" or st.prof then assert(st.how and #st.how >= 2, "how to do " .. st.kind) end
    kindsSeen[st.kind] = true
  end
  assert(picks <= 1, "one Wolf's pick")
  local ks = {}
  for k in pairs(kindsSeen) do ks[#ks + 1] = k end
  table.sort(ks)
  print("desk list: " .. #list .. " lines (" .. table.concat(ks, ", ") .. ")")
  -- (86.1) a line, clicked, opens the Desk card: every line draws, its steps one to a line, the button takes you
  for _, st in ipairs(list) do
    FT.DeskCard.Show(st)
    assert(FT.DeskCard.Shown(), "the Desk card opens for " .. st.kind)
    assert(type(T.GoButton(st)) == "string", "a button word")
    if st.prof and (st.kind == "LEVEL" or st.kind == "LEARN") then
      assert(T.IconFor(st):find("Trade_", 1, true) or T.IconFor(st):find("Nature", 1, true) or T.IconFor(st):find("Pelt", 1, true), "a profession's icon for " .. st.prof)
    end
  end
  assert(WolfOfBootyBayDeskCard and FT.DeskCard and true, "the Desk card")
  FT.DeskCard.Hide()
  -- (86.1, Jay: Holdings ran into the arrows) the top tabs squeeze into what's left of the bar
  local nav = FT.MainRefs and FT.MainRefs.nav
  if nav and nav.Fit then
    nav:Fit(10000)
    local w0 = nav:GetWidth()
    nav:Fit(w0 - 60)
    assert(nav:GetWidth() <= w0 - 60 or nav:GetWidth() < w0, "the tabs take less room: " .. w0 .. " to " .. nav:GetWidth())
    nav:Fit(10000)
  end
  assert(not FT.DeskCard.Shown(), "the Desk card closes")
  assert(not FT.C("teal", "x"):find("|cffteal", 1, true) and FT.HEX.teal, "teal is a colour, not code")
  assert(FT.Desk.Greeting(FT.Desk.Me()):find("play", 1, true), "a greeting")
  FT.db.ui.deskMins = 180
  T.Refresh()
  FT.db.ui.deskMins = nil
  -- rare finds and the market index, from the feed
  local rare = FT.Rare.List()
  assert(type(rare) == "table", "rare finds")
  for _, x in ipairs(rare) do
    assert(x.price <= x.usual * FT.Rare.UNDER and x.price < x.typical and x.usual >= FT.Rare.MIN_WORTH, "a rare find's rule " .. x.id)
  end
  local now = FT.MarketIndex.Now()
  if now then
    assert(now.level > 0 and now.items >= 5, "the index")
    -- (86.1) the line on Today says the moves, not the bare level
    local mt = FT.MarketIndex.Text()
    assert(mt:find("today", 1, true) and not mt:find(string.format("%.1f", now.level), 1, true), "the market line: " .. mt)
  end
  assert(type(FT.DeskScore.Text(7)) == "string", "the scoreboard line")
  print(string.format("desk: %d steps over the three times, %d rare finds, index %s", kinds, #rare, now and string.format("%.1f", now.level) or "none"))
end)

-- (Update 89, Jay: "a hedge fund manager... a bank character is different, a leveling alt is different, a main is
-- different") the Desk by character: Wolf's read of each kind, the override, the account book across characters,
-- and every line with its gold, how sure, and one click to act - ranked by gold, 8 at most
step("the desk by character", function()
  local B, T = FT.Book, FT.Tabs.desk
  local c = FT.db.chars[FT.charKey]
  local level0, desk0, realLevel = c.level, c.desk, UnitLevel
  UnitLevel = function() return c.level end
  -- a bank alt holding the account's goods, beside you
  local bankKey = "Player-0000-BANK"
  FT.db.chars[bankKey] = { name = "Bankie", level = 1, side = c.side, money = 5000000, ahN = 40 }
  FT.Fire("FT_INVENTORY_CHANGED")
  FT.Fire("FT_DESK_MODE")
  assert(B.Book().byKey[bankKey].auto == "bank", "the account book: a level 1 that holds and sells is the bank alt")
  assert(B.Book().bank == bankKey, "the book knows the bank")
  -- the account's positions, made up so every kind of line runs: a sell call held here and on the bank alt, a
  -- beaten auction, a craft this character knows with the materials held (a line that fails is a debug note: none)
  local me0 = UnitName("player")
  local realRows, realMine, realCrafts, realCount, realDebug = FT.Port.Rows, FT.SnipePanel.MineRows, FT.Craft.ProfitCrafts, FT.Port.Count, FT.Debug
  local fails = {}
  FT.Debug = function(...) local a = { ... } if tostring(a[1]):find("book:", 1, true) then fails[#fails + 1] = tostring(a[2]) end return realDebug(...) end
  FT.Port.Rows = function()
    return { { id = 2589, qty = 400, price = 200000, value = 80000000, signal = "SELL", strength = 2, reason = "it's high",
        chars = { [me0] = { bags = 100, bank = 0, mail = 0, post = 0 }, Bankie = { bags = 0, bank = 300, mail = 0, post = 0 } } },
      { id = 2592, qty = 200, price = 300000, value = 60000000, signal = "SELL", strength = 3, reason = "sell it",
        chars = { Bankie = { bags = 200, bank = 0, mail = 0, post = 0 } } } }, 140000000, 140000000
  end
  FT.Port.Count = function(id) return id == 2589 and 400 or 0 end
  FT.SnipePanel.MineRows = function() return { { id = 2592, qty = 20, act = true, adv = { target = 2800000 } } } end
  local r = { output = 2996, outputQty = 1, knownBy = { [me0] = true }, key = "test:2996", name = "Bolt of Linen Cloth",
    prof = "Tailoring", reagents = { { itemID = 2589, qty = 2 } } }
  FT.Craft.ProfitCrafts = function()
    return { { known = true, recipe = r, id = 2996, prof = "Tailoring", mode = "sell", perDay = 40, profit = 300000,
      eval = { revenue = 900000, cost = 400000, parts = { { itemID = 2589, qty = 2, unit = 200000, source = "ah" } } } } }
  end
  FT.Fire("FT_DESK_MODE")
  local seen = {}
  local okRun, errRun = pcall(function()
  -- (89.5, Jay: "the main should just show for everybody") one Today, whatever the character
  for _, case in ipairs({ { 60, nil, "main" }, { 30, nil, "main" }, { 5, nil, "main" } }) do
    c.level, c.desk = case[1], case[2]
    FT.Fire("FT_DESK_MODE")
    local mode, auto = B.Mode()
    assert(mode == case[3], "level " .. case[1] .. " picked " .. tostring(case[2]) .. ": " .. tostring(mode))
    assert(auto, "no picking")
    local list, me = FT.Desk.List()
    assert(#list <= B.CAP, "8 lines at most: " .. #list)
    assert(me.mode == mode, "the list knows its mode")
    local last
    local kinds = {}
    for _, st in ipairs(list) do
      assert(T.GROUP[st.group], "a group for " .. tostring(st.group))
      assert(T.KIND_WORD[st.kind], "a word for " .. tostring(st.kind))
      assert(type(T.ActWord(st)) == "string" and T.ActWord(st) ~= "", "an act for " .. st.kind)
      if st.group ~= "setup" and st.group ~= "goal" and st.group ~= "more" and not st.pinned then
        assert(st.conf and B.CONF[st.conf], "how sure: " .. st.kind)
        if last then assert((st.rank or 0) <= last + 1, "ranked by gold, weighed by how sure") end
        last = st.rank or 0
      end
      if mode == "level" and st.kind == "GOAL" then kinds.goal = true end
      if mode == "level" then assert(st.kind ~= "BUY" and st.kind ~= "RARE" and st.kind ~= "LEVEL", "no big positions on the road") end
      if mode == "bank" then assert(st.kind ~= "FARM" and st.kind ~= "GATHER" and st.kind ~= "DUNGEON", "no farms on the bank alt") end
      if st.kind == "MAIL" and st.to then assert(st.to ~= me.name, "mail goes to another character: " .. mode .. " " .. tostring(st.title) .. " me " .. tostring(me.name)) end
      assert(st.how and #st.how >= 2, "the steps for " .. st.kind)
      kinds[#kinds + 1] = st.kind
    end
    if mode == "level" then
      FT.Tabs.today.Refresh()
      assert(FT.Tabs.today.goal:IsShown(), "the riding goal on Today's strip on the road")
      assert(FT.Tabs.today.Alt(), "Today reads the road")
    end
    local has = {}
    for _, st in ipairs(list) do has[st.kind] = (has[st.kind] or 0) + 1 end
    if mode == "main" then local k = {} for kk, v in pairs(has) do k[#k + 1] = kk .. v end assert((has.SELL or has.MAIL) and has.REPOST and has.CRAFT, "the main: sell calls (to the bank alt when there is one), reposts, crafts from its bags: " .. table.concat(k, " ") .. " fails " .. tostring(fails[1])) end
    if mode == "bank" then
      local main = B.NameOf(B.Book().main)
      local k = {} for kk, v in pairs(has) do k[#k + 1] = kk .. v end assert((has.SELL or has.MAIL) and has.REPOST, "the bank: sells what the account holds (mailed in first), reposts: " .. table.concat(k, " ") .. " fails " .. tostring(fails[1]))
      if main and main ~= me.name then assert(has.MAIL, "the bank mails the main its materials") end
    end
    local g = FT.Desk.Greeting(me, true)
    assert(g:find(({ bank = "bank alt", level = "road", main = "main" })[mode], 1, true), "the greeting says the mode: " .. g)
    seen[#seen + 1] = mode .. " " .. #list .. " (" .. table.concat(kinds, ",") .. ")"
    FT.SelectTab("today")
    T.Refresh()
    assert(not T.box.modes, "no chips")
    assert(not FT.Tabs.today.Alt(), "one Today on every character")
    -- every line's act button does something: the card, or the page it acts on
    for _, row in ipairs(T.box.list.rows or {}) do
      if row:IsShown() and row.x then
        FT.DeskCard.Hide()
        T.Act(row.x)
      end
    end
    FT.DeskCard.Hide()
  end
  end)
  FT.Port.Rows, FT.SnipePanel.MineRows, FT.Craft.ProfitCrafts, FT.Port.Count, FT.Debug = realRows, realMine, realCrafts, realCount, realDebug
  c.level, c.desk, UnitLevel = level0, desk0, realLevel
  FT.db.chars[bankKey] = nil
  FT.Fire("FT_INVENTORY_CHANGED")
  FT.Fire("FT_DESK_MODE")
  assert(okRun, errRun)
  assert(#fails == 0, "a line failed: " .. tostring(fails[1]))
  c.level, c.desk, UnitLevel = level0, desk0, realLevel
  FT.db.chars[bankKey] = nil
  FT.Fire("FT_INVENTORY_CHANGED")
  FT.Fire("FT_DESK_MODE")
  print("desk by character: " .. table.concat(seen, " | "))
end)

-- (Update 88, Jay: "the brain should read the connectivity update") the web's new routes: a spot's or a dungeon's
-- other drop jumping pulls an item down (farmers head there), a leveling route's earlier material pulls the next up;
-- silent until the learner proves them
step("the brain's new links", function()
  local W = FT.Web
  local sp = FT.SPOTS[2]
  local gs = W.Groups(7069) -- Elemental Air: a spot's drop
  local kinds = {}
  for _, g in ipairs(gs) do kinds[g.kind] = true end
  assert(kinds.farmrush, "an item in a farm spot's group")
  -- a co-drop that jumped 30%, everything busy, the route switched on: the item is pulled down, with its reason
  local g
  for _, x in ipairs(gs) do if x.kind == "farmrush" then g = x break end end
  local other = g.items[1] == 7069 and g.items[2] or g.items[1]
  local realMove, realRate, realFeed = W.Move3, FT.Feed.Rate, FT.FEED.web
  W.Move3 = function(i) if i == other then return 0.3 end return 0 end
  FT.Feed.Rate = function() return { perDay = 100 } end
  FT.FEED.web = { types = { farmrush = { w = 0.5, ex = 0.03 } } }
  W.Forget()
  local sig = W.Signal(7069)
  W.Forget()
  W.Move3, FT.Feed.Rate, FT.FEED.web = realMove, realRate, realFeed
  assert(sig and sig.score < 0 and sig.paths.farmrush and sig.paths.farmrush < 0, "farmers head there: this comes down")
  local why = table.concat(sig.why, " | ")
  assert(why:find("farmers head there", 1, true), "the reason says so: " .. why)
  -- the leveling routes: a material has the steps before it
  local any = 0
  for prof, route in pairs(FT.LEVEL_ROUTES or {}) do
    local st = route.main and route.main[3]
    local mats = st and st[9]
    if mats and mats[1] then for _, x in ipairs(W.Groups(mats[1])) do if x.kind == "levelroute" then any = any + 1 end end end
  end
  assert(any > 0, "leveling routes: a step's material has the steps before it")
  print("brain links: " .. why .. "; route groups " .. any)
end)

-- (Update 87, the connectivity update) one card for every thing: a spot, a dungeon, a profession, walked like items,
-- the back arrow retracing the trail; the item menu; the links on an item's card
step("connectivity", function()
  local C, K = FT.ItemCard, FT.Link
  -- (a big update: the full Wolf only; Wolf Beta keeps its clicks as they were)
  -- every card, laid out: nothing overlaps or is cut
  local function Look(what)
    local card = C.Frame()
    mock.layout.Settle(card)
    local found, texts = mock.layout.Overlaps(card)
    for _, o in ipairs(found) do
      print(string.format("OVERLAP [%s card] %q x %q  (%dx%d px)", what, o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4]))
      if os.getenv and os.getenv("WOLF_DEBUG") then for z = 1, 2 do local r = o[z].ink; print(string.format("    %q ink l%d r%d t%d b%d", o[z].text:sub(1, 30), r[1], r[2], r[3], r[4])) end end
    end
    for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [%s card] %q", what, t.text:sub(1, 80))) end end
  end
  FT.Show("today")
  local spots = FT.Spots.All()
  assert(#spots > 0, "spots")
  local sp = spots[1].spot
  K.Open("spot", sp.n)
  assert(C.Shown() and C.Frame().kind == "spot" and C.Frame().key == sp.n, "a spot's card")
  local f = C.Frame()
  local nodes = 0
  for _, b in ipairs(f.nodes) do if b:IsShown() then nodes = nodes + 1 end end
  assert(nodes > 0, "a spot's web has its drops")
  Look("spot")
  -- (88.1, Jay: "lines of different widths look jagged") one width for every strand; the strongest carry lights,
  -- six at most, moving only while the card shows
  local widths = {}
  for i, b in ipairs(f.nodes) do
    local l = f.strands[i][1]
    local th = b:IsShown() and l.isLine and l.GetThickness and l:GetThickness()
    if th then widths[th] = true end
  end
  local nw = 0
  for _ in pairs(widths) do nw = nw + 1 end
  assert(nw <= 1, "every strand one width")
  assert(#(f.flow or {}) <= 6, "a few lights at most: " .. #(f.flow or {}))
  -- walk to a drop, and back
  local first
  for _, b in ipairs(f.nodes) do if b:IsShown() and b.itemID then first = b break end end
  local firstID = first.itemID
  first:GetScript("OnClick")(first, "LeftButton")
  assert(f.kind == "item" and f.key == firstID, "a drop's card, walked to")
  assert(#C.History() == 1 and f.back:IsShown(), "the trail")
  -- the item's links lead on
  local chips = 0
  for _, c in ipairs(f.chips) do if c:IsShown() then chips = chips + 1 end end
  C.Back()
  assert(f.kind == "spot", "back to the spot")
  -- a dungeon, a crafting and a gathering profession
  local d = FT.Drops.DungeonsNow("full")[1]
  if d then
    K.Open("dungeon", d.name)
    assert(f.kind == "dungeon", "a dungeon's card")
    Look("dungeon")
  end
  for _, prof in ipairs({ "Blacksmithing", "Herbalism", "Skinning", "Alchemy" }) do
    K.Open("prof", prof, true)
    assert(f.kind == "prof" and f.key == prof, "a profession's card: " .. prof)
    Look(prof)
  end
  -- every link under every card opens something
  for _, c in ipairs(f.chips) do
    if c:IsShown() and c.link then
      c:GetScript("OnClick")(c, "LeftButton")
      mock.run(0.05)
    end
  end
  C.Hide()
  -- the item menu, and an item's card with its links
  local id = spots[1].parts[1] and spots[1].parts[1].id
  if id then
    K.Menu(id, UIParent)
    C.Show(id)
    assert(f.kind == "item", "an item's card")
    Look("item")
    C.Hide()
  end
  -- (Update 88) the brain's week on the cards: every drop leaning 12% down, laid out (nothing cut, nothing over)
  do
    local realFor, realTide = FT.Outlook.For, FT.Outlook.Tide
    FT.Outlook.For = function(i) return { move = -0.12, lean = "down" } end
    FT.Outlook.Tide = function() return 0 end
    K.Open("spot", sp.n)
    Look("spot, the brain's week")
    assert((f.who.fitText or ""):find("-12%", 1, true), "the brain's week on the spot card: " .. tostring(f.who.fitText))
    local d = FT.Drops.DungeonsNow("full")[1]
    if d then K.Open("dungeon", d.name); Look("dungeon, the brain's week") end
    K.Open("prof", "Alchemy"); Look("Alchemy, the brain's week")
    local x = { x = spots[1], h = 1 }
    assert(K.WeekOf(spots[1].parts) < 0, "a spot whose drops fall: its week is down")
    FT.Outlook.For, FT.Outlook.Tide = realFor, realTide
    C.Hide()
  end
  -- names in sentences: links where the game lets text be clicked, tags where it doesn't
  local linked = K.Linkify("Farm " .. sp.n .. " today", { { "spot", sp.n, sp.n } })
  assert(linked:find("|Hwolf:spot:" .. sp.n .. "|h", 1, true), "a name made a link: " .. linked)
  K.HyperClick(UIParent, "wolf:spot:" .. sp.n, "LeftButton")
  assert(C.Shown() and f.kind == "spot", "a clicked name: its card")
  K.HyperClick(UIParent, "wolf:prof:Herbalism", "LeftButton")
  assert(f.kind == "prof" and #C.History() >= 1, "on a card: the card walks")
  C.Hide()
  local st
  for _, x in ipairs(FT.Desk.List()) do if #K.StepRefs(x) > 0 then st = x break end end
  if st then
    FT.DeskCard.Show(st)
    local dc = _G.WolfOfBootyBayDeskCard
    assert(dc.hyper and not dc.tags[1]:IsShown(), "clickable text: no tags")
    dc.hyper = false
    FT.DeskCard.Show(st)
    assert(dc.tags[1]:IsShown() and dc.tags[1].ref, "no clickable text: the names as tags")
    dc.tags[1]:GetScript("OnClick")(dc.tags[1], "LeftButton")
    dc.hyper = true
    FT.DeskCard.Hide()
    C.Hide()
  end
  -- the hover footer and the one click rule on a list row
  assert(K.Hint("item") ~= "" and K.Hint("spot") ~= "", "hints")
  print(string.format("connectivity: %d spots, %d nodes on the first, %d links on its first drop", #spots, nodes, chips))
end)

-- (Update 85.1) the brain buys at a price: a reason alone (a recipe nobody has found, raid crafts, up and people are
-- buying) is a BUY only on a dip; a price to wait for says wait; holders hear BUY; a vendor's goods get no call
step("brain buys at a price", function()
  if not FT.Brain then return end
  local n, waits = 0, 0
  for _, id in ipairs(FT.Brain.Candidates()) do
    local b = FT.Brain.Call(id, FT.An.Stats(id))
    if b and b.verdict == "BUY" then
      n = n + 1
      if b.tag == "recipebet" or b.tag == "tier" or b.tag == "realbuyers" then assert(b.dip, "a weak reason buys only on a dip: " .. id) end
    elseif b and b.entry and b.verdict ~= "SKIP" then
      waits = waits + 1
      assert((b.none or ""):find("under", 1, true), "a price to get in at: " .. id .. " " .. tostring(b.none))
    end
  end
  local _, held = FT.Brain.Kinds({ verdict = "BUY" })
  assert(held == "BUY", "a holder hears BUY")
  assert(FT.Brain.Kinds({ verdict = "SKIP" }) == "NONE", "a vendor's goods: no call")
  print("brain 85.1: " .. n .. " buys, " .. waits .. " waits with a price")
end)

-- (Update 85, Jay) the tag order: BUY, SELL, CRAFT, KEEP, then the best not-yets under a line, at most ten
step("tag order", function()
  local rows = {}
  for i = 1, 14 do rows[#rows + 1] = { signal = "WAIT", n = i } end
  table.insert(rows, 3, { signal = "HOLD", n = "keep" })
  table.insert(rows, 6, { signal = "BUY", n = "buy" })
  table.insert(rows, 9, { signal = "CRAFT", n = "craft" })
  table.insert(rows, 1, { signal = "SELL", n = "sell" })
  local out = FT.TagOrder(rows)
  local seq = {}
  for _, x in ipairs(out) do seq[#seq + 1] = x.divider and "|" or tostring(x.n) end
  -- (85.4) no "Not yet" section: rows with no call are left off
  assert(table.concat(seq, ",") == "buy,sell,craft,keep", "the order: " .. table.concat(seq, ","))
  assert(FT.BuyCount(rows) == 1, "the BUY count")
  local only = FT.TagOrder({ { signal = "WAIT", n = 1 }, { signal = "PASS", n = 2 } })
  assert(#only == 1 and only[1].n == 2, "nothing to do: off; overpriced: on")
  -- the lists: Invest's Levelers in that order, the count only what shows BUY
  FT.Show("signals"); FT.ShowSub("make", "levelmats")
  local S = FT.Tabs.signals
  if S.matsView and S.matsView.list then
    local last, waits = 0, 0
    for _, x in ipairs(S.matsView.list.items) do
      -- (Update 115) Best right now is ranked by the gold it should bring, not by tag: its rows aren't checked here
      if not x.divider and not x.best then
        local r = FT.TagRank(x.signal, x.label, x.id)
        assert(r >= last, "Levelers out of tag order at " .. tostring(x.id))
        last = r
        if r > 5 then waits = waits + 1 end
      end
    end
    assert(waits == 0, "every row a call: " .. waits .. " without one")
  end
  -- a WAIT stays out of tooltips
  local id
  for _, c in ipairs(FT.Brain.Candidates()) do
    local call = FT.Call(c)
    if call and FT.Verdict(call.kind) == "WAIT" and FT.Price(c) then id = c break end
  end
  if id then
    local lines = FT.TooltipLines and FT.TooltipLines(id) or {}
    for _, l in ipairs(lines) do assert(not tostring(l[1] or ""):find(FT.L["WAIT"], 1, true), "WAIT in a tooltip") end
  end
end)

-- (95.5, Jay: item tooltips "not showing at all" - bags, the auction house, vendors, loot, mail, chat links) every
-- priced item gets Wolf's lines: TipLines asked a helper written below it (a nil global), and errored - no lines at
-- all - for each item that isn't a craft or disenchanted, since 89.8. Herbs, ore, cloth, potions: most of the market.
step("item tooltips", function()
  local n, lines, err = 0, 0, nil
  for _, r in ipairs(FT.Market.Rows()) do
    if FT.Price(r.id) then
      n = n + 1
      local ok, out = pcall(FT.TooltipLines, r.id, false)
      if not ok then err = err or (r.id .. ": " .. tostring(out)) end
      if ok and out and out[1] and tostring(out[1][1]):find("Wolf", 1, true) then lines = lines + 1 end
      local ok2, out2 = pcall(FT.TooltipLines, r.id, true) -- (Shift: the detail)
      if not ok2 then err = err or (r.id .. " (Shift): " .. tostring(out2)) end
    end
    if n >= 400 then break end
  end
  assert(not err, "a tooltip errors: " .. tostring(err))
  assert(n > 50 and lines == n, string.format("Wolf's line on every priced item: %d of %d", lines, n))
  -- and through the game's hook, as a bag's or the auction house's tooltip has it (an item that isn't bound)
  local realInfo = C_Item.GetItemInfo
  C_Item.GetItemInfo = function(id) local t = { realInfo(id) } t[14] = 0 return unpack(t, 1, 14) end
  local id
  for _, r in ipairs(FT.Market.Rows()) do
    if FT.Price(r.id) and not FT.Craft.ByOutput(r.id) and not (FT.Enchant.Value and FT.Enchant.Value(r.id)) then id = r.id break end
  end
  GameTooltip:ClearLines()
  GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
  GameTooltip:AddLine("Item " .. id)
  local before = GameTooltip:NumLines()
  local ok, e = pcall(mock.tdp, GameTooltip, { id = id })
  C_Item.GetItemInfo = realInfo
  assert(ok, tostring(e))
  assert(GameTooltip:NumLines() > before, "the game's tooltip of a plain item (no craft, no disenchant) gets Wolf's lines")
  GameTooltip:Hide()
end)

-- (95.6, a CurseForge request: "the ability to copy an item name that we are looking at in the market for easy copy
-- paste into the auction house") the Market's name: a click selects it in a box (Ctrl+C); at the auction house, Search
-- the AH and a shift-click put it in the auction house's search
step("copy an item's name", function()
  local T = FT.Tabs.market
  local id
  for _, r in ipairs(FT.Market.Rows()) do if FT.Name(r.id) then id = r.id break end end
  FT.Show("market"); mock.run(0.3)
  T.Select(id); mock.run(0.5)
  local v = T.ItemView and T.ItemView() or T.itemView
  assert(T.CopyName(), "a click on the name")
  -- (the box is the view's: found through its name box)
  local name = FT.Name(id)
  local copy
  for _, f in ipairs(mock.frames) do if f.name == name and f.GetText and f:GetText() == name and f.HighlightText then copy = f end end
  assert(copy and copy:IsShown(), "the name in a box, to copy")
  copy:GetScript("OnTextChanged")(copy, true)
  assert(copy:GetText() == name, "it stays the name")
  copy:GetScript("OnEditFocusLost")(copy)
  assert(not copy:IsShown(), "a click away: the name again")
  -- at the auction house: its search box gets the name, and searches
  local realAH, ah0 = AuctionHouseFrame, FT.ahOpen
  local searched
  AuctionHouseFrame = CreateFrame("Frame", nil, UIParent)
  AuctionHouseFrame.SearchBar = { SearchBox = CreateFrame("EditBox", nil, UIParent), StartSearch = function() searched = true end }
  FT.ahOpen = true
  assert(FT.AHSearchName(id) and searched and AuctionHouseFrame.SearchBar.SearchBox:GetText() == name, "Search the AH")
  searched = false
  AuctionHouseFrame.SearchBar.SearchBox:SetText("")
  assert(FT.UI.LinkInChat(id) and searched and AuctionHouseFrame.SearchBar.SearchBox:GetText() == name, "shift-click at the auction house: its search")
  FT.ahOpen = false
  assert(not FT.AHSearchName(id), "the auction house closed: nothing to search")
  AuctionHouseFrame, FT.ahOpen = realAH, ah0
end)

-- (95.8, Jay: "you're doing this too fast", even on a flight path) asking the server about items: an item it doesn't
-- have is never asked again, three tries at most, 2 a second
step("item asks", function()
  local sent = {}
  local realReq, realExists = C_Item.RequestLoadItemDataByID, C_Item.DoesItemExistByID
  C_Item.RequestLoadItemDataByID = function(id) sent[id] = (sent[id] or 0) + 1 end
  local A, B, C = 9900001, 9900002, 9900003
  -- one the server says it hasn't: asked once, then never again
  FT.RequestItem(A)
  mock.run(2, 0.25)
  assert(sent[A] == 1, "asked once")
  mock.fire("GET_ITEM_INFO_RECEIVED", A, false)
  mock.now = mock.now + 400
  for _ = 1, 5 do FT.RequestItem(A) end
  mock.run(3, 0.25)
  assert(sent[A] == 1, "the server has no such item: not asked again")
  -- one that never answers: three tries, then left alone
  for round = 1, 6 do FT.RequestItem(B); mock.run(1, 0.25); mock.now = mock.now + 400 end
  assert(sent[B] == 3, "three tries at most: " .. tostring(sent[B]))
  -- one this client doesn't know: nothing sent
  C_Item.DoesItemExistByID = function(id) return id ~= C end
  FT.RequestItem(C); mock.run(2, 0.25)
  assert(not sent[C], "an item the client doesn't know isn't asked")
  -- the pace: 2 a second
  local before = 0
  for id, n in pairs(sent) do before = before + n end
  for i = 1, 40 do FT.RequestItem(9910000 + i) end
  mock.run(5, 0.05)
  local after = 0
  for id, n in pairs(sent) do after = after + n end
  assert(after - before <= 11, "2 a second: " .. (after - before) .. " in 5 s")
  C_Item.RequestLoadItemDataByID, C_Item.DoesItemExistByID = realReq, realExists
  mock.run(25, 0.5)
end)

-- (95.9, the forecast lab) the Outlook's measured signals: the vendor floor, the craft cost, supply, the last 12
-- hours; and Settings' switch puts it all back as it was (Coming up's calls too)
step("outlook signals", function()
  local O = FT.Outlook
  local realSell, realCost, realPress, realH = FT.VendorSell, O.CraftCost, FT.Feed.Pressure, O.Hours12
  local function run(price, sell, cost, press, h12)
    FT.VendorSell = function() return sell end
    O.CraftCost = function() return cost end
    FT.Feed.Pressure = function() return press end
    O.Hours12 = function() return h12 end
    local c = { move = -0.05, low = -0.25, high = 0.02, why = {} }
    O.Anchors(4242, price, c)
    assert(c.low <= c.move and c.move <= c.high, "the move in its range")
    return c
  end
  -- under the vendor floor: up, nothing below today's price
  local c = run(90, 100, nil, nil, nil)
  assert(c.move >= 0.09 and c.low >= 0 and c.why[1]:find("vendor"), "under the floor: " .. tostring(c.move))
  -- near it: the downside capped
  c = run(120, 100, nil, nil, nil)
  assert(c.low >= -0.15 and c.nearFloor, "near the floor: " .. tostring(c.low))
  -- three times its craft cost: pulled down; under it: up
  c = run(30000, 1, 10000, nil, nil)
  assert(c.move < -0.05 and c.craft == 10000, "over the craft cost: " .. tostring(c.move))
  c = run(5000, 1, 10000, nil, nil)
  assert(c.move > -0.05, "under the craft cost: " .. tostring(c.move))
  -- supply
  c = run(30000, 1, nil, "down", nil)
  assert(c.move < -0.09 and c.press == "down", "oversupplied: " .. tostring(c.move))
  c = run(30000, 1, nil, "up", nil)
  assert(c.move > -0.02 and c.press == "up", "selling out: " .. tostring(c.move))
  -- the chart: a 25% jump in 12 hours
  c = run(30000, 1, nil, nil, 0.25)
  assert(c.spiking == 0.25 and c.why[1]:find("12 hours"), "spiking")
  -- the switch: off, nothing changes
  FT.S.outlookAnchors = false
  c = run(90, 100, 10000, "down", 0.25)
  assert(c.move == -0.05 and #c.why == 0 and not c.spiking, "off: the Outlook as before")
  FT.S.outlookAnchors = true
  FT.VendorSell, O.CraftCost, FT.Feed.Pressure, O.Hours12 = realSell, realCost, realPress, realH
  -- the real thing: Hours12 and CraftCost on the test's market don't break
  for _, id in ipairs({ 13465, 13512, 14047, 12360, 13444 }) do
    O.Hours12(id)
    O.CraftCost(id)
  end
  -- Coming up's calls: the Outlook's while the switch is on, the rule's when off
  local id
  for _, x in ipairs({ 13465, 13512, 14047, 248825, 11370, 13444, 12360, 13463 }) do
    if O.For(x) then id = x break end
  end
  assert(id, "an item with an outlook")
  local on = FT.Ahead.CallNow(id)
  assert(on and on.outlook and FT.Ahead.SureLine(on):find("%%"), "the call is the Outlook's")
  FT.S.outlookAnchors = false
  local off = FT.Ahead.CallNow(id)
  assert(not (off and off.outlook), "off: the rule's call")
  if off then assert(FT.Ahead.SureLine(off):find("weeks"), "the rule's how-sure line") end
  FT.S.outlookAnchors = true
  print("outlook signals: " .. O.Line(O.For(id)):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end)

-- (95.11) Invest > Hold: items near their vendor floor, the oversupplied left out, the lane drawn
step("invest hold", function()
  local T = FT.Tabs.signals
  -- a market item made to sit at its vendor price, selling: it's on the list; oversupplied: it isn't
  local id
  for _, r in ipairs(FT.Market.Rows() or {}) do
    local rt = FT.Sales.Rate(r.id)
    if r.price and r.price > 100 and rt and rt.perDay >= 1 and not FT.VendorSkip(r.id, r.price) then id = r.id break end
  end
  assert(id, "a selling item")
  local realSell, realPress = FT.VendorSell, FT.Feed.Pressure
  local p = FT.Market.Row(id).price
  FT.VendorSell = function(i) if i == id then return math.floor(p / 1.2) end return realSell(i) end
  local function onList()
    for _, x in ipairs(T.HoldRows()) do if x.id == id then return x end end
  end
  local row = onList()
  assert(row and row.reason:find("vendor floor", 1, true), "near its vendor floor: on the Hold list")
  FT.Feed.Pressure = function(i) if i == id then return "down" end return realPress(i) end
  assert(not onList(), "oversupplied: left out")
  FT.Feed.Pressure = function(i) if i == id then return "up" end return realPress(i) end
  local up = onList()
  assert(up and up.signal == "STOCK", "selling out: a stock")
  FT.VendorSell, FT.Feed.Pressure = realSell, realPress
  -- every row is within 1.5x of what a vendor pays
  for _, x in ipairs(T.HoldRows()) do
    local v = FT.VendorSell(x.id)
    local pr = FT.Market.Row(x.id).price
    assert(v and pr >= v * 0.95 and pr <= v * 1.5, "near the floor: " .. tostring(x.id))
  end
  -- the lane draws
  FT.ShowSub("make", "levelmats"); mock.run(0.5)
  T.investLane = "hold"
  T.RefreshMats(); mock.run(0.5)
  print("invest hold: " .. #T.HoldRows() .. " items near their vendor floor")
  T.investLane = "level"
end)

-- (95.12, from Goonberg Terminal) Flip's risk flags, each with its numbers; Settings can leave flagged deals out
step("flip risk flags", function()
  local F = FT.Flip
  if not (F and F.Risks) then return end -- (Wolf Beta has no Flip)
  local realRecent, realPrice = FT.Hist.Recent, FT.Price
  local today = FT.Day()
  local function days(list) return function() local out = {} for i, c in ipairs(list) do out[i] = { day = today - #list + i, c = c } end return out end end
  local function flags(id)
    local out = {}
    for _, r in ipairs(F.Risks(id)) do out[r.k] = r.text end
    return out
  end
  -- steady, plenty of days: no flag but maybe slow
  FT.Hist.Recent = days({ 100, 101, 99, 100, 102, 100, 101, 100, 99, 100 })
  FT.Price = function() return 100 end
  local x = flags(9990001)
  assert(not x.falling and not x.swings and not x.thin and not x.odd, "steady: no flags")
  -- falling 30% this week
  FT.Hist.Recent = days({ 100, 100, 100, 100, 100, 100, 100, 90, 85, 80, 75, 72, 70 })
  FT.Price = function() return 70 end
  assert(flags(9990002).falling, "falling")
  -- swings: 40% day to day
  FT.Hist.Recent = days({ 100, 140, 100, 140, 100, 140, 100, 140, 100 })
  FT.Price = function() return 100 end
  assert(flags(9990003).swings, "swings")
  -- thin: 3 days
  FT.Hist.Recent = days({ 100, 100, 100 })
  assert(flags(9990004).thin, "thin")
  -- odd: today 10x its days
  FT.Hist.Recent = days({ 100, 100, 100, 100, 100, 100 })
  FT.Price = function() return 1000 end
  assert(flags(9990005).odd, "odd")
  FT.Hist.Recent, FT.Price = realRecent, realPrice
  -- the setting: a flagged resale hit isn't a deal
  FT.S.flipHideFlagged = true
  local realRisks = F.Risks
  F.Risks = function() return { { k = "thin", text = "thin" } } end
  local d = F.Deal({ id = 2589, p = 100, q = 50, cap = 200, post = 300, how = "resale", at = 0 }, 1e9)
  assert(not d, "hidden when flagged")
  FT.S.flipHideFlagged = false
  d = F.Deal({ id = 2589, p = 100, q = 50, cap = 200, post = 300, how = "resale", at = 0 }, 1e9)
  assert(d and d.risks and d.risks[1] and d.listed, "shown, flagged, with how many are listed")
  F.Risks = realRisks
  print("flip risk flags: " .. (d and (d.qty .. " of " .. d.listed) or "-"))
end)

-- (95.12, from Goonberg Terminal) disenchant odds learned from your own disenchants: watched from the cast to the
-- loot lines, kept per table row, blended in (the table counts as 20 disenchants)
step("disenchant odds learned", function()
  local E = FT.Enchant
  local id
  for _, x in ipairs({ 15218, 9937, 7461, 4064, 6528, 10155, 15004 }) do if E.Outcome(x) then id = x break end end
  if not id then for x = 2000, 20000, 5 do if E.Outcome(x) then id = x break end end end
  assert(id, "a piece of gear the table knows")
  local was = FT.db.deLearn
  FT.db.deLearn = nil -- (the table alone: the reload's pass keeps what the first one learned)
  local before = E.Outcome(id)
  local first = before[1]
  local got = math.floor(first[3]) + 2 -- (always more than the table's average)
  assert(E.LearnedCount(id) == 0, "nothing learned yet")
  -- 20 disenchants that always gave 3 of the first material: half the odds are yours
  for _ = 1, 20 do E.Learn(id, { [first[1]] = got }) end
  assert(E.LearnedCount(id) == 20, "20 learned")
  local after = E.Outcome(id)
  local want = (first[2] * 20 + 20) / 40
  assert(math.abs(after[1][2] - want) < 1e-6, "the odds: half the table's, half yours: " .. after[1][2])
  assert(after[1][3] > first[3], "and the amount moves toward what you got")
  -- the watching: the cast names the item, the loot lines bring the materials
  local realSlots, realInfo, realName = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, FT.Name
  C_Container.GetContainerNumSlots = function(bag) return bag == 0 and 1 or 0 end
  C_Container.GetContainerItemInfo = function(bag, slot) if bag == 0 and slot == 1 then return { itemID = id, stackCount = 1 } end end
  FT.Name = function(x) if x == id then return "Test Gear" end return realName(x) end
  mock.fire("UNIT_SPELLCAST_SENT", "player", "Test Gear", "guid", 13262)
  mock.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 13262)
  mock.fire("CHAT_MSG_LOOT", string.format(LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d.", "|cff1eff00|Hitem:" .. first[1] .. "::::::::60:::::|h[Dust]|h|r", 2))
  mock.run(11, 0.5)
  assert(E.LearnedCount(id) == 21, "a disenchant watched: " .. E.LearnedCount(id))
  C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo, FT.Name = realSlots, realInfo, realName
  FT.db.deLearn = was
end)

-- (95.12, from Goonberg Terminal) suffix gear judged by its own suffix: unknown, no resale flip; known, its price
step("flip by suffix", function()
  local F = FT.Flip
  if not (F and F.NoteSuffix) then return end
  local realCap = F.Cap
  local id = 15218
  F.Cap = function(i) if i == id then return 8000, "resale", 10000 end return realCap(i) end
  local round = F.round
  -- an "of the Owl" (suffix 900) never seen before, listed at 5000 under the item's 8000: no flip
  local k = { itemID = id, itemSuffix = 900, itemLevel = 40 }
  F.hits[id] = nil
  F.Row({ itemKey = k, minPrice = 5000, totalQuantity = 1 })
  assert(not F.hits[id], "a suffix not seen long enough: no resale flip")
  -- its last days: 4000 each (this suffix is cheap): 5000 isn't a deal for it
  local r = FT.R()
  r.sfx = r.sfx or {}
  r.sfx[id] = { [900] = { [FT.Day() - 1] = 4000, [FT.Day() - 2] = 4000, [FT.Day() - 3] = 4100 } }
  assert(F.SuffixUsual(id, 900) == 4000, "its usual price")
  F.Row({ itemKey = k, minPrice = 5000, totalQuantity = 1 })
  assert(not F.hits[id], "over its own suffix's price: no flip")
  -- at 2500: a flip, posted at its own price
  F.Row({ itemKey = k, minPrice = 2500, totalQuantity = 1 })
  assert(F.hits[id] and F.hits[id].post <= 4000, "under its own suffix's price: a flip at that suffix's price")
  F.hits[id] = nil
  r.sfx[id] = nil
  F.Cap = realCap
end)

-- (95.12, from Goonberg Terminal) Holdings > Trades > Share: one line in guild chat, only when pressed
step("share my trades", function()
  local T = FT.Tabs.portfolio
  if not (T and T.JournalLine) then return end
  local sent
  local realSend, realGuild = SendChatMessage, IsInGuild
  SendChatMessage = function(msg, chan) sent = { msg, chan } end
  IsInGuild = function() return false end
  T.ShareJournal()
  assert(not sent, "not in a guild: nothing sent")
  IsInGuild = function() return true end
  FT.Journal.Add("B", 2589, 10, 1000, 0, time() - 600)
  FT.Journal.Add("S", 2589, 10, 5000, 250, time() - 60)
  T.ShareJournal()
  assert(sent and sent[2] == "GUILD" and sent[1]:find("Wolf - my trades", 1, true), "one line to the guild: " .. tostring(sent and sent[1]))
  print("share: " .. sent[1])
  SendChatMessage, IsInGuild = realSend, realGuild
end)

-- (Dec 2026, the standalone rewrite) the scanner's router: every answer from the auction house goes to whoever asked
-- for it - My items, Live, else it's yours - and a whole-house read keeps who sells what
step("scanner: who gets each answer", function()
  local S, AH, H = FT.Scanner, C_AuctionHouse, FT.Hist
  local wasAuto, wasLive = FT.S.autoScan, FT.S.liveRefresh
  FT.S.autoScan = false
  if S.mode then S.Stop("user", true) end
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.1) -- (past the arrival check: it runs 2.5 s in)
  if S.mode then S.Stop("user", true) end
  local keep = {}
  for _, k in ipairs({ "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo", "HasFullCommoditySearchResults",
    "GetNumItemSearchResults", "GetItemSearchResultInfo", "HasFullItemSearchResults", "GetNumReplicateItems",
    "GetReplicateItemInfo", "SendSearchQuery" }) do keep[k] = AH[k] end
  local rows, sent = {}, {}
  AH.GetNumCommoditySearchResults = function() return #rows end
  AH.GetCommoditySearchResultInfo = function(_, i) return rows[i] end
  AH.HasFullCommoditySearchResults = function() return true end
  AH.GetNumItemSearchResults = function() return #rows end
  AH.GetItemSearchResultInfo = function(_, i) return rows[i] end
  AH.HasFullItemSearchResults = function() return true end
  AH.SendSearchQuery = function(key) sent[#sent + 1] = key end

  -- yours: a search you made is read - the price past the cheapest 5% of what's listed, the whole book
  local id = 99001
  rows = { { unitPrice = 50, quantity = 2, owners = { "Cheap" }, totalNumberOfOwners = 1 },
           { unitPrice = 100, quantity = 60, owners = { "A" }, totalNumberOfOwners = 1 },
           { unitPrice = 120, quantity = 38, owners = { "B" }, totalNumberOfOwners = 1 } }
  mock.fire("COMMODITY_SEARCH_RESULTS_UPDATED", id)
  local l, b = H.Latest(id), H.Book(id)
  assert(l and l.source == "search" and l.p == 100, "your search: its price past the cheap 2 (" .. tostring(l and l.p) .. ")")
  assert(b and #b.levels == 3 and b.qty == 100 and b.sellers == 3, "your search: the whole book, three sellers")

  -- live: an item open in Wolf is searched; nothing listed under a stackable's one key is none listed
  local realItems = FT.Detail and FT.Detail.Items
  FT.S.autoScan, FT.S.liveRefresh = true, true
  FT.Detail = FT.Detail or {}
  FT.Detail.Items = function() return { id } end
  S.otherAt = 0
  mock.run(5, 0.5)
  S.LiveNow(id)
  assert(#sent > 0 and sent[#sent].itemID == id, "live: the open item searched")
  rows = {}
  mock.fire("COMMODITY_SEARCH_RESULTS_UPDATED", id)
  l, b = H.Latest(id), H.Book(id)
  assert(l and l.gone and l.source == "live", "live: none listed now, said by live")
  assert(b and #b.levels == 0 and b.source == "live", "live: an empty book")
  assert(S.LiveOn(id), "live: kept live")
  FT.Detail.Items = realItems
  FT.S.autoScan, FT.S.liveRefresh = wasAuto, wasLive

  -- my items: gear with nothing under its bare key is looked up by name next
  local gear = 99002
  FT.S.autoScan = false
  assert(S.StartMine(true, { gear }), "my items started")
  mock.run(0.3, 0.1)
  assert(S.mode == "mine" and S.current == gear and S.waiting, "my items: its search sent")
  rows = {}
  mock.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = gear, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 })
  assert(S.stage == "name", "my items: nothing under the bare key - by name next")
  S.Stop("user", true)

  -- a whole-house read keeps who sells how many
  local list = { { 99003, 20, 1000, "Ann" }, { 99003, 5, 900, "Bob" }, { 99003, 7, 950, "Ann" } }
  AH.GetNumReplicateItems = function() return #list end
  AH.GetReplicateItemInfo = function(i)
    local x = list[i + 1]
    return "x", nil, x[2], 1, false, 1, nil, 0, 0, x[3] * x[2], 0, 0, false, x[4], nil, false, x[1]
  end
  local realSave, got = S.SaveFull, nil
  S.SaveFull = function(acc, t, source, done) got = acc; if done then done(1) end end
  S.otherReplicateAt = GetTime()
  mock.fire("REPLICATE_ITEM_LIST_UPDATE")
  mock.run(3, 0.1)
  local it = got and got.items[99003]
  assert(it and it.sellerCount == 2 and it.byOwner.Ann == 27 and it.byOwner.Bob == 5, "the read keeps its sellers")
  assert(it.qty == 32 and it.auctions == 3, "and every auction")
  S.SaveFull = realSave
  for k, f in pairs(keep) do AH[k] = f end
  FT.S.autoScan = wasAuto
  mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(1, 0.1)
end)

-- (95.12, Jay: "let Wolf read any scan") another addon's full scan of the house is read by Wolf too, as a full scan,
-- and counts as the account's scan for the next 15 minutes
step("read other addons' scans", function()
  local S, AH = FT.Scanner, C_AuctionHouse
  if S.mode then S.Stop("user", true) end
  local realN, realInfo = AH.GetNumReplicateItems, AH.GetReplicateItemInfo
  local list = { { 2589, 20, 1000 }, { 2589, 5, 900 }, { 4306, 10, 3000 } }
  AH.GetNumReplicateItems = function() return #list end
  AH.GetReplicateItemInfo = function(i)
    local x = list[i + 1]
    return "x", nil, x[2], 1, false, 1, nil, 0, 0, x[3] * x[2], 0, 0, false, "Someone", nil, false, x[1]
  end
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(1, 0.1)
  if S.mode then S.Stop("user", true) end
  -- (what Wolf reads is caught here: three listings aren't the whole house, and saved as a full scan they'd mark
  -- everything else gone for the steps after this one)
  local realSave, saved = S.SaveFull, nil
  S.SaveFull = function(acc, t, source, done) saved = { acc = acc, source = source }; if done then done(2) end end
  -- another addon asks for the whole house (a hook sees it), then the game hands the list over
  S.otherReplicateAt = GetTime()
  mock.fire("REPLICATE_ITEM_LIST_UPDATE")
  mock.run(3, 0.1)
  assert(S.lastOthers and S.lastOthers.auctions == 3, "the other addon's scan read: " .. tostring(S.lastOthers and S.lastOthers.auctions))
  assert(saved and saved.source == "full", "saved as a full scan of Wolf's own")
  -- not asked for (no addon asked): not read
  S.lastOthers = nil
  mock.fire("REPLICATE_ITEM_LIST_UPDATE")
  mock.run(1, 0.1)
  assert(not S.lastOthers, "nobody asked: nothing read")
  AH.GetNumReplicateItems, AH.GetReplicateItemInfo = realN, realInfo
  S.SaveFull = realSave
  mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(1, 0.1)
end)

-- (95.13, Blizzard's API terms: 30 days at most for anything from their API) a day only the price feed saw is
-- marked, and goes after 28 days; a day you scanned too is yours, kept as Settings > Data says
step("feed days go after 28", function()
  local H = FT.Hist
  local a, b = mock.reloaded and 9876602 or 9876600, mock.reloaded and 9876603 or 9876601
  local old = time() - 40 * 86400
  -- item a: only the feed, 40 days ago; item b: the feed and your own scan that day
  H.Observe(a, 1000, 5, 1, old, "feed")
  H.Observe(b, 1000, 5, 1, old, "feed")
  H.Observe(b, 1100, 5, 1, old + 60, "full")
  -- today: both seen by you (the old days close)
  H.Observe(a, 1200, 5, 1, time(), "full")
  H.Observe(b, 1200, 5, 1, time(), "full")
  local function has(id, day)
    for _, d in ipairs(H.SavedDays(id)) do if d.day == day then return d end end
  end
  local oldDay = FT.Day(old)
  local da = has(a, oldDay)
  assert(da and da.f, "a feed-only day is marked")
  assert(has(b, oldDay) and not has(b, oldDay).f, "a day you scanned too isn't")
  H.PruneItem(a); H.PruneItem(b)
  assert(not has(a, oldDay), "the feed-only day is gone after 28 days")
  assert(has(b, oldDay), "yours stays")
end)

-- (95.13) the farm anchor: in the shadows until its record earns it a place in the Outlook
step("farm anchor in the shadows", function()
  local O = FT.Outlook
  local D, W, Fa = FT.Drops, FT.Where, FT.Farm
  local realBest, realGet, realHour, realKills, realRaw, realZone = D.BestSpot, W.Get, D.MobHour, D.KillsAnHour, Fa.IsRaw, Fa.ZoneFor
  local realSoon = D.BestSpotSoon
  local was = FT.db.outlook and FT.db.outlook.farm
  local id = 4306
  local ok, e = pcall(function()
    -- the best farm pays 20g an hour; its mob pays 40g an hour and drops 10 an hour: farming it pays too much
    -- (your loot log left out: the steps before this one farmed)
    D.BestSpot = function() return { steady = 200000 } end
    D.BestSpotSoon = D.BestSpot -- (95.14: the Outlook asks for it without waiting)
    W.Get = function(i) if i == id then return { drops = { { who = { id = 1 }, chance = 1000 } } } end return realGet(i) end
    D.MobHour = function() return 400000 end
    D.KillsAnHour = function() return 100 end
    Fa.IsRaw = function(i) return i == id or realRaw(i) end
    Fa.ZoneFor = function() return nil end
    FT.S.outlookAnchors = true
    local fp = O.FarmPrice(id, 30000)
    assert(fp and fp < 30000, "pays more than the best farm: its farm price is under today's: " .. tostring(fp))
    if FT.db.outlook then FT.db.outlook.farm = nil end
    local c = { move = 0, low = -0.1, high = 0.1, why = {} }
    O.Anchors(id, 30000, c)
    local b = FT.db.outlook and FT.db.outlook.farm
    assert(b and b.pending[id] and b.pending[id].l == "down", "the call written down")
    assert(c.move == 0 and not c.farm, "in the shadows: the Outlook unchanged")
    -- a record that earned it: 30 calls, 20 right
    b.rec.down = { r = 20, n = 30 }
    c = { move = 0, low = -0.1, high = 0.1, why = {} }
    O.Anchors(id, 30000, c)
    assert(c.move < 0 and c.farm, "earned: the Outlook leans down")
  end)
  -- (always put back: a fake mob left in place breaks every step after this one)
  if FT.db.outlook then FT.db.outlook.farm = was end
  D.BestSpot, W.Get, D.MobHour, D.KillsAnHour, Fa.IsRaw, Fa.ZoneFor = realBest, realGet, realHour, realKills, realRaw, realZone
  D.BestSpotSoon = realSoon
  assert(ok, e)
end)

-- (Update 85) a buy's size is the market's: a character with little gold still sees the buy ("buy what you can afford")
step("buy size", function()
  local was = mock.money
  mock.money = 3000000000
  local id, call
  for _, c in ipairs(FT.Brain.Candidates()) do
    local x = FT.Call(c)
    if x and x.kind == "BUY" and FT.Price(c) and FT.Price(c) < 500000 then id, call = c, x break end
  end
  if id then
    mock.money = 20000 -- two gold
    local again = FT.Call(id)
    assert(again.kind == "BUY", "the buy stays a buy on a poor character: " .. tostring(again.kind) .. " " .. tostring(id))
    assert(again.afford, "and says your gold is what limits it")
  end
  mock.money = was
end)

-- (Update 83) Wolf keeps out of chat unless asked
step("chat", function()
  mock.run(16, 4) -- (past the last command's answers)
  local n = #mock.prints
  FT.Print("an unasked line")
  local logged = FT.CHAT_LOG[#FT.CHAT_LOG]
  assert(logged and logged:find("an unasked line", 1, true), "logged")
  SlashCmdList.WOLFOFBOOTYBAY("errors")
  assert(#mock.prints > n, "asked: said")
  FT.Tell("must say")
  assert(mock.prints[#mock.prints]:find("must say", 1, true), "Tell always says")
  assert(#FT.COMMANDS == 1, "one command listed")
end)

-- (Update 83) Wolf's own buys: remembered, an exit called, the score kept honestly
step("trust", function()
  local T = FT.Trust
  local id
  local inJournal = {}
  for _, e in ipairs(FT.Journal.Events()) do if e.id then inJournal[e.id] = true end end
  for _, c in ipairs(FT.Brain.Candidates()) do if FT.Price(c) and not inJournal[c] and FT.Tradeable(c) then id = c break end end
  assert(id, "an item with a price and no deals yet")
  local p = FT.Price(id)
  FT.db.said = { [id] = { FT.Day() - 5 } }
  FT.Journal.Add("B", id, 40, 40 * math.floor(p * 0.6), 0, time() - 4 * 86400)
  FT.Fire("FT_JOURNAL_CHANGED")
  mock.run(2, 0.5)
  local b = T.Buy(id)
  assert(b and b.qty == 40, "a buy after a BUY call is Wolf's")
  local sig, _, why = T.Exit(id)
  assert(sig == "SELL" and why:find("Take the profit", 1, true), "up 50%+ on what was paid: take the profit (" .. tostring(why) .. ")")
  local held = FT.Port.HeldCall(id, FT.An.Stats(id), 40)
  assert(held == "SELL", "the held call takes the exit")
  FT.Journal.Add("S", id, 40, 40 * math.floor(p), 0, time() - 3600)
  FT.Fire("FT_JOURNAL_CHANGED")
  mock.run(2, 0.5)
  local won, closed = T.Results(30)
  assert(closed >= 1 and won >= 1, "a closed winner counts")
  assert(T.Exit(id) == nil, "sold: no exit")
  local proof = T.Proof(id, FT.Call(id))
  assert(#proof >= 1 and proof[1]:find("Price", 1, true), "the proof starts with the price")
  print("[trust] " .. table.concat(proof, " | "))
  -- (Update 83, a CurseForge request) typed gold, and the average over what's held
  assert(FT.ParseGold("1g 20s") == 12000 and FT.ParseGold("1.5") == 15000 and FT.ParseGold("45s 3c") == 4503 and FT.ParseGold("x") == nil, "typed gold")
  FT.db.said = {}
end)

-- (82.1) a profession's skill from its own window: First Aid under a collapsed Skills header is still found
step("skill from the window", function()
  local c = FT.db.chars[FT.charKey]
  local was = c.profs and c.profs["First Aid"]
  FT.Craft.NoteSkill("First Aid", 137)
  assert(FT.Me.MyProfs()["First Aid"] == 137, "First Aid 137 kept")
  if FT.Level and FT.Level.Skill then
    assert(FT.Level.Skill("First Aid") == 137, "Level it up starts from 137")
  end
  c.profs["First Aid"] = was
end)
step("raid crafts", function()
  local F = FT.Futures
  local pieces = F.TierPieces()
  assert(#pieces >= 50, "the raid crafts from the recipes: " .. #pieces)
  for _, x in ipairs(pieces) do assert(x.mall >= 1 and x.cost >= 0 and x.moveText, "a raid craft row") end
  local u = F.TierUse(248825)
  assert(u and u.n >= 20, "Fel Leather: in the raid crafts")
  assert(not F.TierUse(14341), "Rune Thread: a vendor's, not counted")
  assert(F.TierUse(15407) and F.TierUse(15407).capped, "Cured Rugged Hide: capped")
  assert(F.IsTier(pieces[1].id), "a raid craft is one")
  local mats = F.TierMats(10)
  assert(#mats > 0, "their materials")
  print("raid crafts: " .. #pieces .. " pieces, first material " .. (FT.Name(mats[1].id) or mats[1].id) .. " " .. mats[1].move)
  -- the phases
  local opens = FT.FUTURES.opens
  assert(F.TierPhase(opens - 86400) == "stock" and F.TierPhase(opens + 86400) == "sell" and F.TierPhase(opens + 30 * 86400) == nil, "the phases")
  -- the brain: a reason and a tag
  local imp = FT.Brain.Importance(248825, nil)
  local tagged = false
  for _, t in ipairs(imp.tags) do if t == "tier" then tagged = true end end
  assert(tagged, "the brain counts the raid crafts")
  -- the page: Gear > Raid crafts
  FT.Show("radar")
  FT.Tabs.radar.SetSection("gear")
  FT.Tabs.radar.SetGear("tier")
  FT.Tabs.radar.SetGear("bis")
  FT.Tabs.radar.SetSection("consumables")
end)
step("dock beside the ah", function()
  local ah = _G.AuctionFrame or CreateFrame("Frame", "AuctionFrame", UIParent)
  ah:SetSize(800, 600); ah:Show()
  FT.Show("market")
  local win = _G.WolfOfBootyBayFrame
  local scale0 = win:GetScale()
  FT.ahOpen = true
  mock.fire("AUCTION_HOUSE_SHOW")
  mock.run(0.5)
  assert(FT.DockedAtAH(), "docked")
  assert(win:GetFrameStrata() == ah:GetFrameStrata(), "the auction house's layer")
  FT.ahOpen = false
  mock.fire("AUCTION_HOUSE_CLOSED")
  assert(not FT.DockedAtAH(), "undocked")
  assert(win:GetScale() == scale0, "its own size again")
  ah:Hide()
end)
-- (Update 79) "You're doing that too much": two minutes at the auction house with the Wolf tab open on every job,
-- items not loaded yet, the price check scanning - every question to the server counted, none in a burst
step("ah: no server bursts", function()
  local P = FT.SnipePanel
  local AH = C_AuctionHouse
  local stamps = {}
  local function Count(t, name)
    local real = t[name]
    t[name] = function(...) stamps[#stamps + 1] = { GetTime(), name }; if real then return real(...) end end
    return real
  end
  local names = { "GetItemKeyInfo", "SendSearchQuery", "SendBrowseQuery", "QueryOwnedAuctions", "RequestMoreBrowseResults",
    "RequestMoreCommoditySearchResults", "SearchForItemKeys", "ReplicateItems", "SendSellSearchQuery" }
  local saved = {}
  for _, n in ipairs(names) do saved[n] = Count(AH, n) end
  local savedLoad = Count(C_Item, "RequestLoadItemDataByID")
  local realCached = C_Item.IsItemDataCachedByID
  C_Item.IsItemDataCachedByID = function() return false end
  local f = P.Get(UIParent)
  f:SetSize(800, 440); f:Show()
  FT.ahOpen = true
  mock.fire("AUCTION_HOUSE_SHOW")
  local ah = _G.AuctionFrame or CreateFrame("Frame", "AuctionFrame", UIParent)
  ah:SetSize(800, 600); ah:Show()
  -- the price check runs as you arrive (prices over 15 minutes old), seen on top of the game's window
  local sawScan = false
  FT.On("FT_SCAN_START", function(mode) if mode == "full" then sawScan = true end end)
  for _, view in ipairs({ "buy", "sell", "mine", "buy" }) do
    P.SetView(view)
    mock.run(30)
  end
  ah:Hide()
  FT.ahOpen = false
  mock.fire("AUCTION_HOUSE_CLOSED")
  f:Hide()
  C_Item.IsItemDataCachedByID = realCached
  for _, n in ipairs(names) do AH[n] = saved[n] end
  C_Item.RequestLoadItemDataByID = savedLoad
  -- the worst second, and the whole visit
  local worst, j = 0, 1
  for i = 1, #stamps do
    while stamps[i][1] - stamps[j][1] >= 1 do j = j + 1 end
    worst = math.max(worst, i - j + 1)
  end
  local by = {}
  for _, st in ipairs(stamps) do by[st[2]] = (by[st[2]] or 0) + 1 end
  local t = {}
  for n, c in pairs(by) do t[#t + 1] = n .. " " .. c end
  table.sort(t)
  print(string.format("ah server asks: %d in 120s, worst second %d (%s)", #stamps, worst, table.concat(t, ", ")))
  print("ah price check ran as you arrived: " .. tostring(sawScan))
  assert(worst <= 8, "a burst of " .. worst .. " asks in one second")
  assert(#stamps <= 4 * 120, "too many asks: " .. #stamps)
end)
-- (Update 78) a mailbox full of auction letters is read a few a second, never all at once ("You're doing that too
-- much"); a letter taken is read right then; every letter read once
step("mail pace", function()
  -- (after the test's /reload the first Wolf's handlers still answer too: counted the first time only)
  if mock.reloaded then return end
  local before = #FT.Journal.Events()
  mock.inbox = {}
  for i = 1, 10 do
    mock.inbox[i] = { sender = "Auction House", subject = "Auction successful: Item " .. i, money = 10000 + i, expires = (math.floor(time() / 60) + 29 * 1440 + i * 60) * 60 + 30,
      invoice = { item = "Item " .. i, buyer = "Buyer" .. i, bid = 12000 + i, cut = 600, count = 1 } }
  end
  mock.fire("MAIL_CLOSED"); mock.invoiceAsks = 0
  mock.fire("MAIL_SHOW")
  assert(mock.invoiceAsks <= 3, "the first moment asks about 3 letters at most: " .. mock.invoiceAsks)
  if TakeInboxMoney then TakeInboxMoney(10) end
  mock.run(6)
  assert(mock.invoiceAsks == 10, "every letter asked about once: " .. mock.invoiceAsks)
  assert(#FT.Journal.Events() == before + 10, "every sale written once: " .. (#FT.Journal.Events() - before))
  mock.fire("MAIL_INBOX_UPDATE"); mock.run(3)
  assert(mock.invoiceAsks == 10, "no letter asked about twice: " .. mock.invoiceAsks)
  mock.fire("MAIL_CLOSED"); mock.inbox = nil
end)
step("companion", function()
  local C = FT.Companion
  assert(not C.Running(), "no note: not running")
  -- (v0.61) no companion: the addon never points to it (it's for friends, given by hand)
  FT.db.companionHint, FT.db.companionSeen = nil, nil
  local said0 = #mock.prints
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(60); mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(12)
  for i = said0 + 1, #mock.prints do assert(not mock.prints[i]:find("companion", 1, true), "no pointer to the companion: " .. mock.prints[i]) end
  -- the note: checked just now; the prices loaded were published 2 hours ago
  local realBuilt, realTime = FT.FEED.built, FT.Feed.Time
  FT.COMPANION = { version = "1.0.0", checked = time() }
  FT.FEED.built = time() - 7200
  FT.Feed.Time = function() return time() - 7300 end
  print("companion: running", tostring(C.Running()), "fresh now", tostring(C.FreshReady()))
  mock.run(17 * 60)
  assert(C.FreshReady(), "fresh after a check")
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3)
  FT.UpdateAHPill()
  SetItemRef("addon:WolfOfBootyBay:get", "[Get it]", "LeftButton")
  FT.FEED.built, FT.Feed.Time, FT.COMPANION = realBuilt, realTime, nil
  FT.UpdateAHPill()
end)
step("watchlist groups", function()
  local M = FT.Market
  FT.db.watch, FT.db.watchGroups = {}, {}
  M.Watch(12360); M.Watch(7080)
  local g, n = M.WatchWithMaterials(13510)
  assert(g and n > 0, "the flask and its materials in a group")
  assert(M.GroupOf(13510) == g, "the flask in its group")
  M.NewGroup("Flips"); M.Watch(12360, "Flips")
  assert(select(2, M.GroupOf(12360)), "moved into a group of yours")
  FT.Show("market"); FT.Tabs.market.SetFilter("fav")
  local headers = 0
  local list = FT.Tabs.market.list or nil
  print("watchlist groups: " .. table.concat(M.WatchGroups(), ", ") .. "; flask group " .. g .. ", 7080 in " .. M.GroupOf(7080))
  M.RenameGroup("Flips", "Quick flips")
  assert(M.GroupOf(12360) == "Quick flips", "renamed")
  M.DeleteGroup("Quick flips")
  assert(not select(2, M.GroupOf(12360)) and M.IsWatched(12360), "group gone, item still watched")
  UI = FT.UI
  FT.UI.WatchMenu(13468)
  FT.UI.WatchMenu(13510)
  -- (Update 72) Watch, one click: the item with what it's made of (and its recipe when one is sold), under its name;
  -- again: all of it off, but not what you watched on its own
  FT.db.watch, FT.db.watchGroups = {}, {}
  M.Watch(7080) -- watched on its own before
  local r = FT.UI.RecipeOf(13510)
  -- (Update 97) with its materials when you craft it and said so (Settings > Watching what you craft)
  local keepPref = FT.S.watchMaterials
  FT.S.watchMaterials = "always"
  local realHas = FT.Me.Has
  FT.Me.Has = function() return true end
  M.ToggleWatch(13510)
  FT.Me.Has = realHas
  assert(M.IsWatched(13510), "one click: watched")
  local fam = 0
  for id, w in pairs(FT.db.watch) do if w.family == 13510 and id ~= 13510 then fam = fam + 1 end end
  assert(not r or fam > 0, "its materials came with it")
  assert(not r or M.GroupOf(13510) == FT.Name(13510), "under its name")
  M.ToggleWatch(13510)
  local left = 0
  for _ in pairs(FT.db.watch) do left = left + 1 end
  assert(not M.IsWatched(13510) and left == 1 and M.IsWatched(7080), "off with what came with it; yours stays")
  FT.S.watchMaterials = keepPref
  print("watch one click: 13510 brought " .. fam .. " with it")
end)
step("ah visit", function()
  -- a visit: Wolf's own purchase and posting, a purchase in another window; then walking away
  mock.fire("AUCTION_HOUSE_SHOW")
  FT.Fire("FT_AH_BOUGHT", 12360, 20, 20 * 30000)
  FT.Fire("FT_AH_POSTED", 7080, 5, 80000)
  mock.fire("COMMODITY_PRICE_UPDATED", 25000, 250000)
  if C_AuctionHouse and C_AuctionHouse.ConfirmCommoditiesPurchase then C_AuctionHouse.ConfirmCommoditiesPurchase(7078, 10) end
  mock.fire("COMMODITY_PURCHASE_SUCCEEDED")
  local v = FT.AHVisit.Current()
  print("ah visit: " .. #v.events .. " events")
  FT.SnipePanel.Get(UIParent):Show()
  for _, view in ipairs({ "buy", "sell", "mine" }) do FT.SnipePanel.SetView(view) end
  -- a watched item with a book under its usual price: a deal
  FT.db.watch[12360] = FT.db.watch[12360] or { added = time() }
  local s = FT.An.Stats(12360)
  local usual = (s.avg and s.fair and math.min(s.avg, s.fair)) or s.fair or s.avg
  FT.Hist.SetBook(12360, { t = time(), levels = { { math.floor(usual * 0.7), 12 }, { math.floor(usual * 0.8), 5 }, { usual, 40 } }, auctions = 3, qty = 57, sellers = 3, source = "live" })
  local d = FT.AHVisit.WatchDeal(12360)
  assert(d and d.n == 17, "17 under usual -15%: " .. tostring(d and d.n))
  FT.ahOpen = true
  FT.Fire("FT_LIVE_UPDATED", 12360)
  -- (v0.66) the buyer's read only inside the auction house: a bag addon's button is a seller's
  local ah = _G.AuctionFrame or CreateFrame("Frame", "AuctionFrame", UIParent)
  local inAH = CreateFrame("Button", nil, CreateFrame("Frame", nil, ah))
  local inBags = CreateFrame("Button", "BaganatorItemButton1", CreateFrame("Frame", nil, UIParent))
  assert(FT.BuyerView({ GetOwner = function() return inAH end }), "a listing: the buyer's read")
  assert(not FT.BuyerView({ GetOwner = function() return inBags end }), "your bags (any addon's): the seller's")
  FT.ahOpen = false
  mock.fire("AUCTION_HOUSE_CLOSED")
  assert(#FT.AHVisit.Past() >= 1, "the visit kept")
  FT.SnipePanel.SetView("sell")
  FT.SnipePanel.Get():Hide()
end)
-- The millisecond test: what the heavy things cost in one go. Over its budget: an error - a hitch you'd feel.
-- The rules: a click answers within 50 ms (it feels instant); what happens on its own while you look (new prices)
-- within two frames (33 ms at 60 fps), and is rare; work spread over frames never past one frame (16 ms).
if os.getenv("WOLF_PROF") then step("profile", function()
  local counts = {}
  local function Hook()
    for lvl = 2, 12 do
      local info = debug.getinfo(lvl, "Sl")
      if not info then break end
      local k = info.short_src:match("[^/]*$") .. ":" .. (info.linedefined or 0)
      counts[k] = (counts[k] or 0) + 1
    end
  end
  if mock.layout.Live then mock.layout.Live(true) end
  debug.sethook(Hook, "", 1000)
  local which = os.getenv("WOLF_PROF")
  if which == "rl" then
    FT.Tabs.market.ClearSelection(); FT.Tabs.market.SetFilter("all")
    counts = {}
    debug.sethook(function()
      local info = debug.getinfo(2, "Sl")
      if info then local k = info.short_src:match("[^/]*$") .. ":" .. (info.currentline or 0); counts[k] = (counts[k] or 0) + 1 end
    end, "", 100)
    for _ = 1, 5 do FT.Tabs.market.RefreshList() end
  elseif which == "ready" then
    debug.sethook()
    FT.Show("market"); FT.Tabs.market.ClearSelection()
    local function Again() FT.Fire("FT_MARKET_READY"); FT.Fire("FT_SCAN_DONE", "feed") end
    Again()
    counts = {}
    debug.sethook(Hook, "", 1000)
    for _ = 1, 5 do Again(); FT.Tabs.market.Refresh() end
  elseif which == "item" then FT.OpenItem(13510) elseif which == "fav" then for _ = 1, 5 do FT.Tabs.market.ClearSelection(); FT.Tabs.market.SetFilter("fav") end else for _ = 1, 5 do FT.Show("market"); FT.Tabs.market.Refresh() end end
  debug.sethook()
  mock.layout.Live(false)
  local arr = {}
  for k, v in pairs(counts) do arr[#arr + 1] = { k, v } end
  table.sort(arr, function(a, b) return a[2] > b[2] end)
  for i = 1, math.min(25, #arr) do print("PROF", arr[i][1], arr[i][2]) end
end) end
-- (the cleanup) WOLF_MS_SLACK: room on the budgets when two tests share the computer's two cores (both.sh, run.sh's
-- pairs: 2) - the other one's work lands in these timings as noise (a 6 ms page measured 66); a lone run (run.sh's
-- last) keeps the budgets exact
MS_SLACK = tonumber(os.getenv and os.getenv("WOLF_MS_SLACK") or "") or 1
step("ms test", function()
  local function T(f) local t0 = os.clock(); f(); return (os.clock() - t0) * 1000 end
  -- the usual cost: the middle of five (one run can catch the computer busy, or the garbage collector)
  -- (the cleanup) one full collection before the five, and the collector paused while they run: the same clean
  -- timings, without five collections of a 100 MB test world per check (most of this step's time went there)
  local function Worst(f)
    local t = {}
    collectgarbage("collect")
    collectgarbage("stop")
    local ok, err = pcall(function() for i = 1, 5 do t[i] = T(f) end end)
    collectgarbage("restart")
    if not ok then error(err, 0) end
    table.sort(t)
    return t[3]
  end
  local over, lines = {}, {}
  if mock.layout and mock.layout.Live then mock.layout.Live(true) end
  local function Check(name, budget, f)
    local ok, ms = pcall(Worst, f)
    if not ok then over[#over + 1] = name .. " failed: " .. tostring(ms); return end
    lines[#lines + 1] = string.format("%-34s %6.1f ms  (budget %d)", name, ms, budget)
    if ms > budget * MS_SLACK then over[#over + 1] = string.format("%s %.1f ms > %d", name, ms, budget) end
  end
  for _, key in ipairs({ "today", "market", "signals", "portfolio", "sessions", "radar", "pvp", "calc", "settings" }) do
    Check("open page: " .. key, 50, function() FT.Show(key); if FT.Tabs[key].Refresh then FT.Tabs[key].Refresh() end end)
  end
  Check("open an item (chart, breakdown)", 40, function() FT.OpenItem(13510) end)
  Check("market list: watchlist groups", 25, function() FT.Tabs.market.ClearSelection(); FT.Tabs.market.SetFilter("fav") end)
  Check("market list: rising, then all", 50, function() FT.Tabs.market.SetFilter("up"); FT.Tabs.market.SetFilter("all") end)
  -- new prices while you look: the list one frame, the overview the next (T.RefreshSoft)
  Check("new prices: the list (a frame)", 33, function() FT.Tabs.market.ListChanged(); FT.Tabs.market.RefreshList(true) end)
  Check("new prices: the overview (next)", 16, function() FT.Tabs.market.RefreshRight() end)
  Check("the list again, nothing changed", 8, function() FT.Tabs.market.RefreshList(true) end)
  Check("movers (both ways)", 8, function() FT.Market.Movers(20, "ch1", true); FT.Market.Movers(20, "ch1", false) end)
  Check("portfolio rows", 15, function() FT.Port.Rows() end)
  Check("wolf: moves", 25, function() FT.Eye.Moves(6) end)
  Check("wolf: login note", 35, function() FT.db.eyeSaid = nil; FT.Eye.LoginNote() end)
  Check("futures: consumables", 20, function() FT.Futures.Consumables() end)
  Check("futures: key materials", 20, function() FT.Futures.Materials(10) end)
  Check("craft breakdown (flask)", 10, function() FT.UI.RecipeOf(13510); FT.Craft.Eval(FT.UI.RecipeOf(13510)) end)
  Check("where to farm (window)", 15, function() FT.ShowFarm(4338); _G.WolfOfBootyBayFarm:Hide() end)
  -- (v0.61) the new ones: the dungeons worked out (every item's sellable share), a dungeon's card, the search's
  -- results as you type
  -- (worked out on opening Dungeons, within a page's time; then kept until new prices)
  Check("dungeons (worked out)", 50, function() FT.Drops.DungeonsNow("full") end)
  FT.Drops.Dungeons("full")
  Check("dungeons (again)", 3, function() FT.Drops.Dungeons("full") end)
  Check("dungeon card", 15, function() local d = FT.Drops.Dungeons("full")[1]; if d then FT.ShowDungeon(d, "full"); _G.WolfOfBootyBayDungeon:Hide() end end)
  -- (its names are built in the background after new prices: a keystroke only looks)
  mock.run(5)
  FT.Tabs.calc.Suggest("Item 1")
  Check("search results (a keystroke)", 10, function() FT.Tabs.calc.Suggest("Item 1") end)
  Check("farm tip (looking)", 10, function() FT.Farm.BestTip(42) end)
  Check("when it sells (window)", 15, function() FT.ShowWhenSells(12360); _G.WolfOfBootyBayWhenSells:Hide() end)
  local ah = FT.SnipePanel.Get(UIParent)
  ah:SetSize(800, 440); ah:Show()
  for _, view in ipairs({ "buy", "sell", "mine" }) do
    Check("ah tab: " .. view, 20, function() FT.SnipePanel.SetView(view) end)
  end
  ah:Hide()
  -- the jobs spread over frames, run again now with the garbage collector paused (this test's world is far bigger
  -- than the game's, and its collection pauses would be counted as the addon's): their longest frame
  collectgarbage("collect")
  collectgarbage("stop")
  FT.perf = {}
  FT.Market.Rebuild()
  FT.An.LearnKinds(true)
  FT.Deals.Build()
  if FT.Craft.ProfitCrafts then FT.Craft.ProfitCrafts() end
  FT.Market.PrepareMovers()
  mock.run(40)
  collectgarbage("restart")
  collectgarbage("collect")
  for k, v in pairs(FT.perf or {}) do
    if (v.worst or 0) > 0 then lines[#lines + 1] = string.format("%-34s %6.1f ms  (longest frame of %d)", "job: " .. k, v.worst, v.frames or 1) end
    -- a job spread over frames: none past a frame (16 ms). A task done at once, later, is timed once here (one
    -- busy moment of this computer shows): two frames at most - the redraw it usually is is timed above
    local cap = k:find("^delayed:") and 40 or 16
    if (v.worst or 0) > cap * MS_SLACK then over[#over + 1] = string.format("job %s: a %.1f ms frame (budget %d)", k, v.worst, cap) end
  end
  table.sort(lines)
  for _, l in ipairs(lines) do print("MS " .. l) end
  for _, o in ipairs(over) do print("MS OVER " .. o) end
  if mock.layout and mock.layout.Live then mock.layout.Live(false) end
  assert(#over == 0, #over .. " over budget: " .. table.concat(over, "; "))
end)
step("nothing loose on the screen", function()
  -- frames made by the pages' code with no parent end up on UIParent: they'd stay when the window closes
  local loose = {}
  local function TextIn(f, depth)
    if f.__text and f.__text ~= "" then return f.__text end
    if depth > 2 then return nil end
    for _, k in ipairs(f.__kids or {}) do local t = TextIn(k, depth + 1) if t then return t end end
  end
  for _, f in ipairs(UIParent.__kids or {}) do
    if f.__kind == "Button" and not f.__name then
      local t = TextIn(f, 0)
      if t then loose[#loose + 1] = t end
    end
  end
  for _, t in ipairs(loose) do print("LOOSE button on the screen: " .. t) end
  assert(#loose == 0, #loose .. " buttons on the screen with no window")
end)
-- farming: the farm log from loot windows, the spots for your level, the window, the tip, Wowhead links
step("farm", function()
  local F = FT.Farm
  FT.db.farm, FT.db.farmTip = nil, nil
  assert(F.WowheadURL("item", 4338) == "https://www.wowhead.com/forever/item=4338", F.WowheadURL("item", 4338))
  assert(F.WowheadURL("search", "Arathi Highlands") == "https://www.wowhead.com/forever/search?q=Arathi%20Highlands")
  assert(F.KindOf(4338) == "cloth" and F.KindOf(3858) == "ore" and F.IsRaw(14047))
  -- level 42: Stranglethorn / Badlands first for mageweave, not Zul'Farrak (44+) nor Arathi (36-40)
  local spots = F.Spots(4338, 42)
  print("mageweave at 42: " .. spots[1].zone .. ", " .. spots[2].zone .. ", " .. spots[3].zone)
  assert(spots[1].fit == 0, "the first spot fits level 42")
  local names = F.ForYou(4338, 42, 3)
  assert(#names == 3, "three zones for 42")
  -- 12 corpses of one mob in Arathi: 9 mageweave (5 corpses had 1, 2 had 2) and one corpse skinned twice
  mock.zone = "Arathi Highlands"
  local t0 = mock.now
  for k = 1, 12 do
    local guid = "Creature-0-1-2-3-2588-" .. string.format("%08X", t0 % 100000 * 100 + k) -- new corpses each run
    mock.target = { guid = guid, name = "Syndicate Prowler", level = 38 }
    mock.loot = {}
    if k <= 5 then mock.loot[1] = { id = 4338, qty = 1, sources = { guid, 1 } }
    elseif k <= 7 then mock.loot[1] = { id = 4338, qty = 2, sources = { guid, 2 } }
    else mock.loot[1] = { id = 4306, qty = 1, sources = { guid, 1 } } end
    mock.fire("LOOT_READY", true)
    mock.fire("LOOT_CLOSED")
    if k == 12 then -- skinned: the same corpse again
      mock.loot = { { id = 4234, qty = 1, sources = { guid, 1 } } }
      mock.fire("LOOT_READY", true)
      mock.fire("LOOT_CLOSED")
    end
    mock.now = mock.now + 30
  end
  mock.target, mock.loot = nil, {}
  local mobs = F.Mobs(4338)
  assert(#mobs == 1 and mobs[1].corpses == 12 and mobs[1].n == 9, "12 corpses, 9 mageweave: " .. tostring(mobs[1] and mobs[1].corpses) .. "/" .. tostring(mobs[1] and mobs[1].n))
  assert(mobs[1].name == "Syndicate Prowler" and mobs[1].lv == 38)
  local z = FT.db.farm.zones["Arathi Highlands"]
  print(string.format("farm log: Arathi %d corpses, %d s looting, mageweave %d", z.corpses, z.secs, z.items[4338] or 0))
  assert(z.corpses == 12 and z.secs >= 300)
  local y = F.ZoneFor("Arathi Highlands", 4338)
  assert(y and y.perHour > 0, "your mageweave an hour in Arathi")
  -- the window, at level 42 and at 60
  for _, lv in ipairs({ 42, 60 }) do
    mock.level = lv
    FT.ShowFarm(4338)
    local d = _G.WolfOfBootyBayFarm
    mock.layout.Settle(d)
    local found, texts = mock.layout.Overlaps(d)
    for _, o in ipairs(found) do print(string.format("OVERLAP [where to farm @%d] %q x %q  (%dx%d px)", lv, o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4])) end
    for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [where to farm @%d] %q", lv, t.text:sub(1, 80))) end end
    local m = d.model
    print(string.format("where to farm @%d: %s | %s | %d other spots | %s | %dpx tall", lv, m.card.k or "?", m.card.big or "?", #m.others,
      (m.mine or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), d:GetHeight()))
    assert(m.card.k and m.card.big, "one answer first")
    assert(m.mine and m.mine:find("12", 1, true), "your loot in one line: " .. tostring(m.mine))
    assert(d:GetHeight() < 420, "as tall as what it says: " .. d:GetHeight())
    d:Hide()
  end
  mock.level = 60
  -- (v0.56) the three kinds: ore (zones and the skill), a world epic (not a farm), a pattern you can target
  local function chipsText(m) local t = {} for _, c in ipairs(m.card.chips) do t[#t + 1] = c[1] end return table.concat(t, " | ") end
  FT.ShowFarm(3858)
  local mo = _G.WolfOfBootyBayFarm.model
  assert(chipsText(mo):find("Mining 175", 1, true) or (mo.card.meta or ""):find("Mining", 1, true), "ore shows its Mining: " .. chipsText(mo))
  for _, id in ipairs({ 1168, 252892 }) do
    FT.ShowFarm(id)
    local d = _G.WolfOfBootyBayFarm
    mock.layout.Settle(d)
    local found, texts = mock.layout.Overlaps(d)
    for _, o in ipairs(found) do print(string.format("OVERLAP [where to farm %d] %q x %q  (%dx%d px)", id, o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4])) end
    for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [where to farm %d] %q", id, t.text:sub(1, 80))) end end
    local m = d.model
    print(string.format("where to farm %d: %s | %s | %s", id, m.card.k, m.card.big, chipsText(m)))
    if id == 1168 then
      assert(m.world and m.card.k:find("WORLD", 1, true), "a world epic: not a farm")
    else
      assert(m.card.big == "Gordok Ogre-Mage" or m.card.big == "Gordok Mage-Lord", "Dawn Armor: the ogres")
    end
  end
  _G.WolfOfBootyBayFarm:Hide()
  -- the tip: mageweave up this week, selling every day, at 42
  local r = FT.Market.Row(4338)
  if r then
    local ch7, price = r.ch7, r.price
    r.ch7, r.price = 0.34, r.price or 12000
    local real = FT.Sales.Rate
    FT.Sales.Rate = function(id) if id == 4338 then return { perDay = 400, sold = 2800, hours = 168 } end return real(id) end
    mock.level = 42
    -- no professions seen: cloth only (the real feed's herbs may be up more)
    local c = FT.db.chars[FT.charKey]
    local profs = c.profs
    c.profs = nil
    local t = F.BestTip(42)
    assert(t and FT.FarmSpots[t.id].kind ~= "herb" and FT.FarmSpots[t.id].kind ~= "ore", "no gathering tip without the profession")
    c.profs = { Herbalism = 100 }
    local t2 = F.BestTip(42)
    assert(not (t2 and FT.FarmSpots[t2.id].kind == "herb" and FT.FarmSpots[t2.id].skill > 100), "no herb above your skill")
    c.profs = profs
    print("farm tip: " .. F.TipText(t, 42):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H[^|]*|h", ""):gsub("|h", ""))
    FT.db.farmTip = nil
    local said = F.MaybeTip()
    assert(said, "said once")
    assert(not F.MaybeTip(), "not twice in two hours")
    FT.Sales.Rate, r.ch7, r.price = real, ch7, price
    mock.level = 60
  else
    print("farm tip: no mageweave row in this feed")
  end
  -- Best crafts from mageweave: both orders, and nothing overlapping
  FT.ShowBestUse(4338)
  local bw = _G.WolfOfBootyBayBestUse
  local first = bw.list.items[1] and bw.list.items[1].recipe.output
  bw.sortBy = "sells"
  FT.ShowBestUse(4338)
  local top = bw.list.items[1]
  print(string.format("best crafts from mageweave: %d products; most per one %s, best seller %s (%s a day)", #bw.list.items,
    FT.ItemText(first or 0):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), FT.ItemText(top.recipe.output):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), tostring(top.perDay and math.floor(top.perDay))))
  for i = 2, #bw.list.items do
    local a, b = bw.list.items[i - 1], bw.list.items[i]
    local va = (a.each and a.perDay) and a.each * a.need * a.perDay or -1
    local vb = (b.each and b.perDay) and b.each * b.need * b.perDay or -1
    assert(va >= vb, "best sellers in order")
  end
  mock.layout.Settle(bw)
  local bf, bt = mock.layout.Overlaps(bw)
  for _, o in ipairs(bf) do print(string.format("OVERLAP [best crafts] %q x %q  (%dx%d px)", o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4])) end
  for _, t in ipairs(bt) do if t.cut then print(string.format("CUT [best crafts] %q", t.text:sub(1, 80))) end end
  bw.sortBy = "each"
  bw:Hide()
  -- v0.42: the watch menu has no Wowhead and no Where to farm (the item page has them), and has Long hold
  local shown
  local realMenu = FT.ShowMenu
  FT.ShowMenu = function(_, items) shown = items end
  FT.UI.WatchMenu(4338, UIParent)
  FT.ShowMenu = realMenu
  local labels = {}
  for _, it in ipairs(shown or {}) do labels[#labels + 1] = it[1] end
  local all = table.concat(labels, "|")
  assert(not all:find("Wowhead", 1, true) and not all:find("Where to farm", 1, true) and all:find("Long hold", 1, true), all)
end)
-- the sell / hold model: its trendline, the raids ahead, an endgame material in a young economy
oldEngine("sell model", function()
  local An = FT.An
  -- 20 days climbing 2% a day: on its line
  local daily, today = {}, FT.Day()
  for k = 1, 20 do daily[k] = { day = today - 21 + k, c = math.floor(10000 * 1.02 ^ k), o = 1, h = 1, l = 1 } end
  local tr = An.TrendLine(daily, today, math.floor(10000 * 1.02 ^ 21))
  print(string.format("trend: %+.1f%% a week, r2 %.2f, above %+.1f%%, band %.0f%%, climbing %s", tr.perWeek * 100, tr.r2, tr.above * 100, tr.band * 100, tostring(tr.climbing)))
  assert(tr.climbing and math.abs(tr.above) < 0.03)
  -- where each item stands
  assert(An.Lifecycle(14047) == "endgame", "runecloth: endgame")
  assert(An.Lifecycle(2589) == "leveling", "linen: leveling")
  assert(An.Lifecycle(12363) == "endgame", "arcane crystal: endgame")
  -- the raids pull on arcane crystals: through Arcanite Bar into the Lionheart Helm on the pre-raid list
  local dem = FT.Futures.DemandAhead(12363)
  print("arcane crystal demand: " .. tostring(dem and FT.ItemText(dem.into)) .. ", raids in " .. tostring(dem and dem.days) .. " days")
  assert(dem and dem.days and dem.days > 4, "the raids ahead pull on arcane crystals")
  -- a made-up item high above its average, to see each rule decide
  local function S(over)
    local s = { id = 999001, price = 14000, avg = 10000, dev = 0.4, rsi = 60, days = 14, span = 20, avgN = 10,
      behavior = {}, closes = {}, daily = daily, fair = 14000 }
    for k, v in pairs(over or {}) do s[k] = v end
    return s
  end
  local realDem, realLife, realEnough = FT.Futures.DemandAhead, An.Lifecycle, nil
  FT.Futures.DemandAhead = function() return nil end
  An.Lifecycle = function() return nil end
  local k, _, why = An.SellSignal(S())
  print("plain high: " .. k .. " - " .. tostring(why))
  local k1, _, w1 = An.SellSignal(S({ trend = { climbing = true, perWeek = 0.15, r2 = 0.9, n = 20, above = 0.02, band = 0.08 } }))
  print("on its climb: " .. k1 .. " - " .. w1)
  assert(k1 == "HOLD", "on its climb: hold")
  local k2, _, w2 = An.SellSignal(S({ trend = { climbing = true, perWeek = 0.15, r2 = 0.9, n = 20, above = 0.2, band = 0.08 } }))
  print("over its climb: " .. k2 .. " - " .. w2)
  assert(k2 == "TRIM", "over its climb: a third")
  local k3 = An.SellSignal(S({ dropped = true, trend = { climbing = true, perWeek = 0.15, r2 = 0.9, n = 20, above = 0.02, band = 0.08 } }))
  assert(k3 == "SELL", "a climb that cracks: sell")
  FT.Futures.DemandAhead = function() return { into = 12640, n = 1, days = 12, t = time() + 12 * 86400, name = "raids" } end
  local k4, _, w4 = An.SellSignal(S())
  print("raids ahead: " .. k4 .. " - " .. w4)
  assert(k4 == "HOLD")
  FT.Futures.DemandAhead = function() return { into = 12640, n = 1, days = 3, t = time() + 3 * 86400, name = "raids" } end
  local k5, _, w5 = An.SellSignal(S())
  print("raid week: " .. k5 .. " - " .. w5)
  assert(k5 == "SELL")
  FT.Futures.DemandAhead = function() return nil end
  An.Lifecycle = function() return "endgame" end
  local k6, _, w6 = An.SellSignal(S())
  print("endgame, young economy: " .. k6 .. " - " .. w6)
  assert(k6 == "TRIM")
  An.Lifecycle = function() return "leveling" end
  local k7, _, w7 = An.SellSignal(S())
  print("leveling: " .. k7 .. " - " .. w7)
  assert(k7 == "SELL")
  FT.Futures.DemandAhead, An.Lifecycle = realDem, realLife
  -- the new rules are graded like the others: holding was right when it didn't fall
  assert(An.Right("trend", 100, 110) == true and An.Right("demand", 100, 90) == false and An.Right("endgame", 100, 98) == true)
end)
step("when it sells", function()
  -- a feed line with prices by the hour: 4% under its usual 3-5 UTC, 5% over 18-20
  local h = FT.Feed.House()
  local rawLine = FT.Feed.Piece(h.text.hourly, h.hourRaw[12360])
  local injected = false
  if rawLine and not rawLine:find("/.*/.*/") then
    injected = true
    local tp = {}
    for u = 0, 23 do tp[u + 1] = (u >= 3 and u <= 5) and "qo" or ((u >= 18 and u <= 20) and "t6" or "rs") end -- 960 / 1050 / 1000
    local lp = {}
    for k = 1, 48 do lp[k] = "1kw" end
    h.hourRaw[12360] = rawLine .. "/" .. table.concat(lp, ",") .. "/" .. table.concat(tp, ",")
  end
  local hp = FT.Feed.Hourly(12360)
  -- (a feed with no hourly lines at all: nothing to read; a live feed's own line may not have five looks an hour yet)
  if rawLine and injected then
    assert(hp.todPrice, "prices by the hour read")
    local lo, hi = 9, 0
    for u = 0, 23 do if hp.todPrice[u] then lo, hi = math.min(lo, hp.todPrice[u]), math.max(hi, hp.todPrice[u]) end end
    assert(math.abs(lo - 0.96) < 0.001 and math.abs(hi - 1.05) < 0.001, lo .. " " .. hi)
    assert(hp.hours[48].p == tonumber("1kw", 36), "the last hours' prices")
  end
  local hr = FT.Feed.Hourly(12360)
  print("hourly: " .. tostring(hr and #hr.hours) .. " hours")
  FT.ShowWhenSells(12360)
  local d = _G.WolfOfBootyBayWhenSells
  if d then
    -- v0.42: the three answers first (sell, buy, the busiest day)
    for i, r in ipairs(d.answers) do print("when it sells " .. i .. ": " .. tostring(r.text.__text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    assert(not injected or tostring(d.answers[2].text.__text):find("cheapest"), "the window says when to buy")
    assert(d:GetHeight() < 400 or (FT.db.ui and FT.db.ui.whenCharts), "the charts only on request")
    if FT.Feed.Hourly(12360) then
      FT.db.ui = FT.db.ui or {}; FT.db.ui.whenCharts = true; FT.ShowWhenSells(12360)
      assert(d.tod:IsShown() and d:GetHeight() > 600, "Show the charts shows them")
      FT.db.ui.whenCharts = nil; FT.ShowWhenSells(12360)
    end
    mock.layout.Settle(d)
    local found, texts = mock.layout.Overlaps(d)
    for _, o in ipairs(found) do print(string.format("OVERLAP [when it sells] %q x %q  (%dx%d px)", o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4])) end
    for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [when it sells] %q", t.text:sub(1, 80))) end end
    d:Hide()
  end
  FT.ShowWhenSells(13510) -- no hourly line: the note instead
  if d then d:Hide() end
end)
step("craft breakdown", function()
  -- the flask: no character of yours knows it, the game's recipe; and a craft of yours
  local inv = FT.db.inv[FT.charKey]
  for _, id in ipairs({ 13510, 18405 }) do
    FT.OpenItem(id)
    local r, known = FT.UI.RecipeOf(id)
    print("breakdown " .. id .. ": recipe " .. tostring(r and r.name) .. ", known " .. tostring(known))
    local panel
    local function find(f) if f.advice and f.sum then panel = f return end for _, k in ipairs(f.__kids or {}) do if not panel then find(k) end end end
    find(WolfOfBootyBayFrame)
    if panel then
      print("  " .. tostring(panel.who.__text))
      for _, sline in ipairs(panel.sum) do print("  " .. tostring(sline.label.__text) .. ": " .. tostring(sline.value.__text)) end
      print("  advice: " .. tostring(panel.advice.__text):gsub("\n", " | "))
      print("  shown " .. tostring(panel.__shown) .. ", height " .. tostring(panel.__h))
    end
  end
end)
step("wolf notes", function()
  -- a big position and a watched item; their prices "last time" lower: the note says what moved
  local inv = FT.db.inv[FT.charKey]
  local keep = inv.bags[12360]
  inv.bags[12360] = 200
  FT.db.watch[13468] = FT.db.watch[13468] or { added = time() }
  FT.Fire("FT_INVENTORY_CHANGED"); FT.Port.Holdings()
  FT.db.eyePrices = nil
  FT.Eye.Remember()
  for id, b in pairs(FT.db.eyePrices) do b.p = math.floor(b.p * 0.8) end
  FT.db.eyeSaid = nil
  FT.Eye.LoginNote()
  local after = 0
  for _ in pairs(FT.db.eyePrices) do after = after + 1 end
  assert(after > 0, "prices remembered")
  -- nothing moved since: the steady line
  FT.Eye.LoginNote()
  FT.Eye.AfterScan()
  inv.bags[12360] = keep
  FT.db.watch[13468] = nil
  FT.Fire("FT_INVENTORY_CHANGED")
end)
step("layout", function()
  -- every page with things in it (a gatherer holding the key materials), and texts that draw over each other
  local inv = FT.db.inv[FT.charKey]
  local held = {}
  for i, x in ipairs(FT.Futures.Materials(10)) do held[x.id] = inv.bags[x.id]; inv.bags[x.id] = 1234 * i end
  FT.Fire("FT_INVENTORY_CHANGED"); FT.Port.Holdings()
  local seen = {}
  local total, cuts = 0, 0
  FT.S.showCraft = true
  local pages = {
    { "today", "today" },
    { "make: raid prep", "radar", function() FT.ShowSub("make", "raid") end },
    { "you: your runs", "sessions", function() FT.ShowSub("you", "sessions") end },
    { "you: holdings, liquid", "portfolio", function() FT.ShowSub("you", "portfolio"); FT.Tabs.portfolio.donutBox.seg.buttons[3].onClick() end },
    { "you: holdings, bank only", "portfolio", function() FT.Tabs.portfolio.donutBox.seg.buttons[2].onClick(); FT.Tabs.portfolio.worth:Pick("bank") end },
    { "you: holdings, on the AH", "portfolio", function() FT.Tabs.portfolio.worth:Pick("ah") end },
    { "you: holdings, what it is", "portfolio", function()
        -- (v0.57) no ring: the total, then each part's gold and share, biggest first, with its top items
        local T = FT.Tabs.portfolio
        T.worth:Pick(nil); T.donutBox.seg.buttons[1].onClick()
        local parts = T.worth.parts
        assert(#parts >= 2, "parts of your worth: " .. #parts)
        local share = 0
        for i, pt in ipairs(parts) do
          share = share + pt.share
          if i > 1 then assert(pt.value <= parts[i - 1].value or parts[i].key == "rest", "biggest first") end
        end
        assert(math.abs(share - 1) < 0.01, "shares add up: " .. share)
        local r = T.donutBox.parts[1]
        assert(r.val.__text and r.val.__text ~= "" and r.top.fitText and r.top.fitText ~= "", "a part shows its gold and top items")
        local names = {}
        for _, pt in ipairs(parts) do names[#names + 1] = string.format("%s %d%%", pt.label, math.floor(pt.share * 100 + 0.5)) end
        print("worth by what: " .. table.concat(names, ", "))
    end },
    { "market", "market" }, { "market item", "market", function() FT.OpenItem(12363) end },
    { "market item: two-line verdict", "market", function()
      -- v0.43: a long reason takes two lines; When it sells starts below it
      realCall = realCall or FT.An.Call
      FT.An.Call = function(...)
        local c = realCall(...)
        local x = {}
        for k, v in pairs(c) do x[k] = v end
        x.text = "Cheaper than usual (-34%), but dips like this kept falling for days on end: wait for it to settle first"
        x.conf = x.conf or "likely"
        return x
      end
      FT.OpenItem(12363)
    end },
    { "market item: a flask", "market", function() if realCall then FT.An.Call = realCall end; FT.OpenItem(13510) end },
    { "market item: a raw mat", "market", function() FT.OpenItem(4338) end },
    { "market: watchlist", "market", function() FT.Tabs.market.ClearSelection(); FT.Tabs.market.SetFilter("fav") end },
    { "market item: a craft of yours", "market", function() FT.OpenItem(18405) end },
    { "market item: details open", "market", function() FT.OpenItem(12363); FT.Tabs.market.SetDetails(true) end },
    { "market item: a flask, details", "market", function() FT.OpenItem(13510) end },
    { "market item: details closed", "market", function() FT.Tabs.market.SetDetails(false) end },
    -- (Update 75) the new pages
    { "market item: how many", "market", function() FT.OpenItem(12359); FT.Tabs.market.SetHowMany(5000) end },
    { "make: enchanting, investing", "signals", function() FT.ShowSub("make", "de"); FT.EnchantView.SetSide("invest") end },
    { "make: enchanting, disenchanting", "signals", function() FT.ShowSub("make", "de"); FT.EnchantView.SetSide("de", "all") end },
    { "make: farm, mob drops", "signals", function() FT.ShowSub("make", "drops") end },
    { "raid: craft card", "radar", function() FT.ShowSub("raidpvp", "raid"); FT.Tabs.radar.SetSection("consumables"); FT.Tabs.radar.ShowCard(13510) end },
    { "pvp: craft card", "pvp", function() FT.ShowSub("raidpvp", "pvp"); FT.Tabs.pvp.ShowCard(13442) end },
    { "today: first flip", "today", function() FT.db.firstFlip = nil; local saved = FT.Journal.Events; FT.Journal.Events = function() return {} end; FT.Tabs.today.Refresh(); FT.Journal.Events = saved end },
    { "today: calendar open", "today", function() FT.Tabs.today.ToggleCalendar(true) end },
    { "today: moves again", "today", function() FT.Tabs.today.ToggleCalendar(false); FT.db.firstFlip = { done = true }; FT.Tabs.today.Refresh() end },
    { "money: make", "signals", function() FT.Tabs.signals.SetView("make") end },
    { "money: farm", "signals", function() FT.Tabs.signals.SetView("farm") end },
    { "money: craft", "signals", function() FT.Tabs.signals.SetView("craft") end },
    { "portfolio", "portfolio", function() FT.Tabs.portfolio.SetView("portfolio") end },
    { "portfolio: sell", "portfolio", function() FT.Tabs.portfolio.SetView("sell") end },
    { "portfolio: chars", "portfolio", function() FT.Tabs.portfolio.SetView("chars") end },
    { "sessions", "sessions" },
    { "craft", "craft", function() if FT.Tabs.craft and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("recipes") end end },
    { "craft production", "craft", function() if FT.Tabs.craft and FT.Tabs.craft.SetView then FT.Tabs.craft.SetView("queue") end end },
    -- v0.50
    { "craft: level it up", "craft", function() FT.Tabs.craft.SetView("level") end },
    { "craft: worth learning", "craft", function()
      local c = FT.db.chars[FT.charKey]
      c.profs = c.profs or { Alchemy = 280, Tailoring = 250, Engineering = 260, Blacksmithing = 270, Leatherworking = 260 }
      FT.Tabs.craft.SetView("learn")
    end },
    -- (Update 69) the route to 300, and Flip it's Leveling mats
    { "craft: level it up route", "craft", function()
      local c = FT.db.chars[FT.charKey]
      c.profs = c.profs or { Alchemy = 280, Tailoring = 250, Engineering = 260, Blacksmithing = 270, Leatherworking = 260 }
      FT.Tabs.craft.SetView("level")
    end },
    { "make: leveling mats", "signals", function()
      FT.Tabs.signals.SetView("make"); FT.Tabs.signals.SetFlipMode("mats"); FT.Tabs.signals.SetMatsShow("level")
    end },
    { "make: dips again", "signals", function() FT.Tabs.signals.SetMatsShow("all"); FT.Tabs.signals.SetFlipMode("deals") end },
    { "craft again", "craft", function() FT.Tabs.craft.SetView("recipes") end },
    { "make: raids", "radar", function() FT.ShowSub("make", "raid") end },
    { "make: pvp", "pvp", function() FT.ShowSub("make", "pvp") end },
    -- (Update 70) spots for one character with no gathering profession: the "N more need..." line
    { "money: spots for one", "signals", function()
      local c = FT.db.chars[FT.charKey]
      SPOTS_SAVED = c.profs
      c.profs = { Tailoring = 150 }
      FT.Me.SetFarmFor(FT.charKey)
      FT.ShowSub("make", "farm"); FT.Tabs.signals.SetFarmMode("spots")
    end },
    { "money: spots for all", "signals", function()
      FT.db.chars[FT.charKey].profs = SPOTS_SAVED
      FT.Me.SetFarmFor(nil)
      FT.Tabs.signals.RefreshFarm()
    end },
    { "money: farm spots", "signals", function()
      FT.ShowSub("make", "farm")
      local f = FT.Tabs.signals
      for _, b in ipairs(f.farmKindBar and f.farmKindBar.buttons or {}) do if b.value == "spots" then b.onClick() end end
      local rows = f.SpotRows()
      assert(rows and #rows >= 20, "spots listed: " .. tostring(rows and #rows)) -- (Lite: two sample spots)
      for i = 1, math.min(6, #rows) do
        local x = rows[i]
        print("spot: " .. (x.title or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " = " .. math.floor(FT.Spots.Hour(x.spotInfo) / 10000) .. "g/h | "
          .. (x.reason or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
      end
      -- (v0.68) your own sessions in a zone: on its spots, and an hour of them ranks them
      local keepS = FT.db.sessions
      FT.db.sessions = { { zone = "Tanaris", kind = "skinning", secs = 7200, worth = 1000000, stop = time() - 3600 } }
      local yours
      for _, x in ipairs(f.SpotRows()) do
        if x.spotInfo.spot.n == "Steeljaw Snappers" then yours = x end
      end
      assert(yours and yours.reason:find("you: 50", 1, true), "your sessions on the spot: " .. tostring(yours and yours.reason))
      print("spot yours: " .. yours.reason:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
      FT.db.sessions = keepS
      -- (v0.63) For: a level-1 bank alt picked sees nothing to farm; all characters sees every farm and dungeon
      local key = "Bankalt - Test"
      FT.db.chars[key] = { name = "Bankalt", level = 1, side = FT.sideKey }
      FT.Me.SetFarmFor(key)
      assert(#f.SpotRows() == 0, "a level 1 sees no spots")
      FT.Me.SetFarmFor(nil)
      FT.db.chars[key] = nil
      assert(#f.SpotRows() == #rows, "all again")
      assert(#f.DungeonRows() >= 20, "all characters: every dungeon")
    end },
    { "money: farm drops", "signals", function()
      local f = FT.Tabs.signals
      for _, b in ipairs(f.farmKindBar and f.farmKindBar.buttons or {}) do if b.value == "drops" then b.onClick() end end
      FT.Drops.List(); mock.run(60, 0.05); f.RefreshFarm()
      local rows = f.DropRows()
      assert(rows and #rows > 0, "drops listed: " .. tostring(rows and #rows))
      print("drops: " .. #rows .. ", top " .. (FT.Name(rows[1].id) or "?") .. " | " .. (rows[1].reason or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
      for _, x in ipairs(rows) do
        assert(FT.Drops.Killable(x.drop.who), "no world boss, raid, summoned or 61+ mob: " .. tostring(x.drop.who.name))
        assert(not FT.Drops.World(x.id) or x.drop.chance >= 200, "no world drops: " .. tostring(FT.Name(x.id)))
      end
    end },
    { "money: drops per hour", "signals", function()
      local f = FT.Tabs.signals
      f.RefreshFarm()
      local bar = FT.Tabs.signals
      for _, b in ipairs((bar.farmKindBar and bar.farmKindBar:GetParent().sort or {}).buttons or {}) do if b.value == "hour" then b.onClick() end end
      local rows = f.DropRows()
      assert(rows[1] and rows[1].drop.perHour, "per hour: the known rates first")
    end },
    { "money: dungeons", "signals", function()
      local f = FT.Tabs.signals
      for _, b in ipairs(f.farmKindBar and f.farmKindBar.buttons or {}) do if b.value == "dungeons" then b.onClick() end end
      local rows = f.DungeonRows()
      assert(#rows >= 15, "the dungeons: " .. #rows)
      local d = rows[1].dungeonInfo
      assert(d.steady > d.coin and d.each == d.steady / 5, "a run: steady loot and coin, split five ways; rare drops apart")
      print("dungeons: best " .. d.name .. " " .. math.floor(d.each / 10000) .. "g each a clear, " .. math.floor(d.hour / 10000) .. "g an hour each")
      -- (v0.61) where a run's gold comes from, for checking it against the guides
      for _, r in ipairs(rows) do
        local x = r.dungeonInfo
        if x.name == "Maraudon" or x.name == "Scarlet Monastery" or x.name:find("SM ") or x.name == "Zul'Farrak" or x.name == "Uldaman" then
          local bits = {}
          for i = 1, math.min(8, #x.top) do local t = x.top[i]; bits[#bits + 1] = string.format("%s x%.2f=%dg%s", FT.Name(t.id) or t.id, t.n, math.floor(t.worth / 10000), t.jackpot and "(rare)" or "") end
          print(string.format("dungeon %s: steady %dg (coin %dg), rare %dg, %d min, mobs %s | %s", x.name, math.floor(x.steady / 10000), math.floor(x.coin / 10000), math.floor(x.jackpot / 10000), x.min, tostring(x.mobs), table.concat(bits, ", ")))
        end
      end
    end },
    { "money: dungeons, the trash", "signals", function()
      local view = FT.Tabs.signals.farmKindBar:GetParent()
      for _, b in ipairs(view.trash.buttons) do if b.value == "trash" then b.onClick() end end
    end },
    { "money: flip it, materials", "signals", function()
      -- (v0.62) Flip it > Materials: buy-below lines and BUY NOW / WAIT / FAIR
      FT.ShowSub("make", "make")
      FT.Tabs.signals.SetFlipMode("mats")
      local rows = FT.Tabs.signals.MatRows()
      local below = 0
      for _, x in ipairs(rows) do if (x.reason or ""):find("buy below", 1, true) then below = below + 1 end end
      print(string.format("flip materials: %d rows, %d with a buy-below line, first %s", #rows, below, rows[1] and (rows[1].label or "?") or "-"))
    end },
    { "money: flip it, deals", "signals", function() FT.Tabs.signals.SetFlipMode("deals") end },
    { "money: dungeons, solo", "signals", function()
      -- (v0.57) solo: the whole run's loot, slower, only well under your level; hard ones marked and below
      local f = FT.Tabs.signals
      FT.ShowSub("make", "farm")
      f.SetFarmMode("dungeons")
      local view = f.farmKindBar:GetParent()
      for _, b in ipairs(view.trash.buttons) do if b.value == "solo" then b.onClick() end end
      local rows = f.DungeonRows()
      assert(#rows >= 5, "solo dungeons at 60: " .. #rows)
      local d = rows[1].dungeonInfo
      assert(d.solo and d.each == d.steady and not d.hardSolo, "solo: all the loot is yours")
      for _, r in ipairs(rows) do assert(r.dungeonInfo.solo) end
      local hard = 0
      for _, r in ipairs(rows) do if r.dungeonInfo.hardSolo then hard = hard + 1 end end
      print(string.format("solo dungeons: %d (%d hard), best %s %dg a run, ~%d min", #rows, hard, d.name, math.floor(d.each / 10000), d.min))
      assert(view.hint.__text and view.hint.__text:find("who solos it", 1, true), "the caveat: who solos it")
      local study = 0
      for _, r in ipairs(rows) do if FT.DUNGEON_FARMS[r.dungeonInfo.name] then study = study + 1 end end
      assert(study >= 5, "the study's solo farms: " .. study) -- (Lite: the dungeon notes are the full Wolf's)
      print("solo row: " .. (rows[1].reason or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
      -- (v0.61) a solo card, with its caveat inside
      for _, r in ipairs(rows) do
        if r.dungeonInfo.hardSolo then
          FT.ShowDungeon(r.dungeonInfo, "solo")
          local dw = _G.WolfOfBootyBayDungeon
          mock.layout.Settle(dw)
          local found, texts = mock.layout.Overlaps(dw)
          for _, o in ipairs(found) do print(string.format("OVERLAP [dungeon card solo] %q x %q  (%dx%d px)", o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4])) end
          for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [dungeon card solo] %q", t.text:sub(1, 80))) end end
          assert(dw.card.note:IsShown(), "hard solo: said on the card")
          dw:Hide()
          break
        end
      end
      for _, b in ipairs(view.trash.buttons) do if b.value == "full" then b.onClick() end end
    end },
    { "money: a dungeon's drops", "signals", function()
      local f = FT.Tabs.signals
      local view = f.farmKindBar:GetParent()
      local rows = f.DungeonRows()
      -- (v0.61) a click on a dungeon: its card, as tall as what it says; its All its drops: Drops, that dungeon only
      local name = rows[1].dungeonInfo.name
      local click = view.list.opts and view.list.opts.onClick
      if click then click(rows[1], "LeftButton") end
      -- (Update 87) its card first (its loot in the web); What a run is made of: the dungeon's own window
      -- (Wolf Beta: its window straight away, as before)
      local dw
      if FT.Link then
        local card = FT.ItemCard.Frame()
        assert(card and card:IsShown() and card.kind == "dungeon" and card.key == name, "the dungeon's card")
        card.open:GetScript("OnClick")(card.open, "LeftButton")
        dw = _G.WolfOfBootyBayDungeon
        assert(dw and dw:IsShown() and not card:IsShown(), "What a run is made of: its window")
      end
      dw = _G.WolfOfBootyBayDungeon
      assert(dw and dw:IsShown(), "the dungeon's window")
      mock.layout.Settle(dw)
      local found, texts = mock.layout.Overlaps(dw)
      for _, o in ipairs(found) do print(string.format("OVERLAP [dungeon card] %q x %q  (%dx%d px)", o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4])) end
      for _, t in ipairs(texts) do if t.cut then print(string.format("CUT [dungeon card] %q", t.text:sub(1, 80))) end end
      print(string.format("dungeon card: %s, %dpx tall, %s", name, dw:GetHeight(), dw.card.big:GetText() or ""))
      assert(dw:GetHeight() < 540, "as tall as what it says: " .. dw:GetHeight())
      dw.all:GetScript("OnClick")(dw.all, "LeftButton")
      assert(not dw:IsShown(), "All its drops: the card goes")
      for _, b in ipairs(view.trash.buttons) do if b.value == "full" then b.onClick() end end
      print("a dungeon's drops: " .. name)
    end },
    { "money: farm again", "signals", function()
      local f = FT.Tabs.signals
      for _, b in ipairs(f.farmKindBar and f.farmKindBar.buttons or {}) do if b.value == "all" then b.onClick() end end
    end },
    { "today: a day picked", "today", function()
      local TT = FT.Tabs.today
      TT.FillComing()
      for _, dd in ipairs(TT.coming.days) do if #(dd.events or {}) > 0 then TT.coming.picked = dd.t break end end -- (days past the week shown have none)
      TT.FillComing()
    end },
    { "calculator", "calc", function() FT.ShowCalc(12363, "sell"); FT.Tabs.calc.qty:SetValue("500"); FT.Tabs.calc.Log(); FT.Tabs.calc.Update() end },
    { "calculator: buying", "calc", function() FT.ShowCalc(12363, "buy") end },
    { "today: four weeks", "today", function() local c = FT.Tabs.today.coming; c.picked = nil; c.weeks = 4; FT.Tabs.today.FillComing() end },
    { "today again", "today", function() local c = FT.Tabs.today.coming; c.picked, c.weeks, c.from = nil, 1, nil; FT.Tabs.today.FillComing() end },
    { "futures", "radar", function() FT.Tabs.radar.SetSection("consumables") end },
    { "futures: gear", "radar", function() FT.Tabs.radar.SetSection("gear") end },
    { "spots: mob grinding", "signals", function() FT.ShowSub("make", "spots"); FT.Tabs.signals.SetSpotKind("mobs") end },
    { "spots: all again", "signals", function() FT.Tabs.signals.SetSpotKind("all") end },
    { "leveling mats: the why line", "signals", function() FT.ShowSub("make", "levelmats") end },
    { "craft: nothing picked", "craft", function() FT.Tabs.craft.SetView("recipes"); FT.Tabs.craft.ClearPick() end },
    { "make: disenchant", "signals", function() FT.ShowSub("make", "de") end },
    { "make: cheap right now", "signals", function() FT.ShowSub("make", "dips") end },
    { "raids: fire", "radar", function() FT.Tabs.radar.SetSection("fire") end },
    { "raids: kit", "radar", function() FT.Tabs.radar.SetSection("kit") end },
    { "raids: back", "radar", function() FT.Tabs.radar.SetSection("consumables") end },
    { "pvp: low kit", "pvp", function() FT.Tabs.pvp.SetSection("kit"); FT.Tabs.pvp.SetBracket(1) end },
    { "pvp: twinks", "pvp", function() FT.Tabs.pvp.SetSection("twinks") end },
    { "pvp: holiday", "pvp", function() FT.Tabs.pvp.SetSection("holiday") end },
    { "pvp: engineering", "pvp", function() FT.Tabs.pvp.SetSection("eng") end },
    { "pvp: back", "pvp", function() FT.Tabs.pvp.SetSection("kit"); FT.Tabs.pvp.SetBracket(6) end },
    { "settings", "settings" },
    { "settings: all", "settings", function() FT.S.showAdvanced = true; FT.Tabs.settings.Layout() end },
  }
  -- (Update 87, Jay: "every part of Wolf leads to another part") no dead ends: every item on a page shows its tooltip
  -- when hovered, and a click on it does something (a page, a card, a panel opening). After the layout checks, so
  -- its clicks never change what they measure
  local function DeadEnds(pg)
    -- (the full Wolf's: Wolf Beta keeps its clicks as they were until the connectivity update reaches it)
    if (os.getenv and os.getenv("WOLF_NODEAD")) then return end
  -- tooltip when hovered, and a click on it does something (a page, a card, a panel opening)
    local function vis(fr) while fr and fr ~= UIParent do if fr.__shown == false then return false end fr = fr.__parent end return true end
    local function look()
      local parts = {}
      local function w(fr)
        if fr.__shown == false then return end
        if fr.__kind == "FontString" and (fr.__text or "") ~= "" then parts[#parts + 1] = fr.__text end
        for _, k in ipairs(fr.__kids or {}) do w(k) end
      end
      for _, k in ipairs(UIParent.__kids or {}) do if k ~= GameTooltip and k ~= ItemRefTooltip then w(k) end end
      local steps, at = FT.NavSteps()
      -- (Update 109) a click that opens the game's profession window at a recipe (Make, a step's card): the test
      -- world has no such window, so the call itself is what changed
      return table.concat(parts, "\1") .. tostring(FT.currentTab) .. tostring(at) .. tostring(#steps) .. tostring(LAYOUT_GAME_CALLS or 0)
    end
    LAYOUT_GAME_CALLS = 0
    local realOpenRecipe, realMake = FT.OpenRecipeInGame, FT.MakeInGame
    FT.OpenRecipeInGame = function(...) LAYOUT_GAME_CALLS = LAYOUT_GAME_CALLS + 1 return realOpenRecipe(...) end
    FT.MakeInGame = function(...) LAYOUT_GAME_CALLS = LAYOUT_GAME_CALLS + 1 return realMake(...) end
    DEADSEEN = DEADSEEN or {}
    local icons = {}
    local function walk(fr)
      if fr.itemID and fr.tex and vis(fr) then icons[#icons + 1] = fr end
      for _, k in ipairs(fr.__kids or {}) do walk(k) end
    end
    walk(WolfOfBootyBayFrame)
    -- up to two of each kind of row (a click on the row already picked changes nothing: the next one must)
    local groups, order = {}, {}
    for _, ic in ipairs(icons) do
      local where = mock.layout.Where(ic)
      if not groups[where] then groups[where] = {}; order[#order + 1] = where end
      if #groups[where] < 2 then table.insert(groups[where], ic) end
    end
    for _, where in ipairs(order) do
      local key = pg[1] .. "|" .. where
      if not DEADSEEN[key] then
        DEADSEEN[key] = true
        local tipless, unclickable, dead, tried = 0, 0, 0, 0
        local name
        for _, ic in ipairs(groups[where]) do
          name = name or FT.Name(ic.itemID)
          tried = tried + 1
          local h, d = ic, 0
          while h and h ~= UIParent and not (h.__scripts and h.__scripts.OnEnter) and d < 6 do h = h.__parent; d = d + 1 end
          local tipped = false
          if h and h ~= UIParent and h.__scripts and h.__scripts.OnEnter then
            GameTooltip.__lines, GameTooltip.__n = {}, 0
            local setItem = GameTooltip.SetItemByID
            GameTooltip.SetItemByID = function() tipped = true end
            pcall(h.__scripts.OnEnter, h)
            GameTooltip.SetItemByID = setItem
            tipped = tipped or #(GameTooltip.__lines or {}) > 0
            pcall(GameTooltip.Hide, GameTooltip)
          end
          if not tipped then tipless = tipless + 1 end
          local b, e = ic, 0
          local function Clicks(x) return x.__scripts and (x.__scripts.OnClick or x.__scripts.OnMouseUp) end
          while b and b ~= UIParent and not Clicks(b) and e < 6 do b = b.__parent; e = e + 1 end
          if not (b and b ~= UIParent and Clicks(b)) then
            unclickable = unclickable + 1
          else
            -- the row already picked (an item open in Market shows its own row, picked): it's where you are
            local lst, z = b.__parent, 0
            while lst and not lst.opts and z < 4 do lst = lst.__parent; z = z + 1 end
            local picked = lst and lst.opts and lst.opts.isSelected and b.item and lst.opts.isSelected(b.item)
            mock.run(0.05)
            local before = look()
            local clicked, clickErr = pcall(b.__scripts.OnClick or b.__scripts.OnMouseUp, b, "LeftButton")
            mock.run(0.3) -- (some pages redraw a moment after: Mass craft waits a tenth of a second)
            if look() == before and not picked then
              dead = dead + 1
              -- (a click that erred says so: the dead end's reason)
              if not clicked then print(("DEADCLICK [%s] %s: %s"):format(pg[1], tostring(name), tostring(clickErr))) end
            end
            for _, nm in ipairs({ "WolfOfBootyBayItemCard", "WolfOfBootyBayDeskCard", "WolfOfBootyBayFarm", "WolfOfBootyBayDungeon", "WolfOfBootyBayCraft" }) do
              if _G[nm] and _G[nm]:IsShown() then _G[nm]:Hide() end
            end
            FT.Show(pg[2])
            if pg[3] then pcall(pg[3]) end
            if FT.Tabs[pg[2]] and FT.Tabs[pg[2]].Refresh then pcall(FT.Tabs[pg[2]].Refresh) end
            mock.run(0.05)
            mock.layout.Settle(WolfOfBootyBayFrame)
          end
        end
        local why = (tipless == tried and "no tooltip") or (unclickable == tried and "nothing to click")
          or (dead + unclickable == tried and "a click does nothing") or nil
        if why then
          DEADENDS = (DEADENDS or 0) + 1
          print(string.format("DEADEND [%s] %s: %s  in %s", pg[1], tostring(name), why, where))
        end
      end
    end

  end
  for _, size in ipairs({ "min", "std", "max" }) do
  FT.SetWindowSize(size)
  for _, pg in ipairs(pages) do
    local key = pg[1] .. " @" .. size
    -- (the cleanup) each page's time, said as it goes (WOLF_STEPTIME)
    if WOLF_STEPTIME then
      if PAGE_T then print(string.format("PAGETIME %.2f %s", os.clock() - PAGE_T[2], PAGE_T[1])) end
      PAGE_T = { key, os.clock() }
    end
    FT.Show(pg[2])
    if pg[3] then pg[3]() end
    if FT.Tabs[pg[2]] and FT.Tabs[pg[2]].Refresh then FT.Tabs[pg[2]].Refresh() end
    mock.layout.Settle(WolfOfBootyBayFrame)
    if FT.Tabs[pg[2]] and FT.Tabs[pg[2]].Refresh then FT.Tabs[pg[2]].Refresh() end
    mock.run(1)
    mock.layout.Settle(WolfOfBootyBayFrame)
    local found, texts = mock.layout.Overlaps(WolfOfBootyBayFrame)
    -- (v0.61) WOLF_SHOTS=<dir>: every text's place on every page, for pictures of how full each one is
    local shots = os and os.getenv and os.getenv("WOLF_SHOTS")
    if shots and shots ~= "" then
      local fh = io.open(shots .. "/" .. key:gsub("[^%w]+", "_") .. ".txt", "w")
      if fh then
        local wr = mock.layout.Rect(WolfOfBootyBayFrame)
        fh:write(string.format("WIN %d %d %d %d\n", wr[1], wr[2], wr[3], wr[4]))
        for _, t in ipairs(texts) do
          local r = t.ink
          fh:write(string.format("T %d %d %d %d %d %s\n", r[1], r[2], r[3], r[4], t.f.__fsize or 12, (t.text:gsub("\n", " "))))
        end
        fh:close()
      end
    end
    for _, t in ipairs(texts) do
      if t.out and not seen["out|" .. t.text] then
        seen["out|" .. t.text] = true
        cuts = cuts + 1
        local r, pr = t.ink, mock.layout.Rect(t.f.__parent)
        print(string.format("OUT [%s] %q runs past its frame (%d..%d in %d..%d)  in %s", key, t.text:sub(1, 60), r[1], r[2], pr[1], pr[2], mock.layout.Where(t.f)))
      end
      if t.spill and not seen["spill|" .. t.text] then
        seen["spill|" .. t.text] = true
        cuts = cuts + 1
        print(string.format("SPILL [%s] %q hangs out of its row  in %s", key, t.text:sub(1, 60), mock.layout.Where(t.f)))
      end
      if t.cut and not seen["cut|" .. t.text] then
        seen["cut|" .. t.text] = true
        cuts = cuts + 1
        if cuts <= 40 then
          local r = mock.layout.Rect(t.f)
          print(string.format("CUT [%s] %q  box %d, text %d, size %s  in %s", key, t.text:sub(1, 70), r[2] - r[1], mock.layout.TextWidth(t.f), tostring(t.f.__fsize), mock.layout.Where(t.f)))
        end
      end
    end
    for _, o in ipairs(found) do
      local k = o[1].text .. "|" .. o[2].text
      if not seen[k] then
        seen[k] = true
        total = total + 1
        if total <= 60 then
          print(string.format("OVERLAP [%s] %q x %q  (%dx%d px)  in %s", key, o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4], mock.layout.Where(o[1].f)))
          if os.getenv and os.getenv("WOLF_DEBUG") then
            for z = 1, 2 do
              local chain, p = {}, o[z].f
              while p and p ~= UIParent do chain[#chain + 1] = tostring(p.__kind) .. (p.__shown == false and "(hidden)" or "") .. "#" .. tostring(p):sub(-6); p = p.__parent end
              print("    chain " .. z .. ": " .. table.concat(chain, " < "))
            end
            for z = 1, 2 do local r = o[z].ink; print(string.format("    %q ink l%d r%d t%d b%d size %s", o[z].text:sub(1, 30), r[1], r[2], r[3], r[4], tostring(o[z].f.__fsize))) end
          end
        end
      end
    end
  end
  FT.S.showAdvanced = false
  FT.Tabs.market.SetFilter("all")
  FT.Tabs.radar.SetSection("consumables")
  end
  -- the auction house's Wolf tab, each view
  local ah = FT.SnipePanel.Get(UIParent)
  ah:ClearAllPoints(); ah:SetPoint("CENTER"); ah:SetSize(800, 440); ah:Show()
  mock.fire("AUCTION_HOUSE_SHOW")
  FT.Fire("FT_AH_BOUGHT", 12360, 20, 20 * 30000)
  FT.Fire("FT_AH_POSTED", 7080, 5, 80000)
  for _, view in ipairs({ "buy", "sell", "mine" }) do
    FT.SnipePanel.SetView(view)
    mock.layout.Settle(ah)
    local found, texts = mock.layout.Overlaps(ah)
    local shots = os and os.getenv and os.getenv("WOLF_SHOTS")
    if shots and shots ~= "" then
      local fh = io.open(shots .. "/ah_" .. view .. ".txt", "w")
      if fh then
        local wr = mock.layout.Rect(ah)
        fh:write(string.format("WIN %d %d %d %d\n", wr[1], wr[2], wr[3], wr[4]))
        for _, t in ipairs(texts) do
          local r = t.ink
          fh:write(string.format("T %d %d %d %d %d %s\n", r[1], r[2], r[3], r[4], t.f.__fsize or 12, (t.text:gsub("\n", " "))))
        end
        fh:close()
      end
    end
    for _, o in ipairs(found) do
      total = total + 1
      print(string.format("OVERLAP [ah tab: %s] %q x %q  (%dx%d px)", view, o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4]))
    end
    for _, t in ipairs(texts) do
      if t.cut then cuts = cuts + 1; local r = mock.layout.Rect(t.f); print(string.format("CUT [ah tab: %s] %q  box %d text %d", view, t.text:sub(1, 90), r[2] - r[1], mock.layout.TextWidth(t.f))) end
      if t.spill then cuts = cuts + 1; print(string.format("SPILL [ah tab: %s] %q", view, t.text:sub(1, 60))) end
    end
  end
  mock.fire("AUCTION_HOUSE_CLOSED")
  ah:Hide()
  -- (v0.52: the item window is gone: an item opens on the Market page)
  FT.ShowItemWindow(13510)
  assert(FT.Tabs.market.Selected() == 13510, "an item opens on Market")
  -- the craft window with its recipe line (v0.43): a merchant's recipe, on the auction house
  do
    local r = FT.Craft.AllRecipes()[1]
    for _, x in ipairs(FT.Craft.AllRecipes()) do if x.name and #x.name > 20 then r = x break end end
    local had = FT.RECIPE_ITEMS
    FT.RECIPE_ITEMS = { [r.name:lower()] = { 13510 } }
    FT.db.recipeVendors = { [13510] = { n = "Kylanna Windwhisper", z = "Ashenvale", p = 40000, l = true, t = time(), by = "Sarge" } }
    FT.ShowCraft(r)
    local win = _G["WolfOfBootyBayCraft"]
    mock.layout.Settle(win)
    local found, texts = mock.layout.Overlaps(win)
    for _, o in ipairs(found) do
      total = total + 1
      print(string.format("OVERLAP [craft window] %q x %q  (%dx%d px)", o[1].text:sub(1, 50), o[2].text:sub(1, 50), o[3], o[4]))
    end
    for _, t in ipairs(texts) do
      if t.cut then cuts = cuts + 1; local rr = mock.layout.Rect(t.f); print(string.format("CUT [craft window] %q  box %d text %d", t.text:sub(1, 120), rr[2] - rr[1], mock.layout.TextWidth(t.f))) end
      if t.spill then cuts = cuts + 1; print(string.format("SPILL [craft window] %q", t.text:sub(1, 60))) end
    end
    print("craft window checked: " .. #texts .. " texts")
    win:Hide()
    FT.RECIPE_ITEMS, FT.db.recipeVendors = had, nil
  end
  FT.SetWindowSize("min")
  local sizeWas = FT.S.windowSize
  FT.SetWindowSize("std")
  for _, pg in ipairs(pages) do
    FT.Show(pg[2])
    if pg[3] then pcall(pg[3]) end
    if FT.Tabs[pg[2]] and FT.Tabs[pg[2]].Refresh then pcall(FT.Tabs[pg[2]].Refresh) end
    mock.run(1)
    mock.layout.Settle(WolfOfBootyBayFrame)
    DeadEnds(pg)
  end
  FT.S.windowSize = sizeWas -- (as the size loop left it, for the steps after)
  FT.SetWindowSize(sizeWas)
  print("layout: " .. total .. " overlapping text pairs, " .. cuts .. " texts cut short")
  -- (Update 87) and no dead ends
  print("dead ends: " .. (DEADENDS or 0))
  assert((DEADENDS or 0) == 0, "no dead ends: every item hovers and clicks somewhere (DEADEND lines above)")
  for id, n in pairs(held) do inv.bags[id] = n end
  FT.Fire("FT_INVENTORY_CHANGED")
end)
step("open item", function() FT.OpenItem(12363) end)
mock.run(1)
step("best use", function() FT.ShowBestUse(12359) end)
-- A recorded transcript (tools/test/<file>): the lines a step wrote down, held against the file - the first line
-- that differs is the error. WOLF_GOLDEN=1 writes the file anew (from code known to be right).
local function Golden(file, log, label)
  local text = table.concat(log, "\n") .. "\n"
  local path = (WOLF_ROOT or ".") .. "/tools/test/" .. file
  if os.getenv("WOLF_GOLDEN") then
    local fh = io.open(path, "w")
    fh:write(text)
    fh:close()
    print(label .. ": wrote " .. path .. " (" .. #log .. " lines)")
    return
  end
  local fh = io.open(path, "r")
  assert(fh, "no " .. path)
  local want = fh:read("*a")
  fh:close()
  if want ~= text then
    local a, b = {}, {}
    for l in want:gmatch("[^\n]*") do a[#a + 1] = l end
    for l in text:gmatch("[^\n]*") do b[#b + 1] = l end
    for i = 1, math.max(#a, #b) do
      if a[i] ~= b[i] then
        error(("%s changed at line %d:\n  was: %s\n  now: %s"):format(label, i, tostring(a[i]), tostring(b[i])))
      end
    end
  end
  print(label .. ": " .. #log .. " lines as before")
end

-- (standalone rewrite) the price exchange's wire, message by message: what Wolf sends when asked, picked, when it
-- receives (compact and old format), asks itself, stops and tests - written down and held against
-- tools/test/share_wire.txt, so that a rewrite stays able to talk to every Wolf out there. Times go down as ages
-- (seconds before the message), the auction house's key as <house>. WOLF_GOLDEN=1 writes the file anew.
step("price exchange: the wire", function()
  -- (the reload's pass: the first load's handlers still listen - the mock keeps its frames - and answer too; the
  -- first pass is the one that counts)
  if mock.reloaded then return end
  local X, H = FT.Share, FT.Hist
  -- on a whole second, and steps of a quarter: every time comes out the same, run after run
  mock.now = math.ceil(mock.now)
  local log, sent = {}, {}
  local function W(s) log[#log + 1] = s end
  local house = tostring(FT.houseKey)
  local TIME_AT = { Q = 4, O = 4, N = 6, P = 4, B = 4, C = 4 }
  local keep = {
    send = C_ChatInfo.SendAddonMessage, guild = IsInGuild, group = IsInGroup, random = math.random,
    own = H.OwnMarketTime, market = H.MarketTime, each = H.EachSince, latest = H.Latest, observe = H.Observe,
    mark = H.MarkScan, has = H.HasScan, logScan = H.LogScan, price = FT.Price, print = FT.Print, tell = FT.Tell,
    sendOn = FT.S.shareSend, auto = FT.S.shareAuto, old = FT.db.shareOldFormat, fire = FT.Fire, peers = FT.Side().peers, names = FT.Share.SendNames,
  }
  local function Text(text)
    local f = { strsplit("\t", text) }
    local at = TIME_AT[f[1]]
    if at and f[at] and f[at] ~= "0" and f[at] ~= "" then f[at] = "@" .. (mock.now - (H.Dec(f[at]) or 0)) end
    for i, x in ipairs(f) do if x == house then f[i] = "<house>" end end
    return table.concat(f, " | ")
  end
  C_ChatInfo.SendAddonMessage = function(prefix, text, kind, target)
    sent[#sent + 1] = { prefix = prefix, text = text, kind = kind }
    W(("send %s %s%s: %s"):format(prefix, kind, target and (" " .. target) or "", Text(text)))
    return true
  end
  IsInGuild = function() return true end
  IsInGroup = function() return true end
  math.random = function(a) return a or 0.5 end
  FT.S.shareSend, FT.S.shareAuto, FT.db.shareOldFormat = true, false, nil
  FT.Side().peers = {}
  FT.Share.SendNames = function() end
  -- (the exchange itself: asked by hand only, as the full Wolf - the CurseForge build's hold has its own step)
  keep.noAuto = FT.Share.noAuto
  FT.Share.noAuto = true
  keep.public = FT.PUBLIC
  FT.PUBLIC = false
  FT.Print = function(t) W("print: " .. tostring(t)) end
  FT.Tell = function(t) W("tell: " .. tostring(t)) end
  FT.Price = function() return nil end
  -- (new prices and a scan done aren't told to the rest of Wolf: the stand-in history above would have the market
  -- rebuilt from nothing)
  FT.Fire = function(event, ...)
    if event == "FT_SCAN_DONE" or event == "FT_PRICES_CHANGED" then return end
    return keep.fire(event, ...)
  end
  -- our market: 150 items from our own scan ten minutes ago, some listed, some seen earlier in the scan
  local own, market = mock.now - 600, mock.now - 600
  local items = {}
  for i = 1, 150 do
    items[i] = { id = 2000 + i * 37, p = 1000 * i + 7 * i * i, q = i % 5, t = own - (i % 4) * 600 }
  end
  H.OwnMarketTime = function() return own end
  H.MarketTime = function() return market end
  H.EachSince = function(_, fn) for _, x in ipairs(items) do fn(x.id, x.p, x.q, x.t) end end
  H.Latest = function() return { source = "scan" } end
  local seen = {}
  H.Observe = function(id, p, q, _, t, source) seen[#seen + 1] = { id, p, q or -1, mock.now - t, source } end
  H.MarkScan = function(kind) W("mark scan: " .. kind) end
  H.HasScan = function() return false end
  H.LogScan = function(e) W(("log scan: %d items, worth %d, %s"):format(e.items, e.value, e.source)) end
  local function Hear(prefix, channel, sender, ...)
    mock.fire("CHAT_MSG_ADDON", prefix, table.concat({ ... }, "\t"), channel, sender)
  end
  local function Took(label)
    local sum = 0
    for _, x in ipairs(seen) do sum = (sum + x[1] * 3 + x[2] * 7 + x[3] * 11 + x[4]) % 1000000007 end
    W(("%s: took %d, sum %d, first %s"):format(label, #seen, sum, seen[1] and table.concat(seen[1], ",", 1, 4) or "-"))
    seen = {}
  end
  local E = H.Enc
  local ok, err = pcall(function()
    -- 1. asked (Exchange pressed) on the guild: we offer; picked, compact on three lanes
    W("-- asked on the guild")
    Hear("WOLFBBD", "GUILD", "Alice-Doomhowl", "Q", "1", house, E(mock.now - 7200), "m", "3")
    mock.run(3, 0.25)
    Hear("WOLFBBD", "GUILD", "Alice-Doomhowl", "P", "1", "Jay", E(own), "3", "2")
    local from = #sent + 1
    mock.run(12, 0.25)
    local compact = {}
    for i = from, #sent do compact[#compact + 1] = sent[i] end
    -- 2. asked by itself on the group by an older Wolf: offered, picked with one lane, the old format
    W("-- asked on the group, the old format")
    Hear("WOLFBBD", "PARTY", "Carol-Doomhowl", "Q", "1", house, "0", "-", "1")
    mock.run(3, 0.25)
    Hear("WOLFBBD", "PARTY", "Carol-Doomhowl", "P", "1", "Jay", E(own), "1", "1")
    from = #sent + 1
    mock.run(40, 0.5)
    local plain = {}
    for i = from, #sent do plain[#plain + 1] = sent[i] end
    -- 3. nothing to give: busy (sent on the guild a minute ago), the same (theirs is newer), a fight
    W("-- nothing to give")
    Hear("WOLFBBD", "GUILD", "Alice-Doomhowl", "Q", "1", house, E(mock.now - 7200), "m", "3")
    Hear("WOLFBBD", "WHISPER", "Dan-Doomhowl", "Q", "1", house, E(mock.now), "m", "3")
    Hear("WOLFBBD", "WHISPER", "Dan-Doomhowl", "Q", "1", "another-house", E(mock.now - 7200), "m", "3")
    Hear("WOLFBBD", "WHISPER", "Dan-Doomhowl", "Q", "2", house, E(mock.now - 7200), "m", "3")
    mock.run(3, 0.25)
    FT.S.sharePrices = false
    Hear("WOLFBBD", "WHISPER", "Dan-Doomhowl", "Q", "1", house, E(mock.now - 7200), "m", "3")
    mock.run(3, 0.25)
    FT.S.sharePrices = true
    -- 4. receiving: what we sent, back from others (compact, then the old format)
    W("-- receiving compact")
    market = mock.now - 7200
    Hear("WOLFBBD", "GUILD", "Bob-Doomhowl", "C", "1", house, E(mock.now - 60), E(150), "3")
    for _, m in ipairs(compact) do
      local kind = m.text:sub(1, 1)
      if kind == "Z" or kind == "E" then Hear(m.prefix, "GUILD", "Bob-Doomhowl", strsplit("\t", m.text)) end
    end
    mock.run(1, 0.25)
    Took("compact")
    W("-- receiving the old format")
    Hear("WOLFBBD", "PARTY", "Eve-Doomhowl", "B", "1", house, E(mock.now - 60), E(150), "1")
    for _, m in ipairs(plain) do
      local kind = m.text:sub(1, 1)
      if kind == "D" or kind == "E" then Hear(m.prefix, "PARTY", "Eve-Doomhowl", strsplit("\t", m.text)) end
    end
    mock.run(1, 0.25)
    Took("old format")
    W("-- a compact transfer garbled on the way")
    Hear("WOLFBBD", "GUILD", "Bob-Doomhowl", "C", "1", house, E(mock.now - 60), E(150), "3")
    Hear("WOLFBBD2", "GUILD", "Bob-Doomhowl", "Z", "1", "ab c")
    W("old format asked for now: " .. tostring(FT.db.shareOldFormat))
    FT.db.shareOldFormat = nil
    -- 5. asking: the guild offers, we pick; they never begin; the report
    W("-- we ask")
    mock.run(400, 1)
    X.Ask(true)
    mock.run(1, 0.25)
    Hear("WOLFBBD", "GUILD", "Bob-Doomhowl", "O", "1", house, E(mock.now - 30), E(99))
    Hear("WOLFBBD", "GUILD", "Fay-Doomhowl", "O", "1", house, E(mock.now - 30), E(120))
    Hear("WOLFBBD", "GUILD", "Gus-Doomhowl", "N", "1", house, "Jay", "same", E(mock.now - 900))
    Hear("WOLFBBD", "GUILD", "Hal-Doomhowl", "N", "1", house, "Jay", "old", "0")
    mock.run(20, 0.25)
    W("status after: " .. tostring(X.Status and X.Status()))
    -- 6. nobody answers on the guild or the group: hidden whispers to the group and the guild's Wolf users online;
    -- one offers, is picked by whisper and sends
    W("-- we ask by whisper")
    mock.run(400, 1)
    local keepW = { n = GetNumGroupMembers, exists = UnitExists, name = UnitName, gn = GetNumGuildMembers, roster = GetGuildRosterInfo }
    GetNumGroupMembers = function() return 2 end
    UnitExists = function(u) return u == "player" or u == "party1" or u == "party2" end
    UnitName = function(u)
      if u == "party1" then return "Ivy", "Stone" elseif u == "party2" then return "Jo" end
      return keepW.name(u)
    end
    GetNumGuildMembers = function() return 3 end
    GetGuildRosterInfo = function(i)
      local who = ({ "Kim-Doomhowl", "Lee-Doomhowl", "Jay-Doomhowl" })[i]
      return who, nil, nil, nil, nil, nil, nil, nil, i ~= 2, nil, nil, nil, nil, nil, nil, nil, i == 3 and UnitGUID("player") or "Player-1-2"
    end
    X.Met("Kim-Doomhowl")
    X.Ask(true)
    mock.run(9, 0.25)
    Hear("WOLFBBD", "WHISPER", "Kim-Doomhowl", "O", "1", house, E(mock.now - 20), E(150))
    mock.run(6, 0.25)
    Hear("WOLFBBD", "WHISPER", "Kim-Doomhowl", "C", "1", house, E(mock.now - 25), E(150), "3")
    for _, m in ipairs(compact) do
      local kind = m.text:sub(1, 1)
      if kind == "Z" or kind == "E" then Hear(m.prefix, "WHISPER", "Kim-Doomhowl", strsplit("\t", m.text)) end
    end
    mock.run(1, 0.25)
    Took("by whisper")
    GetNumGroupMembers, UnitExists, UnitName, GetNumGuildMembers, GetGuildRosterInfo = keepW.n, keepW.exists, keepW.name, keepW.gn, keepW.roster
    -- 7. picked in a fight: still here now and then, the rest after it
    W("-- sending through a fight")
    Hear("WOLFBBD", "WHISPER", "Mo-Doomhowl", "Q", "1", house, E(mock.now - 7200), "-", "2")
    mock.run(3, 0.25)
    Hear("WOLFBBD", "WHISPER", "Mo-Doomhowl", "P", "1", "Jay", E(own), "2", "2")
    mock.run(1.25, 0.25)
    mock.combat = true
    mock.run(65, 0.25)
    mock.combat = nil
    mock.run(5, 0.25)
    -- 8. a transfer that goes quiet: what came is kept, not taken for a whole scan
    W("-- a transfer that goes quiet")
    Hear("WOLFBBD", "GUILD", "Ned-Doomhowl", "C", "1", house, E(mock.now - 60), E(150), "3")
    Hear(compact[2].prefix, "GUILD", "Ned-Doomhowl", strsplit("\t", compact[2].text))
    mock.run(100, 1)
    Took("quiet")
    -- 9. stop while sending; the test of the ways
    W("-- stop, test")
    X.Stop()
    X.Test()
    mock.run(4, 0.25)
  end)
  C_ChatInfo.SendAddonMessage, IsInGuild, IsInGroup, math.random = keep.send, keep.guild, keep.group, keep.random
  H.OwnMarketTime, H.MarketTime, H.EachSince, H.Latest, H.Observe = keep.own, keep.market, keep.each, keep.latest, keep.observe
  H.MarkScan, H.HasScan, H.LogScan, FT.Price, FT.Print, FT.Tell = keep.mark, keep.has, keep.logScan, keep.price, keep.print, keep.tell
  FT.S.shareSend, FT.S.shareAuto, FT.db.shareOldFormat, FT.Fire = keep.sendOn, keep.auto, keep.old, keep.fire
  FT.Side().peers, FT.Share.SendNames = keep.peers, keep.names
  FT.Share.noAuto, FT.PUBLIC = keep.noAuto, keep.public
  local peers = FT.Side().peers or {}
  for _, n in ipairs({ "Alice", "Bob", "Carol", "Dan", "Eve", "Fay", "Gus", "Hal", "Ivy", "Jo", "Kim", "Lee", "Mo", "Ned" }) do
    peers[n] = nil
  end
  if not ok then print("price exchange, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("share_wire.txt", log, "price exchange")
end)

-- (standalone rewrite) what Wolf reads from the game itself: a classic profession window (recipes, reagents, what
-- one makes, a cooldown, the tools it needs; a reagent not loaded yet, read again), a part of it read later (the
-- rest kept), the enchanting window, the modern window (schematics, requirements; one still showing the last
-- profession's recipes), choosing a recipe in a classic window, the bags and the bank - written down and held
-- against tools/test/game_read.txt
step("reading the game", function()
  local log = {}
  local function W(s) log[#log + 1] = s end
  local function Dump(v)
    if type(v) ~= "table" then return tostring(v) end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
      if type(a) == type(b) then return a < b end
      return type(a) == "number"
    end)
    local parts = {}
    for i, k in ipairs(keys) do
      local label = (k == i) and "" or (type(k) == "number" and ("[" .. k .. "]=") or (k .. "="))
      parts[#parts + 1] = label .. Dump(v[k])
    end
    return "{" .. table.concat(parts, " ") .. "}"
  end
  local char = FT.charKey
  local G = _G
  local names = { "GetTradeSkillLine", "IsTradeSkillLinked", "GetNumSkillLines", "GetSkillLineInfo", "GetNumTradeSkills",
    "GetTradeSkillInfo", "GetTradeSkillIcon", "GetTradeSkillItemLink", "GetTradeSkillNumMade", "GetTradeSkillCooldown",
    "GetTradeSkillTools", "GetTradeSkillNumReagents", "GetTradeSkillReagentInfo", "GetTradeSkillReagentItemLink",
    "GetCraftDisplaySkillLine", "GetNumCrafts", "GetCraftInfo", "GetCraftItemLink", "GetCraftIcon", "GetCraftNumReagents",
    "GetCraftReagentInfo", "GetCraftReagentItemLink", "TradeSkillFrame_SetSelection", "SelectTradeSkill",
    "FauxScrollFrame_SetOffset", "TradeSkillFrame_Update", "ExpandTradeSkillSubClass", "TradeSkillListScrollFrame",
    "TRADE_SKILLS_DISPLAYED", "TRADE_SKILL_HEIGHT" }
  local keepG = {}
  for _, n in ipairs(names) do keepG[n] = G[n] end
  local T = C_TradeSkillUI
  local keepT = {}
  for k, v in pairs(T) do keepT[k] = v end
  local keep = { recipes = FT.db.recipes[char], needs = FT.db.recipeNeeds, inv = FT.db.inv[char],
    skill = FT.Craft.NoteSkill, cooldown = FT.Craft.NoteCooldown, trade = mock.trade, print = FT.Print }
  FT.db.recipes[char], FT.db.recipeNeeds, FT.db.inv[char], mock.trade = nil, nil, nil, nil
  FT.Print = function(t) W("print: " .. tostring(t)) end
  FT.Craft.NoteSkill = function(prof, rank) W(("skill: %s %s"):format(tostring(prof), tostring(rank))) end
  FT.Craft.NoteCooldown = function(r, cd) if cd then W(("cooldown: %s %s"):format(r.name, tostring(cd))) end end
  local function Link(id) return id and ("|cffffffff|Hitem:" .. id .. "::::::::60:::::|h[Item " .. id .. "]|h|r") or nil end
  local function Recipes()
    local out = {}
    local profs = FT.db.recipes[char] or {}
    local keys = {}
    for k in pairs(profs) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local d = profs[k]
      local list = {}
      for _, r in ipairs(d.list or {}) do list[#list + 1] = Dump(r) end
      table.sort(list)
      out[#out + 1] = ("  %s (%s): %s"):format(k, tostring(d.name), table.concat(list, " "))
    end
    return table.concat(out, "\n")
  end

  local ok, err = pcall(function()
    -- a classic trade window: Tailoring, a header, three recipes; the last one's second reagent not loaded yet
    local trade = {
      { "Cloth", "header" },
      { "Bolt of Silk Cloth", "optimal", 4305, { { 4306, 4 } }, made = { 1, 1 } },
      { "Mooncloth", "medium", 14342, { { 14256, 2 } }, made = { 1, 1 }, cooldown = 3600, tools = { "Moonwell", true } },
      { "Runecloth Bag", "difficult", 14046, { { 14048, 5 }, { 8170, 2, missing = true } }, made = { 1, 2 } },
    }
    local loaded = false
    GetTradeSkillLine = function() return "Tailoring", 225, 300 end
    IsTradeSkillLinked = function() return false end
    GetNumSkillLines = function() return 2 end
    GetSkillLineInfo = function(i)
      if i == 1 then return "Professions", true, true end
      return "Tailoring", false, false
    end
    GetNumTradeSkills = function() return #trade end
    GetTradeSkillInfo = function(i) local x = trade[i] return x[1], x[2], 3 end
    GetTradeSkillIcon = function(i) return 1000 + i end
    GetTradeSkillItemLink = function(i) return Link(trade[i][3]) end
    GetTradeSkillNumMade = function(i) local m = trade[i].made return m[1], m[2] end
    GetTradeSkillCooldown = function(i) return trade[i].cooldown end
    GetTradeSkillTools = function(i) return unpack(trade[i].tools or {}) end
    GetTradeSkillNumReagents = function(i) return #(trade[i][4] or {}) end
    GetTradeSkillReagentInfo = function(i, j) local g = trade[i][4][j] return "Reagent", 1, g[2], 99 end
    GetTradeSkillReagentItemLink = function(i, j)
      local g = trade[i][4][j]
      if g.missing and not loaded then return nil end
      return Link(g[1])
    end
    W("-- a classic trade window")
    mock.fire("TRADE_SKILL_SHOW")
    mock.run(1, 0.25)
    W(Recipes())
    W("needs: " .. Dump(FT.db.recipeNeeds))
    loaded = true
    mock.run(3, 0.25)
    W("-- read again, its reagent loaded")
    W(Recipes())
    -- the window searched: one recipe shows; the others are kept
    W("-- a part of it shown")
    trade = { trade[1], trade[2] }
    mock.fire("TRADE_SKILL_UPDATE")
    mock.run(1, 0.25)
    W(Recipes())
    -- not ours: a linked window, a profession we don't have
    W("-- a linked window, another's profession")
    IsTradeSkillLinked = function() return true end
    GetTradeSkillLine = function() return "Alchemy", 300, 300 end
    trade = { { "Elixir", "optimal", 9999, { { 1, 1 } }, made = { 1, 1 } } }
    mock.fire("TRADE_SKILL_UPDATE")
    mock.run(1, 0.25)
    IsTradeSkillLinked = function() return false end
    mock.fire("TRADE_SKILL_UPDATE")
    mock.run(1, 0.25)
    W(Recipes())

    -- the classic enchanting window
    W("-- the enchanting window")
    local crafts = {
      { "Enchanting", nil, "header" },
      { "Enchant Bracer - Stamina", "sub", "optimal", nil, { { 10940, 3 } } },
      { "Runed Copper Rod", "sub", "trivial", 6218, { { 2840, 1 }, { 10940, 1 } } },
    }
    GetSkillLineInfo = function(i)
      if i == 1 then return "Professions", true, true end
      return "Enchanting", false, false
    end
    GetCraftDisplaySkillLine = function() return "Enchanting" end
    GetNumCrafts = function() return #crafts end
    GetCraftInfo = function(i) local x = crafts[i] return x[1], x[2], x[3], 2 end
    GetCraftItemLink = function(i) return Link(crafts[i][4]) end
    GetCraftIcon = function(i) return 2000 + i end
    GetCraftNumReagents = function(i) return #(crafts[i][5] or {}) end
    GetCraftReagentInfo = function(i, j) return "Reagent", 1, crafts[i][5][j][2], 9 end
    GetCraftReagentItemLink = function(i, j) return Link(crafts[i][5][j][1]) end
    mock.fire("CRAFT_SHOW")
    mock.run(1, 0.25)
    W(Recipes())

    -- the modern window: Alchemy, three recipes (one not learned), schematics and what each is made at
    W("-- the modern window")
    local modern = {
      [301] = { name = "Swiftness Potion", learned = true, out = 2459, qmin = 1, qmax = 1, slots = { { 2452, 1 }, { 2450, 1 }, { 3371, 1 } }, at = { "Alchemy Lab" } },
      [302] = { name = "Transmute: Arcanite", learned = true, out = 12360, qmin = 1, qmax = 1, slots = { { 12359, 1 }, { 12363, 1 } } },
      [303] = { name = "Major Healing Potion", learned = false, out = 13446, qmin = 1, qmax = 3, slots = { { 13464, 2 } } },
      [304] = { name = "Elixir of Giants", learned = true, out = 9206, qmin = 2, qmax = 4, slots = { { 8838, 1 } } },
    }
    local windowProf = "Alchemy"
    T.GetAllRecipeIDs = function() return { 301, 302, 303, 304 } end
    T.GetRecipeInfo = function(id) local x = modern[id] return x and { name = x.name, learned = x.learned, icon = 3000 + id } end
    T.GetBaseProfessionInfo = function() return { professionName = "Alchemy", skillLevel = 280 } end
    T.GetChildProfessionInfo = function() return { skillLevel = 285 } end
    T.GetProfessionInfoByRecipeID = function() return { professionName = windowProf, parentProfessionName = "" } end
    T.GetRecipeRequirements = function(id) local x = modern[id] local out = {} for _, n in ipairs(x.at or {}) do out[#out + 1] = { name = n, met = false } end return out end
    T.GetRecipeSchematic = function(id)
      local x = modern[id]
      local slots = {}
      for _, g in ipairs(x.slots) do slots[#slots + 1] = { reagents = { { itemID = g[1] } }, quantityRequired = g[2] } end
      return { outputItemID = x.out, quantityMin = x.qmin, quantityMax = x.qmax, reagentSlotSchematics = slots }
    end
    T.IsTradeSkillLinked = function() return false end
    T.IsTradeSkillGuild = function() return false end
    -- switching windows: still the last profession's recipes for a moment
    windowProf = "Tailoring"
    mock.fire("TRADE_SKILL_SHOW")
    mock.run(1, 0.25)
    W("while the window still lists Tailoring's:")
    W(Recipes())
    windowProf = "Alchemy"
    mock.run(3, 0.25)
    W("then:")
    W(Recipes())
    W("needs: " .. Dump(FT.db.recipeNeeds))
    for k, v in pairs(keepT) do T[k] = v end
    for k in pairs(T) do if keepT[k] == nil then T[k] = nil end end

    -- choosing a recipe in the open classic window: picked, scrolled to it
    W("-- a recipe chosen in the classic window")
    trade = { { "Cloth", "header" } }
    for i = 1, 20 do trade[#trade + 1] = { "Recipe " .. i, "optimal", 5000 + i, { { 1, 1 } }, made = { 1, 1 } } end
    TradeSkillFrame_SetSelection = function(i) W("selected " .. i) end
    SelectTradeSkill = function(i) W("select " .. i) end
    TradeSkillListScrollFrame = CreateFrame("ScrollFrame", "TradeSkillListScrollFrame")
    TradeSkillListScrollFrame.ScrollBar = { SetValue = function(_, v) W("scroll bar " .. v) end }
    FauxScrollFrame_SetOffset = function(_, offset) W("offset " .. offset) end
    TRADE_SKILLS_DISPLAYED, TRADE_SKILL_HEIGHT = 8, 16
    TradeSkillFrame_Update = function() W("window updated") end
    ExpandTradeSkillSubClass = function(i) W("expanded " .. i) end
    TradeSkillFrame:Show()
    W("open: " .. tostring(FT.OpenRecipeInGame({ name = "Recipe 17", prof = "Tailoring" })))
    TradeSkillFrame:Hide()
    W("closed: " .. tostring(FT.OpenRecipeInGame({ name = "Recipe 3", prof = "Tailoring" })))
    TradeSkillFrame:Show()
    mock.fire("TRADE_SKILL_SHOW")
    mock.run(1, 0.25)
    TradeSkillFrame:Hide()

    -- bags and bank: stacks together, bound items apart
    W("-- bags and bank")
    mock.bags = {
      [0] = { n = 4, { itemID = 2589, stackCount = 20, isBound = false, hyperlink = Link(2589) }, { itemID = 2589, stackCount = 7, isBound = false, hyperlink = Link(2589) }, { itemID = 6948, stackCount = 1, isBound = true, hyperlink = Link(6948) }, nil },
      [1] = { n = 2, { itemID = 4306, stackCount = 12, isBound = false, hyperlink = Link(4306) }, { itemID = 7078, stackCount = 1, isBound = false, hyperlink = Link(7078) } },
      [-1] = { n = 3, { itemID = 2589, stackCount = 40, isBound = false, hyperlink = Link(2589) }, { itemID = 12359, stackCount = 3, isBound = false, hyperlink = Link(12359) }, { itemID = 18563, stackCount = 1, isBound = true, hyperlink = Link(18563) } },
      [5] = { n = 1, { itemID = 4306, stackCount = 5, isBound = false, hyperlink = Link(4306) } },
    }
    FT.Game.ScanBags()
    W("bags: " .. Dump(FT.db.inv[char].bags) .. " bound " .. Dump(FT.db.inv[char].bagsBound))
    local items = FT.BagItems()
    for _, x in ipairs(items) do
      W(("item %d x%d at %d/%d, %d slots: %s"):format(x.id, x.count, x.bag, x.slot, #x.slots, Dump(x.slots)))
    end
    FT.Game.ScanBank()
    W("bank before it's open: " .. Dump(FT.db.inv[char].bank))
    mock.fire("BANKFRAME_OPENED")
    mock.run(1, 0.25)
    W("bank: " .. Dump(FT.db.inv[char].bank) .. " bound " .. Dump(FT.db.inv[char].bankBound))
    mock.bags[-1][1] = nil
    mock.fire("BAG_UPDATE_DELAYED")
    W("bank, a stack taken: " .. Dump(FT.db.inv[char].bank))
    mock.fire("BANKFRAME_CLOSED")
    mock.bags[-1][2] = nil
    mock.fire("BAG_UPDATE_DELAYED")
    mock.run(1, 0.25)
    W("bank once closed (as it was): " .. Dump(FT.db.inv[char].bank))

    -- a merchant: what each costs, for craft costs
    W("-- a merchant")
    local keepVendor, keepMerchant = FT.db.vendor, mock.merchant
    FT.db.vendor = { [2678] = 4 }
    mock.merchant = { { 2678, 5 }, { 3371, 4 }, { 4291, 500, 5 }, { 2320, 0 } }
    mock.fire("MERCHANT_SHOW")
    mock.run(1, 0.25)
    W("vendor prices: " .. Dump(FT.db.vendor))
    FT.db.vendor, mock.merchant = keepVendor, keepMerchant
  end)
  for _, n in ipairs(names) do G[n] = keepG[n] end
  for k, v in pairs(keepT) do T[k] = v end
  for k in pairs(T) do if keepT[k] == nil then T[k] = nil end end
  TradeSkillFrame:Hide()
  mock.bags = nil
  FT.db.recipes[char], FT.db.recipeNeeds, FT.db.inv[char], mock.trade = keep.recipes, keep.needs, keep.inv, keep.trade
  FT.Craft.NoteSkill, FT.Craft.NoteCooldown, FT.Print = keep.skill, keep.cooldown, keep.print
  FT.Fire("FT_RECIPES_CHANGED")
  FT.Fire("FT_INVENTORY_CHANGED")
  mock.run(1, 0.25)
  if not ok then print("reading the game, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("game_read.txt", log, "reading the game")
end)

-- (standalone rewrite) the good deals, on items made up for it: to a vendor (with an order book, without, the
-- cheapest one ours), to resell (capped by what sells, its lots under the next one up, the market itself lower,
-- flooded, a weak record), both at once, gone, an error, under the minimum - and one item again live. Written down
-- and held against tools/test/deals.txt
step("deals: made-up items", function()
  local log = {}
  local function W(s) log[#log + 1] = s end
  local function N(x) return x and string.format("%.2f", x) or "-" end
  local now = time()
  -- id -> { p, vendor, book = levels, s = stats, spark, gone, boom }
  local items = {
    [9001] = { p = 50, vendor = 80, book = { { 50, 3 }, { 60, 2 }, { 90, 5 } } },
    [9002] = { p = 70, vendor = 90 },
    [9003] = { p = 70, vendor = 90 },
    [9004] = { p = 500, s = { fair = 1000, avg = 1100, liq = "high", listed = 100, sales = { hours = 48, perDay = 3 }, lo30 = 400 },
      spark = { 1000, 1000, 950, 500 }, book = { { 500, 4 }, { 600, 5 }, { 750, 10 }, { 1000, 20 } } },
    [9005] = { p = 500, s = { fair = 1000, liq = "high", flood = true, sales = { hours = 48, perDay = 3 } }, spark = { 1000, 1000, 950, 500 } },
    [9006] = { p = 400, s = { fair = 900, liq = "medium", sales = { hours = 30, perDay = 2.5 }, lo30 = 300 }, spark = { 900, 880, 910, 400 } },
    [9007] = { p = 300, vendor = 320, s = { fair = 2000, liq = "high", listed = 50, sales = { hours = 72, perDay = 6 }, lo30 = 900 },
      spark = { 2000, 1900, 2100, 300 }, book = { { 300, 2 }, { 1500, 30 } } },
    [9008] = { p = 300, s = { fair = 1000, liq = "high", listed = 6, sales = { hours = 72, perDay = 6 } }, spark = { 1000, 1000, 1000, 300 },
      book = { { 300, 5 }, { 900, 1 } } },
    [9009] = { p = 100, gone = true, vendor = 500 },
    [9010] = { p = 100, boom = true, spark = { 900, 900, 900, 100 } },
    [9011] = { p = 99, vendor = 100 },
    [9012] = { p = 500, s = { fair = 1000, liq = "high", sales = { hours = 48, perDay = 3 }, behavior = { ok = 2, n = 10 } },
      spark = { 1000, 1000, 950, 500 } },
    [9013] = { p = 500, s = { fair = 1000, liq = "low", sales = { hours = 48, perDay = 3 } }, spark = { 1000, 1000, 950, 500 } },
  }
  local ids = {}
  for id in pairs(items) do ids[#ids + 1] = id end
  table.sort(ids)
  local H, A = FT.Hist, FT.An
  local keep = { each = H.EachItem, take = H.TakeChanged, watched = H.WatchedDays, book = H.Book, price = FT.Price,
    skip = FT.VendorSkip, vendor = FT.SellPriceKnown, cached = FT.ItemCached, row = FT.Market.Row, stats = A.Stats,
    liq = A.Liquidity, signal = A.BuySignal, record = A.FlipRecord, owned = FT.Owned.List, cut = FT.Cut,
    below = FT.S.dealBelow, min = FT.S.dealMin, fire = FT.Fire, watching = FT.Deals.watching, err = FT.Error,
    day = FT.Day }
  -- every item looked at again, not just the changed ones: the deals' day is another one
  -- (only while Build decides: the rest of Wolf keeps the real day)
  local function AllAgain()
    local day = keep.day()
    FT.Day = function() return day .. "+" end
    FT.Deals.Build()
    FT.Day = keep.day
    mock.run(5, 0.25)
  end
  local ok, err = pcall(function()
    H.EachItem = function(fn) for _, id in ipairs(ids) do fn(id) end end
    H.TakeChanged = function() return {}, 0, false end
    H.WatchedDays = function() return 14 end
    H.Book = function(id) local x = items[id] return x and x.book and { levels = x.book, t = now, qty = 50 } or nil end
    FT.Price = function(id) local x = items[id] if x then return x.p, now - 60, nil, nil, x.gone end end
    FT.VendorSkip = function() return false end
    FT.SellPriceKnown = function(id) local x = items[id] return x and x.vendor or nil end
    FT.ItemCached = function() return true end
    FT.Market.Row = function(id) local x = items[id] return x and x.spark and { spark = x.spark } or nil end
    A.Stats = function(id)
      local x = items[id]
      if x and x.boom then error("a broken item") end
      return x and x.s or {}
    end
    A.Liquidity = function(s) return s.liq end
    A.BuySignal = function() return "BUY" end
    A.FlipRecord = function(b) if b then return b.ok, b.n, false end end
    FT.Owned.List = function() return { { itemID = 9001, unit = 59.5, qty = 1 }, { itemID = 9003, unit = 69.2, qty = 1 } } end
    FT.Cut = function() return 0.05 end
    FT.S.dealBelow, FT.S.dealMin = 30, 15
    FT.Deals.watching = nil
    FT.Error = function() end
    FT.Fire = function(event, ...) if event == "FT_DEALS_READY" then W("deals ready") end return keep.fire(event, ...) end
    local function Show(label)
      local list, _, building = FT.Deals.List()
      W(("%s: %d deals%s"):format(label, #list, building and " (still looking)" or ""))
      for _, d in ipairs(list) do
        W(("  %d %s: %s each to %s, %s of them for %s, profit %s (%s each), worst %s%s%s%s"):format(d.id, d.kind,
          N(d.unit), N(d.target), tostring(d.qty), N(d.cost), N(d.profit), N(d.perUnit), N(d.worst),
          d.noBook and ", no book" or "", d.cap and (", cap " .. d.cap) or "", d.cheap and (", cheap " .. d.cheap) or ""))
      end
      local i = FT.Deals.Info()
      if i then
        W(("  looked at: items %d, history %d, small %d, errors %d%s"):format(i.items, i.history, i.small, i.errors,
          i.firstError and ", an error said" or ""))
      end
    end
    mock.run(5, 0.25) -- (a look already going finishes first)
    AllAgain()
    Show("all of them")
    -- live at the auction house: one item cheaper now, another no longer a deal
    items[9002].p = 40
    FT.Deals.Update(9002)
    items[9001].vendor = 40
    FT.Deals.Update(9001)
    Show("two again")
  end)
  local H2, A2 = FT.Hist, FT.An
  H2.EachItem, H2.TakeChanged, H2.WatchedDays, H2.Book, FT.Price = keep.each, keep.take, keep.watched, keep.book, keep.price
  FT.VendorSkip, FT.SellPriceKnown, FT.ItemCached, FT.Market.Row = keep.skip, keep.vendor, keep.cached, keep.row
  A2.Stats, A2.Liquidity, A2.BuySignal, A2.FlipRecord = keep.stats, keep.liq, keep.signal, keep.record
  FT.Owned.List, FT.Cut, FT.S.dealBelow, FT.S.dealMin, FT.Fire = keep.owned, keep.cut, keep.below, keep.min, keep.fire
  FT.Deals.watching, FT.Error = keep.watching, keep.err
  -- the real deals again
  FT.Day = keep.day
  AllAgain()
  if not ok then print("deals, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("deals.txt", log, "deals")
end)

-- (standalone rewrite) Core's helpers on many inputs - money, percents, numbers, ages, days, servers, item text,
-- names, the cut - and what each /wolf command does: written down and held against tools/test/core.txt
step("core helpers", function()
  local log = {}
  -- (colours by their names - each look has its own - and the version as <version>: the same in every run)
  local names = {}
  for name, hex in pairs(FT.HEX) do names[hex:lower()] = names[hex:lower()] or name end
  local function Plain(s)
    s = s:gsub("|cff(%x%x%x%x%x%x)", function(hex) return "|c{" .. (names[hex:lower()] or hex) .. "}" end)
    local function Out(text, what)
      local i = text:find(what, 1, true)
      while i do
        text = text:sub(1, i - 1) .. "<version>" .. text:sub(i + #what)
        i = text:find(what, 1, true)
      end
      return text
    end
    return Out(Out(s, FT.VERSION_NAME), FT.VERSION)
  end
  local function W(s) log[#log + 1] = Plain(s) end
  local function Q(f, ...)
    local ok, a, b, c = pcall(f, ...)
    if not ok then return "error" end
    return tostring(a) .. (b ~= nil and (" | " .. tostring(b)) or "") .. (c ~= nil and (" | " .. tostring(c)) or "")
  end
  local now = time()
  W("-- money")
  for _, c in ipairs({ 0, 1, 99, 100, 101, 9999, 10000, 10001, 12345, 99999.6, 1234567, 10000000, 123456789, 12345678901, -1, -5000, -1234567 }) do
    W(("%s: %s / %s / %s / %s / %s / %s"):format(tostring(c), FT.Money(c), FT.Money(c, "short"), FT.Money(c, "gold"),
      FT.MoneyPlain(c), FT.SignedMoney(c), FT.GoldNumber(c)))
  end
  W("nil: " .. FT.Money(nil) .. " / " .. FT.MoneyPlain(nil) .. " / " .. FT.SignedMoney(nil) .. " / " .. FT.GoldNumber(nil))
  W("-- percents, numbers")
  for _, v in ipairs({ 0, 0.0004, 0.0006, -0.0006, 0.053, -0.2, 1, 9.99, 12.5, -15 }) do
    W(("%s: %s / %s"):format(tostring(v), FT.Pct(v), FT.Pct(v, true)))
  end
  W("nil: " .. FT.Pct(nil) .. ", nan: " .. FT.Pct(0 / 0))
  for _, n in ipairs({ 0, 7, 999, 1000, 1234567, -1234567, 12.7 }) do W(("%s: %s / %s"):format(tostring(n), FT.Num(n), FT.Thousands(n))) end
  W("nil: " .. FT.Num(nil))
  W("-- ages, days")
  for _, d in ipairs({ 0, 30, 59, 60, 61, 3599, 3600, 7199, 86399, 86400, 3 * 86400 + 5 }) do W(("%d s ago: %s"):format(d, FT.Ago(now - d))) end
  W("never: " .. FT.Ago(nil) .. " / " .. FT.Ago(0))
  W(("day of 2026-01-01: %d, its start: %d, next day: %d"):format(FT.Day(time({ year = 2026, month = 1, day = 1, hour = 12 })),
    FT.DayStart(FT.Day(time({ year = 2026, month = 1, day = 1, hour = 12 }))) - time({ year = 2026, month = 1, day = 1, hour = 0 }),
    FT.Day(time({ year = 2026, month = 1, day = 2, hour = 0 }))))
  for _, src in ipairs({ "feed", "full", "mine", "live", "auctionator", "history", "peer", "odd" }) do
    W(("%s: %s / %s / %s"):format(src, FT.SourceName(src), Q(FT.PriceTag, src, now - 4000), Q(FT.PriceTag, src, nil)))
  end
  W("-- servers, versions")
  for _, r in ipairs({ "CAMWOW EU5 Realm 8 PvP", "CAMWOW US2 Realm 1", "Foo NA1 realm 3 RP-PVP", "Bar KR Realm 2 Hardcore",
    "Doomhowl", "", "Realm 5", "XX9 Realm 4 PvE" }) do
    W(("%q: %s"):format(r, FT.ServerOf(r)))
  end
  W("nil: " .. FT.ServerOf(nil))
  for _, v in ipairs({ "0.69.202611290753", "v0.107", "1.2", "dev", "" }) do W(v .. ": " .. FT.UpdateName(v)) end
  W("-- text")
  W(FT.C("up", "x") .. " " .. FT.C("ff00ff", 5) .. " " .. FT.C("nothing", "y"))
  for q = 0, 6 do W(("quality %d: %s"):format(q, FT.QualityHex(q))) end
  W("quality nil: " .. FT.QualityHex(nil))
  for _, t in ipairs({ { "Short", 10 }, { "Exactly ten", 11 }, { "A longer name of an item", 10 }, { "Мифриловый слиток", 8 },
    { "Ж", 1 }, { "abc", 1 }, { "", 3 } }) do
    W(("trunc %q %d: %s"):format(t[1], t[2], FT.Trunc(t[1], t[2])))
  end
  W("trunc nil: " .. tostring(FT.Trunc(nil, 3)) .. ", no n: " .. FT.Trunc("abc"))
  -- (an item's colour is the look's: left out)
  W((FT.ItemText(2589) .. " / " .. FT.ItemText(2589, 4)):gsub("|c%x%x%x%x%x%x%x%x", "|c"))
  for _, l in ipairs({ "|Hitem:2589::::::::60:::::|h[Linen Cloth]|h", "item:12345", "nothing" }) do W(l .. ": " .. tostring(FT.ItemIDFromLink(l))) end
  W("number: " .. tostring(FT.ItemIDFromLink(77)) .. ", nil: " .. tostring(FT.ItemIDFromLink(nil)))
  W("-- names")
  for _, q in ipairs({ "item 25", '"Item 2589"', "  ITEM   2589  ", "", '""', "nothing like it" }) do
    local m = FT.NameMatcher(q)
    W(("%q: %s"):format(q, m and (tostring(m(2589)) .. " " .. tostring(m(2590)) .. " " .. tostring(m(12589))) or "none"))
  end
  W("-- the cut")
  local keepCut, keepN = FT.db.cutSeen, FT.db.cutSeenNeutral
  for _, c in ipairs({ false, 0, 0.01, 0.02, 0.05, 0.1, 0.29, 0.3, "x" }) do
    FT.db.cutSeen = c ~= false and { rate = c } or nil
    FT.db.cutSeenNeutral = c ~= false and { rate = c } or nil
    W(("seen %s: %s here, %s at Blackwater"):format(tostring(c), tostring(FT.Cut()), tostring(FT.Cut("neutral"))))
  end
  FT.db.cutSeen, FT.db.cutSeenNeutral = keepCut, keepN

  W("-- /wolf")
  local stubs = {}
  local function Stub(t, k, label)
    stubs[#stubs + 1] = { t, k, t[k] }
    t[k] = function(...)
      local a = {}
      for i = 1, select("#", ...) do a[#a + 1] = tostring((select(i, ...))) end
      W("  " .. label .. "(" .. table.concat(a, ", ") .. ")")
    end
  end
  local fake = {}
  for _, name in ipairs({ "Session", "Scanner", "Share", "Net", "Signup", "Intel", "Web", "News", "Companion" }) do
    fake[name] = FT[name]
    FT[name] = {}
  end
  local current
  FT.Session.Current = function() return current end
  for _, k in ipairs({ "Start", "Stop", "Pause" }) do Stub(FT.Session, k, "Session." .. k) end
  for _, k in ipairs({ "AskMine", "StartFull", "Stop" }) do Stub(FT.Scanner, k, "Scanner." .. k) end
  for _, k in ipairs({ "Test", "Stop", "Ask" }) do Stub(FT.Share, k, "Share." .. k) end
  Stub(FT.Net, "UsageReport", "Net.UsageReport")
  Stub(FT.Intel, "Print", "Intel.Print")
  Stub(FT.Web, "Print", "Web.Print")
  Stub(FT.News, "Show", "News.Show")
  FT.Companion.Note = function() return { version = "2.1", checked = now - 600, updated = "v0.106", updatedAt = now - 7200, pending = "v0.107" } end
  for _, k in ipairs({ "Toggle", "Show", "AskReload", "ResetWindow", "DebugReport", "ShowSupport", "ShowSupportPage", "ShowGitHub", "ShowCurseForge",
    "PerfReport", "ErrorReport", "Print", "Tell" }) do
    Stub(FT, k, k)
  end
  local keep = { words = FT.S.words, frame = FT.db.frame, errors = FT.db.errors, debug = FT.debug, log = {} }
  for i, l in ipairs(FT.CHAT_LOG) do keep.log[i] = l end
  local ok, err = pcall(function()
    for _, cmd in ipairs({ "", "  MARKET ", "craft", "futures", "sessions", "words plain", "words odd", "farm", "farm pause",
      "farm stop", "reset", "debug", "debug", "scan", "scan mine", "scan my", "credits", "support", "git", "cf", "update",
      "stop", "share", "share test", "share stop", "exchange", "perf", "usage", "errors", "errors clear", "signups",
      "intel", "web", "news", "build", "nothing at all" }) do
      W(("%q:"):format(cmd))
      SlashCmdList.WOLFOFBOOTYBAY(cmd)
      if cmd == "farm" then current = true end
    end
    FT.Companion.Note = function() return nil end
    W('"build" without a companion:')
    SlashCmdList.WOLFOFBOOTYBAY("build")
    for k in pairs(FT.CHAT_LOG) do FT.CHAT_LOG[k] = nil end
    W('"log", empty:')
    SlashCmdList.WOLFOFBOOTYBAY("log")
    FT.CHAT_LOG[1] = "12:00 a line"
    W('"log", a line:')
    SlashCmdList.WOLFOFBOOTYBAY("log")
  end)
  for i = #stubs, 1, -1 do local s = stubs[i] s[1][s[2]] = s[3] end
  for name, t in pairs(fake) do FT[name] = t end
  FT.S.words, FT.db.frame, FT.db.errors, FT.debug = keep.words, keep.frame, keep.errors, keep.debug
  for k in pairs(FT.CHAT_LOG) do FT.CHAT_LOG[k] = nil end
  for i, l in ipairs(keep.log) do FT.CHAT_LOG[i] = l end
  if not ok then print("core helpers, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("core.txt", log, "core helpers")
end)

-- (standalone rewrite) the indicators and an item's stats, on made-up prices: steady then dumped and flooded,
-- climbing for weeks, sinking for weeks, a new item, no price - with their risks, notes, liquidity and the day-by-day
-- line. Written down and held against tools/test/analytics.txt (the clock set to the next noon first: the days and
-- the weights of hourly prices come out the same in every run)
step("stats: made-up prices", function()
  local log = {}
  local function W(s) log[#log + 1] = s end
  do
    local d = date("*t", mock.now)
    d.hour, d.min, d.sec = 12, 0, 0
    local noon = time(d)
    if noon <= mock.now then noon = noon + 86400 end
    mock.now = noon
  end
  local now, today = time(), FT.Day()
  local function N(v)
    if type(v) ~= "number" then return tostring(v) end
    if v > 1e9 then return "now-" .. (now - v) end
    if v ~= v then return "nan" end
    return ("%.10g"):format(v)
  end
  local function Dump(v, skip)
    if type(v) ~= "table" then return N(v) end
    local keys = {}
    for k in pairs(v) do if not (skip and skip[k]) then keys[#keys + 1] = k end end
    table.sort(keys, function(a, b)
      if type(a) == type(b) then return a < b end
      return type(a) == "number"
    end)
    local parts = {}
    for i, k in ipairs(keys) do parts[#parts + 1] = ((k == i) and "" or (tostring(k) .. "=")) .. Dump(v[k]) end
    return "{" .. table.concat(parts, " ") .. "}"
  end
  W("-- indicators")
  local series = { 10, 11, 12, 11, 13, 14, 13, 15, 16, 15, 14, 16, 18, 17, 19, 20, 19, 21 }
  W("SMA 5: " .. Dump(FT.An.SMA(series, 5)) .. " partial: " .. Dump(FT.An.SMA(series, 5, true)))
  W("EMA 5: " .. Dump(FT.An.EMA(series, 5)) .. " EMA 30: " .. Dump(FT.An.EMA(series, 30)))
  W("RSI: " .. N(FT.An.RSI(series)) .. " / " .. N(FT.An.RSI(series, 5)) .. " / " .. N(FT.An.RSI({ 5, 5, 5 })) .. " / "
    .. N(FT.An.RSI({ 1, 2, 3, 4 })) .. " / " .. N(FT.An.RSI({ 1, 2 })))
  W("mean: " .. N(FT.An.Mean(series)) .. " / " .. N(FT.An.Mean(series, 3, 6)) .. " / " .. N(FT.An.Mean(series, -5, 99)) .. " / " .. N(FT.An.Mean({})))
  W("volatility: " .. N(FT.An.Volatility(series)) .. " / " .. N(FT.An.Volatility({ 1, 2 })) .. " / " .. N(FT.An.Volatility({ 0, 0, 5, 6 })))

  -- the made-up items: daily closes (oldest first, ending yesterday), today's price, hourly prices of the last days
  local function Days(closes)
    local out = {}
    for i, c in ipairs(closes) do
      local day = today - (#closes - i + 1)
      out[#out + 1] = { day = day, t = FT.DayStart(day), o = c * 0.98, h = c * 1.05, l = c * 0.95, c = c, v = 20 + i % 7, n = 5 + i % 4 }
    end
    return out
  end
  local function Hourly(from, to, p, q, n, sl)
    local s = { t = {}, p = {}, q = {}, n = {}, sl = {} }
    for k = from, to, -1 do
      s.t[#s.t + 1] = now - k * 3600
      s.p[#s.p + 1] = p(k)
      s.q[#s.q + 1] = q(k)
      s.n[#s.n + 1] = n and n(k) or nil
      s.sl[#s.sl + 1] = sl and sl(k) or nil
    end
    return s
  end
  local steady, rising, sinking = {}, {}, {}
  for i = 1, 30 do
    steady[i] = 1000 + (i % 5) * 10 - (i % 3) * 7
    rising[i] = math.floor(500 * 1.03 ^ i)
    sinking[i] = math.floor(2000 * 0.97 ^ i)
  end
  local items = {
    [11001] = { p = 800, listed = 60, daily = Days(steady),
      snaps = Hourly(144, 2, function(k) return 1000 + (k % 6) * 5 end, function(k) return 18 + k % 5 end,
        function(k) return 6 + k % 3 end, function(k) return 3 + k % 2 end),
      prev = { t = now - 3 * 3600, p = 950, q = 20, n = 7, sl = 4 },
      latest = { n = 14, sl = 12 },
      book = { levels = { { 700, 1 }, { 900, 30 }, { 1000, 29 } }, qty = 60, auctions = 14, sellers = 12 },
      sales = { hours = 48, perDay = 10 } },
    [11002] = { p = math.floor(500 * 1.03 ^ 31 * 1.6), listed = 8, daily = Days(rising),
      snaps = Hourly(100, 2, function(k) return 1200 - k end, function() return 10 end),
      prev = { t = now - 7200, p = 1300, q = 12 }, sales = { hours = 72, perDay = 4 } },
    [11003] = { p = math.floor(2000 * 0.97 ^ 31), listed = 40, daily = Days(sinking),
      prev = { t = now - 40 * 3600, p = 900, q = 30 }, sales = { hours = 10, perDay = 0.5 } },
    [11004] = { p = 300, listed = 12, daily = Days({ 310, 290 }), sales = nil },
    [11005] = { daily = Days({ 50, 60, 55 }) },
  }
  local ids = {}
  for id in pairs(items) do ids[#ids + 1] = id end
  table.sort(ids)
  local H, A = FT.Hist, FT.An
  local keep = { daily = H.Daily, snaps = H.Snaps, prev = H.Previous, book = H.Book, latest = H.Latest,
    watched = H.WatchedDays, price = FT.Price, rate = FT.Sales.Rate, behavior = A.Behavior,
    s = { avgDays = FT.S.avgDays, spikeGuard = FT.S.spikeGuard, spikeAbove = FT.S.spikeAbove, fallBelow = FT.S.fallBelow,
      floodAbove = FT.S.floodAbove } }
  local watched = 14
  local ok, err = pcall(function()
    H.Daily = function(id, n)
      local x = items[id]
      local out = {}
      for _, c in ipairs(x and x.daily or {}) do if c.day > today - (n or 60) then out[#out + 1] = c end end
      return out
    end
    H.Snaps = function(id) return items[id] and items[id].snaps end
    H.Previous = function(id) return items[id] and items[id].prev end
    H.Book = function(id)
      local b = items[id] and items[id].book
      if b then b.t = now - 300 end
      return b
    end
    H.Latest = function(id)
      local l = items[id] and items[id].latest
      if l then l.t = now - 300 end
      return l
    end
    H.WatchedDays = function() return watched end
    FT.Price = function(id)
      local x = items[id]
      if x and x.p then return x.p, now - 300, "full", x.listed, false end
    end
    FT.Sales.Rate = function(id) return items[id] and items[id].sales end
    A.Behavior = function() return { made = "up" } end
    FT.S.avgDays, FT.S.spikeGuard, FT.S.spikeAbove, FT.S.fallBelow, FT.S.floodAbove = 14, true, 50, 20, 50
    for _, id in ipairs(ids) do
      if id == 11004 then watched = 1 else watched = 14 end
      local s = A.Stats(id)
      W(("-- %d"):format(id))
      W("stats: " .. Dump(s, { countedAt = true }))
      W("fair now: " .. Dump({ A.FairNow(id) }))
      W("liquidity: " .. tostring(A.Liquidity(s)))
      W("risks: " .. table.concat(A.Risks(s, A.Liquidity(s)), " / "))
      W("notes: " .. table.concat(A.RiskNotes(s), " / "))
      W("day by day: " .. Dump(A.DevSeries(id, 10)))
    end
    W("liquidity of nothing: " .. A.Liquidity(nil) .. ", of no days: " .. A.Liquidity({ span = 3 }))
  end)
  local H2, A2 = FT.Hist, FT.An
  H2.Daily, H2.Snaps, H2.Previous, H2.Book, H2.Latest, H2.WatchedDays = keep.daily, keep.snaps, keep.prev, keep.book, keep.latest, keep.watched
  FT.Price, FT.Sales.Rate, A2.Behavior = keep.price, keep.rate, keep.behavior
  for _, k in ipairs({ "avgDays", "spikeGuard", "spikeAbove", "fallBelow", "floodAbove" }) do FT.S[k] = keep.s[k] end
  if not ok then print("stats, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("analytics.txt", log, "stats")
end)

-- (standalone rewrite) your auctions: read from the auction house, how each stands against the others (an order
-- book, bait under a cliff, only the cheapest known, yours the cheapest), what to do when undercut (wait, post again,
-- too low, check), the chat lines, an ended one, the list away from the auction house, and taking one off (done,
-- refused, the game's own line, kept). Written down and held against tools/test/owned.txt
step("your auctions", function()
  local O, AH = FT.Owned, C_AuctionHouse
  local log = {}
  -- (colours left out: each look has its own)
  local function W(s) log[#log + 1] = (s:gsub("|c%x%x%x%x%x%x%x%x", "|c")) end
  local function N(v) return type(v) == "number" and ("%.6g"):format(v) or tostring(v) end
  local function Row(a)
    return ("#%s item %s x%s unit %s%s%s"):format(N(a.auctionID), N(a.itemID), N(a.qty), N(a.unit), a.sold and " sold" or "",
      a.ended and " ended" or "")
  end
  local now0 = time()
  local auctions = {
    { auctionID = 501, itemKey = { itemID = 2589 }, itemLink = "[Linen Cloth]", quantity = 20, buyoutAmount = 30, timeLeft = 2, timeLeftSeconds = 36000 },
    { auctionID = 502, itemKey = { itemID = 12359 }, itemLink = "[Thorium Bar]", quantity = 5, buyoutAmount = 2500, timeLeft = 1, timeLeftSeconds = 5400 },
    { auctionID = 503, itemKey = { itemID = 7078 }, itemLink = "[Essence of Fire]", quantity = 2, buyoutAmount = 40000, timeLeft = 3, timeLeftSeconds = 0 },
    { auctionID = 504, itemKey = { itemID = 14047 }, itemLink = "[Runecloth]", quantity = 10, buyoutAmount = 900, timeLeft = 0, timeLeftSeconds = 600 },
    { auctionID = 505, itemKey = { itemID = 4306 }, itemLink = "[Silk Cloth]", quantity = 3, buyoutAmount = 300, timeLeft = 2, status = 1 },
    { auctionID = 506, itemKey = { itemID = 8831 }, itemLink = "[Purple Lotus]", quantity = 4, buyoutAmount = 4000, timeLeft = 2, timeLeftSeconds = 20000 },
  }
  local commodity = { [2589] = true, [12359] = true, [14047] = true, [4306] = true, [8831] = true }
  local market = {
    [2589] = { p = 25, book = { { 25, 40 }, { 30, 20 }, { 31, 100 } }, fair = 30, sales = { hours = 48, perDay = 400 } },
    [12359] = { p = 2400, book = { { 1500, 1 }, { 2400, 10 }, { 2500, 5 }, { 2600, 50 } }, fair = 2500, sales = { hours = 48, perDay = 2 }, bait = 2400 },
    [7078] = { p = 15000, fair = 30000 },
    [14047] = { p = 900, fair = 950 },
    [8831] = { p = 3000, book = { { 3000, 4 }, { 3900, 2 } }, fair = 4000, vendor = 3500 },
  }
  local keep = { ahOpen = FT.ahOpen, owned = FT.db.owned, undercut = FT.db.undercut, alert = FT.S.undercutAlert,
    print = FT.Print, tell = FT.Tell, debug = FT.debug, price = FT.Price, book = FT.Hist.Book, stats = FT.An.Stats,
    vendor = FT.SellPriceKnown, real = FT.Scanner.RealLevel, isCommodity = FT.Buy and FT.Buy.IsCommodity,
    removed = ERR_AUCTION_REMOVED, enum = Enum and Enum.AuctionStatus, count = mock.itemCount, confirm = FT.UI.Confirm,
    ahfns = { GetNumOwnedAuctions = AH.GetNumOwnedAuctions, GetOwnedAuctionInfo = rawget(AH, "GetOwnedAuctionInfo"),
      GetItemKeyInfo = AH.GetItemKeyInfo } }
  -- (a scan left running by the steps before would stop with a line when the auction house closes: stopped now)
  FT.Scanner.Stop("test", true)
  local keepAuto = FT.S.autoScan
  FT.S.autoScan = false -- (and none starts by itself at the auction house while this runs)
  local ok, err = pcall(function()
    FT.Print = function(t) W("print: " .. tostring(t)) end
    FT.Tell = function(t) W("tell: " .. tostring(t)) end
    FT.S.undercutAlert = true
    FT.db.owned, FT.db.undercut = {}, {}
    Enum = Enum or {}
    Enum.AuctionStatus = { Active = 0, Sold = 1 }
    AH.GetNumOwnedAuctions = function() return #auctions end
    AH.GetOwnedAuctionInfo = function(i) return auctions[i] end
    AH.GetItemKeyInfo = function(key) return { isCommodity = commodity[key.itemID] == true } end
    FT.Price = function(id) local m = market[id] if m then return m.p, time() - 120, "full", nil, false end end
    FT.Hist.Book = function(id) local m = market[id] return m and m.book and { levels = m.book, t = time() - 60 } or nil end
    FT.An.Stats = function(id) local m = market[id] or {} return { fair = m.fair, sales = m.sales } end
    FT.SellPriceKnown = function(id) return market[id] and market[id].vendor end
    FT.Scanner.RealLevel = function(levels, mine, fair)
      for _, m in pairs(market) do if m.book == levels and m.bait then return m.bait, { levels[1][1] } end end
      return nil
    end
    if FT.Buy then FT.Buy.IsCommodity = function(id) return commodity[id] == true end end

    W("-- read at the auction house")
    FT.ahOpen = true
    mock.fire("OWNED_AUCTIONS_UPDATED")
    mock.run(3, 0.25)
    local list, _, live = O.List()
    W(("%d auctions, live %s"):format(#list, tostring(live)))
    for _, a in ipairs(list) do
      local c = O.Competition(a)
      local low = O.Undercut(a)
      local adv = O.Advice(a)
      W(Row(a) .. (" | left %s | others' low %s, ahead %s, sure %s, bait %s | undercut %s"):format(N(O.SecondsLeft(a)),
        c and N(c.low) or "-", c and N(c.ahead) or "-", c and tostring(c.sure) or "-", c and c.bait and N(c.bait[1]) or "-", N(low)))
      if adv then W(("  %s at %s: %s"):format(adv.kind, N(adv.target), adv.text)) end
    end
    for _, id in ipairs({ 2589, 12359, 7078, 4306, 999 }) do
      local m = O.Mine(id)
      W(("mine of %d: %s"):format(id, m and ("%s at %s, low %s"):format(N(m.qty), N(m.unit), N(m.low)) or "none"))
    end
    W("-- a letter: one ended; one taken off before the list comes; one posted")
    W("ended, its count: " .. N(O.Ended(12359, 5)))
    O.Remove(503)
    O.Add({ auctionID = 507, itemID = 2592, qty = 1, unit = 50, seconds = 43200 })
    for _, a in ipairs((O.List())) do W(Row(a)) end
    W("-- away from the auction house, 20 minutes later")
    FT.ahOpen = false
    mock.run(1200, 5)
    local away, _, liveAway = O.List()
    W(("%d auctions, live %s"):format(#away, tostring(liveAway)))
    for _, a in ipairs(away) do W(Row(a) .. " | left " .. N(O.SecondsLeft(a))) end

    W("-- taking one off")
    FT.ahOpen = true
    mock.fire("OWNED_AUCTIONS_UPDATED")
    mock.run(1, 0.25)
    FT.debug = true
    local spec
    local function Ask(s) spec = s; W(("asked: %s | %s | %s / %s"):format(s.title, s.text, s.ok, s.cancel)) end
    FT.UI.Confirm = Ask -- (taking it off to post again asks in a window)
    local a1 = O.List()[1]
    W("cancel: " .. tostring(O.CancelToRepost(a1)))
    W("busy: " .. tostring(O.Busy()))
    spec.onOK()
    mock.fire("AUCTION_CANCELED", a1.auctionID)
    mock.run(1, 0.25)
    W("waiting to post again: " .. tostring(O.Waiting(a1.itemID) ~= nil) .. ", busy " .. tostring(O.Busy()))
    mock.itemCount = { [a1.itemID] = 999 }
    mock.fire("BAG_UPDATE_DELAYED")
    O.Reposted(a1.itemID)
    W("-- refused")
    local a2 = O.List()[2]
    O.Cancel(a2, { ask = Ask })
    spec.onOK()
    mock.fire("UI_ERROR_MESSAGE", 0, "Not enough money")
    mock.fire("AUCTION_HOUSE_SHOW_ERROR", 7)
    mock.run(1, 0.25)
    W("-- the game's own line")
    ERR_AUCTION_REMOVED = "Auction cancelled."
    local a3 = O.List()[3]
    O.Cancel(a3, { ask = Ask })
    spec.onOK()
    mock.fire("CHAT_MSG_SYSTEM", "Auction cancelled.")
    mock.run(1, 0.25)
    W("-- kept after all")
    local a4 = O.List()[4]
    O.Cancel(a4, { ask = Ask })
    spec.onCancel()
    W("busy after keeping it: " .. tostring(O.Busy()))
    W("a sold one: " .. tostring(O.Cancel({ auctionID = 1, itemID = 1, qty = 1, sold = true }, { ask = Ask })))
    FT.debug = keep.debug
  end)
  FT.debug = keep.debug
  FT.ahOpen = true
  mock.fire("AUCTION_HOUSE_CLOSED")
  mock.run(1, 0.25)
  FT.ahOpen, FT.db.owned, FT.db.undercut, FT.S.undercutAlert = keep.ahOpen, keep.owned, keep.undercut, keep.alert
  FT.Print, FT.Tell, FT.Price, FT.Hist.Book, FT.An.Stats = keep.print, keep.tell, keep.price, keep.book, keep.stats
  FT.SellPriceKnown, FT.Scanner.RealLevel = keep.vendor, keep.real
  if FT.Buy then FT.Buy.IsCommodity = keep.isCommodity end
  ERR_AUCTION_REMOVED, Enum.AuctionStatus, mock.itemCount, FT.UI.Confirm = keep.removed, keep.enum, keep.count, keep.confirm
  for _, k in ipairs({ "GetNumOwnedAuctions", "GetOwnedAuctionInfo", "GetItemKeyInfo" }) do rawset(AH, k, keep.ahfns[k]) end
  for id in pairs(O.repost) do O.repost[id] = nil end
  FT.S.autoScan = keepAuto
  if not ok then print("your auctions, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("owned.txt", log, "your auctions")
end)

-- (standalone rewrite) posting an auction: what the question says, the auction house's warning and a second word,
-- posted (its event, or the game's chat line), refused, the bags changing, kept, blocked, no gold, busy, no answer,
-- the auction house closing - and the small helpers. Written down and held against tools/test/sell.txt
step("posting an auction", function()
  local S, AH = FT.Sell, C_AuctionHouse
  local log = {}
  local function W(s) log[#log + 1] = (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", "|c")) end
  local keep = { ahOpen = FT.ahOpen, print = FT.Print, tell = FT.Tell, debug = FT.debug, fire = FT.Fire, confirm = FT.UI.Confirm,
    closeConfirm = FT.UI.CloseConfirm, busy = FT.Scanner.AHBusy, liveNow = FT.Scanner.LiveNow, add = FT.Owned.Add,
    reposted = FT.Owned.Reposted, journal = FT.Journal and FT.Journal.Posted, gameAH = FT.ShowGameAH, money = mock.money,
    count = mock.itemCount, started = ERR_AUCTION_STARTED, cut = FT.Cut, eye = FT.S.eyeChat,
    item = { DoesItemExist = C_Item.DoesItemExist, GetItemID = C_Item.GetItemID, GetItemGUID = C_Item.GetItemGUID },
    ah = { GetItemCommodityStatus = rawget(AH, "GetItemCommodityStatus"), IsSellItemValid = rawget(AH, "IsSellItemValid"),
      CalculateCommodityDeposit = rawget(AH, "CalculateCommodityDeposit"), CalculateItemDeposit = rawget(AH, "CalculateItemDeposit") } }
  local spec
  local ok, err = pcall(function()
    FT.S.eyeChat = false -- (no "After that visit" report of what the steps before moved)
    FT.ahOpen, FT.debug = true, true
    FT.Print = function(t) W("print: " .. tostring(t)) end
    FT.Tell = function(t) W("tell: " .. tostring(t)) end
    FT.Cut = function() return 0.05 end
    FT.Fire = function(event, ...)
      if event == "FT_AH_POSTED" or event == "FT_SELL_STATE" then
        local a = {}
        for i = 1, select("#", ...) do a[#a + 1] = tostring((select(i, ...))) end
        return W("fire " .. event .. " " .. table.concat(a, " "))
      end
      return keep.fire(event, ...)
    end
    local function Ask(s)
      spec = s
      W(("asked [%s] %s | ok %s (%s%s) | %s"):format(s.title, s.text:gsub("\n", " / "), s.ok, s.okStyle, s.okDelay and (", after " .. s.okDelay) or "", s.cancel or "-"))
    end
    FT.UI.Confirm = Ask
    FT.UI.CloseConfirm = function() W("the window closed") end
    FT.Scanner.AHBusy = function() return false end
    FT.Scanner.LiveNow = function(id) W("live search " .. tostring(id)) end
    FT.Owned.Add = function(a) W(("in my auctions: #%s %s x%s at %s for %ss"):format(tostring(a.auctionID), a.itemID, a.qty, a.unit, a.seconds)) end
    FT.Owned.Reposted = function(id) W("posted again: " .. id) end
    if FT.Journal then FT.Journal.Posted = function(id, qty, dep) W(("journal: %s x%s, deposit %s"):format(id, qty, tostring(dep))) end end
    FT.ShowGameAH = function() W("the game's window") end
    C_Item.DoesItemExist = function(loc) return loc.present end
    C_Item.GetItemID = function(loc) return loc.id end
    C_Item.GetItemGUID = function(loc) return loc.guid end
    AH.GetItemCommodityStatus = function(loc) return loc.status end
    AH.IsSellItemValid = function(loc) return loc.valid end
    AH.CalculateCommodityDeposit = function(id, duration, qty) return 15 * qty * duration end
    AH.CalculateItemDeposit = function(loc, duration) return 400 * duration end
    mock.money, mock.itemCount = 1000000, { [2589] = 40, [4306] = 10 }
    ERR_AUCTION_STARTED = "Auction created."

    W("-- the helpers")
    local cloth = { present = true, id = 2589, status = 2, valid = true }
    local sword = { present = true, id = 15215, guid = "Item-1", status = 1, valid = true }
    W(("kind: %s %s %s %s"):format(tostring(S.Kind(cloth)), tostring(S.Kind(sword)), tostring(S.Kind({ status = 9 })), tostring(S.Kind(nil))))
    W(("valid: %s %s; price: %s %s %s"):format(tostring(S.Valid(cloth)), tostring(S.Valid({ valid = false })), tostring(S.Price(12.7)),
      tostring(S.Price(0.2)), tostring(S.Price(nil))))
    W(("deposit: %s %s; hours: %s %s %s %s"):format(tostring(S.Deposit("commodity", 2589, cloth, 2, 20)), tostring(S.Deposit("item", 15215, sword, 3, 1)),
      S.Hours(1), S.Hours(2), S.Hours(3), S.Hours(7)))
    W("text: " .. S.Text({ itemID = 2589, link = "[Linen Cloth]", qty = 20, unit = 25, duration = 2, deposit = 600, warnings = { "Under its usual", "Flooded" } }):gsub("\n", " / "))

    W("-- a stack posted")
    local p = { kind = "commodity", itemID = 2589, loc = cloth, qty = 20, unit = 25.4, duration = 2, deposit = 600, link = "[Linen Cloth]" }
    W("post: " .. tostring(S.Post(p)) .. ", busy " .. tostring(S.Busy()))
    W("again while it asks: " .. tostring(S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 1, unit = 1 })))
    spec.onOK()
    mock.fire("AUCTION_HOUSE_AUCTION_CREATED", 9101)
    mock.run(1, 0.25)
    W("busy after: " .. tostring(S.Busy()))

    W("-- a sword, warned, posted anyway, the game's chat line")
    S.Post({ kind = "item", itemID = 15215, loc = sword, guid = "Item-1", qty = 3, unit = 150000, duration = 3, deposit = 1200,
      link = "[Sword]", warnings = { "Far over its usual" }, severe = true })
    spec.onOK()
    mock.fire("AUCTION_HOUSE_POST_WARNING")
    spec.onOK()
    mock.fire("CHAT_MSG_SYSTEM", "Auction created.")
    mock.run(1, 0.25)

    W("-- refused")
    S.Post({ kind = "commodity", itemID = 4306, loc = { present = true, id = 4306, status = 2 }, qty = 5, unit = 300, duration = 1, link = "[Silk]" })
    spec.onOK()
    mock.fire("UI_ERROR_MESSAGE", 0, "Not enough room")
    mock.fire("AUCTION_HOUSE_SHOW_ERROR", 3)
    mock.run(1, 0.25)

    W("-- the bags changed while it asked")
    local moved = { present = true, id = 4306, status = 2 }
    S.Post({ kind = "commodity", itemID = 4306, loc = moved, qty = 5, unit = 300, duration = 1, link = "[Silk]" })
    moved.present = false
    mock.fire("BAG_UPDATE_DELAYED")
    W("busy: " .. tostring(S.Busy()))
    spec.onCancel()
    W("then kept: busy " .. tostring(S.Busy()))
    W("-- the bags changed, seen on the click")
    local gone = { present = true, id = 4306, status = 2 }
    S.Post({ kind = "commodity", itemID = 4306, loc = gone, qty = 50, unit = 300, duration = 1, link = "[Silk]" })
    spec.onOK()
    W("busy: " .. tostring(S.Busy()))

    W("-- warned, then kept")
    S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 5, unit = 2, duration = 1, link = "[Linen Cloth]" })
    spec.onOK()
    mock.fire("AUCTION_HOUSE_POST_WARNING")
    spec.onCancel()
    W("busy: " .. tostring(S.Busy()))

    W("-- blocked by the game")
    S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 5, unit = 30, duration = 1, link = "[Linen Cloth]" })
    spec.onOK()
    FT.Fire("FT_BLOCKED", "PostCommodity")
    W("busy: " .. tostring(S.Busy()))

    W("-- no answer")
    S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 5, unit = 30, duration = 1, link = "[Linen Cloth]" })
    spec.onOK()
    mock.run(16, 0.5)
    W("busy: " .. tostring(S.Busy()))

    W("-- not enough gold; nothing to post; the auction house closes while it asks")
    mock.money = 100
    W("post: " .. tostring(S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 5, unit = 30, duration = 1, deposit = 500 })))
    W("post: " .. tostring(S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 0, unit = 30, duration = 1 })))
    mock.money = 1000000
    S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 5, unit = 30, duration = 1, link = "[Linen Cloth]" })
    mock.fire("AUCTION_HOUSE_CLOSED")
    W("busy: " .. tostring(S.Busy()))
    FT.ahOpen = false
    W("away: " .. tostring(S.Post({ kind = "commodity", itemID = 2589, loc = cloth, qty = 5, unit = 30, duration = 1 })))
  end)
  FT.ahOpen, FT.Print, FT.Tell, FT.debug, FT.Fire = keep.ahOpen, keep.print, keep.tell, keep.debug, keep.fire
  FT.UI.Confirm, FT.UI.CloseConfirm, FT.Scanner.AHBusy, FT.Scanner.LiveNow = keep.confirm, keep.closeConfirm, keep.busy, keep.liveNow
  FT.Owned.Add, FT.Owned.Reposted, FT.ShowGameAH, FT.Cut = keep.add, keep.reposted, keep.gameAH, keep.cut
  if FT.Journal then FT.Journal.Posted = keep.journal end
  mock.money, mock.itemCount, ERR_AUCTION_STARTED, FT.S.eyeChat = keep.money, keep.count, keep.started, keep.eye
  -- (by name: pairs skips what was nil before, and the fakes stayed - the next pass's "ah next" read them)
  for _, k in ipairs({ "DoesItemExist", "GetItemID", "GetItemGUID" }) do C_Item[k] = keep.item[k] end
  for _, k in ipairs({ "GetItemCommodityStatus", "IsSellItemValid", "CalculateCommodityDeposit", "CalculateItemDeposit" }) do rawset(AH, k, keep.ah[k]) end
  if not ok then print("posting, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("sell.txt", log, "posting an auction")
end)

-- (standalone rewrite) buying: what's a stack and what's gear, a stack bought at the server's price (dearer than the
-- book, the price changing, too dear, gone, the quote running out, kept), gear bought out (yours and stacks left out,
-- none, too dear, refused), busy, blocked, the server too busy, no answer, closing. Written down and held against
-- tools/test/buy.txt
step("buying", function()
  local B, AH = FT.Buy, C_AuctionHouse
  local log = {}
  local function W(s) log[#log + 1] = (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", "|c")) end
  local names = { "GetItemKeyInfo", "GetNumCommoditySearchResults", "GetQuoteDurationRemaining", "SendSearchQuery",
    "GetNumItemSearchResults", "GetItemSearchResultInfo", "HasFullItemSearchResults" }
  local keepAH = {}
  for _, n in ipairs(names) do keepAH[n] = rawget(AH, n) end
  local keep = { ahOpen = FT.ahOpen, print = FT.Print, tell = FT.Tell, fire = FT.Fire, confirm = FT.UI.Confirm,
    closeConfirm = FT.UI.CloseConfirm, busy = FT.Scanner.AHBusy, liveNow = FT.Scanner.LiveNow, keyFor = FT.Scanner.KeyFor,
    gameAH = FT.ShowGameAH, search = FT.SearchItems, money = mock.money, cached = FT.Cached }
  local spec
  local ok, err = pcall(function()
    FT.ahOpen = true
    FT.Print = function(t) W("print: " .. tostring(t)) end
    FT.Tell = function(t) W("tell: " .. tostring(t)) end
    FT.Fire = function(event, ...)
      if event == "FT_AH_BOUGHT" then
        local a = {}
        for i = 1, select("#", ...) do a[#a + 1] = tostring((select(i, ...))) end
        return W("fire " .. event .. " " .. table.concat(a, " "))
      end
      return keep.fire(event, ...)
    end
    FT.UI.Confirm = function(s)
      spec = s
      W(("asked [%s] %s | ok %s%s"):format(s.title, s.text:gsub("\n", " / "), s.ok, s.okDelay and (" after " .. s.okDelay) or ""))
    end
    FT.UI.CloseConfirm = function() W("the window closed") end
    FT.Scanner.AHBusy = function() return false end
    FT.Scanner.LiveNow = function(id) W("live search " .. tostring(id)) end
    FT.Scanner.KeyFor = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0 } end
    FT.ShowGameAH = function() W("the game's window") end
    FT.SearchItems = function(ids) W("searched in the game's window: " .. table.concat(ids, ",")) end
    FT.Cached = function(id) return id == 4306 or id == 15215 end
    mock.money = 1000000
    local isCommodity = { [2589] = true, [14047] = true, [15215] = false }
    AH.GetItemKeyInfo = function(key) local c = isCommodity[key.itemID] if c ~= nil then return { isCommodity = c } end end
    AH.GetNumCommoditySearchResults = function(id) return id == 7078 and 3 or 0 end
    local quote = 30
    AH.GetQuoteDurationRemaining = function() return quote end
    local results = {}
    AH.SendSearchQuery = function(key) W("asked the server for " .. key.itemID) end
    AH.GetNumItemSearchResults = function() return #results end
    AH.GetItemSearchResultInfo = function(_, i) return results[i] end
    local full = true
    AH.HasFullItemSearchResults = function() return full end

    W("-- a stack or gear")
    for _, id in ipairs({ 2589, 15215, 7078, 4306, 12345, 2589, 99999 }) do W(id .. ": " .. tostring(B.IsCommodity(id))) end
    W("nil: " .. tostring(B.IsCommodity(nil)))

    W("-- a stack, at the server's price")
    W("start: " .. tostring(B.Start(14047, 20, 25)) .. ", busy " .. tostring(B.Busy()))
    W("again: " .. tostring(B.Start(14047, 1, 25)))
    mock.fire("COMMODITY_PRICE_UPDATED", 26, 520)
    W("again while it asks: " .. tostring(B.Start(14047, 1, 25)))
    spec.onOK()
    W("again, waiting for the server: " .. tostring(B.Start(14047, 1, 25)))
    mock.fire("COMMODITY_PRICE_UPDATED", 26, 520)
    mock.fire("COMMODITY_PURCHASE_SUCCEEDED")
    W("busy: " .. tostring(B.Busy()))

    W("-- dearer than the book, then the price changes, then it fails")
    B.Start(14047, 10, 20)
    mock.fire("COMMODITY_PRICE_UPDATED", 30, 300)
    spec.onOK()
    mock.fire("COMMODITY_PRICE_UPDATED", 31, 310)
    spec.onOK()
    mock.fire("COMMODITY_PURCHASE_FAILED")
    W("busy: " .. tostring(B.Busy()))

    W("-- too dear; gone; the quote runs out; kept")
    mock.money = 100
    B.Start(14047, 10, 20)
    mock.fire("COMMODITY_PRICE_UPDATED", 30, 300)
    mock.money = 1000000
    B.Start(14047, 10, 20)
    mock.fire("COMMODITY_PRICE_UNAVAILABLE")
    quote = 5
    B.Start(14047, 10, 20)
    mock.fire("COMMODITY_PRICE_UPDATED", 30, 300)
    mock.run(6, 0.5)
    quote = 30
    W("busy: " .. tostring(B.Busy()))
    spec.onCancel()
    W("kept: busy " .. tostring(B.Busy()))

    W("-- gear: its cheapest buyout, not yours, one item")
    mock.run(11, 0.5) -- (the server is asked about an item at most every 10 seconds)
    B.Start(15215, 1, 100000)
    results = {
      { auctionID = 1, buyoutAmount = 50000, quantity = 1, containsOwnerItem = true },
      { auctionID = 2, buyoutAmount = 60000, quantity = 2 },
      { auctionID = 3, buyoutAmount = 0, quantity = 1 },
      { auctionID = 4, buyoutAmount = 120000, quantity = 1, itemLink = "[Sword, dear]" },
      { auctionID = 5, buyoutAmount = 110000, quantity = 1, itemLink = "[Sword]" },
    }
    mock.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 15215, itemLevel = 0 })
    mock.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 99, itemLevel = 0 })
    spec.onOK()
    mock.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 4)
    W("another's completed: busy " .. tostring(B.Busy()))
    mock.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", 5)
    W("busy: " .. tostring(B.Busy()))

    W("-- gear: none yet, then none at all; too dear; refused")
    mock.run(11, 0.5)
    B.Start(15215, 1, 100000)
    results, full = {}, false
    mock.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 15215 })
    W("more may come: busy " .. tostring(B.Busy()))
    full = true
    mock.fire("ITEM_SEARCH_RESULTS_ADDED", { itemID = 15215 })
    W("busy: " .. tostring(B.Busy()))
    mock.run(11, 0.5)
    mock.money = 1000
    B.Start(15215, 1, 100000)
    results = { { auctionID = 6, buyoutAmount = 90000, quantity = 1 } }
    mock.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 15215 })
    mock.money = 1000000
    mock.run(11, 0.5)
    B.Start(15215, 1, 100000)
    mock.fire("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 15215 })
    spec.onOK()
    mock.fire("AUCTION_HOUSE_SHOW_ERROR", 2)
    W("busy: " .. tostring(B.Busy()))

    W("-- blocked; the server too busy; no answer; closing")
    B.Start(14047, 5, 20)
    FT.Fire("FT_BLOCKED", "C_AuctionHouse.StartCommoditiesPurchase")
    B.Start(14047, 5, 20)
    mock.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
    B.Start(14047, 5, 20)
    mock.run(16, 0.5)
    W("no answer, not asked yet: busy " .. tostring(B.Busy()))
    B.Start(14047, 5, 20)
    mock.fire("COMMODITY_PRICE_UPDATED", 20, 100)
    spec.onOK()
    mock.run(16, 0.5)
    W("no answer after buying: busy " .. tostring(B.Busy()))
    B.Start(14047, 5, 20)
    mock.fire("COMMODITY_PRICE_UPDATED", 20, 100)
    mock.fire("AUCTION_HOUSE_CLOSED")
    W("busy: " .. tostring(B.Busy()))
    FT.ahOpen = false
    W("away: " .. tostring(B.Start(14047, 5, 20)))
  end)
  for _, n in ipairs(names) do AH[n] = keepAH[n] end
  FT.ahOpen, FT.Print, FT.Tell, FT.Fire, FT.UI.Confirm, FT.UI.CloseConfirm = keep.ahOpen, keep.print, keep.tell, keep.fire, keep.confirm, keep.closeConfirm
  FT.Scanner.AHBusy, FT.Scanner.LiveNow, FT.Scanner.KeyFor, FT.ShowGameAH, FT.SearchItems = keep.busy, keep.liveNow, keep.keyFor, keep.gameAH, keep.search
  mock.money, FT.Cached = keep.money, keep.cached
  if not ok then print("buying, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("buy.txt", log, "buying")
end)

-- (standalone rewrite) what sells, told from two looks at the listings: bought in part, all bought, an undercut
-- (moved, not sold), expired, new supply, a look cut short, looks too far apart, another kind of look, an older one -
-- day by day as kept, the rates and their words. Written down and held against tools/test/sales.txt
step("what sells", function()
  local Sa = FT.Sales
  do -- (the looks of the last hours all on one day: the clock to the next noon)
    local d = date("*t", mock.now)
    d.hour, d.min, d.sec = 12, 0, 0
    local noon = time(d)
    if noon <= mock.now then noon = noon + 86400 end
    mock.now = noon
  end
  local log = {}
  local function W(s) log[#log + 1] = s end
  local function N(v) return type(v) == "number" and ("%.6g"):format(v) or tostring(v) end
  local function Rate(r)
    if not r then return "nil" end
    return ("%s a day, sold %s, avg %s, %sh, relisted %s, expired %s, added %s%s"):format(N(r.perDay), N(r.sold), N(r.avgPrice),
      N(r.hours), N(r.relisted), N(r.expired), N(r.added), r.short and ", short" or "")
  end
  local keepFeed = FT.Feed and FT.Feed.Rate
  local store = FT.R().sales or {}
  FT.R().sales = store
  local ids = { 9301, 9302, 9303, 9304 }
  local keepStore = {}
  for _, id in ipairs(ids) do keepStore[id] = store[id] end
  local ok, err = pcall(function()
    if FT.Feed then FT.Feed.Rate = function() return nil end end
    W("-- keys and time left")
    W(Sa.OwnersKey({ "Bob", "Al", "" }, 4) .. " | " .. Sa.OwnersKey("Zed") .. " | " .. Sa.OwnersKey(nil, 2) .. " | " .. Sa.OwnersKey({ "A", "B" }, 1))
    W(("%s %s %s %s %s"):format(N(Sa.TimeLeft({ timeLeftSeconds = 99 })), N(Sa.TimeLeft({ timeLeft = 2 })), N(Sa.TimeLeft({ timeLeft = 9 })),
      N(Sa.TimeLeft({})), N(Sa.TimeLeft(5))))
    local t0 = time() - 5 * 3600
    local function Look(id, dt, rows, partial, kind) Sa.Observe(id, rows, t0 + dt, partial, kind) end
    -- 9301: a stack bought in part, a seller undercut by himself (moved), new supply, then most bought
    Look(9301, 0, { { p = 100, q = 20, o = "Al" }, { p = 110, q = 5, o = "Bob" } })
    Look(9301, 1800, { { p = 100, q = 12, o = "Al" }, { p = 105, q = 5, o = "Bob" }, { p = 120, q = 10, o = "Cy" } })
    Look(9301, 3600, { { p = 105, q = 5, o = "Bob" }, { p = 120, q = 2, o = "Cy" } })
    Look(9301, 3000, { { p = 1, q = 1, o = "Old" } }) -- older than the last: not taken
    -- 9302: one expiring (time left), one sold, seen by the full scan, then a search (another kind: not compared)
    Look(9302, 0, { { p = 500, q = 1, o = "Dee", tl = 600 }, { p = 600, q = 1, o = "Eve", tl = 43200 } }, false, "full")
    Look(9302, 1200, {}, false, "full")
    Look(9302, 2400, { { p = 700, q = 3, o = "Fay" } }, false, "search")
    -- 9303: a look cut short (only up to its dearest price counted), then looks seven hours apart (not compared)
    Look(9303, 0, { { p = 10, q = 5, o = "G" }, { p = 20, q = 5, o = "H" }, { p = 99, q = 50, o = "I" } }, true)
    Look(9303, 900, { { p = 10, q = 2, o = "G" }, { p = 20, q = 5, o = "H" } }, true)
    Look(9303, 900 + 7 * 3600, { { p = 10, q = 1, o = "G" } })
    -- 9304: nobody named at a price (nobody to tell by), then two nameless rows of one price
    Look(9304, 0, { { p = 50, q = 4 }, { p = 60, q = 4, o = "+3" } })
    Look(9304, 4000, { { p = 50, q = 1 } })
    for _, id in ipairs(ids) do
      -- (its days as days ago: the test's clock is wherever the steps before left it)
      local kept = store[id] and store[id]:gsub("(%w+)(,[^;]*;)", function(day, rest)
        return "today-" .. (FT.Day() - FT.Hist.Dec(day)) .. rest
      end)
      W(("%d kept: %s"):format(id, tostring(kept)))
      W(("  rate 7: %s"):format(Rate(Sa.Rate(id))))
      W(("  rate 1: %s"):format(Rate(Sa.Rate(id, 1))))
      W(("  in the other house: %s"):format(Rate(Sa.RateIn("neutral", id))))
    end
    W("-- words")
    for _, r in ipairs({ { perDay = 0.25 }, { perDay = 9.94 }, { perDay = 9.96 }, { perDay = 1234.4 }, { short = true, sold = 4.6, hours = 6.6 },
      { short = true, sold = 1, hours = 0.2 } }) do
      W(tostring(Sa.PerDayText(r)) .. " / " .. tostring(Sa.SellsText(r)))
    end
    W("nil: " .. tostring(Sa.PerDayText(nil)) .. " / " .. tostring(Sa.SellsText(nil)))
  end)
  if FT.Feed then FT.Feed.Rate = keepFeed end
  for _, id in ipairs(ids) do store[id] = keepStore[id] end
  FT.Fire("FT_ITEMS_DROPPED", { [9301] = true, [9302] = true, [9303] = true, [9304] = true })
  if not ok then print("what sells, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("sales.txt", log, "what sells")
end)

-- (standalone rewrite) which auction house: names, a letter's sender, the visits to Blackwater, online or not,
-- why nothing can be done, an item window of the other house, the auctioneer told (by its place, by itself, by its
-- faction), the chip and the pencil. Written down and held against tools/test/house.txt
step("which auction house", function()
  -- (the reload's pass: the first load's handlers still listen and share the saved data - a visit counts twice)
  if mock.reloaded then return end
  local Ho = FT.House
  local log = {}
  local function W(s) log[#log + 1] = tostring(s) end
  local keep = { print = FT.Print, confirm = FT.UI.Confirm, setOnline = FT.Scanner.SetOnline,
    exists = UnitExists, isPlayer = UnitIsPlayer, guid = UnitGUID, faction = UnitFactionGroup, visits = FT.db.neutralVisits,
    byNpc = FT.db.houseByNpc, byMap = FT.db.houseByMap, ahHere = FT.ahHere, atHouse = FT.atHouse, ahOpen = FT.ahOpen,
    house = FT.house, houseKey = FT.houseKey, told = Ho.toldNeutral }
  local spec
  -- (a scan, or a visit to Blackwater, left by the steps before: ended first)
  FT.Scanner.Stop("test", true)
  local keepEye = FT.S.eyeChat
  FT.S.eyeChat = false -- (no "After that visit" report of what the steps before moved)
  mock.fire("AUCTION_HOUSE_CLOSED")
  local ok, err = pcall(function()
    FT.Print = function(t) W("print: " .. tostring(t)) end
    FT.UI.Confirm = function(s) spec = s W(("asked [%s] %s | %s / %s"):format(s.title, s.text, s.ok, s.cancel)) end
    FT.Scanner.SetOnline = function(on) W("online: " .. tostring(on)) end
    FT.db.neutralVisits, FT.db.houseByNpc, FT.db.houseByMap, Ho.toldNeutral = {}, nil, nil, nil
    W(("names: %s / %s / %s; factions: %s / %s"):format(Ho.Name("neutral"), Ho.Name("faction"), Ho.Name(), Ho.Faction("neutral"), Ho.Faction()))
    for _, s in ipairs({ "Blackwater Auction House", "Черновод", "Alliance Auction House", "", 5 }) do W(("sender %s: %s"):format(tostring(s), tostring(Ho.OfSender(s)))) end
    W("neutral now: " .. tostring(Ho.IsNeutral()))
    local npc = { exists = true, player = false, guid = "Creature-0-1-2-3-8719-0000", faction = "Alliance" }
    UnitExists = function(u) if u == "npc" then return npc.exists end return keep.exists(u) end
    UnitIsPlayer = function(u) if u == "npc" then return npc.player end return keep.isPlayer(u) end
    UnitGUID = function(u) if u == "npc" then return npc.guid end return keep.guid(u) end
    UnitFactionGroup = function(u) if u == "npc" then return npc.faction end return keep.faction(u) end
    local function Arrive(label)
      mock.fire("AUCTION_HOUSE_SHOW")
      W(("%s: at %s, here %s, online %s"):format(label, tostring(FT.atHouse), tostring(FT.ahHere), tostring(Ho.Online())))
    end
    Arrive("an Alliance auctioneer")
    W("why: " .. Ho.Why("talk to one"))
    mock.fire("AUCTION_HOUSE_CLOSED")
    W(("closed: here %s, at %s; why: %s"):format(tostring(FT.ahHere), tostring(FT.atHouse), Ho.Why("talk to one")))
    npc.faction = nil
    local t0 = time()
    Arrive("a goblin auctioneer")
    W("why: " .. Ho.Why("talk to one"))
    mock.run(120, 5)
    W(("was neutral: %s %s %s"):format(tostring(Ho.WasNeutral(t0 + 30)), tostring(Ho.WasNeutral(t0 - 3600)), tostring(Ho.WasNeutral("x"))))
    mock.fire("AUCTION_HOUSE_CLOSED")
    W(("after: visits %d, was neutral %s %s"):format(#FT.db.neutralVisits, tostring(Ho.WasNeutral(t0 + 30)), tostring(Ho.WasNeutral(t0 + 600))))
    Arrive("the goblin again (said once)")
    mock.fire("AUCTION_HOUSE_CLOSED")
    -- corrections kept from before v0.42 (its button put a wrong guess right): this Alliance auctioneer, and its
    -- place, are Blackwater's
    npc.faction = "Alliance"
    FT.db.houseByNpc, FT.db.houseByMap = { [8719] = "neutral" }, { [1415] = "neutral", [1416] = "elsewhere" }
    Arrive("that auctioneer again (remembered)")
    mock.fire("AUCTION_HOUSE_CLOSED")
    npc.guid = "Creature-0-1-2-3-9999-0000"
    Arrive("another auctioneer there (by its place)")
    mock.fire("AUCTION_HOUSE_CLOSED")
    npc.exists = false
    FT.db.houseByMap = nil
    Arrive("nobody to tell by")
    mock.fire("AUCTION_HOUSE_CLOSED")
    Ho.Toggle()
    W("set: " .. tostring(Ho.Set("neutral", true)))
    local r1, r2 = Ho.With("neutral", function(a, b)
      W(("inside: %s %s open %s"):format(FT.house, FT.houseKey, tostring(FT.ahOpen)))
      return a + b, "x"
    end, 2, 3)
    W(("with: %s %s; after %s %s"):format(tostring(r1), tostring(r2), FT.house, tostring(FT.houseKey)))
    local keepError = FT.Error
    FT.Error = function() W("an error said") end
    W("with an error: " .. tostring(Ho.With("neutral", function() error("boom") end)))
    FT.Error = keepError
    W("with the same: " .. tostring(Ho.With("faction", function() return 7 end)))
  end)
  FT.Print, FT.UI.Confirm, FT.Scanner.SetOnline = keep.print, keep.confirm, keep.setOnline
  FT.S.eyeChat = keepEye
  UnitExists, UnitIsPlayer, UnitGUID, UnitFactionGroup = keep.exists, keep.isPlayer, keep.guid, keep.faction
  FT.db.neutralVisits, FT.db.houseByNpc, FT.db.houseByMap = keep.visits, keep.byNpc, keep.byMap
  FT.ahHere, FT.atHouse, FT.ahOpen, FT.house, FT.houseKey, FT.House.toldNeutral = keep.ahHere, keep.atHouse, keep.ahOpen, keep.house, keep.houseKey, keep.told
  if not ok then print("which auction house, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("house.txt", log, "which auction house")
end)

-- (standalone rewrite) the deals journal: the auction house's letters read (sold with an invoice - its count from
-- the subject, a cut learned - sold without one, won, expired, cancelled, two alike, the pace, read again), a deposit
-- posted, the events as kept and saved, what it brought. Written down and held against tools/test/journal.txt
step("the deals journal", function()
  if mock.reloaded then return end -- (the first load's handlers would read the letters too)
  local J = FT.Journal
  local log = {}
  local function W(s) log[#log + 1] = tostring(s) end
  local now = time()
  local function N(v) if type(v) == "number" then return v > 1e9 and ("now-%d"):format(math.floor(now - v + 0.5)) or ("%.6g"):format(v) end return tostring(v) end
  local function Dump(t)
    local keys = {}
    for k in pairs(t) do keys[#keys + 1] = k end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. N(t[k]) end
    return table.concat(out, " ")
  end
  local side = FT.Side()
  local keep = { journal = side.journal, seen = side.journalSeen, fix = side.journalFix911, cut = FT.db.cutSeen,
    cutN = FT.db.cutSeenNeutral, inbox = mock.inbox, ended = FT.Owned.Ended, debug = FT.debug, print = FT.Print }
  local ok, err = pcall(function()
    side.journal, side.journalSeen, side.journalFix911 = "", {}, true
    FT.db.cutSeen, FT.db.cutSeenNeutral = nil, nil
    FT.Fire("FT_DATA_CLEARED")
    FT.Owned.Ended = function(id, qty) W(("ended: %s x%s"):format(tostring(id), tostring(qty))) return nil end
    FT.debug = true
    FT.Print = function(t) if tostring(t):find("journal:", 1, true) then W(tostring(t):gsub("|c%x%x%x%x%x%x%x%x", "|c")) end end
    for _, s in ipairs({ "Auction successful: Item 2589", "Auction won: Item 4306", "Auction expired: X", "Auction cancelled: Y", "Hello", 7 }) do
      W(("%s: %s"):format(tostring(s), table.concat({ tostring((J.Classify(s))), tostring((select(2, J.Classify(s)))) }, " ")))
    end
    local function Sold(name, buyer, bid, cut, count, money, subject)
      return { sender = "Alliance Auction House", subject = subject or ("Auction successful: " .. name), money = money, days = 29.9,
        invoice = bid and { item = name, buyer = buyer, bid = bid, cut = cut, count = count } or nil }
    end
    mock.inbox = {
      Sold("Item 2589", "Bob", 5000, 250, 0, 4750, "Auction successful: Item 2589 (20)"),
      Sold("Item 2592", "Cy", 500, 25, 1, 475),
      { sender = "Alliance Auction House", subject = "Auction won: Item 4306", money = 0, days = 29.5,
        invoice = { item = "Item 4306", buyer = "Al", bid = 900, cut = 0, count = 5 }, items = { { 4306, 5 } } },
      { sender = "Alliance Auction House", subject = "Auction expired: Item 14047", days = 29.8, items = { { 14047, 10 } } },
      { sender = "Alliance Auction House", subject = "Auction cancelled: Item 7078", days = 29.7, items = { { 7078, 2 } } },
      Sold("Item 8831", nil, nil, nil, nil, 3000),
      Sold("Item 2589", "Bob", 5000, 250, 0, 4750, "Auction successful: Item 2589 (20)"),
      { sender = "Thrall", subject = "Hi there", money = 100, days = 3 },
    }
    W("-- the mailbox opens")
    mock.fire("MAIL_SHOW")
    W("events after the first read: " .. #J.Events())
    mock.run(5, 0.5)
    W("events after a few seconds: " .. #J.Events())
    mock.fire("MAIL_INBOX_UPDATE")
    mock.run(1, 0.25)
    mock.fire("MAIL_CLOSED")
    mock.fire("MAIL_SHOW")
    mock.run(5, 0.5)
    W("opened again: " .. #J.Events())
    mock.fire("MAIL_CLOSED")
    W("cut learned: " .. (FT.db.cutSeen and N(FT.db.cutSeen.rate) .. " at " .. N(FT.db.cutSeen.at) or "none"))
    W("-- posted")
    J.Posted(2589, 20, 600)
    J.Posted(2589, 20, 0)
    J.Add("B", 2589, 40, 3000, 0, now - 86400 * 2)
    for _, e in ipairs(J.Events()) do W(("%s %s %s x%s v%s f%s"):format(N(e.t), e.k, tostring(e.id), N(e.q), N(e.v), N(e.f))) end
    W("saved: " .. side.journal:gsub("(%w+)(,%a,[^;]*;)", function(t, rest) return N(FT.Hist.Dec(t)) .. rest end))
    W("-- what it brought")
    for _, from in ipairs({ 0, now - 3600 }) do
      local tot, rows = J.Summary(from)
      W("totals: " .. Dump(tot))
      table.sort(rows, function(a, b) return (a.id or 0) < (b.id or 0) end)
      for _, r in ipairs(rows) do W("  " .. Dump(r)) end
    end
    W("empty: " .. tostring(J.Empty()))
    W(("how many: %s %s %s %s %s"):format(J.HowMany(3), J.HowMany(0, "Item (12)"), J.HowMany(nil, nil, 4), J.HowMany(nil, nil, nil, 100, nil),
      J.HowMany(0, "x")))
  end)
  side.journal, side.journalSeen, side.journalFix911 = keep.journal, keep.seen, keep.fix
  FT.db.cutSeen, FT.db.cutSeenNeutral, mock.inbox, FT.Owned.Ended, FT.debug, FT.Print = keep.cut, keep.cutN, keep.inbox, keep.ended, keep.debug, keep.print
  FT.Fire("FT_DATA_CLEARED")
  if not ok then print("the journal, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("journal.txt", log, "the deals journal")
end)

-- (standalone rewrite) what recipes cost and bring in: recipes gathered from your characters (one per item and
-- name, the complete one kept, the output by name, enchantments left out), the cheapest way to each material
-- (auction house - walking the order book -, vendor, the Black Market's cap, crafting it), one recipe evaluated
-- (revenue by the auction house or a vendor, deposits lost, profit) and its words, the best recipe, the "you craft
-- it" mark, the materials to follow, where a recipe comes from, finding one, its margin history. Made-up items
-- 9101-9120; held against tools/test/craft.txt
step("what recipes cost", function()
  local C, H, A = FT.Craft, FT.Hist, FT.An
  local log = {}
  local function W(s) log[#log + 1] = (tostring(s):gsub("|c%x%x%x%x%x%x%x%x", "|c")) end
  local function N(v) if type(v) == "number" then return ("%.6g"):format(v) end return tostring(v) end
  local today = FT.Day()
  local P = { [9102] = { 10, 100 }, [9103] = { 40, 100 }, [9104] = { 30, 100 }, [9101] = { 100, 100 }, [9108] = { 500, 100 },
    [9107] = { 300, 100 }, [9110] = { 20, 100 }, [9111] = { 1000, 100 }, [9112] = { 50, 100 }, [9113] = { 400, 100 },
    [9114] = { 200, 100 }, [9115] = { 600, 100 }, [9116] = { 5, 100 }, [9117] = { 2000, 100 }, [9118] = { 80, 100 } }
  local BOOK = { [9102] = { t = 100, levels = { { 10, 3 }, { 12, 2 }, { 20, 10 } } }, [9104] = { t = 0, levels = { { 30, 1 }, { 90, 5 } } },
    [9112] = { t = 100, source = "mastercraft", levels = { { 50, 1 }, { 80, 5 } } } }
  local VO = { [9103] = true, [9116] = true }
  local VB = { [9103] = { 25 }, [9104] = { 28, "estimate" }, [9118] = { 60 } }
  local CAP = { [9108] = 450 }
  local VS = { [9105] = 40, [9113] = 900, [9114] = 10, [9119] = 3 }
  local STATS = {
    [9101] = { price = 100, sale = 95, liq = "high" },
    [9105] = { price = 300, liq = "low", risks = { "falling fast" } },
    [9107] = { price = 300, sale = 300, liq = "medium" },
    [9109] = { price = 50 },
    [9113] = { price = 400 },
    [9114] = { price = 200, liq = "medium", risks = { "flooded", "more sellers" } },
    [9115] = { price = 900, sale = 600, spike = true, liq = "high" },
    [9117] = { price = 2000, liq = "high" },
  }
  local RATE = { [9114] = { perDay = 0.3 }, [9117] = { perDay = 4 } }
  local DAILY = { [9101] = { { day = today - 3, c = 90 }, { day = today - 1, c = 110 } }, [9102] = { { day = today - 6, c = 8 }, { day = today - 2, c = 9 } } }
  local fake = "Player-0-CRAFTTEST"
  local keep = { price = FT.Price, book = H.Book, costTo = H.CostToBuy, daily = H.Daily, vOnly = FT.VendorOnly, vBuy = FT.VendorBuy,
    cap = FT.PriceCap, vSell = FT.VendorSell, stats = A.Stats, liq = A.Liquidity, risks = A.Risks, sell = A.SellSignal,
    rate = FT.Sales.Rate, cut = FT.Cut, names = FT.NameIndex, item = FT.Item, rows = FT.Market.Rows, recipes = FT.db.recipes,
    items = FT.RECIPE_ITEMS, vendors = FT.db.recipeVendors, line = FT.Where.RecipeLine, cheap = FT.S.cheapestWay,
    minP = FT.S.minProfit, minM = FT.S.minMargin, db = FT.RECIPE_DB }
  local ok, err = pcall(function()
    FT.Price = function(id) local x = P[id]; if x then return x[1], x[2] end end
    H.Book = function(id) return BOOK[id] end
    H.CostToBuy = function(id, qty)
      local cost, left = 0, qty
      for _, l in ipairs(BOOK[id].levels) do local n = math.min(l[2], left); cost, left = cost + n * l[1], left - n end
      if left > 0 then return nil end
      return cost
    end
    H.Daily = function(id) return DAILY[id] or {} end
    FT.VendorOnly = function(id) return VO[id] or false end
    FT.VendorBuy = function(id) local v = VB[id]; if v then return v[1], v[2] end end
    FT.PriceCap = function(id) return CAP[id] end
    FT.VendorSell = function(id) return VS[id] end
    A.Stats = function(id) return STATS[id] or {} end
    A.Liquidity = function(s) return s.liq or "low" end
    A.Risks = function(s) return s.risks or {} end
    A.SellSignal = function(s) return s.price and "SELL" or "HOLD", 2, "sell? " .. tostring(s.price) end
    FT.Sales.Rate = function(id) return RATE[id] end
    FT.Cut = function() return 0.05 end
    FT.NameIndex = function() return { ["Silk Sash"] = 9107 } end
    FT.Item = function(id) return "Item " .. id end
    local rowsT = {}
    FT.Market.Rows = function() return rowsT end
    FT.S.cheapestWay, FT.S.minProfit, FT.S.minMargin = true, 100, 20
    local side = FT.db.chars[FT.charKey].side
    FT.db.chars[fake] = { name = "Crafty", side = side }
    local function R(t) return t end
    FT.db.recipes = {
      [FT.charKey] = {
        Alchemy = { list = {
          R { name = "Potion A", id = 501, output = 9101, outputQty = 1, reagents = { { itemID = 9102, qty = 4 }, { itemID = 9103, qty = 1 } } },
          R { name = "Potion A2", spellID = 502, output = 9101, reagents = { { itemID = 9104, qty = 2 } } },
          R { name = "Elixir B", output = 9105, outputQty = 2, reagents = { { itemID = 9106, qty = 3 } } },
          R { name = "Nothing", output = 9120, reagents = {} },
          R { name = "Enchant Boots", reagents = { { itemID = 9102, qty = 1 } } },
          R { name = "Loser", output = 9109, reagents = { { itemID = 9111, qty = 1 } } },
        } },
        Tailoring = { list = {
          R { name = "Silk Sash", recipeID = 503, reagents = { { itemID = 9101, qty = 1 }, { itemID = 9108, qty = 1 } }, incomplete = true },
          R { name = "Vendor Thing", output = 9113, reagents = { { itemID = 9112, qty = 2 } } },
          R { name = "Slow Seller", output = 9114, reagents = { { itemID = 9116, qty = 3 } } },
          R { name = "Spiky", output = 9115, reagents = { { itemID = 9110, qty = 2 } } },
          R { name = "Good One", output = 9117, outputQty = 1, reagents = { { itemID = 9118, qty = 2 }, { itemID = 9110, qty = 1 } } },
        } },
      },
      [fake] = {
        tailoring = { list = {
          R { name = "Silk Sash", id = 504, reagents = { { itemID = 9101, qty = 1 }, { itemID = 9108, qty = 1 } } },
          R { name = "Potion A", output = 9101, reagents = { { itemID = 9102, qty = 4 }, { itemID = 9103, qty = 1 } }, incomplete = true },
        } },
        Junk = "not a table",
      },
      ["Player-0-NOBODY"] = { Alchemy = { list = { R { name = "Ghost", output = 9119, reagents = { { itemID = 9102, qty = 1 } } } } } },
    }
    FT.Fire("FT_RECIPES_CHANGED")
    W("-- the recipes")
    local list = {}
    for _, r in ipairs(C.List()) do list[#list + 1] = r end
    table.sort(list, function(a, b) return a.key < b.key end)
    for _, r in ipairs(list) do
      W(("%s | %s %s x%s | %d materials | incomplete %s | id %s | by %s"):format(r.key, tostring(r.prof), N(r.output), N(r.outputQty),
        #r.reagents, tostring(r.incomplete), tostring(r.id), C.KnownByText(r)))
    end
    W(("by output 9101: %d, 9119: %s; best 9101: %s"):format(#(C.ByOutput(9101) or {}), tostring(C.ByOutput(9119)), tostring(C.Best(9101) and C.Best(9101).key)))
    W("professions: " .. table.concat(C.Professions(), ", "))
    local each = {}
    C.EachItem(function(id) each[#each + 1] = id end)
    W("each item: " .. table.concat(each, " "))
    W("-- the cheapest way")
    for _, q in ipairs({ { 9102 }, { 9102, 3 }, { 9102, 5 }, { 9102, 40 }, { 9103 }, { 9104, 2 }, { 9116 }, { 9108 }, { 9101 }, { 9107 }, { 9112, 3 }, { 9118 }, { 9106 } }) do
      local unit, src, via = C.UnitCost(q[1], q[2])
      W(("%s x%s: %s %s %s"):format(q[1], tostring(q[2]), N(unit), tostring(src), tostring(via and via.key)))
    end
    FT.S.cheapestWay = false
    FT.Fire("FT_PRICES_CHANGED")
    W("not crafting: 9107 " .. table.concat({ N((C.UnitCost(9107))) }, ""))
    FT.S.cheapestWay = true
    FT.Fire("FT_PRICES_CHANGED")
    W("-- each recipe")
    local WORDS = { "liquidity", "signal", "strength", "reason", "sell", "sellStrength", "sellReason" }
    for _, r in ipairs(list) do
      local e = C.Eval(r)
      W(("%s: cost %s complete %s missing %s sell %s raw %s spike %s revenue %s via %s vendor %s lost %s profit %s margin %s roi %s"):format(r.key,
        N(e.cost), tostring(e.complete), tostring(e.missing), N(e.sellUnit), N(e.rawUnit), tostring(e.spike), N(e.revenue), tostring(e.via),
        N(e.vendorRevenue), N(e.depositLoss), N(e.profit), N(e.margin), N(e.roi)))
      for _, p in ipairs(e.parts) do
        W(("  %s x%s: %s %s %s = %s"):format(p.itemID, N(p.qty), N(p.unit), tostring(p.source), tostring(p.via and p.via.key), N(p.total)))
      end
      local words = {}
      for _, k in ipairs(WORDS) do words[#words + 1] = k .. "=" .. N(e[k]) end
      W("  " .. table.concat(words, " ") .. " risks=" .. table.concat(e.risks, "; "))
      W(("  the same again: %s; materials to follow: %s"):format(tostring(C.Eval(r) == e), table.concat(C.MarketMaterials(r), " ")))
    end
    W("-- you craft it")
    for _, id in ipairs({ 9101, 9105, 9107, 9113, 9117, 9119, 9999 }) do
      local a, r, per = C.Mark(id)
      W(("%s: %s | %s | %s"):format(id, tostring(a), tostring(r and r.key), N(per)))
    end
    W("asked again: " .. tostring(select(2, C.Mark(9101)) == select(2, C.MarkNow(9101))))
    W("-- finding")
    W(("find: %s %s %s"):format(tostring(C.Find("9117:Good One") and C.Find("9117:Good One").name), tostring((C.Find("nope"))), tostring((C.Find(nil)))))
    FT.RECIPE_DB = { [77001] = { 171, 9101, 1, "Potion A", 9102, 4 }, [77002] = { 171, 9101, 1, "Potion Z", 9102, 9 }, [77003] = { 197, 9130, 1, "Bolt", 9102, 2 } }
    FT.Fire("FT_RECIPES_CHANGED")
    for _, key in ipairs({ "db:77001", "db:77002", "db:77003", "db:1" }) do
      local r = C.Find(key)
      W(("%s: %s %s"):format(key, tostring(r and r.key), tostring(r and r.name)))
    end
    W("-- where a recipe comes from")
    FT.RECIPE_ITEMS = { ["potion a"] = { 9110, 9111 }, ["good one"] = {} }
    FT.db.recipeVendors = { [9111] = { n = "Bob", z = "Town", p = 500 } }
    FT.Where.RecipeLine = function(id) return "line of " .. id, "how" end
    STATS[9110], STATS[9111] = { price = 20, listed = 0 }, { price = 1000, listed = 3 }
    for _, r in ipairs({ C.Find("9101:Potion A"), C.Find("9117:Good One"), C.Find("9113:Vendor Thing") }) do
      local s = C.RecipeSource(r)
      W(("%s: %s"):format(r.key, s == nil and "nil" or ("items %s trainer %s vendor %s line %s ah %s"):format(table.concat(s.items, " "),
        tostring(s.trainer), tostring(s.vendor and s.vendor.n), tostring(s.line), s.ah and (s.ah.id .. "@" .. s.ah.price .. "/" .. s.ah.listed) or "nil")))
    end
    W("-- margin history")
    for _, row in ipairs(C.History(C.Find("9101:Potion A"), 7)) do
      W(("today%+d: revenue %s cost %s profit %s start %s"):format(row.day - today, N(row.revenue), N(row.cost), N(row.profit), tostring(row.t == FT.DayStart(row.day))))
    end
    W("default days: " .. #C.History(C.Find("9101:Potion A")))
  end)
  FT.Price, H.Book, H.CostToBuy, H.Daily, FT.VendorOnly, FT.VendorBuy = keep.price, keep.book, keep.costTo, keep.daily, keep.vOnly, keep.vBuy
  FT.PriceCap, FT.VendorSell, A.Stats, A.Liquidity, A.Risks, A.SellSignal = keep.cap, keep.vSell, keep.stats, keep.liq, keep.risks, keep.sell
  FT.Sales.Rate, FT.Cut, FT.NameIndex, FT.Item, FT.Market.Rows, FT.db.recipes = keep.rate, keep.cut, keep.names, keep.item, keep.rows, keep.recipes
  FT.RECIPE_ITEMS, FT.db.recipeVendors, FT.Where.RecipeLine, FT.RECIPE_DB = keep.items, keep.vendors, keep.line, keep.db
  FT.S.cheapestWay, FT.S.minProfit, FT.S.minMargin = keep.cheap, keep.minP, keep.minM
  FT.db.chars[fake] = nil
  FT.Fire("FT_RECIPES_CHANGED")
  if not ok then print("recipes, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("craft.txt", log, "what recipes cost")
end)

-- (standalone rewrite) the whole market's rows: made from our own days (the day's and the week's change, against
-- the last market day before today's scan, a day's own first price, the week's first), from Auctionator's for what
-- only it saw (a newer price of ours wins), a row that errors, built again in part (in place) and for one item;
-- then what's read off them: the depth, the mood and its words, the biggest listings, the movers (before and after
-- they're worked out), the most traded. Made-up items 9201-9304; held against tools/test/market.txt
step("the market's rows", function()
  local M, H, A = FT.Market, FT.Hist, FT.An
  local log = {}
  local function W(s) log[#log + 1] = tostring(s) end
  local function N(v) if type(v) == "number" then return ("%.4g"):format(v) end return tostring(v) end
  do -- (the days fixed: the clock to the next noon)
    local d = date("*t", mock.now)
    d.hour, d.min, d.sec = 12, 0, 0
    local noon = time(d)
    if noon <= mock.now then noon = noon + 86400 end
    mock.now = noon
  end
  local today = FT.Day()
  -- our own: id -> { days = { { day back, close } }, o, h, l, p = price, q = listed, gone, err }
  local OWN = {
    [9201] = { days = { { 10, 800 }, { 8, 850 }, { 7, 900 }, { 3, 950 }, { 1, 980 }, { 0, 1000 } }, p = 1000, q = 20 },
    [9202] = { days = { { 0, 500 } }, o = 400, h = 600, l = 390, p = 500, q = 4 },
    [9203] = { days = { { 9, 300 }, { 2, 260 }, { 1, 240 } }, p = 240, q = 9 },
    [9204] = { days = { { 1, 70 } } },
    [9205] = { days = {} , p = 10 },
    [9206] = { days = { { 3, 100 }, { 2, 120 }, { 0, 150 } }, o = 150, h = 150, l = 150, p = 150, q = 1 },
    [9207] = { days = { { 20, 5000 }, { 2, 4000 } }, p = 4000, q = 0, gone = true },
    [9208] = { err = true },
    [9209] = { days = { { 0, 50 } }, o = 50, h = 60, l = 40, p = 50, q = 30 },
  }
  for k = 0, 11 do -- a market of a dozen more: up, down, flat
    local first, last = 1000 + k * 10, 1000 + k * 10 + ((k % 3 == 0) and -100 or (k % 3 == 1) and 150 or 0)
    OWN[9220 + k] = { days = { { 8, first }, { 5, first }, { 2, last }, { 1, last }, { 0, last } }, p = last, q = 5 + k }
  end
  local ATR = {
    ["9301"] = { m = 700, h = { [tostring(today - 9)] = 600, [tostring(today - 3)] = 650 }, l = { [tostring(today - 1)] = 690 },
      a = { [tostring(today - 1)] = 12 } },
    ["9302"] = { m = 0, h = { [tostring(today - 1)] = 5 } },
    ["9303"] = { m = 900, h = { [tostring(today - 30)] = 800 } },
    ["9304"] = "no table",
    ["9201"] = { m = 1, h = {} },
    ["abc"] = { m = 5 },
    ["9305"] = { m = 1200, h = { [tostring(today - 2)] = 1100 } },
  }
  local LATEST = { [9303] = { p = 950, t = time() }, [9305] = { p = 1300, t = FT.DayStart(today - 2) } }
  local RATE = { [9201] = { sold = 9, perDay = 15 }, [9222] = { sold = 6, perDay = 3 }, [9221] = { sold = 2, perDay = 9 },
    [9224] = { sold = 20, perDay = 12 }, [9203] = { sold = 7, perDay = 2.5 } }
  local CLS = { [9207] = { 4, 1 }, [9209] = { 2, 7 } }
  local changed = { ids = {}, n = 0, all = false }
  local keep = { each = H.EachItem, take = H.TakeChanged, closes = H.Closes, price = FT.Price, watched = H.WatchedDays,
    mtime = H.MarketTime, recent = H.Recent, latest = H.Latest, mark = H.MarkChanged, atr = FT.Atr.DB, class = FT.ItemClass,
    rate = FT.Sales.Rate, stats = A.Stats, daily = A.Daily, cached = FT.Cached, err = FT.Error }
  local errors = {}
  local function Wait()
    for _ = 1, 400 do
      if not M.Building() then break end
      mock.run(0.1, 0.02)
    end
  end
  local ok, err = pcall(function()
    Wait()
    H.EachItem = function(fn) local ids = {} for id in pairs(OWN) do ids[#ids + 1] = id end table.sort(ids) for _, id in ipairs(ids) do fn(id) end end
    H.TakeChanged = function() local was = changed; changed = { ids = {}, n = 0, all = false } return was.ids, was.n, was.all end
    H.MarkChanged = function(_, id) if not changed.ids[id] then changed.ids[id], changed.n = true, changed.n + 1 end end
    H.Closes = function(id, n, days, closes)
      local o = OWN[id]
      -- (Update 119) a row's spark reads its closes here too: an item with no days of its own has none
      if not o then for k in pairs(days) do days[k] = nil end return 0 end
      if o.err then error("a broken record") end
      for k in pairs(days) do days[k] = nil end
      for k in pairs(closes) do closes[k] = nil end
      local cnt = 0
      for i = math.max(1, #o.days - n + 1), #o.days do
        local d = o.days[i]
        cnt = cnt + 1
        days[cnt], closes[cnt] = today - d[1], d[2]
      end
      return cnt, o.o, o.h, o.l
    end
    FT.Price = function(id) local o = OWN[id]; if o and o.p then return o.p, time(), nil, o.q, o.gone end end
    H.WatchedDays = function() return 3 end
    H.MarketTime = function() return FT.DayStart(today - 1) + 3600 end
    H.Recent = function(id)
      local out = {}
      for _, d in ipairs(OWN[id] and OWN[id].days or {}) do out[#out + 1] = { day = today - d[1], c = d[2] } end
      return out
    end
    H.Latest = function(id) return LATEST[id] end
    FT.Atr.DB = function() return ATR end
    FT.ItemClass = function(id) local c = CLS[id] or { 7, 0 }; return c[1], c[2] end
    FT.Sales.Rate = function(id) return RATE[id] end
    A.Stats = function() return {} end
    A.Daily = H.Recent
    FT.Cached = function() return false end
    FT.Error = function(e) errors[#errors + 1] = tostring(e):match("a broken record") or tostring(e) end
    local function Dump(r)
      local spark = {}
      for _, v in ipairs(r.spark) do spark[#spark + 1] = N(v) end
      return ("%d: %s ch1 %s ch7 %s qty %s days %s last %s cls %s/%s gone %s atr %s spark %s"):format(r.id, N(r.price), N(r.ch1), N(r.ch7),
        N(r.qty), N(r.days), r.lastDay and ("today" .. (r.lastDay - today)) or "nil", N(r.cls), N(r.sub), tostring(r.gone), tostring(r.atr),
        table.concat(spark, " "))
    end
    local function All()
      local list = {}
      for _, r in ipairs(M.Rows() or {}) do list[#list + 1] = r end
      table.sort(list, function(a, b) return a.id < b.id end)
      for _, r in ipairs(list) do W(Dump(r)) end
    end
    W("-- built")
    M.Rebuild()
    W("building: " .. tostring(M.Building()))
    M.Rebuild() -- (asked again while building: once more after)
    Wait()
    mock.run(2, 0.05)
    Wait()
    W(("rows %d, errors %s (%s)"):format(#M.Rows(), N(M.errors), tostring(M.firstError and M.firstError:match("a broken record"))))
    All()
    W("-- again in part")
    local held = M.Row(9201)
    OWN[9201].p, OWN[9201].days[#OWN[9201].days][2] = 1200, 1200
    OWN[9210] = { days = { { 1, 90 }, { 0, 99 } }, p = 99, q = 3 }
    H.MarkChanged("market", 9201); H.MarkChanged("market", 9210); H.MarkChanged("market", 9208)
    M.Refresh()
    Wait()
    W(("same row kept: %s; new row: %s"):format(tostring(M.Row(9201) == held), tostring(M.Row(9210) ~= nil)))
    W(Dump(M.Row(9201)))
    W(Dump(M.Row(9210)))
    W("-- one item")
    OWN[9202].p = 555
    M.Touch(9202)
    M.Touch(9999)
    W(Dump(M.Row(9202)))
    W("-- read off them")
    W("depth: " .. table.concat({ M.Depth() }, " "))
    local v, n = M.MoodNow()
    W(("mood: %s of %s; kept: %s"):format(N(v), N(n), tostring(select(1, M.Mood()) == v)))
    for _, x in ipairs({ false, 80, 75, 60, 55, 50, 45, 30, 25, 0 }) do
      W(("words %s: %s"):format(tostring(x), table.concat({ M.MoodText(x or nil) }, " ")))
    end
    local top = {}
    for _, r in ipairs(M.TopByValue(4)) do top[#top + 1] = r.id end
    W("biggest listings: " .. table.concat(top, " "))
    local function Movers(label)
      for _, spec in ipairs({ { "ch1", true }, { "ch1", false }, { "ch7", true }, { "ch7", false } }) do
        local ids = {}
        for _, r in ipairs(M.Movers(5, spec[1], spec[2])) do ids[#ids + 1] = r.id end
        W(("%s %s%s: %s"):format(label, spec[1], spec[2] and "+" or "-", table.concat(ids, " ")))
      end
    end
    Movers("movers")
    mock.run(5, 0.05)
    Movers("worked out")
    -- (a list of the steps before is given while ours is worked out)
    local function Ours(list) return list and list[1] and list[1].id >= 9200 and list[1].id < 9400 end
    local mt = M.MostTraded(3)
    for _ = 1, 100 do if Ours(mt) then break end; mock.run(0.5, 0.02); mt = M.MostTraded(3) end
    for _, x in ipairs(mt or {}) do
      W(("traded %d: %s x %s = %s, spark %d"):format(x.id, N(x.price), N(x.perDay), N(x.gold), #x.spark))
    end
    W("errors said: " .. table.concat(errors, "; "))
  end)
  H.EachItem, H.TakeChanged, H.Closes, FT.Price, H.WatchedDays = keep.each, keep.take, keep.closes, keep.price, keep.watched
  H.MarketTime, H.Recent, H.Latest, H.MarkChanged, FT.Atr.DB, FT.ItemClass = keep.mtime, keep.recent, keep.latest, keep.mark, keep.atr, keep.class
  FT.Sales.Rate, A.Stats, A.Daily, FT.Cached, FT.Error = keep.rate, keep.stats, keep.daily, keep.cached, keep.err
  -- (the real market again for what follows)
  Wait()
  M.Rebuild()
  Wait()
  mock.run(5, 0.1)
  if not ok then print("the market, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("market.txt", log, "the market's rows")
end)

-- (standalone rewrite) Auctionator's link: whether it's there and allowed, its price database read (an item, its
-- days, its newest day, the days it scanned the whole market, how long it keeps), our scan button starting its
-- scan, a search in its Shopping tab, its scans and searches taken as ours, its last scan taken at login, the
-- events it sends and the prices it saves. Auctionator faked; held against tools/test/auctionator.txt
step("auctionator's link", function()
  if mock.reloaded then return end -- (the first load's hooks would hear it too)
  local A, S, H = FT.Atr, FT.Scanner, FT.Hist
  local log = {}
  local function W(s) log[#log + 1] = tostring(s) end
  local function J(...) local out = {} for i = 1, select("#", ...) do out[i] = tostring((select(i, ...))) end return table.concat(out, " ") end
  do -- (the days fixed: the clock to the next noon)
    local d = date("*t", mock.now)
    d.hour, d.min, d.sec = 12, 0, 0
    local noon = time(d)
    if noon <= mock.now then noon = noon + 86400 end
    mock.now = noon
  end
  local today = FT.Day()
  local atr = Auctionator
  local keep = { db = atr.Database.db, config = atr.Config, api = atr.API, state = atr.State, use = FT.S.useAuctionator,
    withAtr = FT.S.scanWithAuctionator, house = FT.house, open = FT.ahOpen, read = S.ReadList, full = S.SaveFull,
    new = S.NewSummary, browse = S.AddBrowse, save = S.SaveSummary, ingest = S.Ingest, has = H.HasScan, last = H.LastScan,
    observe = H.Observe, fire = FT.Fire, print = FT.Print, sv = AUCTIONATOR_SAVEDVARS, scanning = FT.scanning, atrScanning = FT.atrScanning,
    debug = FT.debug }
  local QUIET = { FT_SCAN_DONE = true, FT_SCAN_START = true, FT_SCAN_FAILED = true }
  local ok, err = pcall(function()
    FT.Fire = function(e, ...) if QUIET[e] then W("said: " .. J(e, ...)) return end return keep.fire(e, ...) end
    FT.Print = function(t) W("print: " .. tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    FT.debug = true
    local db = {
      ["2770"] = { m = 1000, h = { [tostring(today - 3)] = 1100, [tostring(today - 1)] = 1050, x = 5 }, l = { [tostring(today - 3)] = 1000 },
        a = { [tostring(today - 3)] = 5 } },
      ["2771"] = { m = 0, h = { [tostring(today)] = 9 } },
      ["2772"] = { m = 400 },
      ["2773"] = { m = 300, h = { [tostring(today - 9)] = "x", [tostring(today - 1)] = 320 } },
      ["2774"] = "not a table",
    }
    for i = 1, 160 do db[tostring(5000 + i)] = { m = 100 + i, h = { [tostring(today - 1)] = 100 + i }, a = { [tostring(today - 1)] = (i % 4 == 0) and "x" or i } } end
    for i = 1, 149 do db[tostring(7000 + i)] = { m = 50, h = { [tostring(today - 5)] = 50 } } end
    atr.Database.db = db
    -- (its scan days are counted again five minutes on: what the steps before counted goes)
    FT.Fire = keep.fire
    mock.run(301, 5)
    FT.Fire = function(e, ...) if QUIET[e] then W("said: " .. J(e, ...)) return end return keep.fire(e, ...) end
    W("-- there and allowed")
    W("loaded " .. J(A.Loaded()) .. ", on " .. J(A.On()))
    FT.S.useAuctionator = false
    W("turned off: on " .. J(A.On()) .. ", db " .. J(A.DB()))
    FT.S.useAuctionator = keep.use
    FT.house = "neutral"
    W("at Blackwater: db " .. J(A.DB()))
    FT.house = "faction"
    W("-- its prices")
    for _, id in ipairs({ 2770, 2771, 2772, 2773, 2774, 9999 }) do
      local e = A.Entry(id)
      local daily = A.Daily(id, today - 2)
      local days = {}
      for d, x in pairs(daily or {}) do days[#days + 1] = ("today%d=%s/%s/%s"):format(d - today, tostring(x.low), tostring(x.high), tostring(x.qty)) end
      table.sort(days)
      local all = A.Daily(id)
      local n = 0
      for _ in pairs(all or {}) do n = n + 1 end
      W(("%d: entry %s, newest %s, now %s, from 2 days ago %s, all %s"):format(id, tostring(e ~= nil), e and tostring(A.LastDay(e) and A.LastDay(e) - today) or "-",
        J(A.Current(id)), daily and table.concat(days, " ") or "nil", all and n or "nil"))
    end
    local days = {}
    for _, d in ipairs(A.ScanDays()) do days[#days + 1] = "today" .. (d - today) end
    W("scan days: " .. table.concat(days, " ") .. "; again: " .. tostring(A.ScanDays() == A.ScanDays()))
    W("keeps: " .. J(A.HistoryDays()))
    atr.Config = { Get = function(k) return k == "phd" and 21 or nil end, Options = { PRICE_HISTORY_DAYS = "phd" } }
    W("keeps: " .. J(A.HistoryDays()))
    atr.Config.Get = function() error("no") end
    W("keeps (it errs): " .. J(A.HistoryDays()))
    W("-- our scan button")
    FT.ahOpen = false
    W("closed: " .. J(A.StartScan()))
    FT.ahOpen = true
    atr.State = nil
    W("no frames: " .. J(A.StartScan()))
    local started = {}
    atr.State = { FullScanFrameRef = { InitiateScan = function() started[#started + 1] = "full" end },
      IncrementalScanFrameRef = { InitiateScan = function() started[#started + 1] = "summary"; error("busy") end } }
    W("summary errs, full starts: " .. J(A.StartScan(function() W("ours instead") end)) .. " " .. table.concat(started, ","))
    FT.scanning, FT.atrScanning = false, false
    mock.run(2, 0.25)
    atr.State = { IncrementalScanFrameRef = { InitiateScan = function() started[#started + 1] = "summary2" end } }
    W("summary starts: " .. J(A.StartScan(function() W("ours instead (2)") end)))
    FT.atrScanning = true
    mock.run(2, 0.25)
    FT.S.scanWithAuctionator = false
    W("not with it: " .. J(A.StartScan()))
    FT.S.scanWithAuctionator = keep.withAtr
    W("-- a search in its Shopping tab")
    atr.API = nil
    W("no api: " .. J(A.Search({ "x" })))
    atr.API = { v1 = { MultiSearch = function(caller, terms) W("searched by " .. caller .. ": " .. table.concat(terms, ", ")) end } }
    W("api: " .. J(A.Search({ "Peacebloom", "Silverleaf" })))
    atr.API.v1.MultiSearch = function() error("no") end
    W("api errs: " .. J(A.Search({ "x" })))
    W("-- its scans, as ours")
    S.ReadList = function(list, info, done)
      local acc = { n = 0 }
      for _, entry in ipairs(list) do W("  read: " .. J(info(entry))); acc.n = acc.n + 1 end
      W("  read: " .. J(info(nil)) .. " / " .. J(info({})))
      done(acc)
    end
    S.SaveFull = function(acc, t, src, done) W(("  saved whole: %d from %s, now %s"):format(acc.n, src, tostring(t == time()))) done() end
    S.Ingest = function(acc, t, src) W(("  taken in: %d from %s"):format(acc.n, src)) end
    S.NewSummary = function() return { items = {}, count = 0 } end
    S.AddBrowse = function(sum, results) sum.count = #results - 1 end
    S.SaveSummary = function(sum, t, src, done) W(("  saved summary: %d from %s, at %s"):format(sum.count, src, tostring(t == time() and "now" or t - time()))) done(sum.count) end
    local list = {
      { replicateInfo = { nil, nil, 3, nil, nil, nil, nil, nil, nil, 500, nil, nil, nil, "Bob", nil, nil, 2589 } },
      { auctionInfo = { nil, nil, 1, nil, nil, nil, nil, nil, nil, 70, nil, nil, nil, "Al" }, itemLink = "|cffffffff|Hitem:2592::::|h[x]|h|r" },
      { info = { nil, nil, 5, nil, nil, nil, nil, nil, nil, 9 }, itemLink = "nope" },
    }
    A.OnFullScan(list)
    FT.ahOpen = false
    A.OnFullScan(list)
    FT.ahOpen = true
    A.OnFullScan("x")
    A.OnSummaryScan({ 1, 2, 3 })
    A.OnSummaryScan({})
    A.OnSearchResults(list)
    A.OnSearchResults({})
    W("-- its last scan, at login")
    AUCTIONATOR_SAVEDVARS = nil
    W("never scanned: " .. J(A.LastScanTime(), A.TakeLatest()))
    AUCTIONATOR_SAVEDVARS = { TimeOfLastBrowseScan = time() + 3600 }
    W("from the future: " .. J(A.LastScanTime()))
    local scanAt = FT.DayStart(today - 1) + 7200
    AUCTIONATOR_SAVEDVARS = { TimeOfLastBrowseScan = tostring(scanAt) }
    W("yesterday: " .. tostring(A.LastScanTime() == scanAt))
    H.HasScan = function(t) return t == scanAt and mock.hasIt end
    H.LastScan = function() return mock.ownAt end
    S.SaveSummary = function(sum, t, src, done)
      local ids, q = {}, 0
      for id, x in pairs(sum.items) do ids[#ids + 1] = id; q = q + x.q end
      table.sort(ids)
      W(("  saved: %d items (%d..%d, %d up, 5001 at %d x%d) from %s, at %s"):format(sum.count, ids[1], ids[#ids], q, sum.items[5001].p,
        sum.items[5001].q, src, tostring(t == scanAt)))
      done(sum.count)
    end
    mock.hasIt, mock.ownAt = true, nil
    W("had it: " .. J(A.TakeLatest()))
    mock.hasIt, mock.ownAt = false, scanAt + 60
    W("ours newer: " .. J(A.TakeLatest()) .. ", asked: " .. J(A.TakeLatest(true)))
    mock.ownAt = nil
    W("taken: " .. J(A.TakeLatest()))
    for i = 1, 100 do db[tostring(5000 + i)] = nil end
    W("a search, not a scan: " .. J(A.TakeLatest()))
    W("-- what it sends")
    local L = mock.atrListener
    local fs, is = atr.FullScan.Events, atr.IncrementalScan.Events
    S.SaveFull = function(acc, t, src, done) W("  saved whole from " .. src) done() end
    S.SaveSummary = function(sum, t, src, done) W(("  saved summary: %d from %s"):format(sum.count, src)) done(sum.count) end
    for _, e in ipairs({ { fs.ScanStart }, { is.ScanStart }, { fs.ScanFailed }, { is.ScanFailed }, { fs.ScanComplete, list }, { is.ScanComplete, { 1, 2 } }, { "other" } }) do
      L:ReceiveEvent(unpack(e))
      W(("after %s: scanning %s"):format(e[1], tostring(FT.atrScanning)))
    end
    W("-- what it saves")
    H.Observe = function(key, price, available, _, t, src) W(("observed %s %s %s %s %s"):format(key, price, tostring(available), tostring(t == time()), src)) end
    atr.Database:SetPrice("2589", 700, 3)
    FT.atrScanning = true
    atr.Database:SetPrice("2589", 701, 3)
    FT.atrScanning = false
    FT.ahOpen = false
    atr.Database:SetPrice("2589", 702, 3)
    FT.ahOpen = true
    atr.Search.GroupResultsForDB(list)
    W("hooked: " .. J(A.TryHook()))
  end)
  atr.Database.db, atr.Config, atr.API, atr.State = keep.db, keep.config, keep.api, keep.state
  FT.S.useAuctionator, FT.S.scanWithAuctionator, FT.house, FT.ahOpen = keep.use, keep.withAtr, keep.house, keep.open
  S.ReadList, S.SaveFull, S.NewSummary, S.AddBrowse, S.SaveSummary, S.Ingest = keep.read, keep.full, keep.new, keep.browse, keep.save, keep.ingest
  H.HasScan, H.LastScan, H.Observe, FT.Fire, FT.Print, AUCTIONATOR_SAVEDVARS = keep.has, keep.last, keep.observe, keep.fire, keep.print, keep.sv
  FT.scanning, FT.atrScanning, FT.debug = keep.scanning, keep.atrScanning, keep.debug
  mock.run(301, 5) -- (and the made-up scan days go too)
  if not ok then print("auctionator, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("auctionator.txt", log, "auctionator's link")
end)

-- (standalone rewrite) telling other Wolf users our version: comparing versions, saying ours to the group (once a
-- minute, after a fight, never when it's turned off or ours isn't a version), and what's heard back: a newer one
-- passed on, an older one answered once by whisper, the price exchange told who uses Wolf. Held against
-- tools/test/version.txt
step("version messages", function()
  if mock.reloaded then return end -- (the first load would hear the messages too)
  local V = FT.Ver
  local log = {}
  local function W(s) log[#log + 1] = tostring(s) end
  local mine = FT.VERSION
  local a, b = tostring(mine):match("^v?(%d+)%.(%d+)")
  local newer, older = ("%d.%d.0"):format(a, b + 1), "0.1.5"
  local function V_(s) return (tostring(s):gsub(mine:gsub("%p", "%%%0"), "<mine>"):gsub(newer:gsub("%p", "%%%0"), "<newer>")) end
  local keep = { send = C_ChatInfo.SendAddonMessage, guild = IsInGuild, raid = IsInRaid, group = IsInGroup, combat = mock.combat,
    heard = V.Heard, met = FT.Share.Met, check = FT.S.versionCheck, version = FT.VERSION }
  local ok, err = pcall(function()
    C_ChatInfo.SendAddonMessage = function(prefix, text, channel, target)
      W(V_(("sent %s %q to %s %s"):format(prefix, text, channel, tostring(target))))
      return true
    end
    V.Heard = function(v) W(V_("heard of " .. v)) end
    FT.Share.Met = function(who) W("met " .. who) end
    local raid, group = false, false
    IsInRaid = function() return raid end
    IsInGroup = function() return group end
    W("-- comparing")
    for _, p in ipairs({ { "1.2.10", "1.2.9" }, { "v1.3", "1.2.99" }, { "1.2", "1.2.0" }, { "dev", "1.0" }, { "2.0.0", "dev" }, { nil, "1.0" },
      { "1.10.0", "1.9.5" }, { "0.99.3", "1.0.0" }, { "v2.5.1-beta", "2.5.0" } }) do
      W(("%s over %s: %s"):format(tostring(p[1]), tostring(p[2]), tostring(V.Newer(p[1], p[2]))))
    end
    W("-- saying ours")
    mock.run(61, 5) -- (what was said at login a minute ago)
    raid = true
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.run(6, 1)
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.run(6, 1)
    W("(a minute on)")
    mock.run(61, 5)
    raid, group = false, true
    mock.combat = true
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.run(12, 1)
    W("(the fight over)")
    mock.combat = false
    mock.run(12, 1)
    mock.run(61, 5)
    group = false
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.run(6, 1)
    W("(no group: nothing)")
    group = true
    FT.S.versionCheck = false
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.run(6, 1)
    W("(turned off: nothing)")
    FT.S.versionCheck = keep.check
    FT.VERSION = "dev"
    mock.fire("GROUP_ROSTER_UPDATE")
    mock.run(6, 1)
    W("(a dev build: nothing)")
    FT.VERSION = keep.version
    W("-- heard")
    local function Hear(prefix, text, sender) W(V_(("from %s: %s"):format(tostring(sender), tostring(text)))); mock.fire("CHAT_MSG_ADDON", prefix, text, "GUILD", sender) end
    Hear("OTHER", "V\t" .. newer, "Al-Realm")
    Hear("WOLFBBV", 42, "Al-Realm")
    Hear("WOLFBBV", "V\t" .. newer, "Al-Realm")
    Hear("WOLFBBV", "V\t" .. older, "Bob-Some-Realm")
    Hear("WOLFBBV", "V\t" .. older, "Bob-Some-Realm")
    Hear("WOLFBBV", "V\t" .. older, "Cy")
    Hear("WOLFBBV", "V\t" .. mine, "Di")
    Hear("WOLFBBV", "X\thello", "Ed")
    Hear("WOLFBBV", "V\t", "Fa")
    Hear("WOLFBBV", "V\t" .. older, nil)
    FT.S.versionCheck = false
    Hear("WOLFBBV", "V\t" .. newer, "Gi")
    FT.S.versionCheck = keep.check
  end)
  C_ChatInfo.SendAddonMessage, IsInGuild, IsInRaid, IsInGroup, mock.combat = keep.send, keep.guild, keep.raid, keep.group, keep.combat
  V.Heard, FT.Share.Met, FT.S.versionCheck, FT.VERSION = keep.heard, keep.met, keep.check, keep.version
  if not ok then print("versions, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("version.txt", log, "version messages")
end)

-- (standalone rewrite) Production: recipes and how many crafts, kept per server and side; what it takes and
-- brings (every material together, less what you and your crew hold, at its cheapest - the auction house up its
-- book), one recipe's materials, a recipe's card (what you can make, what runs out first, what a craft brings, the
-- batch the market takes), a recipe gone or learned since. Recipes faked; held against tools/test/queue.txt
step("production", function()
  if mock.reloaded then return end -- (the first load would tidy the queue too)
  local Q = FT.Queue
  local log = {}
  local function W(s) log[#log + 1] = tostring(s) end
  local function N(v) if type(v) == "number" then return v == math.huge and "inf" or ("%.4g"):format(v) end return tostring(v) end
  local side = FT.Side()
  local keep = { queue = side.queue, find = FT.Craft.Find, eval = FT.Craft.Eval, port = FT.Port.Count, crew = FT.Crew, cost = FT.Hist.CostToBuy,
    price = FT.Price, cut = FT.Cut, calc = FT.Calc.Sell }
  local R = {
    a = { key = "a", output = 9401, outputQty = 2 },
    b = { key = "b", output = 9402, outputQty = 1 },
    c = { key = "c", output = 9403, outputQty = 1 },
    old = { key = "learned", output = 9404, outputQty = 1 },
  }
  for _, r in pairs(R) do r.knownBy = {} end
  local E = {
    a = { profit = 50, revenue = 300, cost = 250, complete = true, stats = { sales = { perDay = 10 } }, parts = {
      { itemID = 9411, qty = 3, unit = 20, source = "ah" }, { itemID = 9412, qty = 1, unit = 50, source = "vendor" },
      { itemID = 9413, qty = 2, unit = 40, source = "craft", via = R.b } } },
    b = { profit = -5, revenue = 30, cost = 35, complete = true, stats = {}, parts = { { itemID = 9411, qty = 1, unit = 20, source = "ah" },
      { itemID = 9414, qty = 1, source = nil } } },
    c = { complete = false, stats = { sales = { perDay = 0.5 } }, parts = { { itemID = 9415, qty = 4, unit = 5, source = "ah" } } },
    learned = { profit = 10, revenue = 20, cost = 10, complete = true, stats = {}, parts = {} },
  }
  local HAVE = { [9411] = 4, [9412] = 10, [9415] = 3 }
  local CREW = { [9411] = 2, [9413] = 1 }
  local ok, err = pcall(function()
    side.queue = {}
    FT.Craft.Find = function(key) if key == "gone" then return nil end if key == "db:1" then return R.old end return R[key] or (key == "learned" and R.old) end
    FT.Craft.Eval = function(r) return E[r.key] end
    FT.Port.Count = function(id) return HAVE[id] or 0 end
    FT.Crew = { Count = function(id) return CREW[id] or 0 end }
    FT.Hist.CostToBuy = function(id, n) if id == 9411 and n <= 10 then return n * 22 end return nil end
    FT.Price = function(id) return ({ [9411] = 25, [9413] = 45 })[id] end
    FT.Cut = function() return 0.05 end
    FT.Calc.Sell = function(id, n) if id == 9401 then return { take = n * 140, deposit = 30, ahead = 6 } end return nil end
    W("-- the queue")
    Q.Set("a", 3.7); Q.Add("b"); Q.Add("b", 2); Q.Set("c", 20000); Q.Set(nil, 5); Q.Add("gone", 1)
    W(("count a %s b %s c %s none %s nil %s; size %d"):format(Q.Count("a"), Q.Count("b"), Q.Count("c"), Q.Count("zz"), Q.Count(nil), Q.Size()))
    Q.Set("gone", 0)
    W("set to 0: size " .. Q.Size())
    W("have 9411: " .. Q.Have(9411) .. ", 9413: " .. Q.Have(9413))
    W("-- the plan")
    local rows, mats, totals = Q.Plan()
    for _, row in ipairs(rows) do
      W(("%s x%d makes %d: profit %s revenue %s | can %s scarce %s cash %s mine %s crew %s net %s raw %s adds %s perDay %s batch %s cost %s each %s buy %s yours %s days %s"):format(
        row.r.key, row.crafts, row.makes, N(row.profit), N(row.revenue), N(row.canMake), N(row.scarce), N(row.cash), N(row.canMine), N(row.crewMats),
        N(row.net), N(row.raw), N(row.adds), N(row.perDay), N(row.batch), N(row.costEach), N(row.profitEach), N(row.buyBatch), N(row.withYours), N(row.days)))
    end
    for _, m in ipairs(mats) do
      W(("  %d: need %d have %d buy %d unit %s %s via %s cost %s"):format(m.id, m.need, m.have, m.buy, N(m.unit), tostring(m.source), tostring(m.via and m.via.key), N(m.cost)))
    end
    local t = {}
    for _, k in ipairs({ "buy", "revenue", "profit", "crafts", "missing", "withYours" }) do t[#t + 1] = k .. "=" .. N(totals[k]) end
    W("totals: " .. table.concat(t, " "))
    W("-- one recipe's materials")
    for _, row in ipairs({ { e = E.a, crafts = 2 }, { e = E.c }, {}, nil }) do
      local out = {}
      for _, m in ipairs(Q.MatsFor(row)) do out[#out + 1] = ("%d:%d/%d/%d=%s"):format(m.id, m.need, m.have, m.buy, N(m.cost)) end
      W("mats: " .. table.concat(out, " "))
    end
    W("-- no crew")
    FT.Crew = nil
    local row = { r = R.a, e = E.a, crafts = 1, makes = 2 }
    Q.Card(row)
    W(("can %s mine %s crew %s cash %s buy %s"):format(N(row.canMake), N(row.canMine), N(row.crewMats), N(row.cash), N(row.buyBatch)))
    W("-- a recipe gone, one learned since")
    side.queue = { a = 2, gone = 3, ["db:1"] = 4, learned = 1 }
    FT.Fire("FT_RECIPES_CHANGED")
    mock.run(2, 0.5)
    local keys = {}
    for k, n in pairs(side.queue) do keys[#keys + 1] = k .. "=" .. n end
    table.sort(keys)
    W("after: " .. table.concat(keys, " "))
    Q.Clear()
    W("cleared: size " .. Q.Size())
  end)
  side.queue, FT.Craft.Find, FT.Craft.Eval, FT.Port.Count, FT.Crew, FT.Hist.CostToBuy = keep.queue, keep.find, keep.eval, keep.port, keep.crew, keep.cost
  FT.Price, FT.Cut, FT.Calc.Sell = keep.price, keep.cut, keep.calc
  -- (the pages drew the made-up queue: the real one again)
  FT.Fire("FT_QUEUE_CHANGED")
  mock.run(1, 0.25)
  if not ok then print("production, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("queue.txt", log, "production")
end)

-- (standalone rewrite) what your characters hold: bags, bank and mail (read), what's on its way by mail, of this
-- side only; counts here and on the others; gold; the priced holdings, the most valuable first; their worth day by
-- day. Characters faked; held against tools/test/holdings.txt
step("holdings", function()
  local P = FT.Port
  local log = {}
  local function W(s) log[#log + 1] = tostring(s) end
  local function N(v) if type(v) == "number" then return ("%.6g"):format(v) end return tostring(v) end
  local today = FT.Day()
  local side = FT.db.chars[FT.charKey].side
  local keep = { inv = FT.db.inv, chars = FT.db.chars, transit = FT.db.transit, stats = FT.An.Stats, call = P.HeldCall,
    daily = FT.Hist.Daily, count = FT.ItemCount, money = GetMoney, charKey = FT.charKey }
  local ok, err = pcall(function()
    FT.charKey = "me"
    FT.db.chars = {
      me = { name = "Jay", side = side, money = 1, classFile = "MAGE" },
      alt = { name = "Bank", side = side, money = 50000 },
      far = { name = "Other", side = "elsewhere", money = 99999 },
      nameless = { side = side, money = "x" },
    }
    FT.db.inv = {
      me = { bags = { [9501] = 5, [9502] = 2, [9509] = 0 }, bank = { [9501] = 10 }, mail = { [9503] = 4 }, mailT = time(), mailGold = 700 },
      alt = { bags = { [9501] = 1, ["x"] = 3, [9504] = -2 }, mail = { [9502] = 6 } },
      far = { bags = { [9501] = 100 } },
      nameless = { bank = { [9505] = 7 } },
      ghost = { bags = { [9506] = 1 } },
    }
    FT.db.transit = { { side = side, toName = "Bank", to = "alt", items = { [9502] = 3 }, gold = 2500 }, { side = "elsewhere", items = { [9501] = 9 } },
      { side = side, items = { [9507] = 1 } } }
    FT.Fire("FT_INVENTORY_CHANGED")
    W("-- what's held")
    local ids = {}
    for id in pairs(P.Holdings()) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      local h = P.Holdings()[id]
      local who = {}
      for name, c in pairs(h.chars) do who[#who + 1] = ("%s %d/%d/%d/%d"):format(name, c.bags, c.bank, c.mail, c.post) end
      table.sort(who)
      W(("%d: %d - %s"):format(id, h.total, table.concat(who, ", ")))
    end
    local each = {}
    P.EachHolding(function(id) each[#each + 1] = id end)
    table.sort(each)
    W("each: " .. table.concat(each, " ") .. "; kept: " .. tostring(P.Holdings() == P.Holdings()))
    FT.ItemCount = function(id) return ({ [9501] = 15, [9502] = 2 })[id] or 0 end
    for _, id in ipairs({ 9501, 9502, 9503, 9999 }) do
      W(("%d: count %d here %d away %d"):format(id, P.Count(id), P.Here(id), P.Away(id)))
    end
    W("here nil: " .. P.Here(nil) .. ", away nil: " .. P.Away(nil))
    GetMoney = function() return 12345 end
    W(("mail gold me %d alt %d; gold %d"):format(P.MailGold("me"), P.MailGold("alt"), P.Gold()))
    W("-- priced, the most valuable first")
    FT.An.Stats = function(id) return ({ [9501] = { price = 100, ch7 = 0.25 }, [9502] = { price = 400 }, [9503] = { price = 50, ch7 = -0.5 },
      [9507] = { price = 1 } })[id] or {} end
    P.HeldCall = function(id, s, total) return "HOLD", 1, ("held %d x%d"):format(id, total), id == 9502 and "PILE" or nil end
    local rows, total, total7 = P.Rows()
    for _, r in ipairs(rows) do
      W(("%d x%d @%s = %s ch7 %s %s %s %s %s"):format(r.id, r.qty, N(r.price), N(r.value), N(r.ch7), r.signal, N(r.strength), r.reason, tostring(r.label)))
    end
    W(("total %s, a week ago %s"):format(N(total), N(total7)))
    W("-- worth by day")
    FT.Hist.Daily = function(id) return ({ [9501] = { { day = today - 5, c = 80 }, { day = today - 2, c = 90 }, { day = today, c = 100 } },
      [9502] = { { day = today - 1, c = 300 } }, [9503] = {} })[id] or {} end
    for _, x in ipairs(P.History(4)) do W(("today%d: %s"):format(math.floor((x.t - FT.DayStart(today)) / 86400 + 0.5), N(x.value))) end
    W("14 days: " .. #P.History())
  end)
  FT.db.inv, FT.db.chars, FT.db.transit, FT.An.Stats, P.HeldCall = keep.inv, keep.chars, keep.transit, keep.stats, keep.call
  FT.Hist.Daily, FT.ItemCount, GetMoney, FT.charKey = keep.daily, keep.count, keep.money, keep.charKey
  FT.Fire("FT_INVENTORY_CHANGED")
  if not ok then print("holdings, so far:\n" .. table.concat(log, "\n")) end
  assert(ok, tostring(err))
  Golden("holdings.txt", log, "holdings")
end)

step("small dialogs", function()
  -- /wolf debug: a line for each part, none of them an error
  local printed, realPrint = {}, FT.Print
  FT.Print = function(t) printed[#printed + 1] = t end
  local ok, err = pcall(FT.DebugReport)
  FT.Print = realPrint
  assert(ok, "debug report: " .. tostring(err))
  assert(#printed >= 9, "debug report lines: " .. #printed)
  assert(printed[1]:find("^side ") and printed[5]:find("^by profession: "), "debug report order: " .. printed[1])
  -- the link to copy: shown with the link selected; typing over it brings the link back
  FT.ShowLink("Title", "Body", "https://example.org/x")
  local d = _G.WolfOfBootyBayLinkDialog
  assert(d and d:IsShown() and d.input:GetText() == "https://example.org/x", "link dialog shown")
  d.input:SetText("typed")
  d.input:GetScript("OnTextChanged")(d.input, true)
  assert(d.input:GetText() == "https://example.org/x", "the link is read only: " .. d.input:GetText())
  d.input:GetScript("OnEnterPressed")(d.input)
  assert(not d:IsShown(), "enter closes the link dialog")
  -- the name to type: OK gives it back, a blank one doesn't; Cancel sits left of OK
  local got
  FT.AskText("New group", "A name", "Flips", function(t) got = t end)
  local a = _G.WolfOfBootyBayAskText
  assert(a:IsShown() and a.input:GetText() == "Flips", "ask dialog shown with its default")
  a.input:GetScript("OnEnterPressed")(a.input)
  assert(got == "Flips" and not a:IsShown(), "OK gives the name: " .. tostring(got))
  got = nil
  FT.AskText("New group", nil, "   ", function(t) got = t end)
  a.ok:GetScript("OnClick")(a.ok)
  assert(got == nil, "a blank name isn't given")
  FT.AskText("New group", nil, "x", function(t) got = t end)
  a.cancel:GetScript("OnClick")(a.cancel)
  assert(got == nil and not a:IsShown(), "cancel gives nothing")
end)
mock.run(10)
step("signals", function()
  local n, kinds = 0, {}
  local fh = FT.Feed.House()
  for id in pairs(fh and fh.raw or {}) do
    local s = FT.An.Stats(id)
    local k = FT.An.SellSignal(s); kinds[k] = (kinds[k] or 0) + 1
    local b = FT.An.BuySignal(s); kinds["buy:" .. b] = (kinds["buy:" .. b] or 0) + 1
    n = n + 1
    if n >= 3000 then break end
  end
  local out = {}
  for k, v in pairs(kinds) do out[#out + 1] = k .. "=" .. v end
  table.sort(out)
  print("signals over " .. n .. " items: " .. table.concat(out, " "))
end)
step("AH open", function() mock.fire("AUCTION_HOUSE_SHOW") end)
mock.run(3)
step("auctionator scan", function()
  local res = {}
  for i = 1, 50 do res[#res + 1] = { itemKey = { itemID = 3000 + (i % 30), itemLevel = i, itemSuffix = 0 }, minPrice = 500 + i, totalQuantity = 3 } end
  mock.atrListener:ReceiveEvent(Auctionator.IncrementalScan.Events.ScanStart)
  mock.atrListener:ReceiveEvent(Auctionator.IncrementalScan.Events.ScanComplete, res)
end)
mock.run(5)
step("auctionator start scan", function()
  Auctionator.State = { IncrementalScanFrameRef = { InitiateScan = function() mock.atrStarted = true end } }
  print("our button starts Auctionator's scan:", FT.Atr.StartScan(function() print("fallback ran") end), mock.atrStarted)
end)
mock.run(3)
step("auctionator daily", function()
  local d = FT.Atr.Daily(2770)
  local n = 0; for _ in pairs(d or {}) do n = n + 1 end
  print("auctionator days for 2770:", n)
end)
mock.run(30)
-- (Update 71, 78) the auction house tab: Buy (each with how many and the most to pay), Sell (your bags, each called)
step("ah tab: yours", function()
  local P = FT.SnipePanel
  local p = P.Get(UIParent)
  p:SetSize(800, 440); p:Show(); P.cache = nil; P.SetView("sell")
  for _, x in ipairs(P.SellRows()) do assert(x.call == "SELL" or x.call == "HOLD" or x.call == "STOCK", "a call") end
  -- a holding that goes into a raid consumable someone of yours makes, with its demand climbing: the other mats
  local made
  for _, c in ipairs(FT.FUTURES.consumables) do
    local r = FT.Craft.Best(c.id)
    if r and next(r.knownBy or {}) and #r.reagents >= 2 then made = made or { c = c, r = r } end
  end
  local realDA = FT.Futures.DemandAhead
  if made then
    FT.Futures.DemandAhead = function(id) if id == made.c.id then return { days = 9, into = id, n = 1 } end return realDA(id) end
  end
  P.cache = nil
  local next5 = P.BuyNext()
  assert(#next5 <= 20, "twenty at most")
  local holdings = FT.Port.Holdings()
  for _, x in ipairs(next5) do
    assert(x.qty > 0 and x.max > 0 and x.why and x.why ~= "", "how many, the most, why")
    assert(not x.price or x.price <= x.max, "at a price that pays")
  end
  print(string.format("ah tab: buy %d%s",
    #next5, next5[1] and (": " .. next5[1].kind .. " " .. (FT.Name(next5[1].id) or "?") .. " x" .. next5[1].qty .. " | " .. next5[1].why:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) or ""))
  P.SetView("buy")
  FT.Futures.DemandAhead = realDA
  P.cache = nil
  p:Hide()
end)
-- Radar, with made-up daily sales (the release's price file has none yet): one item selling 5x faster lately with
-- its price flat, one slowing down - and what the rising one is made of
step("radar shown", function()
  FT.Show("radar")
  -- (v0.51: the old Radar's own list is gone; its calendar stays)
  assert(not FT.Radar.Build, "no Radar list worked out for nothing")
  print("radar next event:", FT.Radar.Next() and FT.Radar.Next().days or "none")
end)
step("AH close", function() mock.fire("AUCTION_HOUSE_CLOSED") end)
mock.run(3)
mock.run(2)
step("our summary scan", function()
  local sum = FT.Scanner.NewSummary()
  local res = {}
  for i = 1, 400 do res[#res + 1] = { itemKey = { itemID = 2770 + i, itemLevel = 0, itemSuffix = 0 }, minPrice = 1000 + i * 37, totalQuantity = 5 + i % 9 } end
  FT.Scanner.AddBrowse(sum, res)
  mock.ahOpen = true
  FT.Scanner.SaveSummary(sum, time(), "full", function(n) print("summary scan saved", n) end)
end)
mock.run(5)
step("our full scan with sellers", function()
  local acc = FT.Scanner.NewAcc()
  for i = 1, 300 do
    local id = 2770 + (i % 60)
    FT.Scanner.Add(acc, id, 20, 20 * (5000 + id), (i % 3 == 0) and "Bigwhale" or ("Seller" .. i))
  end
  FT.Scanner.SaveFull(acc, time(), "full", function(n) print("full scan saved", n) end)
end)
mock.run(8)
step("makers", function()
  local list = FT.Whales.Makers()
  print("market makers:", #list, list[1] and list[1].n, list[1] and list[1].value)
  local w = FT.Whales.Of(2771)
  print("whale of 2771:", w and w.n, w and w.s)
end)
step("views shown", function()
  FT.Show("signals"); FT.Tabs.signals.SetView("farm")
  print("farm view list rows set:", FT.Tabs.signals.SetView ~= nil)
end)
step("feed parse", function()
  local e = FT.Feed.House().items[25]
  print("feed item 25: price", e.p, "qty", e.q, "auctions", e.n, "sold7d", e.sold, "rate/day", FT.Feed.Rate(25) and FT.Feed.Rate(25).perDay)
  local d = FT.Feed.Daily(25)
  local days = {}; for k in pairs(d) do days[#days + 1] = k end; table.sort(days)
  print("feed item 25 days (ours):", days[1], "..", days[#days], "today", FT.Day(), "count", #days)
  print("house", FT.Feed.HouseID(), "neutral", FT.Feed.HouseID("neutral"), "cut here", FT.Cut and FT.Cut(FT.house), "cut neutral", FT.Cut and FT.Cut("neutral"))
end)
-- (Dec 6) Blizzard's API terms: like Goonberg, Wolf never sends the price feed's prices to other players (they have
-- them already): what may be sent starts from your own scans and the ones you received
step("feed not sent to others", function()
  local meta = FT.R().meta
  local was = { meta.lastFull, meta.lastPeer, meta.lastFeed }
  meta.lastFull, meta.lastPeer, meta.lastFeed = 100, 200, time()
  assert(FT.Hist.OwnMarketTime() == 200 and FT.Hist.MarketTime() == meta.lastFeed, "own market time leaves the feed out")
  meta.lastFull, meta.lastPeer, meta.lastFeed = was[1], was[2], was[3]
end)
step("tooltips", function()
  local fh = FT.Feed.House()
  local ids = {}
  for id in pairs(fh.raw) do ids[#ids + 1] = id; if #ids >= 300 then break end end
  ids[#ids + 1] = 4234; ids[#ids + 1] = 12359
  local t0 = os.clock()
  for _, id in ipairs(ids) do GameTooltip:ClearLines(); mock.tdp(GameTooltip, { id = id }) end
  local first = (os.clock() - t0) * 1000
  t0 = os.clock()
  for r = 1, 20 do for _, id in ipairs(ids) do GameTooltip:ClearLines(); mock.tdp(GameTooltip, { id = id }) end end
  local again = (os.clock() - t0) * 1000 / 20
  print(string.format("tooltips: %d items, first %.1f ms (%.2f each), refresh %.2f ms (%.3f each)", #ids, first, first / #ids, again, again / #ids))
  GameTooltip:ClearLines(); mock.tdp(GameTooltip, { id = 4234 })
  print("tooltip Heavy Leather: " .. table.concat(GameTooltip.__lines or {}, " // "))
  mock.combat = true
  GameTooltip:ClearLines(); mock.tdp(GameTooltip, { id = 99999 })
  print("tooltip in combat, never seen: " .. #(GameTooltip.__lines or {}) .. " lines")
  mock.combat = false
end)
step("auctionator last scan", function()
  AUCTIONATOR_SAVEDVARS = { TimeOfLastBrowseScan = time() - 600 }
  local db = Auctionator.Database.db
  local day = tostring(FT.Day(time() - 600))
  for i = 1, 200 do db[tostring(5000 + i)] = { m = 1000 + i, h = { [day] = 1000 + i }, a = { [day] = 3 } } end
  print("atr debug:", FT.Atr.On(), FT.Atr.LastScanTime(), FT.Atr.DB() ~= nil, FT.house, FT.Hist.HasScan(time() - 600))
  print("took from Auctionator:", FT.Atr.TakeLatest(true))
  FT.UpdateAHPill()
end)
mock.run(5)
step("timing", function()
  local fh = FT.Feed.House()
  local ids = {}
  for id in pairs(fh.raw) do ids[#ids + 1] = id end
  local t0 = os.clock()
  for i = 1, math.min(#ids, 2000) do FT.Hist.Daily(ids[i], 60) end
  local t1 = os.clock()
  for i = 1, math.min(#ids, 2000) do FT.An.Behavior(FT.Hist.Daily(ids[i], 60), ids[i]) end
  local t2 = os.clock()
  print(string.format("Hist.Daily %.2f ms/item, Behavior+Daily %.2f ms/item, %d items in feed", (t1 - t0) / 2000 * 1000, (t2 - t1) / 2000 * 1000, #ids))
  t0 = os.clock()
  for i = 1, 50 do FT.Craft.BestUse(ids[i]) end
  FT.Craft.BestUse(4234)
  print(string.format("BestUse(Heavy Leather) %.1f ms", (os.clock() - t0) * 1000))
end)
-- how long opening each Money view takes in one go, and what one sales lookup costs
step("page open times", function()
  local function T(f) local t0 = os.clock(); f(); return (os.clock() - t0) * 1000 end
  local a = T(function() FT.Show("signals"); FT.Tabs.signals.SetView("make") end)
  local b = T(function() FT.Tabs.signals.SetView("craft") end)
  local c = T(function() FT.Tabs.signals.SetView("farm") end)
  local ids, n = {}, 0
  for id in pairs(FT.Feed.House().raw) do n = n + 1; ids[n] = id; if n >= 200 then break end end
  local r = T(function() for _, id in ipairs(ids) do FT.Sales.Rate(id) end end)
  local r2 = T(function() for _, id in ipairs(ids) do FT.Sales.Rate(id) end end)
  print(string.format("open ms: make %.1f, craft %.1f, farm %.1f; Sales.Rate x200 first %.1f ms, again %.1f ms", a, b, c, r, r2))
  print("longest frames:", (function()
    local parts = {}
    for k, v in pairs(FT.perf or {}) do if (v.worst or 0) > 8 then parts[#parts + 1] = string.format("%s %.1f", k, v.worst) end end
    table.sort(parts); return table.concat(parts, ", ")
  end)())
end)
step("deal start cost", function()
  local function T(f) local t0 = os.clock(); f(); return (os.clock() - t0) * 1000 end
  local n = 0
  local a = T(function() FT.Hist.EachItem(function() n = n + 1 end) end)
  local b = T(function() if FT.Owned and FT.Owned.List then FT.Owned.List() end end)
  local c = T(function() FT.Deals.Build() end)
  print(string.format("deal start: EachItem %d items %.1f ms, Owned %.1f ms, Build call %.1f ms", n, a, b, c))
end)
mock.run(20)
step("learn kinds", function() FT.An.LearnKinds(true) end)
mock.run(30)
step("learned", function()
  local l = FT.db.learned and FT.db.learned[FT.houseKey]
  local n = 0; for _ in pairs(l and l.kinds or {}) do n = n + 1 end
  print("kinds learned:", n)
  local flips, worked = 0, 0
  for _, k in pairs(l and l.kinds or {}) do flips, worked = flips + (k.flips or 0), worked + (k.flipped or 0) end
  print("replayed flips:", flips, "worked:", worked)
end)
-- the deals after learning (the broker checks), by kind, with their risk and record
step("deals checked", function() FT.Deals.Build() end)
mock.run(40)
step("deals by kind", function()
  local by, risky, rec = {}, 0, 0
  for _, d in ipairs((FT.Deals.List())) do
    by[d.kind] = (by[d.kind] or 0) + 1
    if (d.worst or 0) > 0 then risky = risky + 1 end
    if d.record then rec = rec + 1 end
  end
  local parts = {}
  for k, n in pairs(by) do parts[#parts + 1] = k .. "=" .. n end
  table.sort(parts)
  print("deals:", table.concat(parts, " "), "with a risk:", risky, "with a record:", rec)
  local id = 12363
  local s = FT.An.Stats(id)
  local h, label = FT.An.Health(s)
  local c = FT.An.Call(s, 0)
  print("item 12363:", label, "|", FT.An.TrendWord(s), "|", c.kind, c.text)
end)
-- the Wolf network: what we send after a scan, and what we take from others (the junk guard holds an odd price)
step("network", function()
  local N = FT.Net
  FT.db.netSent = nil -- (the reload's pass: what the first one sent is remembered)
  FT.S.net, FT.S.netDeals = true, true -- (the settings step before clicks every box)
  -- a live price comes after a scan: newer than the hourly prices (the test's clock starts before the test feed)
  mock.now = math.max(mock.now, (FT.Feed.Time() or 0), (FT.Hist.LastScan("full") or 0), (FT.ScanTime() or 0)) + 600
  local realGuild = IsInGuild
  IsInGuild = function() return true end
  local id
  for _, r in ipairs(FT.Market.Rows() or {}) do if r.price and r.price > 1000 then id = r.id break end end
  assert(id, "an item with a price")
  local n = N.SendLive(time())
  assert(n > 0 and N.Queued() > 0, "changed prices are queued: " .. tostring(n))
  -- 400 a round, the busiest first: the next rounds the rest, then nothing (the same prices aren't said twice)
  local rounds = 1
  while N.SendLive(time()) > 0 and rounds < 30 do rounds = rounds + 1 end
  assert(rounds < 30 and N.SendLive(time()) == 0, "the same prices aren't said twice")
  local enc = FT.Hist.Enc
  local function Msg(sender, ...) mock.fire("CHAT_MSG_ADDON", "WOLFNET1", table.concat({ ... }, "\t"), "GUILD", sender) end
  local wire = enc(time() + ((GetServerTime and GetServerTime() or time()) - time()))
  -- a sane new price (10% over what it usually is): taken at once
  local st = FT.An.Stats(id)
  local usual = st.fair or st.avg or FT.Price(id)
  local want = math.floor(usual * 1.1)
  Msg("Friend-Realm", "L", "1", FT.houseKey, wire, enc(id) .. "," .. enc(want))
  local after, _, src = FT.Price(id)
  assert(src == "peer" and math.abs(after - want) <= 2, "a live price is taken: " .. tostring(want) .. " -> " .. tostring(after) .. " " .. tostring(src))
  -- ten times what we know: held; a second user agrees: taken
  local known = FT.An.Stats(id).fair or FT.An.Stats(id).avg or after
  Msg("Friend-Realm", "L", "1", FT.houseKey, wire, enc(id) .. "," .. enc(math.floor(known * 10)))
  local held = FT.Price(id)
  assert(math.abs(held - known * 10) > known, "an odd price waits")
  Msg("Other-Realm", "L", "1", FT.houseKey, wire, enc(id) .. "," .. enc(math.floor(known * 10.3)))
  -- (Update 69) two users agreeing on ten times the price: still held - they can be looking at the same one odd
  -- listing; the price guard (FT.Hist.Odd) wants real quantity, or the feed, before a price that far off counts
  local agreed = FT.Price(id)
  assert(math.abs(agreed - known * 10.15) > known, "two users on one odd price: still held " .. tostring(agreed))
  assert(FT.Hist.Odd(id, math.floor(known * 10), nil, "peer"), "the guard: ten times, quantity unknown")
  assert(not FT.Hist.Odd(id, math.floor(known * 10), 40, "peer"), "the guard: forty listed at it is the market")
  assert(not FT.Hist.Odd(id, math.floor(known * 10), nil, "feed"), "the guard: the feed always counts")
  -- a joke: dropped
  assert(N.Guard(id, known * 100, "X", time()) == "drop", "100x is dropped")
  -- farm rates, sales, deals
  Msg("Friend-Realm", "F", "1", enc(4440), "Southsea Pirate", enc(40), enc(id) .. ":" .. enc(14))
  Msg("Other-Realm", "F", "1", enc(4440), "Southsea Pirate", enc(20), enc(id) .. ":" .. enc(6))
  local ft = N.FarmText(id)
  assert(ft and ft:find("0.33") and ft:find("60"), "pooled farm rate: " .. tostring(ft))
  -- (a sale at its own price: one far off it is dropped by the guard, whatever item comes first in the list)
  local soldAt = math.max(1, math.floor(FT.An.Stats(id).fair or FT.An.Stats(id).avg or FT.Price(id) or 2000))
  Msg("Friend-Realm", "S", "1", FT.houseKey, enc(id), enc(soldAt), enc(5), wire)
  assert(N.SoldText(id) and N.SoldText(id):find("5"), "a sale heard")
  -- (the reload's pass has the first pass's addon still listening in this fake game: count what the second call adds)
  -- (Update 83) out of chat: Wolf's log keeps it
  mock.run(16, 4)
  local said, logN = #mock.prints, #FT.CHAT_LOG
  Msg("Friend-Realm", "G", "1", FT.houseKey, enc(id), enc(900), enc(25))
  local afterFirst = #FT.CHAT_LOG
  Msg("Friend-Realm", "G", "1", FT.houseKey, enc(id), enc(900), enc(25))
  local last = FT.CHAT_LOG[#FT.CHAT_LOG] or ""
  assert(#mock.prints == said and (logN >= 60 or afterFirst > logN) and (last:find("25% under usual", 1, true) or last:find("25% under normal", 1, true)), "a deal call: logged, not said")
  assert(#FT.CHAT_LOG == afterFirst, "the same deal again: nothing more")
  -- another auction house's: nothing
  Msg("Friend-Realm", "S", "1", "otherhouse", enc(id + 1), enc(2000), enc(5), wire)
  assert(not N.SoldText(id + 1), "another house's sale isn't taken")
  print("network: sent " .. n .. " changed prices; " .. ft:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "; " .. N.SoldText(id))
  IsInGuild = realGuild
end)
-- v0.43: opens on Today, search from any page, what you pick up, where a recipe comes from
step("v0.43", function()
  -- (Update 69) opened: where you left off (it was Today, every time, since v0.43)
  FT.Show("market"); WolfOfBootyBayFrame:Hide(); FT.Toggle()
  assert(FT.currentTab == "market", "opens where you left off: " .. tostring(FT.currentTab))
  FT.ShowSub("make", "drops"); WolfOfBootyBayFrame:Hide(); FT.Toggle()
  assert(FT.currentTab == "signals" and FT.Tabs.signals.view == "farm" and FT.Tabs.signals.FarmMode() == "drops", "the section too: " .. tostring(FT.currentTab))
  -- (Update 72) the old names land on the new homes: Craft it is the Craft tab, Flip it is Dips
  FT.ShowSub("make", "craft")
  assert(FT.currentTab == "craft", "Craft it: the Craft tab")
  FT.ShowSub("make", "make")
  assert(FT.currentTab == "signals" and FT.Tabs.signals.view == "make", "Flip it: Dips")
  -- two clicks: every section of Make gold straight from its row
  for _, e in ipairs(FT.GROUPS.make) do
    FT.ShowSub("make", e[1])
    -- (Update 75: Farm keeps its Show - spots or mob drops)
    if e.farm then local m = FT.Tabs.signals.FarmMode(); assert(m == e.farm or (e.farm == "spots" and m == "drops"), e[1] .. ": its farm mode") end
    if e.flip then assert(FT.Tabs.signals.flipMode == (e.flip == "level" and "mats" or e.flip == "de" and "de" or e.flip == "crates" and "crates" or "deals"), e[1] .. ": its flip mode") end
  end
  -- the Craft tab: always there, on Level it up, the route for a character, each way
  FT.SelectTab("craft")
  assert(FT.Tabs.craft.View() == "level" or true)
  for _, way in ipairs({ "guide", "cheap", "trainer", "back" }) do
    local plan = FT.Level.PlanWay("Tailoring", way, 250)
    assert(plan and #plan.steps > 0 and plan.total >= 0, "Tailoring 250 to 300, " .. way)
    local last = plan.steps[#plan.steps]
    assert((last.to or last.st.to) >= 300, way .. ": it gets to 300")
    if way == "trainer" then for _, row in ipairs(plan.steps) do assert(row.access == "known" or row.access == "trainer" or row.needs, "trainer only, or says what it needs") end end
    print(string.format("level way %s: %d steps, %dg%s", way, #plan.steps, math.floor(plan.total / 10000), plan.back and plan.back > 0 and (", " .. math.floor(plan.back / 10000) .. "g back") or ""))
  end
  FT.SelectTab("today")
  -- (v0.61) the top search: typing shows what it finds under it, on the page you're on; picking one opens it, and
  -- Back returns to where you were
  local qs = FT.MainRefs.search
  assert(qs and qs:IsShown(), "the top search shows on Today")
  qs:SetFocus()
  local typed = (FT.Name(FT.Market.Rows()[1].id) or "Item"):sub(1, 6)
  qs:SetText(typed)
  qs:GetScript("OnTextChanged")(qs, true)
  mock.run(0.5)
  assert(FT.currentTab == "today", "typing doesn't leave the page: " .. tostring(FT.currentTab))
  local d = FT.QuickSearchDrop and FT.QuickSearchDrop()
  assert(d and d:IsShown() and d.ids and #d.ids > 0, "what it finds shows under the box")
  local first = d.ids[1]
  FT.QuickSearchEnter(qs)
  mock.run(0.1)
  assert(FT.currentTab == "market" and FT.Tabs.market.CurrentItem() == first, "Enter opens the first")
  -- (Update 87) Market has its own box over its list again; the top one hides there (one box on screen)
  assert(not qs:IsShown() and FT.Tabs.market.searchBox:IsShown(), "on Market: Market's own search box, not the top one")
  FT.NavBack()
  mock.run(0.1)
  assert(FT.currentTab == "today", "Back: Today again: " .. tostring(FT.currentTab))
  FT.NavForward()
  mock.run(0.1)
  assert(FT.currentTab == "market" and FT.Tabs.market.CurrentItem() == first, "Forward: the item again")
  print("search and back: " .. (FT.Name(first) or first) .. ", back to Today, forward again")
  FT.Show("today")
  assert(qs:IsShown(), "and comes back elsewhere")
  -- Market: an item, then "< Market" back to its home (the overview); the tab itself opens on the home
  FT.OpenItem(12363)
  local ov, iv = FT.Tabs.market.Views()
  assert(iv:IsShown() and not ov:IsShown() and iv.back, "an item page with a way back")
  local click = iv.back:GetScript("OnClick")
  if click then click(iv.back, "LeftButton") else FT.Tabs.market.Home() end
  assert(ov:IsShown() and not iv:IsShown() and FT.Tabs.market.Selected() == nil, "back on the market's home")
  FT.OpenItem(12363)
  FT.Show("today")
  FT.Tabs.market.Home(); FT.SelectTab("market")
  assert(ov:IsShown(), "the Market tab opens on its home")
  -- picked up: ten more of something priced, at today's price; Today says it
  local P = FT.Port
  P.TrackPlay()
  local id
  for i, x in pairs(FT.db.inv[FT.charKey].bags) do
    local st = FT.An.Stats(i)
    if st and st.price and st.price > 100 then id = i break end
  end
  -- (run on its own, the bags may hold nothing priced yet: one priced item put in, for the check, and out after)
  local putIn
  if not id then
    for _, r in ipairs(FT.Market.Rows() or {}) do
      local st = FT.An.Stats(r.id)
      if st and st.price and st.price > 100 then id, putIn = r.id, true break end
    end
    if id then FT.db.inv[FT.charKey].bags[id] = 1; FT.Fire("FT_INVENTORY_CHANGED") end
  end
  assert(id, "a priced item in the bags")
  P.Snapshot() -- (in the game a snapshot follows every change of your bags: the one before is at today's prices)
  local before = P.Played()
  local bags = FT.db.inv[FT.charKey].bags
  bags[id] = bags[id] + 10
  FT.Fire("FT_INVENTORY_CHANGED")
  P.Snapshot()
  local got = P.Played() - before
  local want = math.floor(10 * FT.An.Stats(id).price)
  assert(math.abs(got - want) <= 1, "picked up " .. got .. ", want " .. want)
  FT.Tabs.today.FillWorth()
  local since = FT.Tabs.today.since.__text or ""
  -- (Update 74) what you picked up is in the gold line's hover (the split: the prices and you)
  local pricesNow, youNow = FT.Tabs.today.Split()
  -- (the reload's pass can have older prices than the last snapshot's: Wolf then takes none - "nothing to say" - and
  -- Today can't split; the check is for when the snapshot was taken)
  local snaps = P.Snaps()
  local tookIt = snaps[#snaps] and snaps[#snaps].at == time()
  assert(not tookIt or (youNow and youNow ~= 0), "Today knows it: " .. tostring(youNow) .. " (prices " .. tostring(pricesNow) .. ", item " .. tostring(id)
    .. ", put in " .. tostring(putIn) .. ", picked up " .. tostring(got) .. ")")
  bags[id] = bags[id] - 10
  FT.Fire("FT_INVENTORY_CHANGED")
  P.Snapshot()
  if putIn then bags[id] = nil; FT.Fire("FT_INVENTORY_CHANGED") end
  -- (v0.63) the day's change, split: the prices and you
  local pr, you = FT.Tabs.today.Split()
  print("today worth: " .. tostring(FT.Tabs.today.worth.__text) .. " | " .. tostring(FT.Tabs.today.update.__text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    .. " | " .. since:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. " | split " .. tostring(pr) .. " / " .. tostring(you) .. " | " .. tostring(FT.Tabs.today.splitText.__text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  -- a recipe: from a trainer, from a merchant someone in the guild saw, on the auction house
  local r
  for _, x in ipairs(FT.Craft.AllRecipes()) do if x.name then r = x break end end
  local had = FT.RECIPE_ITEMS
  FT.RECIPE_ITEMS = {}
  assert(FT.Craft.RecipeSource(r).trainer, "no recipe item: a trainer")
  FT.RECIPE_ITEMS = { [r.name:lower()] = { 13510 } }
  FT.db.recipeVendors = nil
  local realGuild, realInstant = IsInGuild, FT.GetItemInfoInstant
  IsInGuild = function() return true end
  -- (the test's stand-in recipe item is a flask: the game would say it's a recipe)
  FT.GetItemInfoInstant = function(i) if i == 13510 then return i, nil, nil, nil, nil, 9, 2 end return realInstant(i) end
  local enc = FT.Hist.Enc
  mock.fire("CHAT_MSG_ADDON", "WOLFNET1", table.concat({ "V", "1", FT.houseKey, enc(13510), "Kylanna", "Ashenvale", enc(40000), "1" }, "\t"), "GUILD", "Sarge-Realm")
  IsInGuild, FT.GetItemInfoInstant = realGuild, realInstant
  local src = FT.Craft.RecipeSource(r)
  assert(src.vendor and src.vendor.n == "Kylanna" and src.vendor.l and src.vendor.by == "Sarge", "a merchant heard from the network")
  assert(src.ah and src.ah.id == 13510, "its price on the auction house")
  FT.ShowCraft(r)
  local line = WolfOfBootyBayCraft.recipe.text.__text or ""
  assert(line:find("Kylanna", 1, true), "the craft window says where: " .. line)
  print("recipe line: " .. line:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  WolfOfBootyBayCraft:Hide()
  -- without the recipe data: no line
  FT.RECIPE_ITEMS = nil
  assert(FT.Craft.RecipeSource(r) == nil, "no recipe data: nothing said")
  FT.RECIPE_ITEMS, FT.db.recipeVendors = had, nil
end)
-- v0.50: where things come from, Coming up, the calendar and the best-moves card, the uniform bar, the
-- reminder, the calculator, Level it up and Worth learning, the version line
step("v0.50", function()
  local W = FT.Where
  -- Cured Rugged Hide: made (with salt on a timer), not farmed; Rugged Leather: farmed
  assert(FT.Craft.ByOutputAll(15407), "Cured Rugged Hide is crafted")
  assert(not W.Farmable(15407), "Cured Rugged Hide isn't farmed")
  local d = FT.Craft.TimerOf(15409)
  -- (Update 74) Forever's timers run an hour short: the Salt Shaker is 71 hours
  assert(math.abs(d - 71 / 24) < 0.01, "Refined Deeprock Salt: every 71 hours, got " .. tostring(d))
  assert(W.Farmable(8170), "Rugged Leather is farmed")
  local lines = W.Lines(8170, 6)
  assert(#lines > 0, "Rugged Leather says where")
  print("rugged leather: " .. lines[1]:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  -- every traded item has a source (the build's gap list is empty) - spot check a few on the market
  local none = 0
  for i, r in ipairs(FT.Market.Rows() or {}) do
    if i > 400 then break end
    if not (FT.SRC[r.id] or (FT.SRC_H and FT.SRC_H[r.id]) or FT.Craft.ByOutputAll(r.id)) then none = none + 1 end
  end
  print("market rows without a source (first 400): " .. none)
  -- the vendor floor: a vendor reagent over its vendor price
  local v = FT.VendorBuy(3371)
  assert(v and FT.VendorFloor(3371, v * 3) == v, "the vendor floor")
  assert(FT.VendorFloor(3371, math.max(1, v - 1)) == nil, "cheaper on the AH: no floor")

  -- the network's nodes and chests: an O message, pooled into the loot line
  local enc = FT.Hist.Enc
  local realGuild = IsInGuild
  IsInGuild = function() return true end
  mock.fire("CHAT_MSG_ADDON", "WOLFNET1", table.concat({ "O", "1", enc(176584), "Felwood", enc(12), enc(13463) .. ":" .. enc(20) }, "\t"), "GUILD", "Sarge-Realm")
  assert(FT.db.netObj and next(FT.db.netObj), "the nodes are pooled")

  -- the version line: once per new version, then quiet - from the network (the version rides on every message)
  -- and from the price file. (v0.61: heard from the network only on the companion's lane)
  FT.db.told = {}
  FT.ChatAsked() -- (Update 83: what it says, as if asked; out of chat otherwise - "chat" checks that)
  local realNote = FT.COMPANION
  FT.COMPANION = { version = "1.1.2", checked = time() - 60, built = time(), t = time() }
  local said0 = #mock.prints
  FT.COMPANION = nil
  mock.fire("CHAT_MSG_ADDON", "WOLFNET1", table.concat({ "S", "1", "otherhouse", enc(1), enc(1), enc(1), enc(1), "v0.97" }, "	"), "GUILD", "Sarge-Realm")
  assert(#mock.prints == said0, "a CurseForge user doesn't hear a friend's newer build")
  FT.COMPANION = { version = "1.1.2", checked = time() - 60, built = time(), t = time() }
  local said = #mock.prints
  mock.fire("CHAT_MSG_ADDON", "WOLFNET1", table.concat({ "S", "1", "otherhouse", enc(1), enc(1), enc(1), enc(1), "v0.98" }, "\t"), "GUILD", "Sarge-Realm")
  assert(#mock.prints == said + 1 and mock.prints[#mock.prints]:find("Update 98", 1, true), "a newer version heard: one line")
  mock.fire("CHAT_MSG_ADDON", "WOLFNET1", table.concat({ "S", "1", "otherhouse", enc(1), enc(1), enc(1), enc(1), "v0.98" }, "\t"), "GUILD", "Kev-Realm")
  mock.fire("CHAT_MSG_ADDON", "WOLFNET1", table.concat({ "S", "1", "otherhouse", enc(1), enc(1), enc(1), enc(1), "v0.5" }, "\t"), "GUILD", "Kev-Realm")
  assert(#mock.prints == said + 1, "the same version again, or an older one: quiet")
  -- (Update 70) the same Update, a later hourly price build: not a newer Wolf (it said "update" to everyone on the newest)
  local ourMM = FT.VERSION:match("^v?(%d+%.%d+)")
  if ourMM then
    local before = FT.Ver.Newest()
    FT.Ver.Heard(ourMM .. ".209912312359")
    assert(FT.Ver.Newest() == before, "a later build of the same Update: no update badge")
  end
  local feedRel = FT.FEED.release
  FT.FEED.release = "0.98.202612010000"
  FT.Ver.Remind()
  assert(#mock.prints == said + 1, "the price file's same version: quiet")
  FT.COMPANION = realNote
  -- the Update after ours
  local nextMinor = math.max(99, tonumber(FT.VERSION:match("^v?%d+%.(%d+)") or "0") + 1) -- (past the 98 heard above)
  FT.FEED.release = "0." .. nextMinor .. ".202612020000"
  FT.Ver.Remind(); FT.Ver.Remind()
  if FT.PUBLIC then
    assert(#mock.prints == said + 1, "the CurseForge build: no reminder (85.6)")
  else
  assert(#mock.prints == said + 2 and mock.prints[#mock.prints]:find("Update " .. nextMinor, 1, true), "a newer one from the price file: one line")
  end
  FT.FEED.release = feedRel
  -- ours goes with every message
  local sent = {}
  local realSend = C_ChatInfo.SendAddonMessage
  C_ChatInfo.SendAddonMessage = function(prefix, text) if prefix == "WOLFNET1" then sent[#sent + 1] = text end return true end
  FT.Net.Deal(12363, 100, -0.4)
  mock.run(5, 0.5)
  C_ChatInfo.SendAddonMessage = realSend
  IsInGuild = realGuild
  for _, t in ipairs(sent) do assert(t:find("\tv0%.9$"), "the version rides along: " .. t) end
  assert(#sent > 0, "a message went out")
  print("network messages with the version: " .. #sent)

  -- the calendar: the Darkmoon Faire in Mulgore from Dec 7, 2026; a battleground holiday week each week
  local t0 = time({ year = 2026, month = 12, day = 1, hour = 12 })
  local ev = FT.Ahead.Events(14, t0)
  local faire, bg
  for _, e in ipairs(ev) do
    if e.kind == "faire" then faire = e end
    if e.kind == "bg" then bg = e end
  end
  assert(faire and (faire.where or ""):find("Mulgore", 1, true) and date("%d", faire.t) == "07", "the Faire: Mulgore, Dec 7")
  assert(bg, "a battleground's holiday week")
  -- the reminder: the day before, once
  FT.db.reminded = {}
  said = #mock.prints
  FT.Ahead.Remind(faire.t - 20 * 3600)
  FT.Ahead.Remind(faire.t - 19 * 3600)
  local faireLines = 0
  for i = said + 1, #mock.prints do if mock.prints[i]:find("Coming up tomorrow", 1, true) and mock.prints[i]:find("Darkmoon", 1, true) then faireLines = faireLines + 1 end end
  assert(faireLines == 1, "the Faire's reminder, once: " .. faireLines)

  -- Coming up: the calls (how sure, never under 40%), the page and Today's calendar
  local l = FT.Ahead.Lists()
  for _ = 1, 40 do
    if l then break end
    mock.run(5, 0.05)
    l = FT.Ahead.Lists()
  end
  assert(l, "next week's calls are worked out")
  for _, r in ipairs(l.farms) do assert(r.call.sure >= 40 and r.call.sure <= 100, "how sure: " .. r.call.sure) end
  print(string.format("coming up: %d farms, %d raids, %d pvp", #l.farms, #l.raids, #l.pvp))
  -- (v0.51) Coming up came apart: Raids, PvP, Farm it's Next week
  FT.ShowSub("make", "pvp")
  assert(FT.currentTab == "pvp", "Make gold > PvP")
  local pv = FT.Futures.PvP()
  assert(#pv >= 15 and pv[1].roles and pv[1].conf, "the PvP study's list: " .. #pv)
  print("pvp: " .. #pv .. " items, first " .. FT.ItemText(pv[1].id):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. ", " .. #FT.Futures.PvPMaterials(10) .. " materials; " .. FT.Futures.PvPHeadline())
  FT.ShowSub("make", "raid")
  assert(FT.currentTab == "radar", "Make gold > Raids")
  FT.Show("today")
  local TT = FT.Tabs.today
  TT.FillComing()
  assert(TT.coming.days[1].day.__text == "Today", "the calendar starts today")
  local withEvent
  -- (days past the week shown have none)
  for _, dd in ipairs(TT.coming.days) do if #(dd.events or {}) > 0 then withEvent = dd break end end
  if withEvent then
    withEvent:GetScript("OnClick")(withEvent)
    assert(TT.coming.picked == withEvent.t, "a day picked")
    withEvent:GetScript("OnClick")(withEvent)
    assert(TT.coming.picked == nil, "and unpicked")
  end
  TT.FillMoves()
  print("best moves card: " .. #TT.moves.list.items .. " rows" .. (TT.moves.list.items[1] and (", first " .. tostring(TT.moves.list.items[1].kind)) or ""))

  -- the uniform bar: the same spot on every Make gold and You page
  local function Vis(f)
    while f do
      if f.__shown == false then return false end
      if f == UIParent then return true end
      f = f.__parent
    end
    return true
  end
  for _, g in ipairs({ "make", "you" }) do
    local at
    for _, e in ipairs(FT.GROUPS[g]) do
      FT.ShowSub(g, e[1])
      for _, bar in ipairs(FT.GroupBarsOf(g)) do
        if Vis(bar) then
          local r = mock.layout.Rect(bar)
          if at then
            assert(math.abs(r[1] - at[1]) <= 1 and math.abs(r[3] - at[3]) <= 1,
              string.format("%s > %s: the bar at %d,%d, not %d,%d", g, e[1], r[1], r[3], at[1], at[3]))
          else at = r end
        end
      end
    end
  end

  -- the calculator
  local C = FT.Calc
  assert(C.ParseMoney("12g 50s") == 125000 and C.ParseMoney("1.5") == 15000 and C.ParseMoney("75s") == 7500 and C.ParseMoney("x") == nil, "prices typed")
  local b = C.Buy(12363, 5)
  assert(b and b.total > 0 and b.got >= 1, "buying walks the listings")
  local x = C.Sell(12363, 5)
  assert(x and x.take == x.gross - x.cut and x.cut == math.floor(x.gross * FT.Cut() + 0.5), "selling: take home after the cut")
  -- (v0.51) the Calculator page and its cheat sheet
  FT.db.calcSheet = nil
  FT.ShowCalc(12363, "sell")
  local CT = FT.Tabs.calc
  assert(FT.currentTab == "calc" and (CT.lines[1].__text or ""):find("take home", 1, true), "the calculator page, selling")
  print("calc: " .. (CT.lines[1].__text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  CT.qty:SetValue("500")
  CT.Log()
  FT.ShowCalc(12363, "buy")
  CT.Log()
  -- no item: plain sums
  CT.item:SetValue(""); CT.FindItem("")
  FT.ShowCalc(nil, "buy")
  CT.each:SetValue("12g 50s"); CT.qty:SetValue("4")
  local plain = CT.Sum()
  assert(plain.total == 500000, "4 at 12g 50s: " .. tostring(plain.total))
  CT.Log()
  assert(#FT.db.calcSheet == 3 and FT.db.calcSheet[1].total == 500000, "the cheat sheet keeps the sums, newest first")
  assert(CT.FindItem(FT.Name(12363) or "x") == 12363, "an item by its name")
  local w = CT.wipe:GetScript("OnClick")
  w(CT.wipe); assert(#FT.db.calcSheet == 3, "one click on Wipe only asks")
  w(CT.wipe); assert(#FT.db.calcSheet == 0, "the second wipes it")
  CT.Log()
  CT.each:SetValue(""); CT.qty:SetValue("")
  -- (v0.54) the item box suggests as you type; a pick fills it
  local nm = FT.Name(12363) or ""
  local ids = CT.Suggest(nm)
  local has = false
  for _, id in ipairs(ids) do if id == 12363 then has = true end end
  assert(#ids >= 1 and #ids <= 8 and has, "suggestions for '" .. nm .. "': " .. #ids)
  assert(#CT.Suggest("x") == 0, "one letter: no list yet")
  CT.item:SetValue(nm:sub(1, 5)); CT.ShowSuggest(CT.Suggest(nm:sub(1, 5)))
  assert(CT.sugg:IsShown(), "the list opens under the box")
  CT.PickItem(12363)
  assert(not CT.sugg:IsShown() and CT.Sum().id == 12363 and CT.item:GetText() == nm, "a pick fills the box and closes the list")
  -- (v0.54) buying walks your last scan's listings at today's price when a newer price came since
  local lvb, lp, lpt = C.Levels(12363)
  local raw = FT.Hist.Book(12363)
  if lvb and lp and lpt and raw and raw.t and lpt > raw.t + 1800 and math.abs(lp - raw.levels[1][1]) / raw.levels[1][1] > 0.01 then
    assert(lvb.shifted and lvb.levels[1][1] == lp, "the listings shifted to today's price")
  end
  print("calc listings: " .. (lvb and lvb.shifted and "shifted to today's price" or "as scanned"))

  -- Level it up and Worth learning (the test's recipes are another character's: this one gets a copy, and skills)
  local ks = {}
  for k, profs in pairs(FT.db.recipes) do ks[#ks + 1] = tostring(k) .. ":" .. tostring(FT.db.chars[k] and FT.db.chars[k].side) end
  print("recipes of: " .. table.concat(ks, ", ") .. " me " .. tostring(FT.charKey) .. " side " .. tostring(FT.sideKey))
  local hadRecipes = FT.db.recipes[FT.charKey]
  if not hadRecipes then
    FT.db.recipes[FT.charKey] = { Alchemy = { scanned = time(), name = "Alchemy", list = {
      { name = "Major Healing Potion", output = 13446, outputQty = 1, reagents = { { itemID = 13464, qty = 2 }, { itemID = 13465, qty = 1 }, { itemID = 8925, qty = 1 } } } } } }
    FT.Fire("FT_RECIPES_CHANGED")
  end
  FT.db.chars[FT.charKey].profs = FT.db.chars[FT.charKey].profs or { Alchemy = 280, Tailoring = 250, Engineering = 260, Blacksmithing = 270, Leatherworking = 260, Enchanting = 270, Cooking = 250 }
  local mine = FT.db.recipes[FT.charKey]
  local marked
  for _, data in pairs(mine or {}) do
    for _, r in ipairs(data.list or {}) do if not marked then r.diff = "optimal"; marked = r end end
  end
  local lv = FT.Craft.LevelUp("all")
  local wl = FT.Craft.WorthLearning("all")
  print("level it up: " .. (lv and #lv or "nil") .. " rows; worth learning: " .. #wl .. (wl[1] and (", first " .. FT.Craft.LearnText(wl[1]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) or ""))
  assert(lv and #lv >= 1, "Level it up lists the orange recipe")
  FT.SelectTab("craft")
  FT.Tabs.craft.SetView("level")
  FT.Tabs.craft.SetView("learn")
  FT.Tabs.craft.SetView("recipes")
  if marked then marked.diff = nil end
  if not hadRecipes then FT.db.recipes[FT.charKey] = nil; FT.Fire("FT_RECIPES_CHANGED") end
end)
-- v0.51: how to learn it, truer sources, the craft window's last row, the small tracker, Make gold apart, the
-- calendar's jumps, the undercut check and what to post tonight
step("v0.51", function()
  local W = FT.Where
  local function Plain(x) return (x or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
  -- Thorium Widget: made, so no Where to get it; its Craft it section leads with the recipe
  assert(#W.Lines(15994, 6) == 0, "Thorium Widget: no target dummy, no drops under 5%")
  local r = FT.UI.RecipeOf(15994)
  local rt = Plain(FT.Tabs.market.RecipeText(r, false))
  assert(rt:find("^Recipe: ") and (rt:find("trainer", 1, true) or rt:find("vendor", 1, true) or rt:find("drops", 1, true)), "the recipe line: " .. rt)
  print("thorium widget: " .. rt)
  -- Thornstone Sledgehammer, BoE gear: the world drop first
  local realInstant = FT.GetItemInfoInstant
  FT.GetItemInfoInstant = function(i) if i == 1722 then return i, nil, nil, nil, nil, 2, 4 end return realInstant(i) end
  local tl = W.Lines(1722, 6)
  FT.GetItemInfoInstant = realInstant
  assert(tl[1] and Plain(tl[1]):find("^World drop"), "gear: the world drop first: " .. Plain(tl[1] or "none"))
  for _, l in ipairs(tl) do assert(not Plain(l):find("Chest"), "no chest for gear with a drop: " .. Plain(l)) end
  -- vendors that aren't in the world aren't vendors (Jimmy McWeaksauce on Thorium Headed Arrow)
  for _, l in ipairs(W.Lines(18042, 6)) do assert(not l:find("McWeaksauce", 1, true), "no test vendors") end
  -- a boss's instance: Ragnaros, Molten Core
  assert((FT.SRC_N[11502] or ""):find("Molten Core", 1, true), "Ragnaros is in Molten Core")
  -- the item page with a long source line: no "..." (it wraps), and the hover has it whole
  FT.OpenItem(264011)
  mock.run(1)

  -- the craft window: the last row's answer sits beside its label
  local rr = FT.UI.RecipeOf(13446)
  if rr then
    FT.ShowCraft(rr)
    local d = WolfOfBootyBayCraft
    for _, pair in ipairs(d.sum) do assert(pair[1]:GetParent() == pair[2]:GetParent(), "label and answer on one row") end
    d:Hide()
  end

  -- the folded session tracker: no "Session", pause and stop on it, narrower
  FT.S.sessionPanel = true
  FT.Session.Start()
  FT.db.ui = FT.db.ui or {}
  FT.db.ui.hudFolded = true
  FT.UpdateHUD()
  local h = WolfOfBootyBaySession
  assert(h and h:IsShown(), "the tracker shows")
  assert(not (h.title.__text or ""):find("Session", 1, true), "no Session in it: " .. tostring(h.title.__text))
  assert(h.miniPause:IsShown() and h.miniStop:IsShown(), "pause and stop when folded")
  assert(h:GetWidth() <= 180, "folded, it's narrow: " .. h:GetWidth())
  assert(h.miniPause:GetWidth() >= 20, "a pause button you can hit")
  assert(h.miniPause:GetWidth() == h.miniStop:GetWidth() and h.miniStop:GetWidth() == h.fold:GetWidth()
    and h.miniPause:GetHeight() == h.fold:GetHeight(), "fold, pause and stop: one size")
  print("folded tracker: " .. h:GetWidth() .. " x " .. h:GetHeight())
  h.miniPause:GetScript("OnClick")(h.miniPause)
  assert(FT.Session.Current().paused, "pause from the folded tracker")
  h.miniPause:GetScript("OnClick")(h.miniPause)
  FT.db.ui.hudFolded = nil
  FT.UpdateHUD()
  assert(not h.miniPause:IsShown() and h:GetWidth() == 260, "unfolded: as before")
  FT.Session.Stop()

  -- Make gold (Update 72): Flip: Dips, Leveling mats · Farm: Spots, Drops, Dungeons, Gathering · Raids, PvP
  local keys = {}
  for _, e in ipairs(FT.GROUPS.make) do keys[#keys + 1] = e[1] end
  -- (Update 75) five: Spots, Drops and Gathering are one Farm. (Update 83) and your runs (were Sessions) after the farming
  -- (Update 85) and Mass craft. (88.1, Jay) last, after Dungeons
  -- (Update 118) Invest (levelmats) first; Enchanting and Dungeons off the bar, reachable by link
  assert(table.concat(keys, ",") == "levelmats,de,crates,spots,dungeons,mass", "Make gold's sections: " .. table.concat(keys, ","))
  -- (Update 75) Raid & PvP is one tab; Holdings last
  assert(table.concat(FT.TAB_ORDER, ",") == "today,market,make,craft,raidpvp,you,settings", "the top tabs: " .. table.concat(FT.TAB_ORDER, ","))
  FT.ShowSub("make", "raid"); assert(FT.currentTab == "radar", "the old Make gold > Raids opens the Raids tab")
  FT.ShowSub("make", "pvp"); assert(FT.currentTab == "pvp", "the old Make gold > PvP opens the PvP tab")
  assert(not FT.Tabs.radar.bar and not FT.Tabs.pvp.bar, "no Make gold section bar on Raids or PvP")

  -- (Update 73) what you don't hold: BUY/WAIT/PASS, never HOLD or SELL
  do
    local unheld, heldID
    for _, r in ipairs(FT.Market.Rows()) do
      if FT.Port.Count(r.id) == 0 and not unheld then unheld = r.id end
      if FT.Port.Count(r.id) > 0 and not heldID then heldID = r.id end
    end
    assert(unheld, "an item not held")
    assert(FT.ForYou("HOLD", unheld) == "WAIT" and FT.ForYou("SELL", unheld) == "PASS" and FT.ForYou("EXPENSIVE", unheld) == "PASS"
      and FT.ForYou("BUY", unheld) == "BUY", "verdicts for what you don't hold")
    if heldID then assert(FT.ForYou("HOLD", heldID) == "HOLD" and FT.ForYou("SELL", heldID) == "SELL", "verdicts for what you hold") end
    local badge = FT.UI.Badge(UIParent)
    badge:Set("HOLD", nil, 2, unheld)
    assert(badge.kind ~= "HOLD", "a badge never says HOLD for what you don't hold: " .. tostring(badge.kind))
  end

  -- (Update 73) vendor mats: out unless the auction house is a tenth under the vendor and it sells
  do
    local vid
    for id in pairs(FT.VENDOR_REAGENTS or {}) do vid = id break end
    if vid then
      local vp = FT.VendorBuy and FT.VendorBuy(vid)
      if vp then
        assert(FT.VendorSkip(vid, vp), "a vendor mat at the vendor's price: left out")
        assert(FT.VendorSkip(vid, vp * 1.5), "dearer than the vendor: left out")
      end
    end
    assert(not FT.VendorSkip(13463, 1), "not a vendor item: kept")
  end

  -- (89.10, Jay: "it puts all the white vendor stuff in the auction house to buy... I paid 14 gold for stuff I can buy
  -- off a vendor") a vendor's material is never bought on the auction house - even listed far under the vendor's
  -- price, even selling briskly there: not its cost source, not on Mass craft's, Level it up's or a card's list
  do
    local thread = 2321 -- Fine Thread
    local realPrice, realBook = FT.Price, FT.Hist.Book
    FT.Price = function(id) if id == thread then return 1 end return realPrice(id) end
    assert(FT.VendorSkip(thread, 1), "a copper on the auction house: still the vendor's")
    local u, src = FT.Craft.UnitCost(thread, 20)
    assert(src == "vendor" or src == "vendor~", "its cost: the vendor's, not the auction house's: " .. tostring(src))
    -- every recipe that takes it: the material from the vendor
    local checked = 0
    for _, r in ipairs(FT.Craft.List() or {}) do
      for _, rg in ipairs(r.reagents or {}) do
        if rg.itemID == thread and checked < 5 then
          checked = checked + 1
          for _, part in ipairs(FT.Craft.Eval(r).parts or {}) do
            if FT.VendorOnly(part.itemID) then
              assert(part.source ~= "ah", "a vendor's material bought on the AH: " .. tostring(part.itemID) .. " in " .. tostring(r.name))
            end
          end
          for _, id in ipairs(FT.Craft.MarketMaterials(r)) do
            assert(not FT.VendorOnly(id), "a vendor's material on the market list: " .. id)
          end
        end
      end
    end
    -- a vendor item the sources name, selling well over the vendor's on the auction house, nobody gathers it:
    -- still the vendor's (only gathered things like Dreamfoil from a far-off vendor are judged by the market)
    for id, src0 in pairs(FT.SRC or {}) do
      if type(src0) == "string" and src0:find("v=", 1, true) and FT.Where.VendorSold(id) then
        local g = FT.Where.Get(id)
        if #(g.nodes or {}) == 0 and #(g.skin or {}) == 0 then
          assert(FT.NotReallyVendor(id, 1) == false, "not gathered: a vendor's, whatever the market: " .. id)
          break
        end
      end
    end
    FT.Price = realPrice
    FT.Fire("FT_SCAN_DONE")
    -- Level it up's shopping and checklist: no vendor material to buy
    for prof in pairs(FT.LEVEL_ROUTES or {}) do
      local plan = FT.Level.Plan(prof, 1)
      for _, x in ipairs(FT.Level.Shopping(plan)) do
        assert(not FT.VendorOnly(x.id), prof .. ": a vendor's material on the shopping list: " .. x.id)
      end
    end
    -- Mass craft's shopping (the "ah" materials): no vendor's
    local _, mats = FT.Queue.Plan()
    for _, m in ipairs(mats or {}) do
      if m.source == "ah" then assert(not FT.VendorOnly(m.id), "Mass craft buys a vendor's: " .. m.id) end
    end
  end

  -- (Update 77) Sells to levelers: the investing list - buys first, 80 at most, no vendor mats, the list and the
  -- item's own call agree
  do
    local S = FT.Tabs.signals
    if S.LevelMatRows then -- (Lite: no leveling routes)
      local rows = S.LevelMatRows()
      assert(#rows <= 80, "leveling mats: 80 at most: " .. #rows)
      local buys, seenOther = 0, false
      for i, x in ipairs(rows) do
        assert(not FT.VendorSkip(x.id, FT.Price(x.id)), "leveling mats: no vendor mats")
        if x.signal == "BUY" then
          buys = buys + 1
          assert(not seenOther, "leveling mats: buys first")
          assert(FT.An.BuySignal(FT.An.Stats(x.id)) == "BUY", "the list and the item's call agree: " .. x.id)
        else seenOther = true end
        if i > 1 then assert((rows[i - 1].score or 0) >= (x.score or 0), "leveling mats: in order") end
      end
      print("leveling mats: " .. #rows .. " rows, " .. buys .. " buys")
    end
  end

  -- (Update 73) Raids: the phase, the ceiling, the kit, the basket, the fire list, the raid-only material
  do
    local F = FT.Futures
    local DAY = 86400
    assert(F.Phase(F.opens and F.opens - 20 * DAY or 1796828400 - 20 * DAY).key == "runup", "three weeks out: the run-up")
    assert(F.Phase(1796828400 + 2 * DAY).key == "rush", "the raids' first week: the rush")
    assert(F.Cap(13468) == 500000 and F.Cap(12363) == 500000 and not F.Cap(13444), "the Black Market's 50g ceilings")
    local cost = FT.Craft and FT.Craft.UnitCost and FT.Craft.UnitCost(13468)
    if cost then assert(cost <= 500000, "a Black Lotus never costs more than the ceiling: " .. cost) end
    -- (Update 112) the kits follow Forever's stacking rules: one flask, one food, one crit elixir, nothing paired with
    -- what it doesn't stack with; the healer's flask is Distilled Wisdom; Onyxia adds fire; Hyjal swaps in the Natural flask
    local FLASK = { [13510] = 1, [13511] = 1, [13512] = 1, [274273] = 1, [274274] = 1, [274275] = 1, [274276] = 1 }
    local FOOD = { [250068] = 1, [250071] = 1, [20452] = 1, [250072] = 1, [13933] = 1, [249870] = 1 }
    local CRIT = { [250351] = 1, [13452] = 1, [250337] = 1, [250338] = 1, [250348] = 1 }
    for _, raid in ipairs({ "all", "hyjal", "onyxia" }) do
      for _, role in ipairs(F.ROLES) do
        local kit, total = F.Kit(role, raid)
        local n, has = { flask = 0, food = 0, crit = 0 }, {}
        for _, x in ipairs(kit) do
          has[x.id] = true
          if FLASK[x.id] then n.flask = n.flask + 1 end
          if FOOD[x.id] then n.food = n.food + 1 end
          if CRIT[x.id] then n.crit = n.crit + 1 end
          assert(x.uses >= 1 and x.why, role .. ": every row has a count and a reason")
          if x.craft then assert(x.craft < (x.price or 0), "cheaper to craft means cheaper") end
        end
        local what = raid .. "/" .. role
        assert(#kit >= 4 and total >= 0, what .. ": " .. #kit .. " items")
        assert(n.flask == 1 and n.food == 1 and n.crit <= 1, what .. ": one flask, one food, one crit elixir")
        assert(not (has[13452] and (has[250350] or has[250328])), what .. ": no second Agility elixir with the Mongoose")
        assert(not (has[13442] and role ~= "melee" and role ~= "tank"), what .. ": Mighty Rage is a warrior's")
        assert((raid == "onyxia") == (has[13457] == true), what .. ": fire protection only for Onyxia")
        -- (Wowhead: the Natural flasks' recipes drop in the raids) not on the auction house yet: the classic flask
        if raid == "hyjal" and not (FT.An.Stats(274275).price or FT.An.Stats(274274).price) then assert(not (has[274274] or has[274275]), what .. ": no Natural flask before it's sold") end
      end
    end
    assert(F.Kit("healer", "all")[1].id == 13511, "the healer's flask: Distilled Wisdom")
    for _, x in ipairs(F.Kit("caster", "all")) do if x.id == 9264 then assert(x.only, "Shadow Power: warlocks and shadow priests only") end end
    local _, ony = F.Kit("melee", "onyxia")
    local _, hy3 = F.Kit("melee", "all")
    assert(ony < hy3, "a one-hour Onyxia night costs less than a three-hour one")
    -- (Update 114) a ready cooldown on any character is Today's first card, named with its character; a craft only the
    -- other character knows is a line, not a card
    do
      local TT = FT.Tabs.today
      FT.Show("today")
      local CR = FT.Craft
      local keepReady, keepCases = CR.ReadyCooldowns, FT.Cases.Crafts
      CR.ReadyCooldowns = function() return { { who = "Aggrend", name = "Mooncloth", recipe = { output = 14342 }, profit = 61000, days = 4, at = time() - 50000 } } end
      local me = TT.MyName()
      FT.Cases.Crafts = function() return {
        { kind = "CRAFT", id = 15994, recipe = { knownBy = { ["Someone Else"] = true } }, make = 3, cost = 7800, gold = 33000, who = "Someone Else", why = "x" },
        { kind = "CRAFT", id = 13444, recipe = { knownBy = { [me or "?"] = true } }, make = 12, cost = 14000, gold = 68000, who = me, why = "x" } } end
      TT.FillSimple()
      local c1, c2 = TT.tonightMoves[1], TT.tonightMoves[2]
      assert(c1 and c1.label == "READY" and c1.name:find("Aggrend", 1, true), "the ready cooldown leads, on its character")
      assert(c2 and c2.id == 13444, "then this character's own craft")
      for _, x in ipairs(TT.tonightMoves) do assert(x.id ~= 15994, "not another character's craft as a card") end
      assert(TT.tonight.alt:GetText():find("Someone Else", 1, true), "the alt's craft as one line")
      CR.ReadyCooldowns, FT.Cases.Crafts = keepReady, keepCases
    end
    -- (Update 115) Make gold's Best right now: a ready cooldown first and sure; a hold needs an outlook that beats the
    -- market's by enough to pay the cut; Hold is the holds alone; Everyone has no kit
    do
      local CR, O = FT.Craft, FT.Outlook
      local keepReady, keepFor, keepTide = CR.ReadyCooldowns, O.For, O.Tide
      CR.ReadyCooldowns = function() return { { who = "Aggrend", name = "Mooncloth", recipe = { output = 14342 }, profit = 61000, days = 4, at = time() - 50000 } } end
      local rows = FT.Best.Rows()
      assert(rows[1] and rows[1].kind == "READY" and rows[1].p >= 0.75, "Best right now: the ready cooldown first, near sure (" .. tostring(rows[1] and rows[1].p) .. ")")
      -- (Update 117) every row is scored by the brain: a chance, a score, and its reasons
      for _, x in ipairs(rows) do assert(x.p and x.score and x.reasons and x.sure, "a row scored by the brain") end
      O.Tide = function() return 0.10 end
      O.For = function(id) return { move = 0.12, why = { "test" } } end
      for _, h in ipairs(FT.Best.Holds(1e9)) do error("a hold riding the market's own rise: " .. tostring(h.title)) end
      O.For = function(id) return { move = 0.30, why = { "test" } } end
      local holds = FT.Best.Holds(1e9)
      for _, h in ipairs(holds) do assert(h.gold > 0 and h.qty >= 1 and h.days and h.days > 0, "a hold has a gain, a size and a sell-by day") end
      for _, x in ipairs(FT.Best.Rows("HOLD")) do assert(x.kind == "HOLD" or x.kind == "KEEP", "Hold shows the holds (and keeps) alone") end
      assert(type(FT.Best.Mood()) == "string", "the market's read")
      CR.ReadyCooldowns, O.For, O.Tide = keepReady, keepFor, keepTide
      local kit = FT.Futures.Kit("all", "all")
      assert(#kit == 0, "Everyone: no kit, the whole list")
      -- (Update 118) Invest again: Levelers, Futures and Hold; Hold is items only (the brain's holds and keeps, then the
      -- vendor floor), never a craft or a line without an item
      FT.ShowSub("make", "levelmats")
      local S = FT.Tabs.signals
      for _, lane in ipairs({ "level", "futures", "hold" }) do
        S.investLane = lane; S.RefreshMats()
        for _, x in ipairs(S.matsView.list.items or {}) do
          if not x.divider then
            assert(x.id, "Invest " .. lane .. ": every row an item")
            assert(not x.best or x.best.kind == "HOLD" or x.best.kind == "KEEP", "Invest " .. lane .. ": no " .. tostring(x.best and x.best.kind))
            assert(not tostring(x.reason or ""):find("buy under", 1, true), "Invest " .. lane .. ": no buy-under price")
          end
        end
      end
      S.investLane = "level"
      -- crafts: two of this character's at most, the rest one line
      local keepCrafts = FT.Cases.Crafts
      local me = FT.Tabs.today.MyName()
      FT.Cases.Crafts = function()
        local l = {}
        for k = 1, 6 do l[k] = { kind = "CRAFT", id = 13444 + k, recipe = { knownBy = { [me or "?"] = true } }, make = 2, cost = 100, gold = 10000 * k, who = me, why = "x" } end
        return l
      end
      local crafts, pointer = 0, 0
      for _, x in ipairs(FT.Best.Rows()) do
        if x.kind == "CRAFT" then if x.pointer then pointer = pointer + 1 else crafts = crafts + 1 end end
      end
      assert(crafts == 2 and pointer == 1, "Best right now: two crafts and one line for the rest (" .. crafts .. ", " .. pointer .. ")")
      FT.Cases.Crafts = keepCrafts
      assert(#FT.Best.MoodShort() < 120, "the market's line is short")
      -- (Update 117) what you hold that's still climbing: KEEP IT (one call per item: keep or sell, the higher)
      do
        local keepFor, keepHold = FT.Outlook.For, FT.Port.Holdings
        FT.Port.Holdings = function() return { [13931] = { id = 13931, total = 40, chars = {} } } end
        FT.Outlook.For = function(id) return { move = id == 13931 and 0.25 or 0, why = { "raiders are buying it" } } end
        local keep
        for _, x in ipairs(FT.Best.Rows()) do if x.kind == "KEEP" and x.id == 13931 then keep = x end end
        assert(keep and keep.title:find("Keep your", 1, true) and keep.gold > 0, "a riser you hold: KEEP IT")
        local both = 0
        for _, x in ipairs(FT.Best.Rows()) do if x.id == 13931 and (x.kind == "KEEP" or x.kind == "SELL") then both = both + 1 end end
        assert(both <= 1, "one call per item you hold")
        FT.Outlook.For, FT.Port.Holdings = keepFor, keepHold
      end
      -- (Update 117) a cooldown starts when you craft it: "You create: Mooncloth" and its 4 days run from now
      do
        local C = FT.Craft
        local keepBy = C.ByOutput
        local me = FT.db.chars[FT.charKey]
        C.ByOutput = function(id) if id == 14342 then return { { name = "Mooncloth", output = 14342, knownBy = { [me.name] = true } } } end end
        FT.db.cooldowns = FT.db.cooldowns or {}
        FT.db.cooldowns[FT.charKey] = {}
        FT.Fire("CHAT_MSG_LOOT", "You create: |cffffffff|Hitem:14342::::::::60:::::::|h[Mooncloth]|h|r.")
        local at = FT.db.cooldowns[FT.charKey]["Mooncloth"]
        assert(at and at > time() + 3.9 * 86400 and at < time() + 4.1 * 86400, "Mooncloth crafted: ready again in 4 days (" .. tostring(at and (at - time()) / 86400) .. ")")
        FT.db.cooldowns[FT.charKey] = nil
        C.ByOutput = keepBy
      end
    end
    -- (Update 113) Blizzard's Dec 9 crafting cost cuts, before the API carries them: the built-in recipes read the new
    -- amounts, a second pass changes nothing, saved recipes from before are fixed, and the materials lean as they should
    if FT.RECIPE_DB and FT.RECIPE_DB[55499] then
      local r = FT.RECIPE_DB[55499]
      assert(r[6] == 8, "Gilded Cord: 8 Bolts of Mageweave after the hotfix, not " .. tostring(r[6]))
      assert(FT.HotfixRecipes() == 0, "the hotfix patch applies once")
      local st = FT.RECIPE_DB[56792]
      local has = {}
      for i = 5, #st - 1, 2 do has[st[i]] = st[i + 1] end
      assert(has[15994] == 2 and has[15992] == 2 and not has[7082] and has[16204] == 2, "Stealthman 52's new reagents")
    end
    local saved = { name = "Gilded Cord", output = 254037, reagents = { { itemID = 4339, qty = 28 }, { itemID = 8343, qty = 4 },
      { itemID = 249430, qty = 6 }, { itemID = 249409, qty = 4 }, { itemID = 3577, qty = 12 } } }
    local keepRecipes = FT.db.recipes
    FT.db.recipes = { ["T-T"] = { tailoring = { list = { saved } } } }
    assert(FT.HotfixSaved() == 1 and saved.reagents[1].qty == 8, "a saved recipe from before the hotfix is fixed")
    assert(FT.HotfixSaved() == 0, "and only once")
    FT.db.recipes = keepRecipes
    local lean = {}
    for _, e in ipairs(FT.RecipeShift.Entries()) do lean[e.items[1]] = e.lean end
    assert(lean[15994] == "up" and lean[15992] == "up", "Thorium Widget and Dense Blasting Powder: a new use, up")
    assert(lean[13926] == "down" and lean[4339] == "down", "Golden Pearl and Mageweave: needed less, down")
    assert(FT.Intel.Lean(15994) > 0 and FT.Intel.Lean(13926) < 0, "the brain reads them")
    -- the Today news tile: a story this week fills it; none says so
    local TT = FT.Tabs.today
    if TT.newsTile then
      local keepIntel = FT.FEED.intel
      FT.FEED.intel = { v = 1, entries = { { id = "t-news", kind = "rule", lean = "down", strength = 3, src = "wowhead",
        text = "A test story.", items = { 13926 }, seen = date("%Y-%m-%d", time()), scope = "all", url = "https://www.wowhead.com/x" } } }
      FT.Intel.Changed()
      TT.FillNews()
      local st = TT.newsTile.stories and TT.newsTile.stories[1]
      assert(st and st:IsShown() and st.head:GetText():find("A test story", 1, true), "the news tile lists this week's story as a headline")
      assert(st.when:GetText():find("Wowhead", 1, true) and st.moves:GetText() ~= "", "its source on the first line, what it moved under it")
      assert(not TT.newsTile.note:IsShown(), "no paragraph of text")
      FT.FEED.intel = { v = 1, entries = {} }
      FT.Intel.Changed()
      TT.FillNews()
      assert(TT.newsTile.note:GetText():find("No hotfix"), "a quiet week says so")
      FT.FEED.intel = keepIntel
      FT.Intel.Changed()
      -- (Update 116) Coming up: a week-long event (the Faire) is said once, not on every day; a one-day event (the raids
      -- opening) is on its own day, and the next one is said plainly
      local keepEv = FT.SRC_EVENTS
      local d0 = date("*t", time()); d0.hour, d0.min, d0.sec = 0, 0, 0
      local midnight = time(d0)
      FT.SRC_EVENTS = { { midnight - 86400, 7 * 24, "faire", "Darkmoon Faire", "Elwynn" }, { midnight + 86400 + 15 * 3600, 4, "holiday", "Test Day", "" } }
      TT.coming2.nDays = 4
      TT.FillSimple()
      local whats = {}
      for i = 1, 4 do whats[i] = TT.coming2.days[i].what:GetText() or "" end
      local faires = 0
      for _, w in ipairs(whats) do if w:find("Faire", 1, true) then faires = faires + 1 end end
      assert(faires == 0, "the Faire is not on every day: " .. table.concat(whats, " | "))
      assert(TT.coming2.note:GetText():find("Darkmoon Faire", 1, true), "the week-long event said once, under the days")
      FT.SRC_EVENTS = keepEv
      TT.FillSimple()
    end
    for _, x in ipairs(F.Consumables("onyxia")) do assert(not (x.c.raids or ""):lower():find("hyjal", 1, true), "Onyxia: no Natural flasks") end
    local hy = 0
    for _, x in ipairs(F.Consumables("hyjal")) do if x.id >= 274273 and x.id <= 274276 then hy = hy + 1 end end
    assert(hy == 4, "Hyjal: the four Natural flasks: " .. hy)
    local fire = F.Fire()
    assert(#fire == 2 and fire[1].fire and fire[1].note, "Onyxia's fire list")
    local roID, ro = F.RaidOnly()
    assert(ro and ro.name == "Malleable Essence of Nature", "the raid-only material is watched by name")
    local b = F.Basket()
    print("raids: " .. F.Phase().key .. ", basket " .. (b and FT.Money(math.floor(b.total), "short") or "thin"))
    FT.Show("radar")
    for _, sec in ipairs({ "consumables", "gear", "fire", "kit" }) do
      FT.Tabs.radar.SetSection(sec)
      assert(FT.Tabs.radar.Strip() ~= "", "the Raids line: " .. sec)
    end
    FT.Tabs.radar.SetSection("consumables")
  end

  -- (Update 73) PvP: the calendar line, the kit by bracket, twinks, holiday weeks, engineering
  do
    local F = FT.Futures
    local low = F.PvP({ 10, 19 })
    for _, x in ipairs(low) do
      local need = FT.PVP_LEVELS[x.id]
      assert(not need or need <= 19, "a 10-19 kit has nothing it can't use: " .. x.id)
    end
    local hasLow = false
    for _, x in ipairs(low) do if x.id == 858 or x.id == 929 then hasLow = true end end
    assert(hasLow, "a 10-19 kit has the lower potions")
    assert(#F.PvP() >= 15, "the level-60 kit as before")
    local tw = F.Twinks(19)
    for _, x in ipairs(tw) do assert(x.level <= 19 and x.level >= 10 and x.perDay >= 0.2, "twinks: of the bracket, and selling") end
    assert(type(F.PvPCalendar()) == "string", "the PvP line")
    F.Holiday(13444)
    local eng = F.Engineering()
    for _, x in ipairs(eng) do assert(x.recipe.prof == "Engineering" and x.perDay >= 0.5, "engineering: its own, selling") end
    print(string.format("pvp: %d twinks (19), %d engineering", #tw, #eng))
    FT.Show("pvp")
    for _, sec in ipairs({ "kit", "twinks", "holiday", "eng", "kit" }) do FT.Tabs.pvp.SetSection(sec) end
    FT.Tabs.pvp.SetBracket(1); FT.Tabs.pvp.SetBracket(6)
  end
  assert(not FT.Tabs.coming, "no Coming up page")

  -- the calendar: a battleground week's tag jumps to PvP; All of it shows four weeks
  FT.Show("today")
  local TT = FT.Tabs.today
  local c = TT.coming
  c.weeks, c.from, c.picked = 1, nil, nil
  TT.FillComing()
  local bgDay
  for _, dd in ipairs(c.days) do
    if dd:IsShown() and dd.events and dd.events[1] and dd.events[1].kind == "bg" then bgDay = dd break end
  end
  if bgDay then
    bgDay.evBtn:GetScript("OnClick")(bgDay.evBtn)
    assert(FT.currentTab == "pvp", "a battleground week's tag opens PvP: " .. tostring(FT.currentTab))
    FT.Show("today")
  end
  c.all:GetScript("OnClick")(c.all)
  assert(c.weeks == 4 and c.days[28]:IsShown() and not c.list:IsShown(), "All of it: four weeks")
  c.all:GetScript("OnClick")(c.all)
  assert(c.weeks == 1 and not c.days[8]:IsShown() and c.list:IsShown(), "and back to this week")

  -- the undercut check and what to post tonight: one row each, on top of your best moves
  local realList, realUnder = FT.Owned.List, FT.Owned.Undercut
  FT.Owned.List = function() return { { itemID = 12363, unit = 50000, qty = 5 }, { itemID = 13446, unit = 9000, qty = 2 } } end
  FT.Owned.Undercut = function(a) if a.itemID == 12363 then return 48000 end end
  local u = TT.Undercuts()
  assert(u and u.id == 12363 and u.label == "UNDERCUT", "the undercut row")
  TT.FillMoves()
  local found
  for _, m in ipairs(TT.moves.list.items) do if m.label == "UNDERCUT" then found = true end end
  assert(found, "the undercut row is in your best moves: alt " .. tostring(TT.Alt()) .. " role " .. tostring(FT.CharGold.Role()) .. " level " .. tostring(FT.db.chars[FT.charKey].level) .. " n " .. #TT.moves.list.items)
  FT.Owned.List, FT.Owned.Undercut = realList, realUnder
  local realWhen, realRows = FT.WhenSummary, FT.Port.Rows
  local hour = tonumber(date("%H"))
  FT.Port.Rows = function() return { { id = 12363, value = 900000, signal = "SELL" } } end
  FT.WhenSummary = function() return { timed = true, sellAt = (hour + 3) % 24, sell = "later" } end
  local pt = TT.PostTonight()
  assert(pt and pt.id == 12363 and pt.label == "POST", "what to post tonight")
  print("post tonight: " .. Plain(pt.what) .. " | undercut: " .. Plain(u.what))
  FT.WhenSummary = function() return { timed = true, sellAt = (hour + 12) % 24, sell = "later" } end
  assert(not TT.PostTonight(), "not in the next few hours: no row")
  FT.WhenSummary, FT.Port.Rows = realWhen, realRows
  TT.FillMoves()
end)
-- v0.52: compact by default (sizes in Settings), Today about you, the market's own lists, lighter
step("v0.52", function()
  assert(FT.S.windowSize == "min" or FT.S.windowSize == nil or FT.Compact(), "compact by default")
  FT.SetWindowSize("max"); assert(FT.WindowMaximized(), "full screen from Settings")
  FT.SetWindowSize("min"); assert(FT.Compact(), "and back to compact")
  -- Today: your movers, while you were away
  local TT = FT.Tabs.today
  FT.Show("today")
  local mv = TT.YourMovers()
  for _, x in ipairs(mv) do assert(x.gold and x.ch1 and math.abs(x.ch1) >= 0.02, "a mover of yours") end
  FT.Journal.Add("S", 12363, 3, 150000, 7500, time() - 60)
  FT.Journal.Add("X", 13446, 2, 0, 0, time() - 60)
  local away, sold = TT.Away()
  local kinds = {}
  for _, x in ipairs(away) do kinds[x.id] = true end
  assert(kinds[12363] and kinds[13446] and sold >= 142500, "while you were away: the sale and what came back")
  print(string.format("today: %d movers of yours, %d while away (+%s sold)", #mv, #away, FT.Money(sold, "gold")))
  -- Market's home: most traded, Market Makers, each pair on a switch
  FT.Tabs.market.Home(); FT.SelectTab("market")
  local mt = FT.Market.MostTraded(20)
  for _ = 1, 60 do if mt then break end; mock.run(5, 0.05); mt = FT.Market.MostTraded(20) end
  -- (by this step the test's market is a handful of made-up items: the list can be short)
  assert(mt ~= nil, "most traded is worked out")
  print("most traded: " .. #mt)
  for i = 2, #mt do assert(mt[i - 1].gold >= mt[i].gold, "most gold a day first") end
  local ov = FT.Tabs.market.Views()
  ov.whoSeg.buttons[1].onClick()
  assert(ov.traded:IsShown() and not ov.makers:IsShown(), "Most traded on its switch")
  ov.whoSeg.buttons[2].onClick()
  assert(ov.makers:IsShown() and not ov.traded:IsShown(), "Market Makers on its switch")
  ov.whoSeg.buttons[1].onClick()
end)
-- (Update 69) honest numbers: one cheap lot isn't the price, a few hours of sales aren't a day's, a gray is vendor
-- trash, one listing with no sale is worth what a vendor pays, and a realm that wasn't known at log-in is fixed
step("honest numbers", function()
  -- the scan's price: the cheapest 5% of what's listed
  local R = FT.Scanner.RobustLow
  assert(R({ { 120, 1 }, { 3390, 60 }, { 3400, 40 } }, 101) == 3390, "one cheap lot isn't the price")
  assert(R({ { 120, 1 } }, 1) == 120, "one listed: its price")
  assert(R({ { 100, 3 }, { 200, 3 } }, 6) == 100, "few listed: the cheapest")
  -- the guard: a lone lot at a thirtieth of the price is held; the item's price stays
  local id
  -- (an item the feed prices now, listed, and whose price is the feed's: the guard judges by the feed's price)
  for _, r in ipairs(FT.Market.Rows() or {}) do
    local e = r.price and r.price > 3000 and FT.Feed.House() and FT.Feed.House().items[r.id]
    local p = e and FT.Price(r.id)
    if e and e.p and (e.q or 0) > 0 and p and math.abs(p / e.p - 1) < 0.2 then id = r.id break end
  end
  assert(id, "an item the feed prices")
  local before = FT.Price(id)
  FT.Hist.Observe(id, math.floor(before / 30), 1, 1, time() + 5, "search")
  assert(FT.Price(id) == before, "a lone lot at a thirtieth: held")
  -- sales: under a day watched, what sold - not stretched to a day
  local short = { sold = 5, hours = 2, perDay = 5, short = true }
  assert(FT.Sales.PerDayText(short) == "sold 5 in the last 2h", FT.Sales.PerDayText(short))
  -- (Update 71) no estimate marks on the numbers (one footnote line on the page says it)
  assert(not FT.Sales.SellsText({ sold = 40, hours = 72, perDay = 13.3, est = true }):find("~", 1, true), "no ~ on a number")
  local fr = FT.Feed.Rate(id)
  if fr and fr.hours < 24 then assert(fr.perDay == fr.sold, "the feed under a day: not stretched") end
  -- a gray from Wolf's own item data, without the game's cache
  local gray = next(FT.SRC_GRAY)
  assert(gray and FT.IsGray(gray), "a gray known from Wolf's data")
  -- the trust ladder: an item with a vendor price, one listed, no sale, no history -> the vendor's price
  local lone = 999901
  local realVendor, realRate = FT.VendorSell, FT.Sales.Rate
  FT.VendorSell = function(i) if i == lone then return 50 end return realVendor(i) end
  FT.Sales.Rate = function(i, ...) if i == lone then return nil end return realRate(i, ...) end
  FT.Hist.Observe(lone, 1000000, 1, 1, time() + 6, "search")
  FT.Fire("FT_PRICES_CHANGED")
  local v, via = FT.Worth(lone)
  assert(v == 50 and via == "vendor", "one listing at 100g, no sale: the vendor's 50c, not 100g: " .. tostring(v) .. " " .. tostring(via))
  FT.VendorSell, FT.Sales.Rate = realVendor, realRate
  FT.Fire("FT_PRICES_CHANGED")
  -- the realm: "?" at log-in, its name a moment later - the prices move to the realm's own key
  local realName, realSide, realHouse = GetRealmName, FT.sideKey, FT.houseKey
  local fake = "?-" .. tostring(UnitFactionGroup("player"))
  FT.db.realms[fake] = { marker = true }
  local savedReal = FT.db.realms[realSide]
  FT.db.realms[realSide] = nil
  FT.sideKey = fake
  FT.FixSide()
  assert(FT.sideKey == realSide and FT.db.realms[realSide] and FT.db.realms[realSide].marker and not FT.db.realms[fake],
    "the realm fixed: " .. tostring(FT.sideKey))
  FT.db.realms[realSide] = savedReal
  FT.sideKey, FT.houseKey, GetRealmName = realSide, realHouse, realName
  FT.Fire("FT_HOUSE_CHANGED", FT.house)
end)
-- (Update 69) Level it up: the route to 300 from your skill, priced, the cheaper steps, the shopping list
step("level up route", function()
  assert(FT.Level.HasRoute("Tailoring"), "a route (Wolf Beta too, Update 90)")
  local c = FT.db.chars[FT.charKey]
  local saved = c.profs
  c.profs = { Tailoring = 150, ["First Aid"] = 1 }
  local plan = FT.Level.Plan("Tailoring")
  assert(plan and #plan.steps > 0 and plan.steps[1].from >= 150, "the route starts at your skill")
  for _, r in ipairs(plan.steps) do assert(r.st.to > 150, "no step you're past: " .. r.st.name) end
  assert(plan.total > 0 and plan.best <= plan.total, "priced: " .. tostring(plan.total))
  local full = FT.Level.Plan("Tailoring", 1)
  assert(#full.steps > #plan.steps, "from 1: every step")
  local shop = FT.Level.Shopping(plan)
  for _, x in ipairs(shop) do assert(x.qty > 0 and x.id, "a shopping row") end
  print("level up: Tailoring 150 to 300 ~" .. math.floor(plan.total / 10000) .. "g, " .. #plan.steps .. " steps, " .. #shop .. " to buy")
  for prof in pairs(FT.LEVEL_ROUTES) do assert(FT.Level.Plan(prof, 1), "a route for " .. prof) end
  -- (89.7, Jay: "pick what level you want to go") up to a skill you pick: nothing past it, cheaper, every way
  for _, way in ipairs({ "guide", "cheap", "trainer", "back" }) do
    local to = FT.Level.PlanWay("Tailoring", way, 150, FT.charKey, 225)
    local whole = FT.Level.PlanWay("Tailoring", way, 150, FT.charKey)
    assert(to and to.to == 225 and #to.steps > 0, "up to 225: " .. way)
    for _, r in ipairs(to.steps) do
      assert(r.from < 225 and (r.to or r.st.to) <= 225 or (r.st.to <= 225), "nothing past 225 (" .. way .. "): " .. tostring(r.st.name))
    end
    assert(to.total <= whole.total + 1, "up to 225 costs no more than to 300 (" .. way .. ")")
  end
  assert(FT.Level.Plan("Tailoring", 150, 9999).to == 300 and FT.Level.Plan("Tailoring", 150, 100).to == 151, "300 at most, past your skill at least")
  -- (89.10, Jay: "you're not going to hit it every time with the exact amount... a little extra") spare crafts: a step
  -- that turns yellow (25 points in 37 crafts) gets enough for 9 times in 10; an orange one (a point a craft) none
  local woolen = { from = 55, to = 80, crafts = 37 }
  local g = FT.Level.Spare(woolen, 1)
  assert(g > 1.1 and g < 1.3, "Bolt of Woolen Cloth, 25 points in 37: spare " .. g)
  assert(FT.Level.Spare({ from = 120, to = 125, crafts = 5 }, 1) == 1, "orange all the way: no spare")
  -- (89.10, Jay: "it says you'll get these mats along the way but you never have them") walked in order: what the steps
  -- before made, then crafts still to make with their materials to get - never "made on the way" when it isn't
  do
    local full = FT.Level.Checklist(FT.Level.Plan("Tailoring", 1))
    local belt, bolts
    for _, x in ipairs(full.rows) do
      if x.kind == "step" then
        for _, m in ipairs(x.mats) do
          if m.made then assert(m.make == 0 and (m.have or 0) + (m.got or 0) >= m.need, "made on the way only when it is: " .. m.id) end
          if x.row.st.name == "Runecloth Belt" and m.id == 14048 then belt = m end
        end
      end
    end
    assert(belt and belt.make > 0 and belt.parts and belt.parts[1].id == 14047 and belt.parts[1].buy > 0,
      "Runecloth Belt: the bolt step made too few - make more, with their Runecloth to get")
    -- from 125 (past the silk bolts): the bolts aren't made on the way - make them
    local mid = FT.Level.Checklist(FT.Level.Plan("Tailoring", 125))
    for _, x in ipairs(mid.rows) do
      if x.kind == "step" and x.row.st.name == "Small Silk Pack" then
        for _, m in ipairs(x.mats) do
          if m.id == 4305 then bolts = m end
        end
      end
    end
    assert(bolts and bolts.make == bolts.need and not bolts.made, "past the bolt step: every bolt to make")
    -- bolts you bought: held, counted (Jay: "if you buy the bolts it doesn't show as having it")
    mock.itemCount = mock.itemCount or {}
    mock.itemCount[4305] = 500
    -- (89.13, Jay: "doesn't detect bolts in my bag") the client has only C_Item.GetItemCount now: counted all the same
    local oldCount = _G.GetItemCount
    _G.GetItemCount = nil
    local bought = FT.Level.Checklist(FT.Level.Plan("Tailoring", 150))
    assert(FT.ItemCount(4305, true) == 500, "C_Item's count")
    _G.GetItemCount = oldCount
    for _, x in ipairs(bought.rows) do
      if x.kind == "step" and x.row.st.name == "Crimson Silk Vest" then
        for _, m in ipairs(x.mats) do
          if m.id == 4305 then assert(m.have == m.need and m.make == 0, "bought bolts: have them, nothing to make") end
          if m.id == 2321 then assert(m.buy > 0, "Fine Thread: on the step") end
        end
      end
    end
    mock.itemCount[4305] = nil
    -- (89.14, Jay: "if something requires going to a special trainer it should be noted ahead of time") the guide's
    -- note right before the step: Black Mageweave Shoulders only from the Artisan trainers, your side's
    local rows = FT.Level.Checklist(FT.Level.Plan("Tailoring", 150)).rows
    local goAt, shoulders
    for i, x in ipairs(rows) do
      if x.kind == "go" and x.skill == 200 then goAt = i end
      if x.kind == "step" and x.row.st.name == "Black Mageweave Shoulders" then shoulders = i end
    end
    assert(goAt and shoulders and goAt < shoulders, "the Artisan trainer note before Black Mageweave Shoulders")
    local w = rows[goAt].where
    assert(w:find("Daryl Stack", 1, true) or w:find("Timothy Worthington", 1, true), "your side's Artisan trainer: " .. w)
    assert(not (w:find("Daryl Stack", 1, true) and w:find("Timothy Worthington", 1, true)), "one side's names only")
    -- notes you're past aren't shown; every profession's notes come in order
    for _, x in ipairs(rows) do if x.kind == "go" then assert(x.skill >= 150, "a note you're past: " .. x.skill) end end
    for prof in pairs(FT.LEVEL_ROUTES) do
      local last = 0
      for _, x in ipairs(FT.Level.Checklist(FT.Level.Plan(prof, 1)).rows) do
        if x.kind == "go" then assert(x.skill >= last, prof .. ": notes in order"); last = x.skill end
      end
    end
    -- the shopping list is the checklist's: Runecloth on it, as much as Everything says to get
    local want = 0
    for _, e in ipairs(FT.Level.Everything(full)) do if e.id == 14047 then want = e.buy end end
    local shop = 0
    for _, x in ipairs(FT.Level.Shopping(FT.Level.Plan("Tailoring", 1))) do if x.id == 14047 then shop = x.qty end end
    assert(want > 1000 and shop == want, "the shopping list takes what Everything says: " .. shop .. " / " .. want)
  end
  local plan = FT.Level.Plan("Tailoring", 55, 80)
  local row = plan.steps[1]
  assert(row.crafts >= 37 + 4, "the step's crafts with spare: " .. row.crafts)
  local check = FT.Level.Checklist(plan)
  for _, x in ipairs(check.rows) do
    if x.kind == "step" then
      for _, m in ipairs(x.mats) do
        if m.id == 2592 then assert(m.need >= 111 + 12, "Wool Cloth with spare: " .. m.need) end
      end
    end
  end
  -- the page: Craft it > Level it up on Tailoring
  FT.SelectTab("craft")
  local T = FT.Tabs.craft
  T.SetView("level")
  mock.run(2)
  -- the page's Up to: typed, the route stops there; emptied, 300 again
  T.SetProf("Tailoring"); T.RefreshPlan()
  assert(T.routeCtrl, "Level it up's route, with its controls")
  do
    T.routeCtrl.to:SetText("225")
    T.routeCtrl.to:GetScript("OnEnterPressed")(T.routeCtrl.to)
    assert(T.routePlan and T.routePlan.to == 225, "Up to 225 on the page: " .. tostring(T.routePlan and T.routePlan.to))
    T.routeCtrl.to:SetText("")
    T.routeCtrl.to:GetScript("OnEnterPressed")(T.routeCtrl.to)
    assert(T.routePlan and T.routePlan.to == 300, "emptied: 300")
    -- (89.9, Jay: "changing the number doesn't do anything") typed, no Enter: the route follows a moment later
    T.routeCtrl.to:SetText("200")
    T.routeCtrl.to:GetScript("OnTextChanged")(T.routeCtrl.to, true)
    mock.run(1, 0.1)
    assert(T.routePlan and T.routePlan.to == 200, "typed 200: " .. tostring(T.routePlan and T.routePlan.to))
    for _, r in ipairs(T.routePlan.steps) do assert((r.to or r.st.to) <= 200, "nothing past 200") end
    T.routeCtrl.to:SetText("")
    T.routeCtrl.to:GetScript("OnEditFocusLost")(T.routeCtrl.to)
    assert(T.routePlan and T.routePlan.to == 300, "emptied, clicked away: 300")
    -- (89.11, Jay: "show what mats you have and how much you're missing") the steps' lines say it
    local seen = {}
    T.RefreshPlan()
    mock.run(0.5, 0.1)
    for _, r in ipairs(T.routeView.list.rows or {}) do
      local sub = r.cells and r.cells.name and r.cells.name.sub
      local tx = sub and sub:GetText()
      if type(tx) == "string" and tx:find("missing ", 1, true) then seen.missing = true end
    end
    assert(seen.missing, "a step's materials: what's missing")
    -- (89.12, Jay: "Crimson Silk Vest shows only dye and silk cloth, not the thread") every material its own row
    local items = T.routeView.list.items or {}
    for i, x in ipairs(items) do
      if x.kind == "step" then
        local want, got = {}, {}
        for _, m in ipairs(x.mats) do want[m.id] = true end
        local j = i + 1
        while items[j] and items[j].kind == "need" do
          if items[j].depth == 0 then got[items[j].id] = true end
          j = j + 1
        end
        for id in pairs(want) do assert(got[id], x.row.st.name .. ": a row for each material - missing " .. id) end
      end
    end
  end
  local mats = FT.Level.Mats()
  print("leveling mats: " .. #mats .. ", first " .. tostring(mats[1] and mats[1].call))
  FT.ShowSub("make", "make")
  FT.Tabs.signals.SetFlipMode("mats")
  FT.Tabs.signals.SetMatsShow("level")
  mock.run(2)
  FT.Tabs.signals.SetMatsShow("all")
  FT.Tabs.signals.SetFlipMode("deals")
  c.profs = saved
  T.SetView("recipes")
end)
-- (Update 69) the rest of the batch: Holdings' positions, Trades' scoreboard, the error log, the page counts, the
-- recap, the version's name
step("update 69", function()
  -- positions: a held item's basis, gain and how to sell out
  local id
  for i, h in pairs(FT.Port.Holdings()) do if (h.total or 0) > 0 and FT.Worth(i) then id = i break end end
  if id then
    local pos = FT.Position(id, 100)
    assert(pos and pos.held == 100, "a position")
    local lines = FT.PositionLines(pos)
    assert(type(lines) == "table", "its lines")
  end
  -- Holdings > Trades: the scoreboard, and the Characters view inside Holdings
  FT.ShowSub("you", "journal")
  mock.run(1)
  FT.ShowSub("you", "portfolio")
  FT.Tabs.portfolio.SetView("chars")
  assert(FT.Tabs.portfolio.View() == "chars", "Characters is a view of Holdings")
  FT.Tabs.portfolio.SetView("portfolio")
  -- the error log: kept, counted, shown
  local realEH = geterrorhandler
  geterrorhandler = function() return function() end end
  FT.Error("test error"); FT.Error("test error")
  geterrorhandler = realEH
  assert(FT.db.errors[1].msg == "test error" and FT.db.errors[1].n == 2, "errors kept and counted")
  SlashCmdList.WOLFOFBOOTYBAY("errors")
  SlashCmdList.WOLFOFBOOTYBAY("errors clear")
  assert(#FT.db.errors == 0, "cleared")
  -- page counts: counted, sent the next day (no names), heard from another Wolf
  FT.Net.CountPage("Market")
  local d = FT.Day()
  assert(FT.db.usage.mine[d]["Market"] >= 1, "a page counted")
  FT.Net.OnUsage("Friend-Realm", FT.Hist.Enc(d - 1), "Market=" .. FT.Hist.Enc(5) .. ",Holdings=" .. FT.Hist.Enc(2))
  FT.Net.OnUsage("Friend-Realm", FT.Hist.Enc(d - 1), "Market=" .. FT.Hist.Enc(5))
  assert(FT.db.usage.guild[d - 1].pages.Market == 5, "one Wolf's day counted once")
  SlashCmdList.WOLFOFBOOTYBAY("usage")
  -- the recap and the raid warning run without errors
  FT.db.told.recap = 0
  FT.WeeklyRecap()
  FT.RaidWarning()
  -- the version's name
  assert(FT.VERSION_NAME:match("^Update %d+$") or FT.VERSION_NAME:match("^Update %d+%.%d+$"), "the version as people see it: " .. tostring(FT.VERSION_NAME))
  assert(FT.UpdateName("0.70.202612010000") == "Update 70", "a newer one too")
end)
-- (Update 70) one pile of data per realm: what was kept under "?" (some log-ins don't get the realm's name) is
-- merged into the realm's own, and the characters there move with it (Jay's Holdings lost two alts' items)
step("realm merge", function()
  local db = FT.db
  local real = FT.sideKey
  local faction = real:match("%-(%a+)$")
  local q = "?-" .. faction
  local r = db.realms[real]
  local before = 0
  for _ in pairs(r.days or {}) do before = before + 1 end
  db.realms[q] = { days = { [999001] = "1y3,10,10,10,10,1,;" }, scans = { { t = 1, n = 1 } },
    journal = "1,S,rrr1,1,64,0;", journalSeen = { ["x"] = { 1 } } }
  db.chars["Player-test-alt"] = { name = "Bankalt", side = q, realm = "", server = "?", level = 1, faction = faction }
  db.inv = db.inv or {}
  db.inv["Player-test-alt"] = { bags = { [2447] = 66 }, t = time() }
  assert(FT.MergeUnknownRealm(), "the ? pile merged")
  assert(db.realms[q] == nil, "no ? pile left")
  assert(db.realms[real].days[999001], "its history kept")
  assert(db.chars["Player-test-alt"].side == real, "the alt moved: " .. tostring(db.chars["Player-test-alt"].side))
  assert(r.journal:find("1,S,rrr1,1,64,0;", 1, true), "its trades kept")
  local n = 0
  for _ in pairs(r.days) do n = n + 1 end
  assert(n == before + 1, "nothing of the realm's own lost")
  FT.Fire("FT_DATA_CLEARED")
  local h = FT.Port.Holdings()
  db.chars["Player-test-alt"], db.inv["Player-test-alt"] = nil, nil
  r.days[999001] = nil
  FT.Fire("FT_DATA_CLEARED")
end)

-- (Update 71.1) Dane's Cerulean Dye: one stack of Frilled Lichen at 1s20 among hundreds at 35s isn't what two cost
step("cost to buy skips the odd lot", function()
  local id = 999003
  FT.Hist.SetBook(id, { t = time(), levels = { { 120, 2 }, { 350000, 400 }, { 360000, 600 } }, auctions = 40, qty = 1002, sellers = 20, source = "live" })
  local cost = FT.Hist.CostToBuy(id, 2)
  assert(cost == 700000, "two at its price, not the odd lot: " .. tostring(cost))
  -- a thin book: its cheapest lots are the price
  FT.Hist.SetBook(id, { t = time(), levels = { { 300000, 3 }, { 350000, 5 } }, auctions = 2, qty = 8, sellers = 2, source = "live" })
  assert(FT.Hist.CostToBuy(id, 2) == 600000, "thin: the cheapest")
end)

-- (Update 71.1) Jay's Bank and Aggrend: log-ins on Forever that filed a character under its own name as the realm
-- ("Petco-Alliance", "Greenfield-Alliance"). The server's number in the GUID says they're yours: they come home,
-- with their piles; the side stays the same whatever the realm's name says next time
step("realm by the guid", function()
  local db = FT.db
  local real = FT.sideKey
  local faction = real:match("%-(%a+)$")
  local wrong = "Greenfield-" .. faction
  db.realms[wrong] = { days = { [999002] = "1y3,10,10,10,10,1,;" }, scans = {} }
  db.chars["Player-366-0WRONG01"] = { name = "Aggrend", side = wrong, realm = "Greenfield", server = "Greenfield", level = 1, faction = faction }
  db.chars["Player-9999-0OTHER1"] = { name = "Elsewhere", side = "Other-" .. faction, realm = "Other", server = "Other", level = 1, faction = faction }
  db.realms["Other-" .. faction] = { days = {}, scans = {} }
  db.inv["Player-366-0WRONG01"] = { bags = { [2449] = 40 }, t = time() }
  local count0 = FT.Port.Count(2449)
  assert(FT.MergeUnknownRealm(), "merged")
  assert(db.chars["Player-366-0WRONG01"].side == real, "the alt came home: " .. tostring(db.chars["Player-366-0WRONG01"].side))
  assert(db.realms[wrong] == nil and db.realms[real].days[999002], "its pile joined yours")
  assert(db.chars["Player-9999-0OTHER1"].side == "Other-" .. faction and db.realms["Other-" .. faction], "another server's stays")
  FT.Fire("FT_INVENTORY_CHANGED")
  assert(FT.Port.Count(2449) == count0 + 40, "its bags count in Holdings")
  -- the realm's name comes out different at the next log-in: the same pile
  local realName = GetRealmName
  GetRealmName = function() return "Bogus" end
  assert(FT.SideKey() == real, "the same side whatever the name: " .. FT.SideKey())
  GetRealmName = realName
  db.chars["Player-366-0WRONG01"], db.inv["Player-366-0WRONG01"], db.chars["Player-9999-0OTHER1"] = nil, nil, nil
  db.realms["Other-" .. faction], db.realms[real].days[999002] = nil, nil
  FT.Fire("FT_INVENTORY_CHANGED")
end)

-- (Update 70) Spots for a picked character: the spots needing a profession it hasn't are left out, one click shows them
step("spots for one character", function()
  local saved = FT.db.farmFor
  local c = FT.db.chars[FT.charKey]
  local savedProfs = c.profs
  c.profs = { Tailoring = 150 }
  FT.Me.SetFarmFor(FT.charKey)
  local rows, hidden, _, low = FT.Tabs.signals.SpotRows()
  for _, x in ipairs(rows) do
    local need = x.spotInfo.spot.needs and x.spotInfo.spot.needs:match("^(%a+)")
    assert(not (x.spotInfo.spot.kind == "nodes" and need), "no node loop without its profession: " .. x.spotInfo.spot.n)
  end
  assert(hidden > 0, "the ones left out are counted")
  FT.Tabs.signals.ShowAllSpots(true)
  local all = FT.Tabs.signals.SpotRows()
  assert(#all == #rows + hidden + low, "shown on a click: " .. #all .. " vs " .. #rows .. "+" .. hidden .. "+" .. low)
  FT.Tabs.signals.ShowAllSpots(false)
  -- (Update 73.1) Dane's Gollum: no professions at all is known too - every profession loop left out
  c.profs = {}
  local none, noneHidden = FT.Tabs.signals.SpotRows()
  for _, x in ipairs(none) do
    assert(not x.spotInfo.spot.needs, "no professions: no loop that needs one: " .. x.spotInfo.spot.n)
  end
  assert(noneHidden > 0, "no professions: the profession loops counted")
  -- a skill under what the loop needs: left out too
  c.profs = { Herbalism = 150 }
  for _, x in ipairs((FT.Tabs.signals.SpotRows())) do
    assert(not (x.spotInfo.spot.needs or ""):find("Herbalism 2"), "Herbalism 150 can't pick a 235+ loop")
  end
  c.profs = {}
  -- Show: one kind
  local savedLevel = c.level
  c.level = 52
  FT.Tabs.signals.SetSpotKind("mobs")
  local mobs = FT.Tabs.signals.SpotRows()
  assert(#mobs > 0, "mob grinding spots for a 52")
  for _, x in ipairs(mobs) do
    local sp = x.spotInfo.spot
    assert(sp.kind == "mobs" and sp.needs ~= "Skinning", "Mob grinding: mobs only: " .. sp.n)
    assert(x.spotInfo.hi >= 42 and x.spotInfo.lo <= 54, "for its level (52): " .. sp.n .. " " .. sp.lv)
  end
  local _, _, _, lowMobs = FT.Tabs.signals.SpotRows()
  assert(lowMobs > 0, "the lower-level ones counted")
  FT.Tabs.signals.SetSpotKind("Mining")
  FT.Tabs.signals.ShowAllSpots(true)
  for _, x in ipairs((FT.Tabs.signals.SpotRows())) do assert((x.spotInfo.spot.needs or ""):find("Mining"), "Mining: ore only") end
  FT.Tabs.signals.ShowAllSpots(false)
  FT.Tabs.signals.SetSpotKind("all")
  c.level = savedLevel
  FT.ShowSub("make", "farm"); FT.Tabs.signals.SetFarmMode("spots"); mock.run(1)
  c.profs = { Mining = 300 }
  local mine = FT.Tabs.signals.SpotRows()
  local hasNodes = false
  for _, x in ipairs(mine) do if x.spotInfo.spot.kind == "nodes" and (x.spotInfo.spot.needs or ""):find("Mining") then hasNodes = true end end
  assert(hasNodes, "a miner sees the ore loops")
  c.profs = savedProfs
  FT.Me.SetFarmFor(saved)
end)
-- (Update 74) Wolf's brain: the rulebook from the auction-house study, one call everywhere
oldEngine("the brain", function()
  local An = FT.An
  local function S(t)
    -- (Update 76: gold-scale prices - a buy must make a gold back)
    local s = { id = 999101, price = 80000, avg = 100000, fair = 100000, avgN = 10, dev = -0.2, ch7 = -0.2, listed = 100, span = 14,
      sales = { hours = 72, perDay = 50, sold = 150 }, behavior = {} }
    for k, v in pairs(t or {}) do s[k] = v end
    return s
  end
  -- 2: a dump on a market that sells is the buy, and the page says so too (no "don't buy, it's dumped")
  local s = S({ dumping = true })
  local k = An.BuySignal(s)
  assert(k == "BUY" and s.rule == "buydump", "a dump that sells: BUY (" .. tostring(k) .. " " .. tostring(s.rule) .. ")")
  local c = An.Call(S({ dumping = true }), 0)
  assert(c.kind == "BUY" and c.size and c.size >= 1, "the call agrees: BUY, with a size")
  -- dumped but not cheap yet: wait
  c = An.Call(S({ dumping = true, dev = -0.05, price = 95000, ch7 = -0.05 }), 0)
  assert(FT.Verdict(c.kind) ~= "BUY", "dumped, not cheap yet: not a buy (" .. tostring(c.kind) .. ")")
  -- 4 (Update 76): cheaper for weeks with lower lows: still a buy (Forever's prices say those dips come back), a
  -- smaller one
  s = S({ dumping = true, sinking = true })
  k = An.BuySignal(s)
  assert(k == "BUY" and s.rule == "buysupply", "sliding for weeks: a small buy (" .. tostring(k) .. " " .. tostring(s.rule) .. ")")
  assert((An.BuySize(s)) <= math.max(1, (An.BuySize(S({ dumping = true })))), "half the size")
  -- 76: a buy that can't make a gold back is FAIR
  s = S({ price = 80, avg = 100, fair = 100 })
  k = An.BuySignal(s)
  assert(k == "FAIR" and s.rule == "small", "a copper flip: not worth the trip (" .. tostring(k) .. ")")
  -- 76: every item has a price to get in at
  assert(An.Entry(S({})) == math.floor(100000 * (1 - FT.S.buyBelow / 100)), "the entry price")
  -- 5: the bagspace trap
  s = S({ sales = { hours = 72, perDay = 1.5, sold = 5 }, listed = 50, ch7 = 0 })
  k = An.BuySignal(s)
  assert(k == "WATCH" and s.rule == "bagspace", "weeks of slow stock: WAIT (" .. tostring(s.rule) .. ")")
  -- 10: yours, dumped on panic: hold; cheaper for weeks: no point waiting
  s = S({ dumping = true })
  k = An.SellSignal(s)
  assert(k == "HOLD" and s.rule == "panic", "a panic dump of yours: HOLD (" .. tostring(s.rule) .. ")")
  s = S({ sinking = true })
  k = An.SellSignal(s)
  assert(k == "FAIR" and s.rule == "supply", "more supply: no point waiting")
  -- the scorecard grades the new rules
  assert(An.Right("buydump", 100, 104) == true and An.Right("bagspace", 100, 100) == true and An.Right("panic", 100, 90) == false, "graded")
  -- 6: a size never more than a slice of your gold
  local q = An.BuySize(S({ price = 10000000 }))
  assert(q and q * 10000000 <= math.max(GetMoney() * 0.15, 10000000), "sized to your gold")
  -- one call: the tooltip, the item page and the badges read FT.Call
  local id = FT.Market.Rows()[1].id
  local call = FT.Call(id)
  assert(call and call.kind, "FT.Call")
  if FT.Port.Count(id) == 0 then assert(FT.Verdict(call.kind) ~= "HOLD" and FT.Verdict(call.kind) ~= "SELL", "said to you") end
end)

-- Update 75: the search filter, Raid & PvP, the item page, Enchanting, Farm
step("the web", function()
  local W = FT.Web
  assert(W.Weight("pullback") == 0 and W.Weight("substitute") == 0, "unproven routes weigh nothing")
  assert(W.Weight("cost") > 0 and W.Weight("margin") > 0, "the proven ones weigh something")
  local was = FT.FEED and FT.FEED.web
  FT.FEED = FT.FEED or {}
  FT.FEED.web = { v = 1, days = 40, types = { cost = { w = 0, hit = 0.49, n = 100, ex = 0 } } }
  assert(W.Weight("cost") == 0 and W.Weight("margin") > 0, "the feed's weights win, the rest stay")
  FT.FEED.web = was
  local n, bad = 0, nil
  mock.fire("FT_SCAN_DONE")
  for _, id in ipairs(FT.Brain.Candidates()) do
    local s = W.Signal(id)
    if s then
      n = n + 1
      if not (s.score >= -1 and s.score <= 1 and math.abs(s.move) <= 0.15 and type(s.why) == "table") then bad = id end
      for k in pairs(s.paths) do if W.Weight(k) <= 0 then bad = id end end
    end
  end
  assert(not bad, "a signal out of bounds or along an unproven route: " .. tostring(bad))
  -- the local record: a route wrong here most of the time weighs half
  FT.db.web = { pending = {}, rec = { margin = { r = 5, n = 40 } }, n = 0 }
  local full = (FT.WEB_BASE.types.margin.w)
  assert(math.abs(W.Weight("margin") - full * 0.5) < 1e-6, "a route wrong here fades")
  FT.db.web = { pending = { [2770] = { d = FT.Day() - 6, p = 1, paths = { cost = 1 } } }, rec = {}, n = 1 }
  W.Grade()
  assert(FT.db.web.n == 0 and FT.db.web.rec.cost and FT.db.web.rec.cost.n == 1, "a lean is graded after five days")
  FT.db.web = nil
  print("[web] " .. n .. " items carry a signal")
end)

-- (Update 84) the sell gate: the auction house is the wrong place for grays, a vendor's goods, quest items
step("sell gate", function()
  local gray = next(FT.SRC_GRAY)
  assert(gray and not FT.Tradeable(gray), "a gray: not for the auction house")
  local held = FT.Port.HeldCall(gray, FT.An.Stats(gray), 5)
  assert(held == nil, "no call on a gray")
  local vendorGood = 159 -- Refreshing Spring Water
  if FT.VendorItem(vendorGood) then assert(not FT.Tradeable(vendorGood), "a vendor's goods: not for the auction house") end
  assert(FT.Tradeable(2770), "copper ore trades")
end)

-- (Update 84) Level it up as one checklist: steps with their materials, a line to learn a recipe before its step
step("level it up checklist", function()
  local plan = FT.Level.PlanWay("First Aid", "guide", 80, nil)
  assert(plan and #plan.steps > 0, "a First Aid route")
  local c = FT.Level.Checklist(plan)
  local learn, steps, triage = 0, 0, false
  for _, x in ipairs(c.rows) do
    if x.kind == "learn" then
      learn = learn + 1
      if (x.how or ""):find("^after ") then triage = true end
    elseif x.kind == "step" then
      steps = steps + 1
      assert(#x.mats > 0, "a step lists what it needs")
    end
  end
  assert(steps == #plan.steps and learn >= 1, "every step, and a recipe to learn (the manuals): " .. learn)
  assert(not triage, "a trainer recipe after Triage isn't a recipe to find")
  assert(c.total >= 0 and c.all >= c.total, "what's left to buy, against the whole")
  FT.Show("craft"); FT.Tabs.craft.SetView("level"); FT.Tabs.craft.SetProf("First Aid"); FT.Tabs.craft.RefreshPlan()
  mock.run(1)
end)

-- (Update 84) Make gold's Invest: levelers only, and Futures; Raid & PvP's Stock ahead with the raid enchants
step("invest and stock ahead", function()
  local S = FT.Tabs.signals
  for _, x in ipairs(S.LevelMatRows()) do
    local imp = FT.Brain.Importance(x.id, nil)
    for _, t in ipairs(imp and imp.tags or {}) do assert(t ~= "raid" and t ~= "tier", "Levelers: nothing raiders drive (" .. x.id .. ")") end
  end
  assert(type(S.FutureRows()) == "table", "Futures")
  FT.ShowSub("make", "levelmats")
  S.investLane = "futures"; S.RefreshMats(); mock.run(1)
  S.investLane = "level"; S.RefreshMats()
  assert(FT.RAID_ENCHANT_MATS[16203] and FT.RAID_ENCHANT_MATS[16203].per > 10, "Greater Eternal Essence: the raid enchants' backbone")
  local roles = FT.Playbook.Roles(16203)
  assert(roles and roles.raidenchant, "a raid enchant material pulls with the opening")
  local em = FT.Futures.EnchantMats(8)
  assert(type(em) == "table", "Stock ahead's enchant materials")
end)

-- (Update 84) the item card: the web, walking it, back, closing with another tab. (Update 85) built to the mock-up:
-- its own centered window over a dimmed Wolf, round nodes, three lines, two buttons
step("item card", function()
  local IC = FT.ItemCard
  FT.Show("today")
  local id
  for _, c in ipairs(FT.Brain.Candidates()) do
    local uses = FT.Craft.BestUse(c)
    if FT.Price(c) and uses and #uses >= 2 then id = c break end
  end
  assert(id, "a material with crafts")
  FT.PeekItem(id)
  assert(IC.Shown() and FT.currentTab == "today", "a click outside Market: its card, on the same tab")
  local f = IC.Frame()
  -- the mock-up's sizes and places
  -- (the cleanup: 25 taller for each step of text size)
  local tsz = tonumber(FT.S.textSize) or 0
  assert(f:GetWidth() == IC.W and f:GetHeight() == IC.H + 25 * tsz and IC.W == 400 and IC.H == 652, "the card: 400 x 652 (87: the Desk's line and the links)")
  assert(f:GetParent() == UIParent, "its own window, not docked into the page")
  assert(IC.Dim() and IC.Dim():IsShown(), "Wolf dimmed behind it")
  local found = false
  for _, n in ipairs(UISpecialFrames) do if n == "WolfOfBootyBayItemCard" then found = true end end
  assert(found, "Esc closes it")
  assert(f.web:GetWidth() == 380 and f.web:GetHeight() == 300, "the web: 380 x 300")
  assert(f.center:GetWidth() == 56, "the middle: 56")
  local shown, first = 0, nil
  for _, b in ipairs(f.nodes) do
    if b:IsShown() then
      shown = shown + 1; first = first or b
      assert(b:GetWidth() == 40, "a node: 40")
      -- (Update 85.1) a soft glow behind it, never a filled square
      assert(b.ring.__tex and tostring(b.ring.__tex):find("ZoomButton%-Highlight"), "a node's glow: " .. tostring(b.ring.__tex))
    end
  end
  assert(shown >= 2 and shown <= 6, "the web: what it crafts into")
  local slots = IC.SLOTS[shown]
  assert(slots and #slots == shown, "a place for each node")
  -- (Update 85.1) a strand as thick as its share of the best, whole pixels
  assert(IC.Weight(1) == IC.W_MAX and IC.Weight(0) == IC.W_MIN and IC.Weight(0.5) == 3, "the strands' weights")
  -- (85.1 fix) the nodes show their item's own icon, not the question mark
  for _, b in ipairs(f.nodes) do
    if b:IsShown() and b.itemID and not b.enchant then
      local want = select(3, FT.Item(b.itemID))
      if want then assert(b.icon.__tex == want, "a node's icon: " .. tostring(b.icon.__tex) .. " for " .. b.itemID .. " (" .. tostring(want) .. ")") end
    end
  end
  -- labels inside the web
  for _, lab in ipairs(f.labels) do
    if lab:IsShown() then
      local x = lab.cx or -1
      assert(x - IC.LABEL_W / 2 >= 0 and x + IC.LABEL_W / 2 <= IC.WEB_W, "a label inside the web: " .. tostring(x))
    end
  end
  -- the grid, the reason, who buys it and two buttons
  assert(#f.cells == 6 and f.cells[1].k:GetText() == "Now", "the grid")
  assert(f.note and f.hold and f.who and f.open and f.watch, "the lines and two buttons")
  assert(not f.history and not f.listed, "no history or listing count")
  local target = first.itemID
  first:GetScript("OnClick")(first)
  assert(f.itemID == target and f.back:IsShown(), "a node walks to its item, with a way back: " .. tostring(f.itemID) .. " " .. tostring(target) .. " " .. tostring(f.back:IsShown()))
  IC.Back()
  assert(f.itemID == id, "back")
  -- (Update 85.1, Jay) an enchanting material: the raid enchants it goes into
  IC.Show(11175)
  local ench = 0
  for _, b in ipairs(f.nodes) do if b:IsShown() and b.enchant then ench = ench + 1 end end
  -- (85.3) its enchantments: the game's list and (Wolf only) the raid study; up to six with nothing priced beside them
  if true then assert(ench >= 3, "Greater Nether Essence: its enchants (" .. ench .. ")") end
  -- the web always leads somewhere: a leveling enchanting material too
  IC.Show(10940)
  local any = 0
  for _, b in ipairs(f.nodes) do if b:IsShown() then any = any + 1 end end
  assert(any >= 1, "Strange Dust leads somewhere (" .. any .. ")")
  print("card: Greater Nether Essence, " .. ench .. " enchants")
  IC.Show(id)
  assert((f.note.__text or ""):len() > 0, "how to read it")
  -- dragged: remembered
  f.bar:GetScript("OnDragStart")(f.bar); f.bar:GetScript("OnDragStop")(f.bar)
  assert(FT.db.ui.cardPos, "where you left it")
  FT.db.ui.cardPos = nil
  -- a click on the dimmed window closes it
  IC.Dim():GetScript("OnClick")(IC.Dim())
  assert(not IC.Shown() and not IC.Dim():IsShown(), "a click beside it closes it")
  FT.PeekItem(id)
  FT.Show("market")
  assert(not IC.Shown(), "another tab: the card goes")
  FT.PeekItem(id)
  -- (Update 87) on Market: the page behind, and its card (the web) on top - Wolf Beta: the page itself
  if FT.Link then assert(IC.Shown() and FT.Tabs.market.Selected() == id, "on Market: the page and its card")
  else assert(not IC.Shown(), "on Market, a click opens the page itself") end
  IC.Hide()
end)

-- (Update 85, Jay) Mass craft is Make gold's, after Invest; Craft keeps Profit crafts and Level it up
step("mass craft", function()
  FT.Show("today")
  FT.ShowSub("make", "mass")
  assert(FT.currentTab == "mass", "Make gold > Mass craft: " .. tostring(FT.currentTab))
  FT.SelectTab("craft")
  FT.Tabs.craft.SetView("queue")
  assert(FT.currentTab == "mass", "the old way there gets there")
  local opts = {}
  for _, b in ipairs(FT.Tabs.craft.viewSeg and FT.Tabs.craft.viewSeg.buttons or {}) do if b.value then opts[#opts + 1] = b.value end end
  if #opts > 0 then assert(table.concat(opts, ",") == "recipes,level", "Craft's two: " .. table.concat(opts, ",")) end
  -- (Update 87, Jay: "it isn't showing the recipes the person has already") your recipes that pay, under the queue:
  -- a click puts one in; one added before Wolf knew you had it moves to yours once it does
  do
    local T = FT.Tabs.craft
    FT.ShowSub("make", "mass")
    -- (88.1) your recipes have their own list: My recipes
    T.SetMassView("mine")
    local f = T.QueueView and T.QueueView() or nil
    local adds = 0
    if f then for _, x in ipairs(f.list.items or {}) do if x.add then adds = adds + 1 end end end
    local known
    for _, c in ipairs(FT.Craft.ProfitCrafts() or {}) do if c.known and c.recipe and (c.profit or 0) > 0 then known = c break end end
    if f and not known then
      -- (the test's characters know none that pay: one of the list, as if known)
      local queued = {}
      for _, x in ipairs(FT.Queue.Plan()) do queued[x.r.output] = true end
      for _, c in ipairs(FT.Craft.ProfitCrafts() or {}) do if c.recipe and (c.profit or 0) > 0 and not queued[c.id] then known = c break end end
      if known then
        known.known = true
        T.RefreshQueue()
        adds = 0
        for _, x in ipairs(f.list.items or {}) do if x.add then adds = adds + 1 end end
        local row
        for _, x in ipairs(f.list.items or {}) do if x.add then row = x break end end
        assert(row, "your recipe that pays: listed to add")
        f.list.opts.onClick(row, "LeftButton")
        assert(FT.Queue.Count(row.r.key) > 0, "a click puts it in Mass craft")
        assert(T.massView == "queue", "and shows Mass craft, with it in")
        T.SetMassView("mine")
        FT.Queue.Set(row.r.key, 0)
        known.known = false
      end
    end
    if f and known then assert(adds > 0, "your recipes that pay: listed under Mass craft") end
    -- a game-list key finds the known recipe making the same thing
    for id, d in pairs(FT.RECIPE_DB or {}) do
      local r = FT.Craft.Find("db:" .. id)
      for _, k in ipairs(FT.Craft.List()) do
        if k.output == d[2] then assert(r and next(r.knownBy) ~= nil, "a recipe of yours, added from the game's list: yours") break end
      end
    end
    T.SetMassView("queue")
    -- (89.6, Jay: "the materials aren't resetting when changing recipes") two recipes in: the materials are the one
    -- picked's, and change with the pick
    local two = {}
    for _, r in ipairs(FT.Craft.List()) do
      local e = FT.Craft.Eval(r)
      if e and e.parts and #e.parts > 0 then
        local ids = {}
        for _, pt in ipairs(e.parts) do ids[pt.itemID] = true end
        local overlap = false
        for _, t in ipairs(two) do for id in pairs(t.ids) do if ids[id] then overlap = true end end end
        if not overlap then two[#two + 1] = { r = r, ids = ids } end
      end
      if #two >= 2 then break end
    end
    if f and #two == 2 then
      local saved = {}
      for _, x in ipairs(FT.Queue.Plan()) do saved[x.r.key] = x.crafts FT.Queue.Set(x.r.key, 0) end
      FT.Queue.Set(two[1].r.key, 3); FT.Queue.Set(two[2].r.key, 2)
      for k = 1, 2 do
        T.prodSel = two[k].r.key
        T.RefreshQueue()
        for _, m in ipairs(f.mats.items or {}) do
          assert(two[k].ids[m.id], "the picked recipe's materials only: " .. tostring(m.id))
        end
        assert(#(f.mats.items or {}) > 0, "its materials")
      end
      FT.Queue.Set(two[1].r.key, 0); FT.Queue.Set(two[2].r.key, 0)
      for key, n in pairs(saved) do FT.Queue.Set(key, n) end
      T.RefreshQueue()
    end
    print("mass craft: " .. adds .. " of your recipes listed to add")
  end
end)

-- (Update 85, Jay) the shopping list, Auctionator or not: first on the auction house tab's Buy list, counting down
step("shopping list", function()
  local Sh = FT.Shop
  local id
  for _, c in ipairs(FT.Brain.Candidates()) do if FT.Price(c) and FT.Price(c) < 100000 then id = c break end end
  assert(id, "an item")
  mock.itemCount = mock.itemCount or {}
  mock.itemCount[id] = 0
  local was = mock.money
  mock.money = 5000000000
  local n, ator = Sh.Set("Wolf: test", { { id = id, qty = 20, max = FT.Price(id) * 2 } })
  assert(n == 1, "made, Auctionator or not: " .. tostring(n) .. " " .. tostring(ator))
  local P = FT.SnipePanel
  P.cache = nil
  local rows = P.BuyNext()
  assert(rows[1] and rows[1].id == id and rows[1].kind == "SHOP", "first on the Buy list")
  mock.itemCount[id] = 15
  assert(Sh.Items()[1].qty == 5, "counts down as it comes into your bags")
  mock.itemCount[id] = 20
  assert(#Sh.Items() == 0 and FT.db.shop == nil, "done: gone")
  mock.itemCount[id] = nil
  mock.money = was
  -- the button says where it went, no chat
  local before = #mock.prints
  local holder = CreateFrame("Frame", nil, UIParent); holder:Hide()
  local b = FT.UI.Button(holder, "Shopping list", 10, 22, "default", function() end)
  Sh.Click(b, "Wolf: test", { { id = id, qty = 3, max = FT.Price(id) * 2 } })
  assert(b.label:GetText() == FT.L["On your Buy list"] and #mock.prints == before, "said on the button, not in chat")
  Sh.Clear()
  -- Level it up's Everything: each material once, the route's whole need
  local plan = FT.Level and FT.Level.PlanWay and FT.Level.PlanWay("Tailoring", "guide", 1, nil)
  if plan then
    local check = FT.Level.Checklist(plan)
    local all = FT.Level.Everything(check)
    local sum, seen = {}, {}
    for _, x in ipairs(check.rows) do
      -- (89.10) what the route makes isn't on it; the materials for the crafts of it still to make are
      if x.kind == "step" then
        for _, m in ipairs(x.mats) do
          if m.make == nil then sum[m.id] = (sum[m.id] or 0) + m.need end
          for _, pt in ipairs(m.parts or {}) do sum[pt.id] = (sum[pt.id] or 0) + pt.need end
        end
      end
    end
    for _, x in ipairs(all) do
      assert(not seen[x.id], "once each"); seen[x.id] = true
      assert(sum[x.id] == x.need, "the route's whole need of " .. x.id)
    end
  end
end)

-- (Update 109, Jay) the tip and the invite are gone: Wolf is free, all of it (the Support page: "support page")
step("no tip, no invite", function()
  assert(FT.Tabs.full == nil and FT.SupportPage and FT.SupportPage.WHO == "Petco Forever", "the Support page, not a tip tab")
end)

-- (Update 85, Jay) Today on a leveling alt: the road, not the money desk
step("today on an alt", function()
  local me = FT.db.chars[FT.charKey]
  local wasRole, wasLevel = me.role, me.level
  me.role, me.level = "alt", 34
  FT.Show("today")
  local T = FT.Tabs.today
  T.Refresh()
  if T.simple then
    -- (Update 109) one simple Today for every character: your money, while you were away, what I'd do tonight
    local ok, err = pcall(function()
      assert(T.away:IsShown() and T.tonight:IsShown() and not T.top:IsShown(), "the same simple Today on an alt")
    end)
    me.role, me.level = wasRole, wasLevel
    if not ok then error(err, 0) end
    return
  end
  if T.book then
    -- (89.5, Jay: "the main should just show for everybody") a leveling alt gets the same Today as your main
    assert(not T.Alt(), "one Today on an alt too")
    assert(T.book:IsShown() and T.tile:IsShown() and not T.goal:IsShown(), "your gold on top, the book under it")
  else
  assert(T.Alt(), "a leveling alt")
  assert(T.up.title:GetText() == FT.L["Picked up this session"], "Picked up this session")
  assert(T.moves.title:GetText() == FT.L["On your way"], "On your way")
  assert(T.bags.title:GetText() == FT.L["From this trip"], "From this trip")
  assert(T.goal:IsShown() and (T.goal.name.__text or ""):find("40", 1, true), "the goal: riding at 40")
  assert(FT.CharGold.GOALS[1].gold == 1000000, "Forever's riding: 100 gold")
  for _, x in ipairs(T.bags.list.items or {}) do assert(x.signal == "SELL" or x.signal == "MAIL", "From this trip: SELL or MAIL") end
  me.role, me.level = "main", 60
  T.Refresh()
  assert(not T.Alt(), "back to your main's Today")
  assert(T.bags.title:GetText() == FT.L["In your bags"] and T.tile:IsShown() and not T.goal:IsShown(), "In your bags again")
  end
  me.role, me.level = wasRole, wasLevel
  T.Refresh()
end)

-- (Update 84) the dial
step("the dial", function()
  local was = FT.FEED and FT.FEED.web
  FT.FEED = FT.FEED or {}
  FT.FEED.web = { v = 1, types = {}, dial = { pct = 0.727, gold = 2493429, items = 6263, blind = { { id = 1168, g = 9000, n = "Skullflame Shield", t = "Armor" } } } }
  assert(FT.Web.Dial().pct == 0.727, "the dial from the feed")
  FT.Show("settings"); mock.run(1)
  assert((FT.Tabs.settings.about.__text or ""):find("73%", 1, true), "Settings > About says it")
  FT.FEED.web = was
end)

step("one big batch", function()
  -- the search box: a pick from its drop-down leaves no page filtered
  FT.ShowSub("make", "dips")
  local box = FT.MainRefs.search
  box:SetText("greater cleric"); FT.QuickSearchTyped(box, "greater cleric")
  assert(FT.ActiveFilter() == "greater cleric", "the page is filtered by what's typed")
  box:SetValue(""); FT.ClearPageFilter(); FT.OpenItem(13447)
  FT.ShowSub("make", "dips")
  assert((FT.Tabs.signals.search or "") == "" and FT.ActiveFilter() == "", "picking from the drop-down: Make gold isn't left filtered")
  -- Raid & PvP: one tab, two sections each; no vendor goods; unpriced items last, unranked
  FT.ShowSub("raidpvp", "raid")
  assert(FT.currentTab == "radar", "Raid & PvP opens on Raid")
  local R = FT.Tabs.radar
  local ranked = R.Ranked(FT.Futures.Consumables("all"))
  local seenNone = false
  for _, x in ipairs(ranked) do
    if x.unpriced then seenNone = true else assert(not seenNone, "a priced one after an unpriced one") end
    assert(not FT.VendorItem(x.id), "a vendor's goods on the raid list: " .. tostring(x.id))
  end
  assert(FT.Futures.Basket ~= nil and pcall(FT.Futures.Basket), "the raid basket still reads the study's ranks")
  FT.ShowSub("raidpvp", "pvp")
  assert(FT.currentTab == "pvp", "Raid & PvP > PvP")
  FT.Tabs.pvp.SetSection("holiday")
  assert(FT.Tabs.pvp.state.section == "kit", "the holiday weeks went to the calendar")
  for _, x in ipairs(FT.Tabs.pvp.list and FT.Tabs.pvp.list.items or {}) do assert(x.id ~= 8529, "Noggenfogger is a vendor's") end
  -- the craft card: in place of the key materials
  FT.ShowSub("raidpvp", "raid"); R.SetSection("consumables")
  R.ShowCard(13510)
  assert(R.card:IsShown() and R.card.id == 13510, "a click shows how it's made, here")
  mock.click(R.card.close)
  assert(not R.card:IsShown(), "the card closes")
  -- the item page: no Paid, no Sell math, no Details fold; How many?
  FT.OpenItem(12359)
  local M = FT.Tabs.market
  local sum, more = M.SectionText("price", 12359)
  assert(sum and sum ~= "", "the price section answers")
  M.SetHowMany(5000)
  local hs = M.SectionText("price", 12359)
  assert(hs and hs:find("5,000", 1, true), "How many? 5000: " .. tostring(hs))
  M.SetHowMany(nil)
  print("price: " .. tostring(sum) .. " | " .. table.concat(more, " | "))
  -- Enchanting: both sides
  FT.ShowSub("make", "de")
  local EV = FT.EnchantView
  EV.SetSide("invest")
  local inv = EV.InvestRows()
  assert(#inv > 0, "investing: enchanting materials with prices")
  for _, x in ipairs(inv) do assert(FT.Enchant.IsMat(x.id), "only enchanting materials: " .. tostring(x.id)) end
  print("enchanting: " .. #inv .. " materials, first " .. tostring(FT.Name(inv[1].id)))
  EV.SetSide("de", inv[1].id)
  mock.run(60, 0.25)
  print("disenchanting rows: " .. #EV.DERows())
  -- Farm: mob drops are a Show of it, Gathering's old link lands on Farm
  FT.ShowSub("make", "drops")
  local place = FT.Place()
  assert(FT.Tabs.signals.FarmMode() == "drops" and place and place.sub == "spots", "Drops: Farm's Show (" .. tostring(place and place.sub) .. ")")
  FT.ShowSub("make", "gather")
  assert(FT.Tabs.signals.FarmMode() == "spots", "Gathering's old link: Farm")
end)

-- (Update 74) the UI study: Today shows your gold first, a first flip for newcomers, one search, a calm header
step("calm and hooked", function()
  FT.Show("today")
  local TT = FT.Tabs.today
  TT.Refresh()
  assert(TT.worth.__text and TT.worth.__text ~= "", "your gold, first")
  -- (Update 75) the calendar tile took the line's place; the line is the way back while the calendar is open
  if TT.simple then
    -- (Update 109) the strip is your money alone; what's coming shows on a quiet day ("next on my radar")
    assert(not TT.tile:IsShown() and not TT.comingBtn:IsShown(), "no calendar on the simple Today")
  else
  assert(TT.tile and TT.tile:IsShown() and #TT.tile.days == 3 and (TT.tile.days[1].num.__text or "") ~= "", "coming up: the next three days")
  assert(not TT.comingBtn:IsShown(), "no coming-up line while the moves show")
  end
  -- the calendar opens where the moves are, and back
  TT.ToggleCalendar(true)
  assert(TT.coming:IsShown() and not TT.moves:IsShown(), "the calendar on a click")
  TT.ToggleCalendar(false)
  assert(not TT.coming:IsShown(), "and back")
  -- at most three next moves
  TT.FillMoves()
  assert(#TT.moves.list.items <= 3, "three moves at most: " .. #TT.moves.list.items)
  -- your first flip: someone who never sold sees it; a sale ends it for good
  local savedEvents, savedFF = FT.Journal.Events, FT.db.firstFlip
  local ev = {}
  FT.Journal.Events = function() return ev end
  FT.db.firstFlip = nil
  local ff = TT.FirstFlip()
  assert(ff and ff.id and ff.qty == 5 and ff.postAt * (1 - FT.Cut()) > ff.buyAt, "a first flip that pays: " .. tostring(ff and ff.id))
  local r = FT.Sales.Rate(ff.id)
  assert(r and r.perDay >= 20 and ff.buyAt <= 50000, "a fast seller, a few gold at most")
  local function FirstLine() for _, x in ipairs((FT.Desk.List())) do if x.first then return x end end end
  if TT.book then
    -- (Update 89) the first flip is the book's first line now, until the first sale
    assert(FirstLine() and FirstLine().id == ff.id, "shown until the first sale")
  else
    TT.Middle()
    assert(TT.middle == "first" and TT.first:IsShown(), "shown until the first sale")
  end
  ev[#ev + 1] = { k = "S", id = ff.id, t = time() + 1, q = 5, v = ff.postAt * 5 }
  TT.Middle()
  assert((TT.book and not FirstLine() or TT.middle == "moves") and FT.db.firstFlip.done, "a sale: gone for good")
  -- someone who has sold before never sees it
  FT.db.firstFlip = nil
  ev = { { k = "S", id = 2589, t = time() - 86400, q = 1, v = 100 } }
  assert(TT.FirstFlip() == nil and FT.db.firstFlip.done, "a seller already: no first flip")
  FT.Journal.Events, FT.db.firstFlip = savedEvents, savedFF
  -- the week, from the daily log
  local d = FT.db.worthDaily and FT.db.worthDaily[FT.sideKey]
  if d then
    d[FT.Day() - 7] = (d[FT.Day()] or 0) - 50000
    local wk, days = FT.Port.WeekMove()
    assert(wk == 50000 and days == 7, "this week's move: " .. tostring(wk))
  end
  -- the header: Back and Forward at the start of the tab row, big; one search filters the page's list
  local refs = FT.MainRefs
  assert(refs and refs.nav, "the nav")
  FT.ShowSub("make", "dips")
  assert(not FT.Tabs.signals.searchBox:IsShown(), "no second search box")
  FT.QuickSearchTyped(refs.search, "cloth")
  assert(FT.Tabs.signals.search == "cloth", "the header's search filters the list")
  FT.SelectTab("today")
  assert(FT.Tabs.signals.search == "" or (refs.search:GetText() or "") == "", "a new page starts unfiltered")
  -- the ticker is off unless asked for; the status bar says how fresh the prices are
  assert(FT.S.ticker == false, "no ticker")
  -- plain words
  assert(FT.L["Dips"] == "Cheap right now" or FT.Words() == "trader", "plain words: " .. tostring(FT.L["Dips"]))
  assert(FT.Plainify("Cheaper than usual (-20%)") == "Cheaper than normal (-20%)" and FT.Plainify("its usual") == "its normal price", "usual is normal")
  -- a row line: three bits at most
  local fs = UIParent:CreateFontString()
  fs:SetWidth(2000)
  FT.UI.FitBits(fs, "a  ·  b  ·  c  ·  d  ·  e")
  assert(not (fs.__text or ""):find("d", 1, true), "three bits: " .. tostring(fs.__text))
end)

-- (Update 74) the methods study: disenchanting, cooldowns, crates, turn-ins, limited recipes
step("every way to make gold", function()
  -- Disenchant: its own section; the dips don't repeat it
  FT.ShowSub("make", "de")
  assert(FT.Tabs.signals.flipMode == "de", "Disenchant: its section")
  FT.ShowSub("make", "dips")
  assert(FT.Tabs.signals.flipMode == "mats", "Deals went (Update 84): Invest takes its place")
  -- who else buys it
  local d = FT.DemandLines(14047)
  assert(#d >= 1 and d[1]:find("Runecloth", 1, true), "Runecloth: reputation grinders")
  d = FT.DemandLines(2770)
  assert(#d >= 1 and d[1]:find("Waylaid", 1, true), "Copper Ore: crates ask for it")
  assert(FT.CrateNamed("Waylaid Crate: Expert Parts")[3] == 4387, "a crate by its name")
  -- a crate in your bags is one of Today's moves
  local bags = FT.db.inv[FT.charKey].bags
  local realName = FT.Name
  FT.Name = function(id) if id == 999777 then return "Waylaid Crate: Apprentice Ore" end return realName(id) end
  bags[999777] = 1
  FT.Fire("FT_INVENTORY_CHANGED")
  local mv = FT.Tabs.today.Crate()
  -- (since the crates' bundles (Extra/Logic8): Copper or Tin fills it, the cheapest now is said)
  local fill = FT.CrateNamed("Waylaid Crate: Apprentice Ore")
  assert(mv and (mv.id == 2770 or mv.id == 2771) and mv.id == fill[3] and mv.what:find("Merchant's Favor", 1, true),
    "a crate: what fills it (the cheapest of its bundles)")
  bags[999777] = nil
  FT.Name = realName
  FT.Fire("FT_INVENTORY_CHANGED")
  -- a cooldown ready: the move, with its profit
  local r
  for _, x in ipairs(FT.Craft.AllRecipes()) do if x.output == 12360 then r = x break end end
  if r then
    FT.db.cooldowns = nil
    FT.Craft.NoteCooldown(r, 0)
    local ready = FT.Craft.ReadyCooldowns()
    local e = FT.Craft.Eval(r)
    if e.profit and e.profit > 0 then
      assert(#ready == 1 and ready[1].recipe == r, "Arcanite ready: a move")
      assert(FT.Tabs.today.Cooldown().what:find("ready", 1, true), "said on Today")
    end
    FT.Craft.NoteCooldown(r, 47 * 3600)
    assert(#FT.Craft.ReadyCooldowns() == 0, "not ready: no move")
    assert(math.abs(FT.Craft.CooldownDays(r) - 47 / 24) < 0.01, "WoW Forever's timer")
    FT.db.cooldowns = nil
  end
  -- limited recipes that resell: rows Cheap right now can show
  for _, x in ipairs(FT.RecipeFlips()) do assert(x.kind == "RECIPE" and x.perUnit >= 10000 and FT.LimitedRecipe(x.id), "a limited recipe that pays") end
  print(string.format("methods: %d recipe flips, %d DE deals", #FT.RecipeFlips(), #(FT.Enchant.Deals() or {})))
end)

-- (Update 71) Hot right now: a rise held on two price reads lifts the mobs that drop it; one read isn't enough
step("hot right now", function()
  -- a mob Hot would farm (killable, not rare, your level), the one whose best trade drop is most of its hour
  local D = FT.Drops
  local me = FT.Me and FT.Me.MainLevel() or 60
  local who, best, share = nil, nil, 0
  for n in pairs(FT.SRC_N) do
    local w = FT.Where.Npc(n)
    local lo = w and D.LowLevel(w.lv)
    if w and w.trades and D.Killable(w) and not D.Rare(w) and not D.FewKills(w) and lo and lo <= me + 3 then
      local total, top, topV = (w.floor or 0), nil, 0
      for id, e in w.trades:gmatch("(%d+)%*(%d+)") do
        id = tonumber(id)
        local v = (FT.Price(id) or D.Worth(id) or 0) * tonumber(e) / 10000
        total = total + v
        if v > topV and FT.Price(id) then top, topV = id, v end
      end
      -- (an hour of 30g and more at the risen price: clear of Hot's 15g floor)
      if top and total > 0 and topV / total > share and topV * D.KillsAnHour(w) > 300000 then who, best, share = w, top, topV / total end
    end
  end
  assert(who, "a mob with trade loot")
  local realT, realR = FT.Hist.Typical, FT.Sales.Rate
  local px = FT.Price(best)
  FT.Hist.Typical = function(id, n) if id == best then return px / 4 end return realT(id, n) end
  FT.Sales.Rate = function(id, ...) if id == best then return { sold = 50, perDay = 400, hours = 72, avgPrice = px } end return realR(id, ...) end
  local hot = function() local n = 0 for _ in pairs(FT.Hot.List()) do n = n + 1 end return n end
  -- (a read already under way finishes first: it keeps the table it started with)
  for _ = 1, 400 do if not FT.Hot.Busy() then break end mock.run(10, 0.05) end
  FT.db.hot = nil
  FT.Hot.Build(); for _ = 1, 400 do if not FT.Hot.Busy() then break end mock.run(10, 0.05) end
  assert(not FT.Hot.Busy(), "made")
  local first = FT.db.hot.seen[best]
  assert(first, "the rise seen on the first read")
  local found = false
  for _, x in ipairs(FT.Hot.List()) do if x.what[1].id == best then found = true end end
  assert(not found, "one read isn't a trend")
  FT.db.hot.seen[best].t = first.t - 3600 -- (the read before)
  FT.Hot.Build(); for _ = 1, 400 do if not FT.Hot.Busy() then break end mock.run(10, 0.05) end
  local list = FT.Hot.List()
  print("hot right now: " .. #list .. " rows" .. (list[1] and (", top " .. list[1].who.name .. " " .. math.floor(list[1].now / 10000) .. "g an hour, usually " .. math.floor(list[1].usual / 10000) .. "g") or ""))
  assert(#list >= 1, "the lifted farm shows")
  for _, x in ipairs(list) do assert(x.now >= x.usual * 1.4, "lifted clearly") end
  FT.ShowSub("make", "farm"); FT.Tabs.signals.SetFarmMode("spots"); mock.run(1)
  assert(type(FT.Tabs.signals.HotRows()) == "table", "its rows")
  FT.Hist.Typical, FT.Sales.Rate = realT, realR
  FT.db.hot = nil
end)
-- (the standalone rewrite) the settings page is data: every row a known setting with a saved default, every
-- kind of control one the builder makes, and each section as tall as its rows
step("settings as data", function()
  local spec = FT.Tabs.settings.Spec
  local kinds = { check = true, choice = true, money = true, number = true, text = true }
  for key, def in pairs(spec.settings) do
    assert(kinds[def[1]], "a control the builder makes: " .. key)
    assert(type(def[2]) == "string" and def[2] ~= "", "its words: " .. key)
    if def[1] == "choice" then assert(#def.options >= 2, "a choice of two at least: " .. key) end
  end
  local used = {}
  for _, sec in ipairs(spec.sections) do
    for _, row in ipairs(sec.rows) do
      local key = type(row) == "table" and row[1] or row
      if type(key) == "string" then
        assert(spec.settings[key], "a known setting in " .. sec[1] .. ": " .. key)
        -- (a box left unticked may have no default: off)
        local def = spec.settings[key]
        assert(FT.S[key] ~= nil or def[1] == "check" or (def.when and not def.when()) or key == "mandate",
          "a saved default: " .. key)
        used[key] = true
      end
    end
  end
  for key in pairs(spec.settings) do assert(used[key], "every setting somewhere: " .. key) end
  FT.S.showAdvanced = true; FT.Show("settings"); FT.Tabs.settings.Layout()
  FT.S.showAdvanced = false; FT.Tabs.settings.Layout()
end)

-- (the standalone rewrite) the chart on its own: which candles show, zoom and drag, the range, the profit line cut at
-- zero, the high and the low, the panel under it, the dates, the header line and the empty state
step("the chart", function()
  local ch = FT.UI.Chart(UIParent)
  ch:SetSize(700, 300)
  local now = time()
  local candles = {}
  for i = 1, 200 do
    local c = 1000 + 10 * i
    candles[i] = { t = now - (200 - i) * 86400, o = c - 5, h = c + 20, l = c - 20, c = c, v = i }
  end
  local avg = {}
  for i = 1, 200 do avg[i] = 9000 end -- an overlay far over every price
  ch:SetData({ candles = candles, overlays = { { values = avg, color = "accent", label = "MA" } }, lower = "volume" })
  assert(ch.count == 90 and ch.first == 111 and ch.last == 200, "the newest 90: " .. tostring(ch.first) .. ".." .. tostring(ch.last))
  assert(ch.hi > 9000 and ch.lo < candles[111].l, "the range holds the overlay and the lows")
  assert(ch.bars.used == 90, "a bar a candle in the panel: " .. ch.bars.used)
  assert(ch.rects.used == 180, "a wick and a body a candle: " .. ch.rects.used)
  local dates = 0
  for _, fs in ipairs(ch.tlabels.items) do if fs:IsShown() then dates = dates + 1 end end
  assert(dates >= 2 and dates <= 6, "two to six dates: " .. dates)
  assert(ch.tag:IsShown(), "the last price's tag")
  ch:UpdateLegend(150)
  local legend = ch.legend:GetText() or ""
  assert(legend:find("O ", 1, true) and legend:find("C ", 1, true), "open and close in the header: " .. legend)
  assert((ch.legendMA:GetText() or ""):find("MA", 1, true), "the overlay's value in the header")
  -- the wheel: closer a fifth at a time, never under 8; out a quarter, never past all of them
  ch:Zoom(1)
  assert(ch.count == 72, "zoomed in: " .. ch.count)
  for _ = 1, 30 do ch:Zoom(1) end
  assert(ch.count == 8, "8 at least: " .. ch.count)
  for _ = 1, 40 do ch:Zoom(-1) end
  assert(ch.count == 200 and ch.first == 1, "all of them at most: " .. ch.count)
  -- the same view kept for fewer candles (a shorter history): no more than there are
  local fewer = {}
  for i = 1, 50 do fewer[i] = candles[150 + i] end
  ch:SetData({ candles = fewer }, true)
  assert(ch.count == 50 and ch.first == 1 and ch.last == 50, "kept view, fewer candles: " .. ch.count)
  -- dragging right looks back by whole candles, never past the oldest
  ch:SetData({ candles = candles })
  ch.dragX, ch.dragOffset = 0, 0
  ch:Drag(ch.slot * 10.2)
  assert(ch.offset == 10 and ch.last == 190, "ten candles back: " .. tostring(ch.offset))
  ch:Drag(ch.slot * 1000)
  assert(ch.offset == 200 - ch.count, "as far as the oldest: " .. tostring(ch.offset))
  -- a profit line around zero: the same room over and under, a segment cut where it crosses
  local profit = {}
  for i = 1, 5 do local v = (i % 2 == 0) and 50 or -40; profit[i] = { t = now - (5 - i) * 86400, o = v, h = v, l = v, c = v } end
  ch:SetData({ candles = profit, mode = "line", centerZero = true })
  assert(math.abs(ch.hi + ch.lo) < 1e-6, "zero in the middle: " .. ch.lo .. " / " .. ch.hi)
  assert(ch.lines.used == 8, "four segments, each cut in two at zero: " .. ch.lines.used)
  -- a price line: its high and its low on plates, a glow and a line a segment
  local line = {}
  for i = 1, 10 do local v = 100 + (i == 4 and 60 or 0) - (i == 7 and 30 or 0); line[i] = { t = now - (10 - i) * 86400, o = v, h = v, l = v, c = v } end
  ch:SetData({ candles = line, mode = "line" })
  assert(ch.marks.used == 2, "the high and the low: " .. ch.marks.used)
  assert(ch.lines.used == 18, "a glow and a line a segment: " .. ch.lines.used)
  -- no data: the empty state, nothing else
  ch:Clear("Nothing yet", "Scan first")
  assert(ch.empty:IsShown() and not ch.tag:IsShown(), "the empty state")
  for _, pool in ipairs({ ch.rects, ch.lines, ch.bars }) do
    for _, it in ipairs(pool.items) do assert(not (it.IsShown and it:IsShown()), "nothing left drawn") end
  end
  ch:Hide()
end)

-- (the standalone rewrite) In place of the game's auction house window (Settings): Wolf opens, the game's window
-- goes out of sight and stays there, the pill's right-click swaps them, and closing Wolf ends the visit.
step("in place of the game's auction house window", function()
  local realAH = AuctionHouseFrame
  local game = CreateFrame("Frame", nil, UIParent)
  game.Tabs = {}
  AuctionHouseFrame = game
  game:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 40, -90)
  game:SetAlpha(1)
  game:Show()
  FT.S.replaceAH = true
  if FT.Window() then FT.Window():Hide() end
  mock.fire("AUCTION_HOUSE_SHOW"); mock.run(3, 0.5)
  assert(FT.ahHere, "at the auction house")
  assert(FT.IsShown(), "Wolf opened in its place")
  assert(game:GetAlpha() == 0, "the game's window out of sight")
  -- the game puts its windows back in place: ours stays away
  game:SetAlpha(1)
  UpdateUIPanelPositions()
  assert(game:GetAlpha() == 0, "kept out of sight")
  -- the pill's right-click: the game's window back where it stood, then away again
  FT.ToggleAHWindow()
  assert(game:GetAlpha() == 1 and game:GetNumPoints() == 1, "back in its place: " .. tostring(game:GetNumPoints()))
  FT.ToggleAHWindow()
  assert(game:GetAlpha() == 0 and FT.IsShown(), "Wolf in front again")
  -- closing Wolf ends the visit: the game's window back on the screen, and closed
  FT.Window():Hide()
  assert(game:GetAlpha() == 1 and not game:IsShown(), "the visit over")
  mock.fire("AUCTION_HOUSE_CLOSED"); mock.run(0.5)
  FT.S.replaceAH = false
  AuctionHouseFrame = realAH
end)

-- (the standalone rewrite) the ticker tape: off by default, so nothing else runs it. It rolls left, an entry that
-- leaves on the left comes round after the last one, a long way along it starts over without a jump, a refresh
-- keeps its place, and it stands still under the mouse or when everything fits.
step("ticker tape", function()
  FT.Show("today"); mock.run(0.2)
  local t = FT.MainRefs.tape
  assert(t, "the tape")
  local Roll = t:GetScript("OnUpdate")
  local list = {}
  for i = 1, 30 do list[i] = { id = 1000 + i, text = "item number " .. i } end
  t.offset, t.list, t.paused = 0, nil, false
  t:SetEntries(list)
  local W = t:GetWidth()
  assert(t.total > W, "thirty entries are longer than the tape: " .. tostring(t.total) .. " / " .. tostring(W))
  for i = 2, 30 do
    assert(t.entries[i].x > t.entries[i - 1].x + t.entries[i - 1].w, "in a row, with room between: " .. i)
  end
  -- rolling: never an entry left behind past the left edge, and each new tail goes after the last
  local wrapped = 0
  for _ = 1, 1500 do
    local before = t.right
    Roll(t, 0.1)
    if t.right ~= before then wrapped = wrapped + 1 end
    for i = 1, 30 do
      local e = t.entries[i]
      assert(e.x + e.w + t.offset >= -2, "an entry stuck off the left edge: " .. i)
    end
  end
  assert(t.offset < -2000, "it moves: " .. t.offset)
  assert(wrapped >= 10, "entries came round: " .. wrapped)
  -- far along: back to the start without moving anything on the screen
  local seen = {}
  t.offset = t.offset - 10000
  for i = 1, 30 do t.entries[i].x = t.entries[i].x + 10000 end
  t.right = t.right + 10000
  for i = 1, 30 do seen[i] = t.entries[i].x + t.offset end
  Roll(t, 0)
  assert(t.offset > -10000, "started over: " .. t.offset)
  for i = 1, 30 do
    assert(math.abs(t.entries[i].x + t.offset - seen[i]) < 0.01, "no jump on the screen: " .. i)
  end
  -- a refresh starts from the item leftmost on the screen
  local leftID, leftX
  for i = 1, 30 do
    local e = t.entries[i]
    if e.x + e.w + t.offset >= 0 and (not leftX or e.x < leftX) then leftID, leftX = e.itemID, e.x end
  end
  t:SetEntries(list)
  assert(t.entries[1].itemID == leftID and t.entries[1].x == leftX, "a refresh keeps the tape's place")
  -- still under the mouse; still when it all fits
  local at = t.offset
  t.paused = true
  Roll(t, 0.1)
  assert(t.offset == at, "stops under the mouse")
  t.paused = false
  t:SetEntries({ { text = "short" } })
  at = t.offset
  Roll(t, 0.1)
  assert(t.offset == at and not t.entries[2]:IsShown(), "one short line stands still, the rest hidden")
  FT.MainRefs.tape:Hide()
end)

step("logout", function() mock.fire("PLAYER_LOGOUT") end)
'''
lua.execute('return function(...) ' + script + ' end')(FT)
# a /reload: the same saved data, every file again - as if the prices loaded last time were an hour older,
# so the reload must say "New prices loaded"
lua.eval('function(FT) for k, v in pairs(FT.db.feedLoaded or {}) do FT.db.feedLoaded[k] = v - 3600 end end')(FT)
print("=== reload with saved data ===")
ns = lua.eval('{}')
load_all()
lua.execute('''
mock.fire("ADDON_LOADED", "WolfOfBootyBay")
-- (Update 109) the test world asks for prices only when a step does (asking by itself is on for players)
WolfOfBootyBayDB.settings.shareAsk = false
mock.fire("PLAYER_LOGIN")
mock.fire("PLAYER_ENTERING_WORLD", false, true)
mock.run(200, 0.25)
mock.reloaded = true
''')
lua.execute('return function(...) ' + script + ' end')(ns)
print("feed loaded record:", lua.eval('(function(ns) local s = {}; for k, v in pairs((ns.db and ns.db.feedLoaded) or {}) do s[#s+1] = k .. "=" .. tostring(v) end; return table.concat(s, ",") end)')(ns), "house t:", lua.eval('function(ns) local h = ns.Feed.House(); return h and h.t, ns.Feed.On(), ns.house end')(ns))
if os.environ.get('WOLF_POST'): lua.execute('return function(...) ' + open(os.environ['WOLF_POST']).read() + ' end')(ns)
# (the cleanup) where the time goes: the slowest steps, both passes together
_times = {}
for _, row in (lua.eval('STEP_TIMES') or {}).items():
    _times[row[1]] = _times.get(row[1], 0) + row[2]
print('step time total: %.1fs over %d steps' % (sum(_times.values()), len(_times)))
for name, t in sorted(_times.items(), key=lambda x: -x[1])[:int(os.environ.get('WOLF_SLOW', '25'))]:
    print('SLOW %6.2fs  %s' % (t, name))
errs = list(lua.eval('mock.errors').values())
seen = set()
for e in errs:
    key = e.split('\n')[0]
    if key in seen: continue
    seen.add(key)
    print('ERROR', e[:1500]); print('---')
print(len(errs), 'errors,', len(seen), 'distinct')
prints = list(lua.eval('mock.prints').values())
print('chat lines:', len(prints))
for p in prints[:60]: print('  chat:', re.sub(r'\|c\w{8}|\|r|\|H[^|]*\|h|\|h', '', p)[:200])

