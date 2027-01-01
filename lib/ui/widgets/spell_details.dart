import 'package:material_ui/material_ui.dart';

import '../../combat/spell_info.dart';
import '../../core/l10n.dart';
import '../../rules/forms_summons.dart' show disguiseSpellIds, formTraits, summonTraits;
import '../../rules/rules_engine.dart';
import '../../rules/spell_heightening.dart';
import '../../rules/spell_targets.dart' show spellTargetKinds;
import '../../rules/spell_texts.dart';
import '../../rules/spell_traits.dart';
import 'trait_icons.dart';
import '../theme.dart';
import 'action_icon.dart';
import 'cost_icons.dart';
import 'damage_icons.dart';
import 'safe_build.dart';

/// Duração da magia como texto. No catálogo do PF2e ela vem em segundos
/// (6 = 1 rodada, 600 = 10 minutos); texto fica como está.
String spellDurationText(AppStrings s, Object? v) {
  final secs = v is num ? v : null;
  if (secs == null) return fieldText(v);
  if (secs <= 0) return '';
  String unit(String key, num n) => n == 1 ? s.t('dur.$key') : s.t('dur.${key}s', {'n': '$n'});
  num whole(num x) => x == x.roundToDouble() ? x.round() : double.parse(x.toStringAsFixed(1));
  if (secs < 60) return unit('round', whole(secs / 6));
  if (secs < 3600) return unit('minute', whole(secs / 60));
  if (secs < 86400) return unit('hour', whole(secs / 3600));
  return unit('day', whole(secs / 86400));
}

/// O que o VTT automatiza numa magia (o resto o mestre aplica pelo texto).
List<String> spellAutomation(AppStrings s, String system, Map<String, dynamic> sp) {
  final info = SpellInfo(sp);
  final id = '${sp['id'] ?? ''}';
  final out = [
    if (info.isAttack) s.t('spell.vtt.attack'),
    if (info.saveId != null) s.t(info.halfOnSave ? 'spell.vtt.basicSave' : 'spell.vtt.save'),
    if (info.damageDice != null) s.t('spell.vtt.damage'),
    if (info.healDice != null) s.t('spell.vtt.heal'),
    if (info.healDice != null && info.healHarms != null) s.t('spell.vtt.healHarm'),
    if (spellTargetKinds.containsKey(id)) s.t('spell.vtt.targets'),
    if (info.hasArea) s.t('spell.vtt.area'),
    if (areaFxSpells.containsKey(id)) s.t('spell.vtt.areaFx'),
    if (summonTraits.containsKey(id)) s.t('spell.vtt.summon'),
    if (formTraits.containsKey(id)) s.t('spell.vtt.form'),
    if (disguiseSpellIds.contains(id)) s.t('spell.vtt.disguise'),
    if (SpellHeightening.heightens(system, sp) && (info.damageDice ?? info.healDice) != null) s.t('spell.vtt.heighten'),
  ];
  return out.isEmpty ? [s.t('spell.vtt.none')] : out;
}

/// Pés em metros (5 pés = 1,5 m), com vírgula decimal.
String _meters(num feet) {
  final m = feet / 5 * 1.5;
  return m == m.roundToDouble() ? '${m.round()}' : m.toStringAsFixed(1).replaceAll('.', ',');
}

/// Alcance da magia no idioma (José, 31/12): em português, pés viram metros
/// e as palavras comuns ("touch", "planetary"...) são traduzidas.
String spellRangeText(String r, {required bool pt}) {
  if (!pt || r.isEmpty) return r;
  num n(String v) => num.parse(v.replaceAll(',', ''));
  var t = r.replaceAllMapped(RegExp(r'([\d,]+)-foot (emanation|cone|line|burst)', caseSensitive: false), (m) {
    final shape = const {'emanation': 'emanação', 'cone': 'cone', 'line': 'linha', 'burst': 'explosão'}[m[2]!.toLowerCase()];
    return '$shape de ${_meters(n(m[1]!))} m';
  });
  t = t
      .replaceAllMapped(RegExp(r'([\d,]+) to ([\d,]+) (?:feet|foot)', caseSensitive: false), (m) => '${_meters(n(m[1]!))} a ${_meters(n(m[2]!))} m')
      .replaceAllMapped(RegExp(r'([\d,]+) (?:feet|foot)', caseSensitive: false), (m) => '${_meters(n(m[1]!))} m')
      // Mesma conta dos textos traduzidos: 1 milha ≈ 1,5 km.
      .replaceAllMapped(RegExp(r'([\d,]+) miles?', caseSensitive: false), (m) => '${_meters(n(m[1]!) * 5)} km');
  const words = {
    'touch': 'toque',
    'varies': 'varia',
    'planetary': 'planetário',
    'see text': 'ver texto',
    'see below': 'ver abaixo',
    'unlimited': 'ilimitado',
    'sensor range': 'alcance dos sensores',
    'within your quantum field': 'dentro do seu campo quântico',
    'burst only': 'só explosão',
  };
  for (final w in words.entries) {
    t = t.replaceAll(RegExp('\\b${w.key}\\b', caseSensitive: false), w.value);
  }
  return t.replaceAll(' or ', ' ou ');
}

