// Catálogos bilíngues (talentos gerais/perícia PF2e e SF2e, ancestralidades
// SF2e): o que tools/catalog/import_bilingual.dart gravou e como o app usa.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/feat_refresh.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/games/translations.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

List<Map<String, dynamic>> feats(String sys, {String? lang = 'pt'}) =>
    ((gameJson(sys, '_feats.json', lang: lang)['feats'] as List).cast<Map>()).map((m) => Map<String, dynamic>.from(m)).toList();

Map<String, dynamic> _json(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
Map<String, dynamic> manual(String sys) => _json('games/$sys/translations/pt.json');
Map<String, dynamic> imported(String sys) => _json('games/$sys/translations/imported/pt.json');
/// Tabela como o app a vê: manual por cima da camada importada.
Map<String, dynamic> table(String sys) => GameTranslations.mergeLayers(manual(sys), imported(sys));

RulesEngine engine(String sys, {String? lang = 'pt'}) =>
    RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json', lang: lang), source: GameSource.bundled, origin: sys));

void main() {
  const counts = {'pf2e': 389, 'sf2e': 201};

  for (final sys in counts.keys) {
    group(sys, () {
      final en = feats(sys, lang: null);
      final pt = feats(sys);

      test('um registro por UUID, IDs locais únicos, só do próprio sistema', () {
        final linked = en.where((f) => f['foundryUuid'] != null).toList();
        expect(linked, hasLength(counts[sys]));
        expect(linked.map((f) => f['foundryUuid']).toSet(), hasLength(linked.length));
        expect(en.map((f) => f['id']).toSet(), hasLength(en.length));
        expect(linked.every((f) => '${f['foundryUuid']}'.startsWith('Compendium.$sys.')), isTrue);
        // Talento de perícia e geral: uma entrada com as duas categorias.
        expect(linked.where((f) => (f['categories'] as List).length == 2), isNotEmpty);
      });

      test('Medicina de Batalha: pré-requisito, nível e idioma', () {
        final e = en.singleWhere((f) => f['name'] == 'Battle Medicine');
        final p = pt.singleWhere((f) => f['id'] == e['id']);
        expect(e['id'], 'battle_medicine', reason: 'ID local antigo preservado');
        expect(e['level'], 1);
        expect(e['categories'], ['skill', 'general']);
        expect(e['prereqs'], {'skill': 'medicine', 'rank': 1});
        expect(e['prereq'], 'trained in Medicine');
        expect(p['name'], isA<Map>());
        expect(originalText(p['name']), 'Battle Medicine');
        expect(translatedText(p['name'])!.toLowerCase(), 'medicina de batalha');
        expect(translatedText(p['prereq']), 'treinado em Medicina');
        expect(originalText(p['summary']), e['summary']);

        final eng = engine(sys);
        final trained = Character(id: 'a', name: 'A', skillRanks: {'medicine': 1});
        final untrained = Character(id: 'b', name: 'B');
        expect(eng.canTakeFeat(trained, e, 1).ok, isTrue);
        expect(eng.canTakeFeat(untrained, e, 1).ok, isFalse);
      });

      test('sem tradução, o texto fica em inglês; tokens do Foundry não vão para a ficha crus', () {
        final t = (table(sys)['feats'] as Map).cast<String, dynamic>();
        for (var i = 0; i < en.length; i++) {
          expect(pt[i]['id'], en[i]['id']);
          expect(pt[i]['foundryUuid'], en[i]['foundryUuid']);
          if (!t.containsKey('feats/${en[i]['id']}/text')) expect(originalText(pt[i]['text']), '${en[i]['text'] ?? ''}');
          if (en[i]['foundryUuid'] != null) expect('${en[i]['text']}', isNot(contains('@UUID[')));
        }
        final meta = imported(sys)['catalogImport'] as Map;
        expect((meta['sources'] as List).first['estado'], 'revisao_editorial_parcial');
        expect((imported(sys)['feats'] as Map), isNotEmpty);
        // Camadas separadas: o pt.json manual não guarda nada da importação.
        expect(manual(sys).containsKey('catalogImport'), isFalse);
        final man = (manual(sys)['feats'] as Map?) ?? const {};
        for (final k in (imported(sys)['feats'] as Map).keys) {
          expect(man.containsKey(k), isFalse, reason: k);
        }
      });

      test('ficha antiga: ID e nível ficam; o texto acompanha o idioma', () {
        final e = en.singleWhere((f) => f['name'] == 'Battle Medicine');
        final old = <String, dynamic>{'id': e['id'], 'name': 'Battle Medicine', 'namePt': 'antigo', 'summary': 'antigo', 'level': 4, 'type': 'skill'};
        final custom = <String, dynamic>{'id': e['id'], 'name': 'custom', 'custom': true};
        final foreign = <String, dynamic>{'id': e['id'], 'foundryUuid': 'Compendium.outro.feats.Item.X', 'name': 'externo'};
        final sheet = [old, custom, foreign];
        FeatTextRefresh(pt).refresh(sheet);
        final once = jsonEncode(sheet);
        FeatTextRefresh(pt).refresh(sheet);
        expect(jsonEncode(sheet), once, reason: 'idempotente');
        expect(old['foundryUuid'], e['foundryUuid']);
        expect(translatedText(old['name'])!.toLowerCase(), 'medicina de batalha');
        expect(old.containsKey('namePt'), isFalse);
        expect([old['id'], old['level'], old['type']], [e['id'], 4, 'skill']);
        expect(custom['name'], 'custom');
        expect(foreign['name'], 'externo');
        FeatTextRefresh(en).refresh(sheet);
        expect(old['name'], 'Battle Medicine', reason: 'volta ao inglês');
      });
    });
  }

  group('sf2e ancestralidades', () {
    final en = engine('sf2e', lang: null);
    final pt = engine('sf2e');

    test('60 ancestralidades com heranças, talentos e página de apresentação', () {
      final anc = en.ancestries.where((a) => a['catalog'] == true).toList();
      expect(anc, hasLength(60));
      expect(anc.every((a) => (a['heritages'] as List).isNotEmpty), isTrue);
      // Living Hologram, SRO e Verthani não têm página no catálogo.
      expect(anc.where((a) => a['journal'] != null), hasLength(57));
      expect(anc.where((a) => a['standardFeats'] != null), hasLength(39));
    });

    test('Novian: talento padronizado com nível e parâmetros próprios, nos dois idiomas', () {
      final novian = en.ancestries.singleWhere((a) => a['id'] == 'novian');
      final std = (novian['standardFeats'] as List).cast<Map>();
      expect(std.map((o) => o['level']), containsAll([1, 5, 9]));
      final skills = en.featDef('ancestral_skills')!;
      expect(skills['ancestryIds'], contains('novian'));
      expect((skills['standardParams'] as Map)['novian'], 'Intimidation, Nature');
      final c = Character(id: 'n', name: 'N', ancestryId: 'novian');
      expect(en.featFitsAncestry(c, skills), isTrue);
      final ptSkills = pt.featDef('ancestral_skills')!;
      final params = (ptSkills['standardParams'] as Map)['novian'];
      expect(originalText(params), 'Intimidation, Nature');
      expect(translatedText(params), contains('Intimidação'));
      expect(translatedText(pt.ancestries.singleWhere((a) => a['id'] == 'novian')['journal']), isNotNull);
    });

    test('Vulkarisu: vínculo novo do catálogo e parâmetros', () {
      final pouches = en.featDef('cheek_pouches')!;
      expect(pouches['ancestryIds'], containsAll(['vulkarisu', 'ysoki']));
      final vulk = en.ancestries.singleWhere((a) => a['id'] == 'vulkarisu');
      expect(vulk['standardFeats'], isNotEmpty);
    });

    test('talentos bonus ficam fora da escolha, com a herança como pré-requisito', () {
      for (final (id, her) in [('spiked_exoskeleton', 'rugged_explorer_barathu'), ('hey_buddy', 'damai_human')]) {
        final f = en.featDef(id)!;
        expect(f['category'], 'bonus');
        expect(f['prereqs'], {'heritage': her});
      }
    });

    test('camadas: a tradução manual vence a importada; metadados da camada ficam de fora', () {
      final m = GameTranslations.mergeLayers({'feats': {'a': 'manual'}, 'meta': {'name': 'PT'}}, {
        'meta': {'name': 'importado'},
        'catalogImport': {'x': 1},
        'feats': {'a': 'gerado', 'b': 'gerado'},
        'system': {'c': 'gerado'},
      });
      expect(m['feats'], {'a': 'manual', 'b': 'gerado'});
      expect(m['system'], {'c': 'gerado'});
      expect(m['meta'], {'name': 'PT'});
      expect(m.containsKey('catalogImport'), isFalse);
    });

    test('Conhecimento único: nenhum "Saber" nas traduções geradas', () {
      for (final sys in counts.keys) {
        final t = imported(sys);
        for (final s in ['feats', 'system']) {
          final values = ((t[s] as Map?) ?? const {}).cast<String, dynamic>();
          for (final k in values.keys) {
            expect('${values[k]}', isNot(matches(RegExp(r'(?<![\wÀ-ÿ])Saber(es)?(?![\wÀ-ÿ])'))), reason: k);
          }
        }
      }
    });
  });
}
