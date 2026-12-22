// Armas dos catálogos que não tinham base no system.json (armas de fogo,
// armas exóticas, bombas e granadas) e armas "gear" sem dano.
//
// Uso (na raiz do projeto): node tools/items_import/weapon_bases.js
// Idempotente: rodar de novo não duplica nada.
//
// 1. system.json > weapons.items ganha a base que falta, montada pelo
//    sistemaOriginal do Foundry (categoria, grupo, dano, alcance em metros,
//    recarga, mãos, traços). Bombas (PF2e) e granadas (SF2e) ganham uma base
//    genérica com `perItem: true`: o dano vem de cada item.
// 2. _items.json: arma com tipo "weapon" e kind "gear" vira kind "weapon"
//    com o dano; toda arma ganha `damageType` (nome completo).
// 3. translations/pt.json: nome da base nova copiado do nome do item.
const fs = require('fs');
const path = require('path');

const root = process.cwd();
const FT = 0.3; // pés → metros (como as bases existentes: 110 pés = 33 m)

function load(f) {
  return JSON.parse(fs.readFileSync(path.join(root, f), 'utf8'));
}
function saveCompact(f, data) {
  fs.writeFileSync(path.join(root, f), JSON.stringify(data));
}

const snake = (s) => String(s).replace(/-/g, '_');
const title = (slug) => String(slug).split(/[-_]/).map((w) => w[0].toUpperCase() + w.slice(1)).join(' ');

/** Traços do Foundry → formato das bases (sem o valor; fatal/duas mãos à parte). */
function mapTraits(list, rarity) {
  const traits = [];
  const extra = {};
  for (const t of list || []) {
    const m = /^(.+?)-(d\d+|\d+)$/.exec(t);
    const name = snake(m ? m[1] : t);
    if (name === 'two_hand' && m) extra.twoHand = `1${m[2]}`;
    if (name === 'fatal' && m) extra.fatal = `1${m[2]}`;
    if (name === 'fatal_aim' && m) extra.fatal = `1${m[2]}`;
    if (!traits.includes(name)) traits.push(name);
  }
  if (rarity && rarity !== 'common' && !traits.includes(rarity)) traits.push(rarity);
  return { traits, extra };
}

function hands(usage) {
  const u = String(usage || '');
  if (u.includes('two')) return '2';
  if (u.includes('one-plus')) return '1+';
  return '1';
}

function baseFrom(id, item, so) {
  const dmg = so.damage || {};
  const { traits, extra } = mapTraits(so.traits && so.traits.value, so.traits && so.traits.rarity);
  const ranged = so.range != null && Number(so.range) > 0 && !traits.includes('thrown');
  const thrownRange = traits.find((t) => t === 'thrown') && (so.traits.value || []).find((t) => /^thrown-\d+$/.test(t));
  const base = {
    id,
    name: item.id === id ? item.name : title(so.baseItem || id),
    category: so.category || 'martial',
    group: so.group || null,
    ranged: ranged || false,
    damage: dmg.dice && dmg.die ? `${dmg.dice}${dmg.die}` : '1d4',
    damageType: dmg.damageType || 'bludgeoning',
    traits,
    ...extra,
  };
  const range = so.range != null ? Number(so.range) : thrownRange ? Number(thrownRange.split('-')[1]) : null;
  if (range) base.range = Math.round(range * FT * 10) / 10;
  const reload = so.reload && so.reload.value;
  if (reload != null && reload !== '' && reload !== '-' && !Number.isNaN(Number(reload))) base.reload = Number(reload);
  base.hands = hands(so.usage && so.usage.value);
  if (!base.group) delete base.group;
  return base;
}

