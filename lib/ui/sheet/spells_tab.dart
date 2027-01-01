import '../widgets/radial_picker.dart';
import '../../rules/spell_heightening.dart';
import '../widgets/spell_details.dart';
import '../widgets/cost_icons.dart';
import '../../combat/spell_info.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';

import '../../rules/ancestry_rules.dart';
import '../../rules/rules_engine.dart';
import '../widgets/rule_term.dart';
import '../widgets/safe_build.dart';
import 'character_sheet.dart';
import 'known_spells_dialog.dart';
import 'sheet_icons.dart';
import 'sheet_style.dart';
import '../widgets/trait_icons.dart';

/// Aba "Magias": CD e ataque de magia, espaços por nível/círculo (clique para
/// gastar/recuperar), descansos, magias conhecidas/preparadas e conjuração.
class SpellsTab extends StatelessWidget {
  const SpellsTab({super.key, required this.sheet});
  final CharacterSheet sheet;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final slots = e.spellSlots(c);
    final ability = e.castingAbility(c);
    final dc = e.spellDc(c);
    final atk = e.spellAttack(c);
    final prepares = e.casterClasses(c).any((x) => (x.$1['spellcasting'] as Map)['prepared'] == true);

    final known = [
      for (final k in c.spells)
        if (k['custom'] == true ? k : e.spellById(k['id']) case final sp?) (k, sp),
    ]..sort((a, b) => ((a.$2['level'] as num?) ?? 0).compareTo((b.$2['level'] as num?) ?? 0));
    final byLevel = <int, List<(Map<String, dynamic>, Map<String, dynamic>)>>{};
    for (final x in known) {
      // Magias de foco num grupo à parte (gastam pontos de foco, não espaços).
      final key = x.$2['focus'] == true ? 99 : ((x.$2['level'] as num?) ?? 0).toInt();
      byLevel.putIfAbsent(key, () => []).add(x);
    }

    final focusLabel = e.focusCfg(c.classId)?['label'];
    String levelName(int l) => l == 99
        ? (focusLabel == null ? s.t('spell.focus') : s.pick(focusLabel))
        : (l == 0 ? s.t('spell.cantrips') : s.t('spell.rankN', {'n': '$l'}));

