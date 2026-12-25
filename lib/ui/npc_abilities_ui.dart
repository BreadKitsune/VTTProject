import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../combat/ability_logic.dart';
import '../core/json_util.dart';
import '../core/l10n.dart';
import '../games/bestiary.dart';
import '../rules/rules_engine.dart';
import 'bestiary_panel.dart' show creatureAbilityText, creatureGlossary;
import 'theme.dart';
import 'widgets/damage_icons.dart';

/// Resumo da lógica em uma linha ("2 ações · cone 9 m · Reflexos CD 20 ·
/// 4d6 fogo, assustado 1").
String logicSummary(AppStrings s, Map? logic, {Map? damageTypes}) {
  if (logic == null || logic.isEmpty) return '';
  final parts = <String>[];
  String cost(Object? c) => switch (c) {
        'free' => s.t('logic.cost.free'),
        'reaction' => s.t('logic.cost.reaction'),
        _ => s.t('logic.cost.n', {'n': '$c'}),
      };
  if (logic['mode'] == 'active') {
    parts.add(cost(logic['cost'] ?? 1));
    if (logic['cost'] == 'reaction' && logic['trigger'] != null) parts.add(s.t('logic.trig.${logic['trigger']}'));
    switch (logic['target']) {
      case 'self':
        parts.add(s.t('logic.target.self'));
      case 'area':
        final m = (((logic['size'] as num?) ?? 2) * 1.5).toStringAsFixed(1).replaceAll('.0', '');
        parts.add('${s.t('logic.shape.${logic['shape'] ?? 'burst'}')} $m m');
      case 'single':
        final r = ((logic['range'] as num?) ?? 1).toInt();
        parts.add(r <= 1 ? s.t('logic.melee') : s.t('logic.rangeM', {'n': (r * 1.5).toStringAsFixed(1).replaceAll('.0', '')}));
    }
  } else if (logic['mode'] == 'passive') {
    final kind = '${logic['passive'] ?? 'always'}';
    parts.add(s.t('logic.passive.$kind'));
    switch (kind) {
      case 'aura':
        parts.add('${((logic['radius'] as num?) ?? 2) * 1.5} m');
      case 'trigger':
        if (logic['trigger'] != null) parts.add(s.t('logic.trig.${logic['trigger']}'));
      case 'pack':
        final p = (logic['pack'] as Map?) ?? const {};
        final n = ((p['count'] as num?) ?? 0).toInt();
        if (n > 0) parts.add(s.t('logic.packN', {'n': '$n', 'm': '${((p['radius'] as num?) ?? 1) * 1.5}'}));
        if (p['targetCondition'] != null) parts.add(s.t('logic.packCond', {'c': '${p['targetCondition']}'}));
      case 'charges':
        final c = (logic['charges'] as Map?) ?? const {};
        parts.add(s.t('logic.chargesSum', {'n': '${c['max'] ?? 3}', 'g': s.t('logic.gain.${c['gain'] ?? 'hit'}')}));
    }
  }
  if (logic['check'] == 'save') {
    parts.add('${s.t('logic.save.${logic['save'] ?? 'reflex'}')}${logic['dc'] != null ? ' ${s.t('combat.dc')} ${logic['dc']}' : ''}');
  } else if (logic['check'] == 'attack') {
    parts.add('${s.t('logic.check.attack')}${logic['attack'] != null ? ' +${logic['attack']}' : ''}');
  }
  final fx = [
    for (final e in logicEffects(logic))
      switch (e['kind']) {
        'damage' => '${e['dice']} ${damageLabel(s, damageTypes, '${e['type'] ?? ''}'.isEmpty ? null : '${e['type']}')}'.trim(),
        'heal' => '${s.t('logic.fx.heal')} ${e['dice']}',
        'condition' => '${e['id']} ${e['value'] ?? 1}',
        'special' => squareSpecials.contains(e['id'])
            ? '${s.t('logic.sp.${e['id']}')} ${s.t('logic.squares', {'n': '${e['value'] ?? 1}'})}'
            : s.t('logic.sp.${e['id']}'),
        'bonus' => '${s.t('logic.stat.${e['stat']}')} +${e['value']}${e['stat'] == 'speed' ? ' ${s.t('logic.squaresShort')}' : ''}',
        _ => '',
      },
  ].where((t) => t.isNotEmpty);
  if (fx.isNotEmpty) parts.add(fx.join(', '));
  if ((logic['affects'] ?? 'any') != 'any') parts.add(s.t('logic.affects.${logic['affects']}'));
  if (logic['filter'] is Map && (logic['filter'] as Map).isNotEmpty) parts.add(s.t('logic.filtersOn', {'n': '${(logic['filter'] as Map).length}'}));
  if (logic['recharge'] == true) parts.add(s.t('logic.recharge'));
  return parts.join(' · ');
}

/// Cópia funda de um JSON (modelos são constantes).
Map<String, dynamic> jsonCopy(Map m) => {
      for (final e in m.entries)
        '${e.key}': switch (e.value) {
          final Map v => jsonCopy(v),
          final List v => [for (final x in v) x is Map ? jsonCopy(x) : x],
          final v => v,
        },
    };

