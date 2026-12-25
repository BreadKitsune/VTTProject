import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/stealth.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';
import 'package:hub_augusto_vtt/ui/table/stealth_veil.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('percepção fixa: A (+9) identifica, D (+6) vê o vulto no perfil leve (CD 18)', () {
    const cfg = StealthConfig();
    final a = stealthPass(method: 'fixed', perception: 9, dc: 18);
    final d = stealthPass(method: 'fixed', perception: 6, dc: 18);
    expect(a, isTrue);
    expect(d, isFalse);
    expect(stealthLookFor(cfg, eligible: true, detected: a), StealthLook.identified);
    expect(stealthLookFor(cfg, eligible: true, detected: d), StealthLook.frosted);
    // Profundo: na falha, nada; parcial: só a região.
    expect(stealthLookFor(cfg.copyWith(profile: 'deep'), eligible: true, detected: false), StealthLook.none);
    expect(stealthLookFor(cfg.copyWith(profile: 'partial'), eligible: true, detected: false), StealthLook.region);
    // Fora do alcance ou atrás da parede: sem pista atual.
    expect(stealthLookFor(cfg, eligible: false, detected: true), StealthLook.none);
  });

  test('teste secreto: 9 e 10 com +8 contra CD 18 dão falha e sucesso; manual nunca detecta sozinho', () {
    expect(stealthPass(method: 'auto', perception: 8, dc: 18, d20: 9), isFalse);
    expect(stealthPass(method: 'auto', perception: 8, dc: 18, d20: 10), isTrue);
    expect(stealthPass(method: 'manual', perception: 30, dc: 5), isFalse);
  });

  test('rearmar: combate uma vez por rodada; exploração depois de 10 s sem contato', () {
    final rec = {'ok': false, 'round': 2, 'lost': 1000};
    expect(stealthRearm(rec, combat: true, round: 2, nowMs: 99999), isFalse);
    expect(stealthRearm(rec, combat: true, round: 3, nowMs: 0), isTrue);
    expect(stealthRearm(rec, combat: false, round: 2, nowMs: 5000), isFalse);
    expect(stealthRearm(rec, combat: false, round: 2, nowMs: 11000), isTrue);
    expect(stealthRearm({'ok': true, 'round': 1}, combat: true, round: 5, nowMs: 0), isFalse);
  });

  test('melhor visão entre vários tokens do jogador e configuração salva no token', () {
    expect(bestLook([StealthLook.none, StealthLook.frosted, StealthLook.region]), StealthLook.frosted);
    expect(bestLook(const []), StealthLook.none);
    final t = MapToken(id: 't', name: 'T', x: 1, y: 2, stealth: const StealthConfig(profile: 'deep', radius: 4, dc: 20, method: 'auto', breakOnAttack: true).toJson());
    final back = MapToken.fromJson(t.toJson());
    final cfg = StealthConfig.fromJson(back.stealth);
    expect([cfg.profile, cfg.radius, cfg.dc, cfg.method, cfg.breakOnAttack, cfg.requireSight], ['deep', 4, 20, 'auto', true, true]);
    // Valores estranhos caem no padrão.
    final bad = StealthConfig.fromJson({'profile': 'x', 'method': 'y', 'radius': -3});
    expect([bad.profile, bad.method, bad.radius], ['light', 'fixed', 1]);
    expect(MapToken.fromJson(MapToken(id: 'n', name: 'N', x: 0, y: 0).toJson()).stealth, isNull);
  });

  testWidgets('vulto fosco e pista de região desenham sem erro', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Stack(children: [
        Positioned(left: 0, top: 0, width: 64, height: 64, child: FrostedVeil()),
        Positioned(left: 80, top: 0, width: 192, height: 192, child: RegionHint()),
      ]),
    ));
    expect(find.byType(FrostedVeil), findsOneWidget);
    expect(find.byType(RegionHint), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
