import 'dart:math';

import 'table_map.dart';

/// Salto em arco sobre o relevo. Um nível de relevo é um "bloco" em cima do
/// outro: 1 casa de altura (1,5 m / 5 pés).

/// Queda a partir de quantos níveis causa dano.
const fallDamageLevels = 4;

/// Dano de queda (regra do sistema): metade da queda em pés, a partir de
/// [fallDamageLevels] níveis. 0 abaixo disso.
int fallDamage(int levels) => levels < fallDamageLevels ? 0 : levels * 5 ~/ 2;

/// Distância do salto em casas pelo Deslocamento: Saltar alcança 10 pés
/// (15 com Deslocamento 30+); abaixo de 15 pés, só 1 casa.
int leapReach(int speedFeet) => speedFeet >= 30 ? 3 : (speedFeet >= 15 ? 2 : 1);

/// Altura máxima do arco em níveis pela Força: 1, e +1 a cada 2 de FOR.
int leapHeight(int strMod) => 1 + max(0, strMod) ~/ 2;

/// Uma chegada possível do salto.
class JumpLanding {
  const JumpLanding({required this.x, required this.y, required this.level, required this.peak, required this.from});
  final int x, y;

  /// Nível do chão onde cai.
  final int level;

  /// Nível mais alto do arco.
  final int peak;

  /// Nível de onde saltou.
  final int from;

  /// Níveis caídos (do ponto de onde saltou até o chão de chegada).
  int get fall => max(0, from - level);

  int get damage => fallDamage(fall);
}

/// Altura do arco na fração [s] (0 a 1) do caminho: parábola que sai de
/// [from], chega em [to] e tem o ponto mais alto em [peak] (to <= peak).
double arcHeight(double s, int from, int to, int peak) {
  final h = (peak - from).toDouble();
  final d = (to - from).toDouble();
  if (h <= 0) return from + d * s;
  // z(s) = from + b·s − k·s², com o vértice em [peak].
  final k = (2 * h - d) + 2 * sqrt(max(0, h * (h - d)));
  if (k <= 0) return from + d * s;
  final b = d + k;
  return from + b * s - k * s * s;
}

/// Casas onde o salto pode terminar, saindo de ([x],[y]) no nível [from]
/// com alcance [reach] casas e arco de até [height] níveis acima da saída.
/// No meio do caminho nada pode passar acima do arco (relevo), nem ter muro
/// ou tile sólido; lava, água e abismos são pulados. A chegada precisa
/// caber o token ([fits]: tiles, outros tokens), não ser abismo/morte e não
/// ficar acima do ponto mais alto do arco.
List<JumpLanding> jumpLandings(
  TableMap map, {
  required int x,
  required int y,
  required int from,
  required int reach,
  required int height,
  required bool Function(int x, int y) fits,
  String size = 'medium',
}) {
  final peak = from + (height < 1 ? 1 : height);
  final out = <JumpLanding>[];
  for (var ty = y - reach; ty <= y + reach; ty++) {
    for (var tx = x - reach; tx <= x + reach; tx++) {
      if ((tx == x && ty == y) || !map.inside(tx, ty)) continue;
      if (map.distance(x, y, tx, ty) > reach) continue;
      if (map.deadlyAt(tx, ty) || !fits(tx, ty)) continue;
      final to = map.topLevel(tx, ty);
      if (to > peak) continue;
      if (!_arcClear(map, x, y, tx, ty, from, to, peak, size)) continue;
      out.add(JumpLanding(x: tx, y: ty, level: to, peak: peak, from: from));
    }
  }
  return out;
}

bool _arcClear(TableMap map, int x0, int y0, int x1, int y1, int from, int to, int peak, String size) {
  final path = map.line(x0, y0, x1, y1);
  final n = path.length - 1;
  for (var i = 1; i <= n; i++) {
    final p = path[i], q = path[i - 1];
    if (map.stepBlocked(q.x, q.y, p.x, p.y, size: size)) return false;
    if (i == n) break;
    // No ar: passa por cima de lava, baú e abismo, mas não de sólidos.
    if (!map.canEnter(p.x, p.y, size: size, fly: true, flyWalls: false)) return false;
    if (map.topLevel(p.x, p.y) > arcHeight(i / n, from, to, peak) + 1e-6) return false;
  }
  return true;
}
