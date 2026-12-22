import 'dart:math' show max;

import 'package:material_ui/material_ui.dart';

/// Leitura dos dados de combate de uma magia/ação, nos três sistemas:
/// área, alcance, se é ataque ou salvaguarda (e qual) e o dano.
class SpellInfo {
  SpellInfo(this.data);
  final Map<String, dynamic> data;

  static String _text(Object? v) => v is Map ? '${v['en'] ?? v.values.first}' : '${v ?? ''}';

  /// Rolagem de ataque (contra a CA do alvo).
  bool get isAttack => data['attack'] == true;

  /// Salvaguarda do alvo: id da defesa (fortitude/reflex/will ou str/dex...).
  String? get saveId {
    final s = data['save'];
    if (s is Map) return '${s['defense'] ?? s['ability'] ?? ''}'.toLowerCase();
    if (s is String && s.isNotEmpty) return s.toLowerCase();
    return null;
  }

  /// Salvaguarda "básica" (metade no sucesso).
  bool get halfOnSave {
    final s = data['save'];
    return s is Map && (s['basic'] == true || s['half'] == true);
  }

  // Campos de texto aceitam número (catálogo/ficha importada): nunca quebram.
  static String? _str(Object? v) => v == null ? null : (v is String ? v : '$v');
  Map? get _damage => data['damage'] is Map ? data['damage'] as Map : null;

  String? get damageDice => _str(_damage?['dice']);
  String? get damageType => _str(_damage?['type']);
  String? get healDice => _str(data['heal']);

  /// Área: tipo (burst, cone, emanation, line, sphere...) e tamanho em pés.
  String? get areaType => data['area'] is Map ? _str((data['area'] as Map)['type']) : null;
  int get areaFeet => data['area'] is Map ? num.tryParse('${(data['area'] as Map)['feet']}')?.toInt() ?? 0 : 0;
  bool get hasArea => areaType != null && areaFeet > 0;

  /// Área centrada em quem conjura (emanação, cone e linha saem do conjurador).
  bool get areaFromSelf => const {'emanation', 'cone', 'line'}.contains(areaType);

  /// Forma da área na mesa: cone e linha apontados a partir de quem conjura,
  /// cubo/quadrado como quadrado de lado igual ao tamanho, o resto (esfera,
  /// explosão, cilindro, círculo, emanação) como raio.
  String get areaShape => switch (areaType) {
        'cone' => 'cone',
        'line' => 'line',
        'cube' || 'square' || 'cuboid' => 'square',
        _ => 'burst',
      };

  /// Tamanho da área em casas de 1,5 m: raio, lado do quadrado ou comprimento.
  int get areaSquares => hasArea ? (areaFeet / 5).ceil().clamp(1, 60) : 0;

  /// Alcance em pés (0 = toque/pessoal). Lê "30 feet", "120 ft", "touch".
  int get rangeFeet {
    final r = _text(data['range']).toLowerCase();
    if (r.contains('touch') || r.contains('toque')) return 5;
    if (r.contains('self') || r.contains('pessoal')) return 0;
    final m = RegExp(r'(\d+)\s*(feet|foot|ft|pés|pes)').firstMatch(r);
    if (m != null) return int.parse(m.group(1)!);
    if (r.contains('mile')) return 5280;
    if (r.contains('sight') || r.contains('visão')) return 120;
    return 30;
  }

  /// Precisa escolher um alvo (ataque, salvaguarda com alvo, ou área a distância).
  bool get needsTarget => isAttack || saveId != null || damageDice != null || hasArea;
}

/// Magias que disfarçam quem conjura (condição Disfarce).
const disguiseSpells = {'illusory_disguise', 'focus_deceiver_s_cloak'};

/// Magias que deixam escuridão mágica ('dark') ou névoa ('fog') na área.
const areaFxSpells = {'darkness': 'dark', 'mist': 'fog', 'toxic_cloud': 'fog'};

/// Duração da magia em turnos (6 s cada); sem duração conhecida, 10 (1 min).
int spellRounds(Object? duration) {
  if (duration is num && duration > 0) return max(1, (duration / 6).round());
  final m = RegExp(r'(\d+)\s*(round|rodada|minute|minuto|hour|hora)').firstMatch('${duration ?? ''}'.toLowerCase());
  if (m == null) return 10;
  final n = int.parse(m[1]!);
  final u = m[2]!;
  return u.startsWith('r') ? n : (u.startsWith('min') ? n * 10 : n * 600);
}

/// Cor de cada tipo de dano (para destacar nos textos e nos resultados).
Color damageColor(String type) => switch (type.toLowerCase()) {
      'fire' || 'fogo' || 'ígneo' => const Color(0xFFFF8A2B), // laranja
      'cold' || 'frio' => const Color(0xFF7FEFFF), // ciano
      'electricity' || 'lightning' || 'elétrico' || 'eletricidade' || 'relâmpago' => const Color(0xFF4F9DFF), // azul
      'acid' || 'ácido' => const Color(0xFFD8F23F), // amarelo-esverdeado
      'poison' || 'veneno' => const Color(0xFF4FB548), // verde
      'sonic' || 'thunder' || 'sônico' || 'trovão' => const Color(0xFFB6A3FF),
      'force' || 'força' => const Color(0xFFFF4545), // vermelho
      'mental' || 'psychic' || 'psíquico' => const Color(0xFFFF7FD1),
      'necrotic' || 'void' || 'negative' || 'necrótico' || 'vazio' => const Color(0xFFA8FF5A), // verde ácido claro
      'radiant' || 'vitality' || 'positive' || 'radiante' || 'vital' => const Color(0xFFFFF1A8),
      'spirit' || 'espiritual' => const Color(0xFFA8E6E1),
      'bleed' || 'sangramento' => const Color(0xFFE0474C),
      _ => const Color(0xFFFFFFFF), // físicos e comuns: branco
    };

const damageWords = {
  'fire': 'fogo', 'cold': 'frio', 'electricity': 'eletricidade', 'lightning': 'relâmpago', 'acid': 'ácido', 'poison': 'veneno',
  'sonic': 'sônico', 'thunder': 'trovão', 'force': 'força', 'mental': 'mental', 'psychic': 'psíquico', 'necrotic': 'necrótico',
  'void': 'vazio', 'negative': 'negativo', 'radiant': 'radiante', 'vitality': 'vital', 'positive': 'positivo', 'spirit': 'espiritual',
  'bleed': 'sangramento', 'slashing': 'cortante', 'piercing': 'perfurante', 'bludgeoning': 'contundente',
};

/// Texto com os tipos de dano destacados nas cores deles.
TextSpan highlightDamage(String text, TextStyle base) {
  final words = {...damageWords.keys, ...damageWords.values}.toList()..sort((a, b) => b.length.compareTo(a.length));
  final re = RegExp('\\b(${words.map(RegExp.escape).join('|')})\\b', caseSensitive: false);
  final spans = <TextSpan>[];
  var last = 0;
  for (final m in re.allMatches(text)) {
    if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
    final w = m.group(0)!;
    spans.add(TextSpan(text: w, style: TextStyle(color: damageColor(w), fontWeight: FontWeight.w700)));
    last = m.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
  return TextSpan(style: base, children: spans);
}
