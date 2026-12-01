import 'dart:math';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dice.dart';
import '../core/l10n.dart';
import '../core/platform.dart';
import '../games/game_system.dart';
import '../rules/character.dart';
import '../rules/rules_engine.dart';
import '../saves/save_repository.dart';
import 'items/item_editor.dart';
import 'sheet/action_bar.dart';
import 'sheet/character_sheet.dart';
import 'sheet/new_character_dialog.dart';
import 'table/table_view.dart';
import 'theme.dart';
import 'widgets/hub_widgets.dart';
import 'widgets/rule_term.dart';

/// Tela da campanha: fichas automatizadas, modo da mesa, regras do sistema
/// e rolador de dados, com autosave a cada 5 minutos. A mesa virtual
/// (mapa, tokens, fog of war) entra na etapa 3.
class CampaignScreen extends StatefulWidget {
  const CampaignScreen({
    super.key,
    required this.save,
    required this.system,
    required this.saves,
  });

  final SaveGame save;
  final GameSystem system;
  final SaveRepository saves;

  @override
  State<CampaignScreen> createState() => _CampaignScreenState();
}

class _CampaignScreenState extends State<CampaignScreen> {
  late final Autosave _autosave = Autosave(() => _save(silent: true));
  late final RulesEngine _engine = RulesEngine(widget.system);
  final _roller = DiceRoller();
  final _diceController = TextEditingController(text: '1d20');
  late final List<Character> _characters;
  String? _selectedId;
  late TableMode _mode;
  DateTime? _lastSaved;

  Map<String, dynamic> get _campaign => widget.save.campaign;

  List<dynamic> get _rollLog =>
      (_campaign['rollLog'] as List?) ?? (_campaign['rollLog'] = <dynamic>[]);

  Character? get _selected =>
      _characters.where((c) => c.id == _selectedId).firstOrNull ?? _characters.firstOrNull;

