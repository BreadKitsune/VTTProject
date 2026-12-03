import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n.dart';
import '../../games/translations.dart';
import '../../rules/character.dart';
import '../../rules/rules_engine.dart';
import '../items/item_editor.dart' show costLabel, itemIcon;
import '../theme.dart';
import '../widgets/rule_term.dart';
import 'character_sheet.dart';

/// Hotbar inferior central (estilo BG3) do personagem selecionado: retrato,
/// testes (atributos, perícias, salvaguardas), ações básicas (Passada,
/// Esconder-se...), ataques com a mão principal e a secundária, magias e as
/// ações/magias que os itens equipados concedem. Fora da exploração, usar um
/// atalho gasta as ações do turno. No celular começa recolhida (seta).
class ActionBar extends StatefulWidget {
  const ActionBar({
    super.key,
    required this.engine,
    required this.character,
    required this.mode,
    required this.onRoll,
    required this.onChanged,
    required this.collapsible,
    required this.onAttack,
    this.onLog,
    this.onOpenSheet,
    this.combat,
  });

  /// Estado do combate da mesa (`order`, `current`, `round`) para o relógio.
  final Map<String, dynamic>? combat;

  final RulesEngine engine;
  final Character character;
  final TableMode mode;
  final RollRequest onRoll;
  final VoidCallback onChanged;
  final bool collapsible;

  /// Rola um ataque com arma (acerto + dano + efeitos).
  final void Function(Attack attack, String label) onAttack;

  /// Registra no histórico da mesa (uso de ação, magia...).
  final void Function(Map<String, dynamic> entry)? onLog;

  /// Duplo clique no retrato: abre a ficha inteira.
  final VoidCallback? onOpenSheet;

  @override
  State<ActionBar> createState() => _ActionBarState();
}

class _ActionBarState extends State<ActionBar> {
  late bool _open = !widget.collapsible;

