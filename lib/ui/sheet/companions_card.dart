import 'package:material_ui/material_ui.dart';

import '../../combat/combat.dart';
import '../../core/l10n.dart';
import '../../games/bestiary.dart';
import '../../games/creature_terms.dart';
import '../../rules/creature_art.dart' show creatureArtFor;
import '../../rules/companions.dart';
import '../../rules/forms_summons.dart';
import '../widgets/radial_picker.dart';
import 'character_sheet.dart';
import 'sheet_icons.dart';
import 'sheet_style.dart';

/// Familiar, companhia animal e drone na aba de classe (José, 30/12): o que
/// a ficha permite ter (pelos talentos e habilidades de classe), a criatura
/// escolhida e os números dela. A ação especial "Invocar ..." da hotbar põe
/// o token no mapa.
class CompanionsCard extends StatelessWidget {
  const CompanionsCard({super.key, required this.sheet});
  final CharacterSheet sheet;

  static String kindLabel(AppStrings s, String kind) => s.t('companion.$kind');

  /// Tipos que a ficha permite (talentos, habilidades de classe e o que já tem).
  static Set<String> kindsOf(CharacterSheet sheet) => companionKindsOf(sheet.engine, sheet.character);

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = sheet.character;
    final kinds = kindsOf(sheet).toList()..sort();
    if (kinds.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SheetTitle(s.t('companion.title')),
      for (final kind in kinds) ...[
        for (final comp in c.companions.where((x) => x['kind'] == kind)) _tile(context, s, comp),
        if (!c.companions.any((x) => x['kind'] == kind))
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton.icon(
              key: ValueKey('companion-add-$kind'),
              onPressed: () => _choose(context, kind),
              icon: Icon(kind == 'drone' ? Icons.smart_toy : Icons.pets),
              label: Text(s.t('companion.choose', {'kind': kindLabel(s, kind)})),
            ),
          ),
      ],
      Text(s.t('companion.hint'), style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
      const SizedBox(height: 8),
    ]);
  }

  Widget _tile(BuildContext context, AppStrings s, Map<String, dynamic> comp) {
    final cr = liveCompanion(sheet.engine, sheet.character, comp) ?? <String, dynamic>{};
    final base = CompanionCatalog.byId(comp['companionId'] as String?);
    final pt = s.language == AppLanguage.pt;
    final art = creatureArtFor(sheet.engine.system.id, cr);
    // Apelido: o nome do catálogo (salvo em inglês nas fichas antigas) sai traduzido.
    final nick = '${comp['name'] ?? ''}';
    final crName = base != null ? CompanionCatalog.text(base, 'name', pt: pt) : Bestiary.nameOf(cr);
    final title = nick.isEmpty || base != null && nick == base['name'] ? crName : nick;
    return Card(
      key: ValueKey('companion-${comp['id']}'),
      child: ListTile(
        leading: CircleAvatar(
          backgroundImage: art == null ? null : AssetImage(art),
          child: art == null ? Icon(comp['kind'] == 'drone' ? Icons.smart_toy : Icons.pets) : null,
        ),
        title: Text('$title · ${kindLabel(s, '${comp['kind']}')}'),
        subtitle: Text([
          '$crName (${s.t('sheet.level', {'n': '${cr['level']}'})})',
          ...companionLines(s, base, cr, saves: true),
        ].join('\n'), style: const TextStyle(fontSize: 12)),
        isThreeLine: true,
        trailing: sheet.buildLocked
            ? null
            : PopupMenuButton<String>(
                key: ValueKey('companion-menu-${comp['id']}'),
                onSelected: (v) async {
                  if (v == 'rename') await _rename(context, comp);
                  if (v == 'change' && context.mounted) await _choose(context, '${comp['kind']}', replace: comp);
                  if (v == 'remove') {
                    sheet.character.companions.remove(comp);
                    sheet.onChanged();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'rename', child: Text(s.t('companion.rename'))),
                  PopupMenuItem(value: 'change', child: Text(s.t('companion.change'))),
                  PopupMenuItem(value: 'remove', child: Text(s.t('companion.remove'))),
                ],
              ),
      ),
    );
  }

  Future<void> _rename(BuildContext context, Map<String, dynamic> comp) async {
    final s = context.strings;
    final ctl = TextEditingController(text: '${comp['name'] ?? ''}');
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('companion.rename')),
        content: TextField(key: const ValueKey('companion-name'), controller: ctl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text.trim()), child: Text(s.t('common.ok'))),
        ],
      ),
    );
    ctl.dispose();
    if (name == null) return;
    comp['name'] = name;
    sheet.onChanged();
  }

  Future<void> _choose(BuildContext context, String kind, {Map<String, dynamic>? replace}) async {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    // Drone e companhia animal: chassis e animais oficiais, no nível da ficha.
    if (kind != 'familiar' && CompanionCatalog.forKind(e.system.id, kind).isNotEmpty) {
      final base = await pickCompanionBase(context, e.system.id, kind, level: c.level);
      if (base == null) return;
      if (replace != null) {
        replace
          ..['companionId'] = base['id']
          ..['creature'] = companionStats(base, level: c.level);
      } else {
        c.companions.add(newCompanion(kind, base, level: c.level, name: CompanionCatalog.text(base, 'name', pt: s.language == AppLanguage.pt)));
      }
      sheet.onChanged();
      return;
    }
    final all = (await Bestiary.load(e.system.id)).creatures;
    if (!context.mounted) return;
    final list = creaturesFor(all, companionTraits(kind), companionMaxLevel(kind, c.level));
    if (list.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('summon.none'))));
      return;
    }
    final pick = await showRadialPicker<Map<String, dynamic>>(
      context,
      title: s.t('companion.choose', {'kind': kindLabel(s, kind)}),
      keyPrefix: 'companion',
      options: [
        for (final cr in list)
          RadialOption(cr,
              name: '${Bestiary.nameOf(cr)} (${s.t('sheet.level', {'n': '${cr['level']}'})})',
              description: '${s.t('bestiary.hpShort')} ${cr['hp']} · ${s.t('bestiary.acShort')} ${cr['ac']} · ${cr['speed'] ?? ''}',
              image: creatureArtFor(e.system.id, cr),
              icon: kind == 'drone' ? Icons.smart_toy : Icons.pets),
      ],
    );
    if (pick == null) return;
    var creature = Map<String, dynamic>.from(pick);
    if (kind == 'familiar') {
      final cb = CharacterCombatant(e, c);
      final ability = e.castingAbility(c);
      creature = familiarStats(creature,
          level: c.level,
          ac: cb.ac,
          saves: {for (final id in const ['fortitude', 'reflex', 'will']) id: cb.saveBonus(id)},
          spellMod: ability == null ? 0 : e.modifier(c, ability));
    }
    if (replace != null) {
      replace['creature'] = creature;
    } else {
      c.companions.add({
        'id': '$kind-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}',
        'kind': kind,
        'name': Bestiary.nameOf(pick),
        'creature': creature,
      });
    }
    sheet.onChanged();
  }
}

