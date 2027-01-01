/// Magias inatas a partir do texto dos talentos (PF2e e SF2e).
///
/// Os talentos importados do compêndio ("Você pode conjurar Golpe Certeiro
/// como magia inata arcana de 1º grau uma vez por dia", "Escolha um truque
/// da lista de magias primais...") quase nunca trazem a magia como regra
/// estruturada. Aqui o texto original (inglês) é lido e vira concessões
/// `innateSpell` (magia fixa) ou uma escolha de magias (`from: spells`),
/// que o motor de ancestralidade já sabe mostrar, cobrar e conjurar.
///
/// Talento que já tem a magia estruturada não é tocado. O que o texto não
/// deixa claro vira escolha livre na tradição (o mestre confere).
library;

import '../games/translations.dart';

const _traditions = ['arcane', 'divine', 'occult', 'primal'];

/// "innate spell", "innate divine cantrip", "arcane innate spells"...
final _innateRe = RegExp(r'innate (?:(?:arcane|divine|occult|primal) )?(?:spells?|cantrips?)', caseSensitive: false);

/// Índice nome (inglês) → magia, montado uma vez por lista de magias.
class SpellNameIndex {
  SpellNameIndex(List<Map<String, dynamic>> spells) {
    for (final sp in spells) {
      final name = originalText(sp['name'], '').trim();
      if (name.length < 3) continue;
      byName.putIfAbsent(name, () => sp);
      lower.putIfAbsent(name.toLowerCase(), () => sp);
    }
    // Nomes antigos (pré-remaster) que os talentos ainda citam.
    _legacy.forEach((old, now) {
      final sp = byName[now];
      if (sp == null || byName.containsKey(old)) return;
      byName[old] = sp;
      lower[old.toLowerCase()] = sp;
    });
    // Nomes mais longos primeiro ("Mage Hand" antes de "Hand").
    names = byName.keys.toList()..sort((a, b) => b.length.compareTo(a.length));
  }

  final Map<String, Map<String, dynamic>> byName = {};
  final Map<String, Map<String, dynamic>> lower = {};
  late final List<String> names;

  /// Magias citadas no trecho (nome com a grafia da magia, palavra inteira).
  List<Map<String, dynamic>> find(String text) {
    final out = <Map<String, dynamic>>[];
    var rest = text;
    for (final n in names) {
      if (!rest.contains(n)) continue;
      final re = RegExp('(?<![A-Za-z])${RegExp.escape(n)}(?![A-Za-z])');
      if (!re.hasMatch(rest)) continue;
      out.add(byName[n]!);
      rest = rest.replaceAll(re, ' ');
    }
    return out;
  }
}

/// Magias renomeadas no remaster: nome antigo → nome atual.
const _legacy = {
  'Ghost Sound': 'Figment',
  'Mage Hand': 'Telekinetic Hand',
  'Produce Flame': 'Ignition',
  'Ray of Frost': 'Frostbite',
  'Acid Splash': 'Caustic Blast',
  'Disrupt Undead': 'Vitality Lash',
  'Chill Touch': 'Void Warp',
  'Tanglefoot': 'Tangle Vine',
  'Magic Missile': 'Force Barrage',
  'Burning Hands': 'Breathe Fire',
  'Magic Weapon': 'Runic Weapon',
  'Magic Fang': 'Runic Body',
  'Color Spray': 'Dizzying Colors',
  'True Strike': 'Sure Strike',
};

int? _count(String w) => switch (w.toLowerCase()) {
      'a' || 'an' || 'one' => 1,
      'two' => 2,
      'three' => 3,
      'four' => 4,
      _ => int.tryParse(w),
    };

String? _tradition(String s) {
  final m = RegExp(r'\b(arcane|divine|occult|primal)\b', caseSensitive: false).firstMatch(s);
  return m?.group(1)!.toLowerCase();
}

/// Frequência do trecho: (à vontade, usos, período).
(bool, int?, String?) _frequency(String s, {required bool cantrip}) {
  final l = s.toLowerCase();
  if (l.contains('at will')) return (true, null, null);
  final m = RegExp(r'\b(once|twice|three times|(\d+) times) (?:per|each|every) (day|hour|week|10 minutes|minute)').firstMatch(l);
  if (m != null) {
    final n = switch (m.group(1)) { 'once' => 1, 'twice' => 2, 'three times' => 3, _ => int.tryParse(m.group(2) ?? '') ?? 1 };
    return (false, n, m.group(3)!.split(' ').last);
  }
  if (cantrip) return (true, null, null);
  return (false, 1, 'day');
}