/// Traços da magia (José, 31/12): nome traduzido; o clique abre o que o
/// traço faz (o mesmo texto do compêndio de regras).
class SpellTraitChips extends StatelessWidget {
  const SpellTraitChips({super.key, required this.system, required this.traits});
  final String system;
  final List<String> traits;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    return FutureBuilder<void>(
      future: SpellTraits.load(),
      builder: (context, _) => Wrap(spacing: 4, runSpacing: 4, children: [
        for (final t in traits)
          if (SpellTraits.of(system, t) case final info)
            ActionChip(
              key: ValueKey('spell-trait-${SpellTraits.slug(t)}'),
              visualDensity: VisualDensity.compact,
              avatar: traitIconAsset(t) == null ? null : TraitIcon(t, size: 18),
              tooltip: info == null ? null : s.pick(info['text']),
              label: Text(info == null ? t : s.pick(info['name']), style: const TextStyle(fontSize: 11)),
              onPressed: info == null
                  ? null
                  : () => showDialog<void>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: Text(s.pick(info['name'])),
                          content: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 480),
                            child: SingleChildScrollView(child: SelectableText(s.pick(info['text']), style: const TextStyle(fontSize: 13, height: 1.45))),
                          ),
                          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
                        ),
                      ),
            ),
      ]),
    );
  }
}

/// Graus de sucesso no começo de uma linha do texto completo (inglês e
/// português), do mais longo para o mais curto.
final _degreeLine = RegExp(r'^(Critical Success|Critical Failure|Success|Failure|Sucesso Crítico|Falha Crítica|Sucesso|Falha)\s+(\S.*)$');

/// Texto completo da magia (José, 31/12): as linhas de grau de sucesso viram
/// blocos coloridos (verde para sucesso, vermelho para falha) que abrem o
/// que acontece ao clicar; o resto fica como texto, com os tipos de dano
/// destacados.
class SpellFullText extends StatelessWidget {
  const SpellFullText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    const style = TextStyle(fontSize: 13, height: 1.45);
    final children = <Widget>[];
    final para = <String>[];
    void flush() {
      final t = para.join('\n').trim();
      para.clear();
      if (t.isEmpty) return;
      children.add(Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: SelectionArea(child: Text.rich(highlightDamageIcons(t, style))),
      ));
    }

    for (final raw in text.split('\n')) {
      final line = raw.trim();
      if (line == '—') continue; // separador antes dos graus
      final m = _degreeLine.firstMatch(line);
      if (m == null) {
        para.add(raw);
        continue;
      }
      flush();
      children.add(DegreeBlock(label: m[1]!, text: m[2]!));
    }
    flush();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
  }
}

/// Bloco de um grau de sucesso: fechado mostra só o nome; o clique abre o
/// efeito.
class DegreeBlock extends StatefulWidget {
  const DegreeBlock({super.key, required this.label, required this.text});
  final String label;
  final String text;

  static bool isSuccess(String label) => label.startsWith('Success') || label.startsWith('Critical Success') || label.startsWith('Sucesso');

  @override
  State<DegreeBlock> createState() => _DegreeBlockState();
}

class _DegreeBlockState extends State<DegreeBlock> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final color = DegreeBlock.isSuccess(widget.label) ? const Color(0xFF8EE08E) : const Color(0xFFE86060);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: color.withValues(alpha: 0.14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: color.withValues(alpha: 0.7))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('spell-degree-${widget.label}'),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(widget.label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color))),
                Icon(_open ? Icons.expand_less : Icons.expand_more, size: 18, color: color),
              ]),
              if (_open)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text.rich(highlightDamageIcons(widget.text, const TextStyle(fontSize: 13, height: 1.45))),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Pop-up com tudo sobre uma magia (segurar o clique na ficha ou na hotbar):
