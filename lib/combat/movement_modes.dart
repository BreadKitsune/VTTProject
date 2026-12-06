import '../rules/character.dart';
import '../rules/rules_engine.dart';
import '../table/table_map.dart';

/// Modos de movimento além de andar: voar, nadar, escalar e cavar.
///
/// Cada modo que a criatura tem vira uma ação na hotbar. Ela não gasta ações
/// do turno: troca o deslocamento que resta pelo do modo (regra da 5e: o que
/// já foi andado sai do novo deslocamento). No PF2e/SF2e, onde o movimento
/// vem das ações, trocar com movimento sobrando é grátis (proporcional); sem
/// movimento, o modo funciona como um Caminhar com aquele deslocamento.
///
/// No mapa: voar passa por cima do relevo, de abismos e do que é
/// intransitável em terra e não paga terreno difícil; escalar e cavar
/// atravessam os desníveis do relevo; nadar não paga terreno difícil dos
/// líquidos.
const moveModes = ['fly', 'swim', 'climb', 'burrow'];

/// Ícone de cada modo (assets/icons/actions).
const moveModeIcons = {
  'walk': 'actions/mover_se_ou_deslocar_se',
  'fly': 'actions/voar',
  'swim': 'actions/nadar',
  'climb': 'actions/escalar',
  'burrow': 'actions/cavar',
};

/// Prefixo da tag da ficha que guarda o modo atual (ex.: 'move:fly').
const moveTagPrefix = 'move:';

final _modeWord = RegExp(r'(fly|flying|swim|swimming|climb|climbing|burrow|burrowing)', caseSensitive: false);

String _mode(String word) {
  final w = word.toLowerCase();
  if (w.startsWith('fly') || w.startsWith('flying')) return 'fly';
  if (w.startsWith('swim')) return 'swim';
  if (w.startsWith('climb')) return 'climb';
  return 'burrow';
}

/// Deslocamentos citados num texto, em pés por modo. -1 = "igual ao seu
/// deslocamento". Entende "walk 30 ft., fly 60 ft.", "25 feet, fly 25 feet",
/// "a fly Speed of 15 feet", "swimming speed equal to your walking speed".
Map<String, int> parseSpeeds(String text) {
  final out = <String, int>{};
  final t = text.replaceAll('’', "'");
  void put(String mode, int ft) {
    final old = out[mode];
    if (old == null || (ft > old && old != -1) || (old == -1 && ft > 0)) out[mode] = ft;
  }

  // Bestiário: "fly 30 ft." / "fly 25 feet".
  for (final m in RegExp(r'\b(fly|swim|climb|burrow)\s+(\d+)\s*(?:ft|feet|foot)', caseSensitive: false).allMatches(t)) {
    put(_mode(m[1]!), int.parse(m[2]!));
  }
  // Texto de regras: "a fly Speed of 15 feet", "climbing speed of 20 feet".
  for (final m in RegExp('${_modeWord.pattern}\\s+speed\\s+(?:of\\s+)?(\\d+)\\s*(?:ft|feet|foot)', caseSensitive: false)
      .allMatches(t)) {
    put(_mode(m[1]!), int.parse(m[2]!));
  }
  // "30-foot fly speed" / "30 feet swim speed".
  for (final m in RegExp('(\\d+)[- ](?:ft\\.?|feet|foot)\\s+${_modeWord.pattern}\\s+speed', caseSensitive: false).allMatches(t)) {
    put(_mode(m[2]!), int.parse(m[1]!));
  }
  // "swimming speed equal to your walking speed".
  for (final m in RegExp('${_modeWord.pattern}\\s+speed\\s+(?:equal\\s+to|that\\s+equals)\\s+your', caseSensitive: false).allMatches(t)) {
    put(_mode(m[1]!), -1);
  }
  // Primeiro número solto ou "walk 30 ft." = andar.
  final walk = RegExp(r'^\s*(?:walk\s+)?(\d+)\s*(?:ft|feet|foot)', caseSensitive: false).firstMatch(t);
  if (walk != null) out['walk'] = int.parse(walk[1]!);
  return out;
}