  /// Aba da hotbar: default, attacks, class, spells.
  String _tab = 'default';
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant ActionBar old) {
    super.didUpdateWidget(old);
    if (old.collapsible != widget.collapsible) _open = !widget.collapsible;
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final toggle = widget.collapsible
        ? IconButton.filledTonal(
            tooltip: s.t(_open ? 'bar.hide' : 'bar.show'),
            icon: Icon(_open ? Icons.keyboard_arrow_down : Icons.keyboard_arrow_up),
            onPressed: () => setState(() => _open = !_open),
          )
        : null;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?toggle,
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          transitionBuilder: (child, anim) => SizeTransition(
            sizeFactor: anim,
            alignment: Alignment.bottomCenter,
            child: FadeTransition(opacity: anim, child: child),
          ),
          child: _open ? _bar(context) : const SizedBox(key: ValueKey('closed'), height: 0),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Custos

  /// Custo de uma magia pelo tempo de conjuração.
  Object _spellCost(Map<String, dynamic> sp) {
    final t = '${sp['castingTime'] ?? ''}'.toLowerCase();
    if (widget.engine.runeModel) {
      if (t.contains('reaction')) return 'reaction';
      if (t.contains('free')) return 'free';
      if (t.contains('three')) return 3;
      if (t.contains('two') || t.contains('to ')) return 2;
      return 1;
    }
    if (t.contains('bonus')) return 'bonus';
    if (t.contains('reaction')) return 'reaction';
    return 'action';
  }

  /// Gasta o custo no turno (fora da exploração). Falso se não há ações.
  bool _spend(Object? cost) {
    if (widget.mode == TableMode.exploration || cost == null || cost == 'free') return true;
    final c = widget.character;
    final defs = ((widget.engine.system.combat['actions'] as List?) ?? const []).whereType<Map>();
    final id = cost is num ? 'action' : '$cost';
    final n = cost is num ? cost.toInt() : 1;
    final def = defs.where((d) => d['id'] == id && d['perTurn'] != null).firstOrNull;
    if (def == null) return true;
    final used = c.actionsUsed[id] ?? 0;
    if (used + n > (def['perTurn'] as num)) {
      ScaffoldMessenger.maybeOf(context)
          ?.showSnackBar(SnackBar(content: Text(context.strings.t('bar.noActions'))));
      return false;
    }
    c.actionsUsed[id] = used + n;
    return true;
  }

  void _logUse(String name, Object? cost, String detail) {
    final s = context.strings;
    widget.onLog?.call({
      'label': '${widget.character.name} · $name',
      'expr': costLabel(s, widget.engine, cost),
      'total': '⚡',
      'detail': detail,
    });
  }

  StatLine? _rollFor(Map? roll) {
    if (roll == null) return null;
    final e = widget.engine, c = widget.character;
    final id = roll['skill'] ?? roll['save'];
    final skill = e.system.skills.where((x) => x['id'] == id).firstOrNull;
    if (skill != null) return e.skill(c, skill);
    final sv = [...e.saves, ...e.otherChecks].where((x) => x['id'] == id).firstOrNull;
    return sv == null ? null : e.save(c, sv);
  }

  // ---------------------------------------------------------------- Barra

  Widget _bar(BuildContext context) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final actions = ((e.system.combat['actions'] as List?) ?? const [])
        .whereType<Map>()
        .where((a) => a['perTurn'] != null && a['id'] != 'map')
        .toList();

    // Testes: atributos, iniciativa e salvaguardas num menu.
    final checks = _Slot(
      icon: Icons.casino,
      label: s.t('bar.checks'),
      tooltip: s.t('bar.checksHint'),
      onTap: () => _showChecks(context),
    );

    // Ações básicas do sistema.
    final basics = [
      for (final a in e.basicActions)
        if (a['needsShield'] != true || e.hasShield(c))
          _Slot(
            icon: hotbarIcon('${a['icon']}'),
            label: s.pick(a['name']),
            tooltip: '${s.pick(a['name'])} · ${costLabel(s, e, a['cost'])}\n${s.pick(a['description'])}',
            cost: a['cost'],
            runeModel: e.runeModel,
            onTap: () {
              if (!_spend(a['cost'])) return;
              final line = _rollFor(a['roll'] as Map?);
              if (line != null) {
                widget.onRoll(s.pick(a['name']), line);
              } else {
                _logUse(s.pick(a['name']), a['cost'], s.pick(a['description']));
              }
              widget.onChanged();
            },
          ),
    ];

    // Ataques: mão principal e secundária (sem arma, ataque desarmado).
    Map<String, dynamic>? weaponIn(String slot) {
      final i = c.item(c.equipped[slot]);
      return i != null && i['kind'] == 'weapon' && e.weaponBase(i['baseId']) != null ? i : null;
    }

    final unarmed = e.weaponBases.where((w) => w['category'] == 'unarmed').firstOrNull;
    final main = weaponIn('mainHand') ??
        (unarmed == null ? null : {'kind': 'weapon', 'baseId': unarmed['id'], 'name': s.pick(unarmed['name'])});
    final off = weaponIn('offHand');
    final attackCost = e.runeModel ? 1 : 'action';
    final attacks = [
      if (main != null) _attackSlot(context, main, s.t('bar.mainHand'), Icons.gavel, attackCost),
      if (off != null && off['id'] != main?['id'])
        _attackSlot(context, off, s.t('bar.offHand'), Icons.content_cut, e.runeModel ? 1 : 'bonus'),
    ];


    // Concedidas pelos itens equipados.
    final granted = [
      for (final (item, g) in e.itemGrants(c))
        if (g['kind'] == 'spell')
          if (e.spellById(g['spellId']) case final sp?)
            _spellSlot(context, sp, fromItem: item, grant: g)
          else
            const SizedBox.shrink()
        else
          _Slot(
            icon: Icons.bolt,
            label: '${g['name']}',
            badge: itemIcon(item),
            tooltip: '${g['name']} · ${costLabel(s, e, g['cost'])}\n${g['description'] ?? ''}\n(${item['name']})'
                '${g['uses'] != null ? '\n${s.t('bar.usesLeft', {'n': '${_usesLeft(item, g)}'})}' : ''}',
            cost: g['cost'],
            runeModel: e.runeModel,
            dim: g['uses'] != null && _usesLeft(item, g) <= 0,
            onTap: () {
              if (g['uses'] != null && _usesLeft(item, g) <= 0) return;
              if (!_spend(g['cost'])) return;
              _consumeUse(item, g);
              _logUse('${g['name']}', g['cost'], '${g['description'] ?? ''} (${item['name']})');
              widget.onChanged();
            },
          ),
    ];

    // Desarmado sempre aparece nos ataques (mesmo com arma na mão).
    final unarmedSlot = unarmed == null || main?['baseId'] == unarmed['id']
        ? null
        : _attackSlot(context, {'kind': 'weapon', 'baseId': unarmed['id'], 'name': s.pick(unarmed['name'])},
            s.t('bar.unarmed'), Icons.back_hand, attackCost);

    // Habilidades de classe do personagem (as agressivas vão para Ataques).
    final aggressive = RegExp(r'rage|fúria|smite|sneak attack|strike|attack|damage|dano|ataque|golpe|flurry|surge',
        caseSensitive: false);
    final classFeats = <Widget>[];
    final aggressiveFeats = <Widget>[];
    for (final entry in e.classEntries(c)) {
      for (final f in e.featuresFor(c, entry)) {
        final name = s.pick(f['name']);
        final desc = s.pick(f['description']);
        final slot = _Slot(
          icon: Icons.star_outline,
          label: name,
          tooltip: '$name\n$desc',
          onTap: () {
            _logUse(name, null, desc);
            widget.onChanged();
          },
        );
        if (aggressive.hasMatch('${originalText(f['name'])} $name')) {
          aggressiveFeats.add(slot);
        } else {
          classFeats.add(slot);
        }
      }
    }

    // Magias por círculo (truques, 1º, 2º...) e magias de foco à parte.
    final byLevel = <int, List<Widget>>{};
    for (final k in c.spells) {
      final sp = k['custom'] == true ? k : e.spellById(k['id']);
      if (sp == null) continue;
      final key = sp['focus'] == true ? 99 : ((sp['level'] as num?) ?? 0).toInt();
      byLevel.putIfAbsent(key, () => []).add(_spellSlot(context, Map<String, dynamic>.from(sp), prepared: k['prepared'] == true));
    }
    final slots = e.spellSlots(c);
    final pact = e.pactSlots(c);
    String levelTitle(int l) {
      if (l == 99) {
        final label = e.focusCfg(c.classId)?['label'];
        final max = ((e.spellCfg['focus'] as Map?)?['max'] as num?)?.toInt() ?? 1;
        final left = max - (c.slotsUsed['focus'] ?? 0);
        return '${label == null ? s.t('spell.focus') : s.pick(label)} · $left/$max';
      }
      if (l == 0) return s.t('spell.cantrips');
      final total = l <= slots.length ? slots[l - 1] : 0;
      final left = total - (c.slotsUsed['$l'] ?? 0);
      final name = s.t(e.spellCfg['model'] == 'ranks' ? 'spell.rankN' : 'spell.levelN', {'n': '$l'});
      if (total == 0 && pact != null && pact.$2 >= l) return '$name · ${pact.$1 - (c.slotsUsed['pact'] ?? 0)}/${pact.$1}';
      return '$name · $left/$total';
    }

    Widget titled(String title, List<Widget> children) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 2),
              child: Text(title, style: const TextStyle(fontSize: 11, color: Color(0xFFB9A6FF), fontWeight: FontWeight.w700)),
            ),
            _TwoRows(children: children),
          ],
        );

    final turn = widget.mode != TableMode.exploration && actions.isNotEmpty
        ? Column(mainAxisSize: MainAxisSize.min, children: [
            for (final a in actions) _ActionPips(def: a, character: c, onChanged: widget.onChanged),
            TextButton.icon(
              onPressed: () {
                c.actionsUsed.clear();
                widget.onChanged();
              },
              icon: const Icon(Icons.skip_next),
              label: Text(s.t('bar.endTurn')),
            ),
          ])
        : null;

    final groups = <Widget>[
      if (_tab == 'default') ...[
        _TwoRows(children: [checks, ...attacks]),
        _TwoRows(children: basics),
        if (byLevel[0] != null) titled(s.t('spell.cantrips'), byLevel[0]!),
        if (granted.isNotEmpty) _TwoRows(children: granted),
        ?turn,
      ],
      if (_tab == 'attacks') ...[
        _TwoRows(children: [...attacks, ?unarmedSlot]),
        if (aggressiveFeats.isNotEmpty) titled(s.t('bar.aggressive'), aggressiveFeats),
      ],
      if (_tab == 'class') ...[
        if (classFeats.isNotEmpty) titled(s.t('bar.classActions'), classFeats),
        if (granted.isNotEmpty) titled(s.t('bar.itemActions'), granted),
        if (classFeats.isEmpty && granted.isEmpty) _empty(s.t('bar.noneHere')),
      ],
      if (_tab == 'spells') ...[
        for (final l in byLevel.keys.toList()..sort()) titled(levelTitle(l), byLevel[l]!),
        if (byLevel.isEmpty) _empty(s.t('spell.none')),
      ],
    ];

    final tabs = Row(mainAxisSize: MainAxisSize.min, children: [
      for (final t in const ['default', 'attacks', 'class', 'spells'])
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
            onTap: () => setState(() => _tab = t),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: _tab == t ? HubColors.panelLight : HubColors.panel.withValues(alpha: 0.9),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(10)),
                border: Border.all(color: HubColors.gold.withValues(alpha: _tab == t ? 0.9 : 0.4), width: 1.2),
              ),
              child: Text(s.t('bar.tab.$t'),
                  style: TextStyle(fontSize: 12, fontWeight: _tab == t ? FontWeight.w800 : null, color: _tab == t ? HubColors.gold : null)),
            ),
          ),
        ),
    ]);

    final panel = Container(
      constraints: const BoxConstraints(minWidth: 280),
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 2),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [HubColors.panelLight.withValues(alpha: 0.95), HubColors.panel.withValues(alpha: 0.98)],
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: HubColors.gold.withValues(alpha: 0.5), width: 1.4),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 18)],
      ),
      // Barra de rolagem embaixo: com muitas magias (1º ao 9º círculo) a
      // hotbar passa da largura da tela.
      child: Scrollbar(
        controller: _scroll,
        thumbVisibility: true,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var k = 0; k < groups.length; k++) ...[if (k > 0) const _Divider(), groups[k]],
            ],
          ),
        ),
      ),
    );

    return Padding(
      key: const ValueKey('open'),
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          GestureDetector(
            onDoubleTap: widget.onOpenSheet,
            child: _Portrait(engine: e, character: c),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.center, children: [
              tabs,
              panel,
            ]),
          ),
          const SizedBox(width: 6),
          TurnClock(mode: widget.mode, combat: widget.combat, characterName: c.name),
        ],
      ),
    );
  }

  Widget _empty(String text) => Padding(
        padding: const EdgeInsets.all(16),
        child: Text(text, style: const TextStyle(color: HubColors.textMuted, fontSize: 12)),
      );

  int _usesLeft(Map<String, dynamic> item, Map<String, dynamic> g) =>
      ((g['uses'] as num?) ?? 0).toInt() - ((item['usesSpent'] as Map?)?['${g['name'] ?? g['spellId']}'] as num? ?? 0).toInt();

  void _consumeUse(Map<String, dynamic> item, Map<String, dynamic> g) {
    if (g['uses'] == null) return;
    final spent = Map<String, dynamic>.from((item['usesSpent'] as Map?) ?? const {});
    final k = '${g['name'] ?? g['spellId']}';
    spent[k] = ((spent[k] as num?) ?? 0) + 1;
    item['usesSpent'] = spent;
  }

  Widget _attackSlot(BuildContext context, Map<String, dynamic> w, String hand, IconData icon, Object cost) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final first = e.attack(c, w);
    final name = '${w['name']}';
    return Builder(builder: (context) {
      return _Slot(
        icon: icon,
        label: name,
        value: signed(first.line.total),
        hot: first.line.affectedByCondition,
        tooltip: '$hand: $name\n${signed(first.line.total)} · ${first.damage}',
        cost: cost,
        runeModel: e.runeModel,
        onTap: () async {
          if (!e.runeModel) {
            if (!_spend(cost)) return;
            widget.onAttack(first, name);
            widget.onChanged();
            return;
          }
          // Paizo: o nº do Golpe no turno define a penalidade de ataques múltiplos.
          final made = c.actionsUsed['strikes'] ?? 0;
          final box = context.findRenderObject() as RenderBox;
          final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
          final pos = box.localToGlobal(Offset.zero, ancestor: overlay);
          final strike = await showMenu<int>(
            context: context,
            position: RelativeRect.fromRect(pos & box.size, Offset.zero & overlay.size),
            items: [
              for (var i = 0; i < 3; i++)
                PopupMenuItem(
                  value: i,
                  child: Text(
                    '${s.t('atk.strike', {'n': '${i + 1}'})}  ${signed(e.attack(c, w, strike: i).line.total)}',
                    style: TextStyle(fontWeight: i == made.clamp(0, 2) ? FontWeight.w800 : null),
                  ),
                ),
            ],
          );
          if (strike == null || !_spend(cost)) return;
          if (widget.mode != TableMode.exploration) c.actionsUsed['strikes'] = made + 1;
          widget.onAttack(e.attack(c, w, strike: strike), name);
          widget.onChanged();
        },
      );
    });
  }

  Widget _spellSlot(BuildContext context, Map<String, dynamic> sp,
      {bool prepared = true, Map<String, dynamic>? fromItem, Map<String, dynamic>? grant}) {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final level = (sp['level'] as num?)?.toInt() ?? 0;
    final cost = _spellCost(sp);
    final prepares = e.casterClasses(c).any((x) => (x.$1['spellcasting'] as Map)['prepared'] == true);
    final dim = fromItem == null && level > 0 && prepares && !prepared ||
        (grant != null && grant['uses'] != null && _usesLeft(fromItem!, grant) <= 0);
    return _Slot(
      icon: level == 0 ? Icons.auto_awesome : Icons.auto_fix_high,
      color: const Color(0xFF9B7BFF),
      label: s.pick(sp['name']),
      value: level == 0 ? null : '$level',
      badge: fromItem == null ? null : itemIcon(fromItem),
      dim: dim,
      cost: cost,
      runeModel: e.runeModel,
      tooltip: [
        s.pick(sp['name']),
        '${level == 0 ? s.t('spell.cantrip') : s.t(e.spellCfg['model'] == 'ranks' ? 'spell.castRank' : 'spell.castLevel', {'n': '$level'})} · ${costLabel(s, e, cost)}',
        s.pick(sp['description']),
        if (fromItem != null) '(${fromItem['name']})',
      ].where((t) => t.isNotEmpty).join('\n'),
      onTap: () {
        final messenger = ScaffoldMessenger.maybeOf(context);
        if (dim) {
          messenger?.showSnackBar(SnackBar(content: Text(s.t(fromItem != null ? 'bar.noUses' : 'spell.notPrepared'))));
          return;
        }
        int? used;
        if (fromItem == null && level > 0) {
          used = e.useSlot(c, level);
          if (used == null) {
            messenger?.showSnackBar(SnackBar(content: Text(s.t('spell.noSlots'))));
            return;
          }
        }
        if (!_spend(cost)) return;
        if (grant != null) _consumeUse(fromItem!, grant);
        widget.onLog?.call({
          'label': '${c.name} · ${s.pick(sp['name'])}',
          'expr': level == 0
              ? s.t('spell.cantrips')
              : s.t(e.spellCfg['model'] == 'ranks' ? 'spell.castRank' : 'spell.castLevel', {'n': '${used ?? level}'}),
          'total': '✦',
          'detail': [s.pick(sp['description']), if (fromItem != null) '(${fromItem['name']})'].join(' '),
        });
        widget.onChanged();
      },
    );
  }

  Future<void> _showChecks(BuildContext context) async {
    final s = context.strings;
    final e = widget.engine;
    final c = widget.character;
    final derived = e.derived(c);
    final initiative = e.derivedDefs.where((d) => d['affectedAs'] == 'initiative').firstOrNull;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('bar.checks')),
        content: SizedBox(
          width: 420,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final a in e.system.attributes)
              _SlotButton(
                top: s.pick(a['abbr']),
                main: signed(e.modifier(c, a['id'] as String)),
                hot: e.attributeCheck(c, a['id'] as String).affectedByCondition,
                tooltip: s.pick(a['name']),
                onTap: () {
                  Navigator.pop(ctx);
                  showAttributeMenu(context,
                      engine: e,
                      character: c,
                      attributeId: a['id'] as String,
                      onRoll: widget.onRoll,
                      onChanged: widget.onChanged);
                },
              ),
            if (initiative != null)
              Builder(builder: (_) {
                final line = e.derivedLine(c, initiative, derived);
                return _SlotButton(
                  icon: Icons.bolt,
                  main: signed(line.total),
                  hot: line.affectedByCondition,
                  tooltip: s.pick(initiative['name']),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onRoll(s.pick(initiative['name']), line);
                  },
                );
              }),
            for (final sv in e.system.listOf('saves'))
              Builder(builder: (_) {
                final line = e.save(c, sv);
                return _SlotButton(
                  top: s.pick(sv['abbr']),
                  main: signed(line.total),
                  hot: line.affectedByCondition,
                  tooltip: s.pick(sv['name']),
                  onTap: () {
                    Navigator.pop(ctx);
                    widget.onRoll(s.pick(sv['name']), line);
                  },
                );
              }),
          ]),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close')))],
      ),
    );
  }
}

