# Truth checks (Update 77): the addon on a real price feed, its answers held against the market. The load test proves
# nothing crashes; this proves the numbers make sense. Born of the vendor mix-up that went out for weeks: ~500 items
# Wolf thought a vendor sold cheaply, so their craft costs were 10x too low and every buy list left them out.
#   python3 tools/test/truth.py . path/to/Feed.lua     (exit 1 on any failure)
import sys, os
import lupa.lua51 as L51
root, feed = sys.argv[1], sys.argv[2]
here = os.path.dirname(os.path.abspath(__file__))
lua = L51.LuaRuntime(unpack_returned_tuples=True)
lua.execute(open(os.path.join(here, 'wowmock.lua')).read())
toc = [l.strip().replace('\\', '/') for l in open(os.path.join(root, 'WolfOfBootyBay.toc')) if l.strip() and not l.startswith('#')]
ns = lua.eval('{}')
loader = lua.eval('''function(src, name, ns)
  local f, e = loadstring(src, "@" .. name)
  if not f then print("LOAD", name, e) return end
  local ok, err = pcall(f, "WolfOfBootyBay", ns) if not ok then print("RUN", name, err) end
end''')
for f in toc:
    path = feed if f == 'Data/Feed.lua' else os.path.join(root, f)
    loader(open(path, encoding='utf-8').read(), f, ns)
lua.execute('mock.fire("ADDON_LOADED", "WolfOfBootyBay") mock.fire("PLAYER_LOGIN") mock.fire("PLAYER_ENTERING_WORLD", true, false) mock.run(200, 0.25)')
fails = lua.eval('''function(FT)
  local fails = {}
  local function Fail(what, ...) fails[#fails + 1] = string.format(what, ...) end
  local h = FT.Feed.House()
  if not h then Fail("no feed house read") return fails end

  -- 1. vendor items: nothing that sells briskly on the AH for well over a vendor's price is "sold by a vendor"
  local bad = 0
  for id in pairs(h.raw) do
    local p = FT.Price(id)
    local v, how = FT.VendorBuy(id)
    local rate = FT.Feed.Rate(id)
    if how == "estimate" and p and v and p > v * 2 and rate and rate.perDay >= 10 and not (FT.VENDOR_REAGENTS[id] or FT.VENDOR_GOODS[id]) then
      bad = bad + 1
      if bad <= 8 then Fail("vendor: item %d is priced at a vendor's %d but sells %d a day on the AH at %d", id, v, rate.perDay, p) end
    end
    if FT.VendorSkip(id, p) and p and v and p > v * 2 and rate and rate.perDay >= 10 and not (FT.VENDOR_REAGENTS[id] or FT.VENDOR_GOODS[id]) then
      bad = bad + 1
      if bad <= 8 then Fail("vendor: item %d is left out of buy lists as a vendor item but sells %d a day at %d", id, rate.perDay, p) end
    end
  end

  -- 2. material costs: no material of a recipe costed at under half its AH price by a guessed vendor price
  -- (the everyday reagents - thread, vials, flux - are a vendor's for sure: a pricey AH listing of them doesn't count)
  local checked, cheap, seen = 0, 0, {}
  for rid, d in pairs(FT.RECIPE_DB) do
    for k = 5, #d - 1, 2 do
      local m = d[k]
      local p = FT.Price(m)
      local rate = FT.Feed.Rate(m)
      if not seen[m] and p and rate and rate.perDay >= 20 and not FT.VENDOR_REAGENTS[m] then
        seen[m] = true
        checked = checked + 1
        local u, src = FT.Craft.UnitCost(m)
        if u and src == "vendor~" and u < p * 0.5 then
          cheap = cheap + 1
          if cheap <= 8 then Fail("craft cost: material %d costed %d by a vendor guess, the AH has it at %d", m, u, p) end
        end
      end
    end
  end
  if checked < 150 then Fail("craft cost: only %d materials checked (feed too thin?)", checked) end

  -- 3. the brain answers for everything it's asked about, quickly
  local ids = FT.Brain.Candidates()
  if #ids < 150 then Fail("brain: only %d candidates", #ids) end
  local t0 = debugprofilestop()
  local verdicts, n = {}, 0
  for _, id in ipairs(ids) do
    local ok, c = pcall(FT.Brain.Call, id, FT.An.Stats(id))
    if not ok then Fail("brain: item %d errored: %s", id, tostring(c)) break end
    if c then
      n = n + 1
      verdicts[c.verdict] = (verdicts[c.verdict] or 0) + 1
      if not (c.say and c.verdict) then Fail("brain: item %d has no call line", id) end
      if c.verdict == "BUY" and not c.act then Fail("brain: item %d is a buy with no price", id) end
    end
  end
  local ms = debugprofilestop() - t0
  if n > 0 and ms / n > 2 then Fail("brain: %.2f ms a call (over 2)", ms / n) end
  if (verdicts.BUY or 0) < 5 then Fail("brain: only %d buys among %d calls", verdicts.BUY or 0, n) end

  -- 4. the lists people open aren't near-empty
  local rows = FT.Tabs.signals.LevelMatRows()
  local buys = 0
  for _, r in ipairs(rows) do if r.signal == "BUY" then buys = buys + 1 end end
  if #rows < 30 then Fail("Sells to levelers: only %d rows", #rows) end
  if buys < 5 then Fail("Sells to levelers: only %d buys", buys) end
  print(string.format("truth: %d vendor problems, %d materials checked (%d mispriced), %d brain calls (%.2f ms each; %d buys), Sells to levelers %d rows (%d buys)",
    bad, checked, cheap, n, n > 0 and ms / n or 0, verdicts.BUY or 0, #rows, buys))
  return fails
end''')(ns)
out = [fails[i] for i in range(1, len(fails) + 1)]
for f in out: print("TRUTH FAIL:", f)
print("truth checks:", "ok" if not out else "%d failed" % len(out))
sys.exit(1 if out else 0)
