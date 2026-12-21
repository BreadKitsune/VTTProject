import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/combat/spell_info.dart';
import 'package:hub_augusto_vtt/rules/character.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/items/item_icons.dart';

TableMap blank([int w = 30, int h = 10]) => TableMap(id: 'm', name: 'M', width: w, height: h);
TableMap roundTrip(TableMap m) => TableMap.fromJson(jsonDecode(jsonEncode(m.toJson())) as Map<String, dynamic>);
MapToken tok(int x, int y, {int dv = 0, int devil = 0}) =>
    MapToken(id: 't$x$y', name: 'T', x: x, y: y, darkvision: dv, devilSight: devil);

Map<String, dynamic> torch({bool lit = true}) => {
      'id': 'tor',
      'name': 'Tocha',
      'tags': ['gear', 'tool', 'light', 'torch'],
      'light': {'radius': 4, 'flame': true, 'lit': lit},
    };

void main() {
  group('fontes de luz', () {
    test('luz equipada acesa vai para o personagem; água apaga chama, cristal não', () {
      final c = Character(id: 'c', name: 'C');
      final crystal = {
        'id': 'cri',
        'name': 'Lamparina de cristal',
        'tags': ['light'],
        'light': {'radius': 8, 'flame': false, 'lit': true},
      };
      c.inventory.addAll([torch(), crystal]);
      expect(c.heldLight, 0); // nada equipado
      c.equipped['mainHand'] = 'tor';
      expect(c.heldLight, 4);
      c.equipped['offHand'] = 'cri';
      expect(c.heldLight, 8);
      expect(douseFlames(c), 1);
      expect(lightOf(c.item('tor')!)!.lit, isFalse);
      expect(lightOf(c.item('cri')!)!.lit, isTrue);
      c.equipped.remove('offHand');
      expect(c.heldLight, 0);
    });

    test('reacender precisa de óleo e isqueiro e gasta 1 óleo', () {
      final c = Character(id: 'c', name: 'C');
      final t = torch(lit: false);
      c.inventory.add(t);
      expect(relightWithOil(c, t), isFalse);
      c.inventory.add({'id': 'o', 'name': 'Oil (1 pint)', 'tags': ['consumable', 'oil'], 'qty': 2});
      expect(relightWithOil(c, t), isFalse); // falta o isqueiro
      c.inventory.add({'id': 'f', 'name': 'Flint and Steel', 'tags': ['gear', 'lighter']});
      expect(relightWithOil(c, t), isTrue);
      expect(lightOf(t)!.lit, isTrue);
      expect(c.item('o')!['qty'], 1);
      // "Oil of Potency" não é óleo de lamparina.
      expect(isOilItem({'name': 'Oil of Potency'}), isFalse);
    });

    test('tocha antiga (só o nome) acende como tocha', () {
      expect(lightOf({'name': 'Torch'}), (radius: 4, flame: true, lit: true));
      final t = <String, dynamic>{'name': 'Torch'};
      setLit(t, false);
      expect(lightOf(t)!.lit, isFalse);
    });

    test('ícones: tocha acesa/apagada, lamparinas, lanternas, óleo e isqueiro', () {
      expect(defaultItemIconPath(torch(), system: 'pf2e'), 'assets/icons/items/pf2e/tocha.png');
      expect(defaultItemIconPath(torch(lit: false), system: 'pf2e'), 'assets/icons/items/lighting/tocha-apagada.png');
      expect(
          defaultItemIconPath({'name': 'Lamparina a óleo', 'light': {'radius': 6, 'flame': true}}, system: 'pf2e'),
          'assets/icons/items/lighting/lamparina-oleo.png');
      expect(
          defaultItemIconPath({'name': 'Lamparina de cristal', 'light': {'radius': 8, 'flame': false}}, system: 'pf2e'),
          'assets/icons/items/lighting/lamparina-cristal.png');
      expect(defaultItemIconPath({'name': 'Lanterna', 'light': {'radius': 4}}, system: 'sf2e'),
          'assets/icons/items/lighting/lanterna-sci-fi.png');
      expect(defaultItemIconPath({'name': 'Lanterna de cristal', 'light': {'radius': 8}}, system: 'sf2e'),
          'assets/icons/items/lighting/lanterna-cristal.png');
      expect(defaultItemIconPath({'name': 'Oil (1 pint)', 'tags': ['oil']}, system: 'pf2e'),
          'assets/icons/items/lighting/frasco-oleo.png');
      expect(defaultItemIconPath({'name': 'Flint and Steel', 'tags': ['lighter']}, system: 'pf2e'),
          'assets/icons/items/lighting/isqueiro-medieval.png');
      // Lanterna do catálogo do PF2e (sem dados de luz): lamparina a óleo.
      expect(defaultItemIconPath({'name': 'Twilight Lantern', 'uuid': 'Compendium.pf2e.x'}),
          'assets/icons/items/lighting/lamparina-oleo.png');
    });

    test('tocha equipada clareia 4 casas mesmo na penumbra do ambiente', () {
      final m = blank()..ambient = Ambient.dim;
      final t = tok(5, 5)..itemLight = 4;
      m.tokens.add(t);
      final l = lightLevels(m);
      expect(lightBand(l[m.key(5, 5)]), 'bright');
      expect(lightBand(l[m.key(8, 5)]), 'bright'); // 3 casas adiante: ainda plena
      expect(lightBand(l[m.key(9, 5)]), 'dim');
    });

    test('token: luz das fontes equipadas soma com as outras e é salva', () {
      final t = tok(0, 0)..itemLight = 6;
      expect(t.light, 6);
      t.lightRadius = 8;
      expect(t.light, 8);
      final back = MapToken.fromJson(jsonDecode(jsonEncode(t.toJson())) as Map<String, dynamic>);
      expect(back.itemLight, 6);
    });
  });

  group('visão', () {
    test('visão no escuro: casas sem luz ficam em preto e branco', () {
      final m = blank()..ambient = Ambient.dark;
      final v = tok(2, 2, dv: 6);
      final light = lightLevels(m);
      final vis = visibleCells(m, [v], light: light);
      expect(vis.contains(m.key(6, 2)), isTrue);
      expect(vis.contains(m.key(12, 2)), isFalse);
      final mono = monoCells(m, [v], vis, light);
      expect(mono.contains(m.key(6, 2)), isTrue);
      expect(mono.contains(m.key(3, 2)), isFalse); // a casa ao lado tem cor
    });

    test('visão verdadeira: vê o escuro em cor normal', () {
      final m = blank()..ambient = Ambient.dark;
      final v = tok(2, 2, dv: 6)..trueSight = 4;
      final light = lightLevels(m);
      final vis = visibleCells(m, [v], light: light);
      expect(vis.contains(m.key(5, 2)), isTrue);
      expect(trueSightCells(m, [v], vis).contains(m.key(5, 2)), isTrue);
      final mono = monoCells(m, [v], vis, light);
      expect(mono.contains(m.key(5, 2)), isFalse); // na visão verdadeira: cor
      expect(mono.contains(m.key(8, 2)), isTrue); // só visão no escuro: cinza
    });

    test('visões dos sentidos da criatura/ancestralidade', () {
      var v = sightFromSenses(parseSensesText('darkvision, scent (imprecise) 30 feet,  truesight '));
      expect(v, (dark: 24, devil: 0, truth: 12));
      v = sightFromSenses(parseSensesText('greater darkvision'));
      expect(v, (dark: 24, devil: 24, truth: 0));
      v = sightFromSenses(parseSensesText('darkvision 60 feet, low-light vision'));
      expect(v, (dark: 12, devil: 0, truth: 0));
      v = sightFromSenses([('darkvision', null), ('truesight', 30)]);
      expect(v, (dark: 24, devil: 0, truth: 6));
    });

    test('penumbra: visão comum só até 8 casas; visão na penumbra vê tudo', () {
      final m = blank()..ambient = Ambient.dim;
      final v = tok(1, 1);
      final light = lightLevels(m);
      final vis = visibleCells(m, [v], light: light);
      expect(vis.contains(m.key(9, 1)), isTrue);
      expect(vis.contains(m.key(20, 1)), isFalse);
      final night = visibleCells(m, [v], light: light, lowLight: (_) => true);
      expect(night.contains(m.key(20, 1)), isTrue);
    });

    test('escuridão mágica: tapa a visão, visão do diabo atravessa, dentro só a casa ao lado', () {
      final m = blank()..addFx('dark', [for (var y = 0; y < 10; y++) m0key(10, y)]);
      final v = tok(5, 5);
      var vis = visibleCells(m, [v]);
      expect(vis.contains(m.key(10, 5)), isFalse); // a escuridão em si
      expect(vis.contains(m.key(15, 5)), isFalse); // atrás dela
      expect(vis.contains(m.key(8, 5)), isTrue);
      final devil = tok(5, 5, devil: 12);
      vis = visibleCells(m, [devil]);
      expect(vis.contains(m.key(10, 5)), isTrue);
      expect(vis.contains(m.key(15, 5)), isTrue);
      final inside = tok(10, 5);
      vis = visibleCells(m, [inside]);
      expect(vis.contains(m.key(11, 5)), isTrue);
      expect(vis.contains(m.key(13, 5)), isFalse);
    });

    test('névoa: nem a visão do diabo atravessa', () {
      final m = blank()..addFx('fog', [m0key(10, 5)]);
      final vis = visibleCells(m, [tok(5, 5, devil: 20)]);
      expect(vis.contains(m.key(10, 5)), isFalse);
      expect(vis.contains(m.key(14, 5)), isFalse);
    });

    test('efeitos de magia acabam pelos turnos e são salvos', () {
      final m = blank();
      m.addFx('dark', [1, 2, 3], rounds: 2);
      m.addFx('fog', [4]);
      final back = roundTrip(m);
      expect(back.darkCells.keys, containsAll([1, 2, 3]));
      expect(back.fogCells.keys, [4]);
      expect(m.tickFx(), isFalse);
      expect(m.tickFx(), isTrue);
      expect(m.darkCells, isEmpty);
      expect(m.fogCells.keys, [4]); // sem duração: fica até o mestre apagar
      expect(spellRounds(60), 10);
      expect(spellRounds('1 minute'), 10);
      expect(spellRounds(null), 10);
    });
  });

  test('patrulha anda no máximo o deslocamento por ação, sem atravessar bloqueio', () {
    final m = blank();
    final t = tok(0, 0);
    expect(patrolStep(m, t, const Point(20, 0), 5, ok: (_, _) => true, free: (_, _) => true), const Point(5, 0));
    expect(patrolStep(m, t, const Point(3, 0), 5, ok: (_, _) => true, free: (_, _) => true), const Point(3, 0));
    // Parede na casa 2: para na 1.
    expect(patrolStep(m, t, const Point(20, 0), 5, ok: (x, _) => x != 2, free: (_, _) => true), const Point(1, 0));
    // Casa 3 ocupada (alvo): fica na 2.
    expect(patrolStep(m, t, const Point(3, 0), 5, ok: (_, _) => true, free: (x, _) => x != 3), const Point(2, 0));
    expect(Uint8List(0), isEmpty);
  });
}

int m0key(int x, int y) => y * 30 + x;
