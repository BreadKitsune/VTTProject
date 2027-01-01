// Junta traduções de linhas (lista em inglês + lista em português, mesma ordem)
// na memória games/<sis>/translations/catalog/pt.json (hash SHA-1[:16] da linha).
//   node tool/merge_action_tr.js <sis> <ingles.json> <pt1.json> [pt2.json ...]
// Os arquivos pt são lidos em ordem e emendados (José, 31/12: ações de classe).
const fs = require('fs');
const crypto = require('crypto');
const [sys, enFile, ...ptFiles] = process.argv.slice(2);
const en = JSON.parse(fs.readFileSync(enFile, 'utf8'));
const pt = ptFiles.flatMap((f) => JSON.parse(fs.readFileSync(f, 'utf8')));
if (en.length !== pt.length) throw new Error(`tamanhos diferentes: ${en.length} x ${pt.length}`);
const file = `games/${sys}/translations/catalog/pt.json`;
const raw = fs.readFileSync(file, 'utf8');
const j = JSON.parse(raw);
let n = 0;
en.forEach((line, i) => {
  const h = crypto.createHash('sha1').update(line.trim(), 'utf8').digest('hex').slice(0, 16);
  if (!j.segments[h]) n++;
  j.segments[h] = pt[i];
});
j.meta.segments = Object.keys(j.segments).length;
const indent = raw.startsWith('{\n "') ? 1 : raw.startsWith('{\n  "') ? 2 : 0;
fs.writeFileSync(file, JSON.stringify(j, null, indent || undefined));
console.log(sys, n, 'linhas novas;', j.meta.segments, 'no total');
