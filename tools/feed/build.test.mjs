// node --test tools/feed/build.test.mjs : two fake hourly downloads, then the sales and prices they must give
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import zlib from "node:zlib";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const noBackfill = fs.mkdtempSync(path.join(os.tmpdir(), "feed-nobf-"));
const run = (fixture, out, cache, now, houses, extra) =>
  execFileSync("node", [path.join(here, "build.mjs")], {
    env: { ...process.env, FEED_FIXTURE: path.join(here, "test", fixture), FEED_OUT: out, FEED_CACHE: cache,
      FEED_NOW: String(now), FEED_HOUSES: houses || "", FEED_TRACK: "", FEED_BACKFILL: noBackfill, ...(extra || {}) },
  });

test("counts what sold between two downloads", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  run("run1", out, cache, 1795500100);
  run("run2", out, cache, 1795503700);
  const lua = fs.readFileSync(out, "utf8");
  const data = lua.match(/\[114\] = \{ t = (\d+), firstDay = \d+, seen = "([0-9,]*)", data = "([^"]*)"/);
  assert.ok(data, "house 114 written");
  assert.equal(Number(data[1]), 1795503600);
  const items = Object.fromEntries(data[3].split(";").filter(Boolean).map((e) => {
    const [id, rest] = e.split("=");
    return [id, rest.split(",").map((v) => (v === "" ? null : parseInt(v, 36)))];
  }));
  // item 7911: lowest now 5500, 3 listed in 2 auctions, 1 bought for 5000, today's low 5000
  assert.deepEqual(items["7911"].slice(0, 7), [5500, 3, 2, 1, 5000, 1, 0]);
  assert.equal(items["7911"][items["7911"].length - 1], 5000); // today: the last daily low
  assert.equal(items["7911"].length, 7 + 28); // 28 days of lows shipped (Blizzard's API terms: 30 at most)
  assert.equal(data[2], String(Math.floor(1795503600 / 86400))); // the one day it was downloaded on
  // goods 12359: 15 of a stack bought at 142, 40 ran out, the 30-min-to-2-h listing not counted
  assert.deepEqual(items["12359"].slice(0, 7), [139, 35, 2, 15, 15 * 142, 1, 40]);
  // the bid-only listing has no price: not shipped
  assert.equal(items["13444"], undefined);
});

// (Update 75) Linen: a 20-stack gone and back 5% cheaper is a repost; a 20-stack gone and a 20-stack dumped at a
// fifth of its price is a sale and a new seller; the 10 gone with nothing like it back sold
test("a cancel and repost isn't counted as sold", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  run("repost1", out, cache, 1795500100, "114");
  run("repost2", out, cache, 1795503700, "114");
  const lua = fs.readFileSync(out, "utf8");
  const data = lua.match(/\[114\] = \{ t = \d+, firstDay = \d+, seen = "[0-9,]*", data = "([^"]*)"/);
  const row = data[1].split(";").find((e) => e.startsWith("2589=")).split("=")[1].split(",").map((v) => (v === "" ? null : parseInt(v, 36)));
  assert.equal(row[3], 30, "sold: one 20-stack and the 10, not the reposted 20");
});