/// Ícone da hotbar pelo nome no JSON (`basicActions[].icon`).
IconData hotbarIcon(String name) => switch (name) {
      'directions_run' => Icons.directions_run,
      'transfer_within_a_station' => Icons.transfer_within_a_station,
      'shield' => Icons.shield,
      'pan_tool' => Icons.pan_tool,
      'visibility' => Icons.visibility,
      'visibility_off' => Icons.visibility_off,
      'do_not_step' => Icons.do_not_step,
      'volunteer_activism' => Icons.volunteer_activism,
      'hourglass_top' => Icons.hourglass_top,
      'psychology' => Icons.psychology,
      'schedule' => Icons.schedule,
      'back_hand' => Icons.back_hand,
      _ => Icons.bolt,
    };

/// Coloca os atalhos em duas fileiras (coluna por coluna), como a hotbar do BG3.
class _TwoRows extends StatelessWidget {
  const _TwoRows({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cols = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      cols.add(Column(mainAxisSize: MainAxisSize.min, children: [
        children[i],
        if (i + 1 < children.length) children[i + 1] else const SizedBox(width: 56, height: 56),
      ]));
    }
    return Row(mainAxisSize: MainAxisSize.min, children: cols);
  }
}

/// Um quadrado da hotbar: ícone, nome curto, valor e o custo em ações.
class _Slot extends StatelessWidget {
  const _Slot({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.value,
    this.cost,
    this.runeModel = true,
    this.hot = false,
    this.dim = false,
    this.badge,
    this.color = HubColors.gold,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback onTap;
  final String? value;
  final Object? cost;
  final bool runeModel;
  final bool hot;
  final bool dim;
  final IconData? badge;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final short = label.length > 9 ? '${label.substring(0, 8)}…' : label;
    final pips = cost is num ? (cost as num).toInt() : 0;
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Tooltip(
        message: tooltip,
        waitDuration: const Duration(milliseconds: 300),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTap,
          child: Opacity(
            opacity: dim ? 0.4 : 1,
            child: Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.4),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: hot ? HubColors.ember : color.withValues(alpha: 0.45)),
              ),
              child: Stack(children: [
                Positioned.fill(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(icon, size: 20, color: hot ? HubColors.ember : color),
                      if (value != null) ...[
                        const SizedBox(width: 2),
                        Text(value!,
                            style: TextStyle(
                                fontSize: 12, fontWeight: FontWeight.w800, color: hot ? HubColors.ember : HubColors.text)),
                      ],
                    ]),
                    const SizedBox(height: 2),
                    Text(short,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: const TextStyle(fontSize: 9, color: HubColors.textMuted)),
                  ]),
                ),
                // Custo: bolinhas (ações) ou quadrado (reação) no canto.
                if (runeModel && (pips > 0 || cost == 'reaction'))
                  Positioned(
                    right: 3,
                    top: 3,
                    child: Row(children: [
                      if (cost == 'reaction')
                        Container(width: 6, height: 6, decoration: BoxDecoration(border: Border.all(color: color)))
                      else
                        for (var i = 0; i < pips; i++)
                          Container(
                            width: 5,
                            height: 5,
                            margin: const EdgeInsets.only(left: 1),
                            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                          ),
                    ]),
                  ),
                if (!runeModel && cost == 'bonus')
                  Positioned(
                    right: 3,
                    top: 2,
                    child: Icon(Icons.change_history, size: 8, color: color),
                  ),
                if (badge != null)
                  Positioned(left: 3, top: 3, child: Icon(badge, size: 10, color: HubColors.textMuted)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _Divider extends StatelessWidget {
  const _Divider();

  @override
  Widget build(BuildContext context) => Container(
        width: 1,
        height: 100,
        margin: const EdgeInsets.symmetric(horizontal: 8),
        color: HubColors.gold.withValues(alpha: 0.3),
      );
}

class _Portrait extends StatelessWidget {
  const _Portrait({required this.engine, required this.character});
  final RulesEngine engine;
  final Character character;

  @override
  Widget build(BuildContext context) {
    final c = character;
    final max = engine.maxHp(c);
    final ratio = max <= 0 ? 0.0 : (c.hp / max).clamp(0.0, 1.0);
    final initials = c.name.trim().split(RegExp(r'\s+')).take(2).map((w) => w.isEmpty ? '' : w[0]).join();
    final path = c.tokenImage ?? c.portraitImage;
    final file = path != null && File(path).existsSync() ? File(path) : null;
    return Tooltip(
      message: '${c.name}\n${c.hp}/$max',
      child: SizedBox(
        width: 88,
        height: 88,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: ratio,
              strokeWidth: 5,
              color: Color.lerp(HubColors.ember, const Color(0xFF4CAF50), ratio),
              backgroundColor: Colors.black54,
            ),
          ),
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: HubColors.goldDeep,
              border: Border.all(color: HubColors.gold.withValues(alpha: 0.6)),
              image: file != null ? DecorationImage(image: FileImage(file), fit: BoxFit.cover) : null,
            ),
            alignment: Alignment.center,
            child: file == null
                ? Text(initials.toUpperCase(),
                    style: const TextStyle(color: Colors.black, fontWeight: FontWeight.w800, fontSize: 22))
                : null,
          ),
        ]),
      ),
    );
  }
}