/// Grants e escolhas de magia inata lidos do talento [f]; null quando o
/// texto não concede magia inata (ou o talento já a traz estruturada).
({List<Map<String, dynamic>> grants, List<Map<String, dynamic>> choices})? innateFromText(Map f, SpellNameIndex idx) {
  final hasStructured = ((f['grants'] as List?) ?? const []).any((g) => g is Map && g['type'] == 'innateSpell') ||
      ((f['choices'] as List?) ?? const []).any((c) => c is Map && c['from'] == 'spells');
  if (hasStructured) return null;
  final grants = <Map<String, dynamic>>[];
  final choices = <Map<String, dynamic>>[];

  final text = originalText(f['text'], '').isNotEmpty ? originalText(f['text'], '') : originalText(f['summary'], '');

  // Truque Ancestral / Magia Ancestral (SF2e): a lista vem dos parâmetros
  // de cada ancestralidade ("primal; seek the stars, shield", "occult; any
  // occult cantrip", "arcane; 1st alarm; 2nd skim data; ...").
  final params = f['standardParams'];
  if (params is Map && params.isNotEmpty && text.contains('magic entry')) {
    final cantrip = originalText(f['name'], '').toLowerCase().contains('cantrip');
    List<String> ids(String list) => [
          for (final n in list.split(RegExp(r',\s*|\s+or\s+')))
            if (idx.lower[n.replaceFirst(RegExp(r'^(or|and)\s+'), '').trim().toLowerCase()] case final sp?) '${sp['id']}',
        ];
    final byAncestry = <String, Map<String, dynamic>>{};
    params.forEach((anc, raw) {
      // "1st summon plant, 3rd wall of thorns" e notas ("*", "[só novian]").
      final p = originalText(raw, '')
          .replaceAll(RegExp(r'\[[^\]]*\]|\*'), '')
          .replaceAll(RegExp(r',\s*(?=\d+(?:st|nd|rd|th)\s)'), '; ');
      final parts = p.split(';').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
      final trad = _tradition(parts.isEmpty ? '' : parts.first) ?? _tradition(p);
      if (cantrip) {
        final last = parts.isEmpty ? '' : parts.last;
        final any = RegExp(r'\bany\b', caseSensitive: false).hasMatch(last);
        final list = any ? const <String>[] : ids(last);
        byAncestry['$anc'] = {'tradition': ?trad, if (list.isNotEmpty) 'ids': list};
      } else {
        final ranks = <String, List<String>>{};
        for (final part in parts) {
          final m = RegExp(r'^(\d+)(?:st|nd|rd|th)\s+(.+)$').firstMatch(part);
          if (m != null) ranks[m.group(1)!] = ids(m.group(2)!);
        }
        if (ranks.isNotEmpty) byAncestry['$anc'] = {'tradition': ?trad, 'ranks': ranks};
      }
    });
    if (byAncestry.isEmpty) return null;
    choices.add({
      'group': 'innateSpell',
      'count': 1,
      'from': 'spells',
      'label': cantrip ? {'en': 'Innate cantrip', 'pt': 'Truque inato'} : {'en': 'Innate spell', 'pt': 'Magia inata'},
      'filter': {'cantrip': ?(cantrip ? true : null), 'byAncestry': byAncestry, if (!cantrip) 'tierByFeatLevel': true},
      'innate': cantrip ? {'atWill': true} : {'uses': 1, 'per': 'day'},
    });
    return (grants: grants, choices: choices);
  }

  if (!_innateRe.hasMatch(text)) return null;
  // Melhorias/especiais de nível mais alto ficam de fora (o mestre aplica).
  final body = text
      .split('\n')
      .where((p) => !RegExp(r'^\s*(Enhancement|Special|Heightened|Effect)\b').hasMatch(p))
      .join(' ');
  final sentences = body.split(RegExp(r'(?<=[.!?])\s+')).map((x) => x.trim()).where((x) => x.isNotEmpty).toList();
  final seen = <String>{};
  for (var i = 0; i < sentences.length; i++) {
    final s = sentences[i];
    if (!_innateRe.hasMatch(s)) continue;
    final before = [for (var j = i - 1; j >= 0 && j >= i - 2; j--) sentences[j]];
    final trad = _tradition(s) ?? before.map(_tradition).nonNulls.firstOrNull;
    final rankM = RegExp(r'(\d+)(?:st|nd|rd|th)-(?:rank|level)').firstMatch(s);
    final rank = rankM == null ? null : int.parse(rankM.group(1)!);
    final cantripWord = RegExp(r'cantrip', caseSensitive: false).hasMatch(s);
    final chooseRe = RegExp(r'\b(?:choose|select|pick)\s+(a|an|one|two|three|four|\d+)\b[^.]*?\b(cantrips?|spells?)\b', caseSensitive: false);
    final chooseIn = [s, ...before].where(chooseRe.hasMatch).firstOrNull;
    // "choose Daze, Forbidding Ward, or Ghost Sound. ... cast this cantrip":
    // escolha de uma das magias citadas (José, 30/12: Familiaridade com
    // Magias Kitsune dava todas, sem escolher).
    final chooseList = chooseIn != null
        ? null
        : [s, ...before].where((x) => RegExp(r'\b(?:choose|select|pick)\b', caseSensitive: false).hasMatch(x) && idx.find(x).length >= 2).firstOrNull;
    if (chooseList != null) {
      final options = idx.find(chooseList);
      final cantrip = cantripWord || options.every((sp) => (sp['level'] as num?) == 0);
      final (atWill, uses, per) = _frequency(s, cantrip: cantrip && rank == null);
      choices.add({
        'group': 'innateSpell${choices.isEmpty ? '' : choices.length + 1}',
        'count': 1,
        'from': 'spells',
        'label': cantrip ? {'en': 'Innate cantrip', 'pt': 'Truque inato'} : {'en': 'Innate spell', 'pt': 'Magia inata'},
        'filter': {'cantrip': ?(cantrip ? true : null), 'tradition': ?trad, 'ids': [for (final o in options) '${o['id']}']},
        'innate': {'atWill': ?(atWill ? true : null), 'uses': ?uses, 'per': ?per, 'rank': ?rank},
      });
      continue;
    }
    var names = idx.find(s);
    final refers = RegExp(r'\b(this|that|these|those|the chosen|each of these|the same)\s+(cantrips?|spells?)\b', caseSensitive: false).hasMatch(s);
    if (names.isEmpty && refers && chooseIn == null) {
      for (final b in before) {
        names = idx.find(b);
        if (names.isNotEmpty) break;
      }
    }
    final cantrip = cantripWord || (chooseIn != null && RegExp(r'cantrip', caseSensitive: false).hasMatch(chooseIn));
    final (atWill, uses, per) = _frequency(s, cantrip: cantrip && rank == null);
    final innate = <String, dynamic>{
      'atWill': ?(atWill ? true : null),
      'uses': ?uses,
      'per': ?per,
      'rank': ?rank,
    };
    if (chooseIn != null) {
      final m = chooseRe.firstMatch(chooseIn)!;
      final options = idx.find(chooseIn);
      choices.add({
        'group': 'innateSpell${choices.isEmpty ? '' : choices.length + 1}',
        'count': _count(m.group(1)!) ?? 1,
        'from': 'spells',
        'label': cantrip ? {'en': 'Innate cantrip', 'pt': 'Truque inato'} : {'en': 'Innate spell', 'pt': 'Magia inata'},
        'filter': {
          'cantrip': ?(cantrip ? true : null),
          'tradition': ?trad,
          if (!cantrip && rank != null) 'maxRank': rank,
          if (options.length >= 2) 'ids': [for (final o in options) '${o['id']}'],
        },
        'innate': innate,
      });
      continue;
    }
    for (final sp in names) {
      if (!seen.add('${sp['id']}')) continue;
      final isCantrip = (sp['level'] as num?) == 0 || ((sp['traits'] as List?) ?? const []).any((t) => '$t'.toLowerCase() == 'cantrip');
      final (w, u, p) = isCantrip && rank == null ? (true, null, null) : (atWill, uses, per);
      grants.add({
        'type': 'innateSpell',
        'spell': '${sp['id']}',
        'tradition': trad ?? ((sp['traditions'] as List?)?.map((t) => '$t'.toLowerCase()).where(_traditions.contains).firstOrNull),
        'rank': ?rank,
        'atWill': ?(w ? true : null),
        'uses': ?u,
        'per': ?p,
        'fromText': true,
      });
    }
  }
  if (grants.isEmpty && choices.isEmpty) return null;
  return (grants: grants, choices: choices);
}
