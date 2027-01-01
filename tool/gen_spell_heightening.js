// Gera games/_shared/spell_heightening.json: como cada magia melhora ao ser
// conjurada num grau acima (José, 30/12), a partir dos documentos de magia do
// Foundry que vêm nos catálogos (system.heightening). Chave: sistema → id da
// magia do app (pelo nome em inglês).
//   node tool/gen_spell_heightening.js
const fs = require('fs');
const path = require('path');
const root = path.resolve(__dirname, '..');
const slug = (s) => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');
const out = {};
for (const sys of ['pf2e', 'sf2e']) {
  const docs = {};
  const dir = path.join(root, 'games', sys);
  for (const f of fs.readdirSync(dir).filter((f) => f.endsWith('.json'))) {
    const j = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
    (function walk(o) {
      if (Array.isArray(o)) return o.forEach(walk);
      if (o && typeof o === 'object') {
        if (o.type === 'spell' && o.system && typeof o.name === 'string') docs[slug(o.name)] = o;
        Object.values(o).forEach(walk);
      }
    })(j);
  }
  const res = {};
  for (const [id, d] of Object.entries(docs)) {
    const h = d.system.heightening;
    if (!h) continue;
    const dmg = d.system.damage || {};
    const first = Object.keys(dmg).find((k) => (dmg[k].kinds || ['damage']).some((x) => x === 'damage' || x === 'healing'));
    const base = ((d.system.level || {}).value) || 1;
    if (h.type === 'interval' && first && h.damage && h.damage[first]) {
      res[id] = { base, interval: h.interval || 1, add: String(h.damage[first]).replace(/\s+/g, '') };
    } else if (h.type === 'fixed' && h.levels && Object.keys(h.levels).length) {
      const levels = {};
      for (const [lv, v] of Object.entries(h.levels)) {
        const parts = (v.damage && (v.damage.value || v.damage)) || {};
        const p = (first && parts[first]) || Object.values(parts)[0];
        if (p && p.formula) levels[lv] = String(p.formula).replace(/\s+/g, '');
      }
      res[id] = Object.keys(levels).length ? { base, levels } : { base, text: true };
    } else {
      res[id] = { base, text: true };
    }
  }
  out[sys] = res;
  console.log(sys, Object.keys(docs).length, 'magias,', Object.keys(res).length, 'melhoram por grau');
}
fs.writeFileSync(path.join(root, 'games', '_shared', 'spell_heightening.json'), JSON.stringify(out));
