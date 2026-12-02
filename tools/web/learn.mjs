#!/usr/bin/env node
// Wolf (Update 83): the web's learner. Which routes through the web called the next price move right, on every
// day of prices kept (tools/feed/cache: the history and the archive), pooled over the auction houses.
//
// A route: item A moved 10% or more over three days; did item B then move over the next three days the way the
// route says, beyond the market's own drift that day? A coin flip scores half. Each kind of route earns a weight
// from its record, and only once its record is clearly better than a coin flip (two standard errors, with the
// overlapping windows counted as a third of the tries); else it stays at zero and the brain doesn't use it.
//
//   cost       a material moves, then what it's made into moves the same way
//   pullback   a craft spikes, then its materials fall back (the other way)
//   revert     an item spikes, then turns back
//   margin     a craft's profit jumps past 25%, then its materials rise
//   sibling    crafts sharing a material move together
//   substitute same kind of craft (potions, bandages, bars) move together
//
// Writes the weights as a Lua line the feed adds to Data/Feed.lua (FT.FEED.web) - numbers only.
//   node tools/web/learn.mjs [cacheDir] [outFile]
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
const CACHE = path.resolve(process.argv[2] || path.join(ROOT, "tools", "feed", "cache"));
const OUT = path.resolve(process.argv[3] || path.join(CACHE, "web.lua"));
const REGION = process.env.FEED_REGIONS ? process.env.FEED_REGIONS.split(",")[0].trim() : "us";
const H = 3, TH = 0.10, MIN_SOLD = 20, MIN_DAYS = 14;

// ---- prices: { house: { item: { day: low } } } and sold a day
const lows = {}, sold = {};
function take(house, item, l, s) {
  const L = lows[house] || (lows[house] = {}), S = sold[house] || (sold[house] = {});
  const li = L[item] || (L[item] = {}), si = S[item] || (S[item] = {});
  for (const [d, v] of Object.entries(l || {})) if (v > 0 && li[d] === undefined) li[d] = v;
  for (const [d, v] of Object.entries(s || {})) if (si[d] === undefined) si[d] = Array.isArray(v) ? v[0] : Number(v) || 0;
}
try {
  const h = JSON.parse(fs.readFileSync(path.join(CACHE, `history-${REGION}.json`), "utf8"));
  for (const [house, x] of Object.entries(h)) for (const [item, r] of Object.entries(x.items || {})) take(house, item, r.l, r.s);
} catch { /* no history: the archive alone */ }
try {
  for (const f of fs.readdirSync(path.join(CACHE, "archive"))) {
    if (!f.startsWith(`${REGION}-`) || !f.endsWith(".json.gz")) continue;
    const a = JSON.parse(zlib.gunzipSync(fs.readFileSync(path.join(CACHE, "archive", f))).toString("utf8"));
    for (const [house, x] of Object.entries(a.houses || {})) for (const [item, r] of Object.entries(x.items || {})) take(house, item, r.l, r.s);
  }
} catch { /* no archive yet */ }

// ---- recipes and vendor materials (from the addon's own data)
const recText = fs.readFileSync(path.join(ROOT, "Data", "Recipes.lua"), "utf8");
const RECIPES = [];
for (const m of recText.matchAll(/\[(\d+)\]=\{(\d+),(\d+),(\d+),"((?:[^"\\]|\\.)*)"((?:,\d+)*)\}/g)) {
  const nums = m[6].split(",").filter(Boolean).map(Number);
  const mats = [];
  for (let i = 0; i + 1 < nums.length; i += 2) mats.push([String(nums[i]), nums[i + 1]]);
  RECIPES.push({ out: m[3], prof: m[2], name: m[5], mats });
}
const VENDOR = new Set();
const vText = fs.readFileSync(path.join(ROOT, "Data", "Vendor.lua"), "utf8");
for (const block of vText.matchAll(/local VENDOR_(?:REAGENTS|GOODS) = \{([\s\S]*?)\n\}/g)) for (const m of block[1].matchAll(/\[(\d+)\]/g)) VENDOR.add(m[1]);

// ---- the test, per house
const med = (a) => { const s = [...a].sort((x, y) => x - y); return s.length ? s[Math.floor((s.length - 1) / 2)] : null; };
const tally = {};
const add = (kind, hit, ex) => { const t = tally[kind] || (tally[kind] = { n: 0, h: 0, ex: [] }); t.n++; if (hit) t.h++; if (t.ex.length < 20000) t.ex.push(ex); };
let daysSeen = new Set();

