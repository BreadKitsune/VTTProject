import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/catalog_translation.dart';
import 'package:hub_augusto_vtt/games/game_repository.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/catalog_build.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

/// Testes de aceitação dos catálogos consolidados do PF2e
/// (_ancestries/_classes/_backgrounds.json) e da camada de tradução PT-BR.

RulesEngine pf2e({String? lang = 'pt'}) =>
    RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json', lang: lang), source: GameSource.bundled, origin: 'pf2e'));

Character reopen(RulesEngine e, Character c) {
  final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
  e.syncGrants(back);
  e.syncGrants(back);
  return back;
}

/// Humano + Scholar + Alquimista Bombardeiro.
Map<String, dynamic> scholarAlchemist() => {
      'ancestry': 'human',
      'heritage': 'versatile_human',
      'ancBoosts': ['int', 'dex'],
      'background': 'scholar',
      'bgBoosts': ['int', 'con'],
      'classId': 'alchemist',
      'keyAttr': 'int',
      'free': ['int', 'dex', 'con', 'wis'],
      'choices': {
        'classAxis:researchField': ['bomber'],
        'background:scholar/skill': ['arcana'],
      },
    };

/// Remove a camada de tradução: {en, tr} → en.
Object? stripTr(Object? v) {
  if (v is Map) {
    if (v.containsKey('tr') && v.containsKey('en') && v.length == 2) return v['en'];
    return {for (final e in v.entries) e.key: stripTr(e.value)};
  }
  if (v is List) return [for (final x in v) stripTr(x)];
  return v;
}

final _tokenRe = RegExp(r'@[A-Za-z]+\[[^\]]*\]|\[\[[^\]]*\]\]|\{(?:actor|item)\|[^}]*\}');

