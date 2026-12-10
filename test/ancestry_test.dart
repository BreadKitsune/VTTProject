import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/ability_actions.dart';
import 'package:hub_augusto_vtt/core/settings.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/ancestry_panel.dart';
import 'package:hub_augusto_vtt/ui/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'game_data.dart';

RulesEngine pf2e() => RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));

Character dwarf(RulesEngine e, {String heritage = 'anao_da_rocha', int level = 1}) =>
    Character(id: 'd', name: 'Durin', ancestryId: 'anao', level: level)..heritageId = heritage;

Character animal(RulesEngine e, {String heritage = 'animal_corredor', String size = 'medium', String attack = 'garra', int level = 1}) {
  final c = Character(id: 'a', name: 'Bicho', ancestryId: 'animal_desperto', level: level)..heritageId = heritage;
  c.choices['ancestry:animal_desperto/size'] = [size];
  c.choices['ancestry:animal_desperto/ataque_natural_animal_desperto'] = [attack];
  return c;
}

void addFeat(RulesEngine e, Character c, String id, [Map<String, List<String>>? choices]) {
  c.feats.add({'id': id, 'name': e.featDef(id)!['name'], 'type': 'ancestry', 'level': c.level, 'choices': ?choices});
  e.syncGrants(c);
}

void removeFeat(RulesEngine e, Character c, String id) {
  c.feats.removeWhere((f) => f['id'] == id);
  e.syncGrants(c);
}

int countItem(Character c, String baseId) => c.inventory.where((i) => i['baseId'] == baseId).length;

