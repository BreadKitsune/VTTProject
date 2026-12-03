import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// O preço em moeda base (pc no PF2e/5e, créditos no SF2e) tem que bater
/// com o texto do preço ("1 gp, 5 sp").
void main() {
  const values = {'cp': 1, 'sp': 10, 'gp': 100, 'pp': 1000};
  for (final id in ['pf2e', 'dnd5e']) {
    test('preços do $id batem com o texto', () {
      final items = (jsonDecode(File('games/$id/_items.json').readAsStringSync()) as Map)['items'] as List;
      var checked = 0;
      for (final i in items.whereType<Map>()) {
        final text = '${i['priceText'] ?? ''}';
        if (i['price'] == null || text.contains('per')) continue;
        final parts = RegExp(r'([\d,]+)\s*(cp|sp|gp|pp)').allMatches(text).toList();
        if (parts.isEmpty) continue;
        final total = parts.fold<int>(0, (a, m) => a + int.parse(m[1]!.replaceAll(',', '')) * values[m[2]]!);
        expect(i['price'], total, reason: '${i['id']}: $text');
        checked++;
      }
      expect(checked, greaterThan(20));
    });
  }
}
