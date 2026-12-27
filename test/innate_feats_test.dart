import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

/// Talentos que dão magias inatas pelo texto viram magias conjuráveis
/// (José, 27/12): Truque Ancestral, Magia Ancestral e os talentos com magia fixa.
void main() {
  final sf = RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json'), source: GameSource.bundled, origin: 'sf2e'));
  final pf = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));

  Character withFeat(RulesEngine e, String ancestry, String feat, {int level = 1}) {
    final c = Character(id: 'c', name: 'C', ancestryId: ancestry, level: level);
    c.feats.add({'id': feat, 'name': e.featDef(feat)!['name'], 'type': 'ancestry', 'level': level});
    return c;
  }

  GrantChoice innateChoice(RulesEngine e, Character c) => e.grantChoices(c).firstWhere((ch) => ch.def['from'] == 'spells');

  test('SF2e Truque Ancestral: lista da ancestralidade, à vontade e conjurável', () {
    final dwarf = withFeat(sf, 'dwarf', 'ancestral_cantrip');
    final ch = innateChoice(sf, dwarf);
    expect(ch.options.map((o) => o['id']).toSet(), {'seek_the_stars', 'shield'});
    expect(sf.innateSpellsOf(dwarf), isEmpty);
    sf.setChoice(dwarf, ch.source, ch.group, ['shield']);
    final sp = sf.innateSpellsOf(dwarf).single;
    expect(sp['id'], 'shield');
    expect(sp['atWill'], isTrue);
    expect(sp['tradition'], 'primal');
    // "Qualquer truque primal": a lista toda da tradição.
    final elf = withFeat(sf, 'elf', 'ancestral_cantrip');
    final opts = innateChoice(sf, elf).options;
    expect(opts.length, greaterThan(10));
    expect(opts.every((o) => sf.isCantrip(sf.spellById(o['id'])!)), isTrue);
  });

  test('SF2e Magia Ancestral: grau pelo nível em que o talento foi pego', () {
    final c = withFeat(sf, 'android', 'ancestral_magic');
    expect(innateChoice(sf, c).options.map((o) => o['id']).toList(), ['alarm']);
    final high = withFeat(sf, 'android', 'ancestral_magic', level: 9);
    final ch = innateChoice(sf, high);
    expect(ch.options.length, 3); // 1º, 2º e 3º graus
    sf.setChoice(high, ch.source, ch.group, ['${ch.options.last['id']}']);
    final sp = sf.innateSpellsOf(high).single;
    expect(sp['innateRank'], 3);
    expect(sp['uses'], 1);
  });

  test('PF2e: talento com magias fixas no texto concede as duas', () {
    final id = pf.ancestryFeatDefs.firstWhere((f) => f['id'] == 'arcane_camouflage')['ancestryId'];
    final c = withFeat(pf, '$id', 'arcane_camouflage', level: 9);
    final ids = pf.innateSpellsOf(c).map((s) => s['id']).toSet();
    expect(ids, containsAll(['blur', 'invisibility']));
    expect(pf.innateSpellsOf(c).every((s) => s['uses'] == 1 && s['innateRank'] == 2), isTrue);
  });

  test('PF2e: "escolha um truque arcano" vira escolha na tradição', () {
    final id = pf.ancestryFeatDefs.firstWhere((f) => f['id'] == 'studious_magic')['ancestryId'];
    final c = withFeat(pf, '$id', 'studious_magic');
    final ch = innateChoice(pf, c);
    expect(ch.options, isNotEmpty);
    expect(ch.options.every((o) => (pf.spellById(o['id'])!['traditions'] as List).contains('arcane')), isTrue);
  });

  test('CD e ataque de magia inata: Carisma e no mínimo treinado (não conjurador)', () {
    final c = withFeat(sf, 'dwarf', 'ancestral_cantrip', level: 3);

    final atk = sf.innateSpellAttack(c);
    expect(atk, sf.profFor(c, 1) + sf.modifier(c, 'cha'));
    expect(sf.innateSpellDc(c), 10 + atk);
  });
}
