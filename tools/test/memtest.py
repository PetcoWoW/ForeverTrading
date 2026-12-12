# The login fidelity test: Wolf's memory and frame time at login, with a real price feed and real-sized saved data.
#
#   python3 tools/test/memtest.py <addon dir> <Feed.lua> [SavedVariables .lua] [--seconds 120] [--top 25]
#
# One login in the fake game (no reload pass, so nothing is counted twice). It reports:
#   - memory after the files load, after login, and while the first minutes run (the peak counts garbage too, as the
#     game's own addon-memory number does)
#   - the slowest frames of those minutes (everything Wolf ran in one frame, timers and OnUpdates together)
#   - what Wolf still holds afterwards, grouped by the cache or table that holds it
# The budgets at the bottom fail the run (exit 1) when login goes over them.
import sys, os, argparse
import lupa.lua51 as L51

ap = argparse.ArgumentParser()
ap.add_argument("root")
ap.add_argument("feed")
ap.add_argument("saved", nargs="?")
ap.add_argument("--seconds", type=float, default=120)
ap.add_argument("--top", type=int, default=25)
ap.add_argument("--fresh", action="store_true", help="measure a first-ever login (default: a returning player's, after a first session is saved)")
ap.add_argument("--profile", action="store_true", help="where the time goes in frames over 50 ms (slows every frame down: the times read high)")
ap.add_argument("--made", action="store_true", help="the garbage collector held off: how much is made (allocated) each 5 s, and by which timer")
ap.add_argument("--where", action="store_true", help="with --made: which lines make it (sampled; the run is slower)")
ap.add_argument("--save", help="write the saved data after the run to this file (to reuse with the saved argument)")
ap.add_argument("--budget-held", type=int, default=0, help="KB Wolf may hold after login (0: report only)")
ap.add_argument("--budget-frame", type=float, default=0, help="ms the slowest frame may take (0: report only)")
# (Update 119, Jay: "the peak is very much real") what the game's memory list shows is the peak with garbage, not the
# held number after a forced collect: budgeted too
ap.add_argument("--budget-peak", type=int, default=0, help="KB Wolf may reach while running, garbage included (0: report only)")
a = ap.parse_args()

here = os.path.dirname(os.path.abspath(__file__))
# a returning player: a first session played and saved, then the login measured with that saved data
if not a.fresh and not a.saved:
    import subprocess, tempfile
    a.saved = os.path.join(tempfile.mkdtemp(), "WolfOfBootyBay.lua")
    subprocess.run([sys.executable, os.path.abspath(__file__), a.root, a.feed, "--fresh", "--seconds", "90", "--top", "0",
                    "--save", a.saved], check=True, stdout=subprocess.DEVNULL)
    print("(a first session played and saved: %d KB of saved data)" % (os.path.getsize(a.saved) / 1024))
lua = L51.LuaRuntime(unpack_returned_tuples=True)
lua.execute(open(os.path.join(here, 'wowmock.lua')).read())
lua.execute(open(os.path.join(here, 'layout.lua')).read())
toc = [l.strip().replace('\\', '/') for l in open(os.path.join(a.root, 'WolfOfBootyBay.toc')) if l.strip() and not l.startswith('#')]
ns = lua.eval('{}')
loader = lua.eval('''function(src, name, ns)
  local f, e = loadstring(src, "@" .. name)
  if not f then mock.err("load " .. name, e) return end
  mock.call("run " .. name, f, "WolfOfBootyBay", ns)
end''')
mem = lua.eval('function(full) if full then collectgarbage("collect") end return collectgarbage("count") end')

m0 = mem(True)
if a.saved:
    lua.execute(open(a.saved, encoding='utf-8').read())
m_saved = mem(True)
for f in toc:
    path = a.feed if f == 'Data/Feed.lua' else os.path.join(a.root, f)
    loader(open(path, encoding='utf-8').read(), f, ns)
m_files = mem(True)

if a.made:
    # each background job's allocations, by its name
    lua.eval('''function(FT)
      mock.madeJob = {}
      local real = FT.Job
      mock.jobRuns = {}
      FT.Job = function(name, n, step, done, budget)
        local key = tostring(name):gsub("%d+$", "")
        mock.jobRuns[key] = (mock.jobRuns[key] or 0) + 1
        mock.jobItems = mock.jobItems or {}
        mock.jobItems[key] = (mock.jobItems[key] or 0) + (n or 0)
        local function wrapped(i)
          local m0 = collectgarbage("count")
          local r = step(i)
          mock.madeJob[key] = (mock.madeJob[key] or 0) + collectgarbage("count") - m0
          return r
        end
        return real(name, n, wrapped, done, budget)
      end
    end''')(ns)
