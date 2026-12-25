/// Invisibilidade e percepção por observador.
///
/// A condição do alvo e o que cada observador sabe são dados separados: a
/// mesa (mestre) resolve uma vez por par observador–alvo e guarda o
/// resultado na campanha; cada jogador só desenha o que os seus tokens
/// conhecem (nada, pista de região, vulto fosco ou o token identificado).
library;

/// Perfis: leve (vulto fosco antes de detectar), parcial (só uma pista de
/// região na falha) e profundo (nada na falha).
const stealthProfiles = ['light', 'partial', 'deep'];

/// Métodos de detecção: valor fixo (10 + Percepção), rolagem secreta
/// automática (1d20 + Percepção) ou manual (só Buscar ou o mestre).
const stealthMethods = ['fixed', 'auto', 'manual'];

/// CD quando nem o token nem a ficha dizem outra.
const stealthDefaultDc = 18;

/// Alcance padrão do perfil, em casas (inclusivo).
const stealthDefaultRadius = 6;

/// Exploração: espera depois de perder o contato antes de rearmar o teste.
const stealthRearmMs = 10000;

class StealthConfig {
  const StealthConfig({
    this.profile = 'light',
    this.radius = stealthDefaultRadius,
    this.dc = 0,
    this.method = 'fixed',
    this.requireSight = true,
    this.breakOnAttack = false,
  });

  final String profile;
  final int radius;

  /// 0 = CD de Furtividade da ficha (10 + Furtividade) ou [stealthDefaultDc].
  final int dc;
  final String method;
  final bool requireSight;

  /// Atacar ou conjurar encerra a fonte (perfil frágil).
  final bool breakOnAttack;

  factory StealthConfig.fromJson(Map? j) {
    if (j == null) return const StealthConfig();
    final p = '${j['profile'] ?? 'light'}', m = '${j['method'] ?? 'fixed'}';
    return StealthConfig(
      profile: stealthProfiles.contains(p) ? p : 'light',
      radius: ((j['radius'] as num?) ?? stealthDefaultRadius).toInt().clamp(1, 60),
      dc: ((j['dc'] as num?) ?? 0).toInt().clamp(0, 60),
      method: stealthMethods.contains(m) ? m : 'fixed',
      requireSight: j['requireSight'] != false,
      breakOnAttack: j['breakOnAttack'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'profile': profile,
        'radius': radius,
        if (dc > 0) 'dc': dc,
        'method': method,
        if (!requireSight) 'requireSight': false,
        if (breakOnAttack) 'breakOnAttack': true,
      };

  StealthConfig copyWith({String? profile, int? radius, int? dc, String? method, bool? requireSight, bool? breakOnAttack}) => StealthConfig(
        profile: profile ?? this.profile,
        radius: radius ?? this.radius,
        dc: dc ?? this.dc,
        method: method ?? this.method,
        requireSight: requireSight ?? this.requireSight,
        breakOnAttack: breakOnAttack ?? this.breakOnAttack,
      );
}

/// O que um observador desenha do alvo.
enum StealthLook { none, region, frosted, identified }

/// Sucesso do teste no modo simples: total ≥ CD. Fixo usa 10 + Percepção
/// (nunca soma 10 duas vezes); automático usa o d20 já rolado; manual não
/// detecta sozinho.
bool stealthPass({required String method, required int perception, required int dc, int? d20}) => switch (method) {
      'fixed' => 10 + perception >= dc,
      'auto' => (d20 ?? 1) + perception >= dc,
      _ => false,
    };

/// Aparência para um observador: [eligible] = dentro do alcance e com a
/// visão exigida; [detected] = o teste deste contato passou.
StealthLook stealthLookFor(StealthConfig cfg, {required bool eligible, required bool detected}) {
  if (!eligible) return StealthLook.none; // sem pista atual: some o vulto
  if (detected) return StealthLook.identified;
  return switch (cfg.profile) {
    'light' => StealthLook.frosted,
    'partial' => StealthLook.region,
    _ => StealthLook.none,
  };
}

/// O melhor entre vários observadores do mesmo jogador.
StealthLook bestLook(Iterable<StealthLook> looks) =>
    looks.fold(StealthLook.none, (a, b) => b.index > a.index ? b : a);

/// Chave do registro de um par na campanha.
String stealthKey(String targetId, String observerId) => '$targetId|$observerId';

/// Um contato perdido volta a valer o teste? Combate: uma tentativa por
/// par e por rodada; exploração: espera [stealthRearmMs] sem contato.
bool stealthRearm(Map rec, {required bool combat, required int round, required int nowMs}) {
  final lost = (rec['lost'] as num?)?.toInt();
  if (lost == null) return false;
  if (combat) return ((rec['round'] as num?) ?? -1).toInt() != round;
  return nowMs - lost >= stealthRearmMs;
}
