// Gera games/_shared/companions.json: companheiros animais (PF2e e SF2e) e
// chassis de companheiro robô (drone do Mecânico, SF2e Tech Core), a partir
// da busca pública do Archives of Nethys (licença ORC).
//
// Uso: node tool/gen_companions.js
const fs = require('fs');
const path = require('path');

const API = 'https://elasticsearch.aonprd.com';

async function fetchAll(index, category) {
  const r = await fetch(`${API}/${index}/_search`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ size: 500, query: { term: { category } } }),
  });
  if (!r.ok) throw new Error(`${index}/${category}: HTTP ${r.status}`);
  return (await r.json()).hits.hits.map((h) => h._source);
}

const slug = (s) => s.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_|_$/g, '');
const between = (text, a, b) => {
  const i = text.indexOf(a);
  if (i < 0) return '';
  const rest = text.slice(i + a.length);
  const j = b.map((x) => rest.indexOf(x)).filter((x) => x >= 0);
  return (j.length ? rest.slice(0, Math.min(...j)) : rest).trim();
};

function parse(s, system) {
  const text = (s.text || '').replace(/\s+/g, ' ');
  const attacks = [];
  const re = /(Melee|Ranged) Single Action (.+?)\s*(?:\(([^)]*)\))?,? Damage (\d+d\d+) ([a-z]+(?: or [a-z]+)?)/g;
  let m;
  while ((m = re.exec(text))) {
    attacks.push({ name: m[2].trim(), kind: m[1].toLowerCase(), traits: (m[3] || '').trim(), die: m[4], type: m[5] });
  }
  const robot = s.type === 'Robot Companion';
  const sizes = (s.size || []).filter((x) => /tiny|small|medium|large|huge/i.test(x));
  const speed = {};
  for (const [k, v] of Object.entries(s.speed || {})) if (k !== 'max') speed[k] = v;
  return {
    id: `${system}_${slug(s.name)}`,
    name: s.name,
    system,
    kind: robot ? 'robot' : 'animal',
    rarity: s.rarity || 'common',
    size: sizes[0] || 'Medium',
    attrs: { str: s.strength ?? 0, dex: s.dexterity ?? 0, con: s.constitution ?? 0, int: s.intelligence ?? -4, wis: s.wisdom ?? 0, cha: s.charisma ?? 0 },
    hp: s.hp ?? 6,
    speed: Object.keys(speed).length ? speed : { land: 25 },
    senses: s.sense || '',
    skill: (s.skill || [])[0] || '',
    attacks,
    summary: s.summary || '',
    support: between(text, 'Support Benefit ', ['Advanced Maneuver', 'Special ']),
    maneuver: between(text, 'Advanced Maneuver ', ['\u0000']).replace(/^(.+?) (?:Advanced Maneuver|Action) \1 /, '$1: ').replace(/Source [^.]*? pg\. \d+ /, ''),
    mount: !!s.mount,
    source: s.primary_source_raw || '',
  };
}

(async () => {
  const pf = await fetchAll('aon', 'animal-companion');
  const sf = await fetchAll('aonsf', 'companion');
  const out = [];
  for (const [list, system] of [[pf, 'pf2e'], [sf, 'sf2e']]) {
    // Mesmo nome em livros diferentes: fica o mais novo (remaster).
    const byName = new Map();
    for (const s of list) {
      if (s.type && !/Companion/.test(s.type)) continue;
      const old = byName.get(s.name);
      if (!old || `${s.release_date}` > `${old.release_date}`) byName.set(s.name, s);
    }
    for (const s of byName.values()) {
      const c = parse(s, system);
      if (c.attacks.length) out.push(c);
    }
  }
  out.sort((a, b) => a.system.localeCompare(b.system) || a.kind.localeCompare(b.kind) || a.name.localeCompare(b.name));
  const file = path.join(__dirname, '..', 'games', '_shared', 'companions.json');
  fs.writeFileSync(file, JSON.stringify({ source: 'Archives of Nethys (ORC)', companions: out }) + '\n');
  const count = (f) => out.filter(f).length;
  console.log(`${out.length} companheiros: pf2e ${count((c) => c.system === 'pf2e')}, sf2e animais ${count((c) => c.system === 'sf2e' && c.kind === 'animal')}, robôs ${count((c) => c.kind === 'robot')}`);
})();
