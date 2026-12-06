import 'dart:ui' show VoidCallback;

import '../table/table_map.dart';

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
    this.chance,
    this.chanceLabel,
    this.needsSight = false,
    this.rollMode = 0,
    this.rollModeFor,
    this.blockReason,
    this.onCancel,
  });

  /// Vantagem/desvantagem contra este alvo (relevo); null = [rollMode].
  final int Function(MapToken target)? rollModeFor;

  /// Motivo para não poder atacar este alvo (ex.: corpo a corpo entre
  /// níveis de relevo diferentes); null = pode.
  final String? Function(MapToken target)? blockReason;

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

  /// Chance (0 a 1) de dar certo contra o alvo; null quando não se aplica.
  final double? Function(MapToken target)? chance;

  /// Texto junto da porcentagem ("acerto", "falha no teste").
  final String? chanceLabel;

  final void Function(List<MapToken> targets) onConfirm;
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