/// Relógio de turno à direita da hotbar. Em combate mostra a rodada e de quem
/// é a vez; na exploração gira e completa uma volta a cada 6 s, no mesmo
/// compasso das patrulhas dos NPCs (as duas seguem o relógio do sistema).
class TurnClock extends StatefulWidget {
  const TurnClock({super.key, required this.mode, this.combat, required this.characterName});
  final TableMode mode;
  final Map<String, dynamic>? combat;
  final String characterName;

  /// Duração de uma volta (um turno de exploração).
  static const period = Duration(seconds: 6);

  /// Fração da volta atual pelo relógio do sistema (0 a 1).
  static double phase() =>
      (DateTime.now().millisecondsSinceEpoch % period.inMilliseconds) / period.inMilliseconds;

  @override
  State<TurnClock> createState() => _TurnClockState();
}

class _TurnClockState extends State<TurnClock> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) {
    if (widget.mode == TableMode.exploration) setState(() {});
  })..start();

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final explore = widget.mode == TableMode.exploration;
    final order = ((widget.combat?['order'] as List?) ?? const []).whereType<Map>().toList();
    final current = order.isEmpty ? null : order[((widget.combat?['current'] as int?) ?? 0).clamp(0, order.length - 1)];
    final round = (widget.combat?['round'] as int?) ?? 1;
    final mine = current != null && '${current['name']}' == widget.characterName;
    final value = explore ? TurnClock.phase() : (order.isEmpty ? 0.0 : (((widget.combat?['current'] as int?) ?? 0) + 1) / order.length);
    return Tooltip(
      message: explore ? s.t('clock.exploreHint') : s.t('clock.combatHint', {'round': '$round', 'name': '${current?['name'] ?? '—'}'}),
      child: SizedBox(
        width: 88,
        height: 88,
        child: Stack(alignment: Alignment.center, children: [
          SizedBox.expand(
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: 5,
              color: explore ? HubColors.gold : (mine ? const Color(0xFF4CD964) : HubColors.ember),
              backgroundColor: Colors.black54,
            ),
          ),
          Container(
            width: 74,
            height: 74,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: HubColors.panel,
              border: Border.all(color: HubColors.gold.withValues(alpha: 0.5)),
            ),
            alignment: Alignment.center,
            child: explore
                ? const Icon(Icons.explore, color: HubColors.gold, size: 30)
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    Text(s.t('clock.round', {'n': '$round'}), style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                    Text(mine ? s.t('clock.yourTurn') : '${current?['name'] ?? '—'}',
                        maxLines: 2,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: mine ? const Color(0xFF4CD964) : null)),
                  ]),
          ),
        ]),
      ),
    );
  }
}

