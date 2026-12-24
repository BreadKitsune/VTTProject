import 'package:material_ui/material_ui.dart';

import '../../combat/spell_info.dart';
import '../../core/l10n.dart';

/// Ícones dos tipos de dano do PF2e/SF2e (José, 24/12): sempre depois do
/// nome do tipo, como sufixo, onde um dano aparece ("1d8+1 cortante ⚔").

/// Arquivo de cada tipo em `assets/icons/damage/`. Os nomes antigos (estilo
/// D&D, que ainda aparecem nos dados) usam o ícone do equivalente remaster.
const _iconOf = {
  'acid': 'acid', 'bleed': 'bleed', 'bludgeoning': 'bludgeoning', 'cold': 'cold',
  'electricity': 'electricity', 'lightning': 'electricity', 'fire': 'fire', 'force': 'force',
  'mental': 'mental', 'psychic': 'mental', 'piercing': 'piercing', 'poison': 'poison',
  'precision': 'precision', 'slashing': 'slashing', 'sonic': 'sonic', 'thunder': 'sonic',
  'spirit': 'spirit', 'vitality': 'vitality', 'positive': 'vitality', 'radiant': 'vitality',
  'void': 'void', 'negative': 'void', 'necrotic': 'void',
};

/// Nome em português (dos dados e das traduções) → tipo.
const _ptWords = {
  'ácido': 'acid', 'sangramento': 'bleed', 'concussão': 'bludgeoning', 'contundente': 'bludgeoning',
  'frio': 'cold', 'eletricidade': 'electricity', 'elétrico': 'electricity', 'relâmpago': 'electricity',
  'fogo': 'fire', 'ígneo': 'fire', 'energia': 'force', 'força': 'force', 'mental': 'mental',
  'psíquico': 'mental', 'perfurante': 'piercing', 'veneno': 'poison', 'precisão': 'precision',
  'cortante': 'slashing', 'sônico': 'sonic', 'trovão': 'sonic', 'trovejante': 'sonic',
  'espiritual': 'spirit', 'vitalidade': 'vitality', 'vital': 'vitality', 'positivo': 'vitality',
  'radiante': 'vitality', 'vazio': 'void', 'negativo': 'void', 'necrótico': 'void',
};

/// Caminho do ícone de um tipo (id ou nome em PT/EN), ou null.
String? damageIconAsset(String? type) {
  if (type == null) return null;
  final t = type.trim().toLowerCase();
  final id = _iconOf[t] ?? _iconOf[_ptWords[t]];
  return id == null ? null : 'assets/icons/damage/$id.png';
}

/// O ícone sozinho, num disco escuro para os brancos (físicos) aparecerem
/// também nas fichas claras.
class DamageTypeIcon extends StatelessWidget {
  const DamageTypeIcon(this.type, {super.key, this.size = 16});
  final String? type;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = damageIconAsset(type);
    if (asset == null) return const SizedBox.shrink();
    return Tooltip(
      message: type!,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.1),
        decoration: const BoxDecoration(color: Color(0xCC1A1A24), shape: BoxShape.circle),
        child: Image.asset(asset, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => const SizedBox.shrink()),
      ),
    );
  }
}

final _words = {..._iconOf.keys, ..._ptWords.keys}.toList()..sort((a, b) => b.length.compareTo(a.length));
final _alt = _words.map(RegExp.escape).join('|');
// Um tipo só ganha ícone quando é dano: depois de dados/número/"dano"
// ("1d8+1 cortante", "5 fogo", "dano de fogo") ou antes de "damage".
final _damageRe = RegExp(
  '(?:\\d+d\\d+(?:\\s*[+-]\\s*\\d+)*|\\b\\d+|\\bdano(?:\\s+de)?|\\bdamage)\\s*(?:×2\\s*)?(?:de\\s+)?($_alt)(?![\\wÀ-ÿ])'
  '|(?<![\\wÀ-ÿ])($_alt)(?=\\s+damage\\b)',
  caseSensitive: false,
);

/// [text] com o ícone do tipo logo depois de cada dano encontrado.
/// [colored] pinta o nome do tipo na cor dele.
InlineSpan damageSpan(String text, {TextStyle? style, double iconSize = 15, bool colored = false, Color Function(String)? colorOf}) {
  final children = <InlineSpan>[];
  var last = 0;
  for (final m in _damageRe.allMatches(text)) {
    final word = m.group(1) ?? m.group(2)!;
    final start = m.group(1) != null ? m.end - word.length : m.start;
    final end = start + word.length;
    if (start > last) children.add(TextSpan(text: text.substring(last, start)));
    children.add(TextSpan(
      text: word,
      style: colored && colorOf != null ? TextStyle(color: colorOf(word), fontWeight: FontWeight.w700) : null,
    ));
    children.add(WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: Padding(padding: const EdgeInsets.only(left: 3), child: DamageTypeIcon(word, size: iconSize)),
    ));
    last = end;
  }
  if (children.isEmpty) return TextSpan(text: text, style: style);
  if (last < text.length) children.add(TextSpan(text: text.substring(last)));
  return TextSpan(style: style, children: children);
}

/// Texto com os ícones de dano (troca direta de `Text`).
class DamageText extends StatelessWidget {
  const DamageText(this.text, {super.key, this.style, this.overflow, this.maxLines, this.iconSize = 15});
  final String text;
  final TextStyle? style;
  final TextOverflow? overflow;
  final int? maxLines;
  final double iconSize;

  @override
  Widget build(BuildContext context) =>
      Text.rich(damageSpan(text, style: style, iconSize: iconSize), overflow: overflow, maxLines: maxLines);
}

/// Nome do tipo no idioma do app ([types] = `damageTypes` do sistema).
String damageLabel(AppStrings s, Map? types, String? type) {
  if (type == null) return '';
  final named = types?[type];
  if (named != null) return s.pick(named);
  return s.language.name == 'pt' ? (damageWords[type] ?? type) : type;
}

/// Descrição com os tipos de dano coloridos (todos) e com ícone (os que são
/// dano de fato), para os textos de magias e habilidades.
InlineSpan highlightDamageIcons(String text, TextStyle base) {
  final iconAt = <int>{};
  for (final m in _damageRe.allMatches(text)) {
    final word = m.group(1) ?? m.group(2)!;
    iconAt.add(m.group(1) != null ? m.end - word.length : m.start);
  }
  final words = {...damageWords.keys, ...damageWords.values, ..._ptWords.keys}.toList()..sort((a, b) => b.length.compareTo(a.length));
  final re = RegExp('(?<![\\wÀ-ÿ])(${words.map(RegExp.escape).join('|')})(?![\\wÀ-ÿ])', caseSensitive: false);
  final spans = <InlineSpan>[];
  var last = 0;
  for (final m in re.allMatches(text)) {
    if (m.start > last) spans.add(TextSpan(text: text.substring(last, m.start)));
    final w = m.group(0)!;
    spans.add(TextSpan(text: w, style: TextStyle(color: damageColor(w), fontWeight: FontWeight.w700)));
    if (iconAt.contains(m.start)) {
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(padding: const EdgeInsets.only(left: 3), child: DamageTypeIcon(w, size: (base.fontSize ?? 13) + 2)),
      ));
    }
    last = m.end;
  }
  if (last < text.length) spans.add(TextSpan(text: text.substring(last)));
  return TextSpan(style: base, children: spans);
}
