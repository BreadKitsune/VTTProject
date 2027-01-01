/// Magia conjurada num grau acima (José, 30/12): como o dano/cura melhora
/// por grau, lido de `games/_shared/spell_heightening.json` (gerado por
/// tool/gen_spell_heightening.js a partir dos documentos do Foundry).
///
/// - `{base, interval, add}`: a cada `interval` graus acima de `base`, soma
///   `add` ao dano (ex.: Bola de Fogo +2d6 por grau).
/// - `{base, levels: {grau: fórmula}}`: dano fixo a partir de cada grau.
/// - `{base, text: true}`: melhora, mas só no texto (o mestre aplica).
library;

import 'spell_targets.dart';

/// Opção do jogo "perguntar o grau ao conjurar" (AppSettings a mantém
/// aqui, para as regras lerem sem depender da interface).
bool askSpellRank = false;

class SpellHeightening {
  static Map<String, Map<String, dynamic>> _data = const {};

  static void use(Map json) {
    _data = {
      for (final e in json.entries)
        '${e.key}': {for (final s in ((e.value as Map?) ?? const {}).entries) '${s.key}': Map<String, dynamic>.from(s.value as Map)},
    };
  }

  // Habilidades de foco: o id do app tem 'focus_' na frente do nome.
  static Map<String, dynamic>? of(String system, Object? spellId) =>
      _data[system]?['$spellId'] ?? _data[system]?['$spellId'.replaceFirst('focus_', '')];

  /// A magia melhora quando conjurada num grau maior.
  static bool heightens(String system, Map sp) => of(system, sp['id']) != null;

  /// A magia como fica no grau [rank]: o dano (ou a cura, nas magias de
  /// cura) ajustado e `castRank`.
  static Map<String, dynamic> apply(String system, Map<String, dynamic> sp, int rank) {
    final h = of(system, sp['id']);
    final dmg = sp['damage'];
    final heal = dmg is Map && dmg['dice'] != null ? null : (sp['heal'] ?? spellHeals[sp['id']]?.dice);
    if (h == null || (heal == null && (dmg is! Map || dmg['dice'] == null))) return {...sp, 'castRank': rank};
    final base = ((h['base'] as num?) ?? 1).toInt();
    String dice = '${heal ?? (dmg as Map)['dice']}';
    if (h['levels'] is Map) {
      var best = -1;
      (h['levels'] as Map).forEach((k, v) {
        final lv = int.tryParse('$k') ?? 99;
        if (lv <= rank && lv > best) {
          best = lv;
          dice = '$v';
        }
      });
    } else if (h['add'] != null) {
      final steps = (rank - base) ~/ (((h['interval'] as num?) ?? 1).toInt());
      if (steps > 0) dice = addDice(dice, '${h['add']}', steps);
    }
    return {
      ...sp,
      'castRank': rank,
      if (heal != null) 'heal': dice else 'damage': {...(dmg as Map), 'dice': dice},
    };
  }

  /// Soma [times] vezes [add] a [dice], juntando o mesmo dado
  /// ("8d10" + 2×"1d10" = "10d10"; "2d6+3" + "1d6" = "3d6+3").
  static String addDice(String dice, String add, int times) {
    final m = RegExp(r'^(\d+)d(\d+)$').firstMatch(add);
    if (m != null) {
      final n = int.parse(m.group(1)!) * times;
      final die = m.group(2)!;
      final same = RegExp('(^|[+])(\\d+)d$die(?!\\d)').firstMatch(dice);
      if (same != null) {
        final total = int.parse(same.group(2)!) + n;
        return dice.replaceRange(same.start + same.group(1)!.length, same.end, '${total}d$die');
      }
      return '$dice+${n}d$die';
    }
    final flat = int.tryParse(add);
    if (flat != null) return '$dice+${flat * times}';
    return [dice, for (var i = 0; i < times; i++) add].join('+');
  }
}
