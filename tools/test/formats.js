// (the cleanup, Dec 2026) string.format / ("..."):format with the wrong number of values for its %s and %d: in game
// that's an error ("bad argument #n to 'format'") or a line with a hole. node tools/test/formats.js <addon folder>
const fs = require('fs'), path = require('path'), lp = require(process.env.LUAPARSE || 'luaparse');
const root = process.argv[2];
const toc = fs.readFileSync(path.join(root, 'WolfOfBootyBay.toc'), 'utf8').split(/\r?\n/)
  .filter(l => l && !l.startsWith('#')).map(l => l.replace(/\\/g, '/'));
const lit = (n) => {
  if (!n) return null;
  if (n.type === 'StringLiteral') return n.raw.slice(1, -1);
  // L["..."] / L["..."]
  if (n.type === 'IndexExpression' && n.base.type === 'Identifier' && n.base.name === 'L' && n.index.type === 'StringLiteral') return n.index.raw.slice(1, -1);
  if (n.type === 'ParenthesizedExpression' || n.inParens) return lit(n.expression);
  return null;
};
const specs = (s) => { const m = s.replace(/%%/g, '').match(/%[-+ #0]*\d*(\.\d+)?[sdifgxXqc]/g); return m ? m.length : 0; };
const open = (a) => a && (a.type === 'CallExpression' || a.type === 'StringCallExpression' || a.type === 'TableCallExpression' || a.type === 'VarargLiteral');
let bad = 0;
for (const f of toc) {
  const src = fs.readFileSync(path.join(root, f), 'utf8');
  let ast; try { ast = lp.parse(src, { luaVersion: '5.1', locations: true }); } catch (e) { continue; }
  const walk = (n) => {
    if (!n || typeof n !== 'object') return;
    if (Array.isArray(n)) { n.forEach(walk); return; }
    if (n.type === 'CallExpression') {
      let fmt = null, args = null;
      const b = n.base;
      if (b.type === 'MemberExpression' && b.indexer === '.' && b.base.type === 'Identifier' && b.base.name === 'string' && b.identifier.name === 'format') { fmt = lit(n.arguments[0]); args = n.arguments.slice(1); }
      else if (b.type === 'MemberExpression' && b.indexer === ':' && b.identifier.name === 'format') { fmt = lit(b.base); args = n.arguments; }
      if (fmt !== null) {
        const want = specs(fmt), have = args.length;
        const last = args[args.length - 1];
        if (have < want && !open(last) || have > want) {
          bad++; console.log(`${f}:${n.loc.start.line} wants ${want}, given ${have}: "${fmt.slice(0, 80)}"`);
        }
      }
    }
    for (const k of Object.keys(n)) if (k !== 'loc') walk(n[k]);
  };
  walk(ast);
}
console.log(bad ? `${bad} format calls with the wrong count` : 'every format call has its values');
process.exitCode = bad ? 1 : 0;