test("builds only the houses asked for", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const out = path.join(dir, "Feed.lua");
  run("run1", out, path.join(dir, "cache"), 1795500100, "114,116");
  const lua = fs.readFileSync(out, "utf8");
  assert.match(lua, /\[114\] = \{/);
  assert.doesNotMatch(lua, /\[117\] = \{/);
});

test("fills older days from a backfill, never over the robot's own", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua"), bf = path.join(dir, "backfill");
  fs.mkdirSync(bf);
  const now = 1795500100, day = Math.floor(now / 86400);
  // item 7911: two older days and today (today must not be touched)
  fs.writeFileSync(path.join(bf, "114-test.json.gz"), zlib.gzipSync(JSON.stringify({
    seen: [day - 2], items: { 7911: { [day - 2]: 4000, [day - 1]: 4500, [day]: 1 } },
  })));
  execFileSync("node", [path.join(here, "build.mjs")], {
    env: { ...process.env, FEED_FIXTURE: path.join(here, "test", "run1"), FEED_OUT: out, FEED_CACHE: cache,
      FEED_NOW: String(now), FEED_HOUSES: "", FEED_BACKFILL: bf },
  });
  const lua = fs.readFileSync(out, "utf8");
  const data = lua.match(/\[114\] = \{ t = \d+, firstDay = (\d+), seen = "([0-9,]*)", data = "([^"]*)"/);
  assert.ok(data, "house 114 written");
  const first = Number(data[1]);
  assert.ok(data[2].split(",").map(Number).includes(day - 2), "the backfill's scanned day counts as seen");
  const row = data[3].split(";").find((e) => e.startsWith("7911=")).split("=")[1].split(",");
  const lows = row.slice(7).map((v) => (v === "" ? null : parseInt(v, 36)));
  assert.equal(lows[day - 2 - first], 4000);
  assert.equal(lows[day - 1 - first], 4500);
  assert.notEqual(lows[day - first], 1, "today stays the robot's own");
});

test("the frequent checks skip a download Blizzard hasn't refreshed", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua"), gho = path.join(dir, "gh-out");
  const check = (fixture, now) => {
    fs.writeFileSync(gho, "");
    execFileSync("node", [path.join(here, "build.mjs")], {
      env: { ...process.env, FEED_FIXTURE: path.join(here, "test", fixture), FEED_OUT: out, FEED_CACHE: cache,
        FEED_NOW: String(now), FEED_HOUSES: "", FEED_ONLY_NEW: "1", GITHUB_OUTPUT: gho },
    });
    return fs.readFileSync(gho, "utf8").trim();
  };
  assert.equal(check("run1", 1795500100), "changed=true"); // nothing built before
  const first = fs.readFileSync(out, "utf8");
  assert.equal(check("run1", 1795500100 + 900), "changed=false"); // same snapshot 15 minutes later
  assert.equal(fs.readFileSync(out, "utf8"), first, "nothing rewritten");
  assert.equal(check("run2", 1795503700), "changed=true"); // Blizzard refreshed
});

test("ships what sold day by day (the Radar)", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  run("run1", out, cache, 1795500100);
  const lua = fs.readFileSync(out, "utf8");
  assert.match(lua, /soldFirst = \d+, sold = "[0-9a-z=,;]*"/);
});

test("ships what sold hour by hour (the item page's timeline)", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  run("run1", out, cache, 1795500100);
  run("run2", out, cache, 1795503700);
  const lua = fs.readFileSync(out, "utf8");
  const m = lua.match(/\[114\] = \{[^\n]*hourFirst = (\d+), hourly = "([0-9a-z=,;/]*)"/);
  assert.ok(m, "hourly written");
  const hour = Math.floor(1795503600 / 3600);
  assert.equal(Number(m[1]), hour - 47);
  // goods 12359: 15 sold in the last hour (the only one watched); its time of day: 15 an hour at that UTC hour
  const line = m[2].split(";").find((e) => e.startsWith("12359="));
  assert.ok(line, "12359 has an hourly line");
  const [last, tod] = line.split("=")[1].split("/");
  const lastVals = last.split(",");
  assert.equal(lastVals.length, 48);
  assert.equal(parseInt(lastVals[47], 36), 15);
  assert.equal(lastVals[0], "", "hours not watched are empty");
  const todVals = tod.split(",");
  assert.equal(todVals.length, 24);
  assert.equal(parseInt(todVals[hour % 24], 36), 150);
  // then its price: the last 48 hours' lowest (this hour's known), and the time of day (too few samples yet: empty)
  const [, , lastP, todP] = line.split("=")[1].split("/");
  const lp = lastP.split(",");
  assert.equal(lp.length, 48);
  assert.ok(parseInt(lp[47], 36) > 0, "this hour's price");
  assert.equal(todP.split(",").length, 24);
  assert.ok(todP.split(",").every((v) => v === ""), "no time of day from two samples");
});

