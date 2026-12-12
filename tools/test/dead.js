// (the cleanup, Dec 2026) Dead code: locals set but never read, local functions never called, and module functions
// (FT.X.Y = function / function X.Y) whose name appears nowhere else. Each is a place a bug can hide: a renamed
// call that now goes nowhere, a value computed and dropped. node tools/test/dead.js <addon folder>
const fs = require('fs'), path = require('path'), lp = require(process.env.LUAPARSE || 'luaparse');
const root = process.argv[2];
const toc = fs.readFileSync(path.join(root, 'WolfOfBootyBay.toc'), 'utf8').split(/\r?\n/)
  .filter(l => l && !l.startsWith('#')).map(l => l.replace(/\\/g, '/'));
const all = toc.map(f => fs.readFileSync(path.join(root, f), 'utf8')).join('\n') +
  ['Bindings.xml'].filter(f => fs.existsSync(path.join(root, f))).map(f => fs.readFileSync(path.join(root, f), 'utf8')).join('\n');
const tests = fs.readFileSync(path.join(root, 'tools/test/loadtest.py'), 'utf8');
const unusedLocals = [], deadFns = [];
const count = (txt, name) => (txt.match(new RegExp('\\b' + name.replace(/[$]/g, '\\$') + '\\b', 'g')) || []).length;
for (const f of toc) {
  const src = fs.readFileSync(path.join(root, f), 'utf8');
  let ast;
  try { ast = lp.parse(src, { luaVersion: '5.1', scope: true, locations: true, ranges: true }); } catch (e) { continue; }
  // every local declared: its declaring node, and reads of the name after it (by text in the file: a cheap but
  // honest proxy - a name read anywhere later in the file counts)
  const walk = (n) => {
    if (!n || typeof n !== 'object') return;
    if (Array.isArray(n)) { n.forEach(walk); return; }
    const decl = [];
    if (n.type === 'LocalStatement') n.variables.forEach(v => decl.push(v));
    if (n.type === 'FunctionDeclaration' && n.isLocal && n.identifier) decl.push(n.identifier);
    for (const v of decl) {
      // (the file header's names - local ADDON, FT = ... - are the game's convention, used or not)
      if (!v.name || v.name === '_' || v.name.startsWith('_') || v.name === 'ADDON' || v.name === 'FT') continue;
      const after = src.slice(v.range[1]);
      if (count(after, v.name) === 0) unusedLocals.push(`${f}:${v.loc.start.line} ${v.name}`);
    }
    // module functions: X.Y.Name = function, function X.Y.Name / X:Name
    let name = null, line = 0;
    if (n.type === 'FunctionDeclaration' && !n.isLocal && n.identifier && n.identifier.type === 'MemberExpression') {
      name = n.identifier.identifier.name; line = n.loc.start.line;
    }
    if (name && count(all, name) <= 1 && count(tests, name) === 0) deadFns.push(`${f}:${line} ${name}`);
    for (const k of Object.keys(n)) if (k !== 'loc' && k !== 'range') walk(n[k]);
  };
  walk(ast);
}
console.log(`== locals set, never read (${unusedLocals.length}):`); unusedLocals.forEach(x => console.log('  ' + x));
console.log(`== functions nothing calls (${deadFns.length}):`); deadFns.forEach(x => console.log('  ' + x));
process.exitCode = unusedLocals.length + deadFns.length ? 1 : 0;
