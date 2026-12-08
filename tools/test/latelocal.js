// node tools/test/latelocal.js . : a name used as a global above a `local` of the same name in that file.
// (95.5, Jay: "tooltips... not showing at all") Lua sees a local only below where it is declared: a function that
// calls a local helper written further down calls a global of that name instead - nil - and errors when it runs.
// Wolf's item tooltips called Into() that way since Update 89.8 and showed no lines for most items.
// Needs luaparse (npm i luaparse).
const fs = require("fs"), path = require("path"), lp = require(process.env.LUAPARSE || "luaparse");
let found = 0;

function check(file) {
  const src = fs.readFileSync(file, "utf8");
  let ast;
  try { ast = lp.parse(src, { luaVersion: "5.1", scope: true, locations: true }); } catch (e) { return; }
  const globalUses = []; // { name, line }
  const localDecls = Object.create(null); // name -> [lines] (no prototype: a local may be called valueOf)
  const globalSets = new Set(); // names assigned as globals somewhere (meant to be globals)
  function walk(node, parent, key) {
    if (!node || typeof node !== "object") return;
    if (Array.isArray(node)) { for (const n of node) walk(n, parent, key); return; }
    if (node.type === "LocalStatement") {
      for (const v of node.variables) (localDecls[v.name] = localDecls[v.name] || []).push(v.loc.start.line);
    } else if (node.type === "FunctionDeclaration" && node.isLocal && node.identifier && node.identifier.type === "Identifier") {
      (localDecls[node.identifier.name] = localDecls[node.identifier.name] || []).push(node.loc.start.line);
    } else if (node.type === "AssignmentStatement") {
      for (const v of node.variables) if (v.type === "Identifier" && !v.isLocal) globalSets.add(v.name);
    } else if (node.type === "FunctionDeclaration" && !node.isLocal && node.identifier && node.identifier.type === "Identifier") {
      globalSets.add(node.identifier.name);
    }
    if (node.type === "Identifier" && node.isLocal === false) {
      // (a field name, a.b's b, isn't an identifier use)
      if (!(parent && parent.type === "MemberExpression" && key === "identifier") &&
          !(parent && parent.type === "TableKeyString" && key === "key")) {
        globalUses.push({ name: node.name, line: node.loc.start.line });
      }
    }
    for (const k of Object.keys(node)) {
      if (k === "loc" || k === "range") continue;
      const v = node[k];
      if (v && typeof v === "object") walk(v, node, k);
    }
  }
  walk(ast, null, null);
  const seen = new Set();
  for (const u of globalUses) {
    const decls = localDecls[u.name];
    if (!decls || globalSets.has(u.name)) continue;
    // a local of that name is declared only below this use
    if (decls.every(l => l > u.line)) {
      const key = file + ":" + u.name;
      if (seen.has(key)) continue;
      seen.add(key);
      found++;
      console.log(`${file}:${u.line}: ${u.name} is used here as a global, and declared local below (line ${decls[0]})`);
    }
  }
}

function walkDir(d) {
  for (const f of fs.readdirSync(d)) {
    if (f === ".git" || f === "node_modules" || f === "tools") continue;
    const p = path.join(d, f);
    if (fs.statSync(p).isDirectory()) walkDir(p);
    else if (p.endsWith(".lua")) check(p);
  }
}
walkDir(process.argv[2] || ".");
console.log(found ? found + " name(s) used before their local" : "no locals used above their declaration");
process.exit(found ? 1 : 0);