/// Modo de movimento atual do token (null = andando).
String? moveModeOf(MapToken t, Character? c) {
  if (c != null) {
    for (final tag in c.tags) {
      if (tag.startsWith(moveTagPrefix)) return tag.substring(moveTagPrefix.length);
    }
  }
  final m = t.creature?['moveMode'];
  return m is String && moveModes.contains(m) ? m : null;
}

/// O token voa agora (chave manual do token ou ação de voo).
bool fliesNow(MapToken t, Character? c) => t.fly || moveModeOf(t, c) == 'fly';

/// Atravessa desníveis do relevo sem rampa (escalando ou cavando).
bool crossesRelief(MapToken t, Character? c) {
  final m = moveModeOf(t, c);
  return m == 'climb' || m == 'burrow';
}

/// Modo atual da ficha.
String? characterMoveMode(Character c) {
  for (final tag in c.tags) {
    if (tag.startsWith(moveTagPrefix)) return tag.substring(moveTagPrefix.length);
  }
  return null;
}

void setCharacterMoveMode(Character c, String? mode) {
  c.tags.removeWhere((t) => t.startsWith(moveTagPrefix));
  if (mode != null && mode != 'walk') c.tags.add('$moveTagPrefix$mode');
}

/// Deslocamentos extras da ficha em casas (sem andar), lidos da
/// ancestralidade, herança, habilidades de classe, talentos e efeitos
/// ativos (`effects.speeds: {fly: 30}` em pés), ou do campo `speeds` da ficha.
Map<String, int> characterMoveSquares(RulesEngine e, Character c, int walkSquares) {
  final texts = StringBuffer();
  void add(Object? v) {
    if (v == null) return;
    if (v is Map) {
      for (final x in v.values) {
        add(x);
      }
    } else if (v is List) {
      for (final x in v) {
        add(x);
      }
    } else {
      texts
        ..write(v)
        ..write('\n');
    }
  }

  final anc = e.ancestryOf(c);
  if (anc != null) {
    add(anc['description']);
    add(anc['traits']);
    final her = ((anc['heritages'] as List?) ?? const []).whereType<Map>().where((h) => h['id'] == c.heritageId).firstOrNull;
    add(her?['description']);
    add(her?['traits']);
  }
  for (final entry in e.classEntries(c)) {
    for (final f in e.featuresFor(c, entry)) {
      add(f['description']);
    }
  }
  for (final f in c.feats) {
    add(f['description']);
  }
  final feet = parseSpeeds(texts.toString())..remove('walk');
  for (final fx in c.activeEffects) {
    if (fx['pending'] == true) continue;
    final sp = (fx['effects'] as Map?)?['speeds'];
    if (sp is Map) {
      sp.forEach((k, v) {
        if (moveModes.contains(k) && v is num) feet[k as String] = v.toInt();
      });
    }
  }
  return {
    for (final m in moveModes)
      if (feet[m] case final ft?) m: ft < 0 ? walkSquares : ft ~/ 5,
  };
}

/// Deslocamentos extras da criatura do bestiário em casas.
Map<String, int> creatureMoveSquares(Map<String, dynamic> cr, int walkSquares) {
  final feet = parseSpeeds('${cr['speed'] ?? ''}')..remove('walk');
  return {
    for (final m in moveModes)
      if (feet[m] case final ft?) m: ft < 0 ? walkSquares : ft ~/ 5,
  };
}

/// Movimento que resta ao trocar de modo. Null = no PF2e/SF2e sem
/// movimento sobrando (o modo vira um Caminhar e custa 1 ação).
int? switchedMove({required bool paizo, required int left, required int fromSquares, required int toSquares}) {
  if (!paizo) {
    final used = fromSquares - left;
    final next = toSquares - used;
    return next < 0 ? 0 : next;
  }
  if (left <= 0) return null;
  if (fromSquares <= 0) return toSquares;
  return (left * toSquares / fromSquares).floor();
}