# one frame at a time, timed: all of Wolf's timers and OnUpdates of that frame
lua.execute('''
function mock.frame(step)
  local t0 = os.clock()
  mock.now = mock.now + step
  local due, keep = {}, {}
  for _, t in ipairs(mock.timers) do if t.at <= mock.now then due[#due + 1] = t else keep[#keep + 1] = t end end
  mock.timers = keep
  for _, t in ipairs(due) do mock.call("timer", t.fn) end
  for _, f in ipairs(mock.frames) do
    local u = f.__scripts.OnUpdate
    if u and f.__shown and f:IsVisible() then mock.call("OnUpdate", u, f, step) end
  end
  return (os.clock() - t0) * 1000
end
-- calls over 8 ms, by where the function is written
mock.slowCalls = {}
local realCall = mock.call
function mock.call(where, fn, ...)
  local t0 = os.clock()
  local ok = realCall(where, fn, ...)
  local ms = (os.clock() - t0) * 1000
  if ms > 8 then
    local i = debug.getinfo(fn, "S")
    mock.slowCalls[#mock.slowCalls + 1] = string.format("%.0f ms @%.1fs %s %s:%d", ms, GetTime() + 1795560000 - (mock.t0 or 0), where, i.short_src, i.linedefined)
  end
  return ok
end
-- a sampling profile of each frame: where the time goes (kept for frames over 50 ms)
mock.profiles = {}
function mock.profiled(fn, ...)
  local hits = {}
  debug.sethook(function()
    local parts = {}
    for lvl = 2, 40 do
      local i = debug.getinfo(lvl, "Sl")
      if not i then break end
      if i.short_src:find("%.lua$") and not i.short_src:find("wowmock") then
        parts[#parts + 1] = i.short_src:match("([^/]+)$") .. ":" .. (i.linedefined or 0)
      end
    end
    local key = table.concat(parts, " < ", 1, math.min(#parts, 4))
    hits[key] = (hits[key] or 0) + 1
    -- inclusive: every function on the stack, once a sample
    local once = {}
    for _, p in ipairs(parts) do if not once[p] then once[p] = true; hits["+" .. p] = (hits["+" .. p] or 0) + 1 end end
  end, "", 2000)
  local t0 = os.clock()
  fn(...)
  local ms = (os.clock() - t0) * 1000
  debug.sethook()
  return ms, hits
end
function mock.timed(fn) local t0 = os.clock(); fn(); return (os.clock() - t0) * 1000 end
''')
timed = lua.eval('mock.timed')
ms_loaded = timed(lua.eval('function() mock.fire("ADDON_LOADED", "WolfOfBootyBay") end'))
ms_login = timed(lua.eval('function() mock.fire("PLAYER_LOGIN") end'))
ms_world = timed(lua.eval('function() mock.fire("PLAYER_ENTERING_WORLD", true, false) end'))
lua.execute('mock.t0 = mock.now')
frame = lua.eval('mock.frame')
step = 1 / 60
frames, peak, t = [], mem(False), 0.0
prof, profiles = lua.eval('mock.profiled'), []
peak_at = 0
n = int(a.seconds / step)
if a.made:
    lua.execute('''
      collectgarbage("collect"); collectgarbage("stop")
      mock.madeBy = {}
      local realCall = mock.call
      function mock.call(where, fn, ...)
        local m0 = collectgarbage("count")
        local ok = realCall(where, fn, ...)
        local d = collectgarbage("count") - m0
        if d > 500 and where ~= "timer" then
          local i = debug.getinfo(fn, "S")
          local k = i.short_src:match("([^/]+)$") .. ":" .. i.linedefined
          mock.madeBy[k] = (mock.madeBy[k] or 0) + d
        end
        return ok
      end''')
    if a.where:
        # (Update 97, Jay: "the game stutters... memory 100, 150, 90, 200, 100 for 5-6 seconds") what's made, by the line
        # running when it was made (sampled every 500 instructions) and by every function on the stack (+)
        lua.execute('''
          mock.madeAt = {}
          local last = collectgarbage("count")
          debug.sethook(function()
            local now = collectgarbage("count")
            local d = now - last
            last = now
            if d <= 0 then return end
            local once = {}
            for lvl = 2, 30 do
              local i = debug.getinfo(lvl, "Sl")
              if not i then break end
              if i.short_src:find("%.lua$") and not i.short_src:find("wowmock") then
                local f = i.short_src:match("([^/]+)$")
                if not once.top then once.top = true; local k = f .. ":" .. (i.currentline or 0); mock.madeAt[k] = (mock.madeAt[k] or 0) + d end
                local k = "+" .. f .. ":" .. (i.linedefined or 0)
                if not once[k] then once[k] = true; mock.madeAt[k] = (mock.madeAt[k] or 0) + d end
              end
            end
            last = collectgarbage("count") -- (the sampler's own tables aren't Wolf's)
          end, "", 500)''')
    made0 = mem(False)
    marks = []
