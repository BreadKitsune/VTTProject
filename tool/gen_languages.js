// Gera games/_shared/languages.json: os idiomas de cada sistema (José, 31/12),
// para escolher na criação e na ficha em vez de digitar. A lista de cada
// sistema junta os idiomas que aparecem nos dados dele (idiomas das
// ancestralidades, os adicionais que elas oferecem e os do bestiário); o nome
// em inglês vem do Foundry (static/lang/en.json) e o português, do glossário
// das criaturas (games/_shared/creature_terms_pt.json) ou de tool/data/languages_pt.json.
//   node tool/gen_languages.js <pasta do repositório do Foundry>
const fs = require('fs');
const path = require('path');
const root = path.resolve(__dirname, '..');
const repo = process.argv[2];
if (!repo) throw new Error('uso: node tool/gen_languages.js <pasta do repositório do Foundry>');

const en = JSON.parse(fs.readFileSync(path.join(repo, 'static', 'lang', 'en.json'), 'utf8')).PF2E.Actor.Creature.Language;
const ids = Object.keys(en).filter((k) => /^[a-z-]+$/.test(k));
const byName = {};
for (const k of ids) byName[String(en[k]).toLowerCase()] = k;
const glossary = JSON.parse(fs.readFileSync(path.join(root, 'games', '_shared', 'creature_terms_pt.json'), 'utf8')).languages || {};
const extraPt = JSON.parse(fs.readFileSync(path.join(root, 'tool', 'data', 'languages_pt.json'), 'utf8'));

// Idiomas regionais de Golarion (Player Core) que nenhum dado cita.
const regional = { pf2e: ['kelish', 'osiriani', 'varisian', 'shoanti', 'skald', 'garundi', 'erutaki', 'hallit', 'mwangi', 'tien', 'vudrani'], sf2e: [] };
const out = { names: {} };
for (const sys of ['pf2e', 'sf2e']) {
  const found = new Set();
  const add = (raw) => {
    const id = String(raw).trim().replace(/"/g, '').toLowerCase();
    const k = ids.includes(id) ? id : byName[id];
    if (k) found.add(k);
  };
  regional[sys].forEach(add);
  const dir = path.join(root, 'games', sys);
  for (const f of fs.readdirSync(dir).filter((f) => f.endsWith('.json'))) {
    const t = fs.readFileSync(path.join(dir, f), 'utf8');
    // Documentos do Foundry: "languages"/"additionalLanguages": {..."value": [ids]}.
    for (const m of t.matchAll(/"(?:additionalL|l)anguages":\s*\{[^{}]*?"value":\s*\[([^\]]*)\]/g)) m[1].split(',').filter((x) => x.trim()).forEach(add);
    // Catálogos do app: "languages": [ids] e opções adicionais.
    for (const m of t.matchAll(/"(?:languages|options)":\s*\[([^\]]*)\]/g)) m[1].split(',').filter((x) => x.trim()).forEach(add);
    // Bestiário: "languages": "Common, Draconic; telepathy 100 feet".
    for (const m of t.matchAll(/"languages":\s*"([^"]*)"/g)) m[1].split(/[,;]/).forEach(add);
  }
  out[sys] = [...found].sort();
  for (const k of found) {
    const name = String(en[k]);
    out.names[k] = { en: name, pt: glossary[name.toLowerCase()] || extraPt[k] || name };
  }
  console.log(sys, out[sys].length, 'idiomas');
}
const missingPt = Object.entries(out.names).filter(([, v]) => v.pt === v.en).map(([k]) => k);
if (missingPt.length) console.log('sem português (fica o nome original):', missingPt.join(', '));
fs.writeFileSync(path.join(root, 'games', '_shared', 'languages.json'), JSON.stringify(out));
