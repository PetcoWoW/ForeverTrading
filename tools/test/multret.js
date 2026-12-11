// (Update 126, the finish check) "local a, b = X and X.f()" keeps only f's first return: b is always nil.
// Found as Today's "0 in items"; the same slip sat in five more places. Lua's and/or give one value.
const fs = require("fs"), path = require("path");
const root = process.argv[2] || ".";
const bad = [];
(function walk(d) {
  for (const f of fs.readdirSync(d)) {
    if (f === ".git" || f === "node_modules" || f === "tools") continue;
    const p = path.join(d, f);
    if (fs.statSync(p).isDirectory()) walk(p);
    else if (p.endsWith(".lua")) {
      fs.readFileSync(p, "utf8").split("\n").forEach((line, i) => {
        const m = line.match(/^\s*local\s+[A-Za-z_]\w*\s*,[^=]*=(?!=)(.*)$/);
        if (!m) return;
        const rhs = m[1].replace(/--.*$/, "");
        if (rhs.includes(",")) return; // several values listed: each is its own
        // pcall(function() return EXPR end): the EXPR is what gives the values
        const pc = rhs.match(/^\s*pcall\(function\(\)\s*return\s+(.*)\s+end\)\s*$/);
        const e = pc ? pc[1] : rhs;
        const names = line.split("=")[0].replace(/^\s*local\s+/, "").split(",").length;
        if (pc && names <= 2) return; // ok plus one value: nothing lost
        // and/or outside any brackets, with a call last
        let depth = 0, top = "";
        for (const ch of e) { if (ch === "(" || ch === "{" || ch === "[") depth++; else if (ch === ")" || ch === "}" || ch === "]") depth--; else if (depth === 0) top += ch; }
        if (/\b(and|or)\b/.test(top) && /\)\s*$/.test(e.trim())) bad.push(`${p}:${i + 1}: ${line.trim()}`);
      });
    }
  }
})(root);
if (bad.length) { console.log("== several locals from one and/or (only the first comes through):\n" + bad.join("\n")); process.exit(1); }
console.log("no and/or eating a second return");