/// A frase do editor (PDF): "Quando [evento], se [condições], aplique
/// [efeito] a [alvo]".
String logicSentence(AppStrings s, Map? logic) {
  if (logic == null || logic['mode'] == null) return '';
  final event = logic['mode'] == 'active'
      ? (logic['cost'] == 'reaction' ? s.t('logic.trig.${logic['trigger'] ?? 'damaged'}') : s.t('logic.ev.use'))
      : switch (logic['passive']) {
          'aura' => s.t('logic.pulse.${logic['pulse'] ?? 'turnStart'}'),
          'trigger' => s.t('logic.trig.${logic['trigger'] ?? 'hit'}'),
          'pack' => s.t('logic.ev.strike'),
          'charges' => s.t('logic.ev.charges'),
          _ => s.t('logic.ev.always'),
        };
  final w = (logic['when'] as Map?) ?? const {};
  List<String> names(String k) => [for (final p in (w[k] as List?) ?? const []) s.t('logic.pred.$p')];
  final conds = [
    ...names('all'),
    if (names('any').isNotEmpty) names('any').join(s.t('logic.or')),
    for (final n in names('none')) '${s.t('logic.not')} $n',
  ];
  final target = logic['mode'] == 'active'
      ? s.t('logic.target.${logic['target'] ?? 'single'}')
      : (logic['passive'] == 'aura' ? s.t('logic.who.${logic['who'] ?? 'enemies'}') : s.t('logic.target.strike'));
  return s.t('logic.sentence', {
    'e': event.toLowerCase(),
    'c': conds.isEmpty ? '' : s.t('logic.sentenceIf', {'c': conds.join(', ')}),
    't': target.toLowerCase(),
  });
}

/// Editor da habilidade especial por perguntas (José, 24/12). Habilidade de
/// roleplay não passa por aqui (só nome e descrição).
Future<Map<String, dynamic>?> showAbilityLogicEditor(BuildContext context,
        {required RulesEngine engine, required Map<String, dynamic> ability, required num level}) =>
    showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _AbilityLogicEditor(engine: engine, initial: ability, level: level),
    );

class _AbilityLogicEditor extends StatefulWidget {
  const _AbilityLogicEditor({required this.engine, required this.initial, required this.level});
  final RulesEngine engine;
  final Map<String, dynamic> initial;
  final num level;

  @override
  State<_AbilityLogicEditor> createState() => _AbilityLogicEditorState();
}

class _AbilityLogicEditorState extends State<_AbilityLogicEditor> {
  late final Map<String, dynamic> a = Map<String, dynamic>.from(widget.initial);
  late Map<String, dynamic> l = Map<String, dynamic>.from((widget.initial['logic'] as Map?) ?? const {});
  late final name = TextEditingController(text: '${a['name'] ?? ''}');
  late final text = TextEditingController(text: '${a['text'] ?? ''}');

  Map<String, dynamic> get types => (widget.engine.system.raw['damageTypes'] as Map?)?.cast<String, dynamic>() ?? const {};
  /// Lista viva dos efeitos (a mesma em toda leitura; ver liveMapList).
  List<Map<String, dynamic>> get effects => liveMapList(l, 'effects');

  void _set(String k, Object? v) => setState(() {
        if (v == null) {
          l.remove(k);
        } else {
          l[k] = v;
        }
        // Respondeu: não é mais lacuna preenchida sozinha.
        final auto = ((l['auto'] as List?) ?? const []).where((x) => x != k).toList();
        if (auto.isEmpty) {
          l.remove('auto');
        } else {
          l['auto'] = auto;
        }
      });

  Map<String, dynamic> _sub(String k) => Map<String, dynamic>.from((l[k] as Map?) ?? const {});

  void _autoComplete() {
    final conds = [for (final c in widget.engine.system.conditions) '${c['id']}'];
    setState(() => l = autoCompleteLogic(l, level: widget.level, conditions: conds, damageTypes: types.keys.toList()));
  }

