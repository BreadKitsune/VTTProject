// Magias de efeito simples sem dano no VTT (José, 31/12): completa o campo
// damage a partir do texto e marca como básica a salvaguarda cujo texto diz
// "basic". Rode de novo sem medo: só mexe no que falta.
const fs = require('fs');
const add = {
  pf2e: {
    electric_arc: { dice: '2d4', type: 'electricity' },
    daze: { dice: '1d6', type: 'mental' },
    divine_lance: { dice: '2d4', type: 'spirit' },
    gale_blast: { dice: '1d6', type: 'bludgeoning' },
    gouging_claw: { dice: '2d6', type: 'slashing' },
    focus_hurtling_stone: { dice: '2d6', type: 'bludgeoning' },
  },
  sf2e: {},
};
const basicFix = { pf2e: ['daze', 'gale_blast'], sf2e: [] };
for (const sys of ['pf2e', 'sf2e']) {
  const f = `games/${sys}/_actions.json`;
  const j = JSON.parse(fs.readFileSync(f, 'utf8'));
  const txt = JSON.parse(fs.readFileSync(`games/_shared/spell_text_${sys}.json`, 'utf8'));
  let n = 0, b = 0;
  for (const s of j.spells) {
    if (!s.damage && add[sys][s.id]) { s.damage = add[sys][s.id]; n++; }
    const basicText = /basic (Reflex|Will|Fortitude)|\|basic/i.test(txt[s.id] || '');
    if (s.save && typeof s.save === 'object' && s.save.basic === false && s.damage && (basicText || basicFix[sys].includes(s.id))) { s.save.basic = true; b++; }
  }
  fs.writeFileSync(f, JSON.stringify(j));
  console.log(sys, 'dano', n, 'básica', b);
}
