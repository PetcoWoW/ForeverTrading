// Intel (Update 82): the daily file (JSON, written by the daily run and approved) to the Lua line the hourly feed
// adds to Data/Feed.lua: `if FT.FEED then FT.FEED.intel = {...} end`. JSON in, so nothing in the file can be code:
// every field is checked against the format, strings are quoted, anything unknown is dropped, a blocked source's
// entry never gets through. node tools/intel/tolua.mjs intel.json >> Data/Feed.lua (prints nothing on a bad file).
import fs from "fs";

const BOOL_SWITCHES = ["intel", "bets", "sightings", "learned", "pack", "realm", "companion", "reports"];
const KINDS = /^[a-z]{2,20}$/;
const ID = /^[a-z0-9][a-z0-9-]{0,47}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const LEANS = new Set(["up", "down", "hold"]);
const STATUS = new Set(["open", "found", "wrong"]);
const SCOPE = /^(all|region:(US|EU|KR|TW|CN)|faction:(Horde|Alliance)|realm:[^"\\\n]{1,60})$/;

function q(s) {
  // a Lua string: printable text only, quotes and backslashes escaped
  return '"' + String(s).replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\\/g, "\\\\").replace(/"/g, '\\"') + '"';
}
const str = (v, max) => typeof v === "string" && v.length > 0 && v.length <= max ? v : undefined;
const ids = (v) => Array.isArray(v) ? v.filter((n) => Number.isInteger(n) && n > 0 && n < 1e7).slice(0, 40) : undefined;

export function convert(j) {
  if (!j || typeof j !== "object" || !(Number(j.v) >= 1)) throw new Error("not an Intel file (v)");
  const block = (Array.isArray(j.block) ? j.block : []).filter((b) => typeof b === "string" && /^[a-z0-9.-]{3,40}$/.test(b));
  const out = [`v = ${Math.floor(Number(j.v))}`, `t = ${Math.floor(Date.now() / 1000)}`];
  const sw = j.switches || {};
  const swOut = [];
  for (const k of BOOL_SWITCHES) if (typeof sw[k] === "boolean") swOut.push(`${k} = ${sw[k]}`);
  if (sw.kinds && typeof sw.kinds === "object") {
    const ks = Object.entries(sw.kinds).filter(([k, v]) => KINDS.test(k) && typeof v === "boolean").map(([k, v]) => `${k} = ${v}`);
    swOut.push(`kinds = { ${ks.join(", ")} }`);
  }
  if (sw.off && typeof sw.off === "object") {
    const os = Object.entries(sw.off).filter(([k, v]) => ID.test(k) && v === true).map(([k]) => `[${q(k)}] = true`);
    swOut.push(`off = { ${os.join(", ")} }`);
  }
  out.push(`switches = { ${swOut.join(", ")} }`);
  if (j.sources && typeof j.sources === "object") {
    const ss = [];
    for (const [k, v] of Object.entries(j.sources)) {
      if (!/^[a-z0-9]{2,30}$/.test(k) || !v || typeof v !== "object") continue;
      const name = str(v.name, 40), trust = Number(v.trust);
      if (!name || !(trust >= 0 && trust <= 1)) continue;
      ss.push(`${k} = { name = ${q(name)}, trust = ${trust} }`);
    }
    out.push(`sources = { ${ss.join(", ")} }`);
  }
  out.push(`block = { ${block.map(q).join(", ")} }`);
  const blocked = (url) => typeof url === "string" && block.some((b) => url.toLowerCase().includes(b));
  const es = [];
  for (const e of Array.isArray(j.entries) ? j.entries : []) {
    if (!e || typeof e !== "object" || !ID.test(e.id || "") || !KINDS.test(e.kind || "")) continue;
    const text = str(e.text, 400);
    if (!text) continue;
    if (e.url !== undefined && (typeof e.url !== "string" || !/^https:\/\/[^\s"]{4,300}$/.test(e.url) || blocked(e.url))) continue;
    const f = [`id = ${q(e.id)}`, `kind = ${q(e.kind)}`, `text = ${q(text)}`];
    for (const k of ["items", "make", "mats"]) { const v = ids(e[k]); if (v && v.length) f.push(`${k} = { ${v.join(", ")} }`); }
    if (LEANS.has(e.lean)) f.push(`lean = ${q(e.lean)}`);
    if (Number.isInteger(e.strength) && e.strength >= 1 && e.strength <= 3) f.push(`strength = ${e.strength}`);
    if (typeof e.src === "string" && /^[a-z0-9]{2,30}$/.test(e.src)) f.push(`src = ${q(e.src)}`);
    if (e.url) f.push(`url = ${q(e.url)}`);
    if (typeof e.seen === "string" && DAY.test(e.seen)) f.push(`seen = ${q(e.seen)}`);
    if (typeof e.untilDay === "string" && DAY.test(e.untilDay)) f.push(`untilDay = ${q(e.untilDay)}`);
    if (typeof e.on === "string" && DAY.test(e.on)) f.push(`on = ${q(e.on)}`);
    if (typeof e.scope === "string" && SCOPE.test(e.scope)) f.push(`scope = ${q(e.scope)}`);
    if (STATUS.has(e.status)) f.push(`status = ${q(e.status)}`);
    es.push(`{ ${f.join(", ")} }`);
  }
  out.push(`entries = {\n  ${es.join(",\n  ")}\n}`);
  return `\nif FT.FEED then FT.FEED.intel = { ${out.join(", ")} } end\n`;
}

if (process.argv[1] && process.argv[1].endsWith("tolua.mjs")) {
  try {
    process.stdout.write(convert(JSON.parse(fs.readFileSync(process.argv[2], "utf8"))));
  } catch (e) {
    console.error("intel: skipped (" + e.message + ")");
  }
}