    return ListView(padding: const EdgeInsets.all(16), children: [
      if (ability == null)
        Text(s.t('spell.noCaster'), style: TextStyle(color: context.palette.inkMuted))
      else
        Wrap(spacing: 10, runSpacing: 10, children: [
          _stat(context, s.t('spell.ability'), sheet.attrAbbr(s, ability)),
          if (dc != null) _stat(context, s.t('spell.dc'), '$dc'),
          if (atk != null)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => sheet.onRoll(s.t('spell.attack'), StatLine([Part('base', atk)])),
              child: _stat(context, s.t('spell.attack'), signed(atk), rollable: true),
            ),
        ]),
      // Tipo de conjuração de cada classe: prepara antes ou é espontâneo.
      if (e.casterClasses(c).isNotEmpty) ...[
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 6, children: [
          for (final (cls, _) in e.casterClasses(c))
            Tooltip(
              message: s.t('spell.style.${e.castingStyle(cls)}Hint'),
              child: Chip(
                avatar: Icon(e.castingStyle(cls) == 'prepared' ? Icons.menu_book : Icons.bolt, size: 16, color: context.palette.accent),
                label: Text('${s.pick(cls['name'])} · ${s.t('spell.style.${e.castingStyle(cls)}')}'),
              ),
            ),
          if (prepares)
            Chip(
              avatar: Icon(_locked ? Icons.lock : Icons.lock_open, size: 16, color: _locked ? context.palette.danger : context.palette.inkMuted),
              label: Text(s.t('spell.preparedCount', {'n': '$_preparedNow', 'max': '${e.preparedLimit(c) ?? '-'}'})),
            ),
        ]),
        if (prepares && _locked)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(s.t('spell.prepareLocked'), style: TextStyle(fontSize: 12, color: context.palette.danger)),
          ),
      ],
      // Magias inatas (ancestralidade e talentos): conjura quem não é conjurador.
      if (e.innateSpellsOf(c) case final innate when innate.isNotEmpty) ...[
        SheetTitle(s.t('anc.innateSpells')),
        Wrap(spacing: 10, runSpacing: 10, children: [
          _stat(context, s.t('spell.dc'), '${e.innateSpellDc(c)}'),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => sheet.onRoll(s.t('spell.attack'), StatLine([Part('base', e.innateSpellAttack(c))])),
            child: _stat(context, s.t('spell.attack'), signed(e.innateSpellAttack(c)), rollable: true),
          ),
        ]),
        const SizedBox(height: 6),
        for (final sp in innate)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: traditionIconAsset('${sp['tradition']}') != null
                ? TraitIcon('${sp['tradition']}', size: 22, tooltip: s.t('npcSpell.trad.${sp['tradition']}'))
                : Icon(Icons.auto_awesome, size: 18, color: context.palette.accent),
            title: Text(s.pick(sp['name'])),
            subtitle: Text([
              if (sp['tradition'] != null) s.t('npcSpell.trad.${sp['tradition']}'),
              e.isCantrip(sp) ? s.t('spell.cantripShort') : s.t('spell.rankN', {'n': '${sp['innateRank']}'}),
              if (sp['atWill'] == true) s.t('anc.atWill') else if (sp['uses'] != null) '${e.innateUsesLeft(c, sp)}/${sp['uses']}',
              s.pick(sp['grantedBy']),
            ].join(' · '), style: const TextStyle(fontSize: 11)),
          ),
      ],
      if (slots.isNotEmpty) ...[
        SheetTitle(s.t('spell.slotsRanks')),
        for (var l = 1; l <= slots.length; l++)
          _slotRow(context, levelName(l), slots[l - 1], c.slotsUsed['$l'] ?? 0, (used) {
            c.slotsUsed['$l'] = used;
            sheet.onChanged();
          }),
        if (e.spellCfg['focus'] != null)
          _slotRow(context, s.t('spell.focus'), ((e.spellCfg['focus'] as Map)['max'] as num?)?.toInt() ?? 3,
              c.slotsUsed['focus'] ?? 0, (used) {
            c.slotsUsed['focus'] = used;
            sheet.onChanged();
          }),
        // Recuperar sem descanso: só o mestre (jogador descansa pelo Zzz).
        if (sheet.isDm)
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              onPressed: () {
                e.rest(c, long: true);
                sheet.onChanged();
              },
              icon: const Icon(Icons.bedtime_outlined),
              label: Text(s.t('spell.longRest')),
            ),
          ])
        else
          Text(s.t('spell.recoverByRest'), style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
      ],
      Row(children: [
        Expanded(child: SheetTitle(s.t('spell.known'))),
        // Trocar magias conhecidas (José, 31/12): não é regra do livro, então só o mestre.
        if (sheet.isDm)
          TextButton.icon(
            key: const ValueKey('spell-reknow'),
            onPressed: () => _reknow(context),
            icon: const Icon(Icons.swap_horiz),
            label: Text(s.t('spell.reknow')),
          ),
        TextButton.icon(
          // Magias novas vêm da subida de nível (ou o mestre adiciona).
          onPressed: sheet.buildLocked ? null : () => _addSpell(context),
          icon: const Icon(Icons.add),
          label: Text(s.t('spell.add')),
        ),
      ]),
      if (known.isEmpty) Text(s.t('spell.none'), style: TextStyle(color: context.palette.inkMuted)),
      for (final l in byLevel.keys.toList()..sort()) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 2),
          child: Text(levelName(l), style: TextStyle(color: context.palette.accent, fontWeight: FontWeight.w700)),
        ),
        for (final (k, sp) in byLevel[l]!) safeBuild('spell ${k['id']}', () => _spellRow(context, k, sp, prepares)),
      ],
    ]);
  }

  /// Em turnos/combate as magias preparadas ficam travadas.
  bool get _locked => sheet.mode != TableMode.exploration;

  int get _preparedNow => sheet.character.spells
      .where((k) => k['prepared'] == true && k['focus'] != true)
      .where((k) => !sheet.engine.isCantrip(k['custom'] == true ? k : (sheet.engine.spellById(k['id']) ?? const {})))
      .length;

  Widget _stat(BuildContext context, String label, String value, {bool rollable = false}) => Container(
        width: 130,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: context.palette.surface.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.palette.accent.withValues(alpha: 0.25)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: TextStyle(fontSize: 12, color: context.palette.inkMuted)),
          Row(children: [
            Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
            if (rollable) ...[const Spacer(), Icon(Icons.casino, size: 18, color: context.palette.accent)],
          ]),
        ]),
      );

  Widget _slotRow(BuildContext context, String label, int total, int used, ValueChanged<int> onSet) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(children: [
        SizedBox(width: 150, child: Text(label)),
        for (var i = 0; i < total; i++)
          GestureDetector(
            // Clicar num espaço disponível gasta; num gasto, recupera (só o
            // mestre: jogadores recuperam descansando).
            onTap: i < total - used ? () => onSet(used + 1) : (sheet.isDm ? () => onSet(used - 1) : null),
            child: Container(
              width: 20,
              height: 20,
              margin: const EdgeInsets.only(right: 4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < total - used ? const Color(0xFF9B7BFF) : Colors.transparent,
                border: Border.all(color: const Color(0xFF9B7BFF)),
              ),
            ),
          ),
        const SizedBox(width: 6),
        Text('${total - used}/$total', style: TextStyle(color: context.palette.inkMuted, fontSize: 12)),
      ]),
    );
  }

  Widget _spellRow(BuildContext context, Map<String, dynamic> k, Map<String, dynamic> sp, bool prepares) {
    final s = context.strings;
    final e = sheet.engine;
    final c = sheet.character;
    final level = ((sp['level'] as num?) ?? 0).toInt();
    final details = [
      for (final f in const ['school', 'range'])
        if (fieldText(sp[f]).isNotEmpty) fieldText(sp[f]),
      if (spellDurationText(s, sp['duration']).isNotEmpty) spellDurationText(s, sp['duration']),
      if (sp['concentration'] == true) s.t('spell.concentration'),
      if (sp['ritual'] == true) s.t('spell.ritual'),
      if (SpellInfo(sp).saveId != null) '${s.t('spell.save')}: ${SpellInfo(sp).saveId}',
    ].join(' · ');
    final prepared = k['prepared'] == true;

    return Card(
      margin: const EdgeInsets.only(bottom: 4),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(children: [
          if (prepares && level > 0)
            Tooltip(
              message: s.t(_locked ? 'spell.prepareLocked' : 'spell.prepared'),
              child: Checkbox(
                value: prepared,
                // Preparar só na exploração, até o limite.
                onChanged: _locked
                    ? null
                    : (v) {
                        final limit = e.preparedLimit(c);
                        if (v == true && limit != null && _preparedNow >= limit) {
                          ScaffoldMessenger.of(context)
                              .showSnackBar(SnackBar(content: Text(s.t('spell.preparedFull', {'max': '$limit'}))));
                          return;
                        }
                        k['prepared'] = v ?? false;
                        sheet.onChanged();
                      },
              ),
            ),
          Expanded(
            // Segurar o clique abre o pop-up completo da magia.
            child: GestureDetector(
              onLongPress: () => showSpellDetails(context, e, sp),
              child: RuleTooltip(
              title: s.pick(sp['name']),
              explanation: [s.pick(sp['description']), if (sp['higher'] != null) s.pick(sp['higher'])].join('\n\n'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.pick(sp['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                Row(children: [
                  // Custo em ícones (ação, ação bônus, duas ações...) no lugar do texto.
                  CostIcons(sp['actions'] ?? sp['castingTime'] ?? sp['cost'],
                      size: 15, style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
                  if (details.isNotEmpty)
                    Flexible(
                      child: Text(' $details', style: TextStyle(fontSize: 11, color: context.palette.inkMuted)),
                    ),
                ]),
              ]),
            ),
            ),
          ),
          IconButton(
            tooltip: s.t('spell.details'),
            icon: const Icon(Icons.info_outline, size: 18),
            onPressed: () => showSpellDetails(context, e, sp),
          ),
          IconButton(
            tooltip: s.t('spell.cast'),
            icon: const Icon(Icons.auto_fix_high, color: Color(0xFF9B7BFF)),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              if (level == 0) {
                sheet.onLog?.call({'label': '${c.name} · ${s.pick(sp['name'])}', 'expr': s.t('spell.cantrips'), 'total': '✦', 'detail': ''});
                return;
              }
              if (prepares && !prepared) {
                messenger.showSnackBar(SnackBar(content: Text(s.t('spell.notPrepared'))));
                return;
              }
              // Grau maior (José, 30/12): com "perguntar o grau" nas opções
              // do jogo, escolhe entre os graus com espaço; senão, o menor.
              var want = level;
              if (askSpellRank && (!prepares || SpellHeightening.heightens(e.system.id, sp))) {
                final slots = e.spellSlots(c);
                final ranks = [for (var l = level; l <= slots.length; l++) if ((c.slotsUsed['$l'] ?? 0) < slots[l - 1]) l];
                if (ranks.length > 1) {
                  final pick = await showSpellRankPicker(context, s.pick(sp['name']), ranks, ranksModel: e.spellCfg['model'] == 'ranks');
                  if (pick == null) return;
                  want = pick;
                }
              }
              final used = e.useSlot(c, want);
              if (used == null) {
                messenger.showSnackBar(SnackBar(content: Text(s.t('spell.noSlots'))));
                return;
              }
              final Map? heightened = used > level ? SpellHeightening.apply(e.system.id, sp, used)['damage'] as Map? : null;
              final dice = heightened?['dice'];
              sheet.onChanged();
              sheet.onLog?.call({
                'label': '${c.name} · ${s.pick(sp['name'])}',
                'expr': s.t('spell.castRank', {'n': '$used'}),
                'total': '✦',
                'detail': dice == null ? '' : '($dice)',
              });
            },
          ),
          if (!sheet.buildLocked)
            IconButton(
              tooltip: s.t('saves.delete'),
              icon: const Icon(Icons.close, size: 16),
              onPressed: () {
                c.spells.remove(k);
                sheet.onChanged();
              },
            ),
        ]),
      ),
    );
  }

  Future<void> _reknow(BuildContext context) async {
    final e = sheet.engine;
    final c = sheet.character;
    final chosen = await showDialog<Set<Object?>>(context: context, builder: (_) => KnownSpellsDialog(engine: e, character: c));
    if (chosen == null) return;
    KnownSpellsDialog.apply(e, c, chosen);
    sheet.onChanged();
  }

  Future<void> _addSpell(BuildContext context) async {
    final e = sheet.engine;
    final c = sheet.character;
    final picked = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _SpellPicker(
        available: e.spellsAvailable(c),
        all: e.allSpells,
        known: c.spells.map((k) => k['id']).toSet(),
      ),
    );
    if (picked == null) return;
    c.spells.add(picked['custom'] == true ? picked : {'id': picked['id'], 'prepared': false});
    sheet.onChanged();
  }
}