/// custo, alcance, área, duração, se é ataque ou salvaguarda (e o atributo),
/// dano com o tipo colorido e a descrição com os tipos de dano destacados.
Future<void> showSpellDetails(BuildContext context, RulesEngine e, Map<String, dynamic> sp) {
  final s = context.strings;
  final info = SpellInfo(sp);
  final level = (sp['level'] as num?)?.toInt() ?? 0;
  final cantrip = e.isCantrip(sp);
  String saveName(String id) {
    final def = [...e.saves, ...e.otherChecks].where((d) => d['id'] == id).firstOrNull;
    if (def != null) return s.pick(def['name']);
    final attr = e.system.attributes.where((a) => a['id'] == id).firstOrNull;
    return attr != null ? s.pick(attr['name']) : id;
  }

  Widget row(String label, String value) => value.trim().isEmpty
      ? const SizedBox.shrink()
      : Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(label, style: const TextStyle(color: HubColors.textMuted, fontSize: 13))),
            Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
          ]),
        );

  final Object? cost = sp['actions'] ?? sp['castingTime'] ?? sp['cost'];
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Row(children: [
        ActionIcon(spec: iconFor(sp, kind: ActionKind.spell), kind: ActionKind.spell, size: 44),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(s.pick(sp['name'])),
            Text(
              cantrip
                  ? s.t('spell.cantrip')
                  : (sp['focus'] == true
                      ? s.t('spell.focus')
                      : s.t('spell.castRank', {'n': '$level'})),
              style: const TextStyle(fontSize: 12, color: HubColors.textMuted),
            ),
          ]),
        ),
      ]),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if ('${cost ?? ''}'.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(children: [
                  SizedBox(width: 120, child: Text(s.t('spell.d.cost'), style: const TextStyle(color: HubColors.textMuted, fontSize: 13))),
                  CostIcons(cost, size: 22, style: const TextStyle(fontSize: 13)),
                ]),
              ),
            row(s.t('spell.d.range'), spellRangeText(s.pick(sp['range']), pt: s.language != AppLanguage.en)),
            if (info.hasArea)
              row(s.t('spell.d.area'),
                  '${s.language == AppLanguage.en ? '${info.areaFeet} ft' : '${_meters(info.areaFeet)} m'} · ${s.t('area.${info.areaType}')}'),
            row(s.t('spell.d.target'), spellRangeText(s.pick(sp['target']), pt: s.language != AppLanguage.en)),
            row(s.t('spell.d.duration'), spellDurationText(s, sp['duration'])),
            if (info.isAttack) row(s.t('spell.d.roll'), s.t('spell.d.attackRoll')),
            if (info.saveId != null)
              row(s.t('spell.d.roll'),
                  '${s.t('spell.d.saveRoll')}: ${saveName(info.saveId!)}${info.halfOnSave ? ' · ${s.t('spell.d.basic')}' : ''}'),
            if (info.damageDice != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(children: [
                  SizedBox(width: 120, child: Text(s.t('spell.d.damage'), style: const TextStyle(color: HubColors.textMuted, fontSize: 13))),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: damageColor(info.damageType ?? '').withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: damageColor(info.damageType ?? '')),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(
                        '${info.damageDice} ${s.language.name == 'pt' ? (damageWords[info.damageType] ?? info.damageType ?? '') : info.damageType ?? ''}',
                        style: TextStyle(fontWeight: FontWeight.w800, color: damageColor(info.damageType ?? '')),
                      ),
                      const SizedBox(width: 4),
                      DamageTypeIcon(info.damageType),
                    ]),
                  ),
                ]),
              ),
            if (info.healDice != null) row(s.t('spell.d.heal'), info.healDice!),
            if (((sp['traits'] as List?) ?? const []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SpellTraitChips(system: e.system.id, traits: [for (final t in sp['traits'] as List) '$t']),
              ),
            // Tradições com o ícone de cada uma (José, 31/12).
            if (((sp['traditions'] as List?) ?? const []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${s.t('spell.d.traditions')}:', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
                  for (final t in sp['traditions'] as List)
                    Chip(
                      key: ValueKey('spell-trad-$t'),
                      visualDensity: VisualDensity.compact,
                      avatar: TraitIcon('$t', size: 18, tooltip: s.t('npcSpell.trad.$t')),
                      label: Text(s.t('npcSpell.trad.$t'), style: const TextStyle(fontSize: 11)),
                    ),
                ]),
              ),
            const Divider(),
            Text.rich(highlightDamageIcons(s.pick(sp['description']), const TextStyle(fontSize: 13, height: 1.4))),
            if (sp['higher'] != null) ...[
              const SizedBox(height: 8),
              Text.rich(highlightDamageIcons(s.pick(sp['higher']), const TextStyle(fontSize: 12, height: 1.4, color: HubColors.textMuted))),
            ],
            // O que o VTT faz sozinho com esta magia (José, 31/12).
            const SizedBox(height: 10),
            Text(s.t('spell.d.vtt'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: HubColors.gold)),
            const SizedBox(height: 2),
            for (final (i, line) in spellAutomation(s, e.system.id, sp).indexed)
              Text('• $line', key: ValueKey('spell-vtt-line-$i'), style: const TextStyle(fontSize: 12, height: 1.4)),
            // Descrição completa do livro (Foundry), traduzida onde houver.
            FutureBuilder<Object?>(
              future: SpellTexts.full(e.system.id, sp['id']),
              builder: (ctx, snap) {
                final full = snap.data;
                if (full == null) return const SizedBox.shrink();
                return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Divider(height: 22),
                  Text(s.t('spell.d.full'), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: HubColors.gold)),
                  const SizedBox(height: 4),
                  SpellFullText(s.pick(full), key: const ValueKey('spell-full-text')),
                ]);
              },
            ),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}