  @override
  void initState() {
    super.initState();
    _characters = ((_campaign['characters'] as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Character.fromJson(Map<String, dynamic>.from(m)))
        .toList();
    _mode = TableMode.values.firstWhere(
      (m) => m.name == _campaign['tableMode'],
      orElse: () => TableMode.exploration,
    );
    _lastSaved = widget.save.updatedAt;
    _autosave.start();
  }

  @override
  void dispose() {
    _autosave.stop();
    _sync();
    widget.saves.save(widget.save);
    _diceController.dispose();
    super.dispose();
  }

  /// Copia o estado da tela para o save (fichas e modo da mesa).
  void _sync() {
    _campaign['characters'] = _characters.map((c) => c.toJson()).toList();
    _campaign['tableMode'] = _mode.name;
  }

  void _changed() => setState(_sync);

  Future<void> _save({bool silent = false}) async {
    _sync();
    await widget.saves.save(widget.save);
    _lastSaved = widget.save.updatedAt;
    if (!mounted) return;
    setState(() {});
    if (!silent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(context.tr('campaign.saved'))));
    }
  }

  // ---------------------------------------------------------------- Dados

  void _log(Map<String, dynamic> entry) {
    setState(() {
      _rollLog.insert(0, {...entry, 'at': DateTime.now().toIso8601String()});
      if (_rollLog.length > 100) _rollLog.removeRange(100, _rollLog.length);
    });
  }

  void _roll(String expr, {String? label}) {
    try {
      final r = _roller.roll(expr);
      _log({
        'label': ?label,
        'expr': expr,
        'total': r.total,
        'detail': r.breakdown,
        'crit': r.isNatural20 ? 'nat20' : (r.isNatural1 ? 'nat1' : null),
      });
    } on FormatException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _rollLine(Character c, String label, StatLine line) {
    final s = context.strings;
    final who = '${c.name} · $label';
    if (line.autoFail != null) {
      _log({
        'label': who,
        'expr': s.t('sheet.autoFail', {'cond': s.pick(_engine.conditionDef(line.autoFail!)?['name'])}),
        'total': '✕',
        'detail': '',
        'crit': 'nat1',
      });
      return;
    }
    var expr = line.rollExpression(_engine.checkDice);
    // Rolagem com d20 único: detecta crítico/falha natural mesmo com modificador.
    final r = _roller.roll(expr);
    final natural = r.groups.isNotEmpty && r.groups.first.sides == 20 && r.groups.first.kept.length == 1
        ? r.groups.first.kept.first
        : null;
    final modeText = switch (line.mode) {
      RollMode.advantage => ' (${s.t('roll.advantage')})',
      RollMode.disadvantage => ' (${s.t('roll.disadvantage')})',
      RollMode.normal => '',
    };
    expr = '$expr$modeText';
    _log({
      'label': who,
      'expr': expr,
      'total': r.total,
      'detail': r.breakdown,
      'crit': natural == 20 ? 'nat20' : (natural == 1 ? 'nat1' : null),
    });
  }

  /// Ataque com arma: rola acerto e dano juntos (crítico natural da 5e dobra
  /// os dados) e registra os efeitos ao acertar para o mestre aplicar no alvo.
  void _rollAttack(Character c, Attack atk, String label) {
    final s = context.strings;
    final expr = atk.line.rollExpression(_engine.checkDice);
    final r = _roller.roll(expr);
    final natural = r.groups.isNotEmpty && r.groups.first.sides == 20 && r.groups.first.kept.length == 1
        ? r.groups.first.kept.first
        : null;
    final crit = natural == 20;
    var dmgExpr = atk.damage;
    if (crit && !_engine.runeModel) {
      dmgExpr = dmgExpr.replaceAllMapped(
          RegExp(r'(\d+)d(\d+)'), (m) => '${int.parse(m[1]!) * 2}d${m[2]}');
    }
    final dmg = _roller.roll(dmgExpr);
    final types = (_engine.system.raw['damageTypes'] as Map?) ?? const {};
    _log({
      'label': '${c.name} · $label',
      'expr': '$expr${atk.line.mode == RollMode.normal ? '' : ' (${s.t('roll.${atk.line.mode.name}')})'}',
      'total': r.total,
      'detail': r.breakdown,
      'crit': crit ? 'nat20' : (natural == 1 ? 'nat1' : null),
      'damage': dmg.total,
      'damageDetail': '$dmgExpr = ${dmg.breakdown} ${s.pick(types[atk.damageType] ?? atk.damageType)}',
      if (atk.onHit.isNotEmpty) 'onHit': atk.onHit,
    });
  }

  Future<void> _applyEffect(Map effect) async {
    final s = context.strings;
    final cond = _engine.conditionDef('${effect['condition']}');
    if (cond == null) return;
    final target = await showDialog<Character>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(s.t('atk.applyTo', {'cond': s.pick(cond['name'])})),
        children: [
          for (final ch in _characters)
            SimpleDialogOption(onPressed: () => Navigator.pop(ctx, ch), child: Text(ch.name)),
        ],
      ),
    );
    if (target == null || !mounted) return;
    _engine.addCondition(target, cond['id'] as String, value: (effect['value'] as num?)?.toInt() ?? 1);
    _changed();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(s.t('atk.applied', {'cond': s.pick(cond['name']), 'name': target.name}))));
  }

  Future<void> _openItems() => showItemLibrary(
        context,
        engine: _engine,
        library: _itemLibrary,
        characters: _characters,
        onChanged: _changed,
      );

  List<Map<String, dynamic>> get _itemLibrary {
    final raw = _campaign['itemLibrary'];
    if (raw is List<Map<String, dynamic>>) return raw;
    final list = ((raw as List?) ?? const [])
        .whereType<Map>()
        .map((m) => Map<String, dynamic>.from(m))
        .toList();
    _campaign['itemLibrary'] = list;
    return list;
  }

  // ---------------------------------------------------------------- Personagens

  Future<void> _newCharacter() async {
    final created = await showDialog<Character>(
      context: context,
      builder: (_) => NewCharacterDialog(engine: _engine),
    );
    if (created == null) return;
    _characters.add(created);
    _selectedId = created.id;
    _changed();
  }

  Future<void> _deleteCharacter(Character c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(ctx.tr('sheet.deleteConfirm', {'name': c.name})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.tr('common.cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ctx.tr('saves.delete'))),
        ],
      ),
    );
    if (ok != true) return;
    _characters.remove(c);
    _changed();
  }

  /// Oferece o level up ao jogador. Em modo por turnos ou combate, só avisa
  /// e a oferta volta quando a mesa retornar à exploração.
  Future<void> _offerLevelUp(Character c) async {
    if (!_engine.levelUpAvailable(c) || !mounted) return;
    final s = context.strings;
    if (_engine.levelUpBlocked(_mode)) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.t('sheet.levelUpLater', {'name': c.name}))));
      return;
    }
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('sheet.levelUp')),
        content: Text(s.t('sheet.levelUpAsk', {'name': c.name, 'level': '${c.level + 1}'})),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.t('sheet.later'))),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.upgrade),
            label: Text(s.t('sheet.now')),
          ),
        ],
      ),
    );
    if (go != true || !mounted) return;
    final result = _engine.levelUp(c, _mode);
    _changed();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('sheet.levelUpDone',
            {'name': c.name, 'level': '${result.newLevel}', 'hp': '${result.hpGained}'})),
        content: result.features.isEmpty
            ? null
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final f in result.features)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.auto_awesome, color: HubColors.gold),
                      title: Text(s.pick(f)),
                    ),
                ],
              ),
        actions: [
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      ),
    );
    // Pode haver mais de um nível pendente (ex.: muito XP de uma vez).
    if (_engine.levelUpAvailable(c)) await _offerLevelUp(c);
  }

  Future<void> _setMode(TableMode mode) async {
    setState(() => _mode = mode);
    _sync();
    if (mode == TableMode.exploration) {
      for (final c in List.of(_characters)) {
        await _offerLevelUp(c);
      }
    }
  }

  Future<void> _host() => showDialog<void>(context: context, builder: (_) => const _HostDialog());

  // ---------------------------------------------------------------- Layout

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final sys = widget.system;
    final width = MediaQuery.sizeOf(context).width;
    final wide = width > 1000;
    final t = _lastSaved;
    final savedLabel = t == null
        ? ''
        : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

    final sheets = _buildSheets(context, wide);
    final c = _selected;
    final bar = c == null
        ? const SizedBox.shrink()
        : ActionBar(
            key: ValueKey('bar-${c.id}'),
            engine: _engine,
            character: c,
            mode: _mode,
            onRoll: (label, line) => _rollLine(c, label, line),
            onChanged: _changed,
            collapsible: isMobile || !wide,
            onAttack: (atk, label) => _rollAttack(c, atk, label),
          );

    final table = TableView(
      engine: _engine,
      campaign: _campaign,
      campaignId: widget.save.id,
      characters: _characters,
      mode: _mode,
      selectedCharacterId: c?.id,
      onSelectCharacter: (id) => setState(() => _selectedId = id),
      onChanged: _changed,
      onLog: _log,
    );
    final rules = _RulesView(system: sys);
    final dice = _DicePanel(
      system: sys,
      controller: _diceController,
      log: _rollLog,
      onRoll: (e) => _roll(e),
      engine: _engine,
      onApplyEffect: _applyEffect,
    );

    return DefaultTabController(
      length: wide ? 3 : 4,
      child: HubScaffold(
        inGame: true,
        title: '${widget.save.campaignName} · ${sys.shortName}',
        maxWidth: 1600,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Tooltip(
              message: s.t('campaign.autosave'),
              child: Row(children: [
                const Icon(Icons.autorenew, size: 18, color: HubColors.textMuted),
                const SizedBox(width: 4),
                Text(savedLabel, style: const TextStyle(color: HubColors.textMuted)),
              ]),
            ),
          ),
          IconButton(
              tooltip: '${s.t('item.library')} · ${s.t('item.dmOnly')}',
              onPressed: _openItems,
              icon: const Icon(Icons.auto_fix_high)),
          IconButton(tooltip: s.t('common.save'), onPressed: _save, icon: const Icon(Icons.save)),
          IconButton(
              tooltip: s.t('campaign.host'),
              onPressed: _host,
              icon: const Icon(Icons.wifi_tethering)),
          const SizedBox(width: 8),
        ],
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            children: [
              _ModeBar(mode: _mode, onChanged: _setMode),
              const SizedBox(height: 6),
              Expanded(
                child: wide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: Column(children: [
                              TabBar(tabs: [
                                Tab(text: s.t('campaign.table')),
                                Tab(text: s.t('campaign.sheets')),
                                Tab(text: s.t('campaign.rules')),
                              ]),
                              Expanded(
                                child: TabBarView(
                                  // Sem deslizar entre abas: o arrasto é do mapa.
                                  physics: const NeverScrollableScrollPhysics(),
                                  children: [table, sheets, rules],
                                ),
                              ),
                            ]),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(width: 330, child: dice),
                        ],
                      )
                    : Column(children: [
                        TabBar(tabs: [
                          Tab(text: s.t('campaign.table')),
                          Tab(text: s.t('campaign.sheets')),
                          Tab(text: s.t('campaign.rules')),
                          Tab(text: s.t('campaign.dice')),
                        ]),
                        Expanded(
                          child: TabBarView(
                            physics: const NeverScrollableScrollPhysics(),
                            children: [table, sheets, rules, dice],
                          ),
                        ),
                      ]),
              ),
              bar,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSheets(BuildContext context, bool wide) {
    final s = context.strings;
    final c = _selected;
    final sheet = c == null
        ? Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(s.t('sheet.none')),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _newCharacter,
                icon: const Icon(Icons.person_add),
                label: Text(s.t('sheet.new')),
              ),
            ]),
          )
        : CharacterSheet(
            key: ValueKey(c.id),
            engine: _engine,
            character: c,
            mode: _mode,
            onChanged: _changed,
            onRoll: (label, line) => _rollLine(c, label, line),
            onLevelUp: () => _offerLevelUp(c),
            onDelete: () => _deleteCharacter(c),
          );

    if (!wide) {
      return Column(children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(vertical: 8),
            children: [
              for (final ch in _characters)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    selected: ch.id == c?.id,
                    label: Text(_engine.levelUpAvailable(ch) ? '${ch.name} ⬆' : ch.name),
                    onSelected: (_) => setState(() => _selectedId = ch.id),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.person_add, size: 18),
                label: Text(s.t('sheet.new')),
                onPressed: _newCharacter,
              ),
            ],
          ),
        ),
        Expanded(child: sheet),
      ]);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 230,
            child: Card(
              child: ListView(
                padding: const EdgeInsets.all(8),
                children: [
                  for (final ch in _characters) _CharacterTile(
                    engine: _engine,
                    character: ch,
                    selected: ch.id == c?.id,
                    onTap: () => setState(() => _selectedId = ch.id),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _newCharacter,
                    icon: const Icon(Icons.person_add),
                    label: Text(s.t('sheet.new')),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(child: sheet),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Peças da tela

class _ModeBar extends StatelessWidget {
  const _ModeBar({required this.mode, required this.onChanged});
  final TableMode mode;
  final ValueChanged<TableMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    IconData icon(TableMode m) => switch (m) {
          TableMode.exploration => Icons.explore,
          TableMode.turns => Icons.hourglass_bottom,
          TableMode.combat => Icons.sports_kabaddi,
        };
    return Row(children: [
      Text(s.t('mode.title'), style: const TextStyle(color: HubColors.textMuted)),
      const SizedBox(width: 12),
      Flexible(
        child: SegmentedButton<TableMode>(
          showSelectedIcon: false,
          segments: [
            for (final m in TableMode.values)
              ButtonSegment(value: m, icon: Icon(icon(m)), label: Text(s.t('mode.${m.name}'))),
          ],
          selected: {mode},
          onSelectionChanged: (v) => onChanged(v.first),
        ),
      ),
    ]);
  }
}

class _CharacterTile extends StatelessWidget {
  const _CharacterTile({
    required this.engine,
    required this.character,
    required this.selected,
    required this.onTap,
  });

  final RulesEngine engine;
  final Character character;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final c = character;
    final max = engine.maxHp(c);
    final cls = engine.classOf(c);
    return Card(
      color: selected ? HubColors.panelLight : HubColors.panel,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
              ),
              if (engine.levelUpAvailable(c))
                const Icon(Icons.upgrade, size: 18, color: HubColors.gold),
            ]),
            Text(
              '${cls == null ? '' : '${s.pick(cls['name'])} · '}${s.t('sheet.level', {'n': '${c.level}'})}',
              style: const TextStyle(fontSize: 12, color: HubColors.textMuted),
            ),
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (c.hp / max).clamp(0.0, 1.0),
                minHeight: 5,
                color: Color.lerp(HubColors.ember, const Color(0xFF4CAF50), c.hp / max),
              ),
            ),
            if (c.conditions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  c.conditions.map((a) => s.pick(engine.conditionDef(a.id)?['name'])).join(', '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: HubColors.ember),
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

class _RulesView extends StatelessWidget {
  const _RulesView({required this.system});

  final GameSystem system;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final prog = system.progression;
    final combat = system.combat;
    final prof = system.proficiency;
    final ranks = (prof['ranks'] as List?)?.whereType<Map>().toList() ?? const [];
    final actions = (combat['actions'] as List?)?.whereType<Map>().toList() ?? const [];
    final skillsByAttr = <String, List<Map<String, dynamic>>>{};
    for (final sk in system.skills) {
      skillsByAttr.putIfAbsent(sk['attribute']?.toString() ?? '-', () => []).add(sk);
    }

    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        children: [
          SectionTitle(s.t('campaign.attributes')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in system.attributes)
              RuleTerm(
                leading: CircleAvatar(
                  backgroundColor: HubColors.goldDeep,
                  child: Text(s.pick(a['abbr']),
                      style: const TextStyle(fontSize: 9, color: Colors.black)),
                ),
                label: s.pick(a['name']),
                explanation: s.pick(a['description']),
              ),
          ]),
          if (system.skills.isNotEmpty) ...[
            SectionTitle(s.t('campaign.skills')),
            for (final entry in skillsByAttr.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final sk in entry.value)
                    RuleTerm(
                      label: '${s.pick(sk['name'])} (${_abbr(s, entry.key)})',
                      explanation: s.pick(sk['description']),
                    ),
                ]),
              ),
          ],
          if (ranks.isNotEmpty) ...[
            SectionTitle(s.t('campaign.ranks')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final r in ranks)
                RuleTerm(
                  label: r['multiplier'] != null
                      ? '${s.pick(r['name'])} (×${r['multiplier']})'
                      : '${s.pick(r['name'])} (+${r['bonus']}${r['addLevel'] == true ? ' + nv' : ''})',
                  explanation: s.pick(r['description']),
                ),
            ]),
          ],
          if (actions.isNotEmpty || combat['initiative'] != null) ...[
            SectionTitle(s.t('campaign.actions')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              if (combat['initiative'] is Map)
                RuleTerm(
                  leading: const Icon(Icons.bolt, size: 18),
                  label: '${s.t('campaign.initiative')}: ${(combat['initiative'] as Map)['roll']}',
                  explanation: s.pick((combat['initiative'] as Map)['description']),
                ),
              for (final a in actions)
                RuleTerm(
                  label: '${s.pick(a['name'])}${a['perTurn'] != null ? ' ×${a['perTurn']}' : ''}',
                  explanation: s.pick(a['description']),
                ),
            ]),
          ],
          if (prog.isNotEmpty) ...[
            SectionTitle(s.t('campaign.progression')),
            Text(
              '${s.t('campaign.maxLevel')}: ${prog['maxLevel'] ?? '-'} · '
              '${((prog['modes'] as List?) ?? const []).map((m) => m == 'xp' ? 'XP' : s.t('sheet.milestone')).join(' / ')}',
            ),
          ],
          if (system.conditions.isNotEmpty) ...[
            SectionTitle(s.t('campaign.conditions')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in system.conditions)
                RuleTerm(
                  leading: c['source'] == 'bg3'
                      ? const Icon(Icons.star, size: 16, color: HubColors.ember)
                      : null,
                  label: s.pick(c['name']),
                  explanation: s.pick(c['description']),
                ),
            ]),
          ],
          if (system.license != null)
            Padding(
              padding: const EdgeInsets.only(top: 20),
              child: Text(system.license!,
                  style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
            ),
        ],
      ),
    );
  }

  String _abbr(AppStrings s, String attrId) {
    final a = system.attributes.where((a) => a['id'] == attrId).firstOrNull;
    return a == null ? attrId : s.pick(a['abbr']);
  }
}