class _SlotButton extends StatelessWidget {
  const _SlotButton({
    this.top,
    this.icon,
    required this.main,
    required this.tooltip,
    required this.onTap,
    this.hot = false,
  });

  final String? top;
  final IconData? icon;
  final String main;
  final String tooltip;
  final VoidCallback onTap;
  final bool hot;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: hot ? HubColors.ember : HubColors.gold.withValues(alpha: 0.35),
              ),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (top != null)
                Text(top!,
                    style: const TextStyle(
                        fontSize: 10, letterSpacing: 1.2, color: HubColors.gold, fontWeight: FontWeight.w700)),
              if (icon != null) Icon(icon, size: 16, color: HubColors.gold),
              Text(main,
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                      color: hot ? HubColors.ember : HubColors.text)),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ActionPips extends StatelessWidget {
  const _ActionPips({required this.def, required this.character, required this.onChanged});
  final Map def;
  final Character character;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final id = def['id'] as String;
    final total = (def['perTurn'] as num).toInt();
    final used = character.actionsUsed[id] ?? 0;
    return RuleTooltip(
      title: s.pick(def['name']),
      explanation: s.pick(def['description']),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(s.pick(def['name']), style: const TextStyle(fontSize: 10, color: HubColors.textMuted)),
          const SizedBox(height: 4),
          Row(mainAxisSize: MainAxisSize.min, children: [
            for (var i = 0; i < total; i++)
              GestureDetector(
                onTap: () {
                  // Clicar num marcador disponível gasta; num gasto, devolve.
                  character.actionsUsed[id] = i < used ? i : i + 1;
                  onChanged();
                },
                child: Container(
                  width: 18,
                  height: 18,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    shape: id == 'reaction' ? BoxShape.rectangle : BoxShape.circle,
                    borderRadius: id == 'reaction' ? BorderRadius.circular(4) : null,
                    color: i < used ? Colors.transparent : HubColors.gold,
                    border: Border.all(color: HubColors.gold),
                  ),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Menu contextual de um atributo: rolar o atributo, as salvaguardas e
/// perícias ligadas a ele, ver o bônus de cada uma (com penalidades) e
/// trocar o grau de proficiência ali mesmo.
Future<void> showAttributeMenu(
  BuildContext context, {
  required RulesEngine engine,
  required Character character,
  required String attributeId,
  required RollRequest onRoll,
  required VoidCallback onChanged,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
      final s = ctx.strings;
      final e = engine;
      final c = character;
      final attr = e.system.attributes.firstWhere((a) => a['id'] == attributeId);
      final saves = [...e.saves, ...e.otherChecks].where((d) => d['attribute'] == attributeId);
      final skills = e.system.skills.where((d) => d['attribute'] == attributeId).toList()
        ..sort((a, b) => s.pick(a['name']).compareTo(s.pick(b['name'])));
      final check = e.attributeCheck(c, attributeId);
      final sheet = CharacterSheet(
        engine: e,
        character: c,
        mode: TableMode.exploration,
        onChanged: () {},
        onRoll: onRoll,
        onLevelUp: () {},
        onDelete: () {},
      );

      void changed() {
        onChanged();
        setLocal(() {});
      }

      Widget row(String label, StatLine line, {Map<String, int>? ranks, String? id, String? help}) {
        final hot = line.affectedByCondition;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            if (ranks != null && id != null)
              _RankSelector(
                engine: e,
                rank: ranks[id] ?? 0,
                onChanged: (r) {
                  ranks[id] = r;
                  changed();
                },
              )
            else
              const SizedBox(width: 4),
            const SizedBox(width: 10),
            Expanded(
              child: RuleTooltip(
                title: label,
                explanation: help ?? '',
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label, style: TextStyle(color: hot ? HubColors.ember : HubColors.text)),
                  Text(sheet.breakdown(s, line),
                      style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
                ]),
              ),
            ),
            Text(line.autoFail != null ? '✕' : signed(line.total),
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w800, color: hot ? HubColors.ember : HubColors.text)),
            IconButton(
              tooltip: s.t('campaign.roll'),
              icon: const Icon(Icons.casino, color: HubColors.gold),
              onPressed: () => onRoll(label, line),
            ),
          ]),
        );
      }

      return AlertDialog(
        title: Row(children: [
          Expanded(child: Text(s.pick(attr['name']))),
          Text(signed(e.modifier(c, attributeId)),
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: HubColors.gold)),
        ]),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              row(s.t('bar.attributeCheck', {'attr': s.pick(attr['abbr'])}), check, help: s.pick(attr['description'])),
              if (saves.isNotEmpty) ...[
                const Divider(),
                for (final sv in saves)
                  row(s.pick(sv['name']), e.save(c, sv),
                      ranks: c.saveRanks, id: sv['id'] as String, help: s.pick(sv['description'])),
              ],
              if (skills.isNotEmpty) ...[
                const Divider(),
                for (final sk in skills)
                  row(s.pick(sk['name']), e.skill(c, sk),
                      ranks: c.skillRanks, id: sk['id'] as String, help: s.pick(sk['description'])),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.t('common.close'))),
        ],
      );
    }),
  );
}

/// Escolha do grau de proficiência com letras (ex.: D T E M L), com o nome
/// completo no tooltip.
class _RankSelector extends StatelessWidget {
  const _RankSelector({required this.engine, required this.rank, required this.onChanged});
  final RulesEngine engine;
  final int rank;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final ranks = engine.ranks;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < ranks.length; i++)
        Tooltip(
          message: s.pick(ranks[i].name),
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => onChanged(i),
            child: Container(
              width: 24,
              height: 24,
              margin: const EdgeInsets.only(right: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: i == rank ? HubColors.gold : Colors.transparent,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: HubColors.gold.withValues(alpha: 0.6)),
              ),
              child: Text(
                s.pick(ranks[i].name).characters.first.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: i == rank ? Colors.black : HubColors.text,
                ),
              ),
            ),
          ),
        ),
    ]);
  }
}