test("the price's time of day builds up over the hours", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  // the same two snapshots again and again, an hour apart, for a week: every hour of the day gets 5+ samples
  // (each a copy stamped with its own time, as Blizzard's refreshes are)
  const fx = fs.mkdtempSync(path.join(os.tmpdir(), "fx-"));
  for (let k = 0; k < 24 * 7; k++) {
    const t = 1795500100 + k * 3600;
    const src = path.join(here, "test", k % 2 ? "run2" : "run1");
    const dst = path.join(fx, "f" + k);
    fs.mkdirSync(dst);
    for (const f of fs.readdirSync(src)) {
      const j = JSON.parse(fs.readFileSync(path.join(src, f), "utf8"));
      j.modified = t - 60;
      fs.writeFileSync(path.join(dst, f), JSON.stringify(j));
    }
    execFileSync("node", [path.join(here, "build.mjs")], {
      env: { ...process.env, FEED_FIXTURE: dst, FEED_OUT: out, FEED_CACHE: cache, FEED_NOW: String(t), FEED_HOUSES: "" },
    });
  }
  const lua = fs.readFileSync(out, "utf8");
  const m = lua.match(/\[114\] = \{[^\n]*hourly = "([0-9a-z=,;/]*)"/);
  const line = m[1].split(";").find((e) => e.startsWith("12359="));
  const parts = line.split("=")[1].split("/");
  assert.equal(parts.length, 4);
  const tod = parts[3].split(",").map((v) => (v === "" ? null : parseInt(v, 36)));
  assert.ok(tod.filter((v) => v !== null).length >= 20, "most hours of the day known");
  for (const v of tod) if (v !== null) assert.ok(v > 500 && v < 2000, "a sane ratio: " + v);
});

const parseHouse = (lua, id) => {
  const m = lua.match(new RegExp(`\\[${id}\\] = \\{ t = \\d+, firstDay = \\d+, seen = "[0-9,]*", data = "([^"]*)"[^\\n]*est = (\\d+), own = (\\d+) \\}`));
  if (!m) return null;
  const items = Object.fromEntries(m[1].split(";").filter(Boolean).map((e) => {
    const [i, rest] = e.split("=");
    return [i, rest.split(",").map((v) => (v === "" ? null : parseInt(v, 36)))];
  }));
  return { items, est: Number(m[2]), own: Number(m[3]) };
};

test("(Update 69) tracks every house, ships the chosen ones, starts a new house's sales from a watched one", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  const est = { FEED_EST_HOURS: "2" };
  run("run1", out, cache, 1795500100, "114", { ...est, FEED_TRACK: "114" });
  run("run2", out, cache, 1795503700, "114", { ...est, FEED_TRACK: "114" });
  // tracked but not shipped: 117 is downloaded and kept in the history, not in the file
  run("run3", out, cache, 1795507300, "114", est);
  let lua = fs.readFileSync(out, "utf8");
  assert.match(lua, /\[114\] = \{/);
  assert.doesNotMatch(lua, /\[117\] = \{/);
  const hist = JSON.parse(fs.readFileSync(path.join(cache, "history-us.json"), "utf8"));
  assert.ok(hist[117], "117 tracked in the history");
  // now ship both: 114 has its own 2 hours, 117 has none of its own and starts from 114
  run("run3", out, cache, 1795507300, "114,117", est);
  lua = fs.readFileSync(out, "utf8");
  const a = parseHouse(lua, 114), b = parseHouse(lua, 117);
  assert.ok(a && b, "both shipped");
  assert.equal(a.est, 0);
  assert.equal(b.est, 2);
  // 114 sold 15 of 12359 in its 2 hours; 117's market is 176 listed to 114's 38
  assert.equal(b.items["12359"][3], Math.round((15 / 2) * (176 / 38) * 2));
  assert.equal(b.items["12359"][5], 2); // hours: the estimated ones count
  // the price is the cheapest 5% of what's listed, not one copper lot
  assert.equal(b.items["2447"][0], 100);
});

// (Update 91, the lab) the strict count of what sold sits beside the usual one, and the busiest items' order book is
// kept hour by hour in the archive - none of it in Data/Feed.lua
test("keeps the lab's records: strict sales and the hourly order book", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-lab-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  run("run1", out, cache, 1795500100);
  run("run2", out, cache, 1795503700);
  const hist = JSON.parse(fs.readFileSync(path.join(cache, "history-us.json"), "utf8"));
  let five = 0, strictNotMore = true, books = 0;
  for (const h of Object.values(hist)) {
    for (const r of Object.values(h.items || {})) {
      for (const d of Object.values(r.s || {})) {
        if (d.length === 5) { five++; if (d[3] > d[0]) strictNotMore = false; }
      }
      for (const v of Object.values(r.hb || {})) {
        assert.match(v, /^[0-9a-z]+\.[0-9a-z]+\.[0-9a-z]+\.[0-9a-z]+\.[0-9a-z]+$/);
        books++;
      }
    }
  }
  assert.ok(five > 0, "days with the strict count");
  assert.ok(strictNotMore, "the strict count is never more than the usual one");
  assert.ok(books > 0, "order books kept");
  const hours = fs.readdirSync(path.join(cache, "archive")).filter((f) => f.endsWith("-hours.json.gz"));
  assert.ok(hours.length > 0, "the hourly archive written");
  const a = JSON.parse(zlib.gunzipSync(fs.readFileSync(path.join(cache, "archive", hours[0]))).toString("utf8"));
  assert.ok(Object.keys(a.houses).length > 0, "houses in the hourly archive");
  assert.ok(!fs.readFileSync(out, "utf8").includes(".") || !/data = "[^"]*\.[^"]*"/.test(fs.readFileSync(out, "utf8")),
    "no order book in the shipped feed");
});