function run(sys) {
  const sysFile = `games/${sys}/system.json`;
  const itemsFile = `games/${sys}/_items.json`;
  const detailFile = `games/${sys}/_items_detail.json`;
  const ptFile = `games/${sys}/translations/pt.json`;
  const system = load(sysFile);
  const items = load(itemsFile);
  const detail = load(detailFile).items;
  const pt = fs.existsSync(path.join(root, ptFile)) ? load(ptFile) : null;
  const bases = system.weapons.items;
  const have = new Set(bases.map((b) => b.id));
  const so = (i) => (detail[i.uuid] || {}).sistemaOriginal || null;
  const added = [];
  let fixedKind = 0;
  let typed = 0;

  // Bases genéricas: o dano vem do item.
  const generic = sys === 'pf2e'
    ? { id: 'alchemical_bomb', name: 'Alchemical Bomb', category: 'martial', group: 'bomb', ranged: true, damage: '1d6', damageType: 'fire', traits: ['splash'], range: 6, hands: '1', perItem: true }
    : { id: 'grenade', name: 'Grenade', category: 'simple', group: 'bomb', ranged: true, damage: '1d8', damageType: 'piercing', traits: ['splash'], range: 6, hands: '1', perItem: true };

  for (const i of items.items) {
    if (i.tipo !== 'weapon' && i.kind !== 'weapon') continue;
    const o = so(i);
    // Arma sem dano marcada como "gear": vira arma com o dano do Foundry.
    if (i.kind === 'gear' && i.tipo === 'weapon' && o && o.damage && o.damage.dice) {
      i.kind = 'weapon';
      i.damage = `${o.damage.dice}${o.damage.die}`;
      if (!i.baseId && o.baseItem) i.baseId = snake(o.baseItem);
      fixedKind++;
    }
    // Bomba/granada marcada como consumível: é arma (ataque que gasta o item).
    if (i.kind === 'consumable' && i.tipo === 'weapon' && o && o.damage && o.damage.dice) {
      i.kind = 'weapon';
      i.damage = `${o.damage.dice}${o.damage.die}`;
      if (!(i.traitIds || []).includes('consumable')) i.traitIds = [...(i.traitIds || []), 'consumable'];
      fixedKind++;
    }
    if (o && o.damage && o.damage.damageType && i.damageType !== o.damage.damageType) {
      i.damageType = o.damage.damageType;
      typed++;
    }
    if (i.kind !== 'weapon' && !(i.kind === 'consumable' && o && o.damage && o.damage.dice)) continue;
    // Base de cada arma: a do Foundry, a do próprio item ou a genérica.
    const isBomb = (o && o.group === 'bomb') || i.baseId === generic.id;
    if (isBomb) {
      if (!have.has(generic.id)) {
        bases.push(generic);
        have.add(generic.id);
        added.push(generic.id);
      }
      i.baseId = generic.id;
      continue;
    }
    if (!i.baseId && o && o.damage && o.damage.dice) i.baseId = o.baseItem ? snake(o.baseItem) : i.id;
    const id = i.baseId;
    if (!id || have.has(id) || !o) continue;
    // Fonte da base: o item mundano com o mesmo id, senão o de menor nível.
    const src = items.items.find((x) => x.id === id) ||
      items.items.filter((x) => x.baseId === id && so(x)).sort((a, b) => (a.level || 0) - (b.level || 0))[0] || i;
    const srcSo = so(src) || o;
    if (!srcSo.damage || !srcSo.damage.dice) continue;
    bases.push(baseFrom(id, src, srcSo));
    have.add(id);
    added.push(id);
    if (pt) {
      const name = pt.items && pt.items[`items/${src.id}/name`];
      const key = `weapons/items/${id}/name`;
      pt.system = pt.system || {};
      if (name && src.id === id && pt.system[key] == null) pt.system[key] = name;
    }
  }
  saveCompact(sysFile, system);
  saveCompact(itemsFile, items);
  if (pt) fs.writeFileSync(path.join(root, ptFile), JSON.stringify(pt));
  console.log(`${sys}: +${added.length} bases, ${fixedKind} armas "gear" corrigidas, ${typed} tipos de dano`);
  return added;
}

for (const s of ['pf2e', 'sf2e']) run(s);