void main() {
  final e = pf2e();

  test('carrega as duas ancestralidades estruturadas, sem o anão antigo', () {
    final ids = e.ancestries.map((a) => a['id']).toList();
    expect(ids.where((x) => x == 'anao'), hasLength(1));
    expect(ids, contains('animal_desperto'));
    expect(ids, isNot(contains('dwarf')));
    expect(e.isStructuredAncestry(e.ancestryOf(dwarf(e))), isTrue);
    // Catálogo consolidado: os 31 da planilha (IDs mantidos) + 17 que ela não tinha.
    expect(e.ancestryFeatDefs.where((f) => f['ancestryId'] == 'anao'), hasLength(48));
    expect(e.ancestryFeatDefs.where((f) => f['ancestryId'] == 'animal_desperto'), hasLength(25));
    // ID antigo continua achando a ancestralidade (alias).
    expect(e.ancestryOf(Character(id: 'x', name: 'x', ancestryId: 'dwarf'))?['id'], 'anao');
  });

  test('migra fichas antigas (dwarf / rock_dwarf / talento antigo)', () {
    final c = Character(id: 'x', name: 'x', ancestryId: 'dwarf')..heritageId = 'rock_dwarf';
    c.feats.add({'id': 'dwarven_lore', 'name': 'Dwarven Lore'});
    expect(e.migrateAncestryIds(c), isTrue);
    expect(c.ancestryId, 'anao');
    expect(c.heritageId, 'anao_da_rocha');
    expect(c.feats.first['id'], 'saber_anao');
    expect(e.migrateAncestryIds(c), isFalse);
  });

  test('anão: PV, deslocamento, visão no escuro e Adaga de Clã uma vez só', () {
    final c = dwarf(e);
    final v = e.variables(c);
    expect(v['ancestry.hp'], 10);
    expect(e.speedsOf(c)['land'], 6);
    expect(e.hasSense(c, 'darkvision'), isTrue);
    e.syncGrants(c);
    e.syncGrants(c);
    expect(countItem(c, 'clan_dagger'), 1);
    // Recarregar a ficha não concede de novo.
    final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    e.syncGrants(back);
    expect(countItem(back, 'clan_dagger'), 1);
  });

  test('Pistola de Clã substitui a Adaga de Clã e remover desfaz', () {
    final c = dwarf(e);
    e.syncGrants(c);
    addFeat(e, c, 'pistola_de_cla');
    expect(countItem(c, 'clan_dagger'), 0);
    expect(countItem(c, 'clan_pistol'), 1);
    e.syncGrants(c);
    expect(countItem(c, 'clan_pistol'), 1);
    final pistol = e.weaponBase('clan_pistol')!;
    expect(e.weaponTrainingRank(c, pistol), 1);
    removeFeat(e, c, 'pistola_de_cla');
    expect(countItem(c, 'clan_pistol'), 0);
    expect(countItem(c, 'clan_dagger'), 1);
  });

  test('resistência da herança cresce com o nível', () {
    final c = dwarf(e, heritage: 'anao_da_forja');
    expect(e.resistancesOf(c)['fire'], 1);
    c.level = 6;
    expect(e.resistancesOf(c)['fire'], 3);
    // Troca de herança: a resistência some.
    c.heritageId = 'anao_da_rocha';
    expect(e.resistancesOf(c), isEmpty);
  });

  test('Saber Anão: perícias, substituta quando já treinado e remoção', () {
    final c = dwarf(e);
    c.skillRanks['crafting'] = 1; // já treinado
    addFeat(e, c, 'saber_anao');
    expect(c.skillRanks['religion'], 1);
    final pending = e.pendingChoices(c).where((ch) => ch.source.kind == 'fallback').toList();
    expect(pending, hasLength(1));
    e.chooseFallbackSkill(c, pending.first.source.id, 'athletics');
    expect(c.skillRanks['athletics'], 1);
    expect(e.ownedFeatIds(c), contains('additional_lore'));
    expect(e.loresOf(c), isNotEmpty);
    removeFeat(e, c, 'saber_anao');
    expect(c.skillRanks['religion'], isNull);
    expect(c.skillRanks['athletics'], isNull);
    expect(c.skillRanks['crafting'], 1); // o que já era dele fica
    expect(c.grantLedger.keys.where((k) => k.startsWith('skill:')), isEmpty);
  });

  test('Educação de Dongun: Conhecimento único, grau sobe com o nível', () {
    final c = dwarf(e);
    addFeat(e, c, 'educacao_de_dongun', {'lores': ['engineering_lore', 'explosives_lore']});
    expect(e.loresOf(c), hasLength(1), reason: 'um Conhecimento só (decisão do José)');
    expect(c.skillRanks['lore'], 1);
    c.level = 7;
    e.syncGrants(c);
    expect(e.loresOf(c).first['rank'], 3);
    expect(c.skillRanks['lore'], 3);
    removeFeat(e, c, 'educacao_de_dongun');
    expect(c.skillRanks['lore'], isNull);
  });

  test('familiaridade muda só a categoria da proficiência', () {
    final c = dwarf(e);
    addFeat(e, c, 'familiaridade_com_armas_anas');
    final axe = e.weaponBase('battle_axe')!;
    expect(axe['category'], 'martial');
    expect(e.proficiencyCategory(c, axe), 'simple');
    expect(e.weaponBase('battle_axe')!['category'], 'martial');
    expect(e.critSpecialization(c, axe), isFalse);
    c.level = 5;
    expect(e.critSpecialization(c, axe), isTrue);
  });

  test('Robustez da Montanha: PV extra e CD de recuperação com/sem Robustez', () {
    final c = dwarf(e, level: 9);
    final before = e.maxHp(c);
    addFeat(e, c, 'robustez_da_montanha');
    expect(e.maxHp(c), before + 9);
    expect(e.recoveryDcBase(c), 9);
    c.feats.add({'id': 'toughness', 'name': 'Toughness'});
    expect(e.recoveryDcBase(c), 6);
    e.addCondition(c, 'dying', value: 2);
    expect(e.recoveryDc(c), 8);
  });

  test('Bravura Anã: amedrontado cai 2 no fim do turno', () {
    final c = dwarf(e);
    e.addCondition(c, 'frightened', value: 3);
    e.endTurn(c);
    expect(c.condition('frightened')?.value, 2);
    addFeat(e, c, 'bravura_ana');
    e.endTurn(c);
    expect(c.condition('frightened'), isNull);
  });

  test('pré-requisitos: talento, sentido, perícia, divindade (mestre) e repetição', () {
    final c = dwarf(e, level: 17);
    expect(e.canTakeFeat(c, e.featDef('rolamento_de_pedregulho')!, 17).ok, isFalse);
    addFeat(e, c, 'corredor_das_rochas');
    expect(e.canTakeFeat(c, e.featDef('rolamento_de_pedregulho')!, 17).ok, isTrue);
    expect(e.canTakeFeat(c, e.featDef('desafiar_a_escuridao')!, 17).ok, isTrue);
    expect(e.canTakeFeat(c, e.featDef('reforco_anao')!, 17).ok, isFalse);
    c.skillRanks['crafting'] = 2;
    expect(e.canTakeFeat(c, e.featDef('reforco_anao')!, 17).ok, isTrue);
    final blessed = e.canTakeFeat(c, e.featDef('disparo_abencoado_pela_forja')!, 17);
    expect(blessed.ok && blessed.needsGm, isTrue);
    expect(e.canTakeFeat(c, e.featDef('corredor_das_rochas')!, 17).ok, isFalse); // já tem
    expect(e.canTakeFeat(c, e.featDef('marcha_pelas_minas')!, 5).ok, isFalse); // nível
  });

  test('Caminhante das Pedras: magia inata pelo sistema de magias, 1/dia', () {
    final c = dwarf(e, level: 9);
    addFeat(e, c, 'caminhante_das_pedras');
    final sp = e.innateSpellsOf(c);
    expect(sp, hasLength(1));
    expect(sp.first['id'], 'one_with_stone');
    expect(e.innateUsesLeft(c, sp.first), 1);
    c.slotsUsed['${sp.first['innateKey']}'] = 1;
    expect(e.innateUsesLeft(c, sp.first), 0);
    // Nota condicional só com Olho de Pedreiro.
    expect(e.grantNotes(c).where((n) => n.$1.id == 'caminhante_das_pedras'), isEmpty);
    addFeat(e, c, 'olho_de_pedreiro');
    expect(e.grantNotes(c).where((n) => n.$1.id == 'caminhante_das_pedras'), hasLength(1));
  });

  test('animal desperto: PV pelo tamanho e deslocamentos da herança', () {
    final c = animal(e, size: 'large');
    expect(e.variables(c)['ancestry.hp'], 10);
    expect(e.sizeOf(c), 'large');
    expect(e.speedsOf(c), {'land': 9});
    c.choices['ancestry:animal_desperto/size'] = ['tiny'];
    expect(e.variables(c)['ancestry.hp'], 6);
    c.heritageId = 'animal_escalador';
    expect(e.speedsOf(c), {'land': 6, 'climb': 6});
    expect(e.variables(c)['ancestry.speed'], 6);
  });

  test('nadador: variantes exclusivas e terrestre só com confirmação', () {
    final c = animal(e, heritage: 'animal_nadador');
    expect(e.speedsOf(c)['land'], isNull);
    expect(e.variables(c)['ancestry.speed'], 0);
    expect(e.pendingChoices(c).map((ch) => ch.group), contains('variant'));
    c.choices['heritage:animal_nadador/variant'] = ['aquatico'];
    expect(e.speedsOf(c), {'swim': 9});
    expect(e.creatureTraitsOf(c), contains('aquatic'));
    c.choices['heritage:animal_nadador/variant'] = ['habitante_das_aguas'];
    expect(e.speedsOf(c), {'swim': 6});
    expect(e.creatureTraitsOf(c), isNot(contains('aquatic')));
    final conf = e.confirmableGrants(c).single;
    c.choices['confirm:${conf.$2['_key']}'] = ['yes'];
    expect(e.speedsOf(c), {'swim': 6, 'land': 6});
  });

  test('ataque natural substitui o punho; Dentes e Garras soma um segundo distinto', () {
    final c = animal(e);
    expect(e.unarmedAttacks(c)!.map((w) => w['id']), ['garra']);
    expect(e.weaponBase('garra'), isNotNull);
    addFeat(e, c, 'dentes_e_garras');
    final ch = e.pendingChoices(c).firstWhere((x) => x.source.id == 'dentes_e_garras');
    expect(ch.options.map((o) => o['id']), isNot(contains('garra')));
    e.setChoice(c, ch.source, ch.group, ['mandibulas']);
    expect(e.unarmedAttacks(c)!.map((w) => w['id']), ['garra', 'mandibulas']);
    // Sem ancestralidade estruturada: punho padrão.
    expect(e.unarmedAttacks(Character(id: 'h', name: 'h', ancestryId: 'human')), isNull);
  });

  test('cadeia de voo: Alçar Voo 4,5 m → Asas Fortes 7,5 m → Voo Pleno permanente', () {
    final c = animal(e, heritage: 'animal_voador', level: 9);
    expect(e.canTakeFeat(c, e.featDef('alcar_voo')!, 9).ok, isTrue);
    addFeat(e, c, 'alcar_voo');
    GrantedAction flight() => e.actionsOf(c).firstWhere((g) => g.actionId == 'alcar_voo');
    expect((flight().action['move'] as Map)['speed'], 4.5);
    expect(e.speedsOf(c)['fly'], isNull);
    addFeat(e, c, 'asas_fortes');
    expect((flight().action['move'] as Map)['speed'], 7.5);
    addFeat(e, c, 'voo_pleno');
    expect(e.speedsOf(c)['fly'], 7.5);
    expect(e.ignoresFallDamage(c), isTrue);
    // Outra herança não pode pegar Alçar Voo.
    expect(e.canTakeFeat(animal(e), e.featDef('alcar_voo')!, 9).ok, isFalse);
  });

  test('Sentidos Naturais: repetível, sentido diferente em cada cópia', () {
    final c = animal(e);
    addFeat(e, c, 'sentidos_naturais', {'sentido': ['darkvision']});
    expect(e.hasSense(c, 'darkvision'), isTrue);
    expect(e.canTakeFeat(c, e.featDef('sentidos_naturais')!, 1).ok, isTrue);
    addFeat(e, c, 'sentidos_naturais');
    final ch = e.pendingChoices(c).firstWhere((x) => x.source.id == 'sentidos_naturais');
    expect(ch.options.map((o) => o['id']), isNot(contains('darkvision')));
    e.setChoice(c, ch.source, ch.group, ['scent']);
    expect(e.hasSense(c, 'scent'), isTrue);
    expect(e.sensesOf(c).firstWhere((s) => s['sense'] == 'scent')['range'], 9);
  });

  test('pré-requisitos compostos (all / any / not) e fora do escopo', () {
    final swim = animal(e, heritage: 'animal_nadador')..choices['heritage:animal_nadador/variant'] = ['aquatico'];
    expect(e.canTakeFeat(swim, e.featDef('pernas_terrestres')!, 1).ok, isTrue);
    expect(e.canTakeFeat(animal(e), e.featDef('pernas_terrestres')!, 1).ok, isFalse);
    expect(e.canTakeFeat(animal(e), e.featDef('pernas_maritimas')!, 1).ok, isTrue);
    expect(e.canTakeFeat(swim, e.featDef('pernas_maritimas')!, 1).ok, isFalse);
    expect(e.canTakeFeat(animal(e, heritage: 'animal_corredor', level: 13), e.featDef('escavador')!, 13).ok, isTrue);
    expect(e.canTakeFeat(animal(e, heritage: 'animal_voador', level: 13), e.featDef('escavador')!, 13).ok, isFalse);
    final late = e.canTakeFeat(animal(e, level: 5), e.featDef('despertar_tardio')!, 5);
    expect(late.ok, isFalse);
    expect(late.outOfScope, isTrue);
    expect(e.canTakeFeat(animal(e, size: 'tiny', level: 5), e.featDef('corra')!, 5).ok, isTrue);
    expect(e.canTakeFeat(animal(e, size: 'small', level: 5), e.featDef('corra')!, 5).ok, isFalse);
  });

  test('raridade: o animal desperto é restrito (mestre libera)', () {
    expect(e.restricted(e.ancestryOf(animal(e))!), isTrue);
    expect(e.restricted(e.ancestryOf(dwarf(e))!), isFalse);
  });

  test('persistência: escolhas, talentos com escolhas e ledger voltam do JSON', () {
    final c = animal(e, heritage: 'animal_nadador')..choices['heritage:animal_nadador/variant'] = ['aquatico'];
    addFeat(e, c, 'sentidos_naturais', {'sentido': ['tremorsense']});
    addFeat(e, c, 'fascinio_pela_sociedade');
    final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(back.choices, c.choices);
    expect(back.grantLedger.keys, c.grantLedger.keys);
    expect(e.hasSense(back, 'tremorsense'), isTrue);
    expect(e.speedsOf(back), {'swim': 9});
    expect(back.skillRanks['society'], 1);
    e.syncGrants(back);
    expect(back.skillRanks['society'], 1);
    removeFeat(e, back, 'fascinio_pela_sociedade');
    expect(back.skillRanks['society'], isNull);
  });

  test('ações: frequência por rodada zera no turno; Muralha de Pedra aplica e expira', () {
    final c = animal(e, heritage: 'animal_voador');
    addFeat(e, c, 'alcar_voo');
    final g = e.actionsOf(c).firstWhere((g) => g.actionId == 'alcar_voo');
    expect(e.frequencyLeft(c, g.action, g.key), 1);
    e.useFrequency(c, g.action, g.key);
    expect(e.frequencyLeft(c, g.action, g.key), 0);
    c.actionsUsed.clear(); // começo do turno
    expect(e.frequencyLeft(c, g.action, g.key), 1);

    final d = dwarf(e, level: 17);
    d.activeEffects.add({'id': 'x', 'name': 'Stonewall', 'abilityId': 'k', 'effects': <String, dynamic>{}, 'condition': 'petrified', 'until': 'endOfTurn'});
    e.addCondition(d, 'petrified');
    expect(d.condition('petrified'), isNotNull);
    e.expireEffects(d, 'endOfTurn');
    expect(d.condition('petrified'), isNull);
  });

  testWidgets('painel da ancestralidade: escolhe tamanho e mostra o resumo', (tester) async {
    SharedPreferences.setMockInitialValues({'language': 'pt'});
    final settings = await AppSettings.load();
    final c = Character(id: 'a', name: 'Bicho', ancestryId: 'animal_desperto')..heritageId = 'animal_escalador';
    var changes = 0;
    await tester.pumpWidget(AppSettingsScope(
      settings: settings,
      child: MaterialApp(
        theme: buildHubTheme(),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => ListView(children: [
              AncestrySummary(engine: e, character: c),
              AncestryChoicesEditor(engine: e, character: c, onChanged: () => setState(() => changes++)),
            ]),
          ),
        ),
      ),
    ));
    expect(find.text('Escalada 6 m'), findsOneWidget);
    await tester.tap(find.text('Grande'));
    await tester.pump();
    expect(changes, 1);
    expect(e.sizeOf(c), 'large');
    expect(find.text('Tamanho: Grande'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
