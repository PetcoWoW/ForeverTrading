-- Wolf: test code for the Raid & PvP tab, removed in Update 126 with the tab (from tools/test/loadtest.py)

for _, tab in ipairs({ "today", "market", "make", "you", "signals", "radar", "pvp", "calc", "portfolio", "sessions", "sell", "settings", "craft" }) do

  FT.Show("radar")
  assert(FT.Tabs.radar.sign, "radar sign")
  FT.Show("market")

  FT.Show("radar")
  FT.Tabs.radar.Refresh()
  FT.db.inv[FT.charKey].bags[mats[1].id] = nil

  -- Raid night: the kit as buy / craft / have
  FT.Show("radar"); mock.run(0.5)
  local R = FT.Tabs.radar
  R.SetSection("night"); mock.run(0.5)
  assert(R.guide:IsShown(), "Raid night: the guide")
  local rk = Kinds(R.guide)
  assert((rk.box or 0) == 1 and (rk.card or 0) >= 3, "Raid night: before raid night, and the kit's cards")
  R.SetSection("consumables"); mock.run(0.2)
  assert(not R.guide:IsShown(), "Consumables: the lists again")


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


  -- the page: Gear > Raid crafts
  FT.Show("radar")
  FT.Tabs.radar.SetSection("gear")
  FT.Tabs.radar.SetGear("tier")
  FT.Tabs.radar.SetGear("bis")
  FT.Tabs.radar.SetSection("consumables")


  for _, key in ipairs({ "today", "market", "signals", "portfolio", "sessions", "radar", "pvp", "calc", "settings" }) do

  FT.Tabs.market.SetFilter("all")
  FT.Tabs.radar.SetSection("consumables")

step("radar shown", function()
  FT.Show("radar")
  -- (v0.51: the old Radar's own list is gone; its calendar stays)

  FT.ShowSub("make", "pvp")
  assert(FT.currentTab == "pvp", "Make gold > PvP")
  local pv

  FT.ShowSub("make", "raid")
  assert(FT.currentTab == "radar", "Make gold > Raids")
  FT.Show("today")

  assert(table.concat(keys, ",") == "invest,levelmats,services,de,events,crates,gather,spots,dungeons,mass", "Make gold's sections: " .. table.concat(keys, ","))
  -- (Update 75) Raid & PvP is one tab; Holdings last
  assert(table.concat(FT.TAB_ORDER, ",") == "today,market,make,craft,raidpvp,you,settings", "the top tabs: " .. table.concat(FT.TAB_ORDER, ","))
  FT.ShowSub("make", "raid"); assert(FT.currentTab == "radar", "the old Make gold > Raids opens the Raids tab")
  FT.ShowSub("make", "pvp"); assert(FT.currentTab == "pvp", "the old Make gold > PvP opens the PvP tab")
  assert(not FT.Tabs.radar.bar and not FT.Tabs.pvp.bar, "no Make gold section bar on Raids or PvP")

    FT.Show("radar")
    for _, sec in ipairs({ "consumables", "gear", "fire", "kit" }) do
      FT.Tabs.radar.SetSection(sec)
      assert(FT.Tabs.radar.Strip() ~= "", "the Raids line: " .. sec)
    end
    FT.Tabs.radar.SetSection("consumables")


    FT.Show("pvp")
    for _, sec in ipairs({ "kit", "twinks", "holiday", "eng", "kit" }) do FT.Tabs.pvp.SetSection(sec) end
    FT.Tabs.pvp.SetBracket(1); FT.Tabs.pvp.SetBracket(6)


  if bgDay then
    bgDay.evBtn:GetScript("OnClick")(bgDay.evBtn)
    assert(FT.currentTab == "pvp", "a battleground week's tag opens PvP: " .. tostring(FT.currentTab))
    FT.Show("today")
  end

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


-- the layout check's Raid & PvP pages
    { "make: raid prep", "radar", function() FT.ShowSub("make", "raid") end },
    { "raid: craft card", "radar", function() FT.ShowSub("raidpvp", "raid"); FT.Tabs.radar.SetSection("consumables"); FT.Tabs.radar.ShowCard(13510) end },
    { "pvp: craft card", "pvp", function() FT.ShowSub("raidpvp", "pvp"); FT.Tabs.pvp.ShowCard(13442) end },
    { "make: raids", "radar", function() FT.ShowSub("make", "raid") end },
    { "make: pvp", "pvp", function() FT.ShowSub("make", "pvp") end },
    { "futures", "radar", function() FT.Tabs.radar.SetSection("consumables") end },
    { "futures: gear", "radar", function() FT.Tabs.radar.SetSection("gear") end },
    { "raids: fire", "radar", function() FT.Tabs.radar.SetSection("fire") end },
    { "raids: kit", "radar", function() FT.Tabs.radar.SetSection("kit") end },
    { "raids: back", "radar", function() FT.Tabs.radar.SetSection("consumables") end },
    { "pvp: low kit", "pvp", function() FT.Tabs.pvp.SetSection("kit"); FT.Tabs.pvp.SetBracket(1) end },
    { "pvp: twinks", "pvp", function() FT.Tabs.pvp.SetSection("twinks") end },
    { "pvp: holiday", "pvp", function() FT.Tabs.pvp.SetSection("holiday") end },
    { "pvp: engineering", "pvp", function() FT.Tabs.pvp.SetSection("eng") end },
    { "pvp: back", "pvp", function() FT.Tabs.pvp.SetSection("kit"); FT.Tabs.pvp.SetBracket(6) end },

