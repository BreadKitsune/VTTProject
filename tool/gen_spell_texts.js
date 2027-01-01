// Gera games/_shared/spell_text_<sistema>.json: a descrição completa (HTML do
// Foundry) de cada magia do app (José, 31/12), pelo id (nome em inglês).
// Fonte: os documentos de magia do repositório do sistema no Foundry
// (packs/pf2e/spells e packs/sf2e/spells) e os que já vêm nos catálogos.
//   node tool/gen_spell_texts.js <pasta com packs/>
const fs = require('fs');
const path = require('path');
const root = path.resolve(__dirname, '..');
const repo = process.argv[2];
if (!repo) throw new Error('uso: node tool/gen_spell_texts.js <pasta do repositório do Foundry>');
const slug = (s) => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '');

// Pelo nome e pelo nome sem apóstrofo (Mariner's Curse → mariners_curse).
function add(docs, d) {
  docs[slug(d.name)] = d;
  docs[slug(d.name.replace(/['’]/g, ''))] = d;
}

function walkFiles(dir, out = []) {
  if (!fs.existsSync(dir)) return out;
  for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
    const p = path.join(dir, e.name);
    if (e.isDirectory()) walkFiles(p, out);
    else if (e.name.endsWith('.json')) out.push(p);
  }
  return out;
}

const pfDocs = {};
for (const sys of ['pf2e', 'sf2e']) {
  const dir = path.join(root, 'games', sys);
  // Magias do app (listas "spells" com castingTime) e documentos dos catálogos.
  const ids = new Set();
  const own = {};
  const docs = {};
  for (const f of fs.readdirSync(dir).filter((f) => f.endsWith('.json'))) {
    const j = JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'));
    (function walk(o, k) {
      if (Array.isArray(o)) {
        if (k === 'spells') for (const s of o) if (s && typeof s.id === 'string') ids.add(s.id), (own[s.id] ??= s);
        return o.forEach((x) => walk(x));
      }
      if (o && typeof o === 'object') {
        if (o.type === 'spell' && o.system && typeof o.name === 'string') add(docs, o);
        for (const [kk, v] of Object.entries(o)) walk(v, kk);
      }
    })(j);
  }
  // O repositório do Foundry vence (mais novo).
  for (const f of walkFiles(path.join(repo, 'packs', sys, 'spells'))) {
    try {
      const d = JSON.parse(fs.readFileSync(f, 'utf8'));
      if (d.type === 'spell' && d.name) add(docs, d);
    } catch (_) {}
  }
  if (sys === 'pf2e') Object.assign(pfDocs, docs);
  const out = {};
  let miss = [];
  const fb = [];
  for (const id of [...ids].sort()) {
    // Id do app: "focus_" das magias de foco, acentos e apóstrofos (déjà_vu, familiar’s_face).
    const key = slug(id.replace(/^focus_/, ''));
    // O SF2e usa as magias do Player Core do PF2e que não reescreveu.
    const d = docs[key] || pfDocs[key];
    let html = d && d.system && d.system.description && d.system.description.value;
    if (!html) {
      // Sem documento no Foundry (ex.: magias de nave do SF2e): o texto do
      // próprio app, para nenhuma magia ficar sem descrição completa.
      const en = (v) => (v && typeof v === 'object' ? v.en || Object.values(v)[0] : v) || '';
      const s = own[id] || {};
      const parts = [en(s.description), en(s.higher) && `<strong>Heightened</strong> ${en(s.higher)}`].filter((p) => `${p}`.trim());
      if (!parts.length) {
        miss.push(id);
        continue;
      }
      html = parts.map((p) => `<p>${p}</p>`).join('\n');
      fb.push(id);
    }
    out[id] = html.replace(/\s*\n\s*/g, '\n').trim();
  }
  fs.writeFileSync(path.join(root, 'games', '_shared', `spell_text_${sys}.json`), JSON.stringify(out));
  console.log(sys, 'magias', ids.size, 'com texto', Object.keys(out).length, 'do app', fb.join(', ') || '-', 'sem', miss.length, miss.slice(0, 30).join(', '));
}
