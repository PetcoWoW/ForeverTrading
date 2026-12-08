#!/usr/bin/env node
// The Wolf of Booty Bay - the price feed builder.
//
// Downloads every WoW Forever auction house from Blizzard's Game Data API (namespace dynamic-forever-<region>),
// compares it with the last run's download, and writes Data/Feed.lua: for every house and item the lowest price
// now, how many are listed, in how many auctions, what sold over the last 7 days and the daily lows of the last
// 7 days. Run hourly by .github/workflows/feed.yml; written from scratch for this addon.
//
//   BLIZZARD_CLIENT_ID=... BLIZZARD_CLIENT_SECRET=... node tools/feed/build.mjs
//
// Options (environment):
//   FEED_REGIONS  comma list of us,eu,kr,tw (default: us)
//   FEED_HOUSES   comma list of house ids to build (default: all twelve; see HOUSES below)
//   FEED_KEEP_DAYS  days of daily lows and sales kept in the history (default 28; at most 28: Blizzard's API terms,
//                   section 2(s), allow 30 days for anything from their API)
//   FEED_SHIP_DAYS  days of daily lows written into Data/Feed.lua (default 30)
//   FEED_CACHE    folder for the last download and the history (default: tools/feed/cache)
//   FEED_OUT      the Lua file to write (default: Data/Feed.lua)
//   FEED_FIXTURE  a folder of saved API answers to build from instead of the network (tests)
//   FEED_NOW      the time to stamp the build with, unix seconds (tests)

import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
const REGIONS = (process.env.FEED_REGIONS || "us").split(",").map((s) => s.trim().toLowerCase()).filter(Boolean);
const CACHE = path.resolve(process.env.FEED_CACHE || path.join(ROOT, "tools", "feed", "cache"));
const OUT = path.resolve(process.env.FEED_OUT || path.join(ROOT, "Data", "Feed.lua"));
const FIXTURE = process.env.FEED_FIXTURE ? path.resolve(process.env.FEED_FIXTURE) : null;
const NOW = process.env.FEED_NOW ? Number(process.env.FEED_NOW) : Math.floor(Date.now() / 1000);

// Forever's auction houses (the same ids in every region; KR and TW only run PvP and Normal)
const HOUSES = {
  110: "PvP Alliance", 113: "PvP Horde", 116: "PvP Neutral",
  111: "Normal Alliance", 114: "Normal Horde", 117: "Normal Neutral",
  119: "Roleplay Alliance", 120: "Roleplay Horde", 121: "Roleplay Neutral",
  123: "Roleplay PvP Alliance", 124: "Roleplay PvP Horde", 125: "Roleplay PvP Neutral",
};
const REGION_IDS = { us: 1, kr: 2, eu: 3, tw: 4 };
// (Update 69) two lists: the houses shipped in Data/Feed.lua (FEED_HOUSES; empty: all), and the houses tracked -
// downloaded and kept in the history every run, shipped or not (FEED_TRACK; empty: all twelve), so a house turned on
// later starts with weeks of history. Shipped houses are always tracked.
const houseSet = (v) => (v ? new Set(v.split(",").map((s) => Number(s.trim())).filter(Boolean)) : null);
const ONLY = houseSet(process.env.FEED_HOUSES);
const TRACK = houseSet(process.env.FEED_TRACK);
const tracked = (id) => !TRACK || TRACK.has(id) || (ONLY && ONLY.has(id));
const shipped = (id) => !ONLY || ONLY.has(id);
// (Dec 6) Blizzard's API terms, section 2(s): "a maximum 30-day TTL policy for all Data obtained through our APIs".
// Everything the robot keeps (the history, the archive, the hour-by-hour books) is kept 28 days at most
const MAX_KEEP_DAYS = 28;
const KEEP_DAYS = Math.min(MAX_KEEP_DAYS, Number(process.env.FEED_KEEP_DAYS) || MAX_KEEP_DAYS);  // daily lows and sales kept in the history
const SHIP_DAYS = Math.min(KEEP_DAYS, Number(process.env.FEED_SHIP_DAYS) || 30); // daily lows shipped
const SALES_DAYS = 7;         // what sold: over the last week
const DAILY_SALES = 14;       // what sold day by day: the last two weeks (the Radar)
const HOURLY_SHIP = 48;       // what sold hour by hour: the last two days (the item page's timeline)
const HOURLY_KEEP = 28 * 24;  // hours kept for the time-of-day profile (four weeks)
const HOURLY_MIN = 10;        // items with fewer sold in four weeks: no hourly line (too little to tell)
// price by the hour of the day: each hour's lowest price against the item's own running average (a day's half-life),
// kept as a running average per hour of the day (about two weeks of samples each) - 24 numbers an item, not 672
const PRICE_AVG_A = 1 - Math.pow(0.5, 1 / 24); // the running price average: half its weight after a day
const TOD_A = 1 / 14;                          // an hour of the day's profile: ~two weeks of that hour
const TOD_MIN = 5;                             // samples an hour of the day needs before it's shipped
const PRICE_MIN_Q = 3;                         // listed at least this many: one odd listing isn't a price
const ROBUST_SHARE = 0.05;                     // (Update 69) an item's price: the cheapest 5% of what's listed
// (Update 69) a house watched under this many hours in the sales window (new to the robot) has its sales started
// from a house with more: that house's speed for each item, scaled by how much bigger or smaller this market is,
// fills the hours it hasn't watched yet - so the estimate fades as its own hours come in
const EST_HOURS = Number(process.env.FEED_EST_HOURS) || 72;
const MAX_GAP = 3 * 3600;     // two downloads further apart than this: no sales are counted between them
// A listing gone by the next download: with more than 2 hours left it was bought (or taken off by its seller,
// which looks the same from outside); with under 30 minutes left it ran out. 30 min - 2 h: can't tell, not counted.
const SOLD_BANDS = new Set(["LONG", "VERY_LONG"]);
const EXPIRED_BANDS = new Set(["SHORT"]);
// (Update 91, the lab) for the paper-trading lab (tools/study/lab), kept in the archive branch only - nothing of it
// goes into Data/Feed.lua:
//  * a stricter count of what sold: a listing gone with hours left counts only when it was among the cheapest (at
//    most STRICT_OVER over the item's price at the download before); one far over the price that vanished was most
//    likely taken off by its seller. Kept beside the usual count (each day's sales: [sold, value, expired,
//    strict sold, strict value])
//  * the busiest items' order book, hour by hour: the price, the prices at 25% and 50% of what's listed, how many at
//    the cheapest price, how many in all (BOOK_ITEMS a house, the most sold over the last week)
const STRICT_OVER = 1.10;
const BOOK_ITEMS = 500;
const BOOK_KEEP = 48;         // hours of order book kept in the history (the archive keeps them for good)
const RELIST_UNDER = 0.85;     // (Update 75) a stack back at 85-100% of its old price, gone with hours left: a repost