// (Dec 6) Blizzard's API terms, section 2(s): 30 days at most for anything from their API. The archive keeps 28 days:
// older days are dropped from each month's file, and a month with nothing newer is deleted
test("the archive keeps 28 days at most", () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "feed-"));
  const cache = path.join(dir, "cache"), out = path.join(dir, "Feed.lua");
  const now = 1795503700, today = Math.floor(now / 86400);
  const arch = path.join(cache, "archive");
  fs.mkdirSync(arch, { recursive: true });
  const gz = (o) => zlib.gzipSync(JSON.stringify(o));
  // a month long gone, and this month with one day past the limit and one inside it
  fs.writeFileSync(path.join(arch, "us-2026-01.json.gz"), gz({ v: 1, region: "us", month: "2026-01",
    houses: { 114: { seen: [20480], items: { 7911: { l: { 20480: 100 }, s: {} } } } } }));
  const month = new Date(today * 86400000).toISOString().slice(0, 7);
  const mine = `us-${month}.json.gz`;
  fs.writeFileSync(path.join(arch, mine), gz({ v: 1, region: "us", month,
    houses: { 999: { seen: [today - 40, today - 1], items: { 7911: { l: { [today - 40]: 1, [today - 1]: 2 }, s: {} } } } } }));
  fs.writeFileSync(path.join(arch, `us-${month}-hours.json.gz`), gz({ v: 1, region: "us", month,
    houses: { 999: { 7911: { [(today - 40) * 24]: "1.1.1.1.1", [(today - 1) * 24]: "2.2.2.2.2" } } } }));
  run("run1", out, cache, now - 3600);
  run("run2", out, cache, now);
  const files = fs.readdirSync(arch);
  assert.ok(!files.includes("us-2026-01.json.gz"), "a month older than 28 days is deleted");
  const read = (f) => JSON.parse(zlib.gunzipSync(fs.readFileSync(path.join(arch, f))).toString("utf8"));
  const m = read(mine).houses["999"];
  assert.ok(m, "this month's file is kept");
  assert.deepEqual(Object.keys(m.items["7911"].l).map(Number), [today - 1], "only the days inside the limit");
  assert.deepEqual(m.seen, [today - 1]);
  const h = read(`us-${month}-hours.json.gz`).houses["999"]["7911"];
  assert.deepEqual(Object.keys(h).map(Number), [(today - 1) * 24], "the hour-by-hour books too");
});
