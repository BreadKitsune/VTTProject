import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/pathbuilder_import.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

/// Importação do JSON exportado pelo Pathbuilder 2e.
void main() {
  final e = RulesEngine(GameSystem.fromJson(gameJson('pf2e', 'system.json'), source: GameSource.bundled, origin: 'pf2e'));
  final feats = [for (final f in (gameJson('pf2e', '_feats.json')['feats'] as List)) Map<String, dynamic>.from(f as Map)];
  final items = [for (final i in (gameJson('pf2e', '_items.json')['items'] as List)) Map<String, dynamic>.from(i as Map)];
  Map<String, dynamic>? item(String n, int qty) {
    final i = PathbuilderImport.find(items, n);
    return i == null ? null : {'id': Character.newId(), 'name': i['name'], 'qty': qty, 'compendiumId': i['id'], 'kind': i['kind']};
  }

  test('ficha vazia do Pathbuilder (exemplo do José)', () {
    final j = jsonDecode(File('test/fixtures/pathbuilder_empty.json').readAsStringSync()) as Map<String, dynamic>;
    expect(PathbuilderImport.matches(j), isTrue);
    final r = PathbuilderImport.build(e, j, catalogFeats: feats, item: item);
    final c = r.character;
    expect(c.name, 'Unknown Adventurer');
    expect(c.classId, 'fighter');
    expect(c.ancestryId, 'human');
    expect(c.level, 1);
    expect(c.scores['str'], 3);
    expect(c.scores['dex'], 1);
    expect(c.scores['int'], 0);
    expect(c.keyAttribute, 'str');
    // Percepção especialista, Vontade treinada, Diplomacia treinada.
    expect(c.saveRanks['perception'], 2);
    expect(c.saveRanks['will'], 1);
    expect(c.skillRanks['diplomacy'], 1);
    expect(c.skillRanks['lore'], 1);
    expect(c.inputs['martialRank'], 2);
    expect(c.money['gp'], 15);
    // Talentos concedidos viram habilidades da ficha.
    expect(c.features.map((f) => f['name']), containsAll(['Shield Block', 'Hobnobber']));
    expect(c.hp, greaterThan(0));
    // Ida e volta pelo JSON da ficha.
    final back = Character.fromJson(jsonDecode(jsonEncode(c.toJson())) as Map<String, dynamic>);
    expect(back.scores['str'], 3);
  });

  test('talentos, equipamento, armadura e magias por nome', () {
    final j = {
      'success': true,
      'build': {
        'name': 'Lia',
        'class': 'Rogue',
        'level': 3,
        'ancestry': 'Elf',
        'heritage': 'Ancient Elf',
        'background': 'Scholar',
        'keyability': 'dex',
        'abilities': {'str': 10, 'dex': 19, 'con': 12, 'int': 14, 'wis': 10, 'cha': 8},
        'attributes': {'ancestryhp': 6, 'classhp': 8, 'bonushp': 0, 'bonushpPerLevel': 0, 'speed': 30, 'speedBonus': 0},
        'proficiencies': {'perception': 4, 'fortitude': 2, 'reflex': 4, 'will': 4, 'stealth': 4, 'acrobatics': 2, 'light': 2, 'unarmored': 2},
        'feats': [
          ['Nimble Dodge', null, 'Class Feat', 1],
          ['Cat Fall', null, 'Skill Feat', 2],
          ['Feat That Does Not Exist', 'x', 'General Feat', 3],
        ],
        'lores': [],
        'equipment': [
          ['Rope', 1],
        ],
        'weapons': [
          {'name': 'Rapier', 'qty': 1, 'display': 'Rapier'},
        ],
        'armor': [
          {'name': 'Leather Armor', 'qty': 1, 'prof': 'light', 'worn': true, 'display': 'Leather Armor'},
        ],
        'money': {'cp': 3, 'sp': 0, 'gp': 7, 'pp': 0},
        'spellCasters': [
          {
            'name': 'Innate',
            'spells': [
              {
                'spellLevel': 0,
                'list': ['Detect Magic'],
              },
            ],
          },
        ],
        'languages': ['Common', 'Elven'],
      },
    };
    final r = PathbuilderImport.build(e, j, catalogFeats: feats, item: item);
    final c = r.character;
    expect(c.classId, 'rogue');
    expect(c.level, 3);
    expect(c.scores['dex'], 4);
    expect(c.partialBoosts, contains('dex'));
    expect(c.scores['cha'], -1);
    expect(c.skillRanks['stealth'], 2);
    expect(c.feats.where((f) => f['type'] == 'class').map((f) => f['id']), contains('nimble_dodge'));
    expect(c.feats.where((f) => f['type'] == 'skill').map((f) => f['id']), contains('cat_fall'));
    expect(r.missing, contains('Feat That Does Not Exist'));
    expect(c.inventory.map((i) => i['compendiumId']), containsAll(['rapier', 'leather_armor']));
    // Fora do catálogo: entra como item avulso com o nome do Pathbuilder.
    expect(c.inventory.map((i) => i['name']), contains('Rope'));
    final armor = c.inventory.firstWhere((i) => i['compendiumId'] == 'leather_armor');
    expect(c.equipped['armor'], armor['id']);
    expect(c.inputs['armorRank'], 1);
    expect(c.money['gp'], 7);
    expect(c.money['cp'], 3);
    expect(c.spells.single['name'] ?? c.spells.single['id'], isNotNull);
    expect(c.build['languages'], ['Common', 'Elven']);
  });

  test('outro JSON não é do Pathbuilder', () {
    expect(PathbuilderImport.matches({'format': 'hub-augusto-sheet'}), isFalse);
  });
}