for i in range(n):
    if a.profile:
        ms, hits = prof(frame, step)
    else:
        ms, hits = frame(step), {}
    if a.profile and ms > 50:
        tot = sum(v for k, v in hits.items() if not k.startswith("+")) or 1
        top = sorted(((v, k) for k, v in hits.items() if not k.startswith("+")), reverse=True)[:6]
        top += sorted(((v, k) for k, v in hits.items() if k.startswith("+")), reverse=True)[:22]
        profiles.append((ms, t, [(round(100 * v / tot), k) for v, k in top]))
    t += step
    frames.append((ms, t))
    if a.made and i % 300 == 0:
        marks.append((round(t), mem(False) - made0))
    if i % 30 == 0 and not a.made:
        m = mem(False)
        if m > peak: peak, peak_at = m, t
if a.made:
    print("  made (allocated) by second: " + ", ".join("%ds %d MB" % (tt, mm / 1024) for tt, mm in marks))
    mj = lua.eval('mock.madeJob')
    for k, v in sorted(((k, mj[k]) for k in mj), key=lambda x: -x[1])[:15]:
        print("    job %-22s %7d KB  (%d runs, %d items)" % (k, v, lua.eval('mock.jobRuns')[k] or 0, lua.eval('mock.jobItems')[k] or 0))
    mb = lua.eval('mock.madeBy')
    for k, v in sorted(((k, mb[k]) for k in mb), key=lambda x: -x[1])[:15]:
        print("    %7d KB  %s" % (v, k))
    if a.where:
        lua.execute('debug.sethook()')
        ma = lua.eval('mock.madeAt')
        rows = sorted(((k, ma[k]) for k in ma), key=lambda x: -x[1])
        print("  made by line (where it ran):")
        for k, v in [r for r in rows if not r[0].startswith("+")][:25]:
            print("    %7d KB  %s" % (v, k))
        print("  made by function (all it called, +):")
        for k, v in [r for r in rows if r[0].startswith("+")][:40]:
            print("    %7d KB  %s" % (v, k))
    lua.execute('collectgarbage("restart")')
m_after = mem(True)

print("Wolf at login, %d s of play (%s)" % (a.seconds, os.path.basename(a.feed)))
print("  saved data loaded      %7d KB" % (m_saved - m0))
print("  the addon's files      %7d KB  (price feed included)" % (m_files - m_saved))
print("  login events           %7.0f ms  (loaded %.0f, login %.0f, world %.0f)" % (ms_loaded + ms_login + ms_world, ms_loaded, ms_login, ms_world))
print("  peak while running     %7d KB  at %.0f s (garbage included)" % (peak - m0, peak_at))
print("  held after login       %7d KB  (after a full collect)" % (m_after - m0))
slow = sorted(frames, reverse=True)
print("  slowest frames: " + ", ".join("%.0f ms @%.1fs" % f for f in slow[:8]))
for ms, at, top in profiles:
    print("  frame %.0f ms @%.1fs:" % (ms, at))
    for pct, k in top: print("      %3d%%  %s" % (pct, k))
sc = lua.eval('mock.slowCalls')
print("  slow calls: \n    " + "\n    ".join(sc[i] for i in range(1, min(len(sc), 25) + 1)))
print("  frames over 16 ms: %d, over 50 ms: %d; Wolf's time in all frames: %.0f ms"
      % (sum(1 for f in frames if f[0] > 16), sum(1 for f in frames if f[0] > 50), sum(f[0] for f in frames)))

