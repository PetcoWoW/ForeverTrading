// Wolf's news watcher (Update 132, Jay: "scrape news once an hour off of Wowhead... checked at least twice a day" -
// now every 10 minutes). Reads Wowhead's news feed (Wowhead only: the most accurate source, and never a site that
// sells gold or boosts), keeps WoW: Forever's stories that can move auction house prices - hotfixes, nerfs and buffs,
// crafting and recipes, drops, vendors, professions, consumables, raids - and writes them as Intel entries (the shape
// tools/intel/tolua.mjs reads) to news.json: the headline, its link, the day, how sure (strength 1-3) and which
// item groups it touches (the game's class*100+subclass: herbs 709, ore 707, cloth 705...), so Today ties a story
// to the group it hits. The price robot merges news.json into the hourly price file; Wolfs pass new stories on.
//   node tools/news/watch.mjs <news.json in/out> [feed.xml: a saved feed, for tests]
import fs from "fs";

const FEED = "https://www.wowhead.com/news/rss/all";
const KEEP_DAYS = 14, MAX = 60;

// what makes a story market news, and how much (the first match sets the strength)
const STRONG = /\b(hotfix(es)?|nerf(s|ed)?|buff(s|ed)?|recipe|reagent|crafting|profession|drop rate|vendor|auction|flask|patch notes|removed|added)\b/i;
const MEDIUM = /\b(raids?|dungeons?|elixirs?|potions?|herbs?|ores?|cloth|leather|enchant\w*|alchemy|blacksmith\w*|tailor\w*|engineer\w*|leatherwork\w*|cooking|fishing|mining|skinning|herbalism|loot|bags?|world buffs?)\b/i;
const COST = /\b(consumables?|costs?|cheaper|reduction|prices?)\b/i;
const NOT_MARKET = /\b(podcast|community spotlight|fan (art|comic)|giveaway|interview|cosplay|stream schedule)\b/i;
// class tuning moves no prices, unless it's about what they craft or buy
const CLASS = /\b(paladins?|shamans?|warriors?|mages?|priests?|druids?|rogues?|hunters?|warlocks?|tanks?|healers?|talents?|specs?|shields?)\b/i;
const GOODS = /\b(recipes?|reagents?|crafting|professions?|consumables?|flasks?|potions?|elixirs?|herbs?|ores?|cloth|leather|enchant\w*|vendors?|drops?|auction|gold)\b/i;

// the groups a story touches, by its words
const GROUPS = [
  [/\b(herbs?|herbalism|flowers?|lotus|blooms?|weeds?|leaf|leaves)\b/i, [709]],
  [/\b(ores?|mining|bars?|metals?|stones?|thorium|arcanite|mithril)\b/i, [707]],
  [/\b(cloth|tailor(ing)?|silk|runecloth|mageweave|felcloth|mooncloth)\b/i, [705]],
  [/\b(leathers?|hides?|skinning|leatherwork(ing)?|scales?)\b/i, [706]],
  [/\b(enchant(ing|ment)?s?|dusts?|essences?|shards?)\b/i, [712]],
  [/\b(elementals?|elemental (fire|water|earth|air)|essence of (fire|water|earth|air))\b/i, [710]],
  [/\b(cook(ing)?|meats?|fish(ing)?|foods?)\b/i, [708]],
  [/\b(flasks?|phials?)\b/i, [3]],
  [/\b(consumables?)\b/i, [1, 2, 3]],
  [/\b(potions?|alchemy)\b/i, [1, 709]],
  [/\b(elixirs?)\b/i, [2, 709]],
];

const pick = (s, tag) => { const m = s.match(new RegExp(`<${tag}[^>]*>([\\s\\S]*?)</${tag}>`, "i")); return m ? m[1].replace(/^<!\[CDATA\[|\]\]>$/g, "").trim() : ""; };
const unescape = (s) => s.replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'");

export function readFeed(xml) {
  const out = [];
  for (const m of xml.matchAll(/<item>([\s\S]*?)<\/item>/gi)) {
    const it = m[1];
    const cats = [...it.matchAll(/<category[^>]*>([\s\S]*?)<\/category>/gi)].map((c) => unescape(c[1].replace(/^<!\[CDATA\[|\]\]>$/g, "").trim()));
    out.push({ title: unescape(pick(it, "title")), link: pick(it, "link"), date: pick(it, "pubDate"), cats });
  }
  return out;
}

export function toEntry(it, now = Date.now()) {
  const forever = it.cats.some((c) => /forever/i.test(c)) || /\bWoW: Forever\b/i.test(it.title);
  if (!forever || NOT_MARKET.test(it.title)) return null;
  if (CLASS.test(it.title) && !GOODS.test(it.title)) return null;
  const strength = STRONG.test(it.title) || COST.test(it.title) ? 2 : MEDIUM.test(it.title) ? 1 : 0;
  if (!strength) return null;
  const m = it.link.match(/^https:\/\/www\.wowhead\.com\/news=(\d+)\//);
  if (!m) return null;
  const t = Date.parse(it.date);
  const day = new Date(Number.isFinite(t) ? t : now).toISOString().slice(0, 10);
  const groups = new Set();
  for (const [re, gs] of GROUPS) if (re.test(it.title)) for (const g of gs) groups.add(g);
  const title = it.title.replace(/\s+/g, " ").trim();
  return { id: `wh-${m[1]}`, kind: "rule", text: title.slice(0, 400), title: title.length <= 60 ? title : undefined,
    src: "wowhead", url: it.link, seen: day, strength: Math.min(3, strength + (groups.size ? 1 : 0)), scope: "all",
    groups: [...groups] };
}

export function merge(old, fresh, now = Date.now(), dropped = new Set()) {
  const byId = new Map();
  // (a story still in the feed that no longer counts as market news - the rules got stricter - goes)
  for (const e of (old && Array.isArray(old.entries) ? old.entries : [])) if (!dropped.has(e.id)) byId.set(e.id, e);
  for (const e of fresh) if (e) byId.set(e.id, { ...byId.get(e.id), ...e });
  const cut = new Date(now - KEEP_DAYS * 86400e3).toISOString().slice(0, 10);
  const entries = [...byId.values()].filter((e) => e.seen >= cut).sort((a, b) => (a.seen < b.seen ? 1 : a.seen > b.seen ? -1 : 0)).slice(0, MAX);
  return { v: 1, entries };
}

if (process.argv[1] && process.argv[1].endsWith("watch.mjs")) {
  const out = process.argv[2];
  const xml = process.argv[3] ? fs.readFileSync(process.argv[3], "utf8")
    : await (await fetch(FEED, { headers: { "User-Agent": "Wolf news watcher (github.com/PetcoWoW/Wolf)" } })).text();
  const items = readFeed(xml);
  if (!items.length) { console.error("news: the feed had no stories (kept the file as it was)"); process.exit(0); }
  let old = null;
  try { old = JSON.parse(fs.readFileSync(out, "utf8")); } catch { /* a first run */ }
  const dropped = new Set();
  const fresh = items.map((it) => {
    const e = toEntry(it);
    const m = !e && it.link.match(/^https:\/\/www\.wowhead\.com\/news=(\d+)\//);
    if (m) dropped.add(`wh-${m[1]}`);
    return e;
  });
  const next = merge(old, fresh, Date.now(), dropped);
  const before = JSON.stringify(old && old.entries), after = JSON.stringify(next.entries);
  if (before === after) { console.log("news: nothing new"); process.exit(0); }
  fs.writeFileSync(out, JSON.stringify(next, null, 1) + "\n");
  console.log(`news: ${next.entries.length} stories (${items.length} in the feed)`);
}
