import 'package:flutter_test/flutter_test.dart';
import 'package:hub_augusto_vtt/table/jump.dart';
import 'package:hub_augusto_vtt/table/table_map.dart';

void main() {
  TableMap flat() => TableMap(id: 'm', name: 'M', width: 10, height: 5);
  List<JumpLanding> from(TableMap m, {int x = 2, int y = 2, int reach = 2, int height = 1}) =>
      jumpLandings(m, x: x, y: y, from: m.topLevel(x, y), reach: reach, height: height, fits: (_, _) => true);
  JumpLanding? at(List<JumpLanding> all, int x, int y) => all.where((l) => l.x == x && l.y == y).firstOrNull;

  test('dano de queda: metade da queda em pés, a partir de 4 níveis', () {
    expect(fallDamage(3), 0);
    expect(fallDamage(4), 10);
    expect(fallDamage(10), 25);
    expect(leapReach(25), 2);
    expect(leapReach(30), 3);
    expect(leapReach(10), 1);
    expect(leapHeight(-1), 1);
    expect(leapHeight(4), 3);
  });

  test('arco: sai do início, passa pelo topo e chega no fim', () {
    expect(arcHeight(0, 0, 0, 2), closeTo(0, 1e-9));
    expect(arcHeight(1, 0, 0, 2), closeTo(0, 1e-9));
    expect(arcHeight(0.5, 0, 0, 2), closeTo(2, 1e-9));
    expect(arcHeight(1, 0, 2, 2), closeTo(2, 1e-9), reason: 'subir até o topo do arco');
    expect(arcHeight(1, 5, -3, 6), closeTo(-3, 1e-9));
  });

  test('salto: alcance, abismo, plataforma, paredão e queda', () {
    final m = flat();
    var all = from(m);
    expect(at(all, 4, 2), isNotNull);
    expect(at(all, 5, 2), isNull, reason: 'fora do alcance');

    // Abismo no meio: pula por cima, mas não cai dentro.
    m.setElev(m.key(3, 2), TableMap.abyssLevel);
    all = from(m);
    expect(at(all, 4, 2), isNotNull);
    expect(at(all, 3, 2), isNull);

    // Plataforma de 2 níveis: com arco de 1 não sobe; com 2 sobe.
    m.setElev(m.key(3, 2), 0);
    m.setElev(m.key(4, 2), 2);
    expect(at(from(m), 4, 2), isNull);
    expect(at(from(m, height: 2), 4, 2)?.level, 2);

    // Paredão de 5 no caminho: o arco baixo bate, o alto passa.
    m.setElev(m.key(4, 2), 0);
    m.setElev(m.key(3, 2), 5);
    expect(at(from(m), 4, 2), isNull);
    expect(at(from(m, height: 6), 4, 2), isNotNull);

    // Descer de um platô de 6 sem rampa: cai 6 níveis (15 de dano).
    final d = flat();
    d.setElev(d.key(2, 2), 6);
    final down = at(from(d), 3, 2)!;
    expect(down.fall, 6);
    expect(down.damage, 15);
  });

  test('relevo de -10 a +50 salva e o formato antigo continua abrindo', () {
    final m = flat();
    m.setElev(m.key(0, 0), 50);
    m.setElev(m.key(1, 0), -10);
    m.setElev(m.key(2, 0), TableMap.abyssLevel);
    m.setElev(m.key(3, 0), 99); // passa do teto: fica em +50
    final back = TableMap.fromJson(m.toJson());
    expect(back.elevAt(0, 0), 50);
    expect(back.elevAt(1, 0), -10);
    expect(back.elevAt(2, 0), TableMap.abyssLevel);
    expect(back.deadlyAt(2, 0), isTrue);
    expect(back.elevAt(3, 0), 50);

    // Antigo: '0' = abismo (-4), '4' = 0, '7' = +3.
    final old = m.toJson()..remove('relief');
    old['relief'] = {'e': '07${'4' * 48}'};
    final o = TableMap.fromJson(old);
    expect(o.elevAt(0, 0), TableMap.abyssLevel);
    expect(o.elevAt(1, 0), 3);
    expect(o.elevAt(2, 0), 0);
  });
}
