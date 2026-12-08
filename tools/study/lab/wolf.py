# Wolf's paper-trading lab: Wolf itself, on a past day.
#
# Boots the real addon in the test harness's fake WoW (tools/test/wowmock.lua) with the clock set to the day being
# replayed and that day's feed (feedgen.py), logs in, and asks it what it would do: Flip's deals for what the
# auction house showed at the visit, and the brain's call on every item. Wolf's own code decides; the lab only sets
# the scene. A fresh Wolf for every day (about 3 seconds), so nothing carries over between days but the feed.
import os
import lupa.lua51 as L51

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", "..", ".."))
TEST = os.path.join(ROOT, "tools", "test")

ASK = r'''
local FT, browse, flipMax = ...
local out = { deals = {}, cands = {} }
-- (95.5) what the auction house showed at the visit, as the sniper's round reads it: the cheapest of every item, a
-- row each (F.Row), then the round's end
local F = FT.Flip
F.MAX_HITS = flipMax
F.hits, F.round = {}, (F.round or 0) + 1
for id, e in pairs(browse) do
  F.Row({ itemKey = { itemID = id, itemLevel = 0, itemSuffix = 0 }, minPrice = e.p, totalQuantity = e.q })
end
F.RoundDone()
-- each hit's exact search: the cheap ones, then the next seller at Wolf's own price for it (the lab has daily lows,
-- not order books: the cliff is Wolf's price, as Flip would read it)
local realBook = FT.Hist.Book
FT.Hist.Book = function(id)
  local e = browse[id]
  local real = F.Real(id)
  if not (e and real) then return realBook(id) end
  return { t = time(), levels = { { e.p, e.cheap }, { real, e.cheap * 40 } } }
end
F.deals = nil
F.Build()
FT.Hist.Book = realBook
for id, h in pairs(F.hits) do
  out.cands[#out.cands + 1] = { id = id, p = h.p, real = F.Real(id), perDay = FT.Sales.Rate(id) and FT.Sales.Rate(id).perDay or 0, how = h.how }
end
for _, d in ipairs(F.Deals()) do
  out.deals[#out.deals + 1] = { id = d.id, qty = d.qty, max = d.max, price = d.price, post = d.post, gain = d.gain,
    perDay = d.perDay, conf = d.conf, how = d.how }
end
return out
'''

CALLS = r'''
local FT, ids = ...
local out = {}
local B = FT.Brain
for _, id in ipairs(ids) do
  local ok, c = pcall(B.Call, id, FT.An.Stats(id))
  local ok2, fc = pcall(FT.Call, id)
  if ok and c then
    out[#out + 1] = { id = id, verdict = c.verdict, size = c.size, tag = c.tag, act = c.act,
      kind = ok2 and fc and fc.kind or nil, price = FT.Price(id) }
  end
end
return out
'''


class Wolf:
    def __init__(self, feed_text, now, money):
        self.lua = L51.LuaRuntime(unpack_returned_tuples=True)
        lua = self.lua
        lua.execute(open(os.path.join(TEST, "wowmock.lua")).read())
        lua.execute(open(os.path.join(TEST, "layout.lua")).read())
        lua.execute(f"mock.now = {int(now)}; mock.money = {int(money)}")
        toc = [l.strip().replace("\\", "/") for l in open(os.path.join(ROOT, "WolfOfBootyBay.toc"))
               if l.strip() and not l.startswith("#")]
        self.ns = lua.eval("{}")
        loader = lua.eval('''function(src, name, ns)
  local f, e = loadstring(src, "@" .. name)
  if not f then mock.err("load " .. name, e) return end
  mock.call("run " .. name, f, "WolfOfBootyBay", ns)
end''')
        for f in toc:
            src = feed_text if f == "Data/Feed.lua" else open(os.path.join(ROOT, f), encoding="utf-8").read()
            loader(src, f, self.ns)
        lua.execute('mock.fire("ADDON_LOADED", "WolfOfBootyBay"); mock.fire("PLAYER_LOGIN"); '
                    'mock.fire("PLAYER_ENTERING_WORLD", true, false); mock.run(200, 0.25)')
        self._ask = lua.eval("function(...) " + ASK + " end")
        self._calls = lua.eval("function(...) " + CALLS + " end")

    def errors(self):
        return self.lua.eval("mock.errors and #mock.errors or 0")

    def price(self, item):
        return self.lua.eval("function(FT, id) return FT.Price(id) end")(self.ns, item)

    def rate(self, item):
        return self.lua.eval("function(FT, id) local r = FT.Sales.Rate(id) return r and r.perDay or 0 end")(self.ns, item)

    def flip(self, browse, flip_max=12):
        t = self.lua.table_from({k: self.lua.table_from(v) for k, v in browse.items()})
        r = self._ask(self.ns, t, flip_max)
        deals = [dict(d.items()) for d in r.deals.values()]
        cands = [dict(c.items()) for c in r.cands.values()]
        return deals, cands

    def vendor(self, item):
        return self.lua.eval("function(FT, id) return FT.VendorSell and FT.VendorSell(id) or 0 end")(self.ns, item) or 0

    def calls(self, ids):
        r = self._calls(self.ns, self.lua.table_from(list(ids)))
        return [dict(c.items()) for c in r.values()]
