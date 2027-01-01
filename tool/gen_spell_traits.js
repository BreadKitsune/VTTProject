// Traços das magias com nome e descrição completa (José, 31/12), para o
// compêndio de regras e o clique no traço da magia.
// Uso: node tool/gen_spell_traits.js <repositório do Foundry pf2e>
// Inglês: static/lang/en.json do Foundry (sf2e-overrides-en.json no SF2e);
// português: games/_shared/item_rules.json quando o texto em inglês bate,
// senão tool/data/spell_traits_pt.json.
const fs = require('fs');
const path = require('path');

const repo = process.argv[2];
const root = path.join(__dirname, '..');
const flat = (f) => {
  const o = {};
  if (!fs.existsSync(f)) return o;
  (function w(x, p) {
    for (const [k, v] of Object.entries(x)) v && typeof v === 'object' ? w(v, p + k + '.') : (o[p + k] = v);
  })(JSON.parse(fs.readFileSync(f, 'utf8')), '');
  return o;
};
const en = flat(path.join(repo, 'static/lang/en.json'));
const sfo = flat(path.join(repo, 'static/lang/sf2e-overrides-en.json'));
const items = JSON.parse(fs.readFileSync(path.join(root, 'games/_shared/item_rules.json'), 'utf8')).traits;
const ptOwn = JSON.parse(fs.readFileSync(path.join(__dirname, 'data/spell_traits_pt.json'), 'utf8'));
const clean = (s) =>
  s.replace(/@\w+\[[^\]]*\]\{([^}]*)\}/g, '$1').replace(/@\w+\[([^\]]*)\]/g, '$1').replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();

const out = {};
for (const sys of ['pf2e', 'sf2e']) {
  const lang = sys === 'sf2e' ? { ...en, ...sfo } : en;
  const byEnd = (k) => Object.entries(lang).find(([kk]) => kk.endsWith('.' + k))?.[1];
  const traits = new Set();
  for (const f of fs.readdirSync(path.join(root, 'games', sys)).filter((f) => f.endsWith('.json'))) {
    (function w(o) {
      if (Array.isArray(o)) return o.forEach(w);
      if (o && typeof o === 'object') {
        if (o.castingTime !== undefined && Array.isArray(o.traits)) o.traits.forEach((t) => traits.add(t));
        Object.values(o).forEach(w);
      }
    })(JSON.parse(fs.readFileSync(path.join(root, 'games', sys, f), 'utf8')));
  }
  out[sys] = {};
  for (const t of [...traits].sort()) {
    const slug = t.toLowerCase().replace(/[ ']/g, '-');
    const pascal = t.replace(/[^A-Za-z]/g, '').replace(/^./, (c) => c.toUpperCase());
    const it = items[sys][slug] || items.pf2e[slug];
    const raw = byEnd('TraitDescription' + pascal);
    const descEn = raw ? clean(raw) : (it && it.descricaoEn) || '';
    const own = ptOwn[slug];
    const itPt = it && it.descricaoPtBr && it.descricaoEn && clean(it.descricaoEn) === descEn ? it.descricaoPtBr : null;
    let textEn = descEn;
    if (slug === 'summon') {
      textEn += '\nRank 1: level -1 · Rank 2: level 1 · Rank 3: level 2 · Rank 4: level 3 · Rank 5: level 5 · Rank 6: level 7 · Rank 7: level 9 · Rank 8: level 11 · Rank 9: level 13 · Rank 10: level 15.';
    }
    if (slug === 'metamagic') textEn = 'Legacy name of spellshape (before the Remaster). Metamagic actions tweak your spells and must be used directly before Casting the Spell you want to alter.';
    if (slug === 'negative') textEn = 'Legacy name of void (before the Remaster): negative effects harm the living and heal the undead.';
    if (slug === 'positive') textEn = 'Legacy name of vitality (before the Remaster): positive effects heal the living and harm the undead.';
    const namePt = (own && own[0]) || (it && it.nomePtBr) || t;
    const textPt = (own && own[1]) || itPt;
    if (!textPt) console.log('sem PT:', sys, slug);
    out[sys][slug] = { name: { en: byEnd('Trait' + pascal) || t, pt: namePt }, text: { en: textEn, pt: textPt || textEn } };
  }
  console.log(sys, Object.keys(out[sys]).length, 'traços');
}
fs.writeFileSync(path.join(root, 'games/_shared/spell_traits.json'), JSON.stringify(out, null, 1) + '\n');