void main() {
  final e = pf2e();
  final en = pf2e(lang: null);

  group('cenário 1: contagens e identidade', () {
    test('29 classes, 54 ancestralidades, 547 antecedentes; versáteis só por elegibilidade', () {
      final r = (e.system.raw['catalogInfo'] as Map)['report'] as Map;
      expect(e.system.listOf('classes').where((c) => c['catalog'] == true), hasLength(29));
      expect(e.ancestries.where((a) => a['catalog'] == true), hasLength(54));
      expect(e.system.listOf('backgrounds'), hasLength(547));
      expect(r['conflictingDocuments'], isEmpty);
      expect(r['duplicateIds'], isEmpty);
      expect(r['ambiguousRefs'], isEmpty);
      final ids = e.ancestries.map((a) => a['id']).toList();
      expect(ids.toSet().length, ids.length);
      expect(ids.where((x) => x == 'anao'), hasLength(1));
      expect(ids.where((x) => x == 'animal_desperto'), hasLength(1));
      expect(ids, isNot(contains('dwarf')));
      expect(ids, isNot(contains('awakened_animal')));
      // 18 versáteis: aparecem nas heranças de cada ancestralidade, nunca
      // como ancestralidade própria.
      final dwarf = e.ancestries.firstWhere((a) => a['id'] == 'anao');
      final vers = (dwarf['heritages'] as List).cast<Map>().where((h) => h['versatile'] == true).map((h) => h['id']).toSet();
      expect(vers, hasLength(18));
      expect(vers.intersection(ids.toSet()), isEmpty);
      for (final a in e.ancestries.where((a) => a['catalog'] == true)) {
        expect((a['heritages'] as List).cast<Map>().where((h) => h['versatile'] == true), hasLength(18), reason: '${a['id']}');
      }
    });
  });

  group('cenário 2: ficha antiga de Anão', () {
    test('abre como Anão com herança, talentos e atalhos; 10 PV, visão no escuro, 6 m', () {
      final old = Character(id: 'd', name: 'Durin', ancestryId: 'anao')..heritageId = 'anao_sangue_ancestral';
      old.feats.add({'id': 'saber_anao', 'name': 'Dwarven Lore', 'type': 'ancestry', 'level': 1});
      old.hotbar.add('ability:invocar_sangue_ancestral');
      final c = reopen(e, old);
      expect(e.ancestryOf(c)!['id'], 'anao');
      expect(e.ancestryOf(Character(id: 'x', name: 'x', ancestryId: 'dwarf'))!['id'], 'anao', reason: 'alias do catálogo');
      expect(c.heritageId, 'anao_sangue_ancestral');
      expect(c.feats.map((f) => f['id']), contains('saber_anao'));
      expect(c.hotbar, contains('ability:invocar_sangue_ancestral'));
      expect(e.variables(c)['ancestry.hp'], 10);
      expect(e.speedsOf(c), {'land': 6});
      expect(e.hasSense(c, 'darkvision'), isTrue);
    });

    test('Invocar Sangue Ancestral: custo, gatilho e duração iguais ao documento do catálogo', () {
      final c = Character(id: 'd', name: 'Durin', ancestryId: 'anao')..heritageId = 'anao_sangue_ancestral';
      final ab = e.ancestryAbilities(c).where((a) => a['id'] == 'invocar_sangue_ancestral').toList();
      expect(ab, hasLength(1), reason: 'a ação do catálogo não duplica a implementação individual');
      final ga = ((ab.single['grantedActions'] as List).single as Map);
      expect(ga['cost'], 'reaction');
      expect(ga['until'], 'endOfTurn');
      expect(originalText(ab.single['trigger']), startsWith('You attempt a saving throw against a magical effect'));
      // Documento do catálogo.
      final raw = jsonDecode(File('games/pf2e/_ancestries.json').readAsStringSync()) as Map;
      final doc = ((raw['documentos'] as Map).values.cast<Map>().firstWhere((d) => (d['dadosFoundry'] as Map)['name'] == 'Call on Ancient Blood'))['dadosFoundry'] as Map;
      final sys = doc['system'] as Map;
      expect((sys['actionType'] as Map)['value'], 'reaction');
      final desc = '${(sys['description'] as Map)['value']}';
      expect(desc, contains("You attempt a saving throw against a magical effect, but you haven't rolled yet"));
      expect(desc, contains('until the end of this turn'));
      // Diferença registrada para o mestre: o catálogo limita o bônus a
      // salvamentos contra efeitos mágicos; a implementação individual dá +1
      // em todos os salvamentos até o fim do turno.
      expect(desc, contains('saves against magical effects'));
      expect(((ga['effects'] as Map)['modifiers'] as List).single, {'to': ['saves'], 'amount': 1, 'type': 'circumstance'});
    });
  });

  group('cenário 3: Animal Desperto', () {
    Character animal({String heritage = 'animal_corredor', String size = 'medium'}) {
      final c = Character(id: 'a', name: 'Bicho', ancestryId: 'animal_desperto')..heritageId = heritage;
      c.choices['ancestry:animal_desperto/size'] = [size];
      c.choices['ancestry:animal_desperto/ataque_natural_animal_desperto'] = ['garra'];
      return c;
    }

    test('PV ancestrais pelo tamanho: 6 / 6 / 8 / 10', () {
      for (final (size, hp) in [('tiny', 6), ('small', 6), ('medium', 8), ('large', 10)]) {
        final c = animal(size: size);
        expect(e.variables(c)['ancestry.hp'], hp, reason: size);
        expect(e.sizeOf(c), size);
      }
    });

    test('Animal Escalador: 6 m terrestre e 6 m de escalada (20 pés)', () {
      expect(e.speedsOf(animal(heritage: 'animal_escalador')), {'land': 6, 'climb': 6});
    });

    test('ficha antiga mantém tamanho, herança e ataque; trocar tamanho, salvar e reabrir', () {
      var c = reopen(e, animal(heritage: 'animal_escalador', size: 'small'));
      expect(c.heritageId, 'animal_escalador');
      expect(e.sizeOf(c), 'small');
      expect(e.unarmedAttacks(c)!.map((w) => w['id']), ['garra']);
      final n = c.grantLedger.length;
      c.choices['ancestry:animal_desperto/size'] = ['large'];
      e.syncGrants(c);
      c = reopen(e, c);
      expect(e.sizeOf(c), 'large');
      expect(e.variables(c)['ancestry.hp'], 10);
      expect(c.grantLedger.length, n, reason: 'troca não acumula benefícios');
      expect(e.speedsOf(c), {'land': 6, 'climb': 6});
    });
  });

  group('cenário 4: Alquimista, conjurador e antecedente com escolhas', () {
    test('Alquimista: campo de pesquisa obrigatório (4 opções) e talento de classe no 1º', () {
      final cls = e.classById('alchemist')!;
      final axis = (cls['choiceAxes'] as List).cast<Map>().single;
      expect(axis['id'], 'researchField');
      expect((axis['options'] as List).map((o) => (o as Map)['id']), unorderedEquals(['bomber', 'chirurgeon', 'mutagenist', 'toxicologist']));
      final b = scholarAlchemist();
      expect(e.buildIssues(b, 'class'), isEmpty);
      final missing = scholarAlchemist()..['choices'] = {'background:scholar/skill': ['arcana']};
      expect(e.buildIssues(missing, 'class').map((i) => i.code), contains('axisMissing'));
      expect(e.featTypesAtLevel1(b), contains('class'));
      expect(e.featTypesAtLevel1({'classId': 'wizard'}), ['ancestry'], reason: 'Mago: talento de classe só no 2º');
      final c = e.materializeBuild(b, name: 'Ada');
      expect(e.classAxisChoice(c, 'researchField'), ['bomber']);
      expect(reopen(e, c).classLevels.first['subclassId'], 'bomber');
    });

    test('Mago: tabela de magias da classe e espaços por grau', () {
      final cls = e.classById('wizard')!;
      final tables = (cls['featureTables'] as List).cast<Map>();
      final spells = tables.firstWhere((t) => (t['rows'] as List).length == 22);
      expect(((spells['rows'] as List).first as List), hasLength(12), reason: 'nível + truques + 10 graus');
      final b = scholarAlchemist()
        ..['classId'] = 'wizard'
        ..['choices'] = {'classAxis:arcaneSchool': ['runelord'], 'classAxis:arcaneThesis': ['spell_blending'], 'background:scholar/skill': ['arcana']};
      final c = e.materializeBuild(b);
      expect(e.spellSlots(c).first, greaterThan(0));
    });

    test('Scholar: aumento INT/SAB, perícia à escolha, Saber da Academia e Garantia uma vez', () {
      final bad = scholarAlchemist()..['bgBoosts'] = ['con', 'dex'];
      expect(e.buildIssues(bad, 'background').map((i) => i.code), contains('boostNotAllowed'));
      final b = scholarAlchemist();
      final c = e.materializeBuild(b);
      expect(c.skillRanks['arcana'], 1);
      expect(c.skillRanks['lore'], 1, reason: 'Saber da Academia vira o Conhecimento único');
      expect(e.loresOf(c), hasLength(1));
      expect(e.grants(c, 'feat').where((g) => g.$2['feat'] == 'assurance'), hasLength(1));
      // Desfazer a escolha e refazer: nada acumula.
      b['background'] = 'acolyte';
      b['bgBoosts'] = ['wis', 'con'];
      final c2 = e.materializeBuild(b);
      expect(e.loresOf(c2).single['source'], isNot(contains('Scholar')));
      b['background'] = 'scholar';
      b['bgBoosts'] = ['int', 'con'];
      final c3 = e.materializeBuild(b);
      expect(c3.grantLedger.keys, c.grantLedger.keys);
      expect(c3.skillRanks, c.skillRanks);
      // Recarregar/reconectar duas vezes não concede o mesmo talento de novo.
      final back = reopen(e, reopen(e, c3));
      expect(e.ownedFeatIds(back).where((f) => f == 'assurance'), hasLength(1));
      expect(back.grantLedger.length, c3.grantLedger.length);
      expect(back.feats.length, c3.feats.length);
    });
  });

  group('cenário 5: idiomas, legado e outros sistemas', () {
    test('PT e EN: mesmas escolhas, atributos e perícias; tradução só na apresentação', () {
      expect(e.ancestries.map((a) => a['id']).toList(), en.ancestries.map((a) => a['id']).toList());
      final c = e.materializeBuild(scholarAlchemist());
      final c2 = en.materializeBuild(scholarAlchemist());
      expect(c.scores, c2.scores);
      expect(c.skillRanks, c2.skillRanks);
      expect(c.saveRanks, c2.saveRanks);
      expect(c.grantLedger.keys, c2.grantLedger.keys);
      expect(e.ownedFeatIds(c), e.ownedFeatIds(c2));
      final aw = e.ancestries.firstWhere((a) => a['id'] == 'animal_desperto');
      expect(translatedText(aw['name']), 'Animal Desperto');
      expect(aw['aliases'], contains('awakened_animal'));
      final alch = e.classById('alchemist')!;
      expect(translatedText(alch['name']) ?? alch['namePt'], 'Alquimista');
    });

    test('estrutura EN/PT idêntica sem a camada de tradução', () {
      for (final s in CatalogTranslation.sections) {
        expect(jsonEncode(stripTr(e.system.raw[s])), jsonEncode(stripTr(en.system.raw[s])), reason: s);
      }
    });

    test('tradução preserva tokens técnicos, números e linhas', () {
      final mem = ((jsonDecode(File('games/pf2e/translations/catalog/pt.json').readAsStringSync()) as Map)['segments'] as Map).cast<String, String>();
      expect(mem.length, greaterThan(20000));
      for (final v in mem.values) {
        expect(v.contains('\n'), isFalse);
      }
      // Pares conhecidos.
      String? pt(String en) => mem[CatalogTranslation.hashOf(en)];
      expect(pt('Dwarf'), 'Anão');
      // Em todos os textos traduzidos do sistema, os tokens técnicos ficam iguais.
      var checked = 0;
      void walk(Object? v) {
        if (v is Map) {
          if (v.length == 2 && v['en'] is String && v['tr'] is String) {
            final a = _tokenRe.allMatches(v['en'] as String).map((m) => m[0]).toList();
            final b = _tokenRe.allMatches(v['tr'] as String).map((m) => m[0]).toList();
            expect(b, a, reason: '${v['en']}');
            expect('\n'.allMatches(v['tr'] as String).length, '\n'.allMatches(v['en'] as String).length, reason: jsonEncode(v));
            checked++;
            return;
          }
          v.values.forEach(walk);
        } else if (v is List) {
          v.forEach(walk);
        }
      }

      // Só a camada de catálogo, aplicada sobre o sistema em inglês.
      final copy = {for (final s in CatalogTranslation.sections) s: jsonDecode(jsonEncode(en.system.raw[s]))};
      CatalogTranslation.apply(copy, mem);
      copy.values.forEach(walk);
      expect(checked, greaterThan(10000));
    });

    test('linha sem tradução fica no original (fallback)', () {
      final data = {
        'backgrounds': [
          {'id': 'x', 'name': 'Dwarf', 'text': 'Dwarf\nUntranslated line here', 'grants': [{'type': 'lore', 'name': 'Dwarf'}]},
        ],
      };
      CatalogTranslation.apply(data, {CatalogTranslation.hashOf('Dwarf'): 'Anão'});
      final bg = (data['backgrounds'] as List).single as Map;
      expect(bg['name'], {'en': 'Dwarf', 'tr': 'Anão'});
      expect((bg['text'] as Map)['tr'], 'Anão\nUntranslated line here');
      expect(((bg['grants'] as List).single as Map)['name'], 'Dwarf', reason: 'valores de regras não são traduzidos');
    });

    test('mestre e jogador montam o mesmo sistema (pasta e pacote)', () async {
      final dir = Directory('games/pf2e');
      final raw = jsonDecode(await File('${dir.path}/system.json').readAsString()) as Map<String, dynamic>;
      final errors = <String>[];
      final sw = Stopwatch()..start();
      await GameRepository.composeSystem(raw, sibling: (n) async {
        final f = File('${dir.path}/$n');
        return await f.exists() ? f.readAsString() : null;
      }, ancestryFiles: () async => [
            for (final f in (Directory('${dir.path}/ancestries').listSync().whereType<File>().toList()..sort((a, b) => a.path.compareTo(b.path))))
              await f.readAsString(),
          ], onError: errors.add);
      final compose = sw.elapsedMilliseconds;
      expect(errors, isEmpty);
      final enc = jsonEncode(raw);
      expect(jsonEncode(gameJson('pf2e', 'system.json', lang: null)), enc);
      final copy = GameTranslations.deepCopy(raw);
      final segs = await CatalogTranslation.memory('pf2e', 'pt', userFolder: dir.path);
      sw.reset();
      final n = CatalogTranslation.apply(copy, segs!);
      // ignore: avoid_print
      print('custo PF2e: montar ${compose}ms, traduzir ${sw.elapsedMilliseconds}ms, sistema ${(enc.length / 1024).round()} KB, linhas traduzidas ${n.translated}, sem tradução ${n.missing}');
      expect(n.missing, 0);
    });

    test('ficha personalizada antiga: subclasse sem correspondência fica para revisão', () {
      final old = Character(id: 'o', name: 'Velho', classId: 'alchemist', ancestryId: 'anao')..heritageId = 'anao_da_rocha';
      old.classLevels.add({'classId': 'alchemist', 'level': 1, 'subclassId': 'campo_caseiro'});
      expect(e.migrateLegacyCatalogSheet(old), isTrue);
      expect(old.classLevels.first['subclassId'], 'campo_caseiro');
      expect(old.build['legacy'], {'subclassId': 'campo_caseiro', 'review': true});
    });

    test('SF2e e D&D 5e continuam abrindo', () {
      for (final id in ['sf2e', 'dnd5e']) {
        final r = RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));
        expect(r.system.listOf('classes'), isNotEmpty, reason: id);
      }
    });
  });
}