class _DicePanel extends StatelessWidget {
  const _DicePanel({
    required this.system,
    required this.controller,
    required this.log,
    required this.onRoll,
    required this.engine,
    required this.onApplyEffect,
  });

  final GameSystem system;
  final TextEditingController controller;
  final List<dynamic> log;
  final ValueChanged<String> onRoll;
  final RulesEngine engine;
  final ValueChanged<Map> onApplyEffect;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final types = ((system.dice['types'] as List?) ??
            const ['d4', 'd6', 'd8', 'd10', 'd12', 'd20', 'd100'])
        .map((e) => e.toString())
        .toList();
    return Card(
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionTitle(s.t('campaign.dice')),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final d in types)
                ActionChip(
                  avatar: const Icon(Icons.casino, size: 16),
                  label: Text(d),
                  onPressed: () => onRoll('1$d'),
                ),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9dDkKhHlL+\-% ]')),
                  ],
                  decoration: InputDecoration(isDense: true, hintText: s.t('campaign.rollHint')),
                  onSubmitted: onRoll,
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(onPressed: () => onRoll(controller.text), child: Text(s.t('campaign.roll'))),
            ]),
            const SizedBox(height: 12),
            Expanded(
              child: ListView.builder(
                itemCount: log.length,
                itemBuilder: (_, i) {
                  final e = log[i] as Map;
                  final crit = e['crit'];
                  final color = crit == 'nat20'
                      ? HubColors.gold
                      : crit == 'nat1'
                          ? HubColors.ember
                          : HubColors.text;
                  return Opacity(
                    opacity: max(0.4, 1 - i * 0.07),
                    child: ListTile(
                      dense: true,
                      leading: SizedBox(
                        width: 44,
                        child: Text('${e['total']}',
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: color)),
                      ),
                      title: Text(e['label'] as String? ?? '${e['expr']}'),
                      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text([
                          if (e['label'] != null) '${e['expr']}',
                          if ('${e['detail']}'.isNotEmpty) '${e['detail']}',
                        ].join('  ')),
                        if (e['damage'] != null)
                          Text(
                            '${s.t('atk.damage')}: ${e['damage']}${crit == 'nat20' ? ' (${s.t('atk.crit')})' : ''}  ·  ${e['damageDetail']}',
                            style: const TextStyle(color: HubColors.ember, fontWeight: FontWeight.w600),
                          ),
                        for (final h in ((e['onHit'] as List?) ?? const []).whereType<Map>())
                          Builder(builder: (context) {
                            final cond = engine.conditionDef('${h['condition']}');
                            final save = h['save'] as Map?;
                            final saveDef = engine.saves.where((sv) => sv['id'] == save?['attribute']).firstOrNull;
                            final name = s.pick(cond?['name'] ?? h['condition']);
                            return Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: ActionChip(
                                avatar: const Icon(Icons.flash_on, size: 16, color: HubColors.ember),
                                label: Text([
                                  s.t('atk.apply', {'cond': '$name${(h['value'] ?? 1) != 1 ? ' ${h['value']}' : ''}'}),
                                  if (save != null)
                                    s.t('atk.saveDc', {'save': s.pick(saveDef?['name'] ?? save['attribute']), 'dc': '${save['dc'] ?? '?'}'}),
                                ].join(' · ')),
                                onPressed: () => onApplyEffect(h),
                              ),
                            );
                          }),
                      ]),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HostDialog extends StatefulWidget {
  const _HostDialog();

  @override
  State<_HostDialog> createState() => _HostDialogState();
}

class _HostDialogState extends State<_HostDialog> {
  static const _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  late final String _code =
      List.generate(8, (_) => _alphabet[Random.secure().nextInt(_alphabet.length)]).join();
  final _password = TextEditingController();
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    final valid = _password.text.length >= 4;
    return AlertDialog(
      title: Text(context.tr('host.title')),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.tr('host.code'), style: const TextStyle(color: HubColors.textMuted)),
            Row(children: [
              SelectableText(_code,
                  style: const TextStyle(
                      fontFamily: headingFont, fontSize: 34, letterSpacing: 6, color: HubColors.gold)),
              IconButton(
                icon: const Icon(Icons.copy),
                onPressed: () => Clipboard.setData(ClipboardData(text: _code)),
              ),
            ]),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: true,
              enabled: !_opened,
              decoration: InputDecoration(labelText: context.tr('host.password')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text(context.tr('host.note'),
                style: const TextStyle(fontSize: 12, color: HubColors.textMuted)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(context.tr('common.close'))),
        FilledButton(
          onPressed: valid && !_opened ? () => setState(() => _opened = true) : null,
          child: Text(_opened ? 'DM ✓' : context.tr('host.start')),
        ),
      ],
    );
  }
}