/// Seletor central com os chassis de drone ou os animais de companhia
/// (usado na criação da ficha e na aba de classe).
Future<Map<String, dynamic>?> pickCompanionBase(BuildContext context, String systemId, String kind, {required int level}) {
  final s = context.strings;
  return showRadialPicker<Map<String, dynamic>>(
    context,
    title: s.t('companion.choose', {'kind': CompanionsCard.kindLabel(s, kind)}),
    keyPrefix: 'companion',
    options: [
      for (final base in CompanionCatalog.forKind(systemId, kind))
        RadialOption(base,
            name: CompanionCatalog.text(base, 'name', pt: s.language == AppLanguage.pt),
            description: companionLines(s, base, companionStats(base, level: level), summary: true).join('\n'),
            icon: kind == 'drone' ? Icons.smart_toy : Icons.pets),
    ],
  );
}

/// Deslocamento de um companheiro do catálogo em metros (1,5 m a cada 5 pés),
/// no idioma da tela.
String companionSpeedText(AppStrings s, Map base) {
  final pt = s.language == AppLanguage.pt;
  final speed = (base['speed'] as Map?) ?? const {'land': 25};
  String m(Object? ft) {
    final v = ((ft as num?) ?? 0) / 5 * 1.5;
    final n = v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
    return '${pt ? n.replaceAll('.', ',') : n} m';
  }

  return [
    m(speed['land'] ?? 25),
    for (final e in speed.entries)
      if (e.key != 'land') '${s.t('companion.move.${e.key}')} ${m(e.value)}',
  ].join(', ');
}

/// Resumo de um companheiro no idioma da tela (escolha, criação e ficha):
/// PV, CA, tamanho e deslocamento, salvaguardas ([saves]), Golpes, sentidos
/// e benefício de apoio. [base] nulo: criatura do bestiário (familiar).
List<String> companionLines(AppStrings s, Map? base, Map st, {bool summary = false, bool saves = false}) {
  final pt = s.language == AppLanguage.pt;
  final sv = (st['saves'] as Map?) ?? const {};
  final senses = '${base?['senses'] ?? ''}'.trim();
  final support = base == null
      ? '${((st['abilities'] as List?) ?? const []).whereType<Map>().where((a) => a['id'] == 'support_benefit').firstOrNull?['text'] ?? ''}'
      : CompanionCatalog.text(base, 'support', pt: pt);
  return [
    if (summary && base != null) CompanionCatalog.text(base, 'summary', pt: pt),
    [
      '${s.t('bestiary.hpShort')} ${st['hp']}',
      '${s.t('bestiary.acShort')} ${st['ac']}',
      if (st['size'] != null) CreatureTerms.size('${st['size']}', pt: pt),
      if (base != null) companionSpeedText(s, base) else if (st['speed'] != null) '${st['speed']}',
    ].join(' · '),
    if (saves) '${s.t('bestiary.savesShort')} ${sv['fortitude'] ?? '—'}/${sv['reflex'] ?? '—'}/${sv['will'] ?? '—'}',
    for (final x in creatureStrikes(st, unarmedName: s.t('bar.unarmed')).take(3))
      '${_cap(CreatureTerms.strike('${x['name']}', pt: pt))} +${x['bonus']} (${CreatureTerms.damageText('${x['damage']}', pt: pt)})',
    if (senses.isNotEmpty && senses.toLowerCase() != 'normal') '${s.t('bestiary.senses')}: ${CompanionCatalog.senses(senses, pt: pt)}',
    if (support.isNotEmpty) '${s.t('companion.support')}: $support',
  ].where((x) => x.isNotEmpty).toList();
}

String _cap(String v) => v.isEmpty ? v : v[0].toUpperCase() + v.substring(1);
