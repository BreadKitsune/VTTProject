import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/foundry_catalog.dart';
import 'package:hub_augusto_vtt/games/foundry_text.dart';
import 'package:hub_augusto_vtt/games/game_repository.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/catalog_build.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

RulesEngine sf2e({String? lang = 'pt'}) =>
    RulesEngine(GameSystem.fromJson(gameJson('sf2e', 'system.json', lang: lang), source: GameSource.bundled, origin: 'sf2e'));

/// Android + Hacker + Technomancer do cenário 1.
Map<String, dynamic> androidHacker() => {
      'ancestry': 'android',
      'heritage': 'mod_fanatic_android',
      'ancBoosts': ['con'],
      'ancestryFeat': 'emotionless',
      'background': 'hacker',
      'bgBoosts': ['int', 'dex'],
      'classId': 'technomancer',
      'keyAttr': 'int',
      'free': ['int', 'dex', 'con', 'wis'],
      'choices': {
        'classAxis:programmingLanguage': ['viper'],
      },
    };

Map<String, int> mods(RulesEngine e, Map<String, dynamic> b) => e.buildAttributes(b).mods;

void main() {
  final e = sf2e();

  group('catálogo', () {
    test('carrega, deduplica e valida os três arquivos', () {
      final info = e.system.raw['catalogInfo'] as Map;
      final r = info['report'] as Map;
      expect((r['records'] as Map)['ancestries'], 60);
      expect((r['records'] as Map)['backgrounds'], 170);
      expect((r['records'] as Map)['classes'], 8);
      expect(r['duplicateDocuments'], greaterThan(0), reason: 'o mesmo documento aparece em vários arquivos');
      expect(r['conflictingDocuments'], isEmpty);
      expect(r['duplicateIds'], isEmpty);
      expect(r['ambiguousRefs'], isEmpty);
      expect(r['cycles'], isEmpty);
      expect(r['unknownRuleKeys'], isEmpty);
      expect(e.ancestries.where((a) => a['id'] == 'android'), hasLength(1));
      expect(e.system.listOf('backgrounds').map((b) => b['id']), containsAll(['hacker', 'escaped_experiment', 'raised_by_belief']));
    });

    test('identidade, fonte, tipo e pré-requisitos em cada registro', () {
      for (final a in e.ancestries.where((a) => a['catalog'] == true)) {
        expect(a['key'], startsWith('ancestries:'));
        expect('${a['source']}', isNotEmpty);
        for (final h in (a['heritages'] as List).cast<Map>()) {
          expect(h['key'], startsWith('heritages:'));
        }
      }
      for (final f in e.system.listOf('catalogFeats')) {
        expect(f['key'], contains(':'));
        expect(f.containsKey('category'), isTrue);
      }
      final hp = e.featDef('hardened_plates')!;
      // "trained in heavy armor" não é perícia: vira texto para o mestre.
      expect(jsonEncode(hp['prereqs']), contains('"text"'));
      expect(jsonEncode(hp['prereqs']), contains('hellforged_android'));
    });

    test('ações e traduções antigas preservadas por ID equivalente', () {
      final eEn = sf2e(lang: null);
      final anc = e.ancestries.firstWhere((a) => a['id'] == 'android');
      final her = (anc['heritages'] as List).cast<Map>().firstWhere((h) => h['id'] == 'artificial_scion_android');
      // Nome traduzido pelo mecanismo de tradução por ID.
      expect(her['name'], isA<Map>());
      expect(originalTextOf(her['name']), 'Artificial Scion Android');
      final tech = eEn.classById('technomancer')!;
      final overclock = (tech['features'] as List).cast<Map>().firstWhere((f) => f['id'] == 'overclock');
      expect(overclock['grantedActions'], isNotNull);
    });

    test('texto do Foundry legível (links, testes, dano, áreas, tabelas)', () {
      final t = foundryHtmlToText(
          '<p>Make a @Check[reflex|dc:20|basic] save, take @Damage[2d6[fire]] in a @Template[type:burst|distance:10]. See @UUID[Compendium.sf2e.feats.Item.Phreaker]{Phreaker} and [[/r 1d4 #rounds]]{1d4 rounds}.</p><table><tr><td>A</td><td>B</td></tr></table>');
      expect(t, contains('basic reflex DC 20'));
      expect(t, contains('2d6 fire'));
      expect(t, contains('3 m burst'));
      expect(t, contains('Phreaker'));
      expect(t, contains('1d4 rounds'));
      expect(t, contains('A | B'));
      expect(t, isNot(contains('@')));
    });

    test('regras: só concessão real altera a ficha', () {
      // Korasha: PV ancestral por ActiveEffectLike; +1 em Atletismo para
      // Empurrar/Derrubar é situacional (nota manual, não bônus fixo).
      final ko = (e.ancestries.firstWhere((a) => a['id'] == 'lashunta')['heritages'] as List).cast<Map>().firstWhere((h) => h['id'] == 'korasha_lashunta');
      expect((ko['grants'] as List).any((g) => g['type'] == 'ancestryHp' && g['value'] == 8), isTrue);
      expect((ko['manual'] as List).any((m) => '${m['text']}'.contains('athletics')), isTrue);
    });

    test('progressão da classe: descrição verificada preenche o campo vazio', () {
      final inc = proficiencyIncreases(
          '<p><strong>Mystic</strong> Your proficiency rank for Reflex saves increases to expert.</p><hr /><p><strong>Soldier, Technomancer</strong> You have a knack. Your proficiency rank for Reflex saves increases to expert.</p>',
          'Technomancer');
      expect(inc, [{'type': 'rank', 'target': 'reflex', 'rank': 2}]);
      final c = e.materializeBuild(androidHacker(), name: 'T')..level = 5;
      e.syncGrants(c);
      expect(c.saveRanks['reflex'], 2, reason: 'Reflex Expertise no 5º nível do Technomancer');
      expect(c.saveRanks['will'], 2);
    });
  });

  group('cenário 1: Android + Hacker + Technomancer', () {
    test('atributos, PV, perícias, Saber e talento', () {
      final b = androidHacker();
      expect(e.buildAttributes(b).issues, isEmpty);
      expect(mods(e, b), {'str': 0, 'dex': 3, 'con': 2, 'int': 4, 'wis': 1, 'cha': -1});
      final c = e.materializeBuild(b, name: 'Unit-7');
      expect(e.maxHp(c), 16);
      expect(c.skillRanks['computers'], 1);
      expect(c.skillRanks['lore'], 1, reason: 'Saber da Infosfera = Conhecimento único');
      expect(e.ownedFeatIds(c), contains('phreaker'));
      // Computers duplicado pela classe: substituição elegível.
      final fb = e.grantChoices(c).where((ch) => ch.source.kind == 'fallback').toList();
      expect(fb, hasLength(1));
      expect(fb.single.def['skillFor'], 'computers');
      expect(fb.single.options.map((o) => o['id']), isNot(contains('computers')));
      expect(e.buildIssues(b, 'skills', draft: c).map((i) => i.code), contains('fallbackMissing'));
      // Viper concede Universal Spell Bus (só para o Technomancer).
      expect(e.ownedFeatIds(c), contains('universal_spell_bus'));
    });

    test('substituição + perícias da classe confirmam e sobrevivem a reabrir', () {
      final b = androidHacker();
      final c0 = e.materializeBuild(b);
      final key = c0.grantLedger.entries.firstWhere((x) => x.value['fallback'] == 'choice').key;
      b['fallbacks'] = {key: 'stealth'};
      final picks = e.classSkillPicks(b);
      expect(picks, 1 + 4, reason: '1 adicional + INT 4');
      b['skills'] = ['acrobatics', 'athletics', 'medicine', 'piloting', 'society'];
      final c = e.materializeBuild(b, name: 'Unit-7');
      expect(e.buildIssues(b, 'skills', draft: c), isEmpty);
      expect(c.skillRanks['stealth'], 1);
      expect(c.skillRanks['arcana'], 1);
      final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
      e.syncGrants(back);
      e.syncGrants(back);
      expect(back.skillRanks, c.skillRanks);
      expect(back.scores, c.scores);
      expect(e.maxHp(back), 16);
      expect(back.backgroundId, 'hacker');
      expect(back.build['bgBoosts'], ['int', 'dex']);
      expect(e.ownedFeatIds(back), containsAll(['phreaker', 'emotionless']));
      expect(back.grantLedger.length, c.grantLedger.length);
    });
  });

  group('cenário 2: validação e troca do antecedente', () {
    test('DES nos dois slots do Hacker impede a etapa', () {
      final b = androidHacker()..['bgBoosts'] = ['dex', 'dex'];
      expect(e.buildIssues(b, 'background').map((i) => i.code), contains('boostRepeated'));
    });

    test('trocar o antecedente remove só as concessões dele', () {
      final b = androidHacker()..['heritage'] = 'artificial_scion_android';
      var c = e.materializeBuild(b);
      // Phreaker vem da herança E do Hacker; Infosphere Lore só do Hacker.
      expect(e.ownedFeatIds(c), contains('phreaker'));
      b['background'] = 'escaped_experiment';
      b['bgBoosts'] = ['dex', 'int', 'wis'];
      c = e.materializeBuild(b);
      expect(e.loresOf(c).map((l) => '${l['source']}').join(), isNot(contains('Hacker')));
      expect(e.ownedFeatIds(c), contains('phreaker'), reason: 'benefício independente da herança continua');
      expect(e.ownedFeatIds(c), contains('canny_acumen'));
      expect(c.skillRanks['computers'], 1, reason: 'Computers agora vem da herança');
    });
  });

  group('cenário 3: Escaped Experiment e Raised by Belief', () {
    test('três aumentos distintos (dois do jogador, um do mestre) e Canny Acumen uma vez', () {
      final b = androidHacker()
        ..['background'] = 'escaped_experiment'
        ..['bgBoosts'] = ['str', 'wis', null];
      expect(e.backgroundSelectors(b), ['player', 'player', 'gm']);
      expect(e.buildIssues(b, 'background').map((i) => i.code), contains('gmBoostMissing'));
      b['bgBoosts'] = ['str', 'wis', 'str'];
      expect(e.buildIssues(b, 'background').map((i) => i.code), contains('boostRepeated'));
      b['bgBoosts'] = ['str', 'wis', 'cha'];
      b['choices'] = {...(b['choices'] as Map), 'granted:canny_acumen/cannyAcumen': ['reflex']};
      final c = e.materializeBuild(b);
      expect(e.buildIssues(b, 'background', draft: c), isEmpty);
      expect(e.grants(c, 'feat').where((g) => g.$2['feat'] == 'canny_acumen'), hasLength(1));
      expect(c.saveRanks['reflex'], 2, reason: 'Canny Acumen: expert em Reflexos');
      final src = e.buildAttributes(b).sources['cha']!;
      expect(src.map((x) => x.$1), contains('background:gm'));
    });

    test('divindade: atributo divino, Assurance na perícia divina, Saber; troca antes de confirmar', () {
      final b = androidHacker()
        ..['background'] = 'raised_by_belief'
        ..['bgBoosts'] = ['wis', 'str'];
      expect(e.buildIssues(b, 'background').map((i) => i.code), contains('deityMissing'));
      b['choices'] = {...(b['choices'] as Map), 'deity': ['pharasma'], 'background:raised_by_belief/lore': ['Pharasma Lore']};
      expect(e.backgroundSlotOptions(b).first, ['con', 'wis']);
      var c = e.materializeBuild(b);
      expect(e.buildIssues(b, 'background', draft: c), isEmpty);
      expect(c.skillRanks['medicine'], 1);
      expect(c.choices['granted:assurance/assurance'], ['medicine']);
      expect(c.skillRanks['lore'], 1);
      // Troca para uma divindade informada pelo mestre (não está no catálogo).
      b['choices'] = {
        ...(b['choices'] as Map),
        'deity': ['weydan'],
        'deity:name': ['Weydan'],
        'deity:attributes': ['str', 'cha'],
        'deity:skills': ['athletics'],
        'background:raised_by_belief/lore': ['Weydan Lore'],
      };
      expect(e.buildIssues(b, 'background').map((i) => i.code), contains('boostNotAllowed'), reason: 'SAB não é atributo de Weydan');
      b['bgBoosts'] = ['cha', 'wis'];
      c = e.materializeBuild(b);
      expect(c.skillRanks['medicine'], isNull);
      expect(c.skillRanks['athletics'], 1);
      expect(c.choices['granted:assurance/assurance'], ['athletics']);
      expect(e.loresOf(c), hasLength(1));
      expect(c.skillRanks['lore'], 1);
    });
  });

  group('cenário 4: Lashunta Damaya x Korasha', () {
    Map<String, dynamic> lash(String heritage, String free) => {
          'ancestry': 'lashunta',
          'heritage': heritage,
          'ancBoosts': [free],
          'background': 'hacker',
          'bgBoosts': ['dex', 'wis'],
          'classId': 'soldier',
          'keyAttr': 'con',
          'free': ['str', 'dex', 'con', 'wis'],
        };

    test('Damaya: +INT, falha em CON, livre não pode ser INT', () {
      final ok = e.buildAttributes(lash('damaya_lashunta', 'dex'));
      final anc = {for (final x in ok.sources.entries) x.key: [for (final s in x.value) if (s.$1.startsWith('ancestry') || s.$1 == 'heritage') s.$2].fold<int>(0, (a, b) => a + b)};
      expect(anc, {'str': 0, 'dex': 1, 'con': -1, 'int': 1, 'wis': 0, 'cha': 1});
      expect(e.buildAttributes(lash('damaya_lashunta', 'int')).issues.map((i) => i.code), contains('boostExcluded'));
      final c = e.materializeBuild(lash('damaya_lashunta', 'dex'));
      expect(e.variables(c)['ancestry.hp'], 6);
    });

    test('Korasha: +FOR, falha em SAB, 8 PV ancestrais, livre não pode ser FOR', () {
      final ok = e.buildAttributes(lash('korasha_lashunta', 'dex'));
      final anc = {for (final x in ok.sources.entries) x.key: [for (final s in x.value) if (s.$1.startsWith('ancestry') || s.$1 == 'heritage') s.$2].fold<int>(0, (a, b) => a + b)};
      expect(anc, {'str': 1, 'dex': 1, 'con': 0, 'int': 0, 'wis': -1, 'cha': 1});
      expect(e.buildAttributes(lash('korasha_lashunta', 'str')).issues.map((i) => i.code), contains('boostExcluded'));
      final c = e.materializeBuild(lash('korasha_lashunta', 'dex'));
      expect(e.variables(c)['ancestry.hp'], 8);
    });

    test('heranças versáteis no seletor e pacote alternativo', () {
      final her = (e.ancestries.firstWhere((a) => a['id'] == 'lashunta')['heritages'] as List).cast<Map>();
      expect(her.where((h) => h['versatile'] == true).map((h) => h['id']), containsAll(['borai', 'cyborg', 'prismeni']));
      final alt = lash('damaya_lashunta', 'dex')
        ..['ancestryMode'] = 'alternate'
        ..['altBoosts'] = ['int', 'int'];
      expect(e.buildAttributes(alt).issues.map((i) => i.code), contains('boostRepeated'));
      alt['altBoosts'] = ['int', 'dex'];
      final r = e.buildAttributes(alt);
      expect(r.issues, isEmpty);
      expect(r.mods['cha'], 0, reason: 'o pacote alternativo substitui CAR fixo e as falhas');
      expect(r.mods['con'], 2, reason: 'sem a falha da herança: chave + livre final');
    });
  });

  group('cenário 5: eixos de classe', () {
    test('Solarian começa com flare, nimbus e weapon; sintonia separada', () {
      final cls = e.classById('solarian')!;
      expect(cls['autoManifestations'], ['solar_flare', 'solar_nimbus', 'solar_weapon']);
      expect(cls['subclasses'], isEmpty);
      final b = androidHacker()
        ..['classId'] = 'solarian'
        ..['keyAttr'] = 'str'
        ..['free'] = ['str', 'dex', 'con', 'wis']
        ..['choices'] = {};
      final c = e.materializeBuild(b);
      final att = e.grantChoices(c).where((ch) => ch.group == 'stellar_attunement').toList();
      expect(att, hasLength(1));
      expect(att.single.def['mutable'], isTrue);
      expect(att.single.options.map((o) => o['id']), containsAll(['graviton', 'photon']));
      expect(e.featTypesAtLevel1(b), ['ancestry', 'class']);
    });

    test('Witchwarper conserva paradoxo e âncora após salvar e carregar', () {
      final b = androidHacker()
        ..['classId'] = 'witchwarper'
        ..['keyAttr'] = 'int'
        ..['choices'] = {'classAxis:paradox': ['precog'], 'classAxis:anchor': ['focal_point']};
      expect(e.buildIssues(b, 'class'), isEmpty);
      final c = e.materializeBuild(b);
      final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
      expect(e.classAxisChoice(back, 'paradox'), ['precog']);
      expect(e.classAxisChoice(back, 'anchor'), ['focal_point']);
      expect(back.classLevels.first['subclassId'], 'precog');
      final missing = Map<String, dynamic>.from(b)..['choices'] = {'classAxis:paradox': ['precog']};
      expect(e.buildIssues(missing, 'class').map((i) => i.code), contains('axisMissing'));
    });

    test('Soldier escolhe talento de classe no 1º; Mystic e Technomancer no 2º', () {
      expect(e.featTypesAtLevel1({'classId': 'soldier'}), contains('class'));
      expect(e.featTypesAtLevel1({'classId': 'mystic'}), ['ancestry']);
      expect(e.featTypesAtLevel1({'classId': 'technomancer'}), ['ancestry']);
    });
  });

  group('cenário 6: evolução', () {
    Character atLevel(int level) {
      final c = e.materializeBuild(androidHacker(), name: 'L');
      c.level = level;
      e.syncGrants(c);
      return c;
    }

    test('4 → 5: quatro aumentos distintos, INT +4 vira parcial e persiste', () {
      final c = atLevel(5);
      expect(e.levelBoostIssues(['int', 'int', 'dex', 'con']).map((i) => i.code), contains('freeRepeated'));
      expect(e.levelBoostIssues(['int', 'dex', 'con']).map((i) => i.code), contains('freeCount'));
      e.applyLevelBoosts(c, 5, ['int', 'dex', 'con', 'wis']);
      expect(c.scores['int'], 4);
      expect(c.partialBoosts, {'int'});
      expect(c.scores['dex'], 4);
      final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
      expect(back.partialBoosts, {'int'});
      expect((back.build['levels'] as Map)['5'], {'boosts': ['int', 'dex', 'con', 'wis']});
      expect(e.featLevelsFor(c, 'ancestry'), contains(5));
    });

    test('9 → 10: o parcial completa o ponto', () {
      final c = atLevel(5);
      e.applyLevelBoosts(c, 5, ['int', 'dex', 'con', 'wis']);
      c.level = 10;
      e.applyLevelBoosts(c, 10, ['int', 'dex', 'con', 'cha']);
      expect(c.scores['int'], 5);
      expect(c.partialBoosts, {'dex'});
      expect(c.scores['cha'], 0);
    });

    test('reabrir e sincronizar duas vezes mantém a contagem de concessões', () {
      final c = atLevel(5);
      final n = c.grantLedger.length;
      final items = c.inventory.length;
      for (var i = 0; i < 3; i++) {
        final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
        e.syncGrants(back);
        e.syncGrants(back);
        expect(back.grantLedger.length, n);
        expect(back.inventory.length, items);
        expect(back.skillRanks, c.skillRanks);
      }
    });
  });

  group('cenário 7: carregadores, idioma, legado, rede', () {
    test('composição igual para pasta personalizada e empacotada', () async {
      final dir = Directory('games/sf2e');
      final raw = jsonDecode(await File('${dir.path}/system.json').readAsString()) as Map<String, dynamic>;
      final errors = <String>[];
      final sw = Stopwatch()..start();
      await GameRepository.composeSystem(raw, sibling: (n) async {
        final f = File('${dir.path}/$n');
        return await f.exists() ? f.readAsString() : null;
      }, onError: errors.add);
      final ms = sw.elapsedMilliseconds;
      expect(errors, isEmpty);
      expect(raw['backgrounds'], isNotEmpty);
      final enc = jsonEncode(raw);
      // Custo medido (impresso para o relatório).
      // ignore: avoid_print
      print('custo: montar ${ms}ms, sistema ${(enc.length / 1024).round()} KB');
      expect(ms, lessThan(15000));
      // Mesma impressão digital da montagem usada nos testes (= jogador remoto).
      final other = gameJson('sf2e', 'system.json', lang: null);
      expect(jsonEncode(other), enc);
    });

    test('catálogo de outro sistema é recusado (habilitado pelo ID)', () {
      final sys = {'id': 'pf2e', 'ancestries': <dynamic>[]};
      final r = applyFoundryCatalogs(sys, [jsonDecode(File('games/sf2e/_backgrounds.json').readAsStringSync()) as Map<String, dynamic>]);
      expect(r!.errors, isNotEmpty);
      expect(sys.containsKey('backgrounds'), isFalse);
    });

    test('troca de idioma: mesmos IDs, nomes por tradução', () {
      final en = sf2e(lang: null);
      expect(e.ancestries.map((a) => a['id']).toList(), en.ancestries.map((a) => a['id']).toList());
      final c = e.materializeBuild(androidHacker());
      final c2 = en.materializeBuild(androidHacker());
      expect(c.scores, c2.scores);
      expect(c.skillRanks, c2.skillRanks);
    });

    test('ficha antiga do SF2e: Solarian com subclasse antiga preservada para revisão', () {
      final old = Character(id: 'o', name: 'Velho', classId: 'solarian', ancestryId: 'android')..heritageId = 'renewed_android';
      old.classLevels.add({'classId': 'solarian', 'level': 1, 'subclassId': 'solar_flare'});
      expect(e.migrateLegacyCatalogSheet(old), isTrue);
      expect(old.classLevels.first['subclassId'], 'solar_flare');
      expect(old.build['legacy'], {'subclassId': 'solar_flare', 'review': true});
      expect(e.migrateLegacyCatalogSheet(old), isFalse);
    });

    test('ficha transmitida é pequena (só IDs, sem definições)', () {
      final b = androidHacker();
      final c = e.materializeBuild(b, name: 'Unit-7');
      final bytes = jsonEncode(c.toJson()).length;
      // ignore: avoid_print
      print('ficha: $bytes bytes');
      expect(bytes, lessThan(6000));
      expect(jsonEncode(c.toJson()), isNot(contains('"text"')));
    });

    test('cancelar o assistente não muda nada (rascunho descartável)', () {
      final b = androidHacker();
      final c1 = e.materializeBuild(b);
      b['background'] = 'escaped_experiment';
      e.materializeBuild(b);
      b['background'] = 'hacker';
      final c3 = e.materializeBuild(b);
      expect(c3.skillRanks, c1.skillRanks);
      expect(c3.grantLedger.keys, c1.grantLedger.keys);
    });
  });
}

String originalTextOf(Object? v) => v is Map ? '${v['en']}' : '$v';