class _SpellPicker extends StatefulWidget {
  const _SpellPicker({required this.available, required this.all, required this.known});
  final List<Map<String, dynamic>> available;
  final List<Map<String, dynamic>> all;
  final Set<Object?> known;

  @override
  State<_SpellPicker> createState() => _SpellPickerState();
}

class _SpellPickerState extends State<_SpellPicker> {
  String _q = '';
  int? _level;
  bool _onlyMine = true;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final source = _onlyMine ? widget.available : widget.all;
    final maxLevel = source.fold<int>(0, (a, sp) => ((sp['level'] as num?) ?? 0).toInt() > a ? ((sp['level'] as num?) ?? 0).toInt() : a);
    final list = source
        .where((sp) => !widget.known.contains(sp['id']))
        .where((sp) => _level == null || sp['level'] == _level)
        .where((sp) => _q.isEmpty || s.pick(sp['name']).toLowerCase().contains(_q.toLowerCase()))
        .take(150)
        .toList();
    return AlertDialog(
      title: Text(s.t('spell.add')),
      content: SizedBox(
        width: 560,
        height: 480,
        child: Column(children: [
          TextField(
            autofocus: true,
            decoration: InputDecoration(isDense: true, prefixIcon: const Icon(Icons.search), hintText: s.t('item.search')),
            onChanged: (v) => setState(() => _q = v),
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              FilterChip(
                label: Text(s.t('spell.onlyMine')),
                selected: _onlyMine,
                onSelected: (v) => setState(() => _onlyMine = v),
              ),
              const SizedBox(width: 6),
              ChoiceChip(label: Text(s.t('spell.all')), selected: _level == null, onSelected: (_) => setState(() => _level = null)),
              for (var l = 0; l <= maxLevel; l++)
                Padding(
                  padding: const EdgeInsets.only(left: 4),
                  child: ChoiceChip(
                    label: Text(l == 0 ? s.t('spell.cantripShort') : '$l'),
                    selected: _level == l,
                    onSelected: (_) => setState(() => _level = l),
                  ),
                ),
            ]),
          ),
          const SizedBox(height: 6),
          Expanded(
            // Lista preguiçosa: só monta os itens visíveis.
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final sp = list[i];
                return ListTile(
                  dense: true,
                  title: Text(s.pick(sp['name'])),
                  subtitle: Text(
                    [
                      sp['level'] == 0 ? s.t('spell.cantrips') : '${s.t('spell.rankShort')} ${sp['level']}',
                      s.pick(sp['description']),
                    ].join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(context, sp),
                );
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        TextButton(
          onPressed: () async {
            final name = TextEditingController();
            final lvl = TextEditingController(text: '1');
            final desc = TextEditingController();
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(scrollable: true,
                title: Text(s.t('spell.custom')),
                content: Column(mainAxisSize: MainAxisSize.min, children: [
                  TextField(controller: name, decoration: InputDecoration(labelText: s.t('inv.name'))),
                  TextField(controller: lvl, decoration: InputDecoration(labelText: s.t('spell.levelField'))),
                  TextField(controller: desc, minLines: 2, maxLines: 6, decoration: InputDecoration(labelText: s.t('inv.notes'))),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('common.cancel'))),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('common.save'))),
                ],
              ),
            );
            if (ok == true && name.text.trim().isNotEmpty && context.mounted) {
              Navigator.pop(context, {
                'custom': true,
                'id': 'custom_${DateTime.now().microsecondsSinceEpoch}',
                'name': name.text.trim(),
                'level': int.tryParse(lvl.text) ?? 1,
                'description': desc.text.trim(),
                'prepared': true,
              });
            }
          },
          child: Text(s.t('spell.custom')),
        ),
      ],
    );
  }
}
