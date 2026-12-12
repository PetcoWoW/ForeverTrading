// Wolf's doorbell: is there anything new for the price robot (the private PetcoWoW/WolfRobot) to build?
// It looks at three things and says "ring" when one is true:
//   - Blizzard has refreshed one of the shipped auction houses since the live release's prices (latest.json),
//   - Wolf itself changed (its files' fingerprint against the live release's),
//   - the live release can't be read (then the robot decides).
// Nothing secret lives here: the robot, its history and how it builds the prices stay private.
// Env: BLIZZARD_CLIENT_ID, BLIZZARD_CLIENT_SECRET, FEED_REGIONS (us), FEED_HOUSES (110,114), WOLF_COMMIT.
// Prints the reason; writes ring=true|false to GITHUB_OUTPUT.
import fs from "node:fs";

const REGIONS = (process.env.FEED_REGIONS || "us").split(",").map((s) => s.trim()).filter(Boolean);
const HOUSES = (process.env.FEED_HOUSES || "110,114").split(",").map((s) => Number(s.trim())).filter(Boolean);
const LIVE = "https://github.com/PetcoWoW/Wolf/releases/latest/download/latest.json";

function out(ring, why) {
  console.log((ring ? "ring: " : "quiet: ") + why);
  if (process.env.GITHUB_OUTPUT) fs.appendFileSync(process.env.GITHUB_OUTPUT, `ring=${ring}\n`);
}

async function token() {
  const id = process.env.BLIZZARD_CLIENT_ID, secret = process.env.BLIZZARD_CLIENT_SECRET;
  const res = await fetch("https://oauth.battle.net/token", {
    method: "POST",
    headers: { Authorization: "Basic " + Buffer.from(`${id}:${secret}`).toString("base64"),
      "Content-Type": "application/x-www-form-urlencoded" },
    body: "grant_type=client_credentials",
  });
  if (!res.ok) throw new Error(`Battle.net token: HTTP ${res.status}`);
  return (await res.json()).access_token;
}

// when Blizzard last refreshed one house's listings or goods (seconds; 0: unknown). The body isn't read.
async function refreshed(region, house, auth) {
  const base = `https://${region}.api.blizzard.com/data/wow/ruleset/2/auctions/${house}`;
  const q = `?namespace=dynamic-forever-${region}&locale=en_US`;
  let newest = 0;
  for (const url of [base + q, `${base}/commodities${q}`]) {
    const res = await fetch(url, { headers: { Authorization: `Bearer ${auth}` } });
    const modified = res.headers.get("last-modified");
    try { await res.body?.cancel(); } catch {}
    if (modified) newest = Math.max(newest, Math.floor(Date.parse(modified) / 1000));
  }
  return newest;
}

async function main() {
  let live;
  try {
    const res = await fetch(LIVE, { redirect: "follow" });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    live = await res.json();
  } catch (e) {
    return out(true, `the live release can't be read (${e.message})`);
  }
  if (process.env.WOLF_COMMIT && live.addonCommit && process.env.WOLF_COMMIT !== live.addonCommit) {
    return out(true, `a new Wolf (${process.env.WOLF_COMMIT}; live ${live.addonCommit})`);
  }
  const auth = await token();
  for (const region of REGIONS) {
    for (const house of HOUSES) {
      const t = await refreshed(region, house, auth);
      const had = Number(live.houses?.[house] || 0);
      if (t > had) return out(true, `${region} house ${house} refreshed (${t} > ${had})`);
    }
  }
  out(false, "no house refreshed since the live release, and Wolf is the same");
}

main().catch((e) => { console.error("doorbell: " + e.message); out(true, "a check failed: the robot decides"); });