  Widget _q(String label, List<Widget> chips, {String? hint}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
          if (hint != null) Text(hint, style: const TextStyle(fontSize: 11, color: HubColors.textMuted)),
          const SizedBox(height: 4),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: chips),
        ]),
      );

  Widget _chip(String key, Object value, String label, {Map<String, dynamic>? into, String? sub}) {
    final cur = into == null ? l[key] : into[key];
    final auto = ((l['auto'] as List?) ?? const []).contains(sub ?? key);
    return ChoiceChip(
      key: ValueKey('al-$key-$value'),
      label: Text(label, style: TextStyle(fontStyle: auto && cur == value ? FontStyle.italic : null)),
      selected: cur == value,
      onSelected: (_) {
        if (into == null) {
          _set(key, value);
        } else {
          into[key] = value;
          _set(sub!, into);
        }
      },
    );
  }

  Widget _stepper(String label, int value, ValueChanged<int> on, {int min = 0, int max = 99, String Function(int)? show}) => Row(mainAxisSize: MainAxisSize.min, children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.remove, size: 16), onPressed: value <= min ? null : () => on(value - 1)),
        Text(show?.call(value) ?? '$value', style: const TextStyle(fontWeight: FontWeight.w800)),
        IconButton(visualDensity: VisualDensity.compact, icon: const Icon(Icons.add, size: 16), onPressed: value >= max ? null : () => on(value + 1)),
      ]);

  String _m(int squares) => '${(squares * 1.5).toStringAsFixed(1).replaceAll('.0', '')} m';

  Widget _checkQuestion(AppStrings s, {bool allowAttack = true, bool allowAuto = true}) {
    final check = l['check'];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _q(s.t('logic.q.check'), [
        if (allowAttack) _chip('check', 'attack', s.t('logic.check.attack')),
        _chip('check', 'save', s.t('logic.check.save')),
        if (allowAuto) _chip('check', 'auto', s.t('logic.check.auto')),
      ]),
      if (check == 'save')
        _q(s.t('logic.q.save'), [
          for (final sv in abilitySaves) _chip('save', sv, s.t('logic.save.$sv')),
          _stepper(s.t('combat.dc'), ((l['dc'] as num?) ?? abilityDc(widget.level)).toInt(), (v) => _set('dc', v), min: 5, max: 60),
          FilterChip(
            label: Text(s.t('logic.basic')),
            selected: l['basic'] != false,
            onSelected: (v) => _set('basic', v),
          ),
        ]),
      if (check == 'attack')
        _q(s.t('logic.q.attack'), [
          _stepper(s.t('logic.check.attack'), ((l['attack'] as num?) ?? abilityAttack(widget.level)).toInt(), (v) => _set('attack', v), min: -5, max: 50, show: (v) => v >= 0 ? '+$v' : '$v'),
        ]),
    ]);
  }

  /// Filtros da frase "se...": cada fato pode ser exigido (todos), um entre
  /// vários (algum) ou proibido (nenhum). Toque troca: — → todos → algum →
  /// nenhum → —.
  Widget _whenQuestion(AppStrings s) {
    final w = _sub('when');
    String? groupOf(String p) => ['all', 'any', 'none'].where((g) => ((w[g] as List?) ?? const []).contains(p)).firstOrNull;
    void cycle(String p) {
      final g = groupOf(p);
      final next = switch (g) { null => 'all', 'all' => 'any', 'any' => 'none', _ => null };
      final out = <String, dynamic>{
        for (final k in const ['all', 'any', 'none']) k: [for (final x in (w[k] as List?) ?? const []) if (x != p) x],
      };
      if (next != null) (out[next] as List).add(p);
      out.removeWhere((_, v) => (v as List).isEmpty);
      _set('when', out.isEmpty ? null : out);
    }

    return _q(s.t('logic.q.when'), [
      for (final p in logicPredicates)
        InputChip(
          key: ValueKey('al-when-$p'),
          label: Text('${switch (groupOf(p)) { 'all' => '✓ ', 'any' => '≈ ', 'none' => '✕ ', _ => '' }}${s.t('logic.pred.$p')}'),
          selected: groupOf(p) != null,
          onPressed: () => cycle(p),
        ),
    ], hint: s.t('logic.whenHint'));
  }

  /// Limite de usos e imunidade depois de resistir.
  Widget _limitQuestion(AppStrings s) {
    final lim = _sub('limit');
    final im = _sub('immunity');
    return _q(s.t('logic.q.limit'), [
      FilterChip(
        key: const ValueKey('al-limit'),
        label: Text(s.t('logic.limit')),
        selected: lim.isNotEmpty,
        onSelected: (v) => _set('limit', v ? {'max': 1, 'per': 'turn'} : null),
      ),
      if (lim.isNotEmpty) ...[
        _stepper('', ((lim['max'] as num?) ?? 1).toInt(), (v) => _set('limit', {...lim, 'max': v}), min: 1, max: 10, show: (v) => '${v}x'),
        for (final p in const ['turn', 'round', 'target']) _chip('per', p, s.t('logic.per.$p'), into: lim, sub: 'limit'),
      ],
      if (l['check'] == 'save') ...[
        FilterChip(
          key: const ValueKey('al-immunity'),
          label: Text(s.t('logic.immunity')),
          selected: im.isNotEmpty,
          onSelected: (v) => _set('immunity', v ? {'after': 'success', 'hours': 24} : null),
        ),
        if (im.isNotEmpty) ...[
          for (final d in const ['success', 'criticalSuccess']) _chip('after', d, s.t('logic.after.$d'), into: im, sub: 'immunity'),
          _stepper(s.t('logic.hours'), ((im['hours'] as num?) ?? 24).toInt(), (v) => _set('immunity', {...im, 'hours': v}), min: 1, max: 168, show: (v) => '$v h'),
        ],
      ],
    ]);
  }

  /// Quem é afetado e filtros de criatura (tipo, grupo, nível, condições).
  Widget _filterQuestion(AppStrings s) {
    final f = _sub('filter');
    void setF(String k, Object? v) {
      final n = {...f};
      (v == null || (v is List && v.isEmpty)) ? n.remove(k) : n[k] = v;
      _set('filter', n.isEmpty ? null : n);
    }

    List<String> of(String k) => [for (final x in (f[k] as List?) ?? const []) '$x'];
    Widget multi(String k, String id, String label) {
      final cur = of(k);
      return FilterChip(
        key: ValueKey('al-f-$k-$id'),
        label: Text(label, style: const TextStyle(fontSize: 11)),
        selected: cur.contains(id),
        onSelected: (on) => setF(k, on ? [...cur, id] : (cur..remove(id))),
      );
    }

    final conds = widget.engine.system.conditions;
    final active = f.isNotEmpty;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      _q(s.t('logic.q.affects'), [for (final a in logicAffects) _chip('affects', a, s.t('logic.affects.$a'))]),
      ExpansionTile(
        key: const ValueKey('al-filters'),
        tilePadding: EdgeInsets.zero,
        initiallyExpanded: active,
        title: Text(active ? s.t('logic.filtersOn', {'n': '${f.length}'}) : s.t('logic.filters'),
            style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.t('logic.f.types'), style: const TextStyle(fontSize: 12)),
          Wrap(spacing: 4, runSpacing: 4, children: [for (final t in creatureTypes) multi('types', t, s.t('ctype.$t'))]),
          const SizedBox(height: 8),
          SizedBox(
            width: 320,
            child: TextFormField(
              key: const ValueKey('al-f-groups'),
              initialValue: of('groups').join(', '),
              decoration: InputDecoration(labelText: s.t('logic.f.groups'), isDense: true),
              onChanged: (v) => setF('groups', [for (final g in v.split(',')) if (g.trim().isNotEmpty) g.trim()]),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilterChip(
              key: const ValueKey('al-f-level'),
              label: Text(s.t('logic.f.level'), style: const TextStyle(fontSize: 11)),
              selected: f['levelMin'] != null || f['levelMax'] != null,
              onSelected: (on) {
                final n = {...f}..remove('levelMin')..remove('levelMax');
                if (on) n.addAll({'levelMin': -1, 'levelMax': max(0, widget.level.toInt())});
                _set('filter', n.isEmpty ? null : n);
              },
            ),
            if (f['levelMin'] != null || f['levelMax'] != null) ...[
              _stepper(s.t('logic.f.min'), ((f['levelMin'] as num?) ?? -1).toInt(), (v) => setF('levelMin', v), min: -1, max: 30),
              _stepper(s.t('logic.f.max'), ((f['levelMax'] as num?) ?? 25).toInt(), (v) => setF('levelMax', v), min: -1, max: 30),
            ],
          ]),
          const SizedBox(height: 8),
          Text(s.t('logic.f.conditions'), style: const TextStyle(fontSize: 12)),
          Wrap(spacing: 4, runSpacing: 4, children: [for (final c in conds) multi('conditions', '${c['id']}', s.pick(c['name']))]),
          const SizedBox(height: 8),
          Text(s.t('logic.f.notConditions'), style: const TextStyle(fontSize: 12)),
          Wrap(spacing: 4, runSpacing: 4, children: [for (final c in conds) multi('notConditions', '${c['id']}', s.pick(c['name']))]),
        ],
      ),
    ]);
  }

  /// Simulador: o que acontece em cada grau de sucesso.
  Widget _simulator(AppStrings s) {
    final fx = effects;
    final hasDmg = fx.any((e) => e['kind'] == 'damage');
    final hasCond = fx.any((e) => e['kind'] == 'condition');
    final save = l['check'] == 'save';
    const names = ['critFail', 'fail', 'success', 'critSuccess'];
    final rows = simulateLogic(l);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(spacing: 6, runSpacing: 6, children: [
        for (final r in rows)
          Container(
            key: ValueKey('al-sim-${r.degree}'),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(border: Border.all(color: HubColors.textMuted.withValues(alpha: 0.5)), borderRadius: BorderRadius.circular(6)),
            child: Text(
              [
                s.t('logic.deg.${save ? '' : 'atk.'}${names[r.degree]}'),
                if (hasDmg) r.damage == 0 ? s.t('logic.sim.noDamage') : (r.damage == 1 ? s.t('logic.sim.damage') : '${s.t('logic.sim.damage')} ×${r.damage == 0.5 ? '½' : r.damage.toStringAsFixed(0)}'),
                if (hasCond) r.conditions ? (r.conditionBonus > 0 ? s.t('logic.sim.condPlus') : s.t('logic.sim.cond')) : s.t('logic.sim.noCond'),
              ].join(' · '),
              style: const TextStyle(fontSize: 11),
            ),
          ),
      ]),
    );
  }

  Widget _effectRow(AppStrings s, Map<String, dynamic> e) {
    final list = effects;
    void upd(String k, Object? v) => setState(() {
          e[k] = v;
          l['effects'] = list;
        });
    final body = switch (e['kind']) {
      'damage' => [
          SizedBox(
            width: 110,
            child: TextFormField(
              initialValue: '${e['dice'] ?? ''}',
              decoration: InputDecoration(labelText: s.t('logic.dice'), isDense: true),
              onChanged: (v) => e['dice'] = v.trim(),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 190,
            child: DropdownButtonFormField<String>(
              initialValue: types.containsKey(e['type']) ? '${e['type']}' : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.t('item.damageType'), isDense: true),
              items: [
                for (final t in types.keys)
                  DropdownMenuItem(value: t, child: Row(children: [Expanded(child: Text(s.pick(types[t]), overflow: TextOverflow.ellipsis)), DamageTypeIcon(t)])),
              ],
              onChanged: (v) => upd('type', v),
            ),
          ),
          for (final c in const ['normal', 'only', 'none'])
            ChoiceChip(
              key: ValueKey('al-crit-$c'),
              label: Text(s.t('logic.crit.$c'), style: const TextStyle(fontSize: 11)),
              selected: (e['critical'] ?? 'normal') == c,
              onSelected: (_) => upd('critical', c == 'normal' ? null : c),
            ),
          FilterChip(
            label: Text(s.t('logic.precision'), style: const TextStyle(fontSize: 11)),
            selected: e['precision'] == true,
            onSelected: (v) => upd('precision', v ? true : null),
          ),
        ],
      'heal' => [
          SizedBox(
            width: 110,
            child: TextFormField(
              initialValue: '${e['dice'] ?? ''}',
              decoration: InputDecoration(labelText: s.t('logic.dice'), isDense: true),
              onChanged: (v) => e['dice'] = v.trim(),
            ),
          ),
        ],
      'condition' => [
          SizedBox(
            width: 200,
            child: DropdownButtonFormField<String>(
              initialValue: widget.engine.conditionDef('${e['id']}') == null ? null : '${e['id']}',
              isExpanded: true,
              decoration: InputDecoration(labelText: s.t('logic.fx.condition'), isDense: true),
              items: [for (final c in widget.engine.system.conditions) DropdownMenuItem(value: '${c['id']}', child: Text(s.pick(c['name'])))],
              onChanged: (v) => upd('id', v),
            ),
          ),
          _stepper(s.t('item.value'), ((e['value'] as num?) ?? 1).toInt(), (v) => upd('value', v), min: 1, max: 4),
        ],
      'special' => [
          SizedBox(
            width: 260,
            child: DropdownButtonFormField<String>(
              initialValue: abilitySpecials.contains(e['id']) ? '${e['id']}' : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.t('logic.fx.special'), isDense: true),
              items: [for (final sp in abilitySpecials) DropdownMenuItem(value: sp, child: Text(s.t('logic.sp.$sp'), overflow: TextOverflow.ellipsis))],
              onChanged: (v) => upd('id', v),
            ),
          ),
          if (squareSpecials.contains(e['id']))
            _stepper(s.t('logic.squaresLabel'), ((e['value'] as num?) ?? 1).toInt(), (v) => upd('value', v), min: 1, max: 10),
        ],
      _ => [
          SizedBox(
            width: 150,
            child: DropdownButtonFormField<String>(
              initialValue: logicBonusStats.contains(e['stat']) ? '${e['stat']}' : null,
              isExpanded: true,
              decoration: InputDecoration(labelText: s.t('logic.fx.bonus'), isDense: true),
              items: [for (final st in logicBonusStats) DropdownMenuItem(value: st, child: Text(s.t('logic.stat.$st')))],
              onChanged: (v) => upd('stat', v),
            ),
          ),
          _stepper('', ((e['value'] as num?) ?? 1).toInt(), (v) => upd('value', v), min: 1, max: 10, show: (v) => '+$v'),
        ],
    };
    return Padding(
      key: ObjectKey(e), // campos de texto seguem o efeito certo ao remover
      padding: const EdgeInsets.only(top: 6),
      child: Row(children: [
        Icon(switch (e['kind']) {
          'damage' => Icons.local_fire_department,
          'heal' => Icons.favorite,
          'condition' => Icons.blur_circular,
          'special' => Icons.auto_awesome,
          _ => Icons.trending_up,
        }, size: 18, color: HubColors.gold),
        const SizedBox(width: 8),
        Expanded(child: Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: body)),
        IconButton(
          key: ValueKey('al-fx-remove-${list.indexOf(e)}'),
          tooltip: s.t('logic.fx.remove'),
          icon: const Icon(Icons.close, size: 18),
          onPressed: () => setState(() {
            list.remove(e);
            if (list.isEmpty) l.remove('effects');
          }),
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final mode = l['mode'];
    final body = <Widget>[
      TextField(key: const ValueKey('al-name'), controller: name, decoration: InputDecoration(labelText: s.t('inv.name'))),
      TextField(controller: text, minLines: 1, maxLines: 4, decoration: InputDecoration(labelText: s.t('logic.description'))),
      _q(s.t('logic.q.mode'), [_chip('mode', 'active', s.t('logic.mode.active')), _chip('mode', 'passive', s.t('logic.mode.passive'))]),
    ];
    if (mode == 'active') {
      body.addAll([
        _q(s.t('logic.q.cost'), [
          for (final c in const <Object>[1, 2, 3]) _chip('cost', c, s.t('logic.cost.n', {'n': '$c'})),
          _chip('cost', 'free', s.t('logic.cost.free')),
          _chip('cost', 'reaction', s.t('logic.cost.reaction')),
        ]),
        if (l['cost'] == 'reaction')
          _q(s.t('logic.q.trigger'), [for (final t in abilityTriggers) _chip('trigger', t, s.t('logic.trig.$t'))]),
        _q(s.t('logic.q.target'), [
          _chip('target', 'self', s.t('logic.target.self')),
          _chip('target', 'single', s.t('logic.target.single')),
          _chip('target', 'area', s.t('logic.target.area')),
        ]),
        if (l['target'] == 'area')
          _q(s.t('logic.q.shape'), [
            for (final sh in abilityShapes) _chip('shape', sh, s.t('logic.shape.$sh')),
            _stepper(s.t('logic.size'), ((l['size'] as num?) ?? 2).toInt(), (v) => _set('size', v), min: 1, max: 40, show: _m),
            if (l['shape'] == 'burst') _stepper(s.t('logic.range'), ((l['range'] as num?) ?? 6).toInt(), (v) => _set('range', v), min: 0, max: 80, show: _m),
          ]),
        if (l['target'] == 'single')
          _q(s.t('logic.range'), [_stepper('', ((l['range'] as num?) ?? 1).toInt(), (v) => _set('range', v), min: 1, max: 80, show: _m)]),
        if (l['target'] != null && l['target'] != 'self') _checkQuestion(s, allowAttack: l['target'] == 'single'),
        if (l['target'] == 'area' || l['target'] == 'single')
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            value: l['recharge'] == true,
            title: Text(s.t('logic.recharge')),
            subtitle: Text(s.t('logic.rechargeHint'), style: const TextStyle(fontSize: 11)),
            onChanged: (v) => _set('recharge', v),
          ),
      ]);
    } else if (mode == 'passive') {
      final kind = l['passive'];
      body.add(_q(s.t('logic.q.passive'), [for (final k in const ['aura', 'trigger', 'pack', 'charges', 'always']) _chip('passive', k, s.t('logic.passive.$k'))]));
      switch (kind) {
        case 'aura':
          body.addAll([
            _q(s.t('logic.q.aura'), [
              _stepper(s.t('logic.radius'), ((l['radius'] as num?) ?? 2).toInt(), (v) => _set('radius', v), min: 1, max: 40, show: _m),
              _chip('who', 'enemies', s.t('logic.who.enemies')),
              _chip('who', 'allies', s.t('logic.who.allies')),
            ], hint: s.t('logic.auraHint')),
            _q(s.t('logic.q.pulse'), [for (final p in auraPulses) _chip('pulse', p, s.t('logic.pulse.$p'))], hint: s.t('logic.pulseHint')),
            if (l['pulse'] != 'continuous') _checkQuestion(s, allowAttack: false),
          ]);
        case 'trigger':
          body.addAll([
            _q(s.t('logic.q.trigger'), [for (final t in abilityTriggers) _chip('trigger', t, s.t('logic.trig.$t'))], hint: s.t('logic.triggerHint')),
            _checkQuestion(s, allowAttack: false),
          ]);
        case 'pack':
          final p = _sub('pack');
          body.add(_q(s.t('logic.q.pack'), [
            _stepper(s.t('logic.packCount'), ((p['count'] as num?) ?? 2).toInt(), (v) => _set('pack', {...p, 'count': v}), min: 0, max: 8),
            _stepper(s.t('logic.radius'), ((p['radius'] as num?) ?? 1).toInt(), (v) => _set('pack', {...p, 'radius': v}), min: 1, max: 20, show: _m),
            for (final w in const ['any', 'type', 'group']) _chip('same', w, s.t('logic.same.$w'), into: p, sub: 'pack'),
            for (final w in const ['target', 'self']) _chip('near', w, s.t('logic.near.$w'), into: p, sub: 'pack'),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                initialValue: p['targetCondition'] as String?,
                isExpanded: true,
                decoration: InputDecoration(labelText: s.t('logic.packCondLabel'), isDense: true),
                items: [
                  DropdownMenuItem(value: null, child: Text(s.t('itemc.all'))),
                  for (final c in widget.engine.system.conditions) DropdownMenuItem(value: '${c['id']}', child: Text(s.pick(c['name']))),
                ],
                onChanged: (v) => _set('pack', {...p, 'targetCondition': v}),
              ),
            ),
          ], hint: s.t('logic.packHint')));
        case 'charges':
          final c = _sub('charges');
          body.add(_q(s.t('logic.q.charges'), [
            _stepper(s.t('logic.chargesMax'), ((c['max'] as num?) ?? 3).toInt(), (v) => _set('charges', {...c, 'max': v}), min: 1, max: 10),
            for (final g in const ['hit', 'damaged', 'turn']) _chip('gain', g, s.t('logic.gain.$g'), into: c, sub: 'charges'),
          ], hint: s.t('logic.chargesHint')));
      }
    }
    if (mode != null) {
      body.addAll([
        _whenQuestion(s),
        _limitQuestion(s),
        _filterQuestion(s),
        const Divider(height: 24),
        Text(s.t('logic.q.effects'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
        for (final e in effects) _effectRow(s, e),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in const ['damage', 'heal', 'condition', 'special', 'bonus'])
            ActionChip(
              key: ValueKey('al-add-$k'),
              avatar: const Icon(Icons.add, size: 16),
              label: Text(s.t('logic.fx.$k')),
              onPressed: () => setState(() {
                final list = effects;
                list.add(switch (k) {
                  'damage' => {'kind': 'damage', 'dice': l['mode'] == 'active' && l['target'] == 'area' ? areaDamage(widget.level) : strikeDamage(widget.level), 'type': types.keys.firstOrNull ?? 'fire'},
                  'heal' => {'kind': 'heal', 'dice': healDice(widget.level)},
                  'condition' => {'kind': 'condition', 'id': widget.engine.system.conditions.firstOrNull?['id'] ?? 'frightened', 'value': 1},
                  'special' => {'kind': 'special', 'id': 'dropTo1'},
                  _ => {'kind': 'bonus', 'stat': 'attack', 'value': 1},
                });
                l['effects'] = list;
              }),
            ),
        ]),
      ]);
    }
    if (mode != null && l['check'] != null && l['check'] != 'auto' && effects.isNotEmpty) {
      body.addAll([
        const SizedBox(height: 10),
        Text(s.t('logic.q.sim'), style: const TextStyle(fontWeight: FontWeight.w700, color: HubColors.gold)),
        _simulator(s),
      ]);
    }
    final problems = validateLogic(l);
    final summary = logicSummary(s, l, damageTypes: types);
    return AlertDialog(
      title: Row(children: [
        const Icon(Icons.auto_awesome, color: HubColors.gold),
        const SizedBox(width: 10),
        Expanded(child: Text(s.t('logic.title'))),
        PopupMenuButton<String>(
          key: const ValueKey('al-template'),
          tooltip: s.t('logic.templates'),
          icon: const Icon(Icons.library_books_outlined),
          onSelected: (k) => setState(() => l = jsonCopy(logicTemplates[k]!)),
          itemBuilder: (_) => [for (final k in logicTemplates.keys) PopupMenuItem(value: k, child: Text(s.t('logic.tpl.$k')))],
        ),
        const SizedBox(width: 6),
        OutlinedButton.icon(
          key: const ValueKey('al-auto'),
          icon: const Icon(Icons.casino, size: 18),
          label: Text(s.t('logic.auto')),
          onPressed: _autoComplete,
        ),
      ]),
      content: SizedBox(
        width: 680,
        height: 560,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body))),
          if (summary.isNotEmpty) ...[
            const Divider(),
            if (logicSentence(s, l) case final sentence when sentence.isNotEmpty)
              Text(sentence, key: const ValueKey('al-sentence'), style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic)),
            DamageText(summary, style: const TextStyle(fontWeight: FontWeight.w600)),
          ],
          for (final p in problems)
            Text('⚠ ${s.t(p)}', style: const TextStyle(fontSize: 11, color: Color(0xFFE0A040))),
          if (((l['auto'] as List?) ?? const []).isNotEmpty)
            Text(s.t('logic.autoHint'), style: const TextStyle(fontSize: 11, color: HubColors.textMuted, fontStyle: FontStyle.italic)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel'))),
        FilledButton(
          key: const ValueKey('al-save'),
          onPressed: name.text.trim().isEmpty
              ? null
              : () {
                  final out = Map<String, dynamic>.from(a)
                    ..['name'] = name.text.trim()
                    ..['text'] = text.text.trim();
                  final clean = Map<String, dynamic>.from(l)..remove('auto');
                  if (clean['mode'] == null) {
                    out.remove('logic');
                  } else {
                    out['logic'] = clean;
                  }
                  Navigator.pop(context, out);
                },
          child: Text(s.t('common.save')),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- Seletor

/// Uma habilidade do índice do seletor.
class AbilityEntry {
  AbilityEntry(this.name, this.id);
  final String name;
  final String id;
  final creatures = <String>[];
  final levels = <num>[];
  String category = 'misc';
  String text = '';

  /// Nível em que a habilidade costuma aparecer (mediana).
  num get typicalLevel {
    if (levels.isEmpty) return 0;
    final l = [...levels]..sort();
    return l[l.length ~/ 2];
  }
}

final _indexCache = <Bestiary, List<AbilityEntry>>{};

/// Índice das habilidades do compêndio (uma vez por compêndio).
List<AbilityEntry> abilityIndex(Bestiary b, AppStrings s) => _indexCache[b] ??= () {
      final byName = <String, AbilityEntry>{};
      for (final c in b.creatures) {
        for (final a in ((c['abilities'] as List?) ?? const []).whereType<Map>()) {
          final n = '${a['name'] ?? ''}'.trim();
          if (n.isEmpty || isStrikeLikeName(n)) continue;
          final e = byName.putIfAbsent(n.toLowerCase(), () => AbilityEntry(n, '${a['id'] ?? ''}'));
          e.creatures.add(Bestiary.nameOf(c));
          e.levels.add((c['level'] as num?) ?? 0);
        }
      }
      for (final e in byName.values) {
        e.text = creatureAbilityText({'name': e.name}, s);
        final hit = creatureGlossary[e.name.toLowerCase()];
        final en = hit is Map ? '${hit['en'] ?? ''}' : '${hit ?? ''}';
        e.category = abilityCategoryOf(e.name, glossary: en, logic: knownAbilityLogic(e.name, e.typicalLevel));
      }
      return byName.values.toList()..sort((a, b) => a.name.compareTo(b.name));
    }();

/// Seletor de habilidades de criatura (José, 24/12): filtra por nome,
/// criatura, nível típico e tipo; aba das habilidades já criadas nesta mesa.
/// Devolve a habilidade pronta (com a lógica pelo [level] do NPC).
Future<Map<String, dynamic>?> showCreatureAbilityPicker(BuildContext context,
        {required Bestiary bestiary, List<Map<String, dynamic>> tableCreatures = const [], num level = 1}) =>
    showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _AbilityPicker(bestiary: bestiary, table: tableCreatures, level: level),
    );

class _AbilityPicker extends StatefulWidget {
  const _AbilityPicker({required this.bestiary, required this.table, required this.level});
  final Bestiary bestiary;
  final List<Map<String, dynamic>> table;
  final num level;

  @override
  State<_AbilityPicker> createState() => _AbilityPickerState();
}

class _AbilityPickerState extends State<_AbilityPicker> {
  String q = '', creature = '';
  RangeValues levels = const RangeValues(-1, 25);
  final cats = <String>{};
  bool mine = false;

  /// Habilidades criadas nas criaturas e NPCs desta mesa (sem repetir).
  List<Map<String, dynamic>> get _tableAbilities {
    final seen = <String>{};
    return [
      for (final c in widget.table)
        for (final a in ((c['abilities'] as List?) ?? const []).whereType<Map>())
          if ('${a['name'] ?? ''}'.isNotEmpty && seen.add('${a['name']}|${a['rp'] == true}'))
            {...Map<String, dynamic>.from(a), '_from': Bestiary.nameOf(c)},
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = context.strings;
    final ql = q.toLowerCase(), cl = creature.toLowerCase();
    final wide = MediaQuery.sizeOf(context).width > 760;
    final filters = <Widget>[
      SegmentedButton<bool>(
        segments: [
          ButtonSegment(value: false, label: Text(s.t('abp.compendium')), icon: const Icon(Icons.menu_book, size: 16)),
          ButtonSegment(value: true, label: Text(s.t('abp.table')), icon: const Icon(Icons.table_restaurant, size: 16)),
        ],
        selected: {mine},
        onSelectionChanged: (v) => setState(() => mine = v.first),
      ),
      const SizedBox(height: 8),
      TextField(
        key: const ValueKey('abp-q'),
        autofocus: true,
        decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: s.t('abp.name'), isDense: true),
        onChanged: (v) => setState(() => q = v.trim()),
      ),
      if (!mine) ...[
        TextField(
          decoration: InputDecoration(prefixIcon: const Icon(Icons.pets), hintText: s.t('abp.creature'), isDense: true),
          onChanged: (v) => setState(() => creature = v.trim()),
        ),
        const SizedBox(height: 8),
        Text('${s.t('abp.level')}: ${levels.start.round()}–${levels.end.round()}', style: const TextStyle(fontSize: 12)),
        RangeSlider(
          values: levels,
          min: -1,
          max: 25,
          divisions: 26,
          labels: RangeLabels('${levels.start.round()}', '${levels.end.round()}'),
          onChanged: (v) => setState(() => levels = v),
        ),
      ],
      Text(s.t('abp.category'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
      Wrap(spacing: 4, runSpacing: 4, children: [
        for (final c in abilityCategories)
          FilterChip(
            key: ValueKey('abp-cat-$c'),
            label: Text(s.t('abp.cat.$c'), style: const TextStyle(fontSize: 12)),
            selected: cats.contains(c),
            onSelected: (v) => setState(() => v ? cats.add(c) : cats.remove(c)),
          ),
      ]),
    ];

    final Widget list;
    if (mine) {
      final rows = _tableAbilities.where((a) {
        if (ql.isNotEmpty && !'${a['name']}'.toLowerCase().contains(ql)) return false;
        final cat = a['rp'] == true ? 'dialogue' : abilityCategoryOf('${a['name']}', logic: a['logic'] as Map?);
        return cats.isEmpty || cats.contains(cat);
      }).toList();
      list = rows.isEmpty
          ? Center(child: Text(s.t('abp.none'), style: const TextStyle(color: HubColors.textMuted)))
          : ListView(children: [
              for (final a in rows)
                ListTile(
                  dense: true,
                  leading: Icon(a['rp'] == true ? Icons.theater_comedy : Icons.auto_awesome, color: HubColors.gold),
                  title: Text('${a['name']}'),
                  subtitle: Text(
                    [s.t('abp.from', {'name': '${a['_from']}'}), logicSummary(s, a['logic'] as Map?), '${a['text'] ?? ''}'].where((t) => t.isNotEmpty).join(' · '),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(context, Map<String, dynamic>.from(a)..remove('_from')),
                ),
            ]);
    } else {
      final rows = abilityIndex(widget.bestiary, s).where((e) {
        if (ql.isNotEmpty && !e.name.toLowerCase().contains(ql) && !e.text.toLowerCase().contains(ql)) return false;
        if (cl.isNotEmpty && !e.creatures.any((c) => c.toLowerCase().contains(cl))) return false;
        final tl = e.typicalLevel;
        if (tl < levels.start || tl > levels.end) return false;
        return cats.isEmpty || cats.contains(e.category);
      }).take(300).toList();
      list = ListView.builder(
        itemCount: rows.length,
        itemBuilder: (context, i) {
          final e = rows[i];
          final logic = knownAbilityLogic(e.name, widget.level);
          return ListTile(
            key: ValueKey('abp-row-${e.name}'),
            dense: true,
            leading: Chip(label: Text(s.t('abp.cat.${e.category}'), style: const TextStyle(fontSize: 10)), visualDensity: VisualDensity.compact),
            title: Row(children: [
              Expanded(child: Text(e.name, style: const TextStyle(fontWeight: FontWeight.w700))),
              if (logic != null) const Tooltip(message: '⚙', child: Icon(Icons.settings_suggest, size: 16, color: HubColors.gold)),
            ]),
            subtitle: Text(
              [
                s.t('abp.seen', {'n': '${e.creatures.length}', 'lv': '${e.typicalLevel}'}),
                e.creatures.take(3).join(', '),
                if (logic != null) logicSummary(s, logic),
                if (e.text.isNotEmpty) e.text,
              ].join(' · '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
            onTap: () => Navigator.pop(context, {
              'name': e.name,
              if (e.id.isNotEmpty) 'id': e.id,
              if (e.text.isNotEmpty) 'text': e.text,
              'logic': ?logic,
            }),
          );
        },
      );
    }

    return AlertDialog(
      title: Text(s.t('nw.fromCompendium')),
      content: SizedBox(
        width: min(980, MediaQuery.sizeOf(context).width - 40),
        height: min(640, MediaQuery.sizeOf(context).height - 140),
        child: wide
            ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 280, child: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: filters))),
                const VerticalDivider(),
                Expanded(child: list),
              ])
            : Column(children: [
                ConstrainedBox(constraints: const BoxConstraints(maxHeight: 260), child: SingleChildScrollView(child: Column(children: filters))),
                const Divider(),
                Expanded(child: list),
              ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(s.t('common.cancel')))],
    );
  }
}
