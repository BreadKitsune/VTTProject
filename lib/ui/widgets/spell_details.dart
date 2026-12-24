import 'package:material_ui/material_ui.dart';

import '../../combat/spell_info.dart';
import '../../core/l10n.dart';
import '../../rules/rules_engine.dart';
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
            row(s.t('spell.d.range'), '${sp['range'] ?? ''}'),
            if (info.hasArea) row(s.t('spell.d.area'), '${info.areaFeet} ft · ${s.t('area.${info.areaType}')}'),
            row(s.t('spell.d.target'), '${sp['target'] ?? ''}'),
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
                child: Wrap(spacing: 4, runSpacing: 4, children: [
                  for (final t in (sp['traits'] as List? ?? const []))
                    Chip(visualDensity: VisualDensity.compact, label: Text('$t', style: const TextStyle(fontSize: 11))),
                ]),
              ),
            const Divider(),
            Text.rich(highlightDamageIcons(s.pick(sp['description']), const TextStyle(fontSize: 13, height: 1.4))),
            if (sp['higher'] != null) ...[
              const SizedBox(height: 8),
              Text.rich(highlightDamageIcons(s.pick(sp['higher']), const TextStyle(fontSize: 12, height: 1.4, color: HubColors.textMuted))),
            ],
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
    ),
  );
}