const log = (...a) => console.log("[feed]", ...a);

// ---------------------------------------------------------------------------------------------------------------
// Blizzard's API
// ---------------------------------------------------------------------------------------------------------------
async function token() {
  const id = process.env.BLIZZARD_CLIENT_ID, secret = process.env.BLIZZARD_CLIENT_SECRET;
  const missing = [!id && "BLIZZARD_CLIENT_ID", !secret && "BLIZZARD_CLIENT_SECRET"].filter(Boolean);
  if (missing.length) throw new Error(`missing: ${missing.join(" and ")} (repository secrets, Settings > Secrets and variables > Actions)`);
  const res = await fetch("https://oauth.battle.net/token", {
    method: "POST",
    headers: {
      Authorization: "Basic " + Buffer.from(`${id}:${secret}`).toString("base64"),
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: "grant_type=client_credentials",
  });
  if (res.status === 401 || res.status === 400) throw new Error(`Battle.net refused the key (HTTP ${res.status}): check the client ID and secret were pasted whole, with no spaces`);
  if (!res.ok) throw new Error(`token: HTTP ${res.status}`);
  return (await res.json()).access_token;
}

async function getJSON(url, auth, tries = 3) {
  for (let i = 1; ; i++) {
    try {
      const res = await fetch(url, { headers: { Authorization: `Bearer ${auth}` } });
      if (res.status === 404) return { body: null, modified: null };
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const modified = res.headers.get("last-modified");
      return { body: await res.json(), modified: modified ? Math.floor(Date.parse(modified) / 1000) : null };
    } catch (e) {
      if (i >= tries) throw new Error(`${url}: ${e.message}`);
      await new Promise((r) => setTimeout(r, 2000 * i));
    }
  }
}

// every listing of one house: [{ id, item, qty, unit, tl }], and the time Blizzard last refreshed it
async function fetchHouse(region, houseId, auth) {
  if (FIXTURE) {
    const file = path.join(FIXTURE, `${region}-${houseId}.json`);
    if (!fs.existsSync(file)) return null;
    const j = JSON.parse(fs.readFileSync(file, "utf8"));
    return { listings: toListings(j.auctions, j.commodities), modified: j.modified || NOW };
  }
  const base = `https://${region}.api.blizzard.com/data/wow/ruleset/2/auctions/${houseId}`;
  const q = `?namespace=dynamic-forever-${region}&locale=en_US`;
  const [items, goods] = await Promise.all([getJSON(base + q, auth), getJSON(`${base}/commodities${q}`, auth)]);
  if (!items.body && !goods.body) return null;
  const modified = Math.max(items.modified || 0, goods.modified || 0) || NOW;
  return { listings: toListings(items.body?.auctions, goods.body?.auctions), modified };
}

function toListings(items, goods) {
  const out = [];
  for (const a of items || []) {
    const qty = a.quantity || 1;
    if (!a.item?.id || !a.buyout) continue; // bid-only listings have no price to go by
    out.push({ id: a.id, item: a.item.id, qty, unit: Math.ceil(a.buyout / qty), tl: a.time_left });
  }
  for (const a of goods || []) {
    if (!a.item?.id || !a.unit_price) continue;
    out.push({ id: a.id, item: a.item.id, qty: a.quantity || 1, unit: a.unit_price, tl: a.time_left });
  }
  return out;
}

// ---------------------------------------------------------------------------------------------------------------
// Cache: the last download of each house (to see what vanished) and the rolling history
// ---------------------------------------------------------------------------------------------------------------
const readJSON = (file, fallback) => {
  try { return JSON.parse(fs.readFileSync(file, "utf8")); } catch { return fallback; }
};
const writeJSON = (file, data) => {
  fs.mkdirSync(path.dirname(file), { recursive: true });
  fs.writeFileSync(file, JSON.stringify(data));
};
const utcDay = (t) => Math.floor(t / 86400);

// ---------------------------------------------------------------------------------------------------------------
// One house: now, what sold since the last download, the history
// ---------------------------------------------------------------------------------------------------------------
function processHouse(region, houseId, got, hist) {
  const t = got.modified;
  const day = utcDay(t);
  // now, per item
  const now = new Map(); // item -> { p, q, n }
  const byId = new Map();
  const lots = new Map(); // item -> [[unit, qty], ...]
  for (const l of got.listings) {
    byId.set(l.id, l);
    const e = now.get(l.item);
    if (!e) now.set(l.item, { p: l.unit, q: l.qty, n: 1 });
    else {
      if (l.unit < e.p) e.p = l.unit;
      e.q += l.qty;
      e.n += 1;
    }
    let a = lots.get(l.item);
    if (!a) { a = []; lots.set(l.item, a); }
    a.push([l.unit, l.qty]);
  }
  // (Update 69) the price is what the cheapest 5% of what's listed goes for, not the one cheapest lot: a stack put up
  // at a thirtieth of its price (a typo, gone in minutes) isn't the item's price. Few listed: still the cheapest.
  for (const [item, e] of now) {
    const a = lots.get(item);
    if (a.length < 2) continue;
    a.sort((x, y) => x[0] - y[0]);
    const need = Math.max(1, Math.ceil(e.q * ROBUST_SHARE));
    let have = 0;
    for (const [unit, qty] of a) {
      have += qty;
      if (have >= need) { e.p = unit; break; }
    }
  }
  // what vanished since the last download
  const prevFile = path.join(CACHE, `prev-${region}-${houseId}.json`);
  const prev = readJSON(prevFile, null);
  const sales = new Map(); // item -> { sold, value, expired }
  const add = (item, k, v) => {
    let s = sales.get(item);
    if (!s) { s = { sold: 0, value: 0, expired: 0, relisted: 0, ssold: 0, svalue: 0 }; sales.set(item, s); }
    s[k] += v;
  };
  let watched = 0, soldTotal = 0, relistedTotal = 0;
  if (prev && prev.t < t && t - prev.t <= MAX_GAP) {
    watched = t - prev.t;
    // (Update 91) each item's price at the download before (its robust price, as above): what "among the
    // cheapest" is measured against
    const before = new Map(); // item -> [[unit, qty], ...]
    for (const [item, qty, unit] of Object.values(prev.a)) {
      let b = before.get(item);
      if (!b) { b = []; before.set(item, b); }
      b.push([unit, qty]);
    }
    const prevLow = new Map();
    for (const [item, b] of before) {
      b.sort((x, y) => x[0] - y[0]);
      let total = 0;
      for (const [, q] of b) total += q;
      const need = Math.max(1, Math.ceil(total * ROBUST_SHARE));
      let have = 0;
      for (const [unit, q] of b) { have += q; if (have >= need) { prevLow.set(item, unit); break; } }
    }
    const strict = (item, qty, unit) => {
      const low = prevLow.get(item);
      if (low !== undefined && unit <= low * STRICT_OVER) { add(item, "ssold", qty); add(item, "svalue", qty * unit); }
    };
    // (Update 75) a cancel and repost isn't a sale: an auction gone with hours left whose stack shows up again a
    // little cheaper (an undercut, 0-15% under) in this download is counted as relisted. Each new auction matches
    // one vanished auction at most, so two sellers' 20-stacks don't cancel out a real sale twice.
    const gone = new Map(); // item -> [[qty, unit], ...] gone with hours left
    for (const [idText, [item, qty, unit, tl]] of Object.entries(prev.a)) {
      const cur = byId.get(Number(idText));
      if (!cur) {
        if (SOLD_BANDS.has(tl)) {
          let g = gone.get(item);
          if (!g) { g = []; gone.set(item, g); }
          g.push([qty, unit]);
        } else if (EXPIRED_BANDS.has(tl)) add(item, "expired", qty);
      } else if (cur.qty < qty) {
        // part of a stack of goods bought
        add(item, "sold", qty - cur.qty);
        add(item, "value", (qty - cur.qty) * unit);
        strict(item, qty - cur.qty, unit);
      }
    }
    if (gone.size > 0) {
      const fresh = new Map(); // item -> [[qty, unit], ...] new this download
      for (const l of got.listings) {
        if (prev.a[l.id] || !gone.has(l.item)) continue;
        let f = fresh.get(l.item);
        if (!f) { f = []; fresh.set(l.item, f); }
        f.push([l.qty, l.unit]);
      }
      for (const [item, g] of gone) {
        const f = (fresh.get(item) || []).sort((x, y) => y[1] - x[1]);
        const used = new Array(f.length).fill(false);
        for (const [qty, unit] of g) {
          let hit = -1;
          for (let i = 0; i < f.length; i++) {
            if (!used[i] && f[i][0] === qty && f[i][1] < unit && f[i][1] >= unit * RELIST_UNDER) { hit = i; break; }
          }
          if (hit >= 0) { used[hit] = true; add(item, "relisted", qty); relistedTotal += qty; }
          else { add(item, "sold", qty); add(item, "value", qty * unit); soldTotal += qty; strict(item, qty, unit); }
        }
      }
    }
  } else if (prev && prev.t >= t) {
    log(`${region} ${houseId}: Blizzard hasn't refreshed it since the last run`);
  }
  if (soldTotal + relistedTotal > 0) {
    log(`${region} ${houseId}: ${soldTotal} sold, ${relistedTotal} reposted (${Math.round((100 * relistedTotal) / (soldTotal + relistedTotal))}% of what vanished with hours left)`);
  }
  const a = {};
  for (const l of got.listings) a[l.id] = [l.item, l.qty, l.unit, l.tl];
  if (!prev || prev.t < t) writeJSON(prevFile, { t, a });

  // the history: daily lows, daily sales and how long each day was watched
  const h = hist[houseId] || (hist[houseId] = { items: {}, watched: {} });
  h.seen = h.seen || {};
  h.seen[day] = true; // a day this house was downloaded on
  if (watched > 0) h.watched[day] = (h.watched[day] || 0) + watched;
  for (const [item, e] of now) {
    const r = h.items[item] || (h.items[item] = { l: {}, s: {} });
    if (r.l[day] === undefined || e.p < r.l[day]) r.l[day] = e.p;
  }
  for (const [item, s] of sales) {
    const r = h.items[item] || (h.items[item] = { l: {}, s: {} });
    const d = r.s[day] || (r.s[day] = [0, 0, 0]);
    d[0] += s.sold; d[1] += s.value; d[2] += s.expired;
    // (Update 91) the strict count, from the day it started (days before have three numbers)
    if (d.length === 3 && watched > 0) d.push(0, 0);
    if (d.length === 5) { d[3] += s.ssold; d[4] += s.svalue; }
  }
  // hour by hour: what sold in the hour this download closes, and how long that hour was watched
  const hour = Math.floor(t / 3600);
  h.hours = h.hours || {};
  if (watched > 0) {
    h.hours[hour] = (h.hours[hour] || 0) + watched;
    for (const [item, s] of sales) {
      if (s.sold <= 0) continue;
      const r = h.items[item];
      r.h = r.h || {};
      r.h[hour] = (r.h[hour] || 0) + s.sold;
    }
  }
  // price hour by hour (the lowest of the hour), and the time-of-day profile of the price
  const hod = hour % 24;
  for (const [item, e] of now) {
    if (!(e.p > 0) || (e.q || 0) < PRICE_MIN_Q) continue;
    const r = h.items[item];
    r.hp = r.hp || {};
    if (r.hp[hour] === undefined || e.p < r.hp[hour]) r.hp[hour] = e.p;
    if (r.ph !== hour) {
      // once an hour: this hour against the running average, then the average moves
      r.ph = hour;
      if (r.pa > 0) {
        const ratio = e.p / r.pa;
        r.tp = r.tp || new Array(24).fill(null);
        r.tn = r.tn || new Array(24).fill(0);
        const next = r.tp[hod] === null ? ratio : r.tp[hod] * (1 - TOD_A) + ratio * TOD_A;
        r.tp[hod] = Math.round(next * 10000) / 10000; // (kept short: the history file stays small)
        r.tn[hod] = Math.min(r.tn[hod] + 1, 999);
        r.pa = Math.round(r.pa * (1 - PRICE_AVG_A) + e.p * PRICE_AVG_A);
      } else {
        r.pa = e.p;
      }
    }
  }
  // (Update 91) the busiest items' order book this hour (for the lab): "price.p25.p50.atLowest.listed", base 36
  {
    const week = [];
    for (const [item, r] of Object.entries(h.items)) {
      let n = 0;
      for (let d = day - 7; d <= day; d++) { const x = r.s && r.s[d]; if (x) n += x[0]; }
      if (n > 0 && now.has(Number(item))) week.push([n, item]);
    }
    week.sort((x, y) => y[0] - x[0]);
    const b36 = (v) => Math.round(v).toString(36);
    for (const [, item] of week.slice(0, BOOK_ITEMS)) {
      const e = now.get(Number(item));
      const a = (lots.get(Number(item)) || []).slice().sort((x, y) => x[0] - y[0]);
      if (!e || a.length === 0) continue;
      let have = 0, p25 = null, p50 = null, atLow = 0;
      for (const [unit, qty] of a) {
        if (unit === a[0][0]) atLow += qty;
        have += qty;
        if (p25 === null && have >= e.q * 0.25) p25 = unit;
        if (p50 === null && have >= e.q * 0.5) { p50 = unit; break; }
      }
      const r = h.items[item];
      r.hb = r.hb || {};
      r.hb[hour] = [e.p, p25 ?? e.p, p50 ?? e.p, atLow, e.q].map(b36).join(".");
    }
  }
  const fromHour = hour - HOURLY_KEEP + 1;
  for (const k of Object.keys(h.hours)) if (Number(k) < fromHour) delete h.hours[k];
  // forget what's older than the window
  const from = day - KEEP_DAYS + 1;
  for (const d of Object.keys(h.watched)) if (Number(d) < from) delete h.watched[d];
  for (const d of Object.keys(h.seen)) if (Number(d) < from) delete h.seen[d];
  for (const [item, r] of Object.entries(h.items)) {
    for (const d of Object.keys(r.l)) if (Number(d) < from) delete r.l[d];
    for (const d of Object.keys(r.s)) if (Number(d) < from) delete r.s[d];
    if (r.h) {
      for (const k of Object.keys(r.h)) if (Number(k) < fromHour) delete r.h[k];
      if (Object.keys(r.h).length === 0) delete r.h;
    }
    if (r.hb) {
      for (const k of Object.keys(r.hb)) if (Number(k) <= hour - BOOK_KEEP) delete r.hb[k];
      if (Object.keys(r.hb).length === 0) delete r.hb;
    }
    if (r.hp) {
      for (const k of Object.keys(r.hp)) if (Number(k) <= hour - HOURLY_SHIP) delete r.hp[k];
      if (Object.keys(r.hp).length === 0) delete r.hp;
    }
    if (!now.has(Number(item)) && Object.keys(r.l).length === 0 && Object.keys(r.s).length === 0) delete h.items[item];
  }
  return { t, now, h, day, hour };
}

// ---------------------------------------------------------------------------------------------------------------
// (Update 83) The archive: every house's daily lows and sales, one file a month (tools/feed/cache/archive/<region>-
// <YYYY-MM>.json.gz): { v, region, month, houses: { <house>: { seen: [days], items: { <item>: { l: { day: low },
// s: { day: sold } } } } } }. Days are UTC day numbers (unix time / 86400). (Dec 6: Blizzard's API terms) every day
// older than MAX_KEEP_DAYS is dropped from it each run, and a month left empty is deleted: the lab works from a
// rolling 28 days, and what it learns is kept as findings, not as prices.
// ---------------------------------------------------------------------------------------------------------------
const ARCHIVE = path.join(CACHE, "archive");
const monthOf = (d) => new Date(d * 86400 * 1000).toISOString().slice(0, 7);

function writeArchive(region, hist) {
  const months = {};
  for (const [houseId, h] of Object.entries(hist)) {
    if (!h || !h.items) continue;
    const put = (d) => {
      const m = monthOf(Number(d));
      const mo = months[m] || (months[m] = {});
      return mo[houseId] || (mo[houseId] = { seen: [], items: {} });
    };
    for (const d of Object.keys(h.seen || {})) put(d).seen.push(Number(d));
    for (const [item, r] of Object.entries(h.items)) {
      for (const [d, low] of Object.entries(r.l || {})) {
        const x = put(d);
        const it = x.items[item] || (x.items[item] = { l: {}, s: {} });
        it.l[d] = low;
      }
      for (const [d, sold] of Object.entries(r.s || {})) {
        const x = put(d);
        const it = x.items[item] || (x.items[item] = { l: {}, s: {} });
        it.s[d] = sold;
      }
    }
  }
  fs.mkdirSync(ARCHIVE, { recursive: true });
  for (const [m, houses] of Object.entries(months)) {
    for (const x of Object.values(houses)) x.seen.sort((a, b) => a - b);
    const file = path.join(ARCHIVE, `${region}-${m}.json.gz`);
    // a month already archived keeps the days it has that the history no longer does (never shrinks)
    let old = null;
    try { old = JSON.parse(zlib.gunzipSync(fs.readFileSync(file)).toString("utf8")); } catch { old = null; }
    if (old && old.houses) {
      for (const [houseId, ox] of Object.entries(old.houses)) {
        const x = houses[houseId] || (houses[houseId] = { seen: [], items: {} });
        const seen = new Set(x.seen);
        for (const d of ox.seen || []) seen.add(d);
        x.seen = [...seen].sort((a, b) => a - b);
        for (const [item, oi] of Object.entries(ox.items || {})) {
          const it = x.items[item] || (x.items[item] = { l: {}, s: {} });
          for (const [d, v] of Object.entries(oi.l || {})) if (it.l[d] === undefined) it.l[d] = v;
          for (const [d, v] of Object.entries(oi.s || {})) if (it.s[d] === undefined) it.s[d] = v;
        }
      }
    }
    fs.writeFileSync(file, zlib.gzipSync(JSON.stringify({ v: 1, region, month: m, houses }), { level: 9 }));
  }
  log(`${region}: archive written for ${Object.keys(months).sort().join(", ")}`);
  writeHourArchive(region, hist);
  pruneArchive(region);
}

// (Dec 6) Blizzard's API terms: nothing older than MAX_KEEP_DAYS stays in the archive (days and hours)
function pruneArchive(region) {
  const firstDay = Math.floor(NOW / 86400) - MAX_KEEP_DAYS + 1;
  const firstHour = firstDay * 24;
  let files;
  try { files = fs.readdirSync(ARCHIVE); } catch { return; }
  for (const name of files) {
    if (!name.startsWith(`${region}-`) || !name.endsWith(".json.gz") || name.startsWith(`${region}-items`)) continue;
    const file = path.join(ARCHIVE, name);
    let a;
    try { a = JSON.parse(zlib.gunzipSync(fs.readFileSync(file)).toString("utf8")); } catch { continue; }
    if (!a || !a.houses) continue;
    const hours = name.endsWith("-hours.json.gz");
    let left = 0;
    for (const [houseId, x] of Object.entries(a.houses)) {
      if (hours) {
        for (const [item, hrs] of Object.entries(x)) {
          for (const k of Object.keys(hrs)) if (Number(k) < firstHour) delete hrs[k];
          if (Object.keys(hrs).length === 0) delete x[item]; else left++;
        }
      } else {
        x.seen = (x.seen || []).filter((d) => d >= firstDay);
        for (const [item, it] of Object.entries(x.items || {})) {
          for (const k of Object.keys(it.l || {})) if (Number(k) < firstDay) delete it.l[k];
          for (const k of Object.keys(it.s || {})) if (Number(k) < firstDay) delete it.s[k];
          if (Object.keys(it.l || {}).length === 0 && Object.keys(it.s || {}).length === 0) delete x.items[item]; else left++;
        }
      }
      if ((hours && Object.keys(x).length === 0) || (!hours && Object.keys(x.items || {}).length === 0)) delete a.houses[houseId];
    }
    if (left === 0) {
      fs.unlinkSync(file);
      log(`${region}: archive ${name} deleted (all of it older than ${MAX_KEEP_DAYS} days)`);
    } else {
      fs.writeFileSync(file, zlib.gzipSync(JSON.stringify(a), { level: 9 }));
    }
  }
}

// (Update 91) the hour-by-hour archive for the lab (tools/study/lab): every busy item's lowest price each hour and
// its order book's shape, one file a month (<region>-<YYYY-MM>-hours.json.gz): { v, region, month, houses:
// { <house>: { <item>: { <hour>: "price.p25.p50.atLowest.listed" } } } }, hours since 1970 (UTC). (Dec 6) Kept
// MAX_KEEP_DAYS days (pruneArchive).
function writeHourArchive(region, hist) {
  const months = {};
  for (const [houseId, h] of Object.entries(hist)) {
    if (!h || !h.items) continue;
    for (const [item, r] of Object.entries(h.items)) {
      for (const [hr, v] of Object.entries(r.hb || {})) {
        const m = monthOf(Math.floor(Number(hr) / 24));
        const mo = months[m] || (months[m] = {});
        const x = mo[houseId] || (mo[houseId] = {});
        (x[item] || (x[item] = {}))[hr] = v;
      }
    }
  }
  for (const [m, houses] of Object.entries(months)) {
    const file = path.join(ARCHIVE, `${region}-${m}-hours.json.gz`);
    let old = null;
    try { old = JSON.parse(zlib.gunzipSync(fs.readFileSync(file)).toString("utf8")); } catch { old = null; }
    if (old && old.houses) {
      for (const [houseId, ox] of Object.entries(old.houses)) {
        const x = houses[houseId] || (houses[houseId] = {});
        for (const [item, hrs] of Object.entries(ox)) {
          const it = x[item] || (x[item] = {});
          for (const [hr, v] of Object.entries(hrs)) if (it[hr] === undefined) it[hr] = v;
        }
      }
    }
    fs.writeFileSync(file, zlib.gzipSync(JSON.stringify({ v: 1, region, month: m, houses }), { level: 9 }));
  }
}

// ---------------------------------------------------------------------------------------------------------------
// Backfill: daily lows from before the robot started (tools/feed/backfill/<house>-*.json.gz, e.g. converted from
// Auctionator's price history). Fills only days the robot has no price of its own for, inside the window and
// before today; every run, so a history restored or lost gets them again. Days scanned whole count as seen.
// ---------------------------------------------------------------------------------------------------------------
const BACKFILL = process.env.FEED_BACKFILL || path.join(path.dirname(fileURLToPath(import.meta.url)), "backfill");

function mergeBackfill(houseId, h, day) {
  let files = [];
  try { files = fs.readdirSync(BACKFILL).filter((f) => f.startsWith(`${houseId}-`) && f.endsWith(".json.gz")); } catch { return 0; }
  const from = day - KEEP_DAYS + 1;
  let filled = 0;
  for (const f of files) {
    let b;
    try { b = JSON.parse(zlib.gunzipSync(fs.readFileSync(path.join(BACKFILL, f))).toString("utf8")); } catch { continue; }
    for (const d of b.seen || []) if (d >= from && d < day) h.seen[d] = true;
    for (const [item, lows] of Object.entries(b.items || {})) {
      for (const [dText, low] of Object.entries(lows)) {
        const d = Number(dText);
        if (d < from || d >= day || !(low > 0)) continue;
        const r = h.items[item] || (h.items[item] = { l: {}, s: {} });
        if (r.l[d] === undefined) { r.l[d] = low; filled++; }
      }
    }
  }
  return filled;
}

// ---------------------------------------------------------------------------------------------------------------
// The Lua file
// ---------------------------------------------------------------------------------------------------------------
const b36 = (n) => (n === undefined || n === null ? "" : Math.round(n).toString(36));

// one house: "item=p,q,n,sold,value,watchedHours,expired,low0..lowN;" in base 36; low0 is the oldest of the
// SHIP_DAYS days
function encodeHouse(res, est) {
  const { now, h, day } = res;
  const hour = res.hour || Math.floor(res.t / 3600);
  const days = [];
  for (let d = day - SHIP_DAYS + 1; d <= day; d++) days.push(d);
  const seen = days.filter((d) => h.seen && h.seen[d]);
  let watchedSec = 0;
  for (const d of days.slice(-SALES_DAYS)) watchedSec += h.watched[d] || 0;
  const parts = [], soldParts = [], hourParts = [], monthParts = [], pressParts = [];
  // (Dec 6, the forecast lab) supply pressure: on the last whole day watched 18 hours or more, an item where 5x or
  // more expired unsold than sold ("d": its price fell over the next 3 days 65% of the time, median -5%) or under
  // half as much expired as sold ("u": rose 58%, +4%); 10 listings at least. Only the latest day says it: over three
  // days the signal is gone (tools/study/lab, Dec 6)
  const pressDay = (h.watched[day - 1] || 0) >= 18 * 3600 ? day - 1 : null;
  const salesDays = days.slice(-DAILY_SALES);
  const ids = Object.keys(h.items).map(Number).sort((x, y) => x - y);
  for (const item of ids) {
    const r = h.items[item];
    const e = now.get(item);
    let sold = 0, value = 0, expired = 0;
    // (Dec 6, Goonberg's lesson) the strict count where the robot has it: a listing gone with hours left counts as
    // sold only when it was among the cheapest - buyers take the cheapest first, so one far over the price that
    // vanished was most likely taken off by its seller (the loose count let post-and-cancel look like sales)
    const sold0 = (x) => (x.length >= 5 ? x[3] : x[0]), value0 = (x) => (x.length >= 5 ? x[4] : x[1]);
    for (const d of days.slice(-SALES_DAYS)) {
      const s = r.s[d];
      if (s) { sold += sold0(s); value += value0(s); expired += s[2]; }
    }
    // (Update 69) gear and patterns sell once in a while: no sale this week, but some in the month - their
    // average price and how many ("id=avg,n;"), so a lone listing of an epic is judged by what it sold for, not
    // by what someone asks
    if (sold === 0) {
      let ms = 0, mv = 0;
      for (const d of days) {
        const s = r.s[d];
        if (s) { ms += sold0(s); mv += value0(s); }
      }
      if (ms > 0) monthParts.push(`${item}=${b36(mv / ms)},${b36(ms)};`);
    }
    // (Update 69) a house new to the robot: the hours it hasn't watched yet, at the reference house's speed
    if (est) {
      const ref = est.rates.get(item);
      if (ref) {
        const add = ref.perHour * est.scale * est.missing;
        sold += add;
        value += add * (e ? e.p : ref.avg);
      }
    }
    if (pressDay !== null) {
      const x = r.s[pressDay];
      if (x) {
        const n = x.length >= 5 ? x[3] : x[0], ex = x[2];
        if (n + ex >= 10) {
          if (ex >= 5 * Math.max(1, n)) pressParts.push(`${item}=d;`);
          else if (ex * 2 < n) pressParts.push(`${item}=u;`);
        }
      }
    }
    const lows = days.map((d) => b36(r.l[d]));
    parts.push(`${item}=${[e ? b36(e.p) : "", e ? b36(e.q) : "", e ? b36(e.n) : "", b36(sold), b36(value),
      b36((watchedSec + (est ? est.missing * 3600 : 0)) / 3600), b36(expired), ...lows].join(",")};`);
    // what sold each day, as a day's worth (sold / hours watched x 24, in tenths), for the last DAILY_SALES days:
    // the addon's Radar sees sales speeding up. Days watched under 6 hours are left empty (too little to tell).
    const rates = salesDays.map((d) => {
      const w = (h.watched[d] || 0) / 3600;
      if (w < 6) return "";
      const x = r.s[d];
      return b36(((x ? sold0(x) : 0) / w) * 24 * 10);
    });
    if (rates.some((v) => v !== "" && v !== "0")) soldParts.push(`${item}=${rates.join(",")};`);
    // hour by hour: the last HOURLY_SHIP hours (how many sold; empty: not watched), then the time of day over four
    // weeks - per UTC hour, sold per hour watched in tenths (the addon turns it to your clock)
    if (r.h) {
      let total = 0;
      for (const v of Object.values(r.h)) total += v;
      if (total >= HOURLY_MIN) {
        const last = [];
        for (let k = hour - HOURLY_SHIP + 1; k <= hour; k++) last.push(h.hours[k] ? b36(r.h[k] || 0) : "");
        const sold = new Array(24).fill(0), seenSec = new Array(24).fill(0);
        for (const [k, sec] of Object.entries(h.hours)) seenSec[Number(k) % 24] += sec;
        for (const [k, v] of Object.entries(r.h)) sold[Number(k) % 24] += v;
        const tod = sold.map((v, i) => (seenSec[i] >= 3600 ? b36((v / (seenSec[i] / 3600)) * 10) : ""));
        // then its price: the last HOURLY_SHIP hours' lowest (empty: not listed), and the time of day - each UTC
        // hour's price against its average, in thousandths (1000 = its usual; empty: too few samples yet)
        let price = "";
        if (r.hp || r.tp) {
          const lastP = [];
          for (let k = hour - HOURLY_SHIP + 1; k <= hour; k++) lastP.push(r.hp && r.hp[k] !== undefined ? b36(r.hp[k]) : "");
          const todP = new Array(24).fill("").map((_, i) => (r.tp && r.tn && r.tn[i] >= TOD_MIN && r.tp[i] !== null ? b36(r.tp[i] * 1000) : ""));
          price = `/${lastP.join(",")}/${todP.join(",")}`;
        }
        hourParts.push(`${item}=${last.join(",")}/${tod.join(",")}${price};`);
      }
    }
  }
  return { text: parts.join(""), firstDay: days[0], seen, items: ids.length, listed: now.size,
    est: est ? Math.round(est.missing) : 0, ownHours: Math.round(watchedSec / 3600),
    sold: soldParts.join(""), soldFirst: salesDays[0], month: monthParts.join(""), hourly: hourParts.join(""), hourFirst: hour - HOURLY_SHIP + 1,
    press: pressParts.join("") };
}

function luaString(s) {
  // the data has only [0-9a-z=,;/]: a plain quoted string is safe
  return `"${s}"`;
}

// (Update 69) the house to start a new house's sales from: the one watched longest in the sales window (same
// region), its sales speed per item, and how big this market is next to it (what's listed now, all items)
function salesReference(houseId, res, done) {
  const watchedOf = (h) => {
    let s = 0;
    for (let d = res.day - SALES_DAYS + 1; d <= res.day; d++) s += (h.watched && h.watched[d]) || 0;
    return s / 3600;
  };
  const own = watchedOf(res.h);
  if (own >= EST_HOURS) return null;
  // most alike first: same rules (Normal, PvP, Roleplay...), then same side; then the longest watched
  const kind = (id) => HOUSES[id].replace(/ (Alliance|Horde|Neutral)$/, "");
  const side = (id) => HOUSES[id].split(" ").pop();
  const alike = (id) => (kind(id) === kind(houseId) ? 2 : 0) + (side(id) === side(houseId) ? 1 : 0);
  let best = null;
  for (const [id, , other] of done) {
    if (id === houseId) continue;
    const w = watchedOf(other.h);
    if (w < EST_HOURS) continue;
    const a = alike(id);
    if (!best || a > best.a || (a === best.a && w > best.w)) best = { id, w, a, res: other };
  }
  if (!best) return null;
  let mine = 0, theirs = 0;
  for (const e of res.now.values()) mine += e.q;
  for (const e of best.res.now.values()) theirs += e.q;
  if (!(mine > 0 && theirs > 0)) return null;
  const rates = new Map();
  for (const [item, r] of Object.entries(best.res.h.items)) {
    let sold = 0, value = 0;
    for (let d = res.day - SALES_DAYS + 1; d <= res.day; d++) {
      const s = r.s[d];
      if (s) { sold += s[0]; value += s[1]; }
    }
    if (sold > 0) rates.set(Number(item), { perHour: sold / best.w, avg: value / sold });
  }
  return { from: best.id, scale: mine / theirs, missing: EST_HOURS - own, rates };
}

// (Update 69) before anything is published: the file holds exactly the shipped houses, and each one's prices are
// the ones just worked out (its item count, and its first items' prices, read back from the file)
function checkLua(results) {
  const text = fs.readFileSync(OUT, "utf8");
  for (const [region, houses] of Object.entries(results)) {
    const want = Object.keys(houses).map(Number).sort((a, b) => a - b);
    for (const id of Object.keys(HOUSES).map(Number)) {
      const inFile = text.includes(`                [${id}] = { t = `);
      if (inFile !== want.includes(id)) throw new Error(`check: house ${id} ${inFile ? "in the file but not shipped" : "shipped but missing"}`);
      if (ONLY && inFile && !ONLY.has(id)) throw new Error(`check: house ${id} isn't one of FEED_HOUSES`);
    }
    for (const [id, enc] of Object.entries(houses)) {
      const n = (enc.text.match(/;/g) || []).length;
      if (n !== enc.items) throw new Error(`check: house ${id} has ${n} items in the file, ${enc.items} worked out`);
      const at = text.indexOf(`                [${id}] = { t = `);
      const data = text.slice(text.indexOf('data = "', at) + 8, text.indexOf('", soldFirst', at));
      if (data !== enc.text) throw new Error(`check: house ${id}'s prices in the file aren't the ones worked out`);
    }
    log(`check: ${region} ships ${want.join(", ")} - each as worked out`);
  }
}

function writeLua(results) {
  const lines = [
    "-- Generated by tools/feed/build.mjs - do not edit by hand.",
    `-- WoW Forever auction prices from Blizzard's Game Data API, built ${new Date(NOW * 1000).toISOString()}.`,
    "local ADDON, FT = ...",
    "FT.FEED = {",
    "    v = 1,",
    `    built = ${NOW},`,
    `    days = ${SHIP_DAYS},`,
    "    regions = {",
  ];
  for (const [region, houses] of Object.entries(results)) {
    lines.push(`        [${REGION_IDS[region]}] = {`);
    lines.push(`            name = "${region}",`);
    lines.push("            houses = {");
    for (const [houseId, enc] of Object.entries(houses)) {
      lines.push(`                [${houseId}] = { t = ${enc.t}, firstDay = ${enc.firstDay}, seen = "${enc.seen.join(",")}", data = ${luaString(enc.text)}, soldFirst = ${enc.soldFirst}, sold = ${luaString(enc.sold)}, hourFirst = ${enc.hourFirst}, hourly = ${luaString(enc.hourly)}, month = ${luaString(enc.month)}, press = ${luaString(enc.press)}, est = ${enc.est}, own = ${enc.ownHours} },`);
    }
    lines.push("            },");
    lines.push("        },");
  }
  lines.push("    },", "}", "");
  fs.mkdirSync(path.dirname(OUT), { recursive: true });
  fs.writeFileSync(OUT, lines.join("\n"));
}

// ---------------------------------------------------------------------------------------------------------------
async function main() {
  fs.mkdirSync(CACHE, { recursive: true });
  const auth = FIXTURE ? null : await token();
  // download every house first: with FEED_ONLY_NEW set (the robot's frequent checks), stop here when Blizzard
  // hasn't refreshed any of them since the last build - no new release for the same prices
  const fetched = {};
  let fresh = 0, houses = 0;
  for (const region of REGIONS) {
    if (!REGION_IDS[region]) throw new Error(`unknown region ${region}`);
    fetched[region] = [];
    // the shipped houses first: only they decide whether there's anything new to publish
    for (const houseId of Object.keys(HOUSES).map(Number).filter(shipped)) {
      const got = await fetchHouse(region, houseId, auth);
      if (!got || got.listings.length === 0) continue;
      fetched[region].push([houseId, got]);
      houses += 1;
      const prev = readJSON(path.join(CACHE, `prev-${region}-${houseId}.json`), null);
      if (!prev || prev.t < got.modified) fresh += 1;
    }
  }
  const changed = fresh > 0 || houses === 0 || !process.env.FEED_ONLY_NEW;
  if (process.env.GITHUB_OUTPUT) fs.appendFileSync(process.env.GITHUB_OUTPUT, `changed=${changed}\n`);
  if (!changed) {
    log(`Blizzard hasn't refreshed any of the ${houses} houses since the last build: nothing new to publish`);
    return;
  }
  // (Update 69) then the houses only tracked - downloaded only when there's a build
  for (const region of REGIONS) {
    for (const houseId of Object.keys(HOUSES).map(Number).filter((id) => tracked(id) && !shipped(id))) {
      const got = await fetchHouse(region, houseId, auth);
      if (got && got.listings.length > 0) fetched[region].push([houseId, got]);
    }
  }
  log(`${fresh} of ${houses} houses refreshed by Blizzard since the last build`);
  const results = {};
  let total = 0;
  for (const region of REGIONS) {
    const histFile = path.join(CACHE, `history-${region}.json`);
    const hist = readJSON(histFile, {});
    results[region] = {};
    const done = [];
    for (const [houseId, got] of fetched[region]) {
      const res = processHouse(region, houseId, got, hist);
      const filled = mergeBackfill(houseId, res.h, res.day);
      if (filled > 0) log(`${region} ${houseId}: ${filled} daily prices filled in from the backfill`);
      done.push([houseId, got, res]);
    }
    for (const [houseId, got, res] of done) {
      if (!shipped(houseId)) { log(`${region} ${houseId} ${HOUSES[houseId]}: tracked (${got.listings.length} listings), not shipped`); continue; }
      const est = salesReference(houseId, res, done);
      const enc = encodeHouse(res, est);
      results[region][houseId] = { ...enc, t: res.t };
      total += got.listings.length;
      log(`${region} ${houseId} ${HOUSES[houseId]}: ${got.listings.length} listings, ${enc.listed} items listed, ${enc.items} in history` +
        (est ? `, sales started from ${est.from} (${est.missing.toFixed(0)} h estimated, market x${est.scale.toFixed(2)})` : ""));
    }
    writeJSON(histFile, hist);
    writeArchive(region, hist);
  }
  if (total === 0) throw new Error("no listings downloaded: nothing written");
  writeLua(results);
  checkLua(results);
  log(`wrote ${path.relative(ROOT, OUT)} (${(fs.statSync(OUT).size / 1024).toFixed(0)} KB)`);
}

main().catch((e) => {
  console.error("[feed] failed:", e.message);
  process.exit(1);
});
