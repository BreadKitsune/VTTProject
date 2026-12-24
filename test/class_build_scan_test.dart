import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/games/game_system.dart';
import 'package:hub_augusto_vtt/rules/ancestry_rules.dart';
import 'package:hub_augusto_vtt/rules/catalog_build.dart';
import 'package:hub_augusto_vtt/rules/rules_engine.dart';

import 'game_data.dart';

/// Toda classe do PF2e e do SF2e passa da etapa de classe e das perícias
/// escolhendo como o assistente (José, 24/12: o Mecânico travava).
void main() {
  for (final id in const ['pf2e', 'sf2e']) {
    final e = RulesEngine(GameSystem.fromJson(gameJson(id, 'system.json'), source: GameSource.bundled, origin: id));
    for (final cls in e.classes) {
      test('$id: ${cls['id']} completa classe e perícias', () {
        final b = <String, dynamic>{'classId': cls['id'], 'choices': <String, dynamic>{}};
        final keys = e.keyAttributes('${cls['id']}');
        b['keyAttr'] = keys.isEmpty ? null : keys.first;
        final problems = <String>[];
        for (final axis in ((cls['choiceAxes'] as List?) ?? const []).whereType<Map>()) {
          if (((axis['level'] as num?) ?? 1) > 1) continue;
          final opts = ((axis['options'] as List?) ?? const []).whereType<Map>().toList();
          final need = (axis['pick'] as num?)?.toInt() ?? 1;
          if (opts.length < need) problems.add('eixo ${axis['id']}: ${opts.length} opções < $need');
          (b['choices'] as Map)['classAxis:${axis['id']}'] = [for (final o in opts.take(need)) '${o['id']}'];
        }
        // Escolhas das características da classe: as primeiras, como o editor.
        for (var round = 0; round < 6; round++) {
          final c = e.materializeBuild(b);
          final open = [for (final ch in e.grantChoices(c)) if (!ch.done && ch.options.isNotEmpty) ch];
          if (open.isEmpty) break;
          for (final ch in open) {
            e.setChoice(c, ch.source, ch.group, [for (final o in ch.options.take(ch.count)) '${o['id']}']);
          }
          b['choices'] = {...c.choices};
        }
        final issues = e.buildIssues(b, 'class');
        problems.addAll(issues.map((i) => 'classe ${i.code} ${i.args}'));
        expect(problems, isEmpty, reason: problems.join('; '));
      });
    }
  }
}
