// Tradução PT das descrições de classe: habilidades de classe, subclasses e
// habilidades de subclasse (games/<sistema>/translations/pt.json, chaves
// classes/<id>/features/<n>/description, classes/<id>/subclasses/<sub>/description
// e classes/<id>/subclasses/<sub>/features/<n>/description).
// Cada linha do texto em inglês vem de pt_extra.json (manual) ou da memória
// de tradução do catálogo (translations/catalog/pt.json, sha1[:16] da linha;
// o SF2e também usa a do PF2e).
// Uso (na pasta Projeto): node tools/class_text/pt_class_texts.js pf2e|sf2e [--missing arquivo.json]
const fs = require('fs');
const crypto = require('crypto');
const system = process.argv[2] || 'pf2e';
const mi = process.argv.indexOf('--missing');
// Memória do sistema; o Starfinder também usa a do Pathfinder (textos iguais).
const seg = {};
for (const id of [...new Set(['pf2e', system])]) {
  const memFile = `games/${id}/translations/catalog/pt.json`;
  if (fs.existsSync(memFile)) Object.assign(seg, JSON.parse(fs.readFileSync(memFile)).segments);
}
const extra = JSON.parse(fs.readFileSync('tools/class_text/pt_extra.json'));
const hash = (t) => crypto.createHash('sha1').update(t).digest('hex').slice(0, 16);
const sys = JSON.parse(fs.readFileSync(`games/${system}/system.json`));
const file = `games/${system}/translations/pt.json`;
const raw = fs.readFileSync(file, 'utf8');
const pt = JSON.parse(raw);
let done = 0;
const missing = new Set();
function put(key, text) {
  if (!text) return;
  const out = [];
  let ok = true;
  for (const line of text.split('\n')) {
    const l = line.trim();
    if (!l) { out.push(''); continue; }
    const t = extra[l] ?? seg[hash(l)];
    if (t === undefined) { missing.add(l); ok = false; continue; }
    out.push(t);
  }
  if (!ok) return;
  pt.system[key] = out.join('\n');
  done++;
}
for (const c of sys.classes) {
  (c.features || []).forEach((f, i) => put(`classes/${c.id}/features/${i}/description`, f.description));
  for (const sc of c.subclasses || []) {
    put(`classes/${c.id}/subclasses/${sc.id}/description`, sc.description);
    (sc.features || []).forEach((f, i) => put(`classes/${c.id}/subclasses/${sc.id}/features/${i}/description`, f.description));
  }
}
const indent = raw.startsWith('{\n  ') ? 2 : raw.startsWith('{\n\t') ? '\t' : 0;
fs.writeFileSync(file, JSON.stringify(pt, null, indent) + (raw.endsWith('\n') ? '\n' : ''));
console.log(`${system}: descrições traduzidas: ${done}; linhas sem tradução: ${missing.size}`);
if (mi > 0) fs.writeFileSync(process.argv[mi + 1], JSON.stringify([...missing], null, 1));
