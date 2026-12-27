import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';
import 'package:hub_augusto_vtt/ui/sheet/ancestry_images.dart';
import 'game_data.dart';

void main() {
  Set<String> bundled(String sys) => {
        for (final f in Directory('assets/races/$sys').listSync().whereType<File>())
          'assets/races/$sys/${f.uri.pathSegments.last}',
      };

  for (final sys in ['pf2e', 'sf2e']) {
    test('$sys: imagens das ancestralidades encontradas pelo id, apelido ou nome', () {
      final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json'), source: GameSource.bundled, origin: sys));
      final assets = bundled(sys);
      final found = <String>{};
      final missing = <String>[];
      for (final a in e.ancestries) {
        final imgs = AncestryImages.imagesFor(sys, a, assets);
        if (imgs.isEmpty) {
          missing.add('${a['id']}');
        } else {
          found.add(imgs.first.$1);
        }
      }
      // ignore: avoid_print
      print('$sys: ${found.length} com imagem; sem imagem: ${missing.join(', ')}');
      final unused = assets.where((p) => !found.contains(p) && !p.contains(RegExp(r'-human\.png$'))).toList();
      expect(unused, isEmpty, reason: 'imagens sem ancestralidade correspondente');
    });
  }

  for (final sys in ['pf2e', 'sf2e']) {
    test('$sys: todas as classes têm imagem e nenhuma imagem sobra', () {
      final e = RulesEngine(GameSystem.fromJson(gameJson(sys, 'system.json'), source: GameSource.bundled, origin: sys));
      final assets = {
        for (final f in Directory('assets/classes/$sys').listSync().whereType<File>()) 'assets/classes/$sys/${f.uri.pathSegments.last}',
      };
      final used = <String>{};
      final missing = <String>[];
      for (final c in e.classes) {
        final imgs = AncestryImages.imagesFor(sys, c, assets, folder: 'classes');
        if (imgs.isEmpty) missing.add('${c['id']}');
        used.addAll(imgs.map((i) => i.$1));
      }
      expect(missing, isEmpty, reason: 'classes sem imagem');
      expect(assets.difference(used), isEmpty, reason: 'imagens sem classe');
    });
  }

  test('variantes vêm depois da principal, com rótulo', () {
    final imgs = AncestryImages.imagesFor('pf2e', {'id': 'kitsune'}, {'assets/races/pf2e/kitsune.png', 'assets/races/pf2e/kitsune-human.png'});
    expect(imgs, [('assets/races/pf2e/kitsune.png', null), ('assets/races/pf2e/kitsune-human.png', 'human')]);
    expect(AncestryImages.slug('Animal Desperto_x'), 'animal-desperto-x');
    expect(AncestryImages.imagesFor('pf2e', {'id': 'animal_desperto', 'aliases': ['awakened_animal']}, {'assets/races/pf2e/awakened-animal.png'}), hasLength(1));
  });
}
