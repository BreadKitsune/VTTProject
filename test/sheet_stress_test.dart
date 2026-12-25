import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/capability.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'game_data.dart';

/// Estresse preventivo (José, 25/12): toda combinação de ancestralidade,
/// herança, classe e nível, com armas, armaduras, escudos e arremessáveis
/// do catálogo, monta a hotbar nos 3 modos e calcula ataques, CA, PV,
/// perícias e magias sem quebrar.
void main() {
  for (final id in ['pf2e', 'sf2e']) {
    test('$id: fichas de todas as combinações não quebram', () {
      final e = RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));
      final m = ActionManager(e);
      final catalog = ((jsonDecode(File('games/$id/_items.json').readAsStringSync()) as Map)['items'] as List).whereType<Map>().map((i) => Map<String, dynamic>.from(i)).toList();
      final r = Random(7);
      Map<String, dynamic> inv(Map<String, dynamic> i) => {
            'id': Character.newId(),
            'name': i['name'],
            'kind': i['kind'] == 'consumable' ? 'consumable' : i['kind'],
            if (i['baseId'] != null && (i['kind'] != 'weapon' || e.weaponBase(i['baseId']) != null)) 'baseId': i['baseId'],
            'qty': 2,
            for (final k in const ['traitIds', 'consumable', 'grade', 'damage', 'damageType', 'category', 'level', 'rarity'])
              if (i[k] != null) k: i[k],
          };
      final weapons = catalog.where((i) => i['kind'] == 'weapon').toList();
      final armors = catalog.where((i) => i['kind'] == 'armor').toList();
      final shields = catalog.where((i) => i['kind'] == 'shield').toList();
      final thrown = catalog.where((i) => e.isThrownItem(i)).toList();
      final classes = e.classes;
      var n = 0;
      final failures = <String>[];
      for (final a in e.ancestries) {
        final heritages = [null, ...((a['heritages'] as List?) ?? const []).whereType<Map>()];
        for (final h in heritages) {
          // Um nível por combinação, alternando (1, 8, 20): cobre tudo sem
          // triplicar o tempo.
          for (final lv in [const [1, 8, 20][n % 3]]) {
            final cls = classes[n++ % classes.length];
            final c = e.createCharacter(name: 'T', ancestryId: '${a['id']}', classId: '${cls['id']}');
            c.heritageId = h?['id'] as String?;
            c.level = lv;
            final items = [
              for (var k = 0; k < 4; k++) inv(weapons[r.nextInt(weapons.length)]),
              if (armors.isNotEmpty) inv(armors[r.nextInt(armors.length)]),
              if (shields.isNotEmpty) inv(shields[r.nextInt(shields.length)]),
              for (var k = 0; k < 3; k++) inv(thrown[r.nextInt(thrown.length)]),
              {'id': Character.newId(), 'name': 'Arma sem base', 'kind': 'weapon', 'qty': 1},
              {'id': Character.newId(), 'name': 'Arma quebrada', 'kind': 'weapon', 'baseId': 'nao_existe', 'qty': 1},
            ];
            c.inventory.addAll(items);
            for (final slot in e.equipmentSlots) {
              final ok = items.where((i) => e.canEquip(slot, i, c)).toList();
              if (ok.isNotEmpty) e.equip(c, '${slot['id']}', '${ok[r.nextInt(ok.length)]['id']}');
            }
            final tag = '${a['id']}/${h?['id']}/${cls['id']}/$lv';
            try {
              e.derived(c);
              e.maxHp(c);
              e.currentAc(c);
              e.spellSlots(c);
              e.castingAbility(c);
              for (final mode in TableMode.values) {
                for (final cap in m.forCharacter(c, HotbarContext(mode: mode))) {
                  if (cap.kind == 'attack') {
                    for (var s = 0; s < 3; s++) {
                      e.attack(c, Map<String, dynamic>.from(cap.data['weapon'] as Map), strike: s);
                    }
                  } else if (cap.kind == 'item') {
                    final item = cap.data['item'] as Map<String, dynamic>;
                    e.isAttackItem(item) ? e.itemAttack(c, item) : e.throwAttack(c, item);
                    expect(e.canConsume(item) && e.isThrownItem(item), isFalse, reason: '$tag ${item['name']}');
                  }
                }
              }
              // Arremessar qualquer item do inventário (o botão "arremessar").
              for (final i in c.inventory) {
                e.throwAttack(c, i);
              }
            } catch (err, st) {
              failures.add('$tag: $err\n${st.toString().split('\n').take(4).join('\n')}');
            }
          }
        }
      }
      expect(failures, isEmpty, reason: failures.take(5).join('\n\n'));
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
