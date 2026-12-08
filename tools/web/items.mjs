#!/usr/bin/env node
// Wolf (Update 84): what every traded item is - name, quality, kind, slot, level, binding, stats - from Blizzard's
// API (namespace static-forever-us), kept with the price archive (tools/feed/cache/archive/items-<region>.json.gz) so
// it survives a lost cache. Only items it doesn't have yet are asked, at most ITEMS_PER_RUN a run (10 at a time), so
// the first days fill it and after that only new items cost a request. The dial (tools/web/learn.mjs) names the
// markets Wolf can't explain yet from it, and the gear study reads its stats.
//   BLIZZARD_CLIENT_ID=... BLIZZARD_CLIENT_SECRET=... node tools/web/items.mjs [cacheDir]
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
const CACHE = path.resolve(process.argv[2] || path.join(ROOT, "tools", "feed", "cache"));
const REGION = process.env.FEED_REGIONS ? process.env.FEED_REGIONS.split(",")[0].trim() : "us";
const NS = process.env.NAMESPACE || "static-forever-us";
const MAX = Number(process.env.ITEMS_PER_RUN || 3000);
const FILE = path.join(CACHE, "archive", `items-${REGION}.json.gz`);

async function token() {
  const id = process.env.BLIZZARD_CLIENT_ID, secret = process.env.BLIZZARD_CLIENT_SECRET;
  if (!id || !secret) throw new Error("missing BLIZZARD_CLIENT_ID / BLIZZARD_CLIENT_SECRET");
  const res = await fetch("https://oauth.battle.net/token", {
    method: "POST",
    headers: { Authorization: "Basic " + Buffer.from(`${id}:${secret}`).toString("base64"), "Content-Type": "application/x-www-form-urlencoded" },
    body: "grant_type=client_credentials",
  });
  if (!res.ok) throw new Error(`token: HTTP ${res.status}`);
  return (await res.json()).access_token;
}

// one item, made small: { n name, q quality, c class, s subclass, i inventory type, l level, r required level,
// b binding, st { stat: value }, sp what a vendor pays for one, bp the price on its vendor listing (for bq at a time;
// set whether or not any vendor sells it), at the UTC day it was fetched } (null: Blizzard doesn't know it). (Dec 6: sp/bp, for the forecast lab's
// vendor floor - the test harness makes vendor prices up)
async function item(id, auth) {
  for (let t = 1; t <= 3; t++) {
    try {
      const res = await fetch(`https://us.api.blizzard.com/data/wow/item/${id}?namespace=${NS}&locale=en_US`, { headers: { Authorization: `Bearer ${auth}` } });
      if (res.status === 404) return null;
      if (res.status === 429) { await new Promise((r) => setTimeout(r, 1500 * t)); continue; }
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const j = await res.json();
      const pv = j.preview_item || {};
      const st = {};
      for (const s of pv.stats || []) if (s.type?.type && typeof s.value === "number") st[s.type.type] = s.value;
      const out = { n: j.name || "", q: j.quality?.type || "", c: j.item_class?.name || "", s: j.item_subclass?.name || "",
        i: j.inventory_type?.type || "", l: j.level || 0, r: j.required_level || 0, b: pv.binding?.type || "" };
      if (Object.keys(st).length) out.st = st;
      if (pv.weapon?.dps?.value) out.dps = pv.weapon.dps.value;
      if (pv.armor?.value) out.ar = pv.armor.value;
      out.sp = typeof j.sell_price === "number" ? j.sell_price : 0;
      if (typeof j.purchase_price === "number" && j.purchase_price > 0) out.bp = j.purchase_price;
      if (typeof j.purchase_quantity === "number" && j.purchase_quantity > 1) out.bq = j.purchase_quantity;
      return out;
    } catch (e) {
      if (t === 3) throw e;
      await new Promise((r) => setTimeout(r, 1000 * t));
    }
  }
  return null;
}

let have = { v: 1, items: {}, missing: {} };
try { have = JSON.parse(zlib.gunzipSync(fs.readFileSync(FILE)).toString("utf8")); } catch { /* first run */ }
have.items = have.items || {}; have.missing = have.missing || {};

// what trades: every item in the history
const ids = new Set();
try {
  const h = JSON.parse(fs.readFileSync(path.join(CACHE, `history-${REGION}.json`), "utf8"));
  for (const x of Object.values(h)) for (const id of Object.keys(x.items || {})) ids.add(id);
} catch { console.log("[items] no history yet"); }
// new items first, then (Dec 6) the ones fetched before vendor prices were kept, then any fetched 25+ days ago:
// Blizzard's API terms (section 2(s)) allow 30 days for anything from their API, so each item is fetched again
// before then (at: the UTC day it was fetched). An item no longer traded is dropped once it's that old.
const today = Math.floor(Date.now() / 86400000);
const REFETCH = 25, DROP = 28;
if (ids.size > 0) for (const [id, x] of Object.entries(have.items)) {
  if (!ids.has(id) && (x.at === undefined || today - x.at >= DROP)) delete have.items[id];
}
const fresh = [...ids].filter((id) => !have.items[id] && !have.missing[id]);
const old = Object.keys(have.items).filter((id) => have.items[id].sp === undefined);
const stale = Object.keys(have.items).filter((id) => have.items[id].sp !== undefined && (have.items[id].at === undefined || today - have.items[id].at >= REFETCH))
  .sort((a, b) => (have.items[a].at || 0) - (have.items[b].at || 0));
const want = fresh.concat(old, stale).slice(0, MAX);
if (want.length === 0) { console.log(`[items] ${Object.keys(have.items).length} known, nothing new`); process.exit(0); }

const auth = await token();
let got = 0, none = 0;
for (let i = 0; i < want.length; i += 10) {
  const batch = want.slice(i, i + 10);
  const res = await Promise.all(batch.map((id) => item(id, auth).catch(() => undefined)));
  batch.forEach((id, k) => {
    if (res[k]) { res[k].at = today; have.items[id] = res[k]; got++; }
    else if (res[k] === null) { have.missing[id] = 1; none++; }
  });
}
fs.mkdirSync(path.dirname(FILE), { recursive: true });
fs.writeFileSync(FILE, zlib.gzipSync(JSON.stringify(have), { level: 9 }));
console.log(`[items] +${got} (${none} unknown to Blizzard); ${Object.keys(have.items).length} known of ${ids.size} traded`);