for (const house of Object.keys(lows)) {
  const L = lows[house], S = sold[house];
  const days = new Set();
  for (const li of Object.values(L)) for (const d of Object.keys(li)) days.add(Number(d));
  const DAYS = [...days].sort((a, b) => a - b);
  if (DAYS.length < 10) continue;
  DAYS.forEach((d) => daysSeen.add(d));
  // the busy items
  const liquid = new Set();
  for (const [item, li] of Object.entries(L)) {
    const n = Object.keys(li).length;
    const si = S[item] || {};
    const vals = Object.values(si);
    const perDay = vals.length ? vals.reduce((a, b) => a + b, 0) / Math.max(1, vals.length) : 0;
    if (n >= MIN_DAYS && perDay >= MIN_SOLD) liquid.add(item);
  }
  if (liquid.size < 50) continue;
  // smoothed price: the median of a day and its neighbours
  const SS = {};
  for (const item of liquid) {
    const li = L[item], o = {};
    for (const d of DAYS) {
      const v = [li[d - 1], li[d], li[d + 1]].filter((x) => x > 0);
      if (v.length >= 2) o[d] = med(v);
    }
    SS[item] = o;
  }
  const mv = (item, a, b) => { const s = SS[item]; if (!s) return null; const x = s[a], y = s[b]; return x && y ? y / x - 1 : null; };
  const tide = {};
  for (const d of DAYS) {
    const m = [];
    for (const item of liquid) { const f = mv(item, d, d + H); if (f !== null) m.push(f); }
    if (m.length > 30) tide[d] = med(m);
  }
  // the routes between busy items
  const prodMat = [], matProd = [], sib = [], subs = [];
  const byMat = {}, kinds = {};
  const KIND_WORDS = new Set(["Potion", "Elixir", "Flask", "Bandage", "Bar", "Oil", "Stone", "Scroll", "Bolt", "Leather", "Arrow", "Shot"]);
  for (const r of RECIPES) {
    if (!liquid.has(r.out)) continue;
    for (const [m] of r.mats) {
      if (VENDOR.has(m) || !liquid.has(m)) continue;
      prodMat.push([r.out, m]); matProd.push([m, r.out]);
      (byMat[m] || (byMat[m] = new Set())).add(r.out);
    }
    const w = r.name.split(" ").pop();
    if (KIND_WORDS.has(w)) (kinds[r.prof + ":" + w] || (kinds[r.prof + ":" + w] = new Set())).add(r.out);
  }
  for (const os of Object.values(byMat)) { const a = [...os]; if (a.length <= 40) for (const x of a) for (const y of a) if (x !== y) sib.push([x, y]); }
  for (const os of Object.values(kinds)) { const a = [...os]; for (const x of a) for (const y of a) if (x !== y) subs.push([x, y]); }
  const test = (kind, pairs, sign) => {
    for (const [A, B] of pairs) {
      for (const d of DAYS) {
        if (tide[d] === undefined) continue;
        const s = mv(A, d - H, d);
        if (s === null || Math.abs(s) < TH) continue;
        const f = mv(B, d, d + H);
        if (f === null) continue;
        const e = (f - tide[d]) * Math.sign(s) * sign;
        add(kind, e > 0, e);
      }
    }
  };
  test("cost", matProd, 1);
  test("pullback", prodMat, -1);
  test("revert", [...liquid].map((i) => [i, i]), -1);
  test("sibling", sib, 1);
  test("substitute", subs, 1);
  // margin opens: a craft's profit (after the AH's 5%) jumps from under 10% to 25% or more; its materials after
  for (const r of RECIPES) {
    if (!SS[r.out] || !r.mats.length || r.mats.some(([m]) => VENDOR.has(m) || !SS[m])) continue;
    const cost = (d) => { let c = 0; for (const [m, q] of r.mats) { const v = SS[m][d]; if (!v) return null; c += v * q; } return c; };
    for (const d of DAYS) {
      if (tide[d] === undefined) continue;
      const a = SS[r.out][d - H], b = SS[r.out][d], ca = cost(d - H), cb = cost(d);
      if (!(a && b && ca && cb)) continue;
      if ((a * 0.95 - ca) / ca < 0.10 && (b * 0.95 - cb) / cb >= 0.25) {
        for (const [m] of r.mats) { const f = mv(m, d, d + H); if (f !== null) add("margin", f - tide[d] > 0, f - tide[d]); }
      }
    }
  }
}

// ---- the weights: earned only past two standard errors over a coin flip (a third of the tries count: windows overlap)
const types = {};
for (const [kind, t] of Object.entries(tally)) {
  const hit = t.h / t.n, nEff = t.n / 3;
  const z = (hit - 0.5) / Math.sqrt(0.25 / Math.max(1, nEff));
  const w = z >= 2 ? Math.min(1, (hit - 0.5) * 2 * Math.min(1, nEff / 300) * 4) : 0;
  types[kind] = { w: Math.round(w * 1000) / 1000, hit: Math.round(hit * 1000) / 1000, n: t.n, ex: Math.round((med(t.ex) || 0) * 10000) / 10000, z: Math.round(z * 100) / 100 };
}
const days = daysSeen.size;
const lua = `\nif FT.FEED then FT.FEED.web = { v = 1, t = ${Math.floor(Date.now() / 1000)}, days = ${days}, types = { ` +
  Object.entries(types).map(([k, x]) => `${k} = { w = ${x.w}, hit = ${x.hit}, n = ${x.n}, ex = ${x.ex}, z = ${x.z} }`).join(", ") + ` } } end\n`;
fs.mkdirSync(path.dirname(OUT), { recursive: true });
fs.writeFileSync(OUT, lua);
console.log(`[web] ${days} days; ` + Object.entries(types).map(([k, x]) => `${k} ${(x.hit * 100).toFixed(1)}% of ${x.n} (z ${x.z}, w ${x.w})`).join("; "));
