import 'dart:ui' show Offset, VoidCallback;

import '../table/jump.dart';
import '../table/table_map.dart';

/// Salto pedido pela hotbar: a mesa acende as casas de chegada e o arco.
class JumpSpec {
  const JumpSpec({required this.reach, required this.height, required this.onLand});

  /// Alcance em casas e altura máxima do arco em níveis.
  final int reach, height;

  /// O token já está na casa de chegada (dano de queda e registro).
  final void Function(JumpLanding landing) onLand;
}

/// Pedido de alvo vindo da hotbar (ataque, magia): a mesa desenha o alcance
/// em volta do token de quem age e o jogador escolhe o alvo (ou a área).
/// Primeiro clique: destaca o alvo e mostra a chance; segundo: confirma.
class TargetRequest {
  TargetRequest({
    required this.actorTokenId,
    required this.label,
    required this.rangeSquares,
    required this.onConfirm,
    this.areaRadius = 0,
    this.areaFromSelf = false,
    this.areaShape = 'burst',
    this.areaWidth = 1,
    this.chance,
    this.chanceLabel,
    this.needsSight = false,
    this.rollMode = 0,
    this.rollModeFor,
    this.blockReason,
    this.invalidReason,
    this.allowSelf = false,
    this.onCancel,
    this.jump,
    this.onAreaCells,
    this.maxTargets = 1,
    this.repeatTargets = false,
  });

  /// Magia de vários alvos (José, 31/12): quantos o jogador pode escolher.
  /// Com mais de 1, cada clique marca um alvo e o aviso "Alvos selecionados"
  /// no topo confirma.
  final int maxTargets;

  /// O mesmo alvo pode ser escolhido mais de uma vez (fragmentos da Rajada
  /// de Força): [onConfirm] recebe o token repetido.
  final bool repeatTargets;

  /// Área confirmada: as casas (chaves do mapa), para efeitos que ficam no
  /// chão (escuridão, névoa).
  final void Function(Set<int> cells)? onAreaCells;

  /// Salto: em vez de alvo, escolhe a casa de chegada.
  final JumpSpec? jump;

  /// Vantagem/desvantagem contra este alvo (relevo); null = [rollMode].
  final int Function(MapToken target)? rollModeFor;

  /// Motivo para não poder atacar este alvo (ex.: corpo a corpo entre
  /// níveis de relevo diferentes); null = pode.
  final String? Function(MapToken target)? blockReason;

  /// O alvo não serve para a ação (ex.: Curar Animal num humanoide): o
  /// token ganha um X vermelho durante a mira e não pode ser escolhido; na
  /// área, fica de fora. null = serve.
  final String? Function(MapToken target)? invalidReason;

  /// Quem age pode ser o próprio alvo (magias de cura).
  final bool allowSelf;

  /// Cancelado sem confirmar: devolve o que a ação gastou (ação, espaço de
  /// magia, usos de item).
  final VoidCallback? onCancel;

  /// 1 = quem age tem vantagem (seta verde para cima), -1 = desvantagem
  /// (seta vermelha para baixo), 0 = normal.
  final int rollMode;

  /// Precisa de linha de visão: uma linha pontilhada liga quem age ao alvo
  /// e, se um sólido estiver no caminho, a ação não pode ser confirmada.
  final bool needsSight;

  final String actorTokenId;
  final String label;

  /// Alcance em casas (0 = só a própria casa/área em volta).
  final int rangeSquares;

  /// Raio da área em casas (0 = alvo único).
  final int areaRadius;

  /// Área sai de quem conjura (emanação, cone, linha).
  final bool areaFromSelf;

  /// Forma da área: 'burst' (raio em volta de um ponto ou de quem age),
  /// 'square' (cubo/quadrado de [areaRadius] casas de lado), 'cone' ou 'line'
  /// (saem de quem age; o clique aponta a direção e [areaRadius] é o
  /// comprimento em casas).
  final String areaShape;

  /// Largura da linha em casas.
  final int areaWidth;

  /// A área é apontada (cone ou linha) em vez de posicionada.
  bool get aimed => areaShape == 'cone' || areaShape == 'line';

  /// Chance (0 a 1) de dar certo contra o alvo; null quando não se aplica.
  final double? Function(MapToken target)? chance;

  /// Texto junto da porcentagem ("acerto", "falha no teste").
  final String? chanceLabel;

  final void Function(List<MapToken> targets) onConfirm;
}

/// O ponto [p] (pixels) está no cone/linha que sai de [origin] rumo a
/// [aim]? [length] é o comprimento em casas de [cell] pixels. Cone:
/// a largura em cada ponto é igual à distância até a origem. Linha: largura
/// [width] casas.
bool inAimedArea(String shape, Offset origin, Offset aim, Offset p,
    {required double length, required double cell, double width = 1}) {
  final dir = aim - origin;
  final dl = dir.distance;
  if (dl < 1e-6) return false;
  final ux = dir.dx / dl, uy = dir.dy / dl;
  final vx = p.dx - origin.dx, vy = p.dy - origin.dy;
  final along = vx * ux + vy * uy;
  if (along <= cell * 0.25 || along > length * cell + cell * 0.01) return false;
  final across = (vx * uy - vy * ux).abs();
  if (shape == 'line') return across <= width * cell / 2;
  return across <= along / 2 + cell * 0.01;
}

/// Chance de acertar um ataque: d20 + [bonus] contra [ac]. O 1 natural
/// sempre erra e o 20 natural sempre acerta (de 5% a 95%).
double attackChance(int bonus, int ac) {
  var hits = 0;
  for (var face = 2; face <= 19; face++) {
    if (face + bonus >= ac) hits++;
  }
  return (hits + 1) / 20; // +1: o 20 natural
}

/// Chance de o alvo falhar a salvaguarda: d20 + [saveBonus] contra [dc].
double saveFailChance(int saveBonus, int dc) {
  var fails = 0;
  for (var face = 2; face <= 19; face++) {
    if (face + saveBonus < dc) fails++;
  }
  return (fails + 1) / 20; // +1: o 1 natural
}

/// Chance com vantagem (melhor de 2 d20) ou desvantagem (pior de 2).
double withRollMode(double p, int mode) => mode > 0 ? 1 - (1 - p) * (1 - p) : (mode < 0 ? p * p : p);