# what's held, by the table (or cache) that holds it
size = lua.eval(r'''function(FT, top)
  local seen = { [_G] = true, [mock] = true, [string] = true, [table] = true, [math] = true }
  local groups, gtables = {}, {}
  local function grp(path)
    local last = path:match(".*%^([^%^]+)$") or path
    return (last:match("^([^%.]+%.?[^%.]*)") or last)
  end
  local function walk(v, path)
    local t = type(v)
    if t == "string" then if not seen[v] then seen[v] = true; local g = grp(path); groups[g] = (groups[g] or 0) + #v + 24 end return end
    if t == "function" then
      if seen[v] then return end seen[v] = true
      for i = 1, 255 do local n, x = debug.getupvalue(v, i); if not n then break end walk(x, path .. "^" .. n) end
      return
    end
    if t ~= "table" or seen[v] then return end
    seen[v] = true
    local own = 56
    for k in pairs(v) do own = own + 40 end
    local g = grp(path)
    groups[g] = (groups[g] or 0) + own
    gtables[g] = (gtables[g] or 0) + 1
    for k, x in pairs(v) do
      walk(k, path .. ".#k")
      walk(x, path .. "." .. (type(k) == "string" and k or "#"))
    end
    local mt = getmetatable(v); if type(mt) == "table" then walk(mt, path .. ".<mt>") end
  end
  for k, v in pairs(FT) do walk(v, "FT." .. tostring(k)) end
  local rows, tot = {}, 0
  for g, s in pairs(groups) do rows[#rows + 1] = { g, s }; tot = tot + s end
  table.sort(rows, function(a, b) return a[2] > b[2] end)
  local out = { string.format("  what's held (estimated %d KB), biggest first:", tot / 1024) }
  for i = 1, top do local r = rows[i]; if r then out[#out + 1] = string.format("    %7d KB %7d tables  %s", r[2] / 1024, gtables[r[1]] or 0, r[1]:sub(1, 100)) end end
  return table.concat(out, "\n")
end''')
print(size(ns, a.top))
if a.save:
    lua.execute('mock.fire("PLAYER_LOGOUT")')
    ser = lua.eval(r'''function()
      local out, seen = {}, {}
      local function key(k)
        if type(k) == "string" and k:match("^[%a_][%w_]*$") then return k end
        if type(k) == "string" then return "[" .. string.format("%q", k) .. "]" end
        return "[" .. tostring(k) .. "]"
      end
      local function w(v, ind)
        local t = type(v)
        if t == "string" then out[#out + 1] = string.format("%q", v)
        elseif t == "number" then out[#out + 1] = (v == math.floor(v) and math.abs(v) < 2^53) and string.format("%d", v) or string.format("%.17g", v)
        elseif t == "boolean" then out[#out + 1] = tostring(v)
        elseif t == "table" and not seen[v] then
          seen[v] = true
          out[#out + 1] = "{\n"
          for k, x in pairs(v) do
            local tk, tx = type(k), type(x)
            if (tk == "string" or tk == "number") and (tx == "string" or tx == "number" or tx == "boolean" or tx == "table") then
              out[#out + 1] = ind .. "  " .. key(k) .. " = "; w(x, ind .. "  "); out[#out + 1] = ",\n"
            end
          end
          out[#out + 1] = ind .. "}"
        else out[#out + 1] = "nil" end
      end
      out[#out + 1] = "WolfOfBootyBayDB = "
      w(WolfOfBootyBayDB, "")
      return table.concat(out)
    end''')
    open(a.save, "w", encoding="utf-8").write(ser())
if os.environ.get("WOLF_POST"): lua.execute("return function(...) " + open(os.environ["WOLF_POST"]).read() + " end")(ns)
errs = list(lua.eval("mock.errors").values())
if errs:
    print("ERRORS:", len(errs)); print(errs[0][:800])
bad = []
if a.budget_held and m_after - m0 > a.budget_held: bad.append("held %d KB > %d" % (m_after - m0, a.budget_held))
if a.budget_peak and peak - m0 > a.budget_peak: bad.append("peak %d KB > %d" % (peak - m0, a.budget_peak))
if a.budget_frame and slow[0][0] > a.budget_frame: bad.append("slowest frame %.0f ms > %.0f" % (slow[0][0], a.budget_frame))
if bad:
    print("OVER BUDGET: " + "; ".join(bad)); sys.exit(1)
